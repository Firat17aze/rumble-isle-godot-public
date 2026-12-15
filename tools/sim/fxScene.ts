/**
 * Draws a live three.js effects group (EliminationEffects: built and animated by the live code, never
 * drawn here) in Godot (game/scripts/render/fx_scene.gd). Unlike SceneMirror, its pieces are pooled:
 * the live code swaps their geometry and material settings at every play, and most are hidden. So
 * only what is visible is walked each frame, and it goes out in two ways:
 *
 *   batches  plain meshes, sprites and unpatched instanced meshes: one Godot MultiMesh per geometry +
 *            material kind, an instance each (transform, colour and opacity, glow or sprite turn)
 *   singles  one node each: skinned models, live ShaderMaterials (glslToGodot.ts), patched materials,
 *            the characters (Godot's own baked meshes: characterParts)
 *
 *   frame(camera)  Float32Array [batches, per batch: id, count, count x 20 (MultiMesh layout)],
 *                  [singles, per single: id, visible, length, length floats (see `payload`)]
 *   descriptors()  JSON { batches: [{id, ...}], singles: [{id, ...}], gone: [ids], scene } of what
 *                  frame() met for the first time ("" if nothing); bytes in threeExportBytes
 */
import * as THREE from "three";
import { EXPRESSIONS, type Expression } from "../../upstream/src/rendering/characters/characterExpressions";
import { RANKS } from "../../upstream/src/data/rankInsignia";
import { rankBoardMaterial } from "../../upstream/src/rendering/characters/rankBoards";
import { exportNodes } from "./threeExport";
import { translateShader, uniformSize, writeUniform, type TranslatedShader } from "./glslToGodot";

/** Geometry Godot already has: a baked character's body or worn prop (actors.ts charRegister). */
export interface CharacterPart {
  character: string;
  part: "body" | "worn" | "blade";
  index: number;
}
export const characterParts = new WeakMap<THREE.BufferGeometry, CharacterPart>();

/** The rank a board's material is for (rankBoards.ts keeps one a rank): its place in RANKS. */
const rankIndex = (material: THREE.Material): number => Math.max(0, RANKS.findIndex((rank) => rankBoardMaterial(rank) === material));

type AnyMaterial = THREE.Material & {
  color?: THREE.Color;
  emissive?: THREE.Color;
  emissiveIntensity?: number;
  map?: THREE.Texture | null;
  rotation?: number;
  flatShading?: boolean;
  fog?: boolean;
};

interface Batch {
  id: number;
  kind: "basic" | "lit" | "sprite" | "raven";
  mesh: THREE.InstancedMesh;
  order: number;
  /** Drawn back to front (blended, no depth written). */
  sorted: boolean;
  /** Its nearer half, when a fading body stands in the middle of it (splitAroundBody). */
  front: boolean;
  items: Item[];
  count: number;
}
interface Item {
  /** What already lies under this piece: a share of the ground's colour, and display colour on top. */
  ground: number;
  /** How much of a glow still shows over the glows before it. */
  fade: number;
  under: [number, number, number];
  matrix: THREE.Matrix4;
  material: AnyMaterial;
  color: THREE.Color | null;
  phase: number;
  depth: number;
  /** One of an instanced mesh's: live draws those in one go. */
  whole: boolean;
}
interface Single {
  id: number;
  middle: THREE.Vector3 | null;
  node: THREE.Mesh;
  material: AnyMaterial;
  kind: "shader" | "skinned" | "flat" | "clipped" | "lit" | "character" | "boards";
  translated: TranslatedShader | null;
  /** Patched materials' live uniform objects. */
  extra: Record<string, { value: unknown }>;
  size: number;
  shown: boolean;
  seen: number;
  drawn: number;
}

/** One piece on the screen, for `stack`: display colour, the ellipse it fills (camera's right and up). */
interface Layer {
  item: Item;
  order: number;
  depth: number;
  add: boolean;
  soft: boolean;
  color: [number, number, number];
  alpha: number;
  x: number;
  y: number;
  w: number;
  h: number;
  hole: number;
  points: Float32Array;
  count: number;
}
const POINTS = 12;
/** Open ground by day, about (display colour): only to tell when glows over it reach white. */
const GROUND = [0.72, 0.68, 0.55];
/** Points spread over a geometry's vertices, and how much of its middle is open (flat rings). */
const shapes = new WeakMap<THREE.BufferGeometry, { points: Float32Array; count: number; hole: number }>();
function shapeOf(geometry: THREE.BufferGeometry): { points: Float32Array; count: number; hole: number } {
  let shape = shapes.get(geometry);
  if (!shape) {
    const position = geometry.getAttribute("position");
    const count = Math.min(POINTS, position.count);
    const points = new Float32Array(count * 3);
    // (Vertices come in rows: an odd step walks round them and from row to row.)
    for (let i = 0; i < count; i += 1) {
      const v = Math.floor(((i + 0.5) / count) * position.count);
      points[i * 3] = position.getX(v);
      points[i * 3 + 1] = position.getY(v);
      points[i * 3 + 2] = position.getZ(v);
    }
    let near = Infinity;
    let far = 0;
    let flat = true;
    for (let v = 0; v < position.count; v += 1) {
      const r = Math.hypot(position.getX(v), position.getY(v));
      near = Math.min(near, r);
      far = Math.max(far, r);
      if (Math.abs(position.getZ(v)) > 0.001) flat = false;
    }
    shapes.set(geometry, (shape = { points, count, hole: flat && near > 0.05 * far ? near / far : 0 }));
  }
  return shape;
}

/** A soft round sprite: its middle, and two rings (the corners are clear). */
const SPRITE_SHAPE = ((): { points: Float32Array; count: number; hole: number } => {
  const points = new Float32Array(9 * 3);
  for (let i = 0; i < 8; i += 1) {
    const r = i % 2 ? 0.2 : 0.4;
    points[i * 3] = Math.cos((i * Math.PI) / 4) * r;
    points[i * 3 + 1] = Math.sin((i * Math.PI) / 4) * r;
  }
  return { points, count: 9, hole: 0 };
})();

/** What live's canvas shows of a colour: NeutralToneMapping, then sRGB (display_blend.gdshaderinc fx_display). */
function displayColor(r: number, g: number, b: number, exposure: number, out: [number, number, number]): void {
  r *= exposure;
  g *= exposure;
  b *= exposure;
  const x = Math.min(r, g, b);
  const offset = x < 0.08 ? x - 6.25 * x * x : 0.04;
  r -= offset;
  g -= offset;
  b -= offset;
  const peak = Math.max(r, g, b);
  if (peak >= 0.76) {
    const shown = 1 - 0.0576 / (peak + 0.24 - 0.76);
    const grey = 1 - 1 / (0.15 * (peak - shown) + 1);
    r = ((r * shown) / peak) * (1 - grey) + shown * grey;
    g = ((g * shown) / peak) * (1 - grey) + shown * grey;
    b = ((b * shown) / peak) * (1 - grey) + shown * grey;
  }
  out[0] = encode(r);
  out[1] = encode(g);
  out[2] = encode(b);
}
function encode(c: number): number {
  c = Math.max(0, Math.min(1, c));
  return c <= 0.0031308 ? c * 12.92 : 1.055 * Math.pow(c, 1 / 2.4) - 0.055;
}

const CAPACITY = 128;
const STRIDE = 20;
const textureId = (t: THREE.Texture | null | undefined): string => (t ? t.uuid : "-");

export class FxScene {
  private readonly batches = new Map<string, Batch>();
  private readonly batchList: Batch[] = [];
  private readonly singles = new Map<THREE.Object3D, Single>();
  private readonly singleList: (Single | null)[] = [];
  private freshBatches: Batch[] = [];
  private freshSingles: Single[] = [];
  private readonly gone: number[] = [];
  private readonly patches = new Map<THREE.Material, Record<string, { value: unknown }>>();
  private out = new Float32Array(8192);
  private tick = 0;
  private readonly eye = new THREE.Vector3();
  private readonly look = new THREE.Vector3();
  private readonly middle = new THREE.Vector3();
  private readonly scratch = new THREE.Matrix4();
  private readonly items: Item[] = [];
  private used = 0;
  /** What the last frame sent (perf log). */
  readonly sent = { batches: 0, instances: 0, singles: 0 };

  /** `stacked`: work out what each piece lies on (a match; a menu's stage blends by itself). */
  constructor(
    private readonly root: THREE.Object3D,
    private readonly stacked = true
  ) {}

  /** Nodes the live code threw away (a victim's rig rebuilt for another character). */
  private sweep(): void {
    for (const single of this.singleList) {
      if (!single || single.shown) continue;
      let n: THREE.Object3D | null = single.node;
      while (n && n !== this.root) n = n.parent;
      if (n) continue;
      this.singleList[single.id] = null;
      this.singles.delete(single.node);
      this.gone.push(single.id);
    }
  }

  private visit(node: THREE.Object3D, parent: THREE.Matrix4 | null): void {
    if (!node.visible) return;
    if (node.matrixAutoUpdate) node.updateMatrix();
    if (parent) node.matrixWorld.multiplyMatrices(parent, node.matrix);
    else node.matrixWorld.copy(node.matrix);
    const mesh = node as THREE.Mesh & THREE.Sprite;
    if (mesh.isMesh || mesh.isSprite) this.take(mesh);
    const children = node.children;
    for (let i = 0; i < children.length; i += 1) this.visit(children[i], node.matrixWorld);
  }

  private take(node: THREE.Mesh & THREE.Sprite): void {
    const material = (Array.isArray(node.material) ? node.material[0] : node.material) as AnyMaterial;
    if (material.opacity <= 0.0005) return;
    if (node.isSprite) {
      this.add(this.batch("sprite", SPRITE_QUAD, material, node.renderOrder), node.matrixWorld, material, null, 0);
      return;
    }
    const instanced = node as unknown as THREE.InstancedMesh;
    const patched = material.onBeforeCompile !== THREE.Material.prototype.onBeforeCompile;
    if (instanced.isInstancedMesh) {
      const raven = patched && material.customProgramCacheKey().startsWith("premium-raven-wing");
      const batch = this.batch(raven ? "raven" : kindOf(material), node.geometry, material, node.renderOrder);
      const time = raven ? (this.patch(material).premiumWingTime?.value as number) : 0;
      for (let i = 0; i < instanced.count; i += 1) {
        this.scratch.fromArray(instanced.instanceMatrix.array as unknown as number[], i * 16);
        const phase = raven ? time * 24 + this.scratch.elements[12] * 1.7 : 0;
        const item = this.add(batch, this.scratch, material, null, phase);
        if (!item) break;
        item.whole = true;
        item.matrix.multiplyMatrices(node.matrixWorld, this.scratch);
        if (instanced.instanceColor) (item.color = new THREE.Color()).fromArray(instanced.instanceColor.array as unknown as number[], i * 3);
      }
      return;
    }
    const range = node.geometry.drawRange.count;
    if (!(node as unknown as THREE.SkinnedMesh).isSkinnedMesh && !patched && !(material as unknown as THREE.ShaderMaterial).isShaderMaterial && !Number.isFinite(range) && !characterParts.has(node.geometry)) {
      this.add(this.batch(kindOf(material), node.geometry, material, node.renderOrder), node.matrixWorld, material, null, 0);
      return;
    }
    let single = this.singles.get(node);
    if (!single) {
      single = this.describe(node, material, patched);
      this.singles.set(node, single);
      this.singleList.push(single);
      this.freshSingles.push(single);
    }
    single.seen = this.tick;
  }

  private add(batch: Batch, matrix: THREE.Matrix4, material: AnyMaterial, color: THREE.Color | null, phase: number): Item | null {
    if (batch.count >= CAPACITY) return null;
    let item = this.items[this.used];
    if (!item) this.items.push((item = { matrix: new THREE.Matrix4(), material, color, phase, depth: 0, whole: false, ground: 1, fade: 1, under: [0, 0, 0] }));
    this.used += 1;
    item.matrix.copy(matrix);
    item.material = material;
    item.color = color;
    item.phase = phase;
    item.whole = false;
    item.depth = this.depthOf(matrix, batch.mesh.geometry);
    batch.items[batch.count] = item;
    batch.count += 1;
    return item;
  }

  /** WebGLRenderer.projectObject: a mesh is sorted by its geometry's middle. */
  private depthOf(matrix: THREE.Matrix4, geometry: THREE.BufferGeometry): number {
    if (!geometry.boundingSphere) geometry.computeBoundingSphere();
    const p = this.middle.copy(geometry.boundingSphere!.center).applyMatrix4(matrix);
    return (p.x - this.eye.x) * this.look.x + (p.y - this.eye.y) * this.look.y + (p.z - this.eye.z) * this.look.z;
  }

  /**
   * Live draws each puff by its own place: the ones behind a fading body before it, the ones in front
   * after. A batch is drawn in one go, so one lying on both sides of the body gives its nearer pieces
   * to a batch of their own.
   */
  private splitAroundBody(): void {
    let body: Single | null = null;
    for (const s of this.singleList) if (s && s.kind === "character" && s.seen === this.tick && s.material.transparent) body = s;
    if (!body) return;
    const depth = this.depthOfSingle(body);
    for (let b = 0, n = this.batchList.length; b < n; b += 1) {
      const batch = this.batchList[b];
      if (batch.count === 0 || !batch.sorted || batch.front || batch.order !== body.node.renderOrder) continue;
      const near = batch.items.slice(0, batch.count).filter((item) => !item.whole && item.depth < depth);
      if (near.length === 0 || near.length === batch.count) continue;
      const front = this.batch(batch.kind, batch.mesh.geometry, batch.mesh.material as AnyMaterial, batch.order, true);
      const far = batch.items.slice(0, batch.count).filter((item) => item.whole || item.depth >= depth);
      for (let i = 0; i < far.length; i += 1) batch.items[i] = far[i];
      batch.count = far.length;
      for (let i = 0; i < near.length; i += 1) front.items[i] = near[i];
      front.count = near.length;
    }
  }

  /**
   * A skinned body's middle is the one it had when first drawn (three works SkinnedMesh.boundingSphere
   * out once, from its posed vertices; a sample of them here).
   */
  private depthOfSingle(s: Single): number {
    const skinned = s.node as THREE.SkinnedMesh;
    if (!skinned.isSkinnedMesh) return this.depthOf(s.node.matrixWorld, s.node.geometry);
    if (!s.middle) {
      const count = skinned.geometry.getAttribute("position").count;
      const step = Math.max(1, Math.floor(count / 240));
      const box = new THREE.Box3();
      for (let i = 0; i < count; i += step) box.expandByPoint(skinned.getVertexPosition(i, this.middle));
      s.middle = box.getCenter(new THREE.Vector3());
    }
    const p = this.middle.copy(s.middle).applyMatrix4(s.node.matrixWorld);
    return (p.x - this.eye.x) * this.look.x + (p.y - this.eye.y) * this.look.y + (p.z - this.eye.z) * this.look.z;
  }

  private batch(kind: Batch["kind"], geometry: THREE.BufferGeometry, material: AnyMaterial, order: number, front = false): Batch {
    const key = `${front ? "front|" : ""}${kind}|${geometry.id}|${material.blending}|${material.depthWrite ? 1 : 0}${material.depthTest ? 1 : 0}${material.side}${material.flatShading ? 1 : 0}${material.vertexColors ? 1 : 0}${material.polygonOffset ? 1 : 0}|${textureId(material.map)}|${order}`;
    let batch = this.batches.get(key);
    if (!batch) {
      const own = material.clone() as AnyMaterial;
      own.color?.setRGB(1, 1, 1);
      own.emissive?.setRGB(0, 0, 0);
      own.opacity = 1;
      const mesh = new THREE.InstancedMesh(geometry, own, 0);
      mesh.count = 0;
      mesh.renderOrder = order;
      batch = { id: this.batchList.length, kind, mesh, order, sorted: material.blending === THREE.NormalBlending && !material.depthWrite, front, items: [], count: 0 };
      this.batches.set(key, batch);
      this.batchList.push(batch);
      this.freshBatches.push(batch);
    }
    return batch;
  }

  /** A patched material's live uniforms: its own patch run on an empty shader. */
  private patch(material: THREE.Material): Record<string, { value: unknown }> {
    let uniforms = this.patches.get(material);
    if (!uniforms) {
      const shader = { uniforms: {}, vertexShader: "", fragmentShader: "" };
      material.onBeforeCompile(shader as never, null as never);
      this.patches.set(material, (uniforms = shader.uniforms));
    }
    return uniforms;
  }

  private describe(node: THREE.Mesh, material: AnyMaterial, patched: boolean): Single {
    const key = patched ? material.customProgramCacheKey() : "";
    const skinned = (node as THREE.SkinnedMesh).isSkinnedMesh ? (node as THREE.SkinnedMesh) : null;
    const shader = (material as unknown as THREE.ShaderMaterial).isShaderMaterial;
    const flat = key === "fx-set-flat-shape" || (skinned && (material as unknown as THREE.MeshBasicMaterial).isMeshBasicMaterial);
    // (A soldier's shoulder boards: Godot's own meshes and pictures, only the rank and the bones are sent.)
    const kind: Single["kind"] = node.userData.rankBoard
      ? "boards"
      : characterParts.has(node.geometry)
      ? "character"
      : shader
        ? "shader"
        : flat
          ? "flat"
          : key === "fx-set-clipped-model"
            ? "clipped"
            : skinned
              ? "skinned"
              : "lit";
    const extra = patched && kind !== "boards" ? this.patch(material) : {};
    const translated = shader ? translateShader(material as unknown as THREE.ShaderMaterial) : null;
    let size = 12 + 4 + 3 + 1;
    if (kind === "character") size += 5;
    if (kind === "boards") size += 1;
    if (kind === "flat") size += 3;
    if (kind === "clipped") size += 1;
    if (translated) for (const [, n] of translated.uniforms) size += n;
    if (skinned) size += skinned.skeleton.bones.length * 12;
    return { id: this.singleList.length, middle: null, node, material, kind, translated, extra, size, shown: false, seen: 0, drawn: -1 };
  }

  /** One single's numbers: matrix 12, colour 3, opacity, emissive 3, draw count, then by kind. */
  private payload(s: Single, out: Float32Array, at: number): number {
    const node = s.node;
    const skinned = (node as THREE.SkinnedMesh).isSkinnedMesh ? (node as THREE.SkinnedMesh) : null;
    // An attached skin is drawn in world space by its bones (the mesh's own place cancels out).
    // (A character's is sent all the same: Godot needs its frame for Petrify.)
    if (skinned && s.kind !== "character" && skinned.bindMode !== THREE.DetachedBindMode) at = writeMatrix(out, at, IDENTITY);
    else at = writeMatrix(out, at, node.matrixWorld);
    const m = s.material;
    out[at++] = m.color ? m.color.r : 1;
    out[at++] = m.color ? m.color.g : 1;
    out[at++] = m.color ? m.color.b : 1;
    out[at++] = m.opacity;
    const glow = m.emissiveIntensity ?? 1;
    out[at++] = m.emissive ? m.emissive.r * glow : 0;
    out[at++] = m.emissive ? m.emissive.g * glow : 0;
    out[at++] = m.emissive ? m.emissive.b * glow : 0;
    out[at++] = Number.isFinite(node.geometry.drawRange.count) ? node.geometry.drawRange.count : -1;
    if (s.kind === "character") {
      out[at++] = Number((m.userData.premiumStone as { value: number } | undefined)?.value ?? -1);
      out[at++] = Number((m.userData.premiumGrey as { value: number } | undefined)?.value ?? 0);
      out[at++] = Number((m.userData.premiumCrack as { value: number } | undefined)?.value ?? 0);
      // The painted face on now (characterExpressions.ts), and how strongly it shows.
      out[at++] = EXPRESSIONS.indexOf(m.userData.expression as Expression);
      out[at++] = Number(s.extra.expressionAmount?.value ?? 0);
    } else if (s.kind === "boards") {
      out[at++] = rankIndex(m);
    } else if (s.kind === "flat") {
      const centre = s.extra.uFxCentre?.value as THREE.Vector2 | undefined;
      out[at++] = centre?.x ?? 0;
      out[at++] = centre?.y ?? 0;
      out[at++] = Number(s.extra.uFxRadius?.value ?? 0);
    } else if (s.kind === "clipped") out[at++] = Number(s.extra.uFxClipY?.value ?? -1000);
    if (s.translated) {
      const uniforms = (m as unknown as THREE.ShaderMaterial).uniforms;
      for (const [name, size] of s.translated.uniforms) if (size > 0) at = writeUniform(uniforms[name].value, out, at);
    }
    if (skinned) {
      const { bones, boneInverses } = skinned.skeleton;
      for (let i = 0; i < bones.length; i += 1) {
        this.scratch.multiplyMatrices(bones[i].matrixWorld, boneInverses[i]);
        at = writeMatrix(out, at, this.scratch);
      }
    }
    return at;
  }

  /**
   * Live blends every piece onto the picture as it is by then; Godot's shaders blend over the ground's
   * colour (display_blend.gdshaderinc). So for a piece lying on others (a glow on lava, the rings round a
   * black hole) that colour is worked out here: the pieces drawn before it at a few of its points, averaged.
   */
  private stack(camera: THREE.Camera, exposure: number): void {
    const e = camera.matrixWorld.elements;
    let used = 0;
    for (const batch of this.batchList) {
      if (batch.count === 0) continue;
      const items = batch.items;
      items.length = batch.count;
      if (batch.sorted && batch.count > 1) items.sort(farFirst);
      let depth = 0;
      for (const item of items) {
        depth += item.depth;
        item.ground = 1;
        item.fade = 1;
        item.under[0] = item.under[1] = item.under[2] = 0;
      }
      if (batch.kind !== "basic" && batch.kind !== "sprite") continue;
      const sprite = batch.kind === "sprite";
      const shape = sprite ? SPRITE_SHAPE : shapeOf(batch.mesh.geometry);
      for (const item of items) {
        if (item.material.opacity < 0.08) continue;
        const layer = (this.layers[used] ??= { item, order: 0, depth: 0, add: false, soft: false, color: [0, 0, 0], alpha: 0, x: 0, y: 0, w: 0, h: 0, hole: 0, points: new Float32Array(POINTS * 2), count: 0 });
        const points = layer.points;
        let left = Infinity;
        let right = -Infinity;
        let low = Infinity;
        let high = -Infinity;
        for (let i = 0; i < shape.count; i += 1) {
          const p = this.middle.set(shape.points[i * 3], shape.points[i * 3 + 1], shape.points[i * 3 + 2]);
          const m = item.matrix.elements;
          const sx = sprite ? p.x * Math.hypot(m[0], m[1], m[2]) : 0;
          const sy = sprite ? p.y * Math.hypot(m[4], m[5], m[6]) : 0;
          if (sprite) p.set(m[12], m[13], m[14]);
          else p.applyMatrix4(item.matrix);
          const x = p.x * e[0] + p.y * e[1] + p.z * e[2] + sx;
          const y = p.x * e[4] + p.y * e[5] + p.z * e[6] + sy;
          points[i * 2] = x;
          points[i * 2 + 1] = y;
          left = Math.min(left, x);
          right = Math.max(right, x);
          low = Math.min(low, y);
          high = Math.max(high, y);
        }
        if (Math.max(right - left, high - low) < 0.3) continue;
        layer.item = item;
        layer.order = batch.order;
        layer.depth = depth / batch.count;
        layer.soft = sprite;
        layer.add = item.material.blending === THREE.AdditiveBlending;
        const c = item.material.color;
        displayColor((c ? c.r : 1) * (item.color ? item.color.r : 1), (c ? c.g : 1) * (item.color ? item.color.g : 1), (c ? c.b : 1) * (item.color ? item.color.b : 1), exposure, layer.color);
        layer.alpha = Math.min(1, item.material.opacity);
        layer.x = (left + right) / 2;
        layer.y = (low + high) / 2;
        layer.w = Math.max(0.001, (right - left) / 2);
        layer.h = Math.max(0.001, (high - low) / 2);
        layer.hole = shape.hole;
        layer.count = shape.count;
        // (A textured piece, the soft scorch, covers less than its shape.)
        if (item.material.map) layer.alpha *= 0.5;
        used += 1;
      }
    }
    if (used < 2 || !this.stacked) return;
    const glow = [0, 0, 0];
    const layers = this.layers.slice(0, used).sort((a, b) => a.order - b.order || b.depth - a.depth);
    for (let n = 1; n < used; n += 1) {
      const over = layers[n];
      let ground = 0;
      let weights = 0;
      let full = 0;
      let added = 0;
      const sum = over.item.under;
      for (let i = 0; i < over.count; i += 1) {
        // (A little inside its edge.)
        const x = over.x + (over.points[i * 2] - over.x) * 0.9;
        const y = over.y + (over.points[i * 2 + 1] - over.y) * 0.9;
        let t = 1;
        let r = 0;
        let g = 0;
        let b = 0;
        glow[0] = glow[1] = glow[2] = 0;
        for (let k = 0; k < n; k += 1) {
          const l = layers[k];
          const dx = (x - l.x) / l.w;
          const dy = (y - l.y) / l.h;
          const d = dx * dx + dy * dy;
          if (d > 1 || d < l.hole * l.hole) continue;
          // Glow on glow: live's canvas is full at white, so a swarm of glows soon adds nothing more.
          // Counted apart: as part of the colour under the next one it would tint it.
          if (l.add) {
            if (!over.add) continue;
            glow[0] += l.color[0] * l.alpha;
            glow[1] += l.color[1] * l.alpha;
            glow[2] += l.color[2] * l.alpha;
            continue;
          }
          const keep = 1 - l.alpha;
          t *= keep;
          r = r * keep + l.color[0] * l.alpha;
          g = g * keep + l.color[1] * l.alpha;
          b = b * keep + l.color[2] * l.alpha;
        }
        if (over.add) {
          for (let c = 0; c < 3; c += 1) {
            const before = Math.min(1, t * GROUND[c] + (c === 0 ? r : c === 1 ? g : b) + glow[c]);
            full += over.color[c] * over.alpha;
            added += Math.min(1 - before, over.color[c] * over.alpha);
          }
        }
        // A glow partly over something dark goes by the dark part: too much light is worse there than
        // too little on the pale ground.
        const weight = over.add ? 1 / (0.1 + (t * 0.65 + 0.3 * r + 0.55 * g + 0.15 * b) ** 2) : 1;
        weights += weight;
        ground += t * weight;
        sum[0] += r * weight;
        sum[1] += g * weight;
        sum[2] += b * weight;
      }
      over.item.ground = ground / weights;
      // (Rings and shells reach white less evenly than soft glows: those keep their strength.)
      over.item.fade = over.soft && full > 0 ? added / full : 1;
      sum[0] /= weights;
      sum[1] /= weights;
      sum[2] /= weights;
    }
  }
  private layers: Layer[] = [];

  /** `camera`: for the blended batches' order, back to front. `exposure`: the match's now. */
  frame(camera: THREE.Camera, exposure = 1.15): Float32Array {
    this.tick += 1;
    const c = camera.matrixWorld.elements;
    this.eye.set(c[12], c[13], c[14]);
    this.look.set(-c[8], -c[9], -c[10]);
    for (const batch of this.batchList) batch.count = 0;
    this.used = 0;
    this.visit(this.root, null);
    this.splitAroundBody();
    let size = 2;
    let batches = 0;
    let instances = 0;
    for (const batch of this.batchList) {
      if (batch.count === 0) continue;
      batches += 1;
      instances += batch.count;
      size += 3 + batch.count * STRIDE;
    }
    let singles = 0;
    for (const s of this.singleList) {
      if (!s) continue;
      const seen = s.seen === this.tick;
      if (!seen && !s.shown) continue;
      singles += 1;
      size += 4 + (seen ? s.size : 0);
    }
    if (this.out.length < size) this.out = new Float32Array(Math.ceil(size * 1.5));
    const out = this.out;
    let at = 0;
    this.stack(camera, exposure);
    out[at++] = batches;
    for (const batch of this.batchList) {
      if (batch.count === 0) continue;
      const items = batch.items;
      out[at++] = batch.id;
      out[at++] = batch.count;
      // (Live sorts every piece by its own place; here a batch by the middle of its pieces'.)
      let depth = 0;
      for (let i = 0; i < batch.count; i += 1) depth += items[i].depth;
      out[at++] = depth / batch.count;
      for (let i = 0; i < batch.count; i += 1) at = writeItem(batch, items[i], out, at);
    }
    out[at++] = singles;
    for (const s of this.singleList) {
      if (!s) continue;
      const seen = s.seen === this.tick;
      if (!seen && !s.shown) continue;
      out[at++] = s.id;
      out[at++] = seen ? 1 : 0;
      out[at++] = seen ? s.size : 0;
      out[at++] = seen ? this.depthOfSingle(s) : 0;
      if (seen) at = this.payload(s, out, at);
      s.shown = seen;
    }
    this.sent.batches = batches;
    this.sent.instances = instances;
    this.sent.singles = singles;
    return out.subarray(0, at);
  }

  /** For a new Godot side (each match builds its own): everything known goes out again in `descriptors`. */
  resend(): void {
    this.sweep();
    this.gone.length = 0;
    this.freshBatches = this.batchList.slice();
    this.freshSingles = this.singleList.filter((s): s is Single => s !== null);
    for (const s of this.freshSingles) s.shown = false;
  }

  descriptors(): string {
    this.sweep();
    if (this.freshBatches.length === 0 && this.freshSingles.length === 0 && this.gone.length === 0) return "";
    const drawn = this.freshSingles.filter((s) => s.kind !== "character" && s.kind !== "boards");
    // Every texture a live shader samples travels as a plain material's map.
    const carriers: THREE.Mesh[] = [];
    const carried = (texture: THREE.Texture): number => {
      let i = carriers.findIndex((m) => (m.material as THREE.MeshBasicMaterial).map === texture);
      if (i < 0) i = carriers.push(new THREE.Mesh(EMPTY, new THREE.MeshBasicMaterial({ map: texture }))) - 1;
      return i;
    };
    const singles = this.freshSingles.map((s) => ({
      id: s.id,
      kind: s.kind,
      node: s.kind === "character" || s.kind === "boards" ? -1 : this.freshBatches.length + drawn.indexOf(s),
      bones: (s.node as THREE.SkinnedMesh).isSkinnedMesh ? (s.node as THREE.SkinnedMesh).skeleton.bones.length : 0,
      character: s.kind === "boards" ? { character: s.node.name.slice("rank-boards-".length), part: "boards", index: 0 } : (characterParts.get(s.node.geometry) ?? null),
      order: s.node.renderOrder,
      code: s.translated?.code ?? "",
      uniforms: s.translated?.uniforms ?? [],
      textures: s.translated ? s.translated.textures.map(([name, t]) => [name, carried(t)]) : []
    }));
    const nodes: THREE.Object3D[] = [...this.freshBatches.map((b) => b.mesh), ...drawn.map((s) => s.node)];
    const scene = JSON.parse(exportNodes([...nodes, ...carriers]));
    const batches = this.freshBatches.map((b, i) => ({ id: b.id, kind: b.kind, node: i, order: b.order, capacity: CAPACITY }));
    const text = JSON.stringify({ batches, singles, carriers: nodes.length, gone: this.gone, scene });
    this.freshBatches.length = 0;
    this.freshSingles.length = 0;
    this.gone.length = 0;
    return text;
  }
}

const IDENTITY = new THREE.Matrix4();
const EMPTY = new THREE.BufferGeometry();
EMPTY.setAttribute("position", new THREE.BufferAttribute(new Float32Array(9), 3));
/** three's sprite: a 1 x 1 quad about its centre. */
const SPRITE_QUAD = new THREE.PlaneGeometry(1, 1);

const farFirst = (a: Item, b: Item): number => b.depth - a.depth;

function kindOf(material: AnyMaterial): "basic" | "lit" {
  return (material as unknown as THREE.MeshBasicMaterial).isMeshBasicMaterial ? "basic" : "lit";
}

function writeMatrix(out: Float32Array, at: number, m: THREE.Matrix4): number {
  const e = m.elements;
  for (let c = 0; c < 4; c += 1) {
    out[at++] = e[c * 4];
    out[at++] = e[c * 4 + 1];
    out[at++] = e[c * 4 + 2];
  }
  return at;
}

function writeItem(batch: Batch, item: Item, out: Float32Array, at: number): number {
  const e = item.matrix.elements;
  const m = item.material;
  if (batch.kind === "sprite") {
    // Godot's shader turns the quad to the camera: its size and turn go in the matrix's first two axes.
    const turn = m.rotation ?? 0;
    const w = Math.hypot(e[0], e[1], e[2]);
    const h = Math.hypot(e[4], e[5], e[6]);
    const cos = Math.cos(turn);
    const sin = Math.sin(turn);
    out[at++] = cos * w;
    out[at++] = -sin * h;
    out[at++] = 0;
    out[at++] = e[12];
    out[at++] = sin * w;
    out[at++] = cos * h;
    out[at++] = 0;
    out[at++] = e[13];
    out[at++] = 0;
    out[at++] = 0;
    out[at++] = 1;
    out[at++] = e[14];
  } else {
    out[at++] = e[0];
    out[at++] = e[4];
    out[at++] = e[8];
    out[at++] = e[12];
    out[at++] = e[1];
    out[at++] = e[5];
    out[at++] = e[9];
    out[at++] = e[13];
    out[at++] = e[2];
    out[at++] = e[6];
    out[at++] = e[10];
    out[at++] = e[14];
  }
  const c = item.color;
  const base = m.color;
  out[at++] = (base ? base.r : 1) * (c ? c.r : 1);
  out[at++] = (base ? base.g : 1) * (c ? c.g : 1);
  out[at++] = (base ? base.b : 1) * (c ? c.b : 1);
  out[at++] = m.opacity * item.fade;
  if (batch.kind === "basic" || batch.kind === "sprite") {
    // What it is drawn over (`stack`).
    out[at++] = item.under[0];
    out[at++] = item.under[1];
    out[at++] = item.under[2];
    out[at++] = item.ground;
  } else {
    const glow = m.emissiveIntensity ?? 1;
    out[at++] = m.emissive ? m.emissive.r * glow : 0;
    out[at++] = m.emissive ? m.emissive.g * glow : 0;
    out[at++] = m.emissive ? m.emissive.b * glow : 0;
    out[at++] = item.phase;
  }
  return at;
}

export { uniformSize };
