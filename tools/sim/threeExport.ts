/**
 * Serializes a three.js object tree (built by the live game's own code, never drawn here) for Godot
 * (game/scripts/render/three_import.gd). One call returns a JSON description and fills the global
 * Uint8Array `threeExportBytes` with every geometry and texture it uses:
 *
 *   { nodes: [{ name, parent, matrix[16] (local, column-major), visible, renderOrder,
 *               mesh?: { geometry, material } }],
 *     geometries: [{ vertexCount, indexCount, attributes: { position|normal|uv|color: {offset,size} },
 *                    index: offset | null }],
 *     materials: [{ type, color[3] linear, opacity, transparent, additive, depthWrite, depthTest,
 *                   side 0 front 1 back 2 double, vertexColors, map | null, emissive[3] linear,
 *                   roughness, metalness, flatShading, toneMapped }],
 *     textures: [{ width, height, offset, filter: "linear" | "nearest", repeat }] }
 *
 * Offsets are bytes into threeExportBytes (floats little-endian, indices uint32, texels RGBA8).
 * Only DataTextures carry pixels (canvas textures need a browser: they export as null maps); a
 * texture naming a file Godot has (userData.godotPath) exports as {path}.
 */
import * as THREE from "three";

interface Out {
  parts: Uint8Array[];
  bytes: number;
}

function push(out: Out, data: ArrayBufferView): number {
  // 4-byte aligned, so Godot can read floats at any offset.
  const pad = (4 - (out.bytes % 4)) % 4;
  if (pad) {
    out.parts.push(new Uint8Array(pad));
    out.bytes += pad;
  }
  const offset = out.bytes;
  const view = new Uint8Array(data.buffer, data.byteOffset, data.byteLength);
  out.parts.push(view.slice());
  out.bytes += view.byteLength;
  return offset;
}

function lin(c: THREE.Color): number[] {
  return [c.r, c.g, c.b];
}

/** Exports `root` and everything under it (one node per object, three's traversal order). */
export function exportObject(root: THREE.Object3D): string {
  return exportNodes([root], true);
}

/**
 * Exports the given objects as top-level nodes (each placed by its matrixWorld), without their
 * children unless `deep`. Instanced meshes export as { instanced: { geometry, material, capacity,
 * look } } (look: the overlayLook opacity attribute of the live MarkBatch/overlay shader patch).
 */
export function exportNodes(roots: readonly THREE.Object3D[], deep = false): string {
  const out: Out = { parts: [], bytes: 0 };
  const geometries = new Map<THREE.BufferGeometry, number>();
  const materials = new Map<THREE.Material, number>();
  const textures = new Map<THREE.Texture, number>();
  const geometryList: unknown[] = [];
  const materialList: unknown[] = [];
  const textureList: unknown[] = [];
  const nodes: unknown[] = [];
  const nodeIndex = new Map<THREE.Object3D, number>();

  const texture = (map: THREE.Texture | null): number | null => {
    if (!map) return null;
    const known = textures.get(map);
    if (known !== undefined) return known;
    // A picture Godot has as a file (tools/sim/canopyFiles.ts: the painted canopies).
    const file = map.userData?.godotPath as string | undefined;
    if (file) {
      const id = textureList.length;
      textures.set(map, id);
      textureList.push({ path: file, srgb: map.colorSpace === THREE.SRGBColorSpace, offsetUv: [map.offset.x, map.offset.y], repeatUv: [map.repeat.x, map.repeat.y] });
      return id;
    }
    const image = map.image as { data?: ArrayBufferView; width?: number; height?: number } | undefined;
    if (!image?.data || !image.width || !image.height || !(image.data instanceof Uint8Array)) return null;
    const id = textureList.length;
    textures.set(map, id);
    textureList.push({
      width: image.width,
      height: image.height,
      offset: push(out, image.data),
      filter: map.magFilter === THREE.NearestFilter ? "nearest" : "linear",
      repeat: map.wrapS === THREE.RepeatWrapping,
      srgb: map.colorSpace === THREE.SRGBColorSpace,
      offsetUv: [map.offset.x, map.offset.y],
      repeatUv: [map.repeat.x, map.repeat.y]
    });
    return id;
  };

  const geometry = (g: THREE.BufferGeometry): number => {
    const known = geometries.get(g);
    if (known !== undefined) return known;
    const attributes: Record<string, { offset: number; size: number }> = {};
    let vertexCount = 0;
    for (const name of ["position", "normal", "uv", "color", "skinIndex", "skinWeight", "aPhase", "aCanopyLayer"]) {
      const attr = g.getAttribute(name) as THREE.BufferAttribute | THREE.InterleavedBufferAttribute | undefined;
      if (!attr) continue;
      vertexCount = attr.count;
      // (A plain float attribute goes as it is: reading it value by value is slow without a JIT.)
      const plain = (attr as THREE.BufferAttribute).array;
      if (!(attr as unknown as { isInterleavedBufferAttribute?: boolean }).isInterleavedBufferAttribute && plain instanceof Float32Array && !attr.normalized && plain.length === attr.count * attr.itemSize) {
        attributes[name] = { offset: push(out, plain), size: attr.itemSize };
        continue;
      }
      const data = new Float32Array(attr.count * attr.itemSize);
      for (let i = 0; i < attr.count; i += 1)
        for (let c = 0; c < attr.itemSize; c += 1) data[i * attr.itemSize + c] = attr.getComponent(i, c);
      attributes[name] = { offset: push(out, data), size: attr.itemSize };
    }
    let index: number | null = null;
    let indexCount = 0;
    if (g.index) {
      const idx = new Uint32Array(g.index.count);
      for (let i = 0; i < idx.length; i += 1) idx[i] = g.index.getX(i);
      index = push(out, idx);
      indexCount = idx.length;
    }
    // Optional GPU morph targets (rexPeekHands.ts: open / squeeze blend shapes).
    const morphPos = g.morphAttributes?.position;
    const morphNorm = g.morphAttributes?.normal;
    let morphs: Array<Record<string, { offset: number; size: number }>> | undefined;
    if (morphPos && morphPos.length > 0) {
      morphs = [];
      const packAttr = (attr: THREE.BufferAttribute | THREE.InterleavedBufferAttribute): { offset: number; size: number } => {
        const plain = (attr as THREE.BufferAttribute).array;
        if (!(attr as unknown as { isInterleavedBufferAttribute?: boolean }).isInterleavedBufferAttribute && plain instanceof Float32Array && !attr.normalized && plain.length === attr.count * attr.itemSize) {
          return { offset: push(out, plain), size: attr.itemSize };
        }
        const data = new Float32Array(attr.count * attr.itemSize);
        for (let i = 0; i < attr.count; i += 1)
          for (let c = 0; c < attr.itemSize; c += 1) data[i * attr.itemSize + c] = attr.getComponent(i, c);
        return { offset: push(out, data), size: attr.itemSize };
      };
      for (let k = 0; k < morphPos.length; k += 1) {
        const entry: Record<string, { offset: number; size: number }> = { position: packAttr(morphPos[k]) };
        if (morphNorm && morphNorm[k]) entry.normal = packAttr(morphNorm[k]);
        morphs.push(entry);
      }
    }
    const id = geometryList.length;
    geometries.set(g, id);
    geometryList.push(morphs ? { vertexCount, indexCount, attributes, index, morphs } : { vertexCount, indexCount, attributes, index });
    return id;
  };

  const material = (m: THREE.Material): number => {
    const known = materials.get(m);
    if (known !== undefined) return known;
    const any = m as THREE.Material & {
      color?: THREE.Color;
      map?: THREE.Texture | null;
      emissive?: THREE.Color;
      emissiveIntensity?: number;
      roughness?: number;
      metalness?: number;
      flatShading?: boolean;
    };
    const id = materialList.length;
    materials.set(m, id);
    materialList.push({
      type: m.type,
      color: any.color ? lin(any.color) : [1, 1, 1],
      opacity: m.opacity,
      transparent: m.transparent,
      additive: m.blending === THREE.AdditiveBlending,
      depthWrite: m.depthWrite,
      depthTest: m.depthTest,
      polygonOffset: m.polygonOffset,
      side: m.side,
      vertexColors: m.vertexColors,
      map: texture(any.map ?? null),
      alphaMap: texture((m as THREE.MeshBasicMaterial).alphaMap ?? null),
      emissive: any.emissive ? lin(any.emissive.clone().multiplyScalar(any.emissiveIntensity ?? 1)) : [0, 0, 0],
      emissiveMap: texture((m as THREE.MeshStandardMaterial).emissiveMap ?? null),
      roughness: any.roughness ?? 1,
      metalness: any.metalness ?? 0,
      flatShading: any.flatShading ?? false,
      toneMapped: m.toneMapped,
      fog: (m as THREE.MeshBasicMaterial).fog ?? true,
      // PointsMaterial: world size (attenuated with distance, as three draws it).
      size: (m as THREE.PointsMaterial).size ?? 1,
      sizeAttenuation: (m as THREE.PointsMaterial).sizeAttenuation ?? true,
      // Shader patches (onBeforeCompile) are not carried over: flag them so Godot can log the gap.
      patched: m.onBeforeCompile !== THREE.Material.prototype.onBeforeCompile,
      // Weapon skins' patches, as data (tools/sim/build.mjs weaponShine): colours linear.
      shine: shineOf(m),
      outline: (m.userData.godotOutline as unknown) ?? null
    });
    return id;
  };

  const shineOf = (m: THREE.Material): unknown => {
    const sh = m.userData.godotShine as
      | { strength: number; glow: number | null; marks: THREE.Texture | null; flow: boolean; fade: number | null; chroma: boolean; span: number[]; sweep: object; chromaLook: object }
      | undefined;
    if (!sh) return null;
    return {
      strength: sh.strength,
      glow: sh.glow !== null ? lin(new THREE.Color(sh.glow)) : null,
      marks: texture(sh.marks),
      flow: sh.flow,
      fade: sh.fade !== null ? lin(new THREE.Color(sh.fade)) : null,
      chroma: sh.chroma,
      span: sh.span,
      sweep: sh.sweep,
      chromaLook: sh.chromaLook
    };
  };

  const visit = (node: THREE.Object3D, top: boolean): void => {
    const id = nodes.length;
    nodeIndex.set(node, id);
    node.updateMatrix();
    const mesh = node as THREE.Mesh;
    const entry: Record<string, unknown> = {
      name: node.name,
      parent: top ? -1 : (nodeIndex.get(node.parent!) ?? -1),
      matrix: top ? (deep ? new THREE.Matrix4().toArray() : node.matrixWorld.toArray()) : node.matrix.toArray(),
      visible: node.visible,
      renderOrder: node.renderOrder
    };
    const line = node as THREE.LineSegments;
    const points = node as THREE.Points;
    const m = mesh.isMesh || line.isLine || points.isPoints ? (Array.isArray(mesh.material) ? mesh.material[0] : mesh.material) : null;
    const particles = node.userData.particles as "points" | "streaks" | "mist" | undefined;
    if (m && particles) {
      // A particle field (tools/sim/view.ts): drawn by Godot as one instance per particle
      // (SceneMirror sends them from the vertices), so only its material and capacity go here.
      const pos = mesh.geometry.getAttribute("position");
      let dot = [1, 0.7, 0.55];
      for (let n: THREE.Object3D | null = node; n; n = n.parent) {
        if (Array.isArray(n.userData.dot)) {
          dot = n.userData.dot as number[];
          break;
        }
      }
      entry.particles = {
        kind: particles,
        material: material(m),
        capacity: Math.floor(pos.count / (particles === "streaks" ? 2 : particles === "mist" ? 4 : 1)),
        dot,
        textured: Boolean((m as THREE.PointsMaterial).map)
      };
    } else if (m && (mesh as THREE.InstancedMesh).isInstancedMesh) {
      const inst = mesh as THREE.InstancedMesh;
      entry.instanced = {
        geometry: geometry(inst.geometry),
        material: material(m),
        capacity: inst.instanceMatrix.count,
        look: inst.geometry.getAttribute("overlayLook") !== undefined
      };
    } else if (m) {
      entry.mesh = {
        geometry: geometry(mesh.geometry),
        material: material(m),
        castShadow: mesh.castShadow,
        primitive: points.isPoints ? "points" : line.isLineSegments ? "lines" : line.isLine ? "strip" : "triangles",
        drawStart: mesh.geometry.drawRange.start,
        drawCount: Number.isFinite(mesh.geometry.drawRange.count) ? mesh.geometry.drawRange.count : -1
      };
    }
    nodes.push(entry);
  };
  for (const root of roots) {
    if (deep) root.traverse((node) => visit(node, node === root));
    else visit(root, true);
  }

  const bytes = new Uint8Array(out.bytes);
  let at = 0;
  for (const part of out.parts) {
    bytes.set(part, at);
    at += part.byteLength;
  }
  (globalThis as Record<string, unknown>).threeExportBytes = bytes;
  return JSON.stringify({ nodes, geometries: geometryList, materials: materialList, textures: textureList });
}
