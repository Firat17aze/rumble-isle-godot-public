// Writes each character model's texture atlas to game/baked/characters. glTF and Godot share the UV convention (v = 0
// at the image top).
//   <id>.etc2   what the game draws: the model's 1024x1024 full-colour KTX2 atlas, the one live draws, as blocks every
//               phone's GPU reads as they are (ETC1S holds ETC1 blocks: nothing is lost) with its 11 sizes. 0.7 MB in
//               memory, nothing to decode. (width, height: 2 x uint32, then the sizes, largest first)
//   <id>.atlas  the PNG live keeps for phones without KTX2: 512x512 in 256 colours, shades merged into blotches. Kept
//               for what reads the picture itself; the game drew this one until 12-15.
import { NodeIO } from "@gltf-transform/core";
import { ALL_EXTENSIONS } from "@gltf-transform/extensions";
import { MeshoptDecoder } from "meshoptimizer";
import fs from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";

await MeshoptDecoder.ready;
const three = "node_modules/three/examples/jsm/libs/basis/basis_transcoder";
const BASIS = new Function("require", "__dirname", "__filename", `${fs.readFileSync(`${three}.js`, "utf8")}; return BASIS;`)(
  createRequire(import.meta.url),
  path.dirname(three),
  `${three}.js`
);
const basis = await BASIS({ wasmBinary: fs.readFileSync(`${three}.wasm`) });
basis.initializeBasis();
const ETC1_RGB = 0;
function blocks(ktx2) {
  const file = new basis.KTX2File(new Uint8Array(ktx2));
  if (!file.isValid() || !file.startTranscoding()) throw new Error("not a KTX2 picture");
  const head = Buffer.alloc(8);
  head.writeUInt32LE(file.getWidth(), 0);
  head.writeUInt32LE(file.getHeight(), 4);
  const out = [head];
  for (let level = 0; level < file.getLevels(); level += 1) {
    const one = new Uint8Array(file.getImageTranscodedSizeInBytes(level, 0, 0, ETC1_RGB));
    if (!file.transcodeImage(one, level, 0, 0, ETC1_RGB, 0, -1, -1)) throw new Error(`level ${level}`);
    out.push(Buffer.from(one));
  }
  file.close();
  file.delete();
  return Buffer.concat(out);
}
const io = new NodeIO().registerExtensions(ALL_EXTENSIONS).registerDependencies({ "meshopt.decoder": MeshoptDecoder });
const src = "upstream/public/assets/characters";
const out = "game/baked/characters";
fs.mkdirSync(out, { recursive: true });
for (const file of fs.readdirSync(src).filter((f) => f.endsWith(".glb"))) {
  const doc = await io.read(path.join(src, file));
  const textures = doc.getRoot().listTextures();
  const png = textures.find((t) => t.getMimeType() === "image/png") ?? textures.find((t) => t.getMimeType() === "image/jpeg");
  const id = file.replace(/\.glb$/, "");
  const ktx2 = textures.find((t) => t.getMimeType() === "image/ktx2");
  if (!ktx2) throw new Error(`${id}: no KTX2 atlas`);
  const etc2 = blocks(ktx2.getImage());
  fs.writeFileSync(path.join(out, `${id}.etc2`), etc2);
  if (!png) {
    console.log(`${id}: no PNG/JPEG texture (${textures.map((t) => t.getMimeType()).join(",")})`);
    continue;
  }
  const ext = png.getMimeType() === "image/png" ? "png" : "jpg";
  // ".atlas": raw image bytes Godot reads itself (a .png would be imported and left out of exports).
  fs.writeFileSync(path.join(out, `${id}.atlas`), png.getImage());
  const size = png.getSize();
  console.log(`${id}: ${ext} ${size?.join("x")} ${(png.getImage().length / 1024).toFixed(0)} KB (of ${textures.length} textures)`);
}
