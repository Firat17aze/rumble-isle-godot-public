// A shop card's 3D over its window (shopTurntables draw + styles/shop.css .shop-card__live): the
// stage's HDR viewport holds linear colour premultiplied over a clear (0, 0, 0, 0): un-premultiply,
// encode sRGB, premultiply again. On item cards the picture fades in over its top 10 px and out
// over its bottom 12 px (mask-image: linear-gradient(transparent, #000 10px, #000 100% - 12px,
// transparent)): fade_top and fade_bottom in CSS px, box_h the picture's height.
shader_type canvas_item;
render_mode blend_premul_alpha;

uniform float fade_top = 0.0;
uniform float fade_bottom = 0.0;
uniform float box_h = 150.0;

vec3 to_srgb(vec3 c) {
	c = clamp(c, 0.0, 1.0);
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}


// The rect's modulate (the shop card's pop-in fades it): COLOR set below would drop it.
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec4 t = texture(TEXTURE, UV);
	float a = clamp(t.a, 0.0, 1.0);
	vec3 c = a > 0.0 ? t.rgb / a : vec3(0.0);
	float y = UV.y * box_h;
	float m = 1.0;
	if (fade_top > 0.0) m *= clamp(y / fade_top, 0.0, 1.0);
	if (fade_bottom > 0.0) m *= clamp((box_h - y) / fade_bottom, 0.0, 1.0);
	a *= m;
	COLOR = vec4(to_srgb(c) * a, a) * tint.a;
}
