/**
 * three's RoundedBoxGeometry (addons/geometries/RoundedBoxGeometry.js), in its place in the bundle (tools/sim/build.mjs):
 * the same numbers to the last bit, worked out once per corner fineness. Three's walks 1,764 corners with vectors and
 * angles for every box (5 ms each on a phone, and a chest has twenty); only where the corners go differs between boxes.
 * tools/sim/roundedBox.check.ts (.jobs/check.sh) compares it with three's.
 */
import { BoxGeometry, BufferGeometry, Float32BufferAttribute, Vector3 } from "three";

interface Corners {
  count: number;
  normals: Float32Array;
  /** Where a corner is pushed (-1 or 1), and the unrounded normal it is pushed along. */
  sign: Float64Array;
  normal: Float64Array;
  /** For u and v of each corner: how far along its arc, negative sides told apart by `far`. */
  along: Float64Array;
  far: Uint8Array;
  groups: { start: number; count: number; materialIndex?: number }[];
}
/** Per side (right, left, top, bottom, front, back): its direction, then u's and v's axis, the other axis, and whether flipped. */
const SIDES: [[number, number, number], [0 | 1 | 2, 0 | 1 | 2, boolean], [0 | 1 | 2, 0 | 1 | 2, boolean]][] = [
  [[1, 0, 0], [2, 1, false], [1, 2, true]],
  [[-1, 0, 0], [2, 1, true], [1, 2, true]],
  [[0, 1, 0], [0, 2, true], [2, 0, false]],
  [[0, -1, 0], [0, 2, true], [2, 0, true]],
  [[0, 0, 1], [0, 1, true], [1, 0, true]],
  [[0, 0, -1], [0, 1, false], [1, 0, true]]
];
const HALF_ARC = Math.PI / 4;
const known = new Map<number, Corners>();

function corners(total: number): Corners {
  let c = known.get(total);
  if (c) return c;
  const unit = new BoxGeometry(1, 1, 1, total, total, total);
  const at = unit.toNonIndexed().attributes.position.array;
  const count = at.length / 3;
  c = {
    count,
    normals: new Float32Array(at.length),
    sign: new Float64Array(at.length),
    normal: new Float64Array(at.length),
    along: new Float64Array(count * 2),
    far: new Uint8Array(count * 2),
    groups: unit.groups.map((g) => ({ ...g }))
  };
  const half = 0.5 / total;
  const n = new Vector3();
  const flat = new Vector3();
  const facing = new Vector3();
  for (let i = 0; i < count; i += 1) {
    n.fromArray(at, i * 3);
    for (let k = 0; k < 3; k += 1) c.sign[i * 3 + k] = Math.sign(n.getComponent(k));
    n.x -= Math.sign(n.x) * half;
    n.y -= Math.sign(n.y) * half;
    n.z -= Math.sign(n.z) * half;
    n.normalize();
    n.toArray(c.normal, i * 3);
    n.toArray(c.normals, i * 3);
    const [direction, ...axes] = SIDES[Math.floor((i * 3) / (at.length / 6))];
    facing.set(...direction);
    for (let k = 0; k < 2; k += 1) {
      const [axis, other] = axes[k];
      flat.copy(n).setComponent(other, 0).normalize();
      c.along[i * 2 + k] = 1.0 - flat.angleTo(facing) / HALF_ARC;
      c.far[i * 2 + k] = Math.sign(flat.getComponent(axis)) === 1 ? 0 : 1;
    }
  }
  known.set(total, c);
  return c;
}

export class RoundedBoxGeometry extends BufferGeometry {
  parameters: { width: number; height: number; depth: number; segments: number; radius: number };

  constructor(width = 1, height = 1, depth = 1, segments = 2, radius = 0.1) {
    super();
    radius = Math.min(width / 2, height / 2, depth / 2, radius);
    (this as { type: string }).type = "RoundedBoxGeometry";
    this.parameters = { width, height, depth, segments, radius };
    const total = segments * 2 + 1;
    if (total === 1) {
      super.copy(new BoxGeometry(1, 1, 1, 1, 1, 1));
      return;
    }
    const c = corners(total);
    const { count, sign, normal, along, far } = c;
    const positions = new Float32Array(count * 3);
    const uvs = new Float32Array(count * 2);
    const bx = width / 2 - radius;
    const by = height / 2 - radius;
    const bz = depth / 2 - radius;
    for (let i = 0; i < positions.length; i += 3) {
      positions[i] = bx * sign[i] + normal[i] * radius;
      positions[i + 1] = by * sign[i + 1] + normal[i + 1] * radius;
      positions[i + 2] = bz * sign[i + 2] + normal[i + 2] * radius;
    }
    const arcs = (2 * Math.PI * radius) / 4;
    const sides = [width, height, depth];
    const perSide = count / 6;
    for (let side = 0; side < 6; side += 1) {
      for (let k = 0; k < 2; k += 1) {
        const [axis, , flip] = SIDES[side][k + 1] as [number, number, boolean];
        const centre = Math.max(sides[axis] - 2 * radius, 0);
        const arc = (0.5 * arcs) / (arcs + centre);
        const len = centre / (arcs + centre);
        const end = (side + 1) * perSide * 2;
        for (let j = side * perSide * 2 + k; j < end; j += 2) {
          const a = along[j];
          const value = far[j] === 0 ? a * arc : len + arc + arc * (1.0 - a);
          uvs[j] = flip ? 1.0 - value : value;
        }
      }
    }
    this.setAttribute("position", new Float32BufferAttribute(positions, 3));
    this.setAttribute("normal", new Float32BufferAttribute(new Float32Array(c.normals), 3));
    this.setAttribute("uv", new Float32BufferAttribute(uvs, 2));
    for (const g of c.groups) this.addGroup(g.start, g.count, g.materialIndex);
  }

  copy(source: this): this {
    super.copy(source);
    this.parameters = { ...source.parameters };
    return this;
  }
}
