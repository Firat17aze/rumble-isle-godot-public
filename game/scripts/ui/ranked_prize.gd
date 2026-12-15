# The weekly #1 prize, full screen (live ui/components/prizePreview.ts, styles/ranked-screen.css .rk-pv): the item
# live in 3D on its rarity's colour; a dance is danced by the player's own character, an elimination effect plays
# again and again, a parachute turns with a drag. Only what it is and its name, and the X.
class_name RankedPrize
extends Control

signal closed

const INK := Color("1e2b45")

var s: UiScreen
var sim: SimBridge
## ranked.ts prizeItem: {type, id, name, color, kind}.
var prize := {}
var character := "rex"
var _bg: ColorRect
var _mat: ShaderMaterial
var _preview: CharacterPreview
var _pic: TextureRect
var _over: Control
var _t := 0.0
var _press := ""
var _last := Vector2.ZERO
var _last_ms := 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg = ColorRect.new()
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://shaders/ranked_prize_bg.gdshader")
	var c := Color(str(prize.color))
	_mat.set_shader_parameter("rarity", Vector3(c.r, c.g, c.b))
	_bg.material = _mat
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	_preview = CharacterPreview.new()
	_preview.sim = sim
	add_child(_preview)
	_pic = TextureRect.new()
	_pic.texture = _preview.get_texture()
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.stretch_mode = TextureRect.STRETCH_SCALE
	_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pic.material = ShaderMaterial.new()
	(_pic.material as ShaderMaterial).shader = preload("res://shaders/preview_composite.gdshader")
	add_child(_pic)
	_preview.shown = _pic
	_over = Control.new()
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_over.draw.connect(_draw_over)
	add_child(_over)
	layout()
	_preview.show_character(character)
	match str(prize.type):
		"emote":
			_preview.view = {"yaw": 0.3, "zoom": 0.9, "focus_y": 1.12, "lift_y": 0.04}
			_preview.dance(str(prize.id) + "|loop")
		"elimination-effect":
			_preview.view = {"yaw": 0.3, "zoom": 1.25, "focus_y": 1.25, "lift_y": 0.05}
			_preview.gun = "ranger"
			_preview.show_effect(str(prize.id))
		"parachute":
			_preview.view = {"yaw": 0.9, "zoom": 0.62, "focus_y": 1.15, "lift_y": 0.0}
			_preview.show_parachute(str(prize.id))

func layout() -> void:
	if _bg == null:
		return
	size = s.size
	for n in [_bg, _pic, _over]:
		n.size = size
	_mat.set_shader_parameter("screen", size)
	_mat.set_shader_parameter("px_per_css", s.ui_scale)
	var k := minf(s.ui_scale, 2.0)
	_preview.size = Vector2i(maxi(2, roundi(size.x * k)), maxi(2, roundi(size.y * k)))
	_over.queue_redraw()

func _still() -> bool:
	return bool(GameSettings.get_value("reducedMotion"))

func _process(delta: float) -> void:
	_t += minf(delta, 0.05)
	var a := 1.0 if _still() else UiScreen.bezier(clampf(_t / 0.24, 0.0, 1.0), 0.22, 1.0, 0.36, 1.0)
	_mat.set_shader_parameter("alpha", a)
	_mat.set_shader_parameter("turn", 0.0 if _still() else fmod(_t / 60.0, 1.0))
	(_pic.material as ShaderMaterial).set_shader_parameter("fade", a)
	var e := _preview.shadow_ellipse()
	var k := minf(s.ui_scale, 2.0)
	_mat.set_shader_parameter("shadow_center", e.get_center() / k)
	_mat.set_shader_parameter("shadow_radii", e.size / 2.0 / k)
	_mat.set_shader_parameter("shadow_alpha", 1.0 if e.size.x > 0.0 else 0.0)
	if _t < 0.7:
		_over.queue_redraw()

func _x_box() -> Rect2:
	return Rect2(size.x - maxf(16.0, s.safe_right) - 44.0, maxf(10.0, s.safe_top), 44.0, 44.0)

func _draw_over() -> void:
	var was := s.ci
	s.ci = _over
	var a := 1.0 if _still() else UiScreen.bezier(clampf(_t / 0.24, 0.0, 1.0), 0.22, 1.0, 0.36, 1.0)
	var x := _x_box()
	var m := x.get_center()
	var k := 0.94 if _press == "x" else 1.0
	s.set_xf(Transform2D(0.0, Vector2(k, k), 0.0, m * (1.0 - k)))
	s.round_rect(x, 12.0, Color(INK, a))
	s.round_rect(x.grow(-2.0), 10.0, Color(1, 1, 1, a))
	for turn in [PI / 4.0, -PI / 4.0]:
		s.set_xf(Transform2D(turn, Vector2(k, k), 0.0, m))
		s.round_rect(Rect2(-10.0, -1.75, 20.0, 3.5), 2.0, Color(INK, a))
	# Its kind on ink and its name, rising in .12 s after.
	var u := 1.0 if _still() else UiScreen.bezier(clampf((_t - 0.12) / 0.4, 0.0, 1.0), 0.22, 1.0, 0.36, 1.0)
	var px := clampf(8.0 * minf(size.x, size.y) / 100.0, 26.0, 40.0)
	var left := maxf(16.0, s.safe_left)
	var foot := size.y - maxf(14.0, s.safe_bottom)
	s.set_xf(Transform2D(0.0, Vector2(0.0, 16.0 * (1.0 - u))))
	var font := UiScreen.display_font()
	var wide := minf(0.46 * size.x, 420.0)
	var lines := s.wrap_text(font, str(prize.name), px, wide)
	var y := foot - lines.size() * px * 1.02
	if str(prize.kind) != "":
		var word := Words.upper(str(prize.kind))
		var w := s.text_width(font, word, 13.0) + 20.0
		var badge := Rect2(left, y - 3.0 - 19.5, w, 19.5)
		s.round_rect(badge, 9.0, Color(INK, u))
		s.text(font, word, Rect2(badge.position.x, badge.position.y + 1.0, w, 15.5), 13.0, Color(1, 1, 1, u))
	for line in lines:
		s.text(font, line, Rect2(left, y, wide + 20.0, px * 1.02), px, Color(1, 1, 1, u), HORIZONTAL_ALIGNMENT_LEFT, 2.0, 2.0, Color(INK, u))
		y += px * 1.02
	s.set_xf(Transform2D.IDENTITY)
	s.ci = was

## A finger (the screen hands every one on while this is up).
func press(p: Vector2, down: bool) -> void:
	if down:
		_press = "x" if _x_box().grow(4.0).has_point(p) else "stage"
		_last = p
		_last_ms = Time.get_ticks_msec()
		if _press == "stage" and str(prize.type) == "parachute":
			_preview.dragging = true
			_preview.velocity = 0.0
	else:
		var was := _press
		_press = ""
		_preview.dragging = false
		if Time.get_ticks_msec() - _last_ms > 80:
			_preview.velocity = 0.0
		if was == "x" and _x_box().grow(4.0).has_point(p):
			closed.emit()
	_over.queue_redraw()

func drag(p: Vector2) -> void:
	if _press != "stage" or str(prize.type) != "parachute":
		return
	var now := Time.get_ticks_msec()
	var d := (p.x - _last.x) * 0.012
	_preview.angle += d
	_preview.velocity = clampf(d / maxf(0.008, (now - _last_ms) / 1000.0), -20.0, 20.0)
	_preview.tilt = clampf(_preview.tilt + (p.y - _last.y) * 0.012, -0.6, 1.45)
	_last = p
	_last_ms = now
