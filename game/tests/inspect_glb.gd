# Prints the node tree of an imported model: godot --headless --path game --script res://tests/inspect_glb.gd -- res://path.glb
extends SceneTree

func _init() -> void:
	var path: String = OS.get_cmdline_user_args()[0]
	var scene: PackedScene = load(path)
	if scene == null:
		printerr("could not load ", path)
		quit(1)
		return
	var root := scene.instantiate()
	_dump(root, 0)
	quit(0)

func _dump(node: Node, depth: int) -> void:
	var extra := ""
	if node is MeshInstance3D:
		var mesh: Mesh = node.mesh
		extra = " surfaces=%d verts=%d mat=%s" % [mesh.get_surface_count(), mesh.surface_get_array_len(0), str(mesh.surface_get_material(0))]
	elif node is Skeleton3D:
		extra = " bones=%d" % node.get_bone_count()
	print("  ".repeat(depth), node.name, " <", node.get_class(), ">", extra)
	for child in node.get_children():
		_dump(child, depth + 1)
