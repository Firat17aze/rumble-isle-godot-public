/**
 * Elimination effects bake (node tools/bake/run.mjs fx.html): what live's effect code loads or
 * paints in a browser and JavaScriptCore can't.
 *   - game/baked/fx/<id>.{json,bin}: the creature and prop models (fxCreatures.ts) as live keeps them
 *     after loading: meshopt decoded, in the effect's own space, the fliers already skinned. Entries
 *     "body" (and the lantern's "glass"). Read by tools/sim/elimFx.ts elimModel.
 *   - game/baked/fx/<name>.rgba: the premium effects' painted textures (fxPremiumEffects.ts): width,
 *     height (uint32), then RGBA8 pixels, rows from the bottom (three's flipY).
 *   - game/ui/effects/wanted-<lang>.png: the Wanted Poster's heading in each language.
 *   - game/ui/faces/<character>-<expression>.png: the fallen's painted faces (characterExpressions.ts).
 */
import * as THREE from "three";
import { loadFxCreatureModels } from "../../upstream/src/rendering/systems/fxCreatures";
import "../../upstream/src/rendering/systems/fxPremiumEffects";
import { paintExpression } from "../../upstream/src/rendering/characters/characterExpressions";
import { CHARACTER_IDS } from "../../upstream/src/data/characters";
import { LANGUAGES, setLanguage } from "../../upstream/src/i18n/index";
import { MeshPack, save } from "./meshPack";

/** The faces reactions.ts and the premium effects put on a fallen body. */
const FALLEN_FACES = ["shocked", "knocked-out", "coin-eyes", "frazzled", "flustered", "shivering", "squint"] as const;
const tables = import.meta.glob("../../upstream/src/i18n/locales/*.json", { eager: true, import: "default" }) as Record<string, Record<string, string>>;

async function picture(canvas: HTMLCanvasElement, type: string): Promise<Blob> {
  return new Promise((done) => canvas.toBlob((blob) => done(blob!), type, 1));
}

type Exposed = {
  __fxModels: Map<string, { geometry: THREE.BufferGeometry; glass?: THREE.BufferGeometry }>;
  __fxPaint: Record<string, (arg?: unknown) => THREE.CanvasTexture>;
};

async function main(): Promise<void> {
  const exposed = globalThis as unknown as Exposed;
  await loadFxCreatureModels();
  for (const [id, model] of exposed.__fxModels) {
    const pack = new MeshPack();
    pack.addGeometry("body", model.geometry, null);
    if (model.glass) pack.addGeometry("glass", model.glass, null);
    await save(`fx/${id}.bin`, pack.blob());
    await save(`fx/${id}.json`, JSON.stringify({ id, entries: pack.entries }));
    console.log(`[bake] ${id}: ${pack.entries.map((e) => `${e.name} ${e.vertexCount} verts ${Object.keys(e.attributes).join(",")}`).join("; ")}`);
  }
  const paint = exposed.__fxPaint;
  const textures: Record<string, THREE.CanvasTexture> = {
    paper: paint.paperTexture(false),
    glow: paint.radialGlowTexture(),
    smokeA: paint.artillerySmokeTexture(0),
    smokeB: paint.artillerySmokeTexture(1),
    flash: paint.artilleryFlashTexture(),
    scorch: paint.artilleryScorchTexture()
  };
  for (const [name, texture] of Object.entries(textures)) {
    const canvas = texture.image as HTMLCanvasElement;
    const image = canvas.getContext("2d")!.getImageData(0, 0, canvas.width, canvas.height);
    const row = canvas.width * 4;
    const out = new Uint8Array(8 + image.data.length);
    new DataView(out.buffer).setUint32(0, canvas.width, true);
    new DataView(out.buffer).setUint32(4, canvas.height, true);
    for (let y = 0; y < canvas.height; y += 1) out.set(image.data.subarray(y * row, (y + 1) * row), 8 + (canvas.height - 1 - y) * row);
    await save(`fx/${name}.rgba`, new Blob([out]));
    console.log(`[bake] ${name}: ${canvas.width} x ${canvas.height}`);
  }
  for (const { code } of LANGUAGES) {
    const table = Object.entries(tables).find(([file]) => file.endsWith(`/${code}.json`))?.[1] ?? {};
    setLanguage(code, table);
    await save(`ui/effects/wanted-${code}.png`, await picture(paint.paperTexture(true).image as HTMLCanvasElement, "image/png"));
  }
  const face = document.createElement("canvas");
  face.width = face.height = 512;
  // (Half the size live paints at: the biggest body, in the shop's preview, shows it at about 150 px.)
  const small = document.createElement("canvas");
  small.width = small.height = 256;
  const pen = small.getContext("2d")!;
  pen.imageSmoothingQuality = "high";
  for (const id of CHARACTER_IDS)
    for (const expression of FALLEN_FACES) {
      paintExpression(face, id, expression);
      pen.clearRect(0, 0, 256, 256);
      pen.drawImage(face, 0, 0, 256, 256);
      await save(`ui/faces/${id}-${expression}.png`, await picture(small, "image/png"));
    }
  console.log(`[bake] ${LANGUAGES.length} headings, ${CHARACTER_IDS.length * FALLEN_FACES.length} faces`);
  console.log("[bake] done");
}

main().catch((error: unknown) => console.log(`[bake] failed ${error instanceof Error ? `${error.message}\n${error.stack}` : String(error)}`));
