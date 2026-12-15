# The loading screen (live ui/components/loadingScreen.ts, loading-screen.css): island banners fading one into
# the next, a green tag, a heading, a loading bar and a fact that changes every few seconds. It covers the way
# in after picking a name, "Finding players" before the forced first match, "Match found" and the way back to
# the lobby. Its words come from tools/sim/firstLaunch.ts loadingView.
class_name LoadingScreen
extends UiScreen

## A sound to play ("banner", "match-found").
signal sound(name: String)
## Gone (faded out, or replaced by nothing).
signal gone

const FADE := 0.32
const BANNER := 2.0
const LINE := 2.6
const PAPER := Color("363c40")
const GRASS := Color("6bbf59")
const ORANGE := Color("d9622b")
const GOLD := Color("ffb000")

var view := {}
var _bold: FontFile
var _t := 0.0
var _left := 0
## The two banners: {tex, on, from (opacity it left from), at (when it last changed)}.
var _layers: Array = [{"tex": null, "on": true, "from": 1.0, "at": -99.0}, {"tex": null, "on": false, "from": 0.0, "at": -99.0}]
var _next_banner := 1
var _banner_at := 0.0
var _next_line := 1
var _line := ""
var _line_to := ""
var _line_at := 0.0
var _swap_at := -99.0
var _done_at := -1.0
var _done_from := 0.0
var _leave_at := -1.0
var _asked := false
## How many times show_view was called: a finish for a view since replaced does nothing.
var token := 0

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	super._ready()

func _still() -> bool:
	return bool(GameSettings.get_value("reducedMotion"))

## Shows `v`, or swaps to it when already up.
func show_view(v: Dictionary) -> int:
	var fresh := view.is_empty() or _leave_at >= 0.0
	view = v
	token += 1
	_asked = false
	_done_at = -1.0
	_leave_at = -1.0
	_next_banner = 1
	_next_line = 1
	_banner_at = _t + BANNER
	_line_at = _t + LINE
	if fresh:
		_t = 0.0
		_banner_at = BANNER
		_line_at = LINE
		_layers[0] = {"tex": _banner(0), "on": true, "from": 1.0, "at": -99.0}
		_layers[1] = {"tex": null, "on": false, "from": 0.0, "at": -99.0}
		_line = str(v.lines[0])
		_line_to = _line
		_swap_at = -99.0
	else:
		_show_banner(0)
		_show_line(str(v.lines[0]))
	if v.get("sound", false):
		sound.emit("match-found")
	return token

func _banner(i: int) -> Texture2D:
	var list: Array = view.banners
	return load("res://ui/maps/%s" % list[i % list.size()])

func _show_banner(i: int) -> void:
	var now := 0 if _layers[0].on else 1
	var tex := _banner(i)
	if _layers[now].tex == tex:
		return
	var other := 1 - now
	var was := _opacity(_layers[now])
	_layers[other] = {"tex": tex, "on": true, "from": _opacity(_layers[other]) if _layers[other].tex != null else 0.0, "at": _t}
	_layers[now].on = false
	_layers[now].from = was
	_layers[now].at = _t

func _show_line(words: String) -> void:
	_line_to = words
	_swap_at = _t

## Fills the bar and fades out, once the view has been up for its least time. A view shown meanwhile stays.
func finish() -> void:
	var mine := token
	_asked = true
	while is_inside_tree() and mine == token and _t < float(view.minMs) / 1000.0:
		await get_tree().process_frame
	if mine != token or not is_inside_tree():
		return
	_done_from = _bar()
	_done_at = _t
	while is_inside_tree() and mine == token and _t < _done_at + 0.16:
		await get_tree().process_frame
	if mine != token or not is_inside_tree():
		return
	_leave_at = _t
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	while is_inside_tree() and mine == token and _t < _leave_at + FADE:
		await get_tree().process_frame
	if mine != token or not is_inside_tree():
		return
	view = {}
	gone.emit()

## Asked to lift (it may still be waiting for its least time).
func finishing() -> bool:
	return _asked

## On its way out.
func leaving() -> bool:
	return _leave_at >= 0.0

## Nothing shows through: faded in, and not on its way out.
func solid() -> bool:
	return not view.is_empty() and _leave_at < 0.0 and modulate.a >= 1.0

## (Dev: for the log of stops, tools/dev_shot.gd.)
static var hides_all := false

func _exit_tree() -> void:
	hides_all = false

func _process(delta: float) -> void:
	if view.is_empty():
		return
	hides_all = solid()
	# (A frame that loads the match would swallow the motion.)
	_t += minf(delta, 0.1)
	if view.banners.size() > 1 and _t >= _banner_at and _leave_at < 0.0:
		_banner_at = _t + BANNER
		_show_banner(_next_banner)
		_next_banner += 1
		sound.emit("banner")
	if _t >= _line_at:
		_line_at = _t + LINE
		_show_line(str(view.lines[_next_line % view.lines.size()]))
		_next_line += 1
	if _line != _line_to and _t >= _swap_at + 0.26:
		_line = _line_to
	queue_redraw()

func _opacity(layer: Dictionary) -> float:
	return lerpf(float(layer.from), 1.0 if layer.on else 0.0, ease_css(clampf((_t - float(layer.at)) / 0.7, 0.0, 1.0)))

func _zoom(layer: Dictionary) -> float:
	if _still():
		return 1.0
	var u := ease_out(clampf((_t - float(layer.at)) / 6.0, 0.0, 1.0))
	return lerpf(1.1, 1.0, u) if layer.on else lerpf(1.0, 1.1, u)

## Most of the way over the view's least time, the rest when what it covers is ready.
func _bar() -> float:
	if _done_at >= 0.0:
		return lerpf(_done_from, 1.0, ease_out(clampf((_t - _done_at) / 0.15, 0.0, 1.0)))
	return 0.86 * bezier(clampf(_t / (maxf(float(view.minMs), 1400.0) / 1000.0), 0.0, 1.0), 0.2, 0.7, 0.3, 1.0)

## The tag and the heading pop up into place (loading-screen-pop).
func _pop(delay: float, c: Vector2) -> Array:
	if _still():
		return [Transform2D.IDENTITY, 1.0]
	var u := bezier(clampf((_t - delay) / 0.42, 0.0, 1.0), 0.34, 1.56, 0.64, 1.0)
	var k := lerpf(0.92, 1.0, u)
	return [Transform2D(0.0, Vector2(k, k), 0.0, c - c * k + Vector2(0, 12.0 * (1.0 - u))), clampf(u, 0.0, 1.0)]

func _draw() -> void:
	if view.is_empty():
		return
	ci = self
	set_xf(Transform2D.IDENTITY)
	var a := 1.0 if _still() else ease_out(clampf(_t / 0.26, 0.0, 1.0))
	if _leave_at >= 0.0:
		a *= 1.0 - ease_css(clampf((_t - _leave_at) / FADE, 0.0, 1.0))
	modulate.a = a
	draw_rect(Rect2(Vector2.ZERO, size), PAPER)
	var order: Array = [_layers[1], _layers[0]] if _layers[0].on else [_layers[0], _layers[1]]
	for layer in order:
		var o := _opacity(layer)
		if layer.tex == null or o <= 0.0:
			continue
		var ts: Vector2 = layer.tex.get_size()
		var k := maxf(size.x / ts.x, size.y / ts.y) * _zoom(layer)
		draw_texture_rect(layer.tex, Rect2((size - ts * k) / 2.0, ts * k), false, Color(1, 1, 1, o))
	draw_rect(Rect2(Vector2.ZERO, size), Color(20 / 255.0, 24 / 255.0, 28 / 255.0, 0.42))
	var x := maxf(28.0, env_left + 16.0)
	var w := minf(440.0, size.x * 0.6)
	var line_h := 13.0 * 1.3
	var words := wrap_text(_bold, _line, 13.0, w)
	var fact_h := 16.0 + 1.0 + maxf(2.6 * 13.0, words.size() * line_h)
	var title_px := clampf(size.y * 0.06, 30.0, 44.0)
	var y := size.y - maxf(22.0, safe_bottom) - fact_h
	# From the bottom: the fact, the bar (6 px of margin over it, 4 under), the heading, the tag, 6 px apart.
	var bar := Rect2(x, y - 4.0 - 6.0 - 10.0, w, 10.0)
	var title := Rect2(x, bar.position.y - 6.0 - 6.0 - title_px * 1.05, w, title_px * 1.05)
	var chip_w := text_width(_bold, Words.upper(str(view.chip)), 13.0, 1.3) + 20.0
	var chip := Rect2(x, title.position.y - 6.0 - 25.0, chip_w, 25.0)
	var p := _pop(0.0, chip.get_center())
	set_xf(p[0])
	round_rect(chip, 6.0, Color(GRASS, p[1]))
	text(_bold, Words.upper(str(view.chip)), Rect2(x + 10.0, chip.position.y, chip_w, 25.0), 13.0, Color(1, 1, 1, p[1]), HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, INK, 1.3)
	p = _pop(0.08, title.get_center())
	set_xf(p[0])
	text(_bold, fit_text(_bold, str(view.title), title_px, w), title, title_px, Color(1, 1, 1, p[1]), HORIZONTAL_ALIGNMENT_LEFT, 3.0, 0.0, Color(PAPER, p[1]))
	set_xf(Transform2D.IDENTITY)
	round_rect(bar, 5.0, Color(1, 1, 1, 0.18))
	var fill := bar.grow(-2.0)
	var fw := fill.size.x * _bar()
	if fw > 0.5:
		draw_rect(Rect2(fill.position, Vector2(fw, fill.size.y)), ORANGE)
	_frame(bar, 6.0, 2.0, Color.WHITE)
	var top := y
	text(_bold, Words.upper(str(view.label)), Rect2(x, top, w, 16.0), 11.0, GOLD, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, INK, 0.88)
	var la := 1.0
	var since := _t - _swap_at
	if since < 0.26:
		la = 1.0 - ease_css(clampf(since / 0.24, 0.0, 1.0))
	elif since < 0.5:
		la = ease_css(clampf((since - 0.26) / 0.24, 0.0, 1.0))
	for i in words.size():
		text(_bold, words[i], Rect2(x, top + 17.0 + i * line_h + 4.0 * (1.0 - la), w, line_h), 13.0, Color(1, 1, 1, 0.92 * la), HORIZONTAL_ALIGNMENT_LEFT)

var _frames := {}
func _frame(r: Rect2, radius: float, width: float, color: Color) -> void:
	if not _frames.has(radius):
		var sb := StyleBoxFlat.new()
		sb.draw_center = false
		sb.border_color = color
		sb.set_border_width_all(int(width))
		sb.set_corner_radius_all(int(radius))
		sb.anti_aliasing_size = 1.0 / ui_scale
		_frames[radius] = sb
	ci.draw_style_box(_frames[radius], r)
