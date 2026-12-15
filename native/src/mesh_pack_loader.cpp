#include "mesh_pack_loader.h"

#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

#include <cstring>

using namespace godot;

namespace {

const float *attribute(const PackedByteArray &buffer, const Dictionary &attrs, const char *name, int64_t base, int &size) {
	if (!attrs.has(name)) {
		size = 0;
		return nullptr;
	}
	Dictionary a = attrs[name];
	size = (int)(int64_t)a["size"];
	int64_t offset = (int64_t)a["offset"] - base;
	return reinterpret_cast<const float *>(buffer.ptr() + offset);
}

} // namespace

Array MeshPackLoader::arrays(const PackedByteArray &buffer, const Dictionary &entry, int64_t base) {
	Array out;
	out.resize(Mesh::ARRAY_MAX);
	int64_t count = (int64_t)entry["vertexCount"];
	Dictionary attrs = entry["attributes"];
	int size = 0;

	const float *pos = attribute(buffer, attrs, "position", base, size);
	PackedVector3Array vertices;
	vertices.resize(count);
	for (int64_t i = 0; i < count; i++) {
		vertices.set(i, Vector3(pos[i * size], pos[i * size + 1], pos[i * size + 2]));
	}
	out[Mesh::ARRAY_VERTEX] = vertices;

	const float *nrm = attribute(buffer, attrs, "normal", base, size);
	if (nrm) {
		PackedVector3Array normals;
		normals.resize(count);
		Vector3 *w = normals.ptrw();
		for (int64_t i = 0; i < count; i++) {
			Vector3 n(nrm[i * 3], nrm[i * 3 + 1], nrm[i * 3 + 2]);
			real_t len = n.length();
			w[i] = len > 0.000001 ? n / len : Vector3(0, 1, 0);
		}
		out[Mesh::ARRAY_NORMAL] = normals;
	}

	const float *col = attribute(buffer, attrs, "color", base, size);
	if (col) {
		PackedColorArray colors;
		colors.resize(count);
		Color *w = colors.ptrw();
		for (int64_t i = 0; i < count; i++) {
			w[i] = Color(col[i * size], col[i * size + 1], col[i * size + 2], size > 3 ? col[i * size + 3] : 1.0f);
		}
		out[Mesh::ARRAY_COLOR] = colors;
	}

	const float *uv = attribute(buffer, attrs, "uv", base, size);
	if (uv) {
		PackedVector2Array uvs;
		uvs.resize(count);
		Vector2 *w = uvs.ptrw();
		for (int64_t i = 0; i < count; i++) {
			w[i] = Vector2(uv[i * 2], uv[i * 2 + 1]);
		}
		out[Mesh::ARRAY_TEX_UV] = uvs;
	}

	int bone_size = 0, weight_size = 0;
	const float *bone_index = attribute(buffer, attrs, "skinIndex", base, bone_size);
	const float *bone_weight = attribute(buffer, attrs, "skinWeight", base, weight_size);
	if (bone_index && bone_weight && bone_size == 4 && weight_size == 4) {
		// Skinned (characters): four bones per vertex, weights normalized as Godot requires.
		PackedInt32Array bones;
		PackedFloat32Array weights_out;
		bones.resize(count * 4);
		weights_out.resize(count * 4);
		int32_t *b = bones.ptrw();
		float *wt = weights_out.ptrw();
		for (int64_t i = 0; i < count; i++) {
			float sum = 0.0f;
			for (int k = 0; k < 4; k++) {
				b[i * 4 + k] = (int32_t)bone_index[i * 4 + k];
				wt[i * 4 + k] = bone_weight[i * 4 + k];
				sum += bone_weight[i * 4 + k];
			}
			if (sum <= 0.0f) {
				wt[i * 4] = 1.0f;
			} else {
				for (int k = 0; k < 4; k++) {
					wt[i * 4 + k] /= sum;
				}
			}
		}
		out[Mesh::ARRAY_BONES] = bones;
		out[Mesh::ARRAY_WEIGHTS] = weights_out;
	}

	// World meshes: surface, tree and fade data (CUSTOM0) and wind weights (CUSTOM1).
	if (!bone_index) {
		int surface_size = 0, tree_size = 0, alpha_size = 0;
		const float *surface = attribute(buffer, attrs, "surface", base, surface_size);
		const float *tree = attribute(buffer, attrs, "treeIndex", base, tree_size);
		const float *alpha = attribute(buffer, attrs, "alpha", base, alpha_size);
		PackedFloat32Array custom0;
		custom0.resize(count * 4);
		float *c0 = custom0.ptrw();
		for (int64_t i = 0; i < count; i++) {
			c0[i * 4] = surface ? surface[i * surface_size] : 0.0f;
			c0[i * 4 + 1] = surface && surface_size > 1 ? surface[i * surface_size + 1] : 0.0f;
			c0[i * 4 + 2] = tree ? tree[i] : -1.0f;
			c0[i * 4 + 3] = alpha ? alpha[i] : 1.0f;
		}
		out[Mesh::ARRAY_CUSTOM0] = custom0;

		const float *weights = attribute(buffer, attrs, "weights", base, size);
		if (weights) {
			PackedFloat32Array custom1;
			custom1.resize(count * 4);
			std::memcpy(custom1.ptrw(), weights, sizeof(float) * count * 4);
			out[Mesh::ARRAY_CUSTOM1] = custom1;
		}
	}

	if (entry["index"].get_type() == Variant::DICTIONARY) {
		Dictionary index = entry["index"];
		int64_t index_count = (int64_t)entry["indexCount"];
		const uint32_t *src = reinterpret_cast<const uint32_t *>(buffer.ptr() + (int64_t)index["offset"] - base);
		PackedInt32Array indices;
		indices.resize(index_count);
		int32_t *w = indices.ptrw();
		// three.js winds front faces counter-clockwise, Godot clockwise: swap two corners.
		for (int64_t i = 0; i + 2 < index_count; i += 3) {
			w[i] = (int32_t)src[i];
			w[i + 1] = (int32_t)src[i + 2];
			w[i + 2] = (int32_t)src[i + 1];
		}
		out[Mesh::ARRAY_INDEX] = indices;
	} else {
		// Non-indexed (triangle soup): an index list that flips the winding the same way.
		PackedInt32Array indices;
		indices.resize(count - count % 3);
		int32_t *w = indices.ptrw();
		for (int64_t i = 0; i + 2 < count; i += 3) {
			w[i] = (int32_t)i;
			w[i + 1] = (int32_t)(i + 2);
			w[i + 2] = (int32_t)(i + 1);
		}
		out[Mesh::ARRAY_INDEX] = indices;
	}
	return out;
}

void MeshPackLoader::_bind_methods() {
	ClassDB::bind_static_method("MeshPackLoader", D_METHOD("arrays", "buffer", "entry", "base"), &MeshPackLoader::arrays);
}
