// The shop's purchase reveal, behind the item (styles/shop.css .shop-reveal__full and the build-up's
// .ir__backdrop / .ir__glow from styles/item-reveal.css), in sRGB as CSS draws it:
//   the stage: radial-gradient(ellipse 68% 84% at 50% 45%, mid 0%, edge 78%);
//   the stage's contact shadow (characterStage createShadowTexture, as the preview sheet's), which
//   punches in with the item;
//   over it during the build-up: radial-gradient(circle at 50% 46%, ir-mid 0%, ir-deep 72%)
//   (farthest corner) and the swelling disc of light (ir-r at 55%, a 5 px rim of ir-light at 70%),
//   both fading together at the burst (ir_alpha).
shader_type canvas_item;

uniform vec2 screen = vec2(844.0, 390.0);   // CSS px
uniform float px_per_css = 2.0;
uniform vec3 stage_mid = vec3(0.3, 0.7, 0.98);
uniform vec3 stage_edge = vec3(0.16, 0.6, 0.97);
uniform vec2 shadow_center = vec2(-1000.0);
uniform vec2 shadow_radii = vec2(1.0);
uniform float shadow_alpha = 0.0;
// The battle pass's new item, once its build-up is gone (.bp-reveal__rays): white rays turning,
// 10 degrees of every 24, faded out 111 vmax / 2 from the middle.
uniform float rays = 0.0;
uniform float rays_turn = 0.0;        // turns
// The build-up's own rays (.ir__rays, hidden in the shop): ir-light at 34%, 8 degrees of every 20.
uniform float ir_rays = 0.0;
uniform float ir_rays_turn = 0.0;
uniform float ir_alpha = 0.0;
uniform vec3 ir_mid = vec3(0.1, 0.3, 0.8);
uniform vec3 ir_deep = vec3(0.0, 0.1, 0.4);
uniform vec3 ir_r = vec3(0.16, 0.6, 0.97);
uniform vec3 ir_light = vec3(0.8, 0.9, 1.0);
uniform vec2 glow_center = vec2(422.0, 179.4);
uniform float glow_radius = 101.4;    // CSS px, the border box's
uniform float glow_scale = 0.0;
uniform float glow_alpha = 0.0;

// How much of a ray `wide` degrees of every `every` covers direction q (soft over a pixel), faded out
// from `near` to `far` of `reach`.
float ray(vec2 q, float turn, float wide, float every, float reach, float near, float far) {
	float at = mod(atan(q.x, -q.y) / TAU - turn, every / 360.0) * 360.0;
	float soft = 0.5 * 360.0 / (TAU * max(length(q), 1.0) * px_per_css);
	float on = smoothstep(-soft, soft, at) * (1.0 - smoothstep(wide - soft, wide + soft, at)) + smoothstep(every - soft, every + soft, at);
	return on * (1.0 - clamp((length(q) / reach - near) / (far - near), 0.0, 1.0));
}

void fragment() {
	vec2 p = UV * screen;
	float t = length((p - vec2(0.5, 0.45) * screen) / (vec2(0.68, 0.84) * screen));
	vec3 col = mix(stage_mid, stage_edge, clamp(t / 0.78, 0.0, 1.0));
	if (rays > 0.0) {
		col = mix(col, vec3(1.0), 0.16 * rays * ray(p - screen * 0.5, rays_turn, 10.0, 24.0, 0.555 * max(screen.x, screen.y), 0.115, 0.994));
	}
	float sr = length((p - shadow_center) / shadow_radii);
	float sa = sr < 0.6 ? mix(0.85, 0.35, sr / 0.6) : mix(0.35, 0.0, clamp((sr - 0.6) / 0.4, 0.0, 1.0));
	col = mix(col, vec3(0.004, 0.002, 0.008), sa * 0.55 * shadow_alpha);
	if (ir_alpha > 0.0) {
		vec2 c = vec2(0.5, 0.46) * screen;
		float far = length(max(c, screen - c));
		vec3 ir = mix(ir_mid, ir_deep, clamp(length(p - c) / far / 0.72, 0.0, 1.0));
		if (ir_rays > 0.0) {
			ir = mix(ir, ir_light, 0.34 * ir_rays * ray(p - c, ir_rays_turn, 8.0, 20.0, 0.49 * max(screen.x, screen.y), 0.087, 0.996));
		}
		if (glow_scale > 0.0 && glow_alpha > 0.0) {
			float r = glow_radius * glow_scale;
			float d = length(p - glow_center);
			float aa = 0.5 / px_per_css;
			float inside = 1.0 - smoothstep(r - aa, r + aa, d);
			float rim = smoothstep(r - 5.0 * glow_scale - aa, r - 5.0 * glow_scale + aa, d);
			// the fill (ir-r 55%) inside the rim, the rim (ir-light 70%) over it
			vec3 g = mix(ir, ir_r, 0.55);
			g = mix(g, mix(ir, ir_light, 0.7), rim);
			ir = mix(ir, g, inside * glow_alpha);
		}
		col = mix(col, ir, ir_alpha);
	}
	COLOR = vec4(col, 1.0);
}
