// Browser side of tools/sim/audioProbe.ts: the live AudioManager on an OfflineAudioContext whose
// clock the probe sets (so each sound is scheduled at its probe time), rendered to samples.
import { AudioManager } from "../../upstream/src/audio/audioManager";
import { PROBE, PROBE_SECONDS, probeWarm, seedRandom } from "../sim/audioProbe";

const RATE = 44100;
let probeTime = 0;
let offline: OfflineAudioContext | null = null;

class ProbeContext extends OfflineAudioContext {
  constructor() {
    super(2, Math.ceil(PROBE_SECONDS * RATE), RATE);
    offline = this;
  }
  override get state(): AudioContextState {
    return "running";
  }
  override resume(): Promise<void> {
    return Promise.resolve();
  }
  override suspend(): Promise<void> {
    return Promise.resolve();
  }
}

// start()/stop() with 0 or a past time mean "now": the probe's now, not the offline render's 0.
for (const proto of [AudioScheduledSourceNode.prototype]) {
  const start = proto.start;
  const stop = proto.stop;
  proto.start = function (this: AudioScheduledSourceNode, when = 0, ...rest: number[]) {
    return (start as (...a: number[]) => void).call(this, Math.max(when, probeTime), ...rest);
  } as typeof proto.start;
  proto.stop = function (this: AudioScheduledSourceNode, when = 0) {
    return stop.call(this, Math.max(when, probeTime));
  };
}

declare global {
  interface Window {
    runProbe(): Promise<{ left: string; right: string; names: string[] }>;
  }
}

function b64(f: Float32Array): string {
  const bytes = new Uint8Array(f.buffer, f.byteOffset, f.byteLength);
  let s = "";
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(s);
}

window.runProbe = async () => {
  seedRandom();
  (window as unknown as { AudioContext: unknown }).AudioContext = ProbeContext;
  const audio = new AudioManager();
  audio.setSfxEnabled(true, 1);
  audio.setMusicEnabled(false, 1);
  audio.setAmbience(0);
  window.dispatchEvent(new Event("pointerdown"));
  probeWarm(audio);
  // Every sample decoded (SampleBank loads all in the background), the noise beds filled.
  await new Promise((r) => setTimeout(r, 6000));
  seedRandom(777);
  // Rendered up to each sound's time, then it plays (the voice pool reuses voices as in a game).
  const ctx = offline!;
  const played: string[] = [];
  for (const [t, , play] of PROBE) {
    void OfflineAudioContext.prototype.suspend.call(ctx, t).then(() => {
      probeTime = t;
      try {
        play(audio);
        played.push(`${t}@${ctx.currentTime.toFixed(3)}`);
      } catch (e) {
        console.log("play failed " + t + " " + String(e));
      }
      void OfflineAudioContext.prototype.resume.call(ctx);
    });
  }
  const rendered = await ctx.startRendering();
  console.log("stats " + JSON.stringify(audio.getStats()) + " played " + played.join(","));
  return { left: b64(rendered.getChannelData(0)), right: b64(rendered.getChannelData(1)), names: PROBE.map((p) => `${p[0]} ${p[1]}`) };
};
