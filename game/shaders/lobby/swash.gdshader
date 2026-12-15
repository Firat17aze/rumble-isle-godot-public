// The waves at the water's edge (beachLife.ts buildSwash, SWASH_FRAGMENT): one wave every 7 s rolls
// in, breaks, runs up the sand and slides back, leaving wet sand; foam on its edge and the crests.
// UV carries (x along the shore, distance past the waterline). Colours in linear space.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_premul_alpha, fog_disabled;

uniform float u_time = 0.0;
uniform vec3 u_shallow = vec3(0.2705, 0.7454, 0.6866);
uniform vec3 u_sky = vec3(0.6038, 0.7835, 0.8879);
uniform vec3 u_foam = vec3(0.9301, 0.9647, 0.9647);
uniform vec3 u_wet = vec3(0.2541, 0.1779, 0.0844);

const float PERIOD = 7.0;
const float BREAK = 2.4;
const float RUN = 1.5;
const float BACK = 2.7;
const float TRAVEL = 3.6;
const float START = 3.4;

float hash21(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
float delay_at(float x) { return 0.35 * sin(x * 0.21 + 1.3) + 0.2 * sin(x * 0.53 + 0.4) + 0.02 * x; }
float reach_of(float index) { return 0.55 + 0.45 * (0.5 + 0.5 * sin(index * 2.39 + 0.7)); }
float front_of(float tau, float reach) {
	if (tau < BREAK) return 0.0;
	if (tau < BREAK + RUN) return -reach * (1.0 - pow(1.0 - (tau - BREAK) / RUN, 2.2));
	if (tau < BREAK + RUN + BACK) return -reach + reach * pow((tau - BREAK - RUN) / BACK, 1.6);
	return 0.0;
}
vec4 over(vec4 top, vec4 under) { return top + under * (1.0 - top.a); }

void fragment() {
	float x = UV.x;
	float dz = UV.y;
	float t = u_time + delay_at(x);
	float index = floor(t / PERIOD);
	float tau = t - index * PERIOD;
	float reach = reach_of(index);
	float front = front_of(tau, reach);
	float depth = dz - front;
	float clock = mod(u_time, 240.0);
	float lace = noise(vec2(x * 4.0, dz * 6.0 - clock * 0.12)) * 0.65 + noise(vec2(x * 9.2 + clock * 0.18, dz * 13.0)) * 0.35;
	vec4 colour = vec4(0.0);
	float wet = 0.0;
	for (int back = 0; back < 2; back++) {
		float since = tau + float(back) * PERIOD;
		float r = reach_of(index - float(back));
		if (since > BREAK + RUN && dz > -r && dz < 0.2) {
			float uncovered = BREAK + RUN + pow(clamp((dz + r) / r, 0.0, 1.0), 1.0 / 1.6) * BACK;
			float age = since - uncovered;
			if (age > 0.0) wet = max(wet, exp(-age / 1.7));
		}
	}
	float wet_alpha = 0.3 * wet * (1.0 - smoothstep(0.0, 0.25, dz));
	colour = over(vec4(u_wet * wet_alpha, wet_alpha), colour);
	if (depth > 0.0) {
		float alpha = mix(0.28, 0.9, smoothstep(0.04, 0.5, depth)) * smoothstep(0.0, 0.015, depth);
		alpha *= 1.0 - smoothstep(-0.05, 0.3, dz);
		vec3 water = mix(u_shallow, u_sky, 0.4 * (1.0 - smoothstep(0.0, 0.35, depth)));
		water *= 0.94 + 0.12 * lace;
		colour = over(vec4(water * alpha, alpha), colour);
		float running = step(BREAK, tau) * (1.0 - step(BREAK + RUN, tau));
		float backwash = (tau >= BREAK + RUN && tau < BREAK + RUN + BACK) ? (tau - BREAK - RUN) / BACK : 1.0;
		float strength = running > 0.5 ? 1.0 : (1.0 - backwash) * 0.75;
		float edge = smoothstep(0.0, 0.015, depth) * (1.0 - smoothstep(0.03, mix(0.09, 0.2, running), depth));
		float foam = edge * smoothstep(0.22, 0.5, lace) * strength;
		foam = max(foam, smoothstep(0.6, 0.78, lace) * (1.0 - smoothstep(0.0, 0.7, depth)) * strength * 0.7);
		foam *= 1.0 - smoothstep(0.7, 1.2, dz);
		colour = over(vec4(u_foam * foam * 0.92, foam * 0.92), colour);
	}
	for (int ahead = 0; ahead < 2; ahead++) {
		float since = tau - float(ahead) * PERIOD - (BREAK - TRAVEL);
		float s = since / TRAVEL;
		if (s >= 0.0 && s <= 1.0) {
			float crest = START * pow(1.0 - s, 1.25);
			float width = 0.025 + 0.15 * s;
			float line = 1.0 - smoothstep(0.0, width, abs(dz - crest));
			float trail = (1.0 - smoothstep(0.0, 0.06 + 0.45 * s, dz - crest)) * step(crest, dz) * 0.45;
			float foam = max(line, trail) * smoothstep(0.0, 0.45, s) * smoothstep(0.28, 0.6, lace + 0.12 * s) * 0.85;
			colour = over(vec4(u_foam * foam, foam), colour);
		}
	}
	ALBEDO = colour.rgb;
	ALPHA = colour.a;
}
