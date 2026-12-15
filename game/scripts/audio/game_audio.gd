# The game's sound: the live AudioManager (tools/sim/audio.ts, in the JavaScript runtime) builds its
# Web Audio graph; the native WebAudioMixer renders it into one AudioStreamPlayer. Outside a match
# this node pumps the JavaScript side each frame; during one the match's SimWorker does (the
# runtime is its thread's then).
class_name GameAudio
extends Node

## The one instance (for the match's [mem] lines).
static var instance: GameAudio
var sim: SimBridge
var mixer: WebAudioMixer
var player: AudioStreamPlayer

func _ready() -> void:
	instance = self
	mixer = WebAudioMixer.new()
	mixer.set_mix_rate(AudioServer.get_mix_rate())
	player = AudioStreamPlayer.new()
	player.stream = WebAudioStream.new()
	add_child(player)
	player.play()
	sim.audio_init({"sfx": true, "sfxVolume": 1.0, "music": true, "musicVolume": 1.0})

func _process(_delta: float) -> void:
	if not sim.worker_owned:
		sim.audio_pump()

func _notification(what: int) -> void:
	if mixer == null:
		return
	if what == NOTIFICATION_APPLICATION_PAUSED:
		mixer.set_paused(true)
		sim.audio_backgrounded(true)
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		mixer.set_paused(false)
		sim.audio_backgrounded(false)

## For the match's 5 s lines: late commands since the last call.
func late_line() -> String:
	if mixer == null:
		return ""
	var late := mixer.take_late()
	return " late %d (%.0f ms)" % [int(late[0]), late[1]]

## For the memory logs: decoded sample memory, buffers, nodes.
func report() -> String:
	if mixer == null:
		return "audio off"
	var late := mixer.take_late()
	return "audio samples %.1f MB, buffers %d, nodes %d, mixer load %.2f%%, late commands %d (worst %.1f ms)" % [mixer.sample_bytes() / 1048576.0, mixer.buffer_count(), mixer.node_count(), mixer.take_load() * 100.0, int(late[0]), late[1]]

# --- Dev: --record-audio=path.wav records the game's output (the master bus) until the app quits.
var _record: AudioEffectRecord
var _record_path := ""

func _enter_tree() -> void:
	for arg in DevArgs.list():
		if arg.begins_with("--record-audio="):
			_record_path = arg.substr(15)
	if _record_path != "":
		_record = AudioEffectRecord.new()
		AudioServer.add_bus_effect(0, _record)
		_record.set_recording_active(true)

func _exit_tree() -> void:
	if _record and _record.is_recording_active():
		var wav := _record.get_recording()
		_record.set_recording_active(false)
		if wav:
			wav.save_to_wav(_record_path)
			print("[audio] recorded %s (%.1f s)" % [_record_path, wav.get_length()])
