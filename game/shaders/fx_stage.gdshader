// An effect stage's picture (fx_stage.gd) over the page: it already holds display colours, premultiplied.
// On shop cards it fades in over its top 10 px and out over its bottom 12 px (shop_stage_composite).
shader_type canvas_item;
render_mode blend_premul_alpha;

uniform float fade_top = 0.0;
uniform float fade_bottom = 0.0;
uniform float box_h = 150.0;
uniform float fade = 1.0;


// The rect's modulate (the shop card's pop-in fades it): COLOR set below would drop it.
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec4 t = clamp(texture(TEXTURE, UV), 0.0, 1.0);
	float y = UV.y * box_h;
	float m = fade;
	if (fade_top > 0.0) m *= clamp(y / fade_top, 0.0, 1.0);
	if (fade_bottom > 0.0) m *= clamp((box_h - y) / fade_bottom, 0.0, 1.0);
	COLOR = t * m * tint.a;
}
