# The held weapons (game/baked/weapons, from tools/bake/weapons.ts): per weapon id, its material
# batches as meshes in the weapon socket's space, built once and shared by every actor.
class_name WeaponLibrary
extends RefCounted

const DIR := "res://baked/weapons/"

class Part:
	var mesh: ArrayMesh
	var material: ShaderMaterial
	## Skinned parts: the node's place in the gun (plain parts are baked in place: identity).
	var xf := Transform3D.IDENTITY
	var order := 0

# Read once and kept for every library (each match, hero and stage read it all again until 12-15).
static var _info: Dictionary
static var _bytes: PackedByteArray
static var _entries := {}
static var _maps := {}
static var _meshes := {}
var _parts := {}       # weapon id -> Array[Part]

func _init() -> void:
	if not _info.is_empty():
		return
	var text := FileAccess.get_file_as_string(DIR + "weapons.json")
	_info = JSON.parse_string(text) if text != "" else {"weapons": {}, "entries": []}
	_bytes = FileAccess.get_file_as_bytes(DIR + "weapons.bin")
	for e in _info.entries:
		_entries[e.name] = e

## For the boot line: weapons in the bake, and whether the wood map file is readable.
func summary() -> String:
	var n: int = _info.get("weapons", {}).size() if _info else 0
	return "weapons %d (bin %d KB, map %s)" % [n, _bytes.size() / 1024, "ok" if FileAccess.file_exists(DIR + "map0.rgba") else "MISSING"]

func frames(id: String) -> Dictionary:
	return _info.weapons[id].frames if _info.weapons.has(id) else {}

func parts(id: String) -> Array:
	if _parts.has(id):
		return _parts[id]
	var out: Array = []
	if _info.weapons.has(id):
		for p in _info.weapons[id].parts:
			var part := Part.new()
			if not _meshes.has(p.entry):
				var made := ArrayMesh.new()
				var arrays := MeshPackLoader.arrays(_bytes, _entries[p.entry], 0)
				arrays[Mesh.ARRAY_CUSTOM0] = null   # world-only data
				arrays[Mesh.ARRAY_CUSTOM1] = null
				made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
				_meshes[p.entry] = made
			part.mesh = _meshes[p.entry]
			part.material = _material(p)
			out.append(part)
	_parts[id] = out
	return out

## A skinned gun (weapon_skins.ts weaponSkinModel: live buildWeaponModel with the skin): its
## batches, kit and outline as parts, built once per weapon:skin and shared like the plain ones.
## Each part keeps its node transform (Part.xf).
func skinned(sim: SimBridge, id: String, skin: String, outline := true) -> Array:
	var key := "%s:%s:%s" % [id, skin, outline]
	if _parts.has(key):
		return _parts[key]
	var model := sim.weapon_skin_model(id, skin, outline)
	if not (model.info is Dictionary):
		_parts[key] = parts(id)
		return _parts[key]
	return skinned_from(key, model.info, model.bytes)

## Lets go of every gun built so far, plain or skinned (the lobby's hero after a new skin or gun:
## one gun is held at a time, as characterStage.setHeldWeapon disposes the last; trying guns and
## skins in the Inventory kept each one built). Held parts stay alive through their MeshInstances
## until those are freed.
func forget() -> void:
	_parts.clear()

## The skinned gun already built (the match: by the worker, LookLibrary.get_raw), or null.
func skinned_cached(key: String) -> Variant:
	return _parts.get(key)

## Builds (once) the parts of a skinned gun from its export (threeExport).
func skinned_from(key: String, desc: Dictionary, bytes: PackedByteArray) -> Array:
	if _parts.has(key):
		return _parts[key]
	var out: Array = []
	var textures: Array = []
	for t in desc.textures:
		textures.append(ThreeImport._texture(t, bytes))
	var world: Array[Transform3D] = []
	for i in desc.nodes.size():
		var n: Dictionary = desc.nodes[i]
		var xf := ThreeImport._matrix(n.matrix)
		var parent := int(n.get("parent", -1))
		world.append(world[parent] * xf if parent >= 0 else xf)
		if not n.has("mesh") or n.mesh == null:
			continue
		var part := Part.new()
		part.mesh = ThreeImport._mesh(desc.geometries[int(n.mesh.geometry)], bytes)
		part.material = _skin_material(desc.materials[int(n.mesh.material)], textures, desc.textures)
		part.xf = world[i]
		part.order = int(n.get("renderOrder", 0))
		out.append(part)
	_parts[key] = out
	return out

func _skin_material(m: Dictionary, textures: Array, texture_info: Array) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	if m.get("outline") is Dictionary:
		mat.shader = preload("res://shaders/weapon_outline.gdshader")
		mat.set_shader_parameter("color", Vector3(m.color[0], m.color[1], m.color[2]))
		mat.set_shader_parameter("opacity", float(m.opacity))
		mat.set_shader_parameter("width", float(m.outline.width))
		return mat
	var shine: Variant = m.get("shine")
	if shine is Dictionary:
		mat.shader = preload("res://shaders/weapon_skin_double.gdshader") if int(m.side) == 2 else preload("res://shaders/weapon_skin.gdshader")
	else:
		mat.shader = preload("res://shaders/weapon_double.gdshader") if int(m.side) == 2 else preload("res://shaders/weapon.gdshader")
	mat.render_priority = 2
	mat.set_shader_parameter("base_color", Vector3(m.color[0], m.color[1], m.color[2]))
	mat.set_shader_parameter("roughness_value", float(m.roughness))
	mat.set_shader_parameter("metalness_value", float(m.metalness))
	mat.set_shader_parameter("emissive", Vector3(m.emissive[0], m.emissive[1], m.emissive[2]))
	mat.set_shader_parameter("hemi_sky", IslandView._linear3("e2edff"))
	mat.set_shader_parameter("hemi_ground", IslandView._linear3("6f7c58"))
	mat.set_shader_parameter("hemi_intensity", 1.75)
	mat.set_shader_parameter("use_vertex_color", bool(m.vertexColors))
	mat.set_shader_parameter("flat_shading", bool(m.flatShading))
	if m.map != null and textures[int(m.map)] != null:
		mat.set_shader_parameter("albedo_map", textures[int(m.map)])
		mat.set_shader_parameter("use_map", true)
		var t: Dictionary = texture_info[int(m.map)]
		if t.has("repeatUv"):
			mat.set_shader_parameter("uv_scale", Vector2(t.repeatUv[0], t.repeatUv[1]))
			mat.set_shader_parameter("uv_offset", Vector2(t.offsetUv[0], t.offsetUv[1]))
	if shine is Dictionary:
		shine_params(mat, shine, textures)
	return mat

## Live's shine settings (tools/sim/build.mjs weaponShine) on a SKIN_SHINE shader (the chest's too).
static func shine_params(mat: ShaderMaterial, shine: Dictionary, textures: Array) -> void:
	var sw: Dictionary = shine.sweep
	var cl: Dictionary = shine.chromaLook
	mat.set_shader_parameter("shine_strength", float(shine.strength))
	mat.set_shader_parameter("sweep_a", Vector4(sw.period, sw.sweep, sw.from, sw.to))
	mat.set_shader_parameter("sweep_b", Vector4(sw.width, sw.glow, sw.pulse, sw.flow))
	mat.set_shader_parameter("chroma_look", Vector4(cl.turns, cl.period, cl.saturation, cl.value))
	mat.set_shader_parameter("fade_from", float(cl.fadeFrom))
	mat.set_shader_parameter("tint_span", Vector2(shine.span[0], shine.span[1]))
	mat.set_shader_parameter("flow", bool(shine.flow))
	if shine.marks != null and textures[int(shine.marks)] != null:
		mat.set_shader_parameter("glow_map", textures[int(shine.marks)])
		mat.set_shader_parameter("use_marks", true)
		if shine.glow != null:
			mat.set_shader_parameter("use_glow", true)
			mat.set_shader_parameter("glow_color", Vector3(shine.glow[0], shine.glow[1], shine.glow[2]))
	if shine.fade != null:
		mat.set_shader_parameter("tint_mode", 1)
		mat.set_shader_parameter("fade_color", Vector3(shine.fade[0], shine.fade[1], shine.fade[2]))
	elif shine.chroma:
		mat.set_shader_parameter("tint_mode", 2)

func _material(p: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/weapon_double.gdshader") if p.doubleSided else preload("res://shaders/weapon.gdshader")
	m.render_priority = 2
	m.set_shader_parameter("base_color", Vector3(p.color[0], p.color[1], p.color[2]))
	m.set_shader_parameter("roughness_value", float(p.roughness))
	m.set_shader_parameter("metalness_value", float(p.metalness))
	m.set_shader_parameter("emissive", Vector3(p.emissive[0], p.emissive[1], p.emissive[2]))
	m.set_shader_parameter("hemi_sky", IslandView._linear3("e2edff"))
	m.set_shader_parameter("hemi_ground", IslandView._linear3("6f7c58"))
	m.set_shader_parameter("hemi_intensity", 1.75)
	m.set_shader_parameter("use_vertex_color", bool(p.vertexColors))
	if p.map:
		m.set_shader_parameter("albedo_map", _map(p.map))
		m.set_shader_parameter("use_map", true)
	return m

static func _map(name: String) -> Texture2D:
	if _maps.has(name):
		return _maps[name]
	var raw := FileAccess.get_file_as_bytes(DIR + name + ".rgba")
	var w := raw.decode_u32(0)
	var h := raw.decode_u32(4)
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, raw.slice(8))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_maps[name] = tex
	return tex
