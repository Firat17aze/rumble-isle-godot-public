# The first screen of a new player: "Choose your name" (live ui/screens/handle.ts HandleScreen, tutorial.css)
# over the beach with nobody on it (LobbyView title). The words, the checks and the claim are the live code's
# (tools/sim/firstLaunch.ts). The sign-in choices before it (WelcomeScreen) come with the owner's sign-in.
class_name NameScreen
extends UiScreen

## The name is this player's.
signal claimed(handle: String)
signal asked(value: String)

const DARK := Color("02265a")
const YELLOW := Color("ffd21f")
const PAPER := Color("363c40")
const ORANGE := Color("d9622b")
const GREEN := Color("5cc416")
const LIP := Color("2f7a08")
const LEFT := HORIZONTAL_ALIGNMENT_LEFT

var sim: SimBridge
var words := {}
## Dev (--keyboard=N): the screen laid out as with a keyboard N CSS px tall.
var test_keyboard := 0.0
var _bold: FontFile
var _medium: FontFile
var _glass: ColorRect
var _face: Control
var _field: LineEdit
var _message := ""
var _error := false
var _valid := false
var _claiming := false
var _down := false
var _card := Rect2()
var _submit := Rect2()
var _input_box := Rect2()
var _kb := 0.0

func _ready() -> void:
	_bold = load("res://ui/mplus-rounded-1c-700-latin.woff2")
	_medium = load("res://ui/mplus-rounded-1c-500-latin.woff2")
	_glass = ColorRect.new()
	_glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/glass_card.gdshader")
	_glass.material = m
	add_child(_glass)
	_face = Control.new()
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face.draw.connect(_draw_face)
	add_child(_face)
	_field = LineEdit.new()
	_field.max_length = 16
	_field.context_menu_enabled = false
	_field.flat = true
	_field.keep_editing_on_text_submit = true
	_field.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_field.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for c in ["font_color", "caret_color", "font_selected_color", "selection_color", "font_placeholder_color"]:
		_field.add_theme_color_override(c, Color.TRANSPARENT)
	_field.text = str(words.get("value", ""))
	_field.text_changed.connect(func(_t: String) -> void: _check())
	_field.text_submitted.connect(func(_t: String) -> void: submit())
	_face.add_child(_field)
	_check()
	super._ready()
	layout()

## renderValidation: what the live rules say about the name so far.
func _check(say := "", error := false) -> void:
	var v := sim.name_check(_field.text)
	_valid = bool(v.get("valid", false))
	_message = say if say != "" else str(v.get("message", ""))
	_error = error
	_face.queue_redraw()

func type(value: String) -> void:
	_field.text = value
	_field.caret_column = value.length()
	_check()

func submit() -> void:
	if _claiming or not _valid:
		return
	_claiming = true
	_field.editable = false
	_check(str(words.checkingName))
	asked.emit(_field.text)

## The claim's answer (accountTake().claim).
func answer(reply: Dictionary) -> void:
	if not _claiming:
		return
	_claiming = false
	_field.editable = true
	if reply.get("ok", false):
		claimed.emit(str(reply.handle))
		return
	_check(str(reply.get("say", "")), true)
	_field.grab_focus()

func _process(_delta: float) -> void:
	var kb := float(DisplayServer.virtual_keyboard_get_height()) / ui_scale if OS.has_feature("mobile") else 0.0
	kb = maxf(kb, test_keyboard)
	if kb != _kb:
		_kb = kb
		layout()
	if _field.has_focus():
		_face.queue_redraw()

func layout() -> void:
	if _face == null:
		return
	_face.size = size
	var typing := _kb > 100.0
	var small := size.x <= 700.0
	var left := 20.0 + safe_left
	var right := size.x - 20.0 - safe_right
	var room := right - left
	if typing:
		var w := minf(760.0, room)
		var h := 10.0 + 48.0 + 4.0 + 18.0 + 10.0 + 4.0
		_card = Rect2(left + (room - w) / 2.0, 8.0 + maxf(0.0, size.y - _kb - 16.0 - h) / 2.0, w, h)
	else:
		var w := minf(400.0, room)
		var h := 34.0 + (8.0 + 13.0 * 1.35 + 10.0 if small else 10.0 + 14.0 * 1.35 + 12.0) + 52.0 + 8.0 + 18.0 + 8.0 + 52.0 + 4.0 + 8.0 + (12.0 if small else 14.0)
		var top := maxf(16.0, safe_top)
		var bottom := size.y - maxf(16.0, safe_bottom)
		_card = Rect2(left + (room - w) / 2.0, top + (bottom - top - h) / 2.0, w, h)
	_glass.position = _card.position
	_glass.size = _card.size
	(_glass.material as ShaderMaterial).set_shader_parameter("size_px", _card.size)
	_glass.color = Color.WHITE
	queue_redraw()
	_face.queue_redraw()

func _draw() -> void:
	# The beach, a little darker toward the bottom (the sign-in screens' shade).
	var navy := Color(DARK, 1.0)
	var stops := [[0.0, 0.0], [0.5, 0.0], [0.74, 0.28], [1.0, 0.62]]
	for i in 3:
		var y0: float = stops[i][0] * size.y
		var y1: float = stops[i + 1][0] * size.y
		var c0 := Color(navy, stops[i][1])
		var c1 := Color(navy, stops[i + 1][1])
		draw_polygon(PackedVector2Array([Vector2(0, y0), Vector2(size.x, y0), Vector2(size.x, y1), Vector2(0, y1)]), PackedColorArray([c0, c0, c1, c1]))

func _draw_face() -> void:
	ci = _face
	set_xf(Transform2D.IDENTITY)
	var typing := _kb > 100.0
	var small := size.x <= 700.0
	var pad := 14.0 if typing or not small else 12.0
	var title := Words.upper(str(words.title))
	var title_px := (16.0 if small else 18.0) if typing else (18.0 if small else 20.0)
	var tab_w := text_width(display_font(), title, title_px) + 38.0
	var tab := Rect2(_card.position + (Vector2(pad, 17.0) if typing else Vector2(pad - 6.0, 8.0)), Vector2(tab_w, 34.0))
	_tab(tab)
	text(display_font(), title, Rect2(tab.position + Vector2(12.0, 0.0), tab.size), title_px, Color.WHITE, LEFT)
	var x := _card.position.x + pad
	var w := _card.size.x - pad * 2.0
	var y := _card.position.y + 10.0
	var field_h := 52.0
	if typing:
		x = tab.end.x + 14.0
		w = _card.end.x - pad - x
		_input_box = Rect2(x, y, w - 122.0, field_h)
		_submit = Rect2(x + w - 112.0, y, 112.0, 48.0)
	else:
		var detail_px := 13.0 if small else 14.0
		y = tab.end.y + (8.0 if small else 10.0)
		text(_medium, str(words.detail), Rect2(x, y, w, detail_px * 1.35), detail_px, Color(1, 1, 1, 0.9), LEFT)
		y += detail_px * 1.35 + (10.0 if small else 12.0)
		_input_box = Rect2(x, y, w, field_h)
		_submit = Rect2(x, y + field_h + 8.0 + 18.0 + 8.0, w, 52.0)
	if _field.has_focus():
		_ring(_input_box.grow(5.0), 13.0)
	round_rect(_input_box, 8.0, Color.WHITE)
	var at := _input_box.position.x + 12.0
	text(_bold, "@", Rect2(at, _input_box.position.y, 30.0, field_h), 20.0, ORANGE, LEFT)
	at += text_width(_bold, "@", 20.0) + 4.0
	var typed := _field.text
	var ink := Color(PAPER, 0.6) if _claiming else PAPER
	if typed == "":
		text(_medium, str(words.placeholder), Rect2(at, _input_box.position.y, w, field_h), 20.0, Color("9aa3a8"), LEFT)
	else:
		text(_bold, typed, Rect2(at, _input_box.position.y, w, field_h), 20.0, ink, LEFT)
	if _field.has_focus() and Time.get_ticks_msec() % 1060 < 530:
		var cx := at + text_width(_bold, typed.left(_field.caret_column), 20.0)
		ci.draw_rect(Rect2(cx, _input_box.position.y + 14.0, 1.5, 24.0), PAPER)
	_field.position = _input_box.position
	_field.size = _input_box.size
	var note := Rect2(x, _input_box.end.y + 4.0 if typing else _input_box.end.y + 8.0, w, 18.0)
	text(_bold, _message, note, 13.0, YELLOW if _error else Color(1, 1, 1, 0.9), LEFT)
	var label := str(words.checking) if _claiming else str(words.go)
	var px := 21.0 if typing else 24.0
	if _claiming or not _valid:
		round_rect(_submit, 8.0, Color(1, 1, 1, 0.18))
		text(display_font(), label, _submit, px, Color(1, 1, 1, 0.55))
	else:
		var b := _submit
		if _down:
			b.position.y += 3.0
		round_rect(Rect2(b.position + Vector2(0, 1.0 if _down else 4.0), b.size), 8.0, LIP)
		round_rect(b, 8.0, GREEN)
		text(display_font(), label, b, px, Color.WHITE)

## The shop's section tab: flat navy, its right end slanted.
func _tab(r: Rect2) -> void:
	var pts := PackedVector2Array()
	for c in [[r.position + Vector2(6, 6), PI], [Vector2(r.position.x + 6.0, r.end.y - 6.0), PI / 2.0]]:
		var arc := PackedVector2Array()
		for i in 7:
			var t: float = float(c[1]) + PI / 2.0 * i / 6.0
			arc.append((c[0] as Vector2) + Vector2(cos(t), sin(t)) * 6.0)
		if float(c[1]) == PI:
			pts.append_array(arc)
			pts.append(Vector2(r.end.x, r.position.y))
			pts.append(Vector2(r.end.x - 12.0, r.end.y))
		else:
			pts.append_array(arc)
	ci.draw_colored_polygon(pts, DARK)
	var edge := pts.duplicate()
	edge.append(pts[0])
	ci.draw_polyline(edge, DARK, 1.0 / ui_scale, true)

var _ring_box: StyleBoxFlat
func _ring(r: Rect2, radius: float) -> void:
	if _ring_box == null:
		_ring_box = StyleBoxFlat.new()
		_ring_box.draw_center = false
		_ring_box.border_color = YELLOW
		_ring_box.set_border_width_all(3)
		_ring_box.set_corner_radius_all(int(radius))
		_ring_box.anti_aliasing_size = 1.0 / ui_scale
	ci.draw_style_box(_ring_box, r)

func _gui_input(event: InputEvent) -> void:
	accept_event()
	if not (event is InputEventMouseButton) or event.button_index != MOUSE_BUTTON_LEFT:
		return
	var on := _submit.has_point(event.position)
	if event.pressed:
		_down = on
		if not on:
			_field.release_focus()
	else:
		if _down and on:
			submit()
		_down = false
	_face.queue_redraw()
