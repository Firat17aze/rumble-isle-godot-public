/**
 * Lobby beach bake: builds the live lobby's painted beach (upstream/src/rendering/characters/
 * lobbyBackdrop.ts createPaintedLobbyBeach) and saves what Godot needs to draw it the same way
 * (game/baked/lobby/):
 *   static.json/.bin  the sky dome, the picture's plane, palms (wind), rocks, sea (water), the
 *                     shadow catcher: world-space meshes in the island bake's format (meshPack.ts)
 *   cloud-<n>.png     the three painted cloud cards (beachSky.ts cloudSprite, a canvas)
 *   scene.json        the clouds (place, size, card), lights, haze, the camera's view and lens
 * The beach's life (the swash and the gulls) moves every frame: it runs live in the game's
 * JavaScript (tools/sim/lobby.ts), mirrored.
 */
import * as THREE from "three";
import { createPaintedLobbyBeach } from "../../upstream/src/rendering/characters/lobbyBackdrop";
import { cloudSprite } from "../../upstream/src/rendering/characters/beachSky";
import {
  BEACH_FILL,
  BEACH_HAZE,
  BEACH_SUN,
  LOBBY_STAGE_VIEW,
  SCENERY_FOV,
  sceneryCamera
} from "../../upstream/src/rendering/characters/lobbyCamera";
import { MeshPack, save } from "./meshPack";

type Any = any; // eslint-disable-line @typescript-eslint/no-explicit-any

function materialKey(m: THREE.Material): string {
  const key = (m as Any).customProgramCacheKey?.() as string | undefined;
  return key && key.startsWith("world:") ? key : `other:${m.type}`;
}

async function main(): Promise<void> {
  const picture = new Image();
  picture.src = "/assets/ui/lobby-backdrop.webp";
  await picture.decode();
  const scenery = createPaintedLobbyBeach(picture);
  const root = scenery.root;
  root.updateMatrixWorld(true);
  const life = root.getObjectByName("beach-life");

  const pack = new MeshPack();
  let n = 0;
  root.traverse((object) => {
    const mesh = object as THREE.Mesh;
    if (!mesh.isMesh) return;
    // The beach's life moves (the gulls run live); its swash is still: only its shader's clock moves.
    if (mesh.name !== "beach-swash") for (let p: THREE.Object3D | null = mesh; p; p = p.parent) if (p === life) return;
    if (mesh.name === "beach-swash" && !mesh.geometry.getAttribute("uv")) {
      // The swash's (x along the shore, distance past the waterline) rides in the uv slot.
      mesh.geometry.setAttribute("uv", mesh.geometry.getAttribute("shore"));
    }
    const m = (Array.isArray(mesh.material) ? mesh.material[0] : mesh.material) as THREE.Material & Any;
    const [, variant, wind] = materialKey(m).split(":");
    pack.addGeometry(`lobby:${n++}`, mesh.geometry, mesh.matrixWorld, {
      name: mesh.name,
      variant: variant ?? "other",
      wind: wind === "1",
      type: m.type,
      side: m.side,
      depthWrite: m.depthWrite,
      transparent: m.transparent,
      opacity: m.opacity,
      color: m.color ? [m.color.r, m.color.g, m.color.b] : null,
      vertexColors: Boolean(m.vertexColors),
      fog: m.fog !== false,
      castShadow: mesh.castShadow,
      receiveShadow: mesh.receiveShadow,
      renderOrder: mesh.renderOrder
    });
  });
  await save("lobby/static.bin", pack.blob());
  await save("lobby/static.json", JSON.stringify({ entries: pack.entries }));
  console.log(`[bake] lobby: ${pack.entries.length} meshes`);

  for (let i = 0; i < 3; i += 1) {
    const canvas = cloudSprite(i).image as HTMLCanvasElement;
    const blob = await new Promise<Blob>((done) => canvas.toBlob((b) => done(b!), "image/png"));
    await save(`lobby/cloud-${i}.png`, blob);
  }
  const clouds: unknown[] = [];
  root.traverse((object) => {
    const sprite = object as THREE.Sprite;
    if (!sprite.isSprite) return;
    const map = (sprite.material as THREE.SpriteMaterial).map;
    const card = [0, 1, 2].findIndex((i) => cloudSprite(i) === map);
    clouds.push({ position: sprite.position.toArray(), scale: [sprite.scale.x, sprite.scale.y], card, renderOrder: sprite.renderOrder });
  });
  const view = sceneryCamera(LOBBY_STAGE_VIEW);
  await save(
    "lobby/scene.json",
    JSON.stringify({
      clouds,
      cloudDrift: 0.9,
      cloudWrap: 260,
      fog: { color: BEACH_HAZE, near: 24, far: 330 },
      sun: { ...BEACH_SUN, target: [0, 0, -0.6] },
      fill: BEACH_FILL,
      camera: { position: view.position, target: view.target, fov: SCENERY_FOV },
      view: LOBBY_STAGE_VIEW,
      spots: scenery.spots ?? null
    })
  );
  console.log(`[bake] lobby: ${clouds.length} clouds`);
  console.log("[bake] done");
}

main().catch((error: unknown) => console.log(`[bake] failed ${error instanceof Error ? `${error.message}\n${error.stack}` : String(error)}`));
