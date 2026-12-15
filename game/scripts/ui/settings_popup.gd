# The settings popup (live ui/screens/settings.ts, index.html #settingsScreen, styles/settings.css
# landscape-phone layout), measured on the live page (tools/ref/live-shots.mjs MENU=1): a white
# panel with an ink edge over the dimmed game, the title, Leave match (from a match's gear button)
# and the X in the header, the tabs in a column on the left, the tab's rows on the right. Every
# change is saved and applied the moment it is made; there is no Save button.
class_name SettingsPopup
extends PopupScreen

## Leave match (only offered from a match).
signal leave
## A setting changed (already saved): `key` is its name in GameSettings.
signal changed(key: String)
## Settings > Game > Notifications flipped (app.gd asks iOS permission / opens iOS Settings if denied).
signal notifications_toggled(on: bool)
## Help's first row (the lobby only).
signal play_tutorial
## "Edit button layout" and "Report a bug": what opens over the popup (app.gd, match_view.gd).
signal edit_controls
signal report_bug
## A new language is chosen (already saved): the game starts again in it.
signal language_picked

const LEAVE_RED := Color("e2483d")
const LEAVE_PRESSED := Color("c93d33")
const SEA_LIGHT := Color("d6eff3")
const SWITCH_OFF := Color("cfd5d9")
const SUPPORT_EMAIL := "rumbleisle@gmail.com"
const LINKS := {
	"support": "mailto:" + SUPPORT_EMAIL,
	"help": "https://frontier-drop-web.fly.dev/support.html",
	"privacy": "https://frontier-drop-web.fly.dev/privacy.html",
	"terms": "https://frontier-drop-web.fly.dev/terms.html",
	"credits": "https://frontier-drop-web.fly.dev/credits.html",
}

## (Account: only in the lobby, in a build with a server.)
var TABS: Array = ["game", "controls", "audio", "graphics", "help"]
const TAB_NAMES := {"game": "Game", "controls": "Controls", "audio": "Audio", "graphics": "Graphics", "account": "Account", "help": "Help"}

## Leave match in the header (opened from a match's gear button).
var in_match := true
## False while the match can't be left (firstMatch.ts canLeaveMatch): no Leave match.
var can_leave := true
var tab := "game"
## The lobby gives it for the Account tab.
var sim: SimBridge
var account := AccountPane.new()
## iOS notification permission as last read (settings.ts setNotifications: switch is on only when wanted && allowed).
var notifications_allowed := false

var _bold: FontFile
var _medium: FontFile
var _panel := Rect2()
var _close := Rect2()
var _leave := Rect2()
var _tabs_box := Rect2()
var _main := Rect2()          # the page's scrolling area (CSS px, the popup's own)
var _pane: Control            # clips the page to _main
var _rows: Array = []         # this tab's rows: {kind, key, label, small, rect, ...}
var _hint := ""
var _hint_y := 0.0
var _hint_lines := PackedStringArray()
var _content_h := 0.0
var _scroll := 0.0
var _press := ""              # what the finger came down on
var _press_at := Vector2.ZERO
var _dragging := ""           # a slider's key while its thumb is held
var _scrolling := false
var _row_pad := 6.0
var _tab_row: Array = []      # the tabs' boxes when they are a row (tablets)
var _knobs := {}              # switch key -> [position 0..1, velocity]
var _lang_open := false
var _lang_menu: Control       # the languages' list under its button (.opt-select__menu)
var _lang_list: Control       # clips its options
var _lang_scroll := 0.0
var _lang_since := 1.0
var _lang_turn := 0.0         # the button's chevron, 0 down .. 1 up (160 ms)

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_medium = load("res://ui/mplus-rounded-1c-500-latin.woff2")
	account.pop = self
	_offer_account()
	_pane = Control.new()
	_pane.clip_contents = true
	_pane.mouse_filter = Control.MOUSE_FILTER_IGNORE
	super._ready()
	body.add_child(_pane)
	_pane.draw.connect(_draw_pane)
	_lang_menu = Control.new()
	_lang_list = Control.new()
	_lang_list.clip_contents = true
	for c in [_lang_menu, _lang_list]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lang_menu.hide()
	body.add_child(_lang_menu)
	_lang_menu.add_child(_lang_list)
	_lang_menu.draw.connect(_draw_lang_menu)
	_lang_list.draw.connect(_draw_lang_list)
	notifications_allowed = NativeNotifications.status() == "granted"
	show_tab("game")

## Over 560 px tall (tablets) live's landscape-phone block doesn't apply: a 520 px card with the tabs
## in a row under the header.
func _card() -> bool:
	return size.y > 560.0

func layout() -> void:
	if _card():
		_layout_card()
		return
	# .settings-screen: padding max(8, safe top/bottom) max(12, safe sides); the panel min(760, 100%)
	# wide and the full height, centred.
	var left := maxf(12.0, safe_left)
	var right := maxf(12.0, safe_right)
	var top := maxf(8.0, safe_top)
	var bottom := maxf(8.0, safe_bottom)
	var avail := size.x - left - right
	var pw := minf(760.0, avail)
	_panel = Rect2(left + (avail - pw) / 2.0, top, pw, size.y - top - bottom)
	var inner := _panel.grow(-3.0)
	# .opt-header: 52 tall (44 without Leave match), padding 8 12 0 18; the X 36 square, Leave match 12 px before it.
	var header_y := inner.position.y + 8.0
	var row_h := 44.0 if in_match else 36.0
	_close = Rect2(inner.end.x - 12.0 - 36.0, header_y + (row_h - 36.0) / 2.0, 36, 36)
	var leave_w := text_width(_bold, Words.t("Leave match"), 15) + 28.0 + 6.0
	_leave = Rect2(_close.position.x - 12.0 - leave_w, header_y, leave_w, 44)
	# .opt-side: minmax(190px, 32%), padding 8 0 12 12; the tab column: 4 px padding, 34 px tabs 4 apart.
	var side_w := maxf(190.0, inner.size.x * 0.32)
	var body_y := header_y + row_h
	_tabs_box = Rect2(inner.position.x + 12.0, body_y + 8.0, side_w - 12.0, 8.0 + 34.0 * TABS.size() + 4.0 * (TABS.size() - 1))
	# .opt-main: padding 0 14 12.
	var main_x := inner.position.x + side_w
	_main = Rect2(main_x, body_y, inner.end.x - main_x, inner.end.y - body_y)
	_pane.position = _main.position
	_pane.size = _main.size
	_build_rows()

## settings.css without its phone block: padding 12, min(520, 100%) x min(640, 100%), centred; the
## header padded 12 12 0 18 round a 44 px row (40 without Leave match), the tabs' box 12 px under it
## (4 px padding, 38 px tabs sharing the room), the page padded 4 16 16.
func _layout_card() -> void:
	var left := maxf(12.0, safe_left)
	var right := maxf(12.0, safe_right)
	var top := maxf(12.0, safe_top)
	var bottom := maxf(12.0, safe_bottom)
	var room := Vector2(size.x - left - right, size.y - top - bottom)
	var ps := Vector2(minf(520.0, room.x), minf(640.0, room.y))
	_panel = Rect2(Vector2(left, top) + (room - ps) / 2.0, ps)
	var inner := _panel.grow(-3.0)
	var row_h := 44.0 if in_match else 40.0
	var header_y := inner.position.y + 12.0
	_close = Rect2(inner.end.x - 12.0 - 40.0, header_y + (row_h - 40.0) / 2.0, 40, 40)
	var leave_w := text_width(_bold, Words.t("Leave match"), 15) + 28.0 + 6.0
	_leave = Rect2(_close.position.x - 12.0 - leave_w, header_y, leave_w, 44)
	_tabs_box = Rect2(inner.position.x + 16.0, header_y + row_h + 12.0, inner.size.x - 32.0, 46.0)
	var total := 0.0
	var widths := []
	for t in TABS:
		widths.append(text_width(_bold, Words.t(TAB_NAMES[t]), 15) + 12.0)
		total += widths[-1]
	var spare := (_tabs_box.size.x - 8.0 - 4.0 * (TABS.size() - 1) - total) / TABS.size()
	_tab_row.clear()
	var x := _tabs_box.position.x + 4.0
	for w in widths:
		_tab_row.append(Rect2(x, _tabs_box.position.y + 4.0, w + spare, 38.0))
		x += w + spare + 4.0
	_main = Rect2(inner.position.x, _tabs_box.end.y, inner.size.x, inner.end.y - _tabs_box.end.y)
	_pane.position = _main.position
	_pane.size = _main.size
	_build_rows()

func _offer_account() -> void:
	account.refresh()
	var has := not in_match and not account.model.is_empty()
	TABS = ["game", "controls", "audio", "graphics", "account", "help"] if has else ["game", "controls", "audio", "graphics", "help"]
	if not has and tab == "account":
		tab = "game"

## The account's news, and what its buttons' server calls answered (app.gd _account_poll).
func refresh() -> void:
	_offer_account()
	layout()
	body.queue_redraw()
	_pane.queue_redraw()

func answer(a: Dictionary) -> void:
	account.answer(a)

## The rows of a tab (index.html's panes), laid out as the compact landscape CSS does.
func show_tab(name: String) -> void:
	if not (name in TABS):
		return
	tab = name
	_scroll = 0.0
	_open_languages(false)
	account.shown()
	_build_rows()
	body.queue_redraw()
	_pane.queue_redraw()

func _build_rows() -> void:
	var rows: Array = []
	_hint = ""
	match tab:
		"game":
			rows = [
				{"kind": "switch", "key": "vibrationEnabled", "label": "Vibration"},
				{"kind": "switch", "key": "reducedMotion", "label": "Reduced motion", "small": "Less screen shake and fewer flashes"},
			]
			if NativeNotifications.available():
				rows.append({"kind": "switch", "key": "notifications", "label": "Notifications", "small": "Season news and at most one reminder a day"})
			# (A new language starts the game again: in the lobby only, never mid-match.)
			if not in_match:
				rows.push_front({"kind": "language", "key": "language", "label": "Language"})
		"controls":
			rows = [
				{"kind": "link", "key": "edit", "label": "Edit button layout"},
				{"kind": "choice", "key": "moveStick", "label": "Move stick", "small": "Floating: appears where your left thumb lands",
					"options": [["fixed", "Fixed"], ["floating", "Floating"]]},
				{"kind": "choice", "key": "aimStick", "label": "Aim & shoot stick", "small": "Floating: appears where your right thumb lands",
					"options": [["fixed", "Fixed"], ["floating", "Floating"]]},
				{"kind": "slider", "key": "aimSensitivity", "label": "Aim sensitivity", "min": 0.6, "max": 1.6, "step": 0.05},
			]
		"audio":
			rows = [
				{"kind": "slider", "key": "musicVolume", "label": "Music", "min": 0.0, "max": 1.0, "step": 0.05},
				{"kind": "slider", "key": "sfxVolume", "label": "Sound effects", "min": 0.0, "max": 1.0, "step": 0.05},
			]
		"graphics":
			rows = [
				{"kind": "choice", "key": "graphicsQuality", "label": "Quality",
					"options": [["auto", "Auto"], ["low", "Low"], ["medium", "Medium"], ["high", "High"]]},
				{"kind": "choice", "key": "frameRate", "label": "Frame rate", "small": "30 saves battery", "options": [[30, "30"], [60, "60"]]},
			]
			_hint = "Changes apply right away. Edge smoothing changes after the game restarts."
		"help":
			rows = [] if in_match else [{"kind": "link", "key": "tutorial", "label": "Play the tutorial again"}]
			rows += [
				{"kind": "link", "key": "bug", "label": "Report a bug", "small": "Tell us what went wrong, with a photo if you like"},
				{"kind": "link", "key": "support", "label": "Contact support"},
				{"kind": "link", "key": "help", "label": "Help & support"},
				{"kind": "link", "key": "privacy", "label": "Privacy Policy"},
				{"kind": "link", "key": "terms", "label": "Terms of Service"},
				{"kind": "link", "key": "credits", "label": "Credits & licenses"},
			]
	var card := _card()
	var side_pad := 16.0 if card else 14.0
	var x := _main.position.x + side_pad
	var w := _main.size.x - 2.0 * side_pad
	var y := _main.position.y + (4.0 if card else 0.0)
	# .opt-row's own padding (8; 6 on phones).
	_row_pad = 8.0 if card else 6.0
	for row in rows:
		var has_small: bool = row.has("small")
		# .opt-row: min 48, padding 6 2, 2 px line under; a second line makes it 57; segments 58.
		var h := 57.0 if has_small else 48.0
		if row.kind == "choice":
			h = 58.0
		if card:
			h = 62.0 if row.kind == "choice" else (61.0 if has_small else 56.0)
		if has_small:
			# The small line breaks before what stands at the row's right end, 12 px from it.
			var beside := 64.0 if row.kind == "switch" else 16.0
			if row.kind == "choice":
				beside = 10.0
				for o in row.options:
					beside += maxf(52.0, text_width(_bold, Words.t(o[1]), 15) + 20.0)
			row.lines = wrap_text(_medium, Words.t(row.small), 12, w - 4.0 - 12.0 - beside)
			# Live's row: 23 + 2 + 18 a line, its padding and the line under it.
			h = maxf(h, 25.0 + 18.0 * row.lines.size() + 2.0 * _row_pad + 2.0)
		if row.kind == "language":
			# .opt-select__trigger: 40 tall, at least 148 wide; its name, 10 px, a 16 px chevron.
			h = 58.0 if card else 54.0
			var tw := maxf(148.0, ceilf(text_width(_bold, Words.name_of(), 15) + 57.0))
			row.button = Rect2(x + w - 2.0 - tw, y + _row_pad, tw, 40.0)
		row.rect = Rect2(x, y, w, h)
		if row.kind == "choice":
			var opts: Array = []
			var total := 0.0
			for o in row.options:
				var ow := maxf(52.0, text_width(_bold, Words.t(o[1]), 15) + 20.0)
				opts.append(ow)
				total += ow
			# .opt-segments: 2 px edge (as drawn), 3 px padding, radius 12; right-aligned, centred.
			var box_w := total + 10.0
			var seg := Rect2(x + w - 2.0 - box_w, y + _row_pad + (h - 2.0 * _row_pad - 2.0 - 44.0) / 2.0, box_w, 44)
			row.segments = seg
			var ox := seg.position.x + 5.0
			var cells: Array = []
			for ow in opts:
				cells.append(Rect2(ox, seg.position.y + 5.0, ow, 34))
				ox += ow
			row.cells = cells
		elif row.kind == "slider":
			var lw := maxf(84.0, text_width(_bold, Words.t(row.label), 16))
			var tx := x + 2.0 + lw + 12.0
			row.track = Rect2(tx, y + (h - 2.0) / 2.0 - 6.0, x + w - 2.0 - 40.0 - 12.0 - tx, 12)
			row.value_box = Rect2(x + w - 2.0 - 40.0, y + (h - 2.0) / 2.0 - 17.0, 40, 34)
		y += h
	_hint_y = y + 10.0
	_hint_lines = wrap_text(_medium, Words.t(_hint), 12, _main.size.x - 32.0) if _hint != "" else PackedStringArray()
	_content_h = y - _main.position.y + (10.0 + 16.2 * _hint_lines.size() if _hint != "" else 0.0)
	if tab == "help":
		_content_h += 26.0
	_content_h += 16.0 if card else 12.0
	_rows = rows

func _value(key: String) -> Variant:
	if key == "frameRate" and int(GameSettings.get_value(key)) == 0:
		return GraphicsQuality.default_rate()
	if key == "notifications":
		return bool(GameSettings.get_value("notifications")) and notifications_allowed
	return GameSettings.get_value(key)

## settings.ts setNotifications: on only while the player wants them and iOS allows them.
func set_notifications(allowed: bool) -> void:
	notifications_allowed = allowed
	if _pane != null:
		_pane.queue_redraw()

func _change(key: String, v: Variant) -> void:
	if GameSettings.values.is_empty():
		GameSettings.load_saved()
	GameSettings.values[key] = v
	GameSettings.save()
	changed.emit(key)

# --- Drawing ------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	var dirty := false
	super._process(delta)
	if tab == "account" and account.step(delta):
		_pane.queue_redraw()
	# The elastic switch (elasticSwitch.ts): the knob springs to its end (stiffness 700, damping 30).
	for key in _knobs:
		var k: Array = _knobs[key]
		var goal := 1.0 if bool(_value(key)) else 0.0
		if absf(k[0] - goal) > 0.001 or absf(k[1]) > 0.001:
			var dt := minf(delta, 1.0 / 30.0)
			k[1] += (-700.0 * (k[0] - goal) - 30.0 * k[1]) * dt
			k[0] += k[1] * dt
			dirty = true
		elif k[0] != goal:
			k[0] = goal
			dirty = true
	var turn := move_toward(_lang_turn, 1.0 if _lang_open else 0.0, 1.0 if GameSettings.get_value("reducedMotion") else delta / 0.16)
	if turn != _lang_turn:
		_lang_turn = turn
		dirty = true
	_move_lang_menu(delta)
	if dirty:
		_pane.queue_redraw()

func open_popup() -> void:
	notifications_allowed = NativeNotifications.status() == "granted"
	super.open_popup()
	show_tab("game")

func _draw_body() -> void:
	round_rect(_panel, 20.0, OPT_INK)
	round_rect(_panel.grow(-3.0), 17.0, WHITE)
	var inner := _panel.grow(-3.0)
	text(_bold, Words.t("Settings"), Rect2(inner.position.x + 18.0, inner.position.y + (12.0 if _card() else 8.0), 300, 44.0 if in_match else (40.0 if _card() else 36.0)), 22 if _card() else 20, OPT_INK, HORIZONTAL_ALIGNMENT_LEFT)
	if in_match and can_leave:
		round_rect(_leave, 12.0, OPT_INK)
		round_rect(_leave.grow(-3.0), 9.0, LEAVE_PRESSED if _press == "leave" else LEAVE_RED)
		text(_bold, Words.t("Leave match"), _leave, 15, WHITE)
	draw_x(_close, _press == "close")
	round_rect(_tabs_box, 14.0, LINE)
	for i in TABS.size():
		var r := _tab_rect(i)
		var on: bool = TABS[i] == tab
		if on:
			round_rect(r, 10.0, OPT_INK)
		elif _press == "tab:" + TABS[i]:
			round_rect(r, 10.0, PRESSED.darkened(0.06))
		text(_bold, Words.t(TAB_NAMES[TABS[i]]), Rect2(r.position.x + 6.0, r.position.y, r.size.x - 12.0, r.size.y), 15, WHITE if on else OPT_INK, HORIZONTAL_ALIGNMENT_CENTER if _card() else HORIZONTAL_ALIGNMENT_LEFT)

func _tab_rect(i: int) -> Rect2:
	if _card():
		return _tab_row[i]
	return Rect2(_tabs_box.position.x + 4.0, _tabs_box.position.y + 4.0 + 38.0 * i, _tabs_box.size.x - 8.0, 34)

## The tab's rows, in the clipped page (drawn in the popup's coordinates, moved by the scroll).
func _draw_pane() -> void:
	ci = _pane
	set_xf(Transform2D(0.0, Vector2(-_main.position.x, -_main.position.y - _scroll)))
	for row in _rows:
		_draw_row(row)
	if tab == "account":
		var pad := 16.0 if _card() else 14.0
		var end := account.draw(_main.position.x + pad, _main.position.y + (4.0 if _card() else 0.0), _main.size.x - 2.0 * pad)
		_content_h = end - _main.position.y + (16.0 if _card() else 12.0)
	for i in _hint_lines.size():
		text(_medium, _hint_lines[i], Rect2(_main.position.x + 16.0, _hint_y + 16.2 * i, _main.size.x - 32.0, 16.2), 12, MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	if tab == "help":
		var y := (_rows[-1].rect as Rect2).end.y + 10.0
		text(_medium, "Rumble Isle · Godot test build · %s" % Engine.get_version_info().string, Rect2(_main.position.x + 16.0, y, _main.size.x - 32.0, 16.2), 12, Color(MUTED, 0.6), HORIZONTAL_ALIGNMENT_LEFT)
	set_xf(Transform2D.IDENTITY)
	ci = body

func _draw_row(row: Dictionary) -> void:
	var r: Rect2 = row.rect
	if _press == "row:" + str(row.key) and row.kind == "link":
		_pane.draw_rect(Rect2(r.position, r.size - Vector2(0, 2)), PRESSED)
	_pane.draw_rect(Rect2(r.position.x, r.end.y - 2.0, r.size.x, 2.0), LINE)
	var label: String = Words.t(row.label)
	var content_h := r.size.y - 2.0 * _row_pad - 2.0
	if row.has("small"):
		var lines: PackedStringArray = row.lines
		var top := r.position.y + _row_pad + (content_h - 25.0 - 18.0 * lines.size()) / 2.0
		text(_bold, label, Rect2(r.position.x + 2.0, top, r.size.x, 23), 16, OPT_INK, HORIZONTAL_ALIGNMENT_LEFT)
		for i in lines.size():
			text(_medium, lines[i], Rect2(r.position.x + 2.0, top + 25.0 + 18.0 * i, r.size.x, 18), 12, MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	else:
		text(_bold, label, Rect2(r.position.x + 2.0, r.position.y + _row_pad + (content_h - 23.0) / 2.0, r.size.x, 23), 16, OPT_INK, HORIZONTAL_ALIGNMENT_LEFT)
	var mid := r.position.y + _row_pad + content_h / 2.0
	match row.kind:
		"switch":
			_draw_switch(Rect2(r.end.x - 2.0 - 64.0, mid - 16.0, 64, 32), row.key)
		"link":
			_draw_chevron(Vector2(r.end.x - 2.0 - 6.0 - 5.0, mid))
		"language":
			var b: Rect2 = row.button
			round_rect(b, 12.0, OPT_INK)
			round_rect(b.grow(-2.5), 9.5, SEA_LIGHT if _lang_open else (PRESSED if _press == "row:language" else WHITE))
			text(_bold, Words.name_of(), Rect2(b.position.x + 16.5, b.position.y, b.size.x - 16.5 - 14.5 - 26.0, b.size.y), 15, OPT_INK, HORIZONTAL_ALIGNMENT_LEFT)
			var turned := Transform2D(-PI * ease_out(_lang_turn), Vector2(b.end.x - 14.5 - 8.0, b.get_center().y))
			_pane.draw_polyline(PackedVector2Array([turned * Vector2(-4.5, -2.0), turned * Vector2(0, 2.5), turned * Vector2(4.5, -2.0)]), OPT_INK, 2.6, true)
		"choice":
			var seg: Rect2 = row.segments
			round_rect(seg, 12.0, OPT_INK)
			round_rect(seg.grow(-2.0), 10.0, WHITE)
			var current: Variant = _value(row.key)
			for i in row.options.size():
				var cell: Rect2 = row.cells[i]
				var on: bool = str(row.options[i][0]) == str(current)
				if on:
					round_rect(cell, 8.0, OPT_INK)
				text(_bold, Words.t(row.options[i][1]), cell, 15, WHITE if on else OPT_INK)
		"slider":
			var track: Rect2 = row.track
			var v := float(_value(row.key))
			var f := clampf((v - row.min) / (row.max - row.min), 0.0, 1.0)
			draw_slider(track, f)
			var shown := ("%.2f" % v) if row.key == "aimSensitivity" else str(int(round(v * 100.0)))
			text(_bold, shown, row.value_box, 15, OPT_INK, HORIZONTAL_ALIGNMENT_RIGHT)

## .opt-select__menu: the languages, each in its own name, the player's one with a green check; under
## the button (over it when there is little room), clamped to the panel (positionLanguageMenu).
func _open_languages(on: bool) -> void:
	if _lang_menu == null or on == _lang_open:
		return
	_lang_open = on
	_lang_since = 0.0
	_press = ""
	if sim:
		sim.ui_sound("open" if on else "close")
	if not on:
		return
	var b := Rect2()
	for row in _rows:
		if row.kind == "language":
			b = row.button
	b.position.y -= _scroll
	var w := maxf(b.size.x, 200.0)
	var left := clampf(b.end.x - w, maxf(12.0, safe_left), size.x - maxf(12.0, safe_right) - w)
	var below := _panel.end.y - 10.0 - (b.end.y + 6.0)
	var above := b.position.y - 6.0 - (_panel.position.y + 10.0)
	var up := below < 180.0 and above > below
	var full := 18.0 + 38.0 * Words.LANGUAGES.size() + 3.0 * (Words.LANGUAGES.size() - 1)
	var h := minf(full, maxf(100.0, floorf(minf(344.0, above if up else below))))
	_lang_menu.position = Vector2(roundf(left), roundf(b.position.y - 6.0 - h if up else b.end.y + 6.0))
	_lang_menu.size = Vector2(roundf(w), h)
	_lang_menu.pivot_offset = Vector2(_lang_menu.size.x, h if up else 0.0)
	_lang_list.position = Vector2(3, 3)
	_lang_list.size = _lang_menu.size - Vector2(6, 6)
	# (The picked one is scrolled into sight.)
	_lang_scroll = 0.0
	for i in Words.LANGUAGES.size():
		if Words.LANGUAGES[i][0] == Words.code:
			_lang_scroll = maxf(0.0, _lang_option(i).end.y - _lang_list.size.y)
	_lang_menu.show()
	_lang_menu.queue_redraw()
	_lang_list.queue_redraw()

func _lang_option(i: int) -> Rect2:
	return Rect2(6.0, 6.0 + 41.0 * i, _lang_menu.size.x - 18.0, 38.0)

## motion.css motion-menu-in / -out: in .16 s from 88% at its corner and just past full size, out .12 s to 94%.
func _move_lang_menu(delta: float) -> void:
	if not _lang_menu.visible or (_lang_open and _lang_since > 0.3):
		return
	_lang_since += minf(delta, 0.04)
	var still := bool(GameSettings.get_value("reducedMotion"))
	var s := 1.0
	if _lang_open:
		var v := clampf(_lang_since / 0.16, 0.0, 1.0)
		var in_now := bezier(v, 0.3, 1.4, 0.55, 1.0)
		_lang_menu.modulate.a = clampf(in_now, 0.0, 1.0)
		s = lerpf(0.88, 1.0, in_now)
	else:
		var u := clampf(_lang_since / 0.12, 0.0, 1.0)
		var out_now := bezier(u, 0.5, 0.0, 0.75, 0.4)
		_lang_menu.modulate.a = 1.0 - out_now
		s = lerpf(1.0, 0.94, out_now)
		if u >= 1.0:
			_lang_menu.hide()
	_lang_menu.scale = Vector2.ONE * (1.0 if still else s)

func _draw_lang_menu() -> void:
	ci = _lang_menu
	set_xf(Transform2D.IDENTITY)
	var r := Rect2(Vector2.ZERO, _lang_menu.size)
	round_rect(r, 16.0, OPT_INK)
	round_rect(r.grow(-3.0), 13.0, WHITE)
	ci = body

func _draw_lang_list() -> void:
	ci = _lang_list
	set_xf(Transform2D(0.0, Vector2(0.0, -_lang_scroll)))
	for i in Words.LANGUAGES.size():
		var r := _lang_option(i)
		var on: bool = Words.LANGUAGES[i][0] == Words.code
		if on or _press == "lang:%d" % i:
			round_rect(r, 10.0, SEA_LIGHT if on else PRESSED)
		text(_bold, Words.LANGUAGES[i][1], Rect2(r.position.x + 12.0, r.position.y, r.size.x - 54.0, r.size.y), 15, OPT_INK, HORIZONTAL_ALIGNMENT_LEFT)
		if on:
			var c := Vector2(r.end.x - 10.0 - 11.0, r.get_center().y)
			_lang_list.draw_circle(c, 11.0, GRASS, true, -1.0, true)
			var k := 13.0 / 16.0
			var tick := PackedVector2Array([c + Vector2(-4.5, 0.5) * k, c + Vector2(-1.5, 3.5) * k, c + Vector2(4.5, -3.0) * k])
			_lang_list.draw_polyline(tick, WHITE, 2.6 * k, true)
	set_xf(Transform2D.IDENTITY)
	ci = body

func _pick_language(i: int) -> void:
	_open_languages(false)
	if Words.LANGUAGES[i][0] == Words.code:
		return
	GameSettings.values.language = Words.LANGUAGES[i][0]
	GameSettings.save()
	language_picked.emit()

## settings.css .opt-switch: a 64 x 32 pill, grey off and grass on, a 26 px white knob with a light ring.
func _draw_switch(r: Rect2, key: String) -> void:
	if not _knobs.has(key):
		_knobs[key] = [1.0 if bool(_value(key)) else 0.0, 0.0]
	var k: float = _knobs[key][0]
	round_rect(r, 16.0, SWITCH_OFF.lerp(GRASS, clampf(k, 0.0, 1.0)))
	var c := Vector2(r.position.x + 3.0 + 13.0 + k * 32.0, r.get_center().y)
	# (a 2 px ring of rgba(54, 60, 64, 0.16) over white)
	_pane.draw_circle(c, 13.0, Color(222.8 / 255.0, 223.8 / 255.0, 224.4 / 255.0), true, -1.0, true)
	_pane.draw_circle(c, 11.0, WHITE, true, -1.0, true)

## .opt-link__chevron: a 10 px square's top and right edges (3 px) turned 45 degrees.
func _draw_chevron(c: Vector2) -> void:
	var xf := Transform2D(PI / 4.0, c)
	var pts := PackedVector2Array([xf * Vector2(-5.0, -3.5), xf * Vector2(3.5, -3.5), xf * Vector2(3.5, 5.0)])
	_pane.draw_polyline(pts, OPT_INK, 3.0, true)

# --- Input --------------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if not visible or _closing:
		return
	var p := Vector2.ZERO
	var kind := ""
	if event is InputEventScreenTouch:
		p = event.position
		kind = "down" if event.pressed else "up"
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		p = event.position
		kind = "down" if event.pressed else "up"
	elif event is InputEventScreenDrag:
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
			if _lang_open and not _press.begins_with("lang") and _press != "row:language":
				var on := _press
				_open_languages(false)
				_press = on
			_press_at = p
			_scrolling = false
			if _press.begins_with("slider:"):
				_dragging = _press.substr(7)
				_slide(_dragging, p)
		"move":
			if _dragging != "":
				_slide(_dragging, p)
			elif _press.begins_with("lang"):
				var most := maxf(0.0, _lang_option(Words.LANGUAGES.size() - 1).end.y + 6.0 - _lang_list.size.y)
				var by := p.y - _press_at.y
				if most > 0.0 and (_press == "lang" or absf(by) > 6.0):
					_press = "lang"
					_press_at = p
					_lang_scroll = clampf(_lang_scroll - by, 0.0, most)
			elif _press.begins_with("row:") or _press.begins_with("acc:") or _press.begins_with("cell:") or _press == "pane" or _scrolling:
				var dy := p.y - _press_at.y
				if _scrolling or absf(dy) > 6.0:
					var max_scroll := maxf(0.0, _content_h - _main.size.y)
					if max_scroll > 0.0:
						_scrolling = true
						_press = ""
						_scroll = clampf(_scroll - dy, 0.0, max_scroll)
						_press_at = p
						_pane.queue_redraw()
		"up":
			var was := _press
			_press = ""
			if _dragging != "":
				var key := _dragging
				_dragging = ""
				_change(key, _value(key))
			elif not _scrolling and was != "" and _hit(p) == was:
				_activate(was)
			_scrolling = false
	body.queue_redraw()
	_pane.queue_redraw()
	_lang_list.queue_redraw()

func _hit(p: Vector2) -> String:
	if _lang_open:
		# (A touch beside the list only closes it, and goes on to what it touched, as live's.)
		if Rect2(_lang_menu.position, _lang_menu.size).has_point(p):
			var at := p - _lang_menu.position - Vector2(3, 3 - _lang_scroll)
			for i in Words.LANGUAGES.size():
				if _lang_option(i).has_point(at):
					return "lang:%d" % i
			return "lang"
	if not _panel.has_point(p):
		return "backdrop"
	if _close.grow(4.0).has_point(p):
		return "close"
	if in_match and can_leave and _leave.has_point(p):
		return "leave"
	for i in TABS.size():
		if _tab_rect(i).has_point(p):
			return "tab:" + TABS[i]
	if _main.has_point(p):
		var q := p + Vector2(0, _scroll)
		if tab == "account":
			var on := account.hit(q)
			return "acc:" + on if on != "" else "pane"
		for row in _rows:
			var r: Rect2 = row.rect
			if not r.has_point(q):
				continue
			match row.kind:
				"slider":
					var t: Rect2 = row.track
					if Rect2(t.position.x - 8.0, r.position.y, t.size.x + 16.0, r.size.y).has_point(q):
						return "slider:" + row.key
				"choice":
					for i in row.cells.size():
						if (row.cells[i] as Rect2).grow(2.0).has_point(q):
							return "cell:%s:%d" % [row.key, i]
				_:
					return "row:" + row.key
		return "pane"
	return ""

func _slide(key: String, p: Vector2) -> void:
	for row in _rows:
		if row.key != key:
			continue
		var t: Rect2 = row.track
		var v: float = row.min + slider_at(t, p.x) * (row.max - row.min)
		v = snappedf(v, row.step)
		GameSettings.values[key] = clampf(v, row.min, row.max)
		_pane.queue_redraw()

func _activate(what: String) -> void:
	if what == "backdrop" or what == "close":
		close_popup()
	elif what == "leave":
		leave.emit()
	elif what.begins_with("tab:"):
		show_tab(what.substr(4))
	elif what.begins_with("lang:"):
		_pick_language(int(what.substr(5)))
	elif what == "row:language":
		_open_languages(not _lang_open)
	elif what.begins_with("acc:"):
		account.tap(what.substr(4))
		changed.emit("account")
	elif what.begins_with("cell:"):
		var parts := what.split(":")
		for row in _rows:
			if row.key == parts[1]:
				_change(row.key, row.options[int(parts[2])][0])
	elif what.begins_with("row:"):
		var key := what.substr(4)
		for row in _rows:
			if row.key != key:
				continue
			if row.kind == "switch":
				if key == "notifications":
					notifications_toggled.emit(not bool(_value(key)))
				else:
					_change(key, not bool(_value(key)))
			elif key == "tutorial":
				play_tutorial.emit()
			elif LINKS.has(key):
				OS.shell_open(LINKS[key])
			elif key == "edit":
				edit_controls.emit()
			elif key == "bug":
				report_bug.emit()
