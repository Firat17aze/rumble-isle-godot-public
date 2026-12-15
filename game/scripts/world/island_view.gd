# Draws a baked island (tools/bake/bake.ts output in res://baked/islands/<id>/) with the ported
# island shaders. Roofs and front walls can fade, interiors show, trees fall, breakables break.
class_name IslandView
extends Node3D

const WORLD_SHADER := preload("res://shaders/world.gdshader")
const WORLD_HIGH_SHADER := preload("res://shaders/world_high.gdshader")
const WORLD_FADE_SHADER := preload("res://shaders/world_fade.gdshader")
const WORLD_FADE_HIGH_SHADER := preload("res://shaders/world_fade_high.gdshader")
const GROUND_SHADER := preload("res://shaders/ground.gdshader")
const GROUND_HIGH_SHADER := preload("res://shaders/ground_high.gdshader")
const WATER_SHADER := preload("res://shaders/water.gdshader")
const WATER_HIGH_SHADER := preload("res://shaders/water_high.gdshader")
const CONTACT_SHADER := preload("res://shaders/contact_shadow.gdshader")

var island_id := ""
## arena.ts shading "standard" (high quality only, chosen once when the match's world is built).
var physical_shading := false
var world_material: ShaderMaterial
var tree_material: ShaderMaterial
var ground_material: ShaderMaterial
var water_material: ShaderMaterial
var contact_material: ShaderMaterial
var roofs := {}        # house id -> MeshInstance3D
var fronts := {}       # house id -> MeshInstance3D
var interiors := {}    # house id -> MeshInstance3D
var house_info: Array = []
var trees := {}        # cover id -> {index, entry, node}
var tree_hidden: Image
var tree_hidden_tex: ImageTexture
var breakables := {}   # cover id -> {node, looks: Array[Mesh], look}
var load_ms := 0

static var _detail_tex: Texture2DArray
static var _surfaces: Dictionary

func build(id: String, physical := false) -> void:
	var started := Time.get_ticks_msec()
	island_id = id
	physical_shading = physical
	_make_materials()
	var pack := ahead(id)
	pack.step(INF)
	_load_static(pack)
	_load_houses(pack)
	_load_trees(pack)
	_load_breakables(pack)
	load_ms = Time.get_ticks_msec() - started
	print("island %s built in %d ms" % [id, load_ms])

# --- materials ----------------------------------------------------------------------------------

static func _shared_detail() -> void:
	if _detail_tex != null:
		return
	_surfaces = JSON.parse_string(FileAccess.get_file_as_string("res://baked/world/surfaces.json"))
	var size := int(_surfaces.size)
	var layers := int(_surfaces.layers)
	var data := FileAccess.get_file_as_bytes("res://baked/world/detail.rgba")
	var images: Array[Image] = []
	for layer in layers:
		var img := Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, data.slice(layer * size * size * 4, (layer + 1) * size * size * 4))
		img.generate_mipmaps()
		images.append(img)
	_detail_tex = Texture2DArray.new()
	_detail_tex.create_from_images(images)

func _material(shader: Shader) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("detail_tex", _detail_tex)
	var surf: Array = []
	for s in _surfaces.surf:
		surf.append(Vector4(s[0], s[1], s[2], s[3]))
	m.set_shader_parameter("surf", surf)
	m.set_shader_parameter("smooth_surf", PackedFloat32Array(_surfaces.smooth))
	# three.js HemisphereLight(0xe2edff, 0x6f7c58, 1.75), colours in linear space.
	# Passed as Vector3: a Color given to a shader parameter is converted to linear again by Godot.
	m.set_shader_parameter("hemi_sky", _linear3("e2edff"))
	m.set_shader_parameter("hemi_ground", _linear3("6f7c58"))
	m.set_shader_parameter("hemi_intensity", 1.75)
	return m

static func _linear3(hex: String) -> Vector3:
	var c := Color(hex).srgb_to_linear()
	return Vector3(c.r, c.g, c.b)

func _make_materials() -> void:
	_shared_detail()
	var w_shader: Shader = WORLD_HIGH_SHADER if physical_shading else WORLD_SHADER
	world_material = _material(w_shader)
	tree_material = _material(w_shader)
	ground_material = _material(GROUND_HIGH_SHADER if physical_shading else GROUND_SHADER)
	water_material = _material(WATER_HIGH_SHADER if physical_shading else WATER_SHADER)
	contact_material = ShaderMaterial.new()
	contact_material.shader = CONTACT_SHADER

# --- loading ------------------------------------------------------------------------------------

## An island's files and meshes. The last island's stay for the next match (live gives them back after every one, for
## Safari's memory: about 110 ms of an iPhone 15 each time), and the lobby reads the first one ahead, a bit a frame.
class Pack:
	var id: String
	var manifests := {}
	var meshes := {}       # file -> [ArrayMesh or null per entry]
	var _file := 0
	var _buffer: PackedByteArray
	const FILES := ["static", "houses", "trees", "breakables"]

	func path(file: String) -> String:
		return "res://baked/islands/%s/%s" % [id, file]

	## Goes on for about `ms`; true when all is there.
	func step(ms: float) -> bool:
		var until := Time.get_ticks_usec() + ms * 1000.0
		while _file < FILES.size():
			var name: String = FILES[_file]
			if not manifests.has(name):
				manifests[name] = JSON.parse_string(FileAccess.get_file_as_string(path(name + ".json")))
				_buffer = FileAccess.get_file_as_bytes(path(name + ".bin"))
				meshes[name] = []
			else:
				var list: Array = meshes[name]
				var entries: Array = manifests[name].entries
				if list.size() == entries.size():
					_file += 1
					_buffer = PackedByteArray()
					continue
				var entry: Dictionary = entries[list.size()]
				# (A tree by itself is read when something hits it: _detach_tree.)
				list.append(null if name == "trees" and not entry.meta.batch else IslandView._mesh(_buffer, entry))
			if Time.get_ticks_usec() > until:
				return false
		return true

static var _pack: Pack

static func ahead(id: String) -> Pack:
	if _pack == null or _pack.id != id:
		_pack = Pack.new()
		_pack.id = id
	return _pack

static func _mesh(buffer: PackedByteArray, entry: Dictionary, base: int = 0) -> ArrayMesh:
	# (Coral Atoll has one group of swaying plants with nothing in it, as live.)
	if int(entry.vertexCount) == 0:
		return ArrayMesh.new()
	var arrays := MeshPackLoader.arrays(buffer, entry, base)
	var flags := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	if arrays[Mesh.ARRAY_CUSTOM1] != null:
		flags |= (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return mesh

func _instance(mesh: Mesh, material: Material, meta: Dictionary) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if meta.get("castShadow", false) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visible = meta.get("visible", true)
	add_child(node)
	return node

## arena.ts smallProps: meshes that throw a sun shadow at high quality only.
var _small_props: Array[MeshInstance3D] = []

func set_small_prop_shadows(on: bool) -> void:
	for node in _small_props:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _load_static(pack: Pack) -> void:
	var entries: Array = pack.manifests.static.entries
	for i in entries.size():
		var meta: Dictionary = entries[i].meta
		var material: Material = world_material
		match meta.variant:
			"ground": material = ground_material
			"water": material = water_material
			"world": material = world_material
			_: material = contact_material
		var node := _instance(pack.meshes.static[i], material, meta)
		if material == world_material and not meta.get("castShadow", false):
			_small_props.append(node)
		if material == contact_material:
			# groundDecor.ts renderOrder 1: over the rings, footprints and scorch marks, under the weather.
			node.sorting_offset = ThreeImport.ORDER
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _load_houses(pack: Pack) -> void:
	var entries: Array = pack.manifests.houses.entries
	house_info = pack.manifests.houses.houses
	for i in entries.size():
		var meta: Dictionary = entries[i].meta
		var node := _instance(pack.meshes.houses[i], world_material, meta)
		match meta.part:
			"roof": roofs[meta.house] = node
			"front": fronts[meta.house] = node
			"interior": interiors[meta.house] = node

func _load_trees(pack: Pack) -> void:
	var manifest: Dictionary = pack.manifests.trees
	var count: int = manifest.trees.size()
	tree_hidden = Image.create(maxi(count, 1), 1, false, Image.FORMAT_R8)
	tree_hidden_tex = ImageTexture.create_from_image(tree_hidden)
	tree_material.set_shader_parameter("hidden_tex", tree_hidden_tex)
	tree_material.set_shader_parameter("hidden_count", float(maxi(count, 1)))
	for i in count:
		var t: Dictionary = manifest.trees[i]
		trees[t.id] = {"index": i, "prop": t, "entry": null, "node": null}
	for i in manifest.entries.size():
		var entry: Dictionary = manifest.entries[i]
		if entry.meta.batch:
			_instance(pack.meshes.trees[i], tree_material, {"castShadow": true})
		else:
			trees[entry.meta.tree].entry = entry
	_tree_buffer_path = pack.path("trees.bin")

var _tree_buffer_path := ""

func _load_breakables(pack: Pack) -> void:
	var manifest: Dictionary = pack.manifests.breakables
	var looks := {}
	for i in manifest.entries.size():
		var entry: Dictionary = manifest.entries[i]
		var id: String = entry.meta.cover
		if not looks.has(id):
			looks[id] = [null, null, null, null]
		looks[id][int(entry.meta.look)] = pack.meshes.breakables[i]
	for piece in manifest.pieces:
		var list: Array = looks.get(piece.id, [])
		if list.is_empty() or list[0] == null:
			continue
		var node := _instance(list[0], world_material, {"castShadow": true})
		breakables[piece.id] = {"node": node, "looks": list, "look": 0}

# --- match events -------------------------------------------------------------------------------

## Breakable cover health changed: pick the look (intact, cracked, battered, rubble) like BreakablesView.
## `fall`: a felled tree's way down and the log it leaves (tools/sim/cover.ts coverFall).
func set_cover_health(cover_id: String, hp: float, max_hp: float, fall := {}) -> void:
	if breakables.has(cover_id):
		var b: Dictionary = breakables[cover_id]
		var share := hp / maxf(max_hp, 0.001)
		var look := 3 if hp <= 0.0 else (0 if share > 0.66 else (1 if share > 0.33 else 2))
		if look != b.look and b.looks[look] != null:
			b.look = look
			(b.node as MeshInstance3D).mesh = b.looks[look]
			# Rubble lies flat: no shadow worth drawing.
			(b.node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if look < 3 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif trees.has(cover_id) and hp < max_hp:
		_detach_tree(cover_id, hp <= 0.0, fall)

func _detach_tree(cover_id: String, felled: bool, fall: Dictionary) -> void:
	var t: Dictionary = trees[cover_id]
	if t.node == null and t.entry != null:
		tree_hidden.set_pixel(t.index, 0, Color(1, 0, 0))
		tree_hidden_tex.update(tree_hidden)
		var entry: Dictionary = t.entry
		var start: int = 1 << 62
		var finish := 0
		for a in entry.attributes.values():
			start = mini(start, int(a.offset))
			finish = maxi(finish, int(a.offset) + int(entry.vertexCount) * int(a.size) * 4)
		if entry.index != null:
			start = mini(start, int(entry.index.offset))
			finish = maxi(finish, int(entry.index.offset) + int(entry.indexCount) * 4)
		var f := FileAccess.open(_tree_buffer_path, FileAccess.READ)
		f.seek(start)
		var bytes := f.get_buffer(finish - start)
		t.node = _instance(_mesh(bytes, entry, start), world_material, {"castShadow": true})
	if felled and t.node != null and not t.get("fell", false):
		t.fell = true
		var prop: Dictionary = t.prop
		var node: MeshInstance3D = t.node
		# Tips over about the trunk's foot, away from the shot, in 0.75 s (TreesView); then its crown is
		# gone and the stump and log lie there, without a shadow.
		var pivot := Node3D.new()
		add_child(pivot)
		pivot.position = Vector3(prop.x, 0, prop.z)
		node.reparent(pivot, true)
		var to: Array = fall.get("direction", [1.0, 0.0])
		var axis := Vector3(to[1], 0, -to[0]).normalized()
		var tween := create_tween()
		tween.tween_method(func(v: float) -> void: pivot.basis = Basis(axis, v * v * PI / 2.0), 0.0, 1.0, 0.75)
		if fall.has("position"):
			tween.tween_callback(func() -> void:
				pivot.basis = Basis()
				node.transform = Transform3D()
				node.mesh = _log_mesh(fall)
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

static func _log_mesh(fall: Dictionary) -> ArrayMesh:
	var p: Array = fall.position
	var n: Array = fall.normal
	var c: Array = fall.color
	var s: Array = fall.surface
	var count := p.size() / 3
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var kinds := PackedFloat32Array()
	for i in count:
		points.append(Vector3(p[i * 3], p[i * 3 + 1], p[i * 3 + 2]))
		normals.append(Vector3(n[i * 3], n[i * 3 + 1], n[i * 3 + 2]))
		colors.append(Color(c[i * 3], c[i * 3 + 1], c[i * 3 + 2]))
		kinds.append_array([float(s[i * 2]), float(s[i * 2 + 1]), -1.0, 1.0])
	# (three's faces wind the other way.)
	var index := PackedInt32Array()
	for i in range(0, (fall.index as Array).size(), 3):
		index.append_array([int(fall.index[i]), int(fall.index[i + 2]), int(fall.index[i + 1])])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_CUSTOM0] = kinds
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return mesh

## The see-through material of open roofs and walls, for others that show a piece of roof.
func fade_material() -> ShaderMaterial:
	var mat: ShaderMaterial = world_material.duplicate()
	mat.shader = WORLD_FADE_HIGH_SHADER if physical_shading else WORLD_FADE_SHADER
	return mat

## How far each house stands open (tools/sim/houses.ts: near the player, or someone fires inside):
## per house of `ids` its roof's and south wall's opacity, from `at` on. Interiors are there from the
## first moment of the fade; a fading roof leaves no shadow inside, the wall keeps its own.
func set_houses(ids: Array, data: PackedFloat64Array, at: int) -> void:
	if at + ids.size() * 2 > data.size():
		return
	for i in ids.size():
		var roof := data[at + i * 2]
		var front := data[at + i * 2 + 1]
		var was: Vector2 = _house_shown.get(ids[i], Vector2.ONE)
		if was.x == roof and was.y == front:
			continue
		_house_shown[ids[i]] = Vector2(roof, front)
		if roofs.has(ids[i]):
			var node: MeshInstance3D = roofs[ids[i]]
			node.visible = roof > 0.0
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if roof >= 1.0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_fade(node, roof)
		if fronts.has(ids[i]):
			_fade(fronts[ids[i]], front)
		if interiors.has(ids[i]):
			(interiors[ids[i]] as MeshInstance3D).visible = roof < 1.0

var _house_shown := {}     # house id -> (roof opacity, south wall opacity)
var _fades := {}           # piece -> its own see-through material (kept once made)

func _fade(node: MeshInstance3D, opacity: float) -> void:
	if opacity >= 1.0:
		node.material_override = world_material
		return
	if not _fades.has(node):
		var mat: ShaderMaterial = world_material.duplicate()
		mat.shader = WORLD_FADE_HIGH_SHADER if physical_shading else WORLD_FADE_SHADER
		_fades[node] = mat
	(_fades[node] as ShaderMaterial).set_shader_parameter("fade", opacity)
	node.material_override = _fades[node]

func house_at(x: float, z: float) -> String:
	for h in house_info:
		var o: Dictionary = h.outer
		if x > o.x0 and x < o.x1 and z > o.z0 and z < o.z1:
			return h.id
	return ""

func set_time(_seconds: float) -> void:
	pass
