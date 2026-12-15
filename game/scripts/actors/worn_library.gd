# What characters wear that live builds in code and not in their models (tools/bake/worn.ts -> game/baked/worn):
# the staff's shaft, the lantern's bail, the sabre's hilt, Akane's fan (a mesh per step it opens), Oracle's
# printed cards, and the soldiers' shoulder boards with a picture per rank. Read once; one CharacterLibrary
# each has its own materials (they carry its stage's light).
class_name WornLibrary
extends RefCounted

const DIR := "res://baked/worn/"
static var _info := {}
static var _bytes: PackedByteArray
static var _entries := {}
static var _meshes := {}
static var _pictures := {}

static func info() -> Dictionary:
	if _info.is_empty():
		_info = JSON.parse_string(FileAccess.get_file_as_string(DIR + "worn.json"))
		_bytes = FileAccess.get_file_as_bytes(DIR + "worn.bin")
		for entry in _info.entries:
			_entries[entry.name] = entry
	return _info

static func mesh(name: String) -> ArrayMesh:
	if not _meshes.has(name):
		var arrays := MeshPackLoader.arrays(_bytes, _entries[name], 0)
		arrays[Mesh.ARRAY_CUSTOM0] = null
		arrays[Mesh.ARRAY_CUSTOM1] = null
		var made := ArrayMesh.new()
		made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_meshes[name] = made
	return _meshes[name]

static func picture(file: String) -> Texture2D:
	if not _pictures.has(file):
		_pictures[file] = load(DIR + file)
	return _pictures[file]
