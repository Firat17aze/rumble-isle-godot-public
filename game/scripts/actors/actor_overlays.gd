# Contact shadows, colour rings and health bars under/over every actor, four instance batches as in
# the web game (rendering/systems/actorOverlays.ts, actorMesh.ts): sizes, colours and opacities copied.
class_name ActorOverlays
extends Node3D

## Where the local player's health bar was last drawn (the "You" tag sits 0.52 above it), or null.
var player_bar_at: Variant = null
## Actor index -> where their health bar was drawn, for you and your teammates (their name tags).
var friend_bars := {}

const SHADOW_COLOR := 0x0c1112
const BAR_BACK := 0x081015
const BAR_FRIEND := 0x6fe6b7
const BAR_DOWNED := 0xffa23a
const BAR_ENEMY := 0xff6673
## Health bars of the squad (you and teammates): wider and thicker.
const SQUAD_BAR := Vector2(1.4, 1.6)

var _batches: Array[MultiMeshInstance3D] = []
## reviveRing.ts: the ring under everyone who is down (one instance each).
var _revive: MultiMeshInstance3D

func _init() -> void:
	var circle := _disc(1.0, 32)
	var ring_mesh := _ring(0.8, 0.92, 36)
	var back := QuadMesh.new()
	back.size = Vector2(1.2, 0.13)
	var fill := QuadMesh.new()
	fill.size = Vector2(1.0, 0.08)
	var meshes: Array[Mesh] = [circle, ring_mesh, back, fill]
	for i in 4:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = i == 1
		mm.mesh = meshes[i]
		mm.instance_count = 64
		mm.visible_instance_count = 0
		var inst := MultiMeshInstance3D.new()
		inst.multimesh = mm
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/actor_overlay.gdshader")
		mat.set_shader_parameter("ring", i == 1)
		mat.render_priority = 0 if i < 2 else i   # fills after their backings
		inst.material_override = mat
		# Overlays move every frame across the whole map: never culled as one box.
		inst.custom_aabb = AABB(Vector3(-1000, -50, -1000), Vector3(2000, 200, 2000))
		# The colour ring over the shadow disc (both sort by this node's place).
		inst.sorting_use_aabb_center = false
		inst.sorting_offset = 0.05 if i == 1 else 0.0
		add_child(inst)
		_batches.append(inst)
	var quad := PlaneMesh.new()
	quad.size = Vector2(3.8, 3.8)
	var rm := MultiMesh.new()
	rm.transform_format = MultiMesh.TRANSFORM_3D
	rm.use_custom_data = true
	rm.mesh = quad
	rm.instance_count = 16
	rm.visible_instance_count = 0
	_revive = MultiMeshInstance3D.new()
	_revive.multimesh = rm
	_revive.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rmat := ShaderMaterial.new()
	rmat.shader = preload("res://shaders/revive_ring.gdshader")
	# RENDER_ORDER 6: above the ground decals and the actor's shadow and ring.
	rmat.render_priority = 1
	_revive.material_override = rmat
	_revive.custom_aabb = AABB(Vector3(-1000, -50, -1000), Vector3(2000, 200, 2000))
	add_child(_revive)

static func _lin(hex: int, alpha: float) -> Color:
	var c := Color.hex((hex << 8) | 0xff).srgb_to_linear()
	c.a = alpha
	return c

## actors: per actor {pos: Vector3 (root), scale, height, player, friendly, downed, ratio, ring_color, alive, visible}
func draw(actors: Array, camera_basis: Basis, time := 0.0) -> void:
	var counts := [0, 0, 0, 0]
	var rings := 0
	friend_bars.clear()
	for ai in actors.size():
		var a: Dictionary = actors[ai]
		if not a.visible:
			continue
		var s: float = a.scale
		var pos: Vector3 = a.pos
		if a.get("grounded", pos.y <= 0.05):
			pos.y = minf(pos.y, 0.0) if a.has("grounded") else pos.y
			var shadow_scale := (0.98 if a.player else 0.92) * s
			_add(0, counts, Transform3D(Basis.from_scale(Vector3(shadow_scale, 1, shadow_scale)), pos + Vector3(0, 0.02 * s, 0)), _lin(SHADOW_COLOR, 0.28 if a.player else 0.24))
			var rc := _lin(a.ring_color, 0.72 if a.player else 0.5)
			_add(1, counts, Transform3D(Basis.from_scale(Vector3(s, 1, s)), pos + Vector3(0, 0.035 * s, 0)), rc,
				Color(0.84 / 0.8, 0.98 / 0.92, 0, 0) if a.player else Color(1, 1, 0, 0))
			pos = a.pos
		var revive: float = a.get("revive", -1.0)
		if revive >= 0.0 and rings < _revive.multimesh.instance_count:
			# updateReviveRing: waiting, the whole ring breathes; filling, it holds and the glow pulses.
			var filling := revive > 0.0
			var breath := 1.0 if filling else 1.0 + 0.07 * (0.5 + 0.5 * sin(time * 4.0))
			var glow := 1.0 + 0.08 * (0.5 + 0.5 * sin(time * 10.0)) if filling else 1.0
			_revive.multimesh.set_instance_transform(rings, Transform3D(Basis.IDENTITY, Vector3(pos.x, pos.y + 0.05, pos.z)))
			_revive.multimesh.set_instance_custom_data(rings, Color(revive, breath, glow, 0))
			rings += 1
		if a.get("skydive", false):
			continue
		var squad := Vector2(SQUAD_BAR.x, SQUAD_BAR.y) if a.friendly else Vector2.ONE
		var bar_at := pos + Vector3(0, (a.height + 0.55) * s, 0)
		if a.player:
			player_bar_at = bar_at
		if a.friendly:
			friend_bars[ai] = bar_at
		var bb := Basis(camera_basis.x * s * squad.x, camera_basis.y * s * squad.y, camera_basis.z * s)
		_add(2, counts, Transform3D(bb, bar_at), _lin(BAR_BACK, 0.72))
		var ratio := clampf(a.ratio, 0.0, 1.0)
		if ratio > 0.0:
			var fb := Basis(camera_basis.x * s * squad.x * ratio, camera_basis.y * s * squad.y, camera_basis.z * s)
			var fill_at := bar_at + camera_basis.x * (-0.5 * (1.0 - ratio) * s * squad.x) + camera_basis.z * 0.002 * s
			var color := (BAR_DOWNED if a.downed else BAR_FRIEND) if a.friendly else BAR_ENEMY
			_add(3, counts, Transform3D(fb, fill_at), _lin(color, 0.95))
	for i in 4:
		_batches[i].multimesh.visible_instance_count = counts[i]
	_revive.multimesh.visible_instance_count = rings

func _add(batch: int, counts: Array, xf: Transform3D, color: Color, custom := Color(1, 1, 0, 0)) -> void:
	var mm := _batches[batch].multimesh
	var n: int = counts[batch]
	if n >= mm.instance_count:
		return
	mm.set_instance_transform(n, xf)
	mm.set_instance_color(n, color)
	if mm.use_custom_data:
		mm.set_instance_custom_data(n, custom)
	counts[batch] = n + 1

static func _disc(radius: float, segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(Vector3(cos(a1), 0, sin(a1)) * radius)
		st.add_vertex(Vector3(cos(a0), 0, sin(a0)) * radius)
	return st.commit()

static func _ring(inner: float, outer: float, segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		st.add_vertex(d0 * inner)
		st.add_vertex(d1 * outer)
		st.add_vertex(d0 * outer)
		st.add_vertex(d0 * inner)
		st.add_vertex(d1 * inner)
		st.add_vertex(d1 * outer)
	return st.commit()
