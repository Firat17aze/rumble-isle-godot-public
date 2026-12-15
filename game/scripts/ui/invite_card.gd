# The lobby's invite card (friendsPanel.ts InviteCard, friends.css .invite-card), right, under the wallets: who
# invites you (Reject, Confirm) or asks to join your team (Reject, Accept), and a bar along its foot that fills
# until it runs out. It slides in from the right edge and back out. What it says: tools/sim/friends.ts friendsCard.
class_name InviteCard
extends Control

signal answered(yes: bool)

const W := 212.0
const IN := 0.19
const OUT := 0.14
const LEAVE := 0.32

var screen: UiScreen        # draws its boxes and letters
var card := {}
var _since := 0.0
var _left_ms := 0.0
var _going := ""            # "" in, "out" answered, "leave" its time ran out
var _going_for := 0.0
var _name: NameText
var _bold: FontFile
var _h := 85.3
var _x := 0.0
var _press := ""
var _no := Rect2()
var _yes := Rect2()

func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_name = NameText.new()
	add_child(_name)

## The card now ({}: none): the same one keeps its place, a new one slides in, a gone one slides away.
func show_card(next: Dictionary) -> void:
	if next.is_empty():
		if visible and _going == "":
			_leave("leave")
		return
	if visible and _going == "" and str(card.get("key", "")) == str(next.key):
		return
	card = next
	_left_ms = float(next.ms)
	_since = 0.0
	_going = ""
	visible = true
	queue_redraw()

func _leave(how: String) -> void:
	_going = how
	_going_for = 0.0

func _process(delta: float) -> void:
	if not visible:
		return
	_since += minf(delta, 0.04)
	_left_ms -= delta * 1000.0
	if _going == "" and _left_ms <= 0.0:
		_leave("leave")
	if _going != "":
		_going_for += minf(delta, 0.04)
		if _going_for >= (OUT if _going == "out" else LEAVE):
			visible = false
			_press = ""
			return
	_move()
	queue_redraw()

func place() -> Rect2:
	return Rect2(screen.size.x - maxf(16.0, screen.safe_right) - W, maxf(14.0, screen.safe_top) + 44.0, W, _h)

## Where it stands in its slide, and its fade.
func _move() -> void:
	var s := screen
	var still := bool(GameSettings.get_value("reducedMotion"))
	var away := W + 48.0
	var x := 0.0
	var a := 1.0
	if _going == "leave":
		x = (W + 40.0 + s.safe_right) * UiScreen.bezier(_going_for / LEAVE, 0.5, 0.0, 0.75, 0.0)
		a = 1.0 - UiScreen.ease_in(_going_for / LEAVE)
	elif _going == "out":
		x = away * UiScreen.bezier(_going_for / OUT, 0.5, 0.0, 0.75, 0.4)
	elif _since < IN:
		x = away * (1.0 - UiScreen.bezier(_since / IN, 0.2, 0.8, 0.25, 1.0))
	if still:
		a = a if _going == "leave" else (1.0 if x == 0.0 else 1.0 - x / away)
		x = 0.0
	_x = x
	modulate.a = a

func _draw() -> void:
	if card.is_empty():
		return
	var s := screen
	var kept := s.ci
	s.ci = self
	var x := _x
	# The words run on after the name, then wrap.
	var inner := W - 24.0
	var name_w := minf(inner, s.text_width(_bold, str(card.name), 13.0))
	var lines: Array = [[name_w, ""]]
	var gap := s.text_width(_bold, " ", 13.0)
	for word in str(card.text).split(" "):
		var line: Array = lines[-1]
		var lead: float = line[0] if lines.size() == 1 else 0.0
		var longer: String = word if line[1] == "" else line[1] + " " + word
		if lead + (gap if lead > 0.0 else 0.0) + s.text_width(_bold, longer, 13.0) > inner:
			lines.append([0.0, word])
		else:
			line[1] = longer
	_h = 69.0 + 16.25 * lines.size()
	var r := place()
	s.set_xf(Transform2D(0.0, Vector2(x, 0.0)))
	s.round_rect(r, 14.0, PopupScreen.OPT_INK)
	s.round_rect(r.grow(-2.0), 12.0, Color.WHITE)
	# (The bar is cut by the card's round corners: drawn as the card's own shape, its upper part white again.)
	var foot := Rect2(r.position.x + 2.0, r.end.y - 8.0, W - 4.0, 6.0)
	var used := clampf(1.0 - _left_ms / maxf(1.0, float(card.total)), 0.0, 1.0)
	_foot(foot, 1.0, PopupScreen.LINE)
	if used > 0.0:
		_foot(foot, used, PopupScreen.GRASS)
	var at := r.position + Vector2(12.0, 10.0)
	for i in lines.size():
		var lead: float = lines[i][0] + gap if i == 0 else 0.0
		s.text(_bold, lines[i][1], Rect2(at.x + lead, at.y + 16.25 * i, inner, 16.25), 13.0, PopupScreen.OPT_INK, HORIZONTAL_ALIGNMENT_LEFT)
	_name.set_name_text(_bold, str(card.name), Rect2(at + Vector2(x, 0.0), Vector2(inner, 16.25)), 13.0, PopupScreen.OPT_INK, card.get("colors"), s.ui_scale)
	var y := at.y + 16.25 * lines.size() + 7.0
	_no = Rect2(at.x, y, 81.9, 34.0)
	_yes = Rect2(at.x + 87.9, y, 100.1, 34.0)
	for b in [[_no, "no", str(card.reject)], [_yes, "yes", str(card.confirm)]]:
		var down: bool = _press == b[1]
		s.round_rect(b[0], 10.0, PopupScreen.OPT_INK)
		s.round_rect((b[0] as Rect2).grow(-2.0), 8.0, (Color("5aa94a") if down else PopupScreen.GRASS) if b[1] == "yes" else (PopupScreen.PRESSED if down else Color.WHITE))
		var fits := minf(1.0, 73.0 / maxf(1.0, s.text_width(_bold, b[2], 13.0)))
		s.text(_bold, b[2], b[0], 13.0 * fits, Color.WHITE if b[1] == "yes" else PopupScreen.OPT_INK)
	s.set_xf(Transform2D.IDENTITY)
	s.ci = kept

## The foot of the card's inside, `part` of its width from the left, its lower corners round (12 px).
func _foot(r: Rect2, part: float, color: Color) -> void:
	var end := r.position.x + r.size.x * part
	if end - r.position.x < 0.5:
		return
	var xs: Array[float] = [end]
	for i in 9:
		var d := 12.0 * (1.0 - cos(PI / 2.0 * i / 8.0))
		xs.append(r.position.x + d)
		xs.append(r.end.x - d)
	xs.sort()
	xs.reverse()
	var pts := PackedVector2Array([r.position, Vector2(end, r.position.y)])
	for x in xs:
		if x <= end:
			pts.append(Vector2(x, _floor(x, r)))
	screen.ci.draw_colored_polygon(pts, color)

static func _floor(x: float, r: Rect2) -> float:
	var d := maxf(0.0, maxf(r.position.x + 12.0 - x, x - (r.end.x - 12.0)))
	return maxf(r.position.y + 0.01, r.end.y - 12.0 + sqrt(maxf(0.0, 144.0 - d * d)))

## A press on the card (the lobby's _gui_input asks first). True when taken.
func press(p: Vector2, down: bool) -> bool:
	if not visible:
		return false
	var on := "yes" if _yes.has_point(p) else ("no" if _no.has_point(p) else "")
	if down:
		if not place().has_point(p):
			return false
		_press = on if _going == "" else ""
		return true
	var was := _press
	_press = ""
	if was != "" and was == on and _going == "":
		_leave("out")
		answered.emit(on == "yes")
	return was != "" or place().has_point(p)
