// Island ground on High quality (worldMaterial.ts variant "ground", shading "standard"):
// MeshStandardMaterial (roughness 0.9, metalness 0) with GGX glints and skyEnvironment IBL.
shader_type spatial;
render_mode cull_back, diffuse_lambert;
#define WORLD_GROUND
#include "res://shaders/world_common.gdshaderinc"
#include "res://shaders/sky_env.gdshaderinc"

void vertex() {
	vec3 wp;
	vec3 wn;
	world_vertex(VERTEX, NORMAL, CUSTOM0, MODEL_MATRIX, TIME, wp, wn);
	v_world_pos = wp;
	v_world_normal = wn;
	v_custom = CUSTOM0;
	v_weights = CUSTOM1;
}

void fragment() {
	vec3 albedo = COLOR.rgb;
	vec3 wn = normalize(v_world_normal);
	vec2 guv = v_world_pos.xz;
	vec4 ground = texture(detail_tex, vec3(guv * 0.27, 0.0));
	float patches = texture(detail_tex, vec3(guv * 0.019 + 0.37, 1.0)).a;
	float grain = dot(ground, v_weights);
	float strength = dot(vec4(0.3, 0.15, 0.07, 0.34), v_weights);
	albedo *= (1.0 + (grain - 0.5) * strength) * mix(0.93, 1.06, patches);
	albedo *= mix(vec3(1.0), vec3(1.07, 1.02, 0.84), v_weights.x * smoothstep(0.55, 0.95, patches) * 0.6);
	vec3 wv = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = albedo;
	EMISSION = hemisphere(wn) * albedo * RECIPROCAL_PI + sky_ibl(wn, wv, albedo, 0.9, 0.0);
	ROUGHNESS = 0.9;
	METALLIC = 0.0;
}

void light() {
	float nl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	vec3 irradiance = ATTENUATION * LIGHT_COLOR * sun_scale * nl;
	DIFFUSE_LIGHT += irradiance * RECIPROCAL_PI;
	SPECULAR_LIGHT += irradiance * pbr_ggx_dielectric(NORMAL, LIGHT, VIEW, nl, ROUGHNESS);
}
