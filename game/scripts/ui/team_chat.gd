# Team chat (live ui/components/teamChat.ts, styles/team-chat.css): the panel where teammates type to each other, in the
# lobby (standing on the map card) and in a match (under the minimap), the feed of new messages over a match and the
# short notes at the top. What it says and does: tools/sim/teamTalk.ts. The buttons that open it are the lobby bar's
# and the match strip's (draw_button, draw_badge here). Measured on the live page (tools/ref/live-shots.mjs
# PROFILE_ONLY=chat, CHAT_SHOTS=1). A line's menu always fits the panel: live cuts its last buttons off on phones.
class_name TeamChat
extends UiScreen

const INK_C := Color("363c40")
const SEA := Color("3a8fdc")
const BRICK := Color("c8463a")
const ORANGE := Color("d9622b")
const BLUE_C := Color("2a6fb0")
const GRASS_C := Color("6bbf59")
const PRESSED_C := Color("e3e6e8")
const L := HORIZONTAL_ALIGNMENT_LEFT
const FEED_S := 6.0
const TOAST_S := 3.5

## The app's one (made once, over the lobby and the match).
static var live: TeamChat

var sim: SimBridge
var model := {}
## What the panel stands on: the lobby (its map card), or the match's minimap (CSS px; no area: none).
var lobby: LobbyScreen
var minimap := Rect2()
## The keyboard's height (CSS px): the phone's, or a test's.
var test_keyboard := 0.0

var _bold: FontFile
static var _tex := {}
var _panel: Control
var _list: Control
var _chips: Control
var _menu: Control
var _type: Control
var _field: LineEdit
var _at := Rect2()          # the panel's place
var _short := false
var _typing := false
var _anchored := false
var _shown := false
var _since := 10.0          # since it opened or closed
var _scroll := 0.0
var _to := 0.0
var _rows: Array = []       # [y, height, lines, width]
var _rows_h := 0.0
var _rows_key := ""
var _added := -1
var _chips_at := 0.0
var _chips_to := 0.0
var _chips_h := 0.0
var _chip_rects: Array = []
var _hits: Array = []       # [id, Rect2] in the panel's space
var _press := ""
var _finger := -100
var _press_at := Vector2.ZERO
var _last := Vector2.ZERO
var _drag := ""             # "list" or "chips" while a finger pulls it
var _menu_for := -1
var _menu_since := 1.0
var _menu_y := 0.0
var _feed: Array = []       # [line, seconds]
var _dock: Control         # the match's buttons
var _dock_press := ""
var _badge_since := 10.0
var _toast := ""
var _toast_n := 0
var _toast_since := 100.0

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	super._ready()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	live = self
	_dock = _child(self, _draw_dock)
	_dock.mouse_filter = Control.MOUSE_FILTER_STOP
	_dock.gui_input.connect(_dock_input)
	_dock.visible = false
	_panel = _child(self, _draw_panel)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.gui_input.connect(_panel_input)
	_panel.visible = false
	_list = _child(_panel, _draw_list)
	_list.clip_contents = true
	_chips = _child(_panel, _draw_chips)
	_chips.clip_contents = true
	_type = _child(_panel, _draw_typed)
	_type.clip_contents = true
	_field = LineEdit.new()
	_field.context_menu_enabled = false
	_field.flat = true
	_field.keep_editing_on_text_submit = true
	_field.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_field.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for c in ["font_color", "caret_color", "font_selected_color", "selection_color", "font_placeholder_color"]:
		_field.add_theme_color_override(c, Color.TRANSPARENT)
	_field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.text_submitted.connect(func(_t: String) -> void: _send())
	_type.add_child(_field)
	_menu = _child(_panel, _draw_menu)
	_menu.visible = false

func _child(parent: Control, draws: Callable) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	c.draw.connect(draws)
	parent.add_child(c)
	return c

static func icon(name_: String) -> Texture2D:
	if not _tex.has(name_):
		_tex[name_] = load("res://ui/chat/%s.svg" % name_)
	return _tex[name_]

func _still() -> bool:
	return bool(GameSettings.get_value("reducedMotion"))

func voice() -> bool:
	return bool(model.voice.available) or "--chat-voice" in DevArgs.list()

## The match strip's last button (the dock stands beside it; no area: the strip is not drawn), the minimap,
## and how far the HUD has come in.
func hud(gear: Rect2, map: Rect2, shown: float) -> void:
	minimap = map
	var on: bool = str(model.get("place", "")) == "match" and gear.has_area()
	if _dock.visible != on:
		_dock.visible = on
		_dock_press = ""
	if not on:
		return
	var side := 34.0 if size.y <= 410.0 else 38.0
	var n := 3 if voice() else 1
	var r := Rect2(gear.end.x + 8.0, gear.get_center().y - side / 2.0, n * side + (n - 1) * 6.0, side)
	if r != Rect2(_dock.position, _dock.size):
		_dock.position = r.position
		_dock.size = r.size
		_dock.queue_redraw()
	_dock.modulate.a = shown

## Where the match's buttons end (CSS px; 0: none).
func dock_end() -> float:
	return _dock.position.x + _dock.size.x if _dock.visible else 0.0

func _dock_buttons() -> Array:
	var out := []
	for i in (3 if voice() else 1):
		out.append([["chat", "mic", "speaker"][i], Rect2(i * (_dock.size.y + 6.0), 0.0, _dock.size.y, _dock.size.y)])
	return out

func _draw_dock() -> void:
	_on(_dock)
	for b in _dock_buttons():
		draw_button(self, b[0], b[1], true, _dock_press == b[0])

func _dock_input(event: InputEvent) -> void:
	var down := false
	if event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION):
		down = event.pressed
	else:
		return
	_dock.accept_event()
	var hit := ""
	for b in _dock_buttons():
		if (b[1] as Rect2).grow(3.0).has_point(event.position):
			hit = b[0]
	if down:
		_dock_press = hit
	else:
		if hit != "" and hit == _dock_press:
			press_button(hit)
		_dock_press = ""
	_dock.queue_redraw()

## One of the chat's buttons, in the lobby's bar or the match's strip.
func press_button(what: String) -> void:
	if what == "chat":
		sim.chat_do({"op": "close" if model.open else "open"})
	else:
		sim.ui_sound("tap")
		sim.chat_do({"op": what})
	refresh()

func draw_button(s: UiScreen, what: String, b: Rect2, match_: bool, down: bool) -> void:
	var v: Dictionary = model.voice
	var on: bool = what != "chat" and v[what]
	if match_:
		s.round_rect(b, 10.0, Color(64 / 255.0, 160 / 255.0, 52 / 255.0, 0.82) if on else Color(4 / 255.0, 8 / 255.0, 11 / 255.0, 0.5))
	elif on or down:
		s.ci.draw_circle(b.get_center(), b.size.x / 2.0, GRASS_C if on else PRESSED_C, true, -1.0, true)
	if what == "mic" and v.talking:
		s.ci.draw_arc(b.get_center(), b.size.x / 2.0 + 1.5, 0.0, TAU, 48, Color(GRASS_C, 0.9), 2.5, true)
	var side := 22.0 if match_ else (20.0 if b.size.x < 36.0 else 24.0)
	var at := Rect2(b.get_center() - Vector2.ONE * side / 2.0, Vector2.ONE * side)
	var off := Color("ff8a7a") if match_ else BRICK
	var ink := Color.WHITE if match_ or on else INK_C
	if what == "speaker" and not on:
		ink = off
	s.ci.draw_texture_rect(icon(what if on or what == "chat" else what + "-off"), at, false, ink)
	if what == "mic" and not on:
		s.ci.draw_texture_rect(icon("slash"), at, false, off)
	if what == "chat" and int(model.unread) > 0:
		draw_badge(s, str(model.badge), b, _badge_since)

## The rules changed: the view again.
func refresh() -> void:
	var unread := int(model.get("unread", 0))
	model = sim.chat_view()
	if int(model.unread) > unread:
		_badge_since = 0.0
	_field.max_length = int(model.max)
	var now: bool = model.open
	if now != _shown:
		_shown = now
		_since = 0.0
		sim.ui_sound("open" if now else "close")
		if now:
			_panel.visible = true
			_feed.clear()
			_chips_at = 0.0
			_chips_to = 0.0
		else:
			_field.release_focus()
			_menu_for = -1
	if str(model.place) != "match":
		_feed.clear()
		_dock.visible = false
	if int(model.toast.n) != _toast_n:
		_toast_n = int(model.toast.n)
		_toast = str(model.toast.text)
		_toast_since = 0.0
	_rows_key = ""
	_fit()
	if int(model.added) != _added or _since == 0.0:
		_added = int(model.added)
		_scroll = _list_max()
		_to = _scroll
		_menu_for = -1
	queue_redraw()
	_dock.queue_redraw()
	if is_instance_valid(lobby):
		lobby.chat_changed()

## A message while the panel is shut in a match.
func feed(line: Dictionary) -> void:
	_feed.append([line, 0.0])
	while _feed.size() > 4:
		_feed.pop_front()
	queue_redraw()

## Whether `p` (CSS px) is on the panel: the match leaves that touch alone.
func covers(p: Vector2) -> bool:
	return (_shown and _at.has_point(p)) or (_dock.visible and Rect2(_dock.position, _dock.size).grow(3.0).has_point(p))

## A finger anywhere but the panel puts the keyboard away.
func _input(event: InputEvent) -> void:
	if _field.has_focus() and (event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed and not _at.has_point(event.position / ui_scale):
		_field.release_focus()

func typing() -> bool:
	return _field.has_focus()

func _process(delta: float) -> void:
	var d := minf(delta, 0.04)
	if _badge_since < 0.4:
		_badge_since += d
		_dock.queue_redraw()
		if is_instance_valid(lobby):
			lobby.queue_redraw()
	if not _feed.is_empty():
		for f in _feed:
			f[1] += delta
		while not _feed.is_empty() and float(_feed[0][1]) > FEED_S + 0.6:
			_feed.pop_front()
		queue_redraw()
	if _toast_since < TOAST_S + 0.2:
		_toast_since += delta
		queue_redraw()
	if not _panel.visible:
		return
	_since += d
	_menu_since += d
	if not _shown and _since >= 0.14:
		_panel.visible = false
		return
	var kb := float(DisplayServer.virtual_keyboard_get_height()) / ui_scale if OS.has_feature("mobile") else 0.0
	var old := _at
	_fit(maxf(kb, test_keyboard))
	if old != _at:
		_panel.queue_redraw()
	var far := _at.size.x + 48.0
	var x := 0.0
	if _still():
		_panel.modulate.a = minf(1.0, _since / 0.19) if _shown else 1.0 - _since / 0.14
	elif _shown:
		x = far * (1.0 - bezier(_since / 0.19, 0.2, 0.8, 0.25, 1.0))
	else:
		x = far * bezier(_since / 0.14, 0.5, 0.0, 0.75, 0.4)
	_panel.position = _at.position + Vector2(x, 0.0)
	if _drag == "" and (absf(_to - _scroll) > 0.05 or absf(_chips_to - _chips_at) > 0.05):
		_scroll = lerpf(_to, _scroll, exp(-16.0 * d))
		_chips_at = lerpf(_chips_to, _chips_at, exp(-16.0 * d))
		_list.queue_redraw()
		_chips.queue_redraw()
	if _field.has_focus():
		_type.queue_redraw()
	if _menu.visible and _menu_since < 0.3:
		_menu.queue_redraw()

# --- Where it stands (teamChat.ts fit, lobbyAnchor, fitRoom; team-chat.css) -----------------------------

func _fit(kb := -1.0) -> void:
	if kb < 0.0:
		kb = test_keyboard
	var typing_ := kb > 0.0
	_anchored = false
	_short = false
	var right := maxf(16.0, safe_right)
	if str(model.get("place", "")) == "lobby" and not typing_ and is_instance_valid(lobby):
		var r := lobby.chat_anchor()
		if r.size.y >= 140.0:
			_anchored = true
			_short = r.size.y < 240.0
			_at = Rect2(r.position.round(), r.size.round())
	if not _anchored:
		var top := 0.0
		var room := size.y - kb
		if not typing_ and str(model.get("place", "")) == "match" and minimap.has_area() and minimap.position.x > size.x / 2.0 and room - minimap.end.y >= 230.0:
			top = roundf(minimap.end.y)
			room = roundf(room - minimap.end.y)
		var gap := 8.0 if typing_ else maxf(14.0, maxf(safe_top, safe_bottom))
		var w := minf(300.0, size.x - 2.0 * right) if typing_ else clampf((room - 2.0 * gap) / 3.0, 132.0, 200.0)
		var h := room - 2.0 * gap if typing_ else minf(w * 3.0, room - 2.0 * gap)
		_at = Rect2(size.x - right - w, top + (room - h) / 2.0, w, h)
	var bottom := _scroll >= _list_max() - 2.0
	if typing_ != _typing:
		_typing = typing_
		_rows_key = ""
	_panel.size = _at.size
	var key := "%s %s %s" % [_at.size, _short, _typing]
	if key == _rows_key:
		return
	_rows_key = key
	_lay_out()
	if bottom:
		_scroll = _list_max()
		_to = _scroll
	_panel.queue_redraw()
	_list.queue_redraw()
	_chips.queue_redraw()
	_type.queue_redraw()

func _header() -> float:
	return 30.0 if _short or _typing else 36.0

func _chip_h() -> float:
	return 22.0 if _short else 24.0

func _roster_h() -> float:
	return 0.0 if _short or _typing or (model.voice.peers as Array).is_empty() else 29.0

func _lay_out() -> void:
	var w := _at.size.x - 4.0
	var ch := _chip_h()
	var rows := 1 if _anchored else 2
	_chips.visible = not _typing
	var field_h := 32.0 if _short else 36.0
	var form := field_h + (5.0 if _short else 6.0)
	var phrases := 0.0 if _typing else 2.0 + (8.0 if _short else 12.0) + rows * ch + (rows - 1) * 4.0
	var bottom := _at.size.y - 2.0
	_type.position = Vector2(8.0 + 10.0, bottom - form)
	_type.size = Vector2(w - 12.0 - 5.0 - field_h - 20.0, field_h)
	_chips.size = Vector2(w - 14.0, rows * ch + (rows - 1) * 4.0)
	_chips.position = Vector2(9.0, bottom - form - phrases + 2.0 + (4.0 if _short else 6.0))
	var top := 2.0 + _header() + _roster_h()
	_list.position = Vector2(2.0, top)
	_list.size = Vector2(w, bottom - form - phrases - top)
	# The chips wrap inside the panel; the finger moves them a row at a time.
	_chip_rects = []
	var px := 11.0 if _short else 11.5
	var x := 0.0
	var y := 0.0
	for phrase in model.phrases:
		var cw := minf(_chips.size.x, text_width(_bold, str(phrase), px) + 20.0)
		if x > 0.0 and x + cw > _chips.size.x:
			x = 0.0
			y += ch + 4.0
		_chip_rects.append(Rect2(x, y, cw, ch))
		x += cw + 4.0
	_chips_h = y + ch
	# The messages.
	_rows = []
	var pad := _list_pad()
	var most := (w - 14.0) * 0.94
	y = pad
	for line in model.lines:
		var lines := _wrap(str(line.text), 12.5, most - 20.0)
		var lw := text_width(_bold, str(line.name), 11.0)
		for s in lines:
			lw = maxf(lw, text_width(_bold, s, 12.5))
		if lines.size() > 1:
			lw = most - 20.0
		var h := 24.75 + 15.625 * lines.size()
		_rows.append([y, h, lines, minf(most, lw + 20.0)])
		y += h + 5.0
	_rows_h = y - 5.0 + pad if not _rows.is_empty() else 0.0

func _list_pad() -> float:
	return 5.0 if _short or _typing else 7.0

func _list_max() -> float:
	return maxf(0.0, _rows_h - _list.size.y)

## overflow-wrap: anywhere: a word wider than the line breaks inside.
func _wrap(words: String, px: float, w: float) -> PackedStringArray:
	var out := PackedStringArray()
	for line in wrap_text(_bold, words, px, w):
		while text_width(_bold, line, px) > w and line.length() > 1:
			var n := line.length() - 1
			while n > 1 and text_width(_bold, line.left(n), px) > w:
				n -= 1
			out.append(line.left(n))
			line = line.substr(n)
		out.append(line)
	return out

# --- Drawing ----------------------------------------------------------------------------------------

## A box with its own corners and an ink edge.
var _edged := {}
func _box(on: CanvasItem, r: Rect2, corners: Array, fill: Color, edge := INK_C, wide := 2) -> void:
	var key := "%s%s%s%d" % [corners, fill, edge, wide]
	var sb: StyleBoxFlat = _edged.get(key)
	if sb == null:
		sb = StyleBoxFlat.new()
		sb.bg_color = fill
		sb.border_color = edge
		sb.set_border_width_all(wide)
		sb.corner_radius_top_left = corners[0]
		sb.corner_radius_top_right = corners[1]
		sb.corner_radius_bottom_right = corners[2]
		sb.corner_radius_bottom_left = corners[3]
		sb.anti_aliasing_size = 1.0 / maxf(1.0, ui_scale)
		_edged[key] = sb
	on.draw_style_box(sb, r)

func _on(c: CanvasItem) -> void:
	ci = c
	set_xf(Transform2D.IDENTITY)

func _draw_panel() -> void:
	if model.is_empty():
		return
	_on(_panel)
	_hits = []
	var w := _at.size.x
	var rad := 14 if _short or _typing else 16
	_box(_panel, Rect2(Vector2.ZERO, _at.size), [rad, rad, rad, rad], Color.WHITE)
	var head := _header()
	_box(_panel, Rect2(2.0, 2.0, w - 4.0, head), [rad - 2, rad - 2, 0, 0], SEA, SEA, 0)
	var cs := 25.0 if _short else (26.0 if _typing else 28.0)
	var cr := Rect2(w - 7.0 - cs, 2.0 + (head - cs) / 2.0, cs, cs)
	text(_bold, fit_text(_bold, str(model.title), 13.0, cr.position.x - 16.0), Rect2(11.0, 2.0, w, head), 13.0, Color.WHITE, L, 0.0, 0.0, Color.TRANSPARENT, 0.52)
	_box(_panel, cr, [8, 8, 8, 8], BRICK)
	var k := 0.92 if _press == "close" else 1.0
	_panel.draw_texture_rect(icon("close"), Rect2(cr.get_center() - Vector2.ONE * 8.5 * k, Vector2.ONE * 17.0 * k), false)
	if _roster_h() > 0.0:
		var x := 9.0
		for peer in model.voice.peers:
			var pw := minf(text_width(_bold, str(peer.name), 11.0) + 33.0, w - 18.0)
			var on: bool = peer.get("talking", false)
			_box(_panel, Rect2(x, 2.0 + head + 6.0, pw, 23.0), [12, 12, 12, 12], GRASS_C if on else Color("d6eff3"))
			_panel.draw_texture_rect(icon("speaker-off" if peer.muted else "mic"), Rect2(x + 6.0, 2.0 + head + 10.5, 14.0, 14.0), false, Color.WHITE if on else INK_C)
			text(_bold, str(peer.name), Rect2(x + 23.0, 2.0 + head + 6.0, pw, 23.0), 11.0, Color.WHITE if on else INK_C, L)
			x += pw + 4.0
	if (model.lines as Array).is_empty():
		var words := str(model.empty[0]) + ("" if _short else " " + str(model.empty[1]))
		var lines := wrap_text(_bold, words, 12.0, w - 24.0)
		var y := _list.position.y + _list.size.y / 2.0 - lines.size() * 9.0
		for s in lines:
			text(_bold, s, Rect2(2.0, y, w - 4.0, 18.0), 12.0, Color("6c7479"))
			y += 18.0
	if _chips.visible:
		_panel.draw_rect(Rect2(2.0, _chips.position.y - (6.0 if _short else 8.0), w - 4.0, 2.0), PRESSED_C)
	# The field and Send.
	var fh := _type.size.y
	var fr := Rect2(8.0, _type.position.y, _type.size.x + 20.0, fh)
	_box(_panel, fr, [10, 10, 10, 10], Color.WHITE, SEA if _field.has_focus() else INK_C)
	var sr := Rect2(fr.end.x + 5.0, fr.position.y, fh, fh)
	_box(_panel, sr, [10, 10, 10, 10], Color("b84f20") if _press == "send" else ORANGE)
	_panel.draw_texture_rect(icon("send"), Rect2(sr.get_center() - Vector2.ONE * 9.5, Vector2.ONE * 19.0), false)
	_hits.append(["field", fr])
	_hits.append(["send", sr.grow(4.0)])
	_hits.append(["close", cr.grow(6.0)])

func _draw_typed() -> void:
	_on(_type)
	var typed := _field.text
	var w := _type.size.x
	_field.position = Vector2.ZERO
	_field.size = _type.size
	if typed == "":
		text(_bold, str(model.placeholder), Rect2(0.0, 0.75, w + 8.0, _type.size.y), 13.0, Color("8a9196"), L)
	var caret := text_width(_bold, typed.left(_field.caret_column), 16.0)
	var x := minf(0.0, w - 3.0 - caret) if _field.has_focus() else 0.0
	if typed != "":
		text(_bold, typed, Rect2(x, 0.0, 4000.0, _type.size.y), 16.0, INK_C, L)
	if _field.has_focus() and Time.get_ticks_msec() % 1060 < 530:
		_type.draw_rect(Rect2(x + caret, (_type.size.y - 20.0) / 2.0, 1.5, 20.0), INK_C)

func _draw_list() -> void:
	_on(_list)
	var pad := _list_pad()
	for i in _rows.size():
		var row: Array = _rows[i]
		var y: float = row[0] - _scroll
		if y + float(row[1]) < 0.0 or y > _list.size.y:
			continue
		var line: Dictionary = model.lines[i]
		var mine: bool = line.self
		var w: float = row[3]
		var x := _list.size.x - 7.0 - w if mine else 7.0
		_box(_list, Rect2(x, y, w, row[1]), [12, 4, 12, 12] if mine else [4, 12, 12, 12], Color("c9ecb9") if mine else Color("d6eff3"))
		text(_bold, fit_text(_bold, str(line.name), 11.0, w - 20.0), Rect2(x + 10.0, y + 5.0, w, 13.75), 11.0, Color("3f8a30") if mine else BLUE_C, L)
		for n in (row[2] as PackedStringArray).size():
			text(_bold, row[2][n], Rect2(x + 10.0, y + 18.75 + n * 15.625, w, 15.625), 12.5, INK_C, L)
	# (Older messages fade out under the header: mask-image, 7 px.)
	if _scroll > pad:
		var w := _list.size.x
		_list.draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(w, 0), Vector2(w, 7), Vector2(0, 7)]), PackedColorArray([Color.WHITE, Color.WHITE, Color(1, 1, 1, 0), Color(1, 1, 1, 0)]))

func _draw_chips() -> void:
	_on(_chips)
	var px := 11.0 if _short else 11.5
	for i in _chip_rects.size():
		var r: Rect2 = _chip_rects[i]
		r.position.y -= _chips_at
		if r.end.y < 0.0 or r.position.y > _chips.size.y:
			continue
		var down := _press == "chip:%d" % i
		if down:
			r.position.y += 1.0
		var c := int(r.size.y / 2.0)
		_box(_chips, r, [c, c, c, c], PRESSED_C if down else Color.WHITE, BLUE_C)
		text(_bold, str(model.phrases[i]), r, px * minf(1.0, (r.size.x - 12.0) / maxf(1.0, text_width(_bold, str(model.phrases[i]), px))), BLUE_C)

func _menu_rows() -> Array:
	return model.actions

func _draw_menu() -> void:
	if _menu_for < 0 or _menu_for >= (model.lines as Array).size():
		return
	_on(_menu)
	var r := Rect2(Vector2.ZERO, _menu.size)
	var e := 1.0 if _still() else bezier(_menu_since / 0.16, 0.3, 1.4, 0.55, 1.0)
	set_xf(Transform2D(0.0, Vector2.ONE * lerpf(0.88, 1.0, e), 0.0, r.get_center() * (1.0 - lerpf(0.88, 1.0, e))))
	_box(_menu, r, [12, 12, 12, 12], Color.WHITE)
	text(_bold, fit_text(_bold, str(model.lines[_menu_for].name), 13.0, r.size.x - 22.0), Rect2(11.0, 9.0, r.size.x, 19.0), 13.0, INK_C, L)
	var y := 35.0
	for a in _menu_rows():
		var b := Rect2(9.0, y, r.size.x - 18.0, 32.0)
		_box(_menu, b, [9, 9, 9, 9], BRICK)
		text(_bold, str(a[1]), b, 13.0, Color.WHITE)
		y += 37.0

func _open_menu(i: int) -> void:
	_menu_for = i
	_menu_since = 0.0
	_menu.size = Vector2(_at.size.x - 16.0, 39.0 + 37.0 * _menu_rows().size())
	var row: Array = _rows[i]
	var under: float = _list.position.y + row[0] - _scroll + row[1] + 4.0
	# (Live: clamp(48, under, panel - 150), which cuts the last buttons off in the lobby's short panel.)
	_menu.position = Vector2(8.0, maxf(4.0, minf(maxf(48.0, under), _at.size.y - _menu.size.y - 8.0)))
	_menu.visible = true
	_menu.queue_redraw()

func _close_menu() -> void:
	_menu_for = -1
	_menu.visible = false

## The feed under the kill feed and the note at the top.
func _draw() -> void:
	_on(self)
	if not _feed.is_empty() and not _shown:
		var font := display_font()
		var low := size.y <= 410.0
		var y := maxf(10.0 if low else 14.0, safe_top) + (112.0 if low else 128.0)
		var x := maxf(14.0, safe_left)
		var most := minf(290.0, 0.4 * size.x)
		for f in _feed:
			var t: float = f[1]
			var a := 1.0 - clampf((t - FEED_S) / 0.5, 0.0, 1.0)
			var dx := 0.0
			if t < 0.18 and not _still():
				var e := ease_out(t / 0.18)
				a = e
				dx = -8.0 * (1.0 - e)
			var line: Dictionary = f[0]
			var lead := text_width(font, str(line.name), 12.5) + 5.0
			# The words run on after the name, then wrap.
			var rows: Array = [["", lead]]
			for word in str(line.text).split(" "):
				var last: Array = rows[-1]
				var longer: String = word if last[0] == "" else last[0] + " " + word
				if last[1] + text_width(font, longer, 12.5) > most - 18.0 and (last[0] != "" or last[1] > 0.0):
					rows.append([word, 0.0])
				else:
					last[0] = longer
			var w := 0.0
			for row in rows:
				w = maxf(w, row[1] + text_width(font, row[0], 12.5))
			if rows.size() > 1:
				w = most - 18.0
			var h := 7.0 + 15.625 * rows.size()
			round_rect(Rect2(x + dx, y, w + 18.0, h), 9.0, Color(4 / 255.0, 8 / 255.0, 11 / 255.0, 0.55 * a))
			text(font, str(line.name), Rect2(x + dx + 9.0, y + 3.0, w + 20.0, 15.625), 12.5, Color(Color("9fe58c") if line.self else Color("ffd166"), a), L)
			for i in rows.size():
				text(font, rows[i][0], Rect2(x + dx + 9.0 + rows[i][1], y + 3.0 + 15.625 * i, w + 20.0, 15.625), 12.5, Color(1, 1, 1, a), L)
			y += h + 4.0
	if _toast != "" and _toast_since < TOAST_S + 0.14:
		var most := minf(minf(440.0, size.x - 32.0), size.x / 2.0)
		var lines := wrap_text(_bold, _toast, 13.0, most - 32.0)
		var w := 0.0
		for s in lines:
			w = maxf(w, text_width(_bold, s, 13.0))
		w = most if lines.size() > 1 else w + 32.0
		var h := 19.0 + 16.9 * lines.size()
		var a := 1.0
		var y := 0.0
		if _toast_since < 0.19:
			var e := bezier(_toast_since / 0.19, 0.3, 1.4, 0.55, 1.0)
			a = clampf(e, 0.0, 1.0)
			y = -22.0 * (1.0 - e)
		elif _toast_since > TOAST_S:
			var e := bezier((_toast_since - TOAST_S) / 0.14, 0.5, 0.0, 0.75, 0.4)
			a = 1.0 - e
			y = -14.0 * e
		set_xf(Transform2D(0.0, Vector2(0.0, 0.0 if _still() else y)))
		var r := Rect2((size.x - w) / 2.0, maxf(10.0, safe_top), w, h)
		_box(self, r, [12, 12, 12, 12], Color(Color.WHITE, a), Color(INK_C, a))
		for i in lines.size():
			text(_bold, lines[i], Rect2(r.position.x, r.position.y + 9.0 + 16.9 * i, w, 16.9), 13.0, Color(INK_C, a))
		set_xf(Transform2D.IDENTITY)

## The unread number over a chat button `b` (`since`: how long ago it grew).
static func draw_badge(s: UiScreen, words: String, b: Rect2, since: float) -> void:
	var font: Font = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	var w := maxf(19.0, s.text_width(font, words, 11.0) + 12.0)
	var r := Rect2(b.end.x + 6.0 - w, b.position.y - 5.0, w, 19.0)
	var k := 1.0
	if since < 0.36 and not bool(GameSettings.get_value("reducedMotion")):
		var u := since / 0.36
		k = lerpf(0.0, 1.3, bezier(u / 0.55, 0.3, 1.6, 0.5, 1.0)) if u < 0.55 else lerpf(1.3, 1.0, bezier((u - 0.55) / 0.45, 0.3, 1.6, 0.5, 1.0))
	if k <= 0.01:
		return
	var kept := s.base_xf
	s.set_xf(kept * Transform2D(0.0, Vector2(k, k), 0.0, r.get_center() * (1.0 - k)))
	s.round_rect(r, 9.5, INK_C)
	s.round_rect(r.grow(-2.0), 7.5, BRICK)
	s.text(font, words, r, 11.0, Color.WHITE)
	s.set_xf(kept)

# --- Touch --------------------------------------------------------------------------------------------

func _hit(p: Vector2) -> String:
	if _menu.visible and Rect2(_menu.position, _menu.size).has_point(p):
		var i := int((p.y - _menu.position.y - 33.0) / 37.0)
		return "menu:%d" % i if p.y > _menu.position.y + 33.0 and i < _menu_rows().size() else "menu"
	for h in _hits:
		if (h[1] as Rect2).has_point(p):
			return h[0]
	if _chips.visible and Rect2(_chips.position, _chips.size).grow(3.0).has_point(p):
		for i in _chip_rects.size():
			if (_chip_rects[i] as Rect2).has_point(p - _chips.position + Vector2(0.0, _chips_at)):
				return "chip:%d" % i
		return "chips"
	if Rect2(_list.position, _list.size).has_point(p):
		for i in _rows.size():
			var row: Array = _rows[i]
			var w: float = row[3]
			if not model.lines[i].self and Rect2(_list.position.x + 7.0, _list.position.y + row[0] - _scroll, w, row[1]).has_point(p):
				return "line:%d" % i
		return "list"
	return ""

func _panel_input(event: InputEvent) -> void:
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
	_panel.accept_event()
	if not _shown:
		return
	if kind == "down":
		if _finger != -100:
			return
		_finger = finger
		_press = _hit(p)
		_press_at = p
		_last = p
		_drag = ""
		if _menu.visible and not _press.begins_with("menu") and not _press.begins_with("line"):
			_close_menu()
			_press = ""
	elif finger != _finger:
		return
	elif kind == "move":
		if _drag == "" and absf(p.y - _press_at.y) > 6.0:
			if Rect2(_list.position, _list.size).has_point(_press_at) and not _menu.visible:
				_drag = "list"
			elif _chips.visible and Rect2(_chips.position, _chips.size).grow(3.0).has_point(_press_at):
				_drag = "chips"
			if _drag != "":
				_press = ""
		var dy := _last.y - p.y
		if _drag == "list":
			_scroll = clampf(_scroll + dy, 0.0, _list_max())
			_to = _scroll
		elif _drag == "chips":
			_chips_at = clampf(_chips_at + dy, 0.0, _chips_h - _chips.size.y)
			_chips_to = _chips_at
		_last = p
	else:
		_finger = -100
		if _drag == "chips":
			var step := _chip_h() + 4.0
			_chips_to = clampf(roundf(_chips_at / step) * step, 0.0, _chips_h - _chips.size.y)
		elif _press != "" and _press == _hit(p):
			tap(_press)
		_press = ""
		_drag = ""
	_panel.queue_redraw()
	_list.queue_redraw()
	_chips.queue_redraw()

func tap(what: String) -> void:
	var part := what.split(":")
	var i := int(part[1]) if part.size() > 1 else -1
	match part[0]:
		"close":
			sim.chat_do({"op": "close"})
		"field":
			_field.grab_focus()
			_field.caret_column = _field.text.length()
		"send":
			_send()
		"chip":
			sim.ui_sound("tap")
			sim.chat_do({"op": "send", "text": str(model.phrases[i])})
		"line":
			_open_menu(i)
			return
		"menu":
			if i >= 0:
				sim.ui_sound("tap")
				sim.chat_do({"op": str(_menu_rows()[i][0]), "i": _menu_for})
				_close_menu()
			return
	refresh()

func _send() -> void:
	var words := _field.text.strip_edges()
	if words == "":
		return
	sim.chat_do({"op": "send", "text": words})
	_field.text = ""
	_type.queue_redraw()
