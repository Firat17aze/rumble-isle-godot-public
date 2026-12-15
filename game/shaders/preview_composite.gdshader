// The Inventory preview's picture over the showcase. Its viewport is HDR (16-bit float: the mobile
// renderer's default target keeps 2 bits of alpha, which turned soft edges into fringes) and holds
// linear colour, premultiplied over a clear (0, 0, 0, 0): un-premultiply, encode sRGB (as the
// canvas expects), premultiply again for the PREMULT_ALPHA blend.
shader_type canvas_item;
render_mode blend_premul_alpha;

uniform float fade = 1.0;   // the picture's opacity (the purchase reveal's punch)

vec3 to_srgb(vec3 c) {
	c = clamp(c, 0.0, 1.0);
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

void fragment() {
	vec4 t = texture(TEXTURE, UV);
	float a = clamp(t.a, 0.0, 1.0);
	vec3 c = a > 0.0 ? t.rgb / a : vec3(0.0);
	COLOR = vec4(to_srgb(c) * a, a) * fade;
}
