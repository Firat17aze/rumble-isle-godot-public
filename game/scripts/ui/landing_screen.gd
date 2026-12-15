# The landing screen before the drop (ui/screens/landing.ts + styles/landing.css, solo): "PREPARE TO
# DROP", the countdown, who is ready, the spot's name and READY on the left; the island map on the
# right, tap to set the landing marker. The rules are the live game's (tools/sim/landing.ts through
# SimBridge). Laid out with the live CSS (short landscape phones), its boxes captured from the live
# page (game/ui/landing/*.png, tools/ref/live-shots.mjs LANDING_SPRITES).
class_name LandingScreen
extends UiScreen

## The drop starts: the picked spot ({x, z}) or null.
signal launched(target: Variant)
## Online: the server let this player leave the room (the exit button): back to the lobby.
signal left

const DIR := "res://ui/landing/"
const LAUNCH := 0.52                # LAUNCH_MS
# (the panel's capture is clipped by the screen: 10 x 8 CSS px of room, trimmed to 8 all round)
const PAD := {"panel": 8.0, "info": 12.0, "map-frame": 12.0, "map-under": 24.0, "map-over": 4.0, "confirm": 10.0,
	"confirm-disabled": 10.0, "pin": 12.0, "pin-ready": 12.0, "ring": 6.0, "ring-ready": 6.0, "player": 4.0,
	"player-ready": 4.0, "spot-icon": 6.0, "invalid": 8.0, "exit": 6.0, "seat": 4.0, "seat-you": 6.0,
	"seat-you-ready": 6.0, "seat-player": 4.0, "seat-player-ready": 4.0, "confirm-locked": 10.0}

var sim: SimBridge
var map_texture: Texture2D
var extent := 214.0

var _tex := {}
var _view := {}
var _time := 0.0
var _launch_t := -1.0
var _target: Variant = null
## The marker: where it is drawn (eases 160 ms to a new spot) and when it was placed (pin drop).
var _marker_at := Vector2.ZERO
## Duo and Squad: the teammates' pins (_draw_mates), what they showed last and when that changed.
var _pins: Control
var _over_map: Control
var _mates_key := ""
var _mates_t := 0.0
var _mate_box: StyleBoxFlat
var _marker_from := Vector2.ZERO
var _marker_move_t := 1.0
var _pin_drop_t := 1.0
var _invalid_at := Vector2.ZERO
var _invalid_t := -1.0
var _hint := Words.t("Tap open ground to set your landing")
var _pressing := false

## Online (the server's room, net.ts onlineLanding read each frame): the server's countdown, marker
## and READY; with a seating it is the drop-in lobby (is-drop-in): the clock beside the 8 x 5 seat
## chart and the exit button.
var online := false
var _drop_in := false
## Per seat: {id, arrive (ms: it filled), ready, pop (ms: it turned ready)}.
var _seat_state := {}
var _seats_room := ""
var _full_room := ""
var _ticked := -1
## The forced first match can't be left.
var can_exit := true
var _exit_deadline := INF
var _exit_pressing := false
var _exiting := false
var _nudge_t := -1.0
var r_exit: Rect2
var r_mid: Rect2

# Layout (CSS px), from the live CSS at this screen size.
var r_panel: Rect2
var r_info: Rect2
var r_frame: Rect2
var r_map: Rect2
var r_image: Rect2
var y_title := 0.0
var _title_px := 22.0
var y_subtitle := 0.0
var r_clock: Rect2
var r_players: Rect2
var r_spot: Rect2
var r_confirm: Rect2

## The pictures (~35 MB drawn) are read on another thread while the lobby or the results are up, and let go of after the
## landing: read as START is pressed they were a stop of 50 ms.
static var _asked := false

static func ahead() -> void:
	if _asked:
		return
	_asked = true
	for name in PAD:
		ResourceLoader.load_threaded_request(DIR + name + ".png")

func _ready() -> void:
	for name in PAD:
		_tex[name] = ResourceLoader.load_threaded_get(DIR + name + ".png") if _asked else load(DIR + name + ".png")
	_asked = false
	_pins = _layer(_draw_pins)
	_pins.clip_contents = true
	_over_map = _layer(_draw_over)
	super._ready()
	for arg in DevArgs.list():
		if arg.begins_with("--landing-tap="):
			# Dev: a real tap on the map at (u, v) after half a second, then READY a second later.
			var uv := arg.substr(14).split(",")
			_dev_taps.call_deferred(Vector2(float(uv[0]), float(uv[1])))

## Drawn over this screen by `draw`, redrawn with it.
func _layer(paint: Callable) -> Control:
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.draw.connect(paint)
	add_child(layer)
	return layer

func _dev_taps(uv: Vector2) -> void:
	await get_tree().create_timer(0.5).timeout
	_dev_touch(r_image.position + uv * r_image.size)
	await get_tree().create_timer(1.0).timeout
	_dev_touch(r_confirm.get_center())

func _dev_touch(at_css: Vector2) -> void:
	for pressed in [true, false]:
		var e := InputEventScreenTouch.new()
		e.index = 0
		e.pressed = pressed
		e.position = at_css * ui_scale
		Input.parse_input_event(e)
		await get_tree().process_frame

func open(seed_value: int, island: String, overview: Texture2D) -> void:
	map_texture = overview
	var info: Dictionary = JSON.parse_string(sim.landing_open({"seed": seed_value, "island": island}))
	extent = float(info.get("extent", 214.0))
	_view = JSON.parse_string(sim.landing_tick(0.0))
	queue_redraw()

## The room's landing selection (gameController.openOnlineLanding), its map the room's island.
func open_online(overview: Texture2D) -> void:
	online = true
	map_texture = overview
	_view = sim.online_landing()
	extent = float(_view.get("extent", 214.0))
	_drop_in = bool(_view.get("seating", false))
	_apply_online(true)
	layout()
	queue_redraw()

## Over 430 px tall (Pro Max, tablets) live's phone blocks (landing.css max-height: 430px) don't
## apply: 14 px paddings, 8 px gaps, bigger words and READY.
func _tall() -> bool:
	return size.y > 430.0

func layout() -> void:
	var w := size.x
	var h := size.y
	# .landing-screen padding: max(8, env top) max(10, --safe-right) max(8, env bottom) max(10, --safe-left)
	var pl := maxf(10.0, safe_left)
	var pr := maxf(10.0, safe_right)
	var pt := maxf(8.0, safe_top)
	var pb := maxf(8.0, safe_bottom)
	r_panel = Rect2(pl, pt, w - pl - pr, h - pt - pb)
	# .landing-panel: border 2, padding 10, columns minmax(220px, 1fr) auto, gap 10; the map square.
	var inner := r_panel.grow(-12.0)
	var side := minf(inner.size.y, w * 0.64)
	r_frame = Rect2(inner.end.x - side, inner.position.y, side, side)
	r_info = Rect2(inner.position, Vector2(inner.size.x - side - 10.0, inner.size.y))
	# .landing-map-frame: border 2, padding 8; .landing-map square, border 2.
	r_map = r_frame.grow(-10.0)
	r_image = r_map.grow(-2.0)
	# .landing-info (short screens): border 2, padding 10 10 8, rows title, subtitle, 1fr clock,
	# players, spot line, READY, gap 5.
	var tall := _tall()
	var gap := 8.0 if tall else 5.0
	var top := r_info.position.y + (16.0 if tall else 12.0)
	var bottom := r_info.end.y - (14.0 if tall else 10.0)
	var x0 := r_info.position.x + (16.0 if tall and r_info.size.x > 300.0 else 12.0)
	var cw := r_info.size.x - 2.0 * (x0 - r_info.position.x)
	if h > 520.0 and r_info.size.y > side + 1.0:
		# Tablets: the map frame as tall as the panel, the map in its middle. (Live's column there is
		# wider than its panel and cuts the title and READY off; here they fit it.)
		r_frame = Rect2(inner.end.x - side, inner.position.y, side, inner.size.y)
		r_map = Rect2(r_frame.position.x + 10.0, r_frame.get_center().y - side / 2.0 + 10.0, side - 20.0, side - 20.0)
		r_image = r_map.grow(-2.0)
	var title_size := _title_size(r_info.size.x - 16.0)
	y_title = top
	y_subtitle = top + title_size + gap
	var ready_h := 54.0 if tall else 46.0
	var players_h := 50.0 if tall else 47.0
	var spot_h := 31.7 if tall else 29.5
	r_confirm = Rect2(x0, bottom - ready_h, cw, ready_h)
	r_spot = Rect2(x0, r_confirm.position.y - gap - spot_h, cw, spot_h)
	r_players = Rect2(x0, r_spot.position.y - gap - players_h, cw, players_h)
	var clock_top := y_subtitle + (15.0 if tall else 13.0) + gap
	var clock_bottom := r_players.position.y - gap
	var timer_size := clampf(15.0 * minf(w, h) / 100.0, 54.0, 96.0)
	var clock_h := 4.0 + timer_size + 2.0 + 12.0 + 4.0
	r_clock = Rect2(x0, clock_top + (clock_bottom - clock_top - clock_h) / 2.0, cw, clock_h)
	if _drop_in:
		_layout_drop_in(inner)

## .landing-title's size, no wider than `room`.
func _title_size(room: float) -> float:
	_title_px = clampf(4.2 * minf(size.x, size.y) / 100.0 + 6.0, 22.0, 34.0)
	var wide := text_width(display_font(), Words.t("PREPARE TO DROP"), _title_px, _title_px * 0.02)
	if wide > room:
		_title_px = floorf(_title_px * room / wide)
	return _title_px

## .is-drop-in (short screens): the panel's columns 1.25fr / 1fr, the map square in its frame; the info
## padded 6 8 with 3 px gaps: title, subtitle, the clock beside the seat chart (centred in what is left),
## the spot line (padding 4 8 5) and READY (42 px). Checked against the live layout at 844 x 390.
func _layout_drop_in(inner: Rect2) -> void:
	var info_w := (inner.size.x - 10.0) * 1.25 / 2.25
	r_info = Rect2(inner.position, Vector2(info_w, inner.size.y))
	r_frame = Rect2(inner.position.x + info_w + 10.0, inner.position.y, inner.size.x - info_w - 10.0, inner.size.y)
	var side := minf(r_frame.size.x, r_frame.size.y) - 20.0
	r_map = Rect2(r_frame.get_center() - Vector2(side, side) / 2.0, Vector2(side, side))
	r_image = r_map.grow(-2.0)
	var tall := _tall()
	var gap := 8.0 if tall else 3.0
	var pad_x := 16.0 if tall else 10.0
	var top := r_info.position.y + (16.0 if tall else 8.0)
	var bottom := r_info.end.y - (14.0 if tall else 8.0)
	var x0 := r_info.position.x + pad_x
	var cw := r_info.size.x - 2.0 * pad_x
	var title_size := _title_size(r_info.size.x - 88.0)
	y_title = top
	y_subtitle = top + title_size + gap
	var ready_h := 54.0 if tall else 42.0
	var spot_h := 31.7 if tall else 25.5
	r_confirm = Rect2(x0, bottom - ready_h, cw, ready_h)
	r_spot = Rect2(x0, r_confirm.position.y - gap - spot_h, cw, spot_h)
	var row_top := y_subtitle + (15.0 if tall else 13.0) + gap
	var row_bottom := r_spot.position.y - gap
	# .landing-mid: padding 0 6 and gaps 6 / 14 (phones: none, 4 / 10).
	var mid_h := 205.0 if tall else 195.0
	var mid_pad := 6.0 if tall else 0.0
	var beside := 92.0 + (14.0 if tall else 10.0)
	r_mid = Rect2(x0 + mid_pad, row_top + (row_bottom - row_top - mid_h) / 2.0, cw - 2.0 * mid_pad, mid_h)
	r_clock = Rect2(r_mid.position.x, r_mid.position.y + (mid_h - 72.0) / 2.0, 92.0, 72.0)
	r_players = Rect2(r_mid.position.x + beside, r_mid.position.y, r_mid.size.x - beside, mid_h)
	r_exit = Rect2(r_info.position.x + 6.0, r_info.position.y + 4.0, 34.0, 34.0)

func _process(delta: float) -> void:
	_time += delta
	_marker_move_t = minf(1.0, _marker_move_t + delta / 0.16)
	_pin_drop_t = minf(1.0, _pin_drop_t + delta / 0.26)
	if _invalid_t >= 0.0:
		_invalid_t += delta
		if _invalid_t > 0.7:
			_invalid_t = -1.0
	if _nudge_t >= 0.0:
		_nudge_t += delta
		if _nudge_t > 0.36:
			_nudge_t = -1.0
	if _launch_t >= 0.0:
		_launch_t += delta
		if _launch_t >= LAUNCH:
			set_process(false)
			launched.emit(_target)
			return
	elif online:
		_view = sim.online_landing()
		_apply_online(false)
	elif sim:
		_view = JSON.parse_string(sim.landing_tick(delta))
		if _view.get("done", false):
			_launch()
	queue_redraw()
	_pins.queue_redraw()
	_over_map.queue_redraw()

func _launch() -> void:
	_target = _view.get("target") if online else JSON.parse_string(sim.landing_target())
	_launch_t = 0.0

## Online, each frame: the server's view applied (landing.ts update / drawSeats): the marker when it
## moved, the last five seconds' ticks, seats filling with their sounds, the exit's deadline; the drop
## when the match starts, the lobby when the server let this player go.
var _shown_target: Variant = null
var _said := ""

func _apply_online(first: bool) -> void:
	if _view.get("lost", false):
		# The connection dropped before the drop: the app goes back to the lobby and says so.
		set_process(false)
		launched.emit("lost")
		return
	if _view.get("exited", false):
		set_process(false)
		left.emit()
		return
	if _view.get("started", false):
		_launch()
		return
	var said := "%s|%s|%s|%s" % [_view.get("target"), _view.get("confirmed"), _view.get("locked"), _view.get("confirm")]
	if said != _said:
		_said = said
		printerr("[landing] %d ms: target %s, confirmed %s, locked %s, button %s, %s s left, %s" % [Time.get_ticks_msec(), _view.get("target"), _view.get("confirmed"), _view.get("locked"), _view.get("confirm"), _view.get("timeLeft"), _view.get("count", "")])
	var drop_in := bool(_view.get("seating", false))
	if drop_in != _drop_in:
		_drop_in = drop_in
		layout()
	var t: Variant = _view.get("target")
	if t != null and (_shown_target == null or not is_equal_approx(float(t.x), float(_shown_target.x)) or not is_equal_approx(float(t.z), float(_shown_target.z))):
		_set_marker(_shown_target != null)
	_shown_target = t
	var seconds := int(ceil(maxf(0.0, float(_view.get("timeLeft", 30.0)))))
	if seconds != _ticked:
		if _ticked >= 0 and seconds >= 1 and seconds <= 5:
			sim.ui_sound("countdown", 1.0 if seconds == 1 else 0.0)
		_ticked = seconds
	var now := float(Time.get_ticks_msec())
	_exit_deadline = minf(_exit_deadline, now + maxf(0.0, float(_view.get("timeLeft", 30.0)) - 1.0) * 1000.0)
	if drop_in:
		_update_seats(now, first)

func _update_seats(now: float, first: bool) -> void:
	var seats: Array = _view.get("seats", [])
	var room := str(_view.get("roomId", ""))
	var arriving := _seats_room == room
	var bots := 0
	var occupied := 0
	for seat in seats:
		var key := int(seat.seat)
		var st: Dictionary = _seat_state.get(key, {"id": null, "arrive": -1.0, "ready": false, "pop": -1.0})
		if seat.occupied and st.id != seat.id:
			st.id = seat.id
			st.arrive = now
			st.ready = false
			if seat.human and (arriving or seat.you or seat.teammate):
				sim.ui_sound("join")
				if seat.you or seat.teammate:
					Haptics.tap()
			elif not seat.human and arriving:
				bots += 1
		elif not seat.occupied and st.id != null:
			st.id = null
			st.ready = false
		if seat.ready and not st.ready:
			st.pop = now
		st.ready = bool(seat.ready)
		_seat_state[key] = st
		if seat.occupied:
			occupied += 1
	_seats_room = room
	if bots > 0:
		sim.ui_sound("seat", float(occupied) / maxf(1.0, seats.size()))
	if arriving and seats.size() > 0 and occupied == seats.size() and _full_room != room:
		_full_room = room
		sim.ui_sound("lobby-full")

func _exit_shown() -> bool:
	return can_exit and online and _drop_in and _launch_t < 0.0 and not _exiting and float(Time.get_ticks_msec()) < _exit_deadline

# --- Input --------------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if _launch_t >= 0.0:
		return
	var pressed := false
	var released := false
	var at := Vector2.ZERO
	if event is InputEventScreenTouch:
		pressed = event.pressed
		released = not event.pressed
		at = event.position
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		pressed = event.pressed
		released = not event.pressed
		at = event.position
	else:
		return
	# (gui events arrive in this node's own coordinates: CSS px)
	if online:
		_online_input(pressed, released, at)
		accept_event()
		return
	if pressed and r_image.has_point(at):
		var u := (at.x - r_image.position.x) / r_image.size.x
		var v := (at.y - r_image.position.y) / r_image.size.y
		var world := Vector2((u * 2.0 - 1.0) * extent, (v * 2.0 - 1.0) * extent)
		var result: Dictionary = JSON.parse_string(sim.landing_pick({"x": world.x, "z": world.y}))
		if result.get("invalid", false):
			_invalid_at = Vector2(u, v)
			_invalid_t = 0.0
			_hint = Words.t("Pick clear ground: no roofs, trees or water")
		else:
			var had: bool = _view.get("target") != null
			_view = result
			_set_marker(had)
		accept_event()
	elif pressed and r_confirm.has_point(at) and _view.get("target") != null:
		_pressing = true
		accept_event()
	elif released and _pressing:
		_pressing = false
		if r_confirm.has_point(at):
			_view = JSON.parse_string(sim.landing_confirm())
			if _view.get("done", false):
				_launch()
		accept_event()

func _online_input(pressed: bool, released: bool, at: Vector2) -> void:
	var confirmed: bool = _view.get("confirmed", false)
	var locked: bool = _view.get("locked", false)
	if pressed and _exit_shown() and r_exit.has_point(at):
		_exit_pressing = true
	elif released and _exit_pressing:
		_exit_pressing = false
		if r_exit.has_point(at) and _exit_shown():
			sim.ui_sound("tap")
			if sim.online_landing_exit():
				_exiting = true
	elif pressed and r_image.has_point(at):
		# Locked in: moving it means unlocking first, so point at the button instead.
		if locked:
			_nudge_t = 0.0
			return
		var u := (at.x - r_image.position.x) / r_image.size.x
		var v := (at.y - r_image.position.y) / r_image.size.y
		var result := sim.online_landing_pick({"x": (u * 2.0 - 1.0) * extent, "z": (v * 2.0 - 1.0) * extent})
		if result.get("invalid", false):
			_invalid_at = Vector2(u, v)
			_invalid_t = 0.0
			_hint = Words.t("Pick clear ground: no roofs, trees or water")
		else:
			sim.ui_sound("tap")
	elif pressed and r_confirm.has_point(at) and _view.get("target") != null and (not confirmed or bool(_view.get("canChange", false))):
		_pressing = true
	elif released and _pressing:
		_pressing = false
		if r_confirm.has_point(at):
			sim.online_landing_confirm(locked)

func _set_marker(had: bool) -> void:
	var t: Dictionary = _view.target
	var p := Vector2((float(t.x) + extent) / (2.0 * extent), (float(t.z) + extent) / (2.0 * extent))
	if had:
		_marker_from = _marker_shown()
		_marker_move_t = 0.0
	else:
		_marker_from = p
		_marker_move_t = 1.0
		_pin_drop_t = 0.0
	_marker_at = p
	if not online:
		_hint = Words.t("Tap again to move your marker")

## The marker as drawn (map fractions): left/top ease 160 ms to a new spot.
func _marker_shown() -> Vector2:
	return _marker_from.lerp(_marker_at, ease_out(_marker_move_t))

# --- Drawing ------------------------------------------------------------------------------------

func _draw() -> void:
	_draw_background()
	var launch := clampf(_launch_t / LAUNCH, 0.0, 1.0) if _launch_t >= 0.0 else 0.0
	# Hand-off: the panel fades and grows 4% (420 ms, 120 ms late); the map rushes x3 at the marker.
	var panel_t := ease_css(clampf((_launch_t - 0.12) / 0.42, 0.0, 1.0)) if _launch_t >= 0.0 else 0.0
	var panel_alpha := 1.0 - panel_t
	var grow := 1.0 + 0.04 * panel_t
	var c := r_panel.get_center()
	draw_set_transform(c - c * grow, 0.0, Vector2(grow, grow))
	var m := Color(1, 1, 1, panel_alpha)
	nine(_tex["panel"], r_panel, PAD["panel"], 18.0, 3.0, m)
	nine(_tex["info"], r_info, PAD["info"], 16.0, 3.0, m)
	nine(_tex["map-frame"], r_frame, PAD["map-frame"], 16.0, 3.0, m)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if panel_alpha > 0.0:
		if _drop_in:
			_draw_drop_in(panel_alpha)
		else:
			_draw_info(panel_alpha, grow, c)
	_draw_map(launch)

func _draw_background() -> void:
	# radial-gradient(circle at 30% 20%, rgba(124,200,255,.22), transparent 55%), linear-gradient(#123d73, #0a2448)
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]),
		PackedColorArray([Color("123d73"), Color("123d73"), Color("0a2448"), Color("0a2448")]))
	var at := Vector2(size.x * 0.3, size.y * 0.2)
	var reach := maxf(at.distance_to(size), at.length()) * 0.55
	var steps := 16
	for i in range(steps, 0, -1):
		var f := float(i) / steps
		draw_circle(at, reach * f, Color(124 / 255.0, 200 / 255.0, 1.0, 0.22 / steps * 1.6 * (1.0 - f * 0.9)))

func _draw_info(alpha: float, grow: float, c: Vector2) -> void:
	draw_set_transform(c - c * grow, 0.0, Vector2(grow, grow))
	var font := display_font()
	var cx := r_info.get_center().x
	var w := size.x
	var title_size := _title_px
	var white := Color(1, 1, 1, alpha)
	var ink := Color(INK, alpha)
	# The transform above is reset by text(): the info column is drawn without the launch growth.
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	text(font, Words.t("PREPARE TO DROP"), Rect2(r_info.position.x, y_title, r_info.size.x, title_size), title_size, white, HORIZONTAL_ALIGNMENT_CENTER, 2.0, 2.0, ink, title_size * 0.02)
	# Subtitle and the beckoning arrow, centred together (gap 8).
	var sub := Words.t("Pick your landing spot")
	var ss := 15.0 if _tall() else 13.0   # the subtitle and its arrow (1.35 em wide)
	var ak := ss / 13.0
	var sw := text_width(font, sub, ss)
	var total := sw + 8.0 + 18.0 * ak
	var sx := cx - total / 2.0
	text(font, sub, Rect2(sx, y_subtitle, sw + 4.0, ss), ss, Color(GOLD_TEXT, alpha), HORIZONTAL_ALIGNMENT_LEFT, 1.0, 1.0, ink)
	var beck := fmod(_time, 1.3) / 1.3
	var bo := 0.0
	var bx := -4.0
	var bs := 0.9
	if beck < 0.3:
		var t := ease_in_out(beck / 0.3)
		bo = t
		bx = lerpf(-4.0, 0.0, t)
		bs = lerpf(0.9, 1.0, t)
	elif beck < 0.7:
		var t := ease_in_out((beck - 0.3) / 0.4)
		bo = 1.0
		bx = lerpf(0.0, 5.0, t)
		bs = lerpf(1.0, 1.12, t)
	else:
		var t := ease_in_out((beck - 0.7) / 0.3)
		bo = 1.0 - t
		bx = lerpf(5.0, 9.0, t)
		bs = 1.12
	_draw_arrow(Vector2(sx + sw + 8.0 + 9.0 * ak + bx, y_subtitle + ss / 2.0 + 0.5), ak * bs, bo * alpha)
	# The countdown: gold (red and pulsing in the last five seconds), an 8 px ink stroke under the
	# fill and a soft drop.
	var seconds := int(ceil(maxf(0.0, float(_view.get("timeLeft", 20.0)))))
	var urgent := seconds <= 5
	var timer_size := clampf(15.0 * minf(w, size.y) / 100.0, 54.0, 96.0)
	var timer_box := Rect2(r_clock.position.x, r_clock.position.y + 4.0, r_clock.size.x, timer_size)
	var pulse := 1.0
	if urgent:
		var ph := fmod(_time, 1.0)
		pulse = 1.0 + 0.08 * ease_in_out(ph * 2.0 if ph < 0.5 else 2.0 - ph * 2.0)
	var tc := timer_box.get_center()
	draw_set_transform(tc - tc * pulse, 0.0, Vector2(pulse, pulse))
	_timer_text(font, str(seconds), timer_box, timer_size, Color(Color("ff6b5b") if urgent else GOLD_TEXT, alpha), alpha, pulse, tc)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	text(font, Words.t("SECONDS"), Rect2(r_clock.position.x, timer_box.end.y + 2.0, r_clock.size.x, 12.0), 11.0, Color(1, 1, 1, 0.8 * alpha), HORIZONTAL_ALIGNMENT_CENTER, 1.0, 1.0, Color(INK, 0.8 * alpha), 1.32)
	# Who is ready: you, in a tile filled green once READY; the status pill under it.
	var confirmed: bool = _view.get("confirmed", false)
	sprite(_tex["player-ready" if confirmed else "player"], Vector2(cx, r_players.position.y + (12.0 if _tall() else 10.5)), Vector2(20, 24) if _tall() else Vector2(17, 21), PAD["player"], white)
	var status := Words.t("READY") if confirmed else Words.t("PICK YOUR SPOT")
	var stw := text_width(font, status, 13.0) + 20.0
	var pill := Rect2(cx - stw / 2.0, r_players.end.y - 20.0, stw, 20.0)
	round_rect(pill, 8.0, Color(11 / 255.0, 47 / 255.0, 92 / 255.0, 0.45 * alpha))
	text(font, status, Rect2(pill.position.x, pill.position.y + 3.0, pill.size.x, 13.0), 13.0, white, HORIZONTAL_ALIGNMENT_CENTER, 1.0, 1.0, ink)
	# The spot line: the gold pin and the area's name, centred (gap 8).
	round_rect(r_spot, 11.0, Color(5 / 255.0, 18 / 255.0, 40 / 255.0, 0.45 * alpha))
	round_rect(Rect2(r_spot.position, Vector2(r_spot.size.x, 2.0)).grow_individual(-8.0, 0, -8.0, 0), 1.0, Color(0, 0, 0, 0.2 * alpha))
	var area: String = _view.get("area", Words.t("No landing set"))
	var fs := 17.0 if _tall() else 15.0
	var aw := text_width(font, area, fs)
	var lx := cx - (16.0 + 8.0 + aw) / 2.0
	var line_mid := r_spot.position.y + (15.35 if _tall() else 14.25)
	sprite(_tex["spot-icon"], Vector2(lx + 8.0, line_mid), Vector2(22.6, 22.6), PAD["spot-icon"], white)
	text(font, area, Rect2(lx + 24.0, line_mid - fs * 0.55, aw + 4.0, fs * 1.1), fs, white, HORIZONTAL_ALIGNMENT_LEFT, 1.0, 1.0, ink)
	# READY: green, greyed out until a spot is set; pressed, it sinks 3 px.
	var enabled: bool = _view.get("target") != null and not confirmed
	var press := 3.0 if _pressing else 0.0
	var btn := r_confirm
	btn.position.y += press
	nine(_tex["confirm" if enabled or confirmed else "confirm-disabled"], btn, PAD["confirm"], 13.0, 3.0, white)
	text(font, Words.t("READY"), Rect2(btn.position.x, btn.position.y, btn.size.x, btn.size.y - 4.0), 19.0 if _tall() else 16.0, Color(1, 1, 1, alpha * (1.0 if enabled or confirmed else 0.9)), HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, ink, 0.76 if _tall() else 0.64)

## The drop-in info column (.is-drop-in): the exit, the title and subtitle, the clock (58 px) beside
## PLAYERS n/40 over the 8 x 5 seat chart and its status pill, the spot line, READY / WAITING FOR PLAYERS.
func _draw_drop_in(alpha: float) -> void:
	var font := display_font()
	var cx := r_info.get_center().x
	var title_size := _title_px
	var white := Color(1, 1, 1, alpha)
	var ink := Color(INK, alpha)
	if _exit_shown():
		sprite(_tex["exit"], r_exit.get_center() + Vector2(0, 2.0 if _exit_pressing else 0.0), r_exit.size, PAD["exit"], white)
	text(font, Words.t("PREPARE TO DROP"), Rect2(r_info.position.x, y_title, r_info.size.x, title_size), title_size, white, HORIZONTAL_ALIGNMENT_CENTER, 2.0, 2.0, ink, title_size * 0.02)
	var sub := Words.t("Pick your landing spot")
	var ss := 15.0 if _tall() else 13.0   # the subtitle and its arrow (1.35 em wide)
	var ak := ss / 13.0
	var sw := text_width(font, sub, ss)
	var sx := cx - (sw + 8.0 + 18.0 * ak) / 2.0
	text(font, sub, Rect2(sx, y_subtitle, sw + 4.0, ss), ss, Color(GOLD_TEXT, alpha), HORIZONTAL_ALIGNMENT_LEFT, 1.0, 1.0, ink)
	var beck := fmod(_time, 1.3) / 1.3
	var bo := 0.0
	var bx := -4.0
	var bs := 0.9
	if beck < 0.3:
		var e := ease_in_out(beck / 0.3)
		bo = e
		bx = lerpf(-4.0, 0.0, e)
		bs = lerpf(0.9, 1.0, e)
	elif beck < 0.7:
		var e := ease_in_out((beck - 0.3) / 0.4)
		bo = 1.0
		bx = lerpf(0.0, 5.0, e)
		bs = lerpf(1.0, 1.12, e)
	else:
		var e := ease_in_out((beck - 0.7) / 0.3)
		bo = 1.0 - e
		bx = lerpf(5.0, 9.0, e)
		bs = 1.12
	_draw_arrow(Vector2(sx + sw + 8.0 + 9.0 * ak + bx, y_subtitle + ss / 2.0 + 0.5), ak * bs, bo * alpha)
	# The clock: 58 px, gold (red and pulsing in the last five seconds), SECONDS 2 px under it.
	var seconds := int(ceil(maxf(0.0, float(_view.get("timeLeft", 30.0)))))
	var urgent := seconds <= 5
	var timer_box := Rect2(r_clock.position.x, r_clock.position.y, r_clock.size.x, 58.0)
	var pulse := 1.0
	if urgent:
		var ph := fmod(_time, 1.0)
		pulse = 1.0 + 0.08 * ease_in_out(ph * 2.0 if ph < 0.5 else 2.0 - ph * 2.0)
	var tc := timer_box.get_center()
	_timer_text(font, str(seconds), timer_box, 58.0, Color(Color("ff6b5b") if urgent else GOLD_TEXT, alpha), alpha, pulse, tc)
	text(font, Words.t("SECONDS"), Rect2(r_clock.position.x, r_clock.position.y + 60.0, r_clock.size.x, 12.0), 11.0, Color(1, 1, 1, 0.8 * alpha), HORIZONTAL_ALIGNMENT_CENTER, 1.0, 1.0, Color(INK, 0.8 * alpha), 1.32)
	# PLAYERS and the count (gold, 16 px), centred together (gap 8) over the chart.
	var pcx := r_players.get_center().x
	var count := str(_view.get("count", ""))
	var lw := text_width(font, Words.t("PLAYERS"), 13.0, 0.52)
	var cw := text_width(font, count, 16.0, 0.52)
	var hx := pcx - (lw + 8.0 + cw) / 2.0
	var hy := r_players.position.y
	text(font, Words.t("PLAYERS"), Rect2(hx, hy + 2.0, lw + 4.0, 13.0), 13.0, white, HORIZONTAL_ALIGNMENT_LEFT, 1.0, 1.0, ink, 0.52)
	text(font, count, Rect2(hx + lw + 8.0, hy, cw + 4.0, 16.0), 16.0, Color(GOLD_TEXT, alpha), HORIZONTAL_ALIGNMENT_LEFT, 1.0, 1.0, ink, 0.52)
	# The chart: 8 columns of 20 x 24 seats, gaps 6 / 4, 37 px under the heading's top.
	var seats: Array = _view.get("seats", [])
	var gx := pcx - (8.0 * 20.0 + 7.0 * 6.0) / 2.0
	var gy := hy + (39.0 if _tall() else 37.0)
	var pitch := 29.0 if _tall() else 28.0
	var now := float(Time.get_ticks_msec())
	for i in seats.size():
		var seat: Dictionary = seats[i]
		var cell := Rect2(gx + (i % 8) * 26.0, gy + (i / 8) * pitch, 20.0, 24.0)
		_draw_seat(seat, cell, now, alpha)
	var status := str(_view.get("status", ""))
	var st_px := 13.0 if _tall() else 11.0
	var stw := text_width(font, status, st_px) + 20.0
	var pill := Rect2(pcx - stw / 2.0, r_players.end.y - st_px - 7.0, stw, st_px + 7.0)
	round_rect(pill, 8.0, Color(11 / 255.0, 47 / 255.0, 92 / 255.0, 0.45 * alpha))
	text(font, status, Rect2(pill.position.x, pill.position.y + 3.0, pill.size.x, st_px), st_px, white, HORIZONTAL_ALIGNMENT_CENTER, 1.0, 1.0, ink)
	# The spot line.
	round_rect(r_spot, 11.0, Color(5 / 255.0, 18 / 255.0, 40 / 255.0, 0.45 * alpha))
	round_rect(Rect2(r_spot.position, Vector2(r_spot.size.x, 2.0)).grow_individual(-8.0, 0, -8.0, 0), 1.0, Color(0, 0, 0, 0.2 * alpha))
	var area := str(_view.get("area", Words.t("No landing set")))
	var fs := 17.0 if _tall() else 15.0
	var aw := text_width(font, area, fs)
	var lx := cx - (16.0 + 8.0 + aw) / 2.0
	var line_mid := r_spot.position.y + (15.35 if _tall() else 12.25)
	sprite(_tex["spot-icon"], Vector2(lx + 8.0, line_mid), Vector2(22.6, 22.6), PAD["spot-icon"], white)
	text(font, area, Rect2(lx + 24.0, line_mid - fs * 0.55, aw + 4.0, fs * 1.1), fs, white, HORIZONTAL_ALIGNMENT_LEFT, 1.0, 1.0, ink)
	# READY: green; blue once locked in (a tap unlocks it); greyed out with no spot.
	var confirmed: bool = _view.get("confirmed", false)
	var locked: bool = _view.get("locked", false)
	var has_target: bool = _view.get("target") != null
	var disabled := not has_target or (confirmed and not bool(_view.get("canChange", false)))
	var btn := r_confirm
	btn.position.y += 3.0 if _pressing else 0.0
	if _nudge_t >= 0.0:
		var n := _nudge_t / 0.36
		btn.position.x += lerpf(0.0, -6.0, n / 0.3) if n < 0.3 else (lerpf(-6.0, 5.0, (n - 0.3) / 0.3) if n < 0.6 else lerpf(5.0, 0.0, (n - 0.6) / 0.4))
	var face := "confirm-locked" if locked else ("confirm-disabled" if disabled and not confirmed else "confirm")
	nine(_tex[face], btn, PAD[face], 13.0, 3.0, white)
	text(font, str(_view.get("confirm", Words.t("READY"))), Rect2(btn.position.x, btn.position.y, btn.size.x, btn.size.y - 4.0), 19.0 if _tall() else 16.0, Color(1, 1, 1, alpha * (0.9 if disabled and not confirmed else 1.0)), HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, ink, 0.76 if _tall() else 0.64)

## One seat: dashed while empty; filled, its player drops in (landing-seat-arrive, 560 ms), a puff
## under it (500 ms after 320 ms), YOU over yours (300 ms after 400 ms); turning ready, it pops.
func _draw_seat(seat: Dictionary, cell: Rect2, now: float, alpha: float) -> void:
	if not seat.occupied:
		sprite(_tex["seat"], cell.get_center(), cell.size, PAD["seat"], Color(1, 1, 1, alpha))
		return
	var st: Dictionary = _seat_state.get(int(seat.seat), {})
	var since := (now - float(st.get("arrive", -100000.0))) / 1000.0
	var pop_since := (now - float(st.get("pop", -100000.0))) / 1000.0
	# landing-seat-ready: 350 ms ease-out, x1.3 at 45%.
	var pop := 1.0
	if pop_since >= 0.0 and pop_since < 0.35:
		var q := pop_since / 0.35
		pop = lerpf(1.0, 1.3, ease_out(q / 0.45)) if q < 0.45 else lerpf(1.3, 1.0, ease_out((q - 0.45) / 0.55))
	# landing-seat-arrive (cubic-bezier(.2,.9,.3,1.2) between its keyframes).
	var ty := 0.0
	var sc := Vector2.ONE
	var op := 1.0
	if since < 0.56:
		var p := since / 0.56
		op = clampf(_arrive_curve(p / 0.15), 0.0, 1.0) if p < 0.15 else 1.0
		if p < 0.62:
			var e := _arrive_curve(p / 0.62)
			ty = lerpf(-120.0, 2.0, e)
			sc = Vector2.ONE.lerp(Vector2(1.16, 0.8), e)
		elif p < 0.8:
			var e := _arrive_curve((p - 0.62) / 0.18)
			ty = lerpf(2.0, -3.0, e)
			sc = Vector2(1.16, 0.8).lerp(Vector2(0.96, 1.06), e)
		else:
			var e := _arrive_curve((p - 0.8) / 0.2)
			ty = lerpf(-3.0, 0.0, e)
			sc = Vector2(0.96, 1.06).lerp(Vector2.ONE, e)
	var c := cell.get_center()
	# The puff (fill both: small and showing from the arrival until it plays out).
	var puff_t := clampf((since - 0.32) / 0.5, 0.0, 1.0)
	if puff_t < 1.0:
		var pe := ease_css(puff_t)
		var ps := lerpf(0.3, 1.4, pe)
		var pa := lerpf(0.9, 0.0, pe) * 0.55 * alpha
		var pc := Vector2(c.x, cell.end.y + 3.0 - 4.0)
		ci.draw_set_transform_matrix(base_xf * Transform2D(0.0, Vector2(15.0 * ps, 4.0 * ps), 0.0, pc))
		ci.draw_circle(Vector2.ZERO, 1.0, Color(1, 1, 1, pa))
		ci.draw_set_transform_matrix(base_xf)
	var name := ("seat-you-ready" if seat.ready else "seat-you") if seat.you else ("seat-player-ready" if seat.ready else "seat-player")
	# (the seat pops about its centre; the player inside it drops and squashes about its own)
	var full := (cell.size + Vector2(PAD[name], PAD[name]) * 2.0) * sc * pop
	ci.draw_set_transform_matrix(base_xf * Transform2D(0.0, c + Vector2(0, ty * pop)))
	ci.draw_texture_rect(_tex[name], Rect2(-full / 2.0, full), false, Color(1, 1, 1, op * alpha))
	ci.draw_set_transform_matrix(base_xf)
	if seat.you:
		var ya := clampf((since - 0.4) / 0.3, 0.0, 1.0)
		if ya > 0.0:
			var font := display_font()
			text(font, Words.t("YOU"), Rect2(cell.position.x - 10.0, cell.position.y - 15.0, cell.size.x + 20.0, 9.0), 9.0, Color(GOLD_TEXT, ya * alpha), HORIZONTAL_ALIGNMENT_CENTER, 1.0, 1.0, Color(INK, ya * alpha))

static func _arrive_curve(t: float) -> float:
	return bezier(clampf(t, 0.0, 1.0), 0.2, 0.9, 0.3, 1.2)

## .landing-timer: -webkit-text-stroke 8px ink under the fill (4 px shows), text-shadow 0 5px rgba(ink, .55).
func _timer_text(font: Font, s: String, box: Rect2, size_px: float, color: Color, alpha: float, pulse: float, center: Vector2) -> void:
	var k := ui_scale
	var fs := int(round(size_px * k))
	var ascent := font.get_ascent(fs)
	var descent := font.get_descent(fs)
	var base := Vector2(box.position.x * k, box.position.y * k + (box.size.y * k - (ascent + descent)) / 2.0 + ascent)
	var width := box.size.x * k
	# Scaled about the clock's centre, in real pixels.
	draw_set_transform(center - center * pulse, 0.0, Vector2(pulse, pulse) / k)
	draw_string(font, base + Vector2(0, 5.0 * k), s, HORIZONTAL_ALIGNMENT_CENTER, width, fs, Color(INK, 0.55 * alpha))
	draw_string_outline(font, base, s, HORIZONTAL_ALIGNMENT_CENTER, width, fs, outline_size(4.0 * k), Color(INK, alpha))
	draw_string(font, base, s, HORIZONTAL_ALIGNMENT_CENTER, width, fs, color)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_map(launch: float) -> void:
	# The hand-off: the map scales x3 about the marker (520 ms, cubic-bezier(.55,0,.75,.4)) and fades
	# (420 ms after 100 ms).
	var zoom := 1.0
	var alpha := 1.0
	var origin := r_map.get_center()
	if _launch_t >= 0.0:
		zoom = 1.0 + 2.0 * bezier(clampf(_launch_t / 0.52, 0.0, 1.0), 0.55, 0.0, 0.75, 0.4)
		alpha = 1.0 - ease_css(clampf((_launch_t - 0.1) / 0.42, 0.0, 1.0))
		if _view.get("target") != null:
			var p := _marker_shown()
			origin = r_map.position + p * r_map.size
	draw_set_transform(origin - origin * zoom, 0.0, Vector2(zoom, zoom))
	var m := Color(1, 1, 1, alpha)
	nine(_tex["map-under"], r_map, PAD["map-under"], 12.0, 3.0, m)
	if map_texture:
		draw_texture_rect(map_texture, r_image, false, m)
	nine(_tex["map-over"], r_map, PAD["map-over"], 12.0, 3.0, m)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# What stands on the map goes with it, cut off at its edge (.landing-map overflow: hidden).
	var at := origin + (r_image.position - origin) * zoom
	_pins.position = at
	_pins.size = r_image.size
	_pins.scale = Vector2(zoom, zoom)
	_pins.modulate.a = alpha

## On the map: the teammates' pins, then your own marker and the red cross of a refused tap.
func _draw_pins() -> void:
	ci = _pins
	set_xf(Transform2D(0.0, -r_image.position))
	_draw_mates()
	# The marker: a pulsing ring on the spot and the pin, tip on it; green once READY.
	if _view.get("target") != null:
		var confirmed: bool = _view.get("confirmed", false)
		var at := r_image.position + _marker_shown() * r_image.size
		var ring_t := fmod(_time, 1.1) / 1.1
		var ring_e := ease_out(ring_t)
		sprite(_tex["ring-ready" if confirmed else "ring"], at, Vector2(32, 32), PAD["ring"], Color(1, 1, 1, (1.0 - ring_e)), lerpf(0.45, 1.35, ring_e))
		var drop := bezier(_pin_drop_t, 0.3, 1.6, 0.6, 1.0)
		var pin_scale := lerpf(0.6, 1.0, drop)
		var pin_at := at + Vector2(0, -26.0 - 14.0 * (1.0 - drop))
		sprite(_tex["pin-ready" if confirmed else "pin"], pin_at, Vector2(39.6, 39.6), PAD["pin"], Color.WHITE, pin_scale)
	if _invalid_t >= 0.0:
		var t := _invalid_t / 0.7
		var s := 1.0
		var dx := 0.0
		if t < 0.2:
			s = lerpf(0.5, 1.15, t / 0.2)
			dx = lerpf(0.0, -3.0, t / 0.2)
		elif t < 0.35:
			s = lerpf(1.15, 1.0, (t - 0.2) / 0.15)
			dx = lerpf(-3.0, 3.0, (t - 0.2) / 0.15)
		elif t < 0.5:
			dx = lerpf(3.0, 0.0, (t - 0.35) / 0.15)
		var a := 1.0 - t
		sprite(_tex["invalid"], r_image.position + _invalid_at * r_image.size + Vector2(dx, 0), Vector2(26, 26), PAD["invalid"], Color(1, 1, 1, a), s)
	set_xf(Transform2D.IDENTITY)
	ci = self

## .landing-mate: a pin in the team's colour with their name over it, its white dot a tick once they are
## ready. Any change draws them anew (replaceChildren), so each drops in again.
func _draw_mates() -> void:
	var mates: Array = _view.get("mates", [])
	if mates.is_empty():
		_mates_key = ""
		return
	var key := JSON.stringify(mates)
	if key != _mates_key:
		_mates_key = key
		_mates_t = _time
	var team := Color(str(_view.get("team", "#2185d0")))
	var drop := bezier(clampf((_time - _mates_t) / 0.26, 0.0, 1.0), 0.3, 1.6, 0.6, 1.0)
	var font := display_font()
	if _mate_box == null:
		_mate_box = StyleBoxFlat.new()
		_mate_box.set_border_width_all(2)
		_mate_box.border_color = INK
		_mate_box.set_corner_radius_all(11)
		_mate_box.corner_radius_bottom_left = 4
		_mate_box.anti_aliasing_size = 0.5
	_mate_box.bg_color = team
	for mate in mates:
		var at := r_image.position + Vector2((float(mate.target.x) + extent) / (2.0 * extent), (float(mate.target.z) + extent) / (2.0 * extent)) * r_image.size
		var label := fit_text(font, str(mate.name), 11.0, 96.0 - 18.0)
		var w := minf(96.0, text_width(font, label, 11.0) + 18.0)
		var pill := Rect2(at.x - w / 2.0, at.y - 52.0, w, 20.0)
		# (Live cuts the name off at the map's edge. Here it stays whole: under the spot, or moved in.)
		if pill.position.y < r_image.position.y + 2.0:
			pill.position.y = at.y + 5.0
		pill.position.x = clampf(pill.position.x, r_image.position.x + 2.0, r_image.end.x - w - 2.0)
		round_rect(pill, 10.0, INK)
		round_rect(pill.grow(-2.0), 8.0, team)
		text(font, label, Rect2(pill.position.x, pill.position.y + 4.0, w, 11.0), 11.0, Color.WHITE)
		var k := lerpf(0.6, 1.0, drop)
		ci.draw_set_transform_matrix(base_xf * Transform2D(-PI / 4.0, Vector2(k, k), 0.0, at + Vector2(0, -20.0 - 14.0 * (1.0 - drop))))
		ci.draw_style_box(_mate_box, Rect2(-11, -11, 22, 22))
		if mate.confirmed:
			ci.draw_rect(Rect2(-5, -4, 2.5, 5), Color.WHITE)
			ci.draw_rect(Rect2(-5, -1.5, 9, 2.5), Color.WHITE)
		else:
			ci.draw_circle(Vector2.ZERO, 3.5, Color.WHITE, true, -1.0, true)
		ci.draw_set_transform_matrix(base_xf)

## Over the map and its pins: the hint, and the white of the drop.
func _draw_over() -> void:
	ci = _over_map
	set_xf(Transform2D.IDENTITY)
	if _launch_t < 0.0 and not _drop_in:
		# The hint pill, bottom-centre of the map frame (14 px up), padding 4 12 6, 14 px type.
		var font := display_font()
		var confirmed2: bool = _view.get("confirmed", false)
		var hint := str(_view.get("hint", _hint)) if online and _invalid_t < 0.0 else (Words.t("Ready. Tap to move it until the drop") if confirmed2 else _hint)
		var hw := text_width(font, hint, 14.0) + 24.0
		var pill := Rect2(r_frame.get_center().x - hw / 2.0, r_frame.end.y - 2.0 - 14.0 - 26.0, hw, 26.0)
		# (A long language's pill ends at the frame: the map clips it.)
		round_rect(pill.intersection(r_frame), 10.0 if hw < r_frame.size.x else 0.0, Color(10 / 255.0, 25 / 255.0, 50 / 255.0, 0.55))
		text(font, hint, Rect2(pill.position.x, pill.position.y + 4.0, pill.size.x, 16.0), 14.0, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 1.0, 1.0)
	if _launch_t >= 0.0:
		_draw_white(clampf((_launch_t - 0.12) / 0.4, 0.0, 1.0))
	ci = self

## .landing-subtitle__arrow: an 18 x 10 gold arrow (its clip-path) with a 1 px ink drop under it.
func _draw_arrow(c: Vector2, k: float, a: float) -> void:
	if a <= 0.0:
		return
	for part in [[1.0, INK], [0.0, GOLD_TEXT]]:
		var pts := PackedVector2Array()
		for p in [Vector2(0, 0.35), Vector2(0.6, 0.35), Vector2(0.6, 0), Vector2(1, 0.5), Vector2(0.6, 1), Vector2(0.6, 0.65), Vector2(0, 0.65)]:
			pts.append(c + ((p - Vector2(0.5, 0.5)) * Vector2(18, 10) + Vector2(0, part[0])) * k)
		draw_colored_polygon(pts, Color(part[1], a))
		pts.append(pts[0])
		draw_polyline(pts, Color(part[1], a), 0.5, true)

## .landing-screen::after: radial-gradient(#fff 0, #fff 0.2 H, #e6f2fd 1.44 H), fading in (400 ms ease-in).
var _white: GradientTexture2D

func _draw_white(t: float) -> void:
	if _white == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.2 / 1.44, 1.0])
		g.colors = PackedColorArray([Color.WHITE, Color.WHITE, Color("e6f2fd")])
		_white = GradientTexture2D.new()
		_white.gradient = g
		_white.fill = GradientTexture2D.FILL_RADIAL
		_white.fill_from = Vector2(0.5, 0.5)
		_white.fill_to = Vector2(0.5 + 1.44 * size.y / size.x, 0.5)
		_white.width = 128
		_white.height = 64
	ci.draw_texture_rect(_white, Rect2(Vector2.ZERO, size), false, Color(1, 1, 1, ease_in(t)))
