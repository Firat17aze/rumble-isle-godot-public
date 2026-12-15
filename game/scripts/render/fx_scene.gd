# Draws what tools/sim/fxScene.ts sends of a live effects group (the elimination effects): batches
# of plain pieces (one MultiMesh per geometry and material kind, an instance each) and singles with
# a node of their own (skinned models, live ShaderMaterials translated by glslToGodot.ts, patched
# materials, and the fallen, worn by this game's baked characters). Everything is made when first
# described: elimFx.ts plays every look once at loading, so a match's first kill makes nothing.
class_name FxScene
extends Node3D

const STRIDE := 20
const NUMBERS := 20   # a single's numbers before its own: matrix 12, colour 3, opacity, glow 3, draw count
## Never culled; its middle is the node's own place, which Godot sorts blended pieces by.
const ALWAYS := AABB(Vector3(-1000, -400, -1000), Vector3(2000, 800, 2000))

class Single:
	var node: MeshInstance3D
	var material: ShaderMaterial
	var kind := ""
	var bones := 0
	var skeleton := RID()
	var uniforms: Array = []
	## Geometry the live code draws part of (the flytrap's vines): its arrays, and how much is in.
	var arrays: Array = []
	var drawn := -1
	var character := false
	## The fallen's painted face: whose, which, its picture, and whether it is in yet.
	var character_id := ""
	var face := -1
	var face_path := ""
	var face_on := false

## The characters the fallen wear (shared with the actors: their meshes and atlases are in).
var library: CharacterLibrary
var _batches: Array[MultiMeshInstance3D] = []
var _singles: Array[Single] = []
var _stencils := 0
var _orders := {}
static var _shaders := {}
## A menu's effect stage (fx_stage.gd): {exposure, hemi, from: [3 Vector3], light: [3 Vector3]}; {} in a match.
var stage := {}
## A lit piece added to the picture (a glow): its light by day, about, and its own.
const LIT_ADDED := "c.rgb = c.rgb * fx_exposure + v_glow.rgb;"

func add_descriptors(d: Dictionary) -> void:
	var t0 := Time.get_ticks_usec()
	_add_descriptors_timed(d)
	FrameCost.since("fx: descriptors", t0)

func _add_descriptors_timed(d: Dictionary) -> void:
	if d.is_empty():
		return
	var info: Dictionary = d.info
	for id in info.gone:
		_free_single(int(id))
	var scene: Dictionary = info.scene
	var bytes: PackedByteArray = d.bytes
	var textures: Array = []
	for t in scene.textures:
		textures.append(_texture(t, bytes))
	for b in info.batches:
		while _batches.size() <= int(b.id):
			_batches.append(null)
		var node := _batch(b, scene, textures, bytes)
		_batches[int(b.id)] = node
		add_child(node)
	for s in info.singles:
		while _singles.size() <= int(s.id):
			_singles.append(null)
		_singles[int(s.id)] = _single(s, info, scene, textures, bytes)

func apply(data: PackedFloat32Array) -> void:
	var t0 := Time.get_ticks_usec()
	_apply_timed(data)
	FrameCost.since("fx: apply", t0)

func _apply_timed(data: PackedFloat32Array) -> void:
	if data.is_empty():
		return
	var at := 1
	var drawn := {}
	var camera := get_viewport().get_camera_3d()
	var view := camera.global_transform if camera else Transform3D.IDENTITY
	for k in int(data[0]):
		var id := int(data[at])
		var count := int(data[at + 1])
		var depth := data[at + 2]
		at += 3
		var node: MultiMeshInstance3D = _batches[id] if id < _batches.size() else null
		if node:
			var mm := node.multimesh
			var n := mini(count, mm.instance_count)
			var buf := data.slice(at, at + n * STRIDE)
			buf.resize(mm.instance_count * STRIDE)
			mm.buffer = buf
			mm.visible_instance_count = n
			node.visible = true
			node.sorting_offset = _sorting(view, Vector3.ZERO, depth, _orders[node])
			drawn[id] = true
		at += count * STRIDE
	for id in _batches.size():
		if _batches[id] and not drawn.has(id):
			_batches[id].visible = false
	var singles := int(data[at])
	at += 1
	for k in singles:
		var id := int(data[at])
		var shown := data[at + 1] > 0.5
		var length := int(data[at + 2])
		var depth := data[at + 3]
		at += 4
		var s: Single = _singles[id] if id < _singles.size() else null
		if s:
			s.node.visible = shown
			if shown:
				_apply_single(s, data, at)
				s.node.sorting_offset = _sorting(view, s.node.transform.origin, depth, _orders[s.node])
		at += length

## three's order of see-through pieces: renderOrder, then farthest first. Godot's is by the distance of
## the node's middle less this offset.
static func _sorting(view: Transform3D, origin: Vector3, depth: float, order: float) -> float:
	return (view.origin - origin).dot(view.basis.z) - depth + order * 1000.0

func _apply_single(s: Single, data: PackedFloat32Array, at: int) -> void:
	var m := s.material
	if s.kind == "boards":
		_apply_boards(s, data, at)
		return
	if not (s.character and s.bones > 0):
		s.node.transform = _xf(data, at)
	else:
		m.set_shader_parameter("to_rest", Projection(_xf(data, at).affine_inverse()))
	if s.kind == "flat":
		# (Laid flat by a matrix of no height: Godot skips those, so a hair of it stays.)
		s.node.transform.basis.y.y += 0.001
	var c := at + 12
	if s.kind != "shader":
		m.set_shader_parameter("base_color", Vector3(data[c], data[c + 1], data[c + 2]))
		m.set_shader_parameter("opacity", data[c + 3])
		if s.kind != "flat":
			m.set_shader_parameter("emissive", Vector3(data[c + 4], data[c + 5], data[c + 6]))
	var count := int(data[c + 7])
	if not s.arrays.is_empty() and count != s.drawn:
		s.drawn = count
		_draw_part(s, count)
	var o := at + NUMBERS
	match s.kind:
		"character":
			m.set_shader_parameter("stone", data[o])
			m.set_shader_parameter("grey", data[o + 1])
			m.set_shader_parameter("crack", data[o + 2])
			_wear_face(s, int(data[o + 3]), data[o + 4])
			o += 5
		"flat":
			m.set_shader_parameter("ring", Vector3(data[o], data[o + 1], data[o + 2]))
			o += 3
		"clipped":
			m.set_shader_parameter("clip_y", data[o])
			o += 1
		"shader":
			for u in s.uniforms:
				var size := int(u[1])
				match size:
					1: m.set_shader_parameter(u[0], data[o])
					2: m.set_shader_parameter(u[0], Vector2(data[o], data[o + 1]))
					3: m.set_shader_parameter(u[0], Vector3(data[o], data[o + 1], data[o + 2]))
					4: m.set_shader_parameter(u[0], Vector4(data[o], data[o + 1], data[o + 2], data[o + 3]))
				o += size
	for b in s.bones:
		RenderingServer.skeleton_bone_set_transform(s.skeleton, b, _xf(data, o))
		o += 12

## A fallen soldier's shoulder boards: the rank (its place in RANKS) and the bones.
func _apply_boards(s: Single, data: PackedFloat32Array, at: int) -> void:
	var o := at + NUMBERS
	var rank := int(data[o])
	if rank != s.drawn:
		s.drawn = rank
		var look := library.rank_look(str(WornLibrary.info().ranks.keys()[rank]))
		for i in 2:
			var mat: ShaderMaterial = look[i]
			if not stage.is_empty():
				mat = mat.duplicate()
				_for_stage(mat)
			s.node.set_surface_override_material(i, mat)
	for b in s.bones:
		RenderingServer.skeleton_bone_set_transform(s.skeleton, b, _xf(data, o + 1 + b * 12))

## The painted faces, in characterExpressions.ts's order (tools/bake/fx.ts draws the ones used here).
const FACES := ["shocked", "happy", "knocked-out", "coin-eyes", "frazzled", "flustered", "dizzy", "shivering", "squint", "starstruck", "strain", "wonder"]

## Puts a painted face on the body: its picture is read in the background, so it shows a frame or two late.
func _wear_face(s: Single, face: int, amount: float) -> void:
	if face != s.face:
		s.face = face
		s.face_path = "" if face < 0 else "res://ui/faces/%s-%s.png" % [s.character_id, FACES[face]]
		if s.face_path != "" and not ResourceLoader.exists(s.face_path):
			s.face_path = ""
		if s.face_path != "":
			ResourceLoader.load_threaded_request(s.face_path)
		s.face_on = false
	if s.face_path != "" and not s.face_on and ResourceLoader.load_threaded_get_status(s.face_path) == ResourceLoader.THREAD_LOAD_LOADED:
		s.material.set_shader_parameter("face_map", ResourceLoader.load_threaded_get(s.face_path))
		s.face_on = true
	s.material.set_shader_parameter("face_amount", amount if s.face_on else 0.0)

static func _xf(d: PackedFloat32Array, at: int) -> Transform3D:
	return Transform3D(
		Vector3(d[at], d[at + 1], d[at + 2]),
		Vector3(d[at + 3], d[at + 4], d[at + 5]),
		Vector3(d[at + 6], d[at + 7], d[at + 8]),
		Vector3(d[at + 9], d[at + 10], d[at + 11]))

func _draw_part(s: Single, count: int) -> void:
	var mesh := s.node.mesh as ArrayMesh
	mesh.clear_surfaces()
	var all: PackedInt32Array = s.arrays[Mesh.ARRAY_INDEX]
	var n := all.size() if count < 0 else mini(all.size(), count - count % 3)
	if n <= 0:
		return
	var arrays := s.arrays.duplicate()
	arrays[Mesh.ARRAY_INDEX] = all.slice(0, n)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

# --- Building ------------------------------------------------------------------------------------

func _batch(b: Dictionary, scene: Dictionary, textures: Array, bytes: PackedByteArray) -> MultiMeshInstance3D:
	var n: Dictionary = scene.nodes[int(b.node)].instanced
	var m: Dictionary = scene.materials[int(n.material)]
	var arrays := _arrays(scene.geometries[int(n.geometry)], bytes)
	if not bool(m.vertexColors):
		arrays[Mesh.ARRAY_COLOR] = null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = int(b.capacity)
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.custom_aabb = ALWAYS
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visible = false
	var mat := ShaderMaterial.new()
	var kind := String(b.kind)
	mat.shader = _shader(kind, m)
	var map = m.map
	if map != null and textures[int(map)] != null:
		mat.set_shader_parameter("albedo_map", textures[int(map)])
		mat.set_shader_parameter("use_map", true)
		var t: Dictionary = scene.textures[int(map)]
		mat.set_shader_parameter("uv_scale", Vector2(t.repeatUv[0], t.repeatUv[1]))
		# (A picture file's rows run down where three's, flipped, run up.)
		mat.set_shader_parameter("uv_offset", Vector2(t.offsetUv[0], t.offsetUv[1]))
		mat.set_shader_parameter("flip_v", t.has("path"))
	elif map != null:
		push_error("effect picture missing: %s" % str(scene.textures[int(map)].get("path", "?")))
	if kind == "lit" or kind == "raven":
		_lit(mat, m)
		mat.set_shader_parameter("use_vertex_color", true)
	_orders[node] = float(b.order)
	_for_stage(mat)
	node.material_override = mat
	return node

func _single(s: Dictionary, info: Dictionary, scene: Dictionary, textures: Array, bytes: PackedByteArray) -> Single:
	var out := Single.new()
	out.kind = String(s.kind)
	out.bones = int(s.bones)
	var node := MeshInstance3D.new()
	out.node = node
	var mat := ShaderMaterial.new()
	if out.kind == "boards":
		var boards: Dictionary = library.get_entry(String(s.character.character)).boards
		var both := ArrayMesh.new()
		for key in ["face", "edge"]:
			both.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, boards[key].surface_get_arrays(0))
		node.mesh = both
	elif out.kind == "character":
		out.character = true
		var part: Dictionary = s.character
		out.character_id = String(part.character)
		var entry := library.get_entry(String(part.character))
		match String(part.part):
			"body": node.mesh = entry.mesh
			"worn": node.mesh = entry.worn[int(part.index)].mesh
			"blade": node.mesh = entry.worn[int(part.index)].blade
		# The character's own material, with the fallen's colours, fade and stone on top.
		mat.shader = preload("res://shaders/fallen.gdshader")
		for p in ["albedo_map", "use_map", "use_vertex_color", "roughness_value", "hemi_sky", "hemi_ground", "hemi_intensity"]:
			mat.set_shader_parameter(p, entry.material.get_shader_parameter(p))
	else:
		var n: Dictionary = scene.nodes[int(s.node)].mesh
		var m: Dictionary = scene.materials[int(n.material)]
		var arrays := _arrays(scene.geometries[int(n.geometry)], bytes)
		if not bool(m.vertexColors):
			arrays[Mesh.ARRAY_COLOR] = null
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, _custom_format(arrays))
		node.mesh = mesh
		if out.kind == "lit":
			out.arrays = arrays
		if out.kind == "shader":
			out.uniforms = s.uniforms
			var code := String(s.code)
			if not _shaders.has(code):
				_shaders[code] = ShaderBank.make(code)
			mat.shader = _shaders[code]
			for t in s.textures:
				var carrier: Dictionary = scene.nodes[int(info.carriers) + int(t[1])].mesh
				mat.set_shader_parameter(String(t[0]), textures[int(scene.materials[int(carrier.material)].map)])
		elif out.kind == "flat":
			# Drawn once a pixel (live: the stencil), each shape with a value of its own.
			_stencils = _stencils % 48 + 1
			mat.shader = _flat_shader(255 - _stencils)
		else:
			mat.shader = _shader("clipped" if out.kind == "clipped" else "single", m)
			_lit(mat, m)
			mat.set_shader_parameter("use_vertex_color", bool(m.vertexColors))
	if out.kind != "boards":
		_for_stage(mat)
		out.material = mat
		node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = ALWAYS
	_orders[node] = float(s.order)
	node.visible = false
	add_child(node)
	if out.bones > 0:
		out.skeleton = RenderingServer.skeleton_create()
		RenderingServer.skeleton_allocate_data(out.skeleton, out.bones)
		RenderingServer.instance_attach_skeleton(node.get_instance(), out.skeleton)
	return out

func _lit(mat: ShaderMaterial, m: Dictionary) -> void:
	mat.set_shader_parameter("roughness_value", float(m.roughness))
	mat.set_shader_parameter("metalness_value", float(m.metalness))
	mat.set_shader_parameter("flat_shading", bool(m.flatShading))
	mat.set_shader_parameter("no_specular", String(m.type) == "MeshLambertMaterial")
	mat.set_shader_parameter("hemi_sky", IslandView._linear3("e2edff"))
	mat.set_shader_parameter("hemi_ground", IslandView._linear3("6f7c58"))
	mat.set_shader_parameter("hemi_intensity", 1.75)

static func _arrays(g: Dictionary, bytes: PackedByteArray) -> Array:
	var entry := {"vertexCount": g.vertexCount, "indexCount": g.indexCount, "attributes": g.attributes,
		"index": {"offset": g.index} if g.index != null else null}
	var arrays := MeshPackLoader.arrays(bytes, entry, 0)
	arrays[Mesh.ARRAY_CUSTOM0] = null
	arrays[Mesh.ARRAY_CUSTOM1] = null
	var phase = g.attributes.get("aPhase")
	if phase != null:
		arrays[Mesh.ARRAY_CUSTOM0] = bytes.slice(int(phase.offset), int(phase.offset) + int(g.vertexCount) * 4).to_float32_array()
	return arrays

static func _custom_format(arrays: Array) -> int:
	return Mesh.ARRAY_CUSTOM_R_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT if arrays[Mesh.ARRAY_CUSTOM0] != null else 0

static func _texture(t: Dictionary, bytes: PackedByteArray) -> Texture2D:
	if t.has("path"):
		return load(str(t.path)) if ResourceLoader.exists(str(t.path)) else null
	var w := int(t.width)
	var h := int(t.height)
	var off := int(t.offset)
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, bytes.slice(off, off + w * h * 4))
	return ImageTexture.create_from_image(img)

func _free_single(id: int) -> void:
	var s: Single = _singles[id] if id < _singles.size() else null
	if s == null:
		return
	if s.skeleton.is_valid():
		RenderingServer.free_rid(s.skeleton)
	_orders.erase(s.node)
	s.node.queue_free()
	_singles[id] = null

func _exit_tree() -> void:
	for id in _singles.size():
		_free_single(id)

func summary() -> String:
	var singles := 0
	for s in _singles:
		if s:
			singles += 1
	return "%d batches, %d singles" % [_batches.size(), singles]

## A match's effect shader for a menu's effect stage (display_blend.gdshaderinc FX_STAGE).
static func _staged(code: String) -> Shader:
	if not _shaders.has("stage|" + code):
		var s := code.replace("diffuse_lambert", "unshaded, shadows_disabled").replace("blend_mix", "blend_premul_alpha")
		if s.contains("fx_add"):
			s = s.replace("blend_premul_alpha", "blend_add")
		_shaders["stage|" + code] = ShaderBank.make(s.replace("shader_type spatial;", "shader_type spatial;\n#define FX_STAGE"))
	return _shaders["stage|" + code]

func _for_stage(mat: ShaderMaterial) -> void:
	if stage.is_empty():
		return
	mat.shader = _staged(mat.shader.code)
	mat.set_shader_parameter("stage_exposure", stage.exposure)
	mat.set_shader_parameter("stage_from", stage.from)
	mat.set_shader_parameter("stage_light", stage.light)
	mat.set_shader_parameter("hemi_sky", IslandView._linear3("ffffff"))
	mat.set_shader_parameter("hemi_ground", IslandView._linear3("6b5aa8"))
	mat.set_shader_parameter("hemi_intensity", stage.hemi)

# --- Shaders -------------------------------------------------------------------------------------

## display_blend.gdshaderinc's blending of `c` for a material.
static func display_blend(m: Dictionary, under := "fx_under") -> String:
	var shown := "fx_display(c.rgb)" if bool(m.get("toneMapped", true)) else "fx_encode(c.rgb)"
	if bool(m.get("fog", true)):
		shown = "fx_fog(%s, -VERTEX.z)" % shown
	return "%s(%s, clamp(c.a, 0.0, 1.0), %s)" % ["fx_add_on" if bool(m.additive) else "fx_over_on", shown, under]

static func _modes(m: Dictionary, display := false) -> String:
	var modes: Array[String] = ["cull_disabled" if int(m.side) == 2 else ("cull_front" if int(m.side) == 1 else "cull_back")]
	modes.append("blend_premul_alpha" if display else ("blend_add" if bool(m.additive) else "blend_mix"))
	modes.append("depth_draw_always" if bool(m.depthWrite) else "depth_draw_never")
	if not bool(m.depthTest):
		modes.append("depth_test_disabled")
	if display or not bool(m.get("fog", true)):
		modes.append("fog_disabled")
	return ", ".join(modes)

## MeshBasicMaterial and SpriteMaterial pieces, MeshLambertMaterial ones (and the ravens' wings), and
## single lit models (the shark and the plant hide below a height).
static func _shader(kind: String, m: Dictionary) -> Shader:
	var key := "%s|%s|%s|%s" % [kind, _modes(m), bool(m.get("polygonOffset", false)), display_blend(m)]
	if _shaders.has(key):
		return _shaders[key]
	var code := ""
	if kind in ["lit", "raven", "single", "clipped"] and not bool(m.additive):
		var defines := "#define USE_ALPHA\n#define DISPLAY_ALPHA\n"
		if kind == "lit" or kind == "raven":
			defines += "#define INSTANCE_GLOW\n"
		else:
			defines += "#define SOLID_COLOR\n"
		if kind == "raven":
			defines += "#define RAVEN_WINGS\n"
		if kind == "clipped":
			defines += "#define CLIP_BELOW\n"
		code = "shader_type spatial;\nrender_mode diffuse_lambert, skip_vertex_transform, %s;\n%s#include \"res://shaders/standard_common.gdshaderinc\"\n" % [_modes(m), defines]
	else:
		code = """shader_type spatial;
render_mode unshaded, shadows_disabled, skip_vertex_transform, %s;
#include "res://shaders/display_blend.gdshaderinc"
uniform sampler2D albedo_map : source_color, filter_linear, repeat_disable;
uniform bool use_map = false;
uniform bool flip_v = false;
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset = vec2(0.0);
varying vec4 v_glow;
void vertex() {
%s
}
void fragment() {
	vec4 c = COLOR;
	vec2 uv = UV * uv_scale + uv_offset;
	if (flip_v) uv.y = 1.0 - uv.y;
	if (use_map) c *= texture(albedo_map, uv);
	%s
	vec4 land = %s;
	ALBEDO = land.rgb;
	ALPHA = land.a;
	PREMUL_ALPHA_FACTOR = 1.0;
}
""" % [_modes(m, true), """	// three's sprite: facing the camera, its size and turn in the matrix's first two axes.
	v_glow = INSTANCE_CUSTOM;
	VERTEX = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz + vec3(MODEL_MATRIX[0].xy * VERTEX.x + MODEL_MATRIX[1].xy * VERTEX.y, 0.0);""" if kind == "sprite" else """	v_glow = INSTANCE_CUSTOM;
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;%s""" % ("\n	// polygonOffset: a hair toward the camera.\n	VERTEX *= 0.9992;" if bool(m.get("polygonOffset", false)) else ""), "" if kind == "basic" or kind == "sprite" else LIT_ADDED, display_blend(m, "fx_stacked(v_glow)" if kind == "basic" or kind == "sprite" else "fx_under")]
	var shader := ShaderBank.make(code)
	_shaders[key] = shader
	return shader

## fxSetPieces.ts flatShapeMaterial (and the fliers' shadows): a model flattened on the ground, each
## pixel darkened once however many of its parts cover it; inside `ring` (centre x z, radius) only,
## when it has one.
static func _flat_shader(reference: int) -> Shader:
	var key := "flat|%d" % reference
	if not _shaders.has(key):
		var shader := ShaderBank.make("""shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled, blend_premul_alpha, depth_draw_never, fog_disabled;
stencil_mode read, write, compare_not_equal, %d;
#include "res://shaders/display_blend.gdshaderinc"
uniform vec3 base_color;
uniform float opacity;
uniform vec3 ring;
varying vec2 at;
void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}
void fragment() {
	if (ring.z > 0.0 && distance(at, ring.xy) > ring.z) discard;
	vec4 land = fx_over(fx_display(base_color), opacity);
	ALBEDO = land.rgb;
	ALPHA = land.a;
	PREMUL_ALPHA_FACTOR = 1.0;
}
""" % reference)
		_shaders[key] = shader
	return _shaders[key]
