/** three's own geometry sums, kept before fastGeometry.ts replaces them (fast_geometry_check.ts imports this first). */
import * as THREE from "three";

export const own = {
  clone: THREE.BufferGeometry.prototype.clone,
  box: THREE.Box3.prototype.setFromBufferAttribute,
  applyMatrix4: THREE.BufferAttribute.prototype.applyMatrix4,
  applyNormalMatrix: THREE.BufferAttribute.prototype.applyNormalMatrix,
  normalizeNormals: THREE.BufferGeometry.prototype.normalizeNormals,
  computeVertexNormals: THREE.BufferGeometry.prototype.computeVertexNormals,
  computeBoundingSphere: THREE.BufferGeometry.prototype.computeBoundingSphere
};
