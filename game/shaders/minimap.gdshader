// The maps' ground (ui/hud/minimap.ts draw): the island's overview picture round the view centre, and
// over it the climate the weather is in, tinted (drawHazard). Round for the HUD's following map, a
// rounded square for the full map. The storm goes on top of the weather and the crates
// (minimap_storm.gdshader).
shader_type canvas_item;
uniform sampler2D ground : filter_linear_mipmap, repeat_disable;
uniform bool has_ground = false;
uniform float extent = 214.0;
uniform vec2 view_center = vec2(0.0);
uniform float view_radius = 70.0;
uniform vec4 sea : source_color = vec4(0.373, 0.698, 0.8, 1.0);
uniform bool round_map = true;
// The square's corner, as a share of its half width.
uniform float corner = 0.08;
// One texel a 3 m cell: 1 where the weather is.
uniform sampler2D region : filter_nearest, repeat_disable;
uniform float region_alpha = 0.0;
uniform vec3 region_color = vec3(1.0);
uniform float region_half = 200.0;
uniform float region_span = 402.0;

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r = length(d);
	if (!round_map) r = length(max(abs(d) - (1.0 - corner), 0.0)) + 1.0 - corner;
	float edge = 1.0 - smoothstep(1.0 - fwidth(r), 1.0, r);
	vec2 w = view_center + d * view_radius;
	vec2 guv = (w + extent) / (2.0 * extent);
	vec3 c = sea.rgb;
	if (has_ground && guv.x >= 0.0 && guv.y >= 0.0 && guv.x <= 1.0 && guv.y <= 1.0) c = texture(ground, guv).rgb;
	if (region_alpha > 0.0) {
		vec2 ruv = (w + region_half) / region_span;
		if (ruv.x >= 0.0 && ruv.y >= 0.0 && ruv.x <= 1.0 && ruv.y <= 1.0) c = mix(c, region_color, region_alpha * texture(region, ruv).r);
	}
	COLOR = vec4(c, edge);
}
