# The shop's item preview (ui/screens/shop.ts askToBuy / sheet, styles/shop.css .shop-sheet), drawn
# for ShopScreen with its helpers: the card the player tapped, grown into an offer card over the
# dimmed shop (the top bar stays lit above the dim). The item live on its rarity's stage on the left
# (the 3D preview: a gun or canopy turned by a drag, "Drag to spin" under it; a dance looping on the
# player's character; a character standing), its ribbon (rarity and kind) and name on the right with
# one line where it says something (the gun a skin fits; who a character is), and the one button on
# a slanted navy strip in the bottom right corner: the price to buy, "Get N more" when short (the
# price above it), Equip / Add to menu / Play as when owned, a plate when it is already on. What it
# says comes from the live rules (tools/sim/shop.ts shopSheet). Measured on the live page at 844 x 390
# (build/ref-shop-items, tools/ref/live-shots.mjs SHOP_ITEMS=1): 640 x 300, the shop's unit 136.
# An elimination effect's preview (the effect played on the player's character) is not ported: its
# picture is shown.
class_name ShopSheet
extends RefCounted

const DARK := Color("02265a")
const SIZE := Vector2(640.0, 300.0)
const BORDER := 3.0
## The item's half (56% of the padding box) and the words' column (44%).
const SHOW := Rect2(3.0, 3.0, 355.0, 294.0)
const COLUMN_X := 358.0
const COLUMN_W := 279.0
## top 9, right 9 inside the 3 px border.
const X_BOX := Rect2(592.0, 12.0, 36.0, 36.0)
const X_RED := Color("ec3a2c")
const X_INK := Color("0f2140")
## The button by state: face, lip (inset 0 -6px), the face's size.
const BUTTON := {
	"buy": [Color("5cc55a"), Color("43a548"), 29.0],
	"equip": [Color("3fa9f2"), Color("2a87d0"), 25.0],
	"short": [Color("f06d22"), Color("b8470d"), 22.0],
	"owned": [Color("163668"), Color("163668"), 15.0],
}
const SHORT_DROP := Color("a33d08")
const PLATE_INK := Color("a6c1d9")
const OWNED_GREEN := Color("8fe388")
const REST_INK := Color("a6c1d9")
## characterStage.mount views (shop.ts PRESENTATION[kind].preview, the sheet's, not full screen).
const VIEWS := {
	"weapon-skin": {"yaw": PI / 2.0, "zoom": 0.55, "focus_y": 1.15, "lift_y": 0.0},
	"parachute": {"yaw": 0.9, "zoom": 0.6, "focus_y": 1.15, "lift_y": 0.0},
	"emote": {"yaw": 0.3, "zoom": 0.86, "focus_y": 1.12, "lift_y": 0.04},
	"character": {"yaw": 0.3, "zoom": 0.8, "focus_y": 1.12, "lift_y": 0.04},
	"elimination-effect": {"yaw": 0.3, "zoom": 1.12, "focus_y": 1.25, "lift_y": 0.05},
}
## The shop's motion: in 220 ms (pop: cubic-bezier(.22, 1.22, .36, 1)), out 140 ms; the strip and
## its button slide in from 140 px right (220 ms after 40, ease-out).
const T_IN := 0.22
const T_OUT := 0.14

var s: ShopScreen
## shopSheet's answer for the item on show ({} none).
var d := {}
var is_open := false
## Where the sheet is (its border box, CSS px on the shop).
var box := Rect2()
var _z := 1.0
var _opened := -10.0
var _closing := -1.0
var _hint_done := false
var _hint_at := 0.0
var _dim: Control
var _root: Control
var _bg: ColorRect
var _bg_mat: ShaderMaterial
var _preview: CharacterPreview
var _pic: TextureRect
var _over: Control
var _press := ""
## buyFromSheet: when the server was asked (held down; three dots after 180 ms); -1 not buying.
var buying := -1.0
## The refusal's shake (shop-sheet-refused, 0.32 s) started at.
var _refused_at := -100.0
var _down_at := Vector2.ZERO
var _dragged := false
var _last := Vector2.ZERO
var _last_t := 0.0

## An effect that hasn't drawn by then (s) won't: its still picture stands in.
const NO_EFFECT_AFTER := 0.6

func _init(screen: ShopScreen) -> void:
	s = screen

## The preview of today's item `id` (askToBuy), over `layer` (a Control between the strip and the
## toast).
func open(layer: Control, id: String) -> void:
	d = s.sim.shop_sheet({"save": s.save, "id": id})
	if d.is_empty():
		return
	if _root == null:
		_build(layer)
	is_open = true
	_closing = -1.0
	_opened = s.now()
	_hint_done = false
	buying = -1.0
	_refused_at = -100.0
	var st: Array = ShopScreen.STAGE.get(str(d.rarity), ShopScreen.STAGE.common)
	var core := Color(st[0])
	var edge := Color(st[1])
	var mid := core * 0.42 + edge * 0.58
	_bg_mat.set_shader_parameter("inner", Vector3(mid.r, mid.g, mid.b))
	_bg_mat.set_shader_parameter("outer", Vector3(edge.r, edge.g, edge.b))
	_bg_mat.set_shader_parameter("px_per_css", s.ui_scale * s.popup_scale())
	_bg_mat.set_shader_parameter("shadow_center", Vector2(-1000, -1000))
	_show_item()
	layout()
	_dim.visible = true
	_root.visible = true

func _build(layer: Control) -> void:
	_dim = Control.new()
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.draw.connect(_draw_dim)
	layer.add_child(_dim)
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.draw.connect(_draw_drop)
	layer.add_child(_root)
	_bg = ColorRect.new()
	_bg_mat = ShaderMaterial.new()
	_bg_mat.shader = preload("res://shaders/shop_sheet.gdshader")
	_bg.material = _bg_mat
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg.size = SIZE
	_root.add_child(_bg)
	_preview = CharacterPreview.new()
	_preview.sim = s.sim
	_root.add_child(_preview)
	_pic = TextureRect.new()
	_pic.texture = _preview.get_texture()
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.stretch_mode = TextureRect.STRETCH_SCALE
	_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var composite := ShaderMaterial.new()
	composite.shader = preload("res://shaders/preview_composite.gdshader")
	_pic.material = composite
	_pic.position = SHOW.position
	_pic.size = SHOW.size
	_root.add_child(_pic)
	_preview.shown = _pic
	_over = Control.new()
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_over.size = SIZE
	_over.draw.connect(_draw_over)
	_root.add_child(_over)

## The item on the 3D stage (presentation.preview): a gun or canopy in place of the character, a
## dance on the player's character, a character standing, an effect on the player's character (shown
## from its first frames).
func _show_item() -> void:
	var kind := str(d.kind)
	_preview.reset_turn()
	_preview.dance("")
	_preview.show_parachute("")
	_preview.show_weapon("", "")
	_preview.show_effect("")
	_pic.visible = kind != "elimination-effect"
	_preview.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_preview.view = VIEWS.get(kind, VIEWS.character)
	match kind:
		"weapon-skin":
			_preview.show_character(str(s.save.get("characterId", "rex")))
			_preview.show_weapon(str(d.weapon), str(d.id))
		"parachute":
			_preview.show_character(str(s.save.get("characterId", "rex")))
			_preview.show_parachute(str(d.id))
		"emote":
			_preview.show_character(str(s.save.get("characterId", "rex")))
			_preview.dance(str(d.id) + "|loop")
		"character":
			_preview.show_character(str(d.id))
		"elimination-effect":
			_preview.show_effect(str(d.id), str(s.save.get("characterId", "rex")))

## closePreview: it shrinks away (140 ms); the stage lets its models go once it has.
func close() -> void:
	if not is_open or _closing >= 0.0:
		return
	_closing = s.now()
	_preview.dance("")

## Straight into the reveal after a purchase: gone without its exit (withoutMotion closePreview).
func close_now() -> void:
	if not is_open:
		return
	_preview.dance("")
	_finish_close()

## The server said no (buyFromSheet's catch): the button as it was, one short shake.
func refused() -> void:
	buying = -1.0
	_refused_at = s.now()

func _finish_close() -> void:
	is_open = false
	_closing = -1.0
	_preview.show_effect("")   # (Now, not when it is freed: what opens next may start its own sound.)
	_dim.visible = false
	_root.visible = false
	# The models go (a canopy, a gun, the rig): the next preview builds its own.
	_root.queue_free()
	_dim.queue_free()
	_root = null
	_dim = null
	_preview = null
	_bg = null
	_pic = null
	_over = null
	s.sheet_closed()

## Places the sheet: below the bar (and 4 px more), centred in what is left, clear of the home
## indicator.
func layout() -> void:
	if _root == null:
		return
	_z = s.popup_scale()
	var top := ShopScreen.TOP_H + 4.0
	var room := s.size.y - top - s.safe_bottom
	box = Rect2(Vector2(roundf((s.size.x - SIZE.x) / 2.0), roundf(top + maxf(0.0, (room - SIZE.y) / 2.0))), SIZE)
	_root.position = box.position
	_root.size = SIZE + Vector2(0, 6)
	_root.pivot_offset = SIZE / 2.0
	_dim.position = Vector2(0.0, ShopScreen.TOP_H)
	_dim.size = Vector2(s.size.x, s.size.y - ShopScreen.TOP_H)
	# At most 2 px per CSS px (characterStage maxPixelRatio 2).
	var k := minf(s.ui_scale, 2.0) * _z
	_preview.size = Vector2i(maxi(1, roundi(SHOW.size.x * k)), maxi(1, roundi(SHOW.size.y * k)))

func process(_delta: float) -> void:
	if _root == null:
		return
	var now := s.now()
	var p := 1.0
	if _closing >= 0.0:
		var t := clampf((now - _closing) / T_OUT, 0.0, 1.0)
		if t >= 1.0:
			_finish_close()
			return
		var e := UiScreen.bezier(t, 0.3, 0.1, 0.7, 0.6)
		_root.scale = Vector2.ONE * _z * lerpf(1.0, 0.92, e)
		_root.modulate.a = 1.0 - e
		p = 1.0 - e
	else:
		var t := clampf((now - _opened) / T_IN, 0.0, 1.0)
		var e := UiScreen.bezier(t, 0.22, 1.22, 0.36, 1.0)
		_root.scale = Vector2.ONE * _z * lerpf(0.92, 1.0, e)
		# Solid within 12% of it.
		_root.modulate.a = clampf(t / 0.12, 0.0, 1.0)
		p = UiScreen.bezier(t, 0.2, 0.9, 0.25, 1.0)
	# shop-sheet-refused: 0 -6 6 -3 3 0 px at 0/20/45/70/88/100 %, ease-out over 0.32 s.
	var rt := (now - _refused_at) / 0.32
	var shake := 0.0
	if rt >= 0.0 and rt < 1.0:
		var e := UiScreen.bezier(rt, 0.0, 0.0, 0.58, 1.0)
		var keys := [[0.0, 0.0], [0.2, -6.0], [0.45, 6.0], [0.7, -3.0], [0.88, 3.0], [1.0, 0.0]]
		for i in keys.size() - 1:
			if e <= float(keys[i + 1][0]):
				shake = lerpf(float(keys[i][1]), float(keys[i + 1][1]), (e - float(keys[i][0])) / (float(keys[i + 1][0]) - float(keys[i][0])))
				break
	_root.position.x = box.position.x + shake
	_dim.modulate.a = p
	# The contact shadow under the 3D picture (drawn by the sheet's stage, as the Inventory's).
	if not _pic.visible and _preview.on_effect():
		_pic.visible = true
		_over.queue_redraw()
	if _pic.visible:
		var e2 := _preview.shadow_ellipse()
		if e2.size.x > 0.0:
			var k := minf(s.ui_scale, 2.0) * _z
			_bg_mat.set_shader_parameter("shadow_center", SHOW.position + e2.get_center() / k)
			_bg_mat.set_shader_parameter("shadow_radii", e2.size / 2.0 / k)
	_over.queue_redraw()

# --- Drawing --------------------------------------------------------------------------------------

func _draw_dim() -> void:
	_dim.draw_rect(Rect2(Vector2.ZERO, _dim.size), Color(2.0 / 255.0, 38.0 / 255.0, 90.0 / 255.0, 0.72))

## The hard drop below the sheet (box-shadow 0 6px 0 navy).
func _draw_drop() -> void:
	s.ci = _root
	s.set_xf(Transform2D.IDENTITY)
	s.round_rect(Rect2(Vector2(0, 6), SIZE), 12.0, DARK)

func _draw_over() -> void:
	s.ci_zoom = _z
	_draw_over_now()
	s.ci_zoom = 1.0

func _draw_over_now() -> void:
	s.ci = _over
	s.set_xf(Transform2D.IDENTITY)
	var kind := str(d.kind)
	if kind == "elimination-effect" and not _pic.visible and s.now() - _opened > NO_EFFECT_AFTER:
		# No effect came (its first picture takes a few frames): its still picture, inset 24, covering its box.
		_cover(s._art_of(kind, str(d.id)), SHOW.grow(-24.0))
	var state := str(d.state)
	var dock_h := 92.0 if state in ["short", "equip", "owned"] else 66.0
	# The strip and its button come in from the corner, 40 ms after the card.
	var slide := 0.0
	if _closing < 0.0:
		var t := clampf((s.now() - _opened - 0.04) / T_IN, 0.0, 1.0)
		slide = 140.0 * (1.0 - UiScreen.bezier(t, 0.2, 0.9, 0.25, 1.0))
	_info(dock_h)
	_strip(dock_h, slide)
	_dock(state, slide)
	_x_button(_press == "x")
	if d.get("hint") != null:
		_hint()

## The words' column, centred between the X and the strip: ribbon, name, the note.
func _info(dock_h: float) -> void:
	var top := BORDER + 48.0
	var bottom := SIZE.y - BORDER - dock_h - 4.0
	var cx := COLUMN_X + 6.0 + (COLUMN_W - 24.0) / 2.0
	var width := COLUMN_W - 24.0
	var shade := Color((ShopScreen.STAGE.get(str(d.rarity), ShopScreen.STAGE.common) as Array)[2])
	var title := _title_lines(str(d.name), width)
	var title_size: float = title[1]
	var lines: Array = title[0]
	var line_h := title_size * 1.04
	var note_lines: Array = []
	if d.get("note") != null and str(d.note) != "":
		note_lines = _wrap(s._rounded, str(d.note), 13.5, width)
	var h := 21.45 + 8.0 + line_h * lines.size() + (8.0 + 13.5 * 1.3 * note_lines.size() if not note_lines.is_empty() else 0.0)
	var y := top + (bottom - top - h) / 2.0
	_ribbon(Vector2(cx, y))
	y += 21.45 + 8.0
	var o := 1.7 * title_size / 36.0
	for line in lines:
		var tw := s.text_width(UiScreen.display_font(), line, title_size)
		s.text(UiScreen.display_font(), line, Rect2(cx - tw / 2.0 - 6.0, y, tw + 12.0, line_h), title_size, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, o, 2.2 * o - o, shade)
		y += line_h
	if not note_lines.is_empty():
		y += 8.0
		for line in note_lines:
			var nw := s.text_width(s._rounded, line, 13.5)
			s.text(s._rounded, line, Rect2(cx - nw / 2.0 - 4.0, y, nw + 8.0, 13.5 * 1.3), 13.5, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 1.0, 1.2, shade)
			y += 13.5 * 1.3

## fitTitle: two lines at most (wrapping at spaces); a word wider than the column gets smaller, never
## below 62%. [lines, size].
func _title_lines(name: String, width: float) -> Array:
	var size_px := 36.0
	var lines := _wrap(UiScreen.display_font(), name, size_px, width)
	if lines.size() > 2:
		lines = [name]
	var widest := 0.0
	for line in lines:
		widest = maxf(widest, s.text_width(UiScreen.display_font(), line, size_px))
	if widest > width:
		size_px = maxf(36.0 * 0.62, size_px * width / widest - 0.3)
	return [lines, size_px]

## Words to lines no wider than `width` (balanced over two when a name wraps: text-wrap balance).
func _wrap(font: Font, words_text: String, size_px: float, width: float) -> Array:
	var words := words_text.split(" ")
	if s.text_width(font, words_text, size_px) <= width or words.size() == 1:
		return [words_text]
	var lines: Array = []
	var line := ""
	for w in words:
		var next := w if line == "" else line + " " + w
		if line != "" and s.text_width(font, next, size_px) > width:
			lines.append(line)
			line = w
		else:
			line = next
	lines.append(line)
	if lines.size() == 2:
		# Balance: the split that makes the longer line shortest.
		var best := lines
		var best_w := INF
		for i in range(1, words.size()):
			var a := " ".join(words.slice(0, i))
			var b := " ".join(words.slice(i))
			var w := maxf(s.text_width(font, a, size_px), s.text_width(font, b, size_px))
			if w <= width and w < best_w:
				best_w = w
				best = [a, b]
		lines = best
	return lines

## The sheet's ribbon (rarity-ribbon at 13 px): the rarity word in its colour, then the kind in pale
## blue (11.96 px, .04 em), on the slanted dark plate with the rarity's stripe.
func _ribbon(at: Vector2) -> void:
	ribbon_at(at, d)

## The ribbon's width (13 px) for `data` ({rarityLabel, kindLabel}).
func ribbon_width(data: Dictionary) -> float:
	var ww := s.text_width(UiScreen.display_font(), Words.upper(str(data.rarityLabel)), 13.0, 13.0 * 0.05)
	var rw := s.text_width(UiScreen.display_font(), Words.upper(str(data.kindLabel)), 11.96, 0.4784)
	return 13.0 * 0.95 + ww + 4.7 + rw + 13.0 * 0.75

## The ribbon centred on `at.x` from `at.y` for `data` ({rarity, rarityLabel, kindLabel}), at
## opacity `alpha` (the purchase reveal's pop).
func ribbon_at(at: Vector2, data: Dictionary, alpha := 1.0) -> void:
	var size_px := 13.0
	var tag: Array = ShopScreen.TAG.get(str(data.rarity), ShopScreen.TAG.common)
	var word := Words.upper(str(data.rarityLabel))
	var rest := Words.upper(str(data.kindLabel))
	var sp := size_px * 0.05
	var ww := s.text_width(UiScreen.display_font(), word, size_px, sp)
	var rw := s.text_width(UiScreen.display_font(), rest, 11.96, 0.4784)
	var gap := 4.7
	var w := size_px * 0.95 + ww + gap + rw + size_px * 0.75
	var h := size_px * 1.15 + size_px * 0.5
	var x := at.x - w / 2.0
	var k := tan(deg_to_rad(-7.0))
	var cy := at.y + h / 2.0
	var xf := s.base_xf
	s.set_xf(s.base_xf * Transform2D(Vector2(1.0, 0.0), Vector2(k, 1.0), Vector2(-k * cy, 0.0)))
	var stripe := maxf(4.0, 0.34 * size_px)
	s.round_rect(Rect2(x, at.y, w, h), 5.0, Color(DARK, alpha))
	s.round_rect(Rect2(x, at.y, stripe + 6.0, h), 5.0, Color(Color(tag[0]), alpha))
	s.ci.draw_rect(Rect2(x + stripe, at.y, 8.0, h), Color(DARK, alpha))
	s.text(UiScreen.display_font(), word, Rect2(x + size_px * 0.95, at.y, ww + 2.0, h), size_px, Color(Color(tag[1]), alpha), HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, UiScreen.INK, sp)
	s.text(UiScreen.display_font(), rest, Rect2(x + size_px * 0.95 + ww + gap, at.y + 0.5, rw + 2.0, h), 11.96, Color(REST_INK, alpha), HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, UiScreen.INK, 0.4784)
	s.set_xf(xf)

## The slanted navy strip the button stands on (skewX(-14deg) from its bottom left), running off the
## corner; the sheet's rounded corner cuts it.
func _strip(dock_h: float, slide: float) -> void:
	var lean := dock_h * tan(deg_to_rad(14.0))
	var x0 := COLUMN_X + slide
	var poly := PackedVector2Array([Vector2(x0, SIZE.y), Vector2(x0 + COLUMN_W + 30.0, SIZE.y), Vector2(x0 + COLUMN_W + 30.0 + lean, SIZE.y - dock_h), Vector2(x0 + lean, SIZE.y - dock_h)])
	var clipped := Geometry2D.intersect_polygons(poly, _rounded_box(Rect2(Vector2.ZERO, SIZE), 12.0))
	for part in clipped:
		s.ci.draw_colored_polygon(part, DARK)

static func _rounded_box(r: Rect2, radius: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var corners := [[r.end - Vector2(radius, radius), 0.0], [Vector2(r.position.x + radius, r.end.y - radius), PI / 2.0], [r.position + Vector2(radius, radius), PI], [Vector2(r.end.x - radius, r.position.y + radius), PI * 1.5]]
	for c in corners:
		for i in 7:
			var a: float = float(c[1]) + PI / 2.0 * i / 6.0
			pts.append((c[0] as Vector2) + Vector2(cos(a), sin(a)) * radius)
	return pts

## The dock: the line above the button (the price while short; "Owned"), then the button.
func _dock(state: String, slide: float) -> void:
	var right := SIZE.x - BORDER - 18.0 + slide
	var w := minf(250.0, COLUMN_W - 36.0)
	var x := right - w
	var bottom := SIZE.y - BORDER - 9.0
	var btn := Rect2(x, bottom - 54.0, w, 54.0)
	var icon := "coin-icon" if str(d.currency) == "coins" else "gem-icon"
	if state == "short":
		var amount := str(d.price)
		var aw := s.text_width(UiScreen.display_font(), amount, 20.0)
		var ew := 21.0 + 5.0 + aw
		var ex := btn.get_center().x - ew / 2.0
		var ey := btn.position.y - 5.0 - 21.0
		s._sprite(icon, Rect2(ex, ey, 21.0, 21.0))
		s.text(UiScreen.display_font(), amount, Rect2(ex + 26.0, ey, aw + 4.0, 21.0), 20.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	elif state in ["equip", "owned"]:
		var word := Words.upper(str(d.eyebrow))
		var sp := 16.0 * 0.04
		var aw := s.text_width(UiScreen.display_font(), word, 16.0, sp)
		var ew := 16.0 + 5.0 + aw
		var ex := btn.get_center().x - ew / 2.0
		var ey := btn.position.y - 5.0 - 21.0
		_check(Rect2(ex, ey + 2.5, 16.0, 16.0), OWNED_GREEN)
		s.text(UiScreen.display_font(), word, Rect2(ex + 21.0, ey, aw + 4.0, 21.0), 16.0, OWNED_GREEN, HORIZONTAL_ALIGNMENT_LEFT, 0.0, 0.0, UiScreen.INK, sp)
	_button(btn, "buying" if buying >= 0.0 else state, icon)

## The button: flat colour, a navy edge, a deeper lip, slanted with the strip (its face upright).
func _button(r: Rect2, state: String, icon: String) -> void:
	var look: Array = BUTTON.get(state, BUTTON.buy)
	# Buying: held down (the lip nearly gone, the face lower) while the server answers.
	var pressed := (_press == "button" and state != "owned") or state == "buying"
	var c := r.get_center()
	var k := tan(deg_to_rad(-14.0))
	var xf := s.base_xf
	s.set_xf(s.base_xf * Transform2D(Vector2(1.0, 0.0), Vector2(k, 1.0), Vector2(-k * c.y, 0.0)))
	s.round_rect(r, 8.0, DARK)
	var inner := r.grow(-3.0)
	var lip := 0.0 if state == "owned" else (2.0 if pressed else 6.0)
	s.round_rect(inner, 5.0, look[1])
	s.round_rect(Rect2(inner.position, inner.size - Vector2(0.0, lip)), 5.0, look[0])
	if state in ["buy", "equip"]:
		_shine(inner)
	s.set_xf(xf)
	# The face: centred in the content box (padding 0 12 4; pressed, 4 0).
	var fy := c.y - 2.0 + (2.0 if pressed else 0.0)
	var size_px: float = look[2]
	if state == "buying" and s.now() - buying >= 0.18:
		# shop-buying-dots: three 8 px dots 6 apart (2 px lower), each 0.45 -> 1 opacity and 0.7 ->
		# 1 scale over 0.6 s and back (ease-in-out), 0.12 s apart.
		for i in 3:
			var ph := fposmod((s.now() - buying - 0.18 - 0.12 * i) / 0.6, 2.0)
			var u := UiScreen.bezier(ph if ph <= 1.0 else 2.0 - ph, 0.42, 0.0, 0.58, 1.0)
			var r2 := 4.0 * lerpf(0.7, 1.0, u)
			s.ci.draw_circle(Vector2(c.x + (i - 1) * 14.0, fy + 2.0), r2, Color(1, 1, 1, lerpf(0.45, 1.0, u)), true, -1.0, true)
		return
	match state:
		"buy", "buying":
			var amount := str(d.face)
			var aw := s.text_width(UiScreen.display_font(), amount, size_px)
			var fw := 29.0 + 7.0 + aw
			var fx := c.x - fw / 2.0
			s._sprite(icon, Rect2(fx, fy - 14.5, 29.0, 29.0))
			s.text(UiScreen.display_font(), amount, Rect2(fx + 36.0, fy - 15.0, aw + 4.0, 30.0), size_px, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		"short":
			var words := str(d.face)
			var aw := s.text_width(UiScreen.display_font(), words, size_px)
			var fw := aw + 7.0 + 24.0
			var fx := c.x - fw / 2.0
			s.text(UiScreen.display_font(), words, Rect2(fx - 2.0, fy - 13.0, aw + 4.0, 26.0), size_px, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 0.0, 2.0, SHORT_DROP)
			s._sprite(icon, Rect2(fx + aw + 7.0, fy - 12.0, 24.0, 24.0))
		"equip":
			var words := str(d.face)
			var aw := s.text_width(UiScreen.display_font(), words, size_px)
			s.text(UiScreen.display_font(), words, Rect2(c.x - aw / 2.0 - 4.0, fy - 13.0, aw + 8.0, 26.0), size_px, Color.WHITE)
		"owned":
			var words := str(d.face)
			var aw := s.text_width(s._rounded, words, size_px)
			var fw := 16.0 + 7.0 + aw
			var fx := c.x - fw / 2.0
			_check(Rect2(fx, c.y - 8.0, 16.0, 16.0), OWNED_GREEN)
			s.text(s._rounded, words, Rect2(fx + 23.0, c.y - 10.0, aw + 4.0, 20.0), size_px, PLATE_INK, HORIZONTAL_ALIGNMENT_LEFT)

## A pale band crossing the button now and then (shop-sheet-shine: 3.8 s, from 1.1 s in; it moves
## over the last 22%, ease-in-out), cut to the button.
func _shine(inner: Rect2) -> void:
	var t := s.now() - _opened - 1.1
	if t < 0.0:
		return
	var u := fmod(t, 3.8) / 3.8
	if u < 0.78:
		return
	var m := UiScreen.ease_in_out((u - 0.78) / 0.22) * 380.0
	var band := Rect2(inner.position.x - 3.0 - 70.0 + m, inner.position.y - 3.0, 44.0, inner.size.y + 6.0).intersection(inner)
	if band.size.x > 0.0:
		s.ci.draw_rect(band, Color(1, 1, 1, 0.38))

## The check mark (owned).
func _check(r: Rect2, colour: Color) -> void:
	var k := r.size.x / 24.0
	var pts := PackedVector2Array([r.position + Vector2(5, 12.5) * k, r.position + Vector2(10, 17.5) * k, r.position + Vector2(19, 7) * k])
	s.ci.draw_polyline(pts, colour, 3.2 * k, true)

## The X (components.css .x-button at 36 px; measured in the shop without its edge: the red square
## and its 3 px drop).
func _x_button(pressed: bool) -> void:
	x_button_at(X_BOX, pressed)

## The X in `at` (the purchase reveal's is 44 px).
func x_button_at(at: Rect2, pressed: bool) -> void:
	var drop := 1.0 if pressed else 3.0
	if pressed:
		at.position.y += 2.0
	s.round_rect(Rect2(at.position + Vector2(0, drop), at.size), 11.0, X_INK)
	s.round_rect(at, 11.0, X_RED)
	var c := at.get_center()
	var k := at.size.x * 0.58 / 24.0
	var dd := 6.0 * k
	for pair in [[7.5, X_INK], [4.2, Color.WHITE]]:
		var wpx: float = pair[0] * k
		s.ci.draw_line(c + Vector2(-dd, -dd), c + Vector2(dd, dd), pair[1], wpx, true)
		s.ci.draw_line(c + Vector2(dd, -dd), c + Vector2(-dd, dd), pair[1], wpx, true)
		for q in [Vector2(-dd, -dd), Vector2(dd, dd), Vector2(dd, -dd), Vector2(-dd, dd)]:
			s.ci.draw_circle(c + q, wpx / 2.0, pair[1], true, -1.0, true)

## "Drag to spin" under a canopy or a gun, with a turning arrow; it goes once the player has turned it
## (opacity .2 s).
func _hint() -> void:
	var a := 1.0
	if _hint_done:
		a = clampf(1.0 - (s.now() - _hint_at) / 0.2, 0.0, 1.0)
		if a <= 0.0:
			return
	var words := str(d.hint)
	var tw := s.text_width(s._rounded, words, 12.0)
	var w := 8.0 + 15.0 + 6.0 + tw + 11.0
	var h := 26.0
	var r := Rect2(SHOW.get_center().x - w / 2.0, SHOW.end.y - 10.0 - h, w, h)
	s.round_rect(r, 13.0, Color(DARK, 0.62 * a))
	# The arrow: most of a circle, its head at the top right.
	var c := r.position + Vector2(8.0 + 7.5, h / 2.0)
	var k := 15.0 / 24.0
	s.ci.draw_arc(c, 8.0 * k, deg_to_rad(-45.0), deg_to_rad(-45.0) + TAU * 0.86, 24, Color(1, 1, 1, a), 3.0 * k, true)
	var head := PackedVector2Array([c + Vector2(6.5, -9.2) * k, c + Vector2(6.5, -4.6) * k, c + Vector2(1.9, -4.6) * k])
	s.ci.draw_polyline(head, Color(1, 1, 1, a), 3.0 * k, true)
	s.text(s._rounded, words, Rect2(r.position.x + 29.0, r.position.y, tw + 4.0, h), 12.0, Color(1, 1, 1, a), HORIZONTAL_ALIGNMENT_LEFT)

## object-fit: cover in `r`.
func _cover(tex: Texture2D, r: Rect2) -> void:
	if tex == null:
		return
	var ts := tex.get_size()
	var k := maxf(r.size.x / ts.x, r.size.y / ts.y)
	var src := Rect2((ts - r.size / k) / 2.0, r.size / k)
	s.ci.draw_texture_rect_region(tex, r, src)

# --- Input ----------------------------------------------------------------------------------------

## The button's place (CSS px on the shop), as tapped (its slant left out: a finger is wider).
func _button_rect() -> Rect2:
	var w := minf(250.0, COLUMN_W - 36.0)
	var right := SIZE.x - BORDER - 18.0
	return Rect2(box.position + Vector2(right - w, SIZE.y - BORDER - 9.0 - 54.0), Vector2(w, 54.0))

## What is under `p`: "x", "button", "show" (the stage, to turn), "sheet", "top" (the bar above the
## dim), "out" (the dim).
func hit(p: Vector2) -> String:
	if p.y < ShopScreen.TOP_H:
		return "top"
	p = ShopScreen.unscale(p, box, _z)
	if Rect2(box.position + X_BOX.position, X_BOX.size).grow(4.0).has_point(p):
		return "x"
	if _button_rect().grow(2.0).has_point(p):
		return "button"
	if Rect2(box.position + SHOW.position, SHOW.size).has_point(p):
		return "show"
	if box.has_point(p):
		return "sheet"
	return "out"

func input(event: InputEvent) -> void:
	if _closing >= 0.0:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = event.position
		if event.pressed:
			_down_at = p
			_last = p
			_last_t = s.now()
			_dragged = false
			_press = hit(p)
			if _press == "show" and _pic.visible and _preview.effect == "":
				_preview.dragging = true
				_preview.velocity = 0.0
		else:
			var was := _press
			_press = ""
			_preview.dragging = false
			if not _dragged:
				var now := hit(p)
				if now == was:
					tap(now, p)
			elif s.now() - _last_t > 0.08:
				_preview.velocity = 0.0
	elif event is InputEventMouseMotion and _press == "show" and _pic.visible and _preview.effect == "":
		var p: Vector2 = event.position
		if not _dragged and p.distance_to(_down_at) > 6.0:
			_dragged = true
			if not _hint_done:
				_hint_done = true
				_hint_at = s.now()
		if _dragged:
			# StageRotation: 0.012 rad per px; a canopy also tips with an up and down drag.
			var now := s.now()
			var delta := (p.x - _last.x) * 0.012
			_preview.angle += delta
			_preview.velocity = clampf(delta / maxf(0.008, now - _last_t), -20.0, 20.0)
			if str(d.kind) == "parachute":
				_preview.tilt = clampf(_preview.tilt + (p.y - _last.y) * 0.012, -0.6, 1.45)
			_last = p
			_last_t = now

## A tap: the X or the dim closes it; the bar above it works as ever (the preview closes first); the
## button does what live's does here (see ShopScreen.sheet_button).
func tap(what: String, p := Vector2.ZERO) -> void:
	# While the server answers, the X and the button can't be pressed (nor anything else here).
	if buying >= 0.0:
		return
	match what:
		"x", "out":
			s.sound.emit("back")
			close()
		"top":
			var under := s.hit(p)
			if under != "":
				close()
				s.tap(under)
		"button":
			if str(d.state) != "owned":
				s.sheet_button(d)
