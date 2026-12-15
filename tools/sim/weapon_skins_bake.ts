/**
 * Every gun, plain and in each of its skins (weaponSkins.ts weaponSkinModel) and every look a match draws (matchLooks.ts: loot, bullets,
 * guns without their magazine), built by the live code and exported ahead of time.
 * A phone took 130-280 ms of JS for a gun the first time it was shown (shop cards, Inventory, the lobby hero), 25-230 ms
 * for a match's loot or bullet (1.5 s of them as a match began, then a stop at each new one).
 * game/scripts/render/baked_looks.gd reads them; the JS is asked only for one not here (a skin added by a live
 * update).
 *
 *   <dir>/looks.pack    every distinct piece (geometry attribute, index, texture) once, zlib-compressed
 *   <dir>/index.json    {blobs: {md5: [offset, compressed, raw]}, models: {<weapon>~<skin>~<outline 0|1>:
 *                        {size, parts: [[offset in the model's bytes, md5]...]}}}
 *                       (matches' looks: matchLooks.ts lookFile(key), its JSON {scene, extras, named})
 *   <dir>/models/<name>.json  its threeExport JSON (read when it is first wanted)
 *   <dir>/measures.json  what live measures on a character's mesh when it is first built (characterMeasures.ts)
 * Skins of one gun share most pieces: 108 MB of exports are 34 MB of distinct pieces, 3 MB compressed.
 *   node tools/sim/build.mjs tools/sim/weapon_skins_bake.ts build/weapon_skins_bake.js && node build/weapon_skins_bake.js DIR
 */
import { weaponSkinModel } from "./weaponSkins";
import { charRegister } from "./actors";
import { type Measures, takeMeasures } from "./characterMeasures";
import { CHARACTER_DESIGNS, getCharacterDesignIndex } from "../../upstream/src/data/characters";
import type { CharacterAsset } from "../../upstream/src/rendering/characters/characterAssets";
import { buildCharacter } from "../../upstream/src/rendering/characters/characterRig";
import { resultsBox, resultsHero } from "./resultsHero";
import { allMatchLooks, exportLook, lookFile } from "./matchLooks";
import { WEAPON_SKINS } from "../../upstream/src/data/weaponSkins";
import { WEAPON_IDS } from "../../upstream/src/data/weapons";

interface Geometry {
  vertexCount: number;
  indexCount: number;
  attributes: Record<string, { offset: number; size: number }>;
  index: number | null;
}
interface Info {
  geometries: Geometry[];
  textures: { offset?: number; width: number; height: number }[];
}

// (The bundle is an IIFE: Node's modules are taken at run time.)
const node = process as unknown as { getBuiltinModule: (id: string) => unknown };
const fs = node.getBuiltinModule("node:fs") as typeof import("node:fs");
const zlib = node.getBuiltinModule("node:zlib") as typeof import("node:zlib");
const crypto = node.getBuiltinModule("node:crypto") as typeof import("node:crypto");

const dir = process.argv[2];
fs.mkdirSync(dir, { recursive: true });
const blobs: Record<string, [number, number, number]> = {};
const packed: Uint8Array[] = [];
let packSize = 0;
const models: Record<string, { size: number; parts: [number, string][] }> = {};
fs.mkdirSync(`${dir}/models`, { recursive: true });

function piece(bytes: Uint8Array, offset: number, length: number, parts: [number, string][]): void {
  const blob = bytes.subarray(offset, offset + length);
  const md5 = crypto.createHash("md5").update(blob).digest("hex");
  if (!blobs[md5]) {
    const z = zlib.deflateSync(blob, { level: 9 });
    blobs[md5] = [packSize, z.length, blob.length];
    packed.push(z);
    packSize += z.length;
  }
  parts.push([offset, md5]);
}

/** One export (its JSON; its bytes in threeExportBytes) into the pack. */
function bake(name: string, info: Info, json: unknown): void {
  const bytes = (globalThis as unknown as { threeExportBytes: Uint8Array }).threeExportBytes;
  const parts: [number, string][] = [];
  for (const g of info.geometries) {
    for (const a of Object.values(g.attributes)) piece(bytes, a.offset, g.vertexCount * a.size * 4, parts);
    if (g.index !== null && g.index !== undefined) piece(bytes, g.index, g.indexCount * 4, parts);
  }
  for (const t of info.textures) if (t.offset !== undefined) piece(bytes, t.offset, t.width * t.height * 4, parts);
  // Every byte must come back from the pieces (padding is zeros), or the export holds something unlisted.
  const back = new Uint8Array(bytes.length);
  for (const [offset, md5] of parts) back.set(bytes.subarray(offset, offset + blobs[md5][2]), offset);
  if (Buffer.compare(Buffer.from(back), Buffer.from(bytes)) !== 0) throw new Error(`${name}: the export holds bytes outside its pieces`);
  models[name] = { size: bytes.length, parts };
  fs.writeFileSync(`${dir}/models/${name}.json`, JSON.stringify(json));
}

// Every gun plain (skin "": the Inventory's stage and cards) and in each of its skins.
const dressed: [weapon: string, skin: string][] = [...WEAPON_IDS.map((id): [string, string] => [id, ""]), ...Object.entries(WEAPON_SKINS).map(([skin, def]): [string, string] => [def.weapon, skin])];
for (const [weapon, skin] of dressed) {
  for (const outline of [false, true]) {
    const info = JSON.parse(weaponSkinModel(JSON.stringify({ weapon, skin, outline }))) as Info;
    bake(`${weapon}~${skin}~${outline ? 1 : 0}`, info, info);
  }
}
const guns = Object.keys(models).length;
for (const [key, build] of allMatchLooks()) {
  const look = JSON.parse(exportLook(build())) as { scene: Info };
  bake(lookFile(key), look.scene, look);
}
// What live measures on each character the first time it is built (characterMeasures.ts).
const characters = "game/baked/characters";
const measures: Record<string, Measures> = {};
for (const id of JSON.parse(fs.readFileSync(`${characters}/index.json`, "utf8")) as string[]) {
  const bin = fs.readFileSync(`${characters}/${id}.bin`);
  charRegister(fs.readFileSync(`${characters}/${id}.json`, "utf8"), Uint8Array.from(bin).buffer);
  const asset = (globalThis as unknown as { __characterAsset: (id: string) => CharacterAsset }).__characterAsset(id);
  buildCharacter(CHARACTER_DESIGNS[getCharacterDesignIndex(id)], { asset, detail: "low" });
  measures[id] = takeMeasures(asset, bin.length);
  // How big they are on the results' stand, with the rifle in each of its skins (resultsHero.ts).
  const results: Record<string, number[]> = {};
  for (const skin of ["", ...Object.keys(WEAPON_SKINS).filter((s) => WEAPON_SKINS[s as keyof typeof WEAPON_SKINS].weapon === "ranger")]) {
    resultsHero(JSON.stringify({ id, skin, mood: "out", aspect: 1.16 }));
    results[skin] = resultsBox();
  }
  measures[id].results = results;
}
fs.writeFileSync(`${dir}/measures.json`, JSON.stringify(measures));
fs.writeFileSync(`${dir}/looks.pack`, Buffer.concat(packed));
fs.writeFileSync(`${dir}/index.json`, JSON.stringify({ blobs, models }));
console.log(`looks baked: ${guns} guns, ${Object.keys(models).length - guns} match looks, ${Object.keys(blobs).length} pieces, pack ${(packSize / 1e6).toFixed(1)} MB, ${Object.keys(measures).length} characters measured`);
