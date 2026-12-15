# The Discord reward and one-time Discord invitation pop-up over the lobby (live
# ui/components/discordRewardDialog.ts, discordInviteDialog.ts, styles/discord-invite.css):
# blurple hero column with bobbing Discord mark and coin/community pill, white body with steps or
# perks, error banner when a claim didn't pay, and Join / Claim (or Join / Later) buttons.
class_name DiscordScreen
extends PopupScreen

## User activated a button or dismissed: "reward-join", "reward-claim", "reward-dismiss",
## "invite-join", "invite-dismiss".
signal action_tapped(op: String)

const LEFT := HORIZONTAL_ALIGNMENT_LEFT
const BLURPLE := Color("5865f2")
const BLURPLE_DOWN := Color("4752c4")
const BURST_FILL := Color("7983f5")
const GOLD := Color("ffd166")
const GOLD_DOWN := Color("f2bf45")
const BRICK := Color("c8463a")
const PROBLEM_BG := Color("fdeceb")
const PROBLEM_TEXT := Color("8f2c23")
const PERK_COLORS := {"squad": Color("6bbf59"), "bugs": Color("d9622b"), "news": Color("438fc4")}
const MARK_ASPECT := 96.36 / 127.14

var kind := "reward"
var view := {}

var _bold: FontFile
var _medium: FontFile
var _mark: Texture2D
var _check: Texture2D
var _coin: Texture2D
var _perks := {}

var _compact := false
var _sheet := Rect2()
var _hero_w := 176.0
var _close_r := Rect2()
var _join_r := Rect2()
var _claim_r := Rect2()
var _later_r := Rect2()
var _problem_r := Rect2()

var _title_lines := PackedStringArray()
var _item_lines: Array = []   # Array of {lines: PackedStringArray, h: float, kind?: String}
var _problem_lines := PackedStringArray()
var _title_y := 0.0
var _mid_y := 0.0
var _body_x := 0.0
var _cw := 0.0

var _press := ""
var _bob_t := 0.0

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_medium = load("res://ui/mplus-rounded-1c-500-latin.woff2")
	_mark = load("res://ui/discord/mark.svg")
	_check = load("res://ui/discord/check.svg")
	_coin = load("res://ui/inventory/coin-token.svg")
	for k in ["squad", "bugs", "news"]:
		_perks[k] = load("res://ui/discord/%s.svg" % k)
	super._ready()
	body.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func _relayout() -> void:
	super._relayout()
	if body:
		body.pivot_offset = _sheet.get_center()

func open_view(next_kind: String, next_view: Dictionary) -> void:
	kind = next_kind
	view = next_view
	_press = ""
	_bob_t = 0.0
	layout()
	if body:
		body.pivot_offset = _sheet.get_center()
	open_popup()
	body.queue_redraw()

func update_view(next_kind: String, next_view: Dictionary) -> void:
	kind = next_kind
	view = next_view
	layout()
	if body:
		body.pivot_offset = _sheet.get_center()
		body.queue_redraw()

func _process(delta: float) -> void:
	super._process(delta)
	if not visible:
		return
	if not bool(GameSettings.get_value("reducedMotion")):
		_bob_t += minf(delta, 0.05)
		body.queue_redraw()

func layout() -> void:
	if _bold == null or _medium == null or view.is_empty():
		return
	var pad_l := maxf(12.0, safe_left)
	var pad_r := maxf(12.0, safe_right)
	var pad_t := maxf(10.0, safe_top)
	var pad_b := maxf(10.0, safe_bottom)
	var room := Vector2(maxf(0.0, size.x - pad_l - pad_r), maxf(0.0, size.y - pad_t - pad_b))

	_compact = size.x <= 720.0 or size.y <= 400.0
	var max_w := 640.0 if kind == "reward" else 560.0
	var sheet_w := minf(max_w, room.x)
	var max_h := minf(312.0 if _compact else 332.0, room.y)
	_hero_w = 144.0 if _compact else 176.0
	var inner_w := maxf(40.0, sheet_w - 6.0)
	var body_col_w := maxf(60.0, inner_w - _hero_w)

	var bpad_t := 13.0 if _compact else 16.0
	var bpad_b := 13.0 if _compact else 16.0
	var bpad_l := 14.0 if _compact else 18.0
	var bpad_r := 46.0 if _compact else 48.0
	var bgap := 8.0 if _compact else 10.0
	_cw = maxf(40.0, body_col_w - bpad_l - bpad_r)

	var title_sz := 17.0 if _compact else 19.0
	var title_lh := title_sz * 1.18
	_title_lines = wrap_text(_bold, str(view.get("title", "")), title_sz, _cw)
	var title_h := _title_lines.size() * title_lh

	_item_lines = []
	var badge_sz := 24.0 if _compact else 26.0
	var mid_h := 0.0
	if kind == "reward":
		var step_gap := 8.0 if _compact else 10.0
		var step_sz := 12.5 if _compact else 13.5
		var step_lh := step_sz * 1.25
		var tw := maxf(40.0, _cw - badge_sz - step_gap)
		var steps: Array = view.get("steps", [])
		for i in steps.size():
			var lines := wrap_text(_medium, str(steps[i]), step_sz, tw)
			var rh := maxf(badge_sz, lines.size() * step_lh)
			_item_lines.append({"lines": lines, "h": rh})
			mid_h += rh
			if i > 0:
				mid_h += 9.0
	else:
		var perk_gap := 8.0 if _compact else 9.0
		var perk_sz := 12.5 if _compact else 13.0
		var perk_lh := perk_sz * 1.25
		var tw := maxf(40.0, _cw - badge_sz - perk_gap)
		var perks: Array = view.get("perks", [])
		for i in perks.size():
			var p: Dictionary = perks[i]
			var lines := wrap_text(_medium, str(p.get("text", "")), perk_sz, tw)
			var rh := maxf(badge_sz, lines.size() * perk_lh)
			_item_lines.append({"lines": lines, "h": rh, "kind": str(p.get("kind", "squad"))})
			mid_h += rh
			if i > 0:
				mid_h += 7.0

	var prob_text := str(view.get("problem", "")) if kind == "reward" else ""
	_problem_lines = PackedStringArray()
	var prob_h := 0.0
	if prob_text != "":
		var prob_lh := 12.5 * 1.25
		_problem_lines = wrap_text(_bold, prob_text, 12.5, maxf(40.0, _cw - 24.0))
		prob_h = _problem_lines.size() * prob_lh + 18.0

	var btn_h := 40.0 if _compact else 44.0
	var body_h := bpad_t + title_h + bgap + mid_h + bgap + 2.0 + btn_h + bpad_b
	if prob_h > 0.0:
		body_h += bgap + prob_h

	var burst_sz := 80.0 if _compact else 96.0
	var hero_gap := 10.0 if _compact else 12.0
	var hero_pad_y := 14.0 if _compact else 18.0
	var pill_h := ((22.0 if _compact else 26.0) + (6.0 if _compact else 8.0) + 5.0) if kind == "reward" else 23.2
	var hero_h := hero_pad_y * 2.0 + burst_sz + hero_gap + pill_h

	var sheet_h := minf(max_h, ceilf(maxf(hero_h, body_h) + 6.0))
	_sheet = Rect2(roundf(pad_l + (room.x - sheet_w) / 2.0), roundf(pad_t + (room.y - sheet_h) / 2.0), roundf(sheet_w), roundf(sheet_h))
	_close_r = Rect2(_sheet.end.x - 3.0 - 10.0 - 36.0, _sheet.position.y + 3.0 + 10.0, 36.0, 36.0)

	_body_x = _sheet.position.x + 3.0 + _hero_w + bpad_l
	_title_y = _sheet.position.y + 3.0 + bpad_t
	var actions_y := _sheet.end.y - 3.0 - bpad_b - btn_h

	if prob_h > 0.0:
		var prob_y := actions_y - 2.0 - bgap - prob_h
		_problem_r = Rect2(_body_x, prob_y, _cw, prob_h)
		var free_top := _title_y + title_h + bgap
		var free_bot := prob_y - bgap
		_mid_y = free_top + maxf(0.0, (free_bot - free_top - mid_h) / 2.0)
	else:
		_problem_r = Rect2()
		var free_top := _title_y + title_h + bgap
		var free_bot := actions_y - 2.0 - bgap
		_mid_y = free_top + maxf(0.0, (free_bot - free_top - mid_h) / 2.0)

	if kind == "reward":
		if bool(view.get("joined", false)):
			_join_r = Rect2()
			_claim_r = Rect2(_body_x, actions_y, _cw, btn_h)
		else:
			_join_r = Rect2(_body_x, actions_y, _cw, btn_h)
			_claim_r = Rect2()
		_later_r = Rect2()
	else:
		var later_sz := 13.5 if _compact else 14.0
		var later_pad := 12.0 if _compact else 16.0
		var later_w := ceilf(text_width(_bold, str(view.get("laterLabel", "")), later_sz) + later_pad * 2.0 + 5.0)
		var join_w := maxf(60.0, _cw - later_w - 10.0)
		_join_r = Rect2(_body_x, actions_y, join_w, btn_h)
		_later_r = Rect2(_body_x + join_w + 10.0, actions_y, later_w, btn_h)
		_claim_r = Rect2()

func _draw_body() -> void:
	if not _sheet.has_area() or view.is_empty():
		return
	# Sheet: 3 px ink border, 20 px radius, white fill.
	round_rect(_sheet, 20.0, OPT_INK)
	var inner := _sheet.grow(-3.0)
	round_rect(inner, 17.0, WHITE)

	# Left hero column: blurple fill inside left rounded corners + 3 px vertical ink divider.
	var hero_fill_w := _hero_w - 3.0
	var hero_rect := Rect2(inner.position, Vector2(hero_fill_w, inner.size.y))
	round_rect(hero_rect, 17.0, BLURPLE)
	ci.draw_rect(Rect2(hero_rect.end.x - 17.0, hero_rect.position.y, 17.0, hero_rect.size.y), BLURPLE)
	ci.draw_rect(Rect2(hero_rect.end.x, inner.position.y, 3.0, inner.size.y), OPT_INK)

	_draw_hero(hero_rect)
	_draw_right()
	draw_x(_close_r, _press == "close")

func _draw_hero(hero_rect: Rect2) -> void:
	var burst_sz := 80.0 if _compact else 96.0
	var mark_w := 46.0 if _compact else 56.0
	var hero_gap := 10.0 if _compact else 12.0
	var pill_h := ((22.0 if _compact else 26.0) + (6.0 if _compact else 8.0) + 5.0) if kind == "reward" else 23.2
	var total_h := burst_sz + hero_gap + pill_h
	var cx := hero_rect.get_center().x
	var top_y := hero_rect.position.y + (hero_rect.size.y - total_h) / 2.0

	# discord-hero-bob: 2400 ms ease-in-out, 0 -> -4 px -> 0.
	var bob := 0.0
	if not bool(GameSettings.get_value("reducedMotion")):
		var u := fmod(_bob_t, 2.4) / 2.4
		var e := ease_in_out(u * 2.0) if u < 0.5 else 1.0 - ease_in_out(u * 2.0 - 1.0)
		bob = -4.0 * e

	var bc := Vector2(cx, top_y + burst_sz / 2.0 + bob)
	ci.draw_circle(bc, burst_sz / 2.0, OPT_INK, true, -1.0, true)
	ci.draw_circle(bc, burst_sz / 2.0 - 3.0, BURST_FILL, true, -1.0, true)
	var mark_h := mark_w * MARK_ASPECT
	if _mark:
		ci.draw_texture_rect(_mark, Rect2(bc - Vector2(mark_w, mark_h) / 2.0, Vector2(mark_w, mark_h)), false)

	var pill_y := top_y + burst_sz + hero_gap
	if kind == "reward":
		var coin_sz := 22.0 if _compact else 26.0
		var prize_sz := 17.0 if _compact else 20.0
		var pad_l := 5.0 if _compact else 6.0
		var pad_r := 10.0 if _compact else 12.0
		var label := str(view.get("prize", "+500"))
		var tw := text_width(_bold, label, prize_sz)
		var pw := minf(hero_rect.size.x - 16.0, pad_l + coin_sz + 6.0 + tw + pad_r + 5.0)
		var pr := Rect2(cx - pw / 2.0, pill_y, pw, pill_h)
		round_rect(pr, pill_h / 2.0, OPT_INK)
		round_rect(pr.grow(-2.5), pill_h / 2.0 - 2.5, GOLD)
		var content_w := coin_sz + 6.0 + tw
		var sx := pr.position.x + 2.5 + pad_l
		var cy := pr.get_center().y
		var max_inner := pr.size.x - 5.0 - pad_l - pad_r
		var k := minf(1.0, max_inner / maxf(1.0, content_w))
		if k < 1.0:
			var pivot := Vector2(pr.get_center().x, cy)
			set_xf(Transform2D(0.0, Vector2.ONE * k, 0.0, pivot * (1.0 - k)))
			sx = pivot.x - content_w / 2.0
		if _coin:
			ci.draw_texture_rect(_coin, Rect2(sx, cy - coin_sz / 2.0, coin_sz, coin_sz), false)
		text(_bold, label, Rect2(sx + coin_sz + 6.0, cy - prize_sz / 2.0, tw + 4.0, prize_sz), prize_sz, OPT_INK, LEFT)
		if k < 1.0:
			set_xf(Transform2D.IDENTITY)
	else:
		var tag := Words.upper(str(view.get("tag", "")))
		var tw := text_width(_bold, tag, 11.0, 0.44)
		var pw := minf(hero_rect.size.x - 16.0, tw + 20.0 + 4.0)
		var pr := Rect2(cx - pw / 2.0, pill_y, pw, pill_h)
		round_rect(pr, pill_h / 2.0, OPT_INK)
		round_rect(pr.grow(-2.0), pill_h / 2.0 - 2.0, GOLD)
		text(_bold, tag, pr.grow(-2.0), 11.0, OPT_INK, HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, INK, 0.44)

func _draw_right() -> void:
	var title_sz := 17.0 if _compact else 19.0
	var title_lh := title_sz * 1.18
	var y := _title_y
	for line in _title_lines:
		text(_bold, line, Rect2(_body_x, y, _cw + 2.0, title_lh), title_sz, OPT_INK, LEFT)
		y += title_lh

	var badge_sz := 24.0 if _compact else 26.0
	var iy := _mid_y
	if kind == "reward":
		var step_gap := 8.0 if _compact else 10.0
		var step_sz := 12.5 if _compact else 13.5
		var step_lh := step_sz * 1.25
		var joined := bool(view.get("joined", false))
		for i in _item_lines.size():
			var item: Dictionary = _item_lines[i]
			var rh := float(item.h)
			var done := i == 0 and joined
			var bc := Vector2(_body_x + badge_sz / 2.0, iy + rh / 2.0)
			ci.draw_circle(bc, badge_sz / 2.0, OPT_INK, true, -1.0, true)
			ci.draw_circle(bc, badge_sz / 2.0 - 2.0, GRASS if done else WHITE, true, -1.0, true)
			if done:
				if _check:
					ci.draw_texture_rect(_check, Rect2(bc - Vector2(7.5, 7.5), Vector2(15.0, 15.0)), false)
			else:
				text(_bold, str(i + 1), Rect2(bc - Vector2(badge_sz, badge_sz) / 2.0, Vector2(badge_sz, badge_sz)), 13.0, OPT_INK)
			var lines: PackedStringArray = item.lines
			var ty := iy + (rh - lines.size() * step_lh) / 2.0
			for line in lines:
				text(_medium, line, Rect2(_body_x + badge_sz + step_gap, ty, _cw - badge_sz - step_gap + 2.0, step_lh), step_sz, OPT_INK, LEFT)
				ty += step_lh
			iy += rh + 9.0
	else:
		var perk_gap := 8.0 if _compact else 9.0
		var perk_sz := 12.5 if _compact else 13.0
		var perk_lh := perk_sz * 1.25
		for i in _item_lines.size():
			var item: Dictionary = _item_lines[i]
			var rh := float(item.h)
			var pkind := str(item.get("kind", "squad"))
			var br := Rect2(_body_x, iy + (rh - badge_sz) / 2.0, badge_sz, badge_sz)
			round_rect(br, 8.0, OPT_INK)
			round_rect(br.grow(-2.0), 6.0, PERK_COLORS.get(pkind, GRASS) as Color)
			var icon: Texture2D = _perks.get(pkind)
			if icon:
				ci.draw_texture_rect(icon, Rect2(br.get_center() - Vector2(7.5, 7.5), Vector2(15.0, 15.0)), false)
			var lines: PackedStringArray = item.lines
			var ty := iy + (rh - lines.size() * perk_lh) / 2.0
			for line in lines:
				text(_medium, line, Rect2(_body_x + badge_sz + perk_gap, ty, _cw - badge_sz - perk_gap + 2.0, perk_lh), perk_sz, OPT_INK, LEFT)
				ty += perk_lh
			iy += rh + 7.0

	if _problem_r.has_area() and not _problem_lines.is_empty():
		round_rect(_problem_r, 10.0, BRICK)
		round_rect(_problem_r.grow(-2.0), 8.0, PROBLEM_BG)
		var prob_lh := 12.5 * 1.25
		var py := _problem_r.position.y + 9.0
		for line in _problem_lines:
			text(_bold, line, Rect2(_problem_r.position.x + 12.0, py, _problem_r.size.x - 24.0, prob_lh), 12.5, PROBLEM_TEXT, LEFT)
			py += prob_lh

	var btn_sz := 13.5 if _compact else 15.0
	if _join_r.has_area():
		round_rect(_join_r, 12.0, OPT_INK)
		round_rect(_join_r.grow(-2.5), 9.5, BLURPLE_DOWN if _press == "join" else BLURPLE)
		_draw_icon_button_label(_join_r, _mark, Vector2(20.0, 20.0 * MARK_ASPECT), 8.0, str(view.get("joinLabel", "")), btn_sz, WHITE, 1.0)

	if _claim_r.has_area():
		var busy := bool(view.get("busy", false))
		var alpha := 0.7 if busy else 1.0
		var edge := WHITE.lerp(OPT_INK, alpha)
		var fill := WHITE.lerp(GOLD_DOWN if (_press == "claim" and not busy) else GOLD, alpha)
		var ink := WHITE.lerp(OPT_INK, alpha)
		round_rect(_claim_r, 12.0, edge)
		round_rect(_claim_r.grow(-2.5), 9.5, fill)
		_draw_icon_button_label(_claim_r, _coin, Vector2(22.0, 22.0), 7.0, str(view.get("claimLabel", "")), btn_sz, ink, alpha)

	if _later_r.has_area():
		var later_sz := 13.5 if _compact else 14.0
		round_rect(_later_r, 12.0, OPT_INK)
		round_rect(_later_r.grow(-2.5), 9.5, PRESSED if _press == "later" else WHITE)
		text(_bold, str(view.get("laterLabel", "")), _later_r.grow(-2.5), later_sz, OPT_INK)

## Draws an icon + single-line label centred in `r`, scaling cleanly via transform only if a long
## translation would exceed the button's inner width (keeps font sizes fixed).
func _draw_icon_button_label(r: Rect2, icon: Texture2D, icon_size: Vector2, gap: float, label: String, sz: float, color: Color, icon_alpha: float) -> void:
	var tw := text_width(_bold, label, sz)
	var content_w := icon_size.x + gap + tw
	var max_w := maxf(20.0, r.size.x - 20.0)
	var k := minf(1.0, max_w / maxf(1.0, content_w))
	var c := r.get_center()
	if k < 1.0:
		set_xf(Transform2D(0.0, Vector2.ONE * k, 0.0, c * (1.0 - k)))
	var sx := c.x - content_w / 2.0
	if icon:
		ci.draw_texture_rect(icon, Rect2(sx, c.y - icon_size.y / 2.0, icon_size.x, icon_size.y), false, Color(1, 1, 1, icon_alpha))
	text(_bold, label, Rect2(sx + icon_size.x + gap, c.y - sz / 2.0, tw + 4.0, sz), sz, color, LEFT)
	if k < 1.0:
		set_xf(Transform2D.IDENTITY)

func _hit(p: Vector2) -> String:
	if _close_r.grow(6.0).has_point(p) or not _sheet.has_point(p):
		return "close"
	if _join_r.has_area() and _join_r.has_point(p):
		return "join"
	if _claim_r.has_area() and _claim_r.has_point(p):
		return "claim"
	if _later_r.has_area() and _later_r.has_point(p):
		return "later"
	return ""

func _gui_input(event: InputEvent) -> void:
	if not visible or is_closing():
		return
	var p := Vector2.ZERO
	var down := false
	if event is InputEventScreenTouch and event.index == 0:
		p = event.position
		down = event.pressed
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		p = event.position
		down = event.pressed
	elif (event is InputEventScreenDrag and event.index == 0) or (event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0):
		if _press != "":
			accept_event()
			var over := _hit(event.position)
			if over != _press:
				_press = ""
				body.queue_redraw()
		return
	else:
		return
	accept_event()
	var on := _hit(p)
	if down:
		_press = on
		body.queue_redraw()
		return
	var was := _press
	_press = ""
	body.queue_redraw()
	if on != "" and on == was:
		tap(on)

func _input(event: InputEvent) -> void:
	if visible and not is_closing() and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		tap("close")

## Activates a button ("join", "claim", "later", "close") — also callable by dev arguments.
func tap(what: String) -> void:
	if not visible or is_closing():
		return
	match what:
		"join":
			if not _join_r.has_area():
				return
			if kind == "reward":
				action_tapped.emit("reward-join")
			else:
				close_popup()
				action_tapped.emit("invite-join")
		"claim":
			if not _claim_r.has_area() or bool(view.get("busy", false)):
				return
			action_tapped.emit("reward-claim")
		"later", "close":
			close_popup()
			action_tapped.emit("reward-dismiss" if kind == "reward" else "invite-dismiss")
