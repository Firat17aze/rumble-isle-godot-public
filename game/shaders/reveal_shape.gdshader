// The build-up's shape (styles/item-reveal.css .ir__shape-inner > *): the item's picture lit white
// (brightness(0) invert(1)) with a 4 px rim in the rarity's colour (four drop-shadows of 4 px, each
// casting the ones before: the shape grown by 4 px across and down, corners included). Drawn over
// a rect `pad` CSS px larger than the picture on every side.
shader_type canvas_item;

uniform vec3 rim = vec3(0.16, 0.6, 0.97);
uniform vec2 pad_uv = vec2(0.02);    // the pad as a fraction of the drawn rect
uniform vec2 step_uv = vec2(0.02);   // 4 CSS px as a fraction of the picture
uniform float fade = 1.0;

float alpha_at(sampler2D tex, vec2 uv) {
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) return 0.0;
	return texture(tex, uv).a;
}

void fragment() {
	vec2 uv = (UV - pad_uv) / (1.0 - 2.0 * pad_uv);
	float a = alpha_at(TEXTURE, uv);
	float r = 0.0;
	for (int i = -1; i <= 1; i++) {
		for (int j = -1; j <= 1; j++) {
			r = max(r, alpha_at(TEXTURE, uv + vec2(float(i), float(j)) * step_uv));
		}
	}
	// white over the rim
	vec3 col = mix(rim, vec3(1.0), a / max(max(a, r), 1e-4));
	COLOR = vec4(col, max(a, r) * fade);
}
