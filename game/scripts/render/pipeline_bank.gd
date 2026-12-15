# Godot builds a drawing "pipeline" the first time a shader meets a mesh laid out in a new way, and the frame waits for
# it: on a phone just after an install that is 20 to 100 ms each, so the first drop, the first parachute and every effect
# stopped the game once. (Safari's limits hid this: live had few shaders.) res://shaders/pipelines.json lists every pair
# the game uses, in the order a new player meets them; here each gets a tiny mesh of that layout with that shader, never
# drawn, while the player reads a menu or a loading screen, and Godot builds its pipeline in the background.
#   Dev: --record-pipelines adds what a run meets to user://pipelines-new.txt; tools/shader-bank.sh build takes it in.
# One way of drawing for every view is what keeps the list this short: see NeutralTonemap.own_pass.
# Two kinds Godot does not build ahead like that:
#   - SEE_THROUGH: the see-through views (use_hdr_2d: the results' hero, the Inventory, cards, chests). With a tonemap
#     pass of its own it prepares ONE picture format: the see-through one only until the first ordinary 3D view is
#     drawn (render_forward_mobile.cpp _mesh_compile_pipelines_for_surface), and after that the frame waits for each at
#     its first use (the results stopped 0.4 s on a fresh iPhone 15). So these come before everything: _see_through_first.
#     Needs rendering/viewport/hdr_2d=true in project.godot (the flag Godot starts with; app.gd turns it off again for
#     the screen itself before the first picture). Only the few that count: the first picture waits behind them.
#   - EFFECT: the shop's and the Inventory's effects (FX_STAGE shaders), 48 more for the same views;
#   - FLAT: 2D shaders, where the frame always waits at first use.
#     These two are drawn once, unseen, while a loading screen is up (about 50 ms each just after an install, next to
#     nothing later: iOS keeps what it built). Not in the lobby or on the map: there it showed as twitching.
class_name PipelineBank
extends Node

const LIST := "res://shaders/pipelines.json"
const NEW := "user://pipelines-new.txt"

## app.gd: is a match being played (nothing is built then), and is a loading screen up (more at once)?
var playing: Callable
var covered: Callable

enum Kind { PLAIN, SEE_THROUGH, FLAT, EFFECT }
## Under a cover: one of those drawn every so many frames, and no more than so many under the first one (a new player's
## way into the tutorial is short: the 2D ones a match needs).
const DRAWN_APART := 3
const FIRST_COVER := 8
## Frames from the last PLAIN one asked for to the first drawn one (it would wait in line behind them).
const QUEUE := 45

var _list: Array = []
var _drawn: Array = []
var _drawn_at := 0
var _drawn_wait := QUEUE
var _covers := 0
var _was_hidden := false
var _view: SubViewport
var _see_through := 0
var _bone := RID()
var _in_view := RID()
var _pixel: Control
var _at := 0
var _instances: Array[RID] = []
# Kept, or Godot would throw the pipelines away with them.
static var _shaders := {}
static var _materials := {}
var _meshes: Array[Mesh] = []
var _started := 0
var _first_frames := 8
var _linger := 120

# --- recording (dev) ---
var _recording := "--record-pipelines" in DevArgs.list()
var _seen := {}
var _order: Array = []
var _nodes: Array[WeakRef] = []
var _tick := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _recording:
		for known in _read(NEW):
			_seen[_key(known)] = true
			_order.append(known)
		get_tree().node_added.connect(_node_added)
		_walk(get_tree().root)
		return
	if not "--no-pipeline-bank" in DevArgs.list():
		var see_through: Array = []
		var flat: Array = []
		var effects: Array = []
		for one in _read(LIST):
			match _kind(one):
				Kind.PLAIN: _list.append(one)
				Kind.SEE_THROUGH: see_through.append(one)
				Kind.FLAT: flat.append(one)
				Kind.EFFECT: effects.append(one)
		_drawn = flat.slice(0, FIRST_COVER) + ([] if NeutralTonemap.old_binding() else effects) + flat.slice(FIRST_COVER)
		_see_through_first(see_through)
	if _list.is_empty():
		queue_free()

static func _read(path: String) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var got: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return got if got is Array else []

static func _kind(one: Array) -> int:
	return int(one[3]) if one.size() > 3 else Kind.PLAIN

static func _key(one: Array) -> String:
	return "%s %d %d %d" % [one[0], int(one[1]), int(one[2]), _kind(one)]

func _process(_delta: float) -> void:
	if _recording:
		_record()
		return
	if _first_frames > 0:
		# (The first picture first. It also tells Godot how this game's views are drawn.)
		_first_frames -= 1
		return
	if playing.is_valid() and playing.call():
		return
	if _started == 0:
		_started = Time.get_ticks_msec()
	var hidden: bool = covered.is_valid() and covered.call()
	_draw_one(hidden)
	var left := 4 if hidden else 1
	while left > 0 and _at < _list.size():
		_build(_list[_at])
		_at += 1
		left -= 1
	if _at < _list.size() or _drawn_at < _drawn.size():
		return
	_linger -= 1
	if _linger <= 0:
		# (Built by now: what stays is the shaders, with their pipelines.)
		var log_to := get_node_or_null("/root/DevShot")
		if log_to:
			log_to.note("[pipelines] ready ahead in %d ms: %d plain, %d see-through, %d drawn" % [Time.get_ticks_msec() - _started, _list.size(), _see_through, _drawn.size()])
		queue_free()

func _exit_tree() -> void:
	_free_drawn()
	_free_instances()

func _free_instances() -> void:
	for rid in _instances:
		RenderingServer.free_rid(rid)
	_instances.clear()
	if _bone.is_valid():
		RenderingServer.free_rid(_bone)
		_bone = RID()
	_meshes.clear()

static func _material_of(path: String) -> ShaderMaterial:
	if not _materials.has(path):
		if not ResourceLoader.exists(path):
			return null
		var made := ShaderMaterial.new()
		made.shader = load(path)
		_shaders[path] = made.shader
		_materials[path] = made
	return _materials[path]

func _build(one: Array) -> void:
	var mat := _material_of(str(one[0]))
	var mesh := mesh_of(int(one[1]), int(one[2])) if mat != null else null
	if mesh == null:
		return
	_meshes.append(mesh)
	var rid := RenderingServer.instance_create()
	RenderingServer.instance_set_base(rid, mesh.get_rid())
	if int(one[1]) & Mesh.ARRAY_FORMAT_BONES:
		# (On a skeleton a mesh is drawn from a copy of its own, laid out differently.)
		if not _bone.is_valid():
			_bone = RenderingServer.skeleton_create()
			RenderingServer.skeleton_allocate_data(_bone, 1)
			RenderingServer.skeleton_bone_set_transform(_bone, 0, Transform3D.IDENTITY)
		RenderingServer.instance_attach_skeleton(rid, _bone)
	RenderingServer.instance_geometry_set_material_override(rid, mat.get_rid())
	_instances.append(rid)

## A view as CharacterPreview, FxStage, ShopStage and ChestStage set theirs up.
func _see_through_view() -> SubViewport:
	var view := SubViewport.new()
	view.size = Vector2i(16, 16)
	view.own_world_3d = true
	view.transparent_bg = true
	view.use_hdr_2d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 4.0
	camera.position = Vector3(0, 0, 5)
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_CLEAR_COLOR
	camera.compositor = NeutralTonemap.own_pass()
	view.add_child(camera)
	add_child(view)
	camera.make_current()
	return view

## The see-through views' ones: asked for while such a view is the only one drawn so far. Nothing of it is shown.
func _see_through_first(list: Array) -> void:
	if list.is_empty() or NeutralTonemap.old_binding() or DisplayServer.get_name() == "headless":
		return
	var t0 := Time.get_ticks_usec()
	var view := _see_through_view()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	RenderingServer.force_draw(false)   # (tells Godot the format)
	for one in list:
		_build(one)
	RenderingServer.force_draw(false)   # (asks for them: built on other threads from here on)
	_see_through = list.size()
	_free_instances()
	remove_child(view)
	view.free()
	Lap.mark("app: %d see-through pipelines asked for (%.0f ms)" % [list.size(), (Time.get_ticks_usec() - t0) / 1000.0])

## The next one that must be drawn, unseen.
func _draw_one(hidden: bool) -> void:
	if hidden and not _was_hidden:
		_covers += 1
	_was_hidden = hidden
	if _pixel != null:
		_pixel.visible = false
	_drawn_wait -= 1
	if _at < _list.size():
		_drawn_wait = QUEUE
	if not hidden or _drawn_wait > 0 or _drawn_at >= _drawn.size() or (_covers == 1 and _drawn_at >= FIRST_COVER):
		return
	_drawn_wait = DRAWN_APART
	var one: Array = _drawn[_drawn_at]
	_drawn_at += 1
	if _kind(one) == Kind.FLAT:
		if _pixel == null:
			var corner := CanvasLayer.new()
			corner.layer = -100
			add_child(corner)
			_pixel = ColorRect.new()
			_pixel.size = Vector2(0.4, 0.4)
			_pixel.mouse_filter = Control.MOUSE_FILTER_IGNORE
			corner.add_child(_pixel)
		_pixel.material = _material_of(str(one[0]))
		_pixel.visible = _pixel.material != null
		return
	if _view == null:
		_view = _see_through_view()
	_free_drawn()
	var before := _instances.size()
	_build(one)
	if _instances.size() > before:
		_in_view = _instances[-1]
		RenderingServer.instance_set_scenario(_in_view, _view.find_world_3d().scenario)
		_view.render_target_update_mode = SubViewport.UPDATE_ONCE

func _free_drawn() -> void:
	if _in_view.is_valid():
		RenderingServer.instance_set_scenario(_in_view, RID())
		_in_view = RID()

const _CUSTOM_BYTES := [4, 4, 4, 8]   # (RGBA8 unorm, snorm, RG half, RGBA half; then 1 to 4 floats)

## A mesh of three vertices with exactly these arrays (a surface's format bits, as Mesh.surface_get_format gives them).
static func mesh_of(format: int, primitive: int) -> ArrayMesh:
	const N := 3
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	if format & Mesh.ARRAY_FLAG_USE_2D_VERTICES:
		arrays[Mesh.ARRAY_VERTEX] = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN])
	else:
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	if format & Mesh.ARRAY_FORMAT_NORMAL:
		arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	if format & Mesh.ARRAY_FORMAT_TANGENT:
		arrays[Mesh.ARRAY_TANGENT] = PackedFloat32Array([1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1])
	if format & Mesh.ARRAY_FORMAT_COLOR:
		arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
	if format & Mesh.ARRAY_FORMAT_TEX_UV:
		arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN])
	if format & Mesh.ARRAY_FORMAT_TEX_UV2:
		arrays[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN])
	for k in 4:
		if format & (Mesh.ARRAY_FORMAT_CUSTOM0 << k):
			var type := (format >> (Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT + k * Mesh.ARRAY_FORMAT_CUSTOM_BITS)) & Mesh.ARRAY_FORMAT_CUSTOM_MASK
			if type < 4:
				var bytes := PackedByteArray()
				bytes.resize(N * _CUSTOM_BYTES[type])
				arrays[Mesh.ARRAY_CUSTOM0 + k] = bytes
			else:
				var floats := PackedFloat32Array()
				floats.resize(N * (type - 3))
				arrays[Mesh.ARRAY_CUSTOM0 + k] = floats
	if format & Mesh.ARRAY_FORMAT_BONES:
		var per := 8 if format & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS else 4
		var bones := PackedInt32Array()
		bones.resize(N * per)
		var weights := PackedFloat32Array()
		weights.resize(N * per)
		for v in N:
			weights[v * per] = 1.0
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
	if format & Mesh.ARRAY_FORMAT_INDEX:
		arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1] if primitive == Mesh.PRIMITIVE_LINES else [0, 1, 2])
	elif primitive == Mesh.PRIMITIVE_LINES:
		return null   # (three vertices make no whole lines; none of ours comes without an index)
	var flags := 0
	for k in 4:
		flags |= format & (Mesh.ARRAY_FORMAT_CUSTOM_MASK << (Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT + k * Mesh.ARRAY_FORMAT_CUSTOM_BITS))
	flags |= format & (Mesh.ARRAY_FLAG_USE_2D_VERTICES | Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE | Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS | Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(primitive, arrays, [], {}, flags)
	return mesh

# --- Recording (dev) ---------------------------------------------------------------------------------------------

func _node_added(node: Node) -> void:
	if node is MeshInstance3D or node is MultiMeshInstance3D or node is CanvasItem:
		_nodes.append(weakref(node))

func _walk(node: Node) -> void:
	_node_added(node)
	for child in node.get_children():
		_walk(child)

## Every half second all that is in the game now, and each frame what has just come (short effects).
func _record() -> void:
	_tick += 1
	var before := _order.size()
	var whole := _tick % 30 == 0
	var from := 0 if whole else maxi(0, _nodes.size() - 400)
	var kept: Array[WeakRef] = []
	for i in range(from, _nodes.size()):
		var node: Variant = _nodes[i].get_ref()
		if node == null:
			continue
		if whole:
			kept.append(_nodes[i])
		_look(node)
	if whole:
		_nodes = kept
	if _order.size() != before:
		var f := FileAccess.open(NEW, FileAccess.WRITE)
		f.store_string(JSON.stringify(_order))

func _look(node: Node) -> void:
	if not node.is_inside_tree():
		return
	if node is CanvasItem:
		var flat := (node as CanvasItem).material as ShaderMaterial
		if flat != null and flat.shader != null and (node as CanvasItem).is_visible_in_tree():
			_note([flat.shader.resource_path, 0, 0, Kind.FLAT])
		return
	var kind := Kind.SEE_THROUGH if node.get_viewport().use_hdr_2d else Kind.PLAIN
	var mesh: Mesh = null
	if node is MeshInstance3D:
		mesh = (node as MeshInstance3D).mesh
	elif (node as MultiMeshInstance3D).multimesh != null:
		mesh = (node as MultiMeshInstance3D).multimesh.mesh
	if mesh == null:
		return
	var geo := node as GeometryInstance3D
	for i in mesh.get_surface_count():
		var mat: Material = geo.material_override
		if mat == null and node is MeshInstance3D:
			mat = (node as MeshInstance3D).get_active_material(i)
		elif mat == null:
			mat = mesh.surface_get_material(i)
		for m in [mat, geo.material_overlay]:
			while m != null:
				if m is ShaderMaterial and (m as ShaderMaterial).shader != null:
					_take((m as ShaderMaterial).shader.resource_path, mesh, i, kind)
				m = (m as Material).next_pass

func _take(path: String, mesh: Mesh, surface: int, kind: int) -> void:
	var format := 0
	var primitive := Mesh.PRIMITIVE_TRIANGLES
	if mesh is ArrayMesh:
		if (mesh as ArrayMesh).get_blend_shape_count() > 0:
			return
		format = (mesh as ArrayMesh).surface_get_format(surface)
		primitive = (mesh as ArrayMesh).surface_get_primitive_type(surface)
	else:
		var arrays := mesh.surface_get_arrays(surface)
		for k in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_INDEX]:
			if arrays.size() > k and arrays[k] != null:
				format |= 1 << k
	# (The version bits and the like are no part of the layout.)
	_note([path, format & 0x3FFFFFFF, primitive, kind])

func _note(one: Array) -> void:
	if not str(one[0]).begins_with("res://"):
		return
	var key := _key(one)
	if _seen.has(key):
		return
	_seen[key] = true
	_order.append(one)
