// A skinned gun's outline (live rendering/weapons/models.ts outlineLook): the gun drawn again from
// behind, pushed out along its normals, in the skin's tracer colour, gently pulsing; no depth writes.
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, blend_mix, shadows_disabled;
uniform vec3 color = vec3(1.0);
uniform float opacity = 1.0;
uniform float width = 0.05;
void vertex() {
	VERTEX += normalize(NORMAL) * width;
}
void fragment() {
	ALBEDO = color;
	ALPHA = opacity * (0.75 + 0.25 * sin(TIME * 3.0));
}
