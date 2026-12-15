// The weekly prize's tile (styles/ranked-screen.css .rk-prize__stage): its rarity's colour, flat lighter rays
// turning behind the prize (15 of every 30 degrees), a paler disc behind a cut-out, a light line along the top,
// an ink edge, all inside one rounded square.
shader_type canvas_item;

uniform vec2 box = vec2(78.0);      // CSS px
uniform float px_per_css = 2.0;
uniform vec3 rarity = vec3(1.0, 0.54, 0.24);
uniform float radius = 14.0;
uniform float edge = 2.0;
uniform float turn = 0.0;           // turns
uniform float disc = 0.0;           // 1: the pale disc (parachutes)
uniform float rays = 1.0;
uniform float alpha = 1.0;
const vec3 INK = vec3(0.2118, 0.2353, 0.2510);

float rounded(vec2 p, vec2 half_size, float r) {
	vec2 q = abs(p) - half_size + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 p = UV * box - box * 0.5;
	float aa = 0.6 / px_per_css;
	float outer = rounded(p, box * 0.5, radius);
	float inner = rounded(p, box * 0.5 - edge, radius - edge);
	vec3 pale = mix(vec3(1.0), rarity, 0.76);
	// (the rays' middle: 170% of the box from 29% above and 35% left of it)
	vec2 inside = box - 2.0 * edge;
	vec2 q = p - inside * vec2(0.0, 0.06);
	float at = fract((atan(q.x, -q.y) / TAU - turn + 7.5 / 360.0) * 12.0) * 30.0;
	float soft = 0.5 * 360.0 / (TAU * max(length(q), 1.0) * px_per_css);
	float on = smoothstep(-soft, soft, at) * (1.0 - smoothstep(15.0 - soft, 15.0 + soft, at)) + smoothstep(30.0 - soft, 30.0 + soft, at);
	vec3 col = mix(rarity, pale, on * rays);
	float d = length(p - inside * vec2(0.0, 0.06)) - 0.363 * length(inside * vec2(0.5, 0.56));
	col = mix(col, mix(vec3(1.0), rarity, 0.56), disc * (1.0 - smoothstep(-aa, aa, d)));
	// inset 0 2px 0 white .34
	float lower = rounded(p - vec2(0.0, 2.0), box * 0.5 - edge, radius - edge);
	col = mix(col, vec3(1.0), 0.34 * smoothstep(-aa, aa, lower));
	col = mix(col, INK, smoothstep(-aa, aa, inner));
	COLOR = vec4(col, alpha * (1.0 - smoothstep(-aa, aa, outer)));
}
