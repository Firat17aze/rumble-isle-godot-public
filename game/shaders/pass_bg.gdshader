// The battle pass's backdrop (battle-pass.css .bp, .bp-scene): the season's deep colour with its
// accent at the top, faint rays from the top left, and slow waves along the bottom.
shader_type canvas_item;

uniform vec2 size = vec2(844.0, 390.0);
uniform float px = 2.0;
uniform vec3 accent = vec3(0.18, 0.769, 0.714);
uniform vec3 deep = vec3(0.0588, 0.247, 0.451);
uniform float waves = 0.0;   // how far the waves have moved, CSS px (0-60)

void fragment() {
	vec2 p = UV * size;
	vec3 top = mix(accent, deep, 0.78);
	vec3 low = deep * 0.7;
	float y = p.y / size.y;
	vec3 c = y < 0.55 ? mix(top, deep, y / 0.55) : mix(deep, low, (y - 0.55) / 0.45);
	// .bp-scene__rays: 120vmax square at -40vmax, -60vmax; white .07, 7 of every 18 degrees; out by 62%.
	float vmax = max(size.x, size.y) / 100.0;
	vec2 d = p - vec2(20.0 * vmax, 0.0);
	float r = length(d);
	float period = radians(18.0);
	float width = radians(7.0);
	float m = mod(atan(d.x, -d.y) - width * 0.5 + period * 0.5, period) - period * 0.5;
	float beam = clamp((width * 0.5 - abs(m)) * r * px + 0.5, 0.0, 1.0);
	c = mix(c, vec3(1.0), 0.07 * beam * (1.0 - clamp(r / (60.0 * vmax * sqrt(2.0) * 0.62), 0.0, 1.0)));
	// .bp-scene__waves: the bottom 38%, accent at 24% from 30 px down, scallops over it; at .55.
	float wy = p.y - size.y * 0.62;
	if (wy > 0.0) {
		float under = clamp((wy - 30.0) * px + 0.5, 0.0, 1.0) * 0.24;
		float over = 0.0;
		if (wy > 18.0 && wy < 58.0) {
			float x = mod(p.x + 60.0 - waves, 60.0) - 30.0;
			float e = length(vec2(x / 60.0, (wy - 18.0) / 22.0));
			over = clamp((e - 0.70) / 0.02, 0.0, 1.0) * 0.24;
		}
		float a = 1.0 - (1.0 - under) * (1.0 - over);
		c = mix(c, accent, a * 0.55);
	}
	COLOR = vec4(c, 1.0);
}
