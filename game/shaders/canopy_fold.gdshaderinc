// A landed canopy folding down onto the ground (live rendering/systems/canopyCollapse.ts: planCollapse's
// restOf and wobble, collapseWing), per vertex on the GPU. The plan comes once from tools/sim/canopyFold.ts
// (scene_mirror.gd sets these), the age each frame. VERTEX is the wing as it flew (live's `inflated`), in
// the canopy's own frame; CUSTOM0.x its skin layer (aCanopyLayer). Off while fold_age < 0.
// Normals: live recomputes them from the folded mesh every frame; here the flying normal turns toward the
// pile's own (worked out from the same pile shape) as the fabric gathers in.
uniform float fold_age = -1.0;
uniform mat4 fold_inverse;
uniform vec2 fold_forward = vec2(1.0, 0.0);
uniform vec3 fold_pile;
uniform vec3 fold_drift;
uniform float fold_heap = 0.34;
uniform vec3 fold_billow;
uniform vec3 fold_up = vec3(0.0, 1.0, 0.0);
// fallSeconds, tipLead, trailingLag, jitter
uniform vec4 fold_timing = vec4(0.52, 0.09, 0.06, 0.04);
// rippleHeight, rippleSpeed, gatherSpan, gatherChord
uniform vec4 fold_shape = vec4(0.07, 9.0, 0.4, 0.55);
// half span, half chord
uniform vec2 fold_half = vec2(2.6, 1.0);

// restOf before its last step: where the point (x, z) of the fabric lies in the pile, in the world.
vec3 fold_rest_world(float x, float z, float skin) {
	float s = clamp(z / fold_half.x, -1.0, 1.0);
	float k = clamp(x / fold_half.y, -1.0, 1.0);
	float along = x * fold_shape.w + 0.12 * sin(z * 1.6 + 0.6) * (1.0 - 0.5 * abs(s));
	float span = z * fold_shape.z * (1.0 - 0.15 * abs(k)) + 0.06 * sin(x * 2.2);
	float folded = 0.7 + 0.3 * sin(z * 2.9 + x * 1.7);
	float height = 0.03 + fold_heap * (1.0 - s * s) * (0.6 + 0.4 * (1.0 - abs(k))) * folded + 0.035 * skin;
	vec2 right = vec2(-fold_forward.y, fold_forward.x);
	return vec3(fold_pile.x + fold_forward.x * along + right.x * span, fold_pile.y + height,
		fold_pile.z + fold_forward.y * along + right.y * span);
}

float fold_smoother(float x) {
	float c = clamp(x, 0.0, 1.0);
	return c * c * c * (c * (c * 6.0 - 15.0) + 10.0);
}

void canopy_fold(inout vec3 v, inout vec3 n, float skin) {
	if (fold_age < 0.0) return;
	float x = v.x;
	float z = v.z;
	vec3 target = (fold_inverse * vec4(fold_rest_world(x, z, skin) - fold_drift, 1.0)).xyz;
	float s = min(1.0, abs(z) / fold_half.x);
	float trailing = (1.0 - clamp(x / fold_half.y, -1.0, 1.0)) / 2.0;
	float wobble = 0.5 + 0.5 * sin(z * 1.9 + x * 1.3);
	float delay = fold_timing.y * (1.0 - s) + fold_timing.z * trailing + fold_timing.w * wobble;
	float k = (fold_age - delay) / fold_timing.x;
	if (k <= 0.0) return;
	float gather = 1.0 - pow(1.0 - min(1.0, k), 2.0);
	float fall = fold_smoother((k - 0.12) / 0.88);
	float mid = k < 1.0 ? sin(PI * k) : 0.0;
	float puff = mid * (1.0 - 0.4 * min(1.0, abs(z) / fold_half.x));
	float ripple = mid * fold_shape.x * sin(fold_age * fold_shape.y + z * 2.4);
	vec3 d = target - v;
	float drop = dot(d, fold_up);
	v = v + d * gather + fold_up * drop * (fall - gather) + fold_billow * puff + fold_up * ripple;
	// The pile's normal (up the pile's slope), on the side this skin faces.
	float e = 0.05;
	vec3 p0 = fold_rest_world(x, z, skin);
	vec3 px = fold_rest_world(x + e, z, skin) - p0;
	vec3 pz = fold_rest_world(x, z + e, skin) - p0;
	vec3 lying = normalize(cross(pz, px));
	if (lying.y < 0.0) lying = -lying;
	lying = normalize(mat3(fold_inverse) * lying);
	if (dot(n, fold_up) < 0.0) lying = -lying;
	n = normalize(mix(n, lying, gather));
}
