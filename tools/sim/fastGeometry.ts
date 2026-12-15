/**
 * three.js's geometry sums over plain arrays. Its own go through a Vector3 and get/set calls for every corner: a match's canopies
 * spent ~150 ms of a phone's JS (no JIT) in them as the match began. Same numbers, same order, same rounding (doubles in
 * between, the array's floats at each store): tools/perf/bundle-diff.cjs holds a recorded match against the bundle without this.
 * Anything but plain x, y, z floats goes to three's own.
 */
import * as THREE from "three";

type Attribute = THREE.BufferAttribute | THREE.InterleavedBufferAttribute | undefined | null;
/** The array of a plain float x, y, z attribute, else null. */
const floats = (a: Attribute): Float32Array | null =>
  a && (a as THREE.BufferAttribute).isBufferAttribute === true && a.itemSize === 3 && !a.normalized && a.array instanceof Float32Array ? a.array : null;

const box = THREE.Box3.prototype;
const setFrom = box.setFromBufferAttribute;
box.setFromBufferAttribute = function (this: THREE.Box3, attribute) {
  const p = floats(attribute);
  if (!p) return setFrom.call(this, attribute);
  let x0 = Number.POSITIVE_INFINITY, y0 = x0, z0 = x0, x1 = -x0, y1 = -x0, z1 = -x0;
  for (let i = 0, l = attribute.count * 3; i < l; i += 3) {
    const x = p[i], y = p[i + 1], z = p[i + 2];
    if (x < x0) x0 = x;
    if (y < y0) y0 = y;
    if (z < z0) z0 = z;
    if (x > x1) x1 = x;
    if (y > y1) y1 = y;
    if (z > z1) z1 = z;
    // (Not a number: three's own says so.)
    if (x !== x || y !== y || z !== z) return setFrom.call(this, attribute);
  }
  this.min.set(x0, y0, z0);
  this.max.set(x1, y1, z1);
  return this;
};

const attributes = THREE.BufferAttribute.prototype;
const applyMatrix4 = attributes.applyMatrix4;
attributes.applyMatrix4 = function (this: THREE.BufferAttribute, m) {
  const p = floats(this);
  if (!p) return applyMatrix4.call(this, m);
  const [a, b, c, d, e, f, g, h, i, j, k, l, n, o, q, r] = m.elements;
  for (let at = 0, end = this.count * 3; at < end; at += 3) {
    const x = p[at], y = p[at + 1], z = p[at + 2];
    const w = 1 / (d * x + h * y + l * z + r);
    p[at] = (a * x + e * y + i * z + n) * w;
    p[at + 1] = (b * x + f * y + j * z + o) * w;
    p[at + 2] = (c * x + g * y + k * z + q) * w;
  }
  return this;
};
const applyNormalMatrix = attributes.applyNormalMatrix;
attributes.applyNormalMatrix = function (this: THREE.BufferAttribute, m) {
  const p = floats(this);
  if (!p) return applyNormalMatrix.call(this, m);
  const [a, b, c, d, e, f, g, h, i] = m.elements;
  for (let at = 0, end = this.count * 3; at < end; at += 3) {
    const x = p[at], y = p[at + 1], z = p[at + 2];
    const nx = a * x + d * y + g * z, ny = b * x + e * y + h * z, nz = c * x + f * y + i * z;
    const by = 1 / (Math.sqrt(nx * nx + ny * ny + nz * nz) || 1);
    p[at] = nx * by;
    p[at + 1] = ny * by;
    p[at + 2] = nz * by;
  }
  return this;
};

const geometry = THREE.BufferGeometry.prototype;
const normalizeNormals = geometry.normalizeNormals;
geometry.normalizeNormals = function (this: THREE.BufferGeometry) {
  const n = floats(this.attributes.normal);
  if (!n) return normalizeNormals.call(this);
  for (let at = 0, end = this.attributes.normal.count * 3; at < end; at += 3) {
    const x = n[at], y = n[at + 1], z = n[at + 2];
    const by = 1 / (Math.sqrt(x * x + y * y + z * z) || 1);
    n[at] = x * by;
    n[at + 1] = y * by;
    n[at + 2] = z * by;
  }
};
const computeVertexNormals = geometry.computeVertexNormals;
geometry.computeVertexNormals = function (this: THREE.BufferGeometry) {
  const position = this.getAttribute("position");
  const p = floats(position);
  const index = this.index;
  const old = this.getAttribute("normal");
  if (!p || !index || index.itemSize !== 1 || (old !== undefined && !floats(old))) return computeVertexNormals.call(this);
  const normal = (old as THREE.BufferAttribute | undefined) ?? new THREE.BufferAttribute(new Float32Array(position.count * 3), 3);
  if (!old) this.setAttribute("normal", normal);
  const n = normal.array as Float32Array;
  if (old) n.fill(0, 0, normal.count * 3);
  const corners = index.array;
  for (let i = 0, l = index.count; i < l; i += 3) {
    const a = corners[i] * 3, b = corners[i + 1] * 3, c = corners[i + 2] * 3;
    const bx = p[b], by = p[b + 1], bz = p[b + 2];
    const cx = p[c] - bx, cy = p[c + 1] - by, cz = p[c + 2] - bz;
    const ax = p[a] - bx, ay = p[a + 1] - by, az = p[a + 2] - bz;
    const x = cy * az - cz * ay, y = cz * ax - cx * az, z = cx * ay - cy * ax;
    // (Read all three before any is written: a corner used twice keeps its last.)
    const nax = n[a] + x, nay = n[a + 1] + y, naz = n[a + 2] + z;
    const nbx = n[b] + x, nby = n[b + 1] + y, nbz = n[b + 2] + z;
    const ncx = n[c] + x, ncy = n[c + 1] + y, ncz = n[c + 2] + z;
    n[a] = nax;
    n[a + 1] = nay;
    n[a + 2] = naz;
    n[b] = nbx;
    n[b + 1] = nby;
    n[b + 2] = nbz;
    n[c] = ncx;
    n[c + 1] = ncy;
    n[c + 2] = ncz;
  }
  this.normalizeNormals();
  normal.needsUpdate = true;
};

const bounds = new THREE.Box3();
const computeBoundingSphere = geometry.computeBoundingSphere;
geometry.computeBoundingSphere = function (this: THREE.BufferGeometry) {
  const p = floats(this.attributes.position);
  if (!p || this.morphAttributes.position) return computeBoundingSphere.call(this);
  this.boundingSphere ??= new THREE.Sphere();
  const center = this.boundingSphere.center;
  bounds.setFromBufferAttribute(this.attributes.position as THREE.BufferAttribute).getCenter(center);
  const { x, y, z } = center;
  let most = 0;
  for (let at = 0, end = this.attributes.position.count * 3; at < end; at += 3) {
    const dx = x - p[at], dy = y - p[at + 1], dz = z - p[at + 2];
    const d = dx * dx + dy * dy + dz * dz;
    if (d > most) most = d;
    else if (d !== d) return computeBoundingSphere.call(this);
  }
  this.boundingSphere.radius = Math.sqrt(most);
};

/**
 * A copy of a box, a cylinder... : three makes a whole new one of the standard size first (0.2 ms on a phone for a rounded box) and then
 * copies over it. Guns are put together from ~50 copies each. Here the copy starts empty, of the same kind. (A tube keeps values of its own.)
 */
const clone = geometry.clone;
geometry.clone = function (this: THREE.BufferGeometry) {
  if ((this as { isInstancedBufferGeometry?: boolean }).isInstancedBufferGeometry || this.constructor === THREE.BufferGeometry || !("parameters" in this) || "tangents" in this) return clone.call(this);
  const out = Object.setPrototypeOf(new THREE.BufferGeometry(), Object.getPrototypeOf(this)) as THREE.BufferGeometry;
  (out as { type: string }).type = this.type;
  return out.copy(this);
};
