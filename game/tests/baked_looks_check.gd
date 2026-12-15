# Headless check: every baked look (res://baked/looks: skinned guns, a match's loot, bullets and guns without their
# magazine) comes back byte for byte as the JS exports it now
# (godot --headless --path game --script res://tests/baked_looks_check.gd). Prints BAKED LOOKS OK.
extends SceneTree

func _init() -> void:
	var sim := SimBridge.new()
	if sim.error != "":
		print("sim failed: ", sim.error)
		quit(1)
		return
	var index: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://baked/looks/index.json"))
	var bad := 0
	var n := 0
	var baked_ms := 0.0
	var js_ms := 0.0
	var keys: PackedStringArray = sim._js.call_text("matchLookKeys", "").split("\n")
	for key in keys:
		var t0 := Time.get_ticks_usec()
		var baked := BakedLooks.look(key)
		var t1 := Time.get_ticks_usec()
		var text: String = sim._js.call_text("matchLookExport", key)
		var js_bytes: PackedByteArray = sim._js.read_bytes("threeExportBytes")
		baked_ms += (t1 - t0) / 1000.0
		js_ms += (Time.get_ticks_usec() - t1) / 1000.0
		n += 1
		if baked.is_empty() or baked.bytes != js_bytes or not _same(baked.info, JSON.parse_string(text)):
			bad += 1
			print("DIFFERENT: ", key)
	print("match looks: %d checked" % n)
	for name in index.models:
		if String(name).begins_with("look~"):
			continue
		var p: PackedStringArray = String(name).split("~")
		var t0 := Time.get_ticks_usec()
		var baked := BakedLooks.weapon_skin(p[0], p[1], p[2] == "1")
		var t1 := Time.get_ticks_usec()
		var text: String = sim._js.call_text("weaponSkinModel", JSON.stringify({"weapon": p[0], "skin": p[1], "outline": p[2] == "1"}))
		var js_bytes: PackedByteArray = sim._js.read_bytes("threeExportBytes")
		var t2 := Time.get_ticks_usec()
		baked_ms += (t1 - t0) / 1000.0
		js_ms += (t2 - t1) / 1000.0
		n += 1
		if baked.is_empty() or baked.bytes != js_bytes or not _same(baked.info, JSON.parse_string(text)):
			bad += 1
			print("DIFFERENT: ", name)
	print("baked looks: %d models, %d different; baked %.1f ms each, JS %.1f ms each" % [n, bad, baked_ms / maxf(1, n), js_ms / maxf(1, n)])
	print("BAKED LOOKS OK" if bad == 0 and n > 0 else "BAKED LOOKS WRONG")
	quit(0 if bad == 0 else 1)

## Equal, but for the last digits of a number (the Mac's and the phone's sine and cosine round differently).
static func _same(a: Variant, b: Variant) -> bool:
	if a is Dictionary and b is Dictionary:
		if a.size() != b.size():
			return false
		for k in a:
			if not b.has(k) or not _same(a[k], b[k]):
				return false
		return true
	if a is Array and b is Array:
		if a.size() != b.size():
			return false
		for i in a.size():
			if not _same(a[i], b[i]):
				return false
		return true
	if (a is float or a is int) and (b is float or b is int):
		return absf(float(a) - float(b)) <= 1e-9
	return typeof(a) == typeof(b) and a == b
