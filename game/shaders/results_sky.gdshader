// The results backdrop (styles/results.css .results-screen, .results-rays, ::after): a sky in the
// tier's three tones (CSS radial-gradient "ellipse at" the rays' centre, farthest-corner), 20 white
// rays at 9% turning once in 80 s and faded from 35% of their reach, a soft light at their centre
// and darker corners. All in CSS px.
shader_type canvas_item;

uniform vec2 size_px = vec2(844.0, 390.0);
uniform vec2 center_px = vec2(183.0, 185.0);
uniform vec4 sky_center : source_color = vec4(0.373, 0.384, 0.741, 1.0);
uniform vec4 sky_mid : source_color = vec4(0.2, 0.188, 0.494, 1.0);
uniform vec4 sky_edge : source_color = vec4(0.09, 0.078, 0.255, 1.0);
uniform float ray_reach = 447.0;   // half of 106vmax
uniform float ray_turn = 0.0;      // radians

// CSS: an ellipse at p sized to the farthest corner, with farthest-side's aspect ratio.
float css_ellipse(vec2 at, vec2 p, vec2 box) {
	vec2 far = vec2(max(p.x, box.x - p.x), max(p.y, box.y - p.y));
	float rx = far.x * sqrt(2.0);
	float ry = far.y * sqrt(2.0);
	vec2 d = (at - p) / vec2(rx, ry);
	return length(d);
}

void fragment() {
	vec2 at = UV * size_px;
	float g = css_ellipse(at, center_px, size_px);
	vec3 sky = g < 0.48 ? mix(sky_center.rgb, sky_mid.rgb, g / 0.48) : mix(sky_mid.rgb, sky_edge.rgb, clamp((g - 0.48) / 0.52, 0.0, 1.0));
	// Rays: 20 of 9 degrees from straight up, clockwise (canvas arcs), turned.
	vec2 d = at - center_px;
	float r = length(d) / ray_reach;
	float a = atan(d.y, d.x) + PI / 2.0 - ray_turn;
	float step_a = radians(18.0);
	float in_ray = step(mod(a, step_a), radians(9.0));
	float fade = 1.0 - clamp((r - 0.352) / (0.998 - 0.352), 0.0, 1.0);
	sky = mix(sky, vec3(1.0), 0.09 * in_ray * fade);
	// ::after: the light at the centre, then the corners.
	float glow = 1.0 - clamp(g / 0.26, 0.0, 1.0);
	sky = mix(sky, vec3(1.0), 0.24 * glow);
	float v = css_ellipse(at, size_px * 0.5, size_px);
	float corner = clamp((v - 0.55) / 0.45, 0.0, 1.0);
	sky = mix(sky, vec3(5.0, 10.0, 30.0) / 255.0, 0.45 * corner);
	COLOR = vec4(sky, 1.0);
}
