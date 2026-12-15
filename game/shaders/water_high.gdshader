// Sea, rivers and lakes on High quality (worldMaterial.ts variant "water" + arena.ts skyEnvironment):
// adds sky and sun-spot reflections from the match sky environment on top of water.gdshader.
shader_type spatial;
render_mode cull_back, diffuse_lambert;
#include "res://shaders/world_common.gdshaderinc"
#include "res://shaders/sky_env.gdshaderinc"

void vertex() {
	vec3 wp;
	vec3 wn;
	world_vertex(VERTEX, NORMAL, CUSTOM0, MODEL_MATRIX, TIME, wp, wn);
	v_world_pos = wp;
	v_world_normal = wn;
	v_custom = CUSTOM0;
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	float t = TIME;
	vec2 grad = vec2(0.0);
	grad += vec2(0.8, 0.6) * cos(dot(wp, vec2(0.8, 0.6)) * 0.7 + t * 1.1) * 0.05;
	grad += vec2(-0.5, 0.86) * cos(dot(wp, vec2(-0.5, 0.86)) * 1.3 + t * 1.6) * 0.035;
	grad += vec2(0.2, -0.98) * cos(dot(wp, vec2(0.2, -0.98)) * 2.3 + t * 2.1) * 0.022;
	grad += vec2(-0.93, -0.37) * cos(dot(wp, vec2(-0.93, -0.37)) * 3.7 + t * 2.9) * 0.014;
	float ripple_a = texture(detail_tex, vec3(wp * 0.11 + vec2(t * 0.03, t * 0.017), 0.0)).g;
	float ripple_b = texture(detail_tex, vec3(wp * 0.17 - vec2(t * 0.021, -t * 0.026), 0.0)).g;
	vec2 ripple = vec2(ripple_a - 0.5, ripple_b - 0.5) * 0.09;
	vec3 water_normal = normalize(vec3(-(grad.x + ripple.x), 1.0, -(grad.y + ripple.y)));
	float foam_noise = texture(detail_tex, vec3(wp * 0.21 + vec2(t * 0.04, t * 0.025), 1.0)).r;
	float shore = v_custom.y;
	float surfv = shore + (foam_noise - 0.5) * 0.9 + sin(t * 1.3 + shore * 5.0) * 0.08;
	float foam = smoothstep(0.72, 0.95, surfv) * step(0.01, shore);
	float net = texture(detail_tex, vec3(wp * 0.07 + ripple * 1.2 + vec2(-t * 0.01, t * 0.013), 2.0)).b;
	vec3 water_color = COLOR.rgb * (0.92 + ripple_a * 0.16) + vec3(0.5, 0.72, 0.68) * net * 0.075;
	vec3 albedo = mix(water_color, vec3(0.9, 0.96, 0.97), foam * 0.8);
	float r = mix(0.06, 0.6, foam);
	vec3 wv = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	NORMAL = normalize((VIEW_MATRIX * vec4(water_normal, 0.0)).xyz);
	ALBEDO = albedo;
	EMISSION = hemisphere(water_normal) * albedo * RECIPROCAL_PI + sky_ibl(water_normal, wv, albedo, r, 0.0);
	ROUGHNESS = r;
	METALLIC = 0.0;
}
