# Dev probe: builds an island and prints one static entry's mesh facts.
extends SceneTree

func _init() -> void:
	var view := IslandView.new()
	root.add_child(view)
	view.build("frontier")
	var idx := 0
	for child in view.get_children():
		if child is MeshInstance3D:
			var aabb: AABB = child.mesh.get_aabb()
			if aabb.has_point(Vector3(-22, 0.8, -2.3)) or (aabb.position.x < -20 and aabb.end.x > -24 and aabb.position.z < -2 and aabb.end.z > -3):
				print(idx, " aabb ", aabb, " visible ", child.visible, " surfaces ", child.mesh.get_surface_count(), " verts ", child.mesh.surface_get_array_len(0), " mat ", child.material_override.shader.resource_path if child.material_override is ShaderMaterial else "-")
		idx += 1
	quit()
