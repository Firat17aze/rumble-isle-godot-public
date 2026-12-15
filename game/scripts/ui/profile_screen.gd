# The Profile popup (live ui/screens/profile.ts and matchLog.ts, index.html #profileScreen, styles/profile.css,
# matchLog.css, skin.css .name-style), measured on the live page (tools/ref/live-shots.mjs PROFILE=1). Overview:
# the profile picture, the name (tap: its colour), its pencil (a new name), the player ID (tap: copied), level,
# lifetime stats and the last match. Matches: the last 25 with their filter, and a match's details. What it says
# and does comes from tools/sim/profile.ts (live's own rules over the account's session).
class_name ProfileScreen
extends PopupScreen

## Words.t("Save progress"): Settings on the Account tab.
signal save_progress
## "Get Premium": the battle pass.
signal open_pass
## A teammate's row: their profile. "Report a player": the report form.
signal view_player(id: String, name: String)
signal report_match(id: String, players: Array)

const HERO := Color("d6eff3")
const TONES := {"": ["8f9aa3", "ffffff"], "gold": ["ffbe1a", "6a3d00"], "silver": ["b9c6d2", "2c3a46"], "bronze": ["e0874a", "ffffff"],
	"win": ["3fb42a", "ffffff"], "loss": ["e04f4f", "ffffff"], "wave": ["7b4fd1", "ffffff"]}
const LEFT := HORIZONTAL_ALIGNMENT_LEFT
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
const RED_TEXT := Color("b33a32")
const ORANGE := Color("f26b1d")

var sim: SimBridge
## {name, level, xp, need, portraitId, skin, id, createdAt, careerStats, zombieBestWave}: the port's profile.
var save := {}
var model := {}
var matches := {}
var filter := "all"
var detail := {}
var on_matches := false

var _bold: FontFile
var _medium: FontFile
var _tex := {}
var _panel := Rect2()
var _inner := Rect2()
var _close_r := Rect2()
var _tabs := Rect2()
var _hero := Rect2()
var _main := Rect2()
var _view := Rect2()
var _narrow := false
var _pane: Control         # the overview's scrolling column
var _list: Control         # the matches' scrolling rows
var _name: NameText
var _scroll := 0.0
var _content := 0.0
var _hits: Array = []      # [what, Rect2] of the last drawing (popup CSS px), topmost last
var _pane_hits: Array = []
var _press := ""
var _press_at := Vector2.ZERO
var _last_y := 0.0
var _last_ms := 0
var _speed := 0.0
var _dragging := false
var _copied_until := 0
# The list: its rows' height and gap (fitList), where it is and where it is going.
var _row_h := 46.0
var _gap := 5.0
var _list_at := 0.0
var _list_to := 0.0
var _rows_since := 0.0
# The new name's form.
var _form := false
var _form_since := 0.0
var _field: LineEdit
var _note := ""
var _saving := false
# The name's colours (a popup over the card).
var _styles: Control
var _styles_open := false
var _styles_since := 0.0
var _style_name: NameText
var _look := ""            # the colour shown on the preview
var _popped := ""
var _popped_since := 1.0
var _adding := {}          # teammates a request is on its way to
var _feedback := ""

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_medium = load("res://ui/mplus-rounded-1c-500-latin.woff2")
	_pane = _clip(_draw_pane)
	_list = _clip(_draw_list)
	_name = NameText.new()
	_pane.add_child(_name)
	_field = LineEdit.new()
	_field.max_length = 16
	_field.context_menu_enabled = false
	_field.flat = true
	_field.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_field.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for c in ["font_color", "caret_color", "font_selected_color", "selection_color", "font_placeholder_color"]:
		_field.add_theme_color_override(c, Color.TRANSPARENT)
	_field.visible = false
	_field.text_changed.connect(func(_t: String) -> void: _pane.queue_redraw())
	_field.text_submitted.connect(func(_t: String) -> void: _save_name())
	_pane.add_child(_field)
	_styles = Control.new()
	_styles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_styles.visible = false
	_styles.draw.connect(_draw_styles)
	_style_name = NameText.new()
	_styles.add_child(_style_name)
	super._ready()
	body.add_child(_pane)
	body.add_child(_list)
	add_child(_styles)
	refresh()
	layout()

func _clip(draw_it: Callable) -> Control:
	var c := Control.new()
	c.clip_contents = true
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	c.draw.connect(draw_it)
	return c

## It opens on the overview, scrolled to the top, everything closed; the matches are asked for (resetView).
func open_popup() -> void:
	super.open_popup()
	on_matches = false
	detail = {}
	filter = "all"
	_scroll = 0.0
	_set_form(false)
	_styles_open = false
	_styles.hide()
	sim.profile_do({"op": "matches"})
	refresh()

## The account's news (the profile synced, an answer came).
func refresh() -> void:
	if sim == null:
		return
	model = sim.profile_view(save)
	matches = sim.profile_matches(filter)
	if "--profile-guest" in DevArgs.list():
		# Dev: the guests' banner (a build with sign-in).
		model.guest = {"strong": Words.t("Your progress is only on this phone."), "text": Words.t("Connect Google or Apple to keep it."), "button": Words.t("Save progress")}
	if not detail.is_empty():
		detail = sim.profile_match(str(detail.id), str(model.name))
	layout()
	redraw()

## What a button's server call answered ({op, ok, say?, id?}: accountTake().profileDid).
func answer(a: Dictionary) -> void:
	match str(a.op):
		"name":
			_saving = false
			if a.ok:
				_set_form(false)
			else:
				_note = str(a.get("say", ""))
		"add-friend":
			_adding.erase(str(a.get("id", "")))
			_feedback = "" if a.ok else str(a.get("say", ""))
		"friends":
			if a.ok:
				_feedback = ""
		"matches":
			_rows_since = 0.0
	refresh()

func redraw() -> void:
	body.queue_redraw()
	_pane.queue_redraw()
	_list.queue_redraw()
	if _styles.visible:
		_styles.queue_redraw()

# --- Layout ---------------------------------------------------------------------------------------

func layout() -> void:
	var tall := size.y > 560.0
	_narrow = size.x <= 760.0
	var left := maxf(12.0, safe_left)
	var right := maxf(12.0, safe_right)
	var top := maxf(12.0 if tall else 8.0, safe_top)
	var bottom := maxf(12.0 if tall else 8.0, safe_bottom)
	var room := Vector2(size.x - left - right, size.y - top - bottom)
	var ps := Vector2(minf(760.0, room.x), minf(460.0, room.y))
	_panel = Rect2(Vector2(left, top) + (room - ps) / 2.0, ps)
	_inner = _panel.grow(-3.0)
	var pad := 12.0 if tall else 8.0
	var x_side := 40.0 if tall else 36.0
	_close_r = Rect2(_inner.end.x - 12.0 - x_side, _inner.position.y + pad + (40.0 - x_side) / 2.0, x_side, x_side)
	var title_w := text_width(_bold, str(model.get("title", Words.t("Profile"))), 22.0 if tall else 20.0)
	var tabs_x := _inner.position.x + 18.0 + title_w + 12.0 + 28.0
	_tabs = Rect2(tabs_x, _inner.position.y + pad, minf(250.0, _close_r.position.x - 12.0 - tabs_x), 40.0)
	var y := _inner.position.y + pad + 40.0
	var h := _inner.end.y - y
	var side := maxf(150.0, _inner.size.x * (0.29 if _narrow else 0.32))
	_hero = Rect2(_inner.position.x + 14.0, y + 10.0, side - 14.0, h - 24.0)
	_main = Rect2(_inner.position.x + side, y, _inner.size.x - side, h)
	_view = Rect2(_inner.position.x, y, _inner.size.x, h)
	_pane.position = _main.position
	_pane.size = _main.size
	_styles.size = size
	_styles.pivot_offset = size / 2.0
	_fit_list()
	_place_styles()

func _view_pad() -> Vector2:
	return Vector2(12.0, 8.0) if _narrow else Vector2(16.0, 10.0)

## matchLog.ts fitList: whole rows only (44 to 46 px tall, 3 to 5 apart).
func _fit_list() -> void:
	var p := _view_pad()
	var top := _view.position.y + p.y + _top_height() + 8.0
	var available := _view.end.y - (10.0 if _narrow else 12.0) - top
	var count := maxi(0, int((available + 3.0) / 47.0))
	_gap = maxf(3.0, minf(5.0, floorf((available - count * 46.0) / (count - 1) * 100.0) / 100.0)) if count > 1 else 5.0
	_row_h = minf(46.0, floorf((available - (count - 1) * _gap) / count * 100.0) / 100.0) if count > 0 else 46.0
	var h := count * _row_h + (count - 1) * _gap if count > 0 else 0.0
	_list.position = Vector2(_view.position.x + p.x, top)
	_list.size = Vector2(_view.size.x - 2.0 * p.x, h)
	_list_at = clampf(_list_at, 0.0, _list_max())

func _top_height() -> float:
	return 39.6 if _narrow else 41.6

func _list_max() -> float:
	var n: int = (matches.get("rows", []) as Array).size()
	return maxf(0.0, n * _row_h + (n - 1) * _gap - _list.size.y)

# --- The card --------------------------------------------------------------------------------------

func _draw_body() -> void:
	_hits = [["close", _close_r.grow(4.0)]]
	body.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	round_rect(_panel, 20.0, OPT_INK)
	round_rect(_inner, 17.0, WHITE)
	var tall := size.y > 560.0
	text(_bold, str(model.get("title", "")), Rect2(_inner.position.x + 18.0, _tabs.position.y, 200.0, 40.0), 22.0 if tall else 20.0, OPT_INK, LEFT)
	round_rect(_tabs, 14.0, LINE)
	var names: Array = model.get("tabs", ["", ""])
	var w := (_tabs.size.x - 6.0 - 4.0) / 2.0
	for i in 2:
		var r := Rect2(_tabs.position.x + 3.0 + i * (w + 4.0), _tabs.position.y + 3.0, w, 34.0)
		var on := on_matches == (i == 1)
		if on:
			round_rect(r, 10.0, OPT_INK)
		text(_bold, str(names[i]), r, 14.0, WHITE if on else OPT_INK)
		_hits.append(["tab:%d" % i, r])
	draw_x(_close_r, _press == "close")
	_pane.visible = not on_matches
	_list.visible = on_matches and detail.is_empty() and str(matches.get("state", "")) == "ready"
	if not on_matches:
		_draw_hero()
	elif detail.is_empty():
		_draw_matches()
	else:
		_draw_detail()

func _art(path: String) -> Texture2D:
	if not _tex.has(path):
		_tex[path] = load(path) if ResourceLoader.exists(path) else null
	return _tex[path]

## The profile picture: the whole character with the Ranger in the skin it wears (showProfilePicture).
static func picture_path(character: String, skin: String) -> String:
	var path := "res://ui/profile/%s/%s.webp" % [skin if skin != "" else "default", character]
	return path if ResourceLoader.exists(path) else "res://ui/profile/default/%s.webp" % character

func _draw_hero() -> void:
	round_rect(_hero, 16.0, HERO)
	var side := minf(150.0, _hero.size.x - 24.0)
	var top := _hero.position.y + (_hero.size.y - side - 8.0 - 27.0) / 2.0
	var tex := _art(picture_path(str(save.get("portraitId", "rex")), str(save.get("skin", ""))))
	if tex:
		body.draw_texture_rect(tex, Rect2(_hero.get_center().x - side / 2.0, top, side, side), false)
	text(_bold, str(model.get("character", "")), Rect2(_hero.position.x, top + side + 8.0, _hero.size.x, 27.0), 18.0, OPT_INK)

# --- Overview --------------------------------------------------------------------------------------

func _pen(r: Rect2) -> void:
	# The pencil (M5 19l1-4L16 5l3 3L9 18z in 24 units, 2.4 wide).
	var s := r.size.x / 24.0
	var at := func(x: float, y: float) -> Vector2: return r.position + Vector2(x, y) * s
	var pts := PackedVector2Array([at.call(5, 19), at.call(6, 15), at.call(16, 5), at.call(19, 8), at.call(9, 18), at.call(5, 19), at.call(6, 15)])
	ci.draw_polyline(pts, OPT_INK, 2.4 * s, true)

func _outlined(r: Rect2, radius: float, edge: Color, fill: Color, w := 2.0) -> void:
	round_rect(r, radius, edge)
	round_rect(r.grow(-w), maxf(0.0, radius - w), fill)

func _draw_pane() -> void:
	if model.is_empty():
		return
	ci = _pane
	set_xf(Transform2D(0.0, Vector2(0.0, -_scroll)))
	_pane_hits = []
	var px := 12.0 if _narrow else 16.0
	var x := px
	var w := _main.size.x - 2.0 * px
	var y := 6.0 if _narrow else 10.0
	# The name, its pencil, the ID and since when.
	var name_px := 21.0 if _narrow else 24.0
	var rename := bool(model.get("canRename", false))
	var line_h := 34.0 if rename else name_px * 1.3
	var name_w := w - (48.0 if rename else 0.0)
	var give := 0.96 if _press == "name" else 1.0
	_name.set_name_text(_bold, str(model.name), Rect2(x, y - _scroll + (line_h - name_px * 1.3) / 2.0, name_w, name_px * 1.3), name_px, OPT_INK, model.get("colors"), ui_scale)
	_name.scale *= give
	if model.get("canStyle", false):
		_pane_hits.append(["name", Rect2(x - 4.0, y - 2.0, maxf(44.0, _name.width + 8.0), line_h + 4.0)])
	if rename:
		var b := Rect2(x + _name.width + 12.0, y, 36.0, 34.0)
		_outlined(b, 9.0, OPT_INK, PRESSED if _press == "pen" else WHITE)
		_pen(Rect2(b.get_center() - Vector2(10, 10), Vector2(20, 20)))
		_pane_hits.append(["pen", b.grow(4.0)])
	y += line_h + 2.0
	var copied := Time.get_ticks_msec() < _copied_until
	var id_text := str(model.copied if copied else model.idText)
	var id_w := text_width(_medium, id_text, 13.0)
	var id_box := Rect2(x - 6.0, y, id_w + 12.0, 24.0)
	if _press == "id":
		round_rect(id_box, 6.0, PRESSED)
	text(_medium, id_text, Rect2(x, y, id_w + 8.0, 24.0), 13.0, MUTED, LEFT)
	_pane_hits.append(["id", id_box.grow(4.0)])
	text(_medium, str(model.since), Rect2(id_box.end.x + 10.0, y, w, 24.0), 10.0 if _narrow else 12.0, MUTED, LEFT)
	y += 24.0 + 6.0
	if _form:
		y = _draw_form(Rect2(x, y, w, 0.0)) + 6.0
	# The level, the XP line and its numbers.
	var lh := 30.0 if _narrow else 36.0
	var lw := maxf(lh, text_width(_bold, str(model.level), 16.0 if _narrow else 18.0) + 12.0)
	round_rect(Rect2(x, y, lw, lh), 10.0, OPT_INK)
	text(_bold, str(model.level), Rect2(x, y, lw, lh), 16.0 if _narrow else 18.0, WHITE)
	var xw := text_width(_bold, str(model.xp), 11.0 if _narrow else 13.0)
	text(_bold, str(model.xp), Rect2(x + w - xw - 4.0, y, xw + 4.0, lh), 11.0 if _narrow else 13.0, MUTED, RIGHT)
	var track := Rect2(x + lw + 10.0, y + lh / 2.0 - 6.0, w - lw - 20.0 - xw, 12.0)
	round_rect(track, 6.0, LINE)
	if float(model.progress) > 0.0:
		var fill := track
		fill.size.x = maxf(6.0, track.size.x * roundf(float(model.progress) * 100.0) / 100.0)
		round_rect(fill, minf(6.0, fill.size.x / 2.0), GRASS)
	y += lh + 6.0
	# Lifetime stats, three across.
	var cw := (w - 12.0) / 3.0
	for i in 6:
		var r := Rect2(x + (i % 3) * (cw + 6.0), y + (i / 3) * 52.8, cw, 46.8)
		_outlined(r, 12.0, LINE, WHITE)
		_label(str(model.stats[i][0]), Rect2(r.position.x + 12.0, r.position.y + 4.0, cw - 24.0, 18.0), 12.0)
		text(_bold, str(model.stats[i][1]), Rect2(r.position.x + 12.0, r.position.y + 22.0, cw - 20.0, 19.8), 18.0, OPT_INK, LEFT)
	y += 99.6 + 8.0
	# The last match.
	text(_bold, Words.upper(str(model.lastLabel)), Rect2(x + 2.0, y, w, 15.0), 10.0, MUTED, LEFT)
	y += 18.0
	var last: Variant = matches.get("last")
	if last is Dictionary:
		var r := Rect2(x, y, w, 40.0)
		_draw_row(last, r, true)
		_pane_hits.append(["row:" + str(last.id), r])
		y += 40.0
	elif matches.get("state", "") == "loading":
		_outlined(Rect2(x, y, w, 40.0), 13.0, LINE, Color("f2f4f6"))
		y += 40.0
	else:
		var rw := 0.0
		if matches.get("state", "") == "error":
			rw = _back_button(Vector2(x + w, y), str(matches.retry), "retry", _pane_hits, true)
		text(_medium, str(matches.get("empty", "")), Rect2(x, y, w - rw - 8.0, 35.0 if rw > 0.0 else 17.0), 11.0, MUTED, LEFT)
		y += 35.0 if rw > 0.0 else 17.0
	# Guests: where their progress is (account-banner).
	var guest: Variant = model.get("guest")
	if guest is Dictionary:
		y += 6.0
		var bw := text_width(_bold, str(guest.button), 15.0) + 32.0
		var lines := wrap_text(_medium, "%s %s" % [guest.strong, guest.text], 13.0, w - 24.0 - bw - 10.0)
		var h := maxf(42.0, lines.size() * 18.0) + 20.0
		round_rect(Rect2(x, y, w, h), 12.0, Color("fdf0d2"))
		for i in lines.size():
			text(_bold if i == 0 else _medium, lines[i], Rect2(x + 12.0, y + (h - lines.size() * 18.0) / 2.0 + i * 18.0, w, 18.0), 13.0, OPT_INK, LEFT)
		var b := Rect2(x + w - 12.0 - bw, y + (h - 42.0) / 2.0, bw, 42.0)
		round_rect(b, 10.0, Color("24292c") if _press == "guest" else OPT_INK)
		text(_bold, str(guest.button), b, 15.0, WHITE)
		_pane_hits.append(["guest", b])
		y += h
	_content = y + (10.0 if _narrow else 14.0)
	ci = body

## A muted label, in smaller type when it is too long for its box.
func _label(s: String, r: Rect2, px: float) -> void:
	var w := text_width(_bold, s, px)
	text(_bold, s, Rect2(r.position, r.size + Vector2(4.0, 0.0)), px * minf(1.0, r.size.x / maxf(1.0, w)), MUTED, LEFT)

## .profile-name: the new name, the button with its price, and the note under them (rise: from 10 px below).
func _draw_form(at: Rect2) -> float:
	var u := clampf(_form_since / 0.16, 0.0, 1.0)
	var e := bezier(u, 0.2, 0.8, 0.25, 1.0)
	var y := at.position.y + (1.0 - e) * 10.0
	var label := str(model.save)
	var sw := text_width(_bold, label, 14.0) + 32.0
	var input := Rect2(at.position.x, y, at.size.x - sw - 8.0, 40.0)
	_outlined(input, 10.0, OPT_INK, WHITE)
	var typed := _field.text
	text(_bold, typed, Rect2(input.position.x + 12.0, y, input.size.x - 20.0, 40.0), 16.0, OPT_INK, LEFT)
	if _field.has_focus() and Time.get_ticks_msec() % 1060 < 530:
		var cx := input.position.x + 12.0 + text_width(_bold, typed.left(_field.caret_column), 16.0)
		_pane.draw_rect(Rect2(cx, y + 10.0, 1.5, 20.0), OPT_INK)
	_field.position = input.position - Vector2(0.0, _scroll)
	_field.size = input.size
	var b := Rect2(at.end.x - sw, y, sw, 40.0)
	_outlined(b, 10.0, OPT_INK, Color("58a847") if _press == "save" else GRASS)
	text(_bold, label, b, 14.0, Color(WHITE, 0.6 if _saving else 1.0))
	_pane_hits.append(["field", input])
	_pane_hits.append(["save", b])
	var note := _note if _note != "" else str(model.note)
	text(_bold, note, Rect2(at.position.x, y + 44.0, at.size.x, 14.4), 12.0, OPT_INK, LEFT)
	return at.position.y + (58.4 if note != "" else 44.0)

func _set_form(open: bool) -> void:
	_form = open
	_form_since = 0.0
	_note = ""
	_saving = false
	_field.visible = open
	if open:
		_field.text = str(model.get("handle", "")) if model.get("handle") != null else ""
		_field.caret_column = _field.text.length()
	else:
		_field.release_focus()

func _save_name() -> void:
	if _saving:
		return
	_saving = true
	_note = ""
	sim.profile_do({"op": "name", "name": _field.text})

# --- Matches ----------------------------------------------------------------------------------------

## ‹ Matches, Retry (.pm-back): white with a light edge; `right`: its right end is at `at`. Its width.
func _back_button(at: Vector2, label: String, what: String, hits: Array, right := false) -> float:
	var w := text_width(_bold, label, 13.0) + 22.0
	var r := Rect2(at.x - (w if right else 0.0), at.y, w, 35.0)
	_outlined(r, 10.0, LINE, PRESSED if _press == what else WHITE)
	text(_bold, label, r, 13.0, OPT_INK)
	hits.append([what, r.grow(3.0)])
	return w

func _draw_matches() -> void:
	var p := _view_pad()
	var x := _view.position.x + p.x
	var y := _view.position.y + p.y
	var th := _top_height()
	# The averages.
	var pad := Vector2(6.0, 3.0) if _narrow else Vector2(8.0, 4.0)
	for s in matches.summary:
		var w := maxf(58.0 if _narrow else 60.0, maxf(text_width(_bold, s[0], 10.0), text_width(_bold, s[1], 16.0)) + 2.0 * pad.x + 4.0)
		_outlined(Rect2(x, y, w, th), 10.0, LINE, WHITE)
		text(_bold, s[0], Rect2(x + 2.0 + pad.x, y + 2.0 + pad.y, w, 12.0), 10.0, MUTED, LEFT)
		text(_bold, s[1], Rect2(x + 2.0 + pad.x, y + 14.0 + pad.y, w, 17.6), 16.0, OPT_INK, LEFT)
		x += w + (4.0 if _narrow else 6.0)
	# The filter.
	var fp := Vector2(7.0, 5.0) if _narrow else Vector2(9.0, 6.0)
	var fs := 11.0 if _narrow else 12.0
	var bh := 18.0 + 2.0 * fp.y if not _narrow else 27.0
	var widths := []
	var total: float = 6.0 + 4.0 * (matches.filters.size() - 1)
	for f in matches.filters:
		widths.append(text_width(_bold, f[1], fs) + 2.0 * fp.x)
		total += widths[-1]
	var fx: float = _view.end.x - p.x - total
	round_rect(Rect2(fx, y + (th - bh - 6.0) / 2.0, total, bh + 6.0), 12.0, LINE)
	fx += 3.0
	for i in matches.filters.size():
		var r := Rect2(fx, y + (th - bh) / 2.0, widths[i], bh)
		var on: bool = matches.filters[i][0] == filter
		if on:
			round_rect(r, 9.0, OPT_INK)
		text(_bold, matches.filters[i][1], r, fs, WHITE if on else OPT_INK)
		_hits.append(["filter:" + str(matches.filters[i][0]), r.grow_individual(2, 6, 2, 6)])
		fx += widths[i] + 4.0
	# Nothing to list: why.
	var box := Rect2(_list.position, Vector2(_list.size.x, _view.end.y - 12.0 - _list.position.y))
	if matches.state == "loading":
		var sy := box.position.y + (box.size.y - 154.0) / 2.0
		for i in 3:
			_outlined(Rect2(box.position.x, sy + i * 54.0, box.size.x, 46.0), 13.0, LINE, Color("f2f4f6"))
	elif matches.state == "error":
		var mid := box.get_center()
		text(_medium, str(matches.empty), Rect2(box.position.x, mid.y - 30.5, box.size.x, 18.0), 12.0, MUTED)
		var w := text_width(_bold, str(matches.retry), 13.0) + 22.0
		_back_button(Vector2(mid.x - w / 2.0, mid.y - 4.5), str(matches.retry), "retry", _hits)
	elif matches.rows.is_empty():
		text(_medium, str(matches.empty), box, 12.0, MUTED)

func _draw_list() -> void:
	if matches.get("state", "") != "ready":
		return
	ci = _list
	set_xf(Transform2D.IDENTITY)
	var rows: Array = matches.rows
	for i in rows.size():
		var r := Rect2(0.0, i * (_row_h + _gap) - _list_at, _list.size.x, _row_h)
		if r.end.y < 0.0 or r.position.y > _list.size.y:
			continue
		_draw_row(rows[i], r, false)
		# (pm-row: each fades in, 45 ms after the one above.)
		var u := clampf((_rows_since - i * 0.045) / 0.32, 0.0, 1.0)
		if u < 1.0:
			_list.draw_rect(r.grow(1.0), Color(1, 1, 1, 1.0 - bezier(u, 0.0, 0.0, 0.58, 1.0)))
	ci = body

func _draw_badge(b: Dictionary, r: Rect2, small: bool) -> void:
	var tone: Array = TONES.get(str(b.tone), TONES[""])
	round_rect(r, 10.0, Color(tone[0]))
	var ink := Color(tone[1])
	var n := maxi(1, str(b.text).length())
	var px := minf(12.0, 40.0 / n) if small else minf(15.0, 55.0 / n)
	var sub := str(b.sub)
	var h := px * 1.1 + (8.8 if sub != "" else 0.0)
	var y := r.get_center().y - h / 2.0
	text(_bold, str(b.text), Rect2(r.position.x - 4.0, y, r.size.x + 8.0, px * 1.1), px, ink)
	if sub != "":
		text(_bold, sub, Rect2(r.position.x - 4.0, y + px * 1.1, r.size.x + 8.0, 8.8), 8.0, ink)

## One match: its result, the map, what and when, three numbers. `small`: the overview's last match.
func _draw_row(m: Dictionary, r: Rect2, small: bool) -> void:
	var pressed: bool = _press == "row:" + str(m.id)
	_outlined(r, 13.0, OPT_INK if pressed else LINE, WHITE)
	var gap := (4.0 if _narrow else 5.0) if small else (7.0 if _narrow else 10.0)
	var bs := Vector2(28.0 if _narrow else 30.0, 30.0) if small else Vector2(40.0, 36.0)
	var thumb := Vector2(32.0 if _narrow else 38.0, 28.0) if small else Vector2(48.0 if _narrow else 58.0, 34.0)
	var stats_w := (96.0 if _narrow else 110.0) if small else (165.0 if _narrow else 190.0)
	var chev := (8.0 if _narrow else 9.0) if small else (10.0 if _narrow else 12.0)
	var mid := r.get_center().y
	var x := r.position.x + 2.0 + (3.0 if small else 5.0)
	_draw_badge(m.badge, Rect2(Vector2(x, mid - bs.y / 2.0), bs), small)
	x += bs.x + gap
	var tex := _art("res://ui/maps/%s.webp" % m.thumb)
	if tex:
		rounded_pic(tex, Rect2(Vector2(x, mid - thumb.y / 2.0), thumb), 8.0)
	x += thumb.x + gap
	var end := r.end.x - 2.0 - (7.0 if small else 10.0)
	_chevron(Vector2(end - chev + 4.0, mid))
	var sx := end - chev - gap - stats_w
	# The title over the team and the time.
	var tp := (11.0 if _narrow else 12.0) if small else (13.0 if _narrow else 14.0)
	var mp := 10.0 if small else 11.0
	var th := tp * 1.15
	var mh := mp * 1.3
	var ty := mid - (th + mh) / 2.0
	var room := sx - gap - x
	text(_bold, _ellipsis(_bold, str(m.title), tp, room), Rect2(x, ty, room + 4.0, th), tp, OPT_INK, LEFT)
	var tx := x
	for tag in [[m.team, false], [m.left, true]]:
		if str(tag[0]) != "":
			tx += _tag(str(tag[0]), Vector2(tx, ty + th + mh / 2.0), 9.0 if small else 10.0, 3.0 if small else 5.0, tag[1]) + (3.0 if small else 4.0)
	text(_bold, _ellipsis(_bold, str(m.when), mp, sx - gap - tx), Rect2(tx, ty + th, sx - gap - tx + 4.0, mh), mp, MUTED, LEFT)
	# The numbers.
	var sg := 2.0 if small else 8.0
	var cw := (stats_w - 2.0 * sg) / 3.0
	for i in m.stats.size():
		var s: Array = m.stats[i]
		var cx: float = sx + i * (cw + sg)
		var lp := clampf(44.0 / float(s[2]), 6.0, 8.0) if small else maxf(6.5, minf(9.5, minf(120.0 / float(s[2]), 62.0 / float(s[3]))))
		var lines := PackedStringArray([Words.upper(str(s[0]))])
		if not small and text_width(_bold, lines[0], lp) > cw + 1.0:
			lines = wrap_text(_bold, lines[0], lp, cw)
		var dp := 12.0 if small else 14.0
		var h := lines.size() * lp * 1.2 + dp * 1.2
		var sy := mid - h / 2.0
		for line in lines:
			text(_bold, line, Rect2(cx - 6.0, sy, cw + 12.0, lp * 1.2), lp, MUTED)
			sy += lp * 1.2
		# (Live cuts a number too wide for its column with dots; here it is set a little smaller.)
		var np := dp * minf(1.0, cw / maxf(1.0, text_width(_bold, str(s[1]), dp)))
		text(_bold, str(s[1]), Rect2(cx - 6.0, sy, cw + 12.0, dp * 1.2), np, OPT_INK)

## A small rounded tag, its left end at `at` and centred on its height. Its width.
func _tag(s: String, at: Vector2, px: float, pad: float, red := false) -> float:
	var w := text_width(_bold, s, px) + 2.0 * pad
	round_rect(Rect2(at.x, at.y - px * 0.65, w, px * 1.3), 6.0, Color("ffe1df") if red else LINE)
	text(_bold, s, Rect2(at.x, at.y - px * 0.65, w, px * 1.3), px, RED_TEXT if red else OPT_INK)
	return w

func _ellipsis(font: Font, s: String, px: float, w: float) -> String:
	if text_width(font, s, px) <= w + 0.5:
		return s
	var out := s
	while out.length() > 1 and text_width(font, out + "…", px) > w:
		out = out.left(-1)
	return out.strip_edges() + "…"

func _chevron(c: Vector2) -> void:
	var q := Transform2D(PI / 4.0, c)
	ci.draw_polyline(PackedVector2Array([q * Vector2(-4.0, -2.5), q * Vector2(2.5, -2.5), q * Vector2(2.5, 4.0)]), MUTED, 3.0, true)

# --- A match's details --------------------------------------------------------------------------------

func _draw_detail() -> void:
	var p := _view_pad()
	var x := _view.position.x + p.x
	var y := _view.position.y + p.y
	var end := _view.end.x - p.x
	var gap := 6.0 if _narrow else 8.0
	var bw := _back_button(Vector2(x, y + 0.5), str(detail.back), "back", _hits)
	x += bw + gap
	_draw_badge(detail.badge, Rect2(x, y, 40.0, 36.0), false)
	x += 40.0 + gap
	var dp := 10.0 if _narrow else 11.0
	var date_w := text_width(_bold, str(detail.when), dp)
	text(_bold, str(detail.when), Rect2(end - date_w - 4.0, y, date_w + 4.0, 36.0), dp, MUTED, RIGHT)
	var rw := text_width(_bold, str(detail.report), 11.0) if str(detail.report) != "" else 0.0
	var team_w := text_width(_bold, str(detail.team), 15.0)
	var room := end - date_w - gap - (rw + gap if rw > 0.0 else 0.0) - x - 4.0 - team_w
	var title := _ellipsis(_bold, str(detail.title), 15.0, room)
	var tw := text_width(_bold, title, 15.0)
	text(_bold, title, Rect2(x, y, tw + 4.0, 36.0), 15.0, OPT_INK, LEFT)
	text(_bold, str(detail.team), Rect2(x + tw + 4.0, y, team_w + 4.0, 36.0), 15.0, OPT_INK, LEFT)
	if rw > 0.0:
		# (margin-left auto on it and on the date: the free room is shared.)
		var from := x + tw + 4.0 + team_w
		var rx := from + (end - date_w - rw - from) / 2.0 if not _narrow else end - date_w - gap - rw
		text(_bold, str(detail.report), Rect2(rx, y, rw + 4.0, 36.0), 11.0, Color(RED_TEXT, 0.6 if _press == "report" else 1.0), LEFT)
		_hits.append(["report", Rect2(rx - 6.0, y, rw + 12.0, 36.0)])
	var note := _feedback if _feedback != "" else str(detail.get("friendsFailed", ""))
	var top := y + 44.0
	var bottom := _view.end.y - (10.0 if _narrow else 12.0) - (28.0 if note != "" else 0.0)
	var cols := Rect2(_view.position.x + p.x, top, _view.size.x - 2.0 * p.x, bottom - top)
	var card_w := cols.size.x if detail.solo else (cols.size.x - 10.0) / 2.0
	if not detail.solo:
		_draw_squad(Rect2(cols.position, Vector2(card_w, cols.size.y)))
	_draw_grid(Rect2(cols.end.x - card_w, cols.position.y, card_w, cols.size.y))
	if note != "":
		text(_medium, note, Rect2(cols.position.x, bottom + 8.0, cols.size.x, 20.0), 11.0, RED_TEXT, LEFT)
		if _feedback == "":
			var nx := cols.position.x + text_width(_medium, note, 11.0) + 6.0
			var nw := text_width(_medium, str(detail.retry), 11.0) + 12.0
			round_rect(Rect2(nx, bottom + 9.0, nw, 18.0), 5.0, LINE)
			text(_medium, str(detail.retry), Rect2(nx, bottom + 9.0, nw, 18.0), 11.0, OPT_INK)
			_hits.append(["friends", Rect2(nx, bottom + 9.0, nw, 18.0).grow(6.0)])

func _card(r: Rect2, title: String) -> Rect2:
	_outlined(r, 13.0, LINE, WHITE)
	var pad := Vector2(8.0, 6.0) if _narrow else Vector2(10.0, 8.0)
	var i := r.grow(-2.0).grow_individual(-pad.x, -pad.y, -pad.x, -pad.y)
	text(_bold, Words.upper(title), Rect2(i.position, Vector2(i.size.x, 12.6)), 10.5, MUTED, LEFT)
	return Rect2(i.position.x, i.position.y + 18.6, i.size.x, i.size.y - 18.6)

func _draw_squad(r: Rect2) -> void:
	var box := _card(r, str(detail.squadTitle))
	var squad: Array = detail.squad
	var total: float = 4.0 * (squad.size() - 1)
	for s in squad:
		total += 41.4 if s.you != "" else 37.4
	var spare := maxf(0.0, box.size.y - total) / squad.size()
	var y := box.position.y + spare / 2.0
	for i in squad.size():
		var s: Dictionary = squad[i]
		var you: bool = s.you != ""
		var h := 41.4 if you else 37.4
		var x := box.position.x + (4.0 if you else 0.0)
		var room_end := box.end.x - (4.0 if you else 0.0)
		if you:
			round_rect(Rect2(box.position.x, y, box.size.x, h), 9.0, Color("fff6ec"))
		if str(s.button) != "":
			var label := str(s.button)
			var bw := text_width(_bold, label, 10.0) + 14.0
			var b := Rect2(room_end - bw, y + h / 2.0 - 11.0, bw, 22.0)
			var off: bool = s.done or s.waiting or _adding.has(s.id)
			round_rect(b, 9.0, LINE if off else (Color("35992a") if _press == "add:%d" % i else Color("3fb42a")))
			text(_bold, label, b, 10.0, MUTED if off else WHITE)
			if not off:
				_hits.append(["add:%d" % i, b.grow(6.0)])
			room_end = b.position.x - 6.0
		if not you and str(s.id) != "":
			var open := Rect2(box.position.x - 4.0, y - 2.0, room_end - box.position.x + 6.0, h + 4.0)
			if _press == "mate:%d" % i:
				round_rect(open, 9.0, Color("edf1f4"))
			_hits.append(["mate:%d" % i, open])
		body.draw_circle(Vector2(x + 14.0, y + h / 2.0), 14.0, Color("d47a22"), true, -1.0, true)
		text(_bold, str(s.letter), Rect2(x - 4.0, y + h / 2.0 - 14.0, 36.0, 28.0), 14.0, WHITE)
		var nx := x + 34.0
		var ny := y + (2.0 if you else 0.0)
		var tag_w := text_width(_bold, str(s.you), 10.0) + 14.0 if you else 0.0
		var shown := _ellipsis(_bold, str(s.name), 12.5, room_end - nx - tag_w)
		text(_bold, shown, Rect2(nx, ny, room_end - nx + 4.0, 14.4), 12.5, OPT_INK, LEFT)
		if you:
			_tag(str(s.you), Vector2(nx + text_width(_bold, shown, 12.5) + 4.0, ny + 7.2), 10.0, 5.0)
		text(_bold, str(s.kos), Rect2(nx, ny + 19.4, room_end - nx, 16.0), 11.0, MUTED, LEFT)
		y += h + 4.0 + spare

func _draw_grid(r: Rect2) -> void:
	var box := _card(r, str(detail.matchTitle))
	var across := 3 if detail.solo else 2
	var down := 6 / across
	var cw := (box.size.x - 6.0 * (across - 1)) / across
	var ch := (box.size.y - 6.0 * (down - 1)) / down
	var gun: Variant = detail.get("gun")
	for i in detail.grid.size():
		var s: Array = detail.grid[i]
		var c := Rect2(box.position + Vector2((i % across) * (cw + 6.0), (i / across) * (ch + 6.0)), Vector2(cw, ch))
		round_rect(c, 9.0, Color("f2f4f6"))
		var y := c.get_center().y - 14.1
		_label(Words.upper(str(s[0])), Rect2(c.position.x + 8.0, y, cw - 16.0, 11.4), 9.5)
		var x := c.position.x + 8.0
		if gun is Dictionary and int(gun.cell) == i:
			var tex := _art("res://ui/profile/guns/%s.png" % gun.id)
			if tex:
				var ts := tex.get_size() * minf(30.0 / tex.get_size().x, 14.0 / tex.get_size().y)
				body.draw_texture_rect(tex, Rect2(Vector2(x, y + 11.4 + 2.4 + (14.0 - ts.y) / 2.0), ts), false)
				x += ts.x + 4.0
		var px := 14.0 * minf(1.0, (c.end.x - 6.0 - x) / maxf(1.0, text_width(_bold, str(s[1]), 14.0)))
		text(_bold, str(s[1]), Rect2(x, y + 11.4, c.end.x - x, 16.8), px, OPT_INK, LEFT)

# --- The name's colours ---------------------------------------------------------------------------------

func _tall_styles() -> bool:
	return size.x >= 720.0 and size.y >= 460.0

func _style_card() -> Rect2:
	var tall := _tall_styles()
	var room := size.x - maxf(12.0, safe_left) - maxf(12.0, safe_right)
	var w := minf(524.0 if tall else 488.0, room)
	var dots := _dot_rows(w)
	var dot := 42.0 if tall else 40.0
	var h := (50.0 if tall else 42.0) + _head_h() + 2.0 * (18.0 if tall else 14.0) + 12.0 + dots * dot + (dots - 1) * (14.0 if tall else 12.0) + (46.0 if tall else 44.0)
	var cx := (maxf(12.0, safe_left) + size.x - maxf(12.0, safe_right)) / 2.0
	var cy := (maxf(12.0, safe_top) + size.y - maxf(12.0, safe_bottom)) / 2.0
	return Rect2(cx - w / 2.0, cy - h / 2.0, w, h)

func _head_h() -> float:
	return 43.0 if _tall_styles() else 39.8

func _dot_rows(w: float) -> int:
	var tall := _tall_styles()
	var step := 52.0 if tall else 49.0
	var room := w - 2.0 * (25.0 if tall else 21.0) - 8.0
	return int(ceil(9.0 / minf(9.0, floorf((room + (10.0 if tall else 9.0)) / step))))

func _place_styles() -> void:
	if model.is_empty():
		return
	var tall := _tall_styles()
	var c := _style_card()
	var pad := 25.0 if tall else 21.0
	var side := 48.0 if tall else 44.0
	var look: Variant = null
	for choice in model.choices:
		if choice.id == _look and choice.from != "":
			look = choice
	_style_name.set_name_text(_bold, str(model.name), Rect2(c.position + Vector2(pad + side, pad - 1.0), Vector2(c.size.x - 2.0 * (pad + side), _head_h() - 3.0)), 28.0 if tall else 26.0, OPT_INK, look, ui_scale, true)

## Where each colour's dot goes (a row, or more on a narrow screen), and the button and X under and over them.
func _style_rects() -> Dictionary:
	var tall := _tall_styles()
	var c := _style_card()
	var pad := 25.0 if tall else 21.0
	var dot := 42.0 if tall else 40.0
	var step := Vector2(52.0, 56.0) if tall else Vector2(49.0, 52.0)
	var rows := _dot_rows(c.size.x)
	var across := int(ceil(9.0 / rows))
	var y := c.position.y + pad + _head_h() + (18.0 if tall else 14.0) + 6.0
	var dots := []
	for i in 9:
		var n := mini(across, 9 - (i / across) * across)
		var x := c.get_center().x - (n * step.x - (step.x - dot)) / 2.0 + (i % across) * step.x
		dots.append(Rect2(x, y + (i / across) * step.y, dot, dot))
	var label := str(model.done if model.premium else model.getPremium)
	var aw := maxf(172.0, text_width(_bold, label, 17.0 if tall else 16.0) + 53.0)
	var ah := 46.0 if tall else 44.0
	var xs := 40.0 if tall else 36.0
	return {"dots": dots, "label": label, "action": Rect2(c.get_center().x - aw / 2.0, c.end.y - pad - ah, aw, ah),
		"close": Rect2(c.end.x - 3.0 - (12.0 if tall else 10.0) - xs, c.position.y + 3.0 + (12.0 if tall else 10.0), xs, xs)}

func _draw_styles() -> void:
	ci = _styles
	var still := bool(GameSettings.get_value("reducedMotion"))
	var u := 1.0 if still else clampf(_styles_since / 0.18, 0.0, 1.0)
	var k := lerpf(0.9, 1.0, bezier(u, 0.3, 1.45, 0.55, 1.0))
	var c := _style_card()
	set_xf(Transform2D.IDENTITY)
	# (Only what is behind it fades in: a see-through card would show its own layers.)
	var fade := 1.0 if still else clampf(_styles_since / 0.14, 0.0, 1.0)
	_styles.draw_rect(Rect2(-size, size * 3.0), Color(26 / 255.0, 30 / 255.0, 33 / 255.0, 0.54 * fade))
	var xf := Transform2D(0.0, Vector2(k, k), 0.0, c.get_center() * (1.0 - k))
	set_xf(xf)
	_place_styles()
	_style_name.position = xf * _style_name.position
	_style_name.scale *= k
	round_rect(Rect2(c.position + Vector2(0, 3), c.size), 22.0, OPT_INK)
	round_rect(c, 22.0, OPT_INK)
	round_rect(c.grow(-3.0), 19.0, WHITE)
	var at := _style_rects()
	for pass_ in 2:
		for i in 9:
			var choice: Dictionary = model.choices[i]
			# (The picked one is drawn last: it stands over its neighbours.)
			if (str(choice.id) == _look) == (pass_ == 1):
				_draw_dot(at.dots[i], choice, str(choice.id) == _look, xf)
	set_xf(xf)
	var b: Rect2 = at.action
	var pressed := _press == "action"
	if pressed:
		b.position.y += 3.0
	else:
		round_rect(Rect2(b.position + Vector2(0, 3), b.size), 13.0, OPT_INK)
	var fill := GRASS if model.premium else ORANGE
	_outlined(b, 13.0, OPT_INK, (Color("58a847") if model.premium else Color("d9580e")) if pressed else fill, 2.5)
	text(_bold, str(at.label), b, 17.0 if _tall_styles() else 16.0, WHITE)
	draw_x(at.close, _press == "style-close")
	ci = body

func _draw_dot(r: Rect2, choice: Dictionary, on: bool, xf: Transform2D) -> void:
	var s := Vector2.ONE * (1.12 if on else 1.0)
	if str(choice.id) == _popped and _popped_since < 0.22 and not bool(GameSettings.get_value("reducedMotion")):
		# name-style-dot-pop.
		var t := _popped_since / 0.22
		var keys := [[0.0, Vector2(0.86, 0.8)], [0.38, Vector2(1.24, 1.18)], [0.68, Vector2(1.06, 1.14)], [1.0, Vector2(1.12, 1.12)]]
		for i in 3:
			if t >= keys[i][0] and t <= keys[i + 1][0]:
				s = (keys[i][1] as Vector2).lerp(keys[i + 1][1], bezier((t - keys[i][0]) / (keys[i + 1][0] - keys[i][0]), 0.25, 1.4, 0.5, 1.0))
	var c := r.get_center()
	var pressed: bool = not on and _press == "dot:" + str(choice.id)
	if pressed:
		c.y += 2.0
	set_xf(xf * Transform2D(0.0, s, 0.0, c))
	var rad := r.size.x / 2.0
	var ring := 3.5 if on else 0.0
	var drop := 1.0 if pressed else 3.0
	_styles.draw_circle(Vector2(0, drop), rad + ring, OPT_INK, true, -1.0, true)
	_styles.draw_circle(Vector2.ZERO, rad + ring, OPT_INK, true, -1.0, true)
	if on:
		_styles.draw_circle(Vector2.ZERO, rad, WHITE, true, -1.0, true)
	var inner := rad - 3.0
	if str(choice.from) == "":
		if on:
			_styles.draw_circle(Vector2.ZERO, inner, OPT_INK, true, -1.0, true)
			_styles.draw_circle(Vector2.ZERO, inner - 2.5, WHITE, true, -1.0, true)
		else:
			_styles.draw_circle(Vector2.ZERO, inner, WHITE, true, -1.0, true)
	else:
		# linear-gradient(135deg, from 50%, to 50%): split from the top right to the bottom left.
		_styles.draw_circle(Vector2.ZERO, inner, Color(str(choice.to)), true, -1.0, true)
		var pts := PackedVector2Array()
		for i in 25:
			var a := PI * 0.75 + PI * i / 24.0
			pts.append(Vector2(cos(a), sin(a)) * inner)
		_styles.draw_colored_polygon(pts, Color(str(choice.from)))
		_styles.draw_polyline(pts, Color(str(choice.from)), 0.6, true)
	if not model.premium and str(choice.from) != "":
		_draw_lock()

## LOCK_ICON: a white padlock with an ink edge, 17 px (20 units).
func _draw_lock() -> void:
	var s := 17.0 / 20.0
	var p := func(x: float, y: float) -> Vector2: return Vector2(x - 10.0, y - 10.0) * s
	var arc := PackedVector2Array([p.call(6.5, 9.0)])
	for i in 13:
		var a := PI + PI * i / 12.0
		arc.append(p.call(10.0 + cos(a) * 3.5, 6.8 + sin(a) * 3.5))
	arc.append(p.call(13.5, 9.0))
	_styles.draw_polyline(arc, OPT_INK, (2.2 + 3.4) * s, true)
	var box := Rect2(p.call(4.5, 9.0), Vector2(11.0, 8.0) * s)
	round_rect(box.grow(1.7 * s), 3.9 * s, OPT_INK)
	_styles.draw_polyline(arc, WHITE, 2.2 * s, true)
	round_rect(box, 2.2 * s, WHITE)

func _open_styles(open: bool) -> void:
	_styles_open = open
	_styles_since = 0.0
	_styles.visible = open
	_look = str(model.get("style", ""))
	_popped = ""
	_styles.queue_redraw()

func _pick(id: String) -> void:
	_popped = id
	_popped_since = 0.0
	_look = id
	if model.premium:
		sim.profile_do({"op": "style", "color": id if id != "" else null})
		model = sim.profile_view(save)
	redraw()

# --- Motion and input ---------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	super._process(delta)
	if not visible:
		return
	var d := minf(delta, 0.04)
	if _styles.visible and (_styles_since < 0.3 or _popped_since < 0.3):
		_styles_since += d
		_popped_since += d
		_styles.queue_redraw()
	if _form:
		_form_since += d
		_pane.queue_redraw()
	if _copied_until > 0 and Time.get_ticks_msec() >= _copied_until:
		_copied_until = 0
		_pane.queue_redraw()
	if _list.visible:
		if _rows_since < 2.0:
			_rows_since += d
			_list.queue_redraw()
		if not _dragging and absf(_list_to - _list_at) > 0.05:
			_list_at = lerpf(_list_to, _list_at, exp(-14.0 * d))
			_list.queue_redraw()
	if not on_matches and not _dragging and absf(_speed) > 4.0:
		_scroll = clampf(_scroll + _speed * d, 0.0, maxf(0.0, _content - _main.size.y))
		_speed *= exp(-5.0 * d)
		_pane.queue_redraw()

func _hit(p: Vector2) -> String:
	if _styles_open:
		var at := _style_rects()
		if (at.close as Rect2).grow(4.0).has_point(p):
			return "style-close"
		if (at.action as Rect2).grow(2.0).has_point(p):
			return "action"
		for i in 9:
			if (at.dots[i] as Rect2).grow(4.0).has_point(p):
				return "dot:" + str(model.choices[i].id)
		return "" if _style_card().has_point(p) else "style-close"
	if not _panel.has_point(p):
		return "backdrop"
	for i in range(_hits.size() - 1, -1, -1):
		if (_hits[i][1] as Rect2).has_point(p):
			return _hits[i][0]
	if not on_matches and _main.has_point(p):
		var q := p - _main.position + Vector2(0.0, _scroll)
		for i in range(_pane_hits.size() - 1, -1, -1):
			if (_pane_hits[i][1] as Rect2).has_point(q):
				return _pane_hits[i][0]
		return "pane"
	if _list.visible and Rect2(_list.position, _list.size).has_point(p):
		var i := int((p.y - _list.position.y + _list_at) / (_row_h + _gap))
		return "row:" + str(matches.rows[i].id) if i < matches.rows.size() else "list"
	return ""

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
	match kind:
		"down":
			_press = _hit(p)
			_press_at = p
			_last_y = p.y
			_last_ms = Time.get_ticks_msec()
			_dragging = false
			_speed = 0.0
			if _press != "field" and _press != "save" and _field.has_focus():
				_field.release_focus()
		"move":
			if _styles_open:
				return
			if not _dragging and absf(p.y - _press_at.y) > 6.0 and ((_list.visible and Rect2(_list.position, _list.size).has_point(_press_at)) or (not on_matches and _main.has_point(_press_at))):
				_dragging = true
				_press = ""
			if _dragging:
				var dy := _last_y - p.y
				var dt := maxf(0.001, (Time.get_ticks_msec() - _last_ms) / 1000.0)
				_speed = lerpf(_speed, dy / dt, 0.4)
				if on_matches:
					_list_at = clampf(_list_at + dy, 0.0, _list_max())
					_list_to = _list_at
				else:
					_scroll = clampf(_scroll + dy, 0.0, maxf(0.0, _content - _main.size.y))
				_last_y = p.y
				_last_ms = Time.get_ticks_msec()
		"up":
			var was := _press
			_press = ""
			if _dragging:
				_dragging = false
				if on_matches:
					# (scroll-snap: it comes to rest on a row.)
					var step := _row_h + _gap
					_list_to = clampf(roundf((_list_at + _speed * 0.2) / step) * step, 0.0, _list_max())
			elif was != "" and _hit(p) == was:
				tap(was)
	redraw()

## What a tap does (also the dev flag --profile-tap).
func tap(what: String) -> void:
	if what.begins_with("tab:"):
		_show_tab(what == "tab:1")
		sim.ui_sound("tab")
		return
	if what.begins_with("row:"):
		_show_tab(true)
		detail = sim.profile_match(what.substr(4), str(model.name))
		_feedback = ""
		sim.profile_do({"op": "friends"})
		sim.ui_sound("tap")
		redraw()
		return
	if what.begins_with("dot:"):
		_pick(what.substr(4))
		sim.ui_sound("tap")
		return
	if what.begins_with("filter:"):
		filter = what.substr(7)
		matches = sim.profile_matches(filter)
		_list_at = 0.0
		_list_to = 0.0
		_rows_since = 0.0
		layout()
		sim.ui_sound("tap")
		redraw()
		return
	if what.begins_with("add:"):
		var s: Dictionary = detail.squad[int(what.substr(4))]
		_adding[s.id] = true
		_feedback = ""
		sim.profile_do({"op": "add-friend", "id": s.id, "handle": s.handle})
		sim.ui_sound("tap")
		redraw()
		return
	if what.begins_with("mate:"):
		var s: Dictionary = detail.squad[int(what.substr(5))]
		sim.ui_sound("tap")
		view_player.emit(str(s.id), str(s.name))
		return
	match what:
		"close", "backdrop":
			close_popup()
			return
		"name":
			_open_styles(true)
		"pen":
			_set_form(not _form)
		"field":
			_field.grab_focus()
		"save":
			_save_name()
		"id":
			DisplayServer.clipboard_set(str(model.id))
			_copied_until = Time.get_ticks_msec() + 1400
		"guest":
			save_progress.emit()
		"retry":
			sim.profile_do({"op": "matches"})
			matches = sim.profile_matches(filter)
		"friends":
			sim.profile_do({"op": "friends"})
		"back":
			detail = {}
			_rows_since = 0.0
		"report":
			report_match.emit(str(detail.id), detail.players)
		"style-close":
			_open_styles(false)
		"action":
			var premium := bool(model.premium)
			_open_styles(false)
			if not premium:
				open_pass.emit()
		_:
			return
	sim.ui_sound("tap")
	redraw()

func _show_tab(second: bool) -> void:
	on_matches = second
	detail = {}
	_list_at = 0.0
	_list_to = 0.0
	_rows_since = 0.0
	redraw()
