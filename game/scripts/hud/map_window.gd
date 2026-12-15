# The full map (ui/hud/mapWindow.ts, map-hud.css): tapping the minimap (or holding the Mark button)
# opens the whole island in the middle of the screen; the match keeps running and the sticks stay
# usable around it. A tap on it marks the spot (or takes your mark off), REMOVE MARK takes it off, the
# close button or the minimap again shuts it.
class_name MapWindow
extends Control

## "remove" or {x, z, radius} for the sim (tools/sim/marks.ts marksPress).
signal pressed(text: String)

const INK := Color("0f2140")
const CLOSE := 36.0

var map: MinimapView
var open := false
var model := {}

var _time := 0.0
var _opened_at := -1.0
var _mine_at := -1.0
var _top: Control
var _pill: Control   # REMOVE MARK
var _down := ""
var _unpin := {}   # colour -> texture

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	map = MinimapView.new()
	map.follow = false
	map.pin_scale = 1.7
	map.clip_contents = true
	add_child(map)
	_top = Control.new()
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.draw.connect(_draw_top)
	add_child(_top)
	_pill = Control.new()
	_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pill.draw.connect(_draw_pill)
	add_child(_pill)

## In the middle of a screen of `screen` CSS px: min(84 % of its height, 70 % of its width, 520).
func place(screen: Vector2) -> void:
	var side := minf(minf(screen.y * 0.84, screen.x * 0.7), 520.0)
	size = Vector2(side, side)
	position = (screen - size) / 2.0
	pivot_offset = size * Vector2(0.9, 0.1)
	map.position = Vector2(3, 3)
	map.size = size - Vector2(6, 6)
	_top.size = size

func toggle() -> void:
	if open:
		shut()
		return
	open = true
	visible = true
	_opened_at = _time
	_mine_at = -1.0

func shut() -> void:
	open = false
	visible = false
	_down = ""

func _mine() -> bool:
	return bool(model.get("canMark", false)) and str(model.get("markColor", "")) != ""

func _process(delta: float) -> void:
	_time += delta
	if not open:
		return
	var still := bool(GameSettings.get_value("reducedMotion"))
	var t := 1.0 if still else UiScreen.bezier((_time - _opened_at) / 0.18, 0.2, 0.8, 0.3, 1.0)
	modulate.a = clampf(t, 0.0, 1.0)
	scale = Vector2.ONE * lerpf(0.86, 1.0, t)
	if _mine():
		if _mine_at < 0.0:
			_mine_at = _time
	else:
		_mine_at = -1.0
	_top.queue_redraw()
	_pill.visible = _mine()
	if _pill.visible:
		# map-remove-in: 200 ms, from 70 % and clear.
		var r := _remove_rect()
		var u := 1.0 if still else UiScreen.bezier((_time - _mine_at) / 0.2, 0.2, 0.8, 0.3, 1.3)
		_pill.position = r.position
		_pill.size = r.size
		_pill.pivot_offset = r.size / 2.0
		_pill.scale = Vector2.ONE * lerpf(0.7, 1.0, u)
		_pill.modulate.a = clampf(u, 0.0, 1.0)
		_pill.queue_redraw()

func _close_rect() -> Rect2:
	return Rect2(size.x - 3.0 - 8.0 - CLOSE, 3.0 + 8.0, CLOSE, CLOSE)

func _remove_rect() -> Rect2:
	var w := 2.0 + 10.0 + 18.0 + 6.0 + MinimapView.label_width(_words("remove"), 13.0) + 14.0 + 2.0
	return Rect2((size.x - w) / 2.0, size.y - 3.0 - 10.0 - 36.0, w, 36.0)

func _words(key: String) -> String:
	return str((model.get("mapText", {}) as Dictionary).get(key, ""))

## A press at `p` (HUD CSS px). True when it was the window's (it never starts a stick or a shot).
func press(p: Vector2) -> bool:
	if not open or not Rect2(position, size).has_point(p):
		return false
	var at := p - position
	if _close_rect().has_point(at):
		shut()
	elif _mine() and _remove_rect().has_point(at):
		_down = "remove"
		pressed.emit("remove")
	else:
		var spot := map.point_at(at - map.position)
		var tap := float((model.get("mapText", {}) as Dictionary).get("tap", 22.0))
		pressed.emit(JSON.stringify({"x": spot.point.x, "z": spot.point.y, "radius": float(spot.per_px) * tap}))
	return true

func release() -> void:
	_down = ""

func _box(ci: CanvasItem, r: Rect2, radius: float, fill: Color, edge := 0.0) -> void:
	var b := StyleBoxFlat.new()
	b.bg_color = fill
	b.border_color = INK
	b.set_border_width_all(int(edge))
	b.set_corner_radius_all(int(radius))
	b.corner_detail = 12
	b.anti_aliasing_size = 0.5
	ci.draw_style_box(b, r)

func _draw() -> void:
	_box(self, Rect2(Vector2.ZERO, size), 16.0, INK)

func _draw_top() -> void:
	var close := _close_rect()
	_top.draw_circle(close.get_center(), CLOSE / 2.0, INK, true, -1.0, true)
	_top.draw_circle(close.get_center(), CLOSE / 2.0 - 2.0, Color.WHITE, true, -1.0, true)
	var arm := 6.0 * 18.0 / 24.0
	var width := 3.2 * 18.0 / 24.0
	for d in [Vector2(arm, arm), Vector2(arm, -arm)]:
		_top.draw_line(close.get_center() - d, close.get_center() + d, INK, width, true)
		for end in [-d, d]:
			_top.draw_circle(close.get_center() + end, width / 2.0, INK, true, -1.0, true)
	if not bool(model.get("canMark", false)) or _mine():
		return
	var hint := _words("hint")
	var w := minf(MinimapView.label_width(hint, 12.0) + 20.0, size.x - 6.0 - 70.0)
	var r := Rect2(13.0, 13.0, w, 25.2)
	_box(_top, r, 13.0, Color(22 / 255.0, 27 / 255.0, 31 / 255.0, 0.72))
	MinimapView.label(_top, hint, Rect2(r.position + Vector2(10, 0), Vector2(w, r.size.y)), 12.0, Color.WHITE)

func _draw_pill() -> void:
	_box(_pill, Rect2(Vector2.ZERO, _pill.size), 18.0, Color("e3e6e8") if _down == "remove" else Color.WHITE, 2.0)
	var icon := _unpin_icon(str(model.get("markColor", "#2185d0")))
	if icon:
		_pill.draw_texture_rect(icon, Rect2(12, 9, 18, 18), false)
	MinimapView.label(_pill, _words("remove"), Rect2(36, 0, _pill.size.x, _pill.size.y), 13.0, INK)

## mapWindow.ts UNPIN_ICON: a pin struck through, in the mark's colour.
func _unpin_icon(color: String) -> Texture2D:
	if _unpin.has(color):
		return _unpin[color]
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path d="M12 22s-6.5-6.2-6.5-11.5a6.5 6.5 0 0 1 13 0C18.5 15.8 12 22 12 22z" fill="C"/><circle cx="12" cy="10.5" r="2.4" fill="#fff"/><path d="M4 4l16 16" stroke="#fff" stroke-width="4.4" stroke-linecap="round"/><path d="M4 4l16 16" stroke="C" stroke-width="2.2" stroke-linecap="round"/></svg>'.replace('"C"', '"%s"' % color)
	var image := Image.new()
	var tex: Texture2D = null
	if image.load_svg_from_string(svg, 3.0) == OK:
		tex = ImageTexture.create_from_image(image)
	_unpin[color] = tex
	return tex
