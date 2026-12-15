// The same sounds, at the same times, played by the live AudioManager in two places: Chrome's Web
// Audio (tools/audio/probe-web.ts, an OfflineAudioContext) and the native mixer (tools/sim/app.ts
// audioProbe -> webaudio.ts). tools/audio/compare.py compares the two recordings.
import type { AudioManager } from "../../upstream/src/audio/audioManager";
import type { SimEvent } from "../../upstream/src/simulation/events";
import type { FootstepSound } from "../../upstream/src/audio/footstepSounds";

type Listener = Parameters<AudioManager["handleEvents"]>[1];

const here = { x: 0, z: 0 };
const ME = "p0";
const listener: Listener = {
  playerId: ME,
  position: here,
  isTeammate: () => false,
  coverKind: () => undefined,
  impactMaterial: () => undefined
} as Listener;

function events(audio: AudioManager, list: SimEvent[]): void {
  audio.handleEvents(list, listener);
}

/** [time (s), what, play]: spaced so each sound can be looked at alone. */
export const PROBE: Array<[number, string, (audio: AudioManager) => void]> = [
  [0.2, "shot ranger", (a) => events(a, [{ type: "weaponFired", actorId: ME, weapon: "ranger", position: here } as SimEvent])],
  [1.0, "shot sidearm far", (a) => events(a, [{ type: "weaponFired", actorId: "b1", weapon: "sidearm", position: { x: 14, z: 6 } } as SimEvent])],
  [1.8, "explosion", (a) => events(a, [{ type: "projectileImpact", ownerId: "b1", position: { x: 4, z: 2 }, direction: { x: 1, z: 0 }, splashRadius: 4, surface: "ground" } as unknown as SimEvent])],
  [3.2, "empty fire", (a) => events(a, [{ type: "emptyFire", actorId: ME, weapon: "ranger" } as SimEvent])],
  [3.6, "reload", (a) => events(a, [{ type: "reloadStarted", actorId: ME, weapon: "ranger" } as SimEvent])],
  [4.4, "ui click", (a) => a.playUiClick()],
  [4.8, "ui open", (a) => a.playUi("open")],
  [5.2, "ui toggle", (a) => a.playUi("toggle-on")],
  [5.6, "xp tick", (a) => a.playResultSound("xp-tick", 0.5)],
  [6.0, "level up", (a) => a.playResultSound("level-up", 1)],
  [7.2, "title win", (a) => a.playResultSound("title-win", 0)],
  [8.6, "medal", (a) => a.playResultSound("medal", 0)],
  [9.4, "canopy open", (a) => a.playCanopyOpen()],
  [10.4, "storm scan", (a) => a.playStormScan(true)],
  [12.0, "emote thunder", (a) => a.playEmoteCue("thunder", 1)],
  [13.2, "emote zap", (a) => a.playEmoteCue("zap", 1)],
  [14.0, "emote strum", (a) => a.playEmoteCue("strum", 1)],
  [15.0, "footstep grass", (a) => a.playFootstep({ x: 0, z: 0, strength: 1, surface: "grass", isPlayer: true } as FootstepSound, listener)],
  [15.4, "footstep sand", (a) => a.playFootstep({ x: 0, z: 0, strength: 1, surface: "sand", isPlayer: true } as FootstepSound, listener)],
  [15.8, "reload out", (a) => a.playReloadCue("out", "ranger")],
  [16.4, "reload in", (a) => a.playReloadCue("in", "ranger")],
  [17.0, "wind on", (a) => a.setWind(1)],
  [18.5, "wind off", (a) => a.setWind(0)],
  [19.5, "beach on", (a) => a.setAmbience(1)],
  [22.0, "beach off", (a) => a.setAmbience(0)]
];
export const PROBE_SECONDS = 23.5;

/** Before the probe: what loads on first use (the beach's recorded bed) is loaded now. */
export function probeWarm(audio: AudioManager): void {
  audio.setAmbience(1);
  audio.setAmbience(0);
  // The wind's module loads on first use (import("./ambience")): loaded now, its bed made and stopped.
  audio.setWind(1);
  audio.setWind(0);
}

/** Math.random, seeded the same on both sides (variants, noise beds). */
export function seedRandom(seed = 12345): void {
  let s = seed >>> 0;
  Math.random = () => {
    s = (s + 0x6d2b79f5) >>> 0;
    let t = s;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
