# Shaders the game writes as text while it runs (three.js looks, effect pieces, the chest, a few one-offs) come from
# here, so each one is also a file in res://shaders/runtime/. Godot's shader baker only builds, ahead of time and for
# the phone's GPU, the shaders that saved scenes use: tools/shader-bank.sh puts every runtime file and every
# res://shaders file on one material each in res://shaders/warmup.tscn, and the iOS export bakes them. A phone then
# never stops to compile a shader the first time something new appears.
# A text not in the bank yet still works: it is compiled on the spot (a short stall on a phone), logged as
# "[shader-bank] new", and on a dev run saved to user://shader-bank-new/ for tools/shader-bank.sh to take in.
class_name ShaderBank
extends RefCounted

const DIR := "res://shaders/runtime/"
const NEW_DIR := "user://shader-bank-new/"

static var _made := {}
static var missing := 0

## The shader for this text: the bank's file when there is one (same text, so the baked binary matches).
static func make(code: String) -> Shader:
	var key := code.md5_text()
	var known: Shader = _made.get(key)
	if known != null:
		return known
	var path := DIR + key + ".gdshader"
	var shader: Shader
	if ResourceLoader.exists(path):
		shader = load(path)
	else:
		shader = Shader.new()
		shader.code = code
		_record(key, code)
	_made[key] = shader
	return shader

static func _record(key: String, code: String) -> void:
	missing += 1
	var line := "[shader-bank] new %s (%s)" % [key, code.get_slice("\n", 1).strip_edges()]
	var tree := Engine.get_main_loop() as SceneTree
	var notes := tree.root.get_node_or_null("DevShot") if tree and OS.get_thread_caller_id() == OS.get_main_thread_id() else null
	if notes:
		notes.note(line)   # (into the phone's perf.log too)
	else:
		printerr(line)
	if OS.has_feature("template"):
		return
	DirAccess.make_dir_recursive_absolute(NEW_DIR)
	var f := FileAccess.open(NEW_DIR + key + ".gdshader", FileAccess.WRITE)
	if f:
		f.store_string(code)
