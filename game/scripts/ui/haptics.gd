# Vibration (live platform/haptics.ts): Settings > Game > Vibration. Which moments of a match are felt is
# decided with its events (tools/sim/haptics.ts, the frame's H_PULSE); buttons tap from here.
class_name Haptics
extends RefCounted

## Dev: --log-haptics prints each pulse (a Mac has nothing to feel).
static var _log: Variant = null

## 1 light, 2 medium, 3 heavy.
static func pulse(style: int) -> void:
	if style < 1 or not bool(GameSettings.get_value("vibrationEnabled")):
		return
	if _log == null:
		_log = "--log-haptics" in DevArgs.list()
	if _log:
		printerr("[haptics] %s at %d ms" % [["", "light", "medium", "heavy"][style], Time.get_ticks_msec()])
	NativeHaptics.impact(style)

## A light tick for a button.
static func tap() -> void:
	pulse(1)
