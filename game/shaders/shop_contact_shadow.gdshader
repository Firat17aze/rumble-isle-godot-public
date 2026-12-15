// shopTurntables contactShadow: a 1.7 x 1.25 m plane on the ground under a card's character, its
// 64 px canvas a radial fade of the shop's dark blue: alpha .6 at the middle, .48 at half way, .16
// at 80%, 0 at the edge (to the plane's sides: the circle is stretched with the plane). No depth
// write, drawn first.
shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, blend_mix;

void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	float a = r < 0.5 ? mix(0.6, 0.48, r / 0.5) : (r < 0.8 ? mix(0.48, 0.16, (r - 0.5) / 0.3) : mix(0.16, 0.0, clamp((r - 0.8) / 0.2, 0.0, 1.0)));
	// rgba(2, 38, 90) in sRGB, to the renderer's linear.
	ALBEDO = vec3(0.000607, 0.019382, 0.102242);
	ALPHA = a;
}
