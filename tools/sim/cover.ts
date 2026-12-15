/**
 * Breakable cover and trees as hits show on them (rendering/systems/breakables.ts and trees.ts
 * handleEvents, arena.ts handleEvents), on the live effects:
 *
 *   coverEvents(events, effects, climate)  wood, straw, sand and bark chips; a strike on a house: its patch of roof
 *   coverUpdate(elapsed)                   the roof patches' life (shown while that roof is see-through)
 *   coverFall(state, event)                a felled tree's extras for Godot: which way, and the log it leaves
 *
 * The pieces' own looks (cracked, battered, rubble) and the falling itself are drawn by Godot (island_view.gd).
 */
import * as THREE from "three";
import { BREAKABLE_PROPS, BREAKABLE_TUNING, type BreakableMaterial } from "../../upstream/src/data/breakables";
import type { ClimateKind } from "../../upstream/src/data/climate";
import { layoutOf, type MapLayout, type PropInstance } from "../../upstream/src/simulation/map";
import type { GameState, SimEvent } from "../../upstream/src/simulation/state";
import type { ImpactEffects } from "../../upstream/src/rendering/systems/impacts";
import { lightningSurface } from "../../upstream/src/rendering/systems/lightningSurface";
import { RoofStrikePool } from "../../upstream/src/rendering/systems/roofStrikePool";
import { TreesView } from "../../upstream/src/rendering/systems/trees";
import { houseRoofOpacity } from "./houses";

interface Piece {
  x: number;
  z: number;
  material: BreakableMaterial;
}
const pieces = new Map<string, Piece>();
const trees = new Map<string, PropInstance>();
let layout: MapLayout | null = null;
/** RoofStrikePool's next slot (it takes them in turn, from the first after a clear). */
let patch = 0;

/** The roof patches (scene_mirror.gd gives "roof-patch" the island's own see-through roof material). */
export const roofStrikes = new RoofStrikePool(new THREE.MeshLambertMaterial({ vertexColors: true }));
for (const node of roofStrikes.group.children) {
  node.name = "roof-patch";
  // (Under the strike's own flash and rings, which Godot would sort it over.)
  node.renderOrder = -1;
}
/** RoofStrikePool.update reads each roof's opacity by house. */
const roofs = { get: (id: string) => ({ material: { opacity: houseRoofOpacity(id) } }) } as unknown as Parameters<RoofStrikePool["update"]>[1];

export function coverReset(state: GameState): void {
  roofStrikes.clear();
  patch = 0;
  const next = layoutOf(state);
  if (next === layout) return;
  layout = next;
  pieces.clear();
  trees.clear();
  const colliders = new Map(layout.colliders.map((cover) => [cover.id, cover]));
  layout.props.forEach((prop, index) => {
    const id = `${prop.type}-${index}`;
    const collider = colliders.get(id);
    if (!collider) return;
    const def = BREAKABLE_PROPS[prop.type];
    if (def) pieces.set(id, { x: collider.position.x, z: collider.position.z, material: def.material });
    else if (TreesView.isTree(prop.type)) trees.set(id, prop);
  });
  layout.fences.forEach((fence, index) => {
    const collider = fence.style === "picket" ? colliders.get(`fence-${index}`) : undefined;
    if (collider) pieces.set(collider.id, { x: collider.position.x, z: collider.position.z, material: BREAKABLE_TUNING.picketFence.material });
  });
}

/** trees.ts handleEvents. */
function barkColors(prop: PropInstance): readonly number[] {
  if (prop.type === "birch") return [0xe8e4da, 0x3b3631, 0xb88d55];
  if (prop.type === "palm") return [0x9a7650, 0x8a6744, 0x5aa846];
  return BREAKABLE_TUNING.presentation.colors.wood;
}

export function coverEvents(events: readonly SimEvent[], effects: ImpactEffects, climate: ClimateKind | null): void {
  const fx = BREAKABLE_TUNING.presentation;
  for (const event of events) {
    if (event.type === "coverDamaged") {
      const piece = pieces.get(event.coverId);
      if (piece && event.hp > 0) effects.spawnDebris(piece.x, 0.9, piece.z, fx.colors[piece.material], fx.chipsPerHit, 2.2, 3, 0.2, 0.8);
      const tree = trees.get(event.coverId);
      if (tree) effects.spawnDebris(tree.x, 1.1, tree.z, barkColors(tree), event.hp > 0 ? 5 : 12, 2.8, 3.5, 0.13, 0.85);
    } else if (event.type === "coverBroken") {
      const piece = pieces.get(event.coverId);
      if (piece) effects.spawnDebris(piece.x, 0.7, piece.z, fx.colors[piece.material], fx.chipsOnBreak, 4.2, 5, 0.32, 1.6);
    } else if (event.type === "lightningStrike" && layout) {
      const surface = lightningSurface(event.position);
      const house = surface.houseId ? layout.houses.find((h) => h.def.id === surface.houseId) : undefined;
      if (!house) continue;
      const slot = roofStrikes.group.children[patch++ % roofStrikes.group.children.length] as THREE.Mesh<THREE.BufferGeometry, THREE.MeshLambertMaterial>;
      if (climate === "ashfall") roofStrikes.spawn(event.position, house, event.radius + 0.4, 1.1);
      else roofStrikes.spawn(event.position, house);
      // (The mirror sends positions and normals: the roof's colour goes as the material's.)
      slot.material.color.setHex(house.def.roofColor);
    }
  }
}

export function coverUpdate(elapsed: number): void {
  roofStrikes.update(elapsed, roofs);
}

const builder = new TreesView() as unknown as { fallenGeometry(prop: PropInstance, direction: { x: number; z: number }): THREE.BufferGeometry };
const values = (g: THREE.BufferGeometry, name: string): number[] =>
  Array.from((g.getAttribute(name) as THREE.BufferAttribute).array, (v) => Math.round(v * 1000) / 1000);

/** A tree shot down: the way it falls, and the stump and log it leaves (about its foot). */
export function coverFall(state: GameState, event: SimEvent): SimEvent {
  if (event.type !== "coverDamaged" || event.hp > 0) return event;
  const prop = trees.get(event.coverId);
  if (!prop) return event;
  const direction = state.cover.find((cover) => cover.id === event.coverId)?.fallDirection ?? { x: 1, z: 0 };
  const log = builder.fallenGeometry(prop, direction);
  const fall = {
    direction: [direction.x, direction.z],
    position: values(log, "position"),
    normal: values(log, "normal"),
    color: values(log, "color"),
    surface: values(log, "surface"),
    index: Array.from(log.index!.array)
  };
  log.dispose();
  return { ...event, fall } as SimEvent;
}
