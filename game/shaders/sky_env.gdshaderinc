// Port of live arena.ts skyEnvironment (three.js PMREM + MeshStandardMaterial IBL, high quality only):
// a fixed sky-horizon-ground gradient plus a bright sun spot at SUN_OFFSET (-30, 52, 22), scaled by
// the time-of-day key's `environment` intensity (`day_env`: 0 on low/medium and outside a match).
global uniform float day_env;

// arena.ts skyEnvironment colours in linear space: 0x6aa6d8, 0xe4eef2, 0x58664a.
const vec3 ENV_SKY = vec3(0.144128, 0.381326, 0.686685);
const vec3 ENV_HORIZON = vec3(0.775822, 0.854993, 0.887923);
const vec3 ENV_GROUND = vec3(0.097587, 0.132868, 0.068478);
// Cosine-weighted hemisphere integrals of the gradient at y = +1, 0, -1.
const vec3 ENV_E_UP = vec3(0.2899, 0.4906, 0.7331);
const vec3 ENV_E_MID = vec3(0.3302, 0.4364, 0.5076);
const vec3 ENV_E_DOWN = vec3(0.1227, 0.1596, 0.0988);
// normalize(vec3(-30, 52, 22)); sun sphere r=0.9 at dist=9, linear colour (6, 5.6, 5) minus sky behind it.
const vec3 ENV_SUN_DIR = vec3(-0.469208, 0.813295, 0.344086);
const vec3 ENV_SUN_DIFF = vec3(5.782, 5.163, 4.290);

// Cosine-weighted hemisphere integral of skyEnvironment (exact at y = -1, 0, +1, plus sun spot).
vec3 sky_env_irradiance(vec3 n) {
	float y = clamp(n.y, -1.0, 1.0);
	vec3 grad = ENV_E_MID + 0.5 * (ENV_E_UP - ENV_E_DOWN) * y + 0.5 * (ENV_E_UP + ENV_E_DOWN - 2.0 * ENV_E_MID) * y * y;
	return grad + vec3(0.0579, 0.0517, 0.0430) * max(dot(n, ENV_SUN_DIR), 0.0);
}

// Roughness-filtered skyEnvironment radiance along reflection vector `r` (energy-conserving sun lobe).
vec3 sky_env_radiance(vec3 r, float roughness) {
	vec3 sharp = r.y >= 0.0
		? mix(ENV_HORIZON, ENV_SKY, pow(max(r.y, 0.0), 0.6))
		: mix(ENV_HORIZON, ENV_GROUND, min(1.0, -r.y * 3.0));
	float y = clamp(r.y, -1.0, 1.0);
	vec3 blur = ENV_E_MID + 0.5 * (ENV_E_UP - ENV_E_DOWN) * y + 0.5 * (ENV_E_UP + ENV_E_DOWN - 2.0 * ENV_E_MID) * y * y;
	float a = roughness * roughness;
	vec3 grad = mix(sharp, blur, a);
	float k = 0.00501 + 0.5 * a * a;
	float norm = 0.00501 / (k * max(1.0 - exp(-2.0 / k), 1e-4));
	vec3 sun = ENV_SUN_DIFF * norm * exp(max((dot(r, ENV_SUN_DIR) - 1.0) / k, -80.0));
	return grad + sun;
}

// three.js r184 RE_IndirectSpecular_Physical (DFGApprox + computeMultiscattering) + IBL diffuse.
vec3 sky_ibl(vec3 wn, vec3 wv, vec3 albedo, float roughness, float metalness) {
	if (day_env <= 0.0) {
		return vec3(0.0);
	}
	float nv = clamp(abs(dot(wn, wv)), 1e-4, 1.0);
	vec3 r = reflect(-wv, wn);
	const vec4 c0 = vec4(-1.0, -0.0275, -0.572, 0.022);
	const vec4 c1 = vec4(1.0, 0.0425, 1.04, -0.04);
	vec4 rr = roughness * c0 + c1;
	float a004 = min(rr.x * rr.x, exp2(-9.28 * nv)) * rr.x + rr.y;
	vec2 fab = vec2(-1.04, 1.04) * a004 + rr.zw;
	vec3 f0 = mix(vec3(0.04), albedo, metalness);
	vec3 single_scatter = f0 * fab.x + fab.y;
	float ess = fab.x + fab.y;
	float ems = 1.0 - ess;
	vec3 favg = f0 + (1.0 - f0) / 21.0;
	vec3 multi_scatter = single_scatter * favg / (1.0 - ems * favg) * ems;
	vec3 total_scatter = single_scatter + multi_scatter;
	vec3 rad = sky_env_radiance(r, roughness);
	vec3 irr = sky_env_irradiance(wn);
	vec3 spec = rad * single_scatter + irr * multi_scatter;
	vec3 diff = irr * albedo * (1.0 - metalness) * (1.0 - max(total_scatter.r, max(total_scatter.g, total_scatter.b)));
	return (diff + spec) * day_env;
}

// three.js r184 MeshStandardMaterial direct GGX specular for dielectric world surfaces (metalness = 0, f0 = 0.04).
float pbr_ggx_dielectric(vec3 n, vec3 l, vec3 v, float nl, float roughness) {
	vec3 h = l + v;
	float h2 = dot(h, h);
	if (h2 < 1e-8) {
		return 0.0;
	}
	h *= inversesqrt(h2);
	float nv = clamp(abs(dot(n, v)), 1e-4, 1.0);
	float nh = clamp(dot(n, h), 0.0, 1.0);
	float vh = clamp(dot(v, h), 0.0, 1.0);
	float r = max(roughness, 0.0525);
	float a2 = r * r;
	a2 *= a2;
	float d = nh * nh * (a2 - 1.0) + 1.0;
	float ggx_d = a2 / (PI * d * d);
	float gv = nl * sqrt(a2 + (1.0 - a2) * nv * nv);
	float gl = nv * sqrt(a2 + (1.0 - a2) * nl * nl);
	float smith_v = 0.5 / max(gv + gl, 1e-6);
	float f = 0.04 + 0.96 * pow(1.0 - vh, 5.0);
	return f * smith_v * ggx_d;
}
