# A popup of the live game (settings.css .settings-screen / .opt-panel): the dimmed backdrop and a card that
# pops in over it and out again (motion.css: in .19 s from 85%, past full size and back; out .14 s to 90%;
# "Reduced motion": fades only). The card is drawn on `body`, which does the moving.
class_name PopupScreen
extends UiScreen

## Gone (its exit has played).
signal closed

const OPT_INK := Color("363c40")
const LINE := Color("e3e6e8")
const MUTED := Color("6b7378")
const GRASS := Color("6bbf59")
const WHITE := Color("ffffff")
const PRESSED := Color("e3e6e8")
const X_RED := Color("ec3a2c")
const X_INK := Color("0f2140")
const BACKDROP := Color(26 / 255.0, 30 / 255.0, 33 / 255.0, 0.62)

var body: Control
var _since := 0.0
var _closing := false

func _ready() -> void:
	body = Control.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.draw.connect(func() -> void:
		ci = body
		set_xf(Transform2D.IDENTITY)
		_draw_body())
	add_child(body)
	super._ready()
	_move()

func _relayout() -> void:
	super._relayout()
	if body:
		body.size = size
		body.pivot_offset = size / 2.0
		body.queue_redraw()

func open_popup() -> void:
	_closing = false
	_since = 0.0
	show()
	_move()

func close_popup() -> void:
	if not _closing:
		_closing = true
		_since = 0.0

func is_closing() -> bool:
	return _closing

func _process(delta: float) -> void:
	if not visible or (not _closing and _since > 0.3):
		return
	# (A first frame that loads things would swallow the whole motion.)
	_since += minf(delta, 0.04)
	_move()
	if _closing and _since >= 0.14:
		_closing = false
		hide()
		closed.emit()

func _move() -> void:
	var still := bool(GameSettings.get_value("reducedMotion"))
	var s := 1.0
	if _closing:
		var u := bezier(_since / 0.14, 0.5, 0.0, 0.75, 0.4)
		modulate.a = 1.0 - u
		s = lerpf(1.0, 0.9, u)
	else:
		var v := clampf(_since / 0.19, 0.0, 1.0)
		modulate.a = clampf(v / 0.45, 0.0, 1.0)
		s = lerpf(0.85, 1.0, bezier(v, 0.3, 1.4, 0.55, 1.0))
	body.scale = Vector2.ONE * (1.0 if still else s)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACKDROP)

## The account has news (app.gd _account_poll), and what a button's server call answered.
func refresh() -> void:
	pass

func answer(_a: Dictionary) -> void:
	pass

## Override: the card and what is in it (the helpers draw on `body`).
func _draw_body() -> void:
	pass

## components.css .x-button: red, 2 px navy edge, 3 px navy drop (1 px and 2 px lower pressed), the
## X stroked navy under white (closeButton.ts: M6 6l12 12M18 6L6 18 in 24 units, 58% of the box).
func draw_x(r: Rect2, pressed: bool) -> void:
	var drop := 1.0 if pressed else 3.0
	var at := r
	if pressed:
		at.position.y += 2.0
	round_rect(Rect2(at.position + Vector2(0, drop), at.size), 11.0, X_INK)
	round_rect(at, 11.0, X_INK)
	round_rect(at.grow(-2.0), 9.0, X_RED)
	var c := at.get_center()
	var s := (at.size.x - 4.0) * 0.58 / 24.0
	var d := 6.0 * s
	for pair in [[7.5, X_INK], [4.2, WHITE]]:
		var wpx: float = pair[0] * s
		ci.draw_line(c + Vector2(-d, -d), c + Vector2(d, d), pair[1], wpx, true)
		ci.draw_line(c + Vector2(d, -d), c + Vector2(-d, d), pair[1], wpx, true)
		ci.draw_circle(c + Vector2(-d, -d), wpx / 2.0, pair[1], true, -1.0, true)
		ci.draw_circle(c + Vector2(d, d), wpx / 2.0, pair[1], true, -1.0, true)
		ci.draw_circle(c + Vector2(d, -d), wpx / 2.0, pair[1], true, -1.0, true)
		ci.draw_circle(c + Vector2(-d, d), wpx / 2.0, pair[1], true, -1.0, true)
