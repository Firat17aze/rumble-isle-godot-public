# Draws a live three.js group that the worker animates with the live game's code (tools/sim/mirror.ts,
# e.g. the parachute drop): every mesh, line and instanced mesh is built once from its descriptor,
# then each frame copies what changed: visibility, transform, opacity and colour, instances, and the
# vertices of geometry the live code reshapes (a canopy unrolling, its lines).
class_name SceneMirror
extends Node3D

const STRIDE := 20
## Floats per node before its instances and vertices (tools/sim/mirror.ts).
const HEADER := 26
## A landed canopy's fold plan (tools/sim/canopyFold.ts FOLD_FLOATS).
const FOLD_FLOATS := 42
## materials/surfaces.ts Surface.plain.
const ROOF_SURFACE := 24.0

class Part:
	var node: GeometryInstance3D
	var material: ShaderMaterial
	var opacity := -1.0
	var color := Color(-1, -1, -1)
	## For reshaped geometry: the arrays it was built from, and its primitive.
	var arrays: Array
	var primitive := Mesh.PRIMITIVE_TRIANGLES
	var draw_start := 0
	var draw_count := -1
	## A live ShaderMaterial ported by name (ThreeImport._special_material): fed its uniforms.
	var special := false
	## A patch of roof in the island's own material: fed its opacity and colour.
	var roof := false
	## A particle field (ThreeImport._particles): its point size comes in the strength slot.
	var particles := false
	var size := -1.0
	## Extra vertex data's format (add_surface_from_arrays flags): a canopy's skin layer, a roof's surface.
	var custom_flags := 0
	## A canopy folding on the GPU (shaders/canopy_fold.gdshaderinc): its last age sent.
	var fold_age := -1.0
	## A see-through standard material (a canopy's fabric): its shader while solid and while it fades, or null.
	var solid: Shader
	var fading: Shader

var _parts: Array[Part] = []
## The island's see-through roof material (IslandView.fade_material), for the patches of roof a strike
## shows ("roof-patch", tools/sim/cover.ts).
var roof_material: ShaderMaterial
## See-through pieces blend as live's canvas does (display_blend.gdshaderinc): the match.
var on_canvas := false
## The camera's near and far planes (the live haze's depth comes in three's depth-buffer terms).
var near := 1.0
var far := 400.0
## Bytes copied this frame (perf log).
var vertices_rebuilt := 0

func add_descriptors(d: Dictionary) -> void:
	if d.is_empty():
		return
	var first := int(d.info.first)
	var built := ThreeImport.build_parts(d.info.scene, d.bytes, on_canvas)
	while _parts.size() < first + built.size():
		_parts.append(null)
	for i in built.size():
		var b: Dictionary = built[i]
		var part := Part.new()
		part.node = b.node
		part.arrays = b.get("arrays", [])
		part.primitive = b.get("primitive", Mesh.PRIMITIVE_TRIANGLES)
		part.draw_start = b.get("draw_start", 0)
		part.draw_count = b.get("draw_count", -1)
		part.custom_flags = b.get("custom_flags", 0)
		var mat: Material = part.node.material_override
		part.special = String(part.node.name).begins_with("dive-")
		part.particles = b.has("particles")
		part.roof = roof_material != null and String(part.node.name).begins_with("roof-patch")
		if part.roof:
			mat = roof_material
			# (The live pool's own vertex data: plain surface, white under the roof's colour.)
			var n := (part.arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			var kind := PackedFloat32Array()
			kind.resize(n * 4)
			var white := PackedColorArray()
			white.resize(n)
			white.fill(Color.WHITE)
			for v in n:
				kind[v * 4] = ROOF_SURFACE
				kind[v * 4 + 2] = -1.0
				kind[v * 4 + 3] = 1.0
			part.arrays[Mesh.ARRAY_CUSTOM0] = kind
			part.arrays[Mesh.ARRAY_COLOR] = white
			part.custom_flags = Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		if mat is ShaderMaterial:
			# Each part fades and tints on its own (the live code changes its material's opacity).
			part.material = mat.duplicate()
			part.node.material_override = part.material
			part.fading = b.get("fading")
			part.solid = part.material.shader
		part.node.visible = false
		add_child(part.node)
		_parts[first + i] = part

func apply(data: PackedFloat32Array) -> void:
	vertices_rebuilt = 0
	if data.is_empty():
		return
	var count := int(data[0])
	var at := 1
	for k in count:
		var id := int(data[at])
		var visible := data[at + 1] > 0.5
		var opacity := data[at + 2]
		var color := Color(data[at + 3], data[at + 4], data[at + 5])
		var b := at + 6
		var instances := int(data[at + 18])
		var vertex_count := int(data[at + 19])
		var bits := int(data[at + 20])
		var has_normals := (bits & 1) != 0
		var has_look := (bits & 2) != 0
		var draw_start := int(data[at + 21])
		var draw_count := int(data[at + 22])
		var strength := data[at + 23]
		var depth := data[at + 24]
		var fold_age := data[at + 25]
		var has_plan := (bits & 4) != 0
		at += HEADER
		var part: Part = _parts[id] if id < _parts.size() else null
		if part == null:
			at += maxi(instances, 0) * STRIDE + vertex_count * (3 + (3 if has_normals else 0) + (2 if has_look else 0)) + (FOLD_FLOATS if has_plan else 0)
			continue
		var node := part.node
		# (A kind not drawn yet stays hidden: three_import.gd marks it.)
		node.visible = visible and not node.has_meta("hidden_kind")
		if visible:
			node.transform = Transform3D(
				Vector3(data[b], data[b + 1], data[b + 2]),
				Vector3(data[b + 3], data[b + 4], data[b + 5]),
				Vector3(data[b + 6], data[b + 7], data[b + 8]),
				Vector3(data[b + 9], data[b + 10], data[b + 11]))
			if part.particles and strength != part.size and strength > 0.0:
				part.size = strength
				part.material.set_shader_parameter("size", strength)
			if part.special:
				part.material.set_shader_parameter("strength", strength)
				if depth != 0.0:
					# three: depth = (f+n)/(f-n) - 2fn/((f-n) reach)
					var fr := far
					var nr := near
					var reach := 2.0 * fr * nr / ((fr - nr) * ((fr + nr) / (fr - nr) - depth))
					part.material.set_shader_parameter("reach", reach)
			elif part.material and (opacity != part.opacity or color != part.color):
				if part.fading:
					var now := part.solid if opacity >= 0.999 else part.fading
					if part.material.shader != now:
						part.material.shader = now
				part.opacity = opacity
				part.color = color
				part.material.set_shader_parameter("fade" if part.roof else "opacity", opacity)
				part.material.set_shader_parameter("tint" if part.roof else "base_color", Vector3(color.r, color.g, color.b))
		if instances >= 0:
			var mmi := node as MultiMeshInstance3D
			var mm := mmi.multimesh
			var n := mini(instances, mm.instance_count)
			if n > 0:
				var buf := data.slice(at, at + n * STRIDE)
				buf.resize(mm.instance_count * STRIDE)
				mm.buffer = buf
			mm.visible_instance_count = n
			mmi.visible = visible and n > 0
			at += instances * STRIDE
		if vertex_count > 0:
			var positions := PackedVector3Array()
			positions.resize(vertex_count)
			for v in vertex_count:
				positions[v] = Vector3(data[at + v * 3], data[at + v * 3 + 1], data[at + v * 3 + 2])
			at += vertex_count * 3
			var normals := PackedVector3Array()
			if has_normals:
				normals.resize(vertex_count)
				for v in vertex_count:
					normals[v] = Vector3(data[at + v * 3], data[at + v * 3 + 1], data[at + v * 3 + 2])
				at += vertex_count * 3
			var colors := PackedColorArray()
			if has_look:
				colors.resize(vertex_count)
				for v in vertex_count:
					colors[v] = Color(data[at + v * 2], data[at + v * 2 + 1], 0.0, 1.0)
				at += vertex_count * 2
			_reshape(part, positions, normals, draw_start, draw_count, colors)
			vertices_rebuilt += vertex_count
		if has_plan:
			_fold_plan(part, data.slice(at, at + FOLD_FLOATS))
			at += FOLD_FLOATS
		if fold_age != part.fold_age and part.material:
			part.fold_age = fold_age
			part.material.set_shader_parameter("fold_age", fold_age)

## A landed canopy's fold, planned once at touchdown (tools/sim/canopyFold.ts planOf): the shader blends it.
func _fold_plan(part: Part, p: PackedFloat32Array) -> void:
	if part.material == null:
		return
	var m := part.material
	m.set_shader_parameter("fold_inverse", Projection(Vector4(p[0], p[1], p[2], p[3]), Vector4(p[4], p[5], p[6], p[7]),
		Vector4(p[8], p[9], p[10], p[11]), Vector4(p[12], p[13], p[14], p[15])))
	m.set_shader_parameter("fold_forward", Vector2(p[16], p[17]))
	m.set_shader_parameter("fold_pile", Vector3(p[18], p[19], p[20]))
	m.set_shader_parameter("fold_drift", Vector3(p[21], p[22], p[23]))
	m.set_shader_parameter("fold_heap", p[24])
	m.set_shader_parameter("fold_billow", Vector3(p[25], p[26], p[27]))
	m.set_shader_parameter("fold_up", Vector3(p[28], p[29], p[30]))
	m.set_shader_parameter("fold_timing", Vector4(p[31], p[32], p[33], p[34]))
	m.set_shader_parameter("fold_shape", Vector4(p[35], p[36], p[37], p[38]))
	m.set_shader_parameter("fold_half", Vector2(p[39], p[40]))

## Rebuilds a part's mesh from new vertices (the rest of its arrays kept), within its draw range.
func _reshape(part: Part, positions: PackedVector3Array, normals: PackedVector3Array, start: int, count: int, colors := PackedColorArray()) -> void:
	if part.arrays.is_empty():
		return
	var arrays := part.arrays.duplicate()
	arrays[Mesh.ARRAY_VERTEX] = positions
	if not normals.is_empty():
		arrays[Mesh.ARRAY_NORMAL] = normals
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	if arrays[Mesh.ARRAY_INDEX] == null and part.primitive == Mesh.PRIMITIVE_LINES:
		# Whole segments only (WebGL leaves an odd last vertex out; Godot refuses one).
		var shown := positions.size() - start if count < 0 else mini(positions.size() - start, count)
		if shown % 2 == 1:
			count = shown - 1
	if arrays[Mesh.ARRAY_INDEX] == null and (start > 0 or (count >= 0 and count < positions.size())):
		# Unindexed (the lines): draw only the range the live code draws.
		var end := positions.size() if count < 0 else mini(positions.size(), start + count)
		for a in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR]:
			if arrays[a] != null:
				arrays[a] = arrays[a].slice(start, end)
		if (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			part.node.visible = false
			return
	var mesh := (part.node as MeshInstance3D).mesh as ArrayMesh
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(part.primitive, arrays, [], {}, part.custom_flags)

func particle_parts() -> int:
	var n := 0
	for p in _parts:
		if p and p.particles:
			n += 1
	return n

func free_all() -> void:
	for p in _parts:
		if p and is_instance_valid(p.node):
			p.node.queue_free()
	_parts.clear()
