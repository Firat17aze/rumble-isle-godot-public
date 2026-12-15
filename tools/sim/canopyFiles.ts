/**
 * The painted canopies' textures (parachuteLook.ts canopyTexture / canopyEmissiveTexture: canvas
 * paintings) as files: live-shots CANOPIES captured each as the live page paints it, into
 * game/ui/canopies/<id>.png (and <id>-glow.png). tools/sim/build.mjs makes the live code ask here
 * (stored upside down: live's CanvasTexture has flipY, which Godot has not) when there is no canvas; the texture names its file (userData.godotPath) and threeExport passes
 * the name on, for Godot to load. One texture per design and kind, as the live cache keeps.
 */
import * as THREE from "three";
import type { ParachuteDesign } from "../../upstream/src/data/parachutes";

/** Designs captured with artwork, and those with a glow map (live-shots CANOPIES, 2026-12-11). */
const PAINTED = new Set(["chute-arctic", "chute-daybreak", "chute-dragon", "chute-galaxy", "chute-inferno", "chute-jelly", "chute-jolly", "chute-koi", "chute-kraken", "chute-lifeguard", "chute-melon", "chute-parrot", "chute-phoenix", "chute-pow", "chute-rainbow", "chute-royal", "chute-shark", "chute-storm", "chute-sunburst", "chute-tidebreak", "chute-tiki", "chute-treasure"]);
const GLOWING = new Set(["chute-dragon", "chute-jelly", "chute-phoenix"]);

const made = new Map<string, THREE.Texture>();

function canopyFile(design: ParachuteDesign, kind: "map" | "glow"): THREE.Texture | null {
  if (!design.art || !(kind === "map" ? PAINTED : GLOWING).has(design.id)) return null;
  const key = `${design.id}:${kind}`;
  let texture = made.get(key);
  if (!texture) {
    texture = new THREE.Texture();
    texture.colorSpace = THREE.SRGBColorSpace;
    texture.userData.godotPath = `res://ui/canopies/${design.id}${kind === "glow" ? "-glow" : ""}.png`;
    made.set(key, texture);
  }
  return texture;
}

(globalThis as Record<string, unknown>).__canopyFile = canopyFile;
