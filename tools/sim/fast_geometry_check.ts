/**
 * fastGeometry.ts against three's own, bit for bit, on three's shapes turned and stretched:
 *   node tools/sim/build.mjs tools/sim/fast_geometry_check.ts build/fast_geometry_check.js && node build/fast_geometry_check.js
 */
import { own } from "./threeOwn";
import "./fastGeometry";
import * as THREE from "three";
import { RoundedBoxGeometry } from "three/addons/geometries/RoundedBoxGeometry.js";

let seed = 7;
const random = (): number => {
  seed = (seed * 1103515245 + 12345) & 0x7fffffff;
  return seed / 0x7fffffff;
};
let checked = 0;
const same = (what: string, a: ArrayLike<number>, b: ArrayLike<number>): void => {
  checked += 1;
  for (let i = 0; i < Math.max(a.length, b.length); i++) if (!(a[i] === b[i] || (Number.isNaN(a[i]) && Number.isNaN(b[i])))) throw new Error(`${what}: ${i}: ${a[i]} / ${b[i]}`);
};
const fast = { geometry: THREE.BufferGeometry.prototype, attribute: THREE.BufferAttribute.prototype, box: THREE.Box3.prototype };
const shapes: [string, () => THREE.BufferGeometry][] = [
  ["sphere", () => new THREE.SphereGeometry(1.3, 40, 22)],
  ["icosahedron", () => new THREE.IcosahedronGeometry(0.8, 3)],
  ["torus", () => new THREE.TorusGeometry(1, 0.3, 12, 40)],
  ["box", () => new THREE.BoxGeometry(1, 2, 3, 4, 5, 6)],
  ["ring", () => new THREE.RingGeometry(0.4, 1, 48)],
  ["cone", () => new THREE.ConeGeometry(1, 2, 17, 3)],
  ["empty", () => new THREE.BufferGeometry().setAttribute("position", new THREE.BufferAttribute(new Float32Array(0), 3)).setIndex([])],
  ["broken", () => { const g = new THREE.SphereGeometry(1, 6, 5); g.attributes.position.setX(4, Number.NaN); return g; }],
  ["corner twice", () => { const g = new THREE.SphereGeometry(1, 6, 5); g.index!.setX(1, g.index!.getX(0)); return g; }]
];
const log = console.error;
console.error = () => {};   // (three reports the broken one; both do)
for (const [name, build] of shapes) {
  for (let turn = 0; turn < 12; turn++) {
    const m = new THREE.Matrix4().compose(
      new THREE.Vector3(random() * 9 - 4, random() * 9 - 4, random() * 9 - 4),
      new THREE.Quaternion(random() - 0.5, random() - 0.5, random() - 0.5, random()).normalize(),
      new THREE.Vector3(0.1 + random() * 3, 0.1 + random() * 3, 0.1 + random() * 3)
    );
    if (turn > 8) m.elements[3] = random() * 0.1;
    const n = new THREE.Matrix3().getNormalMatrix(m);
    const a = build(), b = build();
    fast.attribute.applyMatrix4.call(a.attributes.position, m);
    own.applyMatrix4.call(b.attributes.position, m);
    same(`${name} moved`, a.attributes.position.array, b.attributes.position.array);
    if (a.attributes.normal) {
      fast.attribute.applyNormalMatrix.call(a.attributes.normal, n);
      own.applyNormalMatrix.call(b.attributes.normal, n);
      same(`${name} normals turned`, a.attributes.normal.array, b.attributes.normal.array);
    }
    if (turn % 2) { a.deleteAttribute("normal"); b.deleteAttribute("normal"); }
    fast.geometry.computeVertexNormals.call(a);
    // (three's own calls this.normalizeNormals: its own one there.)
    (b as unknown as { normalizeNormals: () => void }).normalizeNormals = own.normalizeNormals;
    own.computeVertexNormals.call(b);
    same(`${name} normals`, a.attributes.normal.array, b.attributes.normal.array);
    const ba = fast.box.setFromBufferAttribute.call(new THREE.Box3(), a.attributes.position as THREE.BufferAttribute);
    const bb = own.box.call(new THREE.Box3(), b.attributes.position as THREE.BufferAttribute);
    same(`${name} box`, [...ba.min.toArray(), ...ba.max.toArray()], [...bb.min.toArray(), ...bb.max.toArray()]);
    fast.geometry.computeBoundingSphere.call(a);
    const replaced = THREE.Box3.prototype.setFromBufferAttribute;
    THREE.Box3.prototype.setFromBufferAttribute = own.box;
    own.computeBoundingSphere.call(b);
    THREE.Box3.prototype.setFromBufferAttribute = replaced;
    same(`${name} sphere`, [...a.boundingSphere!.center.toArray(), a.boundingSphere!.radius], [...b.boundingSphere!.center.toArray(), b.boundingSphere!.radius]);
  }
}
console.error = log;
// Copies: every own value of three's copy, in the same order, and of the same kind.
const extruded = new THREE.Shape([new THREE.Vector2(0, 0), new THREE.Vector2(1, 0), new THREE.Vector2(1, 2)]);
for (const build of [...shapes.map(([, build]) => build), () => new RoundedBoxGeometry(1, 2, 3, 2, 0.2), () => new THREE.CylinderGeometry(1, 2, 3, 9), () => new THREE.CapsuleGeometry(1, 2, 4, 8), () => new THREE.PlaneGeometry(2, 3, 2, 2), () => new THREE.CircleGeometry(1, 9), () => new THREE.LatheGeometry([new THREE.Vector2(1, 0), new THREE.Vector2(2, 1)]), () => new THREE.ExtrudeGeometry(extruded, { depth: 1 }), () => new THREE.ShapeGeometry(extruded), () => new THREE.OctahedronGeometry(1, 1), () => new THREE.TubeGeometry(new THREE.LineCurve3(new THREE.Vector3(), new THREE.Vector3(1, 2, 3)), 4, 1, 5), () => new THREE.EdgesGeometry(new THREE.BoxGeometry(1, 2, 3)), () => new THREE.InstancedBufferGeometry()]) {
  const from = build();
  from.name = "made";
  from.userData = { of: 3 };
  if (from.attributes.position?.count) from.computeBoundingBox();
  const a = from.clone(), b = own.clone.call(from);
  if (Object.getPrototypeOf(a) !== Object.getPrototypeOf(b) || a.uuid === from.uuid) throw new Error(`${from.type}: the copy is of another kind`);
  const text = (g: THREE.BufferGeometry): string => JSON.stringify(Object.entries(g).filter(([k]) => k !== "uuid"), (_, v) => (ArrayBuffer.isView(v) ? [v.constructor.name, ...(v as Float32Array)] : v));
  if (text(a) !== text(b)) throw new Error(`${from.type}: the copy differs from three's`);
  checked += 1;
}
console.log(`FAST GEOMETRY OK (${checked} compared)`);
