/**
 * Mirrors a live three.js group (built and animated by the live game's own code on the worker
 * thread, never drawn here) for Godot (game/scripts/render/scene_mirror.gd): every mesh, line and
 * instanced mesh under it is described once (threeExport), then each frame sends what changes.
 *
 *   descriptors()  JSON { first, scene } of nodes not yet described ("" if none); bytes in threeExportBytes
 *   frame()        Float32Array, only the nodes that changed since they were last sent (Godot keeps the rest as they
 *                  are, so every frame must reach it, in order): [node count, per node:
 *                    id, visible, opacity, colour r g b, 12 x matrixWorld (basis x y z, origin),
 *                    instance count (-1: not instanced), vertex count (0: geometry unchanged),
 *                    vertex data (bits: 1 normals, 2 aLook), draw start, draw count (-1: to the end)
 *                    (the geometry's drawRange), shader uniforms uStrength (Points: the size) and uDepth
 *                    (ShaderMaterial, else 0), a landed canopy's fold age (canopyFold.ts; -1: none),
 *                    then count x 20 instance floats (Godot MultiMesh layout),
 *                    then vertexCount x 3 positions (+ vertexCount x 3 normals) (+ vertexCount x 2 aLook),
 *                    then, with bit 4 of the vertex data bits, a canopy's fold plan (FOLD_FLOATS, once)]
 *
 * Skinned meshes are left out (Godot draws characters from its own baked meshes).
 */
import * as THREE from "three";
import { exportNodes } from "./threeExport";
import { FOLD_FLOATS, type Fold } from "./canopyFold";

type Drawable = THREE.Mesh | THREE.Line | THREE.Points;

/** Object3D.add calls so far: a mirror looks for new nodes only when something was added somewhere. */
let added = 0;
const add = THREE.Object3D.prototype.add;
THREE.Object3D.prototype.add = function (this: THREE.Object3D, ...objects: THREE.Object3D[]) {
  added += 1;
  return add.apply(this, objects);
};

/** Where a node was last placed: its position, quaternion and scale then, and how often its world matrix changed. */
interface Placed {
  own: Float64Array;
  parent: THREE.Object3D | null;
  parentTurns: number;
  turns: number;
}
type Walked = THREE.Object3D & { __placed?: Placed };

/** Header floats after the id (mirror.ts frame()). */
const HEADER = 25;

export class SceneMirror {
  private readonly nodes: Drawable[] = [];
  private readonly ids = new Map<THREE.Object3D, number>();
  /** What each node's geometry was last sent as: position and aLook versions and draw range. */
  private readonly sent = new Map<THREE.BufferGeometry, Float64Array>();
  /** Each node's header as last sent, its instances' versions then, and the walk that last found it shown. */
  private last = new Float32Array(0);
  private versions = new Float64Array(0);
  private shownAt = new Int32Array(0);
  private walks = 0;
  private described = 0;
  private scannedAt = -1;
  private out = new Float32Array(4096);

  constructor(private readonly root: THREE.Object3D) {}

  private scan(): void {
    if (this.scannedAt === added) return;
    this.scannedAt = added;
    this.root.traverse((node) => {
      const d = node as THREE.Mesh & THREE.Line & THREE.Points & THREE.SkinnedMesh;
      if ((d.isMesh || d.isLine || d.isPoints) && !d.isSkinnedMesh && !this.ids.has(node)) {
        this.ids.set(node, this.nodes.length);
        this.nodes.push(d);
      }
    });
  }

  descriptors(): string {
    this.scan();
    if (this.described >= this.nodes.length) return "";
    const fresh = this.nodes.slice(this.described);
    const first = this.described;
    this.described = this.nodes.length;
    for (const node of fresh) stamp(node.geometry, this.stampOf(node.geometry));
    const last = new Float32Array(this.described * HEADER).fill(Number.NaN);
    last.set(this.last);
    this.last = last;
    const versions = new Float64Array(this.described);
    versions.set(this.versions);
    this.versions = versions;
    const shownAt = new Int32Array(this.described);
    shownAt.set(this.shownAt);
    this.shownAt = shownAt;
    return JSON.stringify({ first, scene: JSON.parse(exportNodes(fresh)) });
  }

  private stampOf(geometry: THREE.BufferGeometry): Float64Array {
    let s = this.sent.get(geometry);
    if (!s) this.sent.set(geometry, (s = new Float64Array(4)));
    return s;
  }

  /**
   * Places what is shown (three's updateMatrixWorld, but only the nodes that moved, and nothing under a hidden one:
   * those are placed when they show again) and marks it as shown.
   */
  private walk(node: Walked): void {
    if ((node as THREE.SkinnedMesh).isSkinnedMesh || (node as THREE.Camera).isCamera) node.updateMatrixWorld(true);
    let at = node.__placed;
    let moved = false;
    if (!at) {
      node.__placed = at = { own: new Float64Array(10), parent: null, parentTurns: -1, turns: 0 };
      moved = true;
    }
    if (node.matrixAutoUpdate) {
      const own = at.own;
      const p = node.position;
      const q = node.quaternion as unknown as { _x: number; _y: number; _z: number; _w: number };
      const s = node.scale;
      if (moved || p.x !== own[0] || p.y !== own[1] || p.z !== own[2] || q._x !== own[3] || q._y !== own[4] || q._z !== own[5] || q._w !== own[6] || s.x !== own[7] || s.y !== own[8] || s.z !== own[9]) {
        own[0] = p.x;
        own[1] = p.y;
        own[2] = p.z;
        own[3] = q._x;
        own[4] = q._y;
        own[5] = q._z;
        own[6] = q._w;
        own[7] = s.x;
        own[8] = s.y;
        own[9] = s.z;
        node.updateMatrix();
        moved = true;
      }
    } else moved = true;
    const parent = node.parent as Walked | null;
    const turns = parent?.__placed?.turns ?? -1;
    if (moved || parent !== at.parent || turns !== at.parentTurns || turns === -1) {
      if (parent) node.matrixWorld.multiplyMatrices(parent.matrixWorld, node.matrix);
      else node.matrixWorld.copy(node.matrix);
      node.matrixWorldNeedsUpdate = false;
      at.parent = parent;
      at.parentTurns = turns;
      at.turns += 1;
    }
    const id = this.ids.get(node);
    if (id !== undefined && id < this.described) this.shownAt[id] = this.walks;
    const children = node.children;
    for (let i = 0; i < children.length; i += 1) if (children[i].visible) this.walk(children[i]);
  }

  private room(at: number, more: number): Float32Array {
    if (this.out.length < at + more) {
      const out = new Float32Array(Math.ceil((at + more) * 1.5));
      out.set(this.out.subarray(0, at));
      this.out = out;
    }
    return this.out;
  }

  frame(): Float32Array {
    this.walks += 1;
    if (this.root.visible) this.walk(this.root);
    let out = this.room(0, 4096);
    const last = this.last;
    let at = 1;
    let listed = 0;
    for (let id = 0; id < this.described; id += 1) {
      const visible = this.shownAt[id] === this.walks;
      const was = id * HEADER;
      // (NaN: never sent.)
      if (!visible && last[was] === 0) continue;
      const node = this.nodes[id];
      out = this.room(at, HEADER + 1 + FOLD_FLOATS);
      const start = at;
      const material = (Array.isArray(node.material) ? node.material[0] : node.material) as THREE.MeshBasicMaterial;
      out[at++] = id;
      out[at++] = visible ? 1 : 0;
      out[at++] = material.opacity;
      const color = material.color;
      out[at++] = color ? color.r : 1;
      out[at++] = color ? color.g : 1;
      out[at++] = color ? color.b : 1;
      const e = node.matrixWorld.elements;
      out[at++] = e[0];
      out[at++] = e[1];
      out[at++] = e[2];
      out[at++] = e[4];
      out[at++] = e[5];
      out[at++] = e[6];
      out[at++] = e[8];
      out[at++] = e[9];
      out[at++] = e[10];
      out[at++] = e[12];
      out[at++] = e[13];
      out[at++] = e[14];
      const inst = node as THREE.InstancedMesh;
      const particles = node.userData.particles as string | undefined;
      const count = inst.isInstancedMesh ? (visible ? inst.count : 0) : particles ? (visible ? particleCount(node) : 0) : -1;
      out[at++] = count;
      const geometry = node.geometry;
      const attributes = geometry.attributes as Record<string, THREE.BufferAttribute | undefined>;
      const pos = attributes.position;
      // (The first shown node of a geometry carries its new vertices, and marks them sent.)
      const changed = !particles && visible && pos !== undefined && !stamped(geometry, this.stampOf(geometry));
      const normal = attributes.normal;
      const look = attributes.aLook;
      out[at++] = changed ? pos!.count : 0;
      const fold = node.userData.fold as Fold | undefined;
      const plan = fold?.plan ?? null;
      out[at++] = (changed ? (normal ? 1 : 0) | (look ? 2 : 0) : 0) | (plan ? 4 : 0);
      const range = geometry.drawRange;
      out[at++] = range.start;
      out[at++] = Number.isFinite(range.count) ? range.count : -1;
      const uniforms = (material as unknown as THREE.ShaderMaterial).uniforms as Record<string, { value: unknown }> | undefined;
      // uStrength (a live ShaderMaterial's), or a PointsMaterial's size.
      out[at++] =
        typeof uniforms?.uStrength?.value === "number"
          ? (uniforms.uStrength.value as number)
          : (node as THREE.Points).isPoints
            ? (material as unknown as THREE.PointsMaterial).size
            : 0;
      out[at++] = typeof uniforms?.uDepth?.value === "number" ? (uniforms.uDepth.value as number) : 0;
      out[at++] = fold ? fold.age : -1;
      // The same as Godot has it: nothing to send.
      const version = count > 0 ? instancesVersion(node, particles) : 0;
      let same = !changed && !plan && version === this.versions[id];
      for (let k = 0; k < HEADER; k += 1) {
        if (out[start + 1 + k] !== last[was + k]) {
          last[was + k] = out[start + 1 + k];
          same = false;
        }
      }
      if (same) {
        at = start;
        continue;
      }
      this.versions[id] = version;
      listed += 1;
      if (count > 0) out = this.room(at, count * 20);
      if (count > 0 && particles) {
        at = writeParticles(node, particles, count, out, at);
      } else if (count > 0) {
        const m = inst.instanceMatrix.array as Float32Array;
        const c = inst.instanceColor?.array as Float32Array | undefined;
        // A per-instance opacity (emoteFx.ts GroundBatch instanceOpacity) rides in the colour's alpha.
        const op = attributes.instanceOpacity?.array as Float32Array | undefined;
        for (let i = 0; i < count; i += 1) {
          const k = i * 16;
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
          out[at++] = op ? op[i] : 1;
          out[at++] = 1;
          out[at++] = 1;
          out[at++] = 0;
          out[at++] = 0;
        }
      }
      if (changed) {
        stamp(geometry, this.stampOf(geometry));
        out = this.room(at, pos!.count * 8 + FOLD_FLOATS);
        at = writeVertices(pos!, 3, out, at);
        if (normal) at = writeVertices(normal, 3, out, at);
        if (look) at = writeVertices(look, 2, out, at);
      }
      if (plan) {
        out = this.room(at, FOLD_FLOATS);
        out.set(plan, at);
        at += FOLD_FLOATS;
        fold!.plan = null;
      }
    }
    out[0] = listed;
    return out.subarray(0, at);
  }
}

/** An attribute's vertices, `size` floats each. */
function writeVertices(attribute: THREE.BufferAttribute, size: 2 | 3, out: Float32Array, at: number): number {
  if (attribute.array instanceof Float32Array && attribute.itemSize === size && !(attribute as unknown as { isInterleavedBufferAttribute?: boolean }).isInterleavedBufferAttribute) {
    const floats = attribute.count * size;
    out.set(attribute.array.length === floats ? attribute.array : attribute.array.subarray(0, floats), at);
    return at + floats;
  }
  for (let i = 0; i < attribute.count; i += 1) {
    out[at++] = attribute.getX(i);
    out[at++] = attribute.getY(i);
    if (size === 3) out[at++] = attribute.getZ(i);
  }
  return at;
}

/** Goes up whenever the live code marks a node's instances (or a field's particles) as changed. */
function instancesVersion(node: Drawable, particles: string | undefined): number {
  const a = node.geometry.attributes as Record<string, THREE.BufferAttribute | undefined>;
  if (!particles) {
    const inst = node as THREE.InstancedMesh;
    return 1 + inst.instanceMatrix.version + (inst.instanceColor?.version ?? 0) + (a.instanceOpacity?.version ?? 0);
  }
  const scale = particles === "emote" ? ((node.userData.pointScale as number | undefined) ?? 1) : 0;
  return 1 + (a.position?.version ?? 0) + (a.color?.version ?? 0) + (a.size?.version ?? 0) + (a.tint?.version ?? 0) + (a.cell?.version ?? 0) + scale / 1e3;
}

/** How many particles a field draws: its draw range, in particles (vertices per particle). */
function particleCount(node: Drawable): number {
  const g = node.geometry;
  const pos = g.getAttribute("position") as THREE.BufferAttribute;
  const kind = node.userData.particles as string;
  // Points and streaks set a vertex range; mist (indexed) an index range of 6 per quad.
  const per = kind === "streaks" ? 2 : kind === "mist" ? 6 : 1;
  const total = kind === "mist" ? (g.index ? g.index.count : 0) : pos.count;
  const range = Number.isFinite(g.drawRange.count) ? Math.min(g.drawRange.count, total - g.drawRange.start) : total - g.drawRange.start;
  return Math.max(0, Math.floor(range / per));
}

/**
 * One instance per particle in Godot's MultiMesh layout (basis columns by rows, origin, colour,
 * custom): a point at its position (colour: its vertex colour, alpha the twinkle); a streak from
 * its first vertex along basis y to its second; a mist patch at its quad's centre, basis x and z
 * its width (Godot's meshes: a unit quad, a unit line, a unit flat quad).
 */
function writeParticles(node: Drawable, kind: string, count: number, out: Float32Array, at: number): number {
  const g = node.geometry;
  const p = (g.getAttribute("position") as THREE.BufferAttribute).array as Float32Array;
  if (kind === "emote") return writeEmotePoints(node, count, out, at);
  const colors = g.getAttribute("color") as THREE.BufferAttribute | undefined;
  const c = colors && colors.itemSize === 4 ? (colors.array as Float32Array) : null;
  const first = g.drawRange.start;
  for (let i = 0; i < count; i += 1) {
    let ox: number, oy: number, oz: number;
    let xx = 1, yx = 0, zx = 0, xy = 0, yy = 1, zy = 0, xz = 0, yz = 0, zz = 1;
    if (kind === "streaks") {
      const k = (first + i * 2) * 3;
      ox = p[k];
      oy = p[k + 1];
      oz = p[k + 2];
      yx = p[k + 3] - ox;
      yy = p[k + 4] - oy;
      yz = p[k + 5] - oz;
    } else if (kind === "mist") {
      const k = i * 12;
      ox = (p[k] + p[k + 6]) / 2;
      oy = p[k + 1];
      oz = (p[k + 2] + p[k + 8]) / 2;
      xx = p[k + 3] - p[k];
      zz = p[k + 8] - p[k + 2];
    } else {
      const k = (first + i) * 3;
      ox = p[k];
      oy = p[k + 1];
      oz = p[k + 2];
    }
    out[at++] = xx;
    out[at++] = yx;
    out[at++] = zx;
    out[at++] = ox;
    out[at++] = xy;
    out[at++] = yy;
    out[at++] = zy;
    out[at++] = oy;
    out[at++] = xz;
    out[at++] = yz;
    out[at++] = zz;
    out[at++] = oz;
    const ci = (first + i) * 4;
    out[at++] = c ? c[ci] : 1;
    out[at++] = c ? c[ci + 1] : 1;
    out[at++] = c ? c[ci + 2] : 1;
    out[at++] = c ? c[ci + 3] : 1;
    out[at++] = 0;
    out[at++] = 0;
    out[at++] = 0;
    out[at++] = 0;
  }
  return at;
}

/**
 * A dance effect's points (emoteFx.ts PointBatch): its own size, tint (rgba) and atlas cell per point. Out:
 * the point's place (an unturned basis), colour = tint, custom = (cell, size in metres on screen, 0, 0).
 */
function writeEmotePoints(node: Drawable, count: number, out: Float32Array, at: number): number {
  const g = node.geometry;
  const p = (g.getAttribute("position") as THREE.BufferAttribute).array as Float32Array;
  const size = (g.getAttribute("size") as THREE.BufferAttribute).array as Float32Array;
  const tint = (g.getAttribute("tint") as THREE.BufferAttribute).array as Float32Array;
  const cell = (g.getAttribute("cell") as THREE.BufferAttribute).array as Float32Array;
  const scale = (node.userData.pointScale as number | undefined) ?? 1;
  const first = g.drawRange.start;
  for (let i = first; i < first + count; i += 1) {
    out[at++] = 1;
    out[at++] = 0;
    out[at++] = 0;
    out[at++] = p[i * 3];
    out[at++] = 0;
    out[at++] = 1;
    out[at++] = 0;
    out[at++] = p[i * 3 + 1];
    out[at++] = 0;
    out[at++] = 0;
    out[at++] = 1;
    out[at++] = p[i * 3 + 2];
    out[at++] = tint[i * 4];
    out[at++] = tint[i * 4 + 1];
    out[at++] = tint[i * 4 + 2];
    out[at++] = tint[i * 4 + 3];
    out[at++] = cell[i];
    out[at++] = size[i] * scale;
    out[at++] = 0;
    out[at++] = 0;
  }
  return at;
}

function stamp(g: THREE.BufferGeometry, into: Float64Array): void {
  const a = g.attributes as Record<string, THREE.BufferAttribute | undefined>;
  into[0] = a.position?.version ?? 0;
  into[1] = a.aLook?.version ?? 0;
  into[2] = g.drawRange.start;
  into[3] = g.drawRange.count;
}
function stamped(g: THREE.BufferGeometry, as: Float64Array): boolean {
  const a = g.attributes as Record<string, THREE.BufferAttribute | undefined>;
  return (a.position?.version ?? 0) === as[0] && (a.aLook?.version ?? 0) === as[1] && g.drawRange.start === as[2] && g.drawRange.count === as[3];
}
