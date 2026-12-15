# Dev (--log-hitches): where a slow frame's time went on the main thread. Every JS call (JsTimed, by name) and the
# GDScript steps that mark themselves (FrameCost.since("shop: art", t0)) add up per frame; a [hitch] line ends with
# the three biggest ("top fxStageShow 601, shop: windows 210, ..."), so each phone test explains its own stops.
class_name FrameCost
extends RefCounted

static var on := false
static var _costs := {}

## Adds the time since `t0` (Time.get_ticks_usec()) to `label` for this frame (main thread only).
static func since(label: String, t0: int) -> void:
	if on and OS.get_thread_caller_id() == OS.get_main_thread_id():
		_costs[label] = int(_costs.get(label, 0)) + Time.get_ticks_usec() - t0

## The biggest costs since the last call, and a fresh count.
static func take_top(n := 3) -> String:
	if _costs.is_empty():
		return ""
	var keys := _costs.keys()
	keys.sort_custom(func(a, b): return int(_costs[a]) > int(_costs[b]))
	var parts: PackedStringArray = []
	for k in keys.slice(0, n):
		if int(_costs[k]) >= 2000:
			parts.append("%s %.0f" % [k, _costs[k] / 1000.0])
	_costs.clear()
	return (" top " + ", ".join(parts)) if not parts.is_empty() else ""

static func clear() -> void:
	_costs.clear()
