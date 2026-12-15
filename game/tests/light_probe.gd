# Dev probe: a flat gray tile (vertex colour 0.5, plain surface) lit by the match's sun and
# hemisphere through world.gdshader, one half in the sun and one half shadowed by a slab overhead.
# Prints the screen value next to what three.js would produce (worked out by hand in the comment).
extends Node3D

func _ready() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color.BLACK
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color.BLACK
	e.ambient_light_energy = 0.0
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	NeutralTonemap.apply(e, 1.15)
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("fff0d8")
	sun.light_energy = 2.45 / PI
	sun.shadow_enabled = true
	add_child(sun)
	sun.look_at_from_position(Vector3(-30, 52, 22), Vector3.ZERO, Vector3.UP)
	var view := IslandView.new()
	add_child(view)
	view._make_materials()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var s := 6.0
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-s, 0, -s), Vector3(s, 0, -s), Vector3(s, 0, s), Vector3(-s, 0, s)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color(0.5, 0.5, 0.5), Color(0.5, 0.5, 0.5), Color(0.5, 0.5, 0.5), Color(0.5, 0.5, 0.5)])
	arrays[Mesh.ARRAY_CUSTOM0] = PackedFloat32Array([24, 0, -1, 1, 24, 0, -1, 1, 24, 0, -1, 1, 24, 0, -1, 1])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	var tile := MeshInstance3D.new()
	tile.mesh = mesh
	tile.material_override = view.world_material
	add_child(tile)
	var slab := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(4, 0.2, 12)
	slab.mesh = box
	slab.position = Vector3(-1, 6, 0)
	slab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	add_child(slab)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 12
	add_child(cam)
	cam.look_at_from_position(Vector3(0, 20, 0.01), Vector3.ZERO, Vector3.UP)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var lit := img.get_pixelv(cam.unproject_position(Vector3(-4, 0, 0)))
	var shade := img.get_pixelv(cam.unproject_position(Vector3(2.5, 0, 0)))
	# three.js: out = 0.5 * (2.45 * NdotL * sun + 1.75 * sky) / PI, NdotL = 52 / 63.94,
	# sun = (1, 0.871, 0.686), sky = (0.761, 0.844, 1.0) linear; then Neutral(x * 1.15) -> sRGB.
	var ndl := 52.0 / Vector3(-30, 52, 22).length()
	var sun_c := Vector3(1.0, 0.871, 0.686)
	var sky := Vector3(Color("e2edff").srgb_to_linear().r, Color("e2edff").srgb_to_linear().g, Color("e2edff").srgb_to_linear().b)
	var want_lit := NeutralTonemap.neutral(0.5 * (2.45 * ndl * sun_c + 1.75 * sky) / PI, 1.15)
	var want_shade := NeutralTonemap.neutral(0.5 * (1.75 * sky) / PI, 1.15)
	print("lit   screen ", [lit.r8, lit.g8, lit.b8], " want ", _srgb8(want_lit))
	print("shade screen ", [shade.r8, shade.g8, shade.b8], " want ", _srgb8(want_shade))
	get_tree().quit()

func _srgb8(v: Vector3) -> Array:
	return [int(NeutralTonemap.linear_to_srgb(v.x) * 255 + 0.5), int(NeutralTonemap.linear_to_srgb(v.y) * 255 + 0.5), int(NeutralTonemap.linear_to_srgb(v.z) * 255 + 0.5)]
