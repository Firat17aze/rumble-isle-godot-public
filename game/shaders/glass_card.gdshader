// A see-through card over a blurred picture (CSS backdrop-filter: blur + a nearly solid fill), rounded.
shader_type canvas_item;

uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform vec2 size_px = vec2(400.0, 239.0);
uniform float radius = 14.0;
uniform float lod = 4.5;
uniform vec4 fill : source_color = vec4(0.008, 0.149, 0.353, 0.84);

void fragment() {
	vec2 p = UV * size_px - size_px * 0.5;
	vec2 q = abs(p) - size_px * 0.5 + radius;
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
	vec3 back = textureLod(screen, SCREEN_UV, lod).rgb;
	COLOR = vec4(mix(back, fill.rgb, fill.a), 1.0 - smoothstep(-0.5, 0.5, d / max(fwidth(d), 0.0001)));
}
