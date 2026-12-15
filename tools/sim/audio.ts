// The live game's sound (upstream src/audio AudioManager), driven the way gameController drives it:
// shots and events every simulation step, wind and weather beds every frame, scene and ambience
// when the screen changes. Its Web Audio graph goes to the native mixer through webaudio.ts.
import { hapticTap } from "./haptics";
import type { EliminationLook } from "../../upstream/src/data/eliminationEffects";
import { audioPump, audioShimStats, dispatchWindow, installWebAudio, peekCommands } from "./webaudio";
import { AudioManager } from "../../upstream/src/audio/audioManager";
import { PROBE, PROBE_SECONDS, probeWarm, seedRandom } from "./audioProbe";
import { ShotTracker, coverAt, coverMaterial } from "../../upstream/src/audio/impactSounds";
import type { UiSound } from "../../upstream/src/audio/uiSound";
import type { CueSampleId } from "../../upstream/src/data/cueSamples";
import { playChestSound, type ChestSound } from "../../upstream/src/audio/chestSound";
import type { ResultSound } from "../../upstream/src/ui/screens/matchResults";
import type { WhatsNewSound } from "../../upstream/src/ui/components/whatsNewDialog";
import { SKYDIVE_SHOCK } from "../../upstream/src/rendering/systems/skydive";
import { DROP_TUNING } from "../../upstream/src/data/drop";
import type { GameState } from "../../upstream/src/simulation/state";
import type { SimEvent } from "../../upstream/src/simulation/events";
import type { DanceId } from "../../upstream/src/data/emotes";
import type { CueTiming, EmoteSound } from "../../upstream/src/data/emoteSounds";
import type { Actor } from "../../upstream/src/simulation/types";
import type { ActorRecord } from "../../upstream/src/rendering/types";
import type { FootstepSound } from "../../upstream/src/audio/footstepSounds";
import { footStepToWorld } from "../../upstream/src/rendering/meshes/actorAnimation";
import { groundSurfaceAt } from "../../upstream/src/simulation/surfaces";
import { MAP_LAYOUT, layoutOf } from "../../upstream/src/simulation/map";
import { isAirborne } from "../../upstream/src/simulation/state";
import { ReloadView, type ReloadTrack } from "../../upstream/src/rendering/systems/reloadView";
import { actorsEmoteOf, actorsEmoteStart } from "./actors";

let audio: AudioManager | null = null;
let shots = new ShotTracker();
let state: GameState | null = null;
let rush: (actor: Actor) => number = () => 0;
/** How deep in raging weather the player is (renderer.weatherPresence: the view's HazardView). */
let presence: () => number = () => 0;

function player(): Actor | null {
  return state?.actors.find((a) => a.isPlayer) ?? null;
}

const listener = {
  playerId: "",
  position: { x: 0, z: 0 },
  isTeammate: (actorId: string): boolean => {
    const me = player();
    if (!state || !me || me.team === undefined || actorId === me.id) return false;
    return state.actors.some((a) => a.id === actorId && a.team === me.team);
  },
  coverKind: (coverId: string) => state?.cover.find((c) => c.id === coverId)?.kind,
  impactMaterial: (x: number, z: number) => {
    const cover = state ? coverAt(state.cover, x, z) : undefined;
    return cover ? coverMaterial(cover) : undefined;
  }
};

/** Once: the manager, as the browser's first tap would unlock it. settings {sfx, sfxVolume, music, musicVolume}. */
export function audioInit(json: string): string {
  if (audio) return "";
  installWebAudio();
  const settings = JSON.parse(json || "{}");
  audio = new AudioManager();
  audio.setSfxEnabled(settings.sfx ?? true, settings.sfxVolume ?? 1);
  audio.setMusicEnabled(settings.music ?? true, settings.musicVolume ?? 1);
  dispatchWindow("pointerdown");
  audioPump();
  return "";
}

/** The screen changed (gameController.showScreen): home, landing, match, results. */
export function audioScreen(screen: string): string {
  if (!audio) return "";
  const matchActive = screen === "match";
  audio.setScene(matchActive ? "match" : "lobby");
  audio.setAmbience(screen === "home" ? 1 : screen === "match" || screen === "landing" ? 0 : 0.35);
  audio.setDancing(null);
  if (matchActive || screen === "landing" || screen === "results") audio.releaseDanceMusic();
  if (!matchActive) {
    audio.setWind(0);
    audio.setMatchAmbience(0, null, 0);
  }
  audioPump();
  return "";
}

/** A new match's state (app.ts matchStart), and the drop view's skydive rush. */
export function audioMatch(next: GameState | null, rushOf?: (actor: Actor) => number, presenceOf?: () => number): void {
  state = next;
  presence = presenceOf ?? (() => 0);
  reloads?.clear();
  shots = new ShotTracker();
  rush = rushOf ?? (() => 0);
}

/** After each simulation step (gameController.step). */
export function audioStep(s: GameState): void {
  const me = player();
  if (!audio || !me) return;
  listener.playerId = me.id;
  listener.position = me.position;
  audio.playShotSounds(shots.observe(s, me.id), listener);
  if (s.events.length > 0) audio.handleEvents(s.events, listener);
}

/**
 * Online, once a frame (gameController.onOnlineSnapshot / playOnlineEvents): the server's shots
 * when a snapshot came (`fresh`: its events), and every event (server and prediction) once.
 */
export function audioOnline(s: GameState, events: readonly SimEvent[], fresh: readonly SimEvent[] | null): void {
  const me = player();
  if (!audio || !me) return;
  listener.playerId = me.id;
  listener.position = me.position;
  if (fresh) audio.playShotSounds(shots.observe(s, me.id, fresh), listener);
  if (events.length > 0) audio.handleEvents(events, listener);
}

/** A kill's elimination effect: its sound where it plays (gameController: renderer.onEliminationSound). */
export function audioElimination(look: EliminationLook, x: number, z: number): void {
  const me = player();
  if (!audio || !me) return;
  listener.playerId = me.id;
  listener.position = me.position;
  audio.playEliminationEffect(look, x, z, listener);
}

/** A dance's cue or coin sound (gameController renderer.onEmoteSound): your own at full level, others' placed. */
export function audioEmoteCue(sound: EmoteSound, x: number, z: number, own: boolean, gain = 1, timing?: CueTiming): void {
  if (!audio) return;
  if (own) {
    audio.playEmoteCue(sound, gain, undefined, undefined, timing);
    return;
  }
  const me = player();
  if (!me) return;
  listener.playerId = me.id;
  listener.position = me.position;
  emoteAt.x = x;
  emoteAt.z = z;
  audio.playEmoteCue(sound, gain, emoteAt, listener, timing);
}
const emoteAt = { x: 0, z: 0 };

/** The lobby hero's dance (CharacterStage.onDanceMusic): the music turns into its beat, or back. */
export function audioLobbyDance(id: DanceId | null, start: number, loop = false): void {
  audio?.setDancing(id, start, loop);
}

/** Every rendered frame of a match (gameController.renderFrame's sound part). */
export function audioMatchFrame(): void {
  const me = player();
  if (!audio || !state || !me) return;
  // Dancing turns the music into a beat (gameController.renderFrame).
  // (Once the dance has been posed and has its start: no restart between the press and the pose.)
  const danceStart = actorsEmoteStart(me.id);
  audio.setDancing(danceStart ? actorsEmoteOf(me.id) : null, danceStart);
  const drop = me.drop;
  const r = rush(me);
  const aloft = drop !== undefined && drop.touchdown === 0;
  audio.setWind(
    aloft
      ? drop.airTime < SKYDIVE_SHOCK
        ? Math.max(0.35 + 0.65 * Math.min(1, drop.altitude / DROP_TUNING.flight.startAltitude), r)
        : Math.max(r, 0.08)
      : 0
  );
  audio.setMatchAmbience(aloft ? 0 : 1, state.climate?.kind ?? null, presence());
}

const stepAt = { x: 0, z: 0, yaw: 0 };
const counts = { feet: 0, reloadCues: 0, canopy: 0, stormSweeps: 0, rustles: 0 };
const footstep: FootstepSound = { x: 0, z: 0, strength: 0, surface: "grass", isPlayer: false } as FootstepSound;

/** An actor was just posed (renderer.landFeet): a footstep for each foot that landed. */
export function audioFeet(actor: Actor, record: ActorRecord): void {
  if (!audio || !state || isAirborne(actor) || state.soccer) return;
  const me = player();
  if (!me) return;
  const anim = record.anim;
  if (anim.stepCount === 0) return;
  const layout = layoutOf(state) !== MAP_LAYOUT ? layoutOf(state) : MAP_LAYOUT;
  listener.playerId = me.id;
  listener.position = me.position;
  for (let index = 0; index < anim.stepCount; index += 1) {
    const at = footStepToWorld(record, anim.steps[index], stepAt);
    footstep.x = at.x;
    footstep.z = at.z;
    footstep.strength = anim.steps[index].strength;
    footstep.surface = groundSurfaceAt(at, layout);
    footstep.isPlayer = actor.isPlayer;
    audio.playFootstep(footstep, listener);
    counts.feet += 1;
  }
}

/** A bush rustles (renderer.playRustle): a soft, full-strength grass step at the bush. */
export function audioRustle(sound: { x: number; z: number; isPlayer: boolean }): void {
  const me = player();
  if (!audio || !me) return;
  footstep.x = sound.x;
  footstep.z = sound.z;
  footstep.strength = 1;
  footstep.surface = "grass";
  footstep.isPlayer = sound.isPlayer;
  listener.playerId = me.id;
  listener.position = me.position;
  audio.playFootstep(footstep, listener);
  counts.rustles += 1;
}

// Reloads as the match draws them (renderer: ActorRenderer's ReloadView, whose onCue gameController
// plays): the sound cues in step with the animation here; the poses, the magazines that drop and what
// the off hand carries in actors.ts and view.ts.
export const reloads = new ReloadView();
const reloadAt = { x: 0, z: 0 };
reloads.onCue = (cue, weapon, x, z, own) => {
  // A light tap in the hand as the fresh magazine seats.
  if (own && cue === "in") hapticTap();
  if (!audio) return;
  counts.reloadCues += 1;
  if (own) {
    audio.playReloadCue(cue, weapon);
    return;
  }
  const me = player();
  if (!me) return;
  listener.playerId = me.id;
  listener.position = me.position;
  reloadAt.x = x;
  reloadAt.z = z;
  audio.playReloadCue(cue, weapon, reloadAt, listener);
};

/** Start of a frame's actors (ActorRenderer.update): timers of an online match come from snapshots. */
export function audioFrame(time: number): void {
  reloads.begin(time, state?.mode === "online");
}

/** Every actor on its feet, drawn or not (a nearby reload is heard): its reload, or null. */
export function audioActor(actor: Actor, record: ActorRecord, time: number): ReloadTrack | null {
  if (!state || state.soccer || isAirborne(actor)) return null;
  return reloads.track(actor, record, time, actor.isPlayer);
}

/** The storm's scan line passing over the player caught in it (gameController: renderer.onStormSweep). */
export function audioStormScan(rising: boolean): void {
  if (!audio) return;
  counts.stormSweeps += 1;
  audio.playStormScan(rising);
}

export function audioCanopy(open: boolean): void {
  if (!audio) return;
  counts.canopy += 1;
  if (open) audio.playCanopyOpen();
  else audio.playCanopyThrow();
}

/** Ranked's sounds: [the owner's recording or "", the stand-in]. */
const RANKED: Record<string, [string, string]> = {
  open: ["cue-ranked-open", "open"], tab: ["cue-ranked-tab", "tab"], fill: ["cue-ranked-bar", "tap"], podium: ["cue-ranked-podium", "tap"],
  switch: ["cue-ranked-switch", "tap"], locked: ["cue-ranked-locked", "deny"],
  chip: ["cue-ranked-chip", "seat"], count: ["cue-ranked-count", "seat"], gain: ["cue-ranked-gain", "reward"], loss: ["cue-ranked-loss", "unmark"],
  shield: ["cue-ranked-shield", "mark"], division: ["cue-ranked-up", "all-ready"], "division-down": ["cue-ranked-down", "unmark"],
  tension: ["", "seat"], remove: ["", "unmark"], board: ["", "new-item"], star: ["", "all-ready"], stripe: ["", "seat"], diamond: ["", "all-ready"],
  stamp: ["", "new-item"], top: ["", "new-item"], prize: ["", "new-item"], pick: ["", "new-item"], continue: ["", "tap"]
};

/** UI sounds (the menus are Godot's): "click", or a UiSound with its amount. */
export function audioUi(json: string): string {
  if (!audio) return "";
  const list = JSON.parse(json || "[]") as Array<[string, number]>;
  for (const [sound, amount] of list) {
    if (sound === "click") audio.playUiClick();
    // "chest:<sound>": the chest's sounds (chestSound.ts: the purchase reveal's build-up, the pass).
    else if (sound.startsWith("chest:")) playChestSound(sound.slice(6) as ChestSound, amount);
    // "ranked:<moment>": Ranked's recordings, or the menu sound that stands in (gameController RANKED_CUE, RANKED_SOUND).
    else if (sound.startsWith("ranked:")) {
      const [cue, stand] = RANKED[sound.slice(7)] ?? ["", "tap"];
      if (!cue || !audio.playRankedCue(cue as CueSampleId)) audio.playUi(stand as UiSound, amount);
    } else if (sound.startsWith("wn:")) {
      audio.playWhatsNew(sound.slice(3) as WhatsNewSound);
    } else audio.playUi(sound as UiSound, amount);
  }
  return "";
}

export function audioResult(sound: string, progress: number): void {
  audio?.playResultSound(sound as ResultSound, progress);
}

/** Settings > Audio (gameController.applySettings): a volume of 0 turns that part off. */
export function audioSettings(music: number, sfx: number): void {
  audio?.setSfxEnabled(sfx > 0, sfx);
  audio?.setMusicEnabled(music > 0, music);
}

export function audioBackgrounded(on: boolean): void {
  audio?.setBackgrounded(on);
}

/** Memory and voices, for the logs. */
export function audioStats(): string {
  if (!audio) return "{}";
  return JSON.stringify({ ...audio.getStats(), shim: audioShimStats(), ...counts });
}

export { audioPump };

/** tools/sim/audioProbe.ts on the native side: "init" (the manager, music off), then "play". */
export function audioProbe(stage: string): string {
  const g = globalThis as { __probeTime?: number };
  if (stage === "init") {
    g.__probeTime = 0;
    seedRandom();
    installWebAudio();
    audio = new AudioManager();
    audio.setSfxEnabled(true, 1);
    audio.setMusicEnabled(false, 1);
    audio.setAmbience(0);
    dispatchWindow("pointerdown");
    probeWarm(audio);
    audioPump();
    return JSON.stringify({ seconds: PROBE_SECONDS, sounds: PROBE.map((p) => [p[0], p[1]]) });
  }
  if (stage === "stats") return JSON.stringify({ stats: audio!.getStats(), shim: audioShimStats() });
  if (stage.startsWith("trace:")) {
    (globalThis as { __probeTrace?: number }).__probeTrace = Number(stage.slice(6));
    return "";
  }
  if (stage === "seed") {
    seedRandom(777);
    return "";
  }
  // "play:i": the i-th sound, at its time (the mixer has rendered exactly up to it).
  const [t, , play] = PROBE[Number(stage.slice(5))];
  g.__probeTime = t;
  play(audio!);
  if ((globalThis as { __probeTrace?: number }).__probeTrace === Number(stage.slice(5))) print(`[trace]\n${peekCommands()}`);
  audioPump();
  return JSON.stringify({ names: PROBE.map((p) => `${p[0]} ${p[1]}`), stats: audio!.getStats(), shim: audioShimStats() });
}
