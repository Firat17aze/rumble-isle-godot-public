# Muzzle-flash point lights around shooters (upstream/src/rendering/systems/flashLights.ts,
# upstream/src/data/dayNight.ts DAY_NIGHT.presentation): high quality only, stronger at night.
# Fixed pool of OmniLight3D nodes freed with the match; zero per-shot allocations.
class_name FlashLights
extends Node3D

## DAY_NIGHT.presentation (upstream/src/data/dayNight.ts) and flashLights.ts VIEW_RANGE.
const POOL_SIZE := 2
const FLASH_INTENSITY := 26.0
const FLASH_RANGE := 11.0
const FLASH_SECONDS := 0.09
const FLASH_DAY_SCALE := 0.15
const VIEW_RANGE := 34.0
const FLASH_COLOR := Color("ffc77a")
const FLASH_DECAY := 2.0
const LIGHT_HEIGHT := 1.3
const AHEAD_EXTRA := 0.9
const SCATTER_MULTIPLIER := 2.5

class Flash:
	var light: OmniLight3D
	var age := FLASH_SECONDS
	var peak := 0.0

var _flashes: Array[Flash] = []
var _next := 0

func setup(count: int) -> void:
	for i in count:
		var light := OmniLight3D.new()
		light.light_color = FLASH_COLOR
		light.light_energy = 0.0
		light.omni_range = FLASH_RANGE
		light.omni_attenuation = FLASH_DECAY
		light.shadow_enabled = false
		light.visible = false
		add_child(light)
		var f := Flash.new()
		f.light = light
		f.age = FLASH_SECONDS
		_flashes.append(f)

func clear() -> void:
	for f in _flashes:
		f.age = FLASH_SECONDS
		f.peak = 0.0
		f.light.light_energy = 0.0
		f.light.visible = false

## Lights a flash for every shot near the viewer; `night` (0..1) sets how much it shows.
func handle_events(events: Array, frame: PackedFloat64Array, actor_indices: Dictionary, viewer: Vector3, night: float) -> void:
	if _flashes.is_empty():
		return
	var strength := FLASH_INTENSITY * (FLASH_DAY_SCALE + (1.0 - FLASH_DAY_SCALE) * night)
	var frame_size := frame.size()
	for event in events:
		if not (event is Dictionary) or event.get("type") != "weaponFired":
			continue
		var pos: Variant = event.get("position")
		if not (pos is Dictionary):
			continue
		var ex := float(pos.get("x", 0.0))
		var ez := float(pos.get("z", 0.0))
		if absf(ex - viewer.x) > VIEW_RANGE or absf(ez - viewer.z) > VIEW_RANGE:
			continue
		var ahead := 0.0
		var fx := 0.0
		var fz := 0.0
		var idx: int = actor_indices.get(str(event.get("actorId", "")), -1)
		if idx >= 0:
			var o := SimBridge.HEADER + idx * SimBridge.ACTOR_STRIDE
			if o + SimBridge.A_RADIUS < frame_size:
				ahead = float(frame[o + SimBridge.A_RADIUS]) + AHEAD_EXTRA
				fx = float(frame[o + SimBridge.A_FACE_X])
				fz = float(frame[o + SimBridge.A_FACE_Z])
		var f := _flashes[_next]
		_next = (_next + 1) % _flashes.size()
		f.light.position = Vector3(ex + fx * ahead, LIGHT_HEIGHT, ez + fz * ahead)
		f.age = 0.0
		f.peak = strength * (SCATTER_MULTIPLIER if str(event.get("weapon", "")) == "scatter" else 1.0)
		# Godot LIGHT_COLOR includes PI; three.js PointLight intensity does not.
		f.light.light_energy = f.peak / PI
		f.light.visible = true

func update(dt: float) -> void:
	for f in _flashes:
		if f.age >= FLASH_SECONDS:
			continue
		f.age += dt
		var t := minf(1.0, f.age / FLASH_SECONDS)
		var remain := 1.0 - t
		var intensity := f.peak * remain * remain
		f.light.light_energy = intensity / PI
		if f.age >= FLASH_SECONDS:
			f.light.visible = false
