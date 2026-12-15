# The team over the beach (ui/screens/lobby.ts renderTeamTags, openMateMenu; friends.css .lobby-team-tag,
# .lobby-mate-menu): a tag over each player's head (their READY box, name, level), yours in ink, and a
# teammate's menu under theirs. Where the heads are comes from LobbyView; who is in it from tools/sim/party.ts.
class_name LobbyTeam
extends Control

signal view_player(id: String, name: String, level: int)
signal remove_player(id: String)

const GREEN := Color("247b55")
const MINT := Color("9ee8c4")
const READY := Color("3aa55d")
const LEADER := Color("3a8fdc")

var screen: UiScreen
var team := {}
## [{head, feet}] in CSS px, yours first.
var spots: Array = []
var menu_for := ""
var _menu_since := 1.0
var _menu_out := 1.0
var _menu := {}             # the menu being shown (kept while it goes)
var _menu_r := Rect2()
var _buttons: Array = []    # [what, Rect2]
var _press := ""
var _changed := {}          # id -> seconds since their box changed
var _nudge := 1.0
var _bold: FontFile
var _medium: FontFile
var _tick: Texture2D
var _crown: Texture2D

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_medium = load("res://ui/mplus-rounded-1c-500-latin.woff2")
	_tick = load("res://ui/lobby/tick.svg")
	_crown = load("res://ui/lobby/crown.svg")

func members() -> Array:
	return team.get("members", [])

func set_team(next: Dictionary) -> void:
	for m in next.get("members", []):
		for was in members():
			if was.id == m.id and was.box != m.box and str(m.box) in ["yes", "no"]:
				_changed[str(m.id)] = 0.0
	team = next
	if menu_for != "" and _member(menu_for).is_empty():
		close_menu()
	elif menu_for != "":
		_menu = _member(menu_for)
	queue_redraw()

func _member(id: String) -> Dictionary:
	for m in members():
		if str(m.id) == id and not m.self:
			return m
	return {}

func nudge() -> void:
	_nudge = 0.0
	queue_redraw()

func close_menu() -> void:
	if menu_for != "":
		menu_for = ""
		_menu_out = 0.0
	queue_redraw()

func _process(delta: float) -> void:
	var d := minf(delta, 0.04)
	var moving := _nudge < 0.38 or _menu_since < 0.2 or _menu_out < 0.12
	for id in _changed.keys():
		_changed[id] += d
		moving = true
		if _changed[id] > 0.3:
			_changed.erase(id)
	_nudge += d
	_menu_since += d
	_menu_out += d
	if moving:
		queue_redraw()

static func shake(t: float, by: float) -> float:
	var u := t / 0.38
	if u >= 1.0:
		return 0.0
	var keys := [0.0, -by, by, -by, by, 0.0]
	var i := mini(4, int(u * 5.0))
	return lerpf(keys[i], keys[i + 1], smoothstep(0.0, 1.0, u * 5.0 - i))

func _tag_size(m: Dictionary) -> Vector2:
	var name_w := screen.text_width(_bold, str(m.name), 13.0)
	if str(m.box) != "":
		name_w += 21.0
	var w := minf(140.0, maxf(name_w, screen.text_width(_medium, str(m.detail), 11.0)) + 24.0)
	return Vector2(w, 39.1 if str(m.box) != "" else 37.4)

func tag_rect(i: int) -> Rect2:
	if i >= spots.size() or i >= members().size():
		return Rect2()
	var s := _tag_size(members()[i])
	var head: Vector2 = spots[i].head
	return Rect2(Vector2(head.x - s.x / 2.0, head.y - s.y), s)

func _draw() -> void:
	var s := screen
	var kept := s.ci
	s.ci = self
	var still := bool(GameSettings.get_value("reducedMotion"))
	for i in members().size():
		var m: Dictionary = members()[i]
		var r := tag_rect(i)
		if not r.has_area():
			continue
		var me: bool = m.self
		s.round_rect(r, 12.0, PopupScreen.OPT_INK)
		if not me:
			s.round_rect(r.grow(-2.0), 10.0, PopupScreen.PRESSED if _press == "tag:" + str(m.id) else Color.WHITE)
		var box := str(m.box)
		var ink := PopupScreen.OPT_INK if not me else (MINT if box != "" else Color.WHITE)
		var row_h := 16.0 if box != "" else 14.3
		var room := r.size.x - 24.0 - (21.0 if box != "" else 0.0)
		var name_ := _cut(str(m.name), room)
		var nw := s.text_width(_bold, name_, 13.0)
		var x := r.get_center().x - (nw + (21.0 if box != "" else 0.0)) / 2.0
		if box != "":
			var b := Rect2(x, r.position.y + 5.0, 16.0, 16.0)
			if box == "no" and _nudge < 0.38 and not still:
				b.position.x += shake(_nudge, 4.0)
			if _changed.has(str(m.id)) and not still:
				b = b.grow(-8.0 * (1.0 - lerpf(0.5, 1.0, UiScreen.bezier(_changed[str(m.id)] / 0.3, 0.2, 0.9, 0.3, 1.4))))
			var fill: Color = {"yes": READY, "leader": LEADER}.get(box, PopupScreen.OPT_INK if me else Color.WHITE)
			s.round_rect(b, 4.0, fill if box != "no" else (Color.WHITE if me else PopupScreen.OPT_INK))
			if box == "no":
				s.round_rect(b.grow(-2.0), 2.0, fill)
			else:
				draw_texture_rect(_tick if box == "yes" else _crown, b.grow(-2.0), false)
			x += 21.0
		s.text(_bold, name_, Rect2(x, r.position.y + 5.0, nw + 8.0, row_h), 13.0, ink, HORIZONTAL_ALIGNMENT_LEFT)
		s.text(_medium, str(m.detail), Rect2(r.position.x, r.position.y + 5.0 + row_h, r.size.x, 12.1), 11.0, MINT if me else GREEN)
	_draw_menu(still)
	s.set_xf(Transform2D.IDENTITY)
	s.ci = kept

func _cut(words: String, w: float) -> String:
	if screen.text_width(_bold, words, 13.0) <= w + 0.5:
		return words
	while words.length() > 1 and screen.text_width(_bold, words + "…", 13.0) > w:
		words = words.left(-1)
	return words + "…"

## Under the teammate's tag, kept inside the screen: who they are, View profile, Remove (the leader's), Close.
func _draw_menu(still: bool) -> void:
	_buttons.clear()
	var going := menu_for == "" and _menu_out < 0.12
	if menu_for == "" and not going:
		return
	var at := -1
	for i in members().size():
		if str(members()[i].id) == str(_menu.get("id", "")):
			at = i
	if at < 0 or at >= spots.size():
		return
	var s := screen
	var says: Dictionary = _menu.menu
	var rows: Array = [["view", str(says.view), "ink"]]
	if str(says.remove) != "":
		rows.append(["remove", str(says.remove), "danger"])
	rows.append(["close", str(says.close), "light"])
	var w := maxf(168.0, maxf(s.text_width(_bold, str(_menu.name), 15.0), s.text_width(_medium, str(says.detail), 12.0)) + 28.0)
	for b in rows:
		w = maxf(w, s.text_width(_medium, b[1], 13.0) + 60.0)
	var h := 64.0 + 8.0 + rows.size() * 40.0
	var head: Vector2 = spots[at].head
	var x := clampf(head.x, w / 2.0 + 16.0, s.size.x - w / 2.0 - 16.0)
	var r := Rect2(x - w / 2.0, minf(head.y + 8.0, s.size.y - h - 8.0), w, h)
	_menu_r = r
	var e := UiScreen.bezier(_menu_since / 0.16, 0.3, 1.4, 0.55, 1.0)
	var alpha := clampf(_menu_since / 0.16, 0.0, 1.0)
	var grow := lerpf(0.88, 1.0, e)
	if going:
		alpha = 1.0 - _menu_out / 0.12
		grow = 1.0
	if still:
		grow = 1.0
	s.set_xf(Transform2D(0.0, Vector2.ONE * grow, 0.0, r.get_center() * (1.0 - grow)))
	s.round_rect(r, 14.0, Color(PopupScreen.OPT_INK, alpha))
	s.round_rect(r.grow(-2.0), 12.0, Color(Color.WHITE, alpha))
	s.text(_bold, str(_menu.name), Rect2(r.position + Vector2(0.0, 12.0), Vector2(w, 22.0)), 15.0, Color(PopupScreen.OPT_INK, alpha))
	s.text(_medium, str(says.detail), Rect2(r.position + Vector2(0.0, 36.0), Vector2(w, 18.0)), 12.0, Color(GREEN, alpha))
	var y := r.position.y + 64.0
	for b in rows:
		var br := Rect2(r.position.x + 14.0, y, w - 28.0, 34.0)
		var down: bool = _press == b[0]
		var edge := Color("c8463a") if b[2] == "danger" and not down else PopupScreen.OPT_INK
		var fill: Color = PopupScreen.PRESSED if down else {"ink": PopupScreen.OPT_INK, "danger": Color("c8463a")}.get(b[2], Color.WHITE)
		s.round_rect(br, 10.0, Color(edge, alpha))
		s.round_rect(br.grow(-2.0), 8.0, Color(fill, alpha))
		s.text(_medium, b[1], br, 13.0, Color(PopupScreen.OPT_INK if down or b[2] == "light" else Color.WHITE, alpha))
		if menu_for != "":
			_buttons.append([b[0], br])
		y += 40.0

## Who stands under `p`: a tag, or a body from head to feet (companionAt). "" nobody.
func _who(p: Vector2) -> String:
	for i in range(1, members().size()):
		if tag_rect(i).grow(4.0).has_point(p):
			return str(members()[i].id)
	var best := ""
	var near := INF
	for i in range(1, mini(spots.size(), members().size())):
		var head: Vector2 = spots[i].head
		var feet: Vector2 = spots[i].feet
		var away := absf(p.x - feet.x)
		if p.y >= head.y and p.y <= feet.y and away <= maxf(24.0, (feet.y - head.y) * 0.28) and away < near:
			near = away
			best = str(members()[i].id)
	return best

func open_menu(id: String) -> void:
	var m := _member(id)
	if m.is_empty():
		return
	menu_for = id
	_menu = m
	_menu_since = 0.0
	queue_redraw()

## A press in the lobby before its buttons get it: the open menu's. True when taken.
func press(p: Vector2, down: bool) -> bool:
	if menu_for == "":
		return false
	var on := ""
	for b in _buttons:
		if (b[1] as Rect2).has_point(p):
			on = b[0]
	if down:
		if not _menu_r.has_point(p):
			close_menu()   # (and the tap still does what it was for)
			return false
		_press = on
		queue_redraw()
		return true
	var was := _press
	_press = ""
	queue_redraw()
	if on != "" and on == was:
		var m := _menu
		close_menu()
		match on:
			"view":
				view_player.emit(str(m.id), str(m.name), int(m.level) if m.get("level") != null else 0)
			"remove":
				remove_player.emit(str(m.id))
		return true
	return _menu_r.has_point(p)

## A press on the open beach: a teammate (after the lobby's own buttons had it). True when taken.
func press_beach(p: Vector2, down: bool) -> bool:
	var id := _who(p)
	if down:
		_press = "tag:" + id if id != "" else ""
		queue_redraw()
		return id != ""
	var was := _press
	_press = ""
	queue_redraw()
	if id != "" and was == "tag:" + id:
		open_menu(id)
		return true
	return false
