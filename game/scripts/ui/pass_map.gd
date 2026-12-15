# The lobby's battle pass button (ui/components/passMap.ts + skin.css .lobby-season / .pass-map): a
# paper treasure map whose coin (the tier) walks a dashed trail as XP comes in, and on reaching the X
# levels up to the next number and hops back to the start. XP only comes from matches, so the walk
# plays when the player next sees the lobby, from where the coin stood last time (remembered per
# season on this device, user://pass-map.json). The drawing is live's SVG (viewBox 150 x 74) drawn
# natively in its own coordinates; the little motions are live's keyframes (the plaque's shine, the
# twinkles, the coin's bob, the X's pulse, the map's hop while rewards wait).
class_name PassMap
extends RefCounted

const STORE := "user://pass-map.json"
const TRAIL := [Vector2(20, 55), Vector2(32, 45), Vector2(45, 53), Vector2(58, 43), Vector2(71, 51),
	Vector2(84, 42), Vector2(97, 50), Vector2(110, 43), Vector2(118, 46), Vector2(124, 46)]
const DASHES := 17
const TWINKLES := [Vector2(20, 3), Vector2(12, 66), Vector2(136, 64)]
const WALK_PER_SECOND := 0.42
const POP := 0.42
const LEVEL_UP := 1.05
const START_DELAY := 0.6
const MAX_WALKED_LEVELS := 1
const PAPER := [Vector2(7, 26), Vector2(28, 20), Vector2(50, 24), Vector2(72, 19), Vector2(96, 23), Vector2(120, 19),
	Vector2(143, 24), Vector2(139, 37), Vector2(143, 49), Vector2(138, 61), Vector2(141, 71), Vector2(116, 68),
	Vector2(93, 72), Vector2(68, 68), Vector2(46, 72), Vector2(24, 68), Vector2(5, 72), Vector2(9, 56), Vector2(5, 43)]
const PLAQUE := [Vector2(17, 2), Vector2(129, 2), Vector2(135, 12), Vector2(129, 22), Vector2(17, 22), Vector2(11, 12)]
const SHINE := [[Vector2(8, 0), Vector2(20, 0), Vector2(12, 24), Vector2(0, 24)], [Vector2(25, 0), Vector2(30, 0), Vector2(22, 24), Vector2(17, 24)]]
const STAR := [Vector2(0, -4.5), Vector2(1.3, -1.3), Vector2(4.5, 0), Vector2(1.3, 1.3), Vector2(0, 4.5), Vector2(-1.3, 1.3), Vector2(-4.5, 0), Vector2(-1.3, -1.3)]
const TWINKLE := [Vector2(0, -5), Vector2(1.3, -1.3), Vector2(5, 0), Vector2(1.3, 1.3), Vector2(0, 5), Vector2(-1.3, 1.3), Vector2(-5, 0), Vector2(-1.3, -1.3)]
const INK := Color("363c40")
const ORANGE := Color("d9622b")
const BRICK := Color("c8463a")
const GOLD := Color("f2c94c")

## The season's latest (ApiSeasonSummary): {id, number, name, tier, maxTier, tierProgress, premium, claimable}.
var season: Dictionary = {}
var shown_tier := 0
var shown_progress := 0.0
var walking := false
var _delay := -1.0
var _level_up := -1.0
var _pending := false

static var _legs: Array = []
static var _length := 0.0

static func _setup() -> void:
	if not _legs.is_empty():
		return
	for i in range(1, TRAIL.size()):
		var leg: float = (TRAIL[i] as Vector2).distance_to(TRAIL[i - 1])
		_legs.append(leg)
		_length += leg

## The point `progress` (0-1) of the way along the trail.
static func trail_point(progress: float) -> Vector2:
	_setup()
	var left := clampf(progress, 0.0, 1.0) * _length
	for i in _legs.size():
		var leg: float = _legs[i]
		if left <= leg:
			return (TRAIL[i] as Vector2).lerp(TRAIL[i + 1], left / leg)
		left -= leg
	return TRAIL[TRAIL.size() - 1]

## The season's latest state: walks there from where the coin last stood (`visible`: the lobby is in
## view now; else as it comes into view, flush()).
func set_season(next: Dictionary, visible := true) -> void:
	season = next
	if walking or _delay >= 0.0:
		return   # a walk picks up the newest target as it goes
	var from := _walk_start()
	if from.is_empty():
		_place(int(next.get("tier", 1)), _progress_of(next))
		_store()
		return
	_place(int(from.tier), float(from.progress))
	_pending = true
	if visible:
		flush()

## The lobby came into view: the coin sets off after START_DELAY.
func flush() -> void:
	if not _pending:
		return
	_pending = false
	walking = true
	_delay = START_DELAY

func _progress_of(s: Dictionary) -> float:
	return clampf(float(s.get("tierProgress", 0.0)), 0.0, 1.0)

## walkStart: from where it last stood, or {} to just appear (never seen, another season, no rise).
func _walk_start() -> Dictionary:
	if not FileAccess.file_exists(STORE):
		return {}
	var last: Variant = JSON.parse_string(FileAccess.get_file_as_string(STORE))
	if not (last is Dictionary) or str(last.get("seasonId", "")) != str(season.get("id", "")):
		return {}
	var tier := int(season.get("tier", 1))
	var progress := _progress_of(season)
	var lt := int(last.get("tier", 0))
	var lp := float(last.get("progress", 0.0))
	if not (tier > lt or (tier == lt and progress > lp)):
		return {}
	if tier - lt > MAX_WALKED_LEVELS:
		return {"tier": tier - MAX_WALKED_LEVELS, "progress": 0.0}
	return {"tier": lt, "progress": lp}

func _store() -> void:
	var f := FileAccess.open(STORE, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"seasonId": str(season.get("id", "")), "tier": int(season.get("tier", 1)), "progress": _progress_of(season)}))

func _place(tier: int, progress: float) -> void:
	shown_tier = tier
	shown_progress = progress

## The walk, each frame (seconds).
func step(dt: float) -> void:
	if not walking:
		return
	if _delay >= 0.0:
		_delay -= dt
		if _delay >= 0.0:
			return
		_delay = -1.0
	dt = minf(dt, 0.05)
	var target_tier := int(season.get("tier", 1))
	if _level_up >= 0.0:
		_level_up += dt
		if _level_up < LEVEL_UP:
			return
		_level_up = -1.0
	var aim := 1.0 if shown_tier < target_tier else _progress_of(season)
	if shown_progress < aim:
		_place(shown_tier, minf(aim, shown_progress + WALK_PER_SECOND * dt))
		if shown_progress >= 1.0 and shown_tier < target_tier:
			var tier := shown_tier + 1
			# The last tier stays on the X: there's no next one to walk to.
			_place(tier, 1.0 if tier >= int(season.get("maxTier", 100)) else 0.0)
			_level_up = 0.0
		return
	if shown_tier < target_tier:
		return
	walking = false
	_store()

# --- Drawing ----------------------------------------------------------------------------------------

## The map in `r` (CSS px; live's box is 150.02 x 74.01), at time `t` (s): `pressed` shrinks it (0.94).
func draw(s: UiScreen, r: Rect2, t: float, pressed: bool) -> void:
	var k := r.size.x / 150.0
	var claimable := int(season.get("claimable", 0))
	var alert := claimable > 0
	var premium := bool(season.get("premium", false))
	# The whole drawing: pressed 0.94, and the hop while rewards wait (lobby-season-hop 4.2 s).
	var c := r.get_center()
	var rot := 0.0
	var dy := 0.0
	if alert and not walking:
		var h := fmod(t, 4.2) / 4.2
		if h > 0.78 and h < 0.84:
			var e := _ease_io((h - 0.78) / 0.06)
			rot = lerpf(0.0, -3.0, e)
			dy = lerpf(0.0, -6.0, e)
		elif h >= 0.84 and h < 0.9:
			var e := _ease_io((h - 0.84) / 0.06)
			rot = lerpf(-3.0, 1.0, e)
			dy = lerpf(-6.0, 0.0, e)
		elif h >= 0.9 and h < 0.94:
			var e := _ease_io((h - 0.9) / 0.04)
			rot = lerpf(1.0, 0.0, e)
			dy = lerpf(0.0, -2.0, e)
		elif h >= 0.94:
			dy = lerpf(-2.0, 0.0, _ease_io((h - 0.94) / 0.06))
	var sc := 0.94 if pressed else 1.0
	var xf := Transform2D(deg_to_rad(rot), Vector2(sc, sc), 0.0, c + Vector2(0, dy)) * Transform2D(0.0, -c)
	s.set_xf(xf)
	var m := xf * Transform2D(0.0, Vector2(k, k), 0.0, r.position)
	var ci := s.ci
	ci.draw_set_transform_matrix(m)
	# Paper, its folds, the trail.
	_fill(ci, PAPER, Color("f6e6b8"))
	_stroke(ci, PAPER, INK, 2.5, true)
	_line(ci, Vector2(50, 24), Vector2(46, 72), Color("d9c186"), 2.0, false)
	_line(ci, Vector2(96, 23), Vector2(93, 72), Color("d9c186"), 2.0, false)
	var level_t := _level_up
	var end := trail_point(1.0)
	var start := trail_point(0.0)
	var stays := shown_tier >= int(season.get("maxTier", 100))
	var hop := 0.0 if level_t < POP else minf(1.0, (level_t - POP) / (LEVEL_UP - POP))
	var eased := 0.0 if stays else _smooth(hop)
	var walked := shown_progress
	if level_t >= 0.0:
		walked = 1.0 if stays else 1.0 - eased
	var dash_end := 1.0 - 7.0 / _length
	for i in DASHES:
		var a := trail_point((dash_end * i) / DASHES + 1.0 / _length)
		var b := trail_point((dash_end * (i + 0.62)) / DASHES + 1.0 / _length)
		_line(ci, a, b, ORANGE if (i + 0.5) / DASHES <= walked else Color("bda470"), 3.6, true)
	# The X: pulsing (1.9 s), popping on a level-up.
	var pulse := 1.0 + 0.16 * _wave(t, 1.9)
	var pop := 1.0
	if level_t >= 0.0:
		pop = 1.0 + sin(minf(1.0, level_t / POP) * PI) * 0.5
		pulse = 1.0
	var gx := Transform2D(0.0, Vector2(pulse * pop, pulse * pop), 0.0, end)
	for pair in [[Vector2(-6, -6), Vector2(6, 6)], [Vector2(6, -6), Vector2(-6, 6)]]:
		_line(ci, gx * pair[0], gx * pair[1], INK, 6.6 * pulse * pop, true)
	for pair in [[Vector2(-6, -6), Vector2(6, 6)], [Vector2(6, -6), Vector2(-6, 6)]]:
		_line(ci, gx * pair[0], gx * pair[1], BRICK, 3.6 * pulse * pop, true)
	# Stars flying out of the X on a level-up (700 ms).
	if level_t >= 0.0 and level_t < 0.7:
		var flight := level_t / 0.7
		for i in 7:
			var angle := (float(i) / 7.0) * TAU + 0.4
			var reach := 8.0 + _smooth(flight) * 21.0
			var st := Transform2D(0.0, Vector2.ONE * (1.2 - flight * 0.5), 0.0, end + Vector2(cos(angle), sin(angle)) * reach)
			var pts := PackedVector2Array()
			for p in STAR:
				pts.append(st * p)
			var a := 1.0 - flight * flight
			_fill(ci, pts, Color(GOLD, a))
			_stroke(ci, pts, Color(INK, a), 1.3, true)
	# The plaque: gold (orange once premium is bought), its shine sweeping across, its line.
	_fill(ci, PLAQUE, ORANGE if premium else GOLD)
	var period := 2.6 if alert else 4.6
	var u := fmod(t, period) / period
	var shine_x := -34.0 if u <= 0.6 else (150.0 if u >= 0.88 else lerpf(-34.0, 150.0, (u - 0.6) / 0.28))
	for shape in SHINE:
		var moved := PackedVector2Array()
		for p in shape:
			moved.append(p + Vector2(shine_x, 0))
		for clipped in Geometry2D.intersect_polygons(moved, PackedVector2Array(PLAQUE)):
			# (a hairline left at the plaque's edge has no area to fill)
			if not Geometry2D.triangulate_polygon(clipped).is_empty():
				_fill(ci, clipped, Color(1, 1, 1, 0.65))
	_stroke(ci, PLAQUE, INK, 2.5, true)
	# Twinkles in turn (4.2 s, 1.4 s apart).
	for i in TWINKLES.size():
		var q := fmod(t - i * 1.4 + 42.0, 4.2) / 4.2
		var ts := 0.0
		var tr := 0.0
		if q > 0.72 and q < 0.84:
			var e := _ease_io((q - 0.72) / 0.12)
			ts = lerpf(0.0, 1.4, e)
			tr = lerpf(0.0, 25.0, e)
		elif q >= 0.84 and q < 0.94:
			var e := _ease_io((q - 0.84) / 0.1)
			ts = lerpf(1.4, 0.2, e)
			tr = lerpf(25.0, 45.0, e)
		elif q >= 0.94:
			var e := _ease_io((q - 0.94) / 0.06)
			ts = lerpf(0.2, 0.0, e)
			tr = lerpf(45.0, 0.0, e)
		if ts > 0.01:
			var tw := Transform2D(deg_to_rad(tr), Vector2(ts, ts), 0.0, TWINKLES[i])
			var pts := PackedVector2Array()
			for p in TWINKLE:
				pts.append(tw * p)
			_fill(ci, pts, Color.WHITE)
			_stroke(ci, pts, INK, 1.2, true)
	# The coin: walking the trail (bobbing 1.8 px, 1.9 s), growing on the X and hopping back on a level-up.
	var coin_at := trail_point(shown_progress) + Vector2(0, -1.8 * _wave(t, 1.9))
	var coin_scale := 1.0
	if level_t >= 0.0:
		coin_at = end.lerp(start, eased) - Vector2(0, 0.0 if stays else sin(hop * PI) * 15.0)
		coin_scale = 1.0 + sin(minf(1.0, level_t / POP) * PI) * 0.38
	ci.draw_circle(coin_at, 13.0 * coin_scale, GOLD, true, -1.0, true)
	ci.draw_arc(coin_at, 13.0 * coin_scale, 0.0, TAU, 48, INK, 2.5 * coin_scale, true)
	ci.draw_set_transform_matrix(xf)
	# The words, crisp: BATTLE PASS on the plaque, the tier on the coin.
	var font: Font = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	# (Live leaves them in English; a longer name is set smaller, to stay on the plaque.)
	var words := Words.t("BATTLE PASS")
	var fit := minf(1.0, 101.0 * k / s.text_width(font, words, 14.5 * k, 0.3 * k))
	s.text(font, words, Rect2(r.position + Vector2(11, 2) * k, Vector2(124, 20.8) * k), 14.5 * k * fit, Color.WHITE if premium else INK, HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, INK, 0.3 * k * fit)
	var ts2 := (14.0 if shown_tier > 9 else 16.0) * k * coin_scale
	s.text(font, str(shown_tier), Rect2(r.position + (coin_at - Vector2(13, 9)) * k, Vector2(26, 18) * k), ts2, INK)
	s.set_xf(Transform2D.IDENTITY)
	# The badge: rewards waiting (claimable), on the map's corner; held back while the coin walks.
	if alert and not walking:
		var label := "9+" if claimable > 9 else str(claimable)
		var bk := minf(1.0, k)   # (it shrinks with the map)
		var tw2 := s.text_width(font, label, 12.0)
		var bw := maxf(21.0, tw2 + 14.0) * bk
		var br := Rect2(r.end.x + 0.04 * r.size.x - bw, r.position.y + 0.14 * r.size.y, bw, 21.0 * bk)
		s.round_rect(br, 10.5 * bk, INK)
		s.round_rect(br.grow(-2.0 * bk), 8.5 * bk, BRICK)
		s.text(font, label, Rect2(br.position.x, br.position.y + 0.5 * bk, br.size.x, br.size.y), 12.0 * bk, Color.WHITE)

static func _fill(ci: CanvasItem, pts: Variant, color: Color) -> void:
	ci.draw_colored_polygon(PackedVector2Array(pts), color)

static func _stroke(ci: CanvasItem, pts: Variant, color: Color, width: float, closed: bool) -> void:
	var p := PackedVector2Array(pts)
	if closed:
		p.append(p[0])
	ci.draw_polyline(p, color, width, true)
	# (round joins)
	for q in p:
		ci.draw_circle(q, width / 2.0, color, true, -1.0, true)

static func _line(ci: CanvasItem, a: Vector2, b: Vector2, color: Color, width: float, round_caps: bool) -> void:
	ci.draw_line(a, b, color, width, true)
	if round_caps:
		ci.draw_circle(a, width / 2.0, color, true, -1.0, true)
		ci.draw_circle(b, width / 2.0, color, true, -1.0, true)

## 0..1..0 over `period` s, ease-in-out (the bob and the pulse).
static func _wave(t: float, period: float) -> float:
	var u := fmod(t, period) / period
	return _ease_io(u * 2.0 if u < 0.5 else 2.0 - u * 2.0)

static func _ease_io(x: float) -> float:
	return UiScreen.bezier(clampf(x, 0.0, 1.0), 0.42, 0.0, 0.58, 1.0)

static func _smooth(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)
