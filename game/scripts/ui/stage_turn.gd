# Turning a character on a stage with a finger (live rendering/characters/stageRotation.ts): a drag turns them,
# a flick carries on and slows with a swish; a touch that never moved is a tap.
class_name StageTurn
extends RefCounted

var angle := 0.0
var velocity := 0.0
var held := false
var _start := Vector2.ZERO
var _last := 0.0
var _last_at := 0
var _moved := false

func reset() -> void:
	angle = 0.0
	velocity = 0.0
	held = false

func press(p: Vector2) -> void:
	held = true
	_start = p
	_last = p.x
	_last_at = Time.get_ticks_msec()
	_moved = false
	velocity = 0.0

func move(p: Vector2) -> void:
	if not held or (not _moved and p.distance_to(_start) < 6.0):
		return
	_moved = true
	var now := Time.get_ticks_msec()
	var delta := (p.x - _last) * 0.012
	angle += delta
	velocity = clampf(delta / maxf(0.008, (now - _last_at) / 1000.0), -20.0, 20.0)
	_last = p.x
	_last_at = now

## The finger is up: how loud the swish is (0 none), or -1 for a tap.
func release() -> float:
	if not held:
		return 0.0
	held = false
	if not _moved:
		return -1.0
	if Time.get_ticks_msec() - _last_at > 100:
		velocity = 0.0
	var speed := absf(velocity)
	return minf(1.0, (speed - 3.0) / 12.0) if speed > 3.0 else 0.0

func step(dt: float) -> void:
	if held or velocity == 0.0:
		return
	var decay := exp(-7.5 * dt)
	angle += velocity * (1.0 - decay) / 7.5
	velocity *= decay
	if absf(velocity) < 0.001:
		velocity = 0.0
