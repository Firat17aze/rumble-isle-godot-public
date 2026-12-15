# First scene of the port: proves the match logic loads and runs inside the app (JavaScriptCore
# via JsRuntime) and shows the result. Replaced by the real game screens later.
extends Control

func _ready() -> void:
	var label := Label.new()
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 28)
	add_child(label)
	var js := JsRuntime.new()
	var source := FileAccess.get_file_as_string("res://sim/sim.js")
	if source.is_empty() or not js.eval_script(source, "sim.js"):
		label.text = "match logic failed to load\n" + js.get_last_error()
		return
	var started := Time.get_ticks_usec()
	var result := js.call_text("selfCheck", "")
	var ms := (Time.get_ticks_usec() - started) / 1000.0
	label.text = "Rumble Isle (Godot)\nmatch logic: %s\n%.0f ms" % [result if not result.is_empty() else js.get_last_error(), ms]
