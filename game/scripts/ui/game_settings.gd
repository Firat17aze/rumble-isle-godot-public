# The player's settings (the live DEFAULT_SETTINGS, data/progression.ts), saved on the device as
# soon as one changes: there is no Save button (settings.ts). user://settings.json.
class_name GameSettings
extends RefCounted

const PATH := "user://settings.json"

static var values := {}

static func defaults() -> Dictionary:
	return {
		"aimSensitivity": 1.0,
		"sfxVolume": 1.0,
		"musicVolume": 1.0,
		"vibrationEnabled": true,
		"reducedMotion": false,
		# Live DEFAULT_SETTINGS.notifications (data/progression.ts): off until allowed.
		"notifications": false,
		# "": not chosen, the phone's own (Words.preferred).
		"language": "",
		"graphicsQuality": "auto",
		# 0: not chosen, the device's own default (GraphicsQuality.default_rate).
		"frameRate": 0,
		"moveStick": "fixed",
		"aimStick": "fixed",
		# Edit button layout (data/controls.ts): size, the sticks' opacity, the moved controls.
		"controlSize": 1.0,
		"stickOpacity": 0.5,
		"controlLayout": {},
	}

## controls.ts CONTROL_LIMITS, and clampSpot: a control's centre never goes past the edges.
const CONTROL_LIMITS := {"controlSize": [0.8, 1.3, 0.05], "stickOpacity": [0.3, 1.0, 0.05]}

static func clamp_spot(at: Vector2) -> Dictionary:
	return {"x": snappedf(clampf(at.x, 0.02, 0.98), 0.001), "y": snappedf(clampf(at.y, 0.02, 0.98), 0.001)}

## A saved layout as the game takes it: known controls only, each on the screen (saveSchema.ts).
static func _clean_layout(v: Variant) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for id in HudLayout.CONTROL_IDS:
			var spot: Variant = v.get(id)
			if spot is Dictionary and (spot.get("x") is float or spot.get("x") is int) and (spot.get("y") is float or spot.get("y") is int):
				out[id] = clamp_spot(Vector2(float(spot.x), float(spot.y)))
	return out

static func load_saved() -> void:
	values = defaults()
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		for k in parsed:
			if values.has(k):
				values[k] = parsed[k]
	# (JSON numbers come back as 60.0; the popup compares the choice itself.)
	values.frameRate = int(values.frameRate) if int(values.frameRate) in [30, 60] else 0
	values.notifications = bool(values.notifications)
	values.controlLayout = _clean_layout(values.controlLayout)
	for k in CONTROL_LIMITS:
		var lim: Array = CONTROL_LIMITS[k]
		values[k] = clampf(float(values[k]), lim[0], lim[1]) if values[k] is float or values[k] is int else defaults()[k]

static func save() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(values))

static func get_value(key: String) -> Variant:
	if values.is_empty():
		load_saved()
	return values.get(key)

## What the game's code applies (sim.settings_apply).
static func for_sim() -> Dictionary:
	if values.is_empty():
		load_saved()
	return {"musicVolume": values.musicVolume, "sfxVolume": values.sfxVolume, "reducedMotion": values.reducedMotion,
		"aimSensitivity": values.aimSensitivity, "moveStick": values.moveStick, "aimStick": values.aimStick, "tier": GraphicsQuality.tier}

## What Godot applies itself: the frame rate (30 saves battery) and the graphics quality.
static func apply_engine() -> void:
	GraphicsQuality.setting_changed()
