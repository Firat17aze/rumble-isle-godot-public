# Report a player (live ui/components/reportDialog.ts, styles/reportDialog.css): who, why, Cancel, Block (Unblock)
# and Send report, over whatever is open. The words and the server's answers: tools/sim/report.ts.
class_name ReportScreen
extends PopupScreen

const LEFT := HORIZONTAL_ALIGNMENT_LEFT
const BRICK := Color("c8463a")
const PAD_X := 21.0         # the border and the padding
const PAD_Y := 19.0

var sim: SimBridge
var players: Array = []     # {id, name, tag?, selected?}
var match_id := ""
var words := {}
var target := ""
var reason := ""
var say := ""
var say_error := false
var busy := false
var _bold: FontFile
var _pane: Control
var _sheet := Rect2()
var _tall := 0.0
var _scroll := 0.0
var _hits: Array = []       # [id, Rect2] on the screen
var _press := ""
var _finger := -100
var _press_at := Vector2.ZERO
var _dragging := false
var _last_y := 0.0
var _leaves_in := -1.0

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_pane = Control.new()
	_pane.clip_contents = true
	_pane.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pane.draw.connect(func() -> void:
		ci = _pane
		set_xf(Transform2D(0.0, -_pane.position))
		_draw_sheet()
		set_xf(Transform2D.IDENTITY)
		ci = body)
	super._ready()
	body.add_child(_pane)

func open_report(list: Array, match_ := "") -> void:
	players = list
	match_id = match_
	target = ""
	for p in players:
		if players.size() == 1 or p.get("selected", false):
			target = str(p.id)
			break
	reason = ""
	say = ""
	busy = false
	_scroll = 0.0
	_leaves_in = -1.0
	words = sim.report_view(target)
	open_popup()
	_redraw()

## The server's answer (lobbyTake().report).
func answer(a: Dictionary) -> void:
	busy = a.get("busy", false)
	if a.has("say"):
		say = str(a.say)
		say_error = str(a.get("tone", "")) == "error"
	if a.get("sent", false):
		busy = true
		_leaves_in = 1.2
	words = sim.report_view(target)
	_redraw()

func _redraw() -> void:
	body.queue_redraw()
	_pane.queue_redraw()

func _process(delta: float) -> void:
	super._process(delta)
	if _leaves_in > 0.0:
		_leaves_in -= delta
		if _leaves_in <= 0.0:
			busy = false
			close_popup()

func _draw_body() -> void:
	if words.is_empty():
		return
	_lay_out()
	round_rect(_sheet, 20.0, OPT_INK)
	round_rect(_sheet.grow(-3.0), 17.0, WHITE)
	_pane.position = _sheet.position + Vector2(3.0, 3.0)
	_pane.size = _sheet.size - Vector2(6.0, 6.0)
	_pane.queue_redraw()

var _items: Array = []      # [kind, id, words, Rect2, tag]

func _lay_out() -> void:
	var area := Rect2(maxf(12.0, safe_left), maxf(12.0, safe_top), 0.0, 0.0)
	area.end = Vector2(size.x - maxf(12.0, safe_right), size.y - maxf(12.0, safe_bottom))
	var w := minf(520.0, area.size.x)
	var x0 := area.position.x + (area.size.x - w) / 2.0 + PAD_X
	var inner := w - 2.0 * PAD_X
	_items = []
	var y := PAD_Y
	_items.append(["title", "", str(words.title), Rect2(x0, y, inner, 29.0), ""])
	y += 29.0 + 4.0 + 8.0 + 4.0
	_items.append(["label", "", str(words.who), Rect2(x0, y, inner, 19.0), ""])
	y += 19.0 + 8.0
	var list := []
	for p in players:
		list.append(["who:" + str(p.id), str(p.name), Words.upper(str(p.get("tag", "")))])
	y = _flow(list, x0, y, inner) + 8.0 + 4.0
	_items.append(["label", "", str(words.why), Rect2(x0, y, inner, 19.0), ""])
	y += 19.0 + 8.0
	list = []
	for r in words.reasons:
		list.append(["why:" + str(r[0]), str(r[1]), ""])
	y = _flow(list, x0, y, inner) + 8.0 + 2.0
	_items.append(["say", "", say, Rect2(x0, y, inner, 18.0), ""])
	y += (19.0 if say != "" else 18.0) + 8.0
	var half := (inner - 8.0) / 2.0
	_items.append(["button", "cancel", str(words.cancel), Rect2(x0, y, half, 42.0), ""])
	_items.append(["button", "block", str(words.block), Rect2(x0 + half + 8.0, y, half, 42.0), ""])
	_items.append(["button", "send", str(words.send), Rect2(x0, y + 50.0, half, 42.0), ""])
	y += 92.0 + PAD_Y
	_tall = y
	var h := minf(y, area.size.y)
	_sheet = Rect2(x0 - PAD_X, area.position.y + (area.size.y - h) / 2.0, w, h)
	_scroll = clampf(_scroll, 0.0, _tall - h)
	_hits = []
	for it in _items:
		it[3].position.y += _sheet.position.y - _scroll
		if it[0] == "choice" or it[0] == "button":
			_hits.append([it[1], it[3]])

## Choices one after another, wrapped (a row is as tall as its tallest); returns where they end.
func _flow(list: Array, x0: float, y0: float, inner: float) -> float:
	var x := 0.0
	var y := y0
	var row := 0.0
	var from := _items.size()
	for c in list:
		var tag: String = c[2]
		var w := text_width(_bold, c[1], 15.0)
		if tag != "":
			w = maxf(w, text_width(_bold, tag, 11.0) + 0.44 * tag.length())
		w = minf(inner, w + 32.0)
		var h := 46.0 if tag != "" else 38.0
		if x > 0.0 and x + w > inner:
			x = 0.0
			y += row + 6.0
			row = 0.0
		_items.append(["choice", c[0], c[1], Rect2(x0 + x, y, w, h), tag])
		row = maxf(row, h)
		x += w + 6.0
	# (flex stretch: one tall choice makes its row's others as tall)
	for i in range(from, _items.size()):
		for j in range(from, _items.size()):
			if _items[i][3].position.y == _items[j][3].position.y:
				_items[i][3].size.y = maxf(_items[i][3].size.y, _items[j][3].size.y)
	return y + row

func _draw_sheet() -> void:
	for it in _items:
		var r: Rect2 = it[3]
		match it[0]:
			"title":
				text(_bold, it[2], r, 20.0, OPT_INK, LEFT)
			"label":
				text(_bold, it[2], r, 13.0, MUTED, LEFT)
			"say":
				text(_bold, it[2], r, 13.0, BRICK if say_error else OPT_INK, LEFT)
			"choice":
				var on: bool = it[1] == "who:" + target or it[1] == "why:" + reason
				round_rect(r, 10.0, OPT_INK if on else LINE)
				if not on:
					round_rect(r.grow(-2.0), 8.0, WHITE)
				var ink := WHITE if on else OPT_INK
				if it[4] == "":
					text(_bold, fit_text(_bold, it[2], 15.0, r.size.x - 20.0), r, 15.0, ink)
				else:
					text(_bold, it[2], Rect2(r.position.x + 16.0, r.position.y + 8.1, r.size.x, 17.2), 15.0, ink, LEFT)
					text(_bold, it[4], Rect2(r.position.x + 16.0, r.position.y + 25.3, r.size.x, 12.6), 11.0, Color("ffb3a8") if on else BRICK, LEFT, 0.0, 0.0, INK, 0.44)
			"button":
				var off: bool = (it[1] == "block" and (target == "" or busy)) or (it[1] == "send" and busy)
				var a := 0.5 if off else 1.0
				var down: bool = _press == it[1] and not off
				# (over white: the whole button at half strength)
				var edge := WHITE.lerp(OPT_INK, a)
				if it[1] == "send":
					round_rect(r, 10.0, Color("24292c") if down else edge)
					text(_bold, it[2], r, 15.0, WHITE)
				else:
					round_rect(r, 10.0, edge)
					round_rect(r.grow(-2.0), 8.0, PRESSED if down else WHITE)
					text(_bold, it[2], r, 15.0, edge)

func _hit(p: Vector2) -> String:
	if not _sheet.has_point(p):
		return "out"
	for h in _hits:
		if (h[1] as Rect2).has_point(p):
			return h[0]
	return ""

func _gui_input(event: InputEvent) -> void:
	var p := Vector2.ZERO
	var kind := ""
	var finger := -1
	if event is InputEventScreenTouch:
		p = event.position
		finger = event.index
		kind = "down" if event.pressed else "up"
	elif event is InputEventScreenDrag:
		p = event.position
		finger = event.index
		kind = "move"
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		p = event.position
		kind = "down" if event.pressed else "up"
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		p = event.position
		kind = "move"
	else:
		return
	accept_event()
	if is_closing():
		return
	if kind == "down":
		if _finger != -100:
			return
		_finger = finger
		_press = _hit(p)
		_press_at = p
		_last_y = p.y
		_dragging = false
	elif finger != _finger:
		return
	elif kind == "move":
		if not _dragging and _tall > _sheet.size.y and absf(p.y - _press_at.y) > 6.0:
			_dragging = true
			_press = ""
		if _dragging:
			_scroll += _last_y - p.y
		_last_y = p.y
	else:
		_finger = -100
		var was := _press
		_press = ""
		if was != "" and was == _hit(p):
			tap(was)
	_redraw()

func tap(what: String) -> void:
	if what.begins_with("who:"):
		target = what.substr(4)
		words = sim.report_view(target)
	elif what.begins_with("why:"):
		reason = what.substr(4)
	elif what in ["out", "cancel"]:
		if not busy:
			close_popup()
		return
	elif busy:
		return
	elif what == "block" and target != "":
		sim.report_do({"op": "block", "id": target})
	elif what == "send":
		if target == "" or reason == "":
			say = str(words.pickPlayer if target == "" else words.pickReason)
			say_error = true
		else:
			sim.report_do({"op": "send", "id": target, "reason": reason, "match": match_id})
	else:
		return
	sim.ui_sound("tap")
	_redraw()
