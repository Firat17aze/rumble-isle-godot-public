// The coin offer card's window (styles/shop.css .shop-offer__scene), in sRGB as CSS draws it: 9 px
// corners; radial-gradient(circle at 30% 46%, #ffa531, #f48a17 72%) (farthest corner); the pale rays
// behind the pile (.shop-offer__rays: a 440 px square at 30% 46%, repeating-conic-gradient(#ffc867
// 0 9deg, transparent 9deg 24deg), opacity .6, masked by radial-gradient(circle closest-side, #000
// 22%, transparent 70%), turning once in 36 s); and the "extra" band along its foot (red, band_h px).
shader_type canvas_item;

uniform vec2 box_size = vec2(554.0, 182.0);   // CSS px
uniform float px_per_css = 2.0;
uniform float ray_turn = 0.0;                 // radians, clockwise
uniform float band_h = 0.0;
uniform vec3 band = vec3(0.937, 0.255, 0.188);

const float RADIUS = 9.0;
const vec3 HOT = vec3(1.0, 0.647, 0.192);
const vec3 DEEP = vec3(0.957, 0.541, 0.090);
const vec3 RAY = vec3(1.0, 0.784, 0.404);

float rbox(vec2 p, vec2 c, vec2 h, float r) {
	vec2 q = abs(p - c) - h + vec2(r);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 p = UV * box_size;
	float d = rbox(p, box_size * 0.5, box_size * 0.5, RADIUS);
	float a = clamp(0.5 - d * px_per_css, 0.0, 1.0);
	vec2 c = vec2(0.30, 0.46) * box_size;
	// farthest-corner radius from the centre
	vec2 far = max(c, box_size - c);
	float t = length(p - c) / length(far);
	vec3 col = mix(HOT, DEEP, clamp(t / 0.72, 0.0, 1.0));
	// The rays: CSS conic angles start at the top and run clockwise (y down here).
	vec2 v = p - c;
	float r = length(v);
	float ang = degrees(atan(v.x, -v.y) - ray_turn);
	float m = mod(ang, 24.0);
	float inside = m < 9.0 ? 1.0 : 0.0;
	float de = min(abs(m), abs(9.0 - m));
	de = min(de, abs(24.0 - m));
	float px_edge = radians(de) * r * px_per_css;
	float ray = inside > 0.5 ? clamp(0.5 + px_edge, 0.0, 1.0) : clamp(0.5 - px_edge, 0.0, 1.0);
	float mask = 1.0 - clamp((r / 220.0 - 0.22) / (0.70 - 0.22), 0.0, 1.0);
	col = mix(col, RAY, ray * mask * 0.6);
	if (band_h > 0.0) {
		float b = clamp((p.y - (box_size.y - band_h)) * px_per_css + 0.5, 0.0, 1.0);
		col = mix(col, band, b);
	}
	COLOR = vec4(col, a);
}
