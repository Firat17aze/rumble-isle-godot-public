# Ranked in the lobby (live ui/components/lobbyRank.ts, styles/ranked.css): a flat white segmented switch above the
# map card, CASUAL | RANKED. With Ranked on, tapping RANKED again (its chevron says so) opens the Ranked screen; locked,
# it says how many matches are missing. What it says: tools/sim/ranked.ts rankedSwitch.
class_name LobbyRank
extends RefCounted

const INK := Color("363c40")
const BLUE := Color("1f6cd1")

var model := {}
## The whole switch, CSS px.
var box := Rect2()
var _slide := -1.0     # the pill: 0 under CASUAL, 1 under RANKED (-1: put there at once)
var _since := 1.0
var _from := 0.0
var _note := 0.0       # seconds the locked note still shows
var _noted := 0.0

func shown() -> bool:
	return bool(model.get("shown", false))

func on() -> bool:
	return bool(model.get("on", false))

func set_model(m: Dictionary) -> void:
	var to := 1.0 if bool(m.get("on", false)) else 0.0
	if _slide < 0.0 or not shown():
		_slide = to
		_since = 1.0
	elif on() != bool(m.get("on", false)):
		_from = _slide
		_since = 0.0
	model = m
	if not shown():
		_note = 0.0

## Flush above the map card (its width; 36 px, 32 on the shortest screens; 8 px of air).
func place(map: Rect2, screen: Vector2) -> void:
	var h := 32.0 if screen.y <= 359.0 else 36.0
	box = Rect2(map.position.x, map.position.y - 8.0 - h, map.size.x, h)

func hit(p: Vector2) -> String:
	if not shown() or not box.has_point(p):
		return ""
	return "rank:casual" if p.x < box.get_center().x else "rank:ranked"

func say_locked() -> void:
	_note = 2.6
	_noted = 0.0

## True while something moves.
func step(delta: float) -> bool:
	var live := _since < 0.2 or _note > 0.0
	var d := minf(delta, 0.04)
	_since += d
	if _note > 0.0:
		_note -= d
		_noted += d
	return live

func draw(s: UiScreen, font: Font, down: String) -> void:
	if not shown():
		return
	var still := bool(GameSettings.get_value("reducedMotion"))
	var to := 1.0 if on() else 0.0
	_slide = to if still or _since >= 0.18 else lerpf(_from, to, s.bezier(_since / 0.18, 0.22, 1.0, 0.36, 1.0))
	s.round_rect(box, box.size.y / 2.0, INK)
	s.round_rect(box.grow(-2.0), box.size.y / 2.0 - 2.0, Color.WHITE)
	var inner := box.grow(-(4.0 if box.size.y < 34.0 else 5.0))
	var half := inner.size.x / 2.0
	var pill := Rect2(inner.position.x + half * _slide, inner.position.y, half, inner.size.y)
	s.round_rect(pill, pill.size.y / 2.0, INK.lerp(BLUE, _slide))
	var px := 11.0 if box.size.y < 34.0 else 12.0
	var lock := 15.0 if bool(model.get("locked", false)) else 0.0
	var go := 11.0 if on() else 0.0
	# (A long translation shrinks both words together.)
	while px > 8.5 and maxf(s.text_width(font, str(model.casual), px, 0.03 * px), s.text_width(font, str(model.ranked), px, 0.03 * px) + lock + go) > half - 12.0:
		px -= 0.5
	for i in 2:
		var side := Rect2(inner.position.x + half * i, inner.position.y, half, inner.size.y)
		var picked := (i == 1) == on()
		var word := str(model.ranked if i == 1 else model.casual)
		var c := side.get_center()
		var k := 0.95 if not picked and down == ("rank:ranked" if i == 1 else "rank:casual") else 1.0
		if k != 1.0:
			s.set_xf(Transform2D(0.0, Vector2(k, k), 0.0, c * (1.0 - k)))
		var ink := Color.WHITE if picked else (Color("6b757f") if i == 1 and lock > 0.0 else Color("555e66"))
		var w := s.text_width(font, word, px, 0.03 * px)
		var extra := (lock if i == 1 else 0.0) + (go if i == 1 else 0.0)
		var x := c.x - (w + extra) / 2.0
		if i == 1 and lock > 0.0:
			_draw_lock(s, Vector2(x, c.y - 6.25), ink)
			x += lock
		s.text(font, word, Rect2(x, c.y - 8.7, w + 2.0, 17.4), px, ink, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, Color.TRANSPARENT, 0.03 * px)
		if i == 1 and go > 0.0:
			var at := Vector2(x + w + 4.0, c.y - 5.5)
			var u := 11.0 / 12.0
			s.ci.draw_polyline(PackedVector2Array([at + Vector2(2, 2) * u, at + Vector2(6, 6) * u, at + Vector2(2, 10) * u]), ink, 1.8 * u, true)
			for cap in [Vector2(2, 2), Vector2(6, 6), Vector2(2, 10)]:
				s.ci.draw_circle(at + cap * u, 0.9 * u, ink, true, -1.0, true)
		s.set_xf(Transform2D.IDENTITY)
	if _note > 0.0:
		_draw_note(s, font, still)

## The lock (11 x 12.5 px of a 14 x 16 picture).
func _draw_lock(s: UiScreen, at: Vector2, ink: Color) -> void:
	var u := 11.0 / 14.0
	s.round_rect(Rect2(at + Vector2(2, 6.8) * u, Vector2(10, 7.6) * u), 2.2 * u, ink)
	var hoop := PackedVector2Array([at + Vector2(4.2, 7) * u])
	for i in 13:
		var a := PI + PI * i / 12.0
		hoop.append(at + (Vector2(7.0, 5.2) + Vector2(cos(a), sin(a)) * 2.8) * u)
	hoop.append(at + Vector2(9.8, 7) * u)
	s.ci.draw_polyline(hoop, ink, 2.0 * u, true)

## "Play 2 more matches to unlock Ranked": an ink bubble over the switch, its tip on RANKED.
func _draw_note(s: UiScreen, font: Font, still: bool) -> void:
	var lines := s.wrap_text(font, str(model.note), 11.5, box.size.x - 20.0)
	var h := 12.0 + lines.size() * 14.95
	var r := Rect2(box.position.x, box.position.y - 8.0 - h, box.size.x, h)
	var u := 1.0 if still else s.ease_out(clampf(_noted / 0.15, 0.0, 1.0))
	var k := lerpf(0.96, 1.0, u)
	s.set_xf(Transform2D(0.0, Vector2(k, k), 0.0, r.get_center() * (1.0 - k) + Vector2(0.0, 4.0 * (1.0 - u))))
	s.round_rect(r, 12.0, Color(INK, u))
	var tip := Vector2(r.position.x + r.size.x * 0.75, r.end.y)
	s.ci.draw_colored_polygon(PackedVector2Array([tip + Vector2(-6, -0.5), tip + Vector2(6, -0.5), tip + Vector2(0, 6)]), Color(INK, u))
	var y := r.position.y + 6.0
	for line in lines:
		s.text(font, line, Rect2(r.position.x, y, r.size.x, 14.95), 11.5, Color(1, 1, 1, u))
		y += 14.95
	s.set_xf(Transform2D.IDENTITY)
