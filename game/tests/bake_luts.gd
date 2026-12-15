# Writes the colour LUTs every screen uses (NeutralTonemap.USED) to res://baked/luts/ (tools/bake-looks.sh runs it), read
# back and compared: prints LUTS BAKED. godot --headless --path game --script res://tests/bake_luts.gd
extends SceneTree

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(NeutralTonemap.BAKED))
	var ok := true
	for used in NeutralTonemap.USED:
		var images := NeutralTonemap.make_images(float(used[0]), str(used[1]))
		var raw := PackedByteArray()
		for img in images:
			raw.append_array(img.get_data())
		var path := NeutralTonemap.baked_path(float(used[0]), str(used[1]))
		var f := FileAccess.open(ProjectSettings.globalize_path(path), FileAccess.WRITE)
		f.store_buffer(raw.compress(FileAccess.COMPRESSION_DEFLATE))
		f.close()
		var back := NeutralTonemap._baked_images(float(used[0]), str(used[1]))
		var same := back.size() == images.size()
		for i in mini(back.size(), images.size()):
			same = same and back[i].get_data() == images[i].get_data()
		print("%s: %s" % [path, "same" if same else "DIFFERENT"])
		ok = ok and same
	print("LUTS BAKED" if ok else "LUTS WRONG")
	quit(0 if ok else 1)
