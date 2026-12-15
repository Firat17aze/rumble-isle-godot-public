/**
 * "Mesh pack": the bake's output format, read by game/scripts/world/mesh_pack.gd.
 * One .bin of raw little-endian arrays plus a .json manifest. Each entry lists its attributes with
 * byte offsets, so Godot can load any one entry on its own (a felled tree, a broken crate) by seeking.
 * Positions and normals are in world space (each mesh's matrixWorld applied).
 */
import * as THREE from "three";

export interface PackEntry {
  name: string;
  meta: Record<string, unknown>;
  vertexCount: number;
  indexCount: number;
  attributes: Record<string, { offset: number; size: number }>;
  index: { offset: number } | null;
}

const KEEP = ["position", "normal", "color", "uv", "surface", "weights", "alpha", "treeIndex", "skinIndex", "skinWeight"];

export class MeshPack {
  private parts: ArrayBuffer[] = [];
  private bytes = 0;
  readonly entries: PackEntry[] = [];

  private push(array: Float32Array | Uint32Array): number {
    const offset = this.bytes;
    const copy = array.slice().buffer as ArrayBuffer;
    this.parts.push(copy);
    this.bytes += copy.byteLength;
    return offset;
  }

  addGeometry(name: string, source: THREE.BufferGeometry, matrix: THREE.Matrix4 | null, meta: Record<string, unknown> = {}): void {
    const geometry = matrix ? source.clone().applyMatrix4(matrix) : source;
    if (!geometry.getAttribute("normal")) geometry.computeVertexNormals();
    const attributes: PackEntry["attributes"] = {};
    let vertexCount = 0;
    for (const key of KEEP) {
      const attr = geometry.getAttribute(key) as THREE.BufferAttribute | undefined;
      if (!attr) continue;
      vertexCount = attr.count;
      const out = new Float32Array(attr.count * attr.itemSize);
      for (let i = 0; i < attr.count; i += 1)
        for (let c = 0; c < attr.itemSize; c += 1) out[i * attr.itemSize + c] = attr.getComponent(i, c);
      attributes[key] = { offset: this.push(out), size: attr.itemSize };
    }
    let index: PackEntry["index"] = null;
    let indexCount = 0;
    if (geometry.index) {
      const idx = new Uint32Array(geometry.index.count);
      for (let i = 0; i < idx.length; i += 1) idx[i] = geometry.index.getX(i);
      index = { offset: this.push(idx) };
      indexCount = idx.length;
    }
    this.entries.push({ name, meta, vertexCount, indexCount, attributes, index });
    if (matrix) geometry.dispose();
  }

  blob(): Blob {
    return new Blob(this.parts);
  }
}

export async function save(name: string, body: Blob | string): Promise<void> {
  const response = await fetch(`/__save?name=${encodeURIComponent(name)}`, { method: "POST", body });
  if (!response.ok) throw new Error(`save ${name}: ${response.status}`);
}
