/**
 * Dance effects (live rendering/effects/emoteFx.ts EmoteEffects), run on the worker thread as the
 * renderer runs them (renderer.driveEmoteFx): the dancers drawn this frame, your own always, others
 * nearest first up to EMOTE_FX_DANCERS. A dance's cue sounds and the coins' clinks come from here
 * (EmoteEffects.onSound -> gameController renderer.onEmoteSound -> audio.playEmoteCue).
 */
import * as THREE from "three";
import { SceneMirror } from "./mirror";
import { EmoteEffects } from "../../upstream/src/rendering/effects/emoteFx";
import type { QualityTier } from "../../upstream/src/rendering/qualityProfiles";
import type { GameState } from "../../upstream/src/simulation/state";
import { getPlayer } from "../../upstream/src/simulation/state";
import { actorsDancers, mateDancers } from "./actors";
import { audioEmoteCue } from "./audio";
import type { DanceId } from "../../upstream/src/data/emotes";
import { isCoinSound } from "../../upstream/src/data/emoteSounds";
import { DANCES } from "../../upstream/src/rendering/characters/characterDances";

/** renderer.ts EMOTE_FX_DANCERS. */
const EMOTE_FX_DANCERS = 6;

let fx: EmoteEffects | null = null;
const near: number[] = [];

/**
 * Names what Godot draws its own way (scene_mirror.gd / three_import.gd): the two point batches as "emote"
 * particles (each point's size, tint and atlas cell), the ground batches (rings, auras) and the coins by name.
 * EmoteEffects adds them in this order: auras, rings, coins, solid points, glowing points.
 */
function tag(effects: EmoteEffects): void {
  const [auras, rings, coins, solid, glow] = effects.group.children;
  if (!(auras as THREE.InstancedMesh).isInstancedMesh || !(rings as THREE.InstancedMesh).isInstancedMesh || !(solid as THREE.Points).isPoints || !(glow as THREE.Points).isPoints) {
    throw new Error("emoteFx.ts: EmoteEffects' group changed; see tag()");
  }
  auras.name = "emote-aura";
  rings.name = "emote-ring";
  coins.name = "emote-coins";
  solid.userData.particles = "emote";
  glow.userData.particles = "emote";
}

/** Live sizes its points by the camera's fov alone (emoteFx update: uScale), so a zoomed camera draws them 1/zoom as big. */
function scalePoints(effects: EmoteEffects, camera: THREE.Camera): void {
  const zoom = (camera as THREE.PerspectiveCamera).zoom || 1;
  for (const node of effects.group.children) if (node.userData.particles === "emote") node.userData.pointScale = 1 / zoom;
}

function ensure(tier: QualityTier, parent: THREE.Object3D): EmoteEffects {
  if (!fx) {
    fx = new EmoteEffects(parent, tier);
    tag(fx);
    fx.onSound = (sound, x, z, own, gain, timing) => audioEmoteCue(sound, x, z, own, gain, timing);
  }
  return fx;
}

/** The effects' group (to be mirrored for Godot), or null before anyone danced. */
export function emoteFxGroup(): THREE.Group | null {
  return fx?.group ?? null;
}

export function emoteFxTier(tier: QualityTier): void {
  fx?.setTier(tier);
}

/** renderer.driveEmoteFx, after the actors were posed (actorsAnimate) at `time` (their animation clock). */
/** `parent`: the mirrored world (view.ts), where Godot finds the effects. */
export function emoteFxMatch(state: GameState, time: number, dt: number, camera: THREE.Camera, viewportHeight: number, tier: QualityTier, parent: THREE.Object3D): void {
  const dancers = actorsDancers();
  // (renderer.loadEmoteFx: loaded the first time anyone dances.)
  if (!fx && dancers.length === 0) return;
  const effects = ensure(tier, parent);
  const player = getPlayer(state);
  near.length = 0;
  for (const d of dancers) {
    if (d.actor !== player) near.push(Math.hypot(d.actor.position.x - player.position.x, d.actor.position.z - player.position.z));
  }
  near.sort((a, b) => a - b);
  const cutoff = near.length > EMOTE_FX_DANCERS ? near[EMOTE_FX_DANCERS - 1] : Number.POSITIVE_INFINITY;
  effects.beginFrame();
  for (const { actor, record, dance } of dancers) {
    const own = actor === player;
    const emit = own || Math.hypot(actor.position.x - player.position.x, actor.position.z - player.position.z) <= cutoff;
    effects.drive(actor.id, record as unknown as Parameters<EmoteEffects["drive"]>[1], dance, time, emit, own);
  }
  effects.endFrame();
  effects.update(dt, camera, viewportHeight);
  scalePoints(effects, camera);
}

/** renderer.rebuildWorld: a new match starts with none. */
export function emoteFxReset(): void {
  fx?.clear();
  // The lobby is freed before a match is built (app.gd): its stage's effects go too.
  emoteFxStageReset();
}

/** Particles alive (tests, perf log). */
export function emoteFxActive(): number {
  return fx?.active ?? 0;
}

// --- The lobby stage (characterStage.ts: its own EmoteEffects, "high", the hero as "stage") ---------

let stage: EmoteEffects | null = null;
const stageHolder = new THREE.Group();
const stageCamera = new THREE.PerspectiveCamera(30, 2, 0.1, 100);
let stageDance: { id: DanceId; start: number; loop?: boolean } | null = null;
let stageLast = Number.NaN;
/** Where a teammate stands, for the moment its dance's anchors are read (emoteFxStage). */
const matePlace = new THREE.Group();
matePlace.matrixAutoUpdate = false;

/**
 * The lobby hero, each frame after its pose (actors.ts lobbyPose). Sounds as characterStage.loadEmoteFx: a
 * dance's cues when it plays once (a looping preview has its music instead); the hero's coins always.
 */
export function emoteFxStage(rig: unknown, dance: { id: DanceId; start: number; loop?: boolean } | null, time: number): void {
  const dancingMates = mateDancers(time);
  if (!stage && !dance && dancingMates.length === 0) return;
  ensureStage();
  stageDance = dance;
  const dt = Number.isNaN(stageLast) ? 0 : Math.max(0, Math.min(0.1, time - stageLast));
  stageLast = time;
  stage!.beginFrame();
  stage!.drive("stage", rig as Parameters<EmoteEffects["drive"]>[1], dance, time, true, true);
  // The teammates beside the hero (characterStage: drive(`mate${index}`, rig, dance, time, true)), each put
  // where it stands for the moment its anchors are read.
  for (const mate of dancingMates) {
    matePlace.matrix.copy(mate.place);
    matePlace.matrixWorldNeedsUpdate = true;
    const parent = mate.rig.root.parent;
    matePlace.add(mate.rig.root);
    matePlace.updateMatrixWorld(true);
    stage!.drive(`mate${mate.index}`, mate.rig as Parameters<EmoteEffects["drive"]>[1], mate.dance, mate.time, true);
    matePlace.remove(mate.rig.root);
    parent?.add(mate.rig.root);
    mate.rig.root.updateMatrixWorld(true);
  }
  stage!.endFrame();
  stage!.update(dt, stageCamera, 390);
}

function ensureStage(): void {
  if (!stage) {
    stage = new EmoteEffects(stageHolder, "high");
    tag(stage);
    stage.onSound = (sound, _x, _z, own, gain, timing) => {
      if ((own && isCoinSound(sound)) || (stageDance && !stageDance.loop)) audioEmoteCue(sound, 0, 0, true, gain, timing);
    };
  }
}

/**
 * The stage's effects for Godot (lobby_view.gd: a SceneMirror under the hero, whose root the stage rig's
 * is): their meshes, whole, each time the lobby is built; then each frame after the hero's pose.
 */
let stageMirror: SceneMirror | null = null;
export function emoteFxStageDescriptors(): string {
  ensureStage();
  stageMirror = new SceneMirror(stageHolder);
  return stageMirror.descriptors();
}

export function emoteFxStageFrame(pointScale = 1): Float32Array {
  // The stage's camera is framed on the hero's box with the canvas running on past it (characterStage
  // resize: setViewOffset), while uScale counts the whole canvas: its points are canvas / frame times bigger.
  if (stage) for (const node of stage.group.children) if (node.userData.particles === "emote") node.userData.pointScale = pointScale;
  return stageMirror ? stageMirror.frame() : new Float32Array(1);
}

// --- Menu dancers' own effects: the Inventory's preview ("preview"; live: the same characterStage moved there) and
// each dancing shop card ("card<slot>"; live shopTurntables: an EmoteEffects per table, tier medium, silent) ---

type Dance = { id: DanceId; start: number; loop?: boolean };
interface Own {
  fx: EmoteEffects;
  holder: THREE.Group;
  dance: Dance | null;
  last: number;
  mirror: SceneMirror | null;
}
const owns = new Map<string, Own>();

function own(key: string): Own {
  let o = owns.get(key);
  if (!o) {
    const holder = new THREE.Group();
    const fx = new EmoteEffects(holder, key === "preview" ? "high" : "medium");
    tag(fx);
    o = { fx, holder, dance: null, last: Number.NaN, mirror: null };
    const me = o;
    // The preview: a dance played once has its cues (a looping one its music), the dancer's coins always. Cards: silent.
    fx.onSound = (sound, _x, _z, mine, gain, timing) => {
      if (key === "preview" && ((mine && isCoinSound(sound)) || (me.dance && !me.dance.loop))) audioEmoteCue(sound, 0, 0, true, gain, timing);
    };
    owns.set(key, o);
  }
  return o;
}

/** A menu dancer, each frame after its pose (actors.ts previewPose, cardPose). Cards pass only while dancing (live). */
export function emoteFxOwn(key: string, rig: unknown, dance: Dance | null, time: number): void {
  if (!owns.has(key) && !dance) return;
  const o = own(key);
  o.dance = dance;
  const dt = Number.isNaN(o.last) ? 0 : Math.max(0, Math.min(0.1, time - o.last));
  o.last = time;
  o.fx.beginFrame();
  o.fx.drive(key === "preview" ? "stage" : "card", rig as Parameters<EmoteEffects["drive"]>[1], dance, time, true, key === "preview");
  o.fx.endFrame();
  o.fx.update(dt, stageCamera, 390);
}

/** Its effects for Godot (dance_fx_layer.gd: a SceneMirror beside the dancer), whole, once per dancer. */
export function emoteFxOwnDescriptors(key: string): string {
  const o = own(key);
  o.mirror = new SceneMirror(o.holder);
  return o.mirror.descriptors();
}

/** Each frame after the pose. Live frames these stages without a view offset: points as three sizes them. */
export function emoteFxOwnFrame(key: string): Float32Array {
  const o = owns.get(key);
  return o?.mirror ? o.mirror.frame() : new Float32Array(1);
}

/** Whether a dance draws anything (streams, an aura, cues with an effect): a dance of sounds only keeps no layer. */
export function danceDraws(id: DanceId): boolean {
  const def = DANCES[id];
  return Boolean(def && (def.streams?.length || def.aura || def.cues?.some((cue) => cue.fx)));
}

/** Dancing a dance that draws, or particles still in the air (the layer keeps drawing until they are gone). */
export function emoteFxOwnBusy(key: string): string {
  const o = owns.get(key);
  return o && ((o.dance && danceDraws(o.dance.id)) || o.fx.active > 0) ? "1" : "0";
}

/** A card left its dance act: live stops driving its effects (they stay where they were), so here they idle. */
export function emoteFxOwnIdle(key: string): void {
  const o = owns.get(key);
  if (o) o.dance = null;
}

/** The dancer went (the Inventory closed, the card was given another item): its effects with it. */
export function emoteFxOwnReset(key: string): void {
  const o = owns.get(key);
  if (!o) return;
  o.fx.clear();
  o.dance = null;
  o.last = Number.NaN;
  o.mirror = null;
}

/** The lobby went away (characterStage dispose): its effects with it. */
export function emoteFxStageReset(): void {
  stage?.clear();
  stageDance = null;
  stageLast = Number.NaN;
}
