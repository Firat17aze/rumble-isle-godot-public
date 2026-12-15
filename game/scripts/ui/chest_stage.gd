# The battle pass's chest opening in 3D: the live ChestOpening runs headless in the sim bundle
# (tools/sim/chestStage.ts) and sends each frame as a draw list; this draws it through its own
# see-through viewport (a TextureRect with chest_composite.gdshader lays it on the page). Every
# (geometry, material) pair is one MultiMesh; materials are three's, lit and tone mapped in the shader
# (chest_common.gdshaderinc), so glows add up as they do on live's canvas.
class_name ChestStage
extends SubViewport

signal started
signal stepped(step: String)
signal ticked(done: int)
signal built
signal converted

const STRIDE := 20
const FOV := 30.0
const CAMERA_Z := 12.0

class Draw:
	var node: MultiMeshInstance3D
	var keep_capacity := 0

var sim: SimBridge
## The chest's box on the page, and the loot's (or the summary's slots), CSS px.
var anchor := Rect2()
var areas: Array[Rect2] = []
## CSS px, and device px per CSS px.
var page := Vector2(844, 390)
var ratio := 2.0
var busy := false
var running := false
var ms := 0.0        # this frame's cost in JavaScript (perf line)

var _draws := {}
var _camera: Camera3D
static var _shaders := {}
static var _maps := {}

func _init(bridge: SimBridge) -> void:
	sim = bridge

func _ready() -> void:
	own_world_3d = true
	transparent_bg = true
	use_hdr_2d = true
	msaa_3d = Viewport.MSAA_4X
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	positional_shadow_atlas_size = 0
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	we.environment = env
	we.compositor = NeutralTonemap.own_pass()
	add_child(we)
	_camera = Camera3D.new()
	_camera.fov = FOV
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_camera.near = 0.1
	_camera.far = 100.0
	_camera.position.z = CAMERA_Z
	add_child(_camera)
	_camera.current = true

func set_page(css: Vector2, device: float) -> void:
	page = css
	ratio = minf(device, 2.0)
	var want := Vector2i((css * ratio).round())
	if size != want:
		size = want

## Gets the chests built, described and their shaders compiled while the pass is open.
func warm() -> void:
	sim.chest_warm()

## {kind coin|gem|weapon|supply, rarity, loot, guns?, auto?, ready?}: a chest drops.
func open(opts: Dictionary) -> void:
	_free(sim.chest_open(opts))
	running = true
	render_target_update_mode = SubViewport.UPDATE_ALWAYS

func act(op: Dictionary) -> void:
	if running:
		sim.chest_do(op)

func close() -> void:
	if not running:
		return
	running = false
	busy = false
	_free(sim.chest_do({"op": "dispose"}))
	for id in _draws:
		_draws[id].node.visible = false
	render_target_update_mode = SubViewport.UPDATE_ONCE

## The pass closed: the chests, their shapes and the live code's stage are let go of.
func release() -> void:
	close()
	sim.chest_release()
	for id in _draws:
		_draws[id].node.queue_free()
	_draws.clear()

## A frame of `dt` seconds (the live code runs it 1.6x).
func step(dt: float) -> void:
	if not running:
		return
	var input := PackedFloat64Array([dt, page.x, page.y, anchor.position.x, anchor.position.y, anchor.size.x, anchor.size.y, areas.size()])
	for a in areas:
		input.append_array([a.position.x, a.position.y, a.size.x, a.size.y])
	var t := Time.get_ticks_usec()
	var out := sim.chest_frame(input)
	var d := sim.chest_descriptors()
	ms = (Time.get_ticks_usec() - t) / 1000.0
	if not d.is_empty():
		_describe(d)
	_apply(out)
	for e in sim.chest_events():
		match String(e[0]):
			"start":
				started.emit()
			"step":
				stepped.emit(String(e[1]))
			"tick":
				ticked.emit(int(e[1]))
			"built":
				built.emit()
			"convert":
				converted.emit()
			"busy":
				busy = bool(e[1])

func _free(ids: Array) -> void:
	for id in ids:
		var draw: Draw = _draws.get(int(id))
		if draw != null:
			draw.node.queue_free()
			_draws.erase(int(id))

func _describe(d: Dictionary) -> void:
	var scene: Dictionary = d.info.scene
	var textures: Array = []
	for t in scene.textures:
		textures.append(_texture(t, d.bytes))
	var materials: Array = []
	for m in scene.materials:
		materials.append(_material(m, textures, scene.textures))
	var meshes := {}
	for i in scene.nodes.size():
		var n: Dictionary = scene.nodes[i]
		var lines := String(n.mesh.get("primitive", "triangles")) == "lines"
		var key := [int(n.mesh.geometry), lines]
		if not meshes.has(key):
			var geometry: Dictionary = scene.geometries[key[0]]
			meshes[key] = ThreeImport._line_mesh(geometry, d.bytes, Mesh.PRIMITIVE_LINES) if lines else ThreeImport._mesh(geometry, d.bytes)
		var draw := Draw.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = meshes[key]
		draw.node = MultiMeshInstance3D.new()
		draw.node.multimesh = mm
		draw.node.material_override = materials[int(n.mesh.material)]
		draw.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		draw.node.custom_aabb = AABB(Vector3.ONE * -60.0, Vector3.ONE * 120.0)
		draw.node.visible = false
		# three sorts what it blends by renderOrder, then far to near.
		draw.node.sorting_offset = float(d.info.priorities[i]) * 100.0
		add_child(draw.node)
		_draws[int(d.info.ids[i])] = draw

func _apply(data: PackedFloat32Array) -> void:
	if data.size() < 10:
		return
	_camera.position = Vector3(data[0], data[1], data[2])
	RenderingServer.global_shader_parameter_set("chest_light_at", Vector3(data[3], data[4], data[5]))
	RenderingServer.global_shader_parameter_set("chest_light", Vector3(data[6], data[7], data[8]))
	var shown := {}
	var at := 10
	for k in int(data[9]):
		var id := int(data[at])
		var n := int(data[at + 1])
		at += 2
		var draw: Draw = _draws.get(id)
		if draw != null and n > 0:
			shown[id] = true
			var mm := draw.node.multimesh
			if mm.instance_count < n:
				mm.instance_count = maxi(n, mm.instance_count * 2)
			var buf := data.slice(at, at + n * STRIDE)
			buf.resize(mm.instance_count * STRIDE)
			mm.buffer = buf
			mm.visible_instance_count = n
		at += n * STRIDE
	for id in _draws:
		_draws[id].node.visible = shown.has(id)

## A painted glow (chest:<name>, game/baked/chest: w, h, alpha bytes), or a skin's picture.
static func _texture(t: Dictionary, bytes: PackedByteArray) -> Texture2D:
	var path := String(t.get("path", ""))
	if not path.begins_with("chest:"):
		return ThreeImport._texture(t, bytes)
	if path == "chest:rays":
		return null
	if not _maps.has(path):
		var raw := FileAccess.get_file_as_bytes("res://baked/chest/%s.a8" % path.substr(6))
		var img := Image.create_from_data(raw.decode_u32(0), raw.decode_u32(4), false, Image.FORMAT_R8, raw.slice(8))
		# (three turns a canvas over as it uploads it.)
		img.flip_y()
		img.generate_mipmaps()
		_maps[path] = ImageTexture.create_from_image(img)
	return _maps[path]

static func _material(m: Dictionary, textures: Array, info: Array) -> ShaderMaterial:
	var map := int(m.map) if m.map != null else -1
	var path := String(info[map].get("path", "")) if map >= 0 else ""
	var lit := String(m.type) != "MeshBasicMaterial"
	var modes: Array[String] = ["unshaded", "skip_vertex_transform", "shadows_disabled", "fog_disabled"]
	modes.append("cull_disabled" if int(m.side) == 2 else ("cull_front" if int(m.side) == 1 else "cull_back"))
	var defines: Array[String] = []
	if m.additive:
		modes.append_array(["blend_add", "depth_draw_never"])
		defines.append("ADD")
	elif m.transparent:
		modes.append_array(["blend_mix", "depth_draw_never"])
		defines.append("MIX")
	else:
		modes.append("depth_draw_opaque")
	if not m.depthTest:
		modes.append("depth_test_disabled")
	if lit:
		defines.append("LIT")
	if m.get("shine") is Dictionary:
		defines.append("SKIN_SHINE")
	if path == "chest:rays":
		defines.append("RAYS")
	var key := "%s|%s" % [modes, defines]
	var shader: Shader = _shaders.get(key)
	if shader == null:
		var code := "shader_type spatial;\nrender_mode %s;\n" % ", ".join(modes)
		for d in defines:
			code += "#define %s\n" % d
		shader = ShaderBank.make(code + "#include \"res://shaders/chest_common.gdshaderinc\"\n")
		_shaders[key] = shader
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("tone_mapped", bool(m.toneMapped))
	if map >= 0 and textures[map] != null:
		mat.set_shader_parameter("albedo_map", textures[map])
		mat.set_shader_parameter("use_map", true)
		mat.set_shader_parameter("alpha_only", path.begins_with("chest:"))
		var t: Dictionary = info[map]
		if t.has("repeatUv"):
			mat.set_shader_parameter("uv_scale", Vector2(t.repeatUv[0], t.repeatUv[1]))
			mat.set_shader_parameter("uv_offset", Vector2(t.offsetUv[0], t.offsetUv[1]))
	if lit:
		mat.set_shader_parameter("roughness_value", float(m.roughness))
		mat.set_shader_parameter("metalness_value", float(m.metalness))
		mat.set_shader_parameter("emissive", Vector3(m.emissive[0], m.emissive[1], m.emissive[2]))
		mat.set_shader_parameter("flat_shading", bool(m.flatShading))
	if m.get("shine") is Dictionary:
		WeaponLibrary.shine_params(mat, m.shine, textures)
	return mat
