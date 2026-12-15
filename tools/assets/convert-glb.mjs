// Converts the live game's compressed GLBs (meshopt + quantized + KTX2 copies) into plain GLBs
// Godot imports: meshopt decoded, positions/normals/UVs back to floats, the PNG texture kept and the
// KTX2 (basisu) duplicate dropped. Usage: node convert-glb.mjs <in.glb> <out.glb> [...pairs]
import { NodeIO } from "@gltf-transform/core";
import { ALL_EXTENSIONS } from "@gltf-transform/extensions";
import { dequantize, prune } from "@gltf-transform/functions";
import { MeshoptDecoder } from "meshoptimizer";

await MeshoptDecoder.ready;
const io = new NodeIO().registerExtensions(ALL_EXTENSIONS).registerDependencies({ "meshopt.decoder": MeshoptDecoder });
const args = process.argv.slice(2);
for (let i = 0; i < args.length; i += 2) {
  const [input, output] = [args[i], args[i + 1]];
  const doc = await io.read(input);
  for (const ext of doc.getRoot().listExtensionsUsed()) {
    const name = ext.extensionName;
    if (name === "EXT_meshopt_compression" || name === "KHR_mesh_quantization" || name === "KHR_texture_basisu") ext.dispose();
  }
  for (const texture of doc.getRoot().listTextures()) {
    if (texture.getMimeType() === "image/ktx2") texture.dispose();
  }
  await doc.transform(dequantize(), prune());
  await io.write(output, doc);
}
