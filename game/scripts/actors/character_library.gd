# The baked characters (game/baked/characters, from tools/bake/characters.ts): one skinned mesh
# (the low detail the match draws), its texture atlas and material per character, loaded on first
# use. Each is also registered with the JavaScript side (tools/sim/actors.ts), which rebuilds the
# same rig and poses it every frame with the live game's animation code.
# What a character is made of (meshes, picture, skeleton) is read once and kept as long as the game runs, for every
# library; a library of its own (a match, the lobby, a stage) only adds materials, for its own light. (Each one read
# and decoded everything again until 12-15: live has to give all of it back between matches, for Safari's memory.)
class_name CharacterLibrary
extends RefCounted

const DIR := "res://baked/characters/"

class Entry:
	var id: String
	var mesh: ArrayMesh
	var material: ShaderMaterial
	var bone_names: PackedStringArray
	## Top of the model (rig units): the health bar sits 0.55 above it.
	var height := 2.1
	var binds: Array[Transform3D] = []
	## In the manifest's worn-prop order: {mesh, blade, blade_material, extra: what live builds in code
	## (WornLibrary: {steps: [[ArrayMesh per piece] per step], materials: [per piece]})}.
	var worn: Array = []
	## The soldiers' shoulder boards: {face, edge: ArrayMesh}, or empty.
	var boards := {}

var _entries := {}
var _sim: SimBridge
## Which baked mesh: "low" (what matches draw) or "high" (CharacterStage's default: the lobby hero
## and the Inventory's close-up). Both share the bones, so the JS posing is the same.
var detail := "low"
var atlases_loaded := 0

func _init(sim: SimBridge) -> void:
	_sim = sim

static func ids() -> Array:
	return JSON.parse_string(FileAccess.get_file_as_string(DIR + "index.json"))

## One character's files, read once.
class Kept:
	var info: Dictionary
	var entries := {}
	var meshes := {}
	var bone_names: PackedStringArray
	var binds: Array[Transform3D] = []
	var picture: Texture2D

static var _kept := {}

static func _keep(id: String, sim: SimBridge) -> Kept:
	var k: Kept = _kept.get(id)
	if k != null and sim.knows_character(id):
		return k
	var text := FileAccess.get_file_as_string(DIR + id + ".json")
	var bytes := FileAccess.get_file_as_bytes(DIR + id + ".bin")
	if text == "" or bytes.is_empty():
		push_error("character %s not baked" % id)
		return null
	if k == null:
		k = Kept.new()
		k.info = JSON.parse_string(text)
		for item in k.info.entries:
			k.entries[item.name] = item
			k.meshes[item.name] = _mesh(bytes, item)
		k.bone_names = PackedStringArray(k.info.boneOrder.low)
		var joints: Dictionary = k.info.joints
		var digits: Dictionary = k.info.digitJoints if k.info.digitJoints is Dictionary else {}
		for name in k.bone_names:
			var j: Array = joints.get(name, digits.get(name, [0, 0, 0]))
			k.binds.append(Transform3D(Basis(), -Vector3(j[0], j[1], j[2])))
		k.picture = _texture(id)
		_kept[id] = k
	if not sim.knows_character(id) and sim.register_character(id, text, bytes) == "":
		push_error("charRegister %s: %s" % [id, sim.error])
	return k

func get_entry(id: String) -> Entry:
	if _entries.has(id):
		return _entries[id]
	var k := _keep(id, _sim)
	if k == null:
		return null
	var info := k.info
	var entries := k.meshes
	var e := Entry.new()
	e.id = id
	e.mesh = entries[detail if entries.has(detail) else "low"]
	e.height = float(info.height)
	e.bone_names = k.bone_names
	e.binds = k.binds
	e.material = ShaderMaterial.new()
	e.material.shader = preload("res://shaders/character.gdshader")
	# Bodies after their shapes through trees and walls (1), which come after the world (0).
	e.material.render_priority = 2
	var tex := k.picture
	if tex:
		atlases_loaded += 1
		e.material.set_shader_parameter("albedo_map", tex)
		e.material.set_shader_parameter("use_map", true)
	e.material.set_shader_parameter("use_vertex_color", bool(info.material.vertexColors))
	e.material.set_shader_parameter("roughness_value", float(info.material.roughness))
	_light(e.material)
	var face := _sim.character_face(id)
	for key in face:
		var v: Array = face[key]
		e.material.set_shader_parameter(key, Vector4(v[0], v[1], v[2], v[3]) if v.size() == 4 else Vector3(v[0], v[1], v[2]))
	for prop in info.wornProps:
		var w := {"mesh": entries[prop.geometry], "blade": null}
		if prop.blade:
			w.blade = entries[prop.blade]
			# (wornProps.ts: its own bright steel, no vertex colours.)
			var steel: ShaderMaterial = e.material.duplicate()
			steel.set_shader_parameter("base_color", IslandView._linear3("eaf1f8"))
			steel.set_shader_parameter("metalness_value", 0.32)
			steel.set_shader_parameter("roughness_value", 0.24)
			steel.set_shader_parameter("emissive", IslandView._linear3("28323e") * 0.35)
			steel.set_shader_parameter("use_vertex_color", false)
			_lights.append(steel)
			w.blade_material = steel
		var built: Variant = WornLibrary.info().props.get(prop.id)
		if built != null:
			var steps := []
			for step: Array in built.parts:
				steps.append(step.map(func(piece: Dictionary) -> ArrayMesh: return WornLibrary.mesh(piece.entry)))
			w.extra = {"steps": steps, "materials": built.parts[0].map(_worn_material)}
		e.worn.append(w)
	var plates: Variant = WornLibrary.info().boards.get(id)
	if plates != null:
		e.boards = {"face": WornLibrary.mesh(plates.face), "edge": WornLibrary.mesh(plates.edge)}
	_entries[id] = e
	return e

## The materials beside the characters' own (blades, what is built in code, rank boards), and the light on them
## all: the match's until a stage says otherwise (set_light).
var _lights: Array[ShaderMaterial] = []
var _hemi := [IslandView._linear3("e2edff"), IslandView._linear3("6f7c58"), 1.75]
var _rank_looks := {}

## The stage's hemisphere on every character here, now and later.
func set_light(sky: Vector3, ground: Vector3, strength: float) -> void:
	_hemi = [sky, ground, strength]
	for id in _entries:
		_light(_entries[id].material)
	for m in _lights:
		_light(m)

func _light(m: ShaderMaterial) -> void:
	m.set_shader_parameter("hemi_sky", _hemi[0])
	m.set_shader_parameter("hemi_ground", _hemi[1])
	m.set_shader_parameter("hemi_intensity", _hemi[2])

func _worn_material(piece: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/character.gdshader")
	m.render_priority = 2
	m.set_shader_parameter("base_color", Vector3(piece.color[0], piece.color[1], piece.color[2]))
	m.set_shader_parameter("roughness_value", float(piece.roughness))
	m.set_shader_parameter("metalness_value", float(piece.metalness))
	if piece.map != null:
		m.set_shader_parameter("albedo_map", WornLibrary.picture(piece.map))
		m.set_shader_parameter("use_map", true)
	_light(m)
	_lights.append(m)
	return m

## A rank's board (rankBoards.ts rankBoardMaterial, rankBoardEdgeMaterial): [its picture, its sides].
func rank_look(rank: String) -> Array:
	var ranks: Dictionary = WornLibrary.info().ranks
	if not ranks.has(rank):
		rank = "recruit"
	if not _rank_looks.has(rank):
		var r: Dictionary = ranks[rank]
		var face := ShaderMaterial.new()
		face.shader = preload("res://shaders/rank_board.gdshader")
		face.set_shader_parameter("surface_map", WornLibrary.picture(r.surface))
		var edge := ShaderMaterial.new()
		edge.shader = preload("res://shaders/character.gdshader")
		edge.set_shader_parameter("roughness_value", 0.8)
		edge.set_shader_parameter("metalness_value", 0.1)
		for pair in [[face, r.map, 0.16], [edge, r.edge, 0.08]]:
			var m: ShaderMaterial = pair[0]
			m.render_priority = 2
			m.set_shader_parameter("albedo_map", WornLibrary.picture(pair[1]))
			m.set_shader_parameter("use_map", true)
			m.set_shader_parameter("emissive_map", WornLibrary.picture(pair[1]))
			m.set_shader_parameter("use_emissive_map", true)
			m.set_shader_parameter("emissive", Vector3.ONE * float(pair[2]))
			_light(m)
			_lights.append(m)
		_rank_looks[rank] = [face, edge]
	return _rank_looks[rank]

func loaded_count() -> int:
	return _entries.size()

static func _mesh(bytes: PackedByteArray, entry: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var arrays := MeshPackLoader.arrays(bytes, entry, 0)
	# A worn prop has no skin, so the loader takes it for world geometry and adds the island's
	# CUSTOM0 / CUSTOM1 (floats, which need format flags): a character's shaders never read them, and
	# without the flags the surface was refused (Vex's goggles, the katanas, the lantern... went missing).
	arrays[Mesh.ARRAY_CUSTOM0] = null
	arrays[Mesh.ARRAY_CUSTOM1] = null
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

static func picture(id: String) -> Texture2D:
	var k: Kept = _kept.get(id)
	return k.picture if k != null else _texture(id)

## The picture live draws, 1024x1024 in full colour (tools/assets/character-textures.mjs), in blocks the phone's GPU reads
## as they are: 0.7 MB, nothing to decode.
static func _texture(id: String) -> Texture2D:
	var bytes := FileAccess.get_file_as_bytes(DIR + id + ".etc2")
	if bytes.size() > 8:
		var img := Image.create_from_data(bytes.decode_u32(0), bytes.decode_u32(4), true, Image.FORMAT_ETC2_RGB8, bytes.slice(8))
		if img != null and not img.is_empty():
			return ImageTexture.create_from_image(img)
	push_error("character %s: no atlas (node tools/assets/character-textures.mjs)" % id)
	return null
