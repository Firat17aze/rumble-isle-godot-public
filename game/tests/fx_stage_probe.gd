# Dev: effect stages as pictures, beside live's (tools/bake/fx-stages.ts): same sizes, times, colour.
#   godot --path game res://tests/fx_stage_probe.tscn -- --kind=card --ids=a,b --out=/abs/dir
extends Node

func _ready() -> void:
	var opt := {"kind": "card", "ids": "dragons-roar", "out": "", "character": "rex", "times": "0.35,0.9,1.6", "bg": "2c87e8"}
	for arg in OS.get_cmdline_user_args():
		var at := arg.find("=")
		if at > 0:
			opt[arg.substr(2, at - 2)] = arg.substr(at + 1)
	var sim := SimBridge.new()
	var px := Vector2i(536, 327) if opt.kind == "card" else Vector2i(572, 560)
	var sheet := SubViewport.new()
	sheet.size = px
	sheet.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sheet)
	var back := ColorRect.new()
	back.color = Color(str(opt.bg))
	back.size = px
	sheet.add_child(back)
	var stage := FxStage.new()
	stage.sim = sim
	stage.slot = 90
	stage.size = px
	add_child(stage)
	stage.set_process(false)
	var pic := TextureRect.new()
	pic.texture = stage.get_texture()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/fx_stage.gdshader")
	pic.material = mat
	sheet.add_child(pic)
	for id in str(opt.ids).split(","):
		var t0 := Time.get_ticks_usec()
		stage.show_effect(str(opt.kind), id, str(opt.character), {"silent": true})
		var steps := 0
		var first := 0.0
		for k in str(opt.times).split(",").size():
			var want := roundi(float(str(opt.times).split(",")[k]) * 60.0)
			# (The last step waits: its frame is the one drawn.)
			while steps < want:
				stage._process(1.0 / 60.0)
				steps += 1
				if first == 0.0:
					first = (Time.get_ticks_usec() - t0) / 1000.0
			for f in 4:
				await RenderingServer.frame_post_draw
			sheet.get_texture().get_image().save_png("%s/%s-%s-%d.png" % [opt.out, opt.kind, id, k])
		print("%s first %.1f ms" % [id, first])
	get_tree().quit()
