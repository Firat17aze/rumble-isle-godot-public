# The chest opening drawn by ChestStage at the live captures' moments (tools/ref/chest-live.mjs, the
# same cases, 1/60 s steps), for tools/ref/chest-diff.py:
#   godot --path game -s res://tests/chest_probe.gd -- <cases.json> <outDir> [case,case]
extends SceneTree

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var cases: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var out := args[1]
	DirAccess.make_dir_recursive_absolute(out)
	var sim := SimBridge.new()
	print("sim error: ", sim.error)
	var stage := ChestStage.new(sim)
	root.add_child(stage)
	stage.set_page(Vector2(844, 390), 2.0)
	var skins := {"$0": "sidearm-desert", "$1": "starfall"}
	var only := args[2].split(",") if args.size() > 2 else PackedStringArray(cases.keys())
	for name in only:
		var text := JSON.stringify(cases[name])
		for k in skins:
			text = text.replace(k, skins[k])
		var c: Dictionary = JSON.parse_string(text)
		stage.anchor = _rect(c.anchor)
		stage.areas.assign(c.areas.map(_rect))
		# (GDScript lambdas hold locals by value: the clock lives in a dictionary.)
		var clock := {"t": -1.0}
		var started := func() -> void: clock.t = 0.0
		stage.started.connect(started)
		var began := Time.get_ticks_usec()
		stage.open(c.open)
		print(name, " open %.1f ms" % ((Time.get_ticks_usec() - began) / 1000.0))
		var at: Array = c.at.duplicate()
		var ops: Array = c.ops.duplicate()
		var total := 0.0
		var worst := 0.0
		var frames := 0
		while not at.is_empty() and frames < 2000:
			while not ops.is_empty() and clock.t >= float(ops[0][0]) - 1e-6:
				stage.act(ops.pop_front()[1])
			var was: float = clock.t
			stage.step(1.0 / 60.0)
			if was >= 0.0:
				clock.t += 1.0 / 60.0
			frames += 1
			total += stage.ms
			worst = maxf(worst, stage.ms)
			if clock.t >= 0.0 and clock.t >= float(at[0]) - 1e-6:
				var label := str(at.pop_front()).trim_suffix(".0").replace(".", "_")
				await process_frame
				await RenderingServer.frame_post_draw
				_save(stage, "%s/%s-%s.png" % [out, name, label])
			else:
				await process_frame
		print(name, " js %.2f ms a frame, worst %.1f, %d draws" % [total / frames, worst, stage._draws.size()])
		stage.started.disconnect(started)
		stage.close()
		print(name, " after close %d draws" % stage._draws.size())
		# (The live captures load the page anew for each.)
		stage.release()
	quit()

static func _rect(a: Variant) -> Rect2:
	return Rect2(a[0], a[1], a[2], a[3])

## Over the same flat page as the live captures.
func _save(stage: ChestStage, path: String) -> void:
	var img := stage.get_texture().get_image()
	img.convert(Image.FORMAT_RGBAF)
	var data := img.get_data().to_float32_array()
	var page := Color("3b2c8c")
	var bytes := PackedByteArray()
	bytes.resize(img.get_width() * img.get_height() * 3)
	var at := 0
	for i in range(0, data.size(), 4):
		var a := clampf(data[i + 3], 0.0, 1.0)
		for c in 3:
			bytes[at] = int(clampf(page[c] * (1.0 - a) + clampf(data[i + c], 0.0, 1.0), 0.0, 1.0) * 255.0 + 0.5)
			at += 1
	Image.create_from_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGB8, bytes).save_png(path)
