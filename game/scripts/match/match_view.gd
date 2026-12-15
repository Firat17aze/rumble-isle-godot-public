# One match: runs the live game's simulation at 60 Hz (fixed steps, like GameController.runFrame),
# draws it with interpolation, and feeds it the player's input. First slice: simple shapes for the
# island and its cover until the baked island arrives.
extends Node3D

## Emitted a few seconds after the match ends (victory, defeat, draw): the app starts the next one.
signal finished
## REPORT while watching (match_hud.gd).
signal report_pressed(players: Array)
## Settings > Help > Report a bug (app.gd opens the form over the popup).
signal report_bug
## Settings > Game > Notifications flipped while in a match (app.gd owns permission & schedule).
signal notifications_toggled(on: bool)
## The lesson is over (its blue cover is on screen), or it was skipped / left (a replay).
signal lesson_done(skipped: bool)
const END_WAIT := 5.0

const STEP := 1.0 / 60.0
const MAX_STEPS := 8
## How long a frame waits for a late worker before it shows the last world again (the rest of a 60 fps frame is needed).
const WORKER_GRACE_MS := 5.0

@export var seed_value := 0
@export var island := "frontier"

## Built behind the landing screen: the match waits (hidden) until launch() with the picked spot.
var landing := false
## An online match (net.ts online): the server's match, already started; no landing screen here,
## nothing pauses it (the settings popup and the background leave it running, as live).
var online := false
## Online with the room's landing selection (openOnlineLanding): a stand-in on the room's island
## builds the map's picture and the island picks are checked against; the server's match at launch.
var online_landing := false
## Ended to be built again: the connection dropped and is back in the same match (net.ts reconnect).
var rejoined := false
## The lesson instead of a match ("first": first launch, "replay": from Settings; "" a match).
var lesson := ""
## Its steps wait until the loading screen has lifted (FirstLaunchFlow.replay's beforeStart).
var lesson_hold := true
var lesson_view: LessonView
## The forced first battle royale: it can't be left until the result is in (firstMatch.ts canLeaveMatch).
var first_match := false
var _lesson_auto := "--lesson-auto" in DevArgs.list()
var _lesson_used := 0.0
var _was_aloft := false
var _landed_logged := false
## The map picker's battle royale: team size (1, 2, 4) and Fill team.
var team_size := 1
var team_fill := true
var dev_match_seconds := 0.0
## Dev (--climate-at=S): the first weather event's warning comes at S seconds (-1: as the rules say).
var dev_climate_at := -1.0
## Dev (--drop-biome=desert): the player drops into the middle of that biome.
var dev_drop_biome := ""
## Dev (--sky-at=S): the sky starts at S seconds into the day (200: night).
var dev_sky_at := -1.0
var dev_drop_at_crate := false
## Dev (--open-settings-at=S[,tab]): the gear button is pressed at S seconds of play.
var dev_settings_at := -1.0
var dev_settings_tab := ""
## Dev (--leave-at=S): Leave match at S seconds (through the popup, as a tap would).
var dev_leave_at := -1.0
## Dev (--walk-at=S,dx,dz,secs): S seconds into the match, walk (dx, dz) for secs (match time, so
## it lands in online matches too, whose start varies). --emote-at=S,id: the menu's dance then.
var dev_walk: Array = []
var _built_ms := 0
var dev_emote: Array = []
var dev_net_drop_at := -1.0
## The settings popup is up (gameController.pauseMatch("user")): nothing steps, the picture holds.
var paused := false
var _popup: SettingsPopup
## Settings changed in the popup: given to the game's code with the next job.
var _settings_out := {}
var _quality_seen := -1
## Dev: auto's resolution steps on a Mac too (--auto-resolution).
var _auto_resolution := "--auto-resolution" in DevArgs.list()
## Leave match was pressed: the next job forfeits the match.
var _forfeit_out := false
## Online: left, and the server's result did not come in time: the lobby without results.
var left_home := false
## The emote menu's last choice, for the next job (null: none).
var _emote_out: Variant = null
## The map marks' presses, for the next job.
var _marks_out: Array[String] = []
## The network (the app's NetBridge): its traffic rides every job (the worker owns the JavaScript).
var net: NetBridge
## The pause card (back from the background: pauseMenu.show("background")).
var _card: PauseCard
## Dev (--background-at=S): the app goes to the background at S seconds of play.
var dev_background_at := -1.0
## Dev: --die-at=seconds knocks the player out then (memory checks of the end of a match).
var dev_die_at := 0.0
## Dev: --play-again presses RESULTS in the spectate bar by itself (and PLAY AGAIN on the results).
var dev_play_again := "--play-again" in DevArgs.list()
## Dev: --kill-at=seconds[,seconds...]: the player knocks out the nearest other one then (elimination effects).
var dev_kill_at: Array[float] = []
## Dev: --elim-tour=DIR,x,z,id[,id...] (with --fixed-fps 60, --no-drop): each effect at the same spot,
## pictures DIR/<id>-<n>.jpg at tools/ref/elim-live.mjs's times after the kill, then the game closes.
var dev_elim_tour: PackedStringArray = []
const ELIM_TIMES: Array[float] = [0.1, 0.35, 0.7, 1.1, 1.6, 2.2, 3.0, 4.0]
var _tour_at := 0
var _tour_t := -2.0
var _tour_shot := 0
## Dev (--down-mate-at=S): a teammate is knocked down at S seconds.
var dev_down_mate_at := 0.0
## Dev (--wipe-at=S): everyone out but one other side at S seconds.
var dev_wipe_at := 0.0
## The spectate bar's ‹ / › for the next job.
var _spectate_cycle_out := 0
var _spectate_results_out := false
## The spectate stage last frame (the death cam's colour drain fades with it).
var _spectate_stage := 0
## Stick state sync with tools/sim/sticks.ts (sent only when changed).
var _layout_sent := -1
var _sticks_enabled_sent := -1
var _sticks_reset_out := false
var _played := 0.0
var _waiting := false
var sim: SimBridge       # given by the app (one JavaScript runtime for the app's life), or made here
var _end_timer := 0.0
var worker: SimWorker
var pose_ms := 0.0
var _display_alpha := 0.0
var world: Dictionary
var weapons: Array = []
var prev_frame := PackedFloat64Array()
var frame := PackedFloat64Array()
var accumulator := 0.0
## Time held back by frames that came before the worker was done, their number and the longest hold.
var _late := 0.0
var _late_frames := 0
var _late_worst := 0.0
## Runs of a fixed frame rate (films, tests) wait for the worker every frame, so the same run gives the same frames.
var _wait_for_worker := "--fixed-fps" in OS.get_cmdline_args() or OS.has_feature("movie")
## Hitstop still to hold (gameController.hitstopRemaining): match time not run.
var hitstop_left := 0.0
var _rate_steps := 0
var _rate_t0 := 0
var player_index := 0

var camera: MatchCamera
## The parachute drop (view.ts DropView, mirrored).
var drop_mirror: SceneMirror
## Elimination effects (elimFx.ts).
var elim_scene: FxScene
var elim_ms_max := 0.0
var sun: DirectionalLight3D
var input_ctl: MatchHud
var hud: Label
var actor_views: ActorViews
var _placements: Array = []
## data/teamColors.ts TEAM_COLORS.
const TEAM_COLORS := [Color("2185D0"), Color("E04F4F"), Color("36A269"), Color("A35BCB"), Color("D47A22"), Color("217D83")]
## Each actor's name tag text (Duo / Squad teammates).
var _actor_names: Array = []
## Actor id -> index in world.actors / frame (for FlashLights shooter lookup without allocation).
var _actor_indices := {}
var _render_time := 0.0
var projectiles: ProjectileViews
var flash_lights: FlashLights
## arena.ts shading "standard" + skyEnvironment (high quality only, fixed at match build).
var _physical_shading := false
var _hemi_scale := 1.0
var _night := 0.0
var fx_mirror: FxMirror
var fx_ms := 0.0
var audio_ms_max := 0.0
var sim_ms_sum := 0.0
var sim_ms_n := 0
var _split_at := 0
var audio_ms_sum := 0.0
var audio_ms_n := 0
var storm_view: StormView
var damage_numbers: DamageNumbersView
var overview: IslandOverview
var _environment: Environment
## The weather's screen veil (made the first time a hazard thickens the air).
var _veil: ColorRect
## Dev log: the strongest flash and weather presence this match.
var weather_flash_max := 0.0
var weather_presence_max := 0.0
var night_max := 0.0
## Where the sun shines from, relative to the view (the time of day's sunOffset).
var sun_offset := Vector3(-30, 52, 22)
var island_view: IslandView
## The houses in the order view_frame reports how open they stand.
var _house_ids: Array = []
var looks := LookLibrary.new()
var loot_views: LootViews
var step_ms_worst := 0.0
var frame_ms_avg := 0.0
var _mem_log_timer := 0.0

var dev_freeze := false
var dev_focus: Variant = null
var dev_hide_actors := false
var dev_zoom := 1.0
var dev_autofire := false
var dev_anim_time: Variant = null

func _read_dev_args() -> void:
	for arg in DevArgs.list():
		if arg.begins_with("--elim-tour="):
			dev_elim_tour = arg.substr(12).split(",")
		if arg.begins_with("--scenes="):
			dev_scenes = arg.substr(9).split(",")
		if arg.begins_with("--seed="):
			seed_value = int(arg.substr(7))
		elif arg.begins_with("--island="):
			island = arg.substr(9)
		elif arg.begins_with("--team="):
			# Dev: --team=1|2|4[,nofill] instead of the map picker's choice.
			var t := arg.substr(7).split(",")
			team_size = int(t[0])
			team_fill = not (t.size() > 1 and t[1] == "nofill")
		elif arg.begins_with("--focus="):
			var parts := arg.substr(8).split(",")
			dev_focus = Vector3(float(parts[0]), 0, float(parts[1]))
		elif arg == "--freeze":
			dev_freeze = true
		elif arg == "--no-actors":
			dev_hide_actors = true
		elif arg.begins_with("--test-damage="):
			# Dev: a hit you land and a hit you take at frame N, to see the numbers.
			_damage_test.call_deferred(int(arg.substr(14)))
		elif arg == "--test-touch":
			# Dev: real touch events on the sticks (MatchHud): the player must walk and fire.
			_touch_test.call_deferred()
		elif arg == "--drop-at-crate":
			dev_drop_at_crate = true
		elif arg.begins_with("--open-settings-at="):
			var parts := arg.substr(19).split(",")
			dev_settings_at = float(parts[0])
			dev_settings_tab = parts[1] if parts.size() > 1 else ""
		elif arg.begins_with("--background-at="):
			dev_background_at = float(arg.substr(16))
		elif arg.begins_with("--leave-at="):
			dev_leave_at = float(arg.substr(11))
		elif arg.begins_with("--walk-at="):
			var v := arg.substr(10).split(",")
			dev_walk = [float(v[0]), Vector2(float(v[1]), float(v[2])).normalized(), float(v[3])]
		elif arg.begins_with("--net-drop-at="):
			dev_net_drop_at = float(arg.substr(14))
		elif arg.begins_with("--emote-at="):
			var v := arg.substr(11).split(",")
			dev_emote = [float(v[0]), v[1]]
		elif arg.begins_with("--sky-at="):
			dev_sky_at = float(arg.substr(9))
		elif arg.begins_with("--drop-biome="):
			dev_drop_biome = arg.substr(13)
		elif arg.begins_with("--climate-at="):
			dev_climate_at = float(arg.substr(13))
		elif arg.begins_with("--match-seconds="):
			# Dev (soaks): the match ends after this long, whatever is happening.
			dev_match_seconds = float(arg.substr(16))
		elif arg == "--autofire":
			dev_autofire = true
		elif arg.begins_with("--zoom="):
			dev_zoom = float(arg.substr(7))
		elif arg.begins_with("--anim-time="):
			dev_anim_time = float(arg.substr(12))

func _ready() -> void:
	_read_dev_args()
	# Like the web game (qualityProfiles.ts): the 3D view renders at most 2 pixels per point (4x MSAA,
	# project settings); a 3x iPhone screen gets 2/3 scale, the HUD stays sharp.
	GraphicsQuality.match_started()
	# arena.ts rebuild: physical world shading (standard materials, sky reflections) is chosen once
	# when the match's world is built; a mid-match tier drop from heat does not swap it.
	_physical_shading = GraphicsQuality.tier == "high"
	_hemi_scale = 1.35 / 1.75 if _physical_shading else 1.0
	RenderingServer.global_shader_parameter_set("day_hemi", _hemi_scale)
	RenderingServer.global_shader_parameter_set("day_env", 0.55 if _physical_shading else 0.0)
	if sim == null:
		sim = SimBridge.new()
	if sim.error != "":
		push_error("sim failed: " + sim.error)
		return
	if seed_value == 0:
		seed_value = randi() % 1000000 + 1
	# The landing screen only needs the island and its picture: the match itself (players, loot,
	# HUD, the drop) is built once, at launch, with the picked spot.
	var options := {"seed": seed_value, "maxPlayers": 40, "island": island, "god": "--god" in DevArgs.list(), "drop": null if "--no-drop" in DevArgs.list() else {"target": null}, "teamSize": team_size, "fill": team_fill}
	if dev_climate_at >= 0.0:
		options["climateAt"] = dev_climate_at
	if dev_sky_at >= 0.0:
		options["skyAt"] = dev_sky_at
	if lesson != "":
		landing = false
		options = {"seed": seed_value, "lesson": lesson}
	if online:
		landing = online_landing
		options = {"online": true, "seed": seed_value}
	Lap.reset()
	world = sim.create_match({"seed": seed_value, "landing": true, "island": island} if landing else options)
	Lap.mark("match: create")
	weapons = world.weapons
	_build_environment()
	island_view = IslandView.new()
	add_child(island_view)
	island_view.build(world.island, _physical_shading)
	Lap.mark("match: island")
	_log_line("[boot] %s island %s built in %d ms, footprint %.0f MB" % [Time.get_datetime_string_from_system(), world.island, island_view.load_ms, DeviceInfo.footprint_mb()])
	for arg in DevArgs.list():
		if arg.begins_with("--debug-child="):
			var dbg := StandardMaterial3D.new()
			dbg.albedo_color = Color.RED
			dbg.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			dbg.cull_mode = BaseMaterial3D.CULL_DISABLED
			(island_view.get_child(int(arg.substr(14))) as MeshInstance3D).material_override = dbg
	camera = MatchCamera.new()
	camera.extra_zoom = dev_zoom
	add_child(camera)
	camera.current = true
	overview = IslandOverview.new()
	add_child(overview)
	overview.capture(island_view, float(world.islandRadius) + 14.0, _environment, sun, "%s %s" % [world.island, GraphicsQuality.tier])
	Lap.mark("match: camera + overview")
	if landing:
		# The landing screen covers the screen: nothing of the match is drawn or stepped until the
		# drop (the island stays shown for the one frame the map's picture is taken).
		_waiting = true
		set_process(false)
		await overview.captured
		if _waiting:
			visible = false
		return
	_build_match()

## The drop starts with the spot picked on the landing screen (null: none, a random one).
func launch(target: Variant) -> void:
	_waiting = false
	var match_options := {"seed": seed_value, "maxPlayers": 40, "island": island, "god": "--god" in DevArgs.list(), "drop": {"target": target}, "teamSize": team_size, "fill": team_fill}
	if dev_climate_at >= 0.0:
		match_options["climateAt"] = dev_climate_at
	if dev_drop_biome != "":
		match_options["dropBiome"] = dev_drop_biome
	if dev_sky_at >= 0.0:
		match_options["skyAt"] = dev_sky_at
	if dev_drop_at_crate:
		match_options["dropAtCrate"] = true
	if online:
		match_options = {"online": true, "seed": seed_value}
	world = sim.create_match(match_options)
	if str(world.island) != island:
		_log_line("[landing] the room's match is on %s, the stand-in was %s" % [world.island, island])
	visible = true
	_build_match()
	set_process(true)

## Players, loot, shots, the storm, the HUD, and the worker that steps the match.
func _build_match() -> void:
	weapons = world.weapons
	Lap.mark("match: before build")
	for item in world.loot:
		_add_loot(item)
	Lap.mark("match: loot")
	_build_actors(world.actors)
	Lap.mark("match: actors")
	# createNameLabel: the name, its first 16 characters.
	_actor_names.clear()
	for a in world.actors:
		_actor_names.append(str(a.name).substr(0, 16))
	var my_team: Variant = world.actors[player_index].get("team")
	var mates := []
	if my_team != null:
		for i in world.actors.size():
			if i != player_index and world.actors[i].get("team") == my_team:
				mates.append(str(world.actors[i].name))
	_log_line("[team] team size %d, fill %s: team %s, teammates %s" % [team_size, str(team_fill), str(my_team), str(mates)])
	_log_line("[boot] characters %d (atlases %d), %s, footprint %.0f MB" % [actor_views.library.loaded_count(), actor_views.library.atlases_loaded, actor_views.weapons.summary(), DeviceInfo.footprint_mb()])
	_build_projectiles()
	Lap.mark("match: projectiles")
	_build_storm()
	Lap.mark("match: storm")
	if _physical_shading:
		# renderer.ts: point-light muzzle flashes on high quality only, fixed pool for the match.
		flash_lights = FlashLights.new()
		flash_lights.setup(FlashLights.POOL_SIZE)
		add_child(flash_lights)
	var layer := CanvasLayer.new()
	add_child(layer)
	damage_numbers = DamageNumbersView.new()
	damage_numbers.camera = camera
	damage_numbers.player_id = str(world.actors[player_index].id)
	layer.add_child(damage_numbers)
	input_ctl = MatchHud.new()
	if lesson != "":
		# Its marker on the ground goes under the HUD, the rest over it.
		lesson_view = LessonView.new()
		lesson_view.hud = input_ctl
		lesson_view.camera = camera
		input_ctl.lesson = "intro"
	layer.add_child(input_ctl)
	if lesson != "":
		layer.add_child(lesson_view)
		layer.add_child(lesson_view.world)
		layer.move_child(lesson_view.world, input_ctl.get_index())
		lesson_view.done.connect(func(skipped: bool) -> void:
			_log_line("[lesson] %s" % ("skipped" if skipped else "done"))
			lesson_done.emit(skipped))
	for map in [input_ctl.minimap, input_ctl.map_window.map]:
		map.overview = overview
		map.cells = world.get("mapCells", {})
	input_ctl.mark_pressed.connect(func(text: String) -> void:
		_marks_out.append(text)
		Haptics.tap()
		_log_line("[mark] %s" % text))
	input_ctl.settings_pressed.connect(_open_settings)
	# The quick emote menu: the player's character's dances and their pictures (captured from the live game).
	var menu := sim.emote_menu()
	input_ctl.emote_items = menu.get("items", [])
	_log_line("[emote] menu %s" % [input_ctl.emote_items.map(func(i: Dictionary) -> String: return str(i.id))])
	for item in input_ctl.emote_items:
		var path := "res://ui/emotes/%s/%s.png" % [menu.get("character", ""), item.id]
		if ResourceLoader.exists(path):
			input_ctl.emote_icons[str(item.id)] = load(path)
	input_ctl.emote_pressed.connect(func(id: String) -> void:
		_emote_out = id
		_log_line("[emote] %s" % (id if id != "" else "(stop)")))
	# The spectate bar: ‹ / › flick through teammates; LEAVE is Leave match (a teammate is still in).
	input_ctl.spectate_cycle.connect(func(direction: int) -> void:
		sim.ui_sound("tap")
		_spectate_cycle_out = direction
		_log_line("[spectate] cycle %d" % direction))
	input_ctl.report_pressed.connect(func(players: Array) -> void: report_pressed.emit(players))
	input_ctl.spectate_leave.connect(func() -> void:
		# RESULTS once the result is in (the rest is a copy to watch); LEAVE (Leave match) before.
		if frame.size() > SimBridge.H_RESULT and int(frame[SimBridge.H_RESULT]) == 1:
			sim.ui_sound("tap")
			_spectate_results_out = true
			_log_line("[spectate] results")
			return
		_log_line("[spectate] leave")
		_leave_match())
	_log_line("[boot] screen orientation %d, safe area %s of %s, ui scale %.2f, layout safe L%.0f R%.0f T%.0f B%.0f" % [DisplayServer.screen_get_orientation(), DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(), input_ctl.ui_scale, input_ctl.layout.safe_left, input_ctl.layout.safe_right, input_ctl.layout.safe_top, input_ctl.layout.safe_bottom])
	hud = Label.new()
	hud.visible = "--perf" in DevArgs.list()
	hud.position = Vector2(16, 12)
	hud.add_theme_font_size_override("font_size", 20)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 6)
	layer.add_child(hud)
	Lap.mark("match: hud")
	frame = sim.step(Vector2.ZERO, null, false, false, 0)
	Lap.mark("match: first step")
	if frame.size() <= SimBridge.HEADER:
		push_error("first frame empty (%d): %s" % [frame.size(), sim.error])
	for arg in DevArgs.list():
		if arg.begins_with("--die-at="):
			dev_die_at = float(arg.substr(9))
		elif arg.begins_with("--kill-at="):
			for t in arg.substr(10).split(","):
				dev_kill_at.append(float(t))
		elif arg.begins_with("--down-mate-at="):
			dev_down_mate_at = float(arg.substr(15))
		elif arg.begins_with("--wipe-at="):
			dev_wipe_at = float(arg.substr(10))
		if arg.begins_with("--skip="):
			# Dev: fast-forward the match (seconds) before the first frame.
			for i in int(float(arg.substr(7)) * 60.0 / 8.0):
				frame = sim.step(Vector2.ZERO, null, false, false, 8)
			sim.take_events()
	prev_frame = frame
	camera.snap_to(_actor_pos(frame, player_index) if dev_focus == null else dev_focus)
	sim.sticks_layout(input_ctl.layout.left_stick, input_ctl.layout.right_stick)
	_layout_sent = input_ctl.layout_version
	_sticks_enabled_sent = 1
	worker = SimWorker.new(sim)
	Lap.mark("match: worker")
	_built_ms = Time.get_ticks_msec()

static func _count_nodes(n: Node) -> int:
	var c := 1
	for child in n.get_children():
		c += _count_nodes(child)
	return c

func _exit_tree() -> void:
	if worker:
		if worker.in_flight:
			var last := worker.collect()
			if net:
				net.handle_out(last.net_out)
		worker.stop()
		worker = null
	# Outside a match the island shaders' own hemisphere holds (the lobby's).
	for g in ["day_sky", "day_ground"]:
		RenderingServer.global_shader_parameter_set(g, Vector3.ONE)
	RenderingServer.global_shader_parameter_set("day_hemi", 1.0)
	RenderingServer.global_shader_parameter_set("day_env", 0.0)
	_log_line("[match] frames shown before the worker was done: %d, longest hold %.0f ms" % [_late_frames, _late_worst * 1000.0])
	if damage_numbers:
		_log_line("[match] damage numbers shown %d" % damage_numbers.spawned)
		# (After the worker stopped: the JS runtime is this thread's again.)
		if "--log-skins" in DevArgs.list():
			_log_line("[skin] bullets %s" % sim.skin_stats())
		_log_line("[elim] %s, worst worker frame %.1f ms, %s" % [sim.elim_report(), elim_ms_max, elim_scene.summary()])
		_log_line("[match] weather: night max %.2f, presence max %.2f, flash max %.2f, particle parts %d, %s" % [night_max, weather_presence_max, weather_flash_max, drop_mirror.particle_parts(), sim.view_weather_report()])
	looks.free_all()
	if drop_mirror:
		drop_mirror.free_all()

## The graphics quality changed (the setting, or auto's own step).
func _apply_quality() -> void:
	_quality_seen = GraphicsQuality.version
	var high := GraphicsQuality.tier == "high"
	GraphicsQuality.apply_sun(sun)
	actor_views.set_sun_shadows(high)
	island_view.set_small_prop_shadows(high)
	looks.sun_shadows = high
	_settings_out = GameSettings.for_sim()
	_log_line("[quality] %s%s: shadows %s, %.2f pixels a point, %d fps" % [GraphicsQuality.tier, " (auto)" if GraphicsQuality.auto else "", GraphicsQuality.shadows, GraphicsQuality.pixel_ratio, Engine.max_fps])

func _process(delta: float) -> void:
	if frame.is_empty():
		return
	if _quality_seen != GraphicsQuality.version:
		_apply_quality()
	if paused or get_tree().paused or not (OS.has_feature("mobile") or _auto_resolution):
		GraphicsQuality.reset_timing()
	else:
		GraphicsQuality.frame()
	if worker.in_flight and not _wait_for_worker and not worker.done_within(WORKER_GRACE_MS):
		# The worker is late (a bot's long path, a busy fight): the last picture of the world stays one frame more and
		# the time goes into the next job. What was touched meanwhile waits in input_ctl.
		_late += delta
		_late_frames += 1
		_late_worst = maxf(_late_worst, _late)
		return
	delta += _late
	_late = 0.0
	var started := Time.get_ticks_usec()
	Lap.reset()
	var player_pos := _actor_pos(frame, player_index)
	var cursor: Variant = camera.ground_point(get_viewport().get_mouse_position())
	if cursor != null:
		var d := Vector2(cursor.x - player_pos.x, cursor.z - player_pos.z)
		input_ctl.set_mouse_aim(d.normalized() if d.length() > 0.5 else null)
	# The job submitted last frame: its frame, events and bone poses.
	if worker.in_flight and worker.peek().pump_only:
		var idle_done := worker.collect()
		if net:
			net.handle_out(idle_done.net_out)
	elif worker.in_flight:
		var done := worker.collect()
		Lap.mark("mv: collect (waiting for the worker)")
		if net:
			net.handle_out(done.net_out)
		if done.forfeited:
			# Left (gameController.finishMatch(true, ...)): the results come now, not after the wait.
			_log_line("[match] left (Leave match)")
			_end_timer = END_WAIT
		if done.stick_state.size() > SimBridge.S_RIGHT_AIM_STATE:
			input_ctl.set_stick_feedback(done.stick_state)
		if done.weather.size() > 36:
			_night = done.weather[36]
		if done.steps > 0 and not done.frame.is_empty():
			prev_frame = frame
			frame = done.frame
			Haptics.pulse(int(frame[SimBridge.H_PULSE]))
			# max, never a sum: back-to-back kills can't chain into a freeze (gameController).
			hitstop_left = maxf(hitstop_left, frame[SimBridge.H_HITSTOP])
			if frame[SimBridge.H_HITSTOP] > 0.0 and "--log-hitstop" in DevArgs.list():
				_log_line("[hitstop] %.3f s at tick %d" % [frame[SimBridge.H_HITSTOP], int(frame[SimBridge.H_TICK])])
			Lap.mark("mv: before events")
			_apply_events(done.events)
			Lap.mark("mv: events")
			if done.hud != "":
				input_ctl.set_model(JSON.parse_string(done.hud))
			if done.lesson != "":
				_lesson_update(JSON.parse_string(done.lesson))
			step_ms_worst = maxf(step_ms_worst * 0.98, done.sim_ms)
			sim_ms_sum += done.sim_ms
			sim_ms_n += 1
		Lap.mark("mv: hud/lesson models")
		if not done.visuals.is_empty():
			looks.add(done.visuals)
			Lap.mark("mv: looks.add")
			if "--log-skins" in DevArgs.list():
				_log_line("[skin] worker exported %d looks in %.1f ms" % [done.visuals.size(), done.visual_ms])
		if done.pose.size() > 10:
			if dev_focus == null:
				camera.apply_view(done.pose.slice(0, 10))
			var pose: PackedFloat64Array = done.pose.slice(10)
			island_view.set_houses(_house_ids, pose, actor_views.apply_pose(pose))
			Lap.mark("mv: apply pose")
		drop_mirror.near = camera.near
		drop_mirror.far = camera.far
		drop_mirror.add_descriptors(done.mirror_descriptors)
		drop_mirror.apply(done.mirror)
		Lap.mark("mv: drop mirror")
		elim_scene.add_descriptors(done.elim_descriptors)
		elim_scene.apply(done.elim)
		Lap.mark("mv: elim")
		elim_ms_max = maxf(elim_ms_max, done.elim_ms)
		_apply_weather(done.weather)
		Lap.mark("mv: weather")
		fx_mirror.add_descriptors(done.fx_descriptors)
		fx_mirror.apply(done.fx)
		Lap.mark("mv: fx")
		fx_ms = done.fx_ms
		audio_ms_max = maxf(audio_ms_max, done.audio_ms)
		audio_ms_sum += done.audio_ms
		audio_ms_n += 1
		pose_ms = done.pose_ms
		if worker.split_on and Time.get_ticks_msec() - _split_at >= 5000:
			_split_at = Time.get_ticks_msec()
			var jobs := maxf(1.0, worker.split.get("jobs", 1))
			var parts := []
			for k in worker.split:
				if k != "jobs" and k != "steps":
					parts.append("%s %.2f" % [k, worker.split[k] / jobs])
			_log_line("[worker] ms per job (%d jobs, %.2f steps each): %s" % [jobs, worker.split.get("steps", 0) / jobs, ", ".join(parts)])
			worker.split = {}
		_display_alpha = done.remaining / STEP
	_dev_settings()
	var spectating_now := frame.size() > SimBridge.H_SPECTATE and int(frame[SimBridge.H_SPECTATE]) > 0
	var want_sticks := 0 if (paused or input_ctl.blocked or input_ctl.editing or spectating_now) else 1
	if paused:
		# Only the sound goes on (the popup's taps); the clock starts afresh on resume.
		var idle := SimWorker.Job.new()
		idle.pump_only = true
		if net:
			idle.net_in = net.take_inbox()
		idle.settings = _settings_out
		_settings_out = {}
		if _layout_sent != input_ctl.layout_version:
			idle.stick_layout = [input_ctl.layout.left_stick, input_ctl.layout.right_stick]
			_layout_sent = input_ctl.layout_version
		if _sticks_enabled_sent != want_sticks:
			idle.stick_enabled = want_sticks
			_sticks_enabled_sent = want_sticks
		if _sticks_reset_out:
			idle.stick_reset = true
			_sticks_reset_out = false
		worker.submit(idle)
		accumulator = 0.0
		return
	# The death cam's slow motion (spectator.ts SPECTATE.slowMotion): the match runs slower.
	var time_scale := frame[SimBridge.H_TIME_SCALE] if frame.size() > SimBridge.H_TIME_SCALE and frame[SimBridge.H_TIME_SCALE] > 0.0 else 1.0
	var sim_dt := delta * time_scale
	if hitstop_left > 0.0:
		var held := minf(hitstop_left, sim_dt)
		hitstop_left -= held
		sim_dt -= held
	accumulator = 0.0 if dev_freeze or lesson != "" and lesson_hold else minf(accumulator + sim_dt, STEP * MAX_STEPS)
	var job := SimWorker.Job.new()
	job.settings = _settings_out
	_settings_out = {}
	if _layout_sent != input_ctl.layout_version:
		job.stick_layout = [input_ctl.layout.left_stick, input_ctl.layout.right_stick]
		_layout_sent = input_ctl.layout_version
	if _sticks_enabled_sent != want_sticks:
		job.stick_enabled = want_sticks
		_sticks_enabled_sent = want_sticks
	if _sticks_reset_out:
		job.stick_reset = true
		_sticks_reset_out = false
	job.emote = _emote_out
	_emote_out = null
	job.marks = _marks_out
	_marks_out = []
	job.forfeit = _forfeit_out
	_forfeit_out = false
	job.spectate_cycle = _spectate_cycle_out
	_spectate_cycle_out = 0
	job.spectate_results = _spectate_results_out
	_spectate_results_out = false
	if net:
		job.net_in = net.take_inbox()
	job.steps = int(accumulator / STEP)
	accumulator -= job.steps * STEP
	if "--log-step-rate" in DevArgs.list():
		_rate_steps += job.steps
		var now_us := Time.get_ticks_usec()
		if _rate_t0 == 0:
			_rate_t0 = now_us
		elif now_us - _rate_t0 >= 5000000:
			_log_line("[rate] %d steps in %.3f s = %.2f/s; time scale %.2f, fps %.0f, delta %.4f, accumulator %.4f" % [_rate_steps, (now_us - _rate_t0) / 1e6, _rate_steps / ((now_us - _rate_t0) / 1e6), time_scale, Engine.get_frames_per_second(), delta, accumulator])
			_rate_t0 = now_us
			_rate_steps = 0
	job.remaining = accumulator
	job.want_lesson = lesson != ""
	# Always drain raw stick touches and one-shot reload (even on 0-step frames) so quick taps and
	# flicks that start and end before a simulation step still reach live's InputController.
	job.touches = input_ctl.take_touches()
	var desktop := input_ctl.sample_desktop()
	job.key_move = desktop.move
	job.mouse_aim = desktop.mouse_aim
	job.desktop_firing = desktop.firing
	job.reload = desktop.reload
	if job.steps > 0:
		var dev_t := _dev_time()
		if not dev_walk.is_empty() and dev_t >= dev_walk[0] and dev_t < dev_walk[0] + dev_walk[2]:
			job.override_move = dev_walk[1]
			if dev_walk.size() == 3:
				dev_walk.append(true)
				_log_line("[walk] dev walk from %.1f s (player alive %s, aloft %s)" % [_played, str(model_alive()), str(_player_aloft())])
		if not dev_emote.is_empty() and dev_t >= dev_emote[0]:
			_emote_out = dev_emote[1]
			_log_line("[emote] dev %s at %.1f s" % [dev_emote[1], _played])
			dev_emote = []
		if _lesson_auto and lesson_view:
			_lesson_play(job, player_pos)
		if dev_autofire:
			var t := Time.get_ticks_msec() / 1000.0
			job.override_aim = Vector2(cos(t * 0.7), sin(t * 0.7))
			job.override_shooting = true
	var alpha := clampf(_display_alpha, 0.0, 1.0)
	Lap.mark("mv: job setup")
	job.pose_input = _view_input(_draw_actors(alpha, delta), delta)
	Lap.mark("mv: draw actors")
	var bar: Variant = actor_views.overlays.player_bar_at
	damage_numbers.tag_at = (bar as Vector3) + Vector3(0, 0.52, 0) if bar != null else null
	# actors.ts teamMarkers: your teammates' names (Duo, Squad), just above their bars.
	damage_numbers.mate_tags.clear()
	for i in actor_views.overlays.friend_bars:
		if i != player_index and i < _actor_names.size():
			damage_numbers.mate_tags.append([(actor_views.overlays.friend_bars[i] as Vector3) + Vector3(0, 0.52, 0), _actor_names[i]])
	_draw_bubbles(alpha, delta)
	_draw_projectiles(alpha)
	Lap.mark("mv: bubbles + projectiles")
	if loot_views:
		loot_views.draw(delta, camera.focus)
		Lap.mark("mv: loot draw")
	job.visual_requests = looks.take_requests()
	if dev_wipe_at > 0.0 and _played >= dev_wipe_at:
		dev_wipe_at = 0.0
		job.dev_wipe = true
	if dev_down_mate_at > 0.0 and _played >= dev_down_mate_at:
		dev_down_mate_at = 0.0
		job.dev_down_mate = true
	if not dev_elim_tour.is_empty():
		_elim_tour(delta, job)
	if not dev_scenes.is_empty() and _played > 1.0:
		_scene_tour(delta, job)
	if not dev_kill_at.is_empty() and _played >= dev_kill_at[0]:
		dev_kill_at.pop_front()
		job.dev_kill = true
	if dev_play_again and watching_after_result():
		dev_play_again = false
		input_ctl.spectate_leave.emit()
	if dev_die_at > 0.0 and _played >= dev_die_at:
		dev_die_at = 0.0
		job.dev_eliminate = true
		_log_line("[mem] before death: heap %.0f MB video %.0f MB footprint %.0f MB" % [OS.get_static_memory_usage() / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, DeviceInfo.footprint_mb()])
		get_tree().create_timer(4.0).timeout.connect(func() -> void:
			_log_line("[mem] 4 s after death: heap %.0f MB video %.0f MB footprint %.0f MB" % [OS.get_static_memory_usage() / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, DeviceInfo.footprint_mb()]))
	job.fx_input = _fx_input(delta)
	worker.submit(job)
	Lap.mark("mv: fx input + submit")
	_draw_storm()
	if flash_lights:
		flash_lights.update(delta)
	_update_drain(delta)
	if not camera.live:
		camera.follow(_follow_pos(alpha) if dev_focus == null else dev_focus, delta)
	# arena.ts: the sun shines from the time of day's offset from the view.
	sun.look_at_from_position(camera.focus + sun_offset, camera.focus, Vector3.UP)
	# Under the canopy the player is above the roofs: no inside-house view (renderer.ts).
	var aloft := actor_views.views.size() > player_index and actor_views.views[player_index].aloft > 0
	if aloft:
		_was_aloft = true
	elif _was_aloft and not _landed_logged:
		# Where the drop put the player (the landing screen's pick, checked against it in tests).
		_landed_logged = true
		_log_line("[drop] landed at %.1f, %.1f" % [player_pos.x, player_pos.z])
	Lap.mark("mv: storm, lights, camera")
	frame_ms_avg = lerpf(frame_ms_avg, (Time.get_ticks_usec() - started) / 1000.0, 0.05)
	_played += delta
	if "--tex-report" in DevArgs.list() and _played >= 30.0 and _played - delta < 30.0:
		_texture_report()
	if "--mem-every" in DevArgs.list() and int(_played / 30.0) != int((_played - delta) / 30.0):
		var mb := 1024.0 * 1024.0
		_log_line("[mem] t=%.0f heap %.0f MB video %.0f MB objects %d | loot %d looks %d fx %d drop %d children %d" % [_played,
			OS.get_static_memory_usage() / mb, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / mb,
			Performance.get_monitor(Performance.OBJECT_COUNT), loot_views._items.size() if loot_views else -1,
			looks._looks.size(), fx_mirror._batches.size(), drop_mirror._parts.size(), _count_nodes(self)])
	if dev_match_seconds > 0.0 and _played >= dev_match_seconds and _end_timer >= 0.0:
		_end_timer = END_WAIT
	var over := int(frame[SimBridge.H_PHASE]) != 0 or (online and frame[SimBridge.H_ONLINE_OVER] > 0.0)
	# Left online while a teammate plays on: no result yet, so the lobby.
	if online and frame.size() > SimBridge.H_RESULT and int(frame[SimBridge.H_RESULT]) == 3 and _end_timer >= 0.0:
		left_home = true
		_end_timer = END_WAIT
	# Back in after a dropped connection: the match is built anew from what the server sent. Or no way
	# back: the lobby, with what happened.
	if online and frame.size() > SimBridge.H_RESULT and int(frame[SimBridge.H_RESULT]) >= 4 and _end_timer >= 0.0:
		rejoined = int(frame[SimBridge.H_RESULT]) == 4
		left_home = not rejoined
		_end_timer = END_WAIT
	# Back from watching the rest (RESULTS, or MATCH OVER held): showResultsNow, no banner wait.
	if over and frame.size() > SimBridge.H_RESULT and int(frame[SimBridge.H_RESULT]) == 2 and _end_timer >= 0.0 and _end_timer < END_WAIT:
		_log_line("[spectate] results now at %.1f s" % _played)
		_end_timer = END_WAIT
	if (over or _end_timer >= END_WAIT) and not dev_freeze and lesson == "":
		_end_timer += delta
		if _end_timer >= END_WAIT:
			_end_timer = -INF
			finished.emit()
	if lesson_view:
		lesson_view.player = _follow_pos(alpha)
	_update_hud()

# --- Settings popup (the gear button) -----------------------------------------------------------

## gameController.pauseMatch("user"): the settings popup with Leave match; the match holds still.
func _open_settings() -> void:
	if paused or frame.is_empty() or int(frame[SimBridge.H_PHASE]) != 0 or _end_timer < 0.0:
		return
	# Online the match goes on behind the popup (the server doesn't wait); the controls rest.
	paused = not online
	input_ctl.blocked = true
	sim.ui_sound("tap")
	if _popup == null:
		var layer := CanvasLayer.new()
		layer.layer = 6
		add_child(layer)
		_popup = SettingsPopup.new()
		_popup.in_match = true
		layer.add_child(_popup)
		_popup.closed.connect(_resume)
		_popup.leave.connect(_leave_match)
		_popup.changed.connect(func(key: String) -> void:
			GameSettings.apply_engine()
			_settings_out = GameSettings.for_sim()
			sim.ui_sound("tap")
			_log_line("[settings] %s = %s" % [key, str(GameSettings.get_value(key))]))
		_popup.edit_controls.connect(func() -> void: _edit_controls(layer))
		_popup.report_bug.connect(func() -> void: report_bug.emit())
		_popup.notifications_toggled.connect(func(on: bool) -> void: notifications_toggled.emit(on))
	_popup.can_leave = can_leave()
	_popup.open_popup()
	_log_line("[settings] opened (match %s)" % ("running: online" if online else "paused"))

func set_notifications(allowed: bool) -> void:
	if is_instance_valid(_popup):
		_popup.set_notifications(allowed)

## Settings > Controls > Edit button layout, from a match: on its own HUD, over the waiting popup.
func _edit_controls(layer: CanvasLayer) -> void:
	sim.ui_sound("tap")
	var editor := ControlsEditor.new()
	layer.add_child(editor)
	editor.open_editor(input_ctl)
	_popup.modulate.a = 0.0
	editor.sound.connect(func(name: String) -> void: sim.ui_sound(name))
	editor.closed.connect(func() -> void:
		_popup.modulate.a = 1.0
		input_ctl.apply_controls()
		_log_line("[settings] controls: size %s opacity %s layout %s" % [GameSettings.get_value("controlSize"), GameSettings.get_value("stickOpacity"), GameSettings.get_value("controlLayout")]))

## gameController.resumeMatch: the popup closed; the clock starts again from now.
func _resume() -> void:
	paused = false
	input_ctl.blocked = false
	accumulator = 0.0
	sim.ui_sound("tap")
	_log_line("[settings] closed (match resumed)")

## firstMatch.ts canLeaveMatch: not in the first lesson, nor in the forced first match before its result.
func can_leave() -> bool:
	if lesson == "first":
		return false
	return not (first_match and (frame.size() <= SimBridge.H_RESULT or int(frame[SimBridge.H_RESULT]) == 0))

func _lesson_update(m: Dictionary) -> void:
	var step := str(m.step)
	if lesson_view.model.get("phase", "") != m.phase or lesson_view.model.get("step", "") != step:
		_log_line("[lesson] %s %s" % [m.phase, step if step != "" else m.word])
		_lesson_used = _played
	input_ctl.lesson = str(m.hud)
	input_ctl.lesson_taught = {"move": "left", "shoot": "right"}.get(step, "")
	lesson_view.set_model(m)

## Dev (--lesson-auto): does what each goal asks, after a moment to see it.
func _lesson_play(job: SimWorker.Job, me: Vector3) -> void:
	var m := lesson_view.model
	if m.is_empty() or m.phase != "step" or _played - _lesson_used < float(_dev_lesson_wait()):
		return
	if m.step == "emote":
		if input_ctl.emote_items.size() > 0:
			_emote_out = str(input_ctl.emote_items[0].id)
		_lesson_used = _played
		return
	if m.target == null:
		return
	var to := Vector2(float(m.target[0]) - me.x, float(m.target[1]) - me.z)
	if m.step == "shoot":
		job.override_aim = to.normalized()
		job.override_shooting = true
	else:
		job.override_move = to.normalized()

static func _dev_lesson_wait() -> float:
	for arg in DevArgs.list():
		if arg.begins_with("--lesson-wait="):
			return float(arg.substr(14))
	return 1.5

## The result is in and the rest of the match is being watched (the spectate bar says RESULTS).
func watching_after_result() -> bool:
	return frame.size() > SimBridge.H_RESULT and int(frame[SimBridge.H_RESULT]) == 1

func leave_spectating() -> void:
	_spectate_results_out = true

## gameController.leaveMatch (offline): forfeit, then the results at once.
func _leave_match() -> void:
	if not can_leave():
		return
	sim.ui_sound("tap")
	if _popup:
		_popup.hide()
	if _card:
		_card.hide()
	paused = false
	if lesson_view:
		lesson_view.skip()
		return
	_forfeit_out = true

## The app went to the background or lost focus (AppLifecycle onBackground / onBlur -> input.reset()):
## sticks always cancel without firing (online too), and offline pauses on the pause card.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_pause_background()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if input_ctl:
			input_ctl.cancel_sticks()
		_sticks_reset_out = true

func _pause_background() -> void:
	if input_ctl:
		input_ctl.cancel_sticks()
	_sticks_reset_out = true
	if online:
		_log_line("[pause] backgrounded online: the match goes on without this phone")
		return
	if paused or frame.is_empty() or int(frame[SimBridge.H_PHASE]) != 0 or _end_timer < 0.0:
		return
	paused = true
	input_ctl.blocked = true
	if _card == null:
		var layer := CanvasLayer.new()
		layer.layer = 6
		add_child(layer)
		_card = PauseCard.new()
		_card.can_leave = can_leave()
		layer.add_child(_card)
		_card.resume.connect(func() -> void:
			_card.hide()
			_resume())
		_card.leave.connect(_leave_match)
	_card.show()
	_card.queue_redraw()
	_log_line("[pause] backgrounded: the match waits on the pause card")

## Dev: --open-settings-at / --leave-at press what a finger would.
func _dev_settings() -> void:
	if dev_background_at >= 0.0 and _played >= dev_background_at:
		dev_background_at = -1.0
		_pause_background()
	if dev_settings_at >= 0.0 and _played >= dev_settings_at:
		dev_settings_at = -1.0
		_open_settings()
		if _popup and dev_settings_tab != "":
			_popup.show_tab(dev_settings_tab)
	if dev_net_drop_at >= 0.0 and _dev_time() >= dev_net_drop_at and net:
		dev_net_drop_at = -1.0
		net.dev_drop()
	if dev_leave_at >= 0.0 and _dev_time() >= dev_leave_at:
		dev_leave_at = -1.0
		if not paused:
			_open_settings()
		if _popup:
			_popup.leave.emit()

# --- frame access -------------------------------------------------------------------------------

func _actor_base(index: int) -> int:
	return SimBridge.HEADER + index * SimBridge.ACTOR_STRIDE

func _actor_pos(f: PackedFloat64Array, index: int) -> Vector3:
	var o := _actor_base(index)
	return Vector3(f[o + SimBridge.A_X], 0, f[o + SimBridge.A_Z])

## Team chat over the one who said it, 3 s (renderer.showChat): 1.1 over a name, 4.4 over the ground without one.
var _bubbles := {}         # actor index -> [words, seconds left]
func chat_bubble(id: String, words: String) -> void:
	for i in world.actors.size():
		if str(world.actors[i].id) == id:
			_bubbles[i] = [words, 3.0]

func _draw_bubbles(alpha: float, delta: float) -> void:
	damage_numbers.bubbles.clear()
	for i in _bubbles.keys():
		var b: Array = _bubbles[i]
		b[1] -= delta
		if b[1] <= 0.0:
			_bubbles.erase(i)
			continue
		if i >= actor_views.views.size() or not actor_views.views[i].root.visible:
			continue
		var at := _actor_pos_lerp(i, alpha) + Vector3(0, 4.4, 0)
		if i == player_index and damage_numbers.tag_at != null:
			at = (damage_numbers.tag_at as Vector3) + Vector3(0, 1.1, 0)
		elif actor_views.overlays.friend_bars.has(i):
			at = (actor_views.overlays.friend_bars[i] as Vector3) + Vector3(0, 1.62, 0)
		damage_numbers.bubbles.append([at, b[0], Color.hex((int(world.actors[i].color) << 8) | 0xff)])

func _actor_pos_lerp(index: int, alpha: float) -> Vector3:
	if prev_frame.size() != frame.size():
		return _actor_pos(frame, index)
	return _actor_pos(prev_frame, index).lerp(_actor_pos(frame, index), alpha)

# --- building -----------------------------------------------------------------------------------

func _build_environment() -> void:
	# Same light set-up as the web game's ArenaView: haze background and linear fog (150-360),
	# sun 0xfff0d8 x2.45 from (-30, 52, 22); the hemisphere light is done in the island shaders.
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("bcd3df")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color.BLACK
	e.ambient_light_energy = 0.0
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	NeutralTonemap.apply(e, 1.15)
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_DEPTH
	e.fog_light_color = Color("bcd3df")
	e.fog_density = 1.0
	e.fog_depth_begin = 150.0
	e.fog_depth_end = 360.0
	e.fog_depth_curve = 1.0
	e.fog_sky_affect = 0.0
	env.environment = e
	env.compositor = NeutralTonemap.own_pass()
	_environment = e
	add_child(env)
	sun = DirectionalLight3D.new()
	sun.light_color = Color("fff0d8")
	# three.js lights carry no factor of PI; Godot's light colour does (energy x PI), so divide.
	sun.light_energy = 2.45 / PI
	GraphicsQuality.apply_sun(sun)
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_split_1 = 0.55
	sun.directional_shadow_max_distance = 135.0
	add_child(sun)
	# Aimed now, not only per frame: the landing flow takes the island's picture with the frame
	# update paused, and an unaimed sun (looking along -z, level) left the picture lit by the sky
	# alone (measured about half as bright as the live map).
	sun.look_at_from_position(Vector3(-30, 52, 22), Vector3.ZERO, Vector3.UP)

func _multimesh(mesh: Mesh, count: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = count
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	node.material_override = mat
	add_child(node)
	return node

func _add_loot(item: Dictionary) -> void:
	if loot_views == null:
		loot_views = LootViews.new()
		loot_views.looks = looks
		add_child(loot_views)
	loot_views.add_item(item)

func _build_actors(actors: Array) -> void:
	_actor_indices.clear()
	for i in actors.size():
		_actor_indices[str(actors[i].id)] = i
		if actors[i].isPlayer:
			player_index = i
		_placements.append([Vector3.ZERO, 0.0, false, -1, false, false, 1.0, -1.0])
	actor_views = ActorViews.new()
	actor_views.sun_shadows = GraphicsQuality.tier == "high"
	add_child(actor_views)
	actor_views.setup(sim, actors, weapons)
	if not "--no-weapon-skins" in DevArgs.list():
		_skin_lookup()

## Gun skins (live ActorView.weaponSkinFor): asked of the sim only between its worker's jobs.
func _skin_lookup() -> void:
	actor_views.weapon_lookup = func(i: int, id: String, bare := false) -> Variant:
		if worker != null and worker.in_flight:
			return null
		var found := sim.weapon_skin_for(i, id, bare)
		var skin := str(found.skin)
		if skin == "" and not bare:
			return ["", actor_views.weapons.parts(id), true]
		var key := "%s:%s:true%s" % [id, skin, ":bare" if bare else ""]
		var built: Variant = actor_views.weapons.skinned_cached(key)
		if built == null:
			var raw: Variant = looks.get_raw(int(found.look))
			if raw == null:
				return [skin, actor_views.weapons.parts(id), false]
			var t0 := Time.get_ticks_usec()
			built = actor_views.weapons.skinned_from(key, raw.scene, raw.bytes)
			if "--log-skins" in DevArgs.list():
				_log_line("[skin] actor %d %s: %s (Godot side %.1f ms)" % [i, id, skin, (Time.get_ticks_usec() - t0) / 1000.0])
		return [skin, built, true]

func _build_projectiles() -> void:
	projectiles = ProjectileViews.new()
	projectiles.looks = looks
	projectiles.log_anim = "--log-skins" in DevArgs.list()
	add_child(projectiles)
	fx_mirror = FxMirror.new()
	add_child(fx_mirror)
	drop_mirror = SceneMirror.new()
	drop_mirror.on_canvas = true
	drop_mirror.roof_material = island_view.fade_material()
	add_child(drop_mirror)
	elim_scene = FxScene.new()
	elim_scene.library = actor_views.library
	add_child(elim_scene)
	var t0 := Time.get_ticks_usec()
	if not dev_elim_tour.is_empty():
		sim.dev_elim("devElimLooks", ",".join(dev_elim_tour.slice(3)))
	_house_ids = sim.house_ids()
	var prepared := sim.elim_prepare()
	if prepared != "":
		elim_scene.add_descriptors(sim.elim_descriptors())
		_log_line("[elim] %s in %.0f ms: %s, footprint %.0f MB" % [prepared, (Time.get_ticks_usec() - t0) / 1000.0, elim_scene.summary(), DeviceInfo.footprint_mb()])

## What see-through effects are blended over (display_blend.gdshaderinc): the ground's colour at the
## view's middle in the light of now, and the fog.
func _apply_fx_under(exposure: float, sun_color: Color, w: PackedFloat64Array) -> void:
	var ground := overview.ground_at(camera.focus.x, camera.focus.z).srgb_to_linear()
	# Open ground's light now over the morning's the picture was taken in: sun (cosine of its height)
	# and sky, each times the exposure.
	var up := sun_offset.normalized().y
	var sky := Vector3(w[25], w[26], w[27]) * w[31] * _hemi_scale
	var light := (Vector3(sun_color.r, sun_color.g, sun_color.b) * sun.light_energy * PI * up + sky) * exposure
	if _fx_light0 == Vector3.ZERO:
		_fx_light0 = light
	var now := Vector3(ground.r, ground.g, ground.b) * light / _fx_light0
	var under := Color(now.x, now.y, now.z).linear_to_srgb()
	RenderingServer.global_shader_parameter_set("fx_under", Vector3(under.r, under.g, under.b).clamp(Vector3.ONE * 0.06, Vector3.ONE * 0.94))
	RenderingServer.global_shader_parameter_set("fx_exposure", exposure)
	var fog := _environment.fog_light_color
	RenderingServer.global_shader_parameter_set("fx_fog_color", Vector3(fog.r, fog.g, fog.b))
	RenderingServer.global_shader_parameter_set("fx_fog_range", Vector2(_environment.fog_depth_begin, _environment.fog_depth_end))

var _fx_light0 := Vector3.ZERO

## The live renderer's weather outside the meshes (view.ts viewWeather): a nearby bolt's flash on
## the exposure, thick air pulling the fog in and dimming the sun (arena.setWeatherAir), and the
## hazard's screen veil (screenVeil.ts: clear around the player, thick towards the edges).
func _apply_weather(w: PackedFloat64Array) -> void:
	if w.size() < 37 or _environment == null:
		return
	weather_flash_max = maxf(weather_flash_max, w[0])
	weather_presence_max = maxf(weather_presence_max, w[16])
	_night = w[36]
	night_max = maxf(night_max, _night)
	# arena.updateSky: the time of day's sun, hemisphere, haze and exposure (live keys, linear colours).
	var sun_color := Color(w[18], w[19], w[20])
	sun.light_color = sun_color.linear_to_srgb()
	sun_offset = Vector3(w[22], w[23], w[24])
	# The island's shaders hold the morning's hemisphere; the globals scale it to now.
	RenderingServer.global_shader_parameter_set("day_sky", _ratio(Vector3(w[25], w[26], w[27]), MORNING_SKY))
	RenderingServer.global_shader_parameter_set("day_ground", _ratio(Vector3(w[28], w[29], w[30]), MORNING_GROUND))
	RenderingServer.global_shader_parameter_set("day_hemi", w[31] / 1.75 * _hemi_scale)
	var env_intensity: float = w[37] if w.size() > 37 else 0.55
	RenderingServer.global_shader_parameter_set("day_env", env_intensity if _physical_shading else 0.0)
	var haze := Color(w[32], w[33], w[34])
	# renderer: toneMappingExposure (the sky's) += flash x 0.8. The LUT has 1.15 baked in, so scale
	# what goes into it instead.
	_environment.tonemap_exposure = (1.0 / NeutralTonemap.RANGE) * (w[35] + 0.8 * w[0]) / 1.15
	# arena.setWeatherAir: thick air pulls the fog in, towards its colour, and dims the sun.
	var amount := w[1]
	var air := Color(w[2], w[3], w[4])
	_environment.background_color = haze.linear_to_srgb()
	_environment.fog_light_color = haze.lerp(air, amount).linear_to_srgb()
	_environment.fog_depth_begin = lerpf(150.0, w[5], amount)
	_environment.fog_depth_end = lerpf(360.0, w[6], amount)
	sun.light_energy = w[21] / PI * (1.0 - w[7])
	_apply_fx_under(w[35] + 0.8 * w[0], sun_color, w)
	var strength := w[8]
	if strength <= 0.005:
		if _veil:
			_veil.visible = false
		return
	if _veil == null:
		# Drawn in 2D over the finished 3D picture, under the HUD: Godot blends 2D in display (sRGB)
		# values, as three blends this quad over its sRGB canvas (renderOrder 10000, no depth test).
		var layer := CanvasLayer.new()
		layer.layer = 0
		add_child(layer)
		_veil = ColorRect.new()
		_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
		_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var mat := ShaderMaterial.new()
		var shader := ShaderBank.make("""shader_type canvas_item;
uniform vec3 color;
uniform float strength = 0.0;
uniform vec2 center;
uniform float clear_r = 0.2;
uniform float edge_r = 0.6;
void fragment() {
	vec2 ndc = vec2(SCREEN_UV.x * 2.0 - 1.0, 1.0 - SCREEN_UV.y * 2.0);
	vec2 offset = ndc - center;
	offset.x *= (1.0 / SCREEN_PIXEL_SIZE.x) / (1.0 / SCREEN_PIXEL_SIZE.y);
	float a = clamp(strength * smoothstep(clear_r, edge_r, length(offset) * 0.5), 0.0, 1.0);
	// three's colorspace_fragment: the linear colour written as sRGB.
	vec3 v = mix(color * 12.92, 1.055 * pow(color, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), color));
	COLOR = vec4(v, a);
}
""")
		mat.shader = shader
		_veil.material = mat
		layer.add_child(_veil)
	_veil.visible = true
	var m := _veil.material as ShaderMaterial
	# Linear colour out of an unshaded shader: what three's colorspace_fragment writes.
	m.set_shader_parameter("color", Vector3(w[9], w[10], w[11]))
	m.set_shader_parameter("strength", strength)
	m.set_shader_parameter("clear_r", w[12])
	m.set_shader_parameter("edge_r", w[13])
	m.set_shader_parameter("center", Vector2(w[14], w[15]))

## The morning's hemisphere (island shaders' hemi_sky / hemi_ground, linear).
static var MORNING_SKY := IslandView._linear3("e2edff")
static var MORNING_GROUND := IslandView._linear3("6f7c58")

static func _ratio(now: Vector3, morning: Vector3) -> Vector3:
	return Vector3(now.x / maxf(morning.x, 1e-4), now.y / maxf(morning.y, 1e-4), now.z / maxf(morning.z, 1e-4))

func _build_storm() -> void:
	storm_view = StormView.new()
	add_child(storm_view)

func _draw_actors(alpha: float, delta: float) -> PackedFloat64Array:
	var same := prev_frame.size() == frame.size()
	_render_time = dev_anim_time if dev_anim_time != null else _render_time + delta
	for i in _placements.size():
		var o := _actor_base(i)
		var alive := frame[o + SimBridge.A_ALIVE] > 0.5
		var pos := _actor_pos_lerp(i, alpha) if same else _actor_pos(frame, i)
		pos.y = lerpf(prev_frame[o + SimBridge.A_DROP_ALT], frame[o + SimBridge.A_DROP_ALT], alpha) if same else frame[o + SimBridge.A_DROP_ALT]
		var heading := atan2(frame[o + SimBridge.A_FACE_Z], frame[o + SimBridge.A_FACE_X])
		if same:
			var before := atan2(prev_frame[o + SimBridge.A_FACE_Z], prev_frame[o + SimBridge.A_FACE_X])
			heading = before + wrapf(heading - before, -PI, PI) * alpha
		var p: Array = _placements[i]
		p[0] = pos
		p[1] = heading
		p[2] = alive
		p[3] = int(frame[o + SimBridge.A_WEAPON])
		var team := int(frame[o + SimBridge.A_TEAM])
		p[4] = i == player_index or (team >= 0 and team == int(frame[_actor_base(player_index) + SimBridge.A_TEAM]))
		p[5] = (int(frame[o + SimBridge.A_FLAGS]) & SimBridge.FLAG_DOWNED) != 0
		p[6] = frame[o + SimBridge.A_HEALTH] / maxf(1.0, frame[o + SimBridge.A_MAX_HEALTH])
		p[7] = frame[o + SimBridge.A_REVIVE]
	return actor_views.place(_render_time, _placements, camera.focus if camera else Vector3.ZERO, camera.global_transform.basis if camera else Basis(), dev_hide_actors)

## The worker's frame input (view.ts viewFrame): [time, dt, view width, view height] then the actors.
func _view_input(actors: PackedFloat64Array, delta: float) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(actors.size() + 3)
	out[0] = actors[0]
	out[1] = delta
	var size := get_viewport().get_visible_rect().size
	out[2] = size.x
	out[3] = size.y
	for i in range(1, actors.size()):
		out[i + 3] = actors[i]
	return out

func _fx_input(delta: float) -> PackedFloat64Array:
	var input := PackedFloat64Array()
	input.resize(34)
	input[0] = delta
	var t := camera.global_transform
	var b := t.basis
	var cols := [b.x, b.y, b.z]
	for c in 3:
		input[1 + c * 4] = cols[c].x
		input[2 + c * 4] = cols[c].y
		input[3 + c * 4] = cols[c].z
		input[4 + c * 4] = 0.0
	input[13] = t.origin.x
	input[14] = t.origin.y
	input[15] = t.origin.z
	input[16] = 1.0
	var p := camera.get_camera_projection()
	var pc := [p.x, p.y, p.z, p.w]
	for c in 4:
		input[17 + c * 4] = pc[c].x
		input[18 + c * 4] = pc[c].y
		input[19 + c * 4] = pc[c].z
		input[20 + c * 4] = pc[c].w
	input[33] = player_index
	return input

func _draw_projectiles(alpha: float) -> void:
	projectiles.draw(frame, prev_frame, alpha)

func _draw_storm() -> void:
	storm_view.draw(frame)
	# The minimap follows the drawn player (interpolated) and shows the storm as the frame has it.
	var mm := input_ctl.minimap
	# Watching a teammate, the minimap is theirs (minimap.ts draws getPlayer: the followed actor).
	var shown := _hud_actor()
	var me := _actor_pos_lerp(shown, clampf(_display_alpha, 0.0, 1.0))
	var o := SimBridge.HEADER + shown * SimBridge.ACTOR_STRIDE
	mm.player = Vector2(me.x, me.z)
	mm.facing = Vector2(frame[o + 2], frame[o + 3])
	mm.airborne = frame[o + SimBridge.A_DROP_ALT] > 0.0 and frame[o + SimBridge.A_DROP_TOUCHDOWN] <= 0.0
	mm.alive = frame[o + 10] > 0.5
	mm.storm_center = Vector2(frame[SimBridge.H_STORM_X], frame[SimBridge.H_STORM_Z])
	mm.storm_radius = frame[SimBridge.H_STORM_R]
	mm.target_center = Vector2(frame[SimBridge.H_STORM_TX], frame[SimBridge.H_STORM_TZ])
	mm.target_radius = frame[SimBridge.H_STORM_TR]
	mm.show_target = mm.target_radius > 0.0 and mm.target_radius < mm.storm_radius - 0.5 and frame[SimBridge.H_STORM_TARGET_HIDDEN] < 0.5
	# minimap.ts drawRoyaleTeammates: your teammates still in (Duo, Squad), in the team's colour.
	mm.mates.clear()
	var my_team := int(frame[o + SimBridge.A_TEAM])
	if team_size > 1 or online:
		for i in _placements.size():
			if i == shown:
				continue
			var ob := _actor_base(i)
			if int(frame[ob + SimBridge.A_TEAM]) != my_team or my_team < 0 or frame[ob + SimBridge.A_ALIVE] < 0.5:
				continue
			var at := _actor_pos_lerp(i, clampf(_display_alpha, 0.0, 1.0))
			var aloft := frame[ob + SimBridge.A_DROP_ALT] > 0.0 and frame[ob + SimBridge.A_DROP_TOUCHDOWN] <= 0.0
			mm.mates.append({
				"pos": Vector2(at.x, at.z),
				"downed": (int(frame[ob + SimBridge.A_FLAGS]) & SimBridge.FLAG_DOWNED) != 0,
				"target": Vector2(frame[ob + SimBridge.A_DROP_TX], frame[ob + SimBridge.A_DROP_TZ]) if aloft else null,
			})
	mm.team_color = TEAM_COLORS[maxi(0, my_team) % TEAM_COLORS.size()]
	var dt := get_process_delta_time()
	mm.refresh(dt)
	if input_ctl.map_window.open:
		var full := input_ctl.map_window.map
		for key in ["player", "facing", "alive", "storm_center", "storm_radius", "target_center", "target_radius", "show_target", "mates", "team_color"]:
			full.set(key, mm.get(key))
		full.refresh(dt)

func _apply_events(batch: Dictionary) -> void:
	for id in batch.lootRemoved:
		if loot_views:
			loot_views.remove_item(id)
	for item in batch.lootAdded:
		_add_loot(item)
	if loot_views:
		for id in batch.get("lootProgress", {}):
			loot_views.set_progress(id, int(batch.lootProgress[id]))
	damage_numbers.handle_events(batch.events)
	if flash_lights:
		flash_lights.handle_events(batch.events, frame, _actor_indices, _actor_pos(frame, _hud_actor()), _night)
	for e in batch.events:
		match e.type:
			"coverDamaged":
				island_view.set_cover_health(e.coverId, e.hp, e.maxHp, e.get("fall", {}))
			"coverBroken":
				island_view.set_cover_health(e.coverId, 0.0, 1.0)

## Appends to user://perf.log (the app's Documents folder on iOS; tools/ios-log.sh copies it off).
## Dev (--tex-report): every distinct texture the scene's materials and nodes use, largest first,
## once 30 s into the match (scripts can't list video memory itself).
func _texture_report() -> void:
	var seen := {}
	_collect_textures(get_tree().root, seen)
	var rows: Array = []
	var total := 0
	for tex: Texture2D in seen.values():
		var img := tex.get_image()
		var bytes := 0
		var fmt := "?"
		if img:
			bytes = img.get_data_size()
			fmt = str(img.get_format())
			if img.has_mipmaps():
				fmt += " mips"
		rows.append([bytes, tex.get_width(), tex.get_height(), fmt, tex.resource_path if tex.resource_path != "" else tex.get_class() + " " + tex.resource_name])
		total += bytes
	rows.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) > int(b[0]))
	_log_line("[tex] %d textures, %.1f MB (CPU-side image sizes)" % [rows.size(), total / 1048576.0])
	for i in mini(40, rows.size()):
		var r: Array = rows[i]
		_log_line("[tex] %6.2f MB %dx%d fmt %s %s" % [int(r[0]) / 1048576.0, r[1], r[2], r[3], r[4]])

func _collect_textures(n: Node, seen: Dictionary) -> void:
	var mats: Array = []
	if n is GeometryInstance3D:
		var g := n as GeometryInstance3D
		if g.material_override: mats.append(g.material_override)
		if g.material_overlay: mats.append(g.material_overlay)
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if mi.mesh:
			for si in mi.mesh.get_surface_count():
				var m := mi.get_active_material(si)
				if m: mats.append(m)
	if n is MultiMeshInstance3D and (n as MultiMeshInstance3D).multimesh and (n as MultiMeshInstance3D).multimesh.mesh:
		var mm := (n as MultiMeshInstance3D).multimesh.mesh
		for si in mm.get_surface_count():
			var m2 := mm.surface_get_material(si)
			if m2: mats.append(m2)
	if n is CanvasItem and (n as CanvasItem).material:
		mats.append((n as CanvasItem).material)
	for prop in ["texture", "texture_normal", "stream"]:
		if prop in n:
			var v: Variant = n.get(prop)
			if v is Texture2D: seen[(v as Texture2D).get_rid()] = v
	for m: Material in mats:
		_material_textures(m, seen)
	# UiScreen keeps its pictures in a dictionary, not in nodes.
	if "_tex" in n and n.get("_tex") is Dictionary:
		for v: Variant in (n.get("_tex") as Dictionary).values():
			if v is Texture2D: seen[(v as Texture2D).get_rid()] = v
	for c in n.get_children():
		_collect_textures(c, seen)

func _material_textures(m: Material, seen: Dictionary) -> void:
	if m is BaseMaterial3D:
		for t in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_ORM, BaseMaterial3D.TEXTURE_EMISSION, BaseMaterial3D.TEXTURE_ROUGHNESS, BaseMaterial3D.TEXTURE_METALLIC]:
			var tx := (m as BaseMaterial3D).get_texture(t)
			if tx: seen[tx.get_rid()] = tx
	elif m is ShaderMaterial and (m as ShaderMaterial).shader:
		for u in (m as ShaderMaterial).shader.get_shader_uniform_list():
			var v: Variant = (m as ShaderMaterial).get_shader_parameter(u.name)
			if v is Texture2D: seen[(v as Texture2D).get_rid()] = v
	if m.next_pass:
		_material_textures(m.next_pass, seen)

func _log_line(line: String) -> void:
	printerr(line)  # stderr is unbuffered: shows up in `devicectl ... launch --console`
	var f := FileAccess.open("user://perf.log", FileAccess.READ_WRITE if FileAccess.file_exists("user://perf.log") else FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line(line)

func _update_hud() -> void:
	var o := _actor_base(player_index)
	var weapon_name: String = weapons[int(frame[o + SimBridge.A_WEAPON])] if int(frame[o + SimBridge.A_WEAPON]) >= 0 else "-"
	var state := int(frame[o + SimBridge.A_WEAPON_STATE])
	var mem := DeviceInfo.footprint_mb()
	_mem_log_timer -= get_process_delta_time()
	if _mem_log_timer <= 0.0:
		_mem_log_timer = 5.0
		var line := "[mem] t %.0f s footprint %.0f MB peak %.0f MB fps %d alive %d frame %.1f ms pose %.1f ms heap %.0f video %.0f sound pump %.2f ms (max %.1f) sim %.2f ms" % [Time.get_ticks_msec() / 1000.0, mem, DeviceInfo.footprint_peak_mb(), Engine.get_frames_per_second(), int(frame[SimBridge.H_ALIVE]), frame_ms_avg, pose_ms, OS.get_static_memory_usage() / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, audio_ms_sum / maxf(1.0, audio_ms_n), audio_ms_max, sim_ms_sum / maxf(1.0, sim_ms_n)]
		var vp := get_viewport().get_viewport_rid()
		line += "  drawn: seen %d calls %dk triangles, shadows %d calls %dk" % [
			RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
			RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME) / 1000,
			RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
			RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME) / 1000]
		sim_ms_sum = 0.0
		sim_ms_n = 0
		if GameAudio.instance:
			line += GameAudio.instance.late_line()
		audio_ms_sum = 0.0
		audio_ms_n = 0
		audio_ms_max = 0.0
		_log_line(line)
	hud.text = "mem %.0f MB (peak %.0f)   " % [mem, DeviceInfo.footprint_peak_mb()] + "Alive %d   HP %d   %s %d/%d%s\nphase %s   fps %d   frame %.1f ms   sim %.1f ms (worst step %.1f)   pose %.1f ms   fx %.1f ms" % [
		int(frame[SimBridge.H_ALIVE]), int(frame[o + SimBridge.A_HEALTH]),
		weapon_name if state == 0 else ("fists" if state == 2 else weapon_name + " (back)"),
		int(frame[o + SimBridge.A_AMMO]), int(frame[o + SimBridge.A_RESERVE]),
		"  reloading" if int(frame[o + SimBridge.A_FLAGS]) & SimBridge.FLAG_RELOADING else "",
		SimBridge.PHASES[int(frame[SimBridge.H_PHASE])], Engine.get_frames_per_second(), frame_ms_avg, step_ms_worst, frame[SimBridge.H_STEP_MS], pose_ms, fx_ms]

## Dev (--test-touch): presses the move stick and drags it right, then the fire stick up, through
## the same input events a phone sends, and logs where the player went and whether they fired.
func _touch_test() -> void:
	await get_tree().create_timer(1.0).timeout
	var k := input_ctl.ui_scale
	var lc := input_ctl.layout.left_stick.get_center() * k
	var rc := input_ctl.layout.right_stick.get_center() * k
	var start := _actor_pos(frame, player_index)
	_touch(0, lc, true)
	_drag(0, lc + Vector2(40, 0) * k)
	await get_tree().create_timer(1.5).timeout
	var moved := _actor_pos(frame, player_index) - start
	_touch(0, lc, false)
	_touch(1, rc, true)
	_drag(1, rc + Vector2(0, -40) * k)
	await get_tree().create_timer(1.0).timeout
	var flags := int(frame[SimBridge.HEADER + player_index * SimBridge.ACTOR_STRIDE + 11])
	var aim := Vector2(frame[SimBridge.HEADER + player_index * SimBridge.ACTOR_STRIDE + 4], frame[SimBridge.HEADER + player_index * SimBridge.ACTOR_STRIDE + 5])
	_touch(1, rc, false)
	_log_line("[touch-test] moved %.2f,%.2f  aim %.2f,%.2f  shooting %s  hud reload %s ammo %s" % [moved.x, moved.y, aim.x, aim.y, (flags & SimBridge.FLAG_SHOOTING) != 0, input_ctl.model.get("reload"), input_ctl.model.get("ammo")])

func _touch(index: int, at: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = at
	e.pressed = pressed
	Input.parse_input_event(e)

func _drag(index: int, at: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = at
	Input.parse_input_event(e)

func _damage_test(at_frame: int) -> void:
	for i in at_frame:
		await get_tree().process_frame
	var me := _actor_pos(frame, player_index)
	var pid := damage_numbers.player_id
	damage_numbers.handle_events([
		{"type": "actorDamaged", "actorId": "dummy", "sourceActorId": pid, "amount": 23.4, "position": {"x": me.x + 3.0, "z": me.z}},
		{"type": "actorDamaged", "actorId": pid, "sourceActorId": "dummy", "amount": 12.0, "position": {"x": me.x, "z": me.z}},
	])

## Dev timings: match time offline; online, wall-clock seconds since the match was built (the
## server's clock runs on whatever this machine's frame rate does).
func _dev_time() -> float:
	return (Time.get_ticks_msec() - _built_ms) / 1000.0 if online else _played

var _drain: ColorRect
var _drain_amount := 0.0

## spectate.css #game filter: the death cam's colour drain, fading over 600 ms (ease-out). Only
## on screen (a screen copy each frame) while it shows.
func _update_drain(delta: float) -> void:
	var stage := int(frame[SimBridge.H_SPECTATE]) if frame.size() > SimBridge.H_SPECTATE else 0
	var goal := 1.0 if stage == 1 else 0.0
	if _drain == null:
		if goal == 0.0:
			return
		var layer := CanvasLayer.new()
		layer.layer = 0
		add_child(layer)
		_drain = ColorRect.new()
		_drain.set_anchors_preset(Control.PRESET_FULL_RECT)
		_drain.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/death_cam.gdshader")
		_drain.material = mat
		layer.add_child(_drain)
	# transition: filter 600ms ease-out (approached at a rate that settles in about that long).
	_drain_amount = move_toward(_drain_amount, goal, delta / 0.6)
	var shown := 1.0 - pow(1.0 - _drain_amount, 2.0) if goal > 0.0 else _drain_amount * _drain_amount
	(_drain.material as ShaderMaterial).set_shader_parameter("amount", shown)
	_drain.visible = _drain_amount > 0.001
	if stage != _spectate_stage:
		_log_line("[spectate] stage %d at %.1f s" % [stage, _played])
		_spectate_stage = stage

## The actor the HUD and minimap show: you, or the teammate you watch (frame H_FOLLOW).
func _hud_actor() -> int:
	if frame.size() > SimBridge.H_FOLLOW:
		var f := int(frame[SimBridge.H_FOLLOW])
		if f >= 0 and f < _placements.size():
			return f
	return player_index

## camera.ts anchor (queries.ts aliveFallback): you; once you are out of a Duo / Squad match, a
## teammate still in the fight. (Solo keeps the camera where you fell: the results come at once.)
func _follow_pos(alpha: float) -> Vector3:
	var o := _actor_base(player_index)
	if team_size > 1 and frame[o + SimBridge.A_ALIVE] < 0.5:
		var my_team := int(frame[o + SimBridge.A_TEAM])
		for i in _placements.size():
			var ob := _actor_base(i)
			if i != player_index and my_team >= 0 and int(frame[ob + SimBridge.A_TEAM]) == my_team and frame[ob + SimBridge.A_ALIVE] > 0.5:
				return _actor_pos_lerp(i, alpha)
	return _actor_pos_lerp(player_index, alpha)

func model_alive() -> bool:
	return frame.size() > 0 and frame[_actor_base(player_index) + SimBridge.A_ALIVE] > 0.0

func _player_aloft() -> bool:
	return frame.size() > 0 and frame[_actor_base(player_index) + SimBridge.A_DROP_ALT] > 0.05

## Dev (--scenes=FOLDER,NAME:SECONDS,...): set pieces (tools/sim/scenes.mjs), one picture each.
var dev_scenes: PackedStringArray = []
var _scene_t := -1.0
func _scene_tour(delta: float, job: SimWorker.Job) -> void:
	if dev_scenes.size() < 2:
		DevArgs.over(get_tree())
		return
	var parts := dev_scenes[1].split(":")
	if _scene_t < 0.0:
		job.dev_elim = ["devScene", parts[0]]
		if parts[0].begins_with("map-") != input_ctl.map_window.open:
			input_ctl.map_window.toggle()
		_scene_t = 0.0
		return
	_scene_t += delta
	if _scene_t >= float(parts[1]):
		var path := "%s/%s.png" % [dev_scenes[0], parts[0]]
		RenderingServer.frame_post_draw.connect(func() -> void: get_viewport().get_texture().get_image().save_png(path), CONNECT_ONE_SHOT)
		dev_scenes.remove_at(1)
		_scene_t = -1.0

func _elim_tour(delta: float, job: SimWorker.Job) -> void:
	if _tour_at >= dev_elim_tour.size() - 3:
		return   # (done; an iPhone app does not quit itself)
	var id := dev_elim_tour[3 + _tour_at]
	var spot := dev_elim_tour[1] + "," + dev_elim_tour[2]
	var was := _tour_t
	_tour_t += delta
	if was == -2.0:
		job.dev_elim = ["devElimPlace", spot + ",20"]
		camera.snap_to(Vector3(float(dev_elim_tour[1]), 0, float(dev_elim_tour[2])))
		return
	if was < -0.5 and _tour_t >= -0.5:
		var wears := ""
		for arg in DevArgs.list():
			if arg.begins_with("--elim-victim="):
				wears = arg.substr(14)
		job.dev_elim = ["devElimKill", id + "," + spot + ("," + wears if wears != "" else "")]
		_tour_t = 0.0
		return
	# (The kill's own job already plays the first 1/60 s, and a picture shows the job before: even.)
	if _tour_t > 0.0 and _tour_shot < ELIM_TIMES.size() and _tour_t >= ELIM_TIMES[_tour_shot] - 0.001:
		DirAccess.make_dir_recursive_absolute(dev_elim_tour[0])
		var path := "%s/%s-%d.jpg" % [dev_elim_tour[0], id, _tour_shot]
		_tour_shot += 1
		RenderingServer.frame_post_draw.connect(func() -> void: get_viewport().get_texture().get_image().save_jpg(path, 0.9), CONNECT_ONE_SHOT)
	if _tour_t >= ELIM_TIMES[-1] + 2.5:
		_tour_at += 1
		_tour_shot = 0
		_tour_t = -2.0
		if _tour_at >= dev_elim_tour.size() - 3:
			DevArgs.over(get_tree())
