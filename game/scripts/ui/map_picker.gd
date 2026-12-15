# The lobby's map picker (modePicker.ts, styles soccer.css .map-picker): a sheet over the lobby with
# a tab per game (Battle Royale, Soccer, Zombies) and that game's maps as big picture cards; the
# battle royale's Solo / Duo / Squad switch and, for teams, Fill team, under them. Laid out as the
# live page measures it (tools/ref/live-shots.mjs MAP_PICKER, 844 x 390: sheet 812 x 352 at 16,19).
# Only Frontier Island can be played: Coral Atoll, Soccer and the Outpost say "Coming soon", as live.
class_name MapPicker
extends UiScreen

## The sheet closed. `mode`: "solo-bots" / "duo-royale" / "squad-royale"; `fill`: Duo and Squad
## take other players (bots offline) into the team.
signal closed(mode: String, fill: bool)
## A size or fill change (the lobby keeps it at once, as live does).
signal changed(mode: String, fill: bool)

const INK_L := Color("363c40")
const MUTED := Color("6d7378")
const PALE := Color("e3e6e8")
const GRASS := Color("6bbf59")
const X_RED := Color("ec3a2c")
const VEIL := Color(26 / 255.0, 30 / 255.0, 33 / 255.0, 0.62)

const TABS := [
	{"kind": "royale", "label": "Battle Royale", "soon": false},
	{"kind": "soccer", "label": "Soccer", "soon": true},
	{"kind": "zombies", "label": "Zombies", "soon": true},
]
## modes.ts: each tab's maps (name, players, picture, playable).
const MAPS := {
	"royale": [
		{"name": "Frontier Island", "players": 40, "art": "royale", "playable": true},
		{"name": "Coral Atoll", "players": 40, "art": "atoll", "playable": false},
	],
	"soccer": [{"name": "Match", "players": 10, "art": "soccer", "playable": false}],
	"zombies": [{"name": "The Outpost", "players": 4, "art": "zombies", "playable": false}],
}
const SIZES := [["Solo", "solo-bots"], ["Duo", "duo-royale"], ["Squad", "squad-royale"]]

var mode := "solo-bots"
var fill := true
var tab := "royale"

var _bold: FontFile
var _medium: FontFile
var _art := {}
var _grey := {}
var _icons := {}
var _press := ""
var _sheet := Rect2()

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_medium = load("res://ui/mplus-rounded-1c-500-latin.woff2")
	for kind in MAPS:
		for m in MAPS[kind]:
			var tex: Texture2D = load("res://ui/maps/%s.webp" % m.art)
			_art[m.art] = tex
			if not m.playable:
				_grey[m.art] = _greyed(tex)
	for t in TABS:
		_icons[t.kind] = load("res://ui/maps/mode-%s.webp" % t.kind)
	super._ready()

## .map-card.is-coming-soon .map-card__art: filter grayscale(1), opacity .55 on the white card.
static func _greyed(tex: Texture2D) -> Texture2D:
	var img := tex.get_image()
	img.convert(Image.FORMAT_RGB8)
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			# CSS grayscale(1): the luminance with the sRGB coefficients (filter-effects spec).
			var l := 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			var v := l * 0.55 + 0.45
			img.set_pixel(x, y, Color(v, v, v))
	return ImageTexture.create_from_image(img)

# --- Layout (CSS px) ----------------------------------------------------------------------------

func _sheet_rect() -> Rect2:
	var side := maxf(16.0, maxf(safe_left, safe_right))
	var w := minf(1040.0, size.x - 2.0 * side)
	var h := 3.0 + 14.0 + 48.0 + 10.0 + _map_h() + 8.0 + 40.0 + 16.0 + 3.0
	if tab != "royale":
		h = 3.0 + 14.0 + 48.0 + 10.0 + _map_h() + 48.0 + 16.0 + 3.0
	return Rect2((size.x - w) / 2.0, (size.y - h) / 2.0, w, h)

## --map-h: max(140px, min(app height - 164px - max(16px, safe bottom), 26vw, 320px)).
func _map_h() -> float:
	return maxf(140.0, minf(minf(size.y - 164.0 - maxf(16.0, safe_bottom), size.x * 0.26), 320.0))

func _inner() -> Rect2:
	return Rect2(_sheet.position + Vector2(19, 17), Vector2(_sheet.size.x - 38.0, _sheet.size.y - 36.0))

func _tab_rects() -> Array:
	var x := _inner().position.x + 6.0
	var y := _inner().position.y + 6.0
	var out := []
	for t in TABS:
		var w := 4.0 + 28.0 + 7.0 + text_width(_bold, Words.t(t.label), 15.0) + 16.0
		out.append(Rect2(x, y, w, 36.0))
		x += w + 3.0
	return out

func _tabs_box() -> Rect2:
	var rects := _tab_rects()
	var last: Rect2 = rects[-1]
	var first: Rect2 = rects[0]
	return Rect2(first.position - Vector2(6, 6), Vector2(last.end.x - first.position.x + 12.0, 48.0))

func _close_rect() -> Rect2:
	var inner := _inner()
	return Rect2(inner.end.x - 36.0, inner.position.y + 6.0, 36.0, 36.0)

func _card_rects() -> Array:
	var inner := _inner()
	var y := inner.position.y + 48.0 + 10.0
	var h := _map_h() + (48.0 if tab != "royale" else 0.0)
	var maps: Array = MAPS[tab]
	if maps.size() == 1:
		return [Rect2(inner.position.x, y, inner.size.x, h)]
	var w := (inner.size.x - 12.0) / 2.0
	return [Rect2(inner.position.x, y, w, h), Rect2(inner.position.x + w + 12.0, y, w, h)]

func _size_rects() -> Array:
	var inner := _inner()
	var y := inner.position.y + 48.0 + 10.0 + _map_h() + 8.0 + 1.0
	var x := inner.position.x + 5.0
	var out := []
	for s in SIZES:
		var w := maxf(62.0, text_width(_medium, s[0], 15.0) + 24.0)
		out.append(Rect2(x, y + 5.0, w, 28.0))
		x += w + 2.0
	return out

func _size_box() -> Rect2:
	var rects := _size_rects()
	var first: Rect2 = rects[0]
	var last: Rect2 = rects[-1]
	return Rect2(first.position - Vector2(5, 5), Vector2(last.end.x - first.position.x + 10.0, 38.0))

func _fill_rect() -> Rect2:
	var box := _size_box()
	var w := 9.0 + 44.0 + 9.0 + text_width(_medium, Words.t("Fill team"), 15.0) + 9.0 + 36.0 + 8.0
	return Rect2(box.end.x + 12.0, box.position.y, w, 38.0)

func _team_size() -> int:
	return {"solo-bots": 1, "duo-royale": 2, "squad-royale": 4}.get(mode, 1)

# --- Drawing ------------------------------------------------------------------------------------

func _draw() -> void:
	_sheet = _sheet_rect()
	draw_rect(Rect2(Vector2.ZERO, size), VEIL)
	round_rect(_sheet, 22.0, INK_L)
	round_rect(_sheet.grow(-3.0), 19.0, Color.WHITE)
	_draw_tabs()
	_draw_x_button(_close_rect(), _press == "close")
	var rects := _card_rects()
	var maps: Array = MAPS[tab]
	for i in maps.size():
		_draw_card(rects[i], maps[i])
	if tab == "royale":
		_draw_sizes()
		if _team_size() > 1:
			_draw_fill()

func _draw_tabs() -> void:
	var box := _tabs_box()
	round_rect(box, 24.0, INK_L)
	round_rect(box.grow(-3.0), 21.0, Color.WHITE)
	var rects := _tab_rects()
	for i in TABS.size():
		var t: Dictionary = TABS[i]
		var r: Rect2 = rects[i]
		var on: bool = t.kind == tab
		if on:
			round_rect(r, 18.0, INK_L)
		elif _press == "tab:" + str(t.kind):
			round_rect(r, 18.0, PALE)
		draw_texture_rect(_icons[t.kind], Rect2(r.position + Vector2(4, 4), Vector2(28, 28)), false)
		var colour := Color.WHITE if on else (MUTED if t.soon else INK_L)
		text(_bold, Words.t(t.label), Rect2(r.position.x + 39.0, r.position.y, r.size.x - 39.0 - 16.0, 36.0), 15.0, colour, HORIZONTAL_ALIGNMENT_LEFT)

func _draw_card(r: Rect2, m: Dictionary) -> void:
	var selected: bool = m.playable and tab == "royale"
	var soon: bool = not m.playable
	var pressed := _press == "card:" + str(m.art)
	if pressed:
		r = Rect2(r.get_center() - r.size * 0.49, r.size * 0.98)
	round_rect(r, 16.0, INK_L if selected else PALE)
	var inside := r.grow(-3.0)
	round_rect(inside, 13.0, Color.WHITE if soon else PALE)
	# The picture covers the card inside its border (object-fit: cover), its corners rounded.
	var tex: Texture2D = _grey[m.art] if soon else _art[m.art]
	_draw_cover(tex, inside, 13.0)
	if soon:
		_pill(Rect2(inside.position + Vector2(10, 10), Vector2(text_width(_bold, Words.upper(Words.t("Coming soon")), 12.0, 0.36) + 22.0 + 4.0, 25.0)), Words.upper(Words.t("Coming soon")), 12.0, Color.WHITE, INK_L, 2.0, 0.36)
	if selected:
		var c := inside.position + Vector2(inside.size.x - 10.0 - 14.0, 10.0 + 14.0)
		draw_circle(c, 14.0, INK_L, true, -1.0, true)
		draw_circle(c, 12.0, GRASS, true, -1.0, true)
		# ::after: a 6 x 11 L, 3 px white, turned 45 degrees.
		var xf := Transform2D(deg_to_rad(45.0), c + Vector2(-0.5, -1.5))
		var a := xf * Vector2(1.5, -5.5)
		var b := xf * Vector2(1.5, 4.0)
		var d := xf * Vector2(-3.5, 4.0)
		draw_polyline(PackedVector2Array([d, b, a]), Color.WHITE, 3.0, true)
	# (@media max-width 740px: smaller pills, so the names fit next to the player count.)
	var small := size.x <= 740.0
	var npx := 16.0 if small else 18.0
	var nh := 34.0 if small else 38.0
	var name_w := text_width(_bold, Words.t(m.name), npx) + (30.0 if small else 34.0)
	var name_rect := Rect2(inside.position.x + 10.0, inside.end.y - 10.0 - nh, name_w, nh)
	_pill(name_rect, Words.t(m.name), npx, Color.WHITE if selected else INK_L, INK_L if selected else Color.WHITE, 3.0)
	var players := Words.tn(int(m.players), "{n} player", "{n} players")
	var ppx := 12.0 if small else 13.0
	var ph := 25.0 if small else 26.0
	var players_w := text_width(_bold, players, ppx) + 24.0
	_pill(Rect2(inside.end.x - 10.0 - players_w, inside.end.y - (14.0 if small else 15.0) - ph, players_w, ph), players, ppx, INK_L, Color.WHITE, 2.0)

## A pill: an ink ring `border` wide around `fill`, its text centred.
func _pill(r: Rect2, s: String, size_px: float, colour: Color, fill_colour: Color, border: float, spacing := 0.0) -> void:
	round_rect(r, r.size.y / 2.0, INK_L)
	round_rect(r.grow(-border), r.size.y / 2.0 - border, fill_colour)
	text(_bold, s, Rect2(r.position.x, r.position.y - 1.0, r.size.x, r.size.y), size_px, colour, HORIZONTAL_ALIGNMENT_CENTER, 0.0, 0.0, INK, spacing)

## object-fit: cover in a rounded box: the picture's middle, cut to the box's shape.
func _draw_cover(tex: Texture2D, r: Rect2, radius: float) -> void:
	var ts := tex.get_size()
	var k := maxf(r.size.x / ts.x, r.size.y / ts.y)
	var src_size := r.size / k
	var src := Rect2((ts - src_size) / 2.0, src_size)
	# Rounded corners: the picture as a polygon of the box's outline with matching UVs.
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var corners := [
		[r.position + Vector2(r.size.x - radius, radius), -PI / 2.0],
		[r.end - Vector2(radius, radius), 0.0],
		[r.position + Vector2(radius, r.size.y - radius), PI / 2.0],
		[r.position + Vector2(radius, radius), PI],
	]
	for corner in corners:
		for k2 in 7:
			var a: float = corner[1] + (PI / 2.0) * k2 / 6.0
			var p: Vector2 = corner[0] + Vector2(cos(a), sin(a)) * radius
			pts.append(p)
			uvs.append((src.position + (p - r.position) / k) / ts)
	draw_colored_polygon(pts, Color.WHITE, uvs, tex)

func _draw_sizes() -> void:
	var box := _size_box()
	round_rect(box, 19.0, INK_L)
	round_rect(box.grow(-2.0), 17.0, Color.WHITE)
	var rects := _size_rects()
	for i in SIZES.size():
		var r: Rect2 = rects[i]
		var on: bool = SIZES[i][1] == mode
		if on:
			round_rect(r, 14.0, INK_L)
		elif _press == "size:" + str(i):
			round_rect(r, 14.0, PALE)
		text(_medium, Words.t(SIZES[i][0]), r, 15.0, Color.WHITE if on else INK_L)

func _draw_fill() -> void:
	var r := _fill_rect()
	round_rect(r, 19.0, INK_L)
	round_rect(r.grow(-2.0), 17.0, PALE if _press == "fill" else Color.WHITE)
	# The seats: your own (ink), then the open ones (green when others fill them, dashed when not).
	var at := r.position + Vector2(9.0, 6.5)
	var seats := _team_size()
	for i in seats:
		var c := at + Vector2(12.5 + i * 19.0, 12.5)
		if i == 0:
			draw_circle(c, 12.5, INK_L, true, -1.0, true)
			_seat_figure(c, Color.WHITE)
		elif fill:
			draw_circle(c, 12.5, INK_L, true, -1.0, true)
			draw_circle(c, 10.5, GRASS, true, -1.0, true)
			_seat_figure(c, Color.WHITE)
		else:
			draw_circle(c, 12.5, Color.WHITE, true, -1.0, true)
			UiDraw.dashed_round_rect(self, Rect2(c - Vector2(11.5, 11.5), Vector2(23, 23)), 11.5, Color("b9c2c8"), 2.0, 4.0, 3.0)
			_seat_figure(c, Color("b9c2c8"))
	var seats_w := 25.0 + (seats - 1) * 19.0
	var label_x := at.x + seats_w + 9.0
	text(_medium, Words.t("Fill team"), Rect2(label_x, r.position.y + 8.0, 70.0, 22.0), 15.0, INK_L, HORIZONTAL_ALIGNMENT_LEFT)
	var sw := Rect2(r.end.x - 8.0 - 36.0, r.position.y + 8.0, 36.0, 22.0)
	round_rect(sw, 11.0, INK_L)
	round_rect(sw.grow(-2.0), 9.0, GRASS if fill else PALE)
	var knob := sw.position + Vector2(2.0 + 7.5 + (14.0 if fill else 0.0) + 1.0, 11.0)
	draw_circle(knob, 7.5, INK_L, true, -1.0, true)
	draw_circle(knob, 5.5, Color.WHITE, true, -1.0, true)

## SEAT_FIGURE: a head (r 3.9 at 10,7.2 of 20) and shoulders, in a 17 px box centred on the seat.
func _seat_figure(c: Vector2, colour: Color) -> void:
	var s := 17.0 / 20.0
	var o := c - Vector2(8.5, 8.5)
	draw_circle(o + Vector2(10.0, 7.2) * s, 3.9 * s, colour, true, -1.0, true)
	var pts := PackedVector2Array()
	for k in 13:
		var a := PI + PI * k / 12.0
		pts.append(o + Vector2(10.0 + cos(a) * 6.8, 18.6 + sin(a) * 6.9) * s)
	draw_colored_polygon(pts, colour)

## components.css .x-button (as the settings popup draws it).
func _draw_x_button(r: Rect2, pressed: bool) -> void:
	var drop := 1.0 if pressed else 3.0
	var at := r
	if pressed:
		at.position.y += 2.0
	round_rect(Rect2(at.position + Vector2(0, drop), at.size), 11.0, INK)
	round_rect(at, 11.0, INK)
	round_rect(at.grow(-2.0), 9.0, X_RED)
	var c := at.get_center()
	var s := (at.size.x - 4.0) * 0.58 / 24.0
	var d := 6.0 * s
	for pair in [[7.5, INK], [4.2, Color.WHITE]]:
		var wpx: float = pair[0] * s
		draw_line(c + Vector2(-d, -d), c + Vector2(d, d), pair[1], wpx, true)
		draw_line(c + Vector2(d, -d), c + Vector2(-d, d), pair[1], wpx, true)
		for p in [Vector2(-d, -d), Vector2(d, d), Vector2(d, -d), Vector2(-d, d)]:
			draw_circle(c + p, wpx / 2.0, pair[1], true, -1.0, true)

# --- Input --------------------------------------------------------------------------------------

func _hit(p: Vector2) -> String:
	if _close_rect().grow(4.0).has_point(p):
		return "close"
	var tabs := _tab_rects()
	for i in TABS.size():
		if (tabs[i] as Rect2).has_point(p):
			return "tab:" + str(TABS[i].kind)
	var cards := _card_rects()
	var maps: Array = MAPS[tab]
	for i in maps.size():
		if (cards[i] as Rect2).has_point(p):
			return "card:" + str(maps[i].art)
	if tab == "royale":
		var sizes := _size_rects()
		for i in SIZES.size():
			if (sizes[i] as Rect2).has_point(p):
				return "size:" + str(i)
		if _team_size() > 1 and _fill_rect().has_point(p):
			return "fill"
	if not _sheet.has_point(p):
		return "backdrop"
	return ""

func _gui_input(event: InputEvent) -> void:
	var p := Vector2.ZERO
	var down := false
	if event is InputEventScreenTouch:
		p = event.position
		down = event.pressed
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		p = event.position
		down = event.pressed
	else:
		return
	accept_event()
	var hit := _hit(p)
	if down:
		_press = hit
		queue_redraw()
		return
	var was := _press
	_press = ""
	queue_redraw()
	if hit == "" or hit != was:
		return
	if hit == "close" or hit == "backdrop":
		closed.emit(mode, fill)
	elif hit.begins_with("tab:"):
		tab = hit.substr(4)
	elif hit.begins_with("card:"):
		var art := hit.substr(5)
		for m in MAPS[tab]:
			if m.art == art and m.playable:
				# A card picks the battle royale at the size under it, for START, and closes the sheet.
				closed.emit(mode, fill)
	elif hit.begins_with("size:"):
		mode = SIZES[int(hit.substr(5))][1]
		changed.emit(mode, fill)
	elif hit == "fill":
		fill = not fill
		changed.emit(mode, fill)
