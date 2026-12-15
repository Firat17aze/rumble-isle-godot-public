/**
 * Weapon skins in matches (live rendering/systems/actors.ts weaponSkinFor + rendering/weapons/
 * models.ts buildWeaponModel): which skin each actor's gun wears, and the skinned gun itself.
 *
 * - The player wears their loadout's (save.loadout.weaponSkinIds), other humans online the
 *   server's look, and bots show skins off: BOT_SKIN_CHANCE of them carry one, picked from their
 *   id (live botSkin), so it's the same gun all match.
 * - weaponSkinModel builds the gun as live does (patterned body, kit, outline shell) and exports it
 *   (threeExport) with each material's shine / outline settings (the shader patches live adds in
 *   onBeforeCompile, ported in game/shaders/weapon_skin.gdshader and weapon_outline.gdshader).
 *
 *   weaponSkinFor(json {actor, weapon}) -> skin id or ""     setPlayerWeaponSkins(json)
 *   weaponSkinModel(json {weapon, skin}) -> threeExport JSON (+ threeExportBytes)
 */
import * as THREE from "three";
import type { Actor, GameState } from "../../upstream/src/simulation/types";
import type { SkinTracer } from "../../upstream/src/rendering/meshes/projectileMesh";
import type { WeaponId } from "../../upstream/src/data/weapons";
import { equippedSkin, WEAPON_SKINS, type WeaponSkinId } from "../../upstream/src/data/weaponSkins";
import { botSkin } from "../../upstream/src/rendering/systems/actors";
import { buildWeaponModel } from "../../upstream/src/rendering/weapons/models";
import { bakedFit, type ShowcaseFit } from "./bundleBaked";
import { exportObject } from "./threeExport";

let playerSkins: Partial<Record<WeaponId, string>> = {};
let lookSkins: Record<string, Partial<Record<WeaponId, string>>> = {};

/** The player's loadout skins (save.loadout.weaponSkinIds: weapon -> skin). */
export function setPlayerWeaponSkins(json: string): string {
  playerSkins = (JSON.parse(json || "{}") as Partial<Record<WeaponId, string>>) ?? {};
  return "";
}

/** Other humans' skins (online: the server's looks; actor id -> weapon -> skin). */
export function setLookWeaponSkins(skins: Record<string, Partial<Record<WeaponId, string>>>): void {
  lookSkins = skins;
}

/** The skin `actor` shows on `weapon` (ActorView.weaponSkinFor), or null. */
export function skinOfActor(actor: Actor | undefined, weapon: WeaponId): WeaponSkinId | null {
  if (!actor || actor.zombie) return null;
  if (actor.isPlayer) return equippedSkin(playerSkins, weapon);
  if (lookSkins[actor.id]) return equippedSkin(lookSkins[actor.id], weapon);
  return botSkin(actor.id, weapon);
}

/** The skin `state.actors[index]` shows on `weapon`, or "". */
export function weaponSkinOf(state: GameState | null, index: number, weapon: string): string {
  return skinOfActor(state?.actors[index], weapon as WeaponId) ?? "";
}

/** What a shooter's skin fires (ActorView.tracerColor): colour and bullet style, or null. */
export function tracerOf(actor: Actor | undefined, weapon: WeaponId): SkinTracer | null {
  const skin = skinOfActor(actor, weapon);
  if (!skin) return null;
  const { tracer, bullet, rocket } = WEAPON_SKINS[skin];
  return { color: tracer, bullet: bullet ?? "streak", ...(rocket ? { rocket } : {}) };
}

/** The player's own skin on `weapon` (the lobby hero's gun: characterStage setHeldWeapon), or "". */
export function playerWeaponSkin(weapon: string): string {
  return equippedSkin(playerSkins, weapon as WeaponId) ?? "";
}

/**
 * The skinned gun exported for Godot: outline on as the match shows it (far camera), off for the
 * close-ups (lobby hero, stages).
 */
export function weaponSkinModel(json: string): string {
  const o = JSON.parse(json) as { weapon: string; skin: string; outline?: boolean };
  const skin = WEAPON_SKINS[o.skin as WeaponSkinId] ? (o.skin as WeaponSkinId) : null;
  const root = new THREE.Group();
  buildWeaponModel(root, { id: o.weapon as WeaponId }, false, skin, o.outline ?? true);
  root.updateMatrixWorld(true);
  return exportObject(root);
}

/** characterStage showcaseRifleLength: the assault rifle's length, the longest a gun is shown. */
let rifleLength = 0;

/**
 * characterStage.showWeapon's fit for `weapon` in `skin` (json {weapon, skin}): the model (built as
 * weaponSkinModel with the outline off) is centred on its box and scaled WEAPON_SHOWCASE_SCALE 1.25,
 * no longer than the rifle; it sits 1.15 up. -> JSON {center: [x, y, z], scale, height}.
 * The game's bundle has every gun's and skin's fit worked out ahead (bundle_bake.ts): measuring one builds the whole
 * gun, 100-350 ms on a phone at each tap of the Weapons tab.
 */
export function showcaseWeaponFit(json: string): string {
  const o = JSON.parse(json) as { weapon: string; skin: string };
  const skin = WEAPON_SKINS[o.skin as WeaponSkinId] ? (o.skin as WeaponSkinId) : null;
  return JSON.stringify(bakedFit(o.weapon, skin) ?? measureFit(o.weapon as WeaponId, skin));
}

export function measureFit(weapon: WeaponId, skin: WeaponSkinId | null): ShowcaseFit {
  if (rifleLength <= 0) {
    const rifle = new THREE.Group();
    buildWeaponModel(rifle, { id: "ranger" }, false, null, false);
    const size = new THREE.Box3().setFromObject(rifle).getSize(new THREE.Vector3());
    rifleLength = Math.max(size.x, size.y, size.z);
  }
  const model = new THREE.Group();
  buildWeaponModel(model, { id: weapon }, false, skin, false);
  const box = new THREE.Box3().setFromObject(model);
  const center = box.getCenter(new THREE.Vector3());
  const size = box.getSize(new THREE.Vector3());
  const length = Math.max(size.x, size.y, size.z);
  const scale = 1.25 * Math.min(1, rifleLength / Math.max(1e-6, length));
  return { center: [center.x, center.y, center.z], scale, height: 1.15 };
}
