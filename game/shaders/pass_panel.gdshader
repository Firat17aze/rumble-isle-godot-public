// A battle pass box (battle-pass.css .bp-card, .bp-offer, .bp-show): a rounded box with a hard
// border and a hard drop below it, a radial gradient inside, light rays turning over it (a repeating
// conic gradient under a radial mask), and a claimed card's white veil. All lengths in CSS px,
// positions from the padding box's corner (inside the border), as CSS paints them.
shader_type canvas_item;

uniform vec2 size = vec2(89.5, 109.0);   // the rect, drop included
uniform float px = 2.0;                  // screen px per CSS px
uniform float border = 2.0;
uniform float radius = 12.0;
uniform float drop = 3.0;
uniform vec4 edge = vec4(0.0588, 0.1294, 0.251, 1.0);
uniform vec3 inner = vec3(1.0);
uniform vec3 outer = vec3(0.5);
uniform vec2 center = vec2(42.75, 40.8);
uniform float reach = 52.0;              // where the gradient ends
uniform vec4 rays = vec4(1.0, 1.0, 1.0, 0.0);
uniform vec2 rays_center = vec2(42.75, 45.9);
uniform float rays_from = 0.0;           // radians, clockwise from up
uniform float rays_width = 0.1745;
uniform float rays_period = 0.4189;
uniform vec2 rays_mask = vec2(14.7, 58.8);
uniform float turn = 0.0;                // the rays' turn (animated)
uniform float veil = 0.0;
uniform vec2 shadow_center = vec2(-1000.0);   // the 3D stage's contact shadow (as shop_sheet's)
uniform vec2 shadow_radii = vec2(1.0);
uniform float gray = 0.0;                // filter: saturate(1 - gray)

float box(vec2 p, vec2 half_size, float r) {
	vec2 q = abs(p) - half_size + vec2(r);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 p = UV * size;
	vec2 b = vec2(size.x, size.y - drop);
	float outside = box(p - b * 0.5, b * 0.5, radius);
	float under = box(p - b * 0.5 - vec2(0.0, drop), b * 0.5, radius);
	float inside = box(p - b * 0.5, b * 0.5 - vec2(border), max(0.0, radius - border));
	float a_box = clamp(0.5 - outside * px, 0.0, 1.0);
	float a_drop = clamp(0.5 - under * px, 0.0, 1.0);
	float a_in = clamp(0.5 - inside * px, 0.0, 1.0);
	vec2 q = p - vec2(border);
	vec3 c = mix(inner, outer, clamp(length(q - center) / max(reach, 0.001), 0.0, 1.0));
	if (rays.a > 0.0) {
		vec2 d = q - rays_center;
		float r = length(d);
		float a = atan(d.x, -d.y) - rays_from - turn;
		float m = mod(a - rays_width * 0.5 + rays_period * 0.5, rays_period) - rays_period * 0.5;
		float beam = clamp((rays_width * 0.5 - abs(m)) * r * px + 0.5, 0.0, 1.0);
		float fade = 1.0 - clamp((r - rays_mask.x) / (rays_mask.y - rays_mask.x), 0.0, 1.0);
		c = mix(c, rays.rgb, rays.a * beam * fade);
	}
	if (shadow_center.x > -999.0) {
		float sr = length((p - shadow_center) / shadow_radii);
		float sa = sr < 0.6 ? mix(0.85, 0.35, sr / 0.6) : mix(0.35, 0.0, clamp((sr - 0.6) / 0.4, 0.0, 1.0));
		c = mix(c, vec3(0.004, 0.002, 0.008), sa * 0.55);
	}
	c = mix(c, vec3(1.0), veil);
	c = mix(c, vec3(dot(c, vec3(0.213, 0.715, 0.072))), gray);
	c = mix(edge.rgb, c, a_in);
	COLOR = vec4(c, max(a_box, a_drop)) * vec4(1.0, 1.0, 1.0, COLOR.a);
}
