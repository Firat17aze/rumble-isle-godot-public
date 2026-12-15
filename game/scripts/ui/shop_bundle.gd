# The bundle's full screen (ui/screens/shop.ts previewBundle, ui/components/bundleShow.ts, styles/shop.css
# .shop-bundle-full), drawn for ShopScreen: its rarity's colour fills the screen and one thing at a time
# takes the stage, its name fading in bottom left and out again: the character standing, their signature
# emote (the whole dance), their elimination effect on a stand-in; round again, over the character's own
# theme. Three slanted marks under the name (the current one fills over its act; a tap jumps there); the
# price on its slanted strip bottom right, the separate value struck above it, SAVE on the strip's
# corner; the bundle's name top left, the X top right.
# The acts and their lengths are the live ones (tools/sim/shop.ts shopBundle). The price pays real money,
# which the port has no store for: it says what live says outside the iOS app.
# Sizes are CSS px at the shop's unit of 136, measured from live (tools/ref/live-shots.mjs SHOP_BUNDLE=1).
class_name ShopBundle
extends RefCounted

const DARK := Color("02265a")
const RED := Color("ef4130")
const GREEN := Color("5cc55a")
const GREEN_SHADE := Color("43a548")
const PLATE := Color("163668")
const PLATE_INK := Color("a6c1d9")
const DOCK_W := 240.0
## bundleShow.ts: a name's fade (s); the picture dims to DIP, never to nothing; the effect is made ready at WARM.
const FADE := 0.25
const DIP := 0.28
const WARM := 0.8
const HERO_VIEW := {"yaw": 0.3, "zoom": 0.74, "focus_y": 1.12, "lift_y": 0.04}
const EFFECT_VIEW := {"yaw": 0.3, "zoom": 0.8, "focus_y": 1.12, "lift_y": 0.0}

var s: ShopScreen
## shopBundle's answer, and the shop's own bundle card (the price, the saving, owned).
var d := {}
var card := {}
var is_open := false
var act := 0
var _z := 1.0
var _opened := -10.0
var _elapsed := 0.0
var _act_at := 0.0
var _leaving := false
var _dipped := false
var _rise_at := -10.0
var _dip_at := -10.0
var _warmed := false
var _from := -1
var _root: Control
var _bg: ColorRect
var _bg_mat: ShaderMaterial
var _preview: CharacterPreview
var _pic: TextureRect
var _pic_mat: ShaderMaterial
var _over: Control
var _press := ""

func _init(screen: ShopScreen) -> void:
	s = screen

func open(layer: Control, bundle: Dictionary) -> void:
	d = s.sim.shop_bundle({"save": s.save})
	if d.is_empty():
		return
	card = bundle
	_build(layer)
	is_open = true
	_opened = s.now()
	_warmed = false
	_dipped = false
	_rise_at = -10.0
	_dip_at = -10.0
	var st: Array = ShopScreen.STAGE.get(str(d.rarity), ShopScreen.STAGE.common)
	var edge := Color(st[1])
	var mid := Color(st[0]) * 0.42 + edge * 0.58
	_bg_mat.set_shader_parameter("stage_mid", Vector3(mid.r, mid.g, mid.b))
	_bg_mat.set_shader_parameter("stage_edge", Vector3(edge.r, edge.g, edge.b))
	_preview.reset_turn()
	_preview.view = HERO_VIEW
	_preview.show_character(str(d.hero))
	layout()
	act = -1
	_enter(0)
	s.sim.bundle_music(str(d.hero))
	_frame(0.0)

func _build(layer: Control) -> void:
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_root)
	_bg = ColorRect.new()
	_bg_mat = ShaderMaterial.new()
	_bg_mat.shader = preload("res://shaders/shop_reveal_bg.gdshader")
	_bg.material = _bg_mat
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_bg)
	_preview = CharacterPreview.new()
	_preview.sim = s.sim
	_root.add_child(_preview)
	_pic = TextureRect.new()
	_pic.texture = _preview.get_texture()
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.stretch_mode = TextureRect.STRETCH_SCALE
	_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pic_mat = ShaderMaterial.new()
	_pic_mat.shader = preload("res://shaders/preview_composite.gdshader")
	_pic.material = _pic_mat
	_root.add_child(_pic)
	_preview.shown = _pic
	_over = Control.new()
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_over.draw.connect(_draw_over)
	_root.add_child(_over)

func layout() -> void:
	if _root == null:
		return
	_z = s.popup_scale()
	_bg.size = s.size
	_pic.size = s.size
	_pic.pivot_offset = s.size / 2.0
	_over.size = s.size / _z
	_over.scale = Vector2.ONE * _z
	_bg_mat.set_shader_parameter("screen", s.size)
	_bg_mat.set_shader_parameter("px_per_css", s.ui_scale)
	var k := minf(s.ui_scale, 2.0)
	_preview.size = Vector2i(maxi(1, roundi(s.size.x * k)), maxi(1, roundi(s.size.y * k)))

func close() -> void:
	if not is_open:
		return
	is_open = false
	s.sim.bundle_music("")
	_preview.dance("")
	_preview.show_effect("")
	_root.queue_free()
	_root = null
	_bg = null
	_preview = null
	_pic = null
	_over = null
	s.sheet_closed()

## enter(): act `value` takes the stage; its name comes in, the picture rises if it changed.
func _enter(value: int) -> void:
	_from = act
	act = value
	_elapsed = 0.0
	_act_at = s.now()
	_leaving = false
	var a: Dictionary = d.acts[act]
	_preview.dance("")
	if act == 2 and str(a.id) != "":
		_preview.view = EFFECT_VIEW
		_preview.show_effect(str(a.id), str(d.standIn))
	else:
		_preview.show_effect("")
		_preview.view = HERO_VIEW
		if act == 1 and str(a.id) != "":
			_preview.dance(str(a.id))
		elif act == 0:
			_preview.react("pleased")
	if _dipped or (_from >= 0 and (_from == 2) != (act == 2)):
		_rise_at = s.now()
	_dip_at = -10.0
	_dipped = false

func process(delta: float) -> void:
	if _root == null:
		return
	_elapsed += minf(0.05, delta)
	var length := float(d.acts[act].seconds)
	if not _warmed and s.now() - _opened >= WARM:
		# warmEffect: the effect's shaders and models ready while the hero still stands.
		_warmed = true
		if act != 2:
			_preview.view = EFFECT_VIEW
			_preview.warm_effect(str(d.acts[2].id), str(d.standIn))
			_preview.view = HERO_VIEW
	if not _leaving and _elapsed >= length - FADE:
		_leaving = true
		if (act == 2) != ((act + 1) % 3 == 2):
			_dipped = true
			_dip_at = s.now()
	if _elapsed >= length:
		var rest := _elapsed - length
		_enter((act + 1) % 3)
		_elapsed = rest
	_frame(delta)

## The picture's dip and rise, its shadow, the words.
func _frame(_delta: float) -> void:
	var now := s.now()
	var a := 1.0
	var k := 1.0
	if _dip_at > 0.0:
		var u := UiScreen.bezier(clampf((now - _dip_at) / FADE, 0.0, 1.0), 0.42, 0.0, 1.0, 1.0)
		a = lerpf(1.0, DIP, u)
		k = lerpf(1.0, 0.97, u)
	elif now - _rise_at < 0.2:
		var u := UiScreen.bezier(clampf((now - _rise_at) / 0.2, 0.0, 1.0), 0.0, 0.0, 0.58, 1.0)
		a = lerpf(DIP, 1.0, u)
		k = lerpf(0.97, 1.0, u)
	if _preview.effect != "" and not _preview.on_effect():
		a = 0.0   # (Its first pictures aren't in: never the hero under the effect's name.)
	_pic.scale = Vector2.ONE * k
	_pic_mat.set_shader_parameter("fade", a)   # (An effect's picture takes it from here: CharacterPreview.)
	var e := _preview.shadow_ellipse()
	var px := minf(s.ui_scale, 2.0)
	var mid := s.size / 2.0
	_bg_mat.set_shader_parameter("shadow_center", mid + (e.get_center() / px - mid) * k)
	_bg_mat.set_shader_parameter("shadow_radii", e.size / 2.0 / px * k)
	_bg_mat.set_shader_parameter("shadow_alpha", a if e.size.x > 0.0 else 0.0)
	_over.queue_redraw()

# --- Drawing --------------------------------------------------------------------------------------

func _edges() -> Dictionary:
	return {
		"left": maxf(18.0, s.safe_left / _z + 10.0),
		"right": maxf(16.0, s.safe_right / _z + 10.0),
		"top": s.safe_top / _z + 12.0,
		"bottom": s.safe_bottom / _z + 12.0,
	}

func _draw_over() -> void:
	if _over == null:
		return
	s.ci = _over
	s.ci_zoom = _z
	s.set_xf(Transform2D.IDENTITY)
	var e := _edges()
	var shade := Color((ShopScreen.STAGE.get(str(d.rarity), ShopScreen.STAGE.common) as Array)[2])
	var title := str(d.title)
	var tw := s.text_width(UiScreen.display_font(), title, 26.0)
	s.text(UiScreen.display_font(), title, Rect2(float(e.left) - 4.0, float(e.top), tw + 8.0, 27.0), 26.0, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 1.5, 1.8, shade)
	_caption(e, shade)
	_marks(e, shade)
	_dock(e)
	s.sheet.x_button_at(_x_box(), _press == "x")
	s.ci_zoom = 1.0
	s.set_xf(Transform2D.IDENTITY)

## The act's ribbon and name: in over 260 ms from 10 px below, away over the last 250 ms, 6 px up.
func _caption(e: Dictionary, shade: Color) -> void:
	var a: Dictionary = d.acts[act]
	var now := s.now()
	var alpha := 1.0
	var dy := 0.0
	if _leaving:
		var u := UiScreen.bezier(clampf((_elapsed - float(a.seconds) + FADE) / FADE, 0.0, 1.0), 0.42, 0.0, 1.0, 1.0)
		alpha = 1.0 - u
		dy = -6.0 * u
	else:
		var u := UiScreen.bezier(clampf((now - _act_at) / 0.26, 0.0, 1.0), 0.2, 0.8, 0.25, 1.0)
		alpha = u
		dy = 10.0 * (1.0 - u)
	var h := s.size.y / _z
	var bottom := h - float(e.bottom) - 30.0 + dy
	var name := str(a.name)
	var room := s.size.x / _z * 0.42
	var px := 36.0
	var nw := s.text_width(UiScreen.display_font(), name, px)
	var lines: Array = [name] if nw <= room else s.sheet._wrap(UiScreen.display_font(), name, px, room)
	var line_h := px * 1.02
	var y := bottom - line_h * lines.size()
	for line in lines:
		var w := s.text_width(UiScreen.display_font(), line, px)
		s.text(UiScreen.display_font(), line, Rect2(float(e.left) - 6.0, y, w + 12.0, line_h), px, Color(1, 1, 1, alpha), HORIZONTAL_ALIGNMENT_CENTER, 1.8, 2.16, Color(shade, alpha))
		y += line_h
	# The ribbon at 12.5 px (ribbon_at draws it at 13).
	var rw: float = s.sheet.ribbon_width(a)
	var k := 12.5 / 13.0
	var top := bottom - line_h * lines.size() - 6.0 - 20.6
	s.base_xf = Transform2D(0.0, Vector2(k, k), 0.0, Vector2(float(e.left), top))
	s.sheet.ribbon_at(Vector2(rw / 2.0, 0.0), a, alpha)
	s.base_xf = Transform2D.IDENTITY
	s.set_xf(Transform2D.IDENTITY)

## Each mark's box, left to right (its width eases over 200 ms when the act changes).
func _mark_boxes(e: Dictionary) -> Array:
	var u := UiScreen.bezier(clampf((s.now() - _act_at) / 0.2, 0.0, 1.0), 0.0, 0.0, 0.58, 1.0)
	var x := float(e.left)
	var out: Array = []
	for i in 3:
		var w := 32.0
		if i == act:
			w = 54.0 if _from < 0 else lerpf(32.0, 54.0, u)
		elif i == _from:
			w = lerpf(54.0, 32.0, u)
		out.append(Rect2(x, s.size.y / _z - float(e.bottom) - 10.0, w, 10.0))
		x += w + 12.0
	return out

func _marks(e: Dictionary, shade: Color) -> void:
	var boxes := _mark_boxes(e)
	var k := tan(deg_to_rad(-14.0))
	var back := shade.lerp(DARK, 0.4)
	for i in 3:
		var r: Rect2 = boxes[i]
		s.set_xf(Transform2D(Vector2(1.0, 0.0), Vector2(k, 1.0), Vector2(-k * r.get_center().y, 0.0)))
		s.round_rect(r, 3.0, DARK)
		var inner := r.grow(-2.0)
		s.round_rect(inner, 1.0, back)
		if i == act:
			var part := clampf(_elapsed / maxf(0.01, float(d.acts[act].seconds)), 0.0, 1.0)
			s.ci.draw_rect(Rect2(inner.position, Vector2(inner.size.x * part, inner.size.y)), Color.WHITE)
	s.set_xf(Transform2D.IDENTITY)

func _button_rect() -> Rect2:
	var e := _edges()
	var w := minf(DOCK_W, s.size.x / _z * 0.4)
	return Rect2(s.size.x / _z - float(e.right) - w, s.size.y / _z - float(e.bottom) - 54.0, w, 54.0)

func _x_box() -> Rect2:
	var e := _edges()
	var side := maxf(44.0 / _z, 40.0)
	return Rect2(s.size.x / _z - float(e.right) - side, float(e.top), side, side)

## The strip, the separate value, the button and SAVE; they slide in from the corner, 40 ms after the
## screen (no button, no strip: the hero is owned but not the rest).
func _dock(e: Dictionary) -> void:
	if card.get("price") == null:
		return
	var owned := bool(card.get("owned", false))
	var size := s.size / _z
	var t := clampf((s.now() - _opened - 0.04) / 0.22, 0.0, 1.0)
	var slide := 140.0 * (1.0 - UiScreen.bezier(t, 0.2, 0.9, 0.25, 1.0))
	var r := _button_rect()
	r.position.x += slide
	var dock_h := (72.0 if owned else 104.0) + s.safe_bottom / _z
	var w := r.size.x + float(e.right) + 60.0
	var x0 := size.x + 36.0 - w + slide
	var lean := dock_h * tan(deg_to_rad(14.0))
	s.ci.draw_colored_polygon(PackedVector2Array([Vector2(x0, size.y), Vector2(x0 + w, size.y), Vector2(x0 + w + lean, size.y - dock_h), Vector2(x0 + lean, size.y - dock_h)]), DARK)
	if card.get("was") != null:
		var sep := str(card.separate)
		var was := str(card.was)
		var sw := s.text_width(s._rounded, sep, 12.0)
		var ww := s.text_width(UiScreen.display_font(), was, 17.0)
		var x := r.get_center().x - (sw + 6.0 + ww) / 2.0
		var y := r.position.y - 5.0 - 17.0
		var ink := Color(1, 1, 1, 0.82)
		s.text(s._rounded, sep, Rect2(x, y + 1.5, sw + 4.0, 17.0), 12.0, ink, HORIZONTAL_ALIGNMENT_LEFT)
		x += sw + 6.0
		s.text(UiScreen.display_font(), was, Rect2(x, y, ww + 4.0, 17.0), 17.0, ink, HORIZONTAL_ALIGNMENT_LEFT)
		# shop-bundle-strike: drawn through from the left, 120 ms in.
		var st := UiScreen.bezier(clampf((s.now() - _opened - 0.12) / 0.22, 0.0, 1.0), 0.2, 0.9, 0.25, 1.0)
		s.ci.draw_rect(Rect2(x - 2.0, y + 8.5, (ww + 4.0) * st, 2.0), RED)
	_button(r, owned)
	if card.get("save") != null and not owned:
		_save(Vector2(r.position.x - 14.0, r.position.y - 22.0 - 44.0), Words.upper(str(card.save)))

func _button(r: Rect2, owned: bool) -> void:
	var pressed := _press == "button" and not owned
	var c := r.get_center()
	var k := tan(deg_to_rad(-14.0))
	s.set_xf(Transform2D(Vector2(1.0, 0.0), Vector2(k, 1.0), Vector2(-k * c.y, 0.0)))
	s.round_rect(r, 8.0, DARK)
	var inner := r.grow(-3.0)
	if owned:
		s.round_rect(inner, 5.0, PLATE)
	else:
		s.round_rect(inner, 5.0, GREEN_SHADE)
		s.round_rect(Rect2(inner.position, inner.size - Vector2(0.0, 2.0 if pressed else 6.0)), 5.0, GREEN)
		# shop-sheet-shine, as the preview's button.
		var sht := s.now() - _opened - 1.1
		var u := fmod(maxf(0.0, sht), 3.8) / 3.8
		if sht >= 0.0 and u >= 0.78:
			var m := UiScreen.ease_in_out((u - 0.78) / 0.22) * 380.0
			var band := Rect2(inner.position.x - 70.0 + m, inner.position.y, 44.0, inner.size.y).intersection(inner)
			if band.size.x > 0.0:
				s.ci.draw_rect(band, Color(1, 1, 1, 0.38))
	s.set_xf(Transform2D.IDENTITY)
	var words := str(card.price)
	if owned:
		var ow := s.text_width(s._rounded, words, 16.0)
		var x := c.x - (16.0 + 7.0 + ow) / 2.0
		s.sheet._check(Rect2(x, c.y - 8.0, 16.0, 16.0), Color("8fe388"))
		s.text(s._rounded, words, Rect2(x + 23.0, c.y - 10.0, ow + 4.0, 20.0), 16.0, PLATE_INK, HORIZONTAL_ALIGNMENT_LEFT)
		return
	var fy := c.y - 2.0 + (2.0 if pressed else 0.0)
	var aw := s.text_width(UiScreen.display_font(), words, 31.0)
	s.text(UiScreen.display_font(), words, Rect2(c.x - aw / 2.0 - 4.0, fy - 15.5, aw + 8.0, 31.0), 31.0, Color.WHITE)

## "SAVE 23%": the red sticker on the strip's corner, tilted -6 degrees.
func _save(at: Vector2, words: String) -> void:
	var tw := s.text_width(UiScreen.display_font(), words, 15.0)
	var box := Rect2(at, Vector2(tw + 25.0, 29.0))
	var c := box.get_center()
	s.set_xf(Transform2D(deg_to_rad(-6.0), c) * Transform2D(0.0, -c))
	s.round_rect(Rect2(box.position + Vector2(0, 3), box.size), 6.0, DARK)
	s.round_rect(box, 6.0, DARK)
	s.round_rect(box.grow(-2.5), 3.5, RED)
	s.text(UiScreen.display_font(), words, Rect2(box.position.x, box.position.y + 6.0, box.size.x, 16.0), 15.0, Color.WHITE)
	s.set_xf(Transform2D.IDENTITY)

# --- Input ----------------------------------------------------------------------------------------

func hit(p: Vector2) -> String:
	p /= _z
	if _x_box().grow(4.0).has_point(p):
		return "x"
	if card.get("price") != null and _button_rect().grow(2.0).has_point(p):
		return "button"
	var e := _edges()
	var boxes := _mark_boxes(e)
	for i in 3:
		# (44 px tall, edge to edge with the next.)
		if (boxes[i] as Rect2).grow_individual(6.0, 19.0, 6.0, 19.0).has_point(p):
			return "act:%d" % i
	return ""

func input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if event.pressed:
		_press = hit(event.position)
		return
	var was := _press
	_press = ""
	if was != "" and hit(event.position) == was:
		tap(was)

func tap(what: String) -> void:
	if what == "x":
		s.sound.emit("back")
		close()
	elif what == "button":
		if not bool(card.get("owned", false)):
			s.sound.emit("tap")
			s.bundle_button(card)
	elif what.begins_with("act:"):
		s.sound.emit("tap")
		_enter(int(what.substr(4)))
