/**
 * A landed canopy folding down (live canopyCollapse.ts) drawn by Godot's GPU instead of reshaped here.
 *
 * Live reshapes every canopy's ~930 vertices each frame of the 0.71 s fold and recomputes its normals:
 * fine with a JIT, but ~5 ms a canopy in JavaScriptCore on a phone, and a whole lobby of bots lands at
 * once (40 canopies: ~190 ms a frame, the drop's freeze). The fold is planned once at touchdown and
 * only blended afterwards, so game/shaders/canopy_fold.gdshaderinc does the blend per vertex.
 *
 * Here: the live DropView runs as it is, except that during the fold its wing geometry is swapped for a
 * stand-in, so collapseWing / computeVertexNormals / computeBoundingSphere do nothing and the mirror
 * sends no vertices. Instead the wing mesh carries userData.fold: the plan (sent once by mirror.ts)
 * and the fold's age each frame (the full fold once it lies on the ground). Each wing's skin layer goes
 * along as the attribute aCanopyLayer (the pile's height uses it).
 * Everything else (the canopy's drift, its lines, shadow, dust, fading, sinking) is live's own code.
 */
import * as THREE from "three";
import type { DropView } from "../../upstream/src/rendering/systems/drop";
import { COLLAPSE, COLLAPSE_SECONDS } from "../../upstream/src/rendering/systems/canopyCollapse";
import { CHORD, SPAN } from "../../upstream/src/rendering/meshes/parachuteMesh";

/** Floats of a plan as mirror.ts sends it (scene_mirror.gd FOLD_FLOATS). */
export const FOLD_FLOATS = 42;

export interface Fold {
  /** The plan (FOLD_FLOATS numbers), null once sent. */
  plan: Float32Array | null;
  /** Seconds into the fold (COLLAPSE_SECONDS: lying on the ground). */
  age: number;
}

interface CanopyLike {
  phase: string;
  age: number;
  wing: THREE.Mesh;
  frame: THREE.Object3D;
  root: THREE.Object3D;
  from: THREE.Vector3;
  geometry: THREE.BufferGeometry;
  shape: { layer: Float32Array; inflated: Float32Array };
  lastYaw: number;
  plan: { pile: THREE.Vector3; drift: THREE.Vector3; billow: THREE.Vector3; up: THREE.Vector3; across: THREE.Vector3 };
  waterLanding: boolean;
}

const nothing = new Float32Array(0);
const standIn = {
  getAttribute: () => ({ array: nothing, needsUpdate: false }),
  computeVertexNormals: () => undefined,
  computeBoundingSphere: () => undefined
};
const inverse = new THREE.Matrix4();
const shift = new THREE.Matrix4();

/** Turns the GPU fold on for this DropView (once, right after it is made). */
export function foldOnGpu(drop: DropView): void {
  const d = drop as unknown as {
    createCanopy: (...a: unknown[]) => CanopyLike;
    startCollapse: (canopy: CanopyLike, ...a: unknown[]) => void;
    animateFallen: (canopy: CanopyLike, dt: number) => void;
  };
  const create = d.createCanopy;
  d.createCanopy = function (this: unknown, ...a: unknown[]): CanopyLike {
    const canopy = create.apply(this, a);
    canopy.geometry.setAttribute("aCanopyLayer", new THREE.BufferAttribute(canopy.shape.layer, 1));
    canopy.wing.name = "canopy-wing";
    return canopy;
  };
  const start = d.startCollapse;
  d.startCollapse = function (this: unknown, canopy: CanopyLike, ...a: unknown[]): void {
    // (Live's reduced motion folds it at once inside startCollapse: the plan must be there first.)
    const fold: Fold = { plan: null, age: 0 };
    canopy.wing.userData.fold = fold;
    // (The fabric's own targets are the shader's to work out: planCollapse plans only the lines here.)
    const geometry = canopy.geometry;
    const shape = canopy.shape;
    canopy.geometry = standIn as unknown as THREE.BufferGeometry;
    canopy.shape = { ...shape, inflated: nothing, layer: nothing };
    try {
      start.call(this, canopy, ...a);
    } finally {
      canopy.geometry = geometry;
      canopy.shape = shape;
    }
    fold.plan = planOf(canopy);
    if (canopy.phase !== "collapsing") fold.age = COLLAPSE_SECONDS;
  };
  const fallen = d.animateFallen;
  d.animateFallen = function (this: unknown, canopy: CanopyLike, dt: number): void {
    const fold = canopy.wing.userData.fold as Fold | undefined;
    if (!fold || canopy.phase !== "collapsing") {
      fallen.call(this, canopy, dt);
      return;
    }
    const geometry = canopy.geometry;
    canopy.geometry = standIn as unknown as THREE.BufferGeometry;
    try {
      fallen.call(this, canopy, dt);
    } finally {
      canopy.geometry = geometry;
    }
    fold.age = canopy.phase === "collapsing" ? Math.min(canopy.age, COLLAPSE_SECONDS) : COLLAPSE_SECONDS;
  };
}

/**
 * The plan as the shader takes it: [0..15] the canopy frame's inverse at touchdown (column-major),
 * [16, 17] forward (x, z), [18..20] pile, [21..23] drift, [24] heap, [25..27] billow, [28..30] up,
 * [31..34] fallSeconds, tipLead, trailingLag, jitter, [35..38] rippleHeight, rippleSpeed, gatherSpan,
 * gatherChord, [39, 40] half span, half chord, [41] 0.
 */
function planOf(canopy: CanopyLike): Float32Array {
  const out = new Float32Array(FOLD_FLOATS);
  // planCollapse took the frame's world matrix at touchdown, the root at `from`. (Reduced motion has
  // already drifted it: the root's own move taken back out.)
  canopy.root.updateMatrixWorld(true);
  shift.makeTranslation(canopy.from.x - canopy.root.position.x, canopy.from.y - canopy.root.position.y, canopy.from.z - canopy.root.position.z);
  inverse.multiplyMatrices(shift, canopy.frame.matrixWorld).invert();
  out.set(inverse.elements, 0);
  const p = canopy.plan;
  // across = right = (-sin h, cos h): forward = (cos h, sin h).
  out[16] = p.across.z;
  out[17] = -p.across.x;
  out.set([p.pile.x, p.pile.y, p.pile.z], 18);
  out.set([p.drift.x, p.drift.y, p.drift.z], 21);
  out[24] = canopy.waterLanding ? COLLAPSE.waterHeap : COLLAPSE.heap;
  out.set([p.billow.x, p.billow.y, p.billow.z], 25);
  out.set([p.up.x, p.up.y, p.up.z], 28);
  out.set([COLLAPSE.fallSeconds, COLLAPSE.tipLead, COLLAPSE.trailingLag, COLLAPSE.jitter], 31);
  out.set([COLLAPSE.rippleHeight, COLLAPSE.rippleSpeed, COLLAPSE.gatherSpan, COLLAPSE.gatherChord], 35);
  out[39] = SPAN / 2;
  out[40] = CHORD / 2;
  return out;
}
