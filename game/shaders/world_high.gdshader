// Island scenery on High quality (worldMaterial.ts shading "standard"): MeshStandardMaterial
// (roughness 0.9, metalness 0) with GGX sun/flash glints and skyEnvironment IBL.
shader_type spatial;
render_mode cull_back, depth_draw_opaque, diffuse_lambert;
#define WORLD_WIND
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
	vec3 albedo = COLOR.rgb;
	vec3 wn = normalize(v_world_normal);
	int sid = int(v_custom.x + 0.5);
	vec4 s = surf[sid];
	vec3 an = abs(wn);
	vec2 duv = sid == 17 ? (an.x > an.z ? v_world_pos.zy : v_world_pos.xy) : v_world_pos.xz + v_world_pos.y * vec2(0.47, 0.61);
	vec4 texel = texture(detail_tex, vec3(duv * s.x, s.z));
	float grain = channel_of(texel, int(s.w + 0.5));
	albedo *= 1.0 + (grain - 0.5) * 2.0 * s.y;
	float occlusion = mix(0.72, 1.0, smoothstep(0.0, 1.4, v_world_pos.y));
	albedo *= mix(1.0, occlusion, 1.0 - clamp(wn.y, 0.0, 1.0));
	vec3 n = wn;
	if (smooth_surf[sid] < 0.5) {
		// Low-poly facets for everything built (three.js flatShading).
		n = normalize(cross(dFdx(v_world_pos), dFdy(v_world_pos)));
		if (dot(n, CAMERA_POSITION_WORLD - v_world_pos) < 0.0) n = -n;
	}
	vec3 wv = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ALBEDO = albedo;
	EMISSION = hemisphere(n) * albedo * RECIPROCAL_PI + sky_ibl(n, wv, albedo, 0.9, 0.0);
	ROUGHNESS = 0.9;
	METALLIC = 0.0;
}

void light() {
	float nl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	vec3 irradiance = ATTENUATION * LIGHT_COLOR * sun_scale * nl;
	DIFFUSE_LIGHT += irradiance * RECIPROCAL_PI;
	SPECULAR_LIGHT += irradiance * pbr_ggx_dielectric(NORMAL, LIGHT, VIEW, nl, ROUGHNESS);
}
