# Settings > Graphics > Quality (live rendering/qualityProfiles.ts, dynamicResolution.ts, platform/thermal.ts):
#   low     no sun shadows, at most 1.8 pixels a point, fewer particles, no footstep puffs, no edge smoothing
#   medium  sun shadows, up to 2.5 pixels a point (what "auto" picks on an iPhone), drawn up to the screen's own
#           by Apple's upscaler (MetalFX). Live stops at 2: Safari's memory and speed. On an iPhone 15 (3 a point) the
#           GPU's frame is 9.9 ms at 2, 11.3 at 2.5, 12.7 at 3.
#   high    every pixel of the screen; the sun also throws the shadows of players, loot and small props, from a
#           sharper shadow map
# "Auto" spends resolution first (down to 1.4 pixels a point while frames run long, back up when they don't)
# and then drops a tier; a cooled phone gets a tier back at a match's start. A warm phone lowers the
# resolution whatever the setting (the thermal state, asked every 2 s), and auto also its frame rate.
# One state for the whole app; `version` goes up whenever what it says changes (match_view.gd re-applies).
class_name GraphicsQuality
extends RefCounted

const TIERS := {
	"low": {"min": 1.5, "max": 1.8, "shadows": false, "map": 1024},
	"medium": {"min": 1.4, "max": 2.5, "shadows": true, "map": 2048},
	"high": {"min": 1.8, "max": 3.0, "shadows": true, "map": 4096},
}
const ORDER := ["low", "medium", "high"]
const THERMAL_SCALE := [1.0, 0.9, 0.8, 0.7]
const RELAX_MS := 60000          # a cooler state has to hold this long, one level at a time
const RECOVERY_MS := 180000      # auto climbs back a tier no sooner after a step down

static var tier := "medium"
static var auto := true
## The sun's shadows as drawn: an auto step down in a match leaves them for the next one.
static var shadows := true
static var version := 0
static var pixel_ratio := 2.5

static var _floor := 1.4
static var _ceiling := 2.5
static var _lowered_at := -RECOVERY_MS
static var _last_us := 0
static var _seconds := 0.0
static var _total := 0.0
static var _samples := 0
static var _headroom := 0.0
static var _tier_samples := 0
static var _tier_total := 0.0
# The phone's heat, with hysteresis (ThermalGovernor).
static var level := 0
static var low_power := false
static var _cooler_since := -1

## At launch, and when the setting changes.
static func setting_changed() -> void:
	var chosen := str(GameSettings.get_value("graphicsQuality"))
	for arg in DevArgs.list():
		# Dev: --quality=low|medium|high|auto
		if arg.begins_with("--quality="):
			chosen = arg.substr(10)
	var was_auto := auto
	auto = not TIERS.has(chosen)
	# (Auto set again does not undo this session's step down.)
	if not auto:
		tier = chosen
	elif not was_auto:
		tier = "medium"
	shadows = TIERS[tier].shadows
	_configure(auto and was_auto)
	_pace()
	version += 1

## A match starts: a cool phone gets back a tier auto gave up (recoverAutoTier); shadows follow the tier.
static func match_started() -> void:
	if version == 0:
		setting_changed()
	if auto and tier == "low" and level == 0 and not low_power and Time.get_ticks_msec() - _lowered_at >= RECOVERY_MS:
		tier = "medium"
		_configure(true)
	shadows = TIERS[tier].shadows
	reset_timing()
	version += 1

## Pixels per point of this screen (a Mac's window counts as a 2x one).
static func _device() -> float:
	return DisplayServer.screen_get_scale() if OS.has_feature("mobile") else 2.0

static func _configure(keep: bool) -> void:
	var t: Dictionary = TIERS[tier]
	var heat: float = THERMAL_SCALE[_power()]
	var top: float = t.max * heat
	var bottom: float = minf(t.min, 1.0) if auto and level >= 2 else t.min
	for arg in DevArgs.list():
		# Dev: --pixels=N: exactly N pixels a point (what does the phone hold?)
		if arg.begins_with("--pixels="):
			top = float(arg.substr(9))
			bottom = top
	_ceiling = minf(_device(), top)
	_floor = minf(_device(), minf(bottom, top))
	pixel_ratio = clampf(pixel_ratio, _floor, _ceiling) if keep else _ceiling
	_apply_scale()
	reset_timing()

static func _apply_scale() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	root.scaling_3d_scale = minf(1.0, pixel_ratio / _device())
	root.scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_SPATIAL if _metalfx() else Viewport.SCALING_3D_MODE_BILINEAR

static var _has_metalfx := -1
## Apple's own upscaler draws the last step up to the screen's pixels (A13 and later, iOS 16).
static func _metalfx() -> bool:
	if _has_metalfx < 0:
		var rd := RenderingServer.get_rendering_device()
		_has_metalfx = 1 if rd and rd.has_feature(RenderingDevice.SUPPORTS_METALFX_SPATIAL) else 0
	for arg in DevArgs.list():
		# Dev: --upscale=metalfx|plain
		if arg.begins_with("--upscale="):
			return arg == "--upscale=metalfx" and _has_metalfx == 1
	return _has_metalfx == 1

static func _power() -> int:
	return maxi(level, 1 if low_power else 0)

## The shadow map and the sun's shadows, for a match's light.
static func apply_sun(sun: DirectionalLight3D) -> void:
	sun.shadow_enabled = shadows
	# Edges as soft as live's (three.js PCF, radius 3 of a 1024 map). Said here: Godot's own default on a
	# phone is hard edges.
	sun.shadow_blur = 2.4 if tier == "high" else 1.6
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	RenderingServer.directional_shadow_atlas_set_size(int(TIERS[tier].map), true)

# --- Frame times (auto only) ------------------------------------------------------------------------

static func reset_timing() -> void:
	_last_us = 0
	_seconds = 0.0
	_total = 0.0
	_samples = 0
	_headroom = 0.0
	_tier_samples = 0
	_tier_total = 0.0

## Once per frame of play (DynamicResolution.record, AdaptiveQualityMonitor).
static func frame() -> void:
	var now := Time.get_ticks_usec()
	var ms := (now - _last_us) / 1000.0 if _last_us > 0 else 0.0
	_last_us = now
	if auto:
		record(ms)

static func record(ms: float) -> void:
	var rate := Engine.max_fps if Engine.max_fps > 0 else 60
	var normal := ms * rate / 60.0
	# (A single long stop is something being built, not pixels: fewer of them would not help. Live counts up to 250.)
	if ms <= 0.0 or normal > 70.0:
		return
	if pixel_ratio <= _floor:
		_tier_samples += 1
		_tier_total += normal
		if _tier_samples >= 120:
			var slow := _tier_total / _tier_samples > 25.0
			_tier_samples = 0
			_tier_total = 0.0
			if slow and tier != "low":
				_lower(ORDER[ORDER.find(tier) - 1], "frames run long")
				return
	else:
		_tier_samples = 0
		_tier_total = 0.0
	_seconds += ms / 1000.0
	_total += normal
	_samples += 1
	if _seconds < 2.0:
		return
	var average := _total / _samples
	var was := pixel_ratio
	if average > 19.0:
		var fitted := pixel_ratio * sqrt(17.5 / average)
		pixel_ratio = maxf(_floor, snappedf(pixel_ratio - clampf(snappedf(pixel_ratio - fitted, 0.1), 0.1, 0.3), 0.01))
		_headroom = 0.0
	elif average <= 17.5:
		_headroom += _seconds
		if _headroom >= 8.0:
			pixel_ratio = minf(_ceiling, snappedf(pixel_ratio + 0.05, 0.01))
			_headroom = 0.0
	else:
		_headroom = 0.0
	_seconds = 0.0
	_total = 0.0
	_samples = 0
	if pixel_ratio != was:
		_apply_scale()
		_say("[quality] %.2f pixels a point (frames %.1f ms)" % [pixel_ratio, average])

## (Into the dev log too: a release build on a phone prints nowhere one can read.)
static func _say(line: String) -> void:
	var log_to := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("DevShot") if "--log-hitches" in DevArgs.list() else null
	if log_to:
		log_to.note(line)
	else:
		printerr(line)

static func _lower(to: String, why: String) -> void:
	_say("[quality] auto: %s -> %s (%s)" % [tier, to, why])
	tier = to
	_lowered_at = Time.get_ticks_msec()
	_configure(true)
	version += 1

# --- Heat -------------------------------------------------------------------------------------------

## Every 2 s (app.gd): the phone's thermal state and Low Power Mode.
static func poll() -> void:
	var now := Time.get_ticks_msec()
	var target := DeviceInfo.thermal_state()
	var saver := DeviceInfo.low_power_mode()
	if not OS.has_feature("mobile"):
		target = 0
		saver = false
	for arg in DevArgs.list():
		# Dev: --thermal=SECONDS,LEVEL[,SECONDS,LEVEL...]  --low-power
		if arg.begins_with("--thermal="):
			var v := arg.substr(10).split_floats(",")
			for i in range(0, v.size() - 1, 2):
				if now / 1000.0 >= v[i]:
					target = int(v[i + 1])
		elif arg == "--low-power":
			saver = true
	var was := [level, low_power]
	if target >= level:
		level = target
		_cooler_since = -1
	else:
		if _cooler_since < 0:
			_cooler_since = now
		if now - _cooler_since >= RELAX_MS:
			level -= 1
			_cooler_since = now if level > target else -1
	low_power = saver
	if was == [level, low_power]:
		return
	_say("[quality] thermal %d, governed %d, low power %s" % [target, level, low_power])
	if auto and level >= 3 and tier != "low":
		_lower("low", "the phone is hot")
	_configure(true)
	_pace()

## Frames a second: the player's choice; by default 60, 30 on a hot phone or in Low Power Mode.
static func frame_rate() -> int:
	var chosen := int(GameSettings.get_value("frameRate"))
	if auto and level >= 2:
		return 30
	return chosen if chosen > 0 else default_rate()

static func default_rate() -> int:
	return 30 if low_power or level >= 2 else 60

static func _pace() -> void:
	# (Not on dev runs with --fixed-fps: soaks and shots run as fast as the Mac goes.)
	if not "--fixed-fps" in OS.get_cmdline_args():
		Engine.max_fps = frame_rate()
