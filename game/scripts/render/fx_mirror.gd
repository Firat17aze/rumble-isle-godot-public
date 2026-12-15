# Draws the live game's instanced effects (tools/sim/fx.ts runs ImpactEffects on the worker): one
# MultiMeshInstance3D per live InstancedMesh, built from its descriptor once, instance data copied
# every frame (already in Godot's MultiMesh buffer layout).
class_name FxMirror
extends Node3D

const STRIDE := 20
var _batches: Array[MultiMeshInstance3D] = []

func add_descriptors(d: Dictionary) -> void:
	if d.is_empty():
		return
	var built := ThreeImport.build_instanced(d.info.scene, d.bytes)
	var first := int(d.info.first)
	while _batches.size() < first + built.size():
		_batches.append(null)
	for i in built.size():
		_batches[first + i] = built[i]
		add_child(built[i])

func apply(data: PackedFloat32Array) -> void:
	if data.is_empty():
		return
	var meshes := int(data[0])
	var at := 1
	for k in meshes:
		var id := int(data[at])
		var count := int(data[at + 1])
		var basis_at := at + 2
		at += 14
		var inst: MultiMeshInstance3D = _batches[id] if id < _batches.size() else null
		if inst == null or inst.multimesh == null:
			at += count * STRIDE
			continue
		var mm := inst.multimesh
		count = mini(count, mm.instance_count)
		inst.transform = Transform3D(
			Vector3(data[basis_at], data[basis_at + 1], data[basis_at + 2]),
			Vector3(data[basis_at + 3], data[basis_at + 4], data[basis_at + 5]),
			Vector3(data[basis_at + 6], data[basis_at + 7], data[basis_at + 8]),
			Vector3(data[basis_at + 9], data[basis_at + 10], data[basis_at + 11]))
		if count > 0:
			var buf := data.slice(at, at + count * STRIDE)
			buf.resize(mm.instance_count * STRIDE)
			mm.buffer = buf
		mm.visible_instance_count = count
		inst.visible = count > 0
		at += int(data[basis_at - 1]) * STRIDE
