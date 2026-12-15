# Dev only: `godot --path game -- --shot=/abs/path.png --shot-after=120` saves a screenshot after
# N frames and quits. Added as an autoload so it works on any scene.
# `--shots-every=S,/abs/dir`: a picture every S seconds of wall-clock time (dir/t0010.png ...),
# without quitting (real-time runs, such as online matches, whose frame rate varies). `S,dir,from,until`: only from
# `from` to `until` s; `--shots-small`: half size, JPEG (a phone's pictures, many of them: m012345.jpg).
extends Node

var _path := ""
var _after := 0
var _frames := 0
var _every_ms := 0
var _every_dir := ""
var _next_ms := 0
var _until_ms := 0
var _small := false

## Dev (--log-hitches): the engine's and scripts' errors into user://perf.log too (a release build on a phone prints
## them nowhere one can read): each different one, 200 at most.
class ErrorsToLog extends Logger:
	var _lock := Mutex.new()
	var _seen := {}
	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		var key := "%s:%d %s" % [file, line, code]
		_lock.lock()
		var first := not _seen.has(key) and _seen.size() < 200
		if first:
			_seen[key] = true
		_lock.unlock()
		if not first:
			return
		var where := ""
		for bt in script_backtraces:
			if bt.get_frame_count() > 0:
				where += " <- %s:%d %s" % [bt.get_frame_file(0), bt.get_frame_line(0), bt.get_frame_function(0)]
		var line_text := "[error] %s %s (%s %s:%d)%s" % ["SCRIPT" if error_type == 3 else "ENGINE", rationale if rationale != "" else code, function, file.get_file(), line, where]
		_lock.lock()
		var f := FileAccess.open("user://perf.log", FileAccess.READ_WRITE if FileAccess.file_exists("user://perf.log") else FileAccess.WRITE)
		if f:
			f.seek_end()
			f.store_line(line_text)
			f.close()
		_lock.unlock()
	func _log_message(_message: String, _error: bool) -> void:
		pass

func _ready() -> void:
	if "--log-hitches" in DevArgs.list():
		OS.add_logger(ErrorsToLog.new())
	for arg in DevArgs.list():
		if arg.begins_with("--shot="):
			_path = arg.substr(7)
		elif arg.begins_with("--shot-after="):
			_after = int(arg.substr(13))
		elif arg.begins_with("--shots-every="):
			var parts := arg.substr(14).split(",")
			_every_ms = int(float(parts[0]) * 1000.0)
			_every_dir = parts[1] if parts.size() > 1 else "user://"
			_next_ms = int(float(parts[2]) * 1000.0) if parts.size() > 2 else _every_ms
			_until_ms = int(float(parts[3]) * 1000.0) if parts.size() > 3 else 0
			DirAccess.make_dir_recursive_absolute(_every_dir)
		elif arg == "--shots-small":
			_small = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	if OS.get_name() == "iOS" and FileAccess.file_exists("res://dev_args.txt"):
		# (tools/ios-log.sh asks for this picture, and a devicectl copy of a file that isn't there never ends and holds up
		# every other copy: a phone test build always has one, grey unless a debug build draws it.)
		var dir := "user://../Library/Application Support/Godot/app_userdata/%s" % ProjectSettings.get_setting("application/config/name", "")
		for at in ["user://", dir]:
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(at).simplify_path())
			var to := ProjectSettings.globalize_path(at).simplify_path().path_join("phone-shot.png")
			if not FileAccess.file_exists(to):
				var grey := Image.create(64, 64, false, Image.FORMAT_RGB8)
				grey.fill(Color(0.5, 0.5, 0.5))
				grey.save_png(to)

## Debug builds on a phone: one screenshot 10 s after launch (user://phone-shot.png, pulled with
## tools/ios-log.sh), so the layout on the device can be checked without anyone looking at it.
var _phone_frames := 0

## Dev (--log-hitches): every frame that took over 34 ms (a visible stop), and every 5 s how the frames went,
## to stderr and user://perf.log (tools/ios-log.sh copies it off a phone).
var _hitches := "--log-hitches" in DevArgs.list()
var _hitch_prev := 0
var _frames_us: PackedInt32Array = []
var _frames_from := 0

## A dev line into the log (stderr and user://perf.log).
func note(line: String) -> void:
	_hitch_log(line)

func _hitch_log(line: String) -> void:
	printerr(line)
	var f := FileAccess.open("user://perf.log", FileAccess.READ_WRITE if FileAccess.file_exists("user://perf.log") else FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line(line)

## Pipelines Godot has compiled so far: at draw time (the frame waits) and the rest (in the background).
func _pipelines() -> String:
	return " pipelines draw %d, specialization %d, surface %d, mesh %d, canvas %d" % [
		Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW), Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SPECIALIZATION),
		Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE), Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_MESH),
		Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_CANVAS)]

func _hitch_frame() -> void:
	var now := Time.get_ticks_usec()
	if _hitch_prev > 0:
		var gap := now - _hitch_prev
		_frames_us.append(gap)
		if gap > 34000:
			# Where it went: scripts + physics this frame, and the main window's last measured render (CPU / GPU).
			var vp := get_viewport().get_viewport_rid()
			_hitch_log("[hitch] t %.2f s gap %.0f ms (process %.0f, physics %.0f, render cpu %.0f gpu %.0f, setup %.0f)" % [now / 1e6, gap / 1000.0,
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
				RenderingServer.viewport_get_measured_render_time_cpu(vp), RenderingServer.viewport_get_measured_render_time_gpu(vp),
				RenderingServer.get_frame_setup_time_cpu()] + _pipelines() + FrameCost.take_top() + (" UNDER THE LOADING SCREEN" if LoadingScreen.hides_all else ""))
		FrameCost.clear()
	else:
		FrameCost.on = true
		_frames_from = now
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_hitch_prev = now
	if now - _frames_from >= 5000000 and _frames_us.size() > 0:
		var sorted := _frames_us.duplicate()
		sorted.sort()
		var over20 := 0
		var over34 := 0
		var total := 0
		for g in sorted:
			total += g
			over20 += 1 if g > 20000 else 0
			over34 += 1 if g > 34000 else 0
		_hitch_log("[frames] t %.0f s: %d frames (%.1f fps), mean %.1f ms, p95 %.1f, worst %.1f, over 20 ms %d, over 34 ms %d" % [now / 1e6,
			sorted.size(), sorted.size() / ((now - _frames_from) / 1e6), total / 1000.0 / sorted.size(),
			sorted[int(sorted.size() * 0.95)] / 1000.0, sorted[-1] / 1000.0, over20, over34])
		_frames_us.clear()
		_frames_from = now

func _process(_delta: float) -> void:
	if _hitches:
		_hitch_frame()
	if OS.has_feature("mobile") and OS.is_debug_build() and _phone_frames >= 0:
		_phone_frames += 1
		if _phone_frames >= 600:
			_phone_frames = -1
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("user://phone-shot.png")
	if _every_ms > 0 and _until_ms > 0 and _next_ms > _until_ms:
		_every_ms = 0
	if _every_ms > 0 and Time.get_ticks_msec() >= _next_ms:
		# (whole seconds in the name; under a second apart, milliseconds: m012345.png)
		var name := "%s/t%04d.png" % [_every_dir, _next_ms / 1000] if _every_ms >= 1000 else "%s/m%06d.png" % [_every_dir, _next_ms]
		_next_ms += _every_ms
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		if _small:
			img.resize(img.get_width() / 2, img.get_height() / 2)
			img.save_jpg(name.get_basename() + ".jpg", 0.85)
		else:
			img.save_png(name)
	if _path == "":
		return
	_frames += 1
	if _frames >= _after:
		var path := _path
		_path = ""
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(path)
		print("shot saved ", path)
		get_tree().quit()
