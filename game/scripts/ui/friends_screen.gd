# The Friends panel (live ui/components/friendsPanel.ts, styles/friends.css): friends, requests and Add friend as
# three signs on the left, rows with their buttons, the message line at the foot. What it says and does comes from
# tools/sim/friends.ts; measured on the live page (tools/ref/live-shots.mjs PROFILE=1 PROFILE_ONLY=friends).
class_name FriendsScreen
extends PopupScreen

## A player's name tapped: their profile.
signal view_player(id: String, name: String, level: int)

const LEFT := HORIZONTAL_ALIGNMENT_LEFT
const TABS := [["friends", "438fc4"], ["requests", "d9622b"], ["add", "6bbf59"]]
const BRICK := Color("c8463a")
const GRASS_DOWN := Color("5aa94a")
const STATUS := {"online": "6bbf59", "in-match": "f0a020", "offline": "c4cace"}

var sim: SimBridge
var model := {}
## Opens on this tab, this friend in yellow (the one just made).
var first_tab := "friends"
var highlight := ""

var _bold: FontFile
var _medium: FontFile
var _tex := {}
var _sheet := Rect2()
var _nav := 80.0
var _close_r := Rect2()
var _tab_r := {}
var _view := Rect2()
var _pane: Control
var _field: LineEdit
var _names: Array[NameText] = []
var _hits: Array = []      # [what, Rect2] in the pane's CSS px, scrolled; topmost last
var _scroll := 0.0
var _content := 0.0
var _speed := 0.0
var _press := ""
var _press_at := Vector2.ZERO
var _press_ms := 0
var _last_y := 0.0
var _last_ms := 0
var _dragging := false
var _tab_since := 1.0      # motion-tab-in: .16 s from 12 px to the right
var _new_since := 1.0

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_medium = load("res://ui/mplus-rounded-1c-500-latin.woff2")
	for n in ["friends", "friends-on", "requests", "requests-on", "add", "add-on", "link", "share", "copy"]:
		_tex[n] = load("res://ui/friends/%s.svg" % n)
	_pane = Control.new()
	_pane.clip_contents = true
	_pane.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pane.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_pane.draw.connect(_draw_pane)
	_field = LineEdit.new()
	_field.max_length = 80
	_field.context_menu_enabled = false
	_field.flat = true
	_field.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_field.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for c in ["font_color", "caret_color", "font_selected_color", "selection_color", "font_placeholder_color"]:
		_field.add_theme_color_override(c, Color.TRANSPARENT)
	_field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.visible = false
	_field.text_changed.connect(_typed)
	_field.text_submitted.connect(func(_t: String) -> void: _field.release_focus())
	_pane.add_child(_field)
	super._ready()
	body.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	body.add_child(_pane)

func open_popup() -> void:
	super.open_popup()
	_field.text = ""
	sim.friends_do({"op": "type", "text": ""})
	sim.friends_do({"op": "open", "tab": first_tab, "highlight": highlight})
	_new_since = 0.0 if highlight != "" else 1.0
	_scroll = 0.0
	refresh()

func close_popup() -> void:
	if not is_closing():
		_field.release_focus()
		sim.friends_do({"op": "close"})
	super.close_popup()

func refresh() -> void:
	var was := str(model.get("tab", ""))
	model = sim.friends_view()
	var now := str(model.get("tab", ""))
	if was != "" and now != was:
		_tab_since = 0.0
		_scroll = 0.0
		_speed = 0.0
	_field.visible = now == "add"
	if str(model.get("query", "")) != _field.text and not _field.has_focus():
		_field.text = str(model.query)
	if now != "add" and _field.has_focus():
		_field.release_focus()
	layout()
	_scroll_to(_scroll)
	body.queue_redraw()

func layout() -> void:
	var left := maxf(12.0, safe_left)
	var right := maxf(12.0, safe_right)
	var top := maxf(10.0, safe_top)
	var bottom := maxf(10.0, safe_bottom)
	var room := Vector2(size.x - left - right, size.y - top - bottom)
	var ss := Vector2(minf(760.0, room.x), minf(360.0, room.y))
	_sheet = Rect2(Vector2(left, top) + (room - ss) / 2.0, ss)
	_nav = 80.0 if size.y <= 400.0 else 84.0
	_close_r = Rect2(_sheet.end.x - 3.0 - 10.0 - 36.0, _sheet.position.y + 13.0, 36.0, 36.0)
	var tx := _sheet.position.x + 3.0 + (_nav - 2.0 - 60.0) / 2.0
	for i in 3:
		_tab_r[TABS[i][0]] = Rect2(tx, _sheet.position.y + 17.0 + 66.0 * i, 60.0, 56.0)
	_view = Rect2(_sheet.position.x + 3.0 + _nav + 14.0, _sheet.position.y + 17.0, ss.x - 6.0 - _nav - 70.0, ss.y - 54.0)
	if _pane:
		_pane.position = _view.position
		_pane.size = _view.size
		_pane.queue_redraw()

func _outlined(r: Rect2, radius: float, edge: Color, fill: Color, w := 2.0) -> void:
	round_rect(r, radius, edge)
	round_rect(r.grow(-w), radius - w, fill)

func _icon(tex: String, center: Vector2, side: float, color := Color.WHITE) -> void:
	sprite(_tex[tex], center, Vector2(side, side), 0.0, color)

func _draw_body() -> void:
	round_rect(_sheet, 20.0, OPT_INK)
	round_rect(_sheet.grow(-3.0), 17.0, WHITE)
	body.draw_rect(Rect2(_sheet.position.x + 3.0 + _nav - 2.0, _sheet.position.y + 3.0, 2.0, _sheet.size.y - 6.0), LINE)
	for tab in TABS:
		var name: String = tab[0]
		var on := str(model.get("tab", "")) == name
		var r: Rect2 = _tab_r[name]
		_outlined(r, 14.0, OPT_INK if on else LINE, Color(tab[1]) if on else (PRESSED if _press == "tab:" + name else WHITE))
		_icon(name + ("-on" if on else ""), r.get_center(), 36.0)
	var waiting := int(model.get("badge", 0))
	if waiting > 0:
		var tr: Rect2 = _tab_r["requests"]
		var bw := maxf(22.0, text_width(_bold, str(waiting), 12.0) + 14.0)
		var b := Rect2(tr.end.x + 7.0 - bw, tr.position.y - 6.0, bw, 22.0)
		_outlined(b, 11.0, OPT_INK, BRICK)
		text(_bold, str(waiting), b, 12.0, WHITE)
	draw_x(_close_r, _press == "close")
	var said := str(model.get("message", ""))
	if said != "":
		text(_bold, fit_text(_bold, said, 13.0, _view.size.x), Rect2(_view.position.x, _view.end.y + 6.0, _view.size.x + 8.0, 18.0), 13.0, BRICK if model.get("error", false) else OPT_INK, LEFT)

func _draw_pane() -> void:
	ci = _pane
	_hits.clear()
	var e := bezier(_tab_since / 0.16, 0.2, 0.8, 0.25, 1.0)
	var still := bool(GameSettings.get_value("reducedMotion"))
	var origin := Vector2(0.0 if still else (1.0 - e) * 12.0, -_scroll)
	set_xf(Transform2D(0.0, origin))
	var w := _pane.size.x
	var y := 0.0
	var used := 0
	if str(model.get("tab", "")) == "add":
		y = _draw_add(w)
	for row in model.get("rows", []):
		match str(row.kind):
			"gap":
				y += 2.0
			"empty":
				var lines := wrap_text(_medium, str(row.text), 13.0, w - 8.0)
				for i in lines.size():
					text(_medium, lines[i], Rect2(4.0, y + 16.0 + 19.0 * i, w, 19.0), 13.0, MUTED, LEFT)
				y += 32.0 + 19.0 * lines.size() + 6.0
			"start":
				y += _draw_start(row, Rect2(0.0, y, w, 0.0)) + 6.0
			_:
				used = _draw_row(row, Rect2(0.0, y, w, 56.0), used, origin)
				y += 62.0
	_content = maxf(0.0, y - 6.0)
	for i in range(used, _names.size()):
		_names[i].visible = false
	if e < 1.0:
		set_xf(Transform2D.IDENTITY)
		_pane.draw_rect(Rect2(Vector2.ZERO, _pane.size), Color(1, 1, 1, 1.0 - e))
	for i in used:
		_names[i].modulate.a = e
	ci = body

## The invite link's card and the search field; where the results start.
func _draw_add(w: float) -> float:
	var y := 0.0
	if model.get("link") is Dictionary:
		var link: Dictionary = model.link
		_outlined(Rect2(0.0, 0.0, w, 64.0), 14.0, OPT_INK, WHITE)
		_outlined(Rect2(12.0, 10.0, 44.0, 44.0), 12.0, OPT_INK, GRASS)
		_icon("link", Vector2(34.0, 32.0), 30.0)
		text(_bold, str(link.title), Rect2(66.0, 21.0, w, 22.0), 15.0, OPT_INK, LEFT)
		var sw := 66.0 + text_width(_bold, str(link.share), 16.0)
		var share := Rect2(w - 10.0 - sw, 10.0, sw, 44.0)
		_outlined(share, 10.0, OPT_INK, GRASS_DOWN if _press == "share" else GRASS)
		_icon("share", Vector2(share.position.x + 30.0, 32.0), 20.0)
		text(_bold, str(link.share), Rect2(share.position.x + 46.0, 10.0, sw, 44.0), 16.0, WHITE, LEFT)
		var narrow := size.x <= 720.0
		var cw := 44.0 if narrow else 58.0 + text_width(_medium, str(link.copy), 14.0)
		var copy := Rect2(share.position.x - 10.0 - cw, 10.0, cw, 44.0)
		var done := bool(link.copied)
		var down := _press == "copy"
		var tint := OPT_INK if down or not done else Color("247b55")
		_outlined(copy, 10.0, OPT_INK if down or not done else GRASS_DOWN, PRESSED if down else WHITE)
		_icon("copy", Vector2(copy.get_center().x if narrow else copy.position.x + 26.0, 32.0), 20.0, tint)
		if not narrow:
			text(_medium, str(link.copy), Rect2(copy.position.x + 42.0, 10.0, cw, 44.0), 14.0, tint, LEFT)
		_hits.append(["copy", copy])
		_hits.append(["share", share])
		y = 72.0
	var box := Rect2(0.0, y, w, 46.0)
	_outlined(box, 12.0, OPT_INK, WHITE)
	text(_bold, "@", Rect2(14.0, y, 20.0, 46.0), 18.0, OPT_INK, LEFT)
	var x := 32.7
	var typed := _field.text
	if typed == "":
		text(_medium, str(model.get("placeholder", "")), Rect2(x, y, w, 46.0), 18.0, Color("757575"), LEFT)
	else:
		text(_medium, typed, Rect2(x, y, w, 46.0), 18.0, OPT_INK, LEFT)
	if _field.has_focus() and Time.get_ticks_msec() % 1060 < 530:
		_pane.draw_rect(Rect2(x + text_width(_medium, typed.left(_field.caret_column), 18.0), y + 11.0, 1.5, 24.0), OPT_INK)
	_field.position = Vector2(x, y - _scroll)
	_field.size = Vector2(w - x - 14.0, 46.0)
	_hits.append(["field", box])
	return y + 54.0

## No friends yet: the invite link is the quickest way to one. Its height.
func _draw_start(row: Dictionary, at: Rect2) -> float:
	var bw := text_width(_medium, str(row.button), 14.0) + 32.0
	var tx := 66.0
	var lines := wrap_text(_bold, str(row.text), 15.0, at.size.x - tx - bw - 24.0)
	var h := maxf(64.0, lines.size() * 19.5 + 24.0)
	var r := Rect2(at.position, Vector2(at.size.x, h))
	_outlined(r, 12.0, LINE, WHITE)
	var cy := r.get_center().y
	_outlined(Rect2(14.0, cy - 20.0, 40.0, 40.0), 11.0, OPT_INK, GRASS)
	_icon("link", Vector2(34.0, cy), 28.0)
	for i in lines.size():
		text(_bold, lines[i], Rect2(tx, cy - lines.size() * 9.75 + 19.5 * i, at.size.x, 19.5), 15.0, OPT_INK, LEFT)
	_button(Rect2(r.end.x - 12.0 - bw, cy - 19.0, bw, 38.0), "start", str(row.button), "go")
	return h

func _button(r: Rect2, what: String, label: String, look: String, busy := false) -> void:
	var down := _press == what and not busy
	var edge := BRICK if look == "danger" and not down else OPT_INK
	var fill: Color = {"light": WHITE, "go": GRASS, "danger": BRICK}.get(look, OPT_INK)
	var ink := OPT_INK if look == "light" else WHITE
	if down:
		fill = GRASS_DOWN if look == "go" else PRESSED
		ink = WHITE if look == "go" else OPT_INK
	_outlined(r, 10.0, edge.lerp(WHITE, 0.5 if busy else 0.0), fill.lerp(WHITE, 0.5 if busy else 0.0))
	text(_medium, label, r, 14.0, ink.lerp(WHITE, 0.5) if busy and look == "light" else ink)
	_hits.append([what, r])

## One player's row; the number of name texts used so far.
func _draw_row(row: Dictionary, r: Rect2, used: int, origin: Vector2) -> int:
	var fresh := str(row.get("fresh", ""))
	var xf := base_xf
	var grow := 1.0
	if fresh != "" and _new_since < 0.42 and not bool(GameSettings.get_value("reducedMotion")):
		grow = lerpf(0.96, 1.0, bezier(_new_since / 0.42, 0.3, 1.5, 0.5, 1.0))
		set_xf(Transform2D(0.0, Vector2.ONE * grow, 0.0, origin + r.get_center() * (1.0 - grow)))
	if fresh != "":
		_outlined(r, 12.0, Color("ffcc36"), Color("fff6d6"))
	else:
		_outlined(r, 12.0, GRASS if row.get("code", false) else LINE, WHITE)
	var x := r.position.x + 14.0
	var cy := r.get_center().y
	if row.has("status"):
		round_rect(Rect2(x, cy - 5.0, 10.0, 10.0), 5.0, Color(str(STATUS.get(row.status, STATUS.offline))))
		x += 20.0
	elif row.get("code", false):
		_outlined(Rect2(x, cy - 17.0, 34.0, 34.0), 10.0, OPT_INK, GRASS)
		_icon("link", Vector2(x + 17.0, cy), 24.0)
		x += 44.0
	# The buttons, from the right.
	var right := r.end.x - 10.0
	if row.get("more", false):
		var dots := Rect2(right - 38.0, cy - 19.0, 38.0, 38.0)
		var what := "more:" + str(row.id)
		if _press == what:
			round_rect(dots, 10.0, PRESSED)
		for i in 3:
			ci.draw_circle(dots.get_center() + Vector2((i - 1) * 6.65, 0.0), 1.15, OPT_INK, true, -1.0, true)
		_hits.append([what, dots])
		right = dots.position.x - 6.0
	var actions: Array = row.get("actions", [])
	for i in range(actions.size() - 1, -1, -1):
		var a: Dictionary = actions[i]
		if str(a.look) == "pill":
			var pw := text_width(_bold, str(a.text), 12.0) + 20.0
			var pill := Rect2(right - pw, cy - 12.0, pw, 24.0)
			round_rect(pill, 12.0, LINE)
			text(_bold, str(a.text), pill, 12.0, OPT_INK)
			right -= pw + 6.0
		else:
			var bw := text_width(_medium, str(a.text), 14.0) + 32.0
			_button(Rect2(right - bw, cy - 19.0, bw, 38.0), "do:" + str(a.id), str(a.text), str(a.look), bool(a.get("busy", false)))
			right -= bw + 6.0
	var who := Rect2(x - 4.0, cy - 22.0, maxf(0.0, right - x), 44.0)
	if row.has("id"):
		var view := "who:" + str(row.id)
		if _press == view:
			round_rect(who, 8.0, Color("edf1f4"))
		_hits.append([view, who])
	var tag_w := text_width(_bold, fresh, 11.0, 0.44) + 18.0 if fresh != "" else 0.0
	while _names.size() <= used:
		var made := NameText.new()
		_pane.add_child(made)
		_names.append(made)
	var name_box := Rect2(Vector2(x, cy - 20.0) + origin, Vector2(maxf(10.0, who.size.x - 8.0 - tag_w), 22.0))
	_names[used].visible = true
	_names[used].set_name_text(_bold, str(row.name), name_box, 15.0, OPT_INK, row.get("colors"), ui_scale)
	if fresh != "":
		var tag := Rect2(x + _names[used].width + 8.0, cy - 19.0, tag_w, 20.0)
		_outlined(tag, 8.0, OPT_INK, Color("ffcc36"))
		text(_bold, fresh, tag, 11.0, OPT_INK, HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, INK, 0.44)
	text(_medium, fit_text(_medium, str(row.get("detail", "")), 12.0, who.size.x - 8.0), Rect2(x, cy + 2.0, who.size.x, 18.0), 12.0, MUTED, LEFT)
	if grow != 1.0:
		set_xf(xf)
	return used + 1

func _process(delta: float) -> void:
	super._process(delta)
	if not visible:
		return
	var d := minf(delta, 0.04)
	if _tab_since < 0.16 or _new_since < 0.42:
		_tab_since += d
		_new_since += d
		_pane.queue_redraw()
	elif _field.has_focus():
		_pane.queue_redraw()
	if _press == "field" and _press_ms > 0 and Time.get_ticks_msec() - _press_ms > 500:
		# Held: what was copied goes in (a friend's code or link).
		_press_ms = 0
		_press = ""
		_paste()
	if not _dragging and absf(_speed) > 4.0:
		_scroll_to(_scroll + _speed * d)
		_speed *= exp(-5.0 * d)

func _scroll_to(y: float) -> void:
	_scroll = clampf(y, 0.0, maxf(0.0, _content - _pane.size.y))
	_pane.queue_redraw()

func _paste() -> void:
	var words := DisplayServer.clipboard_get().strip_edges().left(80)
	if words != "":
		_field.text = words
		_typed(words)

func _typed(words: String) -> void:
	var kept := sim.friends_do({"op": "type", "text": words})
	if kept != words:
		var at := _field.caret_column
		_field.text = kept
		_field.caret_column = mini(at, kept.length())
	_pane.queue_redraw()

## What is under `p`.
func _at(p: Vector2) -> String:
	if _close_r.grow(6.0).has_point(p) or not _sheet.has_point(p):
		return "close"
	for name in _tab_r:
		if (_tab_r[name] as Rect2).grow(3.0).has_point(p):
			return "tab:" + name
	if not _view.has_point(p):
		return ""
	var q := p - _view.position + Vector2(0.0, _scroll)
	for i in range(_hits.size() - 1, -1, -1):
		if (_hits[i][1] as Rect2).has_point(q):
			return _hits[i][0]
	return "pane"

## A button pressed (dev flags press them too).
func tap(what: String) -> void:
	var arg := what.get_slice(":", 1) if ":" in what else ""
	if what.begins_with("do:"):
		arg = what.substr(3)
	# (A tap anywhere but on an open Remove / Block menu closes it, and still does what it was for.)
	if not (arg.begins_with("remove:") or arg.begins_with("block:")):
		sim.friends_do({"op": "dismiss"})
	match what.get_slice(":", 0):
		"close":
			close_popup()
			return
		"tab":
			_sound("tap")
			sim.friends_do({"op": "tab", "tab": arg})
			if arg == "add":
				_field.visible = true
				_field.grab_focus()
		"field":
			_field.grab_focus()
			_field.caret_column = _field.text.length()
		"more":
			_sound("tap")
			sim.friends_do({"op": "more", "id": arg})
		"start":
			_sound("tap")
			sim.friends_do({"op": "start"})
		"copy", "share":
			_sound("select" if what == "copy" else "tap")
			var link: Dictionary = model.get("link") if model.get("link") is Dictionary else {}
			if not link.is_empty():
				if what == "copy" or not _share(str(link.words), str(link.url)):
					DisplayServer.clipboard_set(str(link.url) if what == "copy" else "%s %s" % [link.words, link.url])
					sim.friends_do({"op": "copied"})
		"who":
			for row in model.get("rows", []):
				if str(row.get("id", "")) == arg:
					_sound("tap")
					view_player.emit(arg, str(row.name), int(row.get("level") if row.get("level") != null else 0))
		"do":
			_sound("join" if arg.begins_with("code:") else "tap")
			sim.friends_do({"op": "button", "id": arg})
	refresh()

func _sound(name: String) -> void:
	sim.ui_sound(name)

## The phone's own share sheet; false where there is none (the link is copied instead).
func _share(words: String, url: String) -> bool:
	if not ClassDB.class_exists("NativeShare"):
		return false
	return bool(ClassDB.class_call_static("NativeShare", "share", words, url))

func _gui_input(event: InputEvent) -> void:
	if not visible or _closing:
		return
	var p := Vector2.ZERO
	var kind := ""
	if event is InputEventScreenTouch and event.index == 0:
		p = event.position
		kind = "down" if event.pressed else "up"
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		p = event.position
		kind = "down" if event.pressed else "up"
	elif event is InputEventScreenDrag and event.index == 0:
		p = event.position
		kind = "move"
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		p = event.position
		kind = "move"
	else:
		return
	accept_event()
	var on := _at(p)
	match kind:
		"down":
			_press = on
			_press_at = p
			_press_ms = Time.get_ticks_msec()
			_last_y = p.y
			_last_ms = _press_ms
			_dragging = false
			_speed = 0.0
			if on != "field" and _field.has_focus() and not on.begins_with("do:"):
				_field.release_focus()
		"move":
			if _view.has_point(_press_at) and absf(p.y - _press_at.y) > 6.0:
				_dragging = true
				_press = ""
			if _dragging:
				var dy := _last_y - p.y
				_speed = lerpf(_speed, dy / maxf(0.001, (Time.get_ticks_msec() - _last_ms) / 1000.0), 0.4)
				_scroll_to(_scroll + dy)
				_last_y = p.y
				_last_ms = Time.get_ticks_msec()
		"up":
			var pressed := _press
			_press = ""
			if not _dragging and pressed != "" and pressed == on:
				tap(on)
			_dragging = false
	body.queue_redraw()
	_pane.queue_redraw()
