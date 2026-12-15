/**
 * Elimination effects in the menus: each stage plays one effect on one character, over and over, and
 * Godot draws it in a small see-through picture of its own (game/scripts/ui/fx_stage.gd).
 *
 *   card     a shop card (rendering/shopTurntables.ts): silent, framed by placeEffect for the card's shape
 *   bundle   a bundle card's third act: idle until `fxStageAct` plays it once (actors.ts cardPose)
 *   preview  the Inventory's Effects tab and the big previews (characterStage.ts showEliminationEffect):
 *            framed by EFFECT_PREVIEW_VIEW over the screen's own view, heard each time it plays
 *
 *   fxStageNeeds(effect)                 JSON { models, textures } to hand over first (elimModel / elimTexture)
 *   fxStageShow(json {slot, kind, effect, character, view?, order?, silent?})   "" for effect clears the slot
 *   fxStageFrame([slot, dt, aspect])     steps it; fxStageOut: [camera 12 (world matrix), fov, then FxScene.frame]
 *   fxStageDescriptors(slot)             FxScene.descriptors
 */
import * as THREE from "three";
import { eliminationEffectDuration, equippedEliminationEffect, type EliminationEffectDef } from "../../upstream/src/data/eliminationEffects";
import { getCharacterDesign } from "../../upstream/src/data/characters";
import { EliminationEffects } from "../../upstream/src/rendering/systems/eliminationFx";
import * as turntables from "../../upstream/src/rendering/shopTurntables";
import * as characterStage from "../../upstream/src/rendering/characters/characterStage";
import { playEffectPreview, stopEffectPreview } from "../../upstream/src/audio/effectPreviewSound";
import { FxScene } from "./fxScene";
import { needsOf } from "./elimFx";

type Look = EliminationEffectDef["look"];
/** (build.mjs effectStages exports these; in the live files they are private.) */
const cards = turntables as unknown as {
  cardLoopSeconds: (effect: EliminationEffectDef) => number;
  placeEffect: (camera: THREE.PerspectiveCamera, effect: EliminationEffectDef, scale?: number) => void;
  CARD_VICTIM_FACING: number;
  CARD_APPROACH: Partial<Record<Look, number>>;
  SOLO_CARD_LOOKS: ReadonlySet<Look>;
  BUNDLE_EFFECT_FRAME: Partial<Record<Look, number>>;
  BUNDLE_EFFECT_PREROLL: Partial<Record<Look, number>>;
  BUNDLE_EFFECT_TAIL_CUT: number;
};
const previews = characterStage as unknown as {
  previewSeconds: (effect: EliminationEffectDef) => number;
  stageCameraTurn: (yaw: number) => number;
  EFFECT_PREVIEW_VIEW: Record<Look, { zoom: number; focusY: number; yaw?: number }>;
};

interface View {
  yaw: number;
  zoom: number;
  focusY: number;
  liftY: number;
}
interface Stage {
  kind: "card" | "bundle" | "preview";
  effect: EliminationEffectDef;
  character: string;
  effects: EliminationEffects;
  scene: FxScene;
  camera: THREE.PerspectiveCamera;
  view: View;
  silent: boolean;
  /** Seconds until it plays again (counted only while drawn). */
  replayIn: number;
  /** A card's head start still to run (its own beat): a few steps a frame, nothing shown until it is done. */
  preroll: number;
  out: Float32Array;
}
const stages = new Map<number, Stage>();
/**
 * EliminationEffects let go by a stage, kept for the next: building one cost a phone 60-600 ms (its pools, victims,
 * set pieces), every time a card came on screen. "low": cards and bundles (half pools, the low camera); "full":
 * previews. A few of each, cleared.
 */
const spare: Record<"low" | "full", EliminationEffects[]> = { low: [], full: [] };
const SPARE_MAX = 6;
const poolOf = (kind: Stage["kind"]): "low" | "full" => (kind === "preview" ? "full" : "low");

function release(stage: Stage): void {
  const pool = spare[poolOf(stage.kind)];
  if (pool.length >= SPARE_MAX) return;
  stage.effects.clear();
  stage.effects.group.removeFromParent();
  pool.push(stage.effects);
}

function effectsFor(kind: Stage["kind"]): EliminationEffects {
  const kept = spare[poolOf(kind)].pop();
  if (kept) return kept;
  const effects = new EliminationEffects(...((kind === "preview" ? [] : [0.5]) as [number?]));
  if (kind !== "preview") effects.setLowCamera(true);
  return effects;
}

/** Builds one "low" set ahead (behind a cover), so the first card with an effect doesn't. */
export function fxStageWarm(): string {
  if (spare.low.length === 0) spare.low.push(effectsFor("card"));
  return "";
}

export function fxStageNeeds(id: string): string {
  const effect = equippedEliminationEffect(id);
  return JSON.stringify(effect ? needsOf([effect.look]) : { models: [], textures: [] });
}

export function fxStageShow(json: string): string {
  const o = JSON.parse(json) as { slot: number; kind: Stage["kind"]; effect: string; character: string; view?: View; order?: number; silent?: boolean };
  const was = stages.get(o.slot);
  const effect = o.effect ? equippedEliminationEffect(o.effect) : null;
  if (was?.kind === "preview" && !was.silent) stopEffectPreview();
  if (was) {
    stages.delete(o.slot);
    release(was);
  }
  if (!effect) return "";
  const camera = new THREE.PerspectiveCamera(o.kind === "preview" ? 26 : 42, 1, 0.1, 100);
  const effects = effectsFor(o.kind);
  const stage: Stage = {
    kind: o.kind,
    effect,
    character: o.character,
    effects,
    scene: new FxScene(effects.group, false),
    camera,
    view: o.view ?? { yaw: 0.3, zoom: 1.35, focusY: 1.25, liftY: 0.05 },
    silent: o.silent === true,
    replayIn: 0,
    preroll: 0,
    out: new Float32Array(0)
  };
  stages.set(o.slot, stage);
  if (o.kind === "preview" || o.kind === "bundle") return effect.id;
  // Each card starts at a beat of its own, its first picture already full.
  const order = o.order ?? 0;
  const phase = cards.SOLO_CARD_LOOKS.has(effect.look) ? (order % 3) * 0.18 : (order % 5) * 0.28;
  playCard(stage);
  // (Run in fxStageFrame a few steps a frame: all at once cost a phone ~60 ms as each card came on screen.)
  stage.preroll = phase;
  stage.replayIn = Math.max(0.6, cards.cardLoopSeconds(effect) - phase);
  return effect.id;
}

function playCard(stage: Stage): void {
  stage.effects.play(
    stage.effect,
    0,
    0,
    getCharacterDesign(stage.character).trim,
    stage.character,
    cards.CARD_VICTIM_FACING,
    cards.CARD_APPROACH[stage.effect.look] ?? 0
  );
}

/** A bundle card's effect act begins (true) or ends: how long it lasts (nextAct). */
export function fxStageAct(slot: number, plays: boolean): number {
  const stage = stages.get(slot);
  if (!stage) return 0;
  if (!plays) {
    stage.effects.clear();
    return 0;
  }
  playCard(stage);
  const preroll = cards.BUNDLE_EFFECT_PREROLL[stage.effect.look] ?? 0;
  for (let elapsed = 0; elapsed < preroll; elapsed += 1 / 30) stage.effects.update(1 / 30);
  return eliminationEffectDuration(stage.effect) - cards.BUNDLE_EFFECT_TAIL_CUT - preroll;
}

/** characterStage.placeCamera with an effect on (no scenery). */
function placePreview(stage: Stage): void {
  const look = previews.EFFECT_PREVIEW_VIEW[stage.effect.look];
  const zoom = stage.view.zoom * look.zoom;
  const distance = 9.2 * zoom;
  const yaw = look.yaw ?? stage.view.yaw;
  stage.camera.position.set(Math.cos(yaw) * distance, look.focusY + 0.9 * zoom, Math.sin(yaw) * distance);
  stage.camera.lookAt(0, look.focusY + stage.view.liftY, 0);
}

/** Steps of a card's head start run per frame. */
const PREROLL_STEPS = 6;

export function fxStageFrame(input: Float64Array): Float32Array {
  const stage = stages.get(input[0]);
  if (!stage) return NONE;
  if (stage.preroll > 0) {
    for (let i = 0; i < PREROLL_STEPS && stage.preroll > 0; i++) {
      stage.effects.update(1 / 30);
      stage.preroll -= 1 / 30;
    }
    if (stage.preroll > 0) return NONE;
  }
  const { effects, effect, camera } = stage;
  const dt = Math.min(stage.kind === "preview" ? 0.05 : 0.1, input[1]);
  camera.aspect = input[2] || 1;
  if (stage.kind === "preview") {
    stage.replayIn -= dt;
    if (stage.replayIn <= 0) {
      effects.clear();
      // Face the camera with the same small turn the hero idles at.
      const yaw = previews.EFFECT_PREVIEW_VIEW[effect.look].yaw ?? stage.view.yaw;
      effects.setLowCamera(true, previews.stageCameraTurn(yaw));
      effects.play(effect, 0, 0, getCharacterDesign(stage.character).trim, stage.character, -yaw + 0.25, effect.look === "air-strike" ? yaw - 0.42 : 0);
      stage.replayIn = previews.previewSeconds(effect);
      if (!stage.silent) playEffectPreview(effect.look);
    }
    placePreview(stage);
  } else {
    if (stage.kind === "card") {
      stage.replayIn -= dt;
      if (stage.replayIn <= 0) {
        playCard(stage);
        stage.replayIn = cards.cardLoopSeconds(effect);
      }
    }
    cards.placeEffect(camera, effect, stage.kind === "bundle" ? (cards.BUNDLE_EFFECT_FRAME[effect.look] ?? 0.94) : 1);
  }
  effects.update(dt);
  camera.updateProjectionMatrix();
  camera.updateMatrixWorld(true);
  const frame = stage.scene.frame(camera);
  if (stage.out.length < frame.length + 13) stage.out = new Float32Array(Math.ceil((frame.length + 13) * 1.5));
  const e = camera.matrixWorld.elements;
  for (let c = 0; c < 4; c += 1) for (let r = 0; r < 3; r += 1) stage.out[c * 3 + r] = e[c * 4 + r];
  stage.out[12] = camera.fov;
  stage.out.set(frame, 13);
  return stage.out.subarray(0, frame.length + 13);
}

const NONE = new Float32Array(0);

export function fxStageDescriptors(slot: string): string {
  return stages.get(Number(slot))?.scene.descriptors() ?? "";
}
