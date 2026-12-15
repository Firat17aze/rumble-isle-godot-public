/**
 * What live measures on a character's mesh the first time one is built: the bound of its rest pose and how far its torso
 * reaches (characterRig.ts), its hands (handAnatomy.ts). Every vertex is read in JS: 0.4 s for the ten characters of a
 * match's first frame on a phone, each time a screen registers them again. weapon_skins_bake.ts measures them once
 * (game/baked/looks/measures.json); charRegister (actors.ts) fills live's caches with them.
 */
import * as THREE from "three";
import { restBounds, torsoReaches } from "../../upstream/src/rendering/characters/characterRig";
import { anatomyCache, type FingerHinge, type HandAnatomy } from "../../upstream/src/rendering/characters/handAnatomy";
import type { CharacterAsset } from "../../upstream/src/rendering/characters/characterAssets";

interface Hinge {
  rest: number[];
  axis: number[];
}
interface Hand {
  finger1: Hinge;
  finger2: Hinge;
  thumb: Hinge;
  palmNormal: number[];
  fingerPad: number[];
  thumbPad: number[];
}
export interface Measures {
  /** The size of the character's baked file: another model than the one measured is measured anew. */
  bytes: number;
  bound: number[];
  torso: number;
  hands: Record<string, Hand>;
  /** For resultsBoxes. */
  results?: Record<string, number[]>;
}

const hinge = (h: FingerHinge): Hinge => ({ rest: h.rest.toArray() as number[], axis: h.axis.toArray() });
const hingeFrom = (h: Hinge): FingerHinge => ({ rest: new THREE.Quaternion().fromArray(h.rest), axis: new THREE.Vector3().fromArray(h.axis) });
const v3 = (a: number[]): THREE.Vector3 => new THREE.Vector3().fromArray(a);

/** After a rig was built from `asset`: what live measured for it. */
export function takeMeasures(asset: CharacterAsset, bytes: number): Measures {
  const geometry = asset.lods.low.geometry;
  const sphere = restBounds.get(geometry)!.get(asset.joints)!;
  const hands: Record<string, Hand> = {};
  for (const [side, h] of anatomyCache.get(geometry) ?? [])
    hands[side] = {
      finger1: hinge(h.finger1),
      finger2: hinge(h.finger2),
      thumb: hinge(h.thumb),
      palmNormal: h.palmNormal.toArray(),
      fingerPad: h.fingerPad.toArray(),
      thumbPad: h.thumbPad.toArray()
    };
  return { bytes, bound: [...sphere.center.toArray(), sphere.radius], torso: torsoReaches.get(geometry)!, hands };
}

/** character -> rifle skin ("" plain) -> the box (min, max) of them as the results' picture has them (resultsHero.ts). */
export const resultsBoxes = new Map<string, Record<string, number[]>>();

export function giveMeasures(id: string, asset: CharacterAsset, m: Measures): void {
  if (m.results) resultsBoxes.set(id, m.results);
  const geometry = asset.lods.low.geometry;
  restBounds.set(geometry, new WeakMap([[asset.joints, new THREE.Sphere(v3(m.bound), m.bound[3])]]));
  torsoReaches.set(geometry, m.torso);
  const hands = new Map<number, HandAnatomy>();
  for (const [side, h] of Object.entries(m.hands))
    hands.set(Number(side), {
      finger1: hingeFrom(h.finger1),
      finger2: hingeFrom(h.finger2),
      thumb: hingeFrom(h.thumb),
      palmNormal: v3(h.palmNormal),
      fingerPad: v3(h.fingerPad),
      thumbPad: v3(h.thumbPad)
    });
  if (hands.size > 0) anatomyCache.set(geometry, hands);
}
