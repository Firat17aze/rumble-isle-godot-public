/**
 * Character posing for the Godot app: the live game's own rig (buildCharacter) and animation
 * (animateActor -> animateRig) run here on three.js objects that are never drawn. Godot draws the
 * baked character meshes and copies the bone matrices this module writes each frame.
 *
 *   charRegister(json, bin)   one baked character (game/baked/characters/<id>.{json,bin})
 *   actorsAnimate(input)      input:  [time, then per actor: x, z, heading, altitude, on screen]
 *                             output: Float32Array, per actor (state.actors order):
 *                               [character index, visible, bone count, aloft (0 on the ground,
 *                                1 under the canopy, 2 in the skydive: no health bar), 12 x root (world, unscaled:
 *                                lifted, tipped and swung by the drop), 12 x bones (low LOD boneOrder),
 *                                12 x weapon socket, weapon visible, worn count, 12 x worn props (and for each:
 *                                what shows, see wornLook, and how far its blade is out),
 *                                face numbers (0, or 11 of faces.ts)]
 *   actorCharacters()         JSON [character id per actor] (after the first actorsAnimate)
 *
 * Bone, weapon and worn matrices are rig space (the actor root's own frame, unscaled): basis x, y,
 * z columns then origin.
 */
import * as THREE from "three";
import type { GameState, Actor } from "../../upstream/src/simulation/state";
import { WEAPONS } from "../../upstream/src/data/weapons";
import { getActiveWeaponId } from "../../upstream/src/simulation/systems/inventory";
import { CHARACTER_DESIGNS, CHARACTER_RENDER_TUNING, BOT_CHARACTER_DESIGNS, getCharacterDesignIndex, type CharacterDesign, type CharacterId } from "../../upstream/src/data/characters";
import { buildCharacter, type CharacterRig } from "../../upstream/src/rendering/characters/characterRig";
import type { CharacterAsset } from "../../upstream/src/rendering/characters/characterAssets";
import type { BoneName } from "../../upstream/src/rendering/characters/skeleton";
import { animateRig } from "../../upstream/src/rendering/characters/characterAnimation";
import { animateActor, jumperMotion, placeJumper, placeSkydiver, skydiveMotion } from "../../upstream/src/rendering/meshes/actorAnimation";
import type { JumperPose } from "../../upstream/src/rendering/systems/jumper";
import type { DivePose } from "../../upstream/src/rendering/systems/skydive";
import { stableIndex } from "../../upstream/src/rendering/palette";
import type { ActorRecord } from "../../upstream/src/rendering/types";
import { canEmote, distance, getPlayer } from "../../upstream/src/simulation/state";
import type { Cover } from "../../upstream/src/simulation/types";
import { coversNear } from "../../upstream/src/simulation/coverGrid";
import { canSeeActor, isConcealed } from "../../upstream/src/simulation/concealment";
import { CONCEALMENT_TUNING } from "../../upstream/src/data/concealment";
import { groundSpeedMultiplier, layoutOf } from "../../upstream/src/simulation/map";
import { WATER_LEVEL } from "../../upstream/src/rendering/meshes/terrainMesh";
import type { ReloadTrack, ReloadView } from "../../upstream/src/rendering/systems/reloadView";
import type { WeaponWork } from "../../upstream/src/rendering/characters/characterAnimation";
import { createWeaponWork } from "../../upstream/src/rendering/characters/reloadMotion";
import { buildWeaponModel, weaponMagazine } from "../../upstream/src/rendering/weapons/models";
import { bakedGun } from "./bundleBaked";
import { giveMeasures, type Measures } from "./characterMeasures";
import type { StormScan } from "../../upstream/src/rendering/systems/stormScan";
import { EMOTES, emoteFitsCharacter, type DanceId } from "../../upstream/src/data/emotes";
import { characterParts } from "./fxScene";
import { botBoardRank } from "../../upstream/src/rendering/characters/rankBoards";
import { rankDef } from "../../upstream/src/data/rankInsignia";
import type { PlayerRank } from "../../upstream/src/data/playerLook";
import { Face, FACE_FLOATS, matchFace, matchFaceGone, matchFacesReset } from "./faces";
import { fxStageAct } from "./fxStage";
import { danceDuration } from "../../upstream/src/rendering/characters/characterDances";

interface PackEntry {
  name: string;
  vertexCount: number;
  indexCount: number;
  attributes: Record<string, { offset: number; size: number }>;
  index: { offset: number } | null;
}
interface BakedCharacter {
  id: CharacterId;
  joints: Record<string, number[]>;
  digitJoints: Record<string, number[]> | null;
  height: number;
  body: CharacterAsset["body"];
  boneOrder: { low: BoneName[]; high: BoneName[] };
  material: { color: number; roughness: number; metalness: number; vertexColors: boolean };
  wornProps: Array<{ id: string; bone: BoneName; position: number[]; quaternion: number[]; geometry: string; blade: string | null }>;
  entries: PackEntry[];
}

const assets = new Map<string, CharacterAsset>();
const characterIndex = new Map<string, number>();
/** The live code's own lookup (characterAssets.getCharacterAsset; tools/sim/build.mjs). */
(globalThis as Record<string, unknown>).__characterAsset = (id: string): CharacterAsset | undefined => assets.get(id);

function geometryFrom(entry: PackEntry, bin: ArrayBuffer): THREE.BufferGeometry {
  const geometry = new THREE.BufferGeometry();
  for (const [name, attr] of Object.entries(entry.attributes)) {
    const data = new Float32Array(bin, attr.offset, entry.vertexCount * attr.size);
    if (name === "skinIndex") geometry.setAttribute(name, new THREE.BufferAttribute(Uint16Array.from(data), attr.size));
    else geometry.setAttribute(name, new THREE.BufferAttribute(data.slice(), attr.size));
  }
  if (entry.index) geometry.setIndex(new THREE.BufferAttribute(new Uint32Array(bin, entry.index.offset, entry.indexCount).slice(), 1));
  return geometry;
}

const vec = (a: number[]): THREE.Vector3 => new THREE.Vector3(a[0], a[1], a[2]);

/** Every character's measures, worked out ahead (characterMeasures.ts); Godot hands them over before the first one. */
let measured: Record<string, Measures | undefined> = {};
export function charMeasures(json: string): string {
  measured = JSON.parse(json) as typeof measured;
  return String(Object.keys(measured).length);
}

export function charRegister(json: string, bin: ArrayBuffer): string {
  const baked = JSON.parse(json) as BakedCharacter;
  const entry = (name: string): PackEntry => {
    const found = baked.entries.find((e) => e.name === name);
    if (!found) throw new Error(`${baked.id}: no ${name}`);
    return found;
  };
  const low = { geometry: geometryFrom(entry("low"), bin), boneOrder: baked.boneOrder.low };
  const material = new THREE.MeshStandardMaterial({ color: baked.material.color, roughness: baked.material.roughness, metalness: baked.material.metalness });
  const asset: CharacterAsset = {
    // Matches draw the low detail only: the high slot shares it (no second copy in memory).
    lods: { low, high: low },
    material,
    joints: Object.fromEntries(Object.entries(baked.joints).map(([k, v]) => [k, vec(v)])) as CharacterAsset["joints"],
    digitJoints: baked.digitJoints ? Object.fromEntries(Object.entries(baked.digitJoints).map(([k, v]) => [k, vec(v)])) : undefined,
    height: baked.height,
    body: baked.body,
    wornProps: baked.wornProps.map((p) => ({
      id: p.id,
      bone: p.bone,
      geometry: geometryFrom(entry(p.geometry), bin),
      blade: p.blade ? geometryFrom(entry(p.blade), bin) : undefined,
      position: vec(p.position),
      quaternion: new THREE.Quaternion(p.quaternion[0], p.quaternion[1], p.quaternion[2], p.quaternion[3])
    }))
  };
  assets.set(baked.id, asset);
  const m = measured[baked.id];
  if (m?.bytes === bin.byteLength) giveMeasures(baked.id, asset, m);
  // Where an effect wears this character (the fallen: elimFx.ts), Godot draws its own baked parts.
  characterParts.set(low.geometry, { character: baked.id, part: "body", index: 0 });
  asset.wornProps?.forEach((prop, index) => {
    characterParts.set(prop.geometry, { character: baked.id, part: "worn", index });
    if (prop.blade) characterParts.set(prop.blade, { character: baked.id, part: "blade", index });
  });
  characterIndex.set(baked.id, getCharacterDesignIndex(baked.id));
  return `${baked.id}: ${low.boneOrder.length} bones`;
}

/** The other humans of an online match and the characters they picked (ActorRenderer.setActorLooks). */
let humanCharacters: Record<string, string | undefined> = {};
export function setHumanCharacters(characters: Record<string, string | undefined>): void {
  humanCharacters = characters;
}
/** The player wears the selected character, another human the one they picked; bots a stable pick from the rest (meshes/actorMesh.ts). */
function designFor(actor: Actor, playerCharacterId: string): CharacterDesign {
  const playerIndex = getCharacterDesignIndex(playerCharacterId);
  if (actor.isPlayer) return CHARACTER_DESIGNS[playerIndex];
  const theirs = actor.zombie ? undefined : humanCharacters[actor.id];
  if (theirs) return CHARACTER_DESIGNS[getCharacterDesignIndex(theirs)];
  const others = BOT_CHARACTER_DESIGNS.filter((design) => design.id !== CHARACTER_DESIGNS[playerIndex].id);
  return others[stableIndex(actor.id, others.length)];
}

interface Posed {
  record: ActorRecord;
  rig: CharacterRig;
  bones: THREE.Object3D[];
  design: CharacterDesign;
  /** The gun whose magazine spot the weapon socket carries. */
  magazineOf?: string;
}

const posed = new Map<string, Posed>();
let playerCharacter = "rex";
let out = new Float32Array(0);

function makePosed(actor: Actor): Posed | null {
  let design = designFor(actor, playerCharacter);
  if (!assets.has(design.id)) {
    const fallback = [...assets.keys()][0];
    if (!fallback) return null;
    design = CHARACTER_DESIGNS[getCharacterDesignIndex(fallback)];
  }
  const asset = assets.get(design.id)!;
  const rig = buildCharacter(design, { asset, detail: "low", seed: stableIndex(`${actor.id}-gestures`, 1_000_000), castShadow: false });
  rig.root.scale.setScalar((actor.isPlayer ? 1.2 : 1.14) * CHARACTER_RENDER_TUNING.visualScale);
  const record = {
    ...rig,
    joints: rig.joints,
    motionOffset: stableIndex(`${actor.id}-motion`, 1000) * 0.01,
    lastRootX: actor.position.x,
    lastRootZ: actor.position.z,
    lastRootYaw: 0,
    // The drop's body shadow (DropView.placeBodyShadow) copies the body's skinned mesh: not here.
    tintMeshes: []
  } as unknown as ActorRecord;
  const byName = new Map<string, THREE.Object3D>();
  rig.root.traverse((node) => {
    if ((node as THREE.Bone).isBone) byName.set(node.name, node);
  });
  const bones = asset.lods.low.boneOrder.map((name) => byName.get(name) ?? rig.root);
  return { record, rig, bones, design };
}

function writeMatrix(target: Float32Array, at: number, m: THREE.Matrix4): number {
  const e = m.elements;
  target[at] = e[0];
  target[at + 1] = e[1];
  target[at + 2] = e[2];
  target[at + 3] = e[4];
  target[at + 4] = e[5];
  target[at + 5] = e[6];
  target[at + 6] = e[8];
  target[at + 7] = e[9];
  target[at + 8] = e[10];
  target[at + 9] = e[12];
  target[at + 10] = e[13];
  target[at + 11] = e[14];
  return at + 12;
}

/** A worn prop: 12 of its frame, what shows (1 the model's own mesh, 2 its blade, plus 4 x how far Akane's fan is
 *  open, in tools/bake/worn.ts's steps), and the blade's length out of the scabbard. */
const WORN_FLOATS = 14;
const FAN_STEPS = 13;
function writeWorn(target: Float32Array, at: number, prop: NonNullable<CharacterRig["wornProps"]>[number]): number {
  target[at] = (prop.mesh.visible ? 1 : 0) + (prop.blade?.visible ? 2 : 0) + 4 * Math.round(Math.max(0, prop.pleatedFan?.lastOpen ?? 0) * (FAN_STEPS - 1));
  target[at + 1] = prop.blade?.scale.y ?? 0;
  return at + 2;
}

// --- The soldiers' shoulder boards (rankBoards.ts): whose rank they show ----------------------------

/** Your own rank's id: Soldier while unranked or Ranked is still locked (gameController syncBoardRank). */
export let localRankId: () => string = () => rankDef(0, 1).id;
export function setLocalRank(of: () => string): void {
  localRankId = of;
}
/** The rank a player's look names (ActorRenderer.rankForActor): Soldier when it has none or it makes no sense. */
export function lookRankId(rank: PlayerRank | undefined | null): string {
  if (!rank || !Number.isInteger(rank.tier) || rank.tier < 0 || rank.tier > 7) return rankDef(0, 1).id;
  if (rank.tier === 7 ? rank.division !== null : !Number.isInteger(rank.division) || rank.division! < 1 || rank.division! > 3) return rankDef(0, 1).id;
  return rankDef(rank.tier, rank.division).id;
}
let humanRanks: Record<string, PlayerRank | undefined> = {};
/** The other humans of an online match and the ranks their looks carry. */
export function setHumanRanks(ranks: Record<string, PlayerRank | undefined>): void {
  humanRanks = ranks;
}
/** Whose rank an actor's boards show (boardRankForActor: a bot's is a plausible one of its own). */
export const actorRankId = (a: Actor): string => (a.isPlayer ? localRankId() : a.id in humanRanks ? lookRankId(humanRanks[a.id]) : botBoardRank(a.id).id);
/** JSON [rank id per actor]. */
export const actorRanks = (state: GameState | null): string => JSON.stringify((state?.actors ?? []).map(actorRankId));

export function setPlayerCharacter(id: string): void {
  playerCharacter = id;
}

/** The drop's hold on a body (renderer.ts: ActorRenderer.dropLift / skydivePose / jumper from DropView). */
export interface DropHooks {
  lift: (actor: Actor) => number;
  dive: (actor: Actor, heading: number) => DivePose | null;
  jumper: (actor: Actor) => JumperPose | null;
  /** After an actor's pose (renderer: actors.update's onActor): its landed feet, for footsteps. */
  posed?: (actor: Actor, record: ActorRecord) => void;
  /** Start of a frame, then every actor (drawn or not): its reload's sound cues (renderer: reloads). */
  frame?: (time: number) => void;
  everyActor?: (actor: Actor, record: ActorRecord, time: number) => ReloadTrack | null;
  reloads?: ReloadView;
  /** Indoors under a roof that is not open (renderer: ActorRenderer.underClosedRoof). */
  underClosedRoof?: (p: { x: number; z: number }) => boolean;
  /** The storm's scan line (begun this frame), and its sound for the player caught in it. */
  storm?: StormScan;
  sweep?: (rising: boolean) => void;
}

const rootInverse = new THREE.Matrix4();
const local = new THREE.Matrix4();
const unscaled = new THREE.Matrix4();
const rootQuat = new THREE.Quaternion();
const rootPos = new THREE.Vector3();
const rootScale = new THREE.Vector3();
const ONE = new THREE.Vector3(1, 1, 1);

export function actorRecord(id: string): ActorRecord | undefined {
  return posed.get(id)?.record;
}

// --- What the body wears this frame (renderer ActorRenderer.update): hidden in a bush, see-through in
// one, its shape through a tree or wall, the storm's glow and scan line, wading. ----------------------

/** Per actor after the poses (actorLooks): hidden, shape through cover, opacity, storm glow, scan amount, scan height,
 * the gun's magazine is out. */
export const LOOK_STRIDE = 7;
let looks = new Float32Array(0);
const wading = new Map<string, number>();
const stormAmounts = new Map<string, number>();
/** Drawn visibility per actor id from the last actorsAnimate (renderer.ts isActorHidden). */
const actorVisible = new Map<string, boolean>();
const scanLine = { uStormY: { value: 0 }, uStormAmount: { value: 0 } };
const at2 = { x: 0, z: 0 };

const coverNearby: Cover[] = [];
const coverSearchAt = { x: 0, z: 0 };
const COVER_REACH_PER_HEIGHT = 0.75;
const COVER_OVERHANG = 3;
const COVER_SEARCH_RADIUS = 9;
const COVER_LOW_HEIGHT = 1.2;

/** actors.ts mayStandBehindCover (not exported there): whether anything south of `p` could be drawn over it. */
function mayStandBehindCover(state: GameState, p: { x: number; z: number }): boolean {
  coverSearchAt.x = p.x;
  coverSearchAt.z = p.z + COVER_SEARCH_RADIUS - COVER_OVERHANG;
  for (const cover of coversNear(state.cover, coverSearchAt, COVER_SEARCH_RADIUS, coverNearby)) {
    if (cover.height <= COVER_LOW_HEIGHT) continue;
    const halfX = cover.shape === "circle" ? cover.radius : (cover.width ?? 0) / 2;
    const halfZ = cover.shape === "circle" ? cover.radius : (cover.depth ?? 0) / 2;
    if (Math.abs(cover.position.x - p.x) > halfX + COVER_OVERHANG) continue;
    const south = cover.position.z - p.z;
    if (south >= -halfZ - COVER_OVERHANG && south <= cover.height * COVER_REACH_PER_HEIGHT + halfZ + COVER_OVERHANG) return true;
  }
  return false;
}

// Where each gun's magazine sits (the "magazine" frame of its live model), made when first reloaded:
// the rig's empty weapon socket carries it for ReloadView, which hides it while the magazine is out
// (Godot then shows the gun without it).
const magazineSpots = new Map<string, THREE.Object3D | null>();
const reloadWork: WeaponWork = createWeaponWork();

function holdMagazine(p: Posed, weapon: ReloadTrack["weapon"]): boolean {
  if (p.magazineOf === weapon) return false;
  p.magazineOf = weapon;
  p.rig.weapon.clear();
  let spot = magazineSpots.get(weapon);
  if (spot === undefined) {
    spot = null;
    const baked = bakedGun(weapon);
    if (baked?.spot) {
      spot = new THREE.Object3D();
      spot.position.fromArray(baked.spot.position);
      spot.quaternion.fromArray(baked.spot.quaternion);
      spot.scale.fromArray(baked.spot.scale);
    } else if (!baked && weaponMagazine(weapon)) {
      const model = new THREE.Group();
      buildWeaponModel(model, { id: weapon });
      const frame = model.getObjectByName("magazine");
      if (frame) {
        spot = new THREE.Object3D();
        spot.position.copy(frame.position);
        spot.quaternion.copy(frame.quaternion);
        spot.scale.copy(frame.scale);
      }
    }
    if (spot) {
      spot.name = "magazine";
      // (models.ts setWeaponMagazineSeated shows and hides what carries this mark.)
      spot.userData.magazineOutline = true;
    }
    magazineSpots.set(weapon, spot);
  }
  if (spot) p.rig.weapon.add(spot.clone());
  return true;
}

/** This frame's looks (LOOK_STRIDE per actor), after actorsAnimate. */
export function actorLooks(): Float32Array {
  return looks;
}

/** This frame's drawn dancers (renderer actors.visibleDancers): emoteFx.ts drives the dance effects from them. */
export interface Dancer {
  actor: Actor;
  record: ActorRecord;
  dance: { id: DanceId; start: number };
}
const dancers: Dancer[] = [];
let dancerCount = 0;
export function actorsDancers(): readonly Dancer[] {
  return dancers.slice(0, dancerCount);
}

export function actorsAnimate(state: GameState | null, input: Float64Array, hooks?: DropHooks): Float32Array {
  dancerCount = 0;
  if (!state) return new Float32Array(0);
  const time = input[0];
  let size = 0;
  for (const actor of state.actors) {
    let p = posed.get(actor.id);
    if (!p) {
      const made = makePosed(actor);
      if (made) posed.set(actor.id, made);
      p = made ?? undefined;
    }
    size += 4 + (p ? 12 + p.bones.length * 12 + 14 + (p.rig.wornProps?.length ?? 0) * WORN_FLOATS + 1 + FACE_FLOATS : 0);
  }
  if (out.length < size) out = new Float32Array(size * 1.25);
  let at = 0;
  hooks?.frame?.(time);
  const viewer = getPlayer(state);
  const island = layoutOf(state).island;
  if (looks.length !== state.actors.length * LOOK_STRIDE) looks = new Float32Array(state.actors.length * LOOK_STRIDE);
  state.actors.forEach((actor, i) => {
    const look = i * LOOK_STRIDE;
    looks.fill(0, look, look + LOOK_STRIDE);
    looks[look + 2] = 1;
    const p = posed.get(actor.id);
    const reload = p ? (hooks?.everyActor?.(actor, p.record, time) ?? null) : null;
    if (p && reload && holdMagazine(p, reload.weapon)) hooks?.reloads?.modelRebuilt(actor.id);
    const base = 1 + i * 5;
    const near = actor.alive && input[base + 4] > 0;
    // Enemies hiding in a bush are not drawn at all (no body, health bar, footprints or steps).
    const hidden = near && !state.soccer && actor !== viewer && viewer.alive && !canSeeActor(state, viewer, actor);
    looks[look] = hidden ? 1 : 0;
    const visible = near && !hidden;
    actorVisible.set(actor.id, visible);
    if (!p) {
      matchFaceGone(actor.id);
      out[at++] = -1;
      out[at++] = 0;
      out[at++] = 0;
      out[at++] = 0;
      return;
    }
    const root = p.rig.root;
    root.visible = visible;
    if (!actor.alive) matchFaceGone(actor.id);
    out[at++] = characterIndex.get(p.design.id) ?? 0;
    out[at++] = visible ? 1 : 0;
    out[at++] = p.bones.length;
    const aloftAt = at++;
    out[aloftAt] = 0;
    if (!visible) {
      // Re-entry rebases the stride (actors.ts: schedule.resuming).
      p.record.anim.lastTime = Number.NaN;
      p.record.anim.stepCount = 0;
      p.record.lastRootX = input[base];
      p.record.lastRootZ = input[base + 1];
      p.record.lastRootYaw = -input[base + 2];
      return;
    }
    // renderer.ts ActorRenderer.update: placed where shown, lifted by the drop, laid out in the
    // skydive or hung from the harness under the canopy.
    const heading = input[base + 2];
    const jumper = hooks ? hooks.jumper(actor) : null;
    const lift = jumper ? jumper.lift : hooks ? hooks.lift(actor) : input[base + 3];
    at2.x = input[base];
    at2.z = input[base + 1];
    // Put the rest-pose waist at the waterline, accounting for each character's scale.
    const depth = !state.soccer && island && groundSpeedMultiplier(at2) < 1 ? p.record.rest.belt.y * root.scale.y - WATER_LEVEL : 0;
    const was = wading.get(actor.id) ?? depth;
    const wade = was + (depth - was) * 0.15;
    wading.set(actor.id, wade);
    root.position.set(at2.x, lift > 0 ? lift : -wade, at2.z);
    if (!state.soccer) {
      const mate = actor === viewer || (Boolean(state.teamSize || state.zombies) && !actor.zombie && actor.team !== undefined && actor.team === viewer.team);
      // Enemies show through trees and walls, but not through a closed roof: indoors hides them until they fire.
      if (!state.zombies && mayStandBehindCover(state, at2) && (mate || !hooks?.underClosedRoof?.(at2))) {
        looks[look + 1] = actor === viewer || (actor.team !== undefined && actor.team === viewer.team) ? 2 : 1;
      }
      if (actor === viewer && isConcealed(state, actor)) looks[look + 2] = CONCEALMENT_TUNING.presentation.selfOpacity;
    }
    const inStorm = state.storm.damagePerSecond > 0 && distance(actor.position, state.storm.center) > state.storm.radius;
    const caught = inStorm && lift <= 0.05;
    looks[look + 3] = inStorm ? 1 : 0;
    if (hooks?.storm) {
      const amount = hooks.storm.ease(stormAmounts.get(actor.id) ?? 0, caught);
      stormAmounts.set(actor.id, amount);
      hooks.storm.add(scanLine, at2.x, root.position.y, at2.z, p.rig.height * root.scale.y, root.scale.y, amount);
      looks[look + 4] = amount;
      looks[look + 5] = scanLine.uStormY.value;
      if (caught && actor === viewer) {
        const sweep = hooks.storm.sweepStarted();
        if (sweep) hooks.sweep?.(sweep.rising);
      }
    }
    root.rotation.order = "XYZ";
    root.rotation.set(0, -heading, 0);
    const dive = hooks ? hooks.dive(actor, heading) : null;
    out[aloftAt] = dive ? 2 : jumper || lift > 0.05 ? 1 : 0;
    if (dive) placeSkydiver(p.record, dive);
    else if (jumper) placeJumper(p.record, jumper, heading);
    const motion = dive
      ? skydiveMotion(dive, jumper, time + (p.record as unknown as { motionOffset: number }).motionOffset)
      : jumper
        ? jumperMotion(jumper)
        : undefined;
    const dance = dive || jumper ? null : currentEmote(state, actor, time);
    const working = reload !== null && !dance && !actor.downed;
    if (reload && !working) reload.carry = "none";
    if (reload && working) hooks?.reloads?.work(reload, reloadWork);
    animateActor(p.record, actor, WEAPONS[getActiveWeaponId(actor)], time, state.elapsed, undefined, motion as Parameters<typeof animateActor>[6], dance, working ? reloadWork : null);
    hooks?.posed?.(actor, p.record);
    root.updateMatrixWorld(true);
    if (dance) {
      const entry = dancers[dancerCount] ?? (dancers[dancerCount] = { actor, record: p.record, dance });
      entry.actor = actor;
      entry.record = p.record;
      entry.dance = dance;
      dancerCount += 1;
    }
    if (reload) {
      p.record.opacity = looks[look + 2];
      hooks?.reloads?.present(reload, p.record, true, dance !== null || Boolean(actor.downed), wade > 0.05);
      const spot = p.rig.weapon.children[0];
      looks[look + 6] = spot && !spot.visible ? 1 : 0;
    }
    // The root (unscaled: Godot applies the character's scale) and everything else in its frame.
    root.matrixWorld.decompose(rootPos, rootQuat, rootScale);
    unscaled.compose(rootPos, rootQuat, ONE);
    at = writeMatrix(out, at, unscaled);
    rootInverse.copy(unscaled).invert();
    const rigSpace = (m: THREE.Matrix4): THREE.Matrix4 => {
      local.multiplyMatrices(rootInverse, m);
      // Rig space is unscaled: undo the character's scale on the way down from the root.
      local.elements[12] /= rootScale.x;
      local.elements[13] /= rootScale.y;
      local.elements[14] /= rootScale.z;
      for (const k of [0, 1, 2, 4, 5, 6, 8, 9, 10]) local.elements[k] /= rootScale.x;
      return local;
    };
    for (const bone of p.bones) at = writeMatrix(out, at, rigSpace(bone.matrixWorld));
    at = writeMatrix(out, at, rigSpace(p.rig.weapon.matrixWorld));
    out[at++] = actor.weaponState !== "none" ? 1 : 0;
    const worn = p.rig.wornProps ?? [];
    out[at++] = worn.length;
    for (const prop of worn) at = writeWorn(out, writeMatrix(out, at, rigSpace(prop.node.matrixWorld)), prop);
    const face = state.soccer || actor.zombie ? null : matchFace(actor.id, p.design.id, actor === viewer, distance(actor.position, viewer.position), dance, time);
    out[at++] = face ? FACE_FLOATS : 0;
    if (face) at = face.write(out, at);
  });
  return out.subarray(0, at);
}

/** The character an actor is drawn as (ActorView.characterIdFor). */
export function actorCharacterId(actor: Actor): string {
  return posed.get(actor.id)?.design.id ?? designFor(actor, playerCharacter).id;
}

export function actorCharacters(state: GameState | null): string {
  if (!state) return "[]";
  return JSON.stringify(state.actors.map((a) => posed.get(a.id)?.design.id ?? designFor(a, playerCharacter).id));
}

/** JSON {character id: trim colour}: the player's ground ring wears its character's trim. */
export function characterTrims(): string {
  return JSON.stringify(Object.fromEntries(CHARACTER_DESIGNS.map((d) => [d.id, d.trim])));
}

export function actorIsVisible(id: string): boolean {
  return actorVisible.get(id) ?? false;
}

export function actorsReset(): void {
  matchFacesReset();
  posed.clear();
  emotes.clear();
  wading.clear();
  stormAmounts.clear();
  actorVisible.clear();
}

// --- Emotes (rendering/systems/actors.ts playEmote / currentEmote) --------------------------------

/** Moving further than this ends a dance (actors.ts EMOTE_MOVE_CANCEL). */
const EMOTE_MOVE_CANCEL = 0.3;
interface Emote {
  id: DanceId;
  start: number | null;
  x: number;
  z: number;
  health: number;
  shots: number;
  meleeAt: number;
  weapon: string;
  reloadTimer: number;
}
const emotes = new Map<string, Emote>();

function characterOf(actor: Actor): string {
  return posed.get(actor.id)?.design.id ?? "";
}

/** renderer.playEmote: `id` starts a dance (null ends it); false when it can't (not on foot, ...). */
export function actorsEmote(state: GameState | null, actorId: string, id: DanceId | null): boolean {
  const actor = state?.actors.find((candidate) => candidate.id === actorId);
  if (!id || !actor || !EMOTES[id] || !canEmote(state!, actor) || !emoteFitsCharacter(id, characterOf(actor))) {
    emotes.delete(actorId);
    return false;
  }
  emotes.set(actorId, {
    id,
    start: null,
    x: actor.position.x,
    z: actor.position.z,
    health: actor.health,
    shots: actor.shotsFired,
    meleeAt: actor.melee?.at ?? -1,
    weapon: getActiveWeaponId(actor),
    reloadTimer: actor.weapon.reloadTimer
  });
  return true;
}

/** The player's character id (the loadout's). */
export function actorsPlayerCharacter(): string {
  return CHARACTER_DESIGNS[getCharacterDesignIndex(playerCharacter)].id;
}

/** The dance an actor plays (null: none). */
export function actorsEmoteOf(actorId: string): DanceId | null {
  return emotes.get(actorId)?.id ?? null;
}

/** When the actor's dance started (animation time; 0: none). */
export function actorsEmoteStart(actorId: string): number {
  return emotes.get(actorId)?.start ?? 0;
}

/** The actor's emote for this frame, ending it when they do anything else (actors.ts currentEmote). */
function currentEmote(state: GameState, actor: Actor, time: number): { id: DanceId; start: number } | null {
  const emote = emotes.get(actor.id);
  if (!emote) return null;
  emote.start ??= time;
  const ended =
    !canEmote(state, actor) ||
    !emoteFitsCharacter(emote.id, characterOf(actor)) ||
    actor.isAiming ||
    actor.shotsFired !== emote.shots ||
    (actor.melee?.at ?? -1) !== emote.meleeAt ||
    actor.health < emote.health ||
    getActiveWeaponId(actor) !== emote.weapon ||
    actor.weapon.reloadTimer > emote.reloadTimer + 0.05 ||
    Math.hypot(actor.position.x - emote.x, actor.position.z - emote.z) > EMOTE_MOVE_CANCEL ||
    time - emote.start >= danceDuration(emote.id);
  if (ended) {
    if (actor.isPlayer && (globalThis as { __emoteDebug?: boolean }).__emoteDebug === true) {
      const why = [!canEmote(state, actor) && "canEmote", actor.isAiming && "aiming", actor.shotsFired !== emote.shots && "shot", actor.health < emote.health && "hit", getActiveWeaponId(actor) !== emote.weapon && "weapon", actor.weapon.reloadTimer > emote.reloadTimer + 0.05 && "reload", Math.hypot(actor.position.x - emote.x, actor.position.z - emote.z) > EMOTE_MOVE_CANCEL && "moved", time - emote.start >= danceDuration(emote.id) && "done"].filter(Boolean);
      (globalThis as { print?: (s: string) => void }).print?.(`[emote] ${emote.id} ended after ${(time - emote.start).toFixed(2)} s: ${why.join(", ")}`);
    }
    emotes.delete(actor.id);
    return null;
  }
  emote.reloadTimer = actor.weapon.reloadTimer;
  return { id: emote.id, start: emote.start };
}

// --- The lobby's hero (CharacterStage.pose): idling on the beach, the lobby's gun in hand ---------

let lobbyHero: { rig: CharacterRig; bones: THREE.Object3D[]; face: Face; id: string; weapon: string } | null = null;
let lobbyOut = new Float32Array(0);

/**
 * input: [time]. Out: [rig scale, then one actor's block as actorsAnimate writes it (character index,
 * 1, bone count, 0, root 12, bones, weapon 12, 1, worn count, worn)]. The hero stands at the origin
 * facing the camera; idle gestures play now and then, as on the live stage.
 */
/** The hero's dance on the lobby stage (CharacterStage.playDance): ends by itself after its length. */
let lobbyDance: { id: DanceId; start: number | null; end: number } | null = null;
let lobbyTime = 0;
/** Told when the hero's dance starts or ends (the music's beat: AudioManager.setDancing). */
export let onLobbyDanceMusic: ((id: DanceId | null, start: number, loop?: boolean) => void) | null = null;
export function setLobbyDanceMusic(hook: (id: DanceId | null, start: number, loop?: boolean) => void): void {
  onLobbyDanceMusic = hook;
}

/** The lobby menu's dance: an id starts it, null ends it. Returns the dance playing ("" none). */
/** Told each lobby frame, after the hero was posed (characterStage: emoteFx.drive("stage", ...)): emoteFx.ts. */
let onStageDance: ((rig: unknown, dance: { id: DanceId; start: number; loop?: boolean } | null, time: number) => void) | null = null;
export function setStageDance(hook: typeof onStageDance): void {
  onStageDance = hook;
}
/** Told each frame a menu dancer was posed: the Inventory's character ("preview") always, a shop card ("card<slot>")
 *  while it dances (live shopTurntables drives its effects only then) (emoteFx.ts emoteFxOwn). */
let onOwnDance: ((key: string, rig: CharacterRig, dance: { id: DanceId; start: number; loop?: boolean } | null, time: number) => void) | null = null;
export function setOwnDance(hook: typeof onOwnDance, idle: (key: string) => void): void {
  onOwnDance = hook;
  onOwnIdle = idle;
}
let onOwnIdle: ((key: string) => void) | null = null;

export function lobbyDanceSet(id: DanceId | null): string {
  if (id && (!EMOTES[id] || !emoteFitsCharacter(id, actorsPlayerCharacter()))) id = null;
  const was = lobbyDance !== null;
  lobbyDance = id ? { id, start: null, end: 0 } : null;
  if (!id && was) onLobbyDanceMusic?.(null, 0);
  return lobbyDance?.id ?? "";
}

export function lobbyDancing(): string {
  return lobbyDance?.id ?? "";
}

/** The gun the lobby's hero holds (loadout.lobbyWeapon: characterStage setHeldWeapon), for its grip. */
let lobbyWeapon = "ranger";
export function setLobbyWeapon(id: string): string {
  lobbyWeapon = id in WEAPONS ? id : "ranger";
  return lobbyWeapon;
}

export function lobbyPose(input: Float64Array, weapon = lobbyWeapon): Float32Array {
  const time = input[0];
  lobbyTime = time;
  if (lobbyDance && lobbyDance.start === null) {
    lobbyDance.start = time;
    lobbyDance.end = time + danceDuration(lobbyDance.id);
    onLobbyDanceMusic?.(lobbyDance.id, time);
  } else if (lobbyDance && time >= lobbyDance.end) {
    lobbyDance = null;
    onLobbyDanceMusic?.(null, 0);
  }
  if (!lobbyHero || lobbyHero.id !== playerCharacter) {
    const built = stageRig(playerCharacter);
    if (!built) return new Float32Array(0);
    lobbyHero = { ...built, weapon };
  }
  const { rig } = lobbyHero;
  // characterStage.pose: dancing, the gun goes on the back and the idle gestures rest.
  const dancing = lobbyDance !== null && lobbyDance.start !== null;
  const dance = dancing ? { id: lobbyDance!.id, start: lobbyDance!.start!, loop: false } : null;
  animateRig(rig, {
    time,
    weaponWeight: 1,
    holdWeapon: !dancing,
    weaponOnBack: dancing,
    weaponClass: WEAPONS[weapon as keyof typeof WEAPONS]?.className,
    gestures: !dancing,
    dance
  });
  lobbyHero.face.pose(rig, time, dance, cameraFrom(input, 1));
  rig.root.updateMatrixWorld(true);
  onStageDance?.(rig, dance, time);
  lobbyOut = writeStageRig(lobbyHero, dance && EMOTES[dance.id].action ? 0 : 1, lobbyOut);
  return lobbyOut.subarray(0, stageRigLength);
}

/**
 * The teammates beside the hero (CharacterStage.setCompanions): one rig each, idling on their own beat,
 * their dance ending by itself. matePose input: [time, index]; out: as lobbyPose, empty without one.
 */
/** Where the stage's camera is, beside the character's root (Godot sends it with the time). */
const stageCamera = new THREE.Vector3();
const cameraFrom = (input: Float64Array, at: number): THREE.Vector3 => (input.length >= at + 3 ? stageCamera.set(input[at], input[at + 1], input[at + 2]) : stageCamera.set(3, 1.6, 0));

/** CharacterStage.react: "lobby" or "preview" | "pleased" (tapped, equipped) or "delighted" (a reward won). */
export function stageReact(what: string): string {
  const [stage, kind] = what.split("|");
  const face = (stage === "lobby" ? lobbyHero : previewHero)?.face;
  if (!face) return "";
  const time = stage === "lobby" ? lobbyTime : previewLast;
  if (kind === "delighted") face.director.delighted(time);
  else face.director.pleased(time);
  return kind;
}

const mates: { hero: NonNullable<ReturnType<typeof stageRig>>; character: string; weapon: string; dance: { id: DanceId; start: number; end: number } | null; out: Float32Array; place?: THREE.Matrix4 }[] = [];

/**
 * The teammates dancing now, for the stage's effects (emoteFx.ts emoteFxStage, as characterStage drives
 * `mate<i>`): each one's rig as last posed, its dance and clock as matePose plays them (their own beat), and
 * where it stands beside the hero (matePose's input: the port poses each rig at its own origin).
 */
/** How many teammates dance now (lobby_view.gd: the picture behind the effects is kept up while anyone does). */
export function matesDancing(): string {
  return String(mates.filter((m) => m.dance && lobbyTime < m.dance.end).length);
}

/** The teammates' dances playing now. */
export function mateDanceIds(): DanceId[] {
  return mates.filter((m) => m.dance && lobbyTime < m.dance.end).map((m) => m.dance!.id);
}

export function mateDancers(time: number): { index: number; rig: CharacterRig; dance: { id: DanceId; start: number; loop: boolean }; time: number; place: THREE.Matrix4 }[] {
  const out: ReturnType<typeof mateDancers> = [];
  mates.forEach((mate, index) => {
    if (!mate.dance || !mate.place || time >= mate.dance.end) return;
    const beat = (index + 1) * 1.7;
    out.push({ index, rig: mate.hero.rig, dance: { id: mate.dance.id, start: mate.dance.start + beat, loop: false }, time: time + beat, place: mate.place });
  });
  return out;
}
export function matesSet(json: string): string {
  const list = JSON.parse(json || "[]") as { character: string; weapon: string }[];
  list.forEach((want, i) => {
    const kept = mates[i];
    if (kept && kept.character === want.character && kept.weapon === want.weapon) return;
    const hero = stageRig(want.character);
    if (hero) mates[i] = { hero, ...want, dance: null, out: new Float32Array(0) };
  });
  mates.length = Math.min(mates.length, list.length);
  return String(mates.length);
}
/** playCompanionDance: `id` "" stops; `ago` seconds since they started it (danced behind a match). */
export function mateDance(json: string): string {
  const o = JSON.parse(json) as { index: number; id: string; ago?: number };
  const mate = mates[o.index];
  if (!mate) return "";
  const id = o.id as DanceId;
  if (!o.id || !EMOTES[id] || !emoteFitsCharacter(id, mate.hero.id as never)) mate.dance = null;
  else {
    const start = lobbyTime - (o.ago ?? 0);
    mate.dance = { id, start, end: start + danceDuration(id) };
  }
  return mate.dance?.id ?? "";
}
export function matePose(input: Float64Array): Float32Array {
  const time = input[0];
  const index = input[1];
  const mate = mates[index];
  if (!mate) return new Float32Array(0);
  // (Built before their character was loaded: built again now.)
  if (mate.hero.id !== mate.character && assets.has(mate.character as never)) mate.hero = stageRig(mate.character) ?? mate.hero;
  if (mate.dance && time >= mate.dance.end) mate.dance = null;
  const beat = (index + 1) * 1.7;
  const dance = mate.dance ? { id: mate.dance.id, start: mate.dance.start + beat, loop: false } : null;
  animateRig(mate.hero.rig, {
    time: time + beat,
    weaponWeight: 1,
    holdWeapon: !dance,
    weaponOnBack: dance !== null,
    weaponClass: WEAPONS[mate.weapon as keyof typeof WEAPONS]?.className,
    gestures: !dance,
    dance
  });
  mate.hero.face.pose(mate.hero.rig, time + beat, dance, cameraFrom(input, 2));
  // input[5..16]: where they stand in the hero's frame (Godot's basis columns, then the origin).
  if (input.length >= 17) {
    const m = (mate.place ??= new THREE.Matrix4());
    m.set(input[5], input[8], input[11], input[14], input[6], input[9], input[12], input[15], input[7], input[10], input[13], input[16], 0, 0, 0, 1);
  }
  mate.out = writeStageRig(mate.hero, 1, mate.out);
  return mate.out.subarray(0, stageRigLength);
}

/** A rig for a stage (lobby hero, Inventory preview) from a registered asset; null when none is. */
export function stageRig(id: string, seed = 0): { rig: CharacterRig; bones: THREE.Object3D[]; face: Face; id: string } | null {
  let design = CHARACTER_DESIGNS[getCharacterDesignIndex(id)];
  if (!assets.has(design.id)) {
    const fallback = [...assets.keys()][0];
    if (!fallback) return null;
    design = CHARACTER_DESIGNS[getCharacterDesignIndex(fallback)];
  }
  const asset = assets.get(design.id)!;
  const rig = buildCharacter(design, { asset, detail: "low", seed: 1, castShadow: true });
  const byName = new Map<string, THREE.Object3D>();
  rig.root.traverse((node) => {
    if ((node as THREE.Bone).isBone) byName.set(node.name, node);
  });
  // (the id built: a character not registered yet stands in as the first one that is, and is
  // built again once it is)
  return { rig, bones: asset.lods.low.boneOrder.map((name) => byName.get(name) ?? rig.root), face: new Face(design.id, seed || Math.floor(Math.random() * 1e6) + 1), id: design.id };
}

export let stageRigLength = 0;
/** Writes a posed stage rig (the block lobbyPose documents) into `out` (grown when short); the length in stageRigLength. */
export function writeStageRig(hero: { rig: CharacterRig; bones: THREE.Object3D[]; face: Face; id: string }, weaponShown: number, out: Float32Array, extra = 0): Float32Array {
  const { rig, bones } = hero;
  rig.root.updateMatrixWorld(true);
  const size = 1 + extra + 4 + 12 + bones.length * 12 + 14 + (rig.wornProps?.length ?? 0) * WORN_FLOATS + 1 + FACE_FLOATS;
  if (out.length < size) out = new Float32Array(size);
  const o = out;
  let at = 0;
  rig.root.matrixWorld.decompose(rootPos, rootQuat, rootScale);
  o[at++] = rootScale.x;
  at += extra;
  o[at++] = characterIndex.get(hero.id) ?? 0;
  o[at++] = 1;
  o[at++] = bones.length;
  o[at++] = 0;
  unscaled.compose(rootPos, rootQuat, ONE);
  at = writeMatrix(o, at, unscaled);
  rootInverse.copy(unscaled).invert();
  const rigSpace = (m: THREE.Matrix4): THREE.Matrix4 => {
    local.multiplyMatrices(rootInverse, m);
    local.elements[12] /= rootScale.x;
    local.elements[13] /= rootScale.y;
    local.elements[14] /= rootScale.z;
    for (const k of [0, 1, 2, 4, 5, 6, 8, 9, 10]) local.elements[k] /= rootScale.x;
    return local;
  };
  for (const bone of bones) at = writeMatrix(o, at, rigSpace(bone.matrixWorld));
  at = writeMatrix(o, at, rigSpace(rig.weapon.matrixWorld));
  o[at++] = weaponShown;
  const worn = rig.wornProps ?? [];
  o[at++] = worn.length;
  for (const prop of worn) at = writeWorn(o, writeMatrix(o, at, rigSpace(prop.node.matrixWorld)), prop);
  o[at++] = FACE_FLOATS;
  at = hero.face.write(o, at);
  stageRigLength = at;
  return o;
}

// --- The Inventory's preview (CharacterStage in the showcase, ui/screens/characters.ts showTab) ----
// The focused character, no gun (setHoldWeapon(false)), no idle gestures (mount gestures: false):
// the stage's gentle sway, and a hop when swapped in (setCharacter: popTimer 0.35).

let previewHero: { rig: CharacterRig; bones: THREE.Object3D[]; face: Face; id: string } | null = null;
let previewOut = new Float32Array(0);
let previewWanted = "";
let previewPop = 0;
let previewLast = -1;
const previewSpot = new THREE.Vector3();
/** The preview's dance (CharacterStage.playDance, once: the Emotes tab); start set at its first pose. */
let previewDanceNow: { id: DanceId; start: number | null; end: number; loop: boolean } | null = null;

/** The Emotes tab's dance on the preview: an id starts it (again from the top), "" ends it. */
export function previewDance(id: string): string {
  // "<id>|loop": danced over and over (the shop's preview: playDance(id, {loop: true})).
  const loop = id.endsWith("|loop");
  if (loop) id = id.slice(0, -5);
  const dance = id && EMOTES[id as DanceId] ? (id as DanceId) : null;
  const was = previewDanceNow !== null;
  previewDanceNow = dance ? { id: dance, start: null, end: 0, loop } : null;
  if (!dance && was) onLobbyDanceMusic?.(null, 0);
  return previewDanceNow?.id ?? "";
}

/** The dance playing on the Inventory's preview ("" none: ended or stopped). */
export function previewDancing(): string {
  return previewDanceNow?.id ?? "";
}

/**
 * The shop cards' characters (shopTurntables.ts: a dance card's dancer, the featured character
 * standing, a bundle's hero), one rig per card slot Godot keeps. No hop, no sway: animateRig alone,
 * a dance looping from the card's first frame.
 */
const cardSlots = new Map<
  number,
  { hero: ReturnType<typeof stageRig>; wanted: string; dance: DanceId | null; from: number; out: Float32Array; cycle: boolean; act: "stand" | "dance" | "effect"; actLeft: number; last: number; effect: boolean }
>();
/** shopTurntables BUNDLE_STAND_SECONDS: a bundle card's hero stands this long before dancing. */
const BUNDLE_STAND_SECONDS = 2.2;

/** json {slot, id, dance}: slot `slot` shows `id` ("" frees it), dancing `dance` ("" stands) from the next pose on. */
/** Rigs let go by card slots, by character: building one cost a phone 30-50 ms each time a card came on screen. */
const spareRigs = new Map<string, NonNullable<ReturnType<typeof stageRig>>[]>();
function spareRig(hero: NonNullable<ReturnType<typeof stageRig>>): void {
  const list = spareRigs.get(hero.id) ?? [];
  if (list.length < 3) list.push(hero);
  spareRigs.set(hero.id, list);
}

export function cardCharacter(json: string): string {
  const o = JSON.parse(json) as { slot: number; id: string; dance?: string; cycle?: boolean; effect?: boolean };
  const was = cardSlots.get(o.slot);
  if (!o.id) {
    if (was?.hero) spareRig(was.hero);
    cardSlots.delete(o.slot);
    return "";
  }
  const slot = cardSlots.get(o.slot) ?? { hero: null, wanted: "", dance: null, from: -1, out: new Float32Array(0), cycle: false, act: "stand" as const, actLeft: BUNDLE_STAND_SECONDS, last: -1, effect: false };
  slot.wanted = o.id;
  // A bundle card (nextAct): standing 2.2 s, their signature dance once, the effect on them (the
  // slot's effect stage, fxStage.ts), round again.
  slot.effect = o.effect === true;
  slot.cycle = o.cycle === true;
  slot.act = "stand";
  slot.actLeft = BUNDLE_STAND_SECONDS;
  slot.last = -1;
  const dance = o.dance && EMOTES[o.dance as DanceId] ? (o.dance as DanceId) : null;
  if (dance !== slot.dance) slot.from = -1;
  slot.dance = dance;
  cardSlots.set(o.slot, slot);
  return slot.hero?.id ?? "";
}

/** input: [slot, time]. Out as previewPose: rig scale, the shadow's spot (x, z) and scale, then the block. */
export function cardPose(input: Float64Array): Float32Array {
  const slot = cardSlots.get(input[0]);
  const time = input[1];
  if (!slot) return new Float32Array(0);
  if (!slot.hero || slot.hero.id !== slot.wanted) {
    if (slot.hero) spareRig(slot.hero);
    slot.hero = spareRigs.get(slot.wanted)?.pop() ?? stageRig(slot.wanted);
    if (!slot.hero) return new Float32Array(0);
  }
  let dancing = slot.dance !== null;
  if (slot.cycle && slot.dance) {
    const dt = slot.last < 0 ? 0 : Math.max(0, time - slot.last);
    slot.last = time;
    slot.actLeft -= dt;
    if (slot.actLeft <= 0) {
      if (slot.act === "stand") {
        slot.act = "dance";
        slot.actLeft = danceDuration(slot.dance);
        slot.from = time;
      } else if (slot.act === "dance" && slot.effect) {
        slot.act = "effect";
        slot.actLeft = fxStageAct(input[0], true) || BUNDLE_STAND_SECONDS;
      } else {
        if (slot.act === "effect") fxStageAct(input[0], false);
        slot.act = "stand";
        slot.actLeft = BUNDLE_STAND_SECONDS;
      }
    }
    dancing = slot.act === "dance";
  } else if (slot.dance && slot.from < 0) slot.from = time;
  const dance = dancing && slot.dance ? { id: slot.dance, start: slot.from, loop: true } : null;
  const { rig } = slot.hero;
  animateRig(rig, { time, weaponWeight: 1, holdWeapon: false, weaponOnBack: false, weaponClass: WEAPONS.ranger.className, gestures: false, dance });
  slot.hero.face.pose(rig, time, dance, cameraFrom(input, 2));
  if (dance) {
    rig.root.updateMatrixWorld(true);
    onOwnDance?.(`card${input[0]}`, rig, dance, time);
  } else onOwnIdle?.(`card${input[0]}`);
  slot.out = writeStageRig(slot.hero, 0, slot.out, 3);
  const danceRoot = rig.anim.danceRoot;
  previewSpot.set(danceRoot.x, 0, danceRoot.z).applyMatrix4(rig.root.matrixWorld);
  slot.out[1] = previewSpot.x;
  slot.out[2] = previewSpot.z;
  slot.out[3] = 1 - Math.min(0.55, danceRoot.lift * 0.9);
  return slot.out.subarray(0, stageRigLength);
}

/** A bundle card's act now ("stand" or "dance"; "" for no such card). */
export function cardAct(slot: number): string {
  const card = cardSlots.get(slot);
  return card?.cycle ? card.act : "";
}

/** The character the preview shows ("" frees its rig: the Inventory closed). */
export function previewSet(id: string): string {
  previewWanted = id;
  if (!id) {
    previewHero = null;
    previewOut = new Float32Array(0);
    previewDance("");
  }
  return previewHero?.id ?? "";
}

/** setHoldWeapon: the preview's character holds this gun ("" none), as on the Effects tab. */
let previewGun = "";
export function previewHold(weapon: string): string {
  previewGun = weapon in WEAPONS ? weapon : "";
  return previewGun;
}

/** input: [time]. Out: rig scale, the shadow's spot (x, z) and scale, then the block (as lobbyPose). */
export function previewPose(input: Float64Array): Float32Array {
  const time = input[0];
  if (!previewWanted) return new Float32Array(0);
  if (!previewHero || previewHero.id !== previewWanted) {
    const built = stageRig(previewWanted);
    if (!built) return new Float32Array(0);
    previewHero = built;
    previewPop = 0.35;
    previewLast = time;
  }
  const dt = previewLast < 0 ? 0 : Math.max(0, time - previewLast);
  previewLast = time;
  previewPop = Math.max(0, previewPop - dt);
  if (previewDanceNow && previewDanceNow.start === null) {
    previewDanceNow.start = time;
    previewDanceNow.end = previewDanceNow.loop ? Infinity : time + danceDuration(previewDanceNow.id);
    onLobbyDanceMusic?.(previewDanceNow.id, time, previewDanceNow.loop);
  } else if (previewDanceNow && time >= previewDanceNow.end) {
    previewDanceNow = null;
    onLobbyDanceMusic?.(null, 0);
  }
  const dance = previewDanceNow && previewDanceNow.start !== null ? { id: previewDanceNow.id, start: previewDanceNow.start, loop: previewDanceNow.loop } : null;
  const { rig } = previewHero;
  animateRig(rig, { time, weaponWeight: 1, holdWeapon: previewGun !== "" && !dance, weaponOnBack: previewGun !== "" && dance !== null, weaponClass: WEAPONS[(previewGun || "ranger") as keyof typeof WEAPONS].className, gestures: false, dance });
  // CharacterStage.pose: the hop when swapped in, the gentle sway.
  const hop = Math.sin((previewPop / 0.35) * Math.PI) * 0.18;
  rig.root.position.y = hop;
  rig.root.rotation.y = Math.sin(time * 0.6) * 0.06;
  previewHero.face.pose(rig, time, dance, cameraFrom(input, 1));
  rig.root.updateMatrixWorld(true);
  onOwnDance?.("preview", rig, dance, time);
  previewOut = writeStageRig(previewHero, previewGun && !(dance && EMOTES[dance.id].action) ? 1 : 0, previewOut, 3);
  // The contact shadow stays under a dancer who travels, and shrinks while they jump (pose).
  const danceRoot = rig.anim.danceRoot;
  previewSpot.set(danceRoot.x, 0, danceRoot.z).applyMatrix4(rig.root.matrixWorld);
  previewOut[1] = previewSpot.x;
  previewOut[2] = previewSpot.z;
  previewOut[3] = (1 - hop * 0.8) * (1 - Math.min(0.55, danceRoot.lift * 0.9));
  return previewOut.subarray(0, stageRigLength);
}
