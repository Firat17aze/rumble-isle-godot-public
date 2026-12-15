// AudioContext for JavaScriptCore: the live game's sound code (upstream src/audio) builds its Web
// Audio graph against these classes, which only record it as commands. The native engine
// (native/src/web_audio.cpp) renders them on Godot's audio thread; the opcodes below must match
// its apply(). Decoding happens natively too: fetch() of a bundled .m4a hands decodeAudioData a
// reference to the file, never its bytes, so no sound's samples are ever held by JavaScript.
//
// Also installed here: the timers (setTimeout/setInterval/requestIdleCallback, run by audioPump),
// performance.now, a window whose listeners can be dispatched (the unlock tap), and fetch.

import { clock, clearTimer, runTimers, timerCount, addTimer, type SignalShim } from "./polyfills";
declare function __audioTime(): number;
declare function __audioSubmit(commands: Float64Array, strings: string[], data: Float32Array): void;
declare function __audioEnded(): number[];
/** Starts decoding `path` natively as buffer `id`. */
declare function __audioDecode(path: string, id: number): void;
/** [state (0 pending, 1 ready, 2 failed), frames, channels, rate] */
declare function __audioInfo(id: number): number[];
declare function __audioHead(id: number, frames: number): Float32Array;
declare function preciseTime(): number;

/** Commands reach the mixer a frame or so after they're made: the JS clock runs this far ahead, so
 * a sound scheduled "now" (its attack ramp included) is still in the future when it arrives. */
const LEAD = 0.03;

const OP = {
  create: 1,
  connect: 2,
  disconnect: 3,
  event: 4,
  value: 5,
  cancel: 6,
  start: 7,
  stop: 8,
  setBuffer: 9,
  prop: 10,
  bufferFile: 11,
  bufferData: 12,
  bufferSlice: 13,
  release: 14,
  bufferFree: 15
} as const;

const KIND = { destination: 0, gain: 1, bufferSource: 2, oscillator: 3, biquad: 4, panner: 5, compressor: 6 } as const;

let commands: number[] = [];
let strings: string[] = [];
let data: Float32Array[] = [];
let dataLength = 0;
let nextNode = 1;
let nextBuffer = 1;
const live = new Map<number, AudioScheduledSourceShim>();

const nodeRegistry =
  typeof FinalizationRegistry === "function" ? new FinalizationRegistry<number>((id) => commands.push(OP.release, id)) : null;
const bufferRegistry =
  typeof FinalizationRegistry === "function" ? new FinalizationRegistry<number>((id) => commands.push(OP.bufferFree, id)) : null;

function emit(...values: number[]): void {
  for (const v of values) commands.push(v);
}

function audioNow(): number {
  // The probe (tools/sim/audioProbe.ts) sets the clock itself.
  const probe = (globalThis as { __probeTime?: number }).__probeTime;
  if (typeof probe === "number") return probe;
  return (typeof __audioTime === "function" ? __audioTime() : 0) + LEAD;
}

export class AudioParamShim {
  private current: number;
  constructor(
    private readonly node: number,
    private readonly index: number,
    readonly defaultValue: number,
    readonly minValue = -3.4028235e38,
    readonly maxValue = 3.4028235e38
  ) {
    this.current = defaultValue;
  }
  get value(): number {
    return this.current;
  }
  set value(v: number) {
    if (!Number.isFinite(v)) return;
    this.current = v;
    emit(OP.value, this.node, this.index, v);
  }
  setValueAtTime(v: number, t: number): this {
    this.current = v;
    emit(OP.event, this.node, this.index, 0, t, v, 0);
    return this;
  }
  linearRampToValueAtTime(v: number, t: number): this {
    this.current = v;
    emit(OP.event, this.node, this.index, 1, t, v, 0);
    return this;
  }
  exponentialRampToValueAtTime(v: number, t: number): this {
    this.current = v;
    emit(OP.event, this.node, this.index, 2, t, v, 0);
    return this;
  }
  setTargetAtTime(v: number, t: number, constant: number): this {
    this.current = v;
    emit(OP.event, this.node, this.index, 3, t, v, constant);
    return this;
  }
  setValueCurveAtTime(values: ArrayLike<number>, t: number, duration: number): this {
    // Not used by the game; approximated as linear steps.
    const n = values.length;
    for (let i = 0; i < n; i++) this.linearRampToValueAtTime(values[i], t + (duration * i) / Math.max(1, n - 1));
    return this;
  }
  cancelScheduledValues(t: number): this {
    emit(OP.cancel, this.node, this.index, t);
    return this;
  }
  cancelAndHoldAtTime(t: number): this {
    return this.cancelScheduledValues(t);
  }
  /** @internal */
  get target(): [number, number] {
    return [this.node, this.index];
  }
}

export class AudioNodeShim {
  readonly id: number;
  numberOfInputs = 1;
  numberOfOutputs = 1;
  channelCount = 2;
  channelCountMode = "max";
  channelInterpretation = "speakers";
  constructor(readonly context: AudioContextShim, kind: number, id?: number) {
    this.id = id ?? nextNode++;
    if (id === undefined) {
      emit(OP.create, this.id, kind);
      nodeRegistry?.register(this, this.id);
    }
  }
  connect<T>(destination: T, _output = 0, _input = 0): T {
    if (destination instanceof AudioParamShim) {
      const [node, index] = destination.target;
      emit(OP.connect, this.id, node, index);
    } else if (destination instanceof AudioNodeShim) {
      emit(OP.connect, this.id, destination.id, -1);
    }
    return destination;
  }
  disconnect(destination?: unknown): void {
    if (destination instanceof AudioParamShim) {
      const [node, index] = destination.target;
      emit(OP.disconnect, this.id, node, index);
    } else if (destination instanceof AudioNodeShim) {
      emit(OP.disconnect, this.id, destination.id, -1);
    } else {
      emit(OP.disconnect, this.id, -1, -1);
    }
  }
  addEventListener(): void {}
  removeEventListener(): void {}
}

class GainNodeShim extends AudioNodeShim {
  readonly gain: AudioParamShim;
  constructor(context: AudioContextShim) {
    super(context, KIND.gain);
    this.gain = new AudioParamShim(this.id, 0, 1);
  }
}

type EndedListener = (event: { target: unknown; type: string }) => void;

abstract class AudioScheduledSourceShim extends AudioNodeShim {
  onended: EndedListener | null = null;
  private listeners: EndedListener[] = [];
  private startedOnce = false;
  start(when = 0, offset = 0, duration?: number): void {
    if (this.startedOnce) throw new Error("InvalidStateError: start called twice");
    this.startedOnce = true;
    // 0 (or any past time) is "now": this clock's now, which runs LEAD ahead of the mixer's.
    emit(OP.start, this.id, Math.max(when, audioNow()), offset, duration ?? -1);
    // Held until it ends, as a playing node is in the browser (its onended must still fire).
    live.set(this.id, this);
  }
  stop(when = 0): void {
    emit(OP.stop, this.id, Math.max(when, audioNow()));
  }
  override addEventListener(type?: string, listener?: EndedListener): void {
    if (type === "ended" && listener) this.listeners.push(listener);
  }
  override removeEventListener(type?: string, listener?: EndedListener): void {
    if (type === "ended" && listener) this.listeners = this.listeners.filter((l) => l !== listener);
  }
  /** @internal */
  fireEnded(): void {
    const event = { target: this, type: "ended", currentTarget: this };
    try {
      this.onended?.(event);
      for (const l of [...this.listeners]) l(event);
    } catch (error) {
      reportError(error);
    }
  }
}

class AudioBufferSourceShim extends AudioScheduledSourceShim {
  readonly playbackRate: AudioParamShim;
  readonly detune: AudioParamShim;
  private buf: AudioBufferShim | null = null;
  private loopOn = false;
  private loopFrom = 0;
  private loopTo = 0;
  constructor(context: AudioContextShim) {
    super(context, KIND.bufferSource);
    this.playbackRate = new AudioParamShim(this.id, 0, 1);
    this.detune = new AudioParamShim(this.id, 1, 0);
  }
  get buffer(): AudioBufferShim | null {
    return this.buf;
  }
  set buffer(b: AudioBufferShim | null) {
    this.buf = b;
    if (b) b.upload();
    emit(OP.setBuffer, this.id, b ? b.id : -1);
  }
  get loop(): boolean {
    return this.loopOn;
  }
  set loop(v: boolean) {
    this.loopOn = v;
    emit(OP.prop, this.id, 0, v ? 1 : 0);
  }
  get loopStart(): number {
    return this.loopFrom;
  }
  set loopStart(v: number) {
    this.loopFrom = v;
    emit(OP.prop, this.id, 1, v);
  }
  get loopEnd(): number {
    return this.loopTo;
  }
  set loopEnd(v: number) {
    this.loopTo = v;
    emit(OP.prop, this.id, 2, v);
  }
}

const WAVES: Record<string, number> = { sine: 0, square: 1, sawtooth: 2, triangle: 3 };
class OscillatorShim extends AudioScheduledSourceShim {
  readonly frequency: AudioParamShim;
  readonly detune: AudioParamShim;
  private wave = "sine";
  constructor(context: AudioContextShim) {
    super(context, KIND.oscillator);
    this.frequency = new AudioParamShim(this.id, 0, 440);
    this.detune = new AudioParamShim(this.id, 1, 0);
  }
  get type(): string {
    return this.wave;
  }
  set type(v: string) {
    this.wave = v;
    emit(OP.prop, this.id, 3, WAVES[v] ?? 0);
  }
}

const FILTERS: Record<string, number> = { lowpass: 0, highpass: 1, bandpass: 2 };
class BiquadShim extends AudioNodeShim {
  readonly frequency: AudioParamShim;
  readonly Q: AudioParamShim;
  readonly gain: AudioParamShim;
  readonly detune: AudioParamShim;
  private kind = "lowpass";
  constructor(context: AudioContextShim) {
    super(context, KIND.biquad);
    this.frequency = new AudioParamShim(this.id, 0, 350);
    this.Q = new AudioParamShim(this.id, 1, 1);
    this.gain = new AudioParamShim(this.id, 2, 0);
    this.detune = new AudioParamShim(this.id, 3, 0);
  }
  get type(): string {
    return this.kind;
  }
  set type(v: string) {
    if (!(v in FILTERS)) print(`[audio] biquad type ${v} not rendered (as lowpass)`);
    this.kind = v;
    emit(OP.prop, this.id, 3, FILTERS[v] ?? 0);
  }
}

class StereoPannerShim extends AudioNodeShim {
  readonly pan: AudioParamShim;
  constructor(context: AudioContextShim) {
    super(context, KIND.panner);
    this.pan = new AudioParamShim(this.id, 0, 0, -1, 1);
  }
}

class CompressorShim extends AudioNodeShim {
  readonly threshold: AudioParamShim;
  readonly knee: AudioParamShim;
  readonly ratio: AudioParamShim;
  readonly attack: AudioParamShim;
  readonly release: AudioParamShim;
  readonly reduction = 0;
  constructor(context: AudioContextShim) {
    super(context, KIND.compressor);
    this.threshold = new AudioParamShim(this.id, 0, -24);
    this.knee = new AudioParamShim(this.id, 1, 30);
    this.ratio = new AudioParamShim(this.id, 2, 12);
    this.attack = new AudioParamShim(this.id, 3, 0.003);
    this.release = new AudioParamShim(this.id, 4, 0.25);
  }
}

/** A JS-side view of a decoded file's first samples whose `length` is the whole sound's, so
 * sampleBank's trimLeadingSilence can scan its head and slice it without the body coming over. */
class HeadArray extends Float32Array {
  full = 0;
  owner: AudioBufferShim | null = null;
  override get length(): number {
    return this.full;
  }
  override subarray(begin = 0, end?: number): Float32Array {
    const slice = new SliceRef();
    slice.owner = this.owner;
    slice.begin = begin;
    slice.end = end ?? this.full;
    return slice as unknown as Float32Array;
  }
}
class SliceRef {
  owner: AudioBufferShim | null = null;
  begin = 0;
  end = 0;
  get length(): number {
    return this.end - this.begin;
  }
}

export class AudioBufferShim {
  readonly id: number;
  private channels: Float32Array[] | null = null;
  private uploaded = false;
  /** Set when decoded natively from a file (its samples live there). */
  native = false;
  private sliced = false;
  constructor(
    readonly numberOfChannels: number,
    readonly length: number,
    readonly sampleRate: number,
    id?: number
  ) {
    this.id = id ?? nextBuffer++;
    bufferRegistry?.register(this, this.id);
  }
  get duration(): number {
    return this.length / this.sampleRate;
  }
  getChannelData(channel: number): Float32Array {
    if (this.native) {
      // Only the head (trimLeadingSilence): ~60 ms is all it reads.
      const n = Math.min(this.length, Math.ceil(this.sampleRate * 0.07) + 2);
      const head = __audioHead(this.id, n);
      const view = new HeadArray(n);
      view.set(head.subarray(0, n));
      view.full = this.length;
      view.owner = this;
      return view;
    }
    if (!this.channels) this.channels = Array.from({ length: this.numberOfChannels }, () => new Float32Array(this.length));
    this.uploaded = false;
    return this.channels[channel];
  }
  copyToChannel(source: Float32Array, channel: number, start = 0): void {
    const ref = source as unknown as SliceRef;
    if (ref instanceof SliceRef && ref.owner && channel === 0 && start === 0) {
      emit(OP.bufferSlice, this.id, ref.owner.id, ref.begin, ref.end - ref.begin);
      this.sliced = true;
      this.uploaded = true;
      return;
    }
    this.getChannelData(channel).set(source.subarray(0, this.length - start), start);
  }
  copyFromChannel(dest: Float32Array, channel: number, start = 0): void {
    if (this.native) return;
    dest.set(this.getChannelData(channel).subarray(start, start + dest.length));
  }
  /** @internal: its samples to the mixer (once, before the first source plays it). */
  upload(): void {
    if (this.native || this.sliced || this.uploaded) return;
    this.uploaded = true;
    const planes = this.channels ?? Array.from({ length: this.numberOfChannels }, () => new Float32Array(this.length));
    const at = dataLength;
    for (const p of planes) {
      data.push(p);
      dataLength += p.length;
    }
    emit(OP.bufferData, this.id, this.numberOfChannels, this.length, this.sampleRate, at);
  }
}

/** What fetch() of a bundled sound gives decodeAudioData: the file's path, not its bytes. */
export class FileRef {
  constructor(readonly path: string) {}
  get byteLength(): number {
    return 0;
  }
  slice(): FileRef {
    return this;
  }
}

interface PendingDecode {
  id: number;
  buffer: AudioBufferShim | null;
  resolve: (b: AudioBufferShim) => void;
  reject: (e: Error) => void;
}
const decoding: PendingDecode[] = [];

export class AudioContextShim {
  readonly sampleRate = 44100;
  readonly destination: AudioNodeShim;
  readonly baseLatency = LEAD;
  readonly outputLatency = 0;
  state: "running" | "suspended" | "closed" = "running";
  onstatechange: (() => void) | null = null;
  readonly listener = {};
  constructor(_options?: unknown) {
    this.destination = new AudioNodeShim(this, KIND.destination, 0);
  }
  get currentTime(): number {
    return audioNow();
  }
  createGain(): GainNodeShim {
    return new GainNodeShim(this);
  }
  createBufferSource(): AudioBufferSourceShim {
    return new AudioBufferSourceShim(this);
  }
  createOscillator(): OscillatorShim {
    return new OscillatorShim(this);
  }
  createBiquadFilter(): BiquadShim {
    return new BiquadShim(this);
  }
  createStereoPanner(): StereoPannerShim {
    return new StereoPannerShim(this);
  }
  createDynamicsCompressor(): CompressorShim {
    return new CompressorShim(this);
  }
  createBuffer(channels: number, length: number, rate: number): AudioBufferShim {
    return new AudioBufferShim(channels, Math.max(1, Math.floor(length)), rate);
  }
  decodeAudioData(
    file: unknown,
    success?: (b: AudioBufferShim) => void,
    failure?: (e: Error) => void
  ): Promise<AudioBufferShim> {
    const promise = new Promise<AudioBufferShim>((resolve, reject) => {
      if (!(file instanceof FileRef)) {
        reject(new Error("EncodingError: only bundled files decode here"));
        return;
      }
      const id = nextBuffer++;
      __audioDecode(file.path, id);
      decoding.push({ id, buffer: null, resolve, reject });
    });
    if (success || failure) promise.then(success, failure);
    return promise;
  }
  resume(): Promise<void> {
    this.state = "running";
    return Promise.resolve();
  }
  suspend(): Promise<void> {
    this.state = "suspended";
    return Promise.resolve();
  }
  close(): Promise<void> {
    this.state = "closed";
    return Promise.resolve();
  }
  addEventListener(): void {}
  removeEventListener(): void {}
}

// --- Timers and the rest of the browser the sound code reaches for ---------------------------------

function reportError(error: unknown): void {
  const e = error as { message?: string; stack?: string };
  print(`[audio] error: ${e?.message ?? String(error)}\n${e?.stack ?? ""}`);
}

type Listener = (event: { type: string }) => void;

const windowListeners = new Map<string, Set<Listener>>();

/** Installs the classes and the browser bits as globals (once, before the sound code is first used). */
export function installWebAudio(): void {
  const g = globalThis as Record<string, unknown>;
  g.AudioContext = AudioContextShim;
  g.webkitAudioContext = AudioContextShim;
  g.AudioBuffer = AudioBufferShim;
  // (The timers are polyfills.ts's, installed before anything loads.)
  const fetchFile = (url: string): Promise<unknown> => {
    const path = audioPath(String(url));
    return Promise.resolve({
      ok: path !== null,
      status: path !== null ? 200 : 404,
      arrayBuffer: () => (path ? Promise.resolve(new FileRef(path)) : Promise.reject(new Error("not bundled")))
    });
  };
  // The sound code's window and navigator (tools/sim/build.mjs points it at these).
  const win: Record<string, unknown> = {};
  win.addEventListener = (type: string, listener: Listener, options?: { signal?: SignalShim }) => {
    if (options?.signal?.aborted) return;
    let set = windowListeners.get(type);
    if (!set) windowListeners.set(type, (set = new Set()));
    set.add(listener);
    options?.signal?.onAbort(() => windowListeners.get(type)?.delete(listener));
  };
  win.removeEventListener = (type: string, listener: Listener) => {
    windowListeners.get(type)?.delete(listener);
  };
  win.dispatchEvent = (event: { type: string }) => {
    for (const l of [...(windowListeners.get(event.type) ?? [])]) l(event);
    return true;
  };
  for (const key of ["setTimeout", "clearTimeout", "setInterval", "clearInterval", "requestIdleCallback", "cancelIdleCallback"]) {
    win[key] = g[key];
  }
  win.fetch = fetchFile;
  g.__audioWindow = win;
  g.__audioNavigator = {};
  if (typeof g.Event !== "function") {
    g.Event = class {
      constructor(readonly type: string) {}
    };
  }
}

/** The tap that unlocks audio in a browser (the AudioManager waits for one). */
export function dispatchWindow(type: string): void {
  for (const l of [...(windowListeners.get(type) ?? [])]) l({ type });
}

/** "/assets/audio/sfx/x.m4a" (publicUrl) -> the game's copy, "res://assets/audio/sfx/x.m4a". */
function audioPath(url: string): string | null {
  const at = url.indexOf("assets/audio/");
  return at >= 0 ? `res://${url.slice(at)}` : null;
}

/**
 * Once a frame, on the thread that runs the JavaScript: due timers run, finished decodes resolve,
 * ended sources fire onended, and the frame's commands go to the mixer.
 */
export function audioPump(): void {
  const now = clock();
  runTimers();
  // Decodes.
  for (let i = decoding.length - 1; i >= 0; i--) {
    const d = decoding[i];
    const info = __audioInfo(d.id);
    if (info[0] === 0) continue;
    decoding.splice(i, 1);
    if (info[0] === 2) {
      commands.push(OP.bufferFree, d.id);
      d.reject(new Error("EncodingError"));
      continue;
    }
    const buffer = new AudioBufferShim(info[2], info[1], info[3], d.id);
    buffer.native = true;
    d.resolve(buffer);
  }
  // Ended sources.
  if (typeof __audioEnded === "function") {
    for (const id of __audioEnded()) {
      const node = live.get(id);
      if (!node) continue;
      live.delete(id);
      node.fireEnded();
    }
  }
  flushAudio();
}

/** Dev: the commands not yet sent, as text (opcode names), for tracing one sound. */
export function peekCommands(): string {
  const names = Object.fromEntries(Object.entries(OP).map(([k, v]) => [v, k]));
  const len: Record<number, number> = { 1: 3, 2: 4, 3: 4, 4: 7, 5: 4, 6: 4, 7: 5, 8: 3, 9: 3, 10: 4, 11: 3, 12: 6, 13: 5, 14: 2, 15: 2 };
  const out: string[] = [];
  for (let i = 0; i < commands.length; ) {
    const op = commands[i];
    const n = len[op] ?? 1;
    out.push(`${names[op]} ${commands.slice(i + 1, i + n).map((v) => +v.toFixed(4)).join(" ")}`);
    i += n;
  }
  return out.join("\n");
}

export function flushAudio(): void {
  if (commands.length === 0 || typeof __audioSubmit !== "function") return;
  const all = new Float32Array(dataLength);
  let at = 0;
  for (const p of data) {
    all.set(p, at);
    at += p.length;
  }
  __audioSubmit(new Float64Array(commands), strings, all);
  commands = [];
  strings = [];
  data = [];
  dataLength = 0;
}

export function audioShimStats(): { live: number; timers: number; decoding: number } {
  return { live: live.size, timers: timerCount(), decoding: decoding.length };
}
