# A player's public profile (live ui/components/friendProfile.ts, styles/friend-profile.css): the character on a
# sky-blue stage with the rank under it, the career's six numbers counting up, the buttons for a friend, a request or
# a stranger, and the last ten matches. It slides up as a sheet. What it says and does comes from
# tools/sim/playerProfile.ts; measured on the live page (tools/ref/live-shots.mjs PROFILE=1 PROFILE_ONLY=player).
class_name PlayerScreen
extends PopupScreen

## "Report": the report form for this player.
signal report(id: String, name: String)

const LEFT := HORIZONTAL_ALIGNMENT_LEFT
const INK_FP := Color("1e2b45")
const RING := Color("1e3354")
const SOFT := Color("4d6685")
const TINT := Color("f0f6fc")
const TINT_DEEP := Color("e3effb")
const DIVIDER := Color("e3eef8")
const YELLOW := Color("f6b73c")
const BLUE := Color("2784e8")
const REPORT_RED := Color("8c1e1b")
const SHADE := Color(14 / 255.0, 42 / 255.0, 78 / 255.0, 0.56)
const STAT_COLORS := {"chute": "2c7fe0", "trophy": "e0821c", "star": "45a63e", "scope": "d94a42", "double": "7a4ee6", "first": "139b96"}
const DOTS := {"online": "62c450", "in-match": "f08a24", "offline": "94a6ba"}
const PILLS := {"friend": ["e3f6df", "26732a"], "party": ["e1f1fe", "1959a6"], "": ["e3effb", "2f4d73"]}
const LOOKS := {"go": ["62c450", "419933", "ffffff"], "blue": ["2784e8", "185fb5", "ffffff"], "danger": ["e24c42", "b52f27", "ffffff"]}
const BADGES := {"": ["edf4fb", "4a6482"], "gold": ["f6b73c", "1e2b45"], "silver": ["d2e3f3", "1e2b45"], "bronze": ["f2aa72", "1e2b45"],
	"win": ["daf4d6", "1d6624"], "loss": ["fde2e0", "a82420"], "wave": ["ebe4ff", "4c28ad"]}
const STAT_LABEL_MS := 460.0

var sim: SimBridge
var model := {}
var on_matches := false

var _bold: FontFile
var _tex := {}
var _small := false        # @media (max-width: 740px), (max-height: 435px)
var _panel := Rect2()
var _head := 46.5
var _pad := 12.0
var _close_r := Rect2()
var _hits: Array = []
var _press := ""
var _press_at := Vector2.ZERO
var _last_y := 0.0
var _last_ms := 0
var _speed := 0.0
var _dragging := false
var _name: NameText
var _hero: Control         # the character (it breathes: redrawn alone)
var _list: Control
var _list_at := 0.0
var _list_to := 0.0
var _row_h := 46.0
var _row_gap := 6.0
var _clock := 0.0
var _intro := -1
var _intro_since := 10.0
var _tab_since := 1.0
var _pop_since := 10.0
var _face := Rect2()

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_name = NameText.new()
	_hero = Control.new()
	_hero.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hero.draw.connect(_draw_hero)
	_list = Control.new()
	_list.clip_contents = true
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.draw.connect(_draw_list)
	super._ready()
	body.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	body.add_child(_hero)
	body.add_child(_name)
	body.add_child(_list)

func open_player(id: String, name_: String) -> void:
	on_matches = false
	_intro = -1
	sim.player_do({"op": "open", "id": id, "name": name_})
	open_popup()
	refresh()

func close_popup() -> void:
	if not is_closing():
		sim.player_do({"op": "close"})
	super.close_popup()

func refresh() -> void:
	if is_closing():
		return
	model = sim.player_view()
	if model.get("state", "") == "ready" and int(model.intro) != _intro:
		_intro = int(model.intro)
		_intro_since = 0.0
		_list_at = 0.0
		_list_to = 0.0
	layout()
	body.queue_redraw()

func _still() -> bool:
	return bool(GameSettings.get_value("reducedMotion"))

## motion-sheet-in / -out: up from under the screen, the shade behind it fading.
func _move() -> void:
	var off := 0.0
	if _closing:
		var u := bezier(_since / 0.14, 0.5, 0.0, 0.75, 0.4)
		off = u
		_shade = 1.0 - u
	else:
		var v := bezier(_since / 0.19, 0.2, 0.8, 0.25, 1.0)
		off = 1.0 - v
		_shade = v
	body.position.y = 0.0 if _still() else off * _panel.size.y * 1.05
	body.modulate.a = _shade if _still() else 1.0
	queue_redraw()

var _shade := 0.0

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(SHADE, SHADE.a * _shade))

func _process(delta: float) -> void:
	super._process(delta)
	if not visible:
		return
	var d := minf(delta, 0.04)
	_clock += d
	_pop_since += d
	if _intro_since < 1.0:
		_intro_since += d
		body.queue_redraw()
		_list.queue_redraw()
	if _tab_since < 0.2:
		_tab_since += d
		body.queue_redraw()
		_list.queue_redraw()
		_hero.queue_redraw()
	if _hero.visible and (not _still() or _pop_since < 0.5):
		_hero.queue_redraw()
	if not _dragging and absf(_list_to - _list_at) > 0.05:
		_list_at = lerpf(_list_to, _list_at, exp(-14.0 * d))
		_list.queue_redraw()

func layout() -> void:
	_small = size.x <= 740.0 or size.y <= 435.0
	var left := maxf(12.0, safe_left)
	var right := maxf(12.0, safe_right)
	var top := maxf(8.0, safe_top)
	var bottom := maxf(8.0, safe_bottom)
	var room := Vector2(size.x - left - right, size.y - top - bottom)
	var ps := Vector2(minf(808.0, room.x), minf(476.0, room.y))
	_panel = Rect2(Vector2(left, top) + (room - ps) / 2.0, ps)
	_pad = 12.0 if _small else 16.0
	_head = 46.5 if _small else 63.0
	var cs := 34.0 if _small else 38.0
	var head_top := 6.0 if _small else 12.0
	var head_h := _head - head_top - (4.0 if _small else 8.0)
	_close_r = Rect2(_panel.end.x - _pad - cs, _panel.position.y + head_top + (head_h - cs) / 2.0, cs, cs)
	if _hero == null:
		return
	var ready: bool = model.get("state", "") == "ready"
	_hero.visible = ready and not on_matches
	_name.visible = _hero.visible
	_list.visible = ready and on_matches
	if ready:
		_layout_list()
		_hero.queue_redraw()
		_list.queue_redraw()

func _inside() -> Rect2:
	return Rect2(_panel.position.x + _pad, _panel.position.y + _head + 4.0, _panel.size.x - 2.0 * _pad, _panel.size.y - _head - 4.0 - _pad)

## friendProfile.ts fitMatchList: only whole rows.
func _layout_list() -> void:
	var r := _inside()
	var top := _sum_height() + (8.0 if _small else 10.0)
	var room := r.size.y - top
	var count := maxi(0, int(floorf((room + 6.0) / 48.0)))
	_row_gap = maxf(6.0, minf(8.0, floorf((room - count * 48.0) / (count - 1) * 100.0) / 100.0)) if count > 1 else 6.0
	_row_h = minf(48.0, floorf((room - (count - 1) * _row_gap) / count * 100.0) / 100.0) if count > 0 else 48.0
	_list.position = r.position + Vector2(0.0, top)
	_list.size = Vector2(r.size.x, count * _row_h + maxi(0, count - 1) * _row_gap)
	_list_to = clampf(_list_to, 0.0, _list_max())
	_list_at = clampf(_list_at, 0.0, _list_max())

func _sum_height() -> float:
	return 46.1 if _small else 52.1

func _list_max() -> float:
	var n: int = (model.get("rows", []) as Array).size()
	return maxf(0.0, n * _row_h + maxi(0, n - 1) * _row_gap - _list.size.y)

func _load(path: String) -> Texture2D:
	if not _tex.has(path):
		_tex[path] = load(path)
	return _tex[path]

# --- Drawing ------------------------------------------------------------------------------------------

func _draw_body() -> void:
	_hits.clear()
	gradient_rect(_panel, 24.0, Color("86dcfc"), Color("6ac9f6"))
	var k := maxf(_panel.size.x / 800.0, _panel.size.y / 500.0)
	var part := _panel.size / k
	rounded_pic(_load("res://ui/friends/clouds.svg"), _panel, 24.0, 1.0, Rect2(Vector2((800.0 - part.x) / 2.0, 500.0 - part.y) * 2.0, part * 2.0))
	_draw_header()
	var state := str(model.get("state", "loading"))
	if state == "loading":
		_draw_skeleton()
	elif state != "ready":
		_draw_card(str(model.words), str(model.retry), INK_FP, Rect2(_panel.position.x, _panel.position.y + _head, _panel.size.x, _panel.size.y - _head))
	elif on_matches:
		_tab_in()
		_draw_matches()
	else:
		_tab_in()
		_draw_overview()
	set_xf(Transform2D.IDENTITY)

## motion-tab-in: a tab's page fades in from 12 px to the right. (Its children ride along.)
func _tab_in() -> void:
	var e := bezier(_tab_since / 0.16, 0.2, 0.8, 0.25, 1.0)
	var x := 0.0 if _still() else (1.0 - e) * 12.0
	set_xf(Transform2D(0.0, Vector2(x, 0.0)))
	_list.position.x = _inside().position.x + x
	_list.modulate.a = e
	_hero.modulate.a = e
	_name.modulate.a = e

func _draw_header() -> void:
	var y := _panel.position.y + (6.0 if _small else 12.0)
	var h := _head - (10.0 if _small else 20.0)
	var px := 17.0 if _small else 20.0
	var font := display_font()
	var tabs: Array = model.get("tabs", [])
	var ready: bool = model.get("state", "") == "ready"
	# The tabs: a white pill in the middle.
	var tp := 14.0 if _small else 18.0
	var fs := 12.5 if _small else 13.5
	var th := 28.0 if _small else 32.0
	var edge := 2.0 + (2.0 if _small else 3.0)
	var widths := []
	var total := 2.0 * edge + 2.0
	for s in tabs:
		widths.append(text_width(_bold, s, fs) + 2.0 * tp + 4.0)
		total += widths[-1]
	var tx := _panel.get_center().x - total / 2.0
	# The title: a tilted coral sticker.
	var pad := 12.0 if _small else 14.0
	var title := str(model.get("title", ""))
	var side := _panel.position.x + _pad
	var room := (tx - (8.0 if _small else 12.0) if ready else _close_r.position.x - 12.0) - side - 2.0 * pad - 6.0
	title = fit_text(font, title, px, room)
	var lh := px * 1.15
	var box := Rect2(side, 0.0, text_width(font, title, px, 0.01 * px) + 2.0 * pad + 6.0, lh + (11.0 if _small else 13.0) + 6.0)
	box.position.y = y + (h - box.size.y) / 2.0
	var c := box.get_center()
	set_xf(Transform2D(deg_to_rad(-2.0), c) * Transform2D(0.0, -c))
	round_rect(box, 12.0 if _small else 14.0, WHITE)
	round_rect(box.grow(-3.0), 9.0 if _small else 11.0, Color("e25b34"))
	text(font, title, Rect2(box.position.x, box.position.y + 3.0 + (5.0 if _small else 6.0), box.size.x, lh), px, WHITE, HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, Color.TRANSPARENT, 0.01 * px)
	set_xf(Transform2D.IDENTITY)
	if ready:
		var bar := Rect2(tx, y + (h - th - 2.0 * edge) / 2.0, total, th + 2.0 * edge)
		round_rect(bar, bar.size.y / 2.0, RING)
		round_rect(bar.grow(-2.0), bar.size.y / 2.0 - 2.0, WHITE)
		var x := tx + edge
		for i in tabs.size():
			var r := Rect2(x, bar.position.y + edge, widths[i], th)
			var on := (i == 1) == on_matches
			var down := _press == "tab:%d" % i and not on
			if on:
				round_rect(r, th / 2.0, RING)
				round_rect(r.grow(-2.0), th / 2.0 - 2.0, YELLOW)
			elif down:
				round_rect(r.grow(-2.0), th / 2.0 - 2.0, TINT)
			text(_bold, tabs[i], r, fs, INK_FP if on or down else SOFT)
			_hits.append(["tab:%d" % i, r.grow_individual(2, 6, 2, 6)])
			x += widths[i] + 2.0
	# The close button.
	var cr := _close_r
	if _press == "close":
		cr = cr.grow(-cr.size.x * 0.04)
	round_rect(cr, cr.size.x / 2.0, Color("59a8db"))
	round_rect(cr.grow(-2.0), cr.size.x / 2.0 - 2.0, WHITE)
	var q := (16.0 if _small else 18.0) / 24.0 * cr.size.x / _close_r.size.x
	for d in [Vector2(5.5, 5.5), Vector2(5.5, -5.5)]:
		ci.draw_line(cr.get_center() - d * q, cr.get_center() + d * q, INK_FP, 3.0 * q, true)
		ci.draw_circle(cr.get_center() - d * q, 1.5 * q, INK_FP, true, -1.0, true)
		ci.draw_circle(cr.get_center() + d * q, 1.5 * q, INK_FP, true, -1.0, true)
	_hits.append(["close", _close_r.grow(8.0)])

func _hero_width(w: float) -> float:
	return maxf(174.0, 0.30 * w) if _small else maxf(204.0, 0.32 * w)

func _draw_skeleton() -> void:
	var r := _inside()
	var hw := _hero_width(r.size.x)
	var gap := 10.0 if _small else 12.0
	var x := r.position.x + hw + gap
	var w := r.end.x - x
	var soft := Color(1, 1, 1, 0.56)
	round_rect(Rect2(r.position, Vector2(hw, r.size.y)), 18.0, soft)
	round_rect(Rect2(x, r.position.y, w, 136.0), 18.0, soft)
	round_rect(Rect2(x, r.position.y + 146.0, w, r.size.y - 196.0), 18.0, soft)
	round_rect(Rect2(x, r.end.y - 40.0, w, 40.0), 18.0, soft)

## A white card in the middle of `area` saying why there is nothing, with Retry.
func _draw_card(words: String, retry: String, color: Color, area: Rect2) -> void:
	var w := minf(360.0, area.size.x - 32.0)
	var lines := wrap_text(_bold, words, 14.5, w - 56.0)
	var bh := 36.0 if _small else 40.0
	var h := 50.0 + lines.size() * 21.0 + (14.0 + bh if retry != "" else 0.0)
	var r := Rect2(area.get_center() - Vector2(w, h) / 2.0, Vector2(w, h))
	round_rect(r, 20.0, WHITE)
	var y := r.position.y + 24.0
	for line in lines:
		text(_bold, line, Rect2(r.position.x, y, w, 21.0), 14.5, color)
		y += 21.0
	if retry != "":
		var bw := _button_width(retry, "blue")
		_button("retry", retry, "blue", Rect2(r.get_center().x - bw / 2.0, y + 14.0, bw, bh))

func _px(look: String) -> float:
	if look == "report" and size.y < 600.0:
		return 12.5 if _small else 13.0
	return 13.0 if _small else 14.0

func _button_width(words: String, look: String) -> float:
	var pad := (10.0 if _small else 12.0) if look == "report" else (15.0 if _small else 18.0)
	return text_width(_bold, words, _px(look)) + 2.0 * pad

func _button(id: String, words: String, look: String, r: Rect2, px := 0.0) -> void:
	var down := _press == id
	var off := str(model.get("busy", "")) == id
	var a := 0.55 if off else 1.0
	var ink := INK_FP
	var at := r
	if LOOKS.has(look):
		var c: Array = LOOKS[look]
		at.position.y += 2.0 if down else 0.0
		round_rect(Rect2(at.position + Vector2(0, 1.0 if down else 3.0), at.size), r.size.y / 2.0, Color(Color(c[1]), a))
		round_rect(at, r.size.y / 2.0, Color(Color(c[0]), a))
		ink = WHITE
	elif look == "report":
		if down:
			round_rect(at, r.size.y / 2.0, Color(1, 1, 1, 0.45))
		ink = REPORT_RED
	else:
		at.position.y += 1.0 if down else 0.0
		round_rect(at, r.size.y / 2.0, Color(TINT_DEEP if down or look == "tint" else WHITE, a))
	text(_bold, words, at, px if px > 0.0 else _px(look), Color(ink, a))
	_hits.append([id, r.grow(4.0)])

## A small label; its left end at x (or its right end, `right`), centred on `y`. Its width.
func _pill(words: String, tone: String, x: float, y: float, right := false) -> float:
	var px := 10.5 if _small else 11.5
	var w := text_width(_bold, words, px) + (16.0 if _small else 20.0)
	var h := px * 1.25 + (4.0 if _small else 6.0)
	var r := Rect2(x - (w if right else 0.0), y - h / 2.0, w, h)
	var c: Array = PILLS.get(tone, PILLS[""])
	round_rect(r, h / 2.0, Color(c[0]))
	text(_bold, words, r, px, Color(c[1]))
	return w

func _draw_overview() -> void:
	var r := _inside()
	var hw := _hero_width(r.size.x)
	_draw_hero_card(Rect2(r.position, Vector2(hw, r.size.y)))
	var x := r.position.x + hw + (10.0 if _small else 12.0)
	var main := Rect2(x, r.position.y, r.end.x - x, r.size.y)
	var gap := 6.0 if _small else 10.0
	# The buttons at the foot, the words over them, the card with the rest.
	var bh := 36.0 if _small else 40.0
	var bottom := main.end.y
	var ask := str(model.question)
	if ask != "":
		var cb := 32.0 if _small else 36.0
		var h := cb + (13.0 if _small else 15.0)
		var box := Rect2(main.position.x, bottom - 3.0 - h, main.size.x, h)
		round_rect(box, 14.0 if _small else 16.0, WHITE)
		var px := 12.0 if _small else 13.0
		var bx := box.end.x - (7.0 if _small else 9.0)
		var by := box.position.y + (5.0 if _small else 6.0)
		for i in range(model.actions.size() - 1, -1, -1):
			var b: Array = model.actions[i]
			var w := text_width(_bold, b[1], px) + (24.0 if _small else 28.0)
			_button(b[0], b[1], "tint" if b[2] == "light" else b[2], Rect2(bx - w, by, w, cb), px)
			bx -= w + 8.0
		var tx := box.position.x + (12.0 if _small else 14.0)
		var lines := wrap_text(_bold, ask, px, bx - tx)
		var ty := by + cb / 2.0 - lines.size() * px * 1.35 / 2.0
		for line in lines:
			text(_bold, line, Rect2(tx, ty, bx - tx + 8.0, px * 1.35), px, INK_FP, LEFT)
			ty += px * 1.35
		bottom -= h + 3.0 + gap
	elif not (model.actions as Array).is_empty():
		var bx := main.position.x
		var by := bottom - 3.0 - bh
		for b in model.actions:
			if str(b[2]).begins_with("pill"):
				bx += _pill(b[1], "party" if b[2] == "pill-party" else "", bx, by + bh / 2.0) + (6.0 if _small else 8.0)
				continue
			var w := _button_width(b[1], b[2])
			_button(b[0], b[1], b[2], Rect2(main.end.x - w if b[2] == "report" else bx, by, w, bh))
			bx += w + (6.0 if _small else 8.0)
		bottom = by - gap
	var said := str(model.say)
	if said != "":
		text(_bold, fit_text(_bold, said, 12.0, main.size.x), Rect2(main.position.x, bottom - 15.0, main.size.x + 4.0, 15.0), 12.0, REPORT_RED if model.error else Color("124a24"), LEFT)
		bottom -= 15.0 + gap
	_draw_summary(Rect2(main.position, Vector2(main.size.x, bottom - main.position.y)))

func _draw_hero_card(r: Rect2) -> void:
	round_rect(r, 18.0 if _small else 20.0, WHITE)
	var pad := 5.0 if _small else 6.0
	var cp := 14.0 if _small else 16.0
	var sp := 10.0 if _small else 11.0
	var rank: Dictionary = model.rank if model.get("rank") is Dictionary else {}
	var since := str(model.since)
	var foot := cp * 1.5 + (sp * 1.4 + 1.0 if since != "" else 0.0) + (23.0 if not rank.is_empty() else 0.0)
	var y := r.end.y - (7.0 if _small else 10.0) - foot
	var stage := Rect2(r.position + Vector2(pad, pad), Vector2(r.size.x - 2.0 * pad, y - (4.0 if _small else 6.0) - r.position.y - pad))
	gradient_rect(stage, 13.0 if _small else 14.0, Color("7cc8ff"), Color("2480eb"))
	var top := 0.0
	if model.get("status") is Array:
		var st: Array = model.status
		var px := 10.0 if _small else 11.0
		var sh := px * 1.2 + (4.0 if _small else 6.0)
		var m := 6.0 if _small else 8.0
		var sw := text_width(_bold, st[1], px) + 13.0 + (14.0 if _small else 16.0)
		var sr := Rect2(stage.position + Vector2(m, m), Vector2(sw, sh))
		round_rect(sr, sh / 2.0, WHITE)
		var dx := sr.position.x + (7.0 if _small else 8.0)
		ci.draw_circle(Vector2(dx + 4.0, sr.get_center().y), 4.0, Color(DOTS.get(str(st[0]), "94a6ba")), true, -1.0, true)
		text(_bold, st[1], Rect2(dx + 13.0, sr.position.y, sw, sh), px, INK_FP, LEFT)
		top = m + sh
	var area := Vector2(stage.size.x, stage.size.y - top - 0.1 * stage.size.x)
	var side := minf(area.x, area.y)
	_face = Rect2(stage.position.x + (area.x - side) / 2.0, stage.position.y + top + (area.y - side) / 2.0, side, side)
	_hits.append(["hero", stage])
	if not rank.is_empty():
		var rw := text_width(_bold, str(rank.name), 11.5)
		var rr := Rect2(r.get_center().x - (rw + 33.2) / 2.0, y, rw + 33.2, 22.0)
		round_rect(rr, 11.0, INK_FP)
		RankEmblem.draw(self, rank, Vector2(rr.position.x + 10.6, rr.get_center().y), 30.0)
		text(_bold, str(rank.name), Rect2(rr.position.x + 23.2, rr.position.y, rw + 6.0, 22.0), 11.5, WHITE, LEFT)
		y += 23.0
	var inner := r.size.x - 2.0 * pad - 12.0
	text(_bold, fit_text(_bold, str(model.character), cp, inner), Rect2(r.position.x, y, r.size.x, cp * 1.5), cp, INK_FP)
	text(_bold, fit_text(_bold, since, sp, inner), Rect2(r.position.x, y + cp * 1.5 + 1.0, r.size.x, sp * 1.4), sp, SOFT)

## The character, breathing from the soles (fp-hero-idle); a tap makes it hop (fp-hero-pop).
func _draw_hero() -> void:
	if model.get("state", "") != "ready" or not _face.has_area():
		return
	var tex := _load(ProfileScreen.picture_path(str(model.portrait), str(model.skin)))
	var sc := Vector2.ONE
	var up := 0.0
	var turn := 0.0
	if _pop_since < 0.38 and not _still():
		var u := _pop_since / 0.38
		var keys := [[0.0, Vector2.ONE, 0.0, 0.0], [0.35, Vector2(1.06, 0.94), -6.0, -3.0], [0.7, Vector2(0.97, 1.03), -2.0, 2.0], [1.0, Vector2.ONE, 0.0, 0.0]]
		for i in 3:
			if u <= keys[i + 1][0]:
				var e := bezier((u - keys[i][0]) / (keys[i + 1][0] - keys[i][0]), 0.25, 1.4, 0.5, 1.0)
				sc = (keys[i][1] as Vector2).lerp(keys[i + 1][1], e)
				up = lerpf(keys[i][2], keys[i + 1][2], e)
				turn = lerpf(keys[i][3], keys[i + 1][3], e)
				break
	elif not _still():
		var ph := fmod(_clock / 3.4, 1.0)
		var e := ease_in_out(ph * 2.0 if ph < 0.5 else 2.0 - ph * 2.0)
		sc = Vector2(lerpf(1.0, 0.992, e), lerpf(1.0, 1.018, e))
	var feet := _face.position + _face.size * Vector2(0.5, 0.84)
	_hero.draw_set_transform_matrix(Transform2D(deg_to_rad(turn), sc, 0.0, feet + Vector2(0.0, up * sc.y)) * Transform2D(0.0, -feet))
	_hero.draw_texture_rect(tex, _face, false)

func _draw_summary(r: Rect2) -> void:
	round_rect(r, 16.0 if _small else 18.0, WHITE)
	var pad := Vector2(10.0, 6.0) if _small else Vector2(12.0, 10.0)
	var x := r.position.x + pad.x
	var y := r.position.y + pad.y
	var w := r.size.x - 2.0 * pad.x
	var lv := 30.0 if _small else 36.0
	var np := 18.0 if _small else 22.0
	var hp := 10.5 if _small else 11.5
	var handle := str(model.handle)
	var block := np * 1.45 + (hp * 1.45 + 1.0 if handle != "" else 0.0)
	var ih := maxf(lv, block)
	var mid := y + ih / 2.0
	var lw := maxf(lv, text_width(_bold, str(int(model.level)), 14.0 if _small else 16.0) + 14.0)
	round_rect(Rect2(x, mid - lv / 2.0, lw, lv), 9.0 if _small else 10.0, BLUE)
	text(_bold, str(int(model.level)), Rect2(x, mid - lv / 2.0, lw, lv), 14.0 if _small else 16.0, WHITE)
	var pill := 0.0
	if model.get("pill") is Array:
		pill = _pill(model.pill[1], model.pill[0], x + w, mid, true) + (8.0 if _small else 10.0)
	var nx := x + lw + (8.0 if _small else 10.0)
	var room := x + w - pill - nx
	var colors: Variant = model.get("colors")
	if colors is Dictionary:
		colors = {"from": _deeper(colors.from), "to": _deeper(colors.to)}
	_name.set_name_text(_bold, str(model.name), Rect2(nx + base_xf.origin.x, mid - block / 2.0, room, np * 1.45), np, INK_FP, colors, ui_scale)
	if handle != "":
		text(_bold, fit_text(_bold, handle, hp, room), Rect2(nx, mid - block / 2.0 + np * 1.45 + 1.0, room + 4.0, hp * 1.45), hp, SOFT, LEFT)
	y += ih + (5.0 if _small else 8.0)
	ci.draw_rect(Rect2(x, y, w, 1.0), DIVIDER)
	y += 1.0 + (5.0 if _small else 8.0)
	var bottom := r.end.y - (7.0 if _small else 10.0)
	var gap := 4.0 if _small else 6.0
	var cell := Vector2((w - 2.0 * gap) / 3.0, (bottom - y - gap) / 2.0)
	for i in 6:
		_draw_stat(model.stats[i], Rect2(Vector2(x + (i % 3) * (cell.x + gap), y + (i / 3) * (cell.y + gap)), cell), i)

## filter: brightness(0.84) saturate(1.1), as the profile darkens a coloured name on white.
static func _deeper(c: Variant) -> String:
	var v := Color(str(c))
	var m := Color(v.r * 0.84, v.g * 0.84, v.b * 0.84)
	var s := 1.1
	return Color(
		clampf((0.213 + 0.787 * s) * m.r + (0.715 - 0.715 * s) * m.g + (0.072 - 0.072 * s) * m.b, 0.0, 1.0),
		clampf((0.213 - 0.213 * s) * m.r + (0.715 + 0.285 * s) * m.g + (0.072 - 0.072 * s) * m.b, 0.0, 1.0),
		clampf((0.213 - 0.213 * s) * m.r + (0.715 - 0.715 * s) * m.g + (0.072 + 0.928 * s) * m.b, 0.0, 1.0)).to_html(false)

## One number of the career: it rises in (35 ms after the one before) while it counts up.
func _draw_stat(s: Array, r: Rect2, i: int) -> void:
	var a := 1.0
	if not _still():
		var e := bezier((_intro_since - i * 0.035) / 0.3, 0.2, 0.8, 0.3, 1.0)
		a = clampf(e, 0.0, 1.0)
		r.position.y += 6.0 * (1.0 - e)
	if a <= 0.0:
		return
	var pad := 8.0 if _small else 14.0
	var side := 28.0 if _small else 38.0
	var glyph := 16.0 if _small else 22.0
	var gap := 7.0 if _small else 12.0
	round_rect(r, 12.0 if _small else 14.0, Color(TINT, a))
	var ir := Rect2(r.position.x + pad, r.get_center().y - side / 2.0, side, side)
	round_rect(ir, 8.0 if _small else 11.0, Color(1, 1, 1, a))
	sprite(_load("res://ui/friends/stat-%s.svg" % s[0]), ir.get_center(), Vector2(glyph, glyph), 0.0, Color(Color(STAT_COLORS[s[0]]), a))
	var x := ir.end.x + gap
	var w := r.end.x - pad - x
	var lp := 10.0 if _small else 12.0
	var vp := 21.0 if _small else 26.0
	var lines := wrap_text(_bold, Words.upper(str(s[1])), lp, w / 1.03)
	var h := lines.size() * lp * 1.2 + vp * 1.45
	var y := r.get_center().y - h / 2.0
	for line in lines:
		text(_bold, line, Rect2(x, y, w + 4.0, lp * 1.2), lp, Color(SOFT, a), LEFT, 0.0, 0.0, Color.TRANSPARENT, 0.02 * lp)
		y += lp * 1.2
	text(_bold, _counted(s), Rect2(x, y, w + 4.0, vp * 1.45), vp, Color(INK_FP, a), LEFT)

func _counted(s: Array) -> String:
	if s[3] == null or _still() or float(s[3]) <= 0.0:
		return str(s[2])
	var u := clampf(_intro_since * 1000.0 / STAT_LABEL_MS, 0.0, 1.0)
	if u >= 1.0:
		return str(s[2])
	var v := float(s[3]) * (1.0 - pow(1.0 - u, 3.0))
	if s[4] == "pct":
		return "%d%%" % roundi(v)
	if s[4] == "dec":
		return ("%.1f" % v).trim_suffix(".0")
	# The thousands as the final number has them.
	var sep := ""
	for c in str(s[2]):
		if not c.is_valid_int():
			sep = c
	var digits := str(roundi(v))
	var out := ""
	while digits.length() > 3 and sep != "":
		out = sep + digits.right(3) + out
		digits = digits.left(-3)
	return digits + out

func _draw_matches() -> void:
	var r := _inside()
	var h := _sum_height()
	round_rect(Rect2(r.position, Vector2(r.size.x, h)), 14.0, WHITE)
	var inner := Rect2(r.position.x + (2.0 if _small else 4.0), r.position.y + (4.0 if _small else 6.0), r.size.x - (4.0 if _small else 8.0), h - (8.0 if _small else 12.0))
	var n: int = model.summary.size()
	var w := inner.size.x / n
	var vp := 14.5 if _small else 16.0
	for i in n:
		var x := inner.position.x + i * w
		if i > 0:
			ci.draw_rect(Rect2(x, inner.position.y, 1.0, inner.size.y), DIVIDER)
		text(_bold, fit_text(_bold, Words.upper(str(model.summary[i][0])), 10.0, w - 16.0), Rect2(x, inner.position.y + 2.0, w, 14.5), 10.0, SOFT, HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, Color.TRANSPARENT, 0.2)
		text(_bold, str(model.summary[i][1]), Rect2(x, inner.position.y + 16.5, w, vp * 1.35), vp, INK_FP)
	if (model.rows as Array).is_empty():
		var top := h + (8.0 if _small else 10.0)
		_draw_card(str(model.empty), "", SOFT, Rect2(r.position.x, r.position.y + top, r.size.x, r.size.y - top))

func _draw_list() -> void:
	if model.get("state", "") != "ready":
		return
	ci = _list
	set_xf(Transform2D.IDENTITY)
	var rows: Array = model.rows
	for i in rows.size():
		var r := Rect2(0.0, i * (_row_h + _row_gap) - _list_at, _list.size.x, _row_h)
		if r.end.y < 0.0 or r.position.y > _list.size.y:
			continue
		_draw_row(rows[i], r, clampf(ease_out(clampf((_tab_since_rows() - i * 0.03) / 0.32, 0.0, 1.0)), 0.0, 1.0))
	ci = body

var _rows_at := 0

func _tab_since_rows() -> float:
	return (Time.get_ticks_msec() - _rows_at) / 1000.0

func _draw_row(m: Dictionary, r: Rect2, a: float) -> void:
	if a < 1.0:
		_list.queue_redraw.call_deferred()
	if a <= 0.0:
		return
	round_rect(r, 14.0, Color(1, 1, 1, a))
	var mid := r.get_center().y
	var gap := 8.0 if _small else 10.0
	var bs := Vector2(38, 32) if _small else Vector2(42, 34)
	var ts := Vector2(48, 30) if _small else Vector2(56, 32)
	var sw := 164.0 if _small else 192.0
	var x := r.position.x + (5.0 if _small else 6.0)
	var b: Dictionary = m.badge
	var tone: Array = BADGES.get(str(b.tone), BADGES[""])
	var br := Rect2(Vector2(x, mid - bs.y / 2.0), bs)
	round_rect(br, 10.0, Color(Color(tone[0]), a))
	var bp := minf(15.0, 55.0 / maxi(1, str(b.text).length()))
	var sub := str(b.sub)
	var bh := bp * 1.1 + (10.45 if sub != "" else 0.0)
	text(_bold, str(b.text), Rect2(x - 4.0, mid - bh / 2.0, bs.x + 8.0, bp * 1.1), bp, Color(Color(tone[1]), a))
	if sub != "":
		text(_bold, sub, Rect2(x - 4.0, mid - bh / 2.0 + bp * 1.1, bs.x + 8.0, 10.45), 9.5, Color(Color(tone[1]), a))
	x += bs.x + gap
	rounded_pic(_load("res://ui/maps/%s.webp" % m.thumb), Rect2(Vector2(x, mid - ts.y / 2.0), ts), 8.0, a)
	x += ts.x + gap
	var sx := r.end.x - (10.0 if _small else 12.0) - sw
	var room := sx - gap - x
	var tp := 13.0 if _small else 13.5
	var y := mid - (tp * 1.4 + 16.5) / 2.0
	text(_bold, fit_text(_bold, str(m.title), tp, room), Rect2(x, y, room + 4.0, tp * 1.4), tp, Color(INK_FP, a), LEFT)
	y += tp * 1.4 + 1.0
	for tag in [[str(m.team), "e3effb", "205288"], [str(m.left), "fdeceb", "b52e27"]]:
		if tag[0] != "":
			var w := text_width(_bold, tag[0], 10.0) + 14.0
			round_rect(Rect2(x, y, w, 15.5), 6.0, Color(Color(tag[1]), a))
			text(_bold, tag[0], Rect2(x, y, w, 15.5), 10.0, Color(Color(tag[2]), a))
			x += w + 6.0
	text(_bold, fit_text(_bold, str(m.when), 11.0, sx - gap - x), Rect2(x, y, sx - gap - x + 4.0, 15.4), 11.0, Color(SOFT, a), LEFT)
	var cw := (sw - 8.0) / 3.0
	for i in m.stats.size():
		var s: Array = m.stats[i]
		var lp := maxf(7.5, minf(10.0, minf(126.0 / float(s[2]), 74.0 / float(s[3]))))
		var cx: float = sx + i * (cw + 4.0)
		var h := lp * 1.4 + 18.9
		text(_bold, Words.upper(str(s[0])), Rect2(cx - 6.0, mid - h / 2.0, cw + 12.0, lp * 1.4), lp, Color(SOFT, a))
		var vp := 14.0 * minf(1.0, cw / maxf(1.0, text_width(_bold, str(s[1]), 14.0)))
		text(_bold, str(s[1]), Rect2(cx - 6.0, mid - h / 2.0 + lp * 1.4, cw + 12.0, 18.9), vp, Color(INK_FP, a))

# --- Touch ----------------------------------------------------------------------------------------------

func _at(p: Vector2) -> String:
	for i in range(_hits.size() - 1, -1, -1):
		if (_hits[i][1] as Rect2).has_point(p):
			return _hits[i][0]
	return "" if _panel.has_point(p) else "outside"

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
	var step := _row_h + _row_gap
	match kind:
		"down":
			_press = on
			_press_at = p
			_last_y = p.y
			_last_ms = Time.get_ticks_msec()
			_dragging = false
			_speed = 0.0
		"move":
			if _list.visible and Rect2(_list.position, _list.size).has_point(_press_at) and absf(p.y - _press_at.y) > 6.0:
				_dragging = true
				_press = ""
			if _dragging:
				var dy := _last_y - p.y
				_speed = lerpf(_speed, dy / maxf(0.001, (Time.get_ticks_msec() - _last_ms) / 1000.0), 0.4)
				_list_at = clampf(_list_at + dy, 0.0, _list_max())
				_list_to = _list_at
				_last_y = p.y
				_last_ms = Time.get_ticks_msec()
				_list.queue_redraw()
		"up":
			var pressed := _press
			_press = ""
			if _dragging:
				# (scroll-snap: the list rests on a whole row)
				_list_to = clampf(roundf((_list_at + _speed * 0.2) / step) * step, 0.0, _list_max())
			elif pressed != "" and pressed == on:
				tap(on)
			_dragging = false
	body.queue_redraw()

func tap(what: String) -> void:
	match what:
		"close", "outside":
			close_popup()
			return
		"tab:0", "tab:1":
			if on_matches != (what == "tab:1"):
				on_matches = not on_matches
				_tab_since = 0.0
				_rows_at = Time.get_ticks_msec()
				sim.ui_sound("tab")
		"hero":
			_pop_since = 0.0
			return
		"retry":
			sim.ui_sound("tap")
			sim.player_do({"op": "retry"})
		"report":
			sim.ui_sound("tap")
			report.emit(str(model.id), str(model.name))
		_:
			sim.ui_sound("tap")
			sim.player_do({"op": "press", "id": what})
	refresh()
