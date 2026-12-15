# Looks the live game builds with three.js (projectiles, loot...), exported by the worker the first
# time one is needed (tools/sim/app.ts lookExport) and kept as templates to duplicate().
class_name LookLibrary
extends RefCounted

class Look:
	var template: Node3D
	var extras := {}
	var named := {}       # name -> node index (ThreeImport.node_at)

var _looks := {}
## Skinned guns (extras.weaponSkin): kept as exported, WeaponLibrary.skinned_from builds them.
var _raw := {}
var _requested := {}
var _pending: Array[int] = []

## The look, or null while it is still being exported (requested on first ask).
func get_look(id: int) -> Look:
	var look: Look = _looks.get(id)
	if look == null and not _requested.has(id):
		_requested[id] = true
		_pending.append(id)
	return look

## A look kept as exported ({scene, bytes}), or null while it is being exported (requested on first ask).
func get_raw(id: int) -> Variant:
	var raw: Variant = _raw.get(id)
	if raw == null and not _requested.has(id):
		_requested[id] = true
		_pending.append(id)
	return raw

## Whether looks added from now on throw a sun shadow (high quality).
var sun_shadows := false

func take_requests() -> Array[int]:
	var out := _pending.duplicate()
	_pending.clear()
	return out

func add(exports: Dictionary) -> void:
	for id in exports:
		var v: Dictionary = exports[id]
		if v.is_empty():
			continue
		if (v.info.get("extras", {}) as Dictionary).has("weaponSkin"):
			_raw[int(id)] = {"scene": v.info.scene, "bytes": v.bytes}
			continue
		var look := Look.new()
		look.template = ThreeImport.build(v.info.scene, v.bytes)
		# loot.setShadows, projectiles.setShadows: sun shadows at high quality only.
		for mesh in look.template.find_children("*", "MeshInstance3D", true, false) + [look.template]:
			if mesh is MeshInstance3D and not sun_shadows:
				mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		look.extras = v.info.get("extras", {})
		look.named = v.info.get("named", {})
		_looks[int(id)] = look

## A fresh copy of the look and, for each named part, the copy's node.
func instance(look: Look) -> Array:
	var node := look.template.duplicate() as Node3D
	var parts := {}
	for name in look.named:
		parts[name] = ThreeImport.node_at(node, int(look.named[name]))
	return [node, parts]

## Templates live outside the tree (Nodes are not reference counted): free them with the match.
func free_all() -> void:
	for id in _looks:
		var look: Look = _looks[id]
		if is_instance_valid(look.template):
			look.template.free()
	_looks.clear()
	_raw.clear()
