// diveFx.ts QUAD_FRAGMENT: the skydive's cloud puffs, speed lines and the canopy's burst of air,
// camera-facing quads in world space. COLOR.rg carries the live aLook attribute (opacity, kind).
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	vec2 look = COLOR.rg;
	float alpha;
	if (look.y < 0.5) {
		float lump = 0.14 * sin(p.x * 4.6 + 1.3) * sin(p.y * 3.9 + 0.7);
		alpha = smoothstep(1.0, 0.08, length(p) + lump);
		alpha *= alpha;
	} else if (look.y < 1.5) {
		float across = 1.0 - abs(p.x);
		alpha = across * across * smoothstep(0.0, 0.35, UV.y) * smoothstep(1.0, 0.45, UV.y);
	} else {
		float r = length(p);
		alpha = smoothstep(0.55, 0.86, r) * smoothstep(1.0, 0.88, r) + 0.12 * smoothstep(1.0, 0.2, r);
	}
	ALBEDO = vec3(1.0);
	ALPHA = clamp(alpha * look.x, 0.0, 1.0);
}
