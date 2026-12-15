// actorMesh.ts addActorSilhouette: a flat copy of the body, seen only where something solid is in front
// of it. Live draws it after the world and before the bodies; here it comes after everything solid and
// stays off the bodies and guns themselves (their stencil mark). Not tone mapped, no fog: fx_scene
// gives the light that ends up as the colour.
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, depth_test_inverted, shadows_disabled, fog_disabled;
stencil_mode read, compare_not_equal, 1;
#include "res://shaders/display_blend.gdshaderinc"
uniform vec3 shape_color = vec3(1.0);
void fragment() {
	// (A little under full red: the tone curve washes the very brightest light out.)
	ALBEDO = fx_scene(min(shape_color, vec3(0.955)));
}
