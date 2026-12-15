/**
 * The battle pass's chest opening: the live ChestOpening (rendering/chests/chestOpening.ts, with its
 * loot show and summary) runs here exactly as shipped, on stand-ins for the browser things it touches
 * (tools/sim/build.mjs chestStage: canvas, renderer, frame callback, painted textures). Nothing is
 * drawn here: each frame the scene is sent to Godot (game/scripts/ui/chest_stage.gd) as a draw list.
 *
 *   chestWarm()            builds the stage and its chests, a step at a time (warmChestOpening)
 *   chestOpen(json)        {kind, rarity, loot, guns?, auto?, ready?}: a chest drops on the next frame;
 *                          like "dispose", returns the drawable ids the last opening leaves behind
 *   chestFrame([dt, w, h, anchor x y w h, n, n x (x y w h)])  runs a frame (seconds; CSS px);
 *                          areas: the loot's box, or the summary's slots in order. Fills chestOut:
 *                            [camera x y z, light x y z, light r g b (linear x intensity), count,
 *                             count x { drawable id, n, n x 20 floats (MultiMesh: 3x4 row-major world
 *                             transform, colour rgba linear, clip plane xyz w (0: none)) }]
 *   chestDescriptors()     JSON {ids, priorities, scene} of the drawables not yet described (scene:
 *                          threeExport's, one node each, in order), "" if none
 *   chestDo(json)          {op: "charge" | "open" | "pop" | "loot" | "summary" | "finish" | "clear" | "cue" | "dispose", ...}
 *   chestEvents()          JSON list of what happened since: ["start"], ["step", name], ["tick", n],
 *                          ["built"], ["convert"], ["busy", bool]
 *   chestRelease()         the pass closed: Godot's drawables are gone (the chests stay built for the next visit)
 */
import * as THREE from "three";
import { ChestOpening, RARITY_GLOW, warmChestOpening, type LootShowSpec, type OpeningRarity } from "../../upstream/src/rendering/chests/chestOpening";
import type { ChestSound } from "../../upstream/src/audio/chestSound";
import type { ChestModel } from "../../upstream/src/rendering/chests/chestModels";
import { WEAPON_SKINS, type WeaponSkinId } from "../../upstream/src/data/weaponSkins";
import { exportNodes } from "./threeExport";

type Lit = THREE.Material & { color?: THREE.Color };
interface Drawable {
  id: number;
  geometry: THREE.BufferGeometry;
  material: THREE.Material;
  wire: boolean;
  priority: number;
  /** Stays described between openings (the chests, the sparks, the loose pieces). */
  keep: boolean;
  /** This frame's instances. */
  data: number[];
  n: number;
}
interface Rect {
  left: number;
  top: number;
  width: number;
  height: number;
}

// --- Stand-ins -------------------------------------------------------------------------------------

const g = globalThis as Record<string, unknown>;
let clockMs = 0;
let callback: ((now: number) => void) | null = null;
const nothing = (): void => undefined;

g.__chestNow = (): number => clockMs;
g.__chestRaf = (run: (now: number) => void): number => {
  callback = run;
  return 1;
};
g.__chestCancel = (): void => {
  callback = null;
};
g.__chestCanvas = () => ({ className: "", style: {}, width: 0, height: 0, setAttribute: nothing, addEventListener: nothing, remove: nothing });
const textures = new Map<string, THREE.Texture>();
/** A painted texture, named for Godot (game/baked/chest/<name>.a8; the rays are a shader's). */
g.__chestTexture = (name: string): THREE.Texture => {
  let texture = textures.get(name);
  if (!texture) {
    texture = new THREE.Texture();
    texture.colorSpace = THREE.SRGBColorSpace;
    texture.userData.godotPath = `chest:${name}`;
    textures.set(name, texture);
  }
  return texture;
};
/** A renderer that draws nothing (ChestOpening and its Stage only set it up and call it). */
g.__ChestRenderer = class {
  setClearColor = nothing;
  setPixelRatio = nothing;
  setSize = nothing;
  render = nothing;
  clear = nothing;
  dispose = nothing;
  forceContextLoss = nothing;
  compile = nothing;
  compileAsync = (): Promise<void> => Promise.resolve();
  getContext = () => ({ isContextLost: () => true });
};

// --- The opening -----------------------------------------------------------------------------------

/** ChestOpening's private parts this reads. */
interface Inside {
  scene: THREE.Scene;
  camera: THREE.Camera;
  light: THREE.PointLight;
  model: ChestModel;
  show: { solid: THREE.Group | null; solidPlane: THREE.Plane | null; ghostPlane: THREE.Plane | null } | null;
}

let opening: ChestOpening | null = null;
let events: unknown[] = [];
let wasBusy = false;
const host = { clientWidth: 0, clientHeight: 0, getBoundingClientRect: () => ({ left: 0, top: 0 }), append: nothing, classList: { add: nothing } };
let anchor: Rect | null = null;
let areas: (Rect | null)[] = [];

const rectAt = (input: Float64Array, at: number): Rect => ({ left: input[at], top: input[at + 1], width: input[at + 2], height: input[at + 3] });
const areaAt = (index: number) => (): DOMRect | null => (areas[index] ?? null) as DOMRect | null;

export function chestWarm(): string {
  warmChestOpening();
  return "";
}

export function chestRelease(): string {
  // (Live lets go of its stage here, for Safari's memory, and builds the chests again at every visit: they stay.)
  chestDispose();
  drawables.clear();
  order.length = 0;
  described = 0;
  wires.clear();
  return "";
}

/** Ends the opening; the ids of what was only its own (its guns, coins, beams) for Godot to free. */
function chestDispose(): number[] {
  opening?.dispose();
  opening = null;
  const gone: number[] = [];
  for (const [key, d] of drawables) {
    if (d.keep) continue;
    drawables.delete(key);
    order[d.id] = null;
    wires.delete(d.geometry);
    gone.push(d.id);
  }
  callback = null;
  anchor = null;
  areas = [];
  events = [];
  wasBusy = false;
  return gone;
}

export function chestOpen(json: string): string {
  const o = JSON.parse(json) as { kind: "coin" | "gem" | "weapon" | "supply"; rarity: OpeningRarity; loot: ("coin" | "gem" | "gear" | "bolt")[]; guns?: WeaponSkinId[]; auto?: number; ready?: number };
  const gone = chestDispose();
  opening = new ChestOpening(host as unknown as HTMLElement, () => anchor as DOMRect | null, {
    kind: o.kind,
    rarity: o.rarity,
    loot: o.loot,
    guns: o.guns,
    autoOpenSeconds: o.auto,
    readySeconds: o.ready
  });
  opening.onStart = () => void events.push(["start"]);
  opening.onStep = (step) => {
    // (battlePass.ts setRevealStep does this in the same frame.)
    if (step === "shake") opening?.charge();
    else if (step === "open") opening?.open();
    events.push(["step", step]);
  };
  return JSON.stringify(gone);
}

type Spec = { kind: "parts"; skin: WeaponSkinId; before: number; amount: number; need: number; rarity: keyof typeof RARITY_GLOW; spareCoins?: number } | { kind: "coins" | "gems"; amount: number };

/** The loot show's description of one thing (battlePass.ts lootShow / summary3d build the same). */
function specOf(s: Spec): LootShowSpec {
  if (s.kind !== "parts") return { kind: s.kind, amount: s.amount };
  return {
    kind: "parts",
    weapon: WEAPON_SKINS[s.skin].weapon,
    skin: s.skin,
    before: s.before,
    amount: s.amount,
    need: s.need,
    color: RARITY_GLOW[s.rarity],
    ...(s.spareCoins !== undefined ? { spareCoins: s.spareCoins } : {})
  };
}

export function chestDo(json: string): string {
  const o = JSON.parse(json) as { op: string; sound?: ChestSound; rarity?: OpeningRarity | "uncommon"; rect?: number[]; spec?: Spec; items?: (Spec & { glow: keyof typeof RARITY_GLOW | number })[] };
  if (o.op === "dispose") {
    return JSON.stringify(chestDispose());
  }
  if (!opening) return "";
  if (o.op === "charge") opening.charge();
  else if (o.op === "open") opening.open();
  else if (o.op === "pop") opening.pop(o.rarity ?? "common", o.rect ? (rectAt(Float64Array.from(o.rect), 0) as DOMRect) : null);
  else if (o.op === "loot" && o.spec)
    opening.showLoot(specOf(o.spec), areaAt(0), {
      onTick: (done) => void events.push(["tick", done]),
      onBuilt: () => void events.push(["built"]),
      onConvert: () => void events.push(["convert"])
    });
  else if (o.op === "summary" && o.items)
    opening.showSummary(o.items.map((item, index) => ({ spec: specOf(item), area: areaAt(index), color: typeof item.glow === "number" ? item.glow : RARITY_GLOW[item.glow] })));
  else if (o.op === "cue" && o.sound) opening.cue(o.sound);
  else if (o.op === "finish") opening.finishLoot();
  else if (o.op === "clear") opening.clearLoot();
  return "";
}

export function chestEvents(): string {
  if (opening && opening.lootBusy !== wasBusy) {
    wasBusy = opening.lootBusy;
    events.push(["busy", wasBusy]);
  }
  if (events.length === 0) return "";
  const out = JSON.stringify(events);
  events = [];
  return out;
}

// --- The draw list ---------------------------------------------------------------------------------

const drawables = new Map<string, Drawable>();
const order: (Drawable | null)[] = [];
let described = 0;
const wires = new Map<THREE.BufferGeometry, THREE.BufferGeometry>();

function drawable(geometry: THREE.BufferGeometry, material: THREE.Material, priority = 0, keep = false): Drawable {
  const wire = Boolean((material as THREE.MeshBasicMaterial).wireframe);
  const key = `${geometry.uuid}/${material.uuid}`;
  let d = drawables.get(key);
  if (!d) {
    d = { id: order.length, geometry, material, wire, priority, keep, data: [], n: 0 };
    drawables.set(key, d);
    order.push(d);
  }
  return d;
}

function put(d: Drawable, m: THREE.Matrix4, color: THREE.Color | undefined, opacity: number, plane: THREE.Plane | null): void {
  const e = m.elements;
  d.n += 1;
  d.data.push(e[0], e[4], e[8], e[12], e[1], e[5], e[9], e[13], e[2], e[6], e[10], e[14]);
  if (color) d.data.push(color.r, color.g, color.b, opacity);
  else d.data.push(1, 1, 1, opacity);
  if (plane) d.data.push(plane.normal.x, plane.normal.y, plane.normal.z, plane.constant);
  else d.data.push(0, 0, 0, 0);
}

/** A sprite faces the camera (which never turns here): its place, and its size out of its matrix. */
const spriteQuad = new THREE.PlaneGeometry(1, 1);
const spriteLooks = new Map<THREE.Texture, THREE.Material>();
const spriteMatrix = new THREE.Matrix4();
function putSprite(sprite: THREE.Sprite): void {
  const material = sprite.material;
  if (material.opacity <= 0 || !material.map) return;
  let look = spriteLooks.get(material.map);
  if (!look) {
    look = new THREE.MeshBasicMaterial({ map: material.map, transparent: true, blending: THREE.AdditiveBlending, depthWrite: false });
    spriteLooks.set(material.map, look);
  }
  const e = sprite.matrixWorld.elements;
  const sx = Math.hypot(e[0], e[1], e[2]);
  const sy = Math.hypot(e[4], e[5], e[6]);
  spriteMatrix.set(sx, 0, 0, e[12], 0, sy, 0, e[13], 0, 0, 1, e[14], 0, 0, 0, 1);
  put(drawable(spriteQuad, look, 0, true), spriteMatrix, material.color, material.opacity, null);
}

/** A multi-material mesh's geometry cut into one per group. */
const cuts = new WeakMap<THREE.BufferGeometry, THREE.BufferGeometry[]>();
function cut(geometry: THREE.BufferGeometry): THREE.BufferGeometry[] {
  let list = cuts.get(geometry);
  if (!list) {
    list = geometry.groups.map((group) => {
      const piece = new THREE.BufferGeometry();
      for (const name of ["position", "normal", "uv"]) {
        const from = geometry.getAttribute(name) as THREE.BufferAttribute | undefined;
        if (!from) continue;
        const out = new Float32Array(group.count * from.itemSize);
        for (let i = 0; i < group.count; i += 1) {
          const at = geometry.index ? geometry.index.getX(group.start + i) : group.start + i;
          for (let c = 0; c < from.itemSize; c += 1) out[i * from.itemSize + c] = from.getComponent(at, c);
        }
        piece.setAttribute(name, new THREE.BufferAttribute(out, from.itemSize));
      }
      return piece;
    });
    cuts.set(geometry, list);
  }
  return list;
}

function putMesh(mesh: THREE.Mesh): void {
  const list = Array.isArray(mesh.material) ? mesh.material : [mesh.material];
  const pieces = Array.isArray(mesh.material) && mesh.geometry.groups.length > 0 ? cut(mesh.geometry) : [mesh.geometry];
  pieces.forEach((geometry, index) => {
    const material = list[Array.isArray(mesh.material) ? (mesh.geometry.groups[index]?.materialIndex ?? 0) : 0] as Lit;
    if (material.transparent && material.opacity <= 0) return;
    const plane = material.clippingPlanes?.[0] ?? null;
    put(drawable(geometry, material, mesh.renderOrder), mesh.matrixWorld, material.color, material.opacity, plane);
  });
}

/**
 * A chest is a hundred little boxes that move as two or three things (the body, the lid, what's
 * inside): each of those is sent as one mesh per material.
 */
interface Rigid {
  node: THREE.Object3D;
  parts: { geometry: THREE.BufferGeometry; material: THREE.Material }[];
}
const merged = new WeakMap<THREE.Object3D, Rigid[]>();

/** Adds `mesh`'s triangles, moved by `m`, to a joined mesh's positions and normals from value `at` on; where they end. */
function join(mesh: THREE.Mesh, m: THREE.Matrix4, position: Float32Array, normal: Float32Array, at: number): number {
  const p = mesh.geometry.getAttribute("position").array;
  const n = mesh.geometry.getAttribute("normal").array;
  const index = mesh.geometry.index?.array;
  const count = index ? index.length : p.length / 3;
  const [a, b, c, , d, e, f, , g0, h, i, , x, y, z] = m.elements;
  const [na, nb, nc, nd, ne, nf, ng, nh, ni] = normalMatrix.getNormalMatrix(m).elements;
  for (let k = 0; k < count; k += 1) {
    const v = (index ? index[k] : k) * 3;
    const px = p[v];
    const py = p[v + 1];
    const pz = p[v + 2];
    position[at] = a * px + d * py + g0 * pz + x;
    position[at + 1] = b * px + e * py + h * pz + y;
    position[at + 2] = c * px + f * py + i * pz + z;
    const qx = n[v];
    const qy = n[v + 1];
    const qz = n[v + 2];
    const nx = na * qx + nd * qy + ng * qz;
    const ny = nb * qx + ne * qy + nh * qz;
    const nz = nc * qx + nf * qy + ni * qz;
    const scale = 1 / (Math.sqrt(nx * nx + ny * ny + nz * nz) || 1);
    normal[at] = nx * scale;
    normal[at + 1] = ny * scale;
    normal[at + 2] = nz * scale;
    at += 3;
  }
  return at;
}
const normalMatrix = new THREE.Matrix3();

function rigids(model: ChestModel): Rigid[] {
  const known = merged.get(model.group);
  if (known) return known;
  // What setOpen moves or shows: those nodes are the rigid things (and the group itself).
  const nodes: THREE.Object3D[] = [];
  model.group.traverse((node) => void nodes.push(node));
  const moving = new Set<THREE.Object3D>([model.group]);
  const closed: { visible: boolean; at: number[] }[] = [];
  for (const t of [0, 0.5, 1]) {
    model.setOpen(t);
    nodes.forEach((node, i) => {
      node.updateMatrix();
      if (t === 0) closed.push({ visible: node.visible, at: node.matrix.elements.slice() });
      else if (node !== model.group && (node.visible !== closed[i].visible || node.matrix.elements.some((x, k) => Math.abs(x - closed[i].at[k]) > 1e-6))) moving.add(node);
    });
  }
  model.setOpen(0);
  const byOwner = new Map<THREE.Object3D, Map<THREE.Material, { mesh: THREE.Mesh; local: THREE.Matrix4; values: number }[]>>();
  for (const node of nodes) {
    const mesh = node as THREE.Mesh<THREE.BufferGeometry, THREE.Material>;
    if (!mesh.isMesh) continue;
    const local = new THREE.Matrix4();
    let owner: THREE.Object3D = mesh;
    while (!moving.has(owner)) {
      owner.updateMatrix();
      local.premultiply(owner.matrix);
      owner = owner.parent!;
    }
    const looks = byOwner.get(owner) ?? new Map<THREE.Material, { mesh: THREE.Mesh; local: THREE.Matrix4; values: number }[]>();
    byOwner.set(owner, looks);
    const list = looks.get(mesh.material);
    const part = { mesh, local, values: (mesh.geometry.index ?? mesh.geometry.getAttribute("position")).count * 3 };
    if (list) list.push(part);
    else looks.set(mesh.material, [part]);
  }
  const out: Rigid[] = [];
  for (const [node, looks] of byOwner) {
    const parts = [...looks].map(([material, list]) => {
      const size = list.reduce((sum, part) => sum + part.values, 0);
      const position = new Float32Array(size);
      const normal = new Float32Array(size);
      let at = 0;
      for (const part of list) at = join(part.mesh, part.local, position, normal, at);
      const geometry = new THREE.BufferGeometry();
      geometry.setAttribute("position", new THREE.BufferAttribute(position, 3));
      geometry.setAttribute("normal", new THREE.BufferAttribute(normal, 3));
      return { geometry, material };
    });
    out.push({ node, parts });
  }
  merged.set(model.group, out);
  return out;
}

// (build.mjs: a step of getting the chests ready while the pass is open.)
g.__chestJoin = rigids;

function putModel(model: ChestModel): void {
  for (const rigid of rigids(model)) {
    let shown = true;
    for (let node: THREE.Object3D | null = rigid.node; node && node !== model.group; node = node.parent) shown &&= node.visible;
    if (!shown) continue;
    rigid.node.updateWorldMatrix(true, false);
    for (const part of rigid.parts) put(drawable(part.geometry, part.material, 0, true), rigid.node.matrixWorld, (part.material as Lit).color, 1, null);
  }
}

function walk(node: THREE.Object3D, inside: Inside): void {
  if (!node.visible) return;
  if (node.matrixAutoUpdate) node.updateMatrix();
  if (node.parent) node.matrixWorld.multiplyMatrices(node.parent.matrixWorld, node.matrix);
  else node.matrixWorld.copy(node.matrix);
  if (node === inside.model.group) {
    putModel(inside.model);
    return;
  }
  if ((node as THREE.Sprite).isSprite) putSprite(node as THREE.Sprite);
  else if ((node as THREE.Mesh).isMesh) putMesh(node as THREE.Mesh);
  for (const child of node.children) walk(child, inside);
}

export function chestFrame(input: Float64Array): Float64Array {
  const [dt, width, height] = input;
  host.clientWidth = width;
  host.clientHeight = height;
  anchor = rectAt(input, 3);
  areas = [];
  for (let i = 0; i < input[7]; i += 1) areas.push(rectAt(input, 8 + i * 4));
  clockMs += dt * 1000;
  const run = callback;
  callback = null;
  run?.(clockMs);
  const nothingYet = new Float32Array(10);
  g.chestOut = nothingYet;
  const inside = opening as unknown as (Inside & { started: boolean }) | null;
  if (!inside?.started) return new Float64Array(0);
  for (const d of drawables.values()) {
    d.n = 0;
    d.data.length = 0;
  }
  walk(inside.scene, inside);
  const light = inside.light;
  light.updateWorldMatrix(true, false);
  const used = [...drawables.values()].filter((d) => d.n > 0);
  const out = new Float32Array(10 + used.reduce((sum, d) => sum + 2 + d.n * 20, 0));
  out.set([inside.camera.position.x, inside.camera.position.y, inside.camera.position.z], 0);
  out.set([light.matrixWorld.elements[12], light.matrixWorld.elements[13], light.matrixWorld.elements[14]], 3);
  out.set([light.color.r * light.intensity, light.color.g * light.intensity, light.color.b * light.intensity], 6);
  out[9] = used.length;
  let at = 10;
  for (const d of used) {
    out[at] = d.id;
    out[at + 1] = d.n;
    out.set(d.data, at + 2);
    at += 2 + d.n * 20;
  }
  g.chestOut = out;
  return new Float64Array(0);
}

/** A wireframe's lines: each triangle's edges once (WebGLGeometries' wireframe index). */
function wireOf(geometry: THREE.BufferGeometry): THREE.BufferGeometry {
  let wire = wires.get(geometry);
  if (!wire) {
    const index = geometry.index;
    const count = index ? index.count : geometry.getAttribute("position").count;
    const vertex = (i: number): number => (index ? index.getX(i) : i);
    const lines: number[] = [];
    for (let i = 0; i + 2 < count; i += 3) {
      const [a, b, c] = [vertex(i), vertex(i + 1), vertex(i + 2)];
      lines.push(a, b, b, c, c, a);
    }
    wire = new THREE.BufferGeometry();
    wire.setAttribute("position", geometry.getAttribute("position"));
    wire.setIndex(lines);
    wires.set(geometry, wire);
  }
  return wire;
}

export function chestDescriptors(): string {
  if (described >= order.length) return "";
  const fresh = order.slice(described).filter((d) => d !== null);
  described = order.length;
  if (fresh.length === 0) return "";
  const nodes = fresh.map((d) => (d.wire ? new THREE.LineSegments(wireOf(d.geometry), d.material) : new THREE.Mesh(d.geometry, d.material)));
  return JSON.stringify({ ids: fresh.map((d) => d.id), priorities: fresh.map((d) => d.priority), scene: JSON.parse(exportNodes(nodes)) });
}
