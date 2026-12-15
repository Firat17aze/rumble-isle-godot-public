// styles: .match-vignette, radial-gradient(72% 78% at 50% 48%, transparent 48%,
// rgba(10,16,30,.32) 74%, rgba(10,16,30,.6) 100%); plus the critical-health red edge glow.
shader_type canvas_item;
uniform float critical = 0.0;   // 0..1, pulsing while health is critical
uniform vec2 size_px = vec2(844.0, 390.0);

void fragment() {
	float d = length((UV - vec2(0.5, 0.48)) / vec2(0.72, 0.78));
	float a = d < 0.48 ? 0.0 : (d < 0.74 ? mix(0.0, 0.32, (d - 0.48) / 0.26) : mix(0.32, 0.6, clamp((d - 0.74) / 0.26, 0.0, 1.0)));
	vec4 c = vec4(10.0 / 255.0, 16.0 / 255.0, 30.0 / 255.0, a);
	if (critical > 0.0) {
		// inset 0 0 0 3px rgba(255,74,58,.55), inset 0 0 120px rgba(255,74,58,.5)
		vec2 p = UV * size_px;
		float edge = min(min(p.x, size_px.x - p.x), min(p.y, size_px.y - p.y));
		float glow = edge < 3.0 ? 0.55 : 0.5 * exp(-pow(edge / 60.0, 2.0));
		vec3 red = vec3(1.0, 74.0 / 255.0, 58.0 / 255.0);
		float ga = glow * critical;
		c = vec4(mix(c.rgb, red, ga / max(ga + c.a * (1.0 - ga), 1e-4)), ga + c.a * (1.0 - ga));
	}
	COLOR = c;
}
