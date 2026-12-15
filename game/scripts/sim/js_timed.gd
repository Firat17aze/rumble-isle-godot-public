# Dev (--log-slow-js=MS): the JsRuntime with a stopwatch. Every call that takes longer than MS is logged with its
# function name and thread ("[js-slow] main matchCreate 812 ms"), to stderr and user://perf.log, so a phone's
# freezes can be pinned to the JavaScript call that caused them. SimBridge uses it in place of JsRuntime.
class_name JsTimed
extends RefCounted

var rt: JsRuntime
var limit_ms := 30.0

func _init(runtime: JsRuntime, limit: float) -> void:
	rt = runtime
	limit_ms = limit

func _done(name: String, t0: int) -> void:
	FrameCost.since(name, t0)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	if ms < limit_ms:
		return
	var line := "[js-slow] %s %s %.0f ms at %.2f s" % ["main" if OS.get_thread_caller_id() == OS.get_main_thread_id() else "worker", name, ms, Time.get_ticks_usec() / 1e6]
	printerr(line)
	var f := FileAccess.open("user://perf.log", FileAccess.READ_WRITE if FileAccess.file_exists("user://perf.log") else FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line(line)

func eval_script(source: String, url: String) -> bool:
	var t0 := Time.get_ticks_usec()
	var ok := rt.eval_script(source, url)
	_done("eval " + url, t0)
	return ok

func call_text(name: String, text: String) -> String:
	var t0 := Time.get_ticks_usec()
	var out := rt.call_text(name, text)
	_done(name, t0)
	return out

func call_text_bytes(name: String, text: String, bytes: PackedByteArray) -> String:
	var t0 := Time.get_ticks_usec()
	var out := rt.call_text_bytes(name, text, bytes)
	_done(name, t0)
	return out

func call_f64(name: String, input: PackedFloat64Array) -> PackedFloat64Array:
	var t0 := Time.get_ticks_usec()
	var out := rt.call_f64(name, input)
	_done(name, t0)
	return out

func collect_garbage() -> void:
	var t0 := Time.get_ticks_usec()
	rt.collect_garbage()
	_done("collect_garbage", t0)

func get_last_error() -> String:
	return rt.get_last_error()

func read_f32(name: String) -> PackedFloat32Array:
	var t0 := Time.get_ticks_usec()
	var out := rt.read_f32(name)
	_done("read " + name, t0)
	return out

func read_bytes(name: String) -> PackedByteArray:
	var t0 := Time.get_ticks_usec()
	var out := rt.read_bytes(name)
	_done("read " + name, t0)
	return out
