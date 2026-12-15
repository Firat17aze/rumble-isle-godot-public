# Builds Godot nodes from a three.js object tree serialized by tools/sim/threeExport.ts (the live
# game's own builders running in JavaScriptCore). Materials follow three: MeshBasicMaterial ->
# unshaded (opaque, alpha-blended or additive), MeshStandardMaterial/MeshLambertMaterial ->
# standard_common. Build once per look and duplicate() the template.
class_name ThreeImport
extends RefCounted

## three draws see-through pieces by renderOrder first, then by depth: in metres, more than any distance.
const ORDER := 1000.0

static var _shaders := {}

## Returns the root Node3D; meshes keep their three names, so callers can find parts by name.
static func build(desc: Dictionary, bytes: PackedByteArray) -> Node3D:
	var t0 := Time.get_ticks_usec()
	var out := _build_timed(desc, bytes)
	FrameCost.since("three: build", t0)
	return out

static func _build_timed(desc: Dictionary, bytes: PackedByteArray) -> Node3D:
	var textures: Array = []
	for t in desc.textures:
		textures.append(_texture(t, bytes))
	var meshes: Array = []
	for g in desc.geometries:
		meshes.append(_mesh(g, bytes))
	var srgb := {}
	for i in desc.textures.size():
		srgb[i] = bool(desc.textures[i].get("srgb", false))
	var materials: Array = []
	for m in desc.materials:
		materials.append(_material(m, textures, srgb))
	var nodes: Array[Node3D] = []
	var root: Node3D = null
	for n in desc.nodes:
		var node: Node3D
		if n.has("mesh"):
			var mi := MeshInstance3D.new()
			var prim := String(n.mesh.get("primitive", "triangles"))
			if prim == "lines" or prim == "strip":
				# Line sets (a canopy's suspension lines) as lines, not triangles.
				mi.mesh = _line_mesh(desc.geometries[int(n.mesh.geometry)], bytes, Mesh.PRIMITIVE_LINES if prim == "lines" else Mesh.PRIMITIVE_LINE_STRIP)
			else:
				mi.mesh = meshes[int(n.mesh.geometry)]
			var mat: Material = materials[int(n.mesh.material)]
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if n.mesh.get("castShadow", false) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if int(n.renderOrder) != 0 and mat is ShaderMaterial:
				mi.sorting_offset = float(n.renderOrder) * ORDER
			node = mi
		else:
			node = Node3D.new()
		node.name = String(n.name) if n.name != "" else "n%d" % nodes.size()
		node.transform = _matrix(n.matrix)
		node.visible = n.visible
		var parent := int(n.parent)
		if parent >= 0:
			nodes[parent].add_child(node)
		else:
			root = node
		nodes.append(node)
	return root

## The i-th node in three's traversal order (the order the export lists them).
static func node_at(root: Node3D, index: int) -> Node3D:
	var order: Array[Node3D] = []
	_walk(root, order)
	return order[index] if index >= 0 and index < order.size() else null

static func _walk(node: Node3D, order: Array[Node3D]) -> void:
	order.append(node)
	for c in node.get_children():
		if c is Node3D:
			_walk(c, order)

static func _matrix(m: Array) -> Transform3D:
	return Transform3D(Vector3(m[0], m[1], m[2]), Vector3(m[4], m[5], m[6]), Vector3(m[8], m[9], m[10]), Vector3(m[12], m[13], m[14]))

static func _mesh(g: Dictionary, bytes: PackedByteArray) -> ArrayMesh:
	var entry := {"vertexCount": g.vertexCount, "indexCount": g.indexCount, "attributes": g.attributes,
		"index": {"offset": g.index} if g.index != null else null}
	var arrays := MeshPackLoader.arrays(bytes, entry, 0)
	arrays[Mesh.ARRAY_CUSTOM0] = null
	arrays[Mesh.ARRAY_CUSTOM1] = null
	var mesh := ArrayMesh.new()
	var morphs: Variant = g.get("morphs")
	if morphs is Array and not (morphs as Array).is_empty():
		# Absolute morph targets matching three.js morphTargetsRelative = false (rexPeekHands.ts).
		mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
		var blend_shapes: Array[Array] = []
		for k in (morphs as Array).size():
			mesh.add_blend_shape("m%d" % k)
			var m_entry := {"vertexCount": g.vertexCount, "indexCount": 0, "attributes": morphs[k], "index": null}
			var tmp := MeshPackLoader.arrays(bytes, m_entry, 0)
			var bs := []
			bs.resize(Mesh.ARRAY_MAX)
			bs[Mesh.ARRAY_VERTEX] = tmp[Mesh.ARRAY_VERTEX]
			if tmp[Mesh.ARRAY_NORMAL] != null:
				bs[Mesh.ARRAY_NORMAL] = tmp[Mesh.ARRAY_NORMAL]
			blend_shapes.append(bs)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, blend_shapes)
	else:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

## A line set's mesh in three's own order (as build_parts makes them: MeshPackLoader's winding flip
## pairs the wrong ends of lines; an odd last index or vertex is left out, as WebGL draws whole
## segments only).
static func _line_mesh(g: Dictionary, bytes: PackedByteArray, primitive: Mesh.PrimitiveType) -> ArrayMesh:
	var entry := {"vertexCount": g.vertexCount, "indexCount": g.indexCount, "attributes": g.attributes,
		"index": {"offset": g.index} if g.index != null else null}
	var arrays := MeshPackLoader.arrays(bytes, entry, 0)
	arrays[Mesh.ARRAY_CUSTOM0] = null
	arrays[Mesh.ARRAY_CUSTOM1] = null
	if g.index != null:
		arrays[Mesh.ARRAY_INDEX] = bytes.slice(int(g.index), int(g.index) + int(g.indexCount) * 4).to_int32_array()
	else:
		arrays[Mesh.ARRAY_INDEX] = null
	if primitive == Mesh.PRIMITIVE_LINES and arrays[Mesh.ARRAY_INDEX] != null and (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() % 2 == 1:
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		idx.resize(idx.size() - 1)
		arrays[Mesh.ARRAY_INDEX] = idx
	elif primitive == Mesh.PRIMITIVE_LINES and arrays[Mesh.ARRAY_INDEX] == null and (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() % 2 == 1:
		for a in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR]:
			if arrays[a] != null:
				arrays[a] = arrays[a].slice(0, arrays[a].size() - 1)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(primitive, arrays)
	return mesh

static func _texture(t: Dictionary, bytes: PackedByteArray) -> Texture2D:
	if t.has("path"):
		# A picture bundled as a file (threeExport: userData.godotPath, the painted canopies).
		return load(str(t.path)) if ResourceLoader.exists(str(t.path)) else null
	var w := int(t.width)
	var h := int(t.height)
	var off := int(t.offset)
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, bytes.slice(off, off + w * h * 4))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _material(m: Dictionary, textures: Array, textures_srgb: Dictionary, instanced := false, on_canvas := false) -> Material:
	var basic := String(m.type) in ["MeshBasicMaterial", "LineBasicMaterial"]
	var transparent: bool = m.transparent or m.additive
	var modes: Array[String] = []
	modes.append("cull_disabled" if int(m.side) == 2 else ("cull_front" if int(m.side) == 1 else "cull_back"))
	# The match's instanced effects blend in display colours, as live's canvas does.
	var display := (instanced or on_canvas) and basic and transparent
	if display:
		modes.append("blend_premul_alpha")
	elif m.additive:
		modes.append("blend_add")
	elif transparent:
		modes.append("blend_mix")
	modes.append("depth_draw_never" if (transparent and not m.depthWrite) else "depth_draw_opaque")
	if not m.depthTest:
		modes.append("depth_test_disabled")
	if display or not bool(m.get("fog", true)):
		modes.append("fog_disabled")
	var map = m.map
	var srgb_map := map != null and int(map) < textures.size() and bool(textures_srgb.get(int(map), true))
	var key := ("basic" if basic else "standard") + (":t" if transparent else ":o") + (":s" if srgb_map else ":l") + (":i" if instanced else "") + ":" + ",".join(modes) + (FxScene.display_blend(m) if display else "")
	var shader: Shader = _shaders.get(key)
	if shader == null:
		shader = ShaderBank.make(_basic_code(modes, transparent, srgb_map, FxScene.display_blend(m) if display else "") if basic else _standard_code(modes, instanced and transparent))
		_shaders[key] = shader
	var mat := ShaderMaterial.new()
	mat.shader = shader
	var c: Array = m.color
	mat.set_shader_parameter("base_color", Vector3(c[0], c[1], c[2]))
	# Instanced: the per-instance colour (and opacity in alpha) arrives in COLOR.
	mat.set_shader_parameter("use_vertex_color", bool(m.vertexColors) or instanced)
	var amap = m.get("alphaMap")
	if amap != null and int(amap) < textures.size():
		mat.set_shader_parameter("alpha_map", textures[int(amap)])
		mat.set_shader_parameter("use_alpha_map", true)
	if map != null and int(map) < textures.size():
		mat.set_shader_parameter("albedo_map", textures[int(map)])
		mat.set_shader_parameter("use_map", true)
	mat.set_shader_parameter("opacity", float(m.opacity))
	if not basic:
		var e: Array = m.emissive
		mat.set_shader_parameter("emissive", Vector3(e[0], e[1], e[2]))
		var emap = m.get("emissiveMap")
		if emap != null and int(emap) < textures.size() and textures[int(emap)] != null:
			mat.set_shader_parameter("emissive_map", textures[int(emap)])
			mat.set_shader_parameter("use_emissive_map", true)
		mat.set_shader_parameter("roughness_value", float(m.roughness))
		mat.set_shader_parameter("metalness_value", float(m.metalness))
		mat.set_shader_parameter("flat_shading", bool(m.flatShading))
		mat.set_shader_parameter("no_specular", String(m.type) == "MeshLambertMaterial")
		mat.set_shader_parameter("hemi_sky", IslandView._linear3("e2edff"))
		mat.set_shader_parameter("hemi_ground", IslandView._linear3("6f7c58"))
		mat.set_shader_parameter("hemi_intensity", 1.75)
	return mat

static func _basic_code(modes: Array[String], transparent: bool, srgb_map: bool, blend := "") -> String:
	return """shader_type spatial;
render_mode unshaded, shadows_disabled, %s;
%s
uniform sampler2D albedo_map : %sfilter_linear_mipmap, repeat_enable;
uniform sampler2D alpha_map : filter_linear_mipmap, repeat_enable;
uniform bool use_alpha_map = false;
uniform bool use_map = false;
uniform bool use_vertex_color = false;
uniform vec3 base_color = vec3(1.0);
uniform float opacity = 1.0;
void fragment() {
	vec4 c = vec4(base_color, opacity);
	if (use_map) c *= texture(albedo_map, UV);
	// (A 3-channel colour arrives with alpha 1: three uses a 4-channel one's alpha too.)
	if (use_vertex_color) c *= COLOR;
	if (use_alpha_map) c.a *= texture(alpha_map, UV).g;
	%s
}
""" % [", ".join(modes), '#include "res://shaders/display_blend.gdshaderinc"' if blend != "" else "", "source_color, " if srgb_map else "",
		"vec4 land = %s;\n	ALBEDO = land.rgb;\n	ALPHA = land.a;\n	PREMUL_ALPHA_FACTOR = 1.0;" % blend if blend != "" else ("ALBEDO = c.rgb;\n	ALPHA = c.a;" if transparent else "ALBEDO = c.rgb;")]

## The same material with its shader built with one more #define (standard_common.gdshaderinc variants).
static func _with_define(mat: ShaderMaterial, define: String) -> ShaderMaterial:
	var code := mat.shader.code
	var include := '#include "res://shaders/standard_common.gdshaderinc"'
	if not code.contains(include):
		return mat
	var out := ShaderMaterial.new()
	out.shader = ShaderBank.make(code.replace(include, "#define %s\n%s" % [define, include]))
	for u in mat.shader.get_shader_uniform_list():
		var v: Variant = mat.get_shader_parameter(u.name)
		if v != null:
			out.set_shader_parameter(u.name, v)
	return out

## The same material marking where it is drawn, as bodies and guns do (character.gdshader): the see-through shapes
## (actor_silhouette.gdshader) stay off it. For what live draws after them (drawAfterSilhouette: a jumper's own wing over
## their head is not a wall to show them through; unmarked, it was a green box on the head as the canopy came out).
static func _over_shapes(mat: ShaderMaterial) -> ShaderMaterial:
	var code := mat.shader.code
	var include := '#include "res://shaders/standard_common.gdshaderinc"'
	if not code.contains(include) or code.contains("stencil_mode"):
		return mat
	var out := ShaderMaterial.new()
	out.shader = ShaderBank.make(code.replace("shader_type spatial;\n", "shader_type spatial;\nstencil_mode write, compare_always, 1;\n"))
	for u in mat.shader.get_shader_uniform_list():
		var v: Variant = mat.get_shader_parameter(u.name)
		if v != null:
			out.set_shader_parameter(u.name, v)
	return out

## A standard see-through material's shader while it is less than solid (a landed canopy fading away): drawn solid
## until then (SceneMirror swaps them). Like live's, it still hides what is behind it in itself.
static func _fading(shader: Shader) -> Shader:
	var include := '#include "res://shaders/standard_common.gdshaderinc"'
	var code := shader.code
	if not code.contains(include) or code.contains("#define USE_ALPHA"):
		return null
	return ShaderBank.make(code.replace("stencil_mode write, compare_always, 1;\n", "").replace("depth_draw_opaque", "depth_draw_always")
		.replace(include, "#define USE_ALPHA\n#define SOLID_COLOR\n" + include))

static func _standard_code(modes: Array[String], alpha := false) -> String:
	return """shader_type spatial;
render_mode diffuse_lambert, skip_vertex_transform, %s;
%s
#include "res://shaders/standard_common.gdshaderinc"
""" % [", ".join(modes), "#define USE_ALPHA" if alpha else ""]

## Instanced meshes of a descriptor (fx.ts fxDescriptors): one MultiMeshInstance3D per node, in order.
static func build_instanced(desc: Dictionary, bytes: PackedByteArray) -> Array[MultiMeshInstance3D]:
	var t0 := Time.get_ticks_usec()
	var out := _build_instanced_timed(desc, bytes)
	FrameCost.since("three: instanced", t0)
	return out

static func _build_instanced_timed(desc: Dictionary, bytes: PackedByteArray) -> Array[MultiMeshInstance3D]:
	var textures: Array = []
	var srgb := {}
	for i in desc.textures.size():
		textures.append(_texture(desc.textures[i], bytes))
		srgb[i] = bool(desc.textures[i].get("srgb", false))
	var meshes: Array = []
	for g in desc.geometries:
		meshes.append(_mesh(g, bytes))
	var out: Array[MultiMeshInstance3D] = []
	for n in desc.nodes:
		var inst := MultiMeshInstance3D.new()
		if n.has("instanced"):
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			mm.mesh = meshes[int(n.instanced.geometry)]
			mm.instance_count = int(n.instanced.capacity)
			mm.visible_instance_count = 0
			inst.multimesh = mm
			inst.material_override = _material(desc.materials[int(n.instanced.material)], textures, srgb, true)
			match String(n.get("name", "")):
				"emote-ring", "emote-aura":
					inst.material_override = _emote_ground(String(n.name) == "emote-ring")
				"emote-coins":
					inst.material_override = emote_coin_material()
				"pilot-chutes":
					inst.material_override = _over_shapes(inst.material_override)
			inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# three sorts the match's effects by the world's middle (an instanced mesh's own place): under
			# see-through pieces nearer than it, over those beyond it.
			inst.sorting_use_aabb_center = false
			inst.custom_aabb = AABB(Vector3(-1000, -400, -1000), Vector3(2000, 800, 2000))
			inst.sorting_offset = float(n.renderOrder) * ORDER
		out.append(inst)
	return out

## Every node of a flat export (mirror.ts: each placed by its own matrixWorld), in order, as
## {node, arrays, primitive, draw_start, draw_count}: a MultiMeshInstance3D for an instanced mesh,
## else a MeshInstance3D with a mesh of its own (so the mirror can reshape it), or a bare node.
## `on_canvas`: see-through unlit pieces blend in display colours too (the match, whose ground colour is known).
static func build_parts(desc: Dictionary, bytes: PackedByteArray, on_canvas := false) -> Array:
	var t0 := Time.get_ticks_usec()
	var out := _build_parts_timed(desc, bytes, on_canvas)
	FrameCost.since("three: parts", t0)
	return out

static func _build_parts_timed(desc: Dictionary, bytes: PackedByteArray, on_canvas := false) -> Array:
	var textures: Array = []
	var srgb := {}
	for i in desc.textures.size():
		textures.append(_texture(desc.textures[i], bytes))
		srgb[i] = bool(desc.textures[i].get("srgb", false))
	var instanced := build_instanced(desc, bytes)
	var materials: Array = []
	for m in desc.materials:
		materials.append(_material(m, textures, srgb, false, on_canvas))
	var out: Array = []
	for i in desc.nodes.size():
		var n: Dictionary = desc.nodes[i]
		if n.has("instanced"):
			out.append({"node": instanced[i]})
			continue
		instanced[i].free()
		if n.has("particles"):
			out.append({"node": _particles(n, desc.materials[int(n.particles.material)]), "particles": String(n.particles.kind)})
			continue
		if not n.has("mesh"):
			var empty := MeshInstance3D.new()
			out.append({"node": empty})
			continue
		var g: Dictionary = desc.geometries[int(n.mesh.geometry)]
		var entry := {"vertexCount": g.vertexCount, "indexCount": g.indexCount, "attributes": g.attributes,
			"index": {"offset": g.index} if g.index != null else null}
		var arrays := MeshPackLoader.arrays(bytes, entry, 0)
		arrays[Mesh.ARRAY_CUSTOM0] = null
		arrays[Mesh.ARRAY_CUSTOM1] = null
		var custom_flags := 0
		# A canopy's skin layers (tools/sim/canopyFold.ts): the fold's pile height uses them.
		var layer = g.attributes.get("aCanopyLayer")
		if layer != null:
			arrays[Mesh.ARRAY_CUSTOM0] = bytes.slice(int(layer.offset), int(layer.offset) + int(g.vertexCount) * 4).to_float32_array()
			custom_flags = Mesh.ARRAY_CUSTOM_R_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		var primitive := Mesh.PRIMITIVE_TRIANGLES
		match String(n.mesh.get("primitive", "triangles")):
			"lines":
				primitive = Mesh.PRIMITIVE_LINES
			"strip":
				primitive = Mesh.PRIMITIVE_LINE_STRIP
		if primitive != Mesh.PRIMITIVE_TRIANGLES:
			# MeshPackLoader flips every triangle's winding (an index list swapping two corners, made
			# for unindexed meshes too): for lines that pairs the wrong ends (a canopy's suspension lines
			# came out as broken pieces). Lines keep three's own order: their index as sent, or none.
			if g.index != null:
				arrays[Mesh.ARRAY_INDEX] = bytes.slice(int(g.index), int(g.index) + int(g.indexCount) * 4).to_int32_array()
			else:
				arrays[Mesh.ARRAY_INDEX] = null
		if primitive == Mesh.PRIMITIVE_LINES and arrays[Mesh.ARRAY_INDEX] != null and (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() % 2 == 1:
			# WebGL draws whole segments only: an odd last index is left out (Godot refuses it).
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			idx.resize(idx.size() - 1)
			arrays[Mesh.ARRAY_INDEX] = idx
		elif primitive == Mesh.PRIMITIVE_LINES and arrays[Mesh.ARRAY_INDEX] == null and (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() % 2 == 1:
			for a in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR]:
				if arrays[a] != null:
					arrays[a] = arrays[a].slice(0, arrays[a].size() - 1)
		var start := int(n.mesh.get("drawStart", 0))
		var count := int(n.mesh.get("drawCount", -1))
		var shown := arrays.duplicate()
		if shown[Mesh.ARRAY_INDEX] == null and (start > 0 or count >= 0):
			var end: int = (shown[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() if count < 0 else mini((shown[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), start + count)
			for a in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR]:
				if shown[a] != null:
					shown[a] = shown[a].slice(start, end)
		var mesh := ArrayMesh.new()
		if not (shown[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			mesh.add_surface_from_arrays(primitive, shown, [], {}, custom_flags)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		var mat: Material = materials[int(n.mesh.material)]
		if String(n.name) == "canopy-wing" and custom_flags != 0 and mat is ShaderMaterial:
			mat = _over_shapes(_with_define(mat, "CANOPY_FOLD"))
		var special := _special_material(String(n.name))
		mi.material_override = special if special else mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if n.mesh.get("castShadow", false) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if int(n.renderOrder) != 0:
			mi.sorting_offset = float(n.renderOrder) * ORDER
		# Reshaped meshes grow past their first bounds (a canopy unrolling).
		mi.extra_cull_margin = 8.0
		if special:
			# Full-screen or world-space quads the live code never culls.
			mi.custom_aabb = AABB(Vector3(-2000, -2000, -2000), Vector3(4000, 4000, 4000))
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.name = String(n.name) if n.name != "" else "part%d" % i
		var kind: Dictionary = desc.materials[int(n.mesh.material)]
		# (Live turns a canopy's fabric see-through as it lands: drop.ts startCollapse.)
		var fading: Shader = null
		if special == null and (bool(kind.transparent) or String(n.name) == "canopy-wing") and not String(kind.type) in ["MeshBasicMaterial", "LineBasicMaterial"] and mat is ShaderMaterial:
			fading = _fading((mat as ShaderMaterial).shader)
		out.append({"node": mi, "arrays": arrays, "primitive": primitive, "draw_start": start, "draw_count": count, "custom_flags": custom_flags, "fading": fading})
	return out

## A live particle field (weather.ts, hazards.ts; tools/sim/view.ts marks them): one MultiMesh
## instance per particle, placed each frame by SceneMirror. Points are camera-facing quads the size
## three draws a size-attenuated point (size x half the drawing height / depth pixels: a view-space
## side of size / P[1][1]), with the live dot texture's radial gradient; streaks are 1 px lines
## (WebGL lines); mist is a flat patch with the same dot.
static func _particles(n: Dictionary, m: Dictionary) -> MultiMeshInstance3D:
	var p: Dictionary = n.particles
	var kind := String(p.kind)
	var mesh: Mesh
	if kind == "emote":
		return _emote_points(n, m)
	if kind == "streaks":
		var line := ArrayMesh.new()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3(0, 1, 0)])
		line.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
		mesh = line
	elif kind == "mist":
		var plane := PlaneMesh.new()
		plane.size = Vector2(1, 1)
		mesh = plane
	else:
		var quad := QuadMesh.new()
		quad.size = Vector2(1, 1)
		mesh = quad
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	# SceneMirror's instance layout carries custom data too (20 floats).
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = int(p.capacity)
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	var additive := bool(m.additive)
	var key := "particles:%s:%s" % [kind, "add" if additive else "mix"]
	var shader: Shader = _shaders.get(key)
	if shader == null:
		shader = ShaderBank.make(_particle_code(kind, additive))
		_shaders[key] = shader
	var mat := ShaderMaterial.new()
	mat.shader = shader
	var c: Array = m.color
	mat.set_shader_parameter("base_color", Vector3(c[0], c[1], c[2]))
	mat.set_shader_parameter("opacity", float(m.opacity))
	mat.set_shader_parameter("size", float(m.get("size", 1.0)))
	var dot: Array = p.get("dot", [1.0, 0.7, 0.55])
	mat.set_shader_parameter("dot_shape", Vector3(float(dot[0]), float(dot[1]), float(dot[2])))
	mat.set_shader_parameter("textured", bool(p.get("textured", true)))
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The field wraps around the camera's focus: never culled (the live code sizes its bounds to it).
	node.custom_aabb = AABB(Vector3(-2000, -2000, -2000), Vector3(4000, 4000, 4000))
	if int(n.renderOrder) != 0:
		node.sorting_offset = float(n.renderOrder) * ORDER
	node.name = String(n.name) if n.name != "" else "particles"
	return node

static func _particle_code(kind: String, additive: bool) -> String:
	var vertex := ""
	if kind == "points":
		vertex = """
void vertex() {
	vec3 center = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float side = size / PROJECTION_MATRIX[1][1];
	POSITION = PROJECTION_MATRIX * vec4(center + vec3(VERTEX.xy * side, 0.0), 1.0);
}"""
	var dot := "" if kind == "streaks" else """
	if (textured) {
		// The live dot texture (a canvas radial gradient): alpha dot_shape.x at the centre, .y at .z
		// of the radius, 0 at the rim.
		float r = min(1.0, length(UV - vec2(0.5)) * 2.0);
		vec3 d = dot_shape;
		a *= r < d.z ? mix(d.x, d.y, r / d.z) : mix(d.y, 0.0, (r - d.z) / (1.0 - d.z));
	}"""
	return """shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled, depth_draw_never, fog_disabled, blend_premul_alpha;
#include "res://shaders/display_blend.gdshaderinc"
uniform vec3 base_color = vec3(1.0);
uniform float opacity = 1.0;
uniform float size = 1.0;
uniform vec3 dot_shape = vec3(1.0, 0.7, 0.55);
uniform bool textured = true;
%s
void fragment() {
	float a = opacity * COLOR.a;%s
	vec4 land = %s(fx_display(base_color * COLOR.rgb), clamp(a, 0.0, 1.0));
	ALBEDO = land.rgb;
	ALPHA = land.a;
	PREMUL_ALPHA_FACTOR = 1.0;
}
""" % [vertex, dot, "fx_add" if additive else "fx_over"]

## Live ShaderMaterials with a Godot port, by the name view.ts gives their mesh (diveFx.ts).
static func _special_material(name: String) -> ShaderMaterial:
	match name:
		"dive-quads":
			var q := ShaderMaterial.new()
			q.shader = load("res://shaders/dive_quads.gdshader")
			q.render_priority = 10
			return q
		"dive-veil", "dive-haze":
			var veil := name == "dive-veil"
			var shader := ShaderBank.make(_air_code(veil))
			var m := ShaderMaterial.new()
			m.shader = shader
			# airMaterial(depthTest, floor, inner, outer)
			m.set_shader_parameter("floor_value", 1.0 if veil else 0.62)
			m.set_shader_parameter("inner", Color("ffffff") if veil else Color("f4f9ff"))
			m.set_shader_parameter("outer", Color("e6f2fd") if veil else Color("cfe6fb"))
			m.render_priority = 12 if veil else 8
			return m
	return null

## diveFx.ts AIR_VERTEX/AIR_FRAGMENT: a full-screen quad, white at the edges and thin in the middle
## (where the diver is). The haze sits `reach` along the line of sight (behind the diver, in front
## of the island); the veil covers everything.
static func _air_code(veil: bool) -> String:
	return """shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled%s;
uniform vec3 inner : source_color;
uniform vec3 outer : source_color;
uniform float floor_value = 1.0;
uniform float strength = 0.0;
uniform float reach = 10.0;
varying vec2 ndc;
void vertex() {
	ndc = VERTEX.xy;
	vec4 c = PROJECTION_MATRIX * vec4(0.0, 0.0, -reach, 1.0);
	POSITION = vec4(VERTEX.xy * c.w, c.z, c.w);
}
void fragment() {
	vec2 offset = ndc;
	offset.x *= VIEWPORT_SIZE.x / VIEWPORT_SIZE.y;
	float edge = smoothstep(0.1, 0.72, length(offset) * 0.5);
	ALBEDO = mix(inner, outer, edge);
	ALPHA = clamp(strength * mix(floor_value, 1.0, edge), 0.0, 1.0);
}
""" % [", depth_test_disabled" if veil else ""]


# --- Dance effects (live rendering/effects/emoteFx.ts; tools/sim/emoteFx.ts tags them) ---------------

static var _emote_atlas: ImageTexture

## emoteAtlas(): four 32 px greyscale shapes in a row (soft dot, four-point star, puff, flame); red is
## brightness, alpha coverage. Made the same way here: no image files.
static func emote_atlas() -> ImageTexture:
	if _emote_atlas:
		return _emote_atlas
	const SIZE := 32
	const CELLS := 4
	var width := SIZE * CELLS
	var data := PackedByteArray()
	data.resize(width * SIZE * 4)
	for cell in CELLS:
		for y in SIZE:
			for x in SIZE:
				var u := (x + 0.5) / SIZE - 0.5
				var v := (y + 0.5) / SIZE - 0.5
				var d := Vector2(u, v).length() * 2.0
				var a: float
				var lum := 1.0
				if cell == 0:
					a = pow(maxf(0.0, 1.0 - d), 2.0)
				elif cell == 1:
					var ray := maxf(maxf(0.0, 1.0 - absf(u) * 14.0) * maxf(0.0, 1.0 - absf(v) * 2.0), maxf(0.0, 1.0 - absf(v) * 14.0) * maxf(0.0, 1.0 - absf(u) * 2.0))
					a = minf(1.0, ray + pow(maxf(0.0, 1.0 - d * 2.2), 1.5))
				elif cell == 2:
					var wobble := 0.08 * sin(atan2(v, u) * 5.0)
					a = pow(maxf(0.0, 1.0 - (d + wobble) * 1.05), 1.2)
					lum = 0.85 + 0.15 * (1.0 - d)
				else:
					var ty := v + 0.18
					var w := 0.32 * maxf(0.0, 1.0 - maxf(0.0, -ty) * 2.2)
					a = pow(maxf(0.0, 1.0 - Vector2(u / maxf(0.05, w), ty * 2.4).length()), 1.1)
				var at := (y * width + cell * SIZE + x) * 4
				var l := roundi(255.0 * lum)
				data[at] = l
				data[at + 1] = l
				data[at + 2] = l
				data[at + 3] = roundi(255.0 * minf(1.0, a))
	# Row 0 of three's DataTexture is v = 0, as row 0 of this image: the shader samples (1 - UV.y) as live does.
	_emote_atlas = ImageTexture.create_from_image(Image.create_from_data(width, SIZE, false, Image.FORMAT_RGBA8, data))
	return _emote_atlas

static var _coin_material: ShaderMaterial

static func _smooth(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

static func _gray_texture(width: int, height: int, value: Callable, mipmaps: bool) -> ImageTexture:
	var data := PackedByteArray()
	data.resize(width * height * 4)
	for y in height:
		for x in width:
			var at := (y * width + x) * 4
			var v := roundi(255.0 * clampf(value.call(x, y), 0.0, 1.0))
			data[at] = v
			data[at + 1] = v
			data[at + 2] = v
			data[at + 3] = 255
	var image := Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, data)
	if mipmaps:
		image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

## The dance coins (emoteFx.ts CoinBatch): MeshMatcapMaterial over goldTextures(), made from the same formulas:
## the metal ball (matcap), the face (caps: groove, lip, dome) and the reeded edge (the side). Rows as three's
## DataTextures (row 0 = v 0), so the cylinder's own UVs and the matcap's uv sample them unflipped.
static func emote_coin_material() -> ShaderMaterial:
	if _coin_material:
		return _coin_material
	const SIZE := 64
	var light := Vector3(-0.45, 0.62, 0.64).normalized()
	var shine := Vector3(-0.32, 0.5, 0.8).normalized()
	var deep := [0.78, 0.5, 0.08]
	var mid := [0.96, 0.66, 0.1]
	var bright := [1.0, 0.85, 0.28]
	var shine_c := [1.0, 0.91, 0.52]
	var data := PackedByteArray()
	data.resize(SIZE * SIZE * 4)
	for y in SIZE:
		for x in SIZE:
			var nx := ((x + 0.5) / SIZE) * 2.0 - 1.0
			var ny := ((y + 0.5) / SIZE) * 2.0 - 1.0
			var r := Vector2(nx, ny).length()
			if r > 1.0:
				nx /= r
				ny /= r
			var nz := sqrt(maxf(0.0, 1.0 - nx * nx - ny * ny))
			var diffuse := maxf(0.0, nx * light.x + ny * light.y + nz * light.z)
			var lift := _smooth(0.0, 0.6, diffuse)
			var top := _smooth(0.55, 0.97, diffuse)
			var horizon := 0.15 * exp(-pow((ny + 0.12) / 0.14, 2.0))
			var bounce := 0.3 * _smooth(-0.55, -0.95, ny)
			var spec := 0.8 * _smooth(0.975, 0.998, nx * shine.x + ny * shine.y + nz * shine.z)
			var rim := 1.0 - 0.18 * _smooth(0.35, 0.02, nz)
			var at := (y * SIZE + x) * 4
			for c in 3:
				var v: float = deep[c] + (mid[c] - deep[c]) * lift
				v += (bright[c] - v) * top
				v *= 1.0 - horizon
				v += bounce * mid[c]
				v = v * rim
				v += (shine_c[c] - v) * spec
				data[at + c] = roundi(255.0 * clampf(v, 0.0, 1.0))
			data[at + 3] = 255
	var matcap := ImageTexture.create_from_image(Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, data))
	var face := _gray_texture(SIZE, SIZE, func(x: int, y: int) -> float:
		var d := Vector2((x + 0.5) / SIZE - 0.5, (y + 0.5) / SIZE - 0.5).length() * 2.0
		var groove := 1.0 - 0.44 * maxf(0.0, 1.0 - absf(d - 0.74) / 0.06)
		var lip := 1.0 + 0.08 * maxf(0.0, 1.0 - absf(d - 0.86) / 0.06)
		var dome := 1.0 - 0.16 * _smooth(0.1, 0.7, d)
		return minf(1.0, 0.97 * groove * lip * dome), true)
	var edge := _gray_texture(256, 4, func(x: int, _y: int) -> float:
		return 0.74 if sin(((x + 0.5) / 256.0) * PI * 2.0 * 48.0) > 0.0 else 0.48, true)
	var shader := ShaderBank.make("""shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
#include "res://shaders/display_blend.gdshaderinc"
// three's MeshMatcapMaterial: map (sRGB) times the matcap (sRGB) at the view-space normal, tone mapped with the scene
// (on a menu's display-colour stage, FX_STAGE: tone mapped here, the stage's picture is shown as it is).
uniform sampler2D matcap : source_color, filter_linear, repeat_disable;
uniform sampler2D face_map : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D edge_map : source_color, filter_linear_mipmap, repeat_enable;
// (Set by the mirror on every instanced mesh; unused here.)
uniform vec3 base_color = vec3(1.0);
uniform float opacity = 1.0;
varying float v_cap;
void vertex() {
	// The cylinder's caps (groups 1, 2: the face) point along its own y; its side (group 0: the edge) does not.
	v_cap = abs(NORMAL.y);
}
void fragment() {
	vec3 view_dir = normalize(VIEW);
	vec3 x = normalize(vec3(view_dir.z, 0.0, -view_dir.x));
	vec3 y = cross(view_dir, x);
	vec2 uv = vec2(dot(x, NORMAL), dot(y, NORMAL)) * 0.495 + 0.5;
	vec3 surface = v_cap > 0.5 ? texture(face_map, UV).rgb : texture(edge_map, UV).rgb;
#ifdef FX_STAGE
	ALBEDO = fx_display(surface * texture(matcap, uv).rgb);
#else
	ALBEDO = surface * texture(matcap, uv).rgb;
#endif
}
""")
	_coin_material = ShaderMaterial.new()
	_coin_material.shader = shader
	_coin_material.set_shader_parameter("matcap", matcap)
	_coin_material.set_shader_parameter("face_map", face)
	_coin_material.set_shader_parameter("edge_map", edge)
	return _coin_material

## A point batch: one camera-facing quad per point, `size` metres across (custom.y; live's gl_PointSize
## = size * uScale / depth is exactly that), its tint in the colour, its atlas cell in custom.x.
static func _emote_points(n: Dictionary, m: Dictionary) -> MultiMeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = int(n.particles.capacity)
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	var additive := bool(m.additive)
	var key := "emote-points:%s" % ("add" if additive else "mix")
	var shader: Shader = _shaders.get(key)
	if shader == null:
		shader = ShaderBank.make("""shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled, depth_draw_never, fog_disabled, blend_premul_alpha;
#include "res://shaders/display_blend.gdshaderinc"
// (Set by the mirror for every particle field; unused here.)
uniform vec3 base_color = vec3(1.0);
uniform float opacity = 1.0;
uniform float size = 1.0;
uniform sampler2D atlas : filter_linear, repeat_disable;
// The lobby's stage only (lobby_view.gd _refresh_under, on these materials): a picture of what lies behind, in
// display colours; the points blend over that rather than over fx_under, one patch of ground's colour (the
// hands rise against trees and sky).
uniform sampler2D under_map : filter_linear, repeat_disable;
uniform float under_mapped = 0.0;
varying float v_cell;
void vertex() {
	vec3 center = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(center + vec3(VERTEX.xy * INSTANCE_CUSTOM.y, 0.0), 1.0);
	v_cell = INSTANCE_CUSTOM.x;
}
void fragment() {
	// emoteFx.ts POINT_FRAGMENT: the shape's brightness tints, its coverage times the tint's alpha. Its
	// ShaderMaterial has no tonemapping_fragment, only colorspace_fragment: sRGB, never tone mapped
	// (tone mapping bleached the bright flames toward white).
	vec4 t = texture(atlas, vec2((v_cell + UV.x) / 4.0, 1.0 - UV.y));
	float a = t.a * COLOR.a;
	if (a < 0.01) discard;
	vec3 under = under_mapped > 0.5 ? clamp(textureLod(under_map, SCREEN_UV, 0.0).rgb, vec3(0.03), vec3(0.97)) : fx_under;
	vec4 land = %s(fx_encode(COLOR.rgb * t.r), clamp(a, 0.0, 1.0), under);
	ALBEDO = land.rgb;
	ALPHA = land.a;
	PREMUL_ALPHA_FACTOR = 1.0;
}
""" % ("fx_add_on" if additive else "fx_over_on"))
		_shaders[key] = shader
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("atlas", emote_atlas())
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(-2000, -2000, -2000), Vector3(4000, 4000, 4000))
	if int(n.renderOrder) != 0:
		node.sorting_offset = float(n.renderOrder) * ORDER
	node.name = String(n.name) if n.name != "" else "emote-points"
	return node

## A ground batch (GroundBatch): flat marks, each in its colour (instance colour) at its opacity (the
## colour's alpha), shaped by live's radial profiles (the ring's or the aura's disc: radialTexture), normal
## alpha. Made procedurally from the same formulas as live's 64 px textures.
static func _emote_ground(ring: bool) -> ShaderMaterial:
	var key := "emote-ground:%s" % ("ring" if ring else "aura")
	var shader: Shader = _shaders.get(key)
	if shader == null:
		var profile := "d > 1.0 ? 0.0 : pow(max(0.0, 1.0 - abs(d - 0.86) / 0.14), 1.5) + 0.15 * max(0.0, 1.0 - abs(d - 0.7) / 0.3)" if ring \
			else "d > 1.0 ? 0.0 : pow(1.0 - d, 1.6) * 0.8 + 0.25 * max(0.0, 1.0 - abs(d - 0.82) / 0.1)"
		shader = ShaderBank.make("""shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled, depth_draw_never, fog_disabled, blend_premul_alpha;
#include "res://shaders/display_blend.gdshaderinc"
uniform vec3 base_color = vec3(1.0);
uniform float opacity = 1.0;
void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float a = clamp(%s, 0.0, 1.0) * COLOR.a * opacity;
	if (a < 0.003) discard;
	vec4 land = fx_over(fx_display(base_color * COLOR.rgb), a);
	ALBEDO = land.rgb;
	ALPHA = land.a;
	PREMUL_ALPHA_FACTOR = 1.0;
}
""" % profile)
		_shaders[key] = shader
	var mat := ShaderMaterial.new()
	mat.shader = shader
	return mat
