# Looks exported ahead of time (tools/bake-looks.sh -> res://baked/looks/), read instead of asking the JS to build
# them: every weapon skin's gun (tools/sim/weapon_skins_bake.ts) and every look a match draws (loot, bullets, guns
# without their magazine: tools/sim/matchLooks.ts). Each cost a phone 25-280 ms of JS the first time it was shown. The pieces (geometry attributes, indices, textures) are stored once and compressed; a model's bytes
# are put back together exactly as threeExport wrote them, so ThreeImport / WeaponLibrary read them as before.
class_name BakedLooks
extends RefCounted

const DIR := "res://baked/looks/"

static var _index: Variant = null
## The match's worker and the main thread may both ask.
static var _lock := Mutex.new()

## {info, bytes} as SimBridge.weapon_skin_model gives them, or {} when it is not baked (the JS builds it then).
static func weapon_skin(weapon: String, skin: String, outline: bool) -> Dictionary:
	return _model("%s~%s~%d" % [weapon, skin, 1 if outline else 0])

## A match's look by its key (tools/sim/matchLooks.ts lootKey / projectileKey / gunKey): {info: {scene, extras, named},
## bytes} as SimBridge.look_export gives it, or {} when it is not baked.
static func look(key: String) -> Dictionary:
	if key.begins_with("weaponskin:") and not key.ends_with(":bare"):
		# The skinned gun as matches show it is weapon_skin()'s, outline on.
		var p := key.split(":")
		var gun := weapon_skin(p[1], p[2], true)
		return {} if gun.is_empty() else {"info": {"scene": gun.info, "extras": {"weaponSkin": "%s:%s" % [p[1], p[2]]}, "named": {}}, "bytes": gun.bytes}
	return _model("look~" + key.replace(":", "~"))

## What the JS measures on each character's mesh (tools/sim/characterMeasures.ts), as JSON text.
static func measures() -> String:
	var text := FileAccess.get_file_as_string(DIR + "measures.json")
	return text if text != "" else "{}"

static func _read_index() -> void:
	if _index != null:
		return
	var text := FileAccess.get_file_as_string(DIR + "index.json")
	var read: Variant = JSON.parse_string(text) if text != "" else {}
	_index = read if read is Dictionary else {}
	# (In a phone's log: weaponSkinModel and lookExport should then be missing from [js-slow].)
	print("[looks] baked: %d" % (_index as Dictionary).get("models", {}).size())

static func _model(name: String) -> Dictionary:
	_lock.lock()
	_read_index()
	_lock.unlock()
	var m: Variant = (_index as Dictionary).get("models", {}).get(name)
	if not (m is Dictionary):
		return {}
	var info: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR + "models/" + name + ".json"))
	var pack := FileAccess.open(DIR + "looks.pack", FileAccess.READ)
	if not (info is Dictionary) or pack == null:
		return {}
	var blobs: Dictionary = _index.blobs
	var parts: Array = (m.parts as Array).duplicate()
	parts.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
	var bytes := PackedByteArray()
	for part in parts:
		var b: Array = blobs[part[1]]
		pack.seek(int(b[0]))
		var raw := pack.get_buffer(int(b[1])).decompress(int(b[2]), FileAccess.COMPRESSION_DEFLATE)
		if raw.size() != int(b[2]):
			return {}
		# (Padding between pieces: zeros, as threeExport writes it.)
		bytes.resize(int(part[0]))
		bytes.append_array(raw)
	bytes.resize(int(m.size))
	return {"info": info, "bytes": bytes}
