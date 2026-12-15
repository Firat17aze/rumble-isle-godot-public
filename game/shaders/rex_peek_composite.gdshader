// Peeking Rex back & front SubViewport composite over WhatsNewScreen (live rexPeekScene.ts).
// SubViewports are HDR (16-bit float) linear premultiplied over clear (0, 0, 0, 0): un-premultiply,
// encode sRGB, and optionally composite live's flat hard-edged contact shadow below the card ledge.
shader_type canvas_item;
render_mode blend_premul_alpha;

uniform float fade = 1.0;
uniform bool shadow_enabled = false;
uniform vec2 shadow_uv_offset = vec2(0.0);
uniform float ledge_v = 0.053333;
uniform vec4 shadow_color = vec4(0.070588, 0.117647, 0.164706, 0.22); // rgba(18, 30, 42, .22)

varying float v_mod_a;

void vertex() {
	v_mod_a = COLOR.a;
}

vec3 to_srgb(vec3 c) {
	c = clamp(c, 0.0, 1.0);
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

void fragment() {
	vec4 t = texture(TEXTURE, UV);
	float a = clamp(t.a, 0.0, 1.0);
	vec3 fg = a > 1e-5 ? to_srgb(t.rgb / a) : vec3(0.0);
	vec3 out_rgb = fg * a;
	float out_a = a;
	if (shadow_enabled && UV.y >= ledge_v) {
		vec2 suv = UV - shadow_uv_offset;
		if (suv.x >= 0.0 && suv.x <= 1.0 && suv.y >= 0.0 && suv.y <= 1.0) {
			float sa = clamp(texture(TEXTURE, suv).a, 0.0, 1.0);
			float sh_a = shadow_color.a * sa;
			// Finger pixels OVER flat contact shadow (canvas destination-over).
			out_rgb += shadow_color.rgb * sh_a * (1.0 - a);
			out_a = a + sh_a * (1.0 - a);
		}
	}
	COLOR = vec4(out_rgb, out_a) * (fade * v_mod_a);
}
