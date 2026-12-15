// The storm on the maps (minimap.ts draw): everything outside its circle tinted blue, its edge light
// blue, and the next safe zone's white circle. Lines px(2) wide, in world units.
shader_type canvas_item;
uniform vec2 view_center = vec2(0.0);
uniform float view_radius = 70.0;
uniform vec2 storm_center = vec2(0.0);
uniform float storm_radius = 300.0;
uniform vec2 target_center = vec2(0.0);
uniform float target_radius = 0.0;
uniform bool show_target = false;
uniform float line_world = 2.24;
uniform bool round_map = true;
uniform float corner = 0.08;

float line(float d, float r) {
	float w = fwidth(d);
	return 1.0 - smoothstep(line_world * 0.5 - w, line_world * 0.5 + w, abs(d - r));
}

// `over` drawn on what is there so far (straight alpha).
vec4 lay(vec4 under, vec3 c, float a) {
	float out_a = a + under.a * (1.0 - a);
	return vec4(out_a > 0.0 ? (c * a + under.rgb * under.a * (1.0 - a)) / out_a : c, out_a);
}

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r = length(d);
	if (!round_map) r = length(max(abs(d) - (1.0 - corner), 0.0)) + 1.0 - corner;
	float edge = 1.0 - smoothstep(1.0 - fwidth(r), 1.0, r);
	vec2 w = view_center + d * view_radius;
	float ds = length(w - storm_center);
	vec4 c = vec4(44.0 / 255.0, 135.0 / 255.0, 232.0 / 255.0, ds > storm_radius ? 0.42 : 0.0);
	c = lay(c, vec3(124.0, 200.0, 255.0) / 255.0, storm_radius > 0.0 ? line(ds, storm_radius) : 0.0);
	if (show_target) c = lay(c, vec3(1.0), line(length(w - target_center), target_radius));
	COLOR = vec4(c.rgb, c.a * edge);
}
