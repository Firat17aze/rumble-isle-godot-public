// Soft dark blobs under houses, trees and bushes (rendering/meshes/groundDecor.ts: colour 0x0b1a10,
// radial gradient 1 -> 0.75 at 55% -> 0, times the per-blob strength in CUSTOM0.w).
shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://shaders/display_blend.gdshaderinc"

varying float v_strength;

void vertex() {
	v_strength = CUSTOM0.w;
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float blob = r < 0.55 ? mix(1.0, 0.75, r / 0.55) : mix(0.75, 0.0, clamp((r - 0.55) / 0.45, 0.0, 1.0));
	vec4 land = fx_over(fx_display(vec3(0.0034, 0.0103, 0.0052)), blob * v_strength);
	ALBEDO = land.rgb;
	ALPHA = land.a;
	PREMUL_ALPHA_FACTOR = 1.0;
}
