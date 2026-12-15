/**
 * Check for game/shaders/canopy_fold.gdshaderinc: the shader's maths, written out again here line by line,
 * against live's own planCollapse + collapseWing (+ computeVertexNormals) on real canopies, at several ages,
 * headings, frames and on water. Prints the worst position error (m) and the normals' angle error (deg).
 *   node tools/sim/build.mjs tools/sim/canopy_fold_check.ts build/canopy_fold_check.js && node build/canopy_fold_check.js
 */
import * as THREE from "three";
import { buildParachuteShape } from "../../upstream/src/rendering/meshes/parachuteMesh";
import { PARACHUTE_DESIGNS } from "../../upstream/src/data/parachutes";
import { COLLAPSE, COLLAPSE_SECONDS, collapseWing, createCollapsePlan, planCollapse } from "../../upstream/src/rendering/systems/canopyCollapse";
import { CHORD, SPAN } from "../../upstream/src/rendering/meshes/parachuteMesh";

const clamp = (x: number, a: number, b: number) => Math.min(b, Math.max(a, x));
const smoother = (x: number) => {
  const c = clamp(x, 0, 1);
  return c * c * c * (c * (c * 6 - 15) + 10);
};

interface U {
  inverse: THREE.Matrix4;
  forward: [number, number];
  pile: THREE.Vector3;
  drift: THREE.Vector3;
  heap: number;
  billow: THREE.Vector3;
  up: THREE.Vector3;
}
const HS = SPAN / 2;
const HC = CHORD / 2;
function restWorld(u: U, x: number, z: number, skin: number): THREE.Vector3 {
  const s = clamp(z / HS, -1, 1);
  const k = clamp(x / HC, -1, 1);
  const along = x * COLLAPSE.gatherChord + 0.12 * Math.sin(z * 1.6 + 0.6) * (1 - 0.5 * Math.abs(s));
  const span = z * COLLAPSE.gatherSpan * (1 - 0.15 * Math.abs(k)) + 0.06 * Math.sin(x * 2.2);
  const folded = 0.7 + 0.3 * Math.sin(z * 2.9 + x * 1.7);
  const height = 0.03 + u.heap * (1 - s * s) * (0.6 + 0.4 * (1 - Math.abs(k))) * folded + 0.035 * skin;
  const [fx, fz] = u.forward;
  const rx = -fz;
  const rz = fx;
  return new THREE.Vector3(u.pile.x + fx * along + rx * span, u.pile.y + height, u.pile.z + fz * along + rz * span);
}
function fold(u: U, age: number, v: THREE.Vector3, n: THREE.Vector3, skin: number): void {
  const x = v.x;
  const z = v.z;
  const target = restWorld(u, x, z, skin).sub(u.drift).applyMatrix4(u.inverse);
  const s = Math.min(1, Math.abs(z) / HS);
  const trailing = (1 - clamp(x / HC, -1, 1)) / 2;
  const wobble = 0.5 + 0.5 * Math.sin(z * 1.9 + x * 1.3);
  const delay = COLLAPSE.tipLead * (1 - s) + COLLAPSE.trailingLag * trailing + COLLAPSE.jitter * wobble;
  const k = (age - delay) / COLLAPSE.fallSeconds;
  if (k <= 0) return;
  const gather = 1 - (1 - Math.min(1, k)) ** 2;
  const fall = smoother((k - 0.12) / 0.88);
  const mid = k < 1 ? Math.sin(Math.PI * k) : 0;
  const puff = mid * (1 - 0.4 * Math.min(1, Math.abs(z) / HS));
  const ripple = mid * COLLAPSE.rippleHeight * Math.sin(age * COLLAPSE.rippleSpeed + z * 2.4);
  const d = target.clone().sub(v);
  const drop = d.dot(u.up);
  v.add(d.clone().multiplyScalar(gather))
    .add(u.up.clone().multiplyScalar(drop * (fall - gather)))
    .add(u.billow.clone().multiplyScalar(puff))
    .add(u.up.clone().multiplyScalar(ripple));
  const e = 0.05;
  const p0 = restWorld(u, x, z, skin);
  const px = restWorld(u, x + e, z, skin).sub(p0);
  const pz = restWorld(u, x, z + e, skin).sub(p0);
  const lying = new THREE.Vector3().crossVectors(pz, px).normalize();
  if (lying.y < 0) lying.negate();
  lying.applyMatrix3(new THREE.Matrix3().setFromMatrix4(u.inverse)).normalize();
  if (n.dot(u.up) < 0) lying.negate();
  n.lerp(lying, gather).normalize();
}

let worstPos = 0;
let worstPosCase = "";
const angles: number[] = [];
const byLayer: Record<string, number[]> = {};
let cases = 0;
for (const design of PARACHUTE_DESIGNS.slice(0, 6)) {
  const shape = buildParachuteShape(design);
  const geometry = shape.geometry.clone();
  geometry.computeVertexNormals();
  const flyingNormals = new Float32Array((geometry.getAttribute("normal") as THREE.BufferAttribute).array as Float32Array);
  const lines = new Float32Array((shape.lines.getAttribute("position") as THREE.BufferAttribute).array as Float32Array);
  for (const [heading, water, tilt] of [
    [0.3, false, -0.35],
    [2.4, false, -0.2],
    [-1.9, true, -0.35],
    [4.0, false, 0.1]
  ] as [number, boolean, number][]) {
    const root = new THREE.Group();
    root.position.set(12.5, 3.1, -40);
    root.rotation.set(tilt, 0, 0);
    const frame = new THREE.Group();
    frame.rotation.order = "YXZ";
    frame.rotation.set(0.15, -heading, 0.08);
    root.add(frame);
    root.updateMatrixWorld(true);
    const plan = createCollapsePlan(shape.inflated.length, lines.length);
    planCollapse(plan, frame.matrixWorld, heading, 3, -2, 12, -39, water ? 0.31 : 0.02, water, shape.inflated, shape.layer, lines);
    const u: U = {
      inverse: frame.matrixWorld.clone().invert(),
      forward: [plan.across.z, -plan.across.x],
      pile: plan.pile,
      drift: plan.drift,
      heap: water ? COLLAPSE.waterHeap : COLLAPSE.heap,
      billow: plan.billow,
      up: plan.up
    };
    for (const age of [0, 0.05, 0.12, 0.25, 0.4, 0.55, COLLAPSE_SECONDS]) {
      cases += 1;
      const live = new Float32Array(shape.inflated.length);
      collapseWing(live, plan, shape.inflated, age);
      const pos = geometry.getAttribute("position") as THREE.BufferAttribute;
      (pos.array as Float32Array).set(live);
      pos.needsUpdate = true;
      geometry.computeVertexNormals();
      const liveN = geometry.getAttribute("normal") as THREE.BufferAttribute;
      for (let i = 0; i < shape.layer.length; i += 1) {
        const v = new THREE.Vector3(shape.inflated[i * 3], shape.inflated[i * 3 + 1], shape.inflated[i * 3 + 2]);
        const n = new THREE.Vector3(flyingNormals[i * 3], flyingNormals[i * 3 + 1], flyingNormals[i * 3 + 2]);
        fold(u, age, v, n, shape.layer[i]);
        const err = Math.hypot(v.x - live[i * 3], v.y - live[i * 3 + 1], v.z - live[i * 3 + 2]);
        if (err > worstPos) {
          worstPos = err;
          worstPosCase = `${design.id} heading ${heading} age ${age.toFixed(2)} vertex ${i}`;
        }
        if (age === COLLAPSE_SECONDS) {
          const ln = new THREE.Vector3(liveN.getX(i), liveN.getY(i), liveN.getZ(i));
          if (ln.lengthSq() > 0.5) { const a = (Math.acos(clamp(ln.dot(n), -1, 1)) * 180) / Math.PI; angles.push(a); const key = `${shape.layer[i]}:${a > 90 ? 'flip' : 'ok'}:${(flyingNormals[i*3+1] > 0) ? 'nUp' : 'nDown'}`; (byLayer[key] ??= []).push(a); }
        }
      }
    }
  }
}
angles.sort((a, b) => a - b);
const pct = (p: number) => angles[Math.min(angles.length - 1, Math.floor(angles.length * p))].toFixed(1);
const out = typeof print === "function" ? print : console.log;
out(`canopy fold: ${cases} cases, worst position error ${worstPos.toExponential(2)} m (${worstPosCase})`);
out(`lying normals vs live's recomputed: median ${pct(0.5)} deg, 90% ${pct(0.9)}, 99% ${pct(0.99)}, max ${pct(1)}`);
for (const k of Object.keys(byLayer).sort()) out(`${k} ${byLayer[k].length}`);
out(worstPos < 1e-4 ? "POSITIONS OK" : "POSITIONS WRONG");
declare const print: ((s: string) => void) | undefined;
