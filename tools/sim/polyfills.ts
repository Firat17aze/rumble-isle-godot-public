/**
 * Browser bits JavaScriptCore lacks, installed before any game code loads (app.ts imports this
 * first): timers (setTimeout, setInterval, requestIdleCallback; run by runTimers, which every
 * pump calls: the sound's, the network's, the match jobs'), and TextEncoder / TextDecoder (the
 * online protocol encodes and decodes UTF-8).
 */
const g = globalThis as Record<string, unknown>;

class TextEncoderShim {
  readonly encoding = "utf-8";
  encode(text = ""): Uint8Array {
    const out: number[] = [];
    for (let i = 0; i < text.length; i++) {
      let c = text.charCodeAt(i);
      if (c >= 0xd800 && c < 0xdc00 && i + 1 < text.length) {
        const d = text.charCodeAt(i + 1);
        if (d >= 0xdc00 && d < 0xe000) {
          c = 0x10000 + ((c - 0xd800) << 10) + (d - 0xdc00);
          i++;
        }
      }
      if (c < 0x80) out.push(c);
      else if (c < 0x800) out.push(0xc0 | (c >> 6), 0x80 | (c & 63));
      else if (c < 0x10000) out.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
      else out.push(0xf0 | (c >> 18), 0x80 | ((c >> 12) & 63), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
    }
    return new Uint8Array(out);
  }
  encodeInto(text: string, dest: Uint8Array): { read: number; written: number } {
    const bytes = this.encode(text);
    const n = Math.min(bytes.length, dest.length);
    dest.set(bytes.subarray(0, n));
    return { read: text.length, written: n };
  }
}

class TextDecoderShim {
  readonly encoding = "utf-8";
  decode(input?: ArrayBuffer | ArrayBufferView): string {
    if (!input) return "";
    const b = input instanceof Uint8Array ? input : ArrayBuffer.isView(input) ? new Uint8Array(input.buffer, input.byteOffset, input.byteLength) : new Uint8Array(input);
    let out = "";
    for (let i = 0; i < b.length; ) {
      const c = b[i++];
      let cp = c;
      if (c >= 0xf0) cp = ((c & 7) << 18) | ((b[i++] & 63) << 12) | ((b[i++] & 63) << 6) | (b[i++] & 63);
      else if (c >= 0xe0) cp = ((c & 15) << 12) | ((b[i++] & 63) << 6) | (b[i++] & 63);
      else if (c >= 0xc0) cp = ((c & 31) << 6) | (b[i++] & 63);
      out += String.fromCodePoint(cp);
    }
    return out;
  }
}

if (typeof g.TextEncoder !== "function") g.TextEncoder = TextEncoderShim;
if (typeof g.TextDecoder !== "function") g.TextDecoder = TextDecoderShim;

// --- Timers -------------------------------------------------------------------------------------

declare const preciseTime: (() => number) | undefined;

interface Timer {
  id: number;
  at: number;
  every: number;
  run: () => void;
}
let timers: Timer[] = [];
let nextTimer = 1;
export const clock = (): number => (typeof preciseTime === "function" ? preciseTime() * 1000 : Date.now());

export function addTimer(run: () => void, ms: number, every: boolean): number {
  const id = nextTimer++;
  const delay = Math.max(0, Number(ms) || 0);
  timers.push({ id, at: clock() + delay, every: every ? Math.max(4, delay) : 0, run });
  return id;
}

export function clearTimer(id: number | undefined | null): void {
  if (id == null) return;
  timers = timers.filter((t) => t.id !== id);
}

/** Runs the timers that are due (a timer may add or clear others). */
export function runTimers(): void {
  if (timers.length === 0) return;
  const now = clock();
  const due = timers.filter((t) => t.at <= now).sort((a, b) => a.at - b.at);
  for (const t of due) {
    if (!timers.includes(t)) continue;
    if (t.every > 0) t.at = Math.max(t.at + t.every, now);
    else timers = timers.filter((x) => x !== t);
    try {
      t.run();
    } catch (error) {
      const e = error as { message?: string };
      (globalThis as { print?: (s: string) => void }).print?.(`[timer] error: ${e?.message ?? String(error)}`);
    }
  }
}

export function timerCount(): number {
  return timers.length;
}

g.setTimeout = (run: () => void, ms?: number) => addTimer(run, ms ?? 0, false);
g.clearTimeout = clearTimer;
g.setInterval = (run: () => void, ms?: number) => addTimer(run, ms ?? 0, true);
g.clearInterval = clearTimer;
g.requestIdleCallback = (run: () => void) => addTimer(run, 1, false);
g.cancelIdleCallback = clearTimer;
if (typeof g.performance !== "object" || g.performance === null) g.performance = { now: clock };
if (typeof g.queueMicrotask !== "function") g.queueMicrotask = (run: () => void) => void Promise.resolve().then(run);

/**
 * structuredClone (the live code copies the match with it: snapshot.ts cloneGameState, the
 * spectator's copy to watch; protocol.ts for soccer and the holdout). JavaScriptCore without a
 * window has none. The structured clone algorithm for what game state holds: primitives as they
 * are (-0, NaN and Infinity kept), plain objects (own enumerable keys, plain prototype), arrays,
 * Map, Set, Date, RegExp, ArrayBuffer and its views; shared references and cycles stay shared. A
 * function or symbol throws, as in a browser (DataCloneError).
 */
export function cloneValue(value: unknown, seen: Map<object, unknown>): unknown {
  if (value === null || (typeof value !== "object" && typeof value !== "function")) {
    if (typeof value === "symbol") throw new TypeError("structuredClone: a symbol could not be cloned");
    return value;
  }
  if (typeof value === "function") throw new TypeError("structuredClone: a function could not be cloned");
  const object = value as object;
  const known = seen.get(object);
  if (known !== undefined) return known;
  if (Array.isArray(object)) {
    const out: unknown[] = new Array(object.length);
    seen.set(object, out);
    for (let i = 0; i < object.length; i += 1) if (i in object) out[i] = cloneValue(object[i], seen);
    return out;
  }
  if (object instanceof Map) {
    const out = new Map();
    seen.set(object, out);
    for (const [k, v] of object) out.set(cloneValue(k, seen), cloneValue(v, seen));
    return out;
  }
  if (object instanceof Set) {
    const out = new Set();
    seen.set(object, out);
    for (const v of object) out.add(cloneValue(v, seen));
    return out;
  }
  if (object instanceof Date) {
    const out = new Date(object.getTime());
    seen.set(object, out);
    return out;
  }
  if (object instanceof RegExp) {
    const out = new RegExp(object.source, object.flags);
    seen.set(object, out);
    return out;
  }
  if (object instanceof ArrayBuffer) {
    const out = object.slice(0);
    seen.set(object, out);
    return out;
  }
  if (ArrayBuffer.isView(object)) {
    const view = object as ArrayBufferView & { constructor: new (buffer: ArrayBuffer, offset: number, length: number) => ArrayBufferView };
    const buffer = cloneValue(view.buffer, seen) as ArrayBuffer;
    const per = (view as unknown as { BYTES_PER_ELEMENT?: number }).BYTES_PER_ELEMENT ?? 1;
    const out = new view.constructor(buffer, view.byteOffset, view.byteLength / per);
    seen.set(object, out);
    return out;
  }
  const out: Record<string, unknown> = {};
  seen.set(object, out);
  for (const key of Object.keys(object)) out[key] = cloneValue((object as Record<string, unknown>)[key], seen);
  return out;
}

const scope = globalThis as unknown as { structuredClone?: (value: unknown) => unknown };
if (typeof scope.structuredClone !== "function") {
  scope.structuredClone = (value: unknown) => cloneValue(value, new Map());
}

// AbortController: platform/listeners.ts (ListenerScope) removes its listeners by aborting a
// signal, and services/backend.ts times its requests out with one. (Installed here, not with the
// sound: a run without sound, --mute, had none and every request failed.)
export class SignalShim {
  aborted = false;
  private handlers: Array<() => void> = [];
  onAbort(run: () => void): void {
    this.handlers.push(run);
  }
  addEventListener(type: string, run: () => void): void {
    if (type === "abort") this.handlers.push(run);
  }
  /** @internal */
  fire(): void {
    if (this.aborted) return;
    this.aborted = true;
    for (const h of this.handlers.splice(0)) h();
  }
}
export class AbortControllerShim {
  readonly signal = new SignalShim();
  abort(): void {
    this.signal.fire();
  }
}
if (typeof g.AbortController !== "function") g.AbortController = AbortControllerShim;

/** What the game reads of a web address (an invite link): its scheme, host and path. Throws on anything else, as URL does. */
if (typeof (globalThis as Record<string, unknown>).URL === "undefined") {
  (globalThis as Record<string, unknown>).URL = class {
    readonly href: string;
    readonly protocol: string;
    readonly host: string;
    readonly hostname: string;
    readonly port: string;
    readonly pathname: string;
    readonly search: string;
    readonly hash: string;
    readonly origin: string;
    constructor(value: string) {
      const m = /^([a-z][a-z0-9+.-]*):(?:\/\/([^/?#]*))?([^?#]*)(\?[^#]*)?(#.*)?$/i.exec(/^https?:/i.test(String(value).trim()) ? String(value).trim().replace(/\\/g, "/") : String(value).trim());
      const web = m ? /^https?$/i.test(m[1]) : false;
      if (!m || /\s/.test(m[0]) || (web && !m[2])) throw new TypeError("Invalid URL");
      const authority = (m[2] ?? "").replace(/^.*@/, "");
      this.protocol = `${m[1].toLowerCase()}:`;
      this.host = web ? authority.toLowerCase().replace(m[1].toLowerCase() === "https" ? /:443$/ : /:80$/, "") : authority;
      this.hostname = this.host.replace(/:\d+$/, "");
      this.port = /:(\d+)$/.exec(this.host)?.[1] ?? "";
      this.pathname = m[3] || (web ? "/" : "");
      this.search = m[4] && m[4] !== "?" ? m[4] : "";
      this.hash = m[5] && m[5] !== "#" ? m[5] : "";
      this.origin = web ? `${this.protocol}//${this.host}` : "null";
      this.href = `${this.protocol}${m[2] !== undefined ? "//" : ""}${this.host}${this.pathname}${this.search}${this.hash}`;
    }
    toString(): string {
      return this.href;
    }
  };
}
