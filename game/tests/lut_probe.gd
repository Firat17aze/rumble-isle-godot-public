# Dev probe: draws unshaded swatches of known linear values through the Neutral LUT pipeline and
# prints what reaches the screen, to check how Godot feeds and reads the colour-correction LUT.
extends Node3D

const VALUES := [0.02, 0.05, 0.1, 0.2, 0.35, 0.5, 0.75, 1.0, 1.5, 2.5]

func _ready() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color.BLACK
	NeutralTonemap.apply(e, 1.15)
	var mode := OS.get_environment("LUT_MODE")
	if mode != "":
		e.adjustment_color_correction = NeutralTonemap.make_test_lut(mode)
	env.environment = e
	add_child(env)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 10.0
	cam.position = Vector3(0, 0, 10)
	add_child(cam)
	for i in VALUES.size():
		var q := MeshInstance3D.new()
		var m := QuadMesh.new()
		m.size = Vector2(0.9, 5)
		q.mesh = m
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var sv: float = NeutralTonemap.linear_to_srgb(VALUES[i]) if VALUES[i] <= 1.0 else VALUES[i]
		mat.albedo_color = Color(sv, sv, sv)
		q.material_override = mat
		q.position = Vector3(-4.5 + i, 0, 0)
		add_child(q)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var vw := img.get_width()
	var vh := img.get_height()
	for i in VALUES.size():
		var sp := cam.unproject_position(Vector3(-4.5 + i, 0, 0))
		var c := img.get_pixel(int(sp.x), int(sp.y))
		var want := NeutralTonemap.neutral(Vector3(VALUES[i], VALUES[i], VALUES[i]), 1.15)
		print("linear %.2f -> screen %d  want %d" % [VALUES[i], int(c.r8), int(NeutralTonemap.linear_to_srgb(want.x) * 255.0 + 0.5)])
	get_tree().quit()
