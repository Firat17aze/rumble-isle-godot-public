/**
 * Character bake: loads every character model with the live game's own loader
 * (loadCharacterModels: rest pose baked, rigid head skin, stray shards removed, texture plugin) and
 * saves what both halves of the Godot app need (game/baked/characters/<id>.{json,bin,png}):
 *   - Godot draws the low/high meshes (skinned to boneOrder) with the texture atlas;
 *   - the app's JavaScript rebuilds the same CharacterAsset (joints, body, worn props, geometry)
 *     so buildCharacter/animateRig run unchanged.
 */
import * as THREE from "three";
import { CHARACTER_IDS } from "../../upstream/src/data/characters";
import { getCharacterAsset, loadCharacterModels } from "../../upstream/src/rendering/characters/characterAssets";
import { MeshPack, save } from "./meshPack";

const v3 = (v: THREE.Vector3): number[] => [v.x, v.y, v.z];

/**
 * The atlas's KHR_texture_transform (quantized UVs scaled back up: three keeps it on map.matrix)
 * baked into the UVs, so Godot samples the atlas with plain UVs.
 */
function withAtlasUv(geometry: THREE.BufferGeometry, map: THREE.Texture | null): THREE.BufferGeometry {
  const uv = geometry.getAttribute("uv");
  if (!map || !uv) return geometry;
  map.updateMatrix();
  const out = geometry.clone();
  const data = new Float32Array(uv.count * 2);
  const p = new THREE.Vector2();
  for (let i = 0; i < uv.count; i += 1) {
    p.set(uv.getX(i), uv.getY(i)).applyMatrix3(map.matrix);
    data[i * 2] = p.x;
    data[i * 2 + 1] = p.y;
  }
  out.setAttribute("uv", new THREE.BufferAttribute(data, 2));
  return out;
}

async function texturePng(texture: THREE.Texture | null): Promise<Blob | null> {
  const image = texture?.image as (CanvasImageSource & { width: number; height: number }) | undefined;
  // KTX2 (compressed) atlases have no drawable image: tools/assets/character-textures.mjs takes the
  // model's embedded PNG instead.
  if (!image || (texture as THREE.CompressedTexture).isCompressedTexture) return null;
  const canvas = document.createElement("canvas");
  canvas.width = image.width;
  canvas.height = image.height;
  const ctx = canvas.getContext("2d")!;
  if (texture!.flipY) {
    ctx.translate(0, image.height);
    ctx.scale(1, -1);
  }
  ctx.drawImage(image, 0, 0);
  return new Promise((resolve) => canvas.toBlob((b) => resolve(b), "image/png"));
}

async function main(): Promise<void> {
  const ids = new URLSearchParams(location.search).get("ids")?.split(",") ?? [...CHARACTER_IDS];
  await loadCharacterModels(ids as typeof CHARACTER_IDS);
  const index: string[] = [];
  for (const id of ids) {
    const asset = getCharacterAsset(id as (typeof CHARACTER_IDS)[number]);
    if (!asset) {
      console.log(`[bake] ${id}: not loaded`);
      continue;
    }
    const pack = new MeshPack();
    const map = asset.material.map;
    pack.addGeometry("low", withAtlasUv(asset.lods.low.geometry, map), null);
    pack.addGeometry("high", withAtlasUv(asset.lods.high.geometry, map), null);
    const worn = (asset.wornProps ?? []).map((prop, i) => {
      pack.addGeometry(`worn:${i}`, withAtlasUv(prop.geometry, map), null);
      if (prop.blade) pack.addGeometry(`worn-blade:${i}`, withAtlasUv(prop.blade, map), null);
      return { id: prop.id, bone: prop.bone, position: v3(prop.position), quaternion: prop.quaternion.toArray(), geometry: `worn:${i}`, blade: prop.blade ? `worn-blade:${i}` : null };
    });
    const m = asset.material;
    const json = {
      id,
      joints: Object.fromEntries(Object.entries(asset.joints).map(([k, v]) => [k, v3(v as THREE.Vector3)])),
      digitJoints: asset.digitJoints ? Object.fromEntries(Object.entries(asset.digitJoints).map(([k, v]) => [k, v3(v)])) : null,
      height: asset.height,
      body: asset.body,
      boneOrder: { low: asset.lods.low.boneOrder, high: asset.lods.high.boneOrder },
      material: {
        color: m.color.getHex(),
        roughness: m.roughness,
        metalness: m.metalness,
        vertexColors: m.vertexColors,
        doubleSided: m.side === THREE.DoubleSide,
        hasMap: !!m.map,
        flipY: m.map?.flipY ?? false,
        colorSpace: m.map?.colorSpace ?? null
      },
      wornProps: worn,
      entries: pack.entries
    };
    await save(`characters/${id}.bin`, pack.blob());
    await save(`characters/${id}.json`, JSON.stringify(json));
    const png = await texturePng(m.map);
    if (png) await save(`characters/${id}.png`, png);
    index.push(id);
    console.log(`[bake] ${id}: low ${asset.lods.low.geometry.getAttribute("position").count} verts, high ${asset.lods.high.geometry.getAttribute("position").count}, worn ${worn.length}, texture ${png ? "yes" : "no"}`);
  }
  await save("characters/index.json", JSON.stringify(index));
  console.log("[bake] done");
}

main().catch((error: unknown) => console.log(`[bake] failed ${error instanceof Error ? `${error.message}\n${error.stack}` : String(error)}`));
