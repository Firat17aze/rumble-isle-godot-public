# The app root: one JavaScript runtime (the live game's code) for the app's whole life, and one match
# after another. --matches=N quits after N (memory soak runs); without it matches go on forever.
extends Node

const MatchView := preload("res://scripts/match/match_view.gd")

## Dev: language switches done by --lang-tour (it outlives the restarts).
static var _lang_tours := 0
var sim: SimBridge
var audio: GameAudio
var match_node: Node
var net: NetBridge
## Dev (--net-trial): matches are the server's (the lobby waits for one to start).
var net_play := false
var _online_waiting := false
## The server seated this player in a room's landing selection: the lobby gives way to it.
var _online_landing := false
var matches_done := 0
var max_matches := 0
## The account's server (a local copy: --server=URL or --net-trial=URL); "" plays offline.
var account_url := ""
const LiveUpdate := preload("res://scripts/boot/live_update.gd")
var _live_updater: LiveUpdater
var _lobby_view: LobbyView
var _lobby_screen: LobbyScreen

func _ready() -> void:
	# (On in project.godot only for what Godot prepares first: render/pipeline_bank.gd. The screen itself is not.)
	get_tree().root.use_hdr_2d = false
	for arg in DevArgs.list():
		if arg.begins_with("--matches="):
			max_matches = int(arg.substr(10))
	# Matches play themselves in test builds: keep the phone's screen on (no auto-lock).
	DisplayServer.screen_set_keep_on(true)
	# Dev (--no-vsync): frames not tied to the display (a sleeping Mac display throttles real-time runs to ~2 fps).
	if "--no-vsync" in DevArgs.list():
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	# The player's settings (saved on the device) and language, before anything says a word.
	Lap.reset()
	GameSettings.load_saved()
	Words.load_language()
	Lap.mark("app: settings + words")
	sim = SimBridge.new()
	for arg in DevArgs.list():
		if arg.begins_with("--js-gc-every="):
			# Dev: the clean-up asked for every so many seconds (with --js-made-here its bursts of slow frames come back: js_runtime.cpp).
			var again := Timer.new()
			again.wait_time = float(arg.substr(14))
			again.autostart = true
			again.timeout.connect(sim.collect_garbage)
			add_child(again)
	Lap.mark("app: sim.js")
	if sim.error != "":
		# (A live update that breaks this is undone at the next start: it never gets to ready.)
		push_error("sim failed: " + sim.error)
		return
	# An update of the live app: what live kept only in its web view comes over, once (before anything reads the files).
	if _live_import():
		GameSettings.load_saved()
		Words.load_language()
	# Live updates (boot/live_update.gd): the version running counts as good once the game has run a few seconds.
	get_tree().create_timer(LiveUpdate.READY_SECONDS).timeout.connect(LiveUpdate.mark_ready)
	_dev_taps()
	GameSettings.apply_engine()
	# Edge smoothing is picked once, at launch (live: the WebGL context's antialias).
	if GraphicsQuality.tier == "low":
		get_tree().root.msaa_3d = Viewport.MSAA_DISABLED
	var heat := Timer.new()
	heat.wait_time = 2.0
	heat.autostart = true
	heat.timeout.connect(GraphicsQuality.poll)
	add_child(heat)
	if not ("--mute" in DevArgs.list()):
		audio = GameAudio.new()
		audio.sim = sim
		add_child(audio)
		Lap.mark("app: audio")
	sim.settings_apply(GameSettings.for_sim())
	var px := get_viewport().get_visible_rect().size
	sim.view_size(px / UiScreen.css_scale(px))
	var start_profile := _load_profile()
	_apply_character(_character_of(start_profile))
	# The quick emote menu's dances (save.loadout.favoriteEmotes; a profile without them keeps the
	# new account's).
	sim.set_emote_loadout((start_profile.loadout as Dictionary).get("favoriteEmotes"), (start_profile.inventory as Dictionary).get("ownedEmotes"))
	# The parachute the player flies (save.loadout.parachuteId) and their gun skins (weaponSkinIds).
	sim.set_player_parachute(_parachute_of(start_profile))
	sim.set_player_elimination_effect(_effect_of(start_profile))
	sim.set_player_weapon_skins((start_profile.loadout as Dictionary).get("weaponSkinIds", {}))
	net = NetBridge.new()
	net.sim = sim
	add_child(net)
	# The account (account.ts: live AccountSession): its stored session, else a new guest; the
	# server's name, level, wallet and inventory come into the profile (_account_poll).
	var app_version := str(ProjectSettings.get_setting("application/config/version", ""))
	for arg in DevArgs.list():
		if arg.begins_with("--server="):
			account_url = arg.substr(9)
		elif arg.begins_with("--net-trial="):
			account_url = arg.substr(12)
		elif arg.begins_with("--app-version="):
			app_version = arg.substr(14)
	if account_url == "" and DevArgs.by_hand():
		account_url = _test_server()
	_native_start()
	if account_url != "":
		sim.account_start(account_url, _read_json("user://account.json"), app_version)
		sim.friend_link_start(sim.first_step(start_profile) != "")
		_lobby_save(start_profile)
		_dev_party()
		_dev_player()
		_log("[account] start %s" % account_url)
	else:
		# Still load local account store so offline Discord invite / reward state persists.
		sim.account_start("", _read_json("user://account.json"), app_version)
	_sync_whats_new_save(start_profile)
	if "--whats-new-reset" in DevArgs.list():
		sim.whats_new_do({"op": "debug-reset"})
	# With a game server (--server=URL, or the older --net-trial=URL: local copies only), the battle
	# royale is played online as live plays it (gameController.start: START searches; a device-only
	# match only in a build with no server).
	net_play = account_url != ""
	net.online_match_started.connect(func() -> void: _online_waiting = true)
	_setup_dev_update()
	var bank := PipelineBank.new()
	bank.playing = func() -> bool: return _loading == null and match_node is MatchView and (match_node as MatchView).visible and not (match_node as MatchView)._waiting
	bank.covered = func() -> bool: return _loading != null and _loading.solid()
	add_child(bank)
	var made_up: Variant = _dev_json("--results=", null)
	if not (made_up is Dictionary) and _has_results_pass() and not net_play and not ("--no-lobby" in DevArgs.list() or "--no-landing" in DevArgs.list() or "--lesson" in DevArgs.list() or max_matches > 0):
		# Live gameController.ts debugResults({ pass: true }) defaults.
		made_up = {"outcome": "defeat", "placement": 14, "eliminations": 2, "damageDealt": 340, "survivalTimeSeconds": 168, "xpEarned": 55, "currencyEarned": 15}
	_setup_notifications(start_profile, made_up is Dictionary or "--lesson" in DevArgs.list() or (not net_play and ("--no-lobby" in DevArgs.list() or "--no-landing" in DevArgs.list())))
	if made_up is Dictionary:
		_dev_results(made_up)
	elif "--lesson" in DevArgs.list():
		_lesson("replay" if "--lesson-replay" in DevArgs.list() else "first")
	elif not net_play and ("--no-lobby" in DevArgs.list() or "--no-landing" in DevArgs.list()):
		_start()
	else:
		_open_game()
	if _dev_update_required:
		_sync_update_overlay()

# --- The first launch (live ui/screens/tutorial.ts FirstLaunchFlow, gameController's first launch) ---------

## The loading screen, over everything (LoadingScreen); null when it is not up.
var _loading: LoadingScreen
var _name_screen: NameScreen
## Waiting for the forced first match (its loading screen is up): the lobby's own search stands aside.
var _first_searching := false
var _first_problem := {}

## A name first, then the lesson, then the first match; a player who has them: the lobby.
func _open_game() -> void:
	var p := _load_profile()
	match sim.first_step(p):
		"handle":
			_name_first()
		"tutorial":
			_lesson("first")
		_:
			if bool(p.get("firstMatchPending", false)):
				_first_match()
			else:
				_show_lobby()

func _cover(o: Dictionary) -> void:
	var view := sim.loading_view(o)
	if view.is_empty():
		return
	if _loading == null:
		var layer := CanvasLayer.new()
		layer.layer = 90
		add_child(layer)
		var screen := LoadingScreen.new()
		layer.add_child(screen)
		screen.sound.connect(func(n: String) -> void:
			if audio:
				sim.ui_sound(n))
		screen.gone.connect(func() -> void:
			if _loading == screen:
				_loading = null
			layer.queue_free())
		_loading = screen
	_loading.show_view(view)
	_log("[loading] %s: %s" % [view.chip, view.title])
	get_tree().create_timer(0.6).timeout.connect(func() -> void:
		if _loading != null:
			sim.news_dates())

## shell.ts coverReturn: from a match or the results to the lobby (not from the landing), at least 4 s, until it is up.
func _cover_return() -> void:
	if _auto() and not "--covers" in DevArgs.list():   # (dev: the runs that play themselves go without, but for this)
		return
	_cover({"kind": "return"})
	_uncover()

## Lifts it once it has been up long enough; done when it is gone.
func _uncover() -> void:
	if _loading == null:
		return
	var screen := _loading
	screen.finish()
	while is_instance_valid(screen) and _loading == screen and not screen.view.is_empty() and screen.finishing():
		await get_tree().process_frame

## Waits `t` seconds (the cover's fade in, so what goes is not seen going).
func _pause(t: float) -> void:
	await get_tree().create_timer(t, true, false, true).timeout

func _account_up() -> bool:
	return account_url == "" or _account_status == "online"

## "Choose your name" over the beach with nobody on it.
func _name_first() -> void:
	if account_url != "":
		sim.lobby_place("welcome")
	if audio:
		sim.audio_screen("home")
	Lap.mark("app: before beach")
	var view := LobbyView.new()
	view.sim = sim
	view.title = true
	add_child(view)
	Lap.mark("app: beach")
	_log("[first] the beach, footprint %.0f MB" % DeviceInfo.footprint_mb())
	# An account that comes back with its name (or that has played) skips what it has already done.
	# FirstLaunchFlow (gameController.ts / tutorial.ts blocked): while an update is required, wait
	# on the beach without opening the name screen.
	while true:
		var wait_until := Time.get_ticks_msec() + 3500
		while not _account_up() and not _update_required() and Time.get_ticks_msec() < wait_until:
			await get_tree().process_frame
		if not _update_required():
			break
		while _update_required():
			await get_tree().process_frame
	if sim.first_step(_load_profile()) == "handle":
		var layer := CanvasLayer.new()
		layer.layer = 5
		add_child(layer)
		var screen := NameScreen.new()
		screen.sim = sim
		screen.words = sim.name_words(str(_load_profile().get("name", "")))
		for arg in DevArgs.list():
			if arg.begins_with("--keyboard="):
				screen.test_keyboard = float(arg.substr(11))
			elif arg.begins_with("--name="):
				# Dev (--name=WORDS@S[,go]): typed S seconds in, then Continue.
				var v := arg.substr(7).split("@")
				var w := v[1].split(",")
				get_tree().create_timer(float(w[0])).timeout.connect(func() -> void:
					if is_instance_valid(screen):
						screen.type(v[0])
						if w.size() > 1:
							screen.submit())
		layer.add_child(screen)
		_name_screen = screen
		screen.asked.connect(func(value: String) -> void:
			_log("[first] asking for %s" % value)
			sim.name_claim(value))
		var handle: String = await screen.claimed
		_name_screen = null
		var p := _load_profile()
		if handle != "":
			p.handle = handle
			p.name = handle
			_save_profile(p)
			_log("[first] name %s" % handle)
		# tutorial.ts onAccountReady: ask for notifications once the player has a name / restored account.
		_ask_notifications_once()
		_cover({"kind": "arrive", "name": str(p.get("name", ""))})
		await _pause(0.3)
		layer.queue_free()
	else:
		_ask_notifications_once()
		_cover({"kind": "arrive", "name": str(_load_profile().get("name", ""))})
		await _pause(0.3)
	view.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	sim.collect_garbage()
	var until := Time.get_ticks_msec() + 7000
	while not _account_up() and not _update_required() and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	_open_game()
	if is_instance_valid(_lobby_screen):
		_uncover()

## Plays the lesson: "first" (no Skip, the first match follows) or "replay" (Skip; back to the lobby).
func _lesson(run: String) -> void:
	get_viewport().disable_3d = false
	var view := MatchView.new()
	view.sim = sim
	view.net = net
	view.lesson = run
	view.notifications_toggled.connect(_on_notifications_toggled)
	match_node = view
	Lap.reset()
	add_child(view)
	Lap.mark("lesson: match view")
	_screen_sound("match")
	_log("[lesson] %s, footprint %.0f MB" % [run, DeviceInfo.footprint_mb()])
	await _uncover()
	view.lesson_hold = false
	var skipped: bool = await view.lesson_done
	var after := sim.after_tutorial(_load_profile(), run)
	var p := _load_profile()
	for k in ["tutorialDone", "firstMatchPending"]:
		p[k] = after.save[k]
	_save_profile(p)
	if run == "first":
		# gameController.ts finishTutorial: brand-new players learn the new aiming in the tutorial.
		sim.whats_new_do({"op": "tutorial-first-done"})
	var rounds := int(_dev_json("--lesson-rounds=", 1))
	_lesson_round += 1
	var first: bool = str(after.next) == "first-match" and not "--lesson" in DevArgs.list()
	if first and net_play:
		_cover(_search_view(p))
	else:
		_cover({"kind": "return"})
	await _pause(0.3)
	match_node = null
	view.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	sim.collect_garbage()
	_log("[lesson] over (%s), footprint %.0f MB, %s, objects %d, nodes %d" % ["skipped" if skipped else "played", DeviceInfo.footprint_mb(), _mem(), Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	if _lesson_round < rounds:
		_lesson(run)
	elif first:
		_first_match()
	else:
		_show_lobby()
		_uncover()

var _lesson_round := 0

func _search_view(p: Dictionary, rejoin := false) -> Dictionary:
	return {"kind": "search", "mode": _royale_mode(p), "rejoin": rejoin}

static func _royale_mode(p: Dictionary) -> String:
	var mode := str(p.get("mode", "solo-bots"))
	return mode if mode in ["solo-bots", "duo-royale", "squad-royale"] else "solo-bots"

## The battle royale after the lesson (startFirstMatch): a search that can't be called off, under its
## loading screen; also on every launch while it is still to play. Without a server it is played here.
func _first_match() -> void:
	var p := _load_profile()
	p["mode"] = _royale_mode(p)
	p["ranked"] = false
	_save_profile(p)
	if not net_play:
		_start()
		_uncover()
		return
	_first_searching = true
	_first_problem = {}
	if _loading == null or _loading.leaving():
		_cover(_search_view(p))
	sim.lobby_place("home")
	sim.set_online_mode(str(p.mode), bool(p.get("fill", true)), false, true)
	var waited := false
	var problem := {}
	var update_blocked := false
	var r := sim.online_start(false)
	_log("[first] match: %s" % r.get("state", "unreachable"))
	while true:
		await get_tree().process_frame
		if _online_waiting:
			break   # (the server put this player back into the match the app was closed in)
		if _update_required():
			update_blocked = true
			break
		if not _first_problem.is_empty():
			problem = _first_problem
			break
		var s := sim.online_search()
		match str(r.get("state", "unreachable")):
			"searching":
				if s.get("lost", false):
					problem = s
					break
				if s.get("landing", false):
					_online_landing = true
					break
			"connecting":
				if s.get("connected", false) and not waited:
					waited = true
					r = sim.online_start(true)
					_log("[first] match: %s" % r.get("state", "unreachable"))
			"update":
				_account_status = "update-required"
				update_blocked = true
				break
			_:
				problem = r
		if not problem.is_empty() or _online_landing:
			break
	_first_searching = false
	_first_problem = {}
	if update_blocked:
		_show_lobby()
		_uncover()
		_sync_update_overlay()
		return
	if not problem.is_empty():
		# A problem lifts the cover: the lobby, with what went wrong. START searches again.
		_log("[first] no match: %s" % problem.get("title", ""))
		_show_lobby()
		_uncover()
		_overlay_for = "problem"
		_matchmaking().show_problem(str(problem.get("title", "")), str(problem.get("detail", "")), str(problem.get("ok", Words.t("OK"))))
		return
	_log("[first] %s" % ("landing selection" if _online_landing else "match started"))
	_start()

## Dev (--tap-at=T,x,y; several allowed): a finger taps the screen T seconds after start, at x,y as
## fractions of the window (the touch goes through the viewport as a phone's would).
## --drag-at=T,x0,y0,x1,y1[,hold]: a finger goes down, slides over 0.3 s, holds `hold` s, lifts.
func _dev_taps() -> void:
	# (--tap-first: as the first finger, for screens that follow only that one.)
	var finger := 0 if "--tap-first" in DevArgs.list() else 9
	for arg in DevArgs.list():
		var drag := arg.begins_with("--drag-at=")
		if not (arg.begins_with("--tap-at=") or drag):
			continue
		var v := arg.substr(arg.find("=") + 1).split(",")
		var t := float(v[0])
		var a := Vector2(float(v[1]), float(v[2]))
		var b := Vector2(float(v[3]), float(v[4])) if drag else a
		get_tree().create_timer(t, true, false, true).timeout.connect(func() -> void:
			var px := get_viewport().get_visible_rect().size
			var down := InputEventScreenTouch.new()
			down.index = finger
			down.position = a * px
			down.pressed = true
			Input.parse_input_event(down)
			# (A tap is 0.1 s: the Mark button opens the map from 0.4 s on.)
			for i in (6 if drag else 2):
				await get_tree().create_timer(0.05, true, false, true).timeout
				if drag:
					var move := InputEventScreenDrag.new()
					move.index = finger
					move.position = a.lerp(b, (i + 1) / 6.0) * px
					Input.parse_input_event(move)
			if drag and v.size() > 5:
				await get_tree().create_timer(float(v[5]), true, false, true).timeout
			var up := InputEventScreenTouch.new()
			up.index = finger
			up.position = b * px
			up.pressed = false
			Input.parse_input_event(up)
			printerr("[dev] tap %s -> %s at %.1f s" % [a, b, t]))

## True on runs that play themselves (soaks): the lobby presses Start, the results press HOME.
func _auto() -> bool:
	return max_matches > 0 or "--autofire" in DevArgs.list()

## The lobby (the beach, the hero, the chrome) until Start; then it is freed whole before the match
## is built, so the two are never in memory together.
var _fx_warmed := false

func _show_lobby() -> void:
	if not _fx_warmed:
		# (Under the launch screen / the cover: the shop's first effect card would stop the game ~0.6 s on a phone.)
		_fx_warmed = true
		var t0 := Time.get_ticks_usec()
		sim.fx_stage_warm()
		Lap.mark("lobby: effects warmed (%.0f ms)" % ((Time.get_ticks_usec() - t0) / 1000.0))
	var view := LobbyView.new()
	view.sim = sim
	view.character_id = _character_of(_load_profile())
	view.weapon_id = _lobby_weapon_of(_load_profile())
	add_child(view)
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var screen := LobbyScreen.new()
	screen.sim = sim
	screen.portrait_picked.connect(func(id: String) -> void:
		# saves.selectPortrait: the profile card's picture.
		var p := _load_profile()
		(p.loadout as Dictionary)["portraitId"] = id
		_save_profile(p)
		sim.ui_sound("equip")
		_log("[lobby] profile picture %s" % id))
	layer.add_child(screen)
	view.screen = screen
	_lobby_view = view
	_lobby_screen = screen
	if chat:
		chat.lobby = screen
		screen.chat_changed()
	if account_url != "" and matches_done > 0:
		# Back from a match: the server's copy again (what the match paid, the level).
		sim.account_refresh()
	screen.gains.in_sight = func() -> bool: return _lobby_idle and _loading == null and not _update_shown() and not is_instance_valid(_discord_popup) and not is_instance_valid(_whats_new_popup)
	screen.gains.burst.connect(func() -> void: sim.ui_sound("reward"))
	screen.gains.tick.connect(func(n: String, progress: float) -> void: sim.audio_result(n, progress))
	screen.set_profile(_load_profile())
	get_tree().create_timer(0.6).timeout.connect(LandingScreen.ahead)
	_shop_warm()
	screen.unread_news = sim.news_unread()
	_lobby_emotes(screen)
	screen.view_player.connect(func(id: String, player: String, _level: int) -> void: _player(id, player))
	screen.emote_chosen.connect(func(id: String) -> void:
		screen.dancing = sim.lobby_dance(id)
		sim.party_do("dance", screen.dancing)
		_log("[lobby] emote %s -> %s" % [id if id != "" else "(stop)", screen.dancing if screen.dancing != "" else "none"]))
	# Dev: --lobby-dance=S,id picks that dance from the menu S seconds into the lobby (the emote effects' sounds).
	for arg in DevArgs.list():
		if arg.begins_with("--lobby-dance="):
			var v := arg.substr(14).split(",")
			if v.size() == 2:
				get_tree().create_timer(float(v[0])).timeout.connect(func() -> void:
					if is_instance_valid(screen):
						screen.emote_chosen.emit(v[1]))
		# Dev: --lobby-mates=moose,ivy: teammates beside the hero without a server (ids m0, m1...);
		# --mate-dance=S,i,id: teammate i starts that dance S seconds into the lobby (their dance effects).
		elif arg.begins_with("--lobby-mates=") and account_url == "":
			var members: Array = []
			for c in arg.substr(14).split(","):
				members.append({"id": "m%d" % members.size(), "self": false, "look": {"character": c, "weapon": "ranger", "skin": ""}})
			# (After the lobby's own team, which has nobody without a server.)
			get_tree().create_timer(0.2).timeout.connect(func() -> void:
				if is_instance_valid(view):
					view.set_mates(members))
		elif arg.begins_with("--mate-dance="):
			var m := arg.substr(13).split(",")
			if m.size() == 3:
				get_tree().create_timer(float(m[0])).timeout.connect(func() -> void:
					if is_instance_valid(view):
						view.mate_dance("m" + m[1], m[2]))
	_screen_sound("home")
	_lift_restart()
	_log("[lobby] open, footprint %.0f MB, objects %d" % [DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT)])
	if _live_updater == null and LiveUpdater.url() != "":
		# Live updates: once a session, a few seconds after the lobby first shows, a newer version is looked for
		# and downloaded for the next start (live_updater.gd).
		_live_updater = LiveUpdater.new()
		add_child(_live_updater)
		get_tree().create_timer(3.0).timeout.connect(_live_updater.check)
	for arg in DevArgs.list():
		# Dev (soaks): --lang-tour=N: N language switches, 4 s apart; the footprint is logged each time.
		if arg.begins_with("--lang-tour=") and _lang_tours < int(arg.substr(12)):
			_lang_tours += 1
			await get_tree().create_timer(4.0).timeout
			_log("[lang-tour] %d settled, footprint %.0f MB, objects %d, nodes %d, orphans %d, texture memory %.0f MB" % [_lang_tours, DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0])
			GameSettings.values.language = Words.LANGUAGES[_lang_tours % Words.LANGUAGES.size()][0]
			GameSettings.save()
			_restart()
			return
	if matches_done == 0 and Array(DevArgs.list()).any(func(a: String) -> bool: return a.begins_with("--inventory-effects=")):
		await _inventory(view, screen)
	if "--inventory-tour" in DevArgs.list() and matches_done == 0:
		# Dev (soaks): the first lobby visit opens the Inventory and tours it before anything else;
		# --inventory-tours=N: open, tour, close N times (memory must come back to the same level).
		var rounds := 1
		for arg in DevArgs.list():
			if arg.begins_with("--inventory-tours="):
				rounds = maxi(1, int(arg.substr(18)))
		for i in rounds:
			await _inventory(view, screen)
	if "--shop" in DevArgs.list() and matches_done == 0:
		await _shop(view, screen, "featured")
	if "--shop-tour" in DevArgs.list() and matches_done == 0:
		# Dev (soaks): the Shop opened, its whole strip scrolled through, closed; N times
		# (--shop-tours=N): memory must come back to the same level.
		var shop_rounds := 1
		for arg in DevArgs.list():
			if arg.begins_with("--shop-tours="):
				shop_rounds = maxi(1, int(arg.substr(13)))
		for i in shop_rounds:
			await _shop(view, screen)
	if "--pass-tour" in DevArgs.list() and matches_done == 0:
		# Dev: the battle pass opened, toured and closed N times (--pass-tours=N).
		var pass_rounds := 1
		for arg in DevArgs.list():
			if arg.begins_with("--pass-tours="):
				pass_rounds = maxi(1, int(arg.substr(13)))
		await get_tree().create_timer(3.0).timeout
		for i in pass_rounds:
			await _pass(view, screen)
	if matches_done == 0:
		for arg in DevArgs.list():
			if arg.begins_with("--profile-tours="):
				# Dev (soaks): the Profile opened, its colours, matches and a match's details seen, Settings' Account
				# tab and the picture menu, all closed, N times: memory must come back to the same level.
				await get_tree().create_timer(3.0).timeout
				for i in int(arg.substr(16)):
					await _profile_tour(screen)
					_log("[profile] tour %d, footprint %.0f MB, godot %.0f MB, objects %d" % [i + 1, DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, Performance.get_monitor(Performance.OBJECT_COUNT)])
			if arg.begins_with("--ranked-tours="):
				# Dev (soaks): the Ranked screen, its tabs and the weekly prize's view, then a prize's new-item
				# screen, a #1's pick and a season card, all closed, N times.
				await get_tree().create_timer(6.0).timeout
				for i in int(arg.substr(15)):
					await _ranked_tour()
					_log("[ranked] tour %d, footprint %.0f MB, %s, objects %d, nodes %d" % [i + 1, DeviceInfo.footprint_mb(), _mem(), Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
			if arg.begins_with("--friends-tours="):
				# Dev (soaks): Friends with its tabs and a search, a player's profile, the report form and the team's chat,
				# all closed, N times (tools/dev-party.sh: a friend who joins and leaves all along).
				await get_tree().create_timer(6.0).timeout
				for i in int(arg.substr(16)):
					await _friends_tour()
					_log("[friends] tour %d, footprint %.0f MB, %s, objects %d, nodes %d" % [i + 1, DeviceInfo.footprint_mb(), _mem(), Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	if "--open-season" in DevArgs.list() and matches_done == 0:
		# Dev: the battle pass opened as if its button were tapped, 3 s in.
		get_tree().create_timer(3.0).timeout.connect(func() -> void:
			if is_instance_valid(screen):
				screen.tapped.emit("season"))
	if "--open-portraits" in DevArgs.list():
		get_tree().create_timer(3.0).timeout.connect(func() -> void: screen.toggle_portraits())
	for arg in DevArgs.list():
		if arg.begins_with("--open=") and matches_done == 0:
			# Dev: --open=shop|inventory|settings|season|map|news...: that lobby button tapped, 3 s in (name@seconds: then).
			var what := arg.substr(7)
			get_tree().create_timer(float(what.get_slice("@", 1)) if "@" in what else 3.0).timeout.connect(func() -> void:
				if is_instance_valid(screen):
					screen.tapped.emit(what.get_slice("@", 0)))
	if _auto() or _search_again:
		# Soaks press START; so does PLAY AGAIN after an online match (startMatch from the results).
		var wait := 0.1 if _search_again else 2.0
		_search_again = false
		get_tree().create_timer(wait).timeout.connect(func() -> void:
			if is_instance_valid(screen):
				screen.tapped.emit("start"))
	if _searching:
		# Back from a match into a search the team's leader started: START counts on.
		_show_searching()
	_show_team(sim.team_now() if account_url != "" else {})
	_show_rank(_load_profile())
	if account_url != "":
		screen.set_friends(sim.friends_count(), sim.friends_card())
	_sync_whats_new_save(_load_profile())
	if matches_done == 0:
		_dev_whats_new()
		_dev_discord()
	var dev_wn := Array(DevArgs.list()).any(func(a: String) -> bool: return a == "--whats-new" or a.begins_with("--whats-new=") or a.begins_with("--whats-new-tours="))
	# Dev: --no-whats-new keeps the "new aiming" pop-up shut (pictures of the beach).
	if not _auto() and not dev_wn and not "--no-whats-new" in DevArgs.list():
		sim.whats_new_do({"op": "schedule"})
	sim.discord_do({"op": "schedule"})
	while true:
		if _go_online:
			# A match was found while another screen was open over the lobby.
			_go_online = false
			break
		_lobby_idle = true
		var name: String = await screen.tapped
		_lobby_idle = false
		if name == "start" and net_play:
			# START with the server (startMatch): search, or call the search off (cancelSearch).
			if audio:
				sim.ui_sound("start" if not _searching else "tap")
			if _searching:
				_cancel_search("tap")
			else:
				_begin_search()
			continue
		if name == "online":
			_go_online = false
			break
		if name.begins_with("rank:"):
			await _pick_rank(name == "rank:ranked")
			continue
		if audio:
			sim.ui_sound("start" if name == "start" else "tap")
		if name == "start" or name == "online":
			break
		if name == "emote":
			continue   # the menu opens on the screen itself
		if name == "mode":
			# The map picker over the lobby (modePicker.ts): the team size and Fill team, kept.
			var picker_layer := CanvasLayer.new()
			picker_layer.layer = 6
			add_child(picker_layer)
			var picker := MapPicker.new()
			var saved := _load_profile()
			picker.mode = str(saved.get("mode", "solo-bots"))
			picker.fill = bool(saved.get("fill", true))
			picker_layer.add_child(picker)
			picker.changed.connect(func(m: String, f: bool) -> void:
				if audio:
					sim.ui_sound("tap")
				var p := _load_profile()
				p["mode"] = m
				p["fill"] = f
				_save_profile(p)
				_log("[lobby] mode %s, fill %s" % [m, str(f)]))
			_over = picker
			var picked: Array = await picker.closed
			var p2 := _load_profile()
			p2["mode"] = picked[0]
			p2["fill"] = picked[1]
			_save_profile(p2)
			_lobby_save(p2)
			_show_rank(p2)
			if audio:
				sim.ui_sound("tap")
			_log("[lobby] map picker closed: %s, fill %s" % [picked[0], str(picked[1])])
			picker_layer.queue_free()
			continue
		if name == "discord":
			# Live gameController discord.onLobbyClick: opens the reward pop-up while coins are still
			# to take; otherwise opens the community Discord invite directly.
			if sim.discord_do({"op": "lobby"}) != "reward":
				_open_external(sim.discord_url(), "discord")
			continue
		if name == "settings":
			await _settings(screen)
			if _replay_lesson or _start_over:
				break
			continue
		if name == "news":
			await _news()
			continue
		if name == "friends" or name == "invite":
			var fresh := screen.fresh_friend
			screen.fresh_friend = ""
			await _friends("friends", fresh)
			continue
		if name == "profile":
			await _profile(screen)
			if _after_profile == "account":
				await _settings(screen, "account")
				if _replay_lesson or _start_over:
					break
			elif _after_profile == "pass":
				var to := await _pass(view, screen)
				if not _go_online and to != "" and is_instance_valid(screen):
					await _shop(view, screen, to)
			continue
		if name == "inventory" or name == "emotes-inventory" or name == "hero":
			# (An empty slot of the emote menu opens it on the Emotes tab: lobby.ts onCharacters("emotes").)
			_inventory_to_shop = ""
			_inventory_to_pass = false
			await _inventory(view, screen, "emotes" if name == "emotes-inventory" else "characters", name == "hero")
			if not _go_online and _inventory_to_shop != "" and is_instance_valid(screen):
				await _shop(view, screen, "parachutes", _inventory_to_shop)
			elif not _go_online and _inventory_to_pass and is_instance_valid(screen):
				var to := await _pass(view, screen)
				if not _go_online and to != "" and is_instance_valid(screen):
					await _shop(view, screen, to)
			continue
		if name == "shop" or name == "coins" or name == "gems":
			# The Shop button opens Today; a wallet's + its packs (lobby.ts onShop).
			await _shop(view, screen, "featured" if name == "shop" else name)
			continue
		if name == "season":
			var to := await _pass(view, screen)
			if to != "" and is_instance_valid(screen):
				await _shop(view, screen, to)
			continue
		_log("[lobby] tapped %s (not ported yet)" % name)
	sim.whats_new_do({"op": "leave-lobby"})
	_close_whats_new_now()
	sim.discord_do({"op": "leave-lobby"})
	_close_discord_now()
	sim.lobby_dance("")   # (a dance stops with the lobby)
	# (After Start, a grey screen and the bare island showed before the map to land on. The
	# lobby's last picture stays up until the landing has drawn; an online search shows its own cover.)
	var still: CanvasLayer = _hold_picture() if not net_play and not _auto() else null
	layer.queue_free()
	view.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	var before_gc := DeviceInfo.footprint_mb()
	sim.collect_garbage()
	_log("[lobby] closed, footprint %.0f MB (%.0f before JS GC), objects %d (nodes %d, resources %d), %s" % [DeviceInfo.footprint_mb(), before_gc, Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT), _mem()])
	if _start_over:
		_start_over = false
		var p := _load_profile()
		p.handle = null
		p.tutorialDone = false
		p.firstMatchPending = false
		_save_profile(p)
		if still != null:
			_drop_still(still)
		_open_game()
		return
	if _replay_lesson:
		_replay_lesson = false
		if still != null:
			_drop_still(still)
		_lesson("replay")
		return
	_start(still)

## The quick emote menu: the hero's dances, their pictures (captured from the live game).
func _lobby_emotes(screen: LobbyScreen) -> void:
	var menu := sim.emote_menu()
	screen.emote_items = menu.get("items", [])
	screen.emote_icons.clear()
	for item in screen.emote_items:
		var path := "res://ui/emotes/%s/%s.png" % [menu.get("character", ""), item.id]
		if ResourceLoader.exists(path):
			screen.emote_icons[str(item.id)] = load(path)
	screen.queue_redraw()
	_log("[lobby] emote menu %s" % [screen.emote_items.map(func(i: Dictionary) -> String: return str(i.id))])

## Another language (live saves it and reloads the page): the whole app starts again under a black
## screen, as a launch does, with a new JavaScript that has the new words from its first line.
func _restart() -> void:
	_log("[app] starts again in %s" % GameSettings.get_value("language"))
	var layer := CanvasLayer.new()
	layer.layer = 120
	layer.name = "Restarting"
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(black)
	var tree := get_tree()
	tree.root.add_child(layer)
	await tree.process_frame
	await tree.process_frame
	DevArgs.restarted()
	tree.reload_current_scene()

## The black of a restart fades once the lobby stands.
func _lift_restart() -> void:
	var layer := get_tree().root.get_node_or_null("Restarting")
	if layer == null:
		return
	layer.name = "RestartDone"
	for i in 3:
		await get_tree().process_frame
	var fade := layer.create_tween()
	fade.tween_property(layer.get_child(0), "modulate:a", 0.0, 0.25)
	fade.tween_callback(layer.queue_free)

## Settings > Controls > Edit button layout, over the popup (which waits hidden under it).
func _edit_controls(popup: SettingsPopup, layer: CanvasLayer) -> void:
	sim.ui_sound("tap")
	var editor := ControlsEditor.new()
	layer.add_child(editor)
	editor.open_editor()
	popup.modulate.a = 0.0
	editor.sound.connect(func(name: String) -> void: sim.ui_sound(name))
	editor.closed.connect(func() -> void:
		popup.modulate.a = 1.0
		_log("[settings] controls: size %s opacity %s layout %s" % [GameSettings.get_value("controlSize"), GameSettings.get_value("stickOpacity"), GameSettings.get_value("controlLayout")]))

## The settings popup over the lobby (no Leave match): changes apply at once.
func _settings(_screen: LobbyScreen, first_tab := "") -> void:
	var popup_layer := CanvasLayer.new()
	popup_layer.layer = 6
	add_child(popup_layer)
	var popup := SettingsPopup.new()
	popup.in_match = false
	popup.sim = sim
	popup_layer.add_child(popup)
	_open_popup = popup
	popup.open_popup()
	if first_tab != "":
		popup.show_tab(first_tab)
	for arg in DevArgs.list():
		if arg.begins_with("--settings-tap="):
			# Dev: --settings-tap=tab:account@1,acc:sign-out@2: what SettingsPopup._activate takes.
			for part in arg.substr(15).split(","):
				var bits := part.split("@")
				get_tree().create_timer(float(bits[1])).timeout.connect(func() -> void:
					if is_instance_valid(popup):
						popup._activate(bits[0])
						popup._pane.queue_redraw()
						popup.body.queue_redraw())
	popup.changed.connect(func(key: String) -> void:
		if key == "account":
			sim.ui_sound("tap")
			return
		GameSettings.apply_engine()
		sim.settings_apply(GameSettings.for_sim())
		if audio:
			sim.ui_sound("tap")
		_log("[settings] %s = %s" % [key, str(GameSettings.get_value(key))]))
	popup.edit_controls.connect(func() -> void: _edit_controls(popup, popup_layer))
	popup.language_picked.connect(_restart)
	popup.report_bug.connect(func() -> void: _report_bug("lobby"))
	popup.notifications_toggled.connect(_on_notifications_toggled)
	popup.play_tutorial.connect(func() -> void:
		# (Not while a match is searched for, and not in a team's lobby: gameController's PLAY_TUTORIAL_EVENT.)
		if _searching or not sim.team_now().is_empty():
			sim.ui_sound("deny")
			return
		_replay_lesson = true
		popup.closed.emit())
	if account_url != "":
		sim.account_refresh()
	await popup.closed
	if audio:
		sim.ui_sound("tap")
	_open_popup = null
	popup_layer.queue_free()

var _replay_lesson := false
## Signed out, or the account deleted (startOverAsNewPlayer): a new guest, from the name screen on.
var _start_over := false

## The Settings or Profile popup on screen: it hears what the account has to say (_account_poll).
var _open_popup: PopupScreen
## Where the Profile popup was left for: "" the lobby, "account" ("Save progress"), "pass" ("Get Premium").
var _after_profile := ""

## The Profile popup over the lobby (gameController.onProfile).
func _profile(_screen: LobbyScreen) -> void:
	_after_profile = ""
	var popup_layer := CanvasLayer.new()
	popup_layer.layer = 6
	add_child(popup_layer)
	var popup := ProfileScreen.new()
	popup.sim = sim
	popup.save = _profile_save(_load_profile())
	popup_layer.add_child(popup)
	_open_popup = popup
	popup.open_popup()
	popup.save_progress.connect(func() -> void:
		_after_profile = "account"
		popup.close_popup())
	popup.open_pass.connect(func() -> void:
		_after_profile = "pass"
		popup.close_popup())
	popup.view_player.connect(_player)
	popup.report_match.connect(func(id: String, players: Array) -> void: _report(players, id))
	if account_url != "":
		# (Asked once its pop-in has played.)
		get_tree().create_timer(0.26).timeout.connect(func() -> void: sim.account_refresh())
	for arg in DevArgs.list():
		if arg.begins_with("--profile-tap="):
			# Dev: --profile-tap=WHAT@s[,WHAT@s...]: what ProfileScreen.tap takes (tab:1, row:0 (the nth), name, pen ...).
			for part in arg.substr(14).split(","):
				var bits := part.split("@")
				get_tree().create_timer(float(bits[1])).timeout.connect(func() -> void:
					if not is_instance_valid(popup):
						return
					var what := bits[0]
					if what.begins_with("row:") and what.substr(4).is_valid_int():
						what = "row:" + str(popup.matches.rows[int(what.substr(4))].id)
					if what.begins_with("type:"):
						popup._field.text = what.substr(5)
						return
					popup.tap(what)
					_log("[profile] tap %s" % what))
	await popup.closed
	if audio:
		sim.ui_sound("tap")
	_open_popup = null
	popup_layer.queue_free()

func _profile_tour(screen: LobbyScreen) -> void:
	var wait := func(t: float) -> Signal: return get_tree().create_timer(t).timeout
	_profile(screen)
	await wait.call(0.8)
	for what in ["name", "style-close", "pen", "pen", "tab:1", "filter:soccer", "filter:all", "row", "back", "tab:0"]:
		var popup := _open_popup as ProfileScreen
		if what == "row":
			if popup.matches.rows.is_empty():
				continue
			what = "row:" + str(popup.matches.rows[0].id)
		popup.tap(what)
		await wait.call(0.3)
	_open_popup.close_popup()
	await wait.call(0.5)
	_settings(screen, "account" if account_url != "" else "game")
	await wait.call(0.6)
	_open_popup.close_popup()
	await wait.call(0.5)
	screen.toggle_portraits()
	await wait.call(0.5)
	screen.toggle_portraits()
	await wait.call(0.5)
	_news()
	await wait.call(0.8)
	_open_popup.close_popup()
	await wait.call(0.5)

## shell.ts prewarmShop: once the lobby has been up a moment, today's shop cards' 3D is made ahead, one card at a
## time 150 ms apart and only while the lobby is idle (as live), so the shop's first visit only shows it: the
## bundle's and the dance cards' rigs, the effect cards' effects (kept by fxStage / actors), the canopies.
var _shop_warmed := false
const SHOP_WARM_DELAY := 2.5

## The island START leads to, read while the lobby waits for a tap: a millisecond or two a frame.
func _island_ahead() -> void:
	# (The one just played is still there; a new start begins with the Frontier.)
	var pack := IslandView._pack if IslandView._pack != null else IslandView.ahead("frontier")
	var t0 := Time.get_ticks_msec()
	while not pack.step(1.5):
		await get_tree().process_frame
		while is_instance_valid(_lobby_screen) and match_node == null and not _shop_warm_quiet():
			await get_tree().create_timer(0.3).timeout
		if not is_instance_valid(_lobby_screen) or match_node != null:
			return   # (a match takes it from here)
	_log("[lobby] island %s read ahead in %d ms" % [pack.id, Time.get_ticks_msec() - t0])

func _shop_warm() -> void:
	if _auto():
		return
	await get_tree().create_timer(1.0).timeout
	await _island_ahead()
	if _shop_warmed or "--no-shop-warm" in DevArgs.list():
		return
	_shop_warmed = true
	# (The server's shop of today asked for now: the shop opens on it, its cards don't change in front of the player.)
	sim.shop_today_fetch()
	await get_tree().create_timer(SHOP_WARM_DELAY - 1.0).timeout
	var prof := _load_profile()
	var model := sim.shop_view({"save": _shop_save(prof), "seen": null})
	var me := _character_of(prof)
	var steps: Array[Callable] = []
	var b: Variant = model.get("bundle")
	if b is Dictionary:
		var hero := str(b.get("hero", ""))
		var effect: String = "" if b.get("effect") == null else str(b.get("effect"))
		if effect != "":
			# (Played as a card plays it: the look's own pieces and the hero as its victim get made.)
			steps.append(func() -> void: _warm_effect(effect, hero, 0))
		if hero != "":
			steps.append(func() -> void: _warm_rig(hero, "" if b.get("emote") == null else str(b.get("emote"))))
	var items: Array = []
	if model.get("featured") is Dictionary:
		items.append(model.featured)
	for s in model.get("sections", []):
		items.append_array(s.items)
	for k in items.size():
		var d: Dictionary = items[k]
		var id := str(d.get("id", ""))
		match str(d.get("kind", "")):
			"emote":
				steps.append(func() -> void: _warm_rig(me, id))
			"character":
				steps.append(func() -> void: _warm_rig(id, ""))
			"elimination-effect":
				steps.append(func() -> void: _warm_effect(id, me, k % 6))
			"parachute":
				steps.append(func() -> void: ShopStage.warm_canopy(sim, id))
	steps.append(func() -> void: ShopScreen.warm_resources())
	var done := 0
	_log("[shop] warm: %d cards to make ahead" % steps.size())
	for step in steps:
		await get_tree().create_timer(0.15).timeout
		while not _shop_warm_quiet():
			if not is_instance_valid(_lobby_screen) or matches_done > 0 and match_node != null:
				return
			await get_tree().create_timer(0.3).timeout
		var t0 := Time.get_ticks_usec()
		step.call()
		done += 1
		Lap.mark("lobby: shop warm %d/%d (%.0f ms)" % [done, steps.size(), (Time.get_ticks_usec() - t0) / 1000.0])
	# Let them all go at once: each card needs its own (two dance cards, two rigs), kept for the shop's stages.
	for slot in _warm_slots:
		sim.card_character(slot, "", "")
		sim.fx_stage_show(slot, "", "", "")
	_warm_slots.clear()

## The slots the warm-up holds (cards' own are 10+).
var _warm_slots: Array[int] = []

func _warm_rig(character: String, dance: String) -> void:
	var slot := 80 + _warm_slots.size()
	_warm_slots.append(slot)
	ShopStage.warm_character(sim, slot, character, dance)

func _warm_effect(effect: String, character: String, order: int) -> void:
	var slot := 80 + _warm_slots.size()
	_warm_slots.append(slot)
	sim.fx_stage_show(slot, "card", effect, character, {"order": order})

## prewarmShop's pause: the lobby on screen with nothing over it, no search, no screen opening.
func _shop_warm_quiet() -> bool:
	return _lobby_idle and _loading == null and not _searching and not _update_shown() and is_instance_valid(_lobby_screen) \
		and not is_instance_valid(_discord_popup) and not is_instance_valid(_whats_new_popup) and not is_instance_valid(_open_shop)

var _announcing := false
## The lobby waits for a tap: nothing is open over it.
var _lobby_idle := false

## shell.ts announceOnce: a post that opens News by itself once, the first time the lobby is clear (3 min at most).
func _announce_news() -> void:
	_announcing = true
	for i in 180:
		await get_tree().create_timer(1.0).timeout
		if _lobby_idle and not _searching and not _update_shown() and not is_instance_valid(_discord_popup) and not is_instance_valid(_whats_new_popup) and not sim.whats_new_blocking() and is_instance_valid(_lobby_screen):
			sim.news_announce(sim.news_announce())
			_lobby_screen.tapped.emit("news")
			break
	_announcing = false

## News over the lobby (shell.ts openNews): opening it reads every post; the server is asked again each time.
func _news() -> void:
	var popup_layer := CanvasLayer.new()
	popup_layer.layer = 6
	add_child(popup_layer)
	var popup := NewsScreen.new()
	popup.sim = sim
	popup_layer.add_child(popup)
	_open_popup = popup
	popup.open_popup()
	if is_instance_valid(_lobby_screen):
		_lobby_screen.unread_news = sim.news_unread()
	await popup.closed
	sim.news_close()
	if audio:
		sim.ui_sound("tap")
	_open_popup = null
	popup_layer.queue_free()

## The Friends panel over the lobby (shell.ts openFriends), on `tab`, with `fresh` (a friend just made) in yellow.
func _friends(tab := "friends", fresh := "") -> void:
	var popup_layer := CanvasLayer.new()
	popup_layer.layer = 6
	add_child(popup_layer)
	var popup := FriendsScreen.new()
	popup.sim = sim
	popup.first_tab = tab
	popup.highlight = fresh
	popup_layer.add_child(popup)
	_open_popup = popup
	popup.open_popup()
	popup.view_player.connect(func(id: String, player: String, _level: int) -> void: _player(id, player))
	for arg in DevArgs.list():
		if arg.begins_with("--friends-tap="):
			# Dev: --friends-tap=WHAT@s[;WHAT@s...]: what FriendsScreen.tap takes; "type=WORDS"; "row0.0": the first row's first button.
			for part in arg.substr(14).split(";"):
				var bits := part.split("@")
				get_tree().create_timer(float(bits[-1])).timeout.connect(func() -> void:
					if not is_instance_valid(popup):
						return
					var what := part.left(-bits[-1].length() - 1)
					if what.begins_with("type="):
						popup._field.text = what.substr(5)
						popup._field.caret_column = popup._field.text.length()
						popup._typed(popup._field.text)
						popup.refresh()
					elif what.begins_with("row"):
						var row: Dictionary = popup.model.rows[int(what.substr(3).get_slice(".", 0))]
						var n := what.get_slice(".", 1)
						popup.tap("more:" + str(row.id) if n == "more" else "do:" + str(row.actions[int(n)].id))
					else:
						popup.tap(what)
					_log("[friends] tap %s: %s" % [what, popup.model.get("message", "")]))
	await popup.closed
	if audio:
		sim.ui_sound("tap")
	_open_popup = null
	popup_layer.queue_free()

## The phone opened the game with a link: Discord return/invite links first, else a friend's invite.
func open_link(url: String) -> void:
	var discord_kind := sim.discord_do({"op": "link", "url": url})
	if discord_kind != "":
		_log("[discord] link %s" % discord_kind)
		return
	_log("[friends] link %s" % ("taken" if sim.friend_link_open(url) else "not an invite"))

## The server a test build plays on: empty in this copy.
func _test_server() -> String:
	return ""

func _friends_tour() -> void:
	var pause := func(s: float) -> void: await get_tree().create_timer(s).timeout
	_friends()
	var popup: FriendsScreen = _open_popup
	await pause.call(1.2)
	for tab in ["requests", "add"]:
		popup.tap("tab:" + tab)
		await pause.call(0.5)
	popup._field.text = "tide"
	popup._typed("tide")
	await pause.call(1.2)
	popup.tap("tab:friends")
	await pause.call(0.5)
	if not popup.model.rows.is_empty() and popup.model.rows[0].has("id"):
		var row: Dictionary = popup.model.rows[0]
		_player(str(row.id), str(row.name))
		await pause.call(1.0)
		_report([{"id": row.id, "name": row.name}])
		await pause.call(0.6)
		if is_instance_valid(_report_popup):
			_report_popup.close_popup()
		await pause.call(0.4)
		if is_instance_valid(_player_popup):
			_player_popup.close_popup()
		await pause.call(0.4)
	popup.close_popup()
	await pause.call(0.6)
	if chat and str(chat.model.get("place", "")) == "lobby":
		chat.press_button("chat")
		await pause.call(0.8)
		chat.press_button("chat")
		await pause.call(0.5)

var _report_popup: ReportScreen

## "Report a player" over whatever is open (shell.openReport): one player comes picked.
func _report(players: Array, match_id := "") -> void:
	if players.is_empty() or is_instance_valid(_report_popup):
		return
	var popup_layer := CanvasLayer.new()
	popup_layer.layer = 9
	add_child(popup_layer)
	var popup := ReportScreen.new()
	popup.sim = sim
	popup_layer.add_child(popup)
	_report_popup = popup
	popup.open_report(players, match_id)
	sim.ui_sound("open")
	_log("[report] open: %s" % [players.map(func(p: Dictionary) -> String: return "%s %s" % [p.name, p.get("tag", "")])])
	for arg in DevArgs.list():
		# Dev: --report-tap=who:ID@1,why:abuse@2,send@3 (what ReportScreen.tap takes, seconds after it opens).
		if arg.begins_with("--report-tap="):
			for part in arg.substr(13).split(","):
				get_tree().create_timer(float(part.get_slice("@", 1))).timeout.connect(func() -> void:
					if is_instance_valid(popup):
						popup.tap(part.get_slice("@", 0))
						_log("[report] tap %s: %s" % [part.get_slice("@", 0), popup.say]))
	# (Over a match: the sticks rest while the form is up.)
	var view := match_node as MatchView if is_instance_valid(match_node) else null
	if view:
		view.input_ctl.blocked = true
	await popup.closed
	sim.ui_sound("close")
	if view and is_instance_valid(view):
		view.input_ctl.blocked = false
	popup_layer.queue_free()

## Settings > Help > Report a bug, over the settings popup (the lobby's or a match's).
var _bug_popup: BugReportScreen
func _report_bug(screen: String) -> void:
	if is_instance_valid(_bug_popup):
		return
	var popup_layer := CanvasLayer.new()
	popup_layer.layer = 9
	add_child(popup_layer)
	var popup := BugReportScreen.new()
	popup.sim = sim
	var px := get_viewport().get_visible_rect().size
	popup.context = {
		"userAgent": "%s %s %s" % [OS.get_model_name(), OS.get_name(), OS.get_version()],
		"viewport": "%dx%d" % [int(px.x), int(px.y)],
		"screen": screen,
		"mode": str(_load_profile().get("mode", "")),
		"online": net_play,
		"quality": GameSettings.get_value("graphicsQuality"),
		"frameRate": GameSettings.get_value("frameRate"),
	}
	popup_layer.add_child(popup)
	_bug_popup = popup
	popup.open_form()
	sim.ui_sound("open")
	for arg in DevArgs.list():
		# Dev: --bug-tap=type:WORDS@1,photo:PATH@2,send@3 (or what BugReportScreen.tap takes, seconds after it opens).
		if arg.begins_with("--bug-tap="):
			for part in arg.substr(10).split(","):
				var what := part.get_slice("@", 0)
				get_tree().create_timer(float(part.get_slice("@", 1))).timeout.connect(func() -> void:
					if not is_instance_valid(popup):
						return
					if what.begins_with("type:"):
						popup._field.text = what.substr(5)
						popup._typed()
					elif what.begins_with("photo:"):
						popup._add(FileAccess.get_file_as_bytes(what.substr(6)))
					else:
						popup.tap(what)
					_log("[bug] %s: %s, photo %d bytes" % [what.left(20), popup.say, popup.photo.size()]))
	await popup.closed
	sim.ui_sound("close")
	popup_layer.queue_free()

var _player_popup: PlayerScreen

## A player's public profile over whatever is open (shell.openPlayerProfile).
func _player(id: String, player: String) -> void:
	if is_instance_valid(_player_popup):
		_player_popup.open_player(id, player)
		return
	var popup_layer := CanvasLayer.new()
	popup_layer.layer = 7
	add_child(popup_layer)
	var popup := PlayerScreen.new()
	popup.sim = sim
	popup_layer.add_child(popup)
	_player_popup = popup
	popup.open_player(id, player)
	_log("[player] %s (%s)" % [player, id])
	popup.report.connect(func(who: String, name_: String) -> void: _report([{"id": who, "name": name_}]))
	await popup.closed
	if audio:
		sim.ui_sound("tap")
	if _player_popup == popup:
		_player_popup = null
	popup_layer.queue_free()

## Dev: --player=NAME@s[;NAME@s...]: that scripted friend's profile (build/dev/profiles/mates.json); --player=tap:WHAT@s:
## what PlayerScreen.tap takes.
func _dev_player() -> void:
	for arg in DevArgs.list():
		if arg.begins_with("--player="):
			for part in arg.substr(9).split(";"):
				var at := part.rfind("@")
				get_tree().create_timer(float(part.substr(at + 1))).timeout.connect(func() -> void:
					var what := part.left(at)
					if what.begins_with("link:"):
						open_link(what.substr(5))
						return
					if what == "banner-tap":
						_lobby_screen.friend_banner.press(_lobby_screen.friend_banner._r.get_center(), true)
						_lobby_screen.friend_banner.press(_lobby_screen.friend_banner._r.get_center(), false)
						return
					if what.begins_with("banner:"):
						_lobby_screen.show_banner(JSON.parse_string(what.substr(7).uri_decode()))
						return
					if what.begins_with("tour:"):
						# (opened, its matches, closed, N times: memory must come back to the same level.)
						var who: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://../build/dev/profiles/mates.json"))
						for i in int(what.substr(5)):
							_player(str(who.Kestrel_7.accountId), "Kestrel_7")
							await get_tree().create_timer(1.2).timeout
							_player_popup.tap("tab:1")
							await get_tree().create_timer(0.5).timeout
							_player_popup.tap("close")
							await get_tree().create_timer(0.5).timeout
							_log("[player] tour %d, footprint %.0f MB, godot %.1f MB, objects %d" % [i + 1, DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, Performance.get_monitor(Performance.OBJECT_COUNT)])
						return
					if what.begins_with("tap:"):
						if is_instance_valid(_player_popup):
							_player_popup.tap(what.substr(4))
							_log("[player] tap %s: %s" % [what.substr(4), _player_popup.model.get("say", "")])
						return
					var mates: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://../build/dev/profiles/mates.json"))
					_player(str(mates[what].accountId) if mates is Dictionary and mates.has(what) else "acc_nobody", what))

## The port's profile as the Profile popup reads it.
func _profile_save(p: Dictionary) -> Dictionary:
	var loadout: Dictionary = p.get("loadout", {})
	var skins: Variant = loadout.get("weaponSkinIds", {})
	return {"name": str(p.get("name", "Guest %d" % int(p.get("guest", 0)))), "level": int(p.get("level", 1)), "xp": int(p.get("xp", 0)),
		"need": int(p.get("need", 300)), "portraitId": str(loadout.get("portraitId", "rex")), "createdAt": str(p.get("createdAt", "")),
		"skin": str(skins.get("ranger", "")) if skins is Dictionary else "", "id": str(p.get("accountId", ""))}

## The Inventory over the lobby (CharactersScreen): SELECT equips a character at once (saved, the
## hero swaps, the emote menu follows); the X closes it.
func _inventory(view: LobbyView, screen: LobbyScreen, first_tab := "characters", by_hero := false) -> void:
	var t0 := Time.get_ticks_usec()
	var inv_layer := CanvasLayer.new()
	inv_layer.layer = 6
	add_child(inv_layer)
	var inv := InventoryScreen.new()
	inv.sim = sim
	inv_layer.add_child(inv)
	var prof := _load_profile()
	inv.owned_parachutes = _parachutes_of(prof)
	inv.parachute = _parachute_of(prof)
	var inv_items: Dictionary = prof.get("inventory", {})
	inv.owned_effects = inv_items.get("ownedEliminationEffects", [])
	inv.effect = str((prof.get("loadout", {}) as Dictionary).get("eliminationEffectId", "elimination-default"))
	inv.weapons.owned_skins = inv_items.get("ownedWeaponSkins", ["ranger-default"])
	inv.weapons.skin_parts = inv_items.get("skinParts", {})
	inv.weapons.weapon_skin_ids = ((prof.get("loadout", {}) as Dictionary).get("weaponSkinIds", {}) as Dictionary).duplicate()
	inv.weapons.lobby_weapon = _lobby_weapon_of(prof)
	inv.open(_owned_of(prof), _character_of(prof))
	screen.turn.reset()
	for arg in DevArgs.list():
		if arg.begins_with("--inventory-show="):   # (dev: character,dance on the stage, over and over)
			var show := arg.substr(17).split(",")
			inv._preview.show_character(show[0])
			if show.size() > 1:
				inv._preview.dance(show[1] + "|loop")
	if by_hero:
		inv._preview.react("pleased")   # (the hero tapped answers with a smile)
	# The lobby's 3D isn't seen behind the window (BACKDROP): not drawn or animated meanwhile.
	get_viewport().disable_3d = true
	view.process_mode = Node.PROCESS_MODE_DISABLED
	_log("[inventory] open (%s) in %.0f ms, footprint %.0f MB, objects %d, %s" % [_character_of(prof), (Time.get_ticks_usec() - t0) / 1000.0, DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), _mem()])
	inv.selected.connect(func(id: String) -> void:
		var p := _load_profile()
		p.loadout["characterId"] = id
		_save_profile(p)
		_apply_character(id)
		view.set_character(id)
		_lobby_emotes(screen)
		_log("[inventory] selected %s" % id))
	inv.parachute_equipped.connect(func(id: String) -> void:
		var p := _load_profile()
		p.loadout["parachuteId"] = id
		_save_profile(p)
		sim.set_player_parachute(id)
		_apply_online_look()
		_log("[inventory] parachute %s" % id))
	inv.effect_equipped.connect(func(id: String) -> void:
		var p := _load_profile()
		p.loadout["eliminationEffectId"] = id
		_save_profile(p)
		sim.set_player_elimination_effect(_effect_of(p))
		_apply_online_look()
		_log("[inventory] effect %s" % id))
	inv.weapon_skin_equipped.connect(func(weapon: String, skin: String) -> void:
		# selectWeaponSkin: the skin on that gun everywhere (matches, the lobby's hero, the queue's look).
		var p := _load_profile()
		var skins: Dictionary = (p.loadout as Dictionary).get("weaponSkinIds", {})
		if skin == "":
			skins.erase(weapon)
		else:
			skins[weapon] = skin
		p.loadout["weaponSkinIds"] = skins
		_save_profile(p)
		sim.set_player_weapon_skins(skins)
		view.set_weapon(view.weapon_id)
		_apply_online_look()
		_log("[inventory] %s skin %s" % [weapon, skin if skin != "" else "default"]))
	inv.lobby_weapon_selected.connect(func(weapon: String) -> void:
		# selectLobbyWeapon: the gun the hero holds in the lobby.
		var p := _load_profile()
		p.loadout["lobbyWeapon"] = weapon
		_save_profile(p)
		view.set_weapon(weapon)
		_log("[inventory] lobby weapon %s" % weapon))
	inv.favorite_toggled.connect(func(favorites: Array) -> void:
		var p := _load_profile()
		p.loadout["favoriteEmotes"] = favorites
		_save_profile(p)
		_lobby_emotes(screen)
		_log("[inventory] emote menu %s" % [favorites]))
	inv.sound.connect(func(what: String) -> void:
		if audio:
			sim.ui_sound(what))
	inv.tapped.connect(func(what: String) -> void:
		if what.begins_with("shop:"):
			# onShop (shell.ts): the Inventory closes and the shop opens at that item (openShopItem).
			_inventory_to_shop = what.substr(5)
			_log("[inventory] get in shop: %s" % _inventory_to_shop)
			inv.closed.emit()
		elif what == "pass":
			# onPass (shell.ts): the Inventory closes and the battle pass opens (openSeason).
			_inventory_to_pass = true
			_log("[inventory] go to battle pass")
			inv.closed.emit()
		else:
			_log("[inventory] %s: not ported yet" % what))
	if first_tab != "characters":
		inv.show_tab(first_tab)
	for arg in DevArgs.list():
		if arg.begins_with("--inventory-tab="):
			# Dev: opens on that tab (screenshots).
			inv.show_tab(arg.substr(16))
		if arg.begins_with("--preview-dance="):
			# Dev: --preview-dance=S,id: the Emotes tab's card `id` tapped S s after it opens (focused, danced once).
			var pv := arg.substr(16).split(",")
			get_tree().create_timer(float(pv[0])).timeout.connect(func() -> void:
				if is_instance_valid(inv):
					_log("[inventory] preview dance %s" % pv[1])
					inv._tap("roster", pv[1]))
		if arg.begins_with("--inventory-tap="):
			# Dev: --inventory-tap=WHAT@s[,WHAT@s...]: emote, emote:N, roster:ID, rail:ID, tab:ID, button, get, close.
			for part in arg.substr(16).split(","):
				var what := part.get_slice("@", 0)
				var wait := float(part.get_slice("@", 1)) if "@" in part else 1.0
				get_tree().create_timer(wait).timeout.connect(func() -> void:
					if not is_instance_valid(inv):
						return
					_log("[inventory] tap %s" % what)
					if what.begins_with("roster:"):
						inv._tap("roster", what.substr(7))
						if inv.tab == "characters":
							inv._scroll_to(inv.focused)
					elif what.begins_with("rail:"):
						inv._tap("rail", what.substr(5))
					elif what.begins_with("emote:"):
						if inv._emote_items.is_empty():
							inv._sync_emote_menu()
						inv._tap_emote_slot(int(what.substr(6)))
					else:
						inv._tap(what, ""))
	for arg in DevArgs.list():
		if arg.begins_with("--inventory-effects="):
			# Dev: the Effects tab, these cards tapped 3 s apart ("id,id" or "all"), "+": EQUIP pressed.
			inv.show_tab("effects")
			var ids := Array(arg.substr(20).split(","))
			if ids == ["all"]:
				ids = inv.fmodel.get("cards", []).map(func(c: Dictionary) -> String: return str(c.id))
			(func() -> void:
				for id in ids:
					await get_tree().create_timer(3.0).timeout
					if not is_instance_valid(inv):
						return
					var tap0 := Time.get_ticks_usec()
					if id == "+":
						inv._tap("button", "")
					else:
						inv._tap("roster", id)
					_log("[inventory] effects %s: %.0f ms, footprint %.0f MB, %s" % [id, (Time.get_ticks_usec() - tap0) / 1000.0, DeviceInfo.footprint_mb(), _mem()])
				await get_tree().create_timer(3.0).timeout
				if is_instance_valid(inv):
					inv._tap("close", "")).call()
	for arg in DevArgs.list():
		if arg.begins_with("--inventory-weapon="):
			# Dev: the Weapons tab on gun[,card] as if its row, then the card, were tapped.
			var v := arg.substr(19).split(",")
			inv.show_tab("weapons")
			inv._tap("rail", v[0])
			if v.size() > 1:
				inv._tap("roster", v[1])
		if arg.begins_with("--inventory-get=") and matches_done == 0 and _inventory_to_shop == "":
			# Dev: "Get in shop" pressed a second in, on a character (kai) or a gun's skin (hunter,hunter-comic).
			var g := arg.substr(16).split(",")
			get_tree().create_timer(1.0).timeout.connect(func() -> void:
				if not is_instance_valid(inv):
					return
				if g.size() > 1:
					inv.show_tab("weapons")
					inv._tap("rail", g[0])
					inv._tap("roster", g[1])
					inv._tap("get", "")
				else:
					inv.focused = g[0]
					inv._refresh()
					inv._tap("button", ""))
	if "--inventory-tour" in DevArgs.list():
		_inventory_tour(inv)
	_over = inv
	await inv.closed
	if is_instance_valid(view):
		get_viewport().disable_3d = false
		view.process_mode = Node.PROCESS_MODE_INHERIT
	inv_layer.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	sim.collect_garbage()
	_log("[inventory] closed, footprint %.0f MB, objects %d (nodes %d, resources %d), %s" % [DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT), _mem()])

## The open shop (a purchase's answer and a sync reach it), else null.
var _open_shop: ShopScreen = null

## The save the shop's rules read (GameSave's names), from the port's profile.
func _shop_save(prof: Dictionary) -> Dictionary:
	return {
		"inventory": prof.get("inventory", {}),
		"profile": {"softCurrency": int(prof.get("coins", 120)), "premiumCurrency": int(prof.get("gems", 10))},
		"characterId": _character_of(prof),
		"loadout": prof.get("loadout", {}),
	}

## The shop's and the pass's equip callbacks (gameController: onEquipCharacter, onEquipParachute,
## onEquipWeaponSkin, onAddFavoriteEmote): saved, and on everywhere at once. The profile after it.
func _equip_item(item: Dictionary, view: LobbyView, screen: LobbyScreen) -> Dictionary:
	var p := _load_profile()
	var id := str(item.id)
	match str(item.kind):
		"character":
			p.loadout["characterId"] = id
			_save_profile(p)
			_apply_character(id)
			view.set_character(id)
			_lobby_emotes(screen)
		"parachute":
			p.loadout["parachuteId"] = id
			_save_profile(p)
			sim.set_player_parachute(id)
			_apply_online_look()
		"weapon-skin":
			var skins: Dictionary = (p.loadout as Dictionary).get("weaponSkinIds", {})
			skins[str(item.weapon)] = id
			p.loadout["weaponSkinIds"] = skins
			_save_profile(p)
			sim.set_player_weapon_skins(skins)
			view.set_weapon(view.weapon_id)
			_apply_online_look()
		"emote":
			p.loadout["favoriteEmotes"] = item.get("favorites", (p.loadout as Dictionary).get("favoriteEmotes", []))
			_save_profile(p)
			_lobby_emotes(screen)
		"elimination-effect":
			p.loadout["eliminationEffectId"] = id
			sim.set_player_elimination_effect(id)
			_save_profile(p)
			_apply_online_look()
	return p

## The open battle pass (a season call's answer and a sync reach it), else null.
var _open_pass: PassScreen = null

## The battle pass over the lobby (PassScreen): the lobby's map opens it, its X closes it. A wallet's
## + or a challenge closes it too and goes on from there. "" or the shop page to open next.
func _pass(view: LobbyView, screen: LobbyScreen) -> String:
	var t0 := Time.get_ticks_usec()
	var layer := CanvasLayer.new()
	layer.layer = 6
	add_child(layer)
	var pass_ui := PassScreen.new()
	pass_ui.sim = sim
	pass_ui.can_use = account_url != ""
	_open_pass = pass_ui
	pass_ui.season_asked.connect(func(op: Dictionary) -> void:
		_log("[pass] season %s" % JSON.stringify(op))
		sim.account_season(op))
	pass_ui.sound.connect(func(n: String) -> void:
		if audio:
			sim.ui_sound(n))
	pass_ui.sound_amount.connect(func(n: String, amount: float) -> void:
		if audio:
			sim.ui_sound(n, amount))
	pass_ui.tapped.connect(func(what: String) -> void: _log("[pass] %s: not ported yet" % what))
	pass_ui.equip.connect(func(item: Dictionary) -> void:
		pass_ui.update_save(_shop_save(_equip_item(item, view, screen)))
		_log("[pass] equipped %s %s" % [item.kind, item.id]))
	var next := [""]
	pass_ui.currency.connect(func(kind: String) -> void:
		next[0] = kind
		pass_ui.closed.emit())
	pass_ui.play_challenge.connect(func(mode: String, character: String) -> void:
		# shell.ts onPlayChallenge: its character (when owned) and its mode picked, back in the lobby.
		var p := _load_profile()
		if character != "" and _character_of(p) != character and character in _owned_of(p):
			_equip_item({"kind": "character", "id": character}, view, screen)
		if mode == "soccer" or mode == "zombies":
			_log("[pass] %s mode: not ported yet" % mode)
		_log("[pass] play a challenge: %s %s" % [mode, character])
		pass_ui.closed.emit())
	layer.add_child(pass_ui)
	pass_ui.open(_shop_save(_load_profile()))
	get_viewport().disable_3d = true
	view.process_mode = Node.PROCESS_MODE_DISABLED
	_log("[pass] open in %.0f ms, footprint %.0f MB, objects %d, %s" % [(Time.get_ticks_usec() - t0) / 1000.0, DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), _mem()])
	for arg in DevArgs.list():
		if arg.begins_with("--pass-tap="):
			# Dev: --pass-tap=what@seconds (PassScreen._hit's names: card:4:free, tab:challenges, close...).
			var what := arg.substr(11)
			get_tree().create_timer(float(what.get_slice("@", 1)) if "@" in what else 1.5).timeout.connect(func() -> void:
				if is_instance_valid(pass_ui):
					pass_ui.tap(what.get_slice("@", 0)))
		if arg.begins_with("--pass-claim="):
			# Dev: --pass-claim=case@seconds (tools/ref/pass-claims.json's rewards for the first claimable
			# card, as the live captures': nothing is claimed on a server; the wallet counts up and back).
			var v2 := arg.substr(13)
			get_tree().create_timer(float(v2.get_slice("@", 1)) if "@" in v2 else 3.0).timeout.connect(func() -> void:
				if is_instance_valid(pass_ui):
					pass_ui.dev_claim(_dev_claims().get(v2.get_slice("@", 0), [])))
		if arg.begins_with("--pass-scroll="):
			# Dev: --pass-scroll=tier@seconds.
			var v := arg.substr(14)
			get_tree().create_timer(float(v.get_slice("@", 1)) if "@" in v else 1.5).timeout.connect(func() -> void:
				if is_instance_valid(pass_ui):
					pass_ui._scroll_to_tier(int(v.get_slice("@", 0)))
					pass_ui._place_cards())
		if arg.begins_with("--pass-claim-tour="):
			_pass_claim_tour(pass_ui, maxi(1, int(arg.substr(18))))
	if "--pass-tour" in DevArgs.list():
		_pass_tour(pass_ui)
	_over = pass_ui
	await pass_ui.closed
	_open_pass = null
	if is_instance_valid(view):
		get_viewport().disable_3d = false
		view.process_mode = Node.PROCESS_MODE_INHERIT
	layer.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	sim.collect_garbage()
	_log("[pass] closed, footprint %.0f MB, objects %d (nodes %d, resources %d), %s" % [DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT), _mem()])
	return str(next[0])

## Dev: the rewards the claim tests show (on a phone: copied to Documents/pass-claims.json first).
func _dev_claims() -> Dictionary:
	var own := _read_json("user://pass-claims.json")
	return own if not own.is_empty() else _read_json(ProjectSettings.globalize_path("res://") + "../tools/ref/pass-claims.json")

## Dev (--pass-claim-tour=N): N rounds of every kind of claim (pass-claims.json, nothing claimed on a
## server) and every popup, tapped through; memory logged after each round, then the X.
func _pass_claim_tour(p: PassScreen, rounds: int) -> void:
	var cases := _dev_claims()
	await get_tree().create_timer(2.5).timeout
	for r in rounds:
		for key in cases:
			if not is_instance_valid(p):
				return
			p.dev_claim(cases[key])
			var waited := 0.0
			while waited < 40.0:
				await get_tree().create_timer(0.8).timeout
				waited += 0.8
				if not is_instance_valid(p):
					return
				if p.reveal.is_open:
					p.reveal.tap()
				elif p.item.is_open:
					p.item.tap("later")
				else:
					break
			await get_tree().create_timer(1.6).timeout
		for ask in [{"kind": "premium"}, {"kind": "tiers", "count": 6}]:
			p.sheet.open(ask)
			await get_tree().create_timer(0.5).timeout
			p.sheet.tap("close")
			await get_tree().create_timer(0.3).timeout
		_log("[pass] claim round %d: footprint %.0f MB, objects %d (box cache %d), %s" % [r + 1, DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), UiScreen._boxes.size(), _mem()])
	if is_instance_valid(p):
		p.tap("close")

## Dev (--pass-tour): the whole track scrolled through, one reward of each kind picked, the
## Challenges tab, then the X.
func _pass_tour(p: PassScreen) -> void:
	await get_tree().create_timer(2.5).timeout
	var kinds := {}
	var cols := p._columns()
	for i in cols.size():
		if not is_instance_valid(p):
			return
		if i % 4 == 0:
			p._scroll_to_tier(i + 1)
			p._place_cards()
			await get_tree().create_timer(0.25).timeout
		for track in ["premium", "free"]:
			var c: Variant = (cols[i] as Dictionary).get(track)
			if is_instance_valid(p) and c is Dictionary and not kinds.has(str(c.art.k)) and not bool(c.claimable):
				kinds[str(c.art.k)] = true
				p.tap("card:%d:%s" % [int(cols[i].tier), track])
				await get_tree().create_timer(0.8).timeout
	if is_instance_valid(p):
		_log("[pass] tour: kinds %s, footprint %.0f MB, %s" % [kinds.keys(), DeviceInfo.footprint_mb(), _mem()])
		p.tap("tab:challenges")
		await get_tree().create_timer(1.0).timeout
	if is_instance_valid(p):
		p.tap("close")

## The Shop over the lobby (ShopScreen): today's shop for this profile; the back button closes it.
## The items it has shown are remembered per account on this device (live: localStorage).
## "Get in shop" in the Inventory: "kind:id" of the item the shop opens at ("" none).
var _inventory_to_shop := ""
## "Go to battle pass" in the Inventory (locked pass character or skin): open the pass after closing.
var _inventory_to_pass := false

func _shop(view: LobbyView, screen: LobbyScreen, page := "featured", item := "") -> void:
	var t0 := Time.get_ticks_usec()
	var layer := CanvasLayer.new()
	layer.layer = 6
	add_child(layer)
	var shop := ShopScreen.new()
	shop.sim = sim
	layer.add_child(shop)
	var prof := _load_profile()
	var save := _shop_save(prof)
	_open_shop = shop
	for arg in DevArgs.list():
		if arg.begins_with("--shop-day="):
			_log("[shop] day %s" % sim.dev_days(arg.substr(11)))
	var seen_path := "user://shop-seen-%s.json" % str(prof.get("accountId", "guest"))
	var seen: Variant = null
	if FileAccess.file_exists(seen_path):
		seen = JSON.parse_string(FileAccess.get_file_as_string(seen_path))
	shop.open(save, seen)
	if page != "featured":
		shop.go_to(page, false)
	if item != "":
		shop.open_item(item.get_slice(":", 0), item.get_slice(":", 1))
	# The lobby's 3D isn't seen behind the shop: not drawn or animated meanwhile.
	get_viewport().disable_3d = true
	view.process_mode = Node.PROCESS_MODE_DISABLED
	var f := FileAccess.open(seen_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(shop.seen_after()))
		f.close()
	var fresh := shop.cards.filter(func(c: Dictionary) -> bool: return bool((c.data as Dictionary).get("isNew", false))).map(func(c: Dictionary) -> String: return str((c.data as Dictionary).get("id", "")))
	_log("[shop] NEW: %s (seen before: %s)" % [fresh, "none, first visit" if seen == null else str((seen as Array).size())])
	_log("[shop] open (%s) in %.0f ms, %d cards, footprint %.0f MB, objects %d, %s" % [page, (Time.get_ticks_usec() - t0) / 1000.0, shop.cards.size(), DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), _mem()])
	shop.sound.connect(func(n: String) -> void:
		if audio:
			sim.ui_sound(n))
	shop.sound_amount.connect(func(n: String, amount: float) -> void:
		if audio:
			sim.ui_sound(n, amount))
	shop.tapped.connect(func(what: String) -> void: _log("[shop] %s: not ported yet" % what))
	shop.equip.connect(func(item: Dictionary) -> void:
		var p := _equip_item(item, view, screen)
		shop.save["loadout"] = p.loadout
		shop.save["characterId"] = _character_of(p)
		_log("[shop] equipped %s %s" % [item.kind, item.id]))
	var slowest := [0.0, ""]
	shop.stage_built.connect(func(card: String, ms: float) -> void:
		if ms > float(slowest[0]):
			slowest[0] = ms
			slowest[1] = card
		if "--shop-tour" not in DevArgs.list():
			_log("[shop] stage %s in %.0f ms" % [card, ms]))
	if "--shop-tour" in DevArgs.list():
		_shop_tour(shop, slowest)
	if "--shop-pop-check" in DevArgs.list():
		_shop_pop_check(shop)
	if "--shop-3d-check" in DevArgs.list():
		_shop_3d_check(shop)
	for arg in DevArgs.list():
		if arg.begins_with("--shop-sheet-tour="):
			_shop_sheet_tour(shop, maxi(1, int(arg.substr(18))))
	for arg in DevArgs.list():
		if arg.begins_with("--shop-scroll="):
			# Dev (screenshots): the strip moved to x CSS px.
			shop.scroll_x = clampf(float(arg.substr(14)), 0.0, shop.max_scroll)
			shop._scrolled()
		if arg.begins_with("--shop-tap="):
			# Dev: what=card:N (or tab:..., back), "@seconds" to wait that long first.
			var what := arg.substr(11)
			if "@" in what:
				var wait := float(what.get_slice("@", 1))
				what = what.get_slice("@", 0)
				get_tree().create_timer(wait).timeout.connect(func() -> void:
					if is_instance_valid(shop):
						shop.tap(what))
			else:
				shop.tap(what)
		if arg.begins_with("--shop-reveal="):
			# Dev: the purchase reveal of card N's item without buying it, after `@seconds`
			# (live: window.debug_shop_reveal).
			var what := arg.substr(14)
			var n := int(what.get_slice("@", 0))
			get_tree().create_timer(float(what.get_slice("@", 1)) if "@" in what else 1.0).timeout.connect(func() -> void:
				if is_instance_valid(shop) and n < shop.cards.size():
					shop.reveal.open(shop._reveal_layer, str(shop.cards[n].data.id))
					shop._rest_stages())
		if arg.begins_with("--shop-bundle-tour="):
			# Dev: N rounds of the bundle's full screen (12 s: all three acts) and its purchase moment.
			var rounds := maxi(1, int(arg.substr(19)))
			(func() -> void:
				await get_tree().create_timer(1.5).timeout
				for i in rounds:
					for bought in [false, true]:
						if not is_instance_valid(shop):
							return
						if bought:
							shop.bundle_reveal.open(shop._reveal_layer, "bundle")
							shop._rest_stages()
						else:
							shop.open_bundle(shop.model.bundle)
						await get_tree().create_timer(6.0 if bought else 12.0).timeout
						if bought:
							shop.bundle_reveal.tap("part:2")
							await get_tree().create_timer(2.0).timeout
							shop.bundle_reveal.close()
						else:
							shop.bundle.close()
						await get_tree().create_timer(0.6).timeout
					_log("[shop] bundle round %d: footprint %.0f MB, objects %d, %s" % [i + 1, DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), _mem()])
				shop.tap("back")).call()
		elif arg.begins_with("--shop-bundle-tap="):
			# Dev: in the bundle's full screen or its purchase moment: x, button, act:N, part:N @seconds.
			var what := arg.substr(18)
			get_tree().create_timer(float(what.get_slice("@", 1)) if "@" in what else 4.0).timeout.connect(func() -> void:
				if is_instance_valid(shop):
					(shop.bundle_reveal if shop.bundle_reveal.is_open else shop.bundle).tap(what.get_slice("@", 0)))
		elif arg.begins_with("--shop-bundle"):
			# Dev: --shop-bundle[@seconds] the bundle's full screen; --shop-bundle-reveal[@seconds] the
			# moment after buying it, without buying (live: window.debug_shop_reveal).
			var bought := arg.begins_with("--shop-bundle-reveal")
			get_tree().create_timer(float(arg.get_slice("@", 1)) if "@" in arg else 1.0).timeout.connect(func() -> void:
				if not is_instance_valid(shop) or not (shop.model.get("bundle") is Dictionary):
					return
				if bought:
					shop.bundle.close()
					shop.bundle_reveal.open(shop._reveal_layer, "bundle")
					shop._rest_stages()
				else:
					shop.open_bundle(shop.model.bundle))
		if arg.begins_with("--pay-out="):
			# Dev: --pay-out=amount,index@seconds: coins fly in from coin pack `index` (no purchase).
			var what := arg.substr(10)
			var amt := int(what.get_slice("@", 0).get_slice(",", 0))
			var idx := int(what.get_slice("@", 0).get_slice(",", 1))
			get_tree().create_timer(float(what.get_slice("@", 1)) if "@" in what else 1.0).timeout.connect(func() -> void:
				if is_instance_valid(shop):
					shop.go_to("coins", false)
					shop.dev_pay_out(amt, idx)
					_log("[shop] pay out %d from pack %d" % [amt, idx]))
		if arg.begins_with("--shop-offer="):
			# Dev: coin pack N's offer card after `@seconds` (the Coins page first); `,buy` presses
			# its button 1.5 s later.
			var what := arg.substr(13)
			var n := int(what.get_slice("@", 0).get_slice(",", 0))
			var press := what.ends_with(",buy")
			var wait := float(what.get_slice("@", 1).get_slice(",", 0)) if "@" in what else 1.0
			get_tree().create_timer(wait).timeout.connect(func() -> void:
				if not is_instance_valid(shop):
					return
				shop.go_to("coins", false)
				for c in shop.cards:
					if str(c.kind) == "coins" and int(c.data.index) == n:
						shop.offer.open(shop._sheet_layer, c.data)
						shop._rest_stages()
				_log("[shop] offer %d open: %s" % [n, shop.offer.state])
				if press:
					await get_tree().create_timer(1.5).timeout
					if is_instance_valid(shop) and shop.offer.is_open:
						_log("[shop] offer button (%s)" % shop.offer.state)
						shop.offer.tap("button"))
		if arg.begins_with("--reveal-tap="):
			# Dev: in the purchase reveal, `seconds` after the shop opens: button, x, stage.
			var what := arg.substr(13)
			var wait := float(what.get_slice("@", 1)) if "@" in what else 6.0
			what = what.get_slice("@", 0)
			get_tree().create_timer(wait).timeout.connect(func() -> void:
				if is_instance_valid(shop) and shop.reveal.is_open:
					_log("[shop] reveal tap %s at %.2f s (%s)" % [what, shop.reveal.t(), shop.reveal.step()])
					shop.reveal.tap(what))
		if arg.begins_with("--shop-reveal-tour="):
			_shop_reveal_tour(shop, maxi(1, int(arg.substr(19))))
		if arg.begins_with("--shop-offer-tour="):
			_shop_offer_tour(shop, maxi(1, int(arg.substr(18))))
		if arg.begins_with("--shop-sheet-tap="):
			# Dev: in the preview the tap opened, after a second: button, x, out.
			var what := arg.substr(17)
			get_tree().create_timer(2.5).timeout.connect(func() -> void:
				if is_instance_valid(shop) and shop.sheet.is_open:
					shop.sheet.tap(what))
	if "--shop-close" in DevArgs.list():
		await get_tree().create_timer(2.0).timeout
		shop.tap("back")
	_over = shop
	await shop.closed
	var counted := Vector2i(shop.bare_cards, shop.shown_cards)
	if is_instance_valid(view):
		get_viewport().disable_3d = false
		view.process_mode = Node.PROCESS_MODE_INHERIT
	layer.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	sim.collect_garbage()
	if counted.y > 0:
		_log("[shop] cards drawn %d, without their 3D %d" % [counted.y, counted.x])
	_log("[shop] closed, footprint %.0f MB, objects %d (nodes %d, resources %d), %s" % [DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT), _mem()])

## Dev (--shop-tour): the strip moved along half a screen at a time (0.7 s each) to its end and
## back to the start, then the back button.
func _shop_tour(shop: ShopScreen, slowest: Array) -> void:
	await get_tree().create_timer(1.0).timeout
	var x := 0.0
	while is_instance_valid(shop) and x < shop.max_scroll:
		x = minf(shop.max_scroll, x + 422.0)
		shop.scroll_x = x
		shop._scrolled()
		await get_tree().create_timer(0.7).timeout
	if not is_instance_valid(shop):
		return
	shop.go_to("featured")
	await get_tree().create_timer(1.0).timeout
	if is_instance_valid(shop):
		_log("[shop] toured, slowest stage %.0f ms (%s), footprint %.0f MB, objects %d, %s" % [slowest[0], slowest[1], DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), _mem()])
		shop.tap("back")

## Dev (--shop --shop-3d-check): every card shows its 3D in every frame, from the first one: swiped by a finger at
## once and hard, back, through the tabs both ways, a preview opened and closed. Prints 3D CHECK OK or how many not.
func _shop_3d_check(shop: ShopScreen) -> void:
	shop.counting = true
	var seen := [0, 0]
	var part := func(what: String) -> void:
		_log("[3d] %s: %d cards drawn, %d without their 3D" % [what, shop.shown_cards - seen[0], shop.bare_cards - seen[1]])
		seen[0] = shop.shown_cards
		seen[1] = shop.bare_cards
	var swipe := func(dx: float, frames: int) -> void:
		var at := Vector2(shop.size.x * (0.9 if dx < 0.0 else 0.1), shop.size.y * 0.6)
		var b := InputEventMouseButton.new()
		b.button_index = MOUSE_BUTTON_LEFT
		b.pressed = true
		b.position = at
		shop._gui_input(b)
		for i in frames:
			await get_tree().process_frame
			at.x += dx / frames
			var m := InputEventMouseMotion.new()
			m.position = at
			shop._gui_input(m)
		b = InputEventMouseButton.new()
		b.button_index = MOUSE_BUTTON_LEFT
		b.position = at
		shop._gui_input(b)
	await get_tree().process_frame
	await get_tree().process_frame
	part.call("opening")
	for i in 5:
		await swipe.call(-shop.size.x * 0.8, 5)
		await get_tree().create_timer(0.25).timeout
	part.call("swiped along")
	for i in 5:
		await swipe.call(shop.size.x * 0.8, 5)
		await get_tree().create_timer(0.25).timeout
	part.call("swiped back")
	for tab in ["gems", "featured", "coins", "featured"]:
		shop.go_to(tab)
		await get_tree().create_timer(0.7).timeout
	part.call("tabs")
	for i in shop.cards.size():
		if str(shop.cards[i].kind) == "featured":
			shop.open_sheet(str(shop.cards[i].data.id))
	await get_tree().create_timer(0.6).timeout
	shop.sheet.close()
	await get_tree().create_timer(0.6).timeout
	part.call("a preview")
	_log("[3d] " + ("3D CHECK OK" if shop.bare_cards == 0 and shop.shown_cards > 0 else "3D CHECK WRONG: %d of %d" % [shop.bare_cards, shop.shown_cards]))
	if is_instance_valid(shop):
		shop.tap("back")

## Dev (--shop --shop-pop-check): the cards' pop-in against live's (shop.css, shop.ts popper/popOnly): the open,
## a scroll, a tab's slide, a card leaving. Prints POP CHECK OK or what differs.
func _shop_pop_check(shop: ShopScreen) -> void:
	var bad: Array[String] = []
	var near := func(a: float, b: float, what: String) -> void:
		if absf(a - b) > 0.002:
			bad.append("%s: %.4f, live %.4f" % [what, a, b])
	await get_tree().create_timer(2.0).timeout
	var on := 0
	for c in shop.cards:
		var shown: bool = shop._shown_part(c) > 0.0
		if bool(c.get("in", true)) != shown:
			bad.append("open: %s in %s, on screen %s" % [c.key, c.get("in"), shown])
		on += 1 if shown else 0
	# motion-shop-card-in (220 ms, ease-pop, k x 15 ms) sampled on a card with k 0.
	var clock: float = shop._pop_clock
	var first: Dictionary = shop.cards[0]
	var enter_at := float(first.get("enter_at", -1.0))
	if enter_at < 0.0:
		bad.append("open: the first card has no growth")
	else:
		for pair in [[0.05, 0.98946], [0.11, 1.00068]]:
			shop._pop_clock = enter_at + float(pair[0])
			near.call(shop._pop_of(first).z, float(pair[1]), "open scale at %.2f s" % pair[0])
	shop._pop_clock = clock
	# A scroll: the cards coming on pop 30 ms apart; sampled against the CSS transition.
	var was_in := {}
	for i in shop.cards.size():
		was_in[i] = bool(shop.cards[i].get("in", true))
	shop.scroll_x = minf(shop.max_scroll, shop.scroll_x + 500.0)
	shop._scrolled()
	await get_tree().process_frame
	await get_tree().process_frame
	var popped: Array = []
	for i in shop.cards.size():
		if not bool(was_in[i]) and bool(shop.cards[i].get("in", false)):
			popped.append(i)
	if popped.is_empty():
		bad.append("scroll: nothing popped")
	else:
		var c0: Dictionary = shop.cards[popped[0]]
		var t0 := float(c0.pop_at)
		for pair in [[0.05, 0.3468, 4.1016, 0.98462], [0.11, 0.6846, 1.6256, 0.9939], [0.22, 1.0, 0.2187, 0.99918], [0.32, 1.0, 0.0, 1.0]]:
			shop._pop_clock = t0 + float(pair[0])
			var look: Vector3 = shop._pop_of(c0)
			near.call(look.x, float(pair[1]), "pop opacity at %.2f s" % pair[0])
			near.call(look.y, float(pair[2]), "pop rise at %.2f s" % pair[0])
			near.call(look.z, float(pair[3]), "pop scale at %.2f s" % pair[0])
		shop._pop_clock = clock
		if popped.size() > 1:
			near.call(float(shop.cards[popped[1]].pop_at) - t0, 0.03, "pop stagger")
	_log("[pop] open: %d cards on screen; a scroll popped %d" % [on, popped.size()])
	await get_tree().create_timer(1.0).timeout
	# A tab's slide to the far end: the cards passed are simply there; the gems' pop as they arrive.
	var before := {}
	for i in shop.cards.size():
		before[i] = bool(shop.cards[i].get("in", true))
	shop.go_to("gems")
	var passed := 0
	for i in shop.cards.size():
		var c: Dictionary = shop.cards[i]
		if str(c.section) != "gems" and not bool(before[i]):
			passed += 1
			if not bool(c.get("in", false)) or float(c.get("pop_at", 0.0)) > -999.0:
				bad.append("slide: %s passed but not settled" % c.key)
	await get_tree().create_timer(1.2).timeout
	var gems_popped := 0
	for c in shop.cards:
		if str(c.section) == "gems" and shop._shown_part(c) >= 0.2:
			if not bool(c.get("in", false)):
				bad.append("slide: %s on screen, not in" % c.key)
			elif float(c.get("pop_at", -1000.0)) > -999.0:
				gems_popped += 1
	if gems_popped == 0:
		bad.append("slide: no gem pack popped")
	_log("[pop] slide: %d cards passed settled, %d gem packs popped" % [passed, gems_popped])
	# Back to the start: the gem packs leave the strip wholly, and go back to pop again.
	shop.go_to("featured")
	await get_tree().create_timer(1.2).timeout
	for c in shop.cards:
		if str(c.section) == "gems" and bool(c.get("in", true)):
			bad.append("left: %s still in" % c.key)
	# hintCoinPack / hintPack: which pack bounces.
	var packs := {"coins": [], "gems": []}
	for i in shop.cards.size():
		if str(shop.cards[i].kind) in packs:
			packs[str(shop.cards[i].kind)].append(i)
	for case in [["coins", 1, 0], ["coins", 99999999, -1], ["gems", 99999999, 0], ["gems", 1, 0]]:
		shop._hint_pack(str(case[0]), int(case[1]))
		var want: int = packs[case[0]][int(case[2])]
		if shop._hint.is_empty() or int(shop._hint.i) != want:
			bad.append("hint %s short %d: card %s, live %d" % [case[0], case[1], shop._hint.get("i"), want])
	var timers: Dictionary = shop.sim.shop_timers()
	if str(timers.get("left", "")) == "" or str(timers.get("key", "")) == "":
		bad.append("timers: %s" % timers)
	_log("[pop] timers %s / %s" % [timers.get("left"), timers.get("bundleLeft")])
	# tick at midnight / a new rotation: the shop drawn anew where it is, the cards on screen simply there.
	var n := shop.cards.size()
	shop._redraw_shop()
	await get_tree().create_timer(1.0).timeout
	if shop.cards.size() != n:
		bad.append("redraw: %d cards, were %d" % [shop.cards.size(), n])
	for c in shop.cards:
		if shop._shown_part(c) > 0.0 and not bool(c.get("in", false)):
			bad.append("redraw: %s on screen, not in" % c.key)
	for b in bad:
		_log("[pop] DIFFERS " + b)
	_log("[pop] " + ("POP CHECK OK" if bad.is_empty() else "POP CHECK WRONG (%d)" % bad.size()))
	if is_instance_valid(shop):
		shop.tap("back")

## Dev (--shop-reveal-tour=N): N rounds of every item card's purchase reveal (without buying),
## 3 s each, closed with its X; memory logged after each round.
func _shop_reveal_tour(shop: ShopScreen, rounds: int) -> void:
	await get_tree().create_timer(1.5).timeout
	for r in rounds:
		var shown := 0
		for i in shop.cards.size():
			if not is_instance_valid(shop):
				return
			if str(shop.cards[i].kind) in ["gems", "coins", "bundle"]:
				continue
			shop.reveal.open(shop._reveal_layer, str(shop.cards[i].data.id))
			if not shop.reveal.is_open:
				continue
			shop._rest_stages()
			shown += 1
			await get_tree().create_timer(3.0).timeout
			if not is_instance_valid(shop):
				return
			shop.reveal.tap("x")
			await get_tree().create_timer(0.5).timeout
		if is_instance_valid(shop):
			_log("[shop] reveal round %d: %d reveals, footprint %.0f MB, objects %d (box cache %d), %s" % [r + 1, shown, DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), UiScreen._boxes.size(), _mem()])
	if is_instance_valid(shop):
		shop.tap("back")

## Dev (--shop-offer-tour=N): N rounds of the four coin packs' offer cards (1.5 s each, then the X);
## memory logged after each round.
func _shop_offer_tour(shop: ShopScreen, rounds: int) -> void:
	await get_tree().create_timer(1.5).timeout
	for r in rounds:
		var shown := 0
		for c in shop.cards:
			if not is_instance_valid(shop):
				return
			if str(c.kind) != "coins":
				continue
			shop.offer.open(shop._sheet_layer, c.data)
			shop._rest_stages()
			shown += 1
			await get_tree().create_timer(1.5).timeout
			if not is_instance_valid(shop):
				return
			shop.offer.tap("x")
			await get_tree().create_timer(0.3).timeout
		if is_instance_valid(shop):
			_log("[shop] offer round %d: %d cards, footprint %.0f MB, objects %d (box cache %d), %s" % [r + 1, shown, DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), UiScreen._boxes.size(), _mem()])
	if is_instance_valid(shop):
		shop.tap("back")

## Dev (--shop-sheet-tour=N): N rounds of every item card's preview opened (2 s) and closed with
## its X (1 s); memory logged after each round, which must come back to the same level.
func _shop_sheet_tour(shop: ShopScreen, rounds: int) -> void:
	await get_tree().create_timer(1.5).timeout
	for r in rounds:
		var opened := 0
		for i in shop.cards.size():
			if not is_instance_valid(shop):
				return
			if str(shop.cards[i].kind) in ["gems", "coins", "bundle"]:
				continue
			shop.tap("card:%d" % i)
			if not shop.sheet.is_open:
				continue
			opened += 1
			await get_tree().create_timer(2.0).timeout
			if not is_instance_valid(shop):
				return
			shop.sheet.tap("x")
			await get_tree().create_timer(1.0).timeout
		if is_instance_valid(shop):
			_log("[shop] sheet round %d: %d previews, footprint %.0f MB, objects %d, %s" % [r + 1, opened, DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), _mem()])
	if is_instance_valid(shop):
		shop.tap("back")

## Dev (--inventory-tour): every card focused in turn (1 s each), then the X; the memory check.
func _inventory_tour(inv: InventoryScreen) -> void:
	if "--tour-effects" in DevArgs.list():
		# Only the Effects tab: every effect played (1.5 s each), the slowest tap logged.
		inv._tap("tab:effects", "")
		var worst := [0.0, ""]
		for card in inv.fmodel.get("cards", []):
			await get_tree().create_timer(1.5).timeout
			if not is_instance_valid(inv):
				return
			var t1 := Time.get_ticks_usec()
			inv._tap("roster", str(card.id))
			var ms := (Time.get_ticks_usec() - t1) / 1000.0
			if ms > worst[0]:
				worst = [ms, str(card.id)]
		await get_tree().create_timer(1.5).timeout
		_log("[inventory] effects toured %d, slowest %.0f ms (%s), footprint %.0f MB, objects %d, %s" % [inv.fmodel.get("cards", []).size(), worst[0], worst[1], DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), _mem()])
		inv._tap("close", "")
		return
	for card in inv.model.get("cards", []):
		await get_tree().create_timer(1.0).timeout
		if not is_instance_valid(inv):
			return
		inv._tap("roster", str(card.id))
	_log("[inventory] toured %d, footprint %.0f MB, objects %d, %s" % [inv.model.get("cards", []).size(), DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), _mem()])
	# Then the Emotes tab: every dance danced (1.5 s each), and back.
	await get_tree().create_timer(1.0).timeout
	if not is_instance_valid(inv):
		return
	inv._tap("tab:emotes", "")
	for card in inv.emodel.get("cards", []):
		await get_tree().create_timer(1.5).timeout
		if not is_instance_valid(inv):
			return
		inv._tap("roster", str(card.id))
	_log("[inventory] emotes toured %d, footprint %.0f MB, objects %d, %s" % [inv.emodel.get("cards", []).size(), DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), _mem()])
	# Then the Parachutes tab: every canopy shown (1 s each).
	await get_tree().create_timer(1.0).timeout
	if not is_instance_valid(inv):
		return
	inv._tap("tab:parachutes", "")
	for card in inv.pmodel.get("cards", []):
		await get_tree().create_timer(1.0).timeout
		if not is_instance_valid(inv):
			return
		inv._tap("roster", str(card.id))
	_log("[inventory] parachutes toured %d, footprint %.0f MB, objects %d, %s" % [inv.pmodel.get("cards", []).size(), DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), _mem()])
	# Then the Weapons tab: every gun (1 s each), then each of the Ranger's cards (equipping the
	# owned ones), each tap timed (the stage builds the skinned gun on this thread).
	await get_tree().create_timer(1.0).timeout
	if not is_instance_valid(inv):
		return
	if "--tour-no-weapons" in DevArgs.list():
		inv._tap("close", "")
		return
	inv._tap("tab:weapons", "")
	var slowest := [0.0, ""]
	var taps: Array = []
	for row in inv.weapons.model.get("rows", []):
		taps.append(["rail", str(row.id)])
	taps.append(["rail", "ranger"])
	for card in sim.inventory_weapons({"focused": "ranger"}).get("cards", []):
		taps.append(["roster", str(card.id)])
	for t in taps:
		await get_tree().create_timer(1.0 if t[0] == "rail" else 0.6).timeout
		if not is_instance_valid(inv):
			return
		var t0 := Time.get_ticks_usec()
		inv._tap(t[0], t[1])
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		if ms > float(slowest[0]):
			slowest = [ms, "%s %s" % t]
	_log("[inventory] weapons toured %d taps (slowest %.0f ms: %s), footprint %.0f MB, objects %d, %s" % [taps.size(), slowest[0], slowest[1], DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), _mem()])
	await get_tree().create_timer(1.0).timeout
	if not is_instance_valid(inv):
		return
	inv._tap("tab:characters", "")
	await get_tree().create_timer(1.0).timeout
	if is_instance_valid(inv):
		inv._tap("close", "")

# --- Online search (gameController.startMatch / startOnline / cancelOnline, queueStatus.ts) -------

## Searching for an online match (START counts up); PLAY AGAIN after an online match searches at once.
var _searching := false
var _search_again := false
var _overlay: MatchmakingOverlay
## What the overlay's buttons do: "connecting" (Cancel), "problem" (OK), "unreachable" (Retry / OK).
var _overlay_for := ""

func _matchmaking() -> MatchmakingOverlay:
	if _overlay == null:
		var layer := CanvasLayer.new()
		layer.layer = 8
		add_child(layer)
		_overlay = MatchmakingOverlay.new()
		layer.add_child(_overlay)
		_overlay.pressed.connect(func() -> void:
			if audio:
				sim.ui_sound("tap")
			if _overlay_for == "connecting" or _overlay_for == "rejoining":
				_cancel_search("overlay")
			_overlay.hide_overlay())
		_overlay.answered.connect(func(retry: bool) -> void:
			if audio:
				sim.ui_sound("tap")
			if _overlay_for == "offer":
				_answer_offer(retry)
				return
			if _overlay_for == "notify-settings":
				_notify_settings_answered(retry)
				return
			_log("[online] %s" % ("retry" if retry else "ok"))
			if retry and is_instance_valid(_lobby_screen):
				_begin_search())
	return _overlay

## offerPendingMatch: the lobby is up and the account online: a match the app was closed in is asked
## after (once each time the game comes online), then "Your match is still on".
var _offer_asked := false
func _offer_poll() -> void:
	if not net_play or _first_searching or _searching or not is_instance_valid(_lobby_screen):
		return
	if not _offer_asked:
		if _account_status != "online":
			return
		_offer_asked = true
		if not bool(_load_profile().get("firstMatchPending", false)) and sim.online_resume():
			_log("[online] asking after the match the app was closed in")
		return
	var offer := sim.online_offer()
	if offer.is_empty():
		return
	_log("[online] %s" % offer.title)
	_overlay_for = "offer"
	_matchmaking().ask(str(offer.title), str(offer.detail), str(offer.yes), str(offer.no))

func _answer_offer(yes: bool) -> void:
	_log("[online] %s" % ("rejoin" if yes else "a new match"))
	var wait := sim.online_offer_answer(yes)
	if wait.is_empty():
		return
	_searching = true
	_online_waiting = false
	_overlay_for = "rejoining"
	_matchmaking().show_waiting(str(wait.title), str(wait.detail), str(wait.cancel))

## START: the mode picked now, then the search, a slow connection's wait, or what stops it.
func _begin_search(waited := false) -> void:
	var prof := _load_profile()
	sim.set_online_mode(str(prof.get("mode", "solo-bots")), bool(prof.get("fill", true)), bool(prof.get("ranked", false)), bool(prof.get("firstMatchPending", false)))
	var r := sim.online_start(waited)
	var state := str(r.get("state", "unreachable"))
	_log("[online] start: %s" % state)
	match state:
		"searching":
			_search_begins()
		"ready":
			pass   # (in a team: READY, or the leader is told who isn't)
		"connecting":
			_overlay_for = "connecting"
			_matchmaking().show_waiting(str(r.title), str(r.detail), str(r.cancel))
		"maintenance":
			_overlay_for = "problem"
			_matchmaking().show_problem(str(r.title), str(r.detail), str(r.ok))
		"update":
			_account_status = "update-required"
			_sync_update_overlay()
		_:
			if audio:
				sim.ui_sound("deny")
			_overlay_for = "unreachable"
			_matchmaking().ask(str(r.title), str(r.detail), str(r.retry), str(r.ok))

func _cancel_search(why: String) -> void:
	if bool(_load_profile().get("firstMatchPending", false)):
		# (firstMatch.ts canCancelSearch)
		if audio:
			sim.ui_sound("deny")
		return
	if not sim.online_cancel():
		_log("[online] the team's leader is searching: kept (%s)" % why)
		return
	_search_ends()
	_log("[online] search cancelled (%s)" % why)

## The search, while a screen hides START (shell.ts QueueStatus startHidden): the Shop, Inventory, pass,
## Settings, Profile or the results.
var _chip: QueueChip
var _search_players := ""
## Dev (--party-do=search:3/40@4): a search that finds nobody else, to look at START and the chip.
var _dev_players := ""
func _chip_poll() -> void:
	if _chip == null:
		if not _searching:
			return
		var layer := CanvasLayer.new()
		layer.layer = 7
		add_child(layer)
		_chip = QueueChip.new()
		layer.add_child(_chip)
		_chip.cancelled.connect(func() -> void:
			if audio:
				sim.ui_sound("tap")
			_cancel_search("chip"))
	var hidden := (is_instance_valid(_over) and not _over is MapPicker) or is_instance_valid(_results_screen) \
		or (is_instance_valid(_open_popup) and (_open_popup is SettingsPopup or _open_popup is ProfileScreen))
	_chip.follow(_search_since if _searching else -1, _search_players, hidden, true)

## START counts (shell.startQueue): this player's search, or the team leader's.
var _search_since := 0
func _search_begins() -> void:
	if _searching:
		return
	_searching = true
	_online_waiting = false
	_search_since = Time.get_ticks_msec()
	_search_players = ""
	_show_searching()

func _show_searching() -> void:
	if is_instance_valid(_lobby_screen):
		_lobby_screen.queue_since = _search_since
		_lobby_screen.queue_players = ""
		_lobby_screen.queue_cancel = Words.t("Cancel")

func _search_ends() -> void:
	_searching = false
	if is_instance_valid(_lobby_screen):
		_lobby_screen.queue_since = -1

## The screen open over the lobby (the Shop, Inventory, pass, map picker), closed when a match is found.
var _over: Object = null
var _go_online := false

## A match was found: the lobby goes, and whatever is open over it.
func _enter_online() -> void:
	if not is_instance_valid(_lobby_screen):
		return
	_go_online = true
	if sim != null and not sim.worker_owned:
		sim.whats_new_do({"op": "leave-lobby"})
	_close_whats_new_now()
	sim.discord_do({"op": "leave-lobby"})
	_close_discord_now()
	if is_instance_valid(_player_popup):
		_player_popup.closed.emit()
	if _lobby_idle:
		_lobby_screen.tapped.emit("online")
	elif is_instance_valid(_open_popup):
		_open_popup.closed.emit()
	elif is_instance_valid(_over):
		if _over is MapPicker:
			_over.closed.emit(_over.mode, _over.fill)
		else:
			_over.emit_signal("closed")

# --- Ranked (tools/sim/ranked.ts) ------------------------------------------------------------------

## The lobby's switch as the save and the account have it.
func _show_rank(p: Dictionary) -> void:
	if account_url != "" and is_instance_valid(_lobby_screen):
		_lobby_screen.set_rank(sim.ranked_switch(p))

## CASUAL or RANKED was tapped (lobbyRank.ts pick, gameController setRanked). A member follows the leader's.
func _pick_rank(ranked: bool) -> void:
	var rank := _lobby_screen.rank
	if ranked and rank.on():
		await _ranked()
		return
	if ranked and bool(rank.model.get("locked", false)):
		sim.ui_sound("ranked:locked")
		rank.say_locked()
		_lobby_screen.queue_redraw()
		return
	var team := sim.team_now()
	var leads: bool = team.is_empty() or team.get("members", []).any(func(m: Dictionary) -> bool: return m.self and m.leader)
	var p := _load_profile()
	if not leads or bool(p.get("ranked", false)) == ranked:
		return
	p["ranked"] = ranked
	_save_profile(p)
	sim.ui_sound("ranked:switch")
	_lobby_save(p)
	_show_rank(p)
	_log("[ranked] %s" % ("RANKED" if ranked else "CASUAL"))

var _open_ranked: RankedScreen

## The Ranked screen over the lobby (gameController onRanked).
func _ranked(tab := "rank") -> void:
	var layer := CanvasLayer.new()
	layer.layer = 6
	add_child(layer)
	var rk := RankedScreen.new()
	rk.sim = sim
	rk.character = _character_of(_load_profile())
	rk.sound.connect(func(n: String) -> void: sim.ui_sound(n))
	layer.add_child(rk)
	_open_ranked = rk
	rk.open(tab)
	# (The beach isn't seen behind it.)
	get_viewport().disable_3d = true
	if is_instance_valid(_lobby_view):
		_lobby_view.process_mode = Node.PROCESS_MODE_DISABLED
	_log("[ranked] open, footprint %.0f MB, objects %d, %s" % [DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), _mem()])
	for arg in DevArgs.list():
		if arg.begins_with("--ranked-tap="):
			# Dev: --ranked-tap=WHAT@s[,WHAT@s...]: what RankedScreen.tap takes (tab:board, week:last, prize, tip:2, back), x, scroll:N.
			for part in arg.substr(13).split(","):
				var bits := part.split("@")
				get_tree().create_timer(float(bits[1])).timeout.connect(func() -> void:
					if not is_instance_valid(rk):
						return
					if bits[0] == "x" and rk.preview:
						rk.preview.closed.emit()
					elif bits[0].begins_with("scroll:"):
						rk.scroll = float(bits[0].substr(7))
						rk._clamp_scroll()
						rk._rows.queue_redraw()
					else:
						rk.tap(bits[0]))
	await rk.closed
	sim.ui_sound("tap")
	_open_ranked = null
	get_viewport().disable_3d = false
	if is_instance_valid(_lobby_view):
		_lobby_view.process_mode = Node.PROCESS_MODE_INHERIT
	layer.queue_free()
	_log("[ranked] closed, footprint %.0f MB, objects %d, %s" % [DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), _mem()])

## What ranked.ts told since the last frame.
func _ranked_told(list: Array) -> void:
	for e in list:
		_log("[ranked] %s" % JSON.stringify(e).left(160))
		match str(e.what):
			"view", "board":
				if is_instance_valid(_open_ranked):
					_open_ranked.told(e)
			"result":
				# (Not up yet: it watches the others first, and asks as it opens.)
				if is_instance_valid(_results_screen):
					_results_screen.set_ranked(sim.ranked_result())
			"prizes":
				if is_instance_valid(_rewards):
					_rewards.show_more(e.prizes)
				elif not (e.prizes as Array).is_empty() or not (e.choices as Array).is_empty():
					_show_rewards(e.prizes, e.choices)
				else:
					_prizes_due = false
			"picked":
				if is_instance_valid(_rewards):
					_rewards.picked(bool(e.ok), str(e.get("say", "")))

func _ranked_tour() -> void:
	_ranked()
	await get_tree().create_timer(1.2).timeout
	for what in ["tab:board", "prize", "x", "tab:rewards", "back"]:
		if what == "x":
			if _open_ranked.preview:
				_open_ranked.preview.closed.emit()
		else:
			_open_ranked.tap(what)
		await get_tree().create_timer(2.2 if what == "prize" else 0.9).timeout
	var prizes := [
		sim.ranked_dev_prize({"prize": {"place": 1, "reward": {"kind": "elimination-effect", "id": "lightning", "name": "Lightning Strike"}}}),
		sim.ranked_dev_prize({"prize": {"place": 0, "reward": {"kind": "coins", "id": "doubloon", "name": "Tidebreak", "amount": 500}}}),
	]
	var pick := sim.ranked_dev_prize({"choice": {"weekId": "dev", "gems": 100, "options": [{"type": "elimination-effect", "id": "saucer-snatch", "name": "Saucer Snatch", "owned": false}, {"type": "emote", "id": "goldRush", "name": "Gold Rush", "owned": true}]}})
	_show_rewards(prizes, [pick])
	for step in [[3.5, "later"], [1.2, "go"], [1.2, "later"], [0.6, ""]]:
		await get_tree().create_timer(step[0]).timeout
		if str(step[1]) != "" and is_instance_valid(_rewards):
			_rewards.tap(str(step[1]))

var _prizes_due := false
var _rewards: RankedRewards

## Weekly prizes, season rewards and a weekly #1's pick show themselves on the quiet lobby, never over a
## match, a search or another page (gameController scheduleRankedPrizes): .9 s after the server says so,
## then every 2.5 s, a minute long.
func _schedule_prizes() -> void:
	if _prizes_due or is_instance_valid(_rewards):
		return
	_prizes_due = true
	for i in 25:
		await get_tree().create_timer(0.9 if i == 0 else 2.5).timeout
		if _lobby_quiet() and sim.ranked_waiting():
			sim.ranked_do({"op": "prizes"})
			return
	_prizes_due = false

var _first_match_pending := false

func _lobby_quiet_base() -> bool:
	if not (_lobby_idle and _loading == null and not _searching and not _first_searching and not _announcing and not _update_shown() and not _first_match_pending):
		return false
	if not (is_instance_valid(_lobby_screen) and is_instance_valid(_lobby_view)):
		return false
	if _overlay != null and _overlay.state != "":
		return false
	if is_instance_valid(_open_popup) or is_instance_valid(_player_popup) or is_instance_valid(_report_popup) or is_instance_valid(_bug_popup) or is_instance_valid(_rewards) or is_instance_valid(_whats_new_popup):
		return false
	if _lobby_screen.friend_banner != null and _lobby_screen.friend_banner.showing():
		return false
	if _lobby_screen.invite_card != null and _lobby_screen.invite_card.visible:
		return false
	return true

func _lobby_quiet() -> bool:
	return _lobby_quiet_base() and not is_instance_valid(_discord_popup) and not sim.whats_new_blocking()

func _show_rewards(prizes: Array, choices: Array) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 8
	add_child(layer)
	var show := RankedRewards.new()
	show.sim = sim
	show.save = _shop_save(_load_profile())
	_rewards = show
	show.sound.connect(func(n: String) -> void: sim.ui_sound(n))
	show.sound_amount.connect(func(n: String, amount: float) -> void: sim.ui_sound(n, amount))
	show.asked.connect(func(op: Dictionary) -> void: sim.ranked_do(op))
	show.equip.connect(func(item: Dictionary) -> void:
		if is_instance_valid(_lobby_view) and is_instance_valid(_lobby_screen):
			show.save = _shop_save(_equip_item(item, _lobby_view, _lobby_screen))
			_log("[ranked] equipped %s %s" % [item.kind, item.id]))
	layer.add_child(show)
	_log("[ranked] %d prizes, %d picks, %s" % [prizes.size(), choices.size(), _mem()])
	show.show_prizes(prizes, choices)
	for arg in DevArgs.list():
		if arg.begins_with("--prize-tap="):
			# Dev: --prize-tap=WHAT@s[,WHAT@s...]: what RankedRewards.tap takes, seconds after the first card.
			for part in arg.substr(12).split(","):
				get_tree().create_timer(float(part.get_slice("@", 1))).timeout.connect(func() -> void:
					if is_instance_valid(show):
						show.tap(part.get_slice("@", 0)))
	await show.closed
	_rewards = null
	_prizes_due = false
	layer.queue_free()
	_log("[ranked] prizes closed, %s" % _mem())

## A Ranked moment (playRankedSound): a rank-up's impacts are felt too.
func _ranked_sound(n: String, amount: float) -> void:
	sim.ui_sound("ranked:" + n, amount)
	if n in ["star", "board", "stamp", "top", "division"]:
		Haptics.tap()

var _results_screen: ResultsScreen
var _promo: RankPromo

## A new rank, over the results (rankedResult.ts promotionCeremony), until the player taps on.
func _promote(promo: Dictionary) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 8
	add_child(layer)
	var show := RankPromo.new()
	_promo = show
	show.sound.connect(_ranked_sound)
	layer.add_child(show)
	show.show_change(promo)
	_log("[ranked] %s: %s -> %s" % [promo.kind, promo.from.name, promo.to.name])
	if _auto():
		get_tree().create_timer(8.0).timeout.connect(func() -> void:
			if is_instance_valid(show):
				show.tap())
	for arg in DevArgs.list():
		if arg.begins_with("--promo-tap="):
			# Dev: --promo-tap=1.2,3: taps that many seconds after it opens.
			for at in arg.substr(12).split(","):
				get_tree().create_timer(float(at)).timeout.connect(func() -> void:
					if is_instance_valid(show):
						show.tap())
	await show.closed
	_log("[ranked] promotion closed, %s" % _mem())
	layer.queue_free()

## Dev (--results={match result spec}, with --ranked-change={before,after,placementPoints,koPoints,cost,tags}):
## the results of a match that wasn't played; HOME or PLAY AGAIN shows them again.
func _dev_results(spec: Dictionary) -> void:
	if "--then-lobby" in DevArgs.list():
		# (As if the lobby had been seen before this match: what it paid flies in there.)
		var was := _load_profile()
		LobbyGains.seen(str(was.get("accountId", "")), was)
		await _show_results(spec)
		_cover_return()
		_show_lobby()
		return
	for i in maxi(1, int(_dev_json("--results-rounds=", 1))):
		await _show_results(spec)
		await get_tree().process_frame
		await get_tree().process_frame
		_log("[results] round %d closed, footprint %.0f MB, objects %d, %s" % [i + 1, DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), _mem()])

func _dev_json(flag: String, otherwise: Variant) -> Variant:
	for arg in DevArgs.list():
		if arg.begins_with(flag):
			return JSON.parse_string(arg.substr(flag.length()))
	return otherwise

func _has_results_pass() -> bool:
	for arg in DevArgs.list():
		if arg == "--results-pass" or arg.begins_with("--results-pass="):
			return true
	return false

## Dev (--results-pass[=JSON]): live gameController.ts debugResults spec.pass (~line 2104).
func _dev_results_pass(xp_earned: int) -> Dictionary:
	for arg in DevArgs.list():
		if arg.begins_with("--results-pass="):
			var parsed: Variant = JSON.parse_string(arg.substr(15))
			if parsed is Dictionary:
				return parsed
		elif arg == "--results-pass":
			return {
				"xpEarned": xp_earned,
				"tier": 3,
				"tierUp": 0,
				"fillFrom": 0.2,
				"fillTo": 0.55,
				"challenges": [{"label": "Eliminate 10 players", "from": 3, "to": 10, "target": 10, "done": true, "xp": 200, "unit": "count", "mode": "royale"}],
			}
	return {}

## The team stands on the beach, its tags over them.
func _show_team(team: Dictionary) -> void:
	if is_instance_valid(_lobby_screen):
		_lobby_screen.set_team(team)
	if is_instance_valid(_lobby_view):
		_lobby_view.set_mates(team.get("members", []).filter(func(m: Dictionary) -> bool: return not m.self))

# --- The lobby's team (tools/sim/party.ts) ---------------------------------------------------------

func _lobby_save(p: Dictionary) -> void:
	sim.lobby_save({"mode": str(p.get("mode", "solo-bots")), "fill": bool(p.get("fill", true)), "ranked": bool(p.get("ranked", false)), "name": str(p.get("name", "")), "level": int(p.get("level", 1))})

## Ends the results screen from outside ("searching": the team is already on its next match; "home").
var _results_end := ""

## What happened to the team since the last frame (party.ts lobbyTake).
func _lobby_events(e: Dictionary) -> void:
	for s in e.get("sounds", []):
		if audio:
			sim.ui_sound(str(s[0]), float(s[1]))
	if e.get("settings") is Dictionary:
		# The leader's pick, or a bigger team's mode.
		var p := _load_profile()
		p["mode"] = str(e.settings.mode)
		p["fill"] = bool(e.settings.fill)
		p["ranked"] = bool(e.settings.get("ranked", false))
		_save_profile(p)
		sim.set_online_mode(str(p.mode), bool(p.fill), bool(p.ranked))
		_show_rank(p)
		_log("[party] the lobby is set to %s, fill %s%s" % [p.mode, p.fill, ", ranked" if p.ranked else ""])
	if e.has("queue"):
		_log("[party] search %s" % e.queue)
		if str(e.queue) == "on":
			_search_begins()
			_results_end = "searching"
			if is_instance_valid(match_node) and (match_node as MatchView).watching_after_result():
				match_node.leave_spectating()
		else:
			_search_ends()
	if e.has("team"):
		var team: Dictionary = e.team if e.team is Dictionary else {}
		var said: Array = team.get("members", []).map(func(m: Dictionary) -> String: return "%s%s" % [m.name, {"leader": "*", "yes": "+"}.get(str(m.box), "")])
		_log("[party] team %s %s" % [e.get("code", ""), said])
		_show_team(team)
	if e.has("dances"):
		for d in e.dances:
			_log("[party] %s dances %s" % [d[0], d[1]])
			if is_instance_valid(_lobby_view):
				_lobby_view.mate_dance(str(d[0]), str(d[1]) if d[1] != null else "")
	if e.get("nudge", false) and is_instance_valid(_lobby_screen):
		_lobby_screen.nudge_team()
	if e.has("notice"):
		_log("[party] notice: %s" % e.notice)
	if e.has("friends") or e.has("card"):
		if is_instance_valid(_lobby_screen):
			_lobby_screen.set_friends(sim.friends_count(), sim.friends_card())
	for view in e.get("banners", []):
		_log("[friends] banner %s: %s" % [view.kind, "".join(view.words)])
		if is_instance_valid(_lobby_screen):
			_lobby_screen.show_banner(view)
	if e.has("chat") or e.has("feed"):
		_team_chat().refresh()
		for line in e.get("feed", []):
			chat.feed(line)
		_log("[chat] %s, %d lines, %d unread%s" % [chat.model.place, (chat.model.lines as Array).size(), chat.model.unread, ", open" if chat.model.open else ""])
	if is_instance_valid(match_node):
		for b in e.get("bubbles", []):
			(match_node as MatchView).chat_bubble(str(b[0]), str(b[1]))
	if e.get("report") is Dictionary and is_instance_valid(_report_popup):
		_report_popup.answer(e.report)
		_log("[report] %s" % e.report)
	if e.get("bug") is Dictionary and is_instance_valid(_bug_popup):
		_bug_popup.answer(e.bug)
		_log("[bug] %s" % e.bug)
	if e.has("player") and is_instance_valid(_player_popup):
		_player_popup.refresh()
	if e.has("toLobby"):
		_results_end = "home"
	if e.get("problem") is Dictionary:
		var pr: Dictionary = e.problem
		_log("[party] %s: %s" % [pr.title, pr.detail])
		if _first_searching:
			_first_problem = pr
		else:
			_overlay_for = "problem"
			_matchmaking().show_problem(str(pr.title), str(pr.detail), str(pr.ok))

## Team chat, over the lobby and the match, under their popups (made with the first team).
var chat: TeamChat
func _team_chat() -> TeamChat:
	if chat == null:
		var layer := CanvasLayer.new()
		layer.layer = 6
		add_child(layer)
		move_child(layer, 0)
		chat = TeamChat.new()
		chat.sim = sim
		chat.lobby = _lobby_screen if is_instance_valid(_lobby_screen) else null
		layer.add_child(chat)
		_dev_chat()
	return chat

## Dev: --chat=button:chat@8;tap:chip:0@9;type:words@9;keyboard:202@9;scroll:0@9 (seconds after the chat is there).
func _dev_chat() -> void:
	for arg in DevArgs.list():
		if not arg.begins_with("--chat="):
			continue
		for part in arg.substr(7).split(";"):
			var at := part.rfind("@")
			get_tree().create_timer(float(part.substr(at + 1))).timeout.connect(_dev_chat_do.bind(part.left(at)))

func _dev_chat_do(what: String) -> void:
	var rest := what.substr(what.find(":") + 1)
	_log("[chat] dev %s" % what)
	match what.get_slice(":", 0):
		"button":
			chat.press_button(rest)
		"tap":
			chat.tap(rest)
		"type":
			chat._field.text = rest
			chat._type.queue_redraw()
		"keyboard":
			chat.test_keyboard = float(rest)
			if float(rest) > 0.0:
				chat._field.grab_focus()
			else:
				chat._field.release_focus()
		"scroll":
			chat._to = float(rest)

## Dev: --party-do=create@3,leave@9,ready@5,remove:ID@5,start@8,play-again@60: the team's buttons, that many seconds in.
func _dev_party() -> void:
	for arg in DevArgs.list():
		if arg.begins_with("--party-do="):
			for part in arg.substr(11).split(","):
				var bits := part.split("@")
				get_tree().create_timer(float(bits[1])).timeout.connect(func() -> void:
					_log("[party] dev %s" % bits[0])
					if bits[0] == "join:mate":
						# (the team a scripted friend made: tools/dev-party.sh)
						var found := RegEx.create_from_string("party ([A-Z0-9]{4,}):").search(FileAccess.get_file_as_string("res://../build/dev/mate-Nimbus.log"))
						sim.party_do("join", found.get_string(1) if found else "")
					elif bits[0].begins_with("tap:"):
						# (tap:X:Y in CSS px: a finger on the lobby there)
						for down in [true, false]:
							var touch := InputEventScreenTouch.new()
							touch.position = Vector2(float(bits[0].get_slice(":", 1)), float(bits[0].get_slice(":", 2)))
							touch.pressed = down
							if is_instance_valid(_lobby_screen):
								_lobby_screen._gui_input(touch)
					elif bits[0] in ["card:yes", "card:no"]:
						# (the invite card's button, pressed where it is drawn)
						var card := _lobby_screen.invite_card if is_instance_valid(_lobby_screen) else null
						if card:
							var at := (card._yes if bits[0] == "card:yes" else card._no).get_center()
							card.press(at, true)
							card.press(at, false)
					elif bits[0].begins_with("search:"):
						_dev_players = bits[0].substr(7)
						_search_begins()
					elif bits[0] == "requeue":
						sim.online_queue()   # (a next match begins while this one is watched)
					elif bits[0] == "start":
						if is_instance_valid(_lobby_screen):
							_lobby_screen.tapped.emit("start")
					else:
						sim.party_do(bits[0].get_slice(":", 0), bits[0].get_slice(":", 1) if ":" in bits[0] else ""))

## Each frame in the lobby: the players found, a match starting (the lobby goes), a dropped
## connection, a slow one come up.
func _search_poll() -> void:
	if _first_searching:
		return
	_chip_poll()
	_offer_poll()
	if _online_waiting and not _searching and is_instance_valid(_lobby_screen):
		# The server put this connection back into the match it was in (onOnlineMatchStart from the lobby).
		_online_waiting = false
		_online_landing = false
		_log("[online] back into a running match")
		_enter_online()
		return
	if not (_searching or (_overlay != null and _overlay_for == "connecting" and _overlay.state == "waiting")):
		return
	var s := sim.online_search()
	if s.get("connected", false) and _overlay != null and _overlay.state == "waiting":
		_overlay.hide_overlay()
		_begin_search(true)
		return
	if not _searching:
		return
	var players: Variant = s.get("players")
	var p := str(players) if players != null else _dev_players
	_search_players = p
	if is_instance_valid(_lobby_screen):
		if p != _lobby_screen.queue_players:
			_lobby_screen.queue_players = p
			_lobby_screen.queue_cancel = Words.t("{players} · Cancel", {"players": p}) if p != "" else Words.t("Cancel")
			_log("[online] players %s" % p)
	if s.get("lost", false):
		_searching = false
		if is_instance_valid(_lobby_screen):
			_lobby_screen.queue_since = -1
		_overlay_for = "problem"
		_matchmaking().show_problem(str(s.title), str(s.detail), str(s.ok))
		_log("[online] connection lost while searching")
		return
	if (s.get("landing", false) or _online_waiting) and is_instance_valid(_lobby_screen):
		# (A team's next match can be found while the results still close: it waits for the lobby.)
		# A room's landing selection (openOnlineLanding), or a match started without one.
		_searching = false
		if _overlay != null and _overlay_for in ["rejoining", "offer"]:
			_overlay.hide_overlay()
		_online_landing = bool(s.get("landing", false))
		_log("[online] %s" % ("landing selection" if _online_landing else "match started"))
		_lobby_screen.queue_since = -1
		_enter_online()

## `still`: the picture of the match that was dropped out of, held until it is up again.
func _start(still: CanvasLayer = null) -> void:
	# (An Inventory left open when an online match starts turns the 3D off: it is drawn again.)
	get_viewport().disable_3d = false
	var view := MatchView.new()
	view.sim = sim
	view.net = net
	if net_play:
		view.online = true
		_online_waiting = false
		if _online_landing:
			view.online_landing = true
			view.island = str(sim.online_landing().get("island", "frontier"))
	# The map picker's choice (Solo, Duo or Squad; Fill team).
	var saved := _load_profile()
	view.team_size = {"duo-royale": 2, "squad-royale": 4}.get(str(saved.get("mode", "")), 1)
	view.team_fill = bool(saved.get("fill", true))
	view.first_match = bool(saved.get("firstMatchPending", false))
	if net_play and not _auto() and still == null:
		# showMatchFound: the map's banner and a loading bar until the landing map (or the match) is up.
		_cover({"kind": "found", "mode": _royale_mode(saved), "island": view.island if view.online_landing else ""})
		await get_tree().process_frame
		await get_tree().process_frame
	# The landing screen first (the live solo flow), unless a dev run starts on the ground.
	view.landing = not ("--no-landing" in DevArgs.list())
	view.finished.connect(_on_finished, CONNECT_ONE_SHOT)
	match_node = view
	view.report_pressed.connect(func(players: Array) -> void: _report(players))
	view.report_bug.connect(func() -> void: _report_bug("match"))
	view.notifications_toggled.connect(_on_notifications_toggled)
	add_child(view)
	_screen_sound("landing" if view.landing else "match")
	_log("[match] %d started, footprint %.0f MB (peak %.0f)" % [matches_done + 1, DeviceInfo.footprint_mb(), DeviceInfo.footprint_peak_mb()])
	if view.landing:
		await view.overview.captured
		if "--instant-launch" in DevArgs.list():
			# Dev (soaks): the landing flow without its screen: the drop starts at once.
			view.launch(null)
			if still != null:
				_drop_when_up(still, view)
			return
		var screen_layer := CanvasLayer.new()
		screen_layer.layer = 5
		add_child(screen_layer)
		var landing := LandingScreen.new()
		landing.sim = sim
		screen_layer.add_child(landing)
		_uncover()
		if view.online_landing:
			landing.can_exit = not view.first_match
			landing.open_online(view.overview.texture)
			landing.left.connect(func() -> void: landing.launched.emit("left"))
		else:
			landing.open(view.seed_value, view.island, view.overview.texture)
		if still != null:
			_drop_still(still)
		var target: Variant = await landing.launched
		if view.online_landing:
			_online_landing = false
			_online_waiting = false
			var lost := sim.online_landing() if target is String and target == "lost" else {}
			sim.online_landing_done()
			if target is String and (target == "left" or target == "lost"):
				# The exit (finishExitOnlineLanding), or the connection dropped (onOnlineClosed in the
				# landing): no match, no result; the lobby (its connection closed), and for a drop
				# "Connection lost".
				_log("[online] %s before the drop" % ("left the room" if target == "left" else "connection lost"))
				match_node = null
				view.queue_free()
				screen_layer.queue_free()
				_show_lobby()
				if target == "lost":
					_overlay_for = "problem"
					_matchmaking().show_problem(str(lost.get("title", Words.t("Connection lost"))), str(lost.get("detail", "")), str(lost.get("ok", Words.t("OK"))))
				return
			_log("[online] drop: target %s" % [target])
		_screen_sound("match")
		view.launch(target)
		_drop_when_up(screen_layer, view)
	else:
		_uncover()
		if still != null:
			_drop_when_up(still, view)

## Takes `layer` (the landing's white, the picture of the match dropped out of) away once the match
## draws its own first picture: before it, the bare ground and an empty HUD would flash.
func _drop_when_up(layer: CanvasLayer, view: MatchView) -> void:
	var since := Time.get_ticks_msec()
	while is_instance_valid(view) and view.frame.is_empty() and Time.get_ticks_msec() - since < 3000:
		await get_tree().process_frame
	for i in 5:   # (the minimap's picture comes a few frames after the rest)
		await get_tree().process_frame
	_drop_still(layer)

func _on_finished() -> void:
	var still := _hold_picture()
	if (match_node as MatchView).rejoined:
		# Back in after a drop, or the team's next match began while the last one was watched.
		_log("[online] on to the match the server sent: built again")
		match_node.queue_free()
		match_node = null
		await get_tree().process_frame
		await get_tree().process_frame
		sim.collect_garbage()
		var search := sim.online_search()
		_online_landing = bool(search.get("landing", false))
		_start(still)
		return
	matches_done += 1
	_screen_sound("results")
	var left_home: bool = (match_node as MatchView).left_home
	match_node.queue_free()
	match_node = null
	await get_tree().process_frame
	await get_tree().process_frame
	var before_gc := DeviceInfo.footprint_mb()
	sim.collect_garbage()
	_log("[match] %d ended, footprint after teardown %.0f MB (%.0f before JS GC), orphan nodes %d, objects %d (nodes %d, resources %d), %s" % [matches_done, DeviceInfo.footprint_mb(), before_gc, Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT), _mem()])
	_log("[fonts] " + UiScreen.font_report())
	if net_play:
		_log("[net] " + sim.online_stats())
	if audio:
		_log("[audio] " + audio.report() + " " + JSON.stringify(sim.audio_stats()))
	if max_matches > 0 and matches_done >= max_matches:
		DevArgs.over(get_tree())
		return
	if "--no-results" in DevArgs.list():
		_drop_still(still)
		_start()
		return
	_drop_still(still)
	if left_home:
		sim.match_left_home()
		var problem := sim.online_problem()
		_log("[online] %s" % (str(problem.title) if not problem.is_empty() else "left the match: the lobby (no result yet)"))
		_cover_return()
		_show_lobby()
		if not problem.is_empty():
			_overlay_for = "problem"
			_matchmaking().show_problem(str(problem.title), str(problem.detail), str(problem.ok))
		return
	var ended := _load_profile()
	if bool(ended.get("firstMatchPending", false)):
		# afterBattleRoyaleResult: the forced first match is behind the player.
		ended.firstMatchPending = false
		_save_profile(ended)
		_log("[first] the first match is played")
	sim.discord_do({"op": "match-finished", "left": false})
	var choice: String = await _show_results()
	if net_play:
		# Online: HOME to the lobby; PLAY AGAIN to the lobby searching (startMatch -> searchFromLobby).
		_search_again = choice == "again" and not _searching
		_cover_return()
		_show_lobby()
		return
	if choice == "home" and not ("--no-lobby" in DevArgs.list() or "--no-landing" in DevArgs.list()):
		_cover_return()
		_show_lobby()
	else:
		_start()

## The screen as it is, held over everything while one scene goes and the next is built (a plain grey
## screen showed between the match and its results).
func _hold_picture() -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = 100
	# (Without a window there is no picture, only an error in the log.)
	var image := get_viewport().get_texture().get_image() if DisplayServer.get_name() != "headless" else null
	if image != null:
		var rect := TextureRect.new()
		rect.texture = ImageTexture.create_from_image(image)
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(rect)
	add_child(layer)
	return layer

## Lets it go once the next screen has drawn.
func _drop_still(layer: CanvasLayer) -> void:
	for i in 3:
		await get_tree().process_frame
	layer.queue_free()

## The results of the match that just ended (its state is still the runtime's), until PLAY AGAIN or
## HOME: returns "again" or "home". Soak runs press HOME themselves (--play-again: PLAY AGAIN).
func _show_results(spec := {}) -> String:
	var profile := _load_profile()
	var ask_review := spec.is_empty() or "--review-test" in DevArgs.list()
	var req := {"profile": profile, "review": ask_review}
	if not spec.is_empty():
		req["spec"] = spec
	var result := sim.results(req)
	if result.is_empty():
		return "again"
	profile.level = int(result.levelAfter.level)
	profile.xp = int(result.levelAfter.xp)
	profile.need = int(result.levelAfter.need)
	profile.coins = int(profile.get("coins", 120)) + int(result.coins)
	LobbyGains.expect(int(result.coins), int(result.xp))
	_save_profile(profile)
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var screen := ResultsScreen.new()
	if audio:
		screen.sound.connect(func(name: String, progress: float) -> void: sim.audio_result(name, progress))
	layer.add_child(screen)
	screen.ranked_sound.connect(_ranked_sound)
	screen.promoted.connect(_promote)
	_results_screen = screen
	get_tree().create_timer(0.6).timeout.connect(LandingScreen.ahead)   # (PLAY AGAIN goes straight to the map)
	screen.show_result(result)
	if bool(result.get("reviewAsk", false)):
		# gameController.ts askForReviewSoon: 1600 ms after results appear, skipped if already left.
		_log("[review] eligible: scheduling rating card in 1.6 s")
		get_tree().create_timer(1.6).timeout.connect(func() -> void:
			if is_instance_valid(screen) and _results_screen == screen:
				var requested := NativeReview.request()
				_log("[review] requested (ios=%s)" % str(requested)))
	screen.set_hero(sim, str(spec.get("character", _character_of(profile))), str(spec.get("face", "")))
	var change: Variant = _dev_json("--ranked-change=", {})
	var ranked := sim.ranked_result(change) if net_play or not change.is_empty() else {}
	if not ranked.is_empty():
		screen.set_ranked(ranked)
	var pass_prog := _dev_results_pass(int(result.xp))
	if pass_prog.is_empty() and net_play:
		pass_prog = sim.pass_progress()
	if not pass_prog.is_empty():
		_log("[pass] results progress: +%d XP, tier %d (+%d), %d challenges" % [int(pass_prog.get("xpEarned", 0)), int(pass_prog.get("tier", 0)), int(pass_prog.get("tierUp", 0)), (pass_prog.get("challenges", []) as Array).size()])
		screen.set_pass_progress(pass_prog)
	var met := sim.report_players() if net_play else []
	if not met.is_empty():
		screen.report_label = sim.report_label()
		screen.report.connect(func() -> void: _report(met))
	if spec.has("mates"):
		# Dev: a made-up team on the results ("mates": how many others).
		var list := [{"id": "self", "name": Words.t("You"), "ready": false, "self": true, "character": _character_of(profile)}]
		for i in int(spec.mates):
			list.append({"id": "m%d" % i, "name": ["Bo", "Cyrus the Bold", "Dee"][i], "ready": i == 1, "self": false, "character": ["moose", "ivy", "grit"][i]})
		screen.set_team({"members": list, "clock": "All ready in 12s or back to the lobby", "urgent": false})
	_log("[results] %s #%d, %d KOs, +%d XP, +%d coins, footprint %.0f MB" % [result.tier, int(result.placement), int(result.kos), int(result.xp), int(result.coins), DeviceInfo.footprint_mb()])
	var again := "--play-again" in DevArgs.list()
	if _auto() or again or "--then-lobby" in DevArgs.list():
		get_tree().create_timer(float(result.timeline.actionsAt) / 1000.0 + float(_dev_json("--results-stay=", 1.5))).timeout.connect(func() -> void:
			if is_instance_valid(screen):
				if again:
					screen.play_again.emit()
				else:
					screen.home.emit())
	var done := [""]
	_results_end = "searching" if _searching else ""
	screen.play_again.connect(func() -> void:
		# In a team PLAY AGAIN is being ready: the next match starts once everyone is (playAgain).
		if sim.party_do("play-again") != "team":
			done[0] = "again")
	screen.home.connect(func() -> void: done[0] = "home")
	if audio:
		screen.play_again.connect(func() -> void: sim.ui_sound("tap"))
		screen.home.connect(func() -> void: sim.ui_sound("tap"))
	var asked_at := 0
	while done[0] == "":
		if net_play and Time.get_ticks_msec() >= asked_at:
			asked_at = Time.get_ticks_msec() + 250
			var team := sim.party_check_now()
			for m in team.get("members", []):
				if m.self:
					m.character = _character_of(profile)
			screen.set_team(team)
		await get_tree().process_frame
		if _results_end != "":
			done[0] = _results_end
	# The last match's points are not the next one's.
	_results_screen = null
	if is_instance_valid(_promo):
		_promo.closed.emit()   # (the team is already off to its next match)
	if net_play:
		sim.ranked_do({"op": "forget"})
		sim.pass_progress_forget()
	layer.queue_free()
	return done[0]

var _leave_watch := -1.0

func _process(_delta: float) -> void:
	_notify_poll()
	_native_pump()
	if sim != null and not sim.worker_owned:
		var q := _lobby_quiet_base()
		if q != _discord_quiet:
			_discord_quiet = q
			sim.discord_do({"op": "quiet", "on": q})
		var wq := q and not is_instance_valid(_discord_popup)
		if wq != _whats_new_quiet:
			_whats_new_quiet = wq
			sim.whats_new_do({"op": "quiet", "on": wq})
	if account_url != "":
		_account_poll()
		_search_poll()
	elif sim != null and not sim.worker_owned:
		_account_poll()
	if _leave_watch < 0.0:
		_leave_watch = float(_dev_json("--leave-watch=", 0.0))
	if _leave_watch > 0.0 and is_instance_valid(match_node) and (match_node as MatchView).watching_after_result():
		# Dev (--leave-watch=SECONDS): out, then off to the results instead of watching to the end.
		_leave_watch -= _delta
		if _leave_watch <= 0.0:
			match_node.leave_spectating()
			_leave_watch = -1.0

var _account_status := ""

## What the account has new: its store (the session) to keep, a profile fresh from the server.
func _account_poll() -> void:
	var t := sim.account_take()
	if t.is_empty():
		return
	if t.get("claim") is Dictionary and is_instance_valid(_name_screen):
		_name_screen.answer(t.claim)
	if t.has("store"):
		var f := FileAccess.open("user://account.json", FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(t.store))
			f.close()
	if t.get("lobby") is Dictionary:
		_lobby_events(t.lobby)
	if t.has("status"):
		_account_status = str(t.status)
		_offer_asked = _offer_asked and _account_status == "online"
		_log("[account] %s" % _account_status)
		_sync_update_overlay()
	if t.get("profile") is Dictionary:
		var p := _load_profile()
		var m := sim.account_merge(p, t.profile, str(t.get("reason", "sync")))
		if m.is_empty():
			_log("[account] merge failed")
			return
		for k in ["name", "level", "xp", "need", "coins", "gems", "inventory", "loadout", "accountId", "season", "nameColors", "handle"]:
			if m.has(k):
				p[k] = m[k]
		if m.get("hasPlayed", false) and p.has("tutorialDone") and (not p.tutorialDone or p.get("firstMatchPending", false)) and not _first_searching and not is_instance_valid(match_node):
			# markReturningPlayer: an account that has played gets no lesson and no forced first match.
			p.tutorialDone = true
			p.firstMatchPending = false
			_log("[first] a returning player")
		_save_profile(p)
		if is_instance_valid(_name_screen) and p.get("handle") != null:
			_name_screen.claimed.emit("")   # accountRestored: the account brought its name
		var inv: Dictionary = p.inventory
		if sim.ranked_waiting():
			_schedule_prizes()
		_log("[account] synced (%s) %s: level %d, %d coins, %d gems, characters %s, parachutes %s, wearing %s / %s" % [t.get("reason", "sync"), p.get("accountId", "?"), int(p.level), int(p.coins), int(p.gems), inv.get("ownedCharacters", []), inv.get("ownedParachutes", []), _character_of(p), _parachute_of(p)])
		_apply_character(_character_of(p))
		sim.set_emote_loadout((p.loadout as Dictionary).get("favoriteEmotes"), inv.get("ownedEmotes"))
		sim.set_player_parachute(_parachute_of(p))
		sim.set_player_elimination_effect(_effect_of(p))
		sim.set_player_weapon_skins((p.loadout as Dictionary).get("weaponSkinIds", {}))
		if is_instance_valid(_lobby_screen):
			_lobby_screen.set_profile(p)
			_show_rank(p)
			_lobby_emotes(_lobby_screen)
		if is_instance_valid(_lobby_view) and _lobby_view.character_id != _character_of(p):
			_lobby_view.set_character(_character_of(p))
		if is_instance_valid(_open_shop) and not t.has("buy"):
			_open_shop.update_save(_shop_save(p))
		if is_instance_valid(_open_pass):
			_open_pass.update_save(_shop_save(p))
	if t.get("ranked") is Array:
		_ranked_told(t.ranked)
	if t.get("discord") is Array:
		_discord_told(t.discord)
	if t.get("whatsNew") is Array:
		_whats_new_told(t.whatsNew)
	if t.get("notify") is Array:
		_notify_told(t.notify)
	if t.has("news"):
		_log("[news] %d unread" % sim.news_unread())
		if is_instance_valid(_lobby_screen):
			_lobby_screen.unread_news = sim.news_unread()
		if sim.news_announce() != "" and not _announcing:
			_announce_news()
	if is_instance_valid(_open_popup):
		if _open_popup is ProfileScreen:
			_open_popup.save = _profile_save(_load_profile())
		if t.get("profileDid") is Array:
			for a in t.profileDid:
				_log("[profile] %s: %s" % [a.op, "ok" if a.ok else "refused: %s" % a.get("say", "")])
				_open_popup.answer(a)
				if a.ok and str(a.op) in ["sign-out", "delete"]:
					_start_over = true
		_open_popup.refresh()
		if _start_over:
			_open_popup.closed.emit()
	if t.get("season") is Dictionary:
		var r: Dictionary = t.season
		_log("[pass] season %s: %s" % [r.get("op", "?"), "ok" if r.get("ok", false) else "refused: %s" % r.get("say", "")])
		if is_instance_valid(_open_pass):
			_open_pass.season_reply(r)
	if t.get("passProgress", false):
		if is_instance_valid(_results_screen):
			var pp := sim.pass_progress()
			if not pp.is_empty():
				_log("[pass] results progress: +%d XP, tier %d (+%d), %d challenges" % [int(pp.get("xpEarned", 0)), int(pp.get("tier", 0)), int(pp.get("tierUp", 0)), (pp.get("challenges", []) as Array).size()])
				_results_screen.set_pass_progress(pp)
	if t.get("iap") is Array:
		for r in t.iap:
			_log("[iap] %s %s: %s" % [r.get("op", "?"), r.get("productId", ""), r.get("outcome", r.get("say", r.get("ok", "")))])
			if is_instance_valid(_open_shop):
				_open_shop.iap_reply(r, _shop_save(_load_profile()))
			if is_instance_valid(_open_pass):
				_open_pass.iap_reply(r)
	if t.get("buy") is Dictionary:
		var b: Dictionary = t.buy
		_log("[shop] bought %s: %s" % [b.get("offerId", "?"), "ok (%s)" % b.get("sound", "") if b.get("ok", false) else "refused: %s" % b.get("say", "")])
		if is_instance_valid(_open_shop):
			_open_shop.buy_reply(b, _shop_save(_load_profile()))

# --- Update required (live ui/shell.ts updateOverlay, styles/account.css .update-overlay) -----------

var _update_overlay: UpdateOverlay
var _dev_update_required := false

## Dev (--update-required or --update-required=DELAY[,DURATION]): shows the update screen on cue.
func _setup_dev_update() -> void:
	for arg in DevArgs.list():
		if arg == "--update-required":
			_dev_update_required = true
		elif arg.begins_with("--update-required="):
			var parts := arg.substr(18).split(",")
			var delay := float(parts[0])
			if delay <= 0.0:
				_dev_update_required = true
			else:
				get_tree().create_timer(delay, true, false, true).timeout.connect(func() -> void:
					_dev_update_required = true
					_sync_update_overlay())
			if parts.size() > 1 and float(parts[1]) > 0.0:
				get_tree().create_timer(maxf(0.0, delay) + float(parts[1]), true, false, true).timeout.connect(func() -> void:
					_dev_update_required = false
					_sync_update_overlay())

func _update_required() -> bool:
	return _account_status == "update-required" or _dev_update_required

func _update_shown() -> bool:
	return is_instance_valid(_update_overlay) and _update_overlay.visible and not _update_overlay.is_closing()

func _sync_update_overlay() -> void:
	if _update_required():
		if _searching:
			if sim != null and not sim.worker_owned:
				sim.online_cancel()
			_search_ends()
		if _overlay != null and _overlay.state != "":
			_overlay.hide_overlay()
		if not is_instance_valid(_update_overlay):
			var layer := CanvasLayer.new()
			layer.layer = 95
			add_child(layer)
			var overlay := UpdateOverlay.new()
			layer.add_child(overlay)
			overlay.update_pressed.connect(_open_app_store)
			overlay.closed.connect(func() -> void:
				if _update_overlay == overlay:
					_update_overlay = null
				layer.queue_free())
			_update_overlay = overlay
			overlay.open_popup()
			_log("[update] shown")
		elif _update_overlay.is_closing():
			_update_overlay.open_popup()
			_log("[update] shown")
	elif is_instance_valid(_update_overlay) and not _update_overlay.is_closing():
		_update_overlay.close_popup()
		_log("[update] hidden")

func _open_app_store() -> void:
	_log("[update] open App Store -> %s" % UpdateOverlay.APP_STORE_URL)
	if not ("--no-open" in DevArgs.list()):
		OS.shell_open(UpdateOverlay.APP_STORE_URL)

# --- Discord reward and invitation (tools/sim/discord.ts, ui/discord_screen.gd) -------------------

var _discord_popup: DiscordScreen
var _discord_layer: CanvasLayer
var _discord_quiet := false

func _discord_told(list: Array) -> void:
	for e in list:
		match str(e.get("what", "")):
			"open":
				_open_discord(str(e.get("kind", "reward")), e.get("view", {}))
			"update":
				if is_instance_valid(_discord_popup):
					_discord_popup.update_view(str(e.get("kind", "reward")), e.get("view", {}))
			"close":
				if is_instance_valid(_discord_popup) and not _discord_popup.is_closing():
					_discord_popup.close_popup()
			"open-url":
				_open_external(str(e.get("url", "")), "discord")
			"expect-coins":
				LobbyGains.expect_wallet()
				_log("[discord] expecting coins")

func _open_discord(kind: String, view: Dictionary) -> void:
	_log("[discord] open %s (joined=%s, busy=%s, problem=%s)" % [kind, str(view.get("joined", false)), str(view.get("busy", false)), str(view.get("problem", ""))])
	if is_instance_valid(_discord_popup):
		_discord_popup.open_view(kind, view)
		return
	var layer := CanvasLayer.new()
	layer.layer = 7
	add_child(layer)
	var popup := DiscordScreen.new()
	layer.add_child(popup)
	_discord_layer = layer
	_discord_popup = popup
	popup.action_tapped.connect(func(op: String) -> void:
		if audio:
			sim.ui_sound("tap")
		_log("[discord] action %s" % op)
		sim.discord_do({"op": op}))
	popup.closed.connect(func() -> void:
		if _discord_popup == popup:
			_discord_popup = null
			_discord_layer = null
		layer.queue_free())
	popup.open_view(kind, view)

func _close_discord_now() -> void:
	if is_instance_valid(_discord_popup):
		_discord_popup = null
	if is_instance_valid(_discord_layer):
		_discord_layer.queue_free()
		_discord_layer = null

func _open_external(url: String, tag: String) -> void:
	_log("[%s] open -> %s" % [tag, url])
	if not ("--no-open" in DevArgs.list()) and (url.begins_with("https://") or url.begins_with("http://")):
		OS.shell_open(url)

## Dev: --discord-reward[=SPEC[@s]] (SPEC: JSON or joined,busy,not-member,discord-used,expired,cancelled,
## failed,offline), --discord-invite[@s], --discord-tap=WHAT@s[,...] (join, claim, later, close, return,
## return-link, lobby).
func _dev_discord() -> void:
	for arg in DevArgs.list():
		if arg == "--discord-reward" or arg.begins_with("--discord-reward="):
			var rest := arg.substr(17) if arg.begins_with("--discord-reward=") else ""
			var wait := 0.25
			if "@" in rest and not rest.begins_with("{"):
				var at := rest.rfind("@")
				wait = float(rest.substr(at + 1))
				rest = rest.left(at)
			var spec := {}
			if rest.begins_with("{"):
				var parsed: Variant = JSON.parse_string(rest)
				if parsed is Dictionary:
					spec = parsed
			elif rest != "":
				for tok in rest.split(","):
					if tok == "joined":
						spec["joined"] = true
					elif tok == "busy":
						spec["busy"] = true
					elif tok.begins_with("coins:"):
						spec["coins"] = int(tok.substr(6))
					elif tok in ["not-member", "discord-used", "expired", "cancelled", "failed", "offline"]:
						spec["problem"] = tok
			get_tree().create_timer(wait).timeout.connect(func() -> void:
				if is_instance_valid(_lobby_screen):
					sim.discord_do({"op": "debug-reward", "view": spec}))
		elif arg == "--discord-invite" or arg.begins_with("--discord-invite="):
			var wait := float(arg.substr(17).trim_prefix("@")) if arg.begins_with("--discord-invite=") else 0.25
			get_tree().create_timer(wait).timeout.connect(func() -> void:
				if is_instance_valid(_lobby_screen):
					sim.discord_do({"op": "debug-invite", "open": true}))
		elif arg.begins_with("--discord-tap="):
			for part in arg.substr(14).split(","):
				var bits := part.split("@")
				var what := bits[0]
				var wait := float(bits[1]) if bits.size() > 1 else 1.0
				get_tree().create_timer(wait).timeout.connect(func() -> void:
					_log("[discord] dev %s" % what)
					if what == "return":
						sim.discord_do({"op": "returned", "fromLink": false})
					elif what == "return-link":
						open_link("rumbleisle://discord-reward")
					elif what == "lobby":
						if is_instance_valid(_lobby_screen):
							_lobby_screen.tapped.emit("discord")
					elif is_instance_valid(_discord_popup):
						_discord_popup.tap(what))

# --- What's new pop-up (tools/sim/whatsNew.ts, ui/whats_new_screen.gd) ----------------------------

var _whats_new_popup: WhatsNewScreen
var _whats_new_layer: CanvasLayer
var _whats_new_quiet := false

func _sync_whats_new_save(p: Dictionary) -> void:
	if sim == null or sim.worker_owned:
		return
	var done := bool(p.get("tutorialDone", true)) if p.has("tutorialDone") else true
	var pending := bool(p.get("firstMatchPending", false)) if p.has("tutorialDone") else false
	sim.whats_new_do({"op": "save", "tutorialDone": done, "firstMatchPending": pending})

func _whats_new_told(list: Array) -> void:
	for e in list:
		if not (e is Dictionary):
			continue
		match str(e.get("what", "")):
			"open":
				_open_whats_new(int(e.get("slide", 0)), bool(e.get("markSeen", true)))
			"close":
				if is_instance_valid(_whats_new_popup) and not _whats_new_popup.is_closing():
					_whats_new_popup.close_popup()

func _open_whats_new(slide := 0, mark_seen := true) -> void:
	if is_instance_valid(_whats_new_popup):
		_whats_new_popup.open_slide(slide)
		return
	var layer := CanvasLayer.new()
	layer.layer = 7
	add_child(layer)
	var popup := WhatsNewScreen.new()
	popup.sim = sim
	layer.add_child(popup)
	_whats_new_layer = layer
	_whats_new_popup = popup
	popup.sound_requested.connect(func(s: String) -> void:
		if audio == null:
			return
		if s.begins_with("ui:"):
			sim.ui_sound(s.substr(3))
		else:
			sim.ui_sound("wn:" + s))
	popup.closed.connect(func() -> void:
		if _whats_new_popup == popup:
			_whats_new_popup = null
			_whats_new_layer = null
		layer.queue_free()
		if sim != null and not sim.worker_owned:
			sim.whats_new_do({"op": "close"})
			sim.collect_garbage()
			if sim.ranked_waiting():
				_schedule_prizes()
		_log("[whats-new] closed, footprint %.0f MB, objects %d, %s" % [DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), _mem()]))
	popup.open_slide(slide)
	sim.whats_new_do({"op": "shown", "markSeen": mark_seen})
	_log("[whats-new] open slide=%d markSeen=%s" % [slide, str(mark_seen)])

func _close_whats_new_now() -> void:
	if is_instance_valid(_whats_new_popup):
		_whats_new_popup = null
	if is_instance_valid(_whats_new_layer):
		_whats_new_layer.queue_free()
		_whats_new_layer = null

## Dev: --whats-new[=SLIDE[@s]] opens the pop-up on slide 0..2 without marking it seen;
## --whats-new-reset clears the seen flag so first-quiet-lobby auto-open triggers;
## --whats-new-tap=WHAT@s[,...] (next, back, dot:0..2, close, outside, swipe-left, swipe-right, slide:N);
## --whats-new-tours=N opens, steps through all slides + replay, and closes N times (memory check).
func _dev_whats_new() -> void:
	for arg in DevArgs.list():
		if arg == "--whats-new" or arg.begins_with("--whats-new="):
			var rest := arg.substr(12) if arg.begins_with("--whats-new=") else ""
			var slide := 0
			var wait := 0.25
			if rest != "":
				if "@" in rest:
					var at := rest.rfind("@")
					wait = float(rest.substr(at + 1))
					rest = rest.left(at)
				if rest.is_valid_int():
					slide = int(rest)
			get_tree().create_timer(wait).timeout.connect(func() -> void:
				if is_instance_valid(_lobby_screen):
					sim.whats_new_do({"op": "debug-open", "slide": slide, "markSeen": false}))
		elif arg.begins_with("--whats-new-tap="):
			for part in arg.substr(16).split(","):
				var bits := part.split("@")
				var what := bits[0]
				var wait := float(bits[1]) if bits.size() > 1 else 1.0
				get_tree().create_timer(wait).timeout.connect(func() -> void:
					_log("[whats-new] dev %s" % what)
					if is_instance_valid(_whats_new_popup):
						_whats_new_popup.tap(what))
		elif arg.begins_with("--whats-new-tours="):
			var rounds := maxi(1, int(arg.substr(18)))
			get_tree().create_timer(1.5).timeout.connect(func() -> void: _whats_new_tours(rounds))

func _whats_new_tours(rounds: int) -> void:
	for i in rounds:
		if not is_instance_valid(_lobby_screen):
			return
		_open_whats_new(0, false)
		await get_tree().create_timer(0.8).timeout
		for step in ["next", "next", "back", "next", "next", "close"]:
			if is_instance_valid(_whats_new_popup):
				_whats_new_popup.tap(step)
			await get_tree().create_timer(0.6).timeout
		await get_tree().process_frame
		await get_tree().process_frame
		_log("[whats-new] tour %d/%d, footprint %.0f MB, objects %d, nodes %d, %s" % [i + 1, rounds, DeviceInfo.footprint_mb(), Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), _mem()])

## Returning from the background (or from Discord sign-in / the App Store / iOS Settings), or going
## to the background (gameController AppLifecycle onBackground / onForeground).
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		# Reminders count from now: the day the player played gets none.
		_sync_notifications("background", true)
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		NativeNotifications.refresh_status()
		if sim != null and not sim.worker_owned:
			sim.discord_do({"op": "returned", "fromLink": false})
			if account_url != "":
				sim.account_refresh()
			_drain_notification_tap()
			_sync_notifications("foreground")

# --- Local notifications (live services/gameNotifications.ts, notificationPlan.ts, gameController) ---

var _notify_gen := 0
var _notify_asked := false
var _notify_toggling := false
var _notify_sync_pending := false
var _notify_now_ms := -1.0

func _setup_notifications(start_profile: Dictionary, dev_shortcut: bool) -> void:
	NativeNotifications.setup()
	var perm_override := ""
	for arg in DevArgs.list():
		if arg.begins_with("--notify-perm="):
			perm_override = arg.substr(14)
		elif arg.begins_with("--notify-now="):
			_notify_now_ms = float(arg.substr(13))
		elif arg.begins_with("--notify-tap="):
			var raw := arg.substr(13)
			var bits := raw.split("|", true, 1)
			var tap := {"id": bits[0], "url": bits[1] if bits.size() > 1 else ""}
			get_tree().create_timer(1.5).timeout.connect(func() -> void: _handle_notification_tap(tap))
		elif arg.begins_with("--notify-bg="):
			var wait := maxf(0.1, float(arg.substr(12)))
			get_tree().create_timer(wait).timeout.connect(func() -> void: _sync_notifications("background", true))
	if perm_override != "":
		NativeNotifications.set_mock_permission(perm_override)
	elif OS.get_name() != "iOS" and bool(GameSettings.get_value("notifications")):
		# On Mac, remember a saved "on" choice across restarts so launch/resume/background log the plan.
		NativeNotifications.set_mock_permission("granted")
	_notify_gen = NativeNotifications.generation()
	_sync_notifications("launch")
	_drain_notification_tap()
	# gameController.ts: players already past the first screens are asked once, 1.5 s after launch.
	if not dev_shortcut and not _auto() and sim.first_step(start_profile) == "":
		get_tree().create_timer(1.5).timeout.connect(_ask_notifications_once)

func _save_notifications_wanted(on: bool) -> void:
	if GameSettings.values.is_empty():
		GameSettings.load_saved()
	if bool(GameSettings.values.get("notifications", false)) == on:
		return
	GameSettings.values["notifications"] = on
	GameSettings.save()

func _push_notifications_ui(allowed: bool) -> void:
	if is_instance_valid(_open_popup) and _open_popup is SettingsPopup:
		(_open_popup as SettingsPopup).set_notifications(allowed)
	if is_instance_valid(match_node) and match_node.has_method("set_notifications"):
		match_node.set_notifications(allowed)

## gameController.ts askNotificationsOnce: iOS's "Allow notifications?" at most once per install.
func _ask_notifications_once() -> void:
	if _notify_asked or not NativeNotifications.available():
		return
	_notify_asked = true
	if OS.get_name() != "iOS" and not ("--notify-ask" in DevArgs.list()):
		_log("[notify] auto-ask skipped on desktop (status=%s; pass --notify-ask to test)" % NativeNotifications.status())
		return
	var deadline := Time.get_ticks_msec() + 5000
	while NativeNotifications.is_busy() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if NativeNotifications.status() != "prompt":
		return
	_log("[notify] asking permission")
	NativeNotifications.request_permission()
	deadline = Time.get_ticks_msec() + 60000
	while NativeNotifications.is_busy() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if NativeNotifications.status() == "granted":
		_save_notifications_wanted(true)
	_sync_notifications("asked")

## gameController.ts setNotificationsWanted: Settings > Game > Notifications switch flipped.
func _on_notifications_toggled(on: bool) -> void:
	if _notify_toggling or not NativeNotifications.available():
		return
	_notify_toggling = true
	if audio:
		sim.ui_sound("tap")
	_save_notifications_wanted(on)
	if on:
		var perm := NativeNotifications.status()
		if perm == "prompt":
			NativeNotifications.request_permission()
			var deadline := Time.get_ticks_msec() + 60000
			while NativeNotifications.is_busy() and Time.get_ticks_msec() < deadline:
				await get_tree().process_frame
			perm = NativeNotifications.status()
		if perm == "denied":
			_overlay_for = "notify-settings"
			_matchmaking().ask(
				Words.t("Notifications are off"),
				Words.t("Rumble Isle isn't allowed to send notifications. You can turn them on in iOS Settings."),
				Words.t("Open Settings"),
				Words.t("Not now")
			)
		if perm != "granted":
			_save_notifications_wanted(false)
	_notify_toggling = false
	_sync_notifications("toggle")

func _notify_settings_answered(open_ios: bool) -> void:
	_overlay_for = ""
	_log("[notify] settings prompt -> %s" % ("open" if open_ios else "not now"))
	if open_ios:
		var opened := NativeNotifications.open_settings()
		_log("[notify] open iOS Settings -> %s" % str(opened))

func _sync_notifications(reason := "", sync_only := false) -> void:
	if not NativeNotifications.available():
		return
	var wanted := bool(GameSettings.get_value("notifications"))
	var granted := NativeNotifications.status() == "granted"
	_push_notifications_ui(granted)
	if sim == null or sim.worker_owned:
		if not (wanted and granted):
			NativeNotifications.schedule([])
		_notify_sync_pending = true
		return
	_notify_sync_pending = false
	var plan := sim.notify_plan(wanted, granted, _notify_now_ms, sync_only)
	var items: Array = plan.get("items", []) if plan.get("items") is Array else []
	_apply_notification_plan(items, reason)

func _apply_notification_plan(items: Array, reason: String) -> void:
	var count := NativeNotifications.schedule(items)
	var wanted := bool(GameSettings.get_value("notifications"))
	var perm := NativeNotifications.status()
	_push_notifications_ui(perm == "granted")
	var tag := " (%s)" % reason if reason != "" else ""
	if items.is_empty():
		_log("[notify] schedule%s: 0 items (wanted=%s, perm=%s)" % [tag, str(wanted), perm])
		return
	_log("[notify] schedule%s: %d/%d items (wanted=%s, perm=%s)" % [tag, count, items.size(), str(wanted), perm])
	for item in items:
		if item is Dictionary:
			var at_sec := int(round(float(item.get("at", 0.0)) / 1000.0))
			var when := Time.get_datetime_string_from_unix_time(at_sec) + "Z"
			var extra := " url=%s" % str(item.url) if str(item.get("url", "")) != "" else ""
			_log("[notify]   %s (%s) @ %s: \"%s\" — \"%s\"%s" % [str(item.get("id", "")), str(item.get("kind", "")), when, str(item.get("title", "")), str(item.get("body", "")), extra])

func _notify_poll() -> void:
	if not NativeNotifications.available():
		return
	var gen := NativeNotifications.generation()
	if gen != _notify_gen:
		_notify_gen = gen
		_push_notifications_ui(NativeNotifications.status() == "granted")
		if not _notify_toggling:
			_sync_notifications("permission")
	if _notify_sync_pending and sim != null and not sim.worker_owned:
		_sync_notifications("deferred")
	_drain_notification_tap()

func _drain_notification_tap() -> void:
	if sim == null or sim.worker_owned or not NativeNotifications.available():
		return
	var tapped := NativeNotifications.take_tapped()
	if not tapped.is_empty():
		_handle_notification_tap(tapped)

func _handle_notification_tap(tap: Dictionary) -> void:
	_log("[notify] tapped id=%s url=%s" % [str(tap.get("id", "")), str(tap.get("url", ""))])
	var reply := sim.notify_tap(tap)
	var action := str(reply.get("action", ""))
	var url := str(reply.get("url", ""))
	if action == "open-url" and url != "":
		_open_external(url, "notify")
	elif action == "app-link" and url != "":
		open_link(url)
	if bool(reply.get("resync", false)):
		_sync_notifications("tap")

func _notify_told(list: Array) -> void:
	for e in list:
		if not (e is Dictionary):
			continue
		match str(e.get("what", "")):
			"schedule":
				var items: Array = e.get("items", []) if e.get("items") is Array else []
				_apply_notification_plan(items, "server-seasons")
			"resync":
				_sync_notifications("event")

static func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var v: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return v if v is Dictionary else {}

func _load_profile() -> Dictionary:
	# (No profile yet: a new player, who gets the name screen and the lesson. One without these words is from before.)
	var profile := {"level": 1, "xp": 0, "handle": null, "tutorialDone": false, "firstMatchPending": false}
	var f := FileAccess.open("user://profile.json", FileAccess.READ)
	if f != null:
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		if parsed is Dictionary:
			profile = parsed
		f.close()
	if not profile.has("guest"):
		# A guest's name (Guest 1234), kept for good.
		profile.guest = randi_range(1000, 9999)
		_save_profile(profile)
	if str(profile.get("createdAt", "")) == "":
		# (Playing since: the day this profile began.)
		profile.createdAt = Time.get_datetime_string_from_system(true) + "Z"
		_save_profile(profile)
	if not (profile.get("inventory") is Dictionary) or not (profile.get("loadout") is Dictionary):
		# A new account's characters and the one equipped (cosmetics.ts DEFAULT_INVENTORY /
		# DEFAULT_LOADOUT), named as the live save names them (GameSave.inventory / .loadout).
		var d := sim.inventory_defaults()
		if not (profile.get("inventory") is Dictionary):
			profile.inventory = {"ownedCharacters": d.get("ownedCharacters", ["rex"])}
		if not (profile.get("loadout") is Dictionary):
			profile.loadout = {"characterId": d.get("characterId", "rex")}
		_save_profile(profile)
	_first_match_pending = bool(profile.get("firstMatchPending", false))
	return profile

## The equipped character (the save's loadout.characterId).
static func _character_of(profile: Dictionary) -> String:
	return str((profile.get("loadout", {}) as Dictionary).get("characterId", "rex"))

## The equipped elimination effect (save.loadout.eliminationEffectId), or --elim-effect=id (dev: only here).
static func _effect_of(profile: Dictionary) -> String:
	for arg in DevArgs.list():
		if arg.begins_with("--elim-effect="):
			return arg.substr(14)
	return str((profile.get("loadout", {}) as Dictionary).get("eliminationEffectId", "elimination-default"))

static func _parachute_of(profile: Dictionary) -> String:
	return str((profile.get("loadout", {}) as Dictionary).get("parachuteId", "chute-field"))

static func _parachutes_of(profile: Dictionary) -> Array:
	return (profile.get("inventory", {}) as Dictionary).get("ownedParachutes", ["chute-field"])

## loadout.lobbyWeapon: the gun the lobby's hero holds (the last one tapped in the Weapons tab).
static func _lobby_weapon_of(profile: Dictionary) -> String:
	var id := str((profile.get("loadout", {}) as Dictionary).get("lobbyWeapon", "ranger"))
	return id if id in ["sidearm", "ranger", "burst", "spark", "scatter", "hunter", "magnum", "bolt", "hailstorm", "thumper", "longshot", "viper"] else "ranger"

static func _owned_of(profile: Dictionary) -> Array:
	return (profile.get("inventory", {}) as Dictionary).get("ownedCharacters", ["rex"])

## Wears `id` everywhere: the matches' player, the lobby's hero, the online queue's look.
func _apply_character(id: String) -> void:
	for arg in DevArgs.list():
		if arg.begins_with("--play-as="):   # (dev)
			id = arg.substr(10)
	sim.set_player_character(id)
	_apply_online_look()

## The look an online queue sends (lookFromLoadout of the saved loadout: character, parachute ...).
func _apply_online_look() -> void:
	var look := sim.inventory_look(_load_profile().get("loadout", {}))
	sim.set_online_look(look)
	_log("[net] look %s" % look)

func _save_profile(profile: Dictionary) -> void:
	_first_match_pending = bool(profile.get("firstMatchPending", false))
	_sync_whats_new_save(profile)
	var f := FileAccess.open("user://profile.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(profile))
		f.close()
	if account_url != "":
		_lobby_save(profile)

## Where memory sits: Godot's own heap, and what the renderer holds (textures, buffers).
## The sound's scene and ambience for a screen.
func _screen_sound(screen: String) -> void:
	if account_url != "":
		sim.lobby_place(screen)
	if audio:
		sim.audio_screen(screen)

static func _mem() -> String:
	var mb := 1024.0 * 1024.0
	# (Godot's own texture count runs below zero and wraps round; the rest of the total is textures.)
	var video := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / mb
	var buffers := Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / mb
	return "godot heap %.0f MB, video %.0f MB (textures %.0f, buffers %.0f)" % [OS.get_static_memory_usage() / mb, video, video - buffers, buffers]

func _log(line: String) -> void:
	printerr(line)
	var f := FileAccess.open("user://perf.log", FileAccess.READ_WRITE if FileAccess.file_exists("user://perf.log") else FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line(line)

# --- Sign-in, App Store purchases and the first launch's import: private, empty in this copy -----------------

func _native_start() -> void:
	pass

func _native_pump() -> void:
	pass

func _live_import() -> bool:
	return false

func _write_text(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()
