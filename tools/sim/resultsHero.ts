/**
 * The results' character on their stand (CharacterStage.renderResultsPictures): who was played, the rifle in hand,
 * half a second into their idle, framed as their whole-body picture with room below for the stand, wearing the
 * face of the result: joy on a win, a smile in the top three, disappointment otherwise.
 */
import * as THREE from "three";
import { animateRig } from "../../upstream/src/rendering/characters/characterAnimation";
import type { FaceId } from "../../upstream/src/rendering/characters/faceMoods";
import { STUDIO_FOV } from "../../upstream/src/rendering/characters/lobbyCamera";
import { buildWeaponModel } from "../../upstream/src/rendering/weapons/models";
import type { WeaponSkinId } from "../../upstream/src/data/weaponSkins";
import { WEAPONS } from "../../upstream/src/data/weapons";
import { resultsBoxes } from "./characterMeasures";
import { stageRig, stageRigLength, writeStageRig } from "./actors";

const FACES: Record<string, FaceId> = { win: "grin", top: "smile", out: "disappointed" };
/** PROFILE_PICTURE_MARGIN, and resultsStand.ts ISLAND_TUFTS. */
const MARGIN = 1.08;
const TUFTS = [
  [-0.3, -0.72],
  [-0.7, 0.3],
  [0.62, 0.6],
  [0.5, -0.66]
];
const HEAD = 3 + 3 + 2 + 1 + 8;

let lastBox: number[] = [];
/** The box the last resultsHero was framed by. */
export const resultsBox = (): number[] => lastBox;

/**
 * json {id, skin, mood, aspect}. Out: [rig scale, the camera's place and what it looks at (3 + 3), where the feet
 * stand in the picture (x, y: shares of its width and height), how wide 1 m is there (share of the width), the four
 * tufts (x, y), then the pose block]. The picture is square to the camera (STUDIO_FOV) and carried on downward.
 */
export function resultsHero(json: string): Float32Array {
  const o = JSON.parse(json) as { id: string; skin?: string; mood?: string; aspect: number };
  const hero = stageRig(o.id, 1);
  if (!hero) return new Float32Array(0);
  const { rig } = hero;
  // framePicture: the whole body and the gun, straight on along x. (Measured ahead: building the gun and reading
  // every vertex was 0.28 s on a phone, as the results came up.)
  const baked = resultsBoxes.get(o.id)?.[o.skin ?? ""];
  if (!baked) buildWeaponModel(rig.weapon, WEAPONS.ranger, false, (o.skin || null) as WeaponSkinId | null, false);
  for (let t = 0; t <= 0.6 + 1e-6; t += 1 / 30) {
    animateRig(rig, { time: t, weaponWeight: 1, holdWeapon: true, weaponClass: WEAPONS.ranger.className, gestures: false, dance: null });
  }
  hero.face.still(FACES[o.mood ?? "out"] ?? (o.mood as FaceId));
  rig.root.updateWorldMatrix(true, true);
  const box = baked ? new THREE.Box3(new THREE.Vector3(...baked.slice(0, 3)), new THREE.Vector3(...baked.slice(3))) : new THREE.Box3().setFromObject(rig.root);
  lastBox = [...box.min.toArray(), ...box.max.toArray()];
  box.min.y = Math.min(box.min.y, 0);
  const center = box.getCenter(new THREE.Vector3());
  const size = box.getSize(new THREE.Vector3());
  const camera = new THREE.PerspectiveCamera(STUDIO_FOV, 1, 0.1, 60);
  const distance = (Math.max(size.y, size.z) * MARGIN) / 2 / Math.tan(THREE.MathUtils.degToRad(STUDIO_FOV / 2)) + size.x / 2;
  camera.position.copy(center).addScaledVector(new THREE.Vector3(9.2, 0.9, 0).normalize(), distance);
  camera.lookAt(center);
  camera.updateMatrixWorld(true);
  const onPicture = (x: number, z: number): [number, number] => {
    const point = new THREE.Vector3(x, 0, z).project(camera);
    return [(point.x + 1) / 2, (1 - point.y) / 2 / o.aspect];
  };
  const out = writeStageRig(hero, 1, new Float32Array(0), HEAD);
  const feet = onPicture(0, 0);
  out.set([...camera.position.toArray(), ...center.toArray(), ...feet, onPicture(0, -0.5)[0] - onPicture(0, 0.5)[0], ...TUFTS.flatMap(([x, z]) => onPicture(x, z))], 1);
  return out.slice(0, stageRigLength);
}
