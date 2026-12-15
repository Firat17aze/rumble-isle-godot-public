// The lobby beach's sky dome (beachSky.ts): vertex colours, seen from inside, drawn first, no haze.
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, fog_disabled;

void fragment() {
	ALBEDO = COLOR.rgb;
}
