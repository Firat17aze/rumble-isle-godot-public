# The results screen's battle pass cards (live ui/components/resultPassProgress.ts + styles/results.css):
# a small card per challenge the match moved plus the tier, popping out of the left edge under the
# placement one after another, each filling its own tube (a finished challenge turns green and pays
# its XP, a new tier pops the medal), then they leave; more than fit come as a second group.
class_name ResultsPass
extends RefCounted

## MatchResultsScreen onSound ("tier-up", "challenge"), progress 0..1.
signal sound(name: String, progress: float)

const IN_MS := 340.0
const STAGGER_MS := 130.0
const FILL_MS := 900.0
const TIER_FILL_MS := 560.0
const HOLD_MS := 2300.0
const OUT_MS := 260.0
const DONE_HOP_MS := 340.0
const MEDAL_POP_MS := 520.0
const LINES_AT_ONCE := 3
const LONG_LABEL := 34
const GAP := 4.0

const DIR := "res://ui/pass/"
const DARK := Color("02265a")
const CARD_BLUE := Color("29b8f7")
const CARD_DONE := Color("6fd62f")
const CARD_TIER := Color("f48a17")
const MEDAL_EDGE := Color("8a4300")
const MEDAL_GOLD := Color("ffcc36")
const MEDAL_RING := Color("fff0a8")
const XP_GOLD := Color("ffe45c")
const FILL_GOLD := Color("ffcc36")
const FILL_DONE := Color("35c03e")
const MODE_COLOR := {
	"royale": Color("ff5b3a"),
	"soccer": Color("35c03e"),
	"zombies": Color("a957ff"),
	"any": Color("2f85fd"),
}
const KNOWN_ICONS := [
	"check", "star", "royale", "soccer", "zombies", "fist", "shotgun", "scope",
	"pistol", "crate", "chute", "storm", "heart", "double", "first", "trophy", "any",
]

var active := false
var _still := false
var _groups: Array = []
var _lines: Array = []
var _gt := 0.0
var _out_start := 0.0
var _group_end := 0.0
var _styles := {}
var _icons := {}

## Plays the battle pass cards once (`still`: reduced motion, no slides or count-up).
func play(progress: Dictionary, still := false) -> void:
	stop()
	if progress.is_empty():
		return
	_still = still
	var challenges: Array = progress.get("challenges", [])
	_groups.append({"tier": progress, "moves": challenges.slice(0, LINES_AT_ONCE - 1)})
	var i := LINES_AT_ONCE - 1
	while i < challenges.size():
		_groups.append({"tier": {}, "moves": challenges.slice(i, i + LINES_AT_ONCE)})
		i += LINES_AT_ONCE
	_start_next_group()

## Stops playback and frees cached styles and icon references.
func stop() -> void:
	active = false
	_groups.clear()
	_lines.clear()
	_styles.clear()
	_icons.clear()
	_gt = 0.0
	_out_start = 0.0
	_group_end = 0.0

## Advances by `ms`. Returns true when the visible group changed or playback ended (re-fit hero lift).
func step(ms: float) -> bool:
	if not active:
		return false
	_gt += ms
	if not _still:
		for line in _lines:
			if str(line.kind) == "tier":
				var tier_up_at: float = float(line.tier_up_at)
				if tier_up_at >= 0.0 and not bool(line.sounded) and _gt >= tier_up_at:
					line.sounded = true
					sound.emit("tier-up", 1.0)
			else:
				var done_at: float = float(line.done_at)
				if done_at >= 0.0 and not bool(line.sounded) and _gt >= done_at:
					line.sounded = true
					sound.emit("challenge", 1.0)
	if _gt >= _group_end:
		if _groups.is_empty():
			stop()
		else:
			_start_next_group()
		return true
	return false

func _start_next_group() -> void:
	_lines.clear()
	_gt = 0.0
	if _groups.is_empty():
		active = false
		return
	var group: Dictionary = _groups.pop_front()
	var tier: Dictionary = group.tier
	var moves: Array = group.moves
	var has_tier := not tier.is_empty()
	var offset := 1 if has_tier else 0
	var tier_time := 0.0
	if has_tier:
		var tier_num := int(tier.get("tier", 1))
		var tier_up := int(tier.get("tierUp", 0))
		var fill_from := clampf(float(tier.get("fillFrom", 0.0)), 0.0, 1.0)
		var fill_to := clampf(float(tier.get("fillTo", 0.0)), 0.0, 1.0)
		var xp_earned := int(tier.get("xpEarned", 0))
		tier_time = 0.0 if _still else (IN_MS + TIER_FILL_MS * 2.0 if tier_up > 0 else IN_MS + FILL_MS)
		_lines.append({
			"kind": "tier",
			"index": 0,
			"height": 38.0,
			"tier": tier_num,
			"tier_before": tier_num - tier_up,
			"tier_up": tier_up,
			"xp_earned": xp_earned,
			"xp_ms": TIER_FILL_MS * 2.0 if tier_up > 0 else FILL_MS,
			"fill_from": fill_from,
			"fill_to": fill_to,
			"tier_up_at": IN_MS + TIER_FILL_MS if (not _still and tier_up > 0) else -1.0,
			"sounded": false,
		})
	for idx in moves.size():
		var move: Dictionary = moves[idx]
		var line_idx := idx + offset
		var target := maxf(1.0, float(move.get("target", 1.0)))
		var from_v := float(move.get("from", 0.0))
		var to_v := float(move.get("to", 0.0))
		var label := Words.t(str(move.get("label", "")))
		var is_long := label.length() > LONG_LABEL
		var unit := str(move.get("unit", "count"))
		var unit_sfx := " min" if unit == "minutes" else ""
		var count_text := "%d/%d%s" % [_amount(to_v, unit), _amount(target, unit), unit_sfx]
		var is_done := bool(move.get("done", false))
		var xp := int(move.get("xp", 0))
		var fill_start := IN_MS + line_idx * STAGGER_MS
		_lines.append({
			"kind": "challenge",
			"index": line_idx,
			"height": 35.5 if is_long else 36.5,
			"label": label,
			"long": is_long,
			"mode": str(move.get("mode", "any")),
			"icon": str(move.get("icon", "")),
			"from_frac": clampf(from_v / target, 0.0, 1.0),
			"to_frac": clampf(to_v / target, 0.0, 1.0),
			"count_text": count_text,
			"done_text": Words.t("+{xp} XP", {"xp": xp}) if xp > 0 else count_text,
			"done": is_done,
			"fill_start": fill_start,
			"done_at": fill_start + FILL_MS if (not _still and is_done) else -1.0,
			"sounded": false,
			"fit_w": -1.0,
			"fit_label": "",
		})
	active = not _lines.is_empty()
	if _still:
		_out_start = INF
		_group_end = FILL_MS + HOLD_MS
	else:
		var settled := maxf(tier_time, IN_MS + (moves.size() - 1 + offset) * STAGGER_MS + FILL_MS)
		_out_start = settled + HOLD_MS
		_group_end = _out_start + OUT_MS + (_lines.size() - 1) * (STAGGER_MS / 2.0)

static func _amount(value: float, unit: String) -> int:
	return floori(value / 60.0) if unit == "minutes" else floori(value)

## CSS width of .result-pass: calc(min(232px, 36vw) + env(safe-area-inset-left)).
static func pass_width(s: UiScreen) -> float:
	return minf(232.0, 0.36 * s.size.x) + s.env_left

## Total height of the currently visible group of cards (0 when hidden).
func total_height() -> float:
	if not active or _lines.is_empty():
		return 0.0
	var h := GAP * maxf(0.0, float(_lines.size() - 1))
	for line in _lines:
		h += float(line.height)
	return h

## Draws the active group on `s.ci` (caller sets `s.ci` to the top overlay layer).
func draw(s: UiScreen) -> void:
	if not active or _lines.is_empty():
		return
	var pass_w := pass_width(s)
	var line_w := pass_w + 16.0
	var content_x := maxf(6.0, s.env_left)
	var right_edge := pass_w - 9.0
	var y := s.size.y - maxf(8.0, s.safe_bottom) - total_height()
	for line in _lines:
		var h: float = float(line.height)
		var card_rect := Rect2(-16.0, y, line_w, h)
		var tx := _line_tx(line, line_w)
		if tx > -line_w * 1.04:
			s.set_xf(Transform2D(0.0, Vector2(tx, 0.0)))
			if str(line.kind) == "tier":
				_draw_tier(s, line, card_rect, content_x, right_edge)
			else:
				_draw_challenge(s, line, card_rect, content_x, right_edge)
		y += h + GAP
	s.set_xf(Transform2D.IDENTITY)

func _line_tx(line: Dictionary, line_w: float) -> float:
	if _still:
		return 0.0
	var idx := int(line.index)
	var out_at := _out_start + idx * (STAGGER_MS / 2.0)
	if _gt >= out_at:
		var u := clampf((_gt - out_at) / OUT_MS, 0.0, 1.0)
		return lerpf(0.0, -1.05 * line_w, UiScreen.bezier(u, 0.5, 0.0, 0.8, 0.4))
	if str(line.kind) == "challenge":
		var done_at: float = float(line.done_at)
		if done_at >= 0.0 and _gt >= done_at and _gt < done_at + DONE_HOP_MS:
			var u := (_gt - done_at) / DONE_HOP_MS
			if u < 0.4:
				return lerpf(0.0, 7.0, UiScreen.bezier(u / 0.4, 0.2, 1.5, 0.4, 1.0))
			return lerpf(7.0, 0.0, UiScreen.bezier((u - 0.4) / 0.6, 0.2, 1.5, 0.4, 1.0))
	var in_at := idx * STAGGER_MS
	if _gt < in_at:
		return -1.05 * line_w
	if _gt < in_at + IN_MS:
		var u := (_gt - in_at) / IN_MS
		return lerpf(-1.05 * line_w, 0.0, UiScreen.bezier(u, 0.2, 1.3, 0.4, 1.0))
	return 0.0

func _draw_tier(s: UiScreen, line: Dictionary, r: Rect2, content_x: float, right_edge: float) -> void:
	_draw_card_box(s, r, CARD_TIER)
	var tier_up := int(line.tier_up)
	var tier_up_at: float = float(line.tier_up_at)
	var is_up := not _still and tier_up > 0 and _gt >= tier_up_at
	# Medal: 29x29 gold circle, 2 px burnt-brown border, 1.5 px pale inner ring, 16 px white number.
	var mc := Vector2(content_x + 14.5, r.get_center().y)
	var keep := s.base_xf
	if is_up and _gt < tier_up_at + MEDAL_POP_MS:
		var u := (_gt - tier_up_at) / MEDAL_POP_MS
		var sc := 1.0
		var rot := 0.0
		if u < 0.35:
			var e := UiScreen.bezier(u / 0.35, 0.2, 1.6, 0.4, 1.0)
			sc = lerpf(1.0, 1.5, e)
			rot = lerpf(0.0, -12.0, e)
		elif u < 0.65:
			var e := UiScreen.bezier((u - 0.35) / 0.30, 0.2, 1.6, 0.4, 1.0)
			sc = lerpf(1.5, 0.92, e)
			rot = lerpf(-12.0, 6.0, e)
		else:
			var e := UiScreen.bezier((u - 0.65) / 0.35, 0.2, 1.6, 0.4, 1.0)
			sc = lerpf(0.92, 1.0, e)
			rot = lerpf(6.0, 0.0, e)
		s.set_xf(keep * ResultsScreen._about(mc, Vector2(sc, sc), Vector2.ZERO, deg_to_rad(rot)))
	s.ci.draw_circle(mc, 14.5, MEDAL_EDGE, true, -1.0, true)
	s.ci.draw_circle(mc, 12.5, MEDAL_GOLD, true, -1.0, true)
	s.ci.draw_arc(mc, 9.75, 0.0, TAU, 36, MEDAL_RING, 1.5, true)
	var shown_tier := int(line.tier) if (_still or is_up) else int(line.tier_before)
	s.text(UiScreen.display_font(), str(shown_tier), Rect2(mc - Vector2(14.5, 14.5), Vector2(29.0, 29.0)), 16.0, Color.WHITE)
	s.set_xf(keep)
	# Body: head (BATTLE PASS / TIER UP! + XP) over the 13 px tier tube.
	var body_x := content_x + 29.0 + 6.0
	var body_w := maxf(10.0, right_edge - body_x)
	var body_y := r.get_center().y - 15.0
	var xp_text := ""
	if _still:
		xp_text = Words.t("+{xpEarned} XP", {"xpEarned": int(line.xp_earned)})
	elif _gt < IN_MS:
		xp_text = Words.t("+0 XP")
	else:
		var p := clampf((_gt - IN_MS) / maxf(1.0, float(line.xp_ms)), 0.0, 1.0)
		xp_text = Words.t("+{xp} XP", {"xp": roundi(float(line.xp_earned) * p)})
	var f := UiScreen.display_font()
	var xp_w := s.text_width(f, xp_text, 13.0) + 2.0
	s.text(f, xp_text, Rect2(body_x + body_w - xp_w, body_y, xp_w, 15.0), 13.0, XP_GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	var label := Words.t("TIER UP!") if is_up else Words.t("BATTLE PASS")
	var label_room := maxf(8.0, body_w - xp_w - 6.0)
	var shown_label := _fit_spaced(s, f, label, 13.0, label_room, 13.0 * 0.03)
	s.text(f, shown_label, Rect2(body_x + 1.0, body_y, label_room, 15.0), 13.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, DARK, 13.0 * 0.03)
	var fill: float = float(line.fill_to)
	if not _still:
		var from_f: float = float(line.fill_from)
		if _gt < IN_MS:
			fill = from_f
		elif tier_up <= 0:
			var k := UiScreen.bezier((_gt - IN_MS) / FILL_MS, 0.3, 0.7, 0.3, 1.0)
			fill = lerpf(from_f, float(line.fill_to), k)
		elif _gt < IN_MS + TIER_FILL_MS:
			var k := UiScreen.bezier((_gt - IN_MS) / TIER_FILL_MS, 0.3, 0.7, 0.3, 1.0)
			fill = lerpf(from_f, 1.0, k)
		else:
			var k := UiScreen.bezier((_gt - IN_MS - TIER_FILL_MS) / TIER_FILL_MS, 0.3, 0.7, 0.3, 1.0)
			fill = lerpf(0.0, float(line.fill_to), k)
	_draw_tube(s, Rect2(body_x, body_y + 17.0, body_w, 13.0), fill, FILL_GOLD, "")

func _draw_challenge(s: UiScreen, line: Dictionary, r: Rect2, content_x: float, right_edge: float) -> void:
	var is_done: bool = bool(line.done) and (_still or (float(line.done_at) >= 0.0 and _gt >= float(line.done_at)))
	_draw_card_box(s, r, CARD_DONE if is_done else CARD_BLUE)
	# Icon tile: 25x25, 2 px DARK border, 8 px radius, 3.5 px inner padding (14x14 icon).
	var ib := Rect2(content_x, r.get_center().y - 12.5, 25.0, 25.0)
	_draw_icon_box(s, ib, MODE_COLOR.soccer if is_done else Color.WHITE)
	var inner_ic := ib.grow(-5.5)
	var mode := str(line.mode)
	var icon_key := str(line.icon)
	if is_done:
		var check_tex := _icon("check")
		if check_tex:
			s.ci.draw_texture_rect(check_tex, inner_ic, false, Color.WHITE)
	elif mode == "soccer" and (icon_key == "" or icon_key == "soccer"):
		_draw_football(s.ci, inner_ic)
	else:
		var key := icon_key if icon_key in KNOWN_ICONS else (mode if mode in KNOWN_ICONS else "any")
		var tex := _icon(key)
		if tex:
			var tint: Color = DARK if mode == "soccer" else MODE_COLOR.get(mode, MODE_COLOR.any)
			s.ci.draw_texture_rect(tex, inner_ic, false, tint)
	# Body: single-line label over the 13 px tube.
	var body_x := content_x + 25.0 + 6.0
	var body_w := maxf(10.0, right_edge - body_x)
	var is_long := bool(line.long)
	var label_px := 10.5 if is_long else 11.5
	var spacing := label_px * (0.01 if is_long else 0.03)
	var label_h := label_px + 2.0
	var body_h := label_h + 2.0 + 13.0
	var body_y := r.get_center().y - body_h / 2.0
	var f := UiScreen.display_font()
	var label_room := maxf(8.0, body_w - 2.0)
	if absf(float(line.fit_w) - label_room) > 0.5:
		line.fit_w = label_room
		line.fit_label = _fit_spaced(s, f, str(line.label), label_px, label_room, spacing)
	s.text(f, str(line.fit_label), Rect2(body_x + 1.0, body_y, label_room, label_h), label_px, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, DARK, spacing)
	var fill: float = float(line.to_frac)
	if not _still:
		var start_ms: float = float(line.fill_start)
		if _gt < start_ms:
			fill = float(line.from_frac)
		else:
			var k := UiScreen.bezier((_gt - start_ms) / FILL_MS, 0.3, 0.7, 0.3, 1.0)
			fill = lerpf(float(line.from_frac), float(line.to_frac), k)
	var count_str: String = str(line.done_text) if is_done else str(line.count_text)
	_draw_tube(s, Rect2(body_x, body_y + label_h + 2.0, body_w, 13.0), fill, FILL_DONE if is_done else FILL_GOLD, count_str)

func _draw_card_box(s: UiScreen, r: Rect2, fill: Color) -> void:
	s.ci.draw_style_box(_card_style(s, DARK, true), Rect2(r.position + Vector2(0.0, 2.0), r.size))
	s.ci.draw_style_box(_card_style(s, fill, false), r)

func _card_style(s: UiScreen, fill: Color, shadow: bool) -> StyleBoxFlat:
	var key := "card:%s:%d:%.2f" % [fill.to_html(), 1 if shadow else 0, s.ui_scale]
	var sb: StyleBoxFlat = _styles.get(key)
	if sb == null:
		sb = StyleBoxFlat.new()
		sb.bg_color = fill
		sb.border_color = DARK
		sb.border_width_left = 0
		sb.border_width_top = 0 if shadow else 2
		sb.border_width_right = 0 if shadow else 2
		sb.border_width_bottom = 0 if shadow else 2
		sb.corner_radius_top_left = 0
		sb.corner_radius_bottom_left = 0
		sb.corner_radius_top_right = 11
		sb.corner_radius_bottom_right = 11
		sb.anti_aliasing = true
		sb.anti_aliasing_size = 1.0 / maxf(1.0, s.ui_scale)
		sb.corner_detail = 12
		_styles[key] = sb
	return sb

func _draw_icon_box(s: UiScreen, r: Rect2, fill: Color) -> void:
	var key := "icon:%s:%.2f" % [fill.to_html(), s.ui_scale]
	var sb: StyleBoxFlat = _styles.get(key)
	if sb == null:
		sb = StyleBoxFlat.new()
		sb.bg_color = fill
		sb.border_color = DARK
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(8)
		sb.anti_aliasing = true
		sb.anti_aliasing_size = 1.0 / maxf(1.0, s.ui_scale)
		sb.corner_detail = 10
		_styles[key] = sb
	s.ci.draw_style_box(sb, r)

func _draw_tube(s: UiScreen, track: Rect2, fill: float, fill_color: Color, count_str: String) -> void:
	s.round_rect(track, 6.5, DARK)
	var inner := track.grow(-1.5)
	var w := inner.size.x * clampf(fill, 0.0, 1.0)
	if w > 0.5:
		UiScreen.pill_fill(s.ci, inner, w, fill_color)
	if count_str != "":
		s.text(UiScreen.display_font(), count_str, track, 9.5, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 1.0, 0.5, DARK)

## CHALLENGE_ICON.soccer when not done: white ball with #02265a outline, pentagon and seams.
static func _draw_football(ci: CanvasItem, r: Rect2) -> void:
	var u := r.size.x / 24.0
	var c := r.position + Vector2(12.0, 12.0) * u
	ci.draw_circle(c, 9.0 * u, Color.WHITE, true, -1.0, true)
	ci.draw_arc(c, 9.0 * u, 0.0, TAU, 32, DARK, 2.2 * u, true)
	var pent := PackedVector2Array([
		r.position + Vector2(12.0, 7.5) * u,
		r.position + Vector2(15.6, 10.1) * u,
		r.position + Vector2(14.2, 14.3) * u,
		r.position + Vector2(9.8, 14.3) * u,
		r.position + Vector2(8.4, 10.1) * u,
	])
	ci.draw_colored_polygon(pent, DARK)
	var seams := [
		[Vector2(12.0, 3.0), Vector2(12.0, 7.5)],
		[Vector2(15.6, 10.1), Vector2(20.2, 8.6)],
		[Vector2(14.2, 14.3), Vector2(17.0, 18.2)],
		[Vector2(9.8, 14.3), Vector2(7.0, 18.2)],
		[Vector2(8.4, 10.1), Vector2(3.8, 8.6)],
	]
	for seg in seams:
		ci.draw_line(r.position + (seg[0] as Vector2) * u, r.position + (seg[1] as Vector2) * u, DARK, 1.8 * u, true)

func _icon(name: String) -> Texture2D:
	if not _icons.has(name):
		var path := DIR + "icon-%s.svg" % name
		_icons[name] = load(path) if ResourceLoader.exists(path) else null
	return _icons[name]

static func _fit_spaced(s: UiScreen, font: Font, text_str: String, px: float, max_w: float, spacing: float) -> String:
	if s.text_width(font, text_str, px, spacing) <= max_w + 0.5:
		return text_str
	var out := text_str
	while out.length() > 1 and s.text_width(font, out + "…", px, spacing) > max_w:
		out = out.left(-1)
	return out.strip_edges(false) + "…"
