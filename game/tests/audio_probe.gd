# The sound probe's native side (tools/sim/audioProbe.ts): the live AudioManager through the shim
# and the native mixer, rendered offline up to each sound's time, then the sound. Writes raw
# float32 stereo to --out=path and the list of sounds to path.json.
extends Node

const RATE := 44100.0

func _ready() -> void:
	var out_path := "user://probe.f32"
	for arg in DevArgs.list():
		if arg.begins_with("--out="):
			out_path = arg.substr(6)
	var sim := SimBridge.new()
	var mixer := WebAudioMixer.new()
	mixer.set_mix_rate(RATE)
	var info: Dictionary = JSON.parse_string(sim.audio_probe("init"))
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 6000:
		sim.audio_pump()
		await get_tree().process_frame
	sim.audio_probe("seed")
	for arg in DevArgs.list():
		if arg.begins_with("--trace="):
			sim.audio_probe("trace:" + arg.substr(8))
	var all := PackedFloat32Array()
	var done := 0
	var sounds: Array = info.sounds
	for i in sounds.size():
		var upto := int(float(sounds[i][0]) * RATE)
		while done < upto:
			var n := mini(512, upto - done)
			all.append_array(mixer.render_offline(n))
			done += n
			sim.audio_pump()
		sim.audio_probe("play:%d" % i)
	var end := int(float(info.seconds) * RATE)
	while done < end:
		var n := mini(512, end - done)
		all.append_array(mixer.render_offline(n))
		done += n
		sim.audio_pump()
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_buffer(all.to_byte_array())
	f.close()
	var j := FileAccess.open(out_path + ".json", FileAccess.WRITE)
	j.store_string(JSON.stringify(info))
	j.close()
	print("[probe] wrote %s, %d frames, decoded %.1f MB, %s" % [out_path, all.size() / 2, mixer.sample_bytes() / 1048576.0, sim.audio_probe("stats")])
	get_tree().quit()
