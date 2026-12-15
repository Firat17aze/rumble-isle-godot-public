# The storm and the next safe zone, as rendering/systems/storm.ts draws them: a pale green fill and a
# white line for the next zone, a solid blue line at the storm's edge, a blue tint over everything
# outside it, and a translucent blue wall, all pulsing gently.
class_name StormView
extends Node3D

const SAFE_LINE_WIDTH := 0.5
const STORM_LINE_WIDTH := 0.7
const STORM_TINT_REACH := 420.0
const STORM_BLUE := 0x1f7bff
const RING_SEGMENTS := 256

var _safe_fill: MeshInstance3D
var _safe_ring: MeshInstance3D
var _storm_ring: MeshInstance3D
var _storm_tint: MeshInstance3D
var _storm_wall: MeshInstance3D
var _safe_radius := -1.0
var _storm_radius := -1.0

func _init() -> void:
	_safe_fill = _make(_disc(128), 0x6fe6b7, 0.055)
	_safe_ring = _make(ArrayMesh.new(), 0xffffff, 0.92)
	_storm_tint = _make(ArrayMesh.new(), STORM_BLUE, 0.2)
	_storm_ring = _make(ArrayMesh.new(), STORM_BLUE, 0.9)
	_storm_wall = _make(_cylinder(RING_SEGMENTS, 9.0), STORM_BLUE, 0.2)
	for n in [_safe_fill, _safe_ring, _storm_tint, _storm_ring, _storm_wall]:
		add_child(n)

func _make(mesh: Mesh, hex: int, opacity: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/overlay.gdshader")
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-1000, -10, -1000), Vector3(2000, 40, 2000))
	# Blended pieces go by their middle, as three sorts them (not by the middle of that roomy box).
	mi.sorting_use_aabb_center = false
	_set_color(mi, hex, opacity)
	return mi

## overlay.gdshader takes its colour from COLOR: the meshes carry white, the instance colour here.
func _set_color(mi: MeshInstance3D, hex: int, opacity: float) -> void:
	# (A Color per instance is made linear by Godot itself: converting here too made the blue far too deep.)
	var c := Color.hex((hex << 8) | 0xff)
	c.a = opacity
	mi.set_instance_shader_parameter("tint", c)

func draw(frame: PackedFloat64Array) -> void:
	var r := frame[SimBridge.H_STORM_R]
	var center := Vector3(frame[SimBridge.H_STORM_X], 0, frame[SimBridge.H_STORM_Z])
	var target := Vector3(frame[SimBridge.H_STORM_TX], 0, frame[SimBridge.H_STORM_TZ])
	var tr := frame[SimBridge.H_STORM_TR]
	var pulse := 0.39 + sin(frame[SimBridge.H_ELAPSED] * 3.2) * 0.08
	_safe_fill.position = target + Vector3(0, 0.045, 0)
	_safe_ring.position = target + Vector3(0, 0.09, 0)
	_storm_ring.position = center + Vector3(0, 0.12, 0)
	_storm_tint.position = center + Vector3(0, 0.1, 0)
	_storm_wall.position = center + Vector3(0, 4.5, 0)
	_safe_fill.scale = Vector3(tr, 1, tr)
	if absf(tr - _safe_radius) > 0.01 and tr > 0.5:
		_safe_radius = tr
		_safe_ring.mesh = _annulus(maxf(0.05, tr - SAFE_LINE_WIDTH / 2), tr + SAFE_LINE_WIDTH / 2, 192)
	var revealed := frame[SimBridge.H_STORM_TARGET_HIDDEN] < 0.5
	_safe_ring.visible = revealed and tr > 0.5 and r > tr + 0.5
	_safe_fill.visible = revealed
	if absf(r - _storm_radius) > 0.005:
		_storm_radius = r
		_storm_ring.mesh = _annulus(maxf(0.05, r - STORM_LINE_WIDTH / 2), r + STORM_LINE_WIDTH / 2, RING_SEGMENTS)
		_storm_tint.mesh = _annulus(r + STORM_LINE_WIDTH / 2, r + STORM_TINT_REACH, RING_SEGMENTS)
	_storm_wall.scale = Vector3(r, 1, r)
	_set_color(_storm_ring, STORM_BLUE, 0.7 + pulse * 0.5)
	_set_color(_storm_wall, STORM_BLUE, 0.12 + pulse * 0.2)

static func _annulus(inner: float, outer: float, segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color.WHITE)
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

static func _disc(segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color.WHITE)
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(Vector3(cos(a1), 0, sin(a1)))
		st.add_vertex(Vector3(cos(a0), 0, sin(a0)))
	return st.commit()

static func _cylinder(segments: int, height: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color.WHITE)
	var h := height / 2.0
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var p0 := Vector3(cos(a0), 0, sin(a0))
		var p1 := Vector3(cos(a1), 0, sin(a1))
		st.add_vertex(p0 + Vector3(0, -h, 0))
		st.add_vertex(p1 + Vector3(0, h, 0))
		st.add_vertex(p0 + Vector3(0, h, 0))
		st.add_vertex(p0 + Vector3(0, -h, 0))
		st.add_vertex(p1 + Vector3(0, -h, 0))
		st.add_vertex(p1 + Vector3(0, h, 0))
	return st.commit()
