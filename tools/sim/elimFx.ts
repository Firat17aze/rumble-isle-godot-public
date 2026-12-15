/**
 * Elimination effects in a match: the live EliminationEffects (rendering/systems/eliminationFx.ts)
 * run here as RenderApp runs them, and drawn in Godot through FxScene (fxScene.ts).
 *
 *   elimPlayerEffect(id)      the equipped effect (renderer.setPlayerEliminationEffect)
 *   elimActorEffects(map)     the other humans' effects, by actor id (renderer.setActorLooks)
 *   elimNeeds()               JSON { models, textures } the looks in play need and don't have yet
 *   elimModel(json, bin)      one baked model (game/baked/fx, tools/bake/fx.ts)
 *   elimTexture(name, bytes)  one painted texture (game/baked/fx/<name>.rgba)
 *   elimPrepare(state)        after the characters are registered: builds the pools and the victims' rigs
 *                             and plays every look in play once, unseen, so Godot has its pieces
 *                             before the first kill (renderer.warmEliminations)
 *   elimQueue / elimFrame     each step's events; each rendered frame, after the camera's last move
 *
 * Live loads all this only once someone in the match has an effect equipped ("elimination-default"
 * is none); bots never play one. Nothing runs, and nothing is sent, while none is playing.
 */
import { RANKS } from "../../upstream/src/data/rankInsignia";
import { actorRankId } from "./actors";
import type { QualityTier } from "../../upstream/src/rendering/qualityProfiles";
import * as THREE from "three";
import type { Actor, GameState, SimEvent } from "../../upstream/src/simulation/state";
import { equippedEliminationEffect, type EliminationEffectDef, type EliminationLook } from "../../upstream/src/data/eliminationEffects";
import { EliminationEffects, MATCH_CREATURE_SCALE } from "../../upstream/src/rendering/systems/eliminationFx";
import type { FxModelId } from "../../upstream/src/rendering/systems/fxCreatures";
import type { ActorRecord } from "../../upstream/src/rendering/types";
import { currentLanguage } from "../../upstream/src/i18n";
import { FxScene } from "./fxScene";

// --- What a browser loads or paints -----------------------------------------------------------

interface ModelStore {
  models: Map<string, { geometry: THREE.BufferGeometry; glass?: THREE.BufferGeometry }>;
  added: () => void;
}
const store = (): ModelStore => (globalThis as unknown as { __fxModelStore: ModelStore }).__fxModelStore;

interface PackEntry {
  name: string;
  vertexCount: number;
  indexCount: number;
  attributes: Record<string, { offset: number; size: number }>;
  index: { offset: number } | null;
}

/** One baked model into live's own model table, as its loader would leave it. */
export function elimModel(json: string, bin: ArrayBuffer): string {
  const baked = JSON.parse(json) as { id: string; entries: PackEntry[] };
  if (store().models.has(baked.id)) return baked.id;
  const made = baked.entries.map((entry) => {
    const g = new THREE.BufferGeometry();
    g.name = `fx-creature:${baked.id}`;
    for (const [name, a] of Object.entries(entry.attributes)) {
      const data = new Float32Array(bin, a.offset, entry.vertexCount * a.size);
      g.setAttribute(name, name === "skinIndex" ? new THREE.BufferAttribute(Uint16Array.from(data), a.size) : new THREE.BufferAttribute(data.slice(), a.size));
    }
    if (entry.index) g.setIndex(new THREE.BufferAttribute(new Uint32Array(bin, entry.index.offset, entry.indexCount).slice(), 1));
    g.computeBoundingSphere();
    return g;
  });
  const glass = baked.entries.findIndex((e) => e.name === "glass");
  store().models.set(baked.id, glass >= 0 ? { geometry: made[0], glass: made[glass] } : { geometry: made[0] });
  store().added();
  return baked.id;
}

const painted = new Map<string, THREE.Texture>();

export function elimTexture(name: string, bytes: ArrayBuffer): string {
  const head = new DataView(bytes);
  const w = head.getUint32(0, true);
  const h = head.getUint32(4, true);
  const made = paint(name);
  made.image = { data: new Uint8Array(bytes, 8, w * h * 4).slice(), width: w, height: h } as never;
  made.needsUpdate = true;
  return name;
}

/** A painted texture by name: empty until its file is in (every material keeps the same object). */
function paint(name: string): THREE.DataTexture {
  let texture = painted.get(name) as THREE.DataTexture | undefined;
  if (!texture) {
    texture = new THREE.DataTexture(new Uint8Array([255, 255, 255, 0]), 1, 1);
    texture.colorSpace = THREE.SRGBColorSpace;
    texture.magFilter = THREE.LinearFilter;
    texture.minFilter = THREE.LinearFilter;
    painted.set(name, texture);
  }
  return texture;
}

/** eliminationFx.ts puffTexture's canvas: white, its alpha a radial gradient (16,15 r 1 -> 16,16 r 16). */
function puff(): THREE.DataTexture {
  const size = 32;
  const data = new Uint8Array(size * size * 4).fill(255);
  const stops = [
    [0, 1],
    [0.38, 0.9],
    [0.72, 0.35],
    [1, 0]
  ];
  for (let y = 0; y < size; y += 1)
    for (let x = 0; x < size; x += 1) {
      const px = x + 0.5 - 16;
      const py = y + 0.5 - 15;
      // |p - t c| = 1 + 15 t, with c = (0, 1): the larger root.
      const a = 1 - 225;
      const b = -2 * py - 30;
      const c = px * px + py * py - 1;
      const root = Math.sqrt(Math.max(0, b * b - 4 * a * c));
      const t = Math.min(1, Math.max(0, Math.max((-b - root) / (2 * a), (-b + root) / (2 * a))));
      const i = stops.findIndex((s, k) => k > 0 && t <= s[0]);
      const [t0, v0] = stops[i - 1];
      const [t1, v1] = stops[i];
      // (Canvas rows run down; three flips them.)
      data[((size - 1 - y) * size + x) * 4 + 3] = Math.round(255 * (v0 + ((v1 - v0) * (t - t0)) / (t1 - t0)));
    }
  const texture = new THREE.DataTexture(data, size, size, THREE.RGBAFormat);
  texture.colorSpace = THREE.SRGBColorSpace;
  texture.magFilter = THREE.LinearFilter;
  texture.minFilter = THREE.LinearFilter;
  texture.needsUpdate = true;
  return texture;
}

function fileTexture(path: string): THREE.Texture {
  const texture = new THREE.Texture();
  texture.colorSpace = THREE.SRGBColorSpace;
  texture.userData.godotPath = path;
  return texture;
}

const CARD_ASPECT = 1.08 / 1.48;
const mugshots = new Map<string, { poster: THREE.Texture; card: THREE.Texture }>();
const host = globalThis as Record<string, unknown>;
host.__fxTexture = (name: string): THREE.Texture => (name === "puff" ? puff() : name === "header" ? fileTexture(`res://ui/effects/wanted-${currentLanguage()}.png`) : paint(name));
host.__fxMugshot = (id: string) => {
  if (!id) return undefined;
  let shot = mugshots.get(id);
  if (!shot) {
    const poster = fileTexture(`res://ui/mugshots/${id}.webp`);
    const card = fileTexture(`res://ui/mugshots/${id}.webp`);
    card.repeat.set(CARD_ASPECT, 1);
    card.offset.set((1 - CARD_ASPECT) / 2, 0);
    mugshots.set(id, (shot = { poster, card }));
  }
  return shot;
};

const LOOK_MODELS: Partial<Record<EliminationLook, readonly FxModelId[]>> = {
  dragon: ["dragon"],
  phoenix: ["phoenix"],
  shark: ["shark"],
  saucer: ["saucer"],
  flytrap: ["flytrap"],
  firework: ["firework-shell"],
  "air-strike": ["jet", "shell"],
  "mech-stomp": ["mech-foot"],
  "meteor-fall": ["meteor"],
  "spirit-lantern": ["lantern"],
  "raven-flock": ["raven"]
};
const LOOK_TEXTURES: Partial<Record<EliminationLook, readonly string[]>> = {
  "artillery-barrage": ["glow", "smokeA", "smokeB", "flash", "scorch"],
  "card-trick": ["paper"],
  "wanted-poster": ["paper"]
};

// --- The match's effects -----------------------------------------------------------------------

let own: EliminationEffectDef | null = null;
let others = new Map<string, EliminationEffectDef>();
let effects: EliminationEffects | null = null;
let scene: FxScene | null = null;
let queued: SimEvent[] = [];
let characterOf: (actor: Actor) => string = () => "rex";
/** Dev (--elim-tour): every fallen wears this character ("" their own). */
let devVictim = "";
export const elimDevVictim = (id: string): void => void (devVictim = id);
let frames = 0;
let idle = true;
const warmed = new Set<string>();
let sceneLooks = "";
export const elimReport = { plays: [] as string[], frames: 0, maxInstances: 0, maxBatches: 0, maxSingles: 0 };

export function elimPlayerEffect(id: string): void {
  own = equippedEliminationEffect(id);
}

export function elimActorEffects(ids: Record<string, string>): void {
  others = new Map(
    Object.entries(ids).flatMap(([id, effect]) => {
      const def = equippedEliminationEffect(effect);
      return def ? [[id, def] as const] : [];
    })
  );
}

function inPlay(): EliminationEffectDef[] {
  return [...new Set([...(own ? [own] : []), ...others.values()])];
}

/** What these looks need from disk that isn't in yet. */
export function needsOf(looks: readonly EliminationLook[]): { models: string[]; textures: string[] } {
  const models = new Set<string>();
  const textures = new Set<string>();
  for (const look of looks) {
    for (const id of LOOK_MODELS[look] ?? []) if (!store().models.has(id)) models.add(id);
    for (const name of LOOK_TEXTURES[look] ?? []) if (((painted.get(name)?.image as { width?: number } | undefined)?.width ?? 1) <= 1) textures.add(name);
  }
  return { models: [...models], textures: [...textures] };
}

export function elimNeeds(): string {
  return JSON.stringify(needsOf(inPlay().map((e) => e.look)));
}

export interface ElimHooks {
  sound: (look: EliminationLook, x: number, z: number) => void;
  /** A heavy landing near the camera's focus shakes it (renderer: onImpact). */
  shake: (x: number, z: number) => void;
}

const WARM_CAMERA = new THREE.PerspectiveCamera();

/** Settings > Graphics: low plays fewer particles. */
let tier: QualityTier = "medium";
export function elimTier(next: QualityTier): void {
  tier = next;
  effects?.setTier(tier);
}

/** Ready for the match's kills; returns how many looks were played through ("" none in play). */
export function elimPrepare(state: GameState, character: (actor: Actor) => string, hooks: ElimHooks): string {
  queued = [];
  characterOf = (actor) => devVictim || character(actor);
  effects?.clear();
  idle = true;
  const looks = inPlay();
  if (looks.length === 0) return "";
  if (!effects) {
    effects = new EliminationEffects(1, MATCH_CREATURE_SCALE);
    effects.setTier(tier);
  }
  // Godot's side is built anew for every match: the same looks go out again as they are; other ones start over.
  const playing = looks.map((e) => e.id).sort().join(",");
  if (scene && playing === sceneLooks) scene.resend();
  else {
    scene = new FxScene(effects.group);
    sceneLooks = playing;
    warmed.clear();
  }
  const characters = [...new Set(state.actors.map(character))].slice(0, 8);
  effects.onPlay = null;
  effects.onImpact = null;
  // (Promise-based for a browser's frames: here the rigs are built by the first play of each.)
  let played = 0;
  for (const effect of looks) {
    if (warmed.has(effect.id)) continue;
    warmed.add(effect.id);
    effects.play(effect, 0, 0, 0x42a5b8, characters[played % characters.length]);
    for (let t = 0; t < 4.2; t += 0.07) {
      effects.update(0.07);
      scene!.frame(WARM_CAMERA);
    }
    effects.clear();
    played += 1;
  }
  void effects.prepareVictims(characters);
  effects.onPlay = (look, x, z) => {
    elimReport.plays.push(look);
    hooks.sound(look, x, z);
  };
  effects.onImpact = hooks.shake;
  return `${looks.map((e) => e.id).join(",")} (${played} warmed)`;
}

export function elimQueue(events: readonly SimEvent[]): void {
  if (!effects || (!own && others.size === 0)) return;
  for (const e of events) if (e.type === "actorEliminated") queued.push(e);
}

/** renderer.updateScene: handleEvents, then update. Before the actors are posed (the killer's taunt). */
export function elimUpdate(state: GameState, dt: number, inView: (x: number, z: number) => boolean): void {
  if (!effects) return;
  if (queued.length > 0) {
    effects.handleEvents(
      queued,
      state,
      (killerId) => {
        const killer = state.actors.find((actor) => actor.id === killerId);
        if (!killer || killer.zombie) return null;
        return killer.isPlayer ? own : (others.get(killerId) ?? null);
      },
      characterOf,
      Infinity,
      inView,
      (actor) => RANKS.find((rank) => rank.id === actorRankId(actor))!
    );
    queued.length = 0;
  }
  effects.update(dt);
}

export function elimTaunt(actor: Actor, record: ActorRecord): void {
  if (effects) effects.applyKillerTaunt(actor.id, record);
}

export function elimSun(offset: THREE.Vector3): void {
  effects?.setSun(offset);
}

export function elimDescriptors(): string {
  return scene ? scene.descriptors() : "";
}

/** This frame's pieces, or an empty array while nothing plays (one last frame hides the rest). */
export function elimFrame(camera: THREE.Camera, exposure: number): Float32Array {
  if (!effects || !scene) return NONE;
  const playing = effects.activeCount() > 0 || effects.playingCount() > 0 || effects.setPieceCount() > 0 || flying();
  if (!playing && idle) return NONE;
  idle = !playing;
  const out = scene.frame(camera, exposure);
  frames += 1;
  elimReport.frames = frames;
  elimReport.maxBatches = Math.max(elimReport.maxBatches, scene.sent.batches);
  elimReport.maxInstances = Math.max(elimReport.maxInstances, scene.sent.instances);
  elimReport.maxSingles = Math.max(elimReport.maxSingles, scene.sent.singles);
  return out;
}

const NONE = new Float32Array(0);

function flying(): boolean {
  return (effects as unknown as { creatures: { active: boolean }[] }).creatures.some((c) => c.active);
}
