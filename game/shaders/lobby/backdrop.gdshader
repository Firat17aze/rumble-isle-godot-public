// The painted land (lobbyBackdrop.ts backdropPlane): the picture over the live sky, premultiplied
// (see-through where the sky is), no haze, not tone mapped (toneMapped: false: the tonemap is undone
// by drawing it after... approximated by unshaded).
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, blend_premul_alpha;

uniform sampler2D picture : source_color, filter_linear;
uniform float flip = 0.0; // 1: a plane of Godot's own (its v runs down)

void fragment() {
	vec4 c = texture(picture, vec2(UV.x, mix(1.0 - UV.y, UV.y, flip)));
	ALBEDO = c.rgb * c.a;
	ALPHA = c.a;
}
