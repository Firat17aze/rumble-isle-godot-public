/**
 * Island bake: builds each island with the live game's own ArenaView (upstream/src/rendering) and
 * saves everything Godot needs to draw it the same way (game/baked/islands/<id>/...):
 *   static.json/.bin     ground, water, overlay, world chunks, small props, contact shadows
 *   houses.json/.bin     per house: roof, front wall, interior (they fade / show at runtime)
 *   trees.json/.bin      tile batches (vertex attribute treeIndex) + each tree on its own (felled)
 *   breakables.json/.bin per breakable cover: its four looks (intact, cracked, battered, rubble)
 * plus the detail texture array and surface tables (shared, game/baked/world/).
 * Run by tools/bake/run.mjs (Playwright); progress goes to the console.
 */
import * as THREE from "three";
import { createGameState } from "../../upstream/src/simulation/state";
import { ArenaView } from "../../upstream/src/rendering/systems/arena";
import { QUALITY_PROFILES } from "../../upstream/src/rendering/qualityProfiles";
import { createDetailTexture, SURFACE_DETAIL, SMOOTH_SURFACES, SURFACE_COUNT } from "../../upstream/src/rendering/materials/surfaces";
import { MeshPack, save } from "./meshPack";

type Any = any; // eslint-disable-line @typescript-eslint/no-explicit-any

function materialKey(material: THREE.Material | THREE.Material[]): string {
  const m = Array.isArray(material) ? material[0] : material;
  const key = (m as Any).customProgramCacheKey?.() as string | undefined;
  return key && key.startsWith("world:") ? key : `other:${m.type}`;
}

function meshMeta(mesh: THREE.Mesh): Record<string, unknown> {
  const [, variant, wind] = materialKey(mesh.material).split(":");
  return {
    variant: variant ?? "other",
    wind: wind === "1",
    castShadow: mesh.castShadow,
    receiveShadow: mesh.receiveShadow,
    renderOrder: mesh.renderOrder,
    visible: mesh.visible,
    material: materialKey(mesh.material)
  };
}

async function saveWorldShared(): Promise<void> {
  const detail = createDetailTexture();
  const image = detail.image as { data: Uint8Array; width: number; height: number; depth: number };
  await save("world/detail.rgba", new Blob([image.data.slice().buffer as ArrayBuffer]));
  const surf = Array.from({ length: SURFACE_COUNT }, (_, id) => {
    const d = (SURFACE_DETAIL as Any)[id];
    return d ? [d.scale, d.amount, d.slot.layer, d.slot.channel] : [1, 0, 0, 0];
  });
  const smooth = Array.from({ length: SURFACE_COUNT }, (_, id) => ((SMOOTH_SURFACES as readonly number[]).includes(id) ? 1 : 0));
  await save("world/surfaces.json", JSON.stringify({ size: image.width, layers: image.depth, surf, smooth }));
}

async function bakeIsland(id: "frontier" | "atoll", renderer: THREE.WebGLRenderer): Promise<void> {
  const state = createGameState(1, id === "frontier" ? { maxPlayers: 40 } : { maxPlayers: 40, island: id });
  const scene = new THREE.Scene();
  const arena = new ArenaView(scene, renderer);
  arena.rebuild(state, QUALITY_PROFILES.high);
  const island = (arena as Any).island as Any;
  scene.updateMatrixWorld(true);

  // --- houses ---------------------------------------------------------------------------------
  const houseMeshes = new Map<THREE.Object3D, string>();
  const houses = new MeshPack();
  for (const [houseId, rec] of island.roofs as Map<string, { mesh: THREE.Mesh }>) {
    houses.addGeometry(`roof:${houseId}`, rec.mesh.geometry, rec.mesh.matrixWorld, { ...meshMeta(rec.mesh), house: houseId, part: "roof" });
    houseMeshes.set(rec.mesh, "roof");
  }
  for (const [houseId, rec] of island.fronts as Map<string, { mesh: THREE.Mesh }>) {
    houses.addGeometry(`front:${houseId}`, rec.mesh.geometry, rec.mesh.matrixWorld, { ...meshMeta(rec.mesh), house: houseId, part: "front" });
    houseMeshes.set(rec.mesh, "front");
  }
  for (const [houseId, mesh] of island.interiors as Map<string, THREE.Mesh>) {
    houses.addGeometry(`interior:${houseId}`, mesh.geometry, mesh.matrixWorld, { ...meshMeta(mesh), house: houseId, part: "interior" });
    houseMeshes.set(mesh, "interior");
  }
  const layout = island.layout as Any;
  const houseInfo = (layout.houses as Any[]).map((h) => ({ id: h.def.id, outer: h.outer, x: h.def.x, z: h.def.z }));
  await save(`islands/${id}/houses.bin`, houses.blob());
  await save(`islands/${id}/houses.json`, JSON.stringify({ entries: houses.entries, houses: houseInfo }));
  console.log(`[bake] ${id}: houses ${houses.entries.length}`);

  // --- static world ---------------------------------------------------------------------------
  const stat = new MeshPack();
  const skip = new Set<THREE.Object3D>([island.roofStrikes?.group].filter(Boolean));
  let n = 0;
  island.world.traverse((object: THREE.Object3D) => {
    if (!(object as THREE.Mesh).isMesh || houseMeshes.has(object)) return;
    let parent: THREE.Object3D | null = object;
    while (parent) {
      if (skip.has(parent)) return;
      parent = parent.parent;
    }
    const mesh = object as THREE.Mesh;
    const small = mesh.parent === island.smallProps;
    stat.addGeometry(`static:${n++}`, mesh.geometry, mesh.matrixWorld, { ...meshMeta(mesh), smallProp: small });
  });
  await save(`islands/${id}/static.bin`, stat.blob());
  await save(`islands/${id}/static.json`, JSON.stringify({ entries: stat.entries }));
  console.log(`[bake] ${id}: static ${stat.entries.length}`);

  // --- trees ----------------------------------------------------------------------------------
  const treesView = island.trees as Any;
  const records = [...(treesView.records as Map<string, Any>).values()];
  const batches = new Map<THREE.BufferGeometry, Any[]>();
  for (const r of records) {
    const list = batches.get(r.batch) ?? [];
    list.push(r);
    batches.set(r.batch, list);
  }
  const trees = new MeshPack();
  const treeIds: string[] = [];
  const treeProps: Any[] = [];
  for (const [batch, list] of batches) {
    // Vertices are in record order (mergeGeometries concatenates), so each tree owns a vertex run.
    const tag = new Float32Array(batch.getAttribute("position").count);
    let v = 0;
    for (const r of list) {
      const count = r.source.getAttribute("position").count;
      tag.fill(treeIds.length, v, v + count);
      v += count;
      treeIds.push(r.id);
      treeProps.push({ id: r.id, type: r.prop.type, x: r.prop.x, z: r.prop.z, scale: r.prop.scale });
    }
    const tagged = batch.clone();
    tagged.setAttribute("treeIndex", new THREE.BufferAttribute(tag, 1));
    tagged.setIndex(new THREE.BufferAttribute(new Uint32Array(list.flatMap((r: Any) => r.indices)), 1));
    trees.addGeometry(`treebatch:${trees.entries.length}`, tagged, null, { batch: true });
  }
  for (const r of records) trees.addGeometry(`tree:${r.id}`, r.source, null, { batch: false, tree: r.id });
  await save(`islands/${id}/trees.bin`, trees.blob());
  await save(`islands/${id}/trees.json`, JSON.stringify({ entries: trees.entries, trees: treeProps }));
  console.log(`[bake] ${id}: trees ${records.length} in ${batches.size} batches`);

  // --- breakables -----------------------------------------------------------------------------
  const breakView = island.breakables as Any;
  const brk = new MeshPack();
  const pieces: Any[] = [];
  for (const r of breakView.records as Any[]) {
    pieces.push({ id: r.coverId, x: r.x, z: r.z, material: r.material });
    (r.looks as THREE.BufferGeometry[]).forEach((geometry, look) => brk.addGeometry(`break:${r.coverId}:${look}`, geometry, null, { cover: r.coverId, look }));
  }
  await save(`islands/${id}/breakables.bin`, brk.blob());
  await save(`islands/${id}/breakables.json`, JSON.stringify({ entries: brk.entries, pieces }));
  console.log(`[bake] ${id}: breakables ${pieces.length}`);
}

async function main(): Promise<void> {
  const canvas = document.createElement("canvas");
  canvas.width = 256;
  canvas.height = 256;
  document.body.appendChild(canvas);
  const renderer = new THREE.WebGLRenderer({ canvas });
  await saveWorldShared();
  const which = new URLSearchParams(location.search).get("islands")?.split(",") ?? ["frontier", "atoll"];
  for (const id of which) await bakeIsland(id as "frontier" | "atoll", renderer);
  console.log("[bake] done");
}

main().catch((error: unknown) => console.log(`[bake] failed ${error instanceof Error ? `${error.message}\n${error.stack}` : String(error)}`));
