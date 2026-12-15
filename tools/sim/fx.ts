/**
 * The live game's instanced effect systems (ImpactEffects: muzzle flashes, tracer ends, hit sparks,
 * stars, casings, explosions, smoke, debris, scorch marks) run here on the worker thread, fed by the
 * simulation events of each step, exactly as RenderApp.updateScene feeds them. Godot mirrors their
 * instanced meshes (game/scripts/render/fx_mirror.gd): descriptors once, instance data every frame.
 *
 *   fxQueue(events)       called by matchStep with each step's events (capped like the renderer)
 *   fxFrame(input)        input: [dt, camera matrixWorld 16 (column-major), projection 16, playerIndex]
 *                         -> sets globalThis.fxOut (Float32Array):
 *                            [mesh count, per mesh: id, visible count, 12 x mesh matrixWorld (Godot
 *                             basis/origin order), then count x 20 floats (Godot MultiMesh buffer:
 *                             3x4 row-major transform, colour rgba, custom rgba)]
 *   fxDescriptors()       JSON of instanced meshes not yet described (threeExport), or "" if none;
 *                         bytes in threeExportBytes; ids in the order listed
 */
import * as THREE from "three";
import type { GameState } from "../../upstream/src/simulation/state";
import type { SimEvent } from "../../upstream/src/simulation/events";
import { ImpactEffects } from "../../upstream/src/rendering/systems/impacts";
import { exportNodes } from "./threeExport";
import { houseRoofOpacity } from "./houses";

/** RenderApp's MAX_QUEUED_EVENTS: after a stall only the newest events become visuals. */
const MAX_QUEUED_EVENTS = 96;

let impacts: ImpactEffects | null = null;
const queued: SimEvent[] = [];
const ids = new Map<THREE.InstancedMesh, number>();
const meshes: THREE.InstancedMesh[] = [];
let described = 0;
const camera = new THREE.PerspectiveCamera();
let out = new Float32Array(1024);

export function fxReset(): void {
  impacts?.clear();
  queued.length = 0;
}

function ensure(): ImpactEffects {
  if (!impacts) {
    impacts = new ImpactEffects();
    impacts.group.updateMatrixWorld(true);
  }
  return impacts;
}

/** The live ImpactEffects (supply crates burst into its debris: supplyDrops.ts handleEvents). */
export function fxEffects(): ImpactEffects {
  return ensure();
}

export function fxQueue(events: readonly SimEvent[]): void {
  for (const e of events) queued.push(e);
  if (queued.length > MAX_QUEUED_EVENTS) queued.splice(0, queued.length - MAX_QUEUED_EVENTS);
}

function scan(group: THREE.Object3D): void {
  group.traverse((node) => {
    const mesh = node as THREE.InstancedMesh;
    if (mesh.isInstancedMesh && !ids.has(mesh)) {
      ids.set(mesh, meshes.length);
      meshes.push(mesh);
    }
  });
}

export function fxDescriptors(): string {
  if (impacts) scan(impacts.group);
  if (described >= meshes.length) return "";
  const fresh = meshes.slice(described);
  const first = described;
  described = meshes.length;
  return JSON.stringify({ first, scene: JSON.parse(exportNodes(fresh)) });
}

/** What the last events did to the local player (ImpactEffects.handleEvents), for the camera's shake. */
let hits: ReturnType<ImpactEffects["handleEvents"]> | null = null;
export function takeHits(): ReturnType<ImpactEffects["handleEvents"]> | null {
  const taken = hits;
  hits = null;
  return taken;
}

/** `view`: the live camera rig's camera (view.ts), when it films the match; else the input's matrices. */
export function fxFrame(state: GameState | null, input: Float64Array, view?: THREE.PerspectiveCamera | null): void {
  const fx = ensure();
  if (!state) return;
  const dt = input[0];
  if (view) {
    view.updateMatrixWorld();
    camera.matrixWorld.copy(view.matrixWorld);
    camera.projectionMatrix.copy(view.projectionMatrix);
  } else {
    camera.matrixWorld.fromArray(input, 1);
    camera.projectionMatrix.fromArray(input, 17);
  }
  camera.matrixWorldInverse.copy(camera.matrixWorld).invert();
  camera.projectionMatrixInverse.copy(camera.projectionMatrix).invert();
  camera.matrixAutoUpdate = false;
  const player = state.actors[input[33] | 0] ?? state.actors.find((a) => a.isPlayer);
  if (queued.length > 0 && player) {
    fx.setView(camera);
    hits = fx.handleEvents(queued, state, player.id);
    queued.length = 0;
  }
  fx.update(dt, houseRoofOpacity, camera);
  scan(fx.group);
  // Size: header + per mesh 14 + instances x 20.
  let size = 1;
  for (const mesh of meshes) size += 14 + (mesh.visible ? mesh.count : 0) * 20;
  if (out.length < size) out = new Float32Array(Math.ceil(size * 1.5));
  let at = 1;
  let listed = 0;
  for (let id = 0; id < described; id += 1) {
    const mesh = meshes[id];
    const count = mesh.visible ? mesh.count : 0;
    out[at++] = id;
    out[at++] = count;
    mesh.updateWorldMatrix(true, false);
    at = writeBasis(out, at, mesh.matrixWorld);
    listed += 1;
    if (count === 0) continue;
    const m = mesh.instanceMatrix.array as Float32Array;
    const c = mesh.instanceColor?.array as Float32Array | undefined;
    const lookAttr = mesh.geometry.getAttribute("overlayLook") as THREE.BufferAttribute | undefined;
    const l = lookAttr?.array as Float32Array | undefined;
    for (let i = 0; i < count; i += 1) {
      const k = i * 16;
      // three column-major 4x4 -> Godot 3x4 row-major
      out[at++] = m[k];
      out[at++] = m[k + 4];
      out[at++] = m[k + 8];
      out[at++] = m[k + 12];
      out[at++] = m[k + 1];
      out[at++] = m[k + 5];
      out[at++] = m[k + 9];
      out[at++] = m[k + 13];
      out[at++] = m[k + 2];
      out[at++] = m[k + 6];
      out[at++] = m[k + 10];
      out[at++] = m[k + 14];
      out[at++] = c ? c[i * 3] : 1;
      out[at++] = c ? c[i * 3 + 1] : 1;
      out[at++] = c ? c[i * 3 + 2] : 1;
      out[at++] = l ? l[i * 3] : 1;
      out[at++] = l ? l[i * 3 + 1] : 1;
      out[at++] = l ? l[i * 3 + 2] : 1;
      out[at++] = 0;
      out[at++] = 0;
    }
  }
  out[0] = listed;
  (globalThis as Record<string, unknown>).fxOut = out.subarray(0, at);
}

function writeBasis(target: Float32Array, at: number, m: THREE.Matrix4): number {
  const e = m.elements;
  target[at++] = e[0];
  target[at++] = e[1];
  target[at++] = e[2];
  target[at++] = e[4];
  target[at++] = e[5];
  target[at++] = e[6];
  target[at++] = e[8];
  target[at++] = e[9];
  target[at++] = e[10];
  target[at++] = e[12];
  target[at++] = e[13];
  target[at++] = e[14];
  return at;
}
