/**
 * Live 3D peeking Rex over the "What's New" pop-up (live ui/components/rexPeek.ts, rexPeekData.ts,
 * rendering/characters/rexPeekScene.ts, rexPeekMotion.ts, rexPeekHands.ts).
 *
 * Runs live's own RexPeekController (analytical springs, rise, watch, next/back/replay, film tracking,
 * hit reactions, blinks, weight shifts) and RexPeekScene (high-detail Rex rig with smoothed front-of-face
 * normals and stripped original hand triangles, 2-bone arm IK, procedural gripping hands with GPU morph
 * targets). Nothing is drawn in JS: Godot (game/scripts/ui/rex_peek_stage.gd) imports the meshes once
 * via threeExport and draws back + front SubViewports each frame.
 *
 *   rexPeekOpen(text, bin)   text = ("1"|"0") + rex.json; bin = rex.bin. Builds RexPeekScene + controller,
 *                            exports smoothed/stripped body + procedural hands (with morphs) in threeExportBytes,
 *                            returns JSON { metrics, config, riseDelayMs, boneOrder, joints, roughness, scene }.
 *   rexPeekStep(dtSec)       advances motion & applies pose into reusable Float32Array `rexPeekOut` (zero allocs).
 *   rexPeekDo(json)          { op: "action"|"slide"|"drag"|"film"|"loop"|"hit"|"reduced"|"invalidate"|"stop"|"release" }
 */
import * as THREE from "three";
import type { CharacterAsset } from "../../upstream/src/rendering/characters/characterAssets";
import type { BoneName } from "../../upstream/src/rendering/characters/skeleton";
import { PEEK_CONFIG, RexPeekScene } from "../../upstream/src/rendering/characters/rexPeekScene";
import {
  RISE_MIN_DELAY_MS,
  RexPeekController,
  type PeekHandPose,
  type RexActionKind
} from "../../upstream/src/rendering/characters/rexPeekMotion";
import { REX_PEEK_METRICS } from "../../upstream/src/ui/components/rexPeekData";
import { exportNodes } from "./threeExport";

interface PackEntry {
  name: string;
  vertexCount: number;
  indexCount: number;
  attributes: Record<string, { offset: number; size: number }>;
  index: { offset: number } | null;
}

interface BakedRex {
  id: string;
  joints: Record<string, number[]>;
  digitJoints: Record<string, number[]> | null;
  height: number;
  body: CharacterAsset["body"];
  boneOrder: { low: BoneName[]; high: BoneName[] };
  material: { color: number; roughness: number; metalness: number; vertexColors: boolean };
  entries: PackEntry[];
}

interface HandSnapshot {
  offsetX: number;
  offsetY: number;
  offsetZ: number;
  pitch: number;
  yaw: number;
  roll: number;
  open: number;
  squeeze: number;
  frontVisible: boolean;
}

function makeSnapshot(): HandSnapshot {
  return { offsetX: NaN, offsetY: NaN, offsetZ: NaN, pitch: NaN, yaw: NaN, roll: NaN, open: NaN, squeeze: NaN, frontVisible: false };
}

function handDiffers(a: HandSnapshot, b: PeekHandPose): boolean {
  const eps = 5e-4;
  return (
    a.frontVisible !== b.frontVisible ||
    Math.abs(a.offsetX - b.offsetX) > eps ||
    Math.abs(a.offsetY - b.offsetY) > eps ||
    Math.abs(a.offsetZ - b.offsetZ) > eps ||
    Math.abs(a.pitch - b.pitch) > eps ||
    Math.abs(a.yaw - b.yaw) > eps ||
    Math.abs(a.roll - b.roll) > eps ||
    Math.abs(a.open - b.open) > eps ||
    Math.abs(a.squeeze - b.squeeze) > eps
  );
}

function copyHandSnapshot(dst: HandSnapshot, src: PeekHandPose): void {
  dst.offsetX = src.offsetX;
  dst.offsetY = src.offsetY;
  dst.offsetZ = src.offsetZ;
  dst.pitch = src.pitch;
  dst.yaw = src.yaw;
  dst.roll = src.roll;
  dst.open = src.open;
  dst.squeeze = src.squeeze;
  dst.frontVisible = src.frontVisible;
}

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

const MAX_STEP_DT_SEC = 0.1; // rexPeek.ts MAX_STEP_DT_MS = 100
const rootInv = new THREE.Matrix4();
const localMat = new THREE.Matrix4();

let scene: RexPeekScene | null = null;
let controller: RexPeekController | null = null;
let bones: THREE.Object3D[] = [];
let out = new Float32Array(0);
let reduced = false;
let riseStarted = false;
let stopped = false;
let elapsedMs = 0;
let forceFront = true;
let exportPendingClear = false;
const lastFrontL = makeSnapshot();
const lastFrontR = makeSnapshot();

function disposeSession(): void {
  controller?.cancelAll();
  scene?.dispose();
  scene = null;
  controller = null;
  bones = [];
  out = new Float32Array(0);
  reduced = false;
  riseStarted = false;
  stopped = false;
  elapsedMs = 0;
  forceFront = true;
  exportPendingClear = false;
  lastFrontL.offsetX = NaN;
  lastFrontR.offsetX = NaN;
  (globalThis as Record<string, unknown>).rexPeekOut = out;
  (globalThis as Record<string, unknown>).threeExportBytes = new Uint8Array(0);
}

/**
 * Builds live's RexPeekScene on Rex's high-detail baked mesh (without retaining a permanent high-LOD
 * copy in actors.ts) and exports the smoothed/hand-stripped body + procedural gripping hands with morphs.
 */
export function rexPeekOpen(text: string, bin: ArrayBuffer): string {
  disposeSession();
  if (!text || bin.byteLength === 0) return "";
  const isReduced = text.startsWith("1");
  const baked = JSON.parse(text.slice(1)) as BakedRex;
  const highEntry = baked.entries.find((e) => e.name === "high") ?? baked.entries.find((e) => e.name === "low");
  if (!highEntry) throw new Error("rexPeekOpen: rex has no high or low entry");

  const highGeom = geometryFrom(highEntry, bin);
  const boneOrder = baked.boneOrder.high ?? baked.boneOrder.low;
  const highLod = { geometry: highGeom, boneOrder };
  const tempMat = new THREE.MeshStandardMaterial({
    color: baked.material.color,
    roughness: baked.material.roughness,
    metalness: baked.material.metalness
  });
  const vec = (a: number[]): THREE.Vector3 => new THREE.Vector3(a[0], a[1], a[2]);
  const tempAsset: CharacterAsset = {
    lods: { low: highLod, high: highLod },
    material: tempMat,
    joints: Object.fromEntries(Object.entries(baked.joints).map(([k, v]) => [k, vec(v)])) as CharacterAsset["joints"],
    digitJoints: baked.digitJoints ? Object.fromEntries(Object.entries(baked.digitJoints).map(([k, v]) => [k, vec(v)])) : undefined,
    height: baked.height,
    body: baked.body,
    wornProps: []
  };

  // Temporarily expose the high-LOD Rex asset so RexPeekScene runs buildCharacter(..., detail: "high") on it.
  const g = globalThis as Record<string, unknown>;
  const prevLookup = g.__characterAsset as ((id: string) => CharacterAsset | undefined) | undefined;
  g.__characterAsset = (id: string) => (id === "rex" ? tempAsset : prevLookup?.(id));
  try {
    scene = new RexPeekScene();
  } finally {
    g.__characterAsset = prevLookup;
    // RexPeekScene cloned rig.mesh.geometry (smoothed face normals + stripped hands) and material.
    highGeom.dispose();
    tempMat.dispose();
  }

  const byName = new Map<string, THREE.Object3D>();
  scene.rig.root.traverse((node) => {
    if ((node as THREE.Bone).isBone) byName.set(node.name, node);
  });
  bones = boneOrder.map((name) => byName.get(name) ?? scene!.rig.root);

  reduced = isReduced;
  riseStarted = isReduced;
  stopped = false;
  elapsedMs = 0;
  forceFront = true;
  exportPendingClear = false;
  lastFrontL.offsetX = NaN;
  lastFrontR.offsetX = NaN;

  controller = new RexPeekController(isReduced ? "watch" : "rise", 0);
  scene.applyPose(controller.pose);

  out = new Float32Array(56 + bones.length * 12);
  g.rexPeekOut = out;

  // Export smoothed/stripped high-detail body (node 0) and procedural hands with morphs (nodes 1..4).
  scene.scene.updateMatrixWorld(true);
  const exported = exportNodes(
    [scene.rig.mesh, scene.handR.gloveMesh, scene.handR.skinMesh, scene.handL.gloveMesh, scene.handL.skinMesh],
    false
  );
  exportPendingClear = true;

  return JSON.stringify({
    metrics: REX_PEEK_METRICS,
    config: PEEK_CONFIG,
    riseDelayMs: RISE_MIN_DELAY_MS,
    boneOrder,
    joints: baked.joints,
    digitJoints: baked.digitJoints,
    roughness: baked.material.roughness,
    vertexColors: baked.material.vertexColors,
    scene: JSON.parse(exported)
  });
}

/**
 * Advances live's RexPeekController by `dtSec` seconds, applies the pose to RexPeekScene, and packs
 * transforms, morph weights, face parameters and skeleton bones into reusable `rexPeekOut`.
 */
export function rexPeekStep(dtText: string): void {
  const g = globalThis as Record<string, unknown>;
  if (!scene || !controller) {
    g.rexPeekOut = new Float32Array(0);
    return;
  }
  if (exportPendingClear) {
    exportPendingClear = false;
    g.threeExportBytes = new Uint8Array(0);
  }

  const rawDt = Number(dtText);
  const dt = Number.isFinite(rawDt) && rawDt > 0 ? Math.min(MAX_STEP_DT_SEC, rawDt) : 0;

  if (!stopped) {
    elapsedMs += dt * 1000;
    if (!riseStarted) {
      if (elapsedMs >= RISE_MIN_DELAY_MS) {
        riseStarted = true;
        forceFront = true;
      }
    } else if (!reduced && dt > 0) {
      controller.step(dt);
    }
  }

  const pose = controller.pose;
  scene.applyPose(pose);

  const frontDirty =
    forceFront ||
    handDiffers(lastFrontL, pose.handL) ||
    handDiffers(lastFrontR, pose.handR);
  if (riseStarted && frontDirty) {
    copyHandSnapshot(lastFrontL, pose.handL);
    copyHandSnapshot(lastFrontR, pose.handR);
    forceFront = false;
  }

  let at = 0;
  out[at++] = riseStarted ? 1 : 0;
  out[at++] = frontDirty ? 1 : 0;
  out[at++] = pose.handR.frontVisible ? 1 : 0;
  out[at++] = pose.handL.frontVisible ? 1 : 0;
  out[at++] = pose.handR.open;
  out[at++] = pose.handR.squeeze;
  out[at++] = pose.handL.open;
  out[at++] = pose.handL.squeeze;
  at = writeMatrix(out, at, scene.handR.group.matrixWorld);
  at = writeMatrix(out, at, scene.handL.group.matrixWorld);

  const f = pose.face;
  out[at++] = f.lidL;
  out[at++] = f.lidR;
  out[at++] = f.botL;
  out[at++] = f.botR;
  out[at++] = f.gazeX;
  out[at++] = f.gazeY;
  out[at++] = f.browL;
  out[at++] = f.browR;
  out[at++] = f.tilt;
  out[at++] = f.smile;
  out[at++] = f.smirk;

  at = writeMatrix(out, at, scene.rig.root.matrixWorld);
  out[at++] = bones.length;
  rootInv.copy(scene.rig.root.matrixWorld).invert();
  for (let i = 0; i < bones.length; i += 1) {
    localMat.multiplyMatrices(rootInv, bones[i].matrixWorld);
    at = writeMatrix(out, at, localMat);
  }
  g.rexPeekOut = out;
}

export function rexPeekDo(json: string): string {
  const o = JSON.parse(json || "{}") as {
    op?: string;
    kind?: RexActionKind;
    dir?: number;
    ratio?: number;
    x?: number;
    y?: number;
    stage?: "rest" | "aim" | "fire";
    on?: boolean;
  };
  switch (o.op) {
    case "action":
      if (controller && !reduced && !stopped && (o.kind === "next" || o.kind === "back" || o.kind === "replay")) {
        controller.triggerAction(o.kind);
      }
      return "";
    case "slide":
      if (controller && !reduced && !stopped) {
        controller.triggerAction((o.dir ?? 1) > 0 ? "next" : "back");
      }
      return "";
    case "drag":
      if (controller && riseStarted && !reduced && !stopped) {
        controller.setDragRatio(typeof o.ratio === "number" ? o.ratio : 0);
      }
      return "";
    case "film":
      if (controller && riseStarted && !reduced && !stopped) {
        controller.setFilmMotion(
          typeof o.x === "number" ? o.x : 0,
          typeof o.y === "number" ? o.y : 0,
          o.stage === "aim" || o.stage === "fire" ? o.stage : "rest"
        );
      }
      return "";
    case "loop":
      controller?.onFilmLoop();
      return "";
    case "hit":
      if (controller && riseStarted && !reduced && !stopped) {
        controller.triggerReact(elapsedMs);
      }
      return "";
    case "reduced": {
      const next = o.on === true;
      if (next === reduced || !controller) return "";
      reduced = next;
      if (next) {
        controller.reset("watch", 0);
        riseStarted = true;
        forceFront = true;
      } else {
        riseStarted = true;
        forceFront = true;
      }
      return "";
    }
    case "invalidate":
      forceFront = true;
      return "";
    case "stop":
      stopped = true;
      controller?.cancelAll();
      return "";
    case "release":
      disposeSession();
      return "";
  }
  return "";
}
