# Dev (--log-slow-js=MS also turns this on): Lap.mark("lobby: meshes") logs how long since the last mark when it was
# over MS, so the long one-off steps (building the beach, a match, a screen) can be found on a phone.
class_name Lap
extends RefCounted

static var _on := -1.0
static var _last := 0

static func mark(label: String) -> void:
	if _on < 0.0:
		_on = 0.0
		for arg in DevArgs.list():
			if arg.begins_with("--log-slow-js="):
				_on = float(arg.substr(14))
	if _on == 0.0:
		return
	var now := Time.get_ticks_usec()
	var ms := (now - _last) / 1000.0
	_last = now
	if ms >= _on and OS.get_thread_caller_id() == OS.get_main_thread_id():
		var line := "[lap] %s %.0f ms at %.2f s" % [label, ms, now / 1e6]
		printerr(line)
		var f := FileAccess.open("user://perf.log", FileAccess.READ_WRITE if FileAccess.file_exists("user://perf.log") else FileAccess.WRITE)
		if f:
			f.seek_end()
			f.store_line(line)

## Starts a new lap without logging (before a step whose time alone should count).
static func reset() -> void:
	_last = Time.get_ticks_usec()
