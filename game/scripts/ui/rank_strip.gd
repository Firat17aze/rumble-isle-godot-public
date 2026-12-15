# The ranked strip on the results card (live ui/components/rankedResult.ts rankedStrip): the rank's board,
# its name and bar, what the points came from, and the change counting up (or down) with the bar, division by
# division. `data` is tools/sim/ranked.ts rankedResult; the times below are live's, worked out once.
class_name RankStrip
extends RefCounted

## A moment of live's onSound: name, amount.
signal sound(name: String, amount: float)

const INK := Color("1e2b45")
const MUTED := Color("5f6f86")
const GAIN := Color("2f9e44")
const LOSS := Color("5d7290")
const PANEL := Color("eef5ff")
const CHIP_MS := 110.0

var data := {}
var _bold: FontFile
var _t := -1.0            # ms since it began (-1: not yet)
var _runs := []           # {at, ms, from, to, count_from, count, cross, cross_at}
var _end := 0.0           # the count is over
var _cues := []           # [ms, name, amount], in order
var _cue := 0

func _init(result: Dictionary) -> void:
	data = result
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	var chips: Array = data.chips
	for i in chips.size():
		_cues.append([CHIP_MS * (i + 1), "shield" if chips[i].kind == "guard" else "chip", 0.3 + i * 0.1])
	var at := CHIP_MS * chips.size() + 260.0
	if int(data.delta) != 0:
		_cues.append([at, "count", 0.6])
	var counted := 0
	for r in data.runs:
		var run := {"at": at, "ms": float(r.ms), "from": float(r.from), "to": float(r.to), "count_from": counted, "count": int(r.count)}
		at += float(r.ms)
		counted = int(r.count)
		if r.get("cross") is Dictionary:
			run["cross"] = r.cross
			run["cross_at"] = at
			_cues.append([at, "division" if r.cross.up else "division-down", 0.7])
			at += 320.0
		_runs.append(run)
	_end = at
	_cues.append([at, {"gain": "gain", "loss": "loss"}.get(str(data.kind), "tap"), 0.6])

## `still`: reduced motion (its end, at once and quietly).
func play(still: bool) -> void:
	_t = 1e6 if still else 0.0
	if still:
		_cue = _cues.size()

## True on the step it finishes (the promotion comes then).
func step(ms: float) -> bool:
	if _t < 0.0:
		return false
	var was := _t
	_t += ms
	while _cue < _cues.size() and _t >= float(_cues[_cue][0]):
		sound.emit(str(_cues[_cue][1]), float(_cues[_cue][2]))
		_cue += 1
	return was < _end and _t >= _end

# --- Layout (a phone on its side is tighter: max-height 440px) ------------------------------------

## The chips' rows for a strip `w` wide: [[x, row, width], ...].
func _places(s: UiScreen, w: float) -> Array:
	var out := []
	var inner := w - (16.0 if s.size.y <= 440.0 else 20.0)
	var x := 0.0
	var row := 0
	for chip in data.chips:
		var cw := s.text_width(_bold, chip.text, 11.0) + 14.0
		if x > 0.0 and x + cw > inner + 0.1:
			x = 0.0
			row += 1
		out.append([x, row, cw])
		x += cw + 4.0
	return out

func height(s: UiScreen, w: float) -> float:
	var short := s.size.y <= 440.0
	var rows: int = int(_places(s, w)[-1][1]) + 1
	return (12.0 + 46.3 + 4.0 if short else 16.0 + 52.0 + 5.0) + rows * 22.5 - 4.0

# --- Drawing --------------------------------------------------------------------------------------

func draw(s: UiScreen, r: Rect2, base: Transform2D, a: float) -> void:
	var short := s.size.y <= 440.0
	var pad := Vector2(6, 6) if short else Vector2(8, 8)
	var right := 10.0 if short else 12.0
	var box := 44.0 if short else 52.0
	var row_h := 46.3 if short else 52.0
	var gap := Vector2(8, 4) if short else Vector2(10, 5)
	var inner := 2.0 if short else 3.0
	s.set_xf(base)
	# What shows now: the run under way, and the last division crossed.
	var run: Dictionary = _runs[0]
	var crossed := {}
	var crossed_at := -1e9
	for q in _runs:
		if _t >= float(q.at):
			run = q
		if q.has("cross") and _t >= float(q.cross_at):
			crossed = q.cross
			crossed_at = float(q.cross_at)
	var over := _t >= _end
	var now: Dictionary = data.after if over else data.before
	var emblem: Dictionary = data.after.emblem if over else crossed.get("emblem", data.before.emblem)
	var title: String = data.after.name if over else str(crossed.get("name", data.before.name))
	var since := _t - crossed_at
	var tint := Color.WHITE.lerp(PANEL, UiScreen.ease_out(since / 320.0)) if since < 320.0 else PANEL
	s.round_rect(r, 14.0, Color(tint, a))
	# The board: swaps on the spot at each division (up: spins in from bigger; down: settles).
	var ec := Vector2(r.position.x + pad.x + box / 2.0, r.position.y + pad.y + row_h / 2.0 + (4.0 if short else 0.0))
	var exf := base
	var ea := a
	if not over and since < (420.0 if crossed.get("up", false) else 360.0):
		if crossed.up:
			var k := UiScreen.bezier(since / 420.0, 0.22, 1.0, 0.36, 1.0)
			var big := lerpf(1.4, 0.94, k / 0.6) if k < 0.6 else lerpf(0.94, 1.0, (k - 0.6) / 0.4)
			var turn := lerpf(-12.0, 2.0, k / 0.6) if k < 0.6 else lerpf(2.0, 0.0, (k - 0.6) / 0.4)
			ea *= clampf(k / 0.6, 0.0, 1.0)
			exf = base * ResultsScreen._about(ec, Vector2.ONE * big, Vector2.ZERO, deg_to_rad(turn))
		else:
			var k := UiScreen.ease_out(since / 360.0)
			ea *= k
			exf = base * Transform2D(0.0, Vector2(0, -6.0 * (1.0 - k)))
	s.set_xf(exf)
	RankEmblem.draw(s, emblem, ec, 52.0 * (0.85 if short else 1.0), ea, true)
	s.set_xf(base)
	# The change, counting.
	var count := int(data.delta)
	if not over:
		var k := clampf((_t - float(run.at)) / float(run.ms), 0.0, 1.0)
		count = roundi(lerpf(float(run.count_from), float(run.count), 1.0 - pow(1.0 - k, 3.0)))
	var display := UiScreen.display_font()
	var npx := 26.0 if short else 30.0
	var shown := "+%d" % count if count > 0 else "−%d" % -count if count < 0 else "0"
	var delta_w := maxf(64.0, s.text_width(display, shown, npx))
	var dr := Rect2(r.end.x - right - delta_w, r.position.y + pad.y + (row_h - npx - 11.0) / 2.0, delta_w, npx + 11.0)
	var pop := _t - _end
	if over and pop < 380.0:
		if data.kind == "loss":
			s.set_xf(base * Transform2D(0.0, Vector2(0, -3.0 * (1.0 - UiScreen.ease_out(pop / 360.0)))))
		else:
			# (a keyframe animation: the curve runs from each keyframe to the next)
			var u := pop / 380.0
			var big := lerpf(1.0, 1.22, UiScreen.bezier(u / 0.4, 0.22, 1.0, 0.36, 1.0)) if u < 0.4 else lerpf(1.22, 1.0, UiScreen.bezier((u - 0.4) / 0.6, 0.22, 1.0, 0.36, 1.0))
			s.set_xf(base * ResultsScreen._about(dr.get_center(), Vector2.ONE * big))
	var hue: Color = {"gain": GAIN, "loss": LOSS}.get(str(data.kind), INK)
	s.text(display, shown, Rect2(dr.position, Vector2(delta_w, npx)), npx, Color(hue, a), HORIZONTAL_ALIGNMENT_RIGHT)
	s.text(_bold, data.unit, Rect2(dr.position.x, dr.position.y + npx, delta_w, 11.0), 11.0, Color(MUTED, a), HORIZONTAL_ALIGNMENT_RIGHT)
	s.set_xf(base)
	# Name, bar, what's left to the next rank.
	var mx := r.position.x + pad.x + box + gap.x
	var mw := dr.position.x - gap.x - mx
	var my := r.position.y + pad.y + (row_h - (42.3 + 2.0 * inner)) / 2.0
	s.text(_bold, s.fit_text(_bold, title, 15.0, mw), Rect2(mx, my, mw, 17.3), 15.0, Color(INK, a), HORIZONTAL_ALIGNMENT_LEFT)
	var bar := Rect2(mx, my + 17.3 + inner, mw, 8.0)
	s.round_rect(bar, 4.0, Color(Color("d6e3f2"), a))
	var loss: bool = data.kind == "loss"
	var to := float(run.from)
	if over:
		to = float(run.to)
	elif _t >= float(run.at):
		to = lerpf(float(run.from), float(run.to), UiScreen.bezier((_t - float(run.at)) / float(run.ms), 0.33, 1.0, 0.68, 1.0))
	_fill(s, bar, float(run.from), Color(Color("c7d2df") if loss else Color("a9c4e6"), a))
	_fill(s, bar, to, Color(LOSS if loss else Color("1f6cd1"), a))
	s.text(_bold, s.fit_text(_bold, now.note, 11.5, mw), Rect2(mx, bar.end.y + inner, mw, 17.0), 11.5, Color(MUTED, a), HORIZONTAL_ALIGNMENT_LEFT)
	# The chips, one by one.
	var places := _places(s, r.size.x)
	var cy := r.position.y + pad.y + row_h + gap.y
	for i in places.size():
		var chip: Dictionary = data.chips[i]
		var k := UiScreen.bezier((_t - CHIP_MS * i) / 260.0, 0.22, 1.0, 0.36, 1.0)
		if _t <= CHIP_MS * i:
			continue
		var cr := Rect2(r.position.x + pad.x + float(places[i][0]), cy + int(places[i][1]) * 22.5, float(places[i][2]), 18.5)
		s.set_xf(base * ResultsScreen._about(cr.get_center(), Vector2.ONE * lerpf(0.9, 1.0, k), Vector2(0, 6.0 * (1.0 - k))))
		var guard: bool = chip.kind == "guard"
		s.round_rect(cr, 9.25, Color(Color("dff1e3") if guard else Color.WHITE, a * k))
		s.text(_bold, chip.text, cr, 11.0, Color(Color("1f7a35") if guard else LOSS if chip.kind == "minus" else INK, a * k))
	s.set_xf(base)

## The bar's share `k`, as scaleX leaves it: the track's round start, its own end squeezed by `k`.
static func _fill(s: UiScreen, bar: Rect2, k: float, color: Color) -> void:
	if k <= 0.004:
		return
	var rad := bar.size.y / 2.0
	var w := bar.size.x * minf(k, 1.0)
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in 13:
		var at := -PI / 2.0 + PI * i / 12.0
		var y := bar.get_center().y + sin(at) * rad
		var x0 := rad - cos(at) * rad
		var x1 := w - rad * k * (1.0 - cos(at))
		if x1 - x0 > 0.02:
			left.append(Vector2(bar.position.x + x0, y))
			right.append(Vector2(bar.position.x + x1, y))
	if left.size() < 2:
		return
	right.reverse()
	left.append_array(right)
	s.ci.draw_polygon(left, PackedColorArray([color]))
