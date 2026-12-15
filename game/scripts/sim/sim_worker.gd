# Runs the JavaScript side (match steps, events, character posing) on its own thread, one job per
# rendered frame, so a slow step (atoll late game: 20-50 ms on a phone without JIT) never stalls
# drawing. The main thread submits a job after drawing and collects it at the start of the next
# frame: the picture runs one frame behind the simulation, the same every frame. A job not done by then
# (done_within) is collected a frame later: the world waits for it, the HUD, the thumbs and the fades do not.
class_name SimWorker
extends RefCounted

class Job:
	var steps := 0
	## Dev (--die-at): the player is knocked out before this job's steps.
	var dev_eliminate := false
	## Dev (--kill-at): the player knocks out the nearest other one before this job's steps.
	var dev_kill := false
	## Dev (--elim-tour): [call, text] for SimBridge.dev_elim.
	var dev_elim: Array = []
	## The spectate bar's RESULTS.
	var spectate_results := false
	## The spectate bar's ‹ / › (-1 / 1), 0 none.
	var spectate_cycle := 0
	## Dev (--wipe-at): everyone out but one other side, before this job's steps.
	var dev_wipe := false
	## Dev (--down-mate-at): a teammate is knocked down before this job's steps.
	var dev_down_mate := false
	## Settings > Leave match: forfeit before anything else (the result: "left" in forfeited).
	var forfeit := false
	var forfeited := false
	## Settings changed: applied first (sim.settings_apply).
	var settings := {}
	## The quick emote menu's choice: a dance id, "" to end the dance, null: nothing pressed.
	var emote: Variant = null
	## Map marks: the HUD's presses (SimBridge.match_mark).
	var marks: Array[String] = []
	## The network (NetBridge.take_inbox in, handle_out out): pumped every job.
	var net_in := {}
	var net_out := {}
	## Paused: only the sound is pumped (UI taps on the popup), nothing steps or is posed.
	var pump_only := false
	## Stick layout rects [left, right] when changed; stick_enabled (-1 unchanged, 0 off, 1 on); stick_reset (cancel without firing).
	var stick_layout: Array = []
	var stick_enabled := -1
	var stick_reset := false
	## Raw touch events for live's InputController (SimBridge.TOUCH_STRIDE floats each).
	var touches := PackedFloat64Array()
	var key_move := Vector2.ZERO
	var mouse_aim: Variant = null
	var desktop_firing := false
	var reload := false
	## Dev / lesson-auto overrides applied after InputController.read().
	var override_move: Variant = null
	var override_aim: Variant = null
	var override_shooting := false
	var pose_input := PackedFloat64Array()
	## Projectile looks to export (ids from the frame); results in `visuals` (id -> {info, bytes}).
	var visual_requests: Array[int] = []
	var visuals := {}
	var visual_ms := 0.0
	## Effects: input for SimBridge.fx_frame (empty: skip); results below.
	var fx_input := PackedFloat64Array()
	var fx := PackedFloat32Array()
	var fx_descriptors := {}
	var fx_ms := 0.0
	## The sound's pump (timers, decodes, commands to the mixer) this frame.
	var audio_ms := 0.0
	## Accumulator left over when submitted (the interpolation point for this job's frame).
	var remaining := 0.0
	# results
	var frame := PackedFloat64Array()
	var stick_state := PackedFloat64Array()
	var events := {}
	var pose := PackedFloat64Array()
	var sim_ms := 0.0
	var pose_ms := 0.0
	## The HUD model as JSON when it changed (tools/sim/hudModel.ts), else "".
	var hud := ""
	## In the lesson: its model as JSON (tools/sim/lesson.ts), asked for with `want_lesson`.
	var want_lesson := false
	var lesson := ""
	## The drop's meshes (view.ts SceneMirror): new descriptors, then this frame.
	var mirror := PackedFloat32Array()
	var weather := PackedFloat64Array()
	var mirror_descriptors := {}
	## Elimination effects (elimFx.ts): this frame's pieces (empty: none playing), and new ones.
	var elim := PackedFloat32Array()
	var elim_descriptors := {}
	var elim_ms := 0.0

var sim: SimBridge
var _thread := Thread.new()
var _start := Semaphore.new()
var _done := Semaphore.new()
var _job: Job
var _step_failed := false
var _quit := false
var in_flight := false
## The job in flight is done (its semaphore already taken).
var _finished := false
## Dev (--log-worker-split): where the worker's time goes, call by call (ms summed since the last report).
var split_on := "--log-worker-split" in DevArgs.list()
var split := {}
var _split_t := 0

func _mark(name: String) -> void:
	if not split_on:
		return
	var now := Time.get_ticks_usec()
	split[name] = split.get(name, 0.0) + (now - _split_t) / 1000.0
	_split_t = now

func _init(bridge: SimBridge) -> void:
	sim = bridge
	sim.worker_owned = true
	_thread.start(_loop)

func submit(job: Job) -> void:
	_job = job
	in_flight = true
	_start.post()

## The job submitted last (not waited for: only to read what kind it was).
func peek() -> Job:
	return _job

## Whether the job submitted last is done (collect then returns at once), giving it `grace_ms` more if it is not.
func done_within(grace_ms: float) -> bool:
	if _finished:
		return true
	var until := Time.get_ticks_usec() + int(grace_ms * 1000.0)
	while not _done.try_wait():
		if Time.get_ticks_usec() >= until:
			return false
		OS.delay_usec(200)
	_finished = true
	return true

## Waits for the job submitted last (usually long finished) and returns it.
func collect() -> Job:
	if not _finished:
		_done.wait()
	_finished = false
	in_flight = false
	return _job

func stop() -> void:
	if in_flight:
		collect()
	_quit = true
	_start.post()
	_thread.wait_to_finish()
	sim.worker_owned = false

func _loop() -> void:
	while true:
		_start.wait()
		if _quit:
			return
		var job := _job
		var t0 := Time.get_ticks_usec()
		_split_t = t0
		job.net_out = sim.net_pump(job.net_in)
		_mark("net")
		if job.emote != null:
			var now_dancing := sim.match_emote(str(job.emote))
			if now_dancing != str(job.emote):
				printerr("[emote] %s did not start (%s)" % [str(job.emote), sim.error])
		for mark in job.marks:
			sim.match_mark(mark)
		if not job.settings.is_empty():
			sim.settings_apply(job.settings)
		if not job.stick_layout.is_empty():
			sim.sticks_layout(job.stick_layout[0], job.stick_layout[1])
		if job.stick_enabled >= 0:
			sim.sticks_enabled(job.stick_enabled == 1)
		if job.stick_reset:
			sim.sticks_reset()
		if job.forfeit:
			job.forfeited = sim.match_forfeit()
		if job.pump_only:
			sim.audio_pump()
			_done.post()
			continue
		if job.dev_eliminate:
			sim.dev_eliminate_player()
		if not job.dev_elim.is_empty():
			print("[elim-tour] ", sim.dev_elim(job.dev_elim[0], job.dev_elim[1]))
		if job.dev_kill:
			print("[dev] kill: ", sim.dev_kill_nearest())
		if job.spectate_results:
			sim.spectate_results()
		if job.spectate_cycle != 0:
			sim.spectate_cycle(job.spectate_cycle)
		if job.dev_wipe:
			print("[dev] wipe: ", sim.dev_wipe())
		if job.dev_down_mate:
			print("[team] dev down: ", sim.dev_down_mate())
		_mark("misc")
		var has_input := not job.touches.is_empty() or job.reload
		if job.steps > 0 or has_input:
			job.frame = sim.step_sticks(job.key_move, job.mouse_aim, job.desktop_firing, job.reload, job.steps, job.touches,
				job.override_move, job.override_aim, job.override_shooting)
			if job.frame.is_empty() and not _step_failed:
				# Once: a failing step repeats every frame.
				_step_failed = true
				printerr("[sim] step failed: ", sim.error)
			_mark("step")
		if job.steps > 0:
			job.events = sim.take_events()
			_mark("events")
			job.hud = sim.hud_model()
			_mark("hud_model")
			if job.want_lesson:
				job.lesson = sim.lesson_model()
			# Online, this step's inputs leave now, not with the next job.
			job.net_out = _merged(job.net_out, sim.net_pump({}))
			_mark("net2")
		job.stick_state = sim.sticks_state()
		_mark("sticks_state")
		for id in job.visual_requests:
			var tv := Time.get_ticks_usec()
			job.visuals[id] = sim.look_export(id)
			job.visual_ms += (Time.get_ticks_usec() - tv) / 1000.0
		_mark("looks")
		var t1 := Time.get_ticks_usec()
		if not job.pose_input.is_empty():
			job.pose = sim.view_frame(job.pose_input)
			_mark("pose")
		var t2 := Time.get_ticks_usec()
		if not job.fx_input.is_empty():
			job.fx = sim.fx_frame(job.fx_input)
			_mark("fx")
			job.fx_descriptors = sim.fx_descriptors()
			_mark("fx_desc")
		job.mirror_descriptors = sim.view_descriptors()
		_mark("view_desc")
		job.mirror = sim.view_mirror()
		_mark("view_mirror")
		job.weather = sim.view_weather()
		_mark("weather")
		var te := Time.get_ticks_usec()
		job.elim = sim.elim_frame()
		if not job.elim.is_empty():
			job.elim_descriptors = sim.elim_descriptors()
		job.elim_ms = (Time.get_ticks_usec() - te) / 1000.0
		_mark("elim")
		var t3 := Time.get_ticks_usec()
		sim.audio_pump()
		job.audio_ms = (Time.get_ticks_usec() - t3) / 1000.0
		_mark("audio")
		if split_on:
			split["jobs"] = split.get("jobs", 0) + 1
			split["steps"] = split.get("steps", 0) + job.steps
		job.fx_ms = (t3 - t2) / 1000.0
		job.sim_ms = (t1 - t0) / 1000.0
		job.pose_ms = (t2 - t1) / 1000.0
		_done.post()

## Two netPump outputs as one (requests, socket operations and log lines in order).
static func _merged(a: Dictionary, b: Dictionary) -> Dictionary:
	if b.is_empty():
		return a
	if a.is_empty():
		return b
	var out := {}
	for key in ["http", "sockets", "log"]:
		out[key] = a.get(key, []) + b.get(key, [])
	out["match"] = str(a.get("match", "")) if str(a.get("match", "")) != "" else str(b.get("match", ""))
	return out
