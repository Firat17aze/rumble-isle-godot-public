# The in-match lesson on screen (live ui/screens/tutorial.ts TutorialController, tutorial.css): one short line on
# the thing it is about, a ghost finger on the real control, which pulses, a marker in the world, six dots, a word
# that pops over the hero for each goal met, and the flat blue that sweeps in at the end. What happens is
# tools/sim/lesson.ts; `model` is its lessonModel. The marker is drawn by `world`, a layer under the HUD.
class_name LessonView
extends UiScreen

## Skip (a replay), or the lesson is over: the last cover is on screen.
signal done(skipped: bool)

const TUT := Color("20272b")
const YELLOW := Color("ffcc36")
const GREEN := Color("5cc416")
const RED := Color("ff4b3a")
const BLUE := Color("2f85fd")
const MEASURE := 0.5
const GHOST_IDLE := 1.6
const COVER := 0.32
const FINALE := 2.2
const DOTS_TOP := 10.0
const CENTER := HORIZONTAL_ALIGNMENT_CENTER

var model := {}
var hud: MatchHud
var camera: MatchCamera
var player := Vector3.ZERO
## Under the HUD: the marker on the ground.
var world: Control
var ended := false

var _bold: FontFile
var _hand: Texture2D
var _arrow: Texture2D
var _now := 0.0
var _serial := -1
var _since := 0.0          # seconds in this phase (the model's, run on between frames)
var _used_at := -99.0
var _ghost_at := -1.0      # when the finger last came up (its loop starts then)
var _bumps := 0
var _bump_at := -99.0
var _tail_up := false
var _cover_at := -1.0
var _skip := Rect2()
var _skip_down := false
var _quiet := false
## Each dot: width, the width it left from, when, and when it was done.
var _dots: Array = []
var _leave_at := -1.0

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_hand = load("res://ui/lesson/hand.svg")
	_arrow = load("res://ui/lesson/arrow.svg")
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	super._ready()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	world = Control.new()
	world.mouse_filter = Control.MOUSE_FILTER_IGNORE
	world.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	world.draw.connect(_draw_world)

func _still() -> bool:
	return bool(GameSettings.get_value("reducedMotion"))

func set_model(m: Dictionary) -> void:
	model = m
	if int(m.serial) != _serial:
		_serial = int(m.serial)
		_since = float(m.since) / 1000.0
		_used_at = -99.0
		_ghost_at = -1.0
		_tail_up = false
		if m.phase == "done" and not ended:
			ended = true
			done.emit(false)
	if int(m.bumps) != _bumps:
		_bumps = int(m.bumps)
		_bump_at = _now

func on_screen(at: Vector3) -> Variant:
	if camera.is_position_behind(at):
		return null
	return camera.unproject_position(at) / ui_scale

func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_process_body(delta)
	if (Time.get_ticks_usec() - t0) > 25000:
		Lap.reset()
		Lap._last = t0
		Lap.mark("lesson _process")

func _process_body(delta: float) -> void:
	_now += delta
	_since += delta
	if world:
		world.scale = scale
		world.size = size
		world.queue_redraw()
	if model.is_empty():
		return
	if _leave_at >= 0.0:
		modulate.a = 1.0 - ease_out(clampf((_now - _leave_at) / 0.26, 0.0, 1.0))
	if model.step == "move" and hud.move_used() or model.step == "shoot" and hud.aim_used():
		_used_at = _now
	_quiet = model.step == "emote" and hud.emote_menu_open()
	if model.phase == "finale" and _cover_at < 0.0 and _since >= FINALE - COVER:
		_cover_at = _now
	queue_redraw()

func fade_out() -> void:
	_leave_at = _now

# --- The marker in the world ----------------------------------------------------------------------------

## Where the marker is drawn: {at, off, turn}, or {} for none.
func _marker() -> Dictionary:
	if model.is_empty() or _cover_at >= 0.0 or model.get("target") == null:
		return {}
	var p: Variant = on_screen(Vector3(float(model.target[0]), 0.0, float(model.target[1])))
	if p == null:
		return {}
	var s: Vector2 = p
	if s.x >= 30.0 and s.x <= size.x - 30.0 and s.y >= 40.0 and s.y <= size.y - 30.0:
		return {"at": s, "off": false, "turn": 0.0}
	# Off screen: an arrow at the edge, clear of the top bar and the health bar.
	var lo := Vector2(56.0 + safe_left, 64.0)
	var hi := Vector2(size.x - 56.0 - safe_right, size.y - 84.0)
	var c := (lo + hi) / 2.0
	var d := s - c
	var k := minf((c.x - lo.x) / maxf(0.001, absf(d.x)), (c.y - lo.y) / maxf(0.001, absf(d.y)))
	return {"at": c + d * k, "off": true, "turn": deg_to_rad(roundf(rad_to_deg(atan2(d.y, d.x)) - 90.0))}

## A wave 0 -> 1 -> 0 every `period` s, each half eased (a CSS loop with one keyframe at 50%).
func _wave(period: float, t := -1.0) -> float:
	if _still():
		return 0.0
	var u := fmod((_since if t < 0.0 else t) / period, 1.0)
	return ease_in_out(u * 2.0) if u < 0.5 else 1.0 - ease_in_out(u * 2.0 - 1.0)

func _draw_world() -> void:
	var m := _marker()
	if m.is_empty():
		return
	ci = world
	var at: Vector2 = m.at
	var shoot: bool = model.step == "shoot"
	if not m.off:
		var k := 1.0 + 0.16 * _wave(1.1)
		var box := Vector2(60, 30) if shoot else Vector2(72, 34)
		var c := at + (Vector2(0, -9) if shoot else Vector2.ZERO)
		_ellipse(c, (box / 2.0 + Vector2.ONE) * k, 2.0 * k, TUT)
		_ellipse(c, (box / 2.0 - Vector2.ONE * 2.0) * k, 4.0 * k, RED if shoot else YELLOW)
		if not shoot:
			world.draw_texture_rect(_arrow, Rect2(at + Vector2(-16, -60.0 + 9.0 * _wave(0.9)), Vector2(32, 32)), false)
	else:
		world.draw_set_transform(at, float(m.turn), Vector2.ONE)
		world.draw_texture_rect(_arrow, Rect2(-16, -16, 32, 32), false)
		world.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	ci = self

func _ellipse(c: Vector2, r: Vector2, width: float, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in 65:
		var a := TAU * i / 64.0
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	ci.draw_polyline(pts, color, width, true)

# --- Over the HUD ----------------------------------------------------------------------------------------

func _draw() -> void:
	if model.is_empty():
		return
	ci = self
	set_xf(Transform2D.IDENTITY)
	var me: Variant = on_screen(player)
	if _cover_at >= 0.0:
		var t := _now - _cover_at
		var up := bezier(clampf(t / 0.3, 0.0, 1.0), 0.3, 0.9, 0.3, 1.0)
		draw_rect(Rect2(0.0, size.y * (1.0 - up), size.x, size.y), Color(BLUE, clampf(t / 0.12, 0.0, 1.0)))
	else:
		var dots_top := _dots_top()
		if model.phase == "step" and not _quiet:
			_draw_control(me)
		_draw_dots(dots_top)
		if model.phase == "step" and not _quiet:
			_draw_prompt(me, dots_top)
	if str(model.word) != "":
		_draw_stamp(me)
	_draw_skip()

## The control being taught, where the player has it: {box, gesture}.
func _control() -> Rect2:
	match str(model.step):
		"move":
			return hud.layout.left_stick
		"shoot":
			return hud.layout.right_stick
		"emote":
			return hud.layout.emote
	return Rect2()

func _ring_on() -> bool:
	return model.hud in ["storm", "emote", "finale"]

## The controls on screen the dots and the line keep clear of.
func _controls() -> Array:
	var out: Array = []
	for piece in [["left", hud.layout.left_stick], ["right", hud.layout.right_stick], ["emote", hud.layout.emote], ["reload", hud.layout.reload]]:
		if hud.lesson_shows(piece[0]):
			out.append(piece[1])
	return out

func _draw_control(me: Variant) -> void:
	var box := _control()
	if not box.has_area():
		return
	var side := maxf(box.size.x, box.size.y)
	var c := box.get_center()
	# The pulse: two yellow ripples leaving the control.
	for i in 2:
		var a := 1.0
		var k := 1.0
		var t := _since - 0.65 * i
		if t >= 0.0 and not _still():
			var u := bezier(fmod(t / 1.3, 1.0), 0.2, 0.6, 0.4, 1.0)
			a = 1.0 - u
			k = lerpf(0.92, 1.5, u)
		draw_arc(c, (side / 2.0 - 1.5) * k, 0.0, TAU, 64, Color(YELLOW, a), 3.0 * k, true)
		draw_arc(c, (side / 2.0 + 0.5) * k, 0.0, TAU, 64, Color(TUT, a), k, true)
	if _now - _used_at <= GHOST_IDLE:
		_ghost_at = -1.0
		return
	if _ghost_at < 0.0:
		_ghost_at = _now
	var go := Vector2(0.7, -0.7)
	if me != null and model.target != null:
		var t: Variant = on_screen(Vector3(float(model.target[0]), 0.0, float(model.target[1])))
		if t != null and ((t as Vector2) - (me as Vector2)).length() > 8.0:
			go = ((t as Vector2) - (me as Vector2)).normalized()
	# tutorial.ts placeControl: as far as that stick's own knob goes (aim passes its firing ring).
	var throw_ratio := MatchHud.AIM_STICK_THROW if str(model.step) == "shoot" else MatchHud.MOVE_STICK_THROW
	go = (go * side * throw_ratio).round()
	var lift := Vector2(6, 12)
	if model.gesture == "tap":
		var w := _tap_wave()
		_draw_hand(c, lift * (1.0 - w), lerpf(1.0, 0.86, w), 1.0)
		return
	if _still():
		_draw_hand(c, Vector2.ZERO, 1.0, 1.0)
		return
	var u := fmod((_now - _ghost_at) / 1.7, 1.0)
	var knob_a := _keys(u, [[0.0, 0.0], [0.08, 0.0], [0.18, 0.9], [0.78, 0.9], [0.92, 0.0], [1.0, 0.0]])
	var along := _keys(u, [[0.0, 0.0], [0.18, 0.0], [0.58, 1.0], [1.0, 1.0]])
	if knob_a > 0.0:
		draw_circle(c + go * along, 21.0, Color(TUT, knob_a), true, -1.0, true)
		draw_circle(c + go * along, 19.0, Color(1, 1, 1, knob_a), true, -1.0, true)
	var off := lift * (1.0 - _keys(u, [[0.0, 0.0], [0.1, 0.0], [0.18, 1.0], [1.0, 1.0]])) + go * along + lift * _keys(u, [[0.0, 0.0], [0.78, 0.0], [0.92, 1.0], [1.0, 1.0]])
	_draw_hand(c, off, _keys(u, [[0.0, 1.0], [0.18, 0.9], [0.78, 0.9], [0.92, 1.0], [1.0, 1.0]]), _keys(u, [[0.0, 0.0], [0.1, 1.0], [0.78, 1.0], [0.92, 0.0], [1.0, 0.0]]))

func _tap_wave() -> float:
	if _still():
		return 1.0
	var u := fmod((_now - _ghost_at) / 1.1, 1.0)
	return ease_in_out(u / 0.45) if u < 0.45 else 1.0 - ease_in_out((u - 0.45) / 0.55)

## A value through CSS keyframes [[share, value], ...], each stretch eased in and out.
func _keys(u: float, keys: Array) -> float:
	for i in keys.size() - 1:
		if u <= float(keys[i + 1][0]):
			var span := float(keys[i + 1][0]) - float(keys[i][0])
			return lerpf(float(keys[i][1]), float(keys[i + 1][1]), ease_in_out(clampf((u - float(keys[i][0])) / maxf(span, 0.0001), 0.0, 1.0)))
	return float(keys[-1][1])

func _draw_hand(c: Vector2, off: Vector2, k: float, a: float) -> void:
	# The hand's box is 38 x 46 at (-10, 2); it grows and shrinks about its fingertip.
	draw_texture_rect(_hand, Rect2(c + off + Vector2(0, 2) + Vector2(-10.0, 0.2) * k, Vector2(38.0, 45.6) * k), false, Color(1, 1, 1, a))

# --- The dots ---

func _dots_top() -> float:
	var top := hud.layout.ring.end.y + 6.0 if _ring_on() else DOTS_TOP
	var half := 92.0 / 2.0 + 6.0
	for i in 4:
		var blocked := false
		for b: Rect2 in _controls():
			if b.end.x > size.x / 2.0 - half and b.position.x < size.x / 2.0 + half and b.end.y > top - 4.0 and b.position.y < top + 13.0:
				top = b.end.y + 6.0
				blocked = true
				break
		if not blocked:
			break
	return top

func _draw_dots(top: float) -> void:
	var n := int(model.steps)
	var finished := n if model.phase in ["finale", "done"] else int(model.index) + (1 if model.phase == "beat" else 0)
	while _dots.size() < n:
		_dots.append({"to": 9.0, "from": 9.0, "at": -99.0, "done": -99.0, "was": ""})
	var wide := 0.0
	var widths: Array = []
	for i in n:
		var d: Dictionary = _dots[i]
		var state := "done" if i < finished else ("now" if i == int(model.index) and model.phase == "step" else "next")
		var to := 22.0 if state == "now" else 9.0
		if state != d.was:
			if state == "done" and d.was != "":
				d.done = _now
			d.was = state
		if to != float(d.to):
			d.from = _dot_width(d)
			d.to = to
			d.at = _now
		widths.append(_dot_width(d))
		wide += widths[-1]
	var x := size.x / 2.0 - (wide + 5.0 * (n - 1)) / 2.0
	for i in n:
		var w: float = widths[i]
		var k := _pop(_now - float(_dots[i].done), 0.38)
		var c := Vector2(x + w / 2.0, top + 4.5)
		var color := GREEN if _dots[i].was == "done" else (YELLOW if _dots[i].was == "now" else Color.WHITE)
		_pill(Rect2(c - Vector2(w, 9.0) * k / 2.0, Vector2(w, 9.0) * k), 4.5 * k, TUT)
		_pill(Rect2(c - Vector2(w - 4.0, 5.0) * k / 2.0, Vector2(w - 4.0, 5.0) * k), 2.5 * k, color)
		x += w + 5.0

func _dot_width(d: Dictionary) -> float:
	if _still():
		return float(d.to)
	return lerpf(float(d.from), float(d.to), bezier(clampf((_now - float(d.at)) / 0.26, 0.0, 1.0), 0.3, 1.4, 0.5, 1.0))

## tut-dot-pop: from 0.4 past full size (1.5) and back.
func _pop(t: float, length: float) -> float:
	var u := t / length
	if u >= 1.0 or u < 0.0 or _still():
		return 1.0
	if u < 0.55:
		return lerpf(0.4, 1.5, bezier(u / 0.55, 0.3, 1.8, 0.5, 1.0))
	return lerpf(1.5, 1.0, bezier((u - 0.55) / 0.45, 0.3, 1.8, 0.5, 1.0))

## A small rounded box of any radius (round_rect keeps whole radii only).
func _pill(r: Rect2, rad: float, color: Color) -> void:
	var pts := PackedVector2Array()
	var q := minf(rad, minf(r.size.x, r.size.y) / 2.0)
	for c in [[r.position + Vector2(q, q), PI], [Vector2(r.end.x - q, r.position.y + q), PI * 1.5], [r.end - Vector2(q, q), 0.0], [Vector2(r.position.x + q, r.end.y - q), PI / 2.0]]:
		for i in 7:
			var at: float = float(c[1]) + PI / 2.0 * i / 6.0
			var p: Vector2 = (c[0] as Vector2) + Vector2(cos(at), sin(at)) * q
			if pts.is_empty() or not pts[-1].is_equal_approx(p):
				pts.append(p)
	if pts.size() > 2 and pts[0].is_equal_approx(pts[-1]):
		pts.remove_at(pts.size() - 1)
	ci.draw_colored_polygon(pts, color)
	pts.append(pts[0])
	ci.draw_polyline(pts, color, 0.5 / ui_scale, true)

# --- The one line ---

func _prompt_px() -> float:
	return 14.0 if size.y <= 400.0 else 15.0

func _draw_prompt(me: Variant, dots_top: float) -> void:
	var px := _prompt_px()
	var room := minf(280.0, size.x * 0.46)
	var count := str(model.count)
	var count_w := maxf(34.0, text_width(_bold, count, 13.0) + 18.0) if count != "" else 0.0
	var lines := wrap_text(_bold, str(model.text), px, room - 28.0 - (count_w + 7.0 if count != "" else 0.0))
	var tw := 0.0
	for l in lines:
		tw = maxf(tw, text_width(_bold, l, px))
	if lines.size() > 1:
		# As CSS lays it out: a broken line leaves the bubble at its full width.
		tw = room - 28.0 - (count_w + 7.0 if count != "" else 0.0)
	var lh := px * 1.15
	var w := tw + 28.0 + (count_w + 7.0 if count != "" else 0.0)
	var h := maxf(lines.size() * lh, 21.0 if count != "" else 0.0) + 17.0
	var health_top := hud.layout.health.position.y
	var x := size.x / 2.0
	var y := 0.0
	var tail := "down"
	# Nothing goes over the top bar, nor over the zone ring and the dots under it.
	var top := hud.layout.ring.end.y + 24.0 if _ring_on() else 52.0
	var m := _marker()
	if model.anchor == "control":
		var box := _control()
		x = box.get_center().x
		y = box.position.y - 12.0 - h
		if y < top:
			y = box.end.y + 12.0
			tail = "up"
	elif not m.is_empty():
		# Over the marker; else under it; else beside it: the first that is on screen and clear of the hero and controls.
		var at: Vector2 = m.at
		var hero := Rect2()
		if me != null:
			hero = Rect2((me as Vector2) - Vector2(22, 64), Vector2(44, 76))
		var spots := [
			[at.x, at.y - (30.0 if m.off else 70.0) - h, "down"],
			[at.x, at.y + (30.0 if m.off else 26.0), "up"],
			[at.x + 44.0 + w / 2.0, at.y - 30.0 - h / 2.0, "none"],
			[at.x - 44.0 - w / 2.0, at.y - 30.0 - h / 2.0, "none"],
		]
		var fits := func(spot: Array, avoid: Array) -> bool:
			var box := Rect2(spot[0] - w / 2.0, spot[1], w, h)
			if box.position.y < top or box.end.y > health_top - 6.0 or box.position.x < safe_left + 8.0 or box.end.x > size.x - safe_right - 8.0:
				return false
			return not avoid.any(func(o: Rect2) -> bool: return o.has_area() and o.intersects(box))
		var pick: Array = []
		for avoid: Array in [_controls() + [hero], [hero]]:
			for spot: Array in spots:
				if pick.is_empty() and fits.call(spot, avoid):
					pick = spot
		if pick.is_empty():
			pick = spots[0] if spots[0][1] >= top else spots[1]
		x = pick[0]
		y = pick[1]
		tail = pick[2]
	else:
		y = health_top - 10.0 - h
		tail = "none"
	# Under its anchor near the top, it also keeps clear of the dots.
	if tail == "up" and absf(x - size.x / 2.0) < 54.0 + w / 2.0 and y < dots_top + 17.0 and y + h > dots_top - 4.0:
		y = dots_top + 17.0
	var clamped := minf(maxf(x, safe_left + 8.0 + w / 2.0), size.x - safe_right - 8.0 - w / 2.0)
	var shift := roundf(maxf(-w / 2.0 + 16.0, minf(w / 2.0 - 16.0, x - clamped)))
	var r := Rect2(roundf(clamped - w / 2.0), roundf(maxf(8.0, y)), w, h)
	var k := 1.0
	var a := 1.0
	var bob := 0.0
	if not _still():
		var u := clampf(_since / 0.3, 0.0, 1.0)
		var e := bezier(u, 0.3, 1.5, 0.5, 1.0)
		k = lerpf(0.6, 1.0, e)
		a = clampf(e, 0.0, 1.0)
		bob = -3.0 * _wave(1.8, maxf(0.0, _since - 0.3))
	var origin := Vector2(r.get_center().x, r.position.y if tail == "up" else r.end.y)
	set_xf(Transform2D(0.0, Vector2(k, k), 0.0, origin - origin * k + Vector2(0, bob)))
	_tag(r, a)
	var tx := r.get_center().x + shift
	if tail == "down":
		_tri(Vector2(tx, r.end.y - 2.0), 9.0, 10.0, Color(TUT, a))
		_tri(Vector2(tx, r.end.y - 3.0), 6.0, 7.0, Color(1, 1, 1, a))
	elif tail == "up":
		_tri(Vector2(tx, r.position.y + 2.0), 9.0, -10.0, Color(TUT, a))
		_tri(Vector2(tx, r.position.y + 3.0), 6.0, -7.0, Color(1, 1, 1, a))
	var mid := r.position.y + 8.0 + (h - 17.0) / 2.0
	for i in lines.size():
		text(_bold, lines[i], Rect2(r.position.x + 14.0, mid - lines.size() * lh / 2.0 + i * lh, tw, lh), px, Color(TUT, a), CENTER)
	if count != "":
		var c := Vector2(r.end.x - 14.0 - count_w / 2.0, mid)
		var ck := _pop(_now - _bump_at, 0.3)
		var xf := base_xf
		set_xf(xf * Transform2D(0.0, Vector2(ck, ck), 0.0, c - c * ck))
		var b := Rect2(c - Vector2(count_w, 21.0) / 2.0, Vector2(count_w, 21.0))
		_pill(b, 10.5, Color(TUT, a))
		_pill(b.grow(-2.0), 8.5, Color(YELLOW, a))
		text(_bold, count, b, 13.0, Color(TUT, a), CENTER)
	set_xf(Transform2D.IDENTITY)

## The white tag: an ink edge, rounded, with a flat 2 px drop.
func _tag(r: Rect2, a: float, radius := 12.0) -> void:
	_pill(Rect2(r.position + Vector2(0, 2), r.size), radius, Color(TUT, a))
	_pill(r, radius, Color(TUT, a))
	_pill(r.grow(-2.0), radius - 2.0, Color(1, 1, 1, a))

func _tri(at: Vector2, half: float, tall: float, color: Color) -> void:
	ci.draw_colored_polygon(PackedVector2Array([at + Vector2(-half, 0), at + Vector2(half, 0), at + Vector2(0, tall)]), color)

# --- The stamp ---

func _draw_stamp(me: Variant) -> void:
	var kind := str(model.phase)
	var px := 34.0 if size.y <= 400.0 else 40.0
	if kind == "intro":
		px = clampf(size.y * 0.09, 30.0, 46.0)
	elif kind != "beat":
		px = clampf(size.y * 0.11, 40.0, 58.0)
	var word := str(model.word)
	var line := str(model.line)
	var at := Vector2(size.x / 2.0, 0.0)
	if kind == "beat" and me != null:
		at = ((me as Vector2) + Vector2(0, -86)).round()
	else:
		var room := hud.layout.health.position.y - (10.0 if line == "" else 56.0)
		at.y = roundf(maxf(size.y * 0.4, minf(room, ((me as Vector2).y if me != null else size.y / 2.0) + 92.0)))
	var t := _since
	if not _still():
		# Eight rays leave it.
		var u := clampf((t - 0.08) / 0.52, 0.0, 1.0)
		var e := bezier(u, 0.2, 0.7, 0.3, 1.0)
		var fade := 1.0 if u < 0.6 else 1.0 - bezier((u - 0.6) / 0.4, 0.2, 0.7, 0.3, 1.0)
		if fade > 0.01:
			for i in 8:
				var c := at + Vector2(0, -20)
				set_xf(Transform2D(PI / 4.0 * i, c) * Transform2D(0.0, Vector2(1.0, lerpf(0.4, 1.0, e)), 0.0, Vector2(0.0, lerpf(-22.0, -96.0 if line != "" else -62.0, e))))
				_pill(Rect2(-2.5, -7, 5, 14), 2.5, Color(TUT, fade))
				_pill(Rect2(-1.5, -6, 3, 12), 1.5, Color(YELLOW, fade))
	var k := 1.0
	var a := 1.0
	var turn := -3.0
	var lift := 0.0
	if not _still():
		var u := clampf(t / (0.42 if kind == "beat" else 0.46), 0.0, 1.0)
		var f := func(v: float) -> float: return bezier(clampf(v, 0.0, 1.0), 0.3, 1.6, 0.5, 1.0)
		if u < 0.55:
			var e: float = f.call(u / 0.55)
			k = lerpf(0.3, 1.18, e)
			a = clampf(e, 0.0, 1.0)
			turn = lerpf(-14.0, 4.0, e)
		else:
			k = lerpf(1.18, 0.95, f.call((u - 0.55) / 0.2)) if u < 0.75 else lerpf(0.95, 1.0, f.call((u - 0.75) / 0.25))
			turn = lerpf(4.0, -3.0, f.call((u - 0.55) / 0.45))
	if kind == "beat":
		var out := ease_in(clampf((t - 0.64) / 0.26, 0.0, 1.0)) if not _still() else 0.0
		a *= 1.0 - out
		lift = -18.0 * out
	var lines := wrap_text(display_font(), word, px, minf(560.0, size.x * 0.84))
	var h := px * lines.size()
	var pivot := Vector2(at.x, at.y - h * 0.2)
	set_xf(Transform2D(deg_to_rad(turn), Vector2(k, k), 0.0, pivot + Vector2(0, lift)) * Transform2D(0.0, -pivot))
	for i in lines.size():
		text(display_font(), lines[i], Rect2(at.x - 300.0, at.y - h + i * px, 600.0, px), px, Color(YELLOW, a), CENTER, 2.0, 2.0, Color(TUT, a))
	set_xf(Transform2D.IDENTITY)
	if line == "":
		return
	var lpx := 15.0
	var w := text_width(_bold, line, lpx) + 32.0
	var r := Rect2(at.x - w / 2.0, at.y + 14.0, w, lpx * 1.15 + 17.0)
	var e := bezier(clampf((t - 0.22) / 0.32, 0.0, 1.0), 0.3, 1.5, 0.5, 1.0) if not _still() else 1.0
	var s := lerpf(0.6, 1.0, e)
	var la := clampf(e, 0.0, 1.0)
	set_xf(Transform2D(0.0, Vector2(s, s), 0.0, r.get_center() * (1.0 - s)))
	_tag(r, la)
	text(_bold, line, Rect2(r.position + Vector2(0, 8), Vector2(w, lpx * 1.15)), lpx, Color(TUT, la), CENTER)
	set_xf(Transform2D.IDENTITY)

# --- Skip (a replay) ---

func _draw_skip() -> void:
	_skip = Rect2()
	if str(model.skip) == "" or _cover_at >= 0.0:
		return
	var gear := hud.gear_rect()
	var w := maxf(56.0, text_width(_bold, str(model.skip), 14.0) + 28.0)
	_skip = Rect2(roundf(gear.end.x + 8.0), roundf(gear.get_center().y - 18.0), w, 36.0)
	var r := _skip
	if _skip_down:
		r.position.y += 2.0
		_pill(r, 10.0, TUT)
		_pill(r.grow(-2.0), 8.0, Color.WHITE)
	else:
		_tag(r, 1.0, 10.0)
	text(_bold, str(model.skip), r, 14.0, TUT, CENTER)

func _input(event: InputEvent) -> void:
	if not _skip.has_area() or ended or hud.blocked:
		return
	var touch := event is InputEventScreenTouch
	if not (touch or event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION):
		return
	var on := _skip.grow(4.0).has_point(event.position / ui_scale)
	if event.pressed:
		if on:
			_skip_down = true
			get_viewport().set_input_as_handled()
	elif _skip_down:
		_skip_down = false
		if on:
			skip()

func skip() -> void:
	if not ended:
		ended = true
		done.emit(true)
