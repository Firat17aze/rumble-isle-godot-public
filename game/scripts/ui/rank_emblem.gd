# A military rank's shoulder board (live ui/components/rankEmblem.ts): its layers stacked, each a full-frame
# picture from the same camera; the board itself is 0.44 of the frame wide. Captain's I-III is a small dock of
# diamonds across its lower end. `rank`: playerProfile.ts rankView {name, layers, dock}.
class_name RankEmblem

static var _tex := {}

## Drawn on `s.ci`, the board's box (0.44 `side` wide, `side` tall) centred on `c`.
static func draw(s: UiScreen, rank: Dictionary, c: Vector2, side: float, a := 1.0, all_slots := false) -> void:
	for layer in rank.layers:
		var path := "res://ui/insignia/%s.webp" % layer
		if not _tex.has(path):
			_tex[path] = load(path)
		s.ci.draw_texture_rect(_tex[path], Rect2(c - Vector2.ONE * side / 2.0, Vector2.ONE * side), false, Color(1, 1, 1, a))
	var division := int(rank.get("dock", 0))
	if division <= 0:
		return
	# dockSvg: an ink pill with a diamond per division (all three slots from 48 px up).
	var slots := 3 if all_slots or side >= 48.0 else division
	var k := minf(side, 140.0) / 120.0
	var h := maxf(7.0, 16.0 * k)
	var d := maxf(4.0, 9.0 * k)
	var gap := maxf(1.0, 3.0 * k)
	var pad := maxf(1.5, 4.5 * k)
	var edge := 0.0 if side < 48.0 else 1.5
	var w := pad * 2.0 + d * slots + gap * (slots - 1)
	# (The picture is 0.56 of the side for its own width: the svg is stretched to that share.)
	var zoom := 0.44 / 0.56
	var at := c + Vector2(0.0, side * 0.36)
	var box := Rect2(at - Vector2(w, h) * zoom / 2.0, Vector2(w, h) * zoom)
	if edge > 0.0:
		s.round_rect(box.grow(edge * zoom), (h / 2.0 + edge) * zoom, Color(1, 1, 1, a))
	s.round_rect(box, h / 2.0 * zoom, Color(Color("1e2b45"), a))
	for i in slots:
		var p := Vector2(box.position.x + (pad + d / 2.0 + i * (d + gap)) * zoom, at.y)
		var r := d / 2.0 * zoom
		s.ci.draw_colored_polygon(PackedVector2Array([p - Vector2(0, r), p + Vector2(r, 0), p + Vector2(0, r), p - Vector2(r, 0)]), Color(1, 1, 1, a if i < division else 0.22 * a))
