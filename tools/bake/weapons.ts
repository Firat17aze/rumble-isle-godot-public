/**
 * Weapon bake: every held weapon built by the live game's buildWeaponModel (default look, no skin),
 * one mesh-pack entry per material batch, in the weapon socket's space (game/baked/weapons/).
 * Materials keep three's MeshStandardMaterial numbers (colours linear); DataTexture maps are
 * written raw (<name>.rgba, width x height x 4). Frames (muzzle, grips...) keep their transforms.
 */
import * as THREE from "three";
import { WEAPON_IDS } from "../../upstream/src/data/weapons";
import { buildWeaponModel } from "../../upstream/src/rendering/meshes/weaponModel";
import { MeshPack, save } from "./meshPack";

const lin = (c: THREE.Color): number[] => [c.r, c.g, c.b];

async function main(): Promise<void> {
  const pack = new MeshPack();
  const maps = new Map<THREE.Texture, string>();
  const weapons: Record<string, unknown> = {};
  for (const id of WEAPON_IDS) {
    const root = new THREE.Group();
    buildWeaponModel(root, { id });
    root.updateMatrixWorld(true);
    const parts: unknown[] = [];
    const frames: Record<string, number[]> = {};
    root.traverse((node) => {
      if (node === root) return;
      const mesh = node as THREE.Mesh;
      if (!mesh.isMesh) {
        if (node.name) frames[node.name] = node.matrixWorld.toArray();
        return;
      }
      const m = mesh.material as THREE.MeshStandardMaterial;
      let map: string | null = null;
      if (m.map) {
        map = maps.get(m.map) ?? null;
        if (!map) {
          map = `map${maps.size}`;
          maps.set(m.map, map);
          const img = m.map.image as { data: Uint8Array; width: number; height: number };
          await0.push(save(`weapons/${map}.rgba`, new Blob([new Uint32Array([img.width, img.height]), img.data])));
        }
      }
      const name = `${id}:${parts.length}`;
      pack.addGeometry(name, mesh.geometry, mesh.matrixWorld);
      parts.push({
        entry: name,
        material: m.name,
        color: lin(m.color),
        roughness: m.roughness,
        metalness: m.metalness,
        emissive: lin(m.emissive.clone().multiplyScalar(m.emissiveIntensity)),
        map,
        flat: m.flatShading,
        doubleSided: m.side === THREE.DoubleSide,
        transparent: m.transparent,
        opacity: m.opacity,
        vertexColors: m.vertexColors
      });
    });
    weapons[id] = { parts, frames };
  }
  await Promise.all(await0);
  await save("weapons/weapons.bin", pack.blob());
  await save("weapons/weapons.json", JSON.stringify({ weapons, entries: pack.entries }));
  console.log(`[bake] weapons ${WEAPON_IDS.length}, entries ${pack.entries.length}, maps ${maps.size}`);
  console.log("[bake] done");
}
const await0: Promise<void>[] = [];

main().catch((error: unknown) => console.log(`[bake] failed ${error instanceof Error ? `${error.message}\n${error.stack}` : String(error)}`));
