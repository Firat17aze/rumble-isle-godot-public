// The chest opening's materials (three.js r184 as WebGL draws them on live's see-through canvas;
// rendering/chests/chestOpening.ts): each surface is lit, tone mapped (ACES, exposure 1.15) and sRGB
// encoded on its own, and blending happens on the encoded colours, so the picture is drawn unshaded
// into a viewport whose values are display colours already (chest_composite.gdshader lays it on the
// page). The stage's lights: hemisphere white / 6b5a4a 1.6, key white 2.4 from (2.5, 4, 5), rim
// cfe8ff 1.2 from (-3, 2, -2), and the point light inside the chest (reach 8, decay 1.6).
//   COLOR: the instance's colour (linear) and opacity, times the vertex colour; INSTANCE_CUSTOM: a
//   world clipping plane (normal, constant; 0: none). Defines: LIT, ADD, MIX, SKIN_SHINE, RAYS.

uniform sampler2D albedo_map : filter_linear_mipmap, repeat_enable;
uniform bool use_map = false;
/** The map is an alpha map (the painted glows: white). */
uniform bool alpha_only = false;
uniform bool tone_mapped = true;
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset = vec2(0.0);
uniform float opacity = 1.0;

#ifdef LIT
uniform float roughness_value = 0.6;
uniform float metalness_value = 0.0;
uniform vec3 emissive = vec3(0.0);
uniform bool flat_shading = false;
// (Set on every material at once by chest_stage.gd: the light inside the chest.)
global uniform vec3 chest_light_at;
global uniform vec3 chest_light;
#endif

#ifdef SKIN_SHINE
uniform float shine_strength = 0.0;
uniform sampler2D glow_map : filter_linear_mipmap, repeat_enable;
uniform bool use_marks = false;
uniform bool use_glow = false;
uniform vec3 glow_color = vec3(0.0);
uniform int tint_mode = 0;
uniform vec3 fade_color = vec3(0.0);
uniform vec2 tint_span = vec2(0.0, 1.0);
uniform bool flow = false;
uniform vec4 sweep_a = vec4(2.6, 0.55, -0.9, 1.65);
uniform vec4 sweep_b = vec4(0.09, 0.55, 0.45, 0.12);
uniform vec4 chroma_look = vec4(1.5, 4.0, 0.78, 1.0);
uniform float fade_from = 0.3;
varying vec2 v_shine;
#endif

varying vec3 v_world;
varying vec3 v_normal;
varying flat vec4 v_plane;

void vertex() {
#ifdef SKIN_SHINE
	v_shine = VERTEX.xy;
#endif
	vec4 world = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_world = world.xyz;
	// (The inverse transpose: the chest squashes unevenly.)
	mat3 m = mat3(MODEL_MATRIX);
	v_normal = mat3(cross(m[1], m[2]), cross(m[2], m[0]), cross(m[0], m[1])) * NORMAL;
	v_plane = INSTANCE_CUSTOM;
	VERTEX = (VIEW_MATRIX * world).xyz;
}

vec3 to_srgb(vec3 c) {
	c = clamp(c, 0.0, 1.0);
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

// three's ACESFilmicToneMapping.
vec3 aces(vec3 c) {
	c *= 1.15 / 0.6;
	c = mat3(vec3(0.59719, 0.07600, 0.02840), vec3(0.35458, 0.90834, 0.13383), vec3(0.04823, 0.01566, 0.83777)) * c;
	c = (c * (c + 0.0245786) - 0.000090537) / (c * (0.983729 * c + 0.4329510) + 0.238081);
	return clamp(mat3(vec3(1.60475, -0.10208, -0.00327), vec3(-0.53108, 1.10813, -0.07276), vec3(-0.07367, -0.00605, 1.07602)) * c, 0.0, 1.0);
}

#ifdef LIT
vec3 shade(vec3 n, vec3 v, vec3 l, vec3 light, vec3 diffuse, vec3 f0, float alpha) {
	float nl = clamp(dot(n, l), 0.0, 1.0);
	vec3 h = normalize(l + v);
	float nv = clamp(dot(n, v), 0.0, 1.0);
	float nh = clamp(dot(n, h), 0.0, 1.0);
	float vh = clamp(dot(v, h), 0.0, 1.0);
	float a2 = alpha * alpha;
	vec3 f = f0 + (1.0 - f0) * pow(1.0 - vh, 5.0);
	float vis = 0.5 / max(nl * sqrt(a2 + (1.0 - a2) * nv * nv) + nv * sqrt(a2 + (1.0 - a2) * nl * nl), 1e-6);
	float dn = nh * nh * (a2 - 1.0) + 1.0;
	float d = a2 / (PI * dn * dn);
	return light * nl * (diffuse / PI + f * vis * d);
}
#endif

void fragment() {
	if (v_plane.xyz != vec3(0.0) && dot(v_plane.xyz, v_world) + v_plane.w < 0.0) discard;
	vec3 albedo = COLOR.rgb;
	float a = COLOR.a * opacity;
	vec2 map_uv = UV * uv_scale + uv_offset;
#ifdef SKIN_SHINE
	if (flow) map_uv.x -= TIME * sweep_b.w;
#endif
#ifdef RAYS
	// raysTexture: 16 wedges (42% of their turn each) fading out from the middle.
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float step_a = TAU / 16.0;
	float turn = abs(mod(atan(p.y, p.x) + step_a * 0.5, step_a) - step_a * 0.5) - PI / 16.0 * 0.42;
	float edge = turn * r;
	float px = length(fwidth(p)) * 0.7071;
	float fade = r < 0.18 ? mix(0.9, 0.75, r / 0.18) : (r < 0.62 ? mix(0.75, 0.18, (r - 0.18) / 0.44) : mix(0.18, 0.0, clamp((r - 0.62) / 0.38, 0.0, 1.0)));
	a *= clamp(0.5 - edge / max(px, 1e-5), 0.0, 1.0) * fade * step(r, 1.0);
#else
	if (use_map) {
		vec4 t = texture(albedo_map, map_uv);
		if (alpha_only) a *= t.r;
		else albedo *= to_linear(t.rgb);
	}
#endif
#ifdef SKIN_SHINE
	float tint_mark = use_marks ? texture(glow_map, map_uv).r : 0.0;
	if (tint_mode == 1) {
		float at = clamp((v_shine.x - tint_span.x) / (tint_span.y - tint_span.x), 0.0, 1.0);
		albedo = mix(albedo, fade_color, smoothstep(fade_from, 1.0, at) * (1.0 - tint_mark));
	} else if (tint_mode == 2) {
		float at = (v_shine.x - tint_span.x) / (tint_span.y - tint_span.x);
		float hue = fract(at * chroma_look.x - TIME / chroma_look.y);
		vec3 rgb = clamp(abs(mod(hue * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
		rgb = chroma_look.w * mix(vec3(1.0), rgb, chroma_look.z);
		albedo = mix(albedo, pow(rgb, vec3(2.2)), 1.0 - tint_mark);
	}
#endif
	vec3 col = albedo;
#ifdef LIT
	vec3 n = normalize(v_normal) * (FRONT_FACING ? 1.0 : -1.0);
	vec3 facet = normalize(cross(dFdx(v_world), dFdy(v_world)));
	vec3 v = normalize(CAMERA_POSITION_WORLD - v_world);
	if (dot(facet, v) < 0.0) facet = -facet;
	if (flat_shading) n = facet;
	// three: a curved surface's roughness grows with how fast its normal turns under the pixel.
	vec3 dxy = flat_shading ? vec3(0.0) : max(abs(dFdx(normalize(v_normal))), abs(dFdy(normalize(v_normal))));
	float rough = min(max(roughness_value, 0.0525) + max(max(dxy.x, dxy.y), dxy.z), 1.0);
	float alpha = rough * rough;
	vec3 diffuse = albedo * (1.0 - metalness_value);
	vec3 f0 = mix(vec3(0.04), albedo, metalness_value);
	vec3 glow = emissive;
#ifdef SKIN_SHINE
	float shine_at = mod(TIME, sweep_a.x) / sweep_a.y;
	float head = mix(sweep_a.z, sweep_a.w, shine_at);
	float band = 1.0 - smoothstep(0.0, sweep_b.x, abs(v_shine.x + v_shine.y * 0.6 - head));
	glow += vec3(band * shine_strength * step(shine_at, 1.0));
	if (use_glow) glow += glow_color * texture(glow_map, map_uv).r * (sweep_b.y + sweep_b.z * sin(TIME * 3.0));
#endif
	const vec3 sky = vec3(1.0);
	const vec3 ground = vec3(0.147027, 0.102242, 0.068478);       // 6b5a4a
	col = mix(ground, sky, 0.5 * n.y + 0.5) * 1.6 * diffuse / PI + glow;
	col += shade(n, v, normalize(vec3(2.5, 4.0, 5.0)), vec3(2.4), diffuse, f0, alpha);
	col += shade(n, v, normalize(vec3(-3.0, 2.0, -2.0)), vec3(0.623960, 0.806952, 1.0) * 1.2, diffuse, f0, alpha);   // cfe8ff
	vec3 to_light = chest_light_at - v_world;
	float dist = max(length(to_light), 1e-4);
	float reach = clamp(1.0 - pow(dist / 8.0, 4.0), 0.0, 1.0);
	col += shade(n, v, to_light / dist, chest_light * reach * reach / max(pow(dist, 1.6), 0.01), diffuse, f0, alpha);
#endif
	vec3 shown = to_srgb(tone_mapped ? aces(col) : col);
#ifdef ADD
	// WebGL adds colour x alpha, and alpha; Godot's blend_add multiplies both by ALPHA once more.
	float root = sqrt(clamp(a, 0.0, 1.0));
	ALBEDO = shown * root;
	ALPHA = root;
#else
	ALBEDO = shown;
#ifdef MIX
	ALPHA = clamp(a, 0.0, 1.0);
#endif
#endif
}
