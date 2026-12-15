// A picture's shape in one flat colour (CSS filter drop-shadow, or brightness(0) invert(1)): the draw
// call's modulate colour where the texture is solid.
shader_type canvas_item;

varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	COLOR = vec4(tint.rgb, tint.a * texture(TEXTURE, UV).a);
}
