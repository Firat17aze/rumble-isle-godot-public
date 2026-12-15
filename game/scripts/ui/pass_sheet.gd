# The battle pass's popups (battlePass.ts openSheet, battle-pass.css .bp-sheet): a titled card over the
# dimmed page. Words and numbers come ready from tools/sim/pass.ts passSheet.
#   tiers    Buy tiers: a stepper, what those tiers unlock, the price (or how many gems are missing,
#            and the way to the gem packs)
#   premium  the Premium Pass: its best four, what it is worth, and on the iPhone "Unlock" with the App
#            Store's price (money only, never gems); elsewhere why it can't be bought here.
#   odds     a chest's ranges and their chances;  crate  a crate's parts, skins and extras
# Two things differ from live on purpose: the crate card is wide enough for all three skins of a rarity
# (live cuts the third off on a phone), and the tiers' "+N" is dark on the light card (live's is white).
# Sizes are the stylesheet's, in CSS px; a card taller than the screen is drawn smaller (live scrolls).
class_name PassSheet
extends RefCounted

const BODY_TOP := Color("eef5fd")
const BODY := Color("d4e4f5")
const TEXT := Color("173a66")
const WORTH := Color("d94f08")
const BAND := {
	"blue": [Color("7cc8ff"), Color("2c87e8"), Color("1556a8"), Color("0b2f5c")],
	"gold": [Color("ff9d4a"), Color("f4701d"), Color("cf5a10"), Color("a8410a")],
}
const TINT := {"rare": Color("e6f1ff"), "epic": Color("f2e8ff"), "legendary": Color("fff5d6")}
const TRACK := Color("cfd8e3")
const OWNED := Color("3dbb2f")
const SKIN_W := 86.0

var s: PassScreen
var d := {}
var is_open := false
var _ask := {}
var _root: Control
var _dim: ColorRect
var _card: Control
var _back: Control
var _shape: Control
var _over: Control
var _boxes: Array[ColorRect] = []
var _arts: Array = []
var _at := 0.0
var _gone_at := INF
var _size := Vector2.ZERO
var _fit := 1.0
var _hits := {}
var _more := Rect2()
var _press := ""

func _init(screen: PassScreen) -> void:
	s = screen

## {kind: "tiers" | "premium" | "odds", pick?}: odds for the picked reward (a chest or a crate).
func open(ask: Dictionary) -> void:
	_ask = ask
	if not _load():
		return
	if _root == null:
		_build()
	is_open = true
	_root.visible = true
	_at = s.now()
	_gone_at = INF
	s.sound.emit("open")
	layout()

func _load() -> bool:
	var ask := _ask.duplicate()
	ask["save"] = s.save
	var v := s.sim.pass_sheet(ask)
	if v.is_empty():
		return false
	d = v
	return true

func _build() -> void:
	_root = Control.new()
	s._ignore(_root)
	s.sheet_layer.add_child(_root)
	_dim = ColorRect.new()
	_dim.color = Color(5 / 255.0, 12 / 255.0, 28 / 255.0, 0.66)
	s._ignore(_dim)
	_root.add_child(_dim)
	_card = Control.new()
	s._ignore(_card)
	_root.add_child(_card)
	_back = s._layer(_draw_back, _card)
	for i in 6:
		var box := ColorRect.new()
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/pass_panel.gdshader")
		box.material = mat
		s._ignore(box)
		_card.add_child(box)
		_boxes.append(box)
	_shape = s._layer(_draw_shapes, _card)
	_shape.material = ShaderMaterial.new()
	(_shape.material as ShaderMaterial).shader = preload("res://shaders/silhouette.gdshader")
	_over = s._layer(_draw_over, _card)

func close(sound := true) -> void:
	if not is_open:
		return
	is_open = false
	_gone_at = s.now()
	_press = ""
	if sound:
		s.sound.emit("close")

## motion-pop-in 190 ms / motion-pop-out 140 ms; the dim fades with it.
func process() -> void:
	if _root == null or not _root.visible:
		return
	var k := 1.0
	var a := 1.0
	if is_open:
		var u := clampf((s.now() - _at) / 0.19, 0.0, 1.0)
		k = lerpf(0.85, 1.0, UiScreen.bezier(u, 0.3, 1.4, 0.55, 1.0))
		a = clampf(UiScreen.bezier(minf(1.0, u / 0.45), 0.3, 1.4, 0.55, 1.0), 0.0, 1.0)
	else:
		var u := (s.now() - _gone_at) / 0.14
		if u >= 1.0:
			_root.visible = false
			return
		var e := UiScreen.bezier(u, 0.5, 0.0, 0.75, 0.4)
		k = lerpf(1.0, 0.9, e)
		a = 1.0 - e
	_dim.modulate.a = a
	_card.modulate.a = a
	_card.scale = Vector2.ONE * k * _fit
	if is_open:
		_shape.queue_redraw()
		_over.queue_redraw()

# --- Layout ---------------------------------------------------------------------------------------

func layout() -> void:
	if _root == null or d.is_empty():
		return
	_root.size = s.size
	_dim.size = s.size
	var room := s.size - Vector2(20, 20) - Vector2(s.safe_left + s.safe_right, 0.0)
	var w := minf(470.0, room.x)
	var h := 0.0
	_hits = {}
	_arts = []
	match str(d.kind):
		"tiers":
			h = 14 + 57 + 12 + maxf(70.0, _minis_height(w)) + 12 + (72 if bool(d.short) else 44) + 16
		"premium":
			h = 14 + _minis_height(w) + 12 + _worth_px() + 12 + (44 if d.get("buy") is Dictionary else 15) + 16
		"odds":
			h = 14 + maxf(110.0, d.rows.size() * 27.0 - 7.0) + 12 + 19 * _note(w).size() + 16
		"crate":
			var most := 1
			for row in d.rows:
				most = maxi(most, row.skins.size())
			w = 36.0 + 138.0 + 108.0 + most * SKIN_W + (most - 1) * 6.0
			h = 14 + maxf(_how_bottom(w) + d.rows.size() * 83.0, 124.0 + d.extras.size() * 26.0) + 16
	_size = Vector2(w, 52.0 + h)
	_fit = minf(1.0, minf(room.x / _size.x, (s.size.y - 20.0 - 3.0) / _size.y))
	_card.size = _size
	_card.pivot_offset = _size / 2.0
	_card.position = ((s.size - _size) / 2.0).round()
	for c in [_back, _shape, _over]:
		c.size = _size
	_hits["close"] = Rect2(w - 46.0, 5.0, 36.0, 36.0)
	match str(d.kind):
		"tiers":
			_minis(50.0 + 14 + 57 + 12 + maxf(0.0, (70.0 - _minis_height(w)) / 2.0))
			var x := w / 2.0 - 119.0
			_hits["minus"] = Rect2(x, 69.5, 46.0, 46.0)
			_hits["plus"] = Rect2(x + 192.0, 69.5, 46.0, 46.0)
			var bw := maxf(220.0, _buy_width() + 32.0)
			_hits["buy"] = Rect2(w / 2.0 - bw / 2.0, _size.y - 2.0 - 16.0 - 44.0, bw, 44.0)
		"premium":
			_minis(64.0)
			if d.get("buy") is Dictionary:
				# .bp-sheet__buy: a lit green button, 220 px at least, under what it is worth.
				var bw := maxf(220.0, _unlock_width() + 32.0)
				_hits["unlock"] = Rect2(w / 2.0 - bw / 2.0, _size.y - 2.0 - 16.0 - 44.0, bw, 44.0)
		"odds":
			_arts.append({"rect": Rect2(18.0, 64.0, 110.0, 110.0), "tone": d.tone, "art": d.art, "tile": 0.82})
		"crate":
			_arts.append({"rect": Rect2(18.0, 64.0, 124.0, 124.0), "tone": d.tone, "art": d.art, "tile": 0.84})
	for i in _boxes.size():
		var box := _boxes[i]
		box.visible = i < _arts.size()
		if box.visible:
			var r: Rect2 = _arts[i].rect
			box.position = r.position
			box.size = r.size + Vector2(0, 3)
			s._card_paint(box.material, str(_arts[i].tone), r.size, false, false)
	_back.queue_redraw()
	_shape.queue_redraw()
	_over.queue_redraw()

## How many small cards fit a line (they wrap, live's flex-wrap; "+N" beside them takes its width).
func _minis_across(w: float) -> int:
	var room := w - 36.0
	if str(d.kind) == "tiers" and str(d.more) != "" and d.minis.size() > 0:
		room -= 8.0 + s.text_width(UiScreen.display_font(), str(d.more), 18.0)
	return maxi(1, int((room + 10.0) / 86.0))

func _minis_height(w: float) -> float:
	return ceilf(d.minis.size() / float(_minis_across(w))) * 76.0 - 10.0

func _minis(y: float) -> void:
	var n: int = d.minis.size()
	var across := _minis_across(_size.x)
	var wide := minf(n, across) * 86.0 - 10.0
	var side := 0.0
	if str(d.kind) == "tiers" and str(d.more) != "" and n > 0:
		side = 8.0 + s.text_width(UiScreen.display_font(), str(d.more), 18.0)
	var mid := (_size.x - side) / 2.0
	for i in n:
		var row := i / across
		var in_row := mini(across, n - row * across)
		var x := mid - (in_row * 86.0 - 10.0) / 2.0 + (i % across) * 86.0
		_arts.append({"rect": Rect2(x, y + row * 76.0, 76.0, 66.0), "tone": d.minis[i].tone, "art": d.minis[i].art})
	# Wrapped cards fill the line, so "+N" stands at its end (live's flex-wrap).
	if n > across:
		wide = _size.x - 36.0 - side
	_more = Rect2(mid + wide / 2.0 + 8.0, y, 60.0, _minis_height(_size.x))

func _worth_px() -> float:
	return clampf(minf(s.size.x, s.size.y) * 0.1, 32.0, 44.0)

func _how(w: float) -> Array:
	return _wrap_rounded(str(d.how), 12.0, w - 4.0 - 32.0 - 138.0)

## Under the crate's two lines of explanation, from the body's top.
func _how_bottom(w: float) -> float:
	return 21.0 + _how(w).size() * 15.6

func _wrap_rounded(words: String, px: float, width: float) -> Array:
	var lines: Array = []
	var line := ""
	for word in words.split(" "):
		var more := word if line == "" else line + " " + word
		if line != "" and s.text_width(s._rounded, more, px) > width:
			lines.append(line)
			line = word
		else:
			line = more
	lines.append(line)
	return lines

## A chest's note under its chances: whole lines, centred (live's .bp-oddsheet__note).
func _note(w: float) -> Array:
	return _wrap_rounded(str(d.note), 13.0, w - 36.0)

func _buy_width() -> float:
	var f := UiScreen.display_font()
	var px := s.button_px()
	var w := s.text_width(f, str(d.button), px, 0.04 * px) + 10.0 + 20.0
	return w + (4.0 + s.text_width(f, str(d.price), px, 0.04 * px) if str(d.price) != "" else 0.0)

# --- Drawing --------------------------------------------------------------------------------------

func _say(words: String, r: Rect2, px: float, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT, font: Font = null) -> void:
	s.text(font if font else UiScreen.display_font() as Font, words, r, px, color, align)

func _draw_back() -> void:
	s.ci = _back
	s.set_xf(Transform2D.IDENTITY)
	var band: Array = BAND[str(d.band)]
	var all := Rect2(Vector2.ZERO, _size)
	# (The blurred 18 px shadow under it: three soft steps.)
	for step in [[14.0, 0.05], [9.0, 0.07], [4.0, 0.09]]:
		s.round_rect(Rect2(Vector2(-step[0] * 0.5, 14.0 - step[0] * 0.5), _size + Vector2(step[0], step[0])), 22.0, Color(5 / 255.0, 15 / 255.0, 35 / 255.0, step[1]))
	s._outline(Rect2(Vector2(0, 5), _size), 18.0, 2.0, band[3], [true, true, true, true], band[3])
	s._grad_box(all, 18.0, BODY_TOP, BODY, band[3], 2.0, 1.0)
	# The title's band: lit over its top half, a darker lip along its foot.
	var head := Rect2(0.0, 0.0, _size.x, 50.0)
	s._grad_box(head, 18.0, (band[0] as Color).lerp(Color.WHITE, 0.28), band[1], band[3], 2.0, 0.62, [true, true, false, false])
	_back.draw_rect(Rect2(2.0, 44.0, _size.x - 4.0, 4.0), band[2])
	_back.draw_rect(Rect2(2.0, 48.0, _size.x - 4.0, 2.0), band[3])
	var px := 24.0
	var title := Words.upper(str(d.title))
	s._fit_text(title, Rect2(54.0, 9.5, _size.x - 108.0, 27.0), px, Color.WHITE, minf(1.0, (_size.x - 112.0) / maxf(1.0, s.text_width(UiScreen.display_font(), title, px))))
	match str(d.kind):
		"odds":
			_back_odds()
		"crate":
			_back_crate()

func _back_odds() -> void:
	var rows: Array = d.rows
	var h := rows.size() * 27.0 - 7.0
	var y := 64.0 + (110.0 - h) / 2.0
	var x := 142.0
	var token: Texture2D = s._tex["gem" if str(d.currency) == "gems" else "coin"]
	for i in rows.size():
		var row: Dictionary = rows[i]
		_back.draw_texture_rect(token, Rect2(x, y + 1.0, 18.0, 18.0), false)
		_say(str(row.label), Rect2(x + 22.0, y, 90.0, 20.0), 17.0, UiScreen.INK)
		var m := Rect2(x + 112.0, y + 4.0, _size.x - 18.0 - 52.0 - x - 112.0, 12.0)
		s._outline(m, 7.0, 2.0, UiScreen.INK, [true, true, true, true], Color.WHITE)
		_bar(m.grow(-2.0), float(row.fill), Color("ffc22e") if i == rows.size() - 1 else Color("2c87e8"), 5.0)
		_say(str(row.chance), Rect2(_size.x - 18.0 - 60.0, y, 60.0, 20.0), 17.0, UiScreen.INK, HORIZONTAL_ALIGNMENT_RIGHT)
		y += 27.0
	var lines := _note(_size.x)
	y = _size.y - 18.0 - 19.0 * lines.size()
	for line in lines:
		_say(line, Rect2(-200.0, y, _size.x + 400.0, 19.0), 13.0, UiScreen.INK, HORIZONTAL_ALIGNMENT_CENTER, s._rounded)
		y += 19.0

## A bar filled to `part`, square at its right end as live's (it is cut by the meter's rounding).
func _bar(r: Rect2, part: float, color: Color, radius: float) -> void:
	var w := r.size.x * clampf(part, 0.0, 1.0)
	if w <= 0.5:
		return
	var full := part >= 0.999
	if w < radius * 2.0:
		_back.draw_rect(Rect2(r.position + Vector2(0.5, 1.0), Vector2(w - 0.5, r.size.y - 2.0)), color)
		return
	s._outline(Rect2(r.position, Vector2(w, r.size.y)), radius, 0.0, color, [true, full, full, true], color)

func _back_crate() -> void:
	# The extras under the crate's picture: coins, gems, how often.
	var y := 64.0 + 130.0
	for e in d.extras:
		_back.draw_texture_rect(s._tex["gem" if str(e.kind) == "gems" else "coin"], Rect2(20.0, y, 20.0, 20.0), false)
		_say(str(e.label), Rect2(44.0, y, 70.0, 20.0), 15.0, UiScreen.INK)
		_say(str(e.chance), Rect2(60.0, y, 80.0, 20.0), 14.0, UiScreen.INK, HORIZONTAL_ALIGNMENT_RIGHT)
		y += 26.0
	var x := 156.0
	s.reveal._gear(Rect2(x, 64.0, 20.0, 20.0))
	_say(str(d.lead), Rect2(x + 26.0, 64.0, _size.x - x - 40.0, 20.0), 17.0, UiScreen.INK)
	y = 64.0 + 21.0
	for line in _how(_size.x):
		_say(line, Rect2(x, y, _size.x - x, 15.6), 12.0, UiScreen.INK, HORIZONTAL_ALIGNMENT_LEFT, s._rounded)
		y += 15.6
	y += 5.0
	for row in d.rows:
		var r := Rect2(x, y, _size.x - 18.0 - x, 78.0)
		s._outline(r, 10.0, 0.0, TINT.get(str(row.rarity), TINT.rare), [true, true, true, true], TINT.get(str(row.rarity), TINT.rare))
		# The rarity's ribbon over its chance.
		var word := str(row.label)
		var rw := s.text_width(UiScreen.display_font(), Words.upper(word), 12.0, 0.24) + 16.2
		var k := minf(1.0, 88.0 / rw)
		var c := Vector2(r.position.x + 6.0 + 44.0, y + 17.6 + 9.9)
		s.set_xf(PassScreen._about(c, Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)))
		s._tag(Vector2(c.x - rw / 2.0, y + 17.6), word, "", str(row.rarity), 12.0, 19.8, Vector2(9.6, 6.6), 4.08, 0.02)
		s.set_xf(Transform2D.IDENTITY)
		_say(str(row.chance), Rect2(c.x - 44.0, y + 39.4, 88.0, 21.0), 18.0, UiScreen.INK, HORIZONTAL_ALIGNMENT_CENTER)
		var sx := r.position.x + 102.0
		for skin in row.skins:
			_skin(Rect2(sx, y + 3.0, SKIN_W, 72.0), skin, PassScreen.RARITY.get(str(row.rarity), PassScreen.RARITY.rare))
			sx += SKIN_W + 6.0
		y += 83.0

func _skin(r: Rect2, skin: Dictionary, tone: Color) -> void:
	var tex := s._picture({"k": "skin", "id": skin.id})
	if tex:
		_back.draw_texture_rect(tex, PassScreen._contained(tex, Rect2(r.position, Vector2(r.size.x, 34.0))), false)
	var owned := bool(skin.owned)
	if owned:
		s.reveal._check(Rect2(r.end.x - 20.0, r.position.y - 4.0, 20.0, 20.0), 2.0, 5.0)
	var name := str(skin.name)
	var k := minf(1.0, r.size.x / maxf(1.0, s.text_width(s._rounded, name, 11.0)))
	s.set_xf(PassScreen._about(Vector2(r.get_center().x, r.position.y + 43.5), Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)))
	_say(name, Rect2(r.get_center().x - 100.0, r.position.y + 35.0, 200.0, 17.0), 11.0, UiScreen.INK, HORIZONTAL_ALIGNMENT_CENTER, s._rounded)
	s.set_xf(Transform2D.IDENTITY)
	_say(str(skin.count), Rect2(r.position.x, r.position.y + 53.0, r.size.x, 11.0), 11.0, UiScreen.INK, HORIZONTAL_ALIGNMENT_CENTER, s._rounded)
	var bar := Rect2(r.get_center().x - 35.0, r.position.y + 65.0, 70.0, 7.0)
	s._outline(bar, 4.0, 0.0, TRACK, [true, true, true, true], TRACK)
	_bar(bar, float(skin.fill), OWNED if owned else tone, 4.0)

func _placed(a: Dictionary) -> Dictionary:
	var inner := (a.rect as Rect2).grow(-2.0)
	if a.has("tile"):
		# A chest's or crate's own tile: its picture, still, at 82-84% of it.
		var side := inner.size.x * float(a.tile)
		var tex := s._picture(a.art)
		return {} if tex == null else {"tex": tex, "rect": PassScreen._contained(tex, Rect2(inner.size / 2.0 - Vector2(side, side) / 2.0, Vector2(side, side))), "xf": Transform2D.IDENTITY, "cover": false}
	return s._placed(a.art, inner.size, str(a.tone), false, false, 0, 12.0)

func _draw_shapes() -> void:
	for a in _arts:
		var p := _placed(a)
		if p.is_empty() or a.has("tile"):
			continue
		p.xf = Transform2D(0.0, (a.rect as Rect2).position + Vector2(2, 2)) * (p.xf as Transform2D)
		s._shape(_shape, str(a.art.k), p)

func _draw_over() -> void:
	s.ci = _over
	s.set_xf(Transform2D.IDENTITY)
	for a in _arts:
		var p := _placed(a)
		if p.is_empty() or str(a.art.k) == "dance":
			continue
		p.xf = Transform2D(0.0, (a.rect as Rect2).position + Vector2(2, 2)) * (p.xf as Transform2D)
		s._art_rect(_over, p)
	s._x_button(_hits.close, _press == "close")
	match str(d.kind):
		"tiers":
			_over_tiers()
		"premium":
			_over_premium()
	s.set_xf(Transform2D.IDENTITY)

func _over_premium() -> void:
	var f := UiScreen.display_font()
	var px := _worth_px()
	var vw := s.text_width(f, str(d.worth), px)
	var lw := s.text_width(f, str(d.worthLabel), 14.0)
	var k := minf(1.0, (_size.x - 36.0) / (vw + 8.0 + lw))
	var y := 64.0 + _minis_height(_size.x) + 12.0
	s.set_xf(PassScreen._about(Vector2(_size.x / 2.0, y + px / 2.0), Transform2D(0.0, Vector2(k, k), 0.0, Vector2.ZERO)))
	var x := (_size.x - vw - 8.0 - lw) / 2.0
	_say(str(d.worth), Rect2(x, y, vw + 4.0, px), px, WORTH)
	_say(str(d.worthLabel), Rect2(x + vw + 8.0, y + px * 0.84 - 11.8, lw + 4.0, 15.4), 14.0, WORTH)
	s.set_xf(Transform2D.IDENTITY)
	var terms := str(d.terms)
	s._fit_text(terms, Rect2(0.0, y + px + 12.0, _size.x, 15.0), 13.0, UiScreen.INK, minf(1.0, (_size.x - 30.0) / maxf(1.0, s.text_width(f, terms, 13.0))))
	if _hits.has("unlock"):
		var b: Rect2 = _hits.unlock
		var down := _press == "unlock"
		s._button(b, "green", "", 17.0, down)
		var bpx := s.button_px()
		var label := str(d.buy.label)
		var lw2 := s.text_width(f, label, bpx, 0.04 * bpx)
		var bx := b.get_center().x - _unlock_width() / 2.0
		var by := b.position.y - 2.0 + (3.0 if down else 0.0)
		s.text(f, label, Rect2(bx, by, lw2 + 4.0, 44.0), bpx, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, UiScreen.INK, 0.04 * bpx)
		s.text(f, str(d.buy.price), Rect2(bx + lw2 + 10.0, by, 140.0, 44.0), bpx, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, UiScreen.INK, 0.04 * bpx)

## "Unlock" and the price beside it (bp-btn__price), as wide as they are drawn.
func _unlock_width() -> float:
	var f := UiScreen.display_font()
	var px := s.button_px()
	return s.text_width(f, str(d.buy.label), px, 0.04 * px) + 10.0 + s.text_width(f, str(d.buy.price), px, 0.04 * px)

func _over_tiers() -> void:
	var f := UiScreen.display_font()
	var mid := _size.x / 2.0
	for pair in [["minus", int(d.count) <= 1], ["plus", int(d.count) >= int(d.most)]]:
		_step(_hits[pair[0]], pair[0] == "plus", bool(pair[1]), _press == pair[0])
	_say(str(d.value), Rect2(mid - 55.0, 64.0, 110.0, 38.0), 38.0, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	# "Tier 1 → 2": the arrow is drawn (the game's font has none).
	var span: PackedStringArray = str(d.span).split("→")
	if span.size() == 2:
		var a := span[0].strip_edges()
		var b := span[1].strip_edges()
		var aw := s.text_width(f, a, 14.0)
		var bw := s.text_width(f, b, 14.0)
		var x := mid - (aw + bw + 22.0) / 2.0
		_say(a, Rect2(x, 102.0, aw + 4.0, 19.0), 14.0, TEXT)
		var y := 111.5
		x += aw + 5.0
		_over.draw_line(Vector2(x, y), Vector2(x + 12.0, y), TEXT, 1.6, true)
		_over.draw_polyline(PackedVector2Array([Vector2(x + 8.0, y - 3.6), Vector2(x + 12.0, y), Vector2(x + 8.0, y + 3.6)]), TEXT, 1.6, true)
		_say(b, Rect2(x + 17.0, 102.0, bw + 4.0, 19.0), 14.0, TEXT)
	else:
		_say(str(d.span), Rect2(mid - 100.0, 102.0, 200.0, 19.0), 14.0, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	var more := str(d.more)
	if more != "":
		var n: int = d.minis.size()
		if n > 0:
			_say(more, _more, 18.0, TEXT)
		else:
			s._fit_text(more, Rect2(0.0, 133.0, _size.x, 66.0), 18.0, TEXT, minf(1.0, (_size.x - 36.0) / maxf(1.0, s.text_width(f, more, 18.0))))
	var b: Rect2 = _hits.buy
	var down := _press == "buy"
	if bool(d.short):
		# "Costs [gem] 20 · you have [gem] 10".
		var pieces: Array = d.cost
		var total := 0.0
		for i in pieces.size():
			total += s.text_width(f, str(pieces[i]).strip_edges(), 15.0) + (28.0 if i > 0 else 0.0)
		var x := mid - total / 2.0
		for i in pieces.size():
			if i > 0:
				_over.draw_texture_rect(s._tex.gem, Rect2(x + 4.0, b.position.y - 28.0, 20.0, 20.0), false)
				x += 28.0
			var piece := str(pieces[i]).strip_edges()
			var pw := s.text_width(f, piece, 15.0)
			_say(piece, Rect2(x, b.position.y - 28.0, pw + 4.0, 20.0), 15.0, UiScreen.INK)
			x += pw
	s._button(b, "green", "", 17.0, down)
	var w := _buy_width()
	var x := b.get_center().x - w / 2.0
	var y := b.position.y - 2.0 + (3.0 if down else 0.0)
	var px := s.button_px()
	var bw := s.text_width(f, str(d.button), px, 0.04 * px)
	s.text(f, str(d.button), Rect2(x, y, bw + 4.0, 44.0), px, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, UiScreen.INK, 0.04 * px)
	_over.draw_texture_rect(s._tex.gem, Rect2(x + bw + 10.0, y + 12.0, 20.0, 20.0), false)
	if str(d.price) != "":
		s.text(f, str(d.price), Rect2(x + bw + 34.0, y, 100.0, 44.0), px, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, UiScreen.INK, 0.04 * px)

## .bp-stepper__step: a lit blue button with a lip; off (nothing more that way) it is grey and faint.
func _step(r: Rect2, plus: bool, off: bool, down: bool) -> void:
	var band: Array = BAND.blue
	var cs: Array = [band[0], band[1], band[2], band[3]]
	if off:
		# saturate(.3) brightness(.9) at 60%, on the card.
		for i in 4:
			var c: Color = cs[i]
			var g := c.get_luminance()
			cs[i] = (Color(g, g, g).lerp(c, 0.3) * 0.9).lerp(Color("e4eefa"), 0.4)
			cs[i].a = 1.0
	if down and not off:
		r.position.y += 2.0
	else:
		s._outline(Rect2(r.position + Vector2(0, 3), r.size), 12.0, 2.0, cs[3], [true, true, true, true], cs[3])
	s._outline(r, 12.0, 2.0, cs[3], [true, true, true, true], cs[2])
	s._grad_box(Rect2(r.position + Vector2(2, 2), r.size - Vector2(4, 8)), 10.0, cs[0], cs[1], Color(0, 0, 0, 0), 0.0)
	var c := r.get_center() - Vector2(0, 2)
	var white := Color.WHITE if not off else Color("e8eef5")
	s.round_rect(Rect2(c - Vector2(7, 2), Vector2(14, 4)), 1.5, white)
	if plus:
		s.round_rect(Rect2(c - Vector2(2, 7), Vector2(4, 14)), 1.5, white)

# --- Input ----------------------------------------------------------------------------------------

func _hit(p: Vector2) -> String:
	var q := (p - _card.position - _size / 2.0) / _fit + _size / 2.0
	for k in _hits:
		if (_hits[k] as Rect2).grow(4.0).has_point(q):
			return k
	return "card" if Rect2(Vector2.ZERO, _size).has_point(q) else "out"

func input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if event.pressed:
		_press = _hit(event.position)
	else:
		var was := _press
		_press = ""
		if was != "" and _hit(event.position) == was:
			tap(was)

func tap(what: String) -> void:
	match what:
		"close", "out":
			close()
		"minus", "plus":
			var to := clampi(int(d.count) + (1 if what == "plus" else -1), 1, int(d.most))
			if to == int(d.count):
				return
			s.sound.emit("tap")
			_ask["count"] = to
			_load()
			layout()
		"unlock":
			# buyPassWithMoney: the sheet goes, Apple's sheet comes.
			s.sound.emit("tap")
			close(false)
			s.buy_premium()
		"buy":
			if bool(d.short):
				close()
				s.currency.emit("gems")
				return
			s.sound.emit("tap")
			close(false)
			s.ask({"op": "tiers", "count": int(d.count)})
