# "NEW FRIEND: You and NAME are now friends!" (live ui/components/friendCelebration.ts, friend-celebration.css): a
# banner that drops in at the top of the lobby, between the profile and the settings button, when a friend's link
# makes two players friends; the same one in its own colour when they were friends already, when the link is the
# player's own, and when it doesn't work. It goes back up after 3.5 s, on a tap (a friendship opens Friends on that
# friend) or a swipe up. Several wait their turn. What it says: tools/sim/friends.ts banner().
class_name FriendBanner
extends Control

## A tap on a friendship: that friend's id ("" when the list doesn't say).
signal open_friend(id: String)

const SHOW := 3.5
const OUT := 0.25
const GAP := 0.2
const SWIPE := 18.0
const INK := Color("363c40")
const LOOKS := {"friends": ["6bbf59", "2f9a3e"], "already": ["2f85fd", "1f6fe0"], "self": ["28b9f7", "6b7378"], "problem": ["f2545b", "6b7378"]}
## The bits thrown from the icon: where each lands, its turn, colour, round or not.
const BITS := [[-26, -20, -40, "ffcc36", false], [-8, -30, 0, "2f85fd", true], [14, -28, 35, "f2545b", false], [30, -12, 0, "ffcc36", true],
	[32, 12, 60, "2f85fd", false], [-30, 10, 0, "f2545b", true]]

var screen: UiScreen
var left := 0.0
var right := 0.0
var top := 0.0
var _queue: Array = []
var _view := {}
var _t := 0.0
var _going := -1.0         # seconds since it started back up
var _wait := 0.0
var _bold: FontFile
var _name: NameText
var _over: Control         # the stripe, over the words
var _r := Rect2(0, 0, 300, 60)
var _drag := -1.0
var _up := 0.0
var _plate := StyleBoxFlat.new()
var _tex := {}

func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_plate.bg_color = Color.WHITE
	_plate.border_color = INK
	_plate.set_border_width_all(3)
	_plate.border_width_bottom = 5
	_name = NameText.new()
	add_child(_name)
	_over = Control.new()
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_over.draw.connect(_draw_stripe)
	add_child(_over)

## Up now (the wallet makes room).
func showing() -> bool:
	return visible and _going < 0.0

func show_banner(view: Dictionary) -> void:
	_queue.append(view)

func _still() -> bool:
	return bool(GameSettings.get_value("reducedMotion"))

func _process(delta: float) -> void:
	var d := minf(delta, 0.04)
	if not visible:
		_wait -= d
		if _queue.is_empty() or _wait > 0.0:
			return
		_view = _queue.pop_front()
		_t = 0.0
		_going = -1.0
		visible = true
		screen.sim.ui_sound(str(_view.sound))
	else:
		_t += d
		if _going < 0.0 and _t >= SHOW:
			_going = 0.0
		elif _going >= 0.0:
			_going += d
			if _going >= OUT:
				visible = false
				_wait = GAP
				return
	_move()
	queue_redraw()
	_over.queue_redraw()

func close() -> void:
	if showing():
		_going = 0.0

static func _key(u: float, keys: Array, x1: float, y1: float, x2: float, y2: float) -> float:
	for i in keys.size() - 1:
		if u <= keys[i + 1][0]:
			return lerpf(keys[i][1], keys[i + 1][1], UiScreen.bezier(clampf((u - keys[i][0]) / (keys[i + 1][0] - keys[i][0]), 0.0, 1.0), x1, y1, x2, y2))
	return keys[-1][1]

## Where it stands in its drop, and its fade. (Drawn there, not moved there: with its own position above the screen's
## top edge, even by 2 px, the plate went missing while the name, a node of its own, stayed. Godot 4.7.2.)
func _move() -> void:
	# In: from above the top edge, a little too far, back (350 ms). Out: up past the edge (250 ms).
	var y := 0.0
	var a := 1.0
	if _going >= 0.0:
		var e := UiScreen.bezier(_going / OUT, 0.5, 0.0, 0.75, 0.4)
		y = -1.5 * _r.size.y * e
		a = 1.0 - e
	elif _t < 0.35:
		var u := _t / 0.35
		y = _key(u, [[0.0, -1.5 * _r.size.y], [0.65, 6.0], [1.0, 0.0]], 0.25, 1.4, 0.5, 1.0)
		a = clampf(_key(u, [[0.0, 0.0], [0.2, 1.0], [1.0, 1.0]], 0.25, 1.4, 0.5, 1.0), 0.0, 1.0)
	_up = 0.0 if _still() else y
	modulate.a = a

func _draw() -> void:
	if _view.is_empty():
		return
	var s := screen
	var kept := s.ci
	s.ci = self
	var small := s.size.y <= 400.0
	var still := _still()
	var kind := str(_view.kind)
	var look: Array = LOOKS[kind]
	var pad := 5.0 if small else 7.0
	var tile := 38.0 if small else 44.0
	var gap := 10.0 if small else 12.0
	var fs := 15.0 if small else 17.0
	var ls := 11.0 if small else 12.0
	var end := 14.0 if small else 18.0
	var room := s.size.x - left - right - 6.0 - pad - tile - gap - end
	# The line: words and the name, one line where it fits, two at most.
	var parts: Array = []
	for i in 3:
		if i == 1:
			if str(_view.words[1]) != "":
				parts.append([str(_view.words[1]), true])
			continue
		var bit := str(_view.words[i])
		if bit != "":
			parts.append([bit, false])
	var total := 0.0
	for p in parts:
		total += s.text_width(_bold, p[0], fs)
	var runs: Array = []      # [words, is the name, x, line]
	var lines := 1
	var wide := total
	if total <= room:
		var x := 0.0
		for p in parts:
			runs.append([p[0], p[1], x, 0])
			x += s.text_width(_bold, p[0], fs)
	else:
		var x := 0.0
		wide = 0.0
		for p in parts:
			var tokens: PackedStringArray = [p[0]] if p[1] else p[0].split(" ", false)
			for token in tokens:
				var w := s.text_width(_bold, token, fs)
				if x > 0.0 and x + w > room and lines < 2:
					x = 0.0
					lines = 2
				runs.append([token, p[1], x, lines - 1])
				wide = maxf(wide, x + w)
				x += w + s.text_width(_bold, " ", fs)
		wide = minf(wide, room)
	var words_w := maxf(wide, s.text_width(_bold, str(_view.label), ls, 0.06 * ls))
	var words_h := ls * 1.1 + 1.0 + fs * 1.2 * lines
	var h := maxf(tile, words_h) + 2.0 * pad + 6.0
	var w := words_w + pad + tile + gap + end + 6.0
	_r = Rect2(left + (s.size.x - left - right - w) / 2.0, top, w, h)
	var rad := 14.0 if small else 16.0
	var base := Transform2D(0.0, Vector2(0.0, _up))
	s.set_xf(base)
	# (The plate, its edge and its drop in one box: nothing shows through while it fades.)
	_plate.set_corner_radius_all(int(rad))
	draw_style_box(_plate, Rect2(_r.position, _r.size + Vector2(0, 2)))
	# The icon pops a beat later and nudges once while the banner is up.
	var c := _r.position + Vector2(3.0 + pad + tile / 2.0, h / 2.0)
	var pop := 1.0
	var pop_a := 1.0
	var turn := 0.0
	if not still:
		var u := clampf((_t - 0.2) / 0.32, 0.0, 1.0)
		pop = _key(u, [[0.0, 0.4], [0.6, 1.18], [1.0, 1.0]], 0.3, 1.8, 0.5, 1.0)
		pop_a = clampf(_key(u, [[0.0, 0.0], [0.35, 1.0], [1.0, 1.0]], 0.3, 1.8, 0.5, 1.0), 0.0, 1.0)
		if _t > 1.7 and _t < 2.22:
			turn = _key((_t - 1.7) / 0.52, [[0.0, 0.0], [0.25, -10.0], [0.6, 8.0], [1.0, 0.0]], 0.42, 0.0, 0.58, 1.0)
	var xf := base * Transform2D(deg_to_rad(turn), Vector2(pop, pop), 0.0, c)
	s.set_xf(xf)
	var box := Rect2(-tile / 2.0, -tile / 2.0, tile, tile)
	var tr := 10.0 if small else 12.0
	s.round_rect(box, tr, Color(INK, pop_a))
	s.round_rect(box.grow(-2.0), tr - 2.0, Color(Color(look[0]), pop_a))
	var path := "res://ui/friends/banner-%s.svg" % kind
	if not _tex.has(path):
		_tex[path] = load(path)
	var glyph := 28.0 if small else 32.0
	draw_texture_rect(_tex[path], Rect2(-glyph / 2.0, -glyph / 2.0, glyph, glyph), false, Color(1, 1, 1, pop_a))
	if kind == "friends" and not still and _t > 0.26 and _t < 0.88:
		var u := (_t - 0.26) / 0.62
		var e := UiScreen.bezier(u, 0.2, 0.7, 0.4, 1.0)
		var fade := 1.0 if u < 0.7 else 1.0 - UiScreen.bezier((u - 0.7) / 0.3, 0.2, 0.7, 0.4, 1.0)
		for b in BITS:
			s.set_xf(xf * Transform2D(deg_to_rad(b[2] * e), Vector2.ONE * lerpf(0.4, 1.0, e), 0.0, Vector2(b[0], b[1]) * e))
			var bs := Vector2(7, 7) if b[4] else Vector2(8, 5)
			var br := Rect2(-bs / 2.0, bs)
			s.round_rect(br, 3.5 if b[4] else 2.0, Color(INK, fade))
			s.round_rect(br.grow(-1.0), 2.5 if b[4] else 1.0, Color(Color(b[3]), fade))
	s.set_xf(base)
	# The words slide in just after.
	var lx := _r.position.x + 3.0 + pad + tile + gap
	var ly := c.y - words_h / 2.0
	var e1 := 1.0 if still else UiScreen.ease_out(clampf((_t - 0.26) / 0.26, 0.0, 1.0))
	var e2 := 1.0 if still else UiScreen.ease_out(clampf((_t - 0.32) / 0.26, 0.0, 1.0))
	s.text(_bold, str(_view.label), Rect2(lx + 10.0 * (1.0 - e1), ly, words_w + 10.0, ls * 1.1), ls, Color(Color(look[1]), e1), HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, Color.TRANSPARENT, 0.06 * ls)
	ly += ls * 1.1 + 1.0
	_name.visible = false
	for run in runs:
		var at := Rect2(lx + float(run[2]) + 10.0 * (1.0 - e2), ly + int(run[3]) * fs * 1.2, room, fs * 1.2)
		if run[1] and _going < 0.0:
			_name.visible = true
			_name.modulate.a = e2
			_name.set_name_text(_bold, run[0], Rect2(at.position + Vector2(0.0, _up), at.size), fs, Color(look[1]), _view.get("colors"), s.ui_scale)
		else:
			s.text(_bold, run[0], at, fs, Color(_name_end() if run[1] else INK, e2), HORIZONTAL_ALIGNMENT_LEFT)
	s.ci = kept

## The name's colour on its way out, when it is drawn with the words (a node of its own above the top edge isn't drawn).
func _name_end() -> Color:
	var colors: Variant = _view.get("colors")
	return Color(str(colors.from)).lerp(Color(str(colors.to)), 0.5) if colors is Dictionary else Color(LOOKS[str(_view.kind)][1])

## A flat light stripe crosses the plate once (cut by its shape).
func _draw_stripe() -> void:
	if _still() or _t < 0.9 or _t > 1.6:
		return
	var x := _r.position.x + 3.0 + lerpf(-60.0, 560.0, UiScreen.ease_in_out((_t - 0.9) / 0.7))
	var lean := tan(deg_to_rad(20.0)) * (_r.size.y + 14.0) / 2.0
	var inner := _r.grow(-3.0)
	var stripe := PackedVector2Array([Vector2(x + lean, inner.position.y - 10.0), Vector2(x + 26.0 + lean, inner.position.y - 10.0), Vector2(x + 26.0 - lean, inner.end.y + 10.0), Vector2(x - lean, inner.end.y + 10.0)])
	var plate := PackedVector2Array()
	for k in [[Vector2(11, 11), PI], [Vector2(inner.size.x - 11, 11), PI * 1.5], [inner.size - Vector2(11, 11), 0.0], [Vector2(11, inner.size.y - 11), PI / 2.0]]:
		for i in 5:
			plate.append(inner.position + (k[0] as Vector2) + Vector2.from_angle(float(k[1]) + PI / 2.0 * i / 4.0) * 11.0)
	for part in Geometry2D.intersect_polygons(stripe, plate):
		if part.size() >= 3 and not Geometry2D.triangulate_polygon(part).is_empty():
			_over.draw_colored_polygon(part, Color(1, 1, 1, 0.7))

## A press on the banner (the lobby's _gui_input asks first). True when taken.
func press(p: Vector2, down: bool) -> bool:
	if not showing():
		_drag = -1.0
		return false
	if down:
		if not _r.has_point(p):
			return false
		_drag = p.y
		return true
	if _drag < 0.0:
		return false
	_drag = -1.0
	close()
	var kind := str(_view.kind)
	if kind == "friends" or kind == "already":
		open_friend.emit(str(_view.friend))
	return true

## The finger moves: up far enough sends it away.
func drag(p: Vector2) -> void:
	if _drag >= 0.0 and p.y - _drag < -SWIPE:
		_drag = -1.0
		close()
