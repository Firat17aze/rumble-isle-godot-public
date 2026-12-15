// The storm's see-through meshes (storm_view.gd): MeshBasicMaterial, transparent, no depth write,
// blended and hazed as live's canvas shows them.
shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://shaders/display_blend.gdshaderinc"

instance uniform vec4 tint = vec4(1.0);

void fragment() {
	vec4 land = fx_over(fx_fog(fx_display(tint.rgb), -VERTEX.z), tint.a);
	ALBEDO = land.rgb;
	ALPHA = land.a;
	PREMUL_ALPHA_FACTOR = 1.0;
}
