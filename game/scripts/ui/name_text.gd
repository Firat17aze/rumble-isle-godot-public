# A player's name on one line, plain or in their colours (nameStyle.ts applyNameStyle, skin.css .styled-name:
# a gradient from one end of the letters to the other), shrunk until all of it fits (fitName.ts: half a px at
# a time, never under 10). Drawn at the screen's own pixels, so the letters stay sharp.
class_name NameText
extends Control

const SHADER := "shader_type canvas_item;
uniform vec3 from : source_color;
uniform vec3 to : source_color;
uniform float left;
uniform float width;
varying float x;
void vertex() { x = VERTEX.x; }
void fragment() { COLOR.rgb = mix(from, to, clamp((x - left) / width, 0.0, 1.0)); }"
static var _shader: Shader

var _font: Font
var _text := ""
var _size := 16
var _base := Vector2.ZERO
var _color := Color.BLACK
## How wide the letters are and the type they ended up in (CSS px).
var width := 0.0
var size_px := 16.0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

## `box` in the parent's CSS px (the name sits at its left, or centred), `k` the screen's px per CSS px.
func set_name_text(font: Font, name_: String, box: Rect2, px: float, color: Color, colors: Variant, k: float, centred := false) -> void:
	size_px = px
	while size_px > 10.0 and font.get_string_size(name_, HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(size_px * k))).x / k > box.size.x:
		size_px -= 0.5
	_font = font
	_text = name_
	_size = int(round(size_px * k))
	var w := font.get_string_size(name_, HORIZONTAL_ALIGNMENT_LEFT, -1, _size).x
	width = w / k
	var up := font.get_ascent(_size)
	var down := font.get_descent(_size)
	position = box.position
	scale = Vector2.ONE / k
	_base = Vector2((box.size.x * k - w) / 2.0 if centred else 0.0, (box.size.y * k - (up + down)) / 2.0 + up)
	if colors is Dictionary and colors.has("from"):
		if _shader == null:
			_shader = ShaderBank.make(SHADER)
		if material == null:
			material = ShaderMaterial.new()
			(material as ShaderMaterial).shader = _shader
		var m := material as ShaderMaterial
		m.set_shader_parameter("from", Color(str(colors.from)))
		m.set_shader_parameter("to", Color(str(colors.to)))
		m.set_shader_parameter("left", _base.x)
		m.set_shader_parameter("width", maxf(1.0, w))
		_color = Color.WHITE
	else:
		material = null
		_color = color
	queue_redraw()

func _draw() -> void:
	if _font != null and _text != "":
		draw_string(_font, _base, _text, HORIZONTAL_ALIGNMENT_LEFT, -1, _size, _color)
