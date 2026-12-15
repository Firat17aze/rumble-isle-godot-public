// What lies round every actor (contact shadow, colour ring, health bar): three MeshBasicMaterial,
// transparent, no depth write, blended as live's canvas does; per-instance linear colour and opacity
// in COLOR. Rings widen per instance (INSTANCE_CUSTOM.x inner scale, .y outer scale; the player's is bolder).
shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://shaders/display_blend.gdshaderinc"

uniform bool ring = false;

void vertex() {
	if (ring) {
		VERTEX.xz *= length(VERTEX.xz) < 0.86 ? INSTANCE_CUSTOM.x : INSTANCE_CUSTOM.y;
	}
}

void fragment() {
	vec4 land = fx_over(fx_display(COLOR.rgb), COLOR.a);
	ALBEDO = land.rgb;
	ALPHA = land.a;
	PREMUL_ALPHA_FACTOR = 1.0;
}
