// The shop's item preview (styles/shop.css .shop-sheet), drawn in sRGB as CSS does: a 3 px navy
// border with 12 px corners; inside it the rarity's stage, radial-gradient(ellipse 62% 88% at 28%
// 46%, mid 0%, edge 78%) over the padding box; and the 3D stage's contact shadow (characterStage
// createShadowTexture: rgba(20, 10, 40) .85, .35 at 60%, 0 at the rim; opacity .55) where the disk
// projects, under the 3D picture. (The hard drop below, 0 6px 0 navy, is drawn by the sheet.)
shader_type canvas_item;

uniform vec2 box_size = vec2(640.0, 300.0);   // CSS px, border box
uniform float px_per_css = 2.0;
uniform vec3 inner = vec3(0.8, 0.5, 1.0);
uniform vec3 outer = vec3(0.5, 0.2, 0.94);
uniform vec3 ink = vec3(0.0078, 0.149, 0.353);
uniform vec2 shadow_center = vec2(-1000.0);   // CSS px from the border box's corner
uniform vec2 shadow_radii = vec2(1.0);

const float BORDER = 3.0;
const float RADIUS = 12.0;

float rbox(vec2 p, vec2 c, vec2 h, float r) {
	vec2 q = abs(p - c) - h + vec2(r);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 p = UV * box_size;
	float outer_d = rbox(p, box_size * 0.5, box_size * 0.5, RADIUS);
	float a = clamp(0.5 - outer_d * px_per_css, 0.0, 1.0);
	vec2 pad = box_size - vec2(2.0 * BORDER);
	vec2 q = p - vec2(BORDER);
	float inner_d = rbox(q, pad * 0.5, pad * 0.5, RADIUS - BORDER);
	float t = length((q - vec2(0.28, 0.46) * pad) / (vec2(0.62, 0.88) * pad));
	vec3 col = mix(inner, outer, clamp(t / 0.78, 0.0, 1.0));
	float sr = length((p - shadow_center) / shadow_radii);
	float sa = sr < 0.6 ? mix(0.85, 0.35, sr / 0.6) : mix(0.35, 0.0, clamp((sr - 0.6) / 0.4, 0.0, 1.0));
	col = mix(col, vec3(0.004, 0.002, 0.008), sa * 0.55);
	col = mix(ink, col, clamp(0.5 - inner_d * px_per_css, 0.0, 1.0));
	COLOR = vec4(col, a);
}
