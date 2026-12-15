# The match HUD and touch controls, rebuilt natively after the live game's (ui/hud/hud.ts and its
# CSS; the static artwork in res://ui/hud is captured from the live page by tools/ref/live-shots.mjs).
# Works in CSS px (iOS points): the node is scaled by the screen's point size. What it shows comes
# from the live HUD code running in the sim (tools/sim/hudModel.ts), only when it changes.
#
# Controls (input/inputState.ts, input/touchControls.ts, data/controls.ts): touches on the sticks
# go to live's InputController in the sim bundle (tools/sim/sticks.ts) so aiming zones, flicks,
# taps and aim help match live. Godot draws the knob immediately from the touch (0.34 throw move,
# 0.46 throw aim) so the thumb never lags a frame behind the worker. WASD/mouse/Space/R on a Mac.
class_name MatchHud
extends Control

const INK := Color("0f2140")
const STROKE_2 := 2    # --text-stroke-2: 2 px each way (+ a 4 px drop: 2 more below the edge)
const STROKE_1 := 1
## data/controls.ts STICK_THROW / AIM_STICK_THROW: knob travel as a share of the stick's width.
const MOVE_STICK_THROW := 0.34
const AIM_STICK_THROW := 0.46
## skin.css / match.css .joystick.right colours and 80 ms ease-out transitions.
const AIM_TRANSITION := 0.08
const AIM_RED_TOP := Color("ff9a7a")
const AIM_RED_FACE := Color("ec3a2c")
const AIM_RED_LIP := Color("a3170e")
const AIM_RED_EDGE := Color("5c0b06")
const AIM_DANGER := Color("ff4a3a")
const AIM_RING_REST_BORDER := Color(1.0, 130.0 / 255.0, 110.0 / 255.0, 0.85)
const AIM_RING_ACTIVE_BORDER := Color("ffb0a3")
const AIM_RING_AIM_BG := Color(15.0 / 255.0, 33.0 / 255.0, 64.0 / 255.0, 0.22)
const AIM_RING_FIRE_BG := Color(236.0 / 255.0, 58.0 / 255.0, 44.0 / 255.0, 0.26)
const AIM_INNER_AIM := Color(1.0, 1.0, 1.0, 0.7)
const AIM_POLY_STEPS := 24

## The gear button (#pauseButton): the settings popup (pauses the match).
signal settings_pressed
## The quick emote menu (emoteButton.ts / emotePicker.ts): a dance id to start, "" to end it.
signal emote_pressed(id: String)
## The spectate bar (spectateBar.ts): ‹ / › flick through teammates (-1 / 1); LEAVE leaves the match.
signal spectate_cycle(direction: int)
signal spectate_leave
## REPORT while watching: your killer and the one watched, when they are real players.
signal report_pressed(players: Array)

var layout := HudLayout.new()
## Incremented whenever `layout` recomputes, so MatchView pushes updated stick rects to JS.
var layout_version := 0
## Authoritative right-stick state from live's InputController: "", "aim" or "fire".
var aim_state := ""
## The settings popup is up: the HUD takes no touches (gameController: input disabled while paused).
var blocked := false:
	set(v):
		blocked = v
		if v:
			cancel_sticks()
var model := {}
var ui_scale := 1.0
## In the layout editor (controls_editor.gd): the HUD without its movable controls, which the editor
## draws over it, and no touches.
var editing := false:
	set(v):
		editing = v
		if v:
			cancel_sticks()
## The sticks' opacity while untouched (Settings > Controls).
var stick_opacity := 0.5

# --- The lesson (tutorial.css body[data-tutorial]): the HUD a piece at a time --------------------
const LESSON_STEPS := ["intro", "move", "shoot", "weapon", "heal", "storm", "emote", "finale"]
## The goal that brings each piece.
const LESSON_BRINGS := {"right": "shoot", "weapon": "shoot", "reload": "weapon", "ring": "storm", "emote": "emote"}
const LESSON_FADE := 0.42
## The lesson's step ("" : no lesson, everything shows).
var lesson := "":
	set(v):
		if v == lesson:
			return
		lesson = v
		for piece in LESSON_BRINGS:
			if LESSON_BRINGS[piece] == v:
				_lesson_at[piece] = _time
		if not lesson_shows("right") and _aim.index != -1:
			_push_touch(SimBridge.TOUCH_CANCEL, 1, int(_aim.index), Vector2.ZERO, float(Time.get_ticks_msec()))
			_release(_aim)
		queue_redraw()
## The control being taught, at full strength ("left", "right" or "").
var lesson_taught := ""
var _lesson_at := {}
## Where the pieces fading in are drawn.
var _fade_layer: Control

func lesson_shows(piece: String) -> bool:
	return lesson == "" or not LESSON_BRINGS.has(piece) or LESSON_STEPS.find(lesson) >= LESSON_STEPS.find(LESSON_BRINGS[piece])

func _lesson_fade(piece: String) -> float:
	if not lesson_shows(piece):
		return 0.0
	if lesson == "" or not _lesson_at.has(piece) or bool(GameSettings.get_value("reducedMotion")):
		return 1.0
	var u := clampf((_time - float(_lesson_at[piece])) / LESSON_FADE, 0.0, 1.0)
	return 1.0 - (1.0 - u) * (1.0 - u)

func move_used() -> bool:
	return _move.index != -1 and (_move.vector as Vector2).length() > 0.08 or _key(KEY_W) or _key(KEY_A) or _key(KEY_S) or _key(KEY_D)

func aim_used() -> bool:
	return _aim.index != -1 or _firing_mouse or _key(KEY_SPACE)

func emote_menu_open() -> bool:
	return _emote_open

var _sprites := {}
var _sprite_pad := 8.0
var _display: FontFile
var _rounded: FontFile
var _weapon_pictures := {}
var _vignette: ColorRect
var _weapon_icon: TextureRect
var minimap: MinimapView
## The full map, and what a press on it or on the Mark button asks for (tools/sim/marks.ts marksPress).
var map_window: MapWindow
signal mark_pressed(text: String)
## The Mark button: the finger on it (-1 none) and since when; when your mark went up.
const MARK_LONG_PRESS := 0.4
var _mark_index := -1
var _mark_down_at := 0.0
var _mark_color := ""
var _mark_set_at := -9.0
## When the last fist strike was thrown (hud.ts punchBeat).
var _punch_at := -9.0
var _punch_seen := 0.0
var _pin_icons := {}
var _box := _plain_box()
static func _plain_box() -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.corner_detail = 12
	b.anti_aliasing_size = 0.75
	return b
var _end_layer: Control
## The move stick: the one part of the HUD shown in the skydive (map-hud.css data-dive).
var _stick_layer: Control
## The skydive's HUD: 0 hidden while diving, easing to 1 as it arrives (hud-arrive 500 ms ease-out).
var _arrive := 1.0
var _diving := false
## The vignette comes in as the cloud clears (hud-arrive 900 ms ease-in from the dive's start).
var _vignette_in := 1.0
var _end_veil: GradientTexture2D
## Where the text helpers draw: this node, or the end layer above the minimap and weapon picture.
var _ci: CanvasItem = self
var _vignette_material: ShaderMaterial

# Sticks: touch index (-1 free), vector (-1..1 per axis), knob offset in CSS px.
var _move := {"index": -1, "vector": Vector2.ZERO, "knob": Vector2.ZERO, "float": null, "setting": "moveStick", "throw": MOVE_STICK_THROW, "side": 0}
var _aim := {"index": -1, "vector": Vector2.ZERO, "knob": Vector2.ZERO, "float": null, "setting": "aimStick", "throw": AIM_STICK_THROW, "side": 1}
# Right-stick 80 ms ease-out transitions (match.css / skin.css .joystick.right[data-aim]).
var _aim_visual_state := ""
var _aim_t := 1.0
var _aim_from_ring_border := AIM_RING_REST_BORDER
var _aim_to_ring_border := AIM_RING_REST_BORDER
var _aim_from_ring_bg := Color(0.0, 0.0, 0.0, 0.0)
var _aim_to_ring_bg := Color(0.0, 0.0, 0.0, 0.0)
var _aim_from_inner_a := 0.0
var _aim_to_inner_a := 0.0
var _aim_from_inner_s := 0.92
var _aim_to_inner_s := 0.92
var _aim_from_inner_c := AIM_INNER_AIM
var _aim_to_inner_c := AIM_INNER_AIM
var _aim_from_knob_s := 1.0
var _aim_to_knob_s := 1.0
var _aim_from_knob_flat := 0.0
var _aim_to_knob_flat := 0.0
var _stick_poly := PackedVector2Array()
var _stick_cols := PackedColorArray()
var _touches := PackedFloat64Array()
var _reload_queued := false
## The quick emote menu: its dances ({id, name, rarity}, the character's menu) and their pictures
## (the character in the dance's key pose, captured from the live game: ui/emotes/<character>/).
var emote_items: Array = []
var emote_icons := {}
var _emote_open := false
var _emote_down := -1   # the slot under a finger (pressed look)
var _firing_mouse := false
var _mouse_aim: Variant = null
var _time := 0.0
var _feed_seen := {}   # feed item id -> _time it appeared
const FEED_LIFETIME := 2.6

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_display = load("res://ui/rumble-display.woff2")
	_rounded = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://ui/hud/sprites.json"))
	for name in meta:
		_sprites[name] = load("res://ui/hud/%s.png" % name)
		_sprite_pad = float(meta[name].pad)
	_sprites["parachute"] = load("res://ui/hud/parachute.svg")
	_vignette = ColorRect.new()
	_vignette_material = ShaderMaterial.new()
	_vignette_material.shader = preload("res://shaders/vignette.gdshader")
	_vignette.material = _vignette_material
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.show_behind_parent = true
	add_child(_vignette)
	_weapon_icon = TextureRect.new()
	_weapon_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_weapon_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_weapon_icon.stretch_mode = TextureRect.STRETCH_SCALE
	_weapon_icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var outline := ShaderMaterial.new()
	outline.shader = preload("res://shaders/ink_outline.gdshader")
	_weapon_icon.material = outline
	add_child(_weapon_icon)
	_fade_layer = Control.new()
	_fade_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_layer.draw.connect(func() -> void:
		_ci = _fade_layer
		_draw_pieces(true)
		_ci = self)
	add_child(_fade_layer)
	move_child(_fade_layer, _weapon_icon.get_index())   # (the card under its gun)
	minimap = MinimapView.new()
	add_child(minimap)
	_stick_layer = Control.new()
	_stick_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stick_layer.draw.connect(func() -> void:
		if not model.get("playerAlive", true) or _spectating():
			return
		_ci = _stick_layer
		_draw_stick(_move, _rect_of(_move, layout.left_stick), "stick")
		_ci = self)
	add_child(_stick_layer)
	map_window = MapWindow.new()
	add_child(map_window)
	map_window.pressed.connect(func(text: String) -> void: mark_pressed.emit(text))
	_end_layer = Control.new()
	_end_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_end_layer.draw.connect(func() -> void:
		if model.get("end") == null:
			return
		_ci = _end_layer
		_draw_end(model.end)
		_ci = self)
	add_child(_end_layer)
	_stick_poly.resize(AIM_POLY_STEPS * 2)
	_stick_cols.resize(AIM_POLY_STEPS * 2)
	get_viewport().size_changed.connect(_relayout)
	_relayout()

## Points per viewport pixel: the iPhone's own scale; on a Mac a landscape phone's 390 pt height.
func _relayout() -> void:
	# AppLifecycle onOrientationChange -> input.reset(): cancel held sticks if the screen shifts under them.
	if _move.index != -1 or _aim.index != -1:
		var now_ms := float(Time.get_ticks_msec())
		for stick in [_move, _aim]:
			if int(stick.index) != -1:
				_push_touch(SimBridge.TOUCH_CANCEL, int(stick.side), int(stick.index), Vector2.ZERO, now_ms)
				_release(stick)
	var px := get_viewport().get_visible_rect().size
	ui_scale = UiScreen.css_scale(px)
	scale = Vector2(ui_scale, ui_scale)
	position = Vector2.ZERO
	size = px / ui_scale
	layout.w = size.x
	layout.h = size.y
	# A Mac's "safe area" is its menu bar and camera notch: phones only.
	var safe := DisplayServer.get_display_safe_area() if OS.has_feature("mobile") else Rect2i(Vector2i.ZERO, Vector2i(px))
	var inset_left := maxf(0.0, safe.position.x) / ui_scale
	var inset_right := maxf(0.0, px.x - safe.end.x) / ui_scale
	if safe.size.x <= 0:
		inset_left = 0.0
		inset_right = 0.0
	# viewport.ts notchSide: iOS reports the notch inset on both sides; only the notch's side keeps it.
	var notch := _notch_side()
	var dev := UiScreen.dev_insets()
	if dev.size() == 4:
		inset_left = dev[0]
		inset_right = dev[1]
		layout.safe_top = dev[2]
		layout.safe_bottom = dev[3]
		notch = ""
	else:
		layout.safe_top = maxf(0.0, safe.position.y) / ui_scale if safe.size.y > 0 else 0.0
		layout.safe_bottom = maxf(0.0, px.y - safe.end.y) / ui_scale if safe.size.y > 0 else 0.0
	layout.safe_left = inset_left if notch != "right" else 0.0
	layout.safe_right = inset_right if notch != "left" else 0.0
	if editing:
		layout.compute()
		layout_version += 1
	else:
		apply_controls()
	_vignette.position = Vector2.ZERO
	_vignette.size = size
	_vignette_material.set_shader_parameter("size_px", size)
	_end_layer.position = Vector2.ZERO
	_end_layer.size = size
	_fade_layer.position = Vector2.ZERO
	_fade_layer.size = size
	_stick_layer.position = Vector2.ZERO
	_stick_layer.size = size
	minimap.position = layout.minimap.position
	minimap.size = layout.minimap.size
	map_window.place(size)
	minimap.dpr = ui_scale
	map_window.map.dpr = ui_scale
	queue_redraw()

## controlsLayout.ts applyControlLayout: the saved size, opacity and places.
func apply_controls() -> void:
	set_controls(float(GameSettings.get_value("controlSize")), float(GameSettings.get_value("stickOpacity")), GameSettings.get_value("controlLayout"))

func set_controls(size_by: float, opacity: float, spots: Dictionary) -> void:
	layout.control_scale = size_by
	layout.spots = spots
	stick_opacity = opacity
	layout.compute()
	layout_version += 1
	queue_redraw()

func _notch_side() -> String:
	match DisplayServer.screen_get_orientation():
		DisplayServer.SCREEN_LANDSCAPE:
			return "left"
		DisplayServer.SCREEN_REVERSE_LANDSCAPE:
			return "right"
	return ""

func set_model(m: Dictionary) -> void:
	model = m
	var is_soccer := bool(m.get("soccer", false))
	if is_soccer != layout.soccer:
		layout.soccer = is_soccer
		_aim.throw = MOVE_STICK_THROW if is_soccer else AIM_STICK_THROW
		layout.compute()
		layout_version += 1
	if "--dev-report" in DevArgs.list() and m.get("spectate") != null:
		m.spectate.report = "REPORT"
		m.spectate.reportable = [{"id": "a", "name": "Kestrel_7", "tag": "Killed you", "selected": true}, {"id": "b", "name": "Nimbus", "tag": "Watching"}]
	var diving: bool = m.get("dive", false)
	if diving and not _diving:
		_arrive = 0.0
		_vignette_in = 0.0
	_diving = diving
	minimap.model = m
	map_window.model = m
	map_window.map.model = m
	var mark_color := str(m.get("markColor", ""))
	if mark_color != "" and _mark_color == "":
		_mark_set_at = _time
	_mark_color = mark_color
	var punch := float(m.get("punch", 0.0))
	if punch != 0.0 and punch != _punch_seen:
		_punch_seen = punch
		_punch_at = _time
	for item in m.get("feed", []):
		if not _feed_seen.has(int(item.id)):
			_feed_seen[int(item.id)] = _time
	if not m.get("playerAlive", true) or _spectating():
		var now_ms := float(Time.get_ticks_msec())
		for stick in [_move, _aim]:
			if int(stick.index) != -1:
				_push_touch(SimBridge.TOUCH_CANCEL, int(stick.side), int(stick.index), Vector2.ZERO, now_ms)
				_release(stick)
		_firing_mouse = false
	queue_redraw()

func set_mouse_aim(direction: Variant) -> void:
	_mouse_aim = direction

func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_process_body(delta)
	if (Time.get_ticks_usec() - t0) > 25000:
		Lap.reset()
		Lap._last = t0
		Lap.mark("hud _process")

func _process_body(delta: float) -> void:
	_time += delta
	if not _diving and _arrive < 1.0:
		_arrive = minf(1.0, _arrive + delta / 0.5)
	if _vignette_in < 1.0:
		_vignette_in = minf(1.0, _vignette_in + delta / 0.9)
	# ease-out for the HUD, ease-in for the vignette (CSS keyframes from opacity 0)
	var shown := 1.0 - pow(1.0 - _arrive, 2.0)
	self_modulate.a = shown
	minimap.modulate.a = shown * _lesson_fade("ring")
	minimap.visible = lesson_shows("ring") and (not editing or minimap.overview != null)
	map_window.map.visible = map_window.open
	if _mark_index != -1 and _time - _mark_down_at >= MARK_LONG_PRESS:
		# Held: the full map, to mark anywhere.
		_mark_index = -1
		if not map_window.open:
			Haptics.tap()
			map_window.toggle()
	_weapon_icon.modulate.a = shown * _lesson_fade("weapon")
	if lesson != "":
		if not lesson_shows("weapon"):
			_weapon_icon.visible = false
		for piece in LESSON_BRINGS:
			if _lesson_at.has(piece) and _time - float(_lesson_at[piece]) <= LESSON_FADE + 0.1:
				queue_redraw()
				break
	_vignette.modulate.a = _vignette_in * _vignette_in
	if TeamChat.live and not editing:
		var strip: bool = model.get("playerAlive", true) or _spectating()
		TeamChat.live.hud(gear_rect() if strip else Rect2(), layout.minimap, shown)
	var critical := 0.0
	if model.get("health", "ok") == "critical" and model.get("playerAlive", false):
		critical = 0.75 + 0.25 * sin(_time * TAU)   # hudCriticalPulse, 1 s
	_vignette_material.set_shader_parameter("critical", critical)
	# The supply callout's fade: in over 160 ms, out over 220 ms (supply-notice.css transitions).
	var supply := str(model.get("supply", ""))
	if supply != "":
		_supply_text = supply
	var supply_target := 1.0 if supply != "" else 0.0
	var supply_was := _supply_shown
	_supply_shown = move_toward(_supply_shown, supply_target, delta / (0.16 if supply_target > _supply_shown else 0.22))
	_step_aim_visual(delta)
	if model.get("ring", "") == "closing" or model.get("reload", "") == "reloading" or _feed_line() != null or _supply_shown != supply_was or _mark_index != -1 or _time - _mark_set_at < 0.4 or _time - _punch_at < 0.3 or bool(model.get("emptyFire", false)) or str(model.get("dancing", "")) != "" or _mate_down():
		queue_redraw()   # the breathing halo, the turning reload icon, a fading line or callout

# --- Input ------------------------------------------------------------------------------------

## Where the gear button is (the strip's third tile).
func gear_rect() -> Rect2:
	# (In the lesson the two counters are gone: the gear takes their place.)
	return Rect2(layout.strip + Vector2(0.0 if lesson != "" else 2.0 * (layout.tile.x + 8.0), 0), Vector2(layout.tile.y, layout.tile.y))

func _input(event: InputEvent) -> void:
	if blocked or editing:
		return
	# (The chat's panel and buttons take their own touches.)
	if TeamChat.live and (event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed and TeamChat.live.covers(event.position / ui_scale):
		return
	if _map_input(event):
		get_viewport().set_input_as_handled()
		return
	if _spectating():
		_spectate_input(event)
		return
	if event is InputEventScreenTouch:
		var p: Vector2 = event.position / ui_scale
		var now_ms := float(Time.get_ticks_msec())
		if event.pressed:
			if _emote_input(p):
				get_viewport().set_input_as_handled()
				return
			if _hits(gear_rect(), p):
				settings_pressed.emit()
				get_viewport().set_input_as_handled()
				return
			if _hits(layout.reload, p) and model.get("reload", "hidden") != "hidden" and lesson_shows("reload"):
				_reload_queued = true
				Haptics.tap()
				get_viewport().set_input_as_handled()
				return
			for pair in [[_move, layout.left_stick], [_aim, layout.right_stick]]:
				var stick: Dictionary = pair[0]
				var rect: Rect2 = pair[1]
				if stick == _aim and not lesson_shows("right"):
					continue
				if rect.has_point(p):
					stick.index = event.index   # a new press takes the stick over
					# touchControls.ts: in floating mode, pressing on the drawn stick also floats under the thumb.
					stick.float = Rect2(p - rect.size / 2.0, rect.size) if str(GameSettings.get_value(stick.setting)) == "floating" else null
					_track(stick, _rect_of(stick, rect), p)
					_push_touch(SimBridge.TOUCH_DOWN, int(stick.side), event.index, p, now_ms)
					get_viewport().set_input_as_handled()
					queue_redraw()
					return
			# Settings > Controls > Floating (touchControls.ts setZone): a press anywhere in the stick's
			# half of the screen, under the top bar (.stick-zone: top 22%), moves it under the thumb.
			for pair in [[_move, layout.left_stick, true], [_aim, layout.right_stick, false]]:
				var stick: Dictionary = pair[0]
				var rect: Rect2 = pair[1]
				var left_half: bool = pair[2]
				if str(GameSettings.get_value(stick.setting)) != "floating" or not left_half and not lesson_shows("right"):
					continue
				var w := size.x
				if p.y >= size.y * 0.22 and ((p.x < w / 2.0) == left_half):
					stick.index = event.index
					stick.float = Rect2(p - rect.size / 2.0, rect.size)
					_track(stick, stick.float, p)
					_push_touch(SimBridge.TOUCH_DOWN_ZONE, int(stick.side), event.index, p, now_ms)
					get_viewport().set_input_as_handled()
					queue_redraw()
					return
		else:
			var kind := SimBridge.TOUCH_CANCEL if event.canceled else SimBridge.TOUCH_UP
			for stick in [_move, _aim]:
				if stick.index == event.index:
					_push_touch(kind, int(stick.side), event.index, p, now_ms)
					_release(stick)
		queue_redraw()
	elif event is InputEventScreenDrag:
		var p: Vector2 = event.position / ui_scale
		var now_ms := float(Time.get_ticks_msec())
		for pair in [[_move, layout.left_stick], [_aim, layout.right_stick]]:
			if pair[0].index == event.index:
				_track(pair[0], _rect_of(pair[0], pair[1]), p)
				_push_touch(SimBridge.TOUCH_MOVE, int(pair[0].side), event.index, p, now_ms)
				queue_redraw()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not DisplayServer.is_touchscreen_available() and event.device != InputEvent.DEVICE_ID_EMULATION:
		# (A touch's emulated click is not a mouse: the touch above already did what it does.)
		if event.pressed and _hits(gear_rect(), event.position / ui_scale):
			settings_pressed.emit()
			get_viewport().set_input_as_handled()
			return
		_firing_mouse = event.pressed
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R and _key(KEY_R):
		_reload_queued = true

# --- The maps and the Mark button (mapWindow.ts, markButton.ts) ------------------------------------

func _mark_rect() -> Rect2:
	return layout.mark_team if bool(model.get("team", false)) else layout.mark

func _mark_shown() -> bool:
	return bool(model.get("markButton", false)) and lesson == "" and not _diving and not _spectating()

## A touch (or a Mac's click) on the full map, the minimap (it opens and closes the full one on the
## press itself) or the Mark button (a tap marks where you stand, a hold opens the full map).
func _map_input(event: InputEvent) -> bool:
	var index := -1
	if event is InputEventScreenTouch:
		index = event.index
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not DisplayServer.is_touchscreen_available() and event.device != InputEvent.DEVICE_ID_EMULATION:
		index = 99
	if index == -1:
		return false
	if not event.pressed:
		map_window.release()
		minimap.pressed = false
		if index == _mark_index:
			_mark_index = -1
			if _mark_shown():
				mark_pressed.emit("here")
			queue_redraw()
			return true
		return false
	if _diving or model.get("end") != null:
		return false
	var p: Vector2 = event.position / ui_scale
	if map_window.press(p):
		return true
	if _mark_shown() and _hits(_mark_rect(), p):
		_mark_index = index
		_mark_down_at = _time
		queue_redraw()
		return true
	if minimap.visible and p.distance_to(layout.minimap.get_center()) <= layout.minimap.size.x / 2.0:
		minimap.pressed = true
		map_window.toggle()
		return true
	return false

## The button: a white pin with no disc; its head fills with your mark's colour while one is up
## (hud-mark-set: 320 ms, dropping in), smaller under the finger.
func _draw_mark_button() -> void:
	if not _mark_shown():
		return
	var r := _mark_rect()
	var k := 0.88 if _mark_index != -1 else 1.0
	if _mark_color == "":
		_draw_sprite("mark", Rect2(r.get_center() - r.size * k / 2.0, r.size * k))
		return
	var lift := 0.0
	var t := (_time - _mark_set_at) / 0.32
	if t < 1.0 and not bool(GameSettings.get_value("reducedMotion")):
		var u := UiScreen.bezier(t, 0.3, 1.6, 0.5, 1.0)
		k *= lerpf(0.8, 1.0, u)
		lift = lerpf(-0.22, 0.0, u) * 27.0 * layout.control_scale
	var icon := _pin_icon("button", _mark_color)
	if icon:
		# (A 27 px icon with 2 px of its 24 more on each side for the ink edge.)
		var side := 27.0 * 28.0 / 24.0 * k * layout.control_scale
		_ci.draw_texture_rect(icon, Rect2(r.get_center() + Vector2(0, lift) - Vector2.ONE * side / 2.0, Vector2.ONE * side), false)

const PIN_SVGS := {
	# markButton.ts ICON with its head filled.
	"button": '<svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="-2 -2 28 28"><g stroke-linejoin="round"><path d="M12 22.2s-7.4-6.6-7.4-12.5a7.4 7.4 0 0 1 14.8 0c0 5.9-7.4 12.5-7.4 12.5z" fill="none" stroke="#1e2426" stroke-opacity=".8" stroke-width="4"/><path d="M12 22.2s-7.4-6.6-7.4-12.5a7.4 7.4 0 0 1 14.8 0c0 5.9-7.4 12.5-7.4 12.5z" fill="MARK" stroke="#fff" stroke-width="2"/><circle cx="12" cy="9.8" r="2.7" fill="#fff" stroke="#1e2426" stroke-opacity=".8" stroke-width=".8"/></g></svg>',
	# directionRing.ts PIN_ICON.
	"ring": '<svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="-2 -2 28 28"><path d="M12 22.5s-7.2-6.7-7.2-12.6a7.2 7.2 0 0 1 14.4 0c0 5.9-7.2 12.6-7.2 12.6z" fill="MARK" stroke="#fff" stroke-width="2.2" stroke-linejoin="round"/><circle cx="12" cy="9.9" r="2.6" fill="#fff"/></svg>',
}

func _pin_icon(which: String, color: String) -> Texture2D:
	var key := which + color
	if not _pin_icons.has(key):
		var image := Image.new()
		var tex: Texture2D = null
		if image.load_svg_from_string(str(PIN_SVGS[which]).replace("MARK", color), 4.0) == OK:
			image.generate_mipmaps()
			tex = ImageTexture.create_from_image(image)
		_pin_icons[key] = tex
	return _pin_icons[key]

## directionRing.ts updateMarks: a pin on the ring's white band towards each mark, and under the ring
## a tag per mark (yours first) with how far it is.
func _draw_ring_marks(c: Vector2, ring: Rect2) -> void:
	var marks: Array = model.get("marks", []).slice(0, 4)
	for mark in marks:
		var icon := _pin_icon("ring", str(mark.color)) if mark.deg != null else null
		if icon == null:
			continue
		var a := deg_to_rad(float(mark.deg))
		var p := c + Vector2(cos(a), sin(a)) * ring.size.x / 2.0 * 0.95
		var box := ring.size.x * 0.36
		# The pin's point, not its middle, on the ring's line: the box's 62 % there; --pop grows it from its middle.
		var middle := p + Vector2(0, -0.12 * box)
		var side := box * 28.0 / 24.0 * float(mark.scale)
		_ci.draw_texture_rect(icon, Rect2(middle - Vector2.ONE * side / 2.0, Vector2.ONE * side), false)
	var widths := []
	var total := -5.0
	for mark in marks:
		var w := 3.0 + 15.0 + 4.0 + _rounded.get_string_size(str(mark.metres), HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(12 * ui_scale))).x / ui_scale + 8.0
		widths.append(w)
		total += w + 5.0
	var x := c.x - total / 2.0
	for i in marks.size():
		var mark: Dictionary = marks[i]
		var pop := float(mark.scale)
		var w: float = widths[i]
		var top := Vector2(x + w / 2.0, ring.end.y + 7.0)
		x += w + 5.0
		if pop <= 0.01:
			continue
		var at := func(v: Vector2) -> Vector2: return top + (v - Vector2(w / 2.0, 0)) * pop
		_round_rect_smooth(Rect2(at.call(Vector2.ZERO), Vector2(w, 20) * pop), 10.0 * pop, Color(22 / 255.0, 27 / 255.0, 31 / 255.0, 0.72))
		var badge: Vector2 = at.call(Vector2(10.5, 10))
		_dot(badge, 7.5 * pop, Color.WHITE)
		_dot(badge, 5.5 * pop, Color(str(mark.color)))
		if bool(mark.own):
			_dot(badge, 2.0 * pop, Color.WHITE)
		else:
			_text(_rounded, str(mark.initial), Rect2(badge - Vector2(10, 10), Vector2(20, 20)), 8.0 * pop, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		_text(_rounded, str(mark.metres), Rect2(at.call(Vector2(22, 0)), Vector2(w, 20) * pop), 12.0 * pop, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)

## directionRing.ts: a dot in the team's colour with a white edge; a red cross on white while down.
func _draw_ring_mates(c: Vector2, radius: float) -> void:
	for mate in model.get("ringMates", []):
		var a := deg_to_rad(float(mate[0]))
		var p := c + Vector2(cos(a), sin(a)) * (radius + 9.0)
		if bool(mate[1]):
			_dot(p, 9.0, Color("e8384f"))
			_dot(p, 7.0, Color.WHITE)
			# CROSS_ICON in the 10 px inside the edge and the padding.
			var arm := 8.0 * 10.0 / 24.0
			var half := 2.5 * 10.0 / 24.0
			_ci.draw_rect(Rect2(p - Vector2(half, arm), Vector2(half, arm) * 2.0), Color("e8384f"))
			_ci.draw_rect(Rect2(p - Vector2(arm, half), Vector2(arm, half) * 2.0), Color("e8384f"))
		else:
			_dot(p, 6.5, Color.WHITE)
			_dot(p, 4.5, Color(str(model.get("teamColor", "#2185D0"))))

# --- Quick emote menu (emoteButton.ts, emotePicker.ts variant "match") ----------------------------

const EMOTE_SLOT := 46.0
const EMOTE_GAP := 5.0
const EMOTE_PAD := 7.0
const EMOTE_BORDER := 2.0   # (2.5 in the CSS; Chrome draws 2)

## .emote-menu--match (dance-panel.css): left of the button, above the fire stick (+ aim_spill), 5 columns x 2 rows.
func emote_menu_rect() -> Rect2:
	var grid := Vector2(5.0 * EMOTE_SLOT + 4.0 * EMOTE_GAP, 2.0 * EMOTE_SLOT + EMOTE_GAP)
	var outer := grid + Vector2.ONE * 2.0 * (EMOTE_PAD + EMOTE_BORDER)
	var right := layout.w - (maxf(14.0, layout.safe_right) + 58.0)
	var bottom := layout.h - (layout.stick_bottom + layout.control_size + layout.aim_spill + 6.0)
	return Rect2(Vector2(right, bottom) - outer, outer)

func _emote_slot_rect(i: int) -> Rect2:
	var at := emote_menu_rect().position + Vector2.ONE * (EMOTE_PAD + EMOTE_BORDER)
	return Rect2(at + Vector2((i % 5) * (EMOTE_SLOT + EMOTE_GAP), (i / 5) * (EMOTE_SLOT + EMOTE_GAP)), Vector2(EMOTE_SLOT, EMOTE_SLOT))

## A press: the button toggles the menu; a slot plays (or, playing, ends) its dance; anywhere else
## closes the menu (and goes on to what is there). True when the press was the menu's.
func _emote_input(p: Vector2) -> bool:
	var available: bool = model.get("emote", false) and lesson_shows("emote")
	if available and _hits(layout.emote, p):
		_emote_open = not _emote_open
		queue_redraw()
		return true
	if not _emote_open:
		return false
	for i in mini(emote_items.size(), 10):
		if _emote_slot_rect(i).has_point(p):
			var id := str(emote_items[i].id)
			emote_pressed.emit("" if str(model.get("dancing", "")) == id else id)
			_emote_open = false
			queue_redraw()
			return true
	# Inside the panel (an empty slot is disabled in a match): nothing; outside: it closes.
	if emote_menu_rect().has_point(p):
		return true
	_emote_open = false
	queue_redraw()
	return false

func _draw_emote_button() -> void:
	if not model.get("emote", false):
		_emote_open = false
		return
	var dancing := str(model.get("dancing", "")) != ""
	if not dancing:
		_draw_sprite("emote", layout.emote)
		return
	# .is-dancing: gold, bobbing (hud-emote-bob: 0.5 s, alternate, from 5 % down and -8 deg).
	var tex: Texture2D = _sprites.get("emote")
	if tex == null:
		return
	var k := 0.5 - 0.5 * cos(_time * PI / 0.5)
	var lift := lerpf(0.05, -0.05, k) * 27.0 * layout.control_scale
	var turn := deg_to_rad(lerpf(-8.0, 8.0, k))
	var c := layout.emote.get_center() + Vector2(0, lift)
	_ci.draw_set_transform(c, turn, Vector2.ONE)
	var r := layout.emote.grow(_sprite_pad * layout.control_scale)
	_ci.draw_texture_rect(tex, Rect2(-r.size / 2.0, r.size), false, Color("ffcc36"))
	_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_emote_menu() -> void:
	if not _emote_open:
		return
	var rects := []
	for i in 10:
		rects.append(_emote_slot_rect(i))
	UiDraw.emote_menu(_ci, emote_menu_rect(), rects, emote_items.slice(0, 10), emote_icons, str(model.get("dancing", "")))

func _hits(rect: Rect2, p: Vector2) -> bool:
	return rect.grow(4.0).has_point(p)

## touchControls.ts track(): immediate visual knob (0.34 move, 0.46 aim of the stick's layout width).
func _track(stick: Dictionary, rect: Rect2, p: Vector2) -> void:
	var max_distance := rect.size.x * float(stick.throw)
	var d := p - rect.get_center()
	var knob := d.limit_length(max_distance)
	stick.knob = knob
	stick.vector = knob / max_distance if max_distance > 0.0 else Vector2.ZERO

## Where a stick is: under the thumb while a floating press holds it, else its own place.
func _rect_of(stick: Dictionary, base: Rect2) -> Rect2:
	return stick.float if stick.float != null else base

func _release(stick: Dictionary) -> void:
	stick.index = -1
	stick.float = null
	stick.vector = Vector2.ZERO
	stick.knob = Vector2.ZERO

func _push_touch(kind: int, side: int, id: int, p: Vector2, time_ms: float) -> void:
	var at := _touches.size()
	_touches.resize(at + SimBridge.TOUCH_STRIDE)
	_touches[at] = float(kind)
	_touches[at + 1] = float(side)
	_touches[at + 2] = float(id)
	_touches[at + 3] = p.x
	_touches[at + 4] = p.y
	_touches[at + 5] = time_ms

## Clears local stick visuals and pending touch events (pause, background, focus out, layout editor).
## MatchView pairs this with sticks_enabled(false) / sticks_reset() in JS so nothing shoots on cancel.
func cancel_sticks() -> void:
	_release(_move)
	_release(_aim)
	_firing_mouse = false
	_touches.clear()
	aim_state = ""
	_snap_aim_visual()
	queue_redraw()

## Drains raw touch events queued since the previous job (empty PackedFloat64Array when none).
func take_touches() -> PackedFloat64Array:
	if _touches.is_empty():
		return PackedFloat64Array()
	var out := _touches
	_touches = PackedFloat64Array()
	return out

## Stores authoritative stick feedback from live's InputController (tools/sim/sticks.ts).
func set_stick_feedback(state: PackedFloat64Array) -> void:
	if state.size() <= SimBridge.S_RIGHT_AIM_STATE:
		return
	var code := int(state[SimBridge.S_RIGHT_AIM_STATE])
	var next := "fire" if code == 2 else ("aim" if code == 1 else "")
	if next != aim_state:
		aim_state = next
		_sync_aim_target()
		queue_redraw()

## Desktop keyboard/mouse state and one-shot reload tap for InputController.
func sample_desktop() -> Dictionary:
	var keys := Vector2(
		(1.0 if _key(KEY_D) or _key(KEY_RIGHT) else 0.0) - (1.0 if _key(KEY_A) or _key(KEY_LEFT) else 0.0),
		(1.0 if _key(KEY_S) or _key(KEY_DOWN) else 0.0) - (1.0 if _key(KEY_W) or _key(KEY_UP) else 0.0))
	var firing := (_firing_mouse or _key(KEY_SPACE)) and lesson_shows("right")
	var reload := _reload_queued
	_reload_queued = false
	return {"move": keys, "mouse_aim": _mouse_aim, "firing": firing, "reload": reload}

## A key held down (not while the chat's field has the keyboard).
func _key(key: Key) -> bool:
	return Input.is_key_pressed(key) and not (TeamChat.live and TeamChat.live.typing())

# --- Drawing ----------------------------------------------------------------------------------

func _draw() -> void:
	_end_layer.queue_redraw()
	_stick_layer.queue_redraw()
	_fade_layer.queue_redraw()
	# Out of the match: nothing (solo's end card takes over); watching a teammate, their HUD stays.
	if not model.get("playerAlive", true) and not _spectating():
		return
	if lesson != "":
		_draw_sprite("pause", gear_rect())
		_draw_health()
		_draw_pieces(false)
		_draw_emote_menu()
		return
	_draw_strip()
	_draw_climate()
	_draw_supply()
	_draw_roster()
	_draw_feed()
	_draw_weapon_card()
	_draw_health()
	_stick_layer.queue_redraw()
	if _spectating():
		# spectate.css: watching, not playing: no sticks, emote, reload or mark buttons, and the bar
		# where the zone ring was.
		_draw_spectate_bar()
		_draw_report()
		return
	_draw_ring()
	if editing:
		return
	_draw_emote_button()
	_draw_mark_button()
	_draw_reload()
	_draw_stick(_aim, _rect_of(_aim, layout.right_stick), "aim")
	_draw_emote_menu()

## The lesson's pieces: the ones all the way in, or (`fading`) the ones on their way, on their own layer.
func _draw_pieces(fading: bool) -> void:
	if lesson == "" or model.is_empty():
		return
	var a := 1.0
	for piece in LESSON_BRINGS:
		var f := _lesson_fade(piece)
		if fading != (f < 1.0) or f <= 0.0:
			continue
		a = minf(a, f)
		match str(piece):
			"right":
				_draw_stick(_aim, _rect_of(_aim, layout.right_stick), "aim")
			"weapon":
				_draw_weapon_card()
			"reload":
				_draw_reload()
			"ring":
				_draw_ring()
			"emote":
				_draw_emote_button()
	if fading:
		_fade_layer.modulate.a = a

## .end-overlay (match.css / skin.css): a dark radial veil and the centred banner: eyebrow 22 px
## gold, title 48 px (red with a dark red edge, or gold with brown), meta 20 px white, ink edges.
func _draw_end(end: Dictionary) -> void:
	var c := size / 2.0
	# radial-gradient(rgba(4,7,14,.74), rgba(2,4,9,.92)): an ellipse out to the farthest corner.
	if _end_veil == null:
		var g := Gradient.new()
		g.set_color(0, Color(4 / 255.0, 7 / 255.0, 14 / 255.0, 0.74))
		g.set_color(1, Color(2 / 255.0, 4 / 255.0, 9 / 255.0, 0.92))
		_end_veil = GradientTexture2D.new()
		_end_veil.gradient = g
		_end_veil.fill = GradientTexture2D.FILL_RADIAL
		_end_veil.fill_from = Vector2(0.5, 0.5)
		_end_veil.fill_to = Vector2(0.5 + 0.5 * sqrt(2.0), 0.5)
		_end_veil.width = 256
		_end_veil.height = 256
	_ci.draw_texture_rect(_end_veil, Rect2(Vector2.ZERO, size), false)
	var won: bool = end.outcome == "victory"
	var top := c.y - 117.6 / 2.0
	var box := func(y: float, h: float) -> Rect2: return Rect2(Vector2(c.x - 210, top + y), Vector2(420, h))
	_text(_display, str(end.eyebrow), box.call(0.0, 22.0), 22, Color("ffd23a"), HORIZONTAL_ALIGNMENT_CENTER, STROKE_2, 2.0)
	var title_edge := Color("5a3000") if won else Color("4a0a05")
	_text_edge(_display, str(end.title), box.call(26.0, 45.6), 48, Color("ffd23a") if won else Color("ff6b55"), 3, 4.0, title_edge)
	_text(_display, str(end.meta), box.call(77.6, 22.0), 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, STROKE_2, 2.0)

## Centred text with an edge in `edge` (not ink): `stroke` px each way and a drop.
func _text_edge(font: Font, text: String, box: Rect2, size_px: float, color: Color, stroke: int, drop: float, edge: Color) -> void:
	var k := ui_scale
	var fs := int(round(size_px * k))
	var ascent := font.get_ascent(fs)
	var descent := font.get_descent(fs)
	var base := Vector2(box.position.x * k, box.position.y * k + (box.size.y * k - (ascent + descent)) / 2.0 + ascent)
	var width := box.size.x * k
	var outline := UiScreen.outline_size(stroke * k)
	_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE / k)
	_ci.draw_string_outline(font, base + Vector2(0, drop * k), text, HORIZONTAL_ALIGNMENT_CENTER, width, fs, outline, edge)
	_ci.draw_string_outline(font, base, text, HORIZONTAL_ALIGNMENT_CENTER, width, fs, outline, edge)
	_ci.draw_string(font, base, text, HORIZONTAL_ALIGNMENT_CENTER, width, fs, color)
	_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## The newest feed line still within its 2.6 s (short landscape phones show only that one).
func _feed_line() -> Variant:
	var feed: Array = model.get("feed", [])
	if feed.is_empty():
		return null
	var item: Dictionary = feed[0]
	var age: float = _time - float(_feed_seen.get(int(item.id), _time))
	return item if age < FEED_LIFETIME else null

## .hud .feed-line: 14 px Rumble Display with the 1 px ink stroke; gold for your kills, red for your
## death, amber for alerts; feedFade (in from -8 px, held, out to -5 px).
func _draw_feed() -> void:
	var item: Variant = _feed_line()
	if item == null:
		return
	var t: float = (_time - float(_feed_seen[int(item.id)])) / FEED_LIFETIME
	var alpha := 1.0
	var dx := 0.0
	if t < 0.12:
		alpha = t / 0.12
		dx = -8.0 * (1.0 - alpha)
	elif t > 0.72:
		alpha = 1.0 - (t - 0.72) / 0.28
		dx = -5.0 * (1.0 - alpha)
	var color := Color.WHITE
	match item.involves:
		"player-kill":
			color = Color("ffd23a")
		"player-death":
			color = Color("ff6b55")
		"alert":
			color = Color("ffd27a")
	color.a = alpha
	# map-hud.css --climate-push: the feed moves down under the weather sticker while it shows.
	var push := 44.0 if model.get("climate") != null else 0.0
	# map-hud.css .feed: under the teammates' cards (rows x --mate-row, and 6 px once there is one).
	var rows: int = (model.get("mates", []) as Array).size()
	if rows > 0:
		push += rows * _mate_metrics().row + 6.0
	var at := Vector2(maxf(layout.pad, layout.safe_left) + dx, _map_top() + 8.0 + push)
	_text(_display, str(item.text), Rect2(at + Vector2(0, 1), Vector2(240, 17.5)), 14, color, HORIZONTAL_ALIGNMENT_LEFT, 1, 1.0, alpha)

# --- Spectate bar (spectateBar.ts, spectate.css; measured on the live Duo page at 844 x 390) --------

const SPECT_TILE := Color(22 / 255.0, 27 / 255.0, 31 / 255.0, 0.72)
const SPECT_WHITE := Color("f7fbff")
var _spect_press := ""

## .spectate-report: under the alive counter; what hangs there moves down 32 px (--report-push).
func _report_rect() -> Rect2:
	if not _spectating() or str((model.spectate as Dictionary).get("report", "")) == "":
		return Rect2()
	var w := 36.0
	for ch in str(model.spectate.report):
		w += _rounded.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(11.0 * ui_scale))).x / ui_scale + 0.66
	return Rect2(maxf(layout.pad, layout.safe_left), _map_top() - 31.0, w, 26.0)

func _map_top() -> float:
	return layout.map_top + (32.0 if _spectating() and str((model.spectate as Dictionary).get("report", "")) != "" else 0.0)

func _draw_report() -> void:
	var r := _report_rect()
	if not r.has_area():
		return
	var ink := Color("ff8a7a")
	_round_rect(r, 8.0, Color(SPECT_TILE, 0.9 if _spect_press == "report" else 0.72))
	var at := r.position + Vector2(8.0, 6.5)
	var k := 13.0 / 24.0
	_ci.draw_polyline(PackedVector2Array([at + Vector2(5, 21) * k, at + Vector2(5, 4) * k, at + Vector2(16, 4) * k, at + Vector2(14, 8) * k, at + Vector2(16, 12) * k, at + Vector2(5, 12) * k]), ink, 2.6 * k, true)
	var x := r.position.x + 26.0
	for ch in str(model.spectate.report):
		_text(_rounded, ch, Rect2(x, r.position.y, 60.0, r.size.y), 11.0, ink, HORIZONTAL_ALIGNMENT_LEFT)
		x += _rounded.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(11.0 * ui_scale))).x / ui_scale + 0.66

func _spectating() -> bool:
	return model.get("spectate") != null

## The bar's pieces, left to right: ‹ (Squad), the card, › (Squad), LEAVE; centred on the screen in
## the counters' row, 36 px tall on a short landscape screen (else 40), 6 px apart.
func _spectate_layout() -> Dictionary:
	var sp: Dictionary = model.get("spectate")
	var h := 36.0 if size.y <= 520.0 else 40.0
	var eyebrow := str(sp.eyebrow)
	var title := str(sp.title)
	var meta := str(sp.meta)
	var card_w := 14.0 + _spaced_width(eyebrow, 10.0, 1.0) + 8.0 + _spaced_width(title, 16.0, 0.0) + 14.0
	if meta != "":
		card_w += 8.0 + _spaced_width(meta, 12.0, 0.0)
	card_w = minf(card_w, minf(size.x * 0.32, 340.0)) if card_w > minf(size.x * 0.32, 340.0) else card_w
	var leave_w := 14.0 + _spaced_width(str(sp.leave), 13.0, 0.52) + 14.0
	var cycle: bool = sp.cycle
	var buttons := 6.0 + leave_w + (2.0 * (h + 6.0) if cycle else 0.0)
	# spectate.css: centred when it fits, and never over the gear or the weapon card: it moves aside,
	# then the card gives up its label and its stats.
	var from := gear_rect().end.x + 8.0
	if TeamChat.live:
		from = maxf(from, TeamChat.live.dock_end() + 8.0)
	var to := layout.weapon_card.position.x - 8.0
	card_w = minf(card_w, maxf(60.0, to - from - buttons))
	var total := card_w + buttons
	var x := clampf((size.x - total) / 2.0, from, maxf(from, to - total))
	var y := layout.strip.y
	var out := {}
	if cycle:
		out.prev = Rect2(x, y, h, h)
		x += h + 6.0
	out.card = Rect2(x, y, card_w, h)
	x += card_w + 6.0
	if cycle:
		out.next = Rect2(x, y, h, h)
		x += h + 6.0
	out.leave = Rect2(x, y, leave_w, h)
	return out

func _spaced_width(text: String, size_px: float, spacing: float) -> float:
	var fs := int(round(size_px * ui_scale))
	return _display.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x / ui_scale + spacing * text.length()

## Text at its left edge with CSS letter-spacing (after every glyph), vertically centred in `box`.
func _spaced_text(text: String, box: Rect2, size_px: float, color: Color, spacing: float) -> void:
	if spacing <= 0.0:
		_text(_display, text, box, size_px, color, HORIZONTAL_ALIGNMENT_LEFT)
		return
	var x := box.position.x
	for ch in text:
		_text(_display, ch, Rect2(x, box.position.y, 100.0, box.size.y), size_px, color, HORIZONTAL_ALIGNMENT_LEFT)
		x += _spaced_width(ch, size_px, spacing)

func _draw_spectate_bar() -> void:
	var sp: Dictionary = model.get("spectate")
	var l := _spectate_layout()
	var stage := str(sp.stage)
	var card: Rect2 = l.card
	_round_rect(card, 10.0, SPECT_TILE)
	# --accent (the HUD's green), red in the death cam; the title red there, gold once it is over.
	var eyebrow_color := Color("ff8a7a") if stage == "deathcam" else Color("6fe6b7")
	var title_color := Color("ff6b5b") if stage == "deathcam" else (Color("ffd166") if stage == "over" else SPECT_WHITE)
	var x := card.position.x + 14.0
	var room := card.size.x - 28.0
	var need := _spaced_width(str(sp.title), 16.0, 0.0)
	var eb := _spaced_width(str(sp.eyebrow), 10.0, 1.0) + 8.0
	var mw := _spaced_width(str(sp.meta), 12.0, 0.0) + 8.0 if str(sp.meta) != "" else 0.0
	var show_label := need + eb + mw <= room + 1.0
	var show_meta := mw > 0.0 and need + (eb if show_label else 0.0) + mw <= room + 1.0
	if not show_label:
		x += maxf(0.0, (room - need - (mw if show_meta else 0.0)) / 2.0)
		_spaced_text(str(sp.title), Rect2(x, card.position.y, 0, card.size.y), 16.0, title_color, 0.0)
		if show_meta:
			_spaced_text(str(sp.meta), Rect2(x + need + 8.0, card.position.y, 0, card.size.y), 12.0, Color(SPECT_WHITE, 0.76), 0.0)
		_spectate_buttons(l, sp)
		return
	_spaced_text(str(sp.eyebrow), Rect2(x, card.position.y, 0, card.size.y), 10.0, eyebrow_color, 1.0)
	x += _spaced_width(str(sp.eyebrow), 10.0, 1.0) + 8.0
	_spaced_text(str(sp.title), Rect2(x, card.position.y, 0, card.size.y), 16.0, title_color, 0.0)
	x += _spaced_width(str(sp.title), 16.0, 0.0) + 8.0
	if str(sp.meta) != "":
		_spaced_text(str(sp.meta), Rect2(x, card.position.y, 0, card.size.y), 12.0, Color(SPECT_WHITE, 0.76), 0.0)
	_spectate_buttons(l, sp)

func _spectate_buttons(l: Dictionary, sp: Dictionary) -> void:
	for key in ["prev", "next"]:
		if l.has(key):
			var r: Rect2 = l[key]
			_round_rect(r, 10.0, SPECT_TILE.lightened(0.15) if _spect_press == key else SPECT_TILE)
			# 24 px, padding-bottom 3: the chevron a little above the middle.
			_text(_display, "‹" if key == "prev" else "›", Rect2(r.position.x, r.position.y - 1.5, r.size.x, r.size.y), 24.0, SPECT_WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	var leave: Rect2 = l.leave
	_round_rect(leave, 10.0, Color("e3e6e8") if _spect_press == "leave" else Color.WHITE)
	_spaced_text(str(sp.leave), Rect2(leave.position.x + 14.0, leave.position.y, 0, leave.size.y), 13.0, Color("10181d"), 0.52)

## Watching: the bar's buttons (and the gear); the sticks are gone. ::after widens each tap target
## 6 px up and down, 3 px to the sides.
func _spectate_input(event: InputEvent) -> void:
	var p := Vector2.ZERO
	var down := false
	if event is InputEventScreenTouch:
		p = event.position / ui_scale
		down = event.pressed
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		p = event.position / ui_scale
		down = event.pressed
	else:
		return
	for stick in [_move, _aim]:
		if stick.index != -1:
			_release(stick)
	_firing_mouse = false
	var l := _spectate_layout()
	var hit := ""
	for key in ["prev", "next", "leave"]:
		if l.has(key) and (l[key] as Rect2).grow_individual(3, 6, 3, 6).has_point(p):
			hit = key
	if _report_rect().has_area() and _report_rect().grow_individual(6, 6, 6, 4).has_point(p):
		hit = "report"
	if down:
		if hit == "" and _hits(gear_rect(), p):
			settings_pressed.emit()
			get_viewport().set_input_as_handled()
			return
		_spect_press = hit
		queue_redraw()
		if hit != "":
			get_viewport().set_input_as_handled()
		return
	var was := _spect_press
	_spect_press = ""
	queue_redraw()
	if hit == "" or hit != was:
		return
	get_viewport().set_input_as_handled()
	if hit == "report":
		report_pressed.emit(model.spectate.reportable)
	elif hit == "leave":
		spectate_leave.emit()
	else:
		spectate_cycle.emit(-1 if hit == "prev" else 1)

# --- Duo / Squad roster (teamHud.ts, mateCard.ts; mate-card.css, team-hud.css, map-hud.css) ---------

const MATE_INK := Color("363c40")
const MATE_LABEL := {"ok": Color("5d676d"), "low": Color("c8463a"), "down": Color("d9622b"), "revive": Color("4f9a40"), "out": Color("5d676d")}

## A teammate bleeding out: the stripes slide every frame.
func _mate_down() -> bool:
	for mate in model.get("mates", []):
		if str(mate.state) == "down":
			return true
	return false

## The card's sizes: team-hud.css's short-screen rule (max-height 410 px, a phone held sideways)
## or the default; --mate-row from map-hud.css.
func _mate_metrics() -> Dictionary:
	var h := get_viewport().get_visible_rect().size.y / ui_scale
	if h <= 410.0:
		return {"w": 132.0, "h": 32.0, "face": 23.0, "name": 12.0, "label": 10.0, "bar": 7.0, "row": 36.0}
	return {"w": 156.0, "h": 40.0, "face": 28.0, "name": 14.0, "label": 12.0, "bar": 8.0, "row": 45.0}

## Top left under the counters (map-hud.css .team-roster: --roster-top, under the weather sticker).
func _draw_roster() -> void:
	var mates: Array = model.get("mates", [])
	if mates.is_empty():
		return
	var m := _mate_metrics()
	var push := 44.0 if model.get("climate") != null else 0.0
	var at := Vector2(maxf(14.0, layout.safe_left), _map_top() + 8.0 + push)
	for i in mates.size():
		_draw_mate(Rect2(at + Vector2(0, i * m.row), Vector2(m.w, m.h)), mates[i], m)

## One candy pill: 2 px ink edge; padding 3 9 5 4; the face over both rows; the name and its number;
## the bar under them (measured on the live page at 844 x 390: card 132 x 32, face 23, bar 86 x 7).
func _draw_mate(r: Rect2, mate: Dictionary, m: Dictionary) -> void:
	var state := str(mate.state)
	var out := state == "out"
	# .mate-card[data-state="out"]: opacity .6 and grayscale(1).
	var tone := func(c: Color) -> Color:
		if out:
			var l := 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			return Color(l, l, l, c.a * 0.6)
		return c
	var ink: Color = tone.call(MATE_INK)
	_round_rect_smooth(r, r.size.y / 2.0, ink)
	_round_rect_smooth(r.grow(-2.0), r.size.y / 2.0 - 2.0, tone.call(Color("fff4e6") if state == "down" else Color.WHITE))
	var content := Rect2(r.position + Vector2(2.0 + 4.0, 2.0 + 3.0), r.size - Vector2(4.0 + 13.0, 4.0 + 8.0))
	var face: float = m.face
	var face_at := Vector2(content.position.x, content.position.y + (content.size.y - face) / 2.0)
	_draw_mate_face(face_at, face, Color(str(mate.color)), state, tone)
	var col := content.position.x + face + 6.0
	var bar := Rect2(col, content.end.y - m.bar, content.end.x - col, m.bar)
	var label := str(mate.label)
	var label_w := _display.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(m.label * ui_scale))).x / ui_scale
	var row_h := bar.position.y - 2.0 - content.position.y
	_text(_display, label, Rect2(content.end.x - label_w, content.position.y + (row_h - m.label) / 2.0, label_w, m.label), m.label, tone.call(MATE_LABEL.get(state, MATE_LABEL.ok)), HORIZONTAL_ALIGNMENT_LEFT)
	_text(_display, str(mate.name), Rect2(col, content.position.y + (row_h - m.name) / 2.0, content.end.x - label_w - 6.0 - col, m.name), m.name, ink, HORIZONTAL_ALIGNMENT_LEFT)
	# .mate-card__bar: 2 px ink edge on #e7ebee; the fill in the team's colour (green reviving, orange
	# stripes bleeding out), with its candy gloss.
	_round_rect_smooth(bar, bar.size.y / 2.0, ink)
	var inner := bar.grow(-2.0)
	_round_rect(inner, inner.size.y / 2.0, tone.call(Color("e7ebee")))
	var ratio := clampf(float(mate.ratio), 0.0, 1.0)
	if ratio <= 0.0:
		return
	var fill := Rect2(inner.position, Vector2(inner.size.x * ratio, inner.size.y))
	if state == "down":
		_round_rect(fill, fill.size.y / 2.0, tone.call(Color("d9622b")))
		# repeating-linear-gradient(-45deg, #d9622b 0 6px, #f2a35c 6px 12px): 45-degree bands, 17 px
		# a period along the bar (12 / sin 45), half of it light; sliding one period in 0.6 s.
		var shift := fmod(_time / 0.6, 1.0) * 17.0
		var y0 := fill.position.y
		var y1 := fill.end.y
		var x := fill.position.x - 17.0 - fill.size.y + shift
		var light: Color = tone.call(Color("f2a35c"))
		var bar_shape := _rounded_points(fill, fill.size.y / 2.0)
		while x < fill.end.x:
			# The band's edges run up to the right: x at the bottom, x + height at the top.
			var a := x + 8.5
			var b := x + 17.0
			var band := PackedVector2Array([Vector2(a, y1), Vector2(b, y1), Vector2(b + fill.size.y, y0), Vector2(a + fill.size.y, y0)])
			for piece in Geometry2D.intersect_polygons(band, bar_shape):
				# (a sliver at the bar's end can't be filled)
				if not Geometry2D.triangulate_polygon(piece).is_empty():
					draw_colored_polygon(piece, light)
			x += 17.0
	else:
		var fc := Color("6bbf59") if state == "revive" else Color(str(mate.color))
		_round_rect(fill, fill.size.y / 2.0, tone.call(fc))
	if fill.size.x > 6.0:
		_round_rect(Rect2(fill.position + Vector2(3.0, 0.5), Vector2(fill.size.x - 6.0, 1.5)), 0.75, tone.call(Color(1, 1, 1, 0.65)))

## mateCard.ts FACE (36 x 36 SVG) drawn at `size` px: the head in the team's colour, its shine and
## cheeks; eyes and mouth by state (mate-card.css: low frowns and sweats, down is dizzy and gasping,
## out has crosses).
func _draw_mate_face(at: Vector2, size: float, color: Color, state: String, tone: Callable) -> void:
	var k := size / 36.0
	var p := func(x: float, y: float) -> Vector2: return at + Vector2(x, y) * k
	var ink: Color = tone.call(MATE_INK)
	_dot(p.call(18.0, 18.0), (16.0 + 1.25) * k, ink)
	_dot(p.call(18.0, 18.0), (16.0 - 1.25) * k, tone.call(color))
	_ellipse(p.call(13.0, 9.0), Vector2(5.0, 2.6) * k, tone.call(Color(1, 1, 1, 0.35)))
	for cx in [9.0, 27.0]:
		_dot(p.call(cx, 20.0), 2.6 * k, tone.call(Color(1.0, 0x8f / 255.0, 0xa3 / 255.0, 0.7)))
	var w := 2.2 * k
	match state:
		"down":
			for cx in [14.4, 26.4]:
				draw_arc(p.call(cx, 14.0), 2.4 * k, PI, PI * 2.5, 16, ink, w, true)
		"out":
			for pair in [[10.0, 12.0, 14.0, 16.0], [14.0, 12.0, 10.0, 16.0], [22.0, 12.0, 26.0, 16.0], [26.0, 12.0, 22.0, 16.0]]:
				draw_line(p.call(pair[0], pair[1]), p.call(pair[2], pair[3]), ink, w, true)
		_:
			for e in [[12.5, 13.3], [23.5, 24.3]]:
				_dot(p.call(e[0], 14.5), 2.4 * k, ink)
				_dot(p.call(e[1], 13.6), 0.8 * k, tone.call(Color.WHITE))
	match state:
		"low":
			draw_polyline(_quad(p.call(14.5, 23.0), p.call(18.0, 20.4), p.call(21.5, 23.0)), ink, w, true)
			var drop := _quad(p.call(29.0, 7.0), p.call(31.0, 10.4), p.call(29.0, 11.6))
			drop.append_array(_quad(p.call(29.0, 11.6), p.call(27.0, 10.4), p.call(29.0, 7.0)))
			draw_colored_polygon(drop, tone.call(Color("7cc7f2")))
			drop.append(drop[0])
			draw_polyline(drop, ink, 1.2 * k, true)
		"down", "out":
			_ellipse(p.call(18.0, 22.5), Vector2(2.4, 2.0) * k, ink)
		_:
			draw_polyline(_quad(p.call(14.0, 21.0), p.call(18.0, 25.0), p.call(22.0, 21.0)), ink, w, true)

static func _quad(a: Vector2, c: Vector2, b: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 13:
		var t := i / 12.0
		out.append(a.lerp(c, t).lerp(c.lerp(b, t), t))
	return out

func _ellipse(c: Vector2, r: Vector2, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24.0
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	draw_colored_polygon(pts, color)

## hud.ts CLIMATE_ICONS: white icons on the weather's colour (24 x 24 SVG).
const CLIMATE_ICONS := {
	"sandstorm": '<path d="M3 8h10a3 3 0 1 0-3-3"/><path d="M3 13h15a3 3 0 1 1-3 3"/><path d="M3 18h6"/>',
	"blizzard": '<path d="M12 2.5v19M3.8 7.2l16.4 9.6M3.8 16.8l16.4-9.6"/><path d="M9.2 3.8L12 6l2.8-2.2M9.2 20.2L12 18l2.8 2.2"/>',
	"lightning": '<path d="M13.5 2L4.5 13.5h6.5L9.8 22l9.7-12.5h-6.7z" fill="#fff" stroke-width="1.6"/>',
	"ashfall": '<circle cx="14.5" cy="15" r="5.2" fill="#fff" stroke-width="1"/><path d="M3.5 4.5l5 5M8.5 2.5l3 3M2.5 10l3 3"/>',
}
## storm-progress.css .climate-chip[data-kind]: the badge's colour (--c) and the "in 5" colour (--d).
const CLIMATE_COLORS := {
	"sandstorm": ["ffc933", "9c6200"],
	"blizzard": ["3cc0ff", "0a5fb4"],
	"lightning": ["9160ff", "4a16b5"],
	"ashfall": ["ff4f6c", "b3133a"],
}
var _climate_icons := {}

## The weather sticker (hud.ts climateChip, storm-progress.css; measured on live at 844 x 390): a
## white pill, 40 px tall with a 2 px ink edge and a 2.5 px ink drop, at the counters' left edge
## 60 px down; a 32 px badge in the weather's colour with the white icon and a white ring running
## down clockwise from the top; the name (17 px Rumble Display) and "in 5" under it while it comes.
func _draw_climate() -> void:
	var c: Variant = model.get("climate")
	if c == null:
		return
	var kind := str(c.kind)
	var colors: Array = CLIMATE_COLORS.get(kind, CLIMATE_COLORS.sandstorm)
	var label := str(c.label)
	var sub := str(c.sub)
	var k := ui_scale
	var name_w := _display.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(17 * k))).x / k + 0.34 * label.length()
	var sub_w := 0.0 if sub == "" else _rounded.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(11.5 * k))).x / k
	var words := maxf(name_w, sub_w)
	var chip := Rect2(Vector2(maxf(layout.pad, layout.safe_left), _map_top() + 4.0), Vector2(2 + 2 + 32 + 7 + words + 14 + 2, 40))
	_round_rect_smooth(Rect2(chip.position + Vector2(0, 2.5), chip.size), 20.0, INK)
	_round_rect_smooth(chip, 20.0, INK)
	_round_rect_smooth(chip.grow(-2.0), 18.0, Color.WHITE)
	var badge := Vector2(chip.position.x + 4 + 16, chip.position.y + 4 + 16)
	_dot(badge, 16.0, INK)
	_dot(badge, 14.0, Color(str(colors[0])))
	var ring := float(c.ring)
	if ring > 0.0:
		# r 15 of a 36 viewBox in 28 px, stroke 3.4, round caps; starts at the top, clockwise.
		var radius := 15.0 * 28.0 / 36.0
		var width := 3.4 * 28.0 / 36.0
		var a0 := -PI / 2.0
		var a1 := a0 + TAU * ring
		draw_arc(badge, radius, a0, a1, maxi(4, int(64 * ring)), Color.WHITE, width, true)
		for a in [a0, a1]:
			_dot(badge + Vector2(cos(a), sin(a)) * radius, width / 2.0, Color.WHITE)
	var icon := _climate_icon(kind)
	if icon:
		draw_texture_rect(icon, Rect2(badge - Vector2(8, 8), Vector2(16, 16)), false)
	var x := chip.position.x + 43.0
	if sub == "":
		_text(_display, label, Rect2(Vector2(x, chip.position.y + 11.5), Vector2(words + 4, 17)), 17, INK, HORIZONTAL_ALIGNMENT_LEFT)
	else:
		_text(_display, label, Rect2(Vector2(x, chip.position.y + 4.09), Vector2(words + 4, 17)), 17, INK, HORIZONTAL_ALIGNMENT_LEFT)
		_text(_rounded, sub, Rect2(Vector2(x, chip.position.y + 22.09), Vector2(words + 4, 13.8)), 11.5, Color(str(colors[1])), HORIZONTAL_ALIGNMENT_LEFT)

## supplyNotice.ts CRATE_ICON: the crate under its parachute, white on the olive badge.
const SUPPLY_ICON := '<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 32 32"><path fill="#fff" d="M4 13.2C4 7.4 9.4 3.2 16 3.2S28 7.4 28 13.2c-1.6-1.3-3.4-1.3-5 0-1.8-1.4-3.7-1.4-5.5 0h-3c-1.8-1.4-3.7-1.4-5.5 0-1.6-1.3-3.4-1.3-5 0Z"/><path fill="none" stroke="#fff" stroke-width="1.6" stroke-linecap="round" d="M5.2 13.6 11 19.4M26.8 13.6 21 19.4M13.4 13.6l-.6 5.8M18.6 13.6l.6 5.8"/><rect x="9.6" y="18.8" width="12.8" height="10.4" rx="1.4" fill="#fff"/><path fill="#4b6b44" d="M9.6 22.2h12.8v1.6H9.6z"/><path fill="#4b6b44" d="m16 24.6.75 1.5 1.65.24-1.2 1.17.28 1.64L16 28.38l-1.48.77.28-1.64-1.2-1.17 1.65-.24Z"/></svg>'
var _supply_icon: Texture2D
var _supply_text := ""
## 0..1: how far the callout is shown (it fades in over 160 ms and out over 220 ms).
var _supply_shown := 0.0

## The supply-drop callout (supplyNotice.ts, supply-notice.css): a 30 px white pill with a 2 px
## ink edge on the left, its bottom 12 px above the move stick; a 24 px olive badge holding the
## crate icon, the name in 13 px Rumble Display. Slides in 8 px from the left as it fades in.
func _draw_supply() -> void:
	if _supply_shown <= 0.0 or _supply_text == "":
		return
	var k := ui_scale
	var name_w := _display.get_string_size(_supply_text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(13 * k))).x / k + 0.26 * _supply_text.length()
	var a := _supply_shown
	var dx := -8.0 * (1.0 - a)
	var pill := Rect2(Vector2(maxf(14.0, layout.safe_left) + dx, layout.stick_top - 12.0 - 30.0), Vector2(2 + 2 + 24 + 6 + name_w + 12 + 2, 30))
	_round_rect_smooth(pill, 15.0, Color(INK, a))
	_round_rect_smooth(pill.grow(-2.0), 13.0, Color(1, 1, 1, a))
	var badge := Vector2(pill.position.x + 4 + 12, pill.position.y + 15)
	_dot(badge, 12.0, Color(INK, a))
	_dot(badge, 10.5, Color(Color("4b6b44"), a))
	if _supply_icon == null:
		var image := Image.new()
		if image.load_svg_from_string(SUPPLY_ICON, 17.0 * k / 32.0) == OK:
			_supply_icon = ImageTexture.create_from_image(image)
	if _supply_icon:
		draw_texture_rect(_supply_icon, Rect2(badge - Vector2(8.5, 8.5), Vector2(17, 17)), false, Color(1, 1, 1, a))
	_text(_display, _supply_text, Rect2(Vector2(pill.position.x + 34.0, pill.position.y + 6.5), Vector2(name_w + 4, 17)), 13, Color(INK, a), HORIZONTAL_ALIGNMENT_LEFT)

## The weather's icon, drawn from its SVG at the screen's pixel size (once per weather).
func _climate_icon(kind: String) -> Texture2D:
	if _climate_icons.has(kind):
		return _climate_icons[kind]
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round">%s</svg>' % CLIMATE_ICONS.get(kind, "")
	var image := Image.new()
	var tex: Texture2D = null
	if image.load_svg_from_string(svg, 16.0 * ui_scale / 24.0) == OK:
		tex = ImageTexture.create_from_image(image)
	_climate_icons[kind] = tex
	return tex

func _draw_sprite(name: String, rect: Rect2, tint := Color.WHITE) -> void:
	var tex: Texture2D = _sprites.get(name)
	if tex:
		# (The captured picture keeps 8 px of room round it at the size it was captured at.)
		var k := rect.size.x / maxf(1.0, tex.get_width() / 3.0 - 2.0 * _sprite_pad)
		_ci.draw_texture_rect(tex, rect.grow(_sprite_pad * k), false, tint)

## A colour under the darkened screen edges (map-hud.css .match-vignette lies over the two counters,
## which the stylesheet leaves unpositioned; everything else in the HUD is above it).
func _under_vignette(color: Color, at: Vector2) -> Color:
	var t := ((at - size * Vector2(0.5, 0.48)) / (size * Vector2(0.72, 0.78))).length()
	var a := 0.0
	if t > 0.74:
		a = remap(minf(t, 1.0), 0.74, 1.0, 0.32, 0.6)
	elif t > 0.48:
		a = remap(t, 0.48, 0.74, 0.0, 0.32)
	a *= _vignette.modulate.a
	return Color(color.lerp(Color8(10, 16, 30), a), color.a)

func _draw_strip() -> void:
	var at := layout.strip
	for i in 2:
		var r := Rect2(at + Vector2(i * (layout.tile.x + 8.0), 0), layout.tile)
		var ic := layout.stat_icon
		var tile := _under_vignette(Color(22 / 255.0, 27 / 255.0, 31 / 255.0, 0.72), r.get_center())
		var ink := _under_vignette(Color.WHITE, r.get_center())
		_round_rect(r, 10.0, tile)
		_draw_sprite("stat-alive" if i == 0 else "stat-ko", Rect2(r.position + Vector2(9, (r.size.y - ic) / 2.0), Vector2(ic, ic)), ink)
		var value := str(int(model.get("alive" if i == 0 else "kills", 0)))
		_text(_rounded, value, Rect2(r.position + Vector2(15.0 + ic, (r.size.y - layout.stat_px) / 2.0), Vector2(40, layout.stat_px)), layout.stat_px, ink, HORIZONTAL_ALIGNMENT_LEFT)
	if not editing or bool(model.get("inMatch", false)):
		_draw_sprite("pause", gear_rect())

static func _weapon_picture(path: String) -> Texture2D:
	var at := "res://ui/assets/" + path
	return load(at) if ResourceLoader.exists(at) else null

func _draw_weapon_card() -> void:
	var card := layout.weapon_card
	var still := bool(GameSettings.get_value("reducedMotion"))
	var fists: bool = model.get("carry", "hands") == "none"
	# hud.ts punchBeat: a strike thrown lights the tile and jabs the fist (220 and 200 ms, ease-out).
	var jab := _time - _punch_at
	var shade := Color(0, 0, 0, 0.32)
	if fists and jab < 0.22 and not still:
		shade = Color(1, 1, 1, 0.2).lerp(shade, UiScreen.ease_out(jab / 0.22))
	_round_rect(card, 14.0, shade)
	var tile := card.size.x
	var ck := tile / 76.8   # (the numbers below are the phone's 76.8 px tile's)
	var picture: String = model.get("picture", "")
	_weapon_icon.visible = false
	if picture != "":
		if not _weapon_pictures.has(picture):
			_weapon_pictures[picture] = _weapon_picture(picture)
		var tex: Texture2D = _weapon_pictures[picture]
		_weapon_icon.visible = tex != null
		var look := _weapon_icon.material as ShaderMaterial
		look.set_shader_parameter("enabled", not fists)
		if tex and fists:
			# map-hud.css [data-carry="none"]: the fist upright and square (0.6 of the tile, no ink
			# edge), "FISTS" under it in the round count's place; the two centred between paddings
			# of 0.06 and 0.11 of the tile.
			var icon := tile * 0.6
			var word := tile * 0.14
			var room := tile - tile * 0.06 - tile * 0.11
			var top := card.position.y + tile * 0.06 + (room - icon - word) / 2.0
			_weapon_icon.texture = tex
			# (measured against the live tile: the card's gap puts the fist 3.5 px up, the word 3 px down)
			_weapon_icon.position = Vector2(card.get_center().x - icon / 2.0, top - 3.5 * ck)
			_weapon_icon.size = Vector2(icon, icon)
			_weapon_icon.pivot_offset = _weapon_icon.size / 2.0
			_weapon_icon.rotation = 0.0
			_weapon_icon.scale = Vector2.ONE
			if jab < 0.2 and not still:
				# Out along the fist's own line by 35 %, then back.
				var u := jab / 0.2
				var out := UiScreen.ease_out(u / 0.35) if u < 0.35 else 1.0 - UiScreen.ease_out((u - 0.35) / 0.65)
				_weapon_icon.position += Vector2(0.05, -0.06) * icon * out
				_weapon_icon.scale = Vector2.ONE * lerpf(1.0, 1.12, out)
				_weapon_icon.rotation = deg_to_rad(-4.0 * out)
			_text(_display, tr_fists(), Rect2(Vector2(card.position.x, top + icon + 3.0 * ck), Vector2(tile, word)), word, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		elif tex:
			# The gun's band (0.92 x 0.56 of the tile, object-fit contain), tipped 5 degrees up and 20 px
			# towards the eye (match.css .weapon-plane-front: perspective 280 px round the tile's middle,
			# so 280/260 bigger); shaking on an empty click (weaponEmptyFireShake).
			var near := 280.0 / 260.0
			var fit := minf(tile * 0.92 / tex.get_width(), tile * 0.56 / tex.get_height())
			var sz := Vector2(tex.get_width(), tex.get_height()) * fit
			var turn := -5.0
			var slide := Vector2.ZERO
			if bool(model.get("emptyFire", false)):
				var shake: Array = [[-7.0, Vector2(-3, 1)], [-3.0, Vector2(3, -1)], [-6.0, Vector2(-2, 0)], [-5.0, Vector2.ZERO]][int(_time / 0.0225) % 4]
				turn = shake[0]
				slide = shake[1]
			var middle := card.get_center() + (Vector2(card.get_center().x, card.position.y + 4.0 + tile * 0.28) - card.get_center() + slide) * near
			var glow := str(model.get("glow", ""))
			var light := Color(glow) if glow != "" else Color(0, 0, 0, 0)
			# (The ink edge's room round the picture, and the glow's.)
			var room := Vector4(1.5, 1.5, 1.5, 3.0) + Vector4.ONE * (20.0 if light.a > 0.0 else 0.0)
			look.set_shader_parameter("margin", room)
			look.set_shader_parameter("glow", Vector4(light.r, light.g, light.b, light.a))
			look.set_shader_parameter("inner_size", sz)
			_weapon_icon.texture = tex
			_weapon_icon.size = sz + Vector2(room.x + room.z, room.y + room.w)
			_weapon_icon.pivot_offset = Vector2(room.x, room.y) + sz / 2.0
			_weapon_icon.position = middle - _weapon_icon.pivot_offset
			_weapon_icon.rotation = deg_to_rad(turn)
			# (rotateX 7: a hair flatter)
			_weapon_icon.scale = Vector2(near, near * cos(deg_to_rad(7.0)))
	var count: String = model.get("ammo", "")
	if count != "":
		var color := Color.WHITE
		match model.get("ammoState", ""):
			"low", "reloading":
				color = Color("ffd23a")
			"empty":
				color = Color("ff6b55")
		# The count and the bullets (or a borrowed weapon's countdown), right-aligned in the card's lower band.
		var right := card.end.x - 9.2 * ck
		var bullets := Rect2(Vector2(right - 16.9 * ck, card.position.y + 53.8 * ck), Vector2(16.9, 13.8) * ck)
		var special: Variant = model.get("special")
		var line := card.position.y + 51.5 * ck
		if special != null:
			var side := tile * 0.3
			bullets = Rect2(right - side, card.end.y - tile * 0.09 - side, side, side)
			line = bullets.get_center().y - 9.2 * ck
			_draw_special(special, bullets)
		else:
			_draw_bullets(bullets, float(model.get("spare", 1.0)))
		_text(_display, count, Rect2(Vector2(bullets.position.x - 3.8 * ck - 80, line), Vector2(80, 18.4 * ck)), 18.432 * ck, color, HORIZONTAL_ALIGNMENT_RIGHT)

## hud.ts bulletsSvg / showSpare: three rounds filled left to right, each from its base up, over faint
## empty ones.
func _draw_bullets(box: Rect2, spare: float) -> void:
	var tex: Texture2D = _sprites.get("ammo-bullet")
	if spare >= 1.0:
		_draw_sprite("ammo-bullet", box)
		return
	_draw_sprite("ammo-bullet", box, Color(1, 1, 1, 0.3))
	if tex == null:
		return
	# The sprite's room round its box, in texture pixels.
	var per := tex.get_width() / (box.size.x + 2.0 * _sprite_pad * box.size.x / maxf(1.0, tex.get_width() / 3.0 - 2.0 * _sprite_pad))
	var pad := (Vector2(tex.get_size()) - box.size * per) / 2.0
	for i in 3:
		var fill := clampf(spare * 3.0 - i, 0.0, 1.0)
		if fill <= 0.0:
			break
		var w := box.size.x / 22.4
		var part := Rect2(box.position + Vector2(i * 8.6 * w, box.size.y * (1.0 - fill)), Vector2(5.2 * w, box.size.y * fill))
		_ci.draw_texture_rect_region(tex, part, Rect2(pad + (part.position - box.position) * per, part.size * per))

## ammo-cases.css .special-timer: how long a supply drop's weapon is still yours: a gold arc running
## down (red for the last 5 s) round the seconds.
func _draw_special(special: Dictionary, box: Rect2) -> void:
	var seconds := int(special.seconds)
	var soon := seconds <= 5
	var c := box.get_center()
	var r := box.size.x / 2.0
	_dot(c, r, INK)
	_dot(c, r - 2.0, Color("24364f"))
	var left := clampf(float(special.left), 0.0, 1.0)
	if left > 0.0:
		_ci.draw_arc(c, r - 4.0, -PI / 2.0, -PI / 2.0 + TAU * left, 48, Color("ff5a4e") if soon else Color("ffb000"), 4.0, true)
	_dot(c, r - 6.0, Color("0f2140"))
	_text(_display, str(seconds), box, 11.0, Color("ff8a7a") if soon else Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)

func tr_fists() -> String:
	return Words.upper(Words.t("Fists"))

func _draw_ring() -> void:
	var phase: String = model.get("ring", "")
	if phase == "" or not model.get("playerAlive", false):
		return
	var r := layout.ring
	var c := r.get_center()
	var radius := r.size.x / 2.0
	if phase == "closing":
		var t := 0.5 - 0.5 * cos(_time / 1.1 * PI)   # zone-ring-breathe, 1.1 s alternate, ease-in-out
		var halo := (radius + r.size.x * 0.26) * lerpf(0.82, 1.0, t)
		_ci.draw_circle(c, halo, Color(240 / 255.0, 67 / 255.0, 107 / 255.0, 0.32 * lerpf(0.45, 1.0, t)))
	_draw_sprite("ring-dial", r, Color(1, 1, 1, 0.4) if phase == "idle" else Color.WHITE)
	if phase == "closing":
		_ci.draw_arc(c, radius - 3.0, 0, TAU, 64, Color("f0436b"), 6.0, true)
	var seconds: String = model.get("seconds", "")
	if seconds != "":
		_text(_display, seconds, r, r.size.x * 0.4, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	for deg in model.get("crates", []):
		var a := deg_to_rad(float(deg))
		var p := c + Vector2(cos(a), sin(a)) * (radius + 9.0)
		_ci.draw_texture_rect(_sprites["parachute"], Rect2(p - Vector2(8.5, 8.5), Vector2(17, 17)), false)
	_draw_ring_mates(c, radius)
	_draw_ring_marks(c, r)
	var zone: Variant = model.get("zone")
	if zone != null:
		var a := deg_to_rad(float(zone))
		var dir := Vector2(cos(a), sin(a))
		var p := c + dir * (radius + 22.0)
		var n := Vector2(-dir.y, dir.x)
		# clip-path: polygon(100% 50%, 0 0, 0 100%) on a 14x16 box, centred on p, pointing outwards.
		_ci.draw_colored_polygon(PackedVector2Array([p + dir * 7.0, p - dir * 7.0 + n * 8.0, p - dir * 7.0 - n * 8.0]), Color.WHITE)

func _draw_health() -> void:
	var shell := layout.health
	var tone := Color("6ad41e")
	var value_color := Color.WHITE
	match model.get("health", "ok"):
		"low":
			tone = Color("ffc21a")
			value_color = Color("ffd23a")
		"critical":
			tone = Color("ff4a3a")
			value_color = Color("ff6b55")
	# (skin.css max-width 740: a thinner bar with a smaller number.)
	var small := size.x <= 740.0
	var track := Rect2(shell.position + Vector2(0, 4 if small else 2), Vector2(shell.size.x, 16 if small else 20))
	# .health-track: ink edge and 3 px ink lip, dark navy inside.
	_round_rect(Rect2(track.position + Vector2(0, 3), track.size), 8.0, INK)
	_round_rect(track, 8.0, INK)
	_round_rect_gradient(track.grow(-2.0), 6.0, Color("0c1a33"), Color("1b2f52"))
	var ratio := clampf(float(model.get("hpRatio", 1.0)), 0.0, 1.0)
	if ratio > 0.0:
		var fill := Rect2(track.position + Vector2(2, 2), Vector2((track.size.x - 4.0) * ratio, track.size.y - 4.0))
		var radius := minf(5.0, fill.size.x / 2.0)
		if fill.size.x < 1.0:
			# Under a pixel: a plain sliver (a rounded shape that thin has nothing to fill).
			_ci.draw_rect(fill, tone)
		else:
			_round_rect_gradient(fill, radius, tone.lerp(Color.WHITE, 0.18), tone)
			_round_rect_band(fill, radius, fill.position.y + fill.size.y - 3.0, fill.end.y, tone.lerp(Color.BLACK, 0.25))
			_round_rect_band(fill, radius, fill.position.y, fill.position.y + fill.size.y * 0.3, Color(1, 1, 1, 0.45))
	# "HP 100" above the bar's right end.
	var value := str(int(model.get("hp", 100)))
	var value_px := 18 if small else 22
	var value_box := Rect2(Vector2(shell.end.x - 80, shell.position.y - (18 if small else 20)), Vector2(80, 22))
	var value_w := _display.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(value_px * ui_scale))).x / ui_scale
	_text(_display, value, value_box, value_px, value_color, HORIZONTAL_ALIGNMENT_RIGHT, STROKE_2, 2.0)
	_text(_display, Words.t("HP"), Rect2(Vector2(shell.end.x - value_w - 5 - 40, shell.position.y - (14 if small else 16)), Vector2(40, 16)), 13, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, STROKE_1, 1.0)

func _draw_reload() -> void:
	var state: String = model.get("reload", "hidden")
	if state == "hidden":
		return
	var r := layout.reload
	var tint := Color.WHITE
	if state == "low":
		tint = Color("ffcc36")
	elif state == "disabled":
		tint = Color(1, 1, 1, 0.4)
	if state == "reloading":
		# The icon turns once a second and a white ring fills with the reload.
		var c := r.get_center()
		_ci.draw_set_transform(c, _time * TAU, Vector2.ONE)
		_draw_sprite("reload", Rect2(-r.size / 2.0, r.size), tint)
		_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var progress := float(model.get("reloadProgress", 0.0))
		if progress > 0.0:
			_ci.draw_arc(c, 18.75 * layout.control_scale, -PI / 2.0, -PI / 2.0 + TAU * progress, 48, Color.WHITE, 2.5 * layout.control_scale, true)
	else:
		_draw_sprite("reload", r, tint)

## The layout editor's: one movable control drawn on `on`, as it rests (at full strength while dragged).
func draw_control(on: CanvasItem, id: String, dragged: bool) -> void:
	_ci = on
	match id:
		"move":
			var rest := {"index": 0 if dragged else -1, "knob": Vector2.ZERO}
			_draw_stick(rest, layout.control(id), "stick")
		"aim":
			var rest := {"index": 0 if dragged else -1, "knob": Vector2.ZERO}
			_draw_aim_stick(rest, layout.control(id), true)
		_:
			_draw_sprite(id, layout.control(id, bool(model.get("team", false))))
	_ci = self

func _draw_stick(stick: Dictionary, rect: Rect2, prefix: String) -> void:
	if prefix == "aim":
		_draw_aim_stick(stick, rect, false)
		return
	var active: bool = int(stick.index) != -1
	var alpha := 1.0 if lesson_taught == "left" else (0.94 if active else stick_opacity)
	_draw_sprite(prefix + "-ring", rect, Color(1, 1, 1, alpha))
	var knob_size := rect.size.x * 0.39
	var knob := Rect2(rect.get_center() + (stick.knob as Vector2) - Vector2(knob_size, knob_size) / 2.0, Vector2(knob_size, knob_size))
	_draw_sprite(prefix + "-knob", knob, Color(1, 1, 1, alpha))

func _aim_target_key() -> String:
	if layout.soccer:
		return "touch" if int(_aim.index) != -1 else ""
	if aim_state != "":
		return aim_state
	return "touch" if int(_aim.index) != -1 else ""

func _aim_ease() -> float:
	if bool(GameSettings.get_value("reducedMotion")) or _aim_t >= 1.0:
		return 1.0
	return UiScreen.ease_out(_aim_t)

func _sync_aim_target() -> void:
	var next := _aim_target_key()
	if next == _aim_visual_state:
		return
	var u := _aim_ease()
	_aim_from_ring_border = _aim_from_ring_border.lerp(_aim_to_ring_border, u)
	_aim_from_ring_bg = _aim_from_ring_bg.lerp(_aim_to_ring_bg, u)
	_aim_from_inner_a = lerpf(_aim_from_inner_a, _aim_to_inner_a, u)
	_aim_from_inner_s = lerpf(_aim_from_inner_s, _aim_to_inner_s, u)
	_aim_from_inner_c = _aim_from_inner_c.lerp(_aim_to_inner_c, u)
	_aim_from_knob_s = lerpf(_aim_from_knob_s, _aim_to_knob_s, u)
	_aim_from_knob_flat = lerpf(_aim_from_knob_flat, _aim_to_knob_flat, u)
	_aim_visual_state = next
	match next:
		"aim":
			_aim_to_ring_border = Color.WHITE
			_aim_to_ring_bg = AIM_RING_AIM_BG
			if _aim_from_ring_bg.a <= 0.001:
				_aim_from_ring_bg = Color(AIM_RING_AIM_BG.r, AIM_RING_AIM_BG.g, AIM_RING_AIM_BG.b, 0.0)
			_aim_to_inner_a = 1.0
			_aim_to_inner_s = 1.0
			_aim_to_inner_c = AIM_INNER_AIM
			_aim_to_knob_s = 1.0
			_aim_to_knob_flat = 1.0
		"fire":
			_aim_to_ring_border = AIM_DANGER
			_aim_to_ring_bg = AIM_RING_FIRE_BG
			if _aim_from_ring_bg.a <= 0.001:
				_aim_from_ring_bg = Color(AIM_RING_FIRE_BG.r, AIM_RING_FIRE_BG.g, AIM_RING_FIRE_BG.b, 0.0)
			_aim_to_inner_a = 1.0
			_aim_to_inner_s = 1.0
			_aim_to_inner_c = Color.WHITE
			_aim_to_knob_s = 1.1
			_aim_to_knob_flat = 1.0
		"touch":
			_aim_to_ring_border = AIM_RING_ACTIVE_BORDER
			_aim_to_ring_bg = Color(_aim_from_ring_bg.r, _aim_from_ring_bg.g, _aim_from_ring_bg.b, 0.0)
			_aim_to_inner_a = 0.0
			_aim_to_inner_s = 0.92
			_aim_to_inner_c = AIM_INNER_AIM
			_aim_to_knob_s = 1.0
			_aim_to_knob_flat = 0.0
		_:
			_aim_to_ring_border = AIM_RING_REST_BORDER
			_aim_to_ring_bg = Color(_aim_from_ring_bg.r, _aim_from_ring_bg.g, _aim_from_ring_bg.b, 0.0)
			_aim_to_inner_a = 0.0
			_aim_to_inner_s = 0.92
			_aim_to_inner_c = AIM_INNER_AIM
			_aim_to_knob_s = 1.0
			_aim_to_knob_flat = 0.0
	_aim_t = 1.0 if bool(GameSettings.get_value("reducedMotion")) else 0.0

func _snap_aim_visual() -> void:
	_aim_visual_state = ""
	_aim_t = 1.0
	_aim_from_ring_border = AIM_RING_REST_BORDER
	_aim_to_ring_border = AIM_RING_REST_BORDER
	_aim_from_ring_bg = Color(0.0, 0.0, 0.0, 0.0)
	_aim_to_ring_bg = Color(0.0, 0.0, 0.0, 0.0)
	_aim_from_inner_a = 0.0
	_aim_to_inner_a = 0.0
	_aim_from_inner_s = 0.92
	_aim_to_inner_s = 0.92
	_aim_from_inner_c = AIM_INNER_AIM
	_aim_to_inner_c = AIM_INNER_AIM
	_aim_from_knob_s = 1.0
	_aim_to_knob_s = 1.0
	_aim_from_knob_flat = 0.0
	_aim_to_knob_flat = 0.0

func _step_aim_visual(delta: float) -> void:
	var prev_state := _aim_visual_state
	_sync_aim_target()
	if _aim_visual_state != prev_state:
		queue_redraw()
	if _aim_t < 1.0:
		_aim_t = 1.0 if bool(GameSettings.get_value("reducedMotion")) else minf(1.0, _aim_t + delta / AIM_TRANSITION)
		queue_redraw()

## match.css / skin.css .joystick.right: outer ring, inner aiming ring (37.4% + 2px while data-aim),
## and crosshair knob (0.39 of stick, 1.1 scale when firing, 80 ms ease-out, none with reducedMotion).
func _draw_aim_stick(stick: Dictionary, rect: Rect2, preview := false) -> void:
	var s := layout.control_scale
	var c := rect.get_center()
	var r := rect.size.x / 2.0
	var still := bool(GameSettings.get_value("reducedMotion"))
	var has_aim := not preview and not layout.soccer and aim_state != ""
	var active: bool = int(stick.index) != -1 or has_aim
	var alpha := (0.94 if active else stick_opacity) if preview else (1.0 if lesson_taught == "right" else (0.94 if active else stick_opacity))
	var ring_border: Color
	var ring_bg: Color
	var inner_a: float
	var inner_s: float
	var inner_c: Color
	var knob_s: float
	var knob_flat: float
	if preview:
		ring_border = AIM_RING_ACTIVE_BORDER if active else AIM_RING_REST_BORDER
		ring_bg = Color(0.0, 0.0, 0.0, 0.0)
		inner_a = 0.0
		inner_s = 1.0
		inner_c = AIM_INNER_AIM
		knob_s = 1.0
		knob_flat = 0.0
	else:
		var u := 1.0 if (still or _aim_t >= 1.0) else UiScreen.ease_out(_aim_t)
		ring_border = _aim_from_ring_border.lerp(_aim_to_ring_border, u)
		ring_bg = _aim_from_ring_bg.lerp(_aim_to_ring_bg, u)
		inner_a = lerpf(_aim_from_inner_a, _aim_to_inner_a, u)
		inner_s = 1.0 if still else lerpf(_aim_from_inner_s, _aim_to_inner_s, u)
		inner_c = _aim_from_inner_c.lerp(_aim_to_inner_c, u)
		knob_s = 1.0 if still else lerpf(_aim_from_knob_s, _aim_to_knob_s, u)
		knob_flat = lerpf(_aim_from_knob_flat, _aim_to_knob_flat, u)
	# Outer ring fill: radial red tint at rest (55% of farthest-corner = 0.785 * inner_r), flat navy/red while aiming/firing (skin.css:706-786).
	var inner_r := maxf(1.0, r - 3.0 * s)
	if not has_aim:
		_dot(c, inner_r * 0.785, Color(AIM_RED_FACE.r, AIM_RED_FACE.g, AIM_RED_FACE.b, 0.16 * alpha))
		_arc(c, inner_r * 0.8925, inner_r * 0.215, Color(AIM_RED_FACE.r, AIM_RED_FACE.g, AIM_RED_FACE.b, 0.05 * alpha), 72)
	if ring_bg.a > 0.002:
		_dot(c, inner_r, Color(ring_bg.r, ring_bg.g, ring_bg.b, ring_bg.a * alpha))
	# Outer ring ink rims (2 px outside, 2 px inset) and 3 px main border.
	_arc(c, r + 1.0 * s, 2.0 * s, Color(INK, (0.45 if active else 0.35) * alpha), 72)
	_arc(c, r - 4.0 * s, 2.0 * s, Color(INK, (0.30 if active else 0.25) * alpha), 72)
	_arc(c, r - 1.5 * s, 3.0 * s, Color(ring_border.r, ring_border.g, ring_border.b, ring_border.a * alpha), 72)
	# Base ring centre cross: hidden while data-aim is set so it does not double beside the knob.
	if not has_aim:
		_draw_crosshair(c, s, Color(1.0, 1.0, 1.0, 0.7 * alpha))
	# Small inner aiming ring (.joystick.right::before, z-index 1): 37.4% + 2px, 2px white border.
	if inner_a > 0.005:
		var inner_d := (rect.size.x * 0.374 + 2.0 * s) * inner_s
		var inner_bw := 2.0 * s * inner_s
		_arc(c, inner_d / 2.0 - inner_bw / 2.0, inner_bw, Color(inner_c.r, inner_c.g, inner_c.b, inner_c.a * inner_a * alpha), 56)
	# Knob (.joystick-knob.crosshair, z-index 2): 39% of stick, 1.1x while firing, non-overlapping layers.
	var kc := c + (stick.knob as Vector2)
	var ks := s * knob_s
	var rk := rect.size.x * 0.39 * knob_s / 2.0
	var ri := maxf(2.0, rk - 2.0 * ks)
	_draw_crescent(kc + Vector2(0.0, 3.0 * ks), kc, rk, 3.0 * ks, Color(AIM_RED_EDGE, alpha))
	_arc(kc, rk - ks, 2.0 * ks, Color(AIM_RED_EDGE, alpha), 48)
	_draw_crescent(kc, kc - Vector2(0.0, 4.0 * ks), ri, 4.0 * ks, Color(AIM_RED_LIP, alpha))
	_draw_knob_lens(kc, kc - Vector2(0.0, 4.0 * ks), ri, 4.0 * ks, AIM_RED_TOP.lerp(AIM_DANGER, knob_flat), AIM_RED_FACE.lerp(AIM_DANGER, knob_flat), alpha)
	_draw_crosshair(kc, ks, Color(1.0, 1.0, 1.0, alpha))

func _arc(at: Vector2, radius: float, width: float, color: Color, points: int) -> void:
	if radius <= 0.0 or width <= 0.0:
		return
	_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE / ui_scale)
	_ci.draw_arc(at * ui_scale, radius * ui_scale, 0.0, TAU, points, color, width * ui_scale, true)
	_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_crosshair(c: Vector2, scale_px: float, color: Color) -> void:
	var arm := 10.0 * scale_px
	var half := 1.0 * scale_px
	_ci.draw_rect(Rect2(c.x - arm, c.y - half, 2.0 * arm, 2.0 * half), color)
	_ci.draw_rect(Rect2(c.x - half, c.y - arm, 2.0 * half, arm - half), color)
	_ci.draw_rect(Rect2(c.x - half, c.y + half, 2.0 * half, arm - half), color)

func _draw_crescent(c_outer: Vector2, c_inner: Vector2, r: float, d: float, color: Color) -> void:
	if r <= 0.5 or d <= 0.05:
		return
	if _stick_poly.size() != AIM_POLY_STEPS * 2:
		_stick_poly.resize(AIM_POLY_STEPS * 2)
	var a0 := asin(clampf(d / (2.0 * r), 0.0, 0.999))
	var idx := 0
	for i in AIM_POLY_STEPS + 1:
		var a := lerpf(-a0, PI + a0, float(i) / float(AIM_POLY_STEPS))
		_stick_poly[idx] = c_outer + Vector2(cos(a), sin(a)) * r
		idx += 1
	for i in range(AIM_POLY_STEPS - 1, 0, -1):
		var b := lerpf(a0, PI - a0, float(i) / float(AIM_POLY_STEPS))
		_stick_poly[idx] = c_inner + Vector2(cos(b), sin(b)) * r
		idx += 1
	_ci.draw_colored_polygon(_stick_poly, color)

func _draw_knob_lens(c_top: Vector2, c_bot: Vector2, r: float, d: float, top_c: Color, bot_c: Color, alpha: float) -> void:
	if r <= 0.5:
		return
	if _stick_poly.size() != AIM_POLY_STEPS * 2:
		_stick_poly.resize(AIM_POLY_STEPS * 2)
	if _stick_cols.size() != AIM_POLY_STEPS * 2:
		_stick_cols.resize(AIM_POLY_STEPS * 2)
	var a0 := asin(clampf(d / (2.0 * r), 0.0, 0.999))
	var y0 := c_top.y - r
	var span := maxf(1.0, 2.0 * r * 0.65)
	var idx := 0
	for i in AIM_POLY_STEPS + 1:
		var a := lerpf(-PI + a0, -a0, float(i) / float(AIM_POLY_STEPS))
		var p := c_top + Vector2(cos(a), sin(a)) * r
		_stick_poly[idx] = p
		var col := top_c.lerp(bot_c, clampf((p.y - y0) / span, 0.0, 1.0))
		_stick_cols[idx] = Color(col.r, col.g, col.b, alpha)
		idx += 1
	for i in range(1, AIM_POLY_STEPS):
		var b := lerpf(a0, PI - a0, float(i) / float(AIM_POLY_STEPS))
		var p := c_bot + Vector2(cos(b), sin(b)) * r
		_stick_poly[idx] = p
		var col := top_c.lerp(bot_c, clampf((p.y - y0) / span, 0.0, 1.0))
		_stick_cols[idx] = Color(col.r, col.g, col.b, alpha)
		idx += 1
	_ci.draw_polygon(_stick_poly, _stick_cols)

# --- Helpers ----------------------------------------------------------------------------------

## Text in a box: vertically centred, `stroke` px outline in ink, plus a drop of `drop` px.
func _text(font: Font, text: String, box: Rect2, size_px: float, color: Color, align: HorizontalAlignment, stroke := 0, drop := 0.0, ink_alpha := 1.0) -> void:
	# Drawn at the screen's real pixel size (the node is scaled by ui_scale; a font drawn small and
	# scaled up would be blurry).
	var k := ui_scale
	var fs := int(round(size_px * k))
	var ascent := font.get_ascent(fs)
	var descent := font.get_descent(fs)
	var base := Vector2(box.position.x * k, box.position.y * k + (box.size.y * k - (ascent + descent)) / 2.0 + ascent)
	var width := box.size.x * k
	_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE / k)
	if stroke > 0:
		var outline := UiScreen.outline_size(stroke * k)
		if drop > 0.0:
			_ci.draw_string_outline(font, base + Vector2(0, drop * k), text, align, width, fs, outline, Color(INK, ink_alpha))
		_ci.draw_string_outline(font, base, text, align, width, fs, outline, Color(INK, ink_alpha))
	_ci.draw_string(font, base, text, align, width, fs, color)
	_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

static func _rounded_points(r: Rect2, radius: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	radius = minf(radius, minf(r.size.x, r.size.y) / 2.0)
	var corners := [
		[Vector2(r.end.x - radius, r.position.y + radius), -PI / 2.0],
		[Vector2(r.end.x - radius, r.end.y - radius), 0.0],
		[Vector2(r.position.x + radius, r.end.y - radius), PI / 2.0],
		[Vector2(r.position.x + radius, r.position.y + radius), PI],
	]
	for corner in corners:
		for i in 7:
			var a: float = corner[1] + (PI / 2.0) * i / 6.0
			var p: Vector2 = corner[0] + Vector2(cos(a), sin(a)) * radius
			# A side shorter than two radii (a health fill under 10 px) makes neighbouring corners
			# meet: repeated points, which Godot's triangulation refuses ("triangulation failed").
			if pts.is_empty() or pts[pts.size() - 1].distance_to(p) > 0.01:
				pts.append(p)
	if pts.size() > 1 and pts[0].distance_to(pts[pts.size() - 1]) <= 0.01:
		pts.remove_at(pts.size() - 1)
	return pts

func _round_rect(r: Rect2, radius: float, color: Color) -> void:
	_box.bg_color = color
	_box.set_corner_radius_all(int(round(minf(radius, minf(r.size.x, r.size.y) / 2.0) * ui_scale)))
	_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE / ui_scale)
	_ci.draw_style_box(_box, Rect2(r.position * ui_scale, r.size * ui_scale))
	_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## (Both smoothed at the screen's real pixel size, as the text is; this name is the older one.)
func _round_rect_smooth(r: Rect2, radius: float, color: Color) -> void:
	_round_rect(r, radius, color)

## A filled circle, smoothed at the screen's real pixel size.
func _dot(at: Vector2, radius: float, color: Color) -> void:
	_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE / ui_scale)
	_ci.draw_circle(at * ui_scale, radius * ui_scale, color, true, -1.0, true)
	_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _round_rect_gradient(r: Rect2, radius: float, top: Color, bottom: Color) -> void:
	var pts := _rounded_points(r, radius)
	var colors := PackedColorArray()
	for p in pts:
		colors.append(top.lerp(bottom, (p.y - r.position.y) / maxf(r.size.y, 0.001)))
	_ci.draw_polygon(pts, colors)

## The rounded rect cut to the rows y0..y1 (an inset lip or a gloss band).
func _round_rect_band(r: Rect2, radius: float, y0: float, y1: float, color: Color) -> void:
	var out := PackedVector2Array()
	for p in _rounded_points(r, radius):
		var q := Vector2(p.x, clampf(p.y, y0, y1))
		if out.is_empty() or out[out.size() - 1].distance_to(q) > 0.01:
			out.append(q)
	if out.size() > 2 and out[0].distance_to(out[out.size() - 1]) <= 0.01:
		out.remove_at(out.size() - 1)
	if out.size() >= 3:
		_ci.draw_colored_polygon(out, color)
