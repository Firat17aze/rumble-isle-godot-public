// The ring on the ground around a downed player (rendering/meshes/reviveRing.ts): a dark band
// (0.84-1.36, #0b1410 at .5), a white track (0.9-1.3 at .85), the green fill (#2fe02f) going round
// from the bottom of the screen as a teammate picks them up, and its glow (1.36-1.6 at .4). The four
// three.js meshes drawn over each other, here stacked in one quad (the same "over" blending, in the
// linear colours the renderer blends in). INSTANCE_CUSTOM: x progress (0..1), y the whole ring's
// scale (the waiting breath), z the glow's scale (its pulse while filling).
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

/** The quad's half size in world units (covers the glow at its biggest pulse). */
uniform float half_size = 1.9;
uniform vec3 band_color : source_color = vec3(0.043, 0.078, 0.063);
uniform vec3 fill_color : source_color = vec3(0.184, 0.878, 0.184);

varying vec2 local;
varying vec4 custom;

void vertex() {
	local = VERTEX.xz;
	custom = INSTANCE_CUSTOM;
}

float annulus(float r, float inner, float outer) {
	float w = fwidth(r);
	return smoothstep(inner - w, inner + w, r) * (1.0 - smoothstep(outer - w, outer + w, r));
}

// Paints `c` at `a` over the stack so far (premultiplied).
void over(inout vec4 acc, vec3 c, float a) {
	acc.rgb = c * a + acc.rgb * (1.0 - a);
	acc.a = a + acc.a * (1.0 - a);
}

void fragment() {
	float breath = max(custom.y, 0.001);
	vec2 p = local / breath;
	float r = length(p);
	float progress = custom.x;
	vec4 acc = vec4(0.0);
	over(acc, band_color, 0.5 * annulus(r, 0.84, 1.36));
	over(acc, vec3(1.0), 0.85 * annulus(r, 0.9, 1.3));
	if (progress > 0.0) {
		// Quantised to 48 steps as the live geometry; from +Z (screen bottom) towards +X.
		float q = round(clamp(progress, 0.0, 1.0) * 48.0) / 48.0;
		float theta = atan(p.x, p.y);
		if (theta < 0.0) theta += 6.2831853;
		float inside = step(theta, max(0.001, q * 6.2831853));
		over(acc, fill_color, inside * annulus(r, 0.9, 1.3));
		float g = r / max(custom.z, 0.001);
		over(acc, fill_color, 0.4 * annulus(g, 1.36, 1.6));
	}
	if (acc.a <= 0.001) discard;
	ALBEDO = acc.rgb / acc.a;
	ALPHA = acc.a;
}
