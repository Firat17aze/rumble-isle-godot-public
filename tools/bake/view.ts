/**
 * Reference picture from the live game's own renderer (ArenaView, three.js), for side-by-side
 * comparison with Godot: same island, same seed, same camera framing as game/scripts/match/match_camera.gd.
 * Query: ?seed=42&island=frontier&tier=medium&w=1280&h=720&out=ref/name.png[&x=..&z=..][&zoom=1]
 *        [&char=rex&atime=0]: the player drawn as that character, posed by animateActor at that time
 *        (tools/sim/actors.ts does the same in Godot; compare with --anim-time= --zoom=).
 */
import * as THREE from "three";
import { createGameState } from "../../upstream/src/simulation/state";
import { ArenaView } from "../../upstream/src/rendering/systems/arena";
import { QUALITY_PROFILES, type QualityTier } from "../../upstream/src/rendering/qualityProfiles";
import { CAMERA_TUNING } from "../../upstream/src/data/camera";
import { save } from "./meshPack";
import { CHARACTER_DESIGNS, CHARACTER_RENDER_TUNING, getCharacterDesignIndex } from "../../upstream/src/data/characters";
import { loadCharacterModels } from "../../upstream/src/rendering/characters/characterAssets";
import { buildCharacter } from "../../upstream/src/rendering/characters/characterRig";
import { animateActor } from "../../upstream/src/rendering/meshes/actorAnimation";
import { WEAPONS } from "../../upstream/src/data/weapons";
import { buildWeaponModel } from "../../upstream/src/rendering/meshes/weaponModel";
import { getActiveWeaponId } from "../../upstream/src/simulation/systems/inventory";
import { stableIndex } from "../../upstream/src/rendering/palette";
import type { ActorRecord } from "../../upstream/src/rendering/types";

async function main(): Promise<void> {
  const q = new URLSearchParams(location.search);
  const seed = Number(q.get("seed") ?? 42);
  const island = (q.get("island") ?? "frontier") as "frontier" | "atoll";
  const tier = (q.get("tier") ?? "medium") as QualityTier;
  const w = Number(q.get("w") ?? 1280);
  const h = Number(q.get("h") ?? 720);
  const quality = QUALITY_PROFILES[tier];
  const state = createGameState(seed, island === "frontier" ? { maxPlayers: 40 } : { maxPlayers: 40, island });
  const player = state.actors.find((a) => a.isPlayer)!;
  const focus = new THREE.Vector3(Number(q.get("x") ?? player.position.x), 0, Number(q.get("z") ?? player.position.z));

  const canvas = document.createElement("canvas");
  canvas.width = w;
  canvas.height = h;
  document.body.appendChild(canvas);
  const renderer = new THREE.WebGLRenderer({ canvas, antialias: quality.antialias, preserveDrawingBuffer: true, stencil: true });
  renderer.setSize(w, h, false);
  renderer.shadowMap.enabled = quality.shadows;
  renderer.shadowMap.autoUpdate = false;
  renderer.shadowMap.type = THREE.PCFShadowMap;
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  renderer.toneMapping = THREE.NeutralToneMapping;
  renderer.toneMappingExposure = 1.15;
  const scene = new THREE.Scene();
  const arena = new ArenaView(scene, renderer);
  arena.rebuild(state, quality);

  // Same framing as the game's CameraRig: fixed distance and pitch, horizontal view kept.
  const distance = CAMERA_TUNING.referenceViewHeight / 2 / Math.tan(((CAMERA_TUNING.referenceVerticalFov / 2) * Math.PI) / 180);
  const halfH = Math.tan(((CAMERA_TUNING.referenceVerticalFov / 2) * Math.PI) / 180) * CAMERA_TUNING.referenceAspect;
  const vfov = (2 * Math.atan(halfH / (w / h)) * 180) / Math.PI;
  const camera = new THREE.PerspectiveCamera(vfov, w / h, 1, 600);
  camera.zoom = CAMERA_TUNING.islandZoom * Number(q.get("zoom") ?? 1);
  camera.updateProjectionMatrix();
  const el = (CAMERA_TUNING.elevationDegrees * Math.PI) / 180;
  camera.position.set(focus.x, Math.sin(el) * distance, focus.z + Math.cos(el) * distance);
  camera.lookAt(focus);
  scene.add(camera);
  const charId = q.get("char");
  if (charId) {
    await loadCharacterModels([charId as (typeof CHARACTER_DESIGNS)[number]["id"]]);
    const design = CHARACTER_DESIGNS[getCharacterDesignIndex(charId)];
    const rig = buildCharacter(design, { detail: "low", seed: stableIndex(`${player.id}-gestures`, 1_000_000) });
    rig.root.scale.setScalar(1.2 * CHARACTER_RENDER_TUNING.visualScale);
    rig.root.position.set(player.position.x, 0, player.position.z);
    rig.root.rotation.y = -Math.atan2(player.facing.z, player.facing.x);
    const record = { ...rig, motionOffset: stableIndex(`${player.id}-motion`, 1000) * 0.01, lastRootX: player.position.x, lastRootZ: player.position.z, lastRootYaw: 0 } as unknown as ActorRecord;
    animateActor(record, player, WEAPONS[getActiveWeaponId(player)], Number(q.get("atime") ?? 0), state.elapsed);
    if (q.get("weapon")) buildWeaponModel(rig.weapon, WEAPONS[getActiveWeaponId(player)]);
    scene.add(rig.root);
  }
  arena.updateSky(0);
  arena.update(0);
  scene.updateMatrixWorld(true);
  arena.updateSun(camera, true);
  renderer.shadowMap.needsUpdate = true;
  renderer.render(scene, camera);
  renderer.render(scene, camera);
  const sun = (arena as any).sun as THREE.DirectionalLight; // eslint-disable-line @typescript-eslint/no-explicit-any
  const hemi = (arena as any).hemisphere as THREE.HemisphereLight; // eslint-disable-line @typescript-eslint/no-explicit-any
  console.log(`[bake] lights sun ${sun.intensity} ${sun.color.getHexString()} pos ${sun.position.toArray().map((v) => v.toFixed(1))} target ${sun.target.position.toArray().map((v) => v.toFixed(1))} hemi ${hemi.intensity} ${hemi.color.getHexString()} ${hemi.groundColor.getHexString()} exposure ${renderer.toneMappingExposure}`);
  const blob = await new Promise<Blob>((resolve) => canvas.toBlob((b) => resolve(b!), "image/png"));
  await save(q.get("out") ?? "ref/view.png", blob);
  console.log(`[bake] done focus ${focus.x.toFixed(2)} ${focus.z.toFixed(2)}`);
}

main().catch((error: unknown) => console.log(`[bake] failed ${error instanceof Error ? `${error.message}\n${error.stack}` : String(error)}`));
