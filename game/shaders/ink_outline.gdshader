// skin.css .hud .weapon-icon: drop-shadow(1.5px 0 0 ink) drop-shadow(-1.5px 0 0 ink)
// drop-shadow(0 -1.5px 0 ink) drop-shadow(0 3px 0 ink). Chained, they make an ink silhouette
// shifted by x in {-1.5, 0, 1.5} and y in {-1.5, 0, 1.5, 3} CSS px under the picture.
// The rect is drawn `margin` (CSS px: left, top, right, bottom) bigger than the picture.
shader_type canvas_item;
uniform vec4 margin = vec4(1.5, 1.5, 1.5, 3.0);
uniform vec2 inner_size = vec2(80.0, 40.0);
uniform vec3 ink = vec3(0.0588, 0.1294, 0.2510);
// The fist goes without (map-hud.css: filter none): the picture alone, filling the rect.
uniform bool enabled = true;
// match.css --weapon-glow: drop-shadow(0 0 8px) of the inked picture, under it (alpha 0: none).
uniform vec4 glow = vec4(0.0);

float alpha_at(sampler2D tex, vec2 uv, float lod) {
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) return 0.0;
	return textureLod(tex, uv, lod).a;
}

void fragment() {
	if (!enabled) {
		COLOR = texture(TEXTURE, UV);
	} else {
	vec2 outer = inner_size + margin.xy + margin.zw;
	vec2 p = UV * outer - margin.xy;          // CSS px inside the picture
	vec2 uv = p / inner_size;
	// (The picture's level of detail, worked out once: inside the loops it can't be.)
	float lod = max(0.0, log2(fwidth(uv.x) * float(textureSize(TEXTURE, 0).x)));
	vec4 c = (uv.x >= 0.0 && uv.y >= 0.0 && uv.x <= 1.0 && uv.y <= 1.0) ? textureLod(TEXTURE, uv, lod) : vec4(0.0);
	float a = 0.0;
	for (int i = -1; i <= 1; i++) {
		for (int j = -1; j <= 2; j++) {
			// A shadow shifted by (dx, dy) shows at p where the picture is at p - (dx, dy).
			a = max(a, alpha_at(TEXTURE, (p - vec2(float(i), float(j)) * 1.5) / inner_size, lod));
		}
	}
	vec4 o = vec4(mix(ink, c.rgb, c.a), c.a + a * (1.0 - c.a));
	if (glow.a > 0.0 && o.a < 0.99) {
		// A Gaussian (sigma 8 px) over some forty spots of the picture, spread on a sunflower's spiral.
		float sum = 0.0;
		float weight = 0.0;
		for (int i = 0; i < 44; i++) {
			float r = 17.0 * sqrt((float(i) + 0.5) / 44.0);
			float t = float(i) * 2.39996;
			float g = exp(-r * r / 128.0);
			sum += g * alpha_at(TEXTURE, (p - vec2(0.0, 0.75) - r * vec2(cos(t), sin(t))) / inner_size, lod + 2.0);
			weight += g;
		}
		float ga = glow.a * min(1.0, sum / weight * 1.35);
		float out_a = o.a + ga * (1.0 - o.a);
		o = vec4((o.rgb * o.a + glow.rgb * ga * (1.0 - o.a)) / max(out_a, 1e-4), out_a);
	}
	COLOR = o;
	}
}
