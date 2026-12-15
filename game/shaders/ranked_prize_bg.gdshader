// Behind the weekly prize, full screen (.rk-pv): its rarity's colour lit from the middle
// (circle at 50% 46%, 42% rarity in #fff6d8, the rarity at 70% of the farthest corner), white rays turning
// once a minute (9 of every 22 degrees at 18%, fading out 42.5% of the longer side away), the contact shadow.
shader_type canvas_item;

uniform vec2 screen = vec2(844.0, 390.0);   // CSS px
uniform float px_per_css = 2.0;
uniform vec3 rarity = vec3(1.0, 0.54, 0.24);
uniform float turn = 0.0;                   // turns
uniform float alpha = 1.0;
uniform vec2 shadow_center = vec2(-1000.0);
uniform vec2 shadow_radii = vec2(1.0);
uniform float shadow_alpha = 0.0;

void fragment() {
	vec2 p = UV * screen;
	vec2 c = vec2(0.5, 0.46) * screen;
	float far = length(max(c, screen - c));
	vec3 col = mix(mix(vec3(1.0, 0.9647, 0.8471), rarity, 0.42), rarity, clamp(length(p - c) / far / 0.7, 0.0, 1.0));
	vec2 q = p - c;
	float reach = 0.425 * max(screen.x, screen.y);
	// (repeating-conic-gradient: 9 of every 22 degrees from the top, cut off where the turn closes)
	float a = fract(atan(q.x, -q.y) / TAU - turn) * 360.0;
	float at = mod(a, 22.0);
	float soft = 0.5 * 360.0 / (TAU * max(length(q), 1.0) * px_per_css);
	float on = smoothstep(-soft, soft, at) * (1.0 - smoothstep(9.0 - soft, 9.0 + soft, at)) + smoothstep(22.0 - soft, 22.0 + soft, at);
	on *= 1.0 - clamp((length(q) / reach - 0.16) / (0.998 - 0.16), 0.0, 1.0);
	col = mix(col, vec3(1.0), 0.18 * on);
	float sr = length((p - shadow_center) / shadow_radii);
	float sa = sr < 0.6 ? mix(0.85, 0.35, sr / 0.6) : mix(0.35, 0.0, clamp((sr - 0.6) / 0.4, 0.0, 1.0));
	col = mix(col, vec3(0.004, 0.002, 0.008), sa * 0.55 * shadow_alpha);
	COLOR = vec4(col, alpha);
}
