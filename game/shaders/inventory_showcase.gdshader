// The Inventory's showcase (styles/characters.css .characters-showcase), drawn in sRGB as CSS does:
// a 2 px ink border with 16 px corners; inside it the rarity's spotlight, radial-gradient(circle at
// 50% 40%, light 0%, mid 46%, edge 100%) to the farthest corner, under a pale pool of light where the
// character stands, radial-gradient(ellipse 46% 13% at 50% 84%, white .26, transparent 72%); and the
// inset shadow, 0 -5px 0 rgba(15, 33, 64, .35), along the bottom.
shader_type canvas_item;

uniform vec2 box_size = vec2(424.0, 294.0);   // CSS px, border box
uniform float px_per_css = 2.0;                // for the edge's anti-aliasing
uniform vec3 light = vec3(1.0, 0.898, 0.541);
uniform vec3 mid = vec3(0.961, 0.604, 0.0);
uniform vec3 edge = vec3(0.894, 0.376, 0.047);
// The stage's contact shadow (characterStage createShadowTexture: rgba(20, 10, 40) .85, .35 at 60%,
// 0 at the rim; opacity .55), as the 3D disk projects onto the picture: centre and radii, CSS px
// from the box's corner. Drawn here, under the 3D picture, in sRGB as the stage's canvas blends.
uniform vec2 shadow_center = vec2(-1000.0);
uniform vec2 shadow_radii = vec2(1.0);

// The Weapons tab's sky (weapons-tab.css .armory-show): radial-gradient(circle at 50% 46%, light,
// window 72%), no pool, no inset shadow, its own ink, 14 px corners. Defaults: the characters'.
uniform vec2 center_at = vec2(0.5, 0.4);
uniform float mid_at = 0.46;
uniform float pool_alpha = 0.26;
uniform vec3 ink = vec3(0.0588235, 0.1294118, 0.2509804);
uniform float radius = 16.0;
uniform float inset_alpha = 0.35;

const float BORDER = 2.0;

// Signed distance to a rounded box (centre c, half size h, radius r): < 0 inside.
float rbox(vec2 p, vec2 c, vec2 h, float r) {
	vec2 q = abs(p - c) - h + vec2(r);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 p = UV * box_size;
	float aa = 0.5 / px_per_css;
	float RADIUS = radius;
	vec3 INK = ink;
	float outer = rbox(p, box_size * 0.5, box_size * 0.5, RADIUS);
	float a = clamp(0.5 - outer * px_per_css, 0.0, 1.0);
	// The padding box (inside the border), where the background's gradients are placed.
	vec2 pad_size = box_size - vec2(2.0 * BORDER);
	vec2 q = p - vec2(BORDER);
	float inner = rbox(q, pad_size * 0.5, pad_size * 0.5, RADIUS - BORDER);
	// Spotlight: a circle to the farthest corner.
	vec2 c = center_at * pad_size;
	float far_r = length(max(c, pad_size - c));
	float t = length(q - c) / far_r;
	vec3 col = t < mid_at ? mix(light, mid, t / mid_at) : mix(mid, edge, clamp((t - mid_at) / max(1e-4, 1.0 - mid_at), 0.0, 1.0));
	// The pool of light (premultiplied white fading out: CSS interpolates premultiplied).
	vec2 e = (q - vec2(0.5, 0.84) * pad_size) / (vec2(0.46, 0.13) * pad_size);
	float pool = pool_alpha * (1.0 - clamp(length(e) / 0.72, 0.0, 1.0));
	col = mix(col, vec3(1.0), pool);
	// The contact shadow (ACES leaves its dark purple all but black).
	float sr = length((p - shadow_center) / shadow_radii);
	float sa = sr < 0.6 ? mix(0.85, 0.35, sr / 0.6) : mix(0.35, 0.0, clamp((sr - 0.6) / 0.4, 0.0, 1.0));
	col = mix(col, vec3(0.004, 0.002, 0.008), sa * 0.55);
	// The inset shadow: where the padding box moved up 5 px no longer covers.
	float moved = rbox(q + vec2(0.0, 5.0), pad_size * 0.5, pad_size * 0.5, RADIUS - BORDER);
	float shade = clamp(0.5 + moved * px_per_css, 0.0, 1.0) * clamp(0.5 - inner * px_per_css, 0.0, 1.0);
	col = mix(col, INK, inset_alpha * shade);
	// The border.
	float in_pad = clamp(0.5 - inner * px_per_css, 0.0, 1.0);
	col = mix(INK, col, in_pad);
	COLOR = vec4(col, a);
}
