# Plays the live game's cross-engine scripted matches through JsRuntime (JavaScriptCore inside
# Godot) and prints their digests. tools/check-golden.sh compares them with Node's (the server's engine).
extends SceneTree

func _init() -> void:
	var js := JsRuntime.new()
	var source := FileAccess.get_file_as_string("res://tests/golden.js")
	if not js.eval_script(source, "golden.js"):
		printerr("eval failed: ", js.get_last_error())
		quit(1)
		return
	var started := Time.get_ticks_msec()
	var digests := js.call_text("crossEngineDigests", "")
	if digests.is_empty():
		printerr("call failed: ", js.get_last_error())
		quit(1)
		return
	print("DIGESTS-BEGIN")
	print(digests)
	print("DIGESTS-END")
	print("seconds: ", (Time.get_ticks_msec() - started) / 1000.0)
	quit(0)
