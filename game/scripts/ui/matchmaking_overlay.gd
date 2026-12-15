# The online queue's overlay over the lobby (live ui/components/matchmakingOverlay.ts, styles/online.css):
# waiting for a slow connection (a spinner and Cancel), a problem (OK), or a question (two answers:
# "Can't reach the game servers" with Retry and OK). A white card, 340 px wide, centred on a navy dim;
# it pops in (motion pop: .85 -> 1 over 190 ms, the dim fading in over 160 ms) and out (140 ms).
class_name MatchmakingOverlay
extends UiScreen

## The main button: Cancel while waiting, OK on a problem; for a question, the first answer.
signal pressed
## A question's answer: true for the first button (Retry), false for the other (OK).
signal answered(yes: bool)

const PANEL_INK := Color("173a66")
const MUTED := Color("4d6a8f")
const BLUE := Color("2c87e8")
const BLUE_DOWN := Color("1f6fc4")
const TRACK := Color("d4e4f5")
const WIDTH := 340.0

## "waiting", "problem", "question" or "" (hidden).
var state := ""
var title := ""
var detail := ""
var buttons: Array = []
var _opened := -10.0
var _closing := -1.0
var _press := -1
var _rounded_500: FontFile

func _ready() -> void:
	_rounded_500 = load("res://ui/mplus-rounded-1c-500-latin.woff2")
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	super._ready()

func now() -> float:
	return Time.get_ticks_msec() / 1000.0

## showWaiting: a spinner, what is happening, and Cancel.
func show_waiting(p_title: String, p_detail: String, cancel: String) -> void:
	_show("waiting", p_title, p_detail, [cancel])

## showProblem: what went wrong, and OK.
func show_problem(p_title: String, p_detail: String, ok: String) -> void:
	_show("problem", p_title, p_detail, [ok])

## ask: a yes / no question (answered).
func ask(p_title: String, p_detail: String, yes: String, no: String) -> void:
	_show("question", p_title, p_detail, [yes, no])

func _show(p_state: String, p_title: String, p_detail: String, p_buttons: Array) -> void:
	if state == "" or _closing >= 0.0:
		_opened = now()
	state = p_state
	title = p_title
	detail = p_detail
	buttons = p_buttons
	_closing = -1.0
	_press = -1
	visible = true
	queue_redraw()

func hide_overlay() -> void:
	if state == "" or _closing >= 0.0:
		return
	_closing = now()

func _process(_delta: float) -> void:
	if not visible:
		return
	if _closing >= 0.0 and now() - _closing >= 0.14:
		state = ""
		_closing = -1.0
		visible = false
		return
	queue_redraw()

## The card's box: its height from what it holds (padding 22 18 18, 10 px apart).
func _card() -> Rect2:
	var h := 22.0
	if state == "waiting":
		h += 34.0 + 10.0
	h += 27.0 + 10.0 + _detail_lines().size() * 18.9 + 10.0 + 4.0 + 44.0 + 18.0
	var w := minf(WIDTH, size.x - 32.0)
	return Rect2(Vector2(roundf((size.x - w) / 2.0), roundf((size.y - h) / 2.0)), Vector2(w, h))

func _detail_lines() -> Array:
	var width := minf(WIDTH, size.x - 32.0) - 36.0
	var lines: Array = []
	var line := ""
	for word in detail.split(" "):
		var next := word if line == "" else line + " " + word
		if line != "" and text_width(_rounded_500, next, 14.0) > width:
			lines.append(line)
			line = word
		else:
			line = next
	if line != "":
		lines.append(line)
	return lines

func _button_rects() -> Array:
	var card := _card()
	var y := card.end.y - 18.0 - 44.0
	var gap := 10.0
	var gaps := maxf(0.0, (buttons.size() - 1) * gap)
	var widths: Array = []
	var total := gaps
	for b in buttons:
		var w := maxf(140.0, text_width(UiScreen.display_font(), str(b), 18.0) + 36.0)
		widths.append(w)
		total += w
	var avail := card.size.x - 24.0
	if total > avail and total > gaps:
		var k := (avail - gaps) / (total - gaps)
		total = gaps
		for i in widths.size():
			widths[i] = float(widths[i]) * k
			total += float(widths[i])
	var out: Array = []
	var x := card.get_center().x - total / 2.0
	for w in widths:
		out.append(Rect2(x, y, float(w), 44.0))
		x += float(w) + gap
	return out

func _draw() -> void:
	if state == "":
		return
	ci = self
	set_xf(Transform2D.IDENTITY)
	var t := now() - _opened
	var a := clampf(t / 0.16, 0.0, 1.0)
	var k := 1.0
	var ca := 1.0
	if _closing >= 0.0:
		var u := UiScreen.bezier(clampf((now() - _closing) / 0.14, 0.0, 1.0), 0.5, 0.0, 0.75, 0.4)
		a = 1.0 - u
		ca = 1.0 - u
		k = lerpf(1.0, 0.9, u)
	else:
		a = UiScreen.bezier(a, 0.0, 0.0, 0.58, 1.0)
		var p := clampf(t / 0.19, 0.0, 1.0)
		k = lerpf(0.85, 1.0, UiScreen.bezier(p, 0.3, 1.4, 0.55, 1.0))
		ca = clampf(p / 0.45, 0.0, 1.0)
	draw_rect(Rect2(Vector2.ZERO, size), Color(8.0 / 255.0, 22.0 / 255.0, 52.0 / 255.0, 0.55 * a))
	var card := _card()
	var c := card.get_center()
	set_xf(Transform2D(0.0, Vector2(k, k), 0.0, c - c * k))
	var white := Color(1, 1, 1, ca)
	round_rect(card, 18.0, white)
	var y := card.position.y + 22.0
	if state == "waiting":
		# The spinner: a 34 px ring, 4 px, its top quarter blue, once round in 900 ms.
		var sc := Vector2(c.x, y + 17.0)
		draw_arc(sc, 15.0, 0.0, TAU, 48, Color(TRACK, ca), 4.0, true)
		var start := fmod(t / 0.9, 1.0) * TAU - PI * 0.75
		draw_arc(sc, 15.0, start, start + PI / 2.0, 16, Color(BLUE, ca), 4.0, true)
		y += 34.0 + 10.0
	text(UiScreen.display_font(), title, Rect2(card.position.x + 8.0, y, card.size.x - 16.0, 27.0), 24.0, Color(PANEL_INK, ca))
	y += 27.0 + 10.0
	for line in _detail_lines():
		text(_rounded_500, line, Rect2(card.position.x + 18.0, y, card.size.x - 36.0, 18.9), 14.0, Color(MUTED, ca))
		y += 18.9
	var rects := _button_rects()
	for i in rects.size():
		var r: Rect2 = rects[i]
		round_rect(r, 11.0, Color(BLUE_DOWN if _press == i else BLUE, ca))
		text(UiScreen.display_font(), str(buttons[i]), r, 18.0, Color(1, 1, 1, ca))
	set_xf(Transform2D.IDENTITY)

func _gui_input(event: InputEvent) -> void:
	accept_event()
	if state == "" or _closing >= 0.0:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var hit := -1
		var rects := _button_rects()
		for i in rects.size():
			if (rects[i] as Rect2).has_point(event.position):
				hit = i
		if event.pressed:
			_press = hit
		else:
			var was := _press
			_press = -1
			if was >= 0 and was == hit:
				tap(was)

## Button `i` (0 the first): a question is answered (and the card goes); otherwise pressed (Cancel / OK).
func tap(i: int) -> void:
	if state == "question":
		hide_overlay()
		answered.emit(i == 0)
	else:
		pressed.emit()
