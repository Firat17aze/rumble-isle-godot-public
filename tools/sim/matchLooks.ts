/**
 * The looks a match draws that the live game builds with three.js: ground loot (createLootMesh), bullets and rockets
 * (createProjectileMesh, plain or in a skin's colour and style), a gun in its skin and a gun without its magazine
 * (a moment of a reload). One place builds them for both users:
 *
 *   app.ts lookExport              the running game, for a look that was not baked (a live update's new skin)
 *   weapon_skins_bake.ts           ahead of time, every look there can be (allMatchLooks) -> res://baked/looks
 *
 * A look is known by its key (lootKey, projectileKey, gunKey); lookFile(key) is its file name in the bake.
 */
import * as THREE from "three";
import { AMMO_LOOT_ACCENT_COLORS, LOOT_TUNING } from "../../upstream/src/data/loot";
import { WEAPON_IDS, WEAPONS, type WeaponId } from "../../upstream/src/data/weapons";
import { WEAPON_SKINS, type WeaponSkinId } from "../../upstream/src/data/weaponSkins";
import { createLootMesh, lootVisualKey } from "../../upstream/src/rendering/meshes/lootMesh";
import { createProjectileMesh, projectileVisualKey, type SkinTracer } from "../../upstream/src/rendering/meshes/projectileMesh";
import { buildWeaponModel, setWeaponMagazineSeated } from "../../upstream/src/rendering/weapons/models";
import type { Loot, Projectile } from "../../upstream/src/simulation/state";
import { exportObject } from "./threeExport";

export interface BuiltLook {
  root: THREE.Object3D;
  extras: Record<string, unknown>;
  named?: Record<string, THREE.Object3D | undefined>;
}

export const lootKey = (l: Loot): string => `loot:${lootVisualKey(l)}`;
export const projectileKey = (p: Projectile, skin: SkinTracer | null): string => `projectile:${projectileVisualKey(p, skin)}`;
export const gunKey = (weapon: string, skin: string, bare: boolean): string => `weaponskin:${weapon}:${skin}${bare ? ":bare" : ""}`;
export const lookFile = (key: string): string => `look~${key.replaceAll(":", "~")}`;

/**
 * A skin bullet's motion (projectileMesh animate(age): flicker, spin, flutter), played back in
 * Godot. Live calls it with state.elapsed - born, which moves in whole 60 Hz steps, so one sample
 * per step is exact: {fps, frames, nodes (traverse indices, as `named`),
 * data: per frame, per node, the local matrix's 12 affine numbers (column-major, no last row)}.
 * Only nodes that move are kept. The rest pose left behind is age 0's, as live shows first.
 */
function sampleAnimation(root: THREE.Object3D, animate: (time: number) => void) {
  // 1.2 s: past the longest flight (a rocket, range 24 at speed 28 = 0.86 s). Projectile.life
  // counts down, so the sampled bullet's own life would come up short.
  const frames = 72;
  const order: THREE.Object3D[] = [];
  root.traverse((node) => order.push(node));
  const poses: number[][][] = [];
  for (let f = 0; f < frames; f++) {
    animate(f / 60);
    poses.push(order.map((node) => {
      node.updateMatrix();
      const e = node.matrix.elements;
      return [e[0], e[1], e[2], e[4], e[5], e[6], e[8], e[9], e[10], e[12], e[13], e[14]].map((v) => Math.round(v * 1e4) / 1e4);
    }));
  }
  animate(0);
  root.updateMatrixWorld(true);
  const nodes = order.map((_, i) => i).filter((i) => i > 0 && poses.some((pose) => pose[i].some((v, k) => v !== poses[0][i][k])));
  if (nodes.length === 0) return null;
  const data: number[] = [];
  for (const pose of poses) for (const i of nodes) data.push(...pose[i]);
  return { fps: 60, frames, nodes, data };
}

export function buildProjectile(sample: Projectile, skin: SkinTracer | null): BuiltLook {
  const record = createProjectileMesh(sample, skin);
  const anim = record.animate ? sampleAnimation(record.root, record.animate) : null;
  return {
    root: record.root,
    extras: { streakLength: record.streakLength ?? 0, splash: sample.splashRadius > 0, ...(anim ? { anim } : {}) },
    named: { streak: record.streak }
  };
}

export function buildLoot(sample: Loot): BuiltLook {
  const record = createLootMesh(sample);
  // (The export puts the root at rest, scale 1: its size goes along, as does the pickup ring's.)
  return {
    root: record.root,
    extras: {
      kind: sample.kind,
      spinSpeed: LOOT_TUNING.visuals.spinSpeed[sample.kind],
      scale: record.root.scale.x,
      ring: [LOOT_TUNING.visuals.pickupRing[sample.kind].inner, LOOT_TUNING.visuals.pickupRing[sample.kind].outer]
    },
    named: { pickupFill: record.pickupFill, pickupEdge: record.pickupEdge }
  };
}

/** The gun `weapon` in `skin` ("" plain) as a match shows it; `bare`: its magazine out (reloadView.ts). */
export function buildGun(weapon: string, skin: string, bare: boolean): BuiltLook {
  const root = new THREE.Group();
  buildWeaponModel(root, { id: weapon as WeaponId }, false, (skin || null) as WeaponSkinId | null, true);
  if (bare) {
    setWeaponMagazineSeated(root, false);
    for (const child of [...root.children]) if (!child.visible) root.remove(child);
  }
  root.updateMatrixWorld(true);
  return { root, extras: { weaponSkin: `${weapon}:${skin}` } };
}

/** JSON {scene (threeExport), extras, named: {name: node index}}; bytes in threeExportBytes. */
export function exportLook(built: BuiltLook): string {
  const scene = exportObject(built.root);
  const named: Record<string, number> = {};
  let index = 0;
  built.root.traverse((node) => {
    for (const [name, target] of Object.entries(built.named ?? {})) if (node === target) named[name] = index;
    index += 1;
  });
  return JSON.stringify({ scene: JSON.parse(scene), extras: built.extras, named });
}

/** Every look a battle royale can show: [key, build]. (A gun in its skin with its magazine is weaponSkinModel's.) */
export function allMatchLooks(): Array<[string, () => BuiltLook]> {
  const out = new Map<string, () => BuiltLook>();
  const at = { x: 0, z: 0 };
  const loot = (l: Partial<Loot>): void => {
    const sample = { id: "", position: at, radius: 1, ...l } as Loot;
    out.set(lootKey(sample), () => buildLoot(sample));
  };
  for (const weapon of WEAPON_IDS) loot({ kind: "weapon", weapon });
  loot({ kind: "health" });
  for (const ammoType of [undefined, ...(Object.keys(AMMO_LOOT_ACCENT_COLORS) as NonNullable<Loot["ammoType"]>[])])
    for (const stack of Object.values(LOOT_TUNING.ammo.stacks)) loot({ kind: "ammo", ammoType, amount: stack.bulletCount });
  const shot = (weapon: WeaponId, skin: SkinTracer | null): void => {
    const w = WEAPONS[weapon];
    const sample = { id: "", ownerId: "", position: at, velocity: { x: 1, z: 0 }, damage: 0, radius: w.radius, splashRadius: w.splashRadius, life: 1, color: w.color } as Projectile;
    out.set(projectileKey(sample, skin), () => buildProjectile(sample, skin));
  };
  for (const weapon of WEAPON_IDS) {
    shot(weapon, null);
    out.set(gunKey(weapon, "", true), () => buildGun(weapon, "", true));
  }
  for (const [skin, def] of Object.entries(WEAPON_SKINS)) {
    // (As weaponSkins.ts tracerOf.)
    shot(def.weapon, { color: def.tracer, bullet: def.bullet ?? "streak", ...(def.rocket ? { rocket: def.rocket } : {}) });
    out.set(gunKey(def.weapon, skin, true), () => buildGun(def.weapon, skin, true));
  }
  return [...out];
}
