# The coin pack's offer card (live shop.ts previewCoinPack, styles/shop.css .shop-offer): the tile the
# player tapped, made big. Its name on a navy band with the X; the pile and the amount in an orange
# window (the "extra" on a red band along its foot); the price button in the navy foot. The pile
# lands with a squash and bobs, glints twinkle on it, the amount pops in, the button slides in and a
# shine crosses it now and then. Sizes in CSS px (a phone: the card is 560 x 290 at most).
class_name ShopOffer
extends RefCounted

const DARK := Color("02265a")
const DROP := Color(1.0 / 255.0, 20.0 / 255.0, 50.0 / 255.0, 0.9)
const EDGE := Color("011c45")
const GREEN := [Color("5cc55a"), Color("43a548")]
const SHORT := [Color("f06d22"), Color("b8470d")]
const SHORT_DROP := Color("a33d08")
const PATCH := Color("e2740c")
const RED := Color(239.0 / 255.0, 65.0 / 255.0, 48.0 / 255.0)
const HEAD_H := 42.0
const DOCK_H := 60.0
const BORDER := 3.0
const BUTTON := Vector2(280.0, 50.0)
## shop-offer-in: 0.26 s on the shop's spring; shop-fade: 0.2 s ease-out (the whole modal).
const T_IN := 0.26
const T_FADE := 0.2

var s: ShopScreen
var is_open := false
## The pack (shop_view's coins entry) and what its button does: "buy" or "short".
var pack := {}
var state := "buy"
var short := 0
var short_words := ""
var short_say := ""
var size := Vector2(560.0, 290.0)
var box := Rect2()
var _z := 1.0
var _opened := -10.0
var _land_sound := false
var _press := ""
var _layer: Control
var _dim: Control
var _root: Control
var _scene: ColorRect
var _scene_mat: ShaderMaterial
var _over: Control

func _init(screen: ShopScreen) -> void:
	s = screen

func open(layer: Control, p_pack: Dictionary) -> void:
	pack = p_pack
	# shopBuy's answer short of gems: how many more, and the button's words.
	var r: Dictionary = s.sim.shop_buy({"save": s.save, "kind": "coins", "id": str(pack.offerId), "online": false})
	short = int(r.get("short", 0))
	state = "short" if short > 0 else "buy"
	short_words = str(r.get("button", ""))
	short_say = str(r.get("say", ""))
	if _root == null:
		_build(layer)
	is_open = true
	_opened = s.now()
	_land_sound = false
	_press = ""
	_scene_mat.set_shader_parameter("band_h", 30.0 if pack.get("bonus") != null else 0.0)
	layout()
	_layer.visible = true

func _build(layer: Control) -> void:
	_layer = Control.new()
	_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_layer)
	_dim = Control.new()
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.draw.connect(func() -> void: _dim.draw_rect(Rect2(Vector2.ZERO, _dim.size), Color(2.0 / 255.0, 38.0 / 255.0, 90.0 / 255.0, 0.72)))
	_layer.add_child(_dim)
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.draw.connect(_draw_card)
	_layer.add_child(_root)
	_scene = ColorRect.new()
	_scene_mat = ShaderMaterial.new()
	_scene_mat.shader = preload("res://shaders/shop_offer_scene.gdshader")
	_scene.material = _scene_mat
	_scene.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_scene)
	_over = Control.new()
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_over.draw.connect(_draw_over)
	_root.add_child(_over)

## closePreview: gone at once (the card has no exit of its own).
func close() -> void:
	if not is_open:
		return
	is_open = false
	_layer.queue_free()
	_layer = null
	_root = null
	_dim = null
	_scene = null
	_over = null
	s.sheet_closed()

## .shop-confirm:has(.shop-offer): padding-top shop-top + 2 (44 px on a phone), the card centred in
## the rest; width min(560, the screen less its insets and 60), height min(300, the screen less 100).
func layout() -> void:
	if _root == null:
		return
	_z = s.popup_scale()
	size = Vector2(minf(560.0, (s.size.x - 32.0 - 60.0) / _z), minf(300.0, s.size.y / _z - 100.0))
	var top := 46.0
	box = Rect2(Vector2(roundf((s.size.x - size.x) / 2.0), roundf(top + (s.size.y - top - s.safe_bottom - size.y) / 2.0)), size)
	_layer.size = s.size
	_dim.position = Vector2(0.0, ShopScreen.TOP_H)
	_dim.size = Vector2(s.size.x, s.size.y - ShopScreen.TOP_H)
	_root.position = box.position
	_root.size = size + Vector2(0, 6)
	_root.pivot_offset = size / 2.0
	_scene.position = _scene_rect().position
	_scene.size = _scene_rect().size
	_scene_mat.set_shader_parameter("box_size", _scene.size)
	_scene_mat.set_shader_parameter("px_per_css", s.ui_scale * _z)
	_over.size = size

func _scene_rect() -> Rect2:
	return Rect2(BORDER, BORDER + HEAD_H, size.x - 2.0 * BORDER, size.y - 2.0 * BORDER - HEAD_H - DOCK_H)

func _button_rect() -> Rect2:
	var w := minf(BUTTON.x, (size.x - 2.0 * BORDER - 40.0) * 0.6)
	var dock := Rect2(BORDER, size.y - BORDER - DOCK_H, size.x - 2.0 * BORDER, DOCK_H - 2.0)
	return Rect2(dock.get_center() - Vector2(w, BUTTON.y) / 2.0, Vector2(w, BUTTON.y))

func _x_rect() -> Rect2:
	return Rect2(size.x - BORDER - 5.0 - 36.0, BORDER + 3.0, 36.0, 36.0)

func process(_delta: float) -> void:
	if _root == null:
		return
	var t := s.now() - _opened
	# shop-fade (the modal, card and all) and shop-offer-in (the card, from .84).
	_layer.modulate.a = UiScreen.bezier(clampf(t / T_FADE, 0.0, 1.0), 0.0, 0.0, 0.58, 1.0)
	var k := UiScreen.bezier(clampf(t / T_IN, 0.0, 1.0), 0.34, 1.56, 0.64, 1.0)
	_root.scale = Vector2.ONE * _z * lerpf(0.84, 1.0, k)
	_root.modulate.a = clampf(t / T_IN, 0.0, 1.0)
	_scene_mat.set_shader_parameter("ray_turn", fmod(t, 36.0) / 36.0 * TAU)
	# The pile's sound on its squash: 0.06 s delay + 55% of 0.42 s.
	if not _land_sound and t >= 0.06 + 0.231:
		_land_sound = true
		s.sound.emit("coins-land")
	_over.queue_redraw()

# --- Drawing --------------------------------------------------------------------------------------

## The card: its hard drop (0 6px 0) and the navy box (border and band in one).
func _draw_card() -> void:
	s.ci = _root
	s.set_xf(Transform2D.IDENTITY)
	s.round_rect(Rect2(Vector2(0, 6), size), 14.0, DROP)
	s.round_rect(Rect2(Vector2.ZERO, size), 14.0, DARK)

func _draw_over() -> void:
	s.ci_zoom = _z
	_draw_over_now()
	s.ci_zoom = 1.0

func _draw_over_now() -> void:
	s.ci = _over
	s.set_xf(Transform2D.IDENTITY)
	var t := s.now() - _opened
	# The name on the band (24 px, from 16 px in), the X at its end.
	var name := str(pack.label)
	s.text(UiScreen.display_font(), name, Rect2(BORDER + 16.0, BORDER + 9.0, s.text_width(UiScreen.display_font(), name, 24.0) + 4.0, 24.0), 24.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	s.sheet.x_button_at(_x_rect(), _press == "x")
	var sc := _scene_rect()
	var bonus = pack.get("bonus")
	# The pile: from 3% to the foot less 9% (or less the band), 94:84, centred on 30%.
	var bottom := 36.0 if bonus != null else sc.size.y * 0.09
	var h := sc.size.y - sc.size.y * 0.03 - bottom
	var w := h * 94.0 / 84.0
	var art := Rect2(sc.position.x + sc.size.x * 0.3 - w / 2.0, sc.position.y + sc.size.y * 0.03, w, h)
	_pile(art, t)
	# What the player gets: the coin and the amount, at 56% / 42%, popping in after the pile.
	var amount := str(pack.amount)
	var aw := s.text_width(UiScreen.display_font(), amount, 60.0)
	var gw := 42.0 + 8.0 + aw
	var gc := Vector2(sc.position.x + sc.size.x * 0.56 + gw / 2.0, sc.position.y + sc.size.y * 0.42)
	var pt := clampf((t - 0.2) / 0.34, 0.0, 1.0)
	if pt > 0.0:
		var pk := lerpf(0.6, 1.0, UiScreen.bezier(pt, 0.34, 1.56, 0.64, 1.0))
		var xf := s.base_xf
		s.set_xf(xf * Transform2D(0.0, Vector2(pk, pk), 0.0, gc - gc * pk))
		var gx := gc.x - gw / 2.0
		var ga := clampf(pt / 0.12, 0.0, 1.0)
		s._sprite("coin-icon", Rect2(gx, gc.y - 21.0, 42.0, 42.0))
		s.text(UiScreen.display_font(), amount, Rect2(gx + 50.0, gc.y - 30.0, aw + 4.0, 60.0), 60.0, Color(1, 1, 1, ga), HORIZONTAL_ALIGNMENT_LEFT)
		s.set_xf(xf)
	# "25% extra" on the band (17 px, upper case).
	if bonus != null:
		var words := Words.upper(str(bonus))
		s.text(UiScreen.display_font(), words, Rect2(sc.position.x, sc.end.y - 30.0 + 6.0 - 1.0, sc.size.x, 19.0), 17.0, Color.WHITE)
	_button(t)

## The pile (coinPackArt), its patch of deeper orange beneath, and the glints.
func _pile(art: Rect2, t: float) -> void:
	# The patch: 4% in from each side, 14% high, on the foot; it tightens as the pile lifts.
	var bob := _bob(t)
	var patch := Rect2(art.position.x + art.size.x * 0.04, art.end.y - art.size.y * 0.14, art.size.x * 0.92, art.size.y * 0.14)
	var pc := patch.get_center()
	var pk := Vector2(lerpf(1.0, 0.95, bob), lerpf(1.0, 0.9, bob))
	var xf := s.base_xf
	s.set_xf(xf * Transform2D(0.0, pk, 0.0, pc - pc * pk))
	_ellipse(patch, PATCH)
	s.set_xf(xf)
	# shop-offer-land (0.42 s from 0.06 s; cubic-bezier(.3,0,.4,1) on each stretch): from 46 px up and
	# clear, down by 55% (squashed 1.07 x .9), .97 x 1.04 at 78%, then as it is; then the bob (4 px up
	# and back, 2.8 s from 0.5 s).
	var lt := clampf((t - 0.06) / 0.42, 0.0, 1.0)
	var dy := 0.0
	var a := 1.0
	var sk := Vector2.ONE
	if lt < 0.55:
		var e := UiScreen.bezier(lt / 0.55, 0.3, 0.0, 0.4, 1.0)
		dy = lerpf(-46.0, 0.0, e)
		a = e
		sk = Vector2.ONE.lerp(Vector2(1.07, 0.9), e)
	elif lt < 0.78:
		sk = Vector2(1.07, 0.9).lerp(Vector2(0.97, 1.04), UiScreen.bezier((lt - 0.55) / 0.23, 0.3, 0.0, 0.4, 1.0))
	elif lt < 1.0:
		sk = Vector2(0.97, 1.04).lerp(Vector2.ONE, UiScreen.bezier((lt - 0.78) / 0.22, 0.3, 0.0, 0.4, 1.0))
	dy += -4.0 * bob
	# The smallest pack's drawing grows 1.32 from the ground (both about 50% 96%).
	if int(pack.index) == 0:
		sk *= 1.32
	var o := Vector2(art.get_center().x, art.position.y + art.size.y * 0.96)
	s.set_xf(xf * Transform2D(0.0, sk, 0.0, o - o * sk + Vector2(0.0, dy)))
	var tex: Texture2D = s._tex.get("offer-art-%d" % int(pack.index))
	if tex != null and a > 0.0:
		var pad: float = s._pad.get("offer-art-%d" % int(pack.index), 0.0)
		s.ci.draw_texture_rect(tex, art.grow(pad), false, Color(1, 1, 1, a))
	s.set_xf(xf)
	# The glints: four-pointed stars at (34%, 30%) 20 px, (68%, 44%) 14 px, (52%, 37%) 16 px; each
	# opens and turns 45 degrees over 60-80% of 2.6 s and closes back (from 0.7, 1.5, 2.3 s).
	for g in [[0.34, 0.30, 20.0, 0.7], [0.68, 0.44, 14.0, 1.5], [0.52, 0.37, 16.0, 2.3]]:
		var gt: float = t - float(g[3])
		if gt < 0.0:
			continue
		var u := fmod(gt, 2.6) / 2.6
		if u <= 0.6:
			continue
		var e := UiScreen.ease_in_out((u - 0.6) / 0.2) if u < 0.8 else 1.0 - UiScreen.ease_in_out((u - 0.8) / 0.2)
		var sz: float = g[2]
		if sz * e < 0.5:
			continue
		var c := art.position + Vector2(float(g[0]) * art.size.x + sz / 2.0, float(g[1]) * art.size.y + sz / 2.0)
		var pts := PackedVector2Array()
		var star := [Vector2(0.5, 0), Vector2(0.62, 0.38), Vector2(1, 0.5), Vector2(0.62, 0.62), Vector2(0.5, 1), Vector2(0.38, 0.62), Vector2(0, 0.5), Vector2(0.38, 0.38)]
		for q in star:
			pts.append(c + ((q as Vector2) - Vector2(0.5, 0.5)).rotated(deg_to_rad(45.0) * e) * sz * e)
		s.ci.draw_colored_polygon(pts, Color.WHITE)

## shop-offer-bob / -patch: 0 -> 1 -> 0 over 2.8 s from 0.5 s (ease-in-out each half).
func _bob(t: float) -> float:
	if t < 0.5:
		return 0.0
	var u := fmod(t - 0.5, 2.8) / 2.8
	return UiScreen.ease_in_out(u * 2.0) if u < 0.5 else 1.0 - UiScreen.ease_in_out(u * 2.0 - 1.0)

func _ellipse(r: Rect2, colour: Color) -> void:
	var pts := PackedVector2Array()
	for i in 48:
		var a := TAU * i / 48.0
		pts.append(r.get_center() + Vector2(cos(a) * r.size.x / 2.0, sin(a) * r.size.y / 2.0))
	s.ci.draw_colored_polygon(pts, colour)

## The price button: slanted 14 degrees (its face upright), a 3 px edge, a 6 px lip; it slides in
## (120 px, 0.32 s from 0.14 s) and a pale band crosses it every 3.8 s (from 1.1 s).
func _button(t: float) -> void:
	var r := _button_rect()
	var st := clampf((t - 0.14) / 0.32, 0.0, 1.0)
	r.position.x += 120.0 * (1.0 - UiScreen.bezier(st, 0.2, 0.9, 0.3, 1.15))
	var look: Array = SHORT if state == "short" else GREEN
	var pressed := _press == "button"
	var c := r.get_center()
	var k := tan(deg_to_rad(-14.0))
	var xf := s.base_xf
	s.set_xf(xf * Transform2D(Vector2(1.0, 0.0), Vector2(k, 1.0), Vector2(-k * c.y, 0.0)))
	s.round_rect(r, 8.0, EDGE)
	var inner := r.grow(-3.0)
	var lip := 2.0 if pressed else 6.0
	s.round_rect(inner, 5.0, look[1])
	s.round_rect(Rect2(inner.position, inner.size - Vector2(0.0, lip)), 5.0, look[0])
	var sh := t - 1.1
	if sh >= 0.0:
		var u := fmod(sh, 3.8) / 3.8
		if u >= 0.78:
			var m := UiScreen.ease_in_out((u - 0.78) / 0.22) * 360.0
			var band := Rect2(inner.position.x - 70.0 + m, inner.position.y, 44.0, inner.size.y).intersection(inner)
			if band.size.x > 0.0:
				s.ci.draw_rect(band, Color(1, 1, 1, 0.38))
	s.set_xf(xf)
	# The face: 22.5 px down the button (its 5 px foot padding), gem 30 px, 8 px apart.
	var fy := r.position.y + 22.5 + (2.0 if pressed else 0.0)
	if state == "short":
		var words := short_words
		var aw := s.text_width(UiScreen.display_font(), words, 22.0)
		var fw := aw + 8.0 + 30.0
		var fx := c.x - fw / 2.0
		s.text(UiScreen.display_font(), words, Rect2(fx - 2.0, fy - 13.0, aw + 4.0, 26.0), 22.0, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 0.0, 2.0, SHORT_DROP)
		s._sprite("gem-icon", Rect2(fx + aw + 8.0, fy - 15.0, 30.0, 30.0))
	else:
		var amount := str(int(pack.priceGems))
		var aw := s.text_width(UiScreen.display_font(), amount, 30.0)
		var fw := 30.0 + 8.0 + aw
		var fx := c.x - fw / 2.0
		s._sprite("gem-icon", Rect2(fx, fy - 15.0, 30.0, 30.0))
		s.text(UiScreen.display_font(), amount, Rect2(fx + 38.0, fy - 15.0, aw + 4.0, 30.0), 30.0, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)

# --- Input ----------------------------------------------------------------------------------------

## What is under `p` (screen CSS px): "x", "button", "card", "top" (the bar), "out" (the dim).
func hit(p: Vector2) -> String:
	if p.y < ShopScreen.TOP_H:
		return "top"
	var q := ShopScreen.unscale(p, box, _z) - box.position
	if _x_rect().grow(4.0).has_point(q):
		return "x"
	var b := _button_rect()
	if b.grow(2.0).has_point(q):
		return "button"
	if Rect2(Vector2.ZERO, size).has_point(q):
		return "card"
	return "out"

func input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = event.position
		if event.pressed:
			_press = hit(p)
		else:
			var was := _press
			_press = ""
			if hit(p) == was:
				tap(was, p)

## The X and the dim close it; the bar above works as ever (the card closes first); the button buys
## or, short of gems, goes to the gem packs (ShopScreen.offer_button).
func tap(what: String, p := Vector2.ZERO) -> void:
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
			s.offer_button()
