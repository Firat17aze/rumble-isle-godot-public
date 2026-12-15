# The match camera, same framing as the web game (src/data/camera.ts, rendering/systems/camera.ts):
# 58 degree pitch, a fixed distance, and a horizontal field of view kept the same on every screen.
class_name MatchCamera
extends Camera3D

const ELEVATION_DEG := 58.0
const REFERENCE_VIEW_HEIGHT := 47.0
const REFERENCE_VERTICAL_FOV := 32.0
const REFERENCE_ASPECT := 16.0 / 9.0
const ISLAND_ZOOM := 1.46
const FOLLOW_SPEED := 14.0

var focus := Vector3.ZERO
## Extra zoom for close-up reference shots (dev --zoom=); 1 in play.
var extra_zoom := 1.0
var _distance := REFERENCE_VIEW_HEIGHT / 2.0 / tan(deg_to_rad(REFERENCE_VERTICAL_FOV / 2.0))

func _ready() -> void:
	keep_aspect = Camera3D.KEEP_WIDTH
	var half_h := tan(deg_to_rad(REFERENCE_VERTICAL_FOV / 2.0)) * REFERENCE_ASPECT / (ISLAND_ZOOM * extra_zoom)
	fov = rad_to_deg(2.0 * atan(half_h))
	near = 1.0
	far = 600.0

## Set by the live camera rig on the worker (tools/sim/view.ts): it films the match from then on.
var live := false

## [position 3, quaternion 4, vertical fov in degrees (zoom applied), near, far]
func apply_view(v: PackedFloat64Array) -> void:
	live = true
	keep_aspect = Camera3D.KEEP_HEIGHT
	position = Vector3(v[0], v[1], v[2])
	quaternion = Quaternion(v[3], v[4], v[5], v[6]).normalized()
	fov = v[7]
	near = v[8]
	far = v[9]
	# The ground point the camera looks at (shadows, posing and loot are kept around it).
	var forward := -global_transform.basis.z
	if forward.y < -0.0001:
		focus = position + forward * (-position.y / forward.y)

func snap_to(target: Vector3) -> void:
	focus = target
	_place()

func follow(target: Vector3, delta: float) -> void:
	focus = focus.lerp(target, 1.0 - exp(-FOLLOW_SPEED * delta))
	_place()

func _place() -> void:
	var el := deg_to_rad(ELEVATION_DEG)
	position = focus + Vector3(0, sin(el) * _distance, cos(el) * _distance)
	look_at(focus, Vector3.UP)

## The ground point (y = 0) under a screen position, or null.
func ground_point(screen: Vector2) -> Variant:
	var origin := project_ray_origin(screen)
	var dir := project_ray_normal(screen)
	if absf(dir.y) < 0.0001:
		return null
	var t := -origin.y / dir.y
	return origin + dir * t if t > 0 else null
