/**
 * Stand-in DOM for live's InputController (upstream/src/input/inputState.ts, touchControls.ts,
 * keyboardMouse.ts): lets the unmodified live controller own every aiming zone, quick flick,
 * spring-back, tap-to-shoot, aim assist and cooldown prediction inside the sim bundle.
 */
import type { StickMode } from "../../upstream/src/data/controls";
import {
  InputController,
  type AimAssistContext,
  type AimStickState,
  type ScreenDirectionLookup
} from "../../upstream/src/input/inputState";
import { getPlayer, type Actor, type GameInput, type GameState, type Vec2 } from "../../upstream/src/simulation/state";

type Listener = (event: unknown) => void;
type ListenOptions = boolean | { signal?: AbortSignal; capture?: boolean; passive?: boolean };

/** Minimal EventTarget supporting AbortSignal in both JavaScriptCore (SignalShim) and Node. */
class FakeTarget {
  private readonly listeners = new Map<string, Set<Listener>>();

  addEventListener(type: string, fn: Listener, options?: ListenOptions): void {
    const signal = typeof options === "object" && options ? options.signal : undefined;
    if (signal?.aborted) return;
    let set = this.listeners.get(type);
    if (!set) {
      set = new Set();
      this.listeners.set(type, set);
    }
    set.add(fn);
    if (signal) {
      signal.addEventListener("abort", () => set!.delete(fn), { once: true });
    }
  }

  dispatch(type: string, event: unknown): void {
    const set = this.listeners.get(type);
    if (!set || set.size === 0) return;
    for (const fn of set) fn(event);
  }
}

class FakeClassList {
  private readonly set = new Set<string>();
  add(name: string): void {
    this.set.add(name);
  }
  remove(name: string): void {
    this.set.delete(name);
  }
  contains(name: string): boolean {
    return this.set.has(name);
  }
}

interface FakeRect {
  left: number;
  top: number;
  width: number;
  height: number;
  right: number;
  bottom: number;
  x: number;
  y: number;
}

class FakeElement extends FakeTarget {
  readonly classList = new FakeClassList();
  readonly dataset: Record<string, string | undefined> = {};
  hidden = false;
  className = "";
  parentElement: { prepend: (child: FakeElement) => void } | null = null;
  knob: FakeElement | null = null;
  knobX = 0;
  knobY = 0;
  floatX = 0;
  floatY = 0;
  private readonly captured = new Set<number>();
  private readonly rect: FakeRect = { left: 0, top: 0, width: 96, height: 96, right: 96, bottom: 96, x: 0, y: 0 };

  readonly style: { setProperty: (name: string, value: string) => void; transform: string };

  constructor() {
    super();
    const el = this;
    this.style = {
      setProperty(name: string, value: string): void {
        if (name === "--float-x") el.floatX = parseFloat(value) || 0;
        else if (name === "--float-y") el.floatY = parseFloat(value) || 0;
      },
      set transform(value: string) {
        // VirtualStick.moveKnob writes `translate(${x}px, ${y}px)`.
        const open = value.indexOf("(");
        const comma = value.indexOf(",", open + 1);
        if (open >= 0 && comma > open) {
          el.knobX = parseFloat(value.slice(open + 1, comma)) || 0;
          el.knobY = parseFloat(value.slice(comma + 1)) || 0;
        } else {
          el.knobX = 0;
          el.knobY = 0;
        }
      },
      get transform(): string {
        return `translate(${el.knobX}px, ${el.knobY}px)`;
      }
    };
  }

  get offsetWidth(): number {
    return this.rect.width;
  }

  setRect(left: number, top: number, width: number, height: number): void {
    this.rect.left = left;
    this.rect.top = top;
    this.rect.width = width;
    this.rect.height = height;
    this.rect.right = left + width;
    this.rect.bottom = top + height;
    this.rect.x = left;
    this.rect.y = top;
  }

  getBoundingClientRect(): FakeRect {
    return this.rect;
  }

  querySelector(selector: string): FakeElement | null {
    if (selector === ".joystick-knob") return this.knob;
    return null;
  }

  setAttribute(_name: string, _value: string): void {
    // aria-hidden on stick zones: unused without a DOM.
  }

  setPointerCapture(pointerId: number): void {
    this.captured.add(pointerId);
  }

  hasPointerCapture(pointerId: number): boolean {
    return this.captured.has(pointerId);
  }

  releasePointerCapture(pointerId: number): void {
    this.captured.delete(pointerId);
  }
}

/** Touch event kinds packed into matchStep's Float64Array (6 floats per event). */
export const TOUCH_DOWN = 0;
export const TOUCH_MOVE = 1;
export const TOUCH_UP = 2;
export const TOUCH_CANCEL = 3;
export const TOUCH_DOWN_ZONE = 4;

const inputWindow = new FakeTarget();
const g = globalThis as Record<string, unknown>;
g.__inputWindow = inputWindow;
g.__inputDocument = { createElement: () => new FakeElement() };

const canvas = new FakeElement();
const leftStick = new FakeElement();
leftStick.knob = new FakeElement();
leftStick.setRect(30, 260, 96, 96);
const rightStick = new FakeElement();
rightStick.knob = new FakeElement();
rightStick.setRect(718, 260, 96, 96);

let leftZone: FakeElement | null = null;
let rightZone: FakeElement | null = null;
leftStick.parentElement = {
  prepend(child: FakeElement) {
    if (child.className.includes("left")) leftZone = child;
    else if (child.className.includes("right")) rightZone = child;
  }
};

const controller = new InputController(
  canvas as unknown as HTMLCanvasElement,
  leftStick as unknown as HTMLElement,
  rightStick as unknown as HTMLElement
);
let enabled = false;

/** Maps each live touch pointerId to the element/zone that took its pointerdown. */
const activeTargets = new Map<number, FakeElement>();

/** Cached desktop keyboard/mouse state synced into KeyboardMouse only on edges. */
const keyState = { a: false, d: false, w: false, s: false };
let mouseFiring = false;
let mouseAimX = 0;
let mouseAimZ = 0;
let hasMouseAim = false;
let currentPlayerPos: Vec2 = { x: 0, z: 0 };
const mouseWorldScratch: Vec2 = { x: 0, z: 0 };

const noop = (): void => {};
const pointerEvent = {
  pointerId: 0,
  pointerType: "touch",
  button: 0,
  clientX: 0,
  clientY: 0,
  timeStamp: 0,
  preventDefault: noop
};
const keyEvent = { key: "", repeat: false, target: null, preventDefault: noop };

function clearDesktopCache(): void {
  keyState.a = false;
  keyState.d = false;
  keyState.w = false;
  keyState.s = false;
  mouseFiring = false;
  hasMouseAim = false;
}

function setKey(key: "a" | "d" | "w" | "s", down: boolean): void {
  if (keyState[key] === down) return;
  keyState[key] = down;
  keyEvent.key = key;
  keyEvent.repeat = false;
  inputWindow.dispatch(down ? "keydown" : "keyup", keyEvent);
}

/** Godot provides the cursor's ground direction directly; hand it to InputController via screenToWorld. */
function desktopScreenToWorld(_clientX: number, _clientY: number): Vec2 | null {
  if (!hasMouseAim) return null;
  mouseWorldScratch.x = currentPlayerPos.x + mouseAimX * 10;
  mouseWorldScratch.z = currentPlayerPos.z + mouseAimZ * 10;
  return mouseWorldScratch;
}

export function sticksReset(): void {
  activeTargets.clear();
  clearDesktopCache();
  controller.reset();
}

export function sticksSetEnabled(on: boolean): void {
  enabled = on;
  if (!on) {
    activeTargets.clear();
    clearDesktopCache();
  }
  controller.setEnabled(on);
}

export function sticksIsEnabled(): boolean {
  return enabled;
}

export function sticksSetModes(move: StickMode, aim: StickMode): void {
  controller.setStickModes(move, aim);
}

export function sticksSetLayout(
  lx: number,
  ly: number,
  lw: number,
  lh: number,
  rx: number,
  ry: number,
  rw: number,
  rh: number
): void {
  leftStick.setRect(lx, ly, lw, lh);
  rightStick.setRect(rx, ry, rw, rh);
}

export function sticksQueueReload(): void {
  controller.queueReload();
}

export function sticksSetDesktop(
  moveX: number,
  moveZ: number,
  firing: boolean,
  aimX: number,
  aimZ: number,
  aimValid: boolean
): void {
  setKey("a", moveX < -0.5);
  setKey("d", moveX > 0.5);
  setKey("w", moveZ < -0.5);
  setKey("s", moveZ > 0.5);
  mouseAimX = aimX;
  mouseAimZ = aimZ;
  hasMouseAim = aimValid;
  if (firing !== mouseFiring) {
    mouseFiring = firing;
    pointerEvent.pointerId = -1;
    pointerEvent.pointerType = "mouse";
    pointerEvent.button = 0;
    pointerEvent.clientX = 1;
    pointerEvent.clientY = 1;
    pointerEvent.timeStamp = 0;
    if (firing) canvas.dispatch("pointerdown", pointerEvent);
    else inputWindow.dispatch("pointerup", pointerEvent);
  }
}

export function sticksTouch(kind: number, stick: number, id: number, x: number, y: number, timeMs: number): void {
  const base = stick === 1 ? rightStick : leftStick;
  const zone = stick === 1 ? rightZone : leftZone;
  pointerEvent.pointerId = id;
  pointerEvent.pointerType = "touch";
  pointerEvent.button = 0;
  pointerEvent.clientX = x;
  pointerEvent.clientY = y;
  pointerEvent.timeStamp = timeMs;
  if (kind === TOUCH_DOWN || kind === TOUCH_DOWN_ZONE) {
    const target = kind === TOUCH_DOWN_ZONE && zone && !zone.hidden ? zone : base;
    activeTargets.set(id, target);
    target.dispatch("pointerdown", pointerEvent);
  } else if (kind === TOUCH_MOVE) {
    const target = activeTargets.get(id) ?? base;
    target.dispatch("pointermove", pointerEvent);
  } else if (kind === TOUCH_UP) {
    const target = activeTargets.get(id) ?? base;
    activeTargets.delete(id);
    target.dispatch("pointerup", pointerEvent);
  } else if (kind === TOUCH_CANCEL) {
    const target = activeTargets.get(id) ?? base;
    activeTargets.delete(id);
    target.dispatch("pointercancel", pointerEvent);
  }
}

const assistContext: AimAssistContext = {};

export function sticksRead(
  state: GameState,
  screenDirectionToWorld: ScreenDirectionLookup,
  isOnScreen?: (point: Vec2) => boolean,
  isActorHidden?: (actor: Actor) => boolean,
  rttMs?: number
): GameInput {
  const player = getPlayer(state);
  currentPlayerPos = player.position;
  assistContext.isOnScreen = isOnScreen;
  assistContext.isActorHidden = isActorHidden;
  assistContext.rttMs = rttMs;
  return controller.read(player.position, desktopScreenToWorld, screenDirectionToWorld, state, assistContext);
}

export function sticksAimState(): AimStickState {
  return controller.getAimState();
}

export function sticksConsumeFireTick(): boolean {
  return controller.consumeAimFireTick();
}

const visualOut = new Float64Array(13);

/**
 * Stick feedback for Godot: [leftActive, leftKnobX, leftKnobY, leftFloating, leftFloatX, leftFloatY,
 * rightActive, rightKnobX, rightKnobY, rightFloating, rightFloatX, rightFloatY, rightAimState (0 "" / 1 aim / 2 fire)].
 */
export function sticksVisualState(): Float64Array {
  const lk = leftStick.knob!;
  const rk = rightStick.knob!;
  visualOut[0] = leftStick.classList.contains("active") ? 1 : 0;
  visualOut[1] = lk.knobX;
  visualOut[2] = lk.knobY;
  visualOut[3] = leftStick.classList.contains("is-floating") ? 1 : 0;
  visualOut[4] = leftStick.floatX;
  visualOut[5] = leftStick.floatY;
  visualOut[6] = rightStick.classList.contains("active") ? 1 : 0;
  visualOut[7] = rk.knobX;
  visualOut[8] = rk.knobY;
  visualOut[9] = rightStick.classList.contains("is-floating") ? 1 : 0;
  visualOut[10] = rightStick.floatX;
  visualOut[11] = rightStick.floatY;
  const attr = rightStick.dataset.aim;
  visualOut[12] = attr === "fire" ? 2 : attr === "aim" ? 1 : 0;
  return visualOut;
}
