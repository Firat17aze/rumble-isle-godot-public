// MeshPackLoader: turns one entry of a baked mesh pack (tools/bake/meshPack.ts) into Godot mesh
// arrays without per-vertex script work.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>

namespace godot {

class MeshPackLoader : public RefCounted {
	GDCLASS(MeshPackLoader, RefCounted)

protected:
	static void _bind_methods();

public:
	/**
	 * Mesh.ARRAY_MAX-sized arrays for ArrayMesh.add_surface_from_arrays. `base` is the byte offset of
	 * the entry's data in `buffer` (0 when the buffer holds the whole pack). CUSTOM0 = (surface id,
	 * wind weight, treeIndex or -1, alpha or 1) as RGBA float; CUSTOM1 = ground weights (RGBA float).
	 */
	static Array arrays(const PackedByteArray &buffer, const Dictionary &entry, int64_t base);
};

} // namespace godot
