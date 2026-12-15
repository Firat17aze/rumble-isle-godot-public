// three.js r184 MeshStandardMaterial under the match lights (see world.gdshader for the light
// setup): Lambert diffuse + GGX specular from the sun, hemisphere light as indirect diffuse only
// (no environment map in the match). Colours are linear (pass Vector3, not Color).

uniform sampler2D albedo_map : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_map = false;
uniform bool use_vertex_color = false;
uniform vec3 base_color = vec3(1.0);
uniform float roughness_value = 0.82;
uniform float metalness_value = 0.0;
uniform vec3 hemi_sky = vec3(0.76, 0.84, 1.0);
uniform vec3 hemi_ground = vec3(0.16, 0.2, 0.1);
uniform float hemi_intensity = 1.75;
// The time of day (match_view.gd, from the live day/night keys): this hemisphere's colours and
// strength as a share of the morning's (1 outside a match).
global uniform vec3 day_sky;
global uniform vec3 day_ground;
global uniform float day_hemi;
#ifndef FX_STAGE
#include "res://shaders/sky_env.gdshaderinc"
#endif
uniform float sun_scale = 1.0;
/** three emissive x emissiveIntensity (storm glow, hit flash, glowing parts), linear. */
uniform vec3 emissive = vec3(0.0);
/** three emissiveMap (the glowing canopies' accents), sRGB: emissive x its colour. */
uniform sampler2D emissive_map : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_emissive_map = false;
/** MeshLambertMaterial: diffuse only. */
uniform bool no_specular = false;
/** three flatShading: facet normals from screen derivatives. */
uniform bool flat_shading = false;
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset = vec2(0.0);
/** A picture file drawn on three's upright UVs (fx_scene.gd). */
uniform bool flip_v = false;
uniform float opacity = 1.0;

varying vec3 v_world_normal;
#ifdef ACTOR_FX
// On a body or its gun, per actor (actor_views.gd): storm glow (0 or 1), the storm's scan line
// (amount, height; stormScan.ts), unused.
instance uniform vec4 body_fx = vec4(0.0);
varying float v_fx_height;
#endif
#ifdef FACE
#include "res://shaders/face.gdshaderinc"
#endif
#ifdef RANK_BOARD
/** What each part is made of: R its height, G roughness, B metalness. */
uniform sampler2D surface_map : filter_linear_mipmap_anisotropic, repeat_disable;
// (rankBoards.ts BOARD_LOD_BIAS: the marks stay crisp at the few pixels a board covers; BUMP_SCALE.)
const float BOARD_LOD_BIAS = -0.85;
const float BOARD_BUMP = 1.4;
/** three bumpmap_pars_fragment: dHdxy_fwd and perturbNormalArb (bumps are screen-space, whatever the board's size). */
vec3 board_normal(vec2 uv, vec3 at, vec3 n, float facing) {
	float here = texture(surface_map, uv).r;
	vec2 slope = vec2(texture(surface_map, uv + dFdx(uv)).r - here, texture(surface_map, uv + dFdy(uv)).r - here) * BOARD_BUMP;
	vec3 sx = normalize(dFdx(at));
	vec3 sy = normalize(dFdy(at));
	vec3 r1 = cross(sy, n);
	vec3 r2 = cross(n, sx);
	float det = dot(sx, r1) * facing;
	vec3 grad = sign(det) * (slope.x * r1 + slope.y * r2);
	return normalize(abs(det) * n - grad);
}
#endif
#ifdef DISPLAY_ALPHA
#include "res://shaders/display_blend.gdshaderinc"
#endif

#ifdef FX_STAGE
// An effect stage's own lights (three's directional ones: where they come from, colour x intensity).
uniform vec3 stage_from[3];
uniform vec3 stage_light[3];
#endif

#ifdef INSTANCE_GLOW
// Pooled effect pieces (fx_scene.gd): each instance's own glow in its custom data.
varying vec3 v_glow;
#endif
#ifdef CLIP_BELOW
// fxSetPieces.ts clippedModelMaterial: nothing below this height (under the water, the ground).
uniform float clip_y = -1000.0;
varying float v_height;
#endif
#ifdef REX_LEDGE_CLIP
// rexPeekScene.ts: front-pass depth occluder (box x <= frontX, y <= cutY + upper ray blocker).
uniform vec3 ledge_cam = vec3(3.65, 1.84, 0.0);
uniform vec2 ledge_cut = vec2(0.345, 1.257);
varying vec3 v_ledge_world;
#endif
#ifdef FALLEN
// eliminationFx.ts ensureVictimRig's patch: stone rising from the feet, its cracks, a grey moment.
uniform float stone = -1.0;
uniform mat4 to_rest = mat4(1.0);
uniform float grey = 0.0;
uniform float crack = 0.0;
// characterExpressions.ts: a painted face over the head's quarter of the atlas.
uniform sampler2D face_map : source_color, filter_linear_mipmap;
uniform float face_amount = 0.0;
varying vec3 v_bind;
float stone_mask(vec3 p, float level) {
	float wave = sin(p.x * 16.0 + p.z * 11.0) * 0.055 + cos(p.z * 21.0 - p.x * 9.0) * 0.035;
	return 1.0 - smoothstep(level - 0.065, level + 0.065, p.y + wave);
}
float crack_mask(vec3 p, float pet) {
	float c1 = abs(sin(p.x * 13.5 + sin(p.y * 8.0) * 1.45) + cos(p.y * 10.5 + p.z * 12.0));
	float c2 = abs(sin(p.z * 16.0 - p.y * 11.5) + cos(p.x * 14.0 + p.y * 7.5));
	return max(1.0 - smoothstep(0.03, 0.14, c1), 1.0 - smoothstep(0.025, 0.12, c2)) * smoothstep(0.32, 0.85, pet);
}
#endif

#ifdef SKIN_SHINE
// A skinned gun (live rendering/weapons/models.ts addShine, WEAPON_SHINE): a light band sweeps
// along the gun, the pattern's marks (glow_map, red) glow and pulse, the base pixels fade to a
// second colour or cycle the rainbow along the gun, a legendary's pattern drifts. Live's shared
// shine clock is the renderer's seconds: TIME here.
uniform float shine_strength = 0.0;
uniform sampler2D glow_map : filter_linear_mipmap, repeat_enable;
uniform bool use_marks = false;
uniform bool use_glow = false;
uniform vec3 glow_color = vec3(0.0);
/** 0 none, 1 fade to fade_color, 2 rainbow. */
uniform int tint_mode = 0;
uniform vec3 fade_color = vec3(0.0);
uniform vec2 tint_span = vec2(0.0, 1.0);
uniform bool flow = false;
/** period, sweep, from, to. */
uniform vec4 sweep_a = vec4(2.6, 0.55, -0.9, 1.65);
/** width, glow, pulse, flow (tiles a second). */
uniform vec4 sweep_b = vec4(0.09, 0.55, 0.45, 0.12);
/** turns, period, saturation, value. */
uniform vec4 chroma_look = vec4(1.5, 4.0, 0.78, 1.0);
uniform float fade_from = 0.3;
varying vec2 v_shine;
#endif

float d_ggx(float alpha, float nh) {
	float a2 = alpha * alpha;
	float d = nh * nh * (a2 - 1.0) + 1.0;
	return a2 / (PI * d * d);
}

float v_smith(float alpha, float nl, float nv) {
	float a2 = alpha * alpha;
	float gv = nl * sqrt(a2 + (1.0 - a2) * nv * nv);
	float gl = nv * sqrt(a2 + (1.0 - a2) * nl * nl);
	return 0.5 / max(gv + gl, 1e-6);
}

#ifdef CANOPY_FOLD
#include "res://shaders/canopy_fold.gdshaderinc"
#endif

void vertex() {
#ifdef CANOPY_FOLD
	vec3 fold_v = VERTEX;
	vec3 fold_n = NORMAL;
	canopy_fold(fold_v, fold_n, CUSTOM0.x);
	VERTEX = fold_v;
	NORMAL = fold_n;
#endif
#ifdef SKIN_SHINE
	// vShine = position.xy: the weapon frame (muzzle +X, up +Y), before any transform.
	v_shine = VERTEX.xy;
#endif
#ifdef INSTANCE_GLOW
	v_glow = INSTANCE_CUSTOM.rgb;
#endif
#ifdef FALLEN
	// Live uses the rest pose's height; here the body as it stands, in its own frame (skinning has
	// run): the same on Petrify's upright statue, the only look that turns to stone.
	v_bind = (to_rest * vec4(VERTEX, 1.0)).xyz;
#endif
#ifdef RAVEN_WINGS
	// fxPremiumEffects.ts: a rigid body, each wing beating about its shoulder (custom a: its beat).
	float wing = -sign(VERTEX.z) * sin(INSTANCE_CUSTOM.a) * 0.72 * smoothstep(0.10, 0.24, abs(VERTEX.z));
	NORMAL = vec3(NORMAL.x, NORMAL.y * cos(wing) - NORMAL.z * sin(wing), NORMAL.y * sin(wing) + NORMAL.z * cos(wing));
	float reach = max(abs(VERTEX.z) - 0.12, 0.0);
	float flap = sin(INSTANCE_CUSTOM.a) * 0.72;
	VERTEX = vec3(VERTEX.x, VERTEX.y + reach * sin(flap), sign(VERTEX.z) * (min(abs(VERTEX.z), 0.12) + reach * cos(flap)));
#endif
#ifdef CLIP_BELOW
	v_height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
#endif
#ifdef REX_LEDGE_CLIP
	v_ledge_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
#endif
#ifdef ACTOR_FX
	v_fx_height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
#endif
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_world_normal = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
#ifdef CLIP_BELOW
	if (v_height < clip_y) discard;
#endif
#ifdef REX_LEDGE_CLIP
	if (v_ledge_world.x <= ledge_cut.x || (v_ledge_world.y - ledge_cam.y) * (ledge_cam.x - ledge_cut.x) >= (ledge_cut.y - ledge_cam.y) * (ledge_cam.x - v_ledge_world.x)) discard;
#endif
	vec3 albedo = base_color;
	vec2 map_uv = UV * uv_scale + uv_offset;
	if (flip_v) map_uv.y = 1.0 - map_uv.y;
#ifdef SKIN_SHINE
	if (flow) map_uv.x -= TIME * sweep_b.w;
#endif
#ifdef FACE
	albedo = face_colour(albedo, albedo_map, map_uv);
#elif defined(RANK_BOARD)
	map_uv = clamp(map_uv, vec2(0.004, 0.009), vec2(0.996, 0.991));
	vec3 painted = texture(albedo_map, map_uv, BOARD_LOD_BIAS).rgb;
	vec3 made_of = texture(surface_map, map_uv).rgb;
	albedo *= painted;
#else
	if (use_map) albedo *= texture(albedo_map, map_uv).rgb;
#endif
#ifdef SKIN_SHINE
	// (After the map, before vertex colours: three's map_fragment hook.)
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
#ifdef FALLEN
	vec2 face_uv = map_uv * 2.0;
	vec4 painted = textureGrad(face_map, face_uv, dFdx(face_uv), dFdy(face_uv));
	if (map_uv.x < 0.5 && map_uv.y < 0.5) albedo = mix(albedo, painted.rgb, painted.a * face_amount);
#endif
	if (use_vertex_color) albedo *= COLOR.rgb;
#ifdef FALLEN
	float petrified = stone_mask(v_bind, stone);
	float edge = smoothstep(0.02, 0.35, petrified) * (1.0 - smoothstep(0.6, 0.98, petrified));
	float lines = crack_mask(v_bind, petrified);
	float grain = 0.93 + 0.09 * sin(v_bind.x * 28.0 + v_bind.y * 23.0) * cos(v_bind.z * 26.0);
	float luminance = dot(albedo, vec3(0.299, 0.587, 0.114));
	vec3 stone_col = vec3(0.42, 0.46, 0.50) * (0.56 + luminance * 0.76) * grain;
	stone_col = mix(stone_col, vec3(0.76, 0.82, 0.87), edge * 0.72);
	stone_col = mix(stone_col, vec3(0.13, 0.16, 0.20), lines * (0.85 - crack * 0.65));
	albedo = mix(albedo, vec3(luminance * 0.62 + 0.13), grey);
	albedo = mix(albedo, stone_col, petrified);
#endif
	vec3 wn = normalize(v_world_normal) * (FRONT_FACING ? 1.0 : -1.0);
	if (flat_shading) {
		vec3 fn = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
		fn *= dot(fn, VERTEX) > 0.0 ? -1.0 : 1.0; // (the side seen, whichever way the screen's y runs)
		NORMAL = fn;
		wn = normalize((INV_VIEW_MATRIX * vec4(fn, 0.0)).xyz);
	}
#ifdef RANK_BOARD
	NORMAL = board_normal(map_uv, VERTEX, normalize(NORMAL), FRONT_FACING ? 1.0 : -1.0);
	wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 diffuse = albedo * (1.0 - made_of.b);
#else
	vec3 diffuse = albedo * (1.0 - metalness_value);
#endif
	ALBEDO = albedo;
	float w = 0.5 * wn.y + 0.5;
	vec3 glow = emissive;
#ifdef INSTANCE_GLOW
	glow += v_glow;
#endif
#ifdef FALLEN
	if (crack > 0.001) glow += vec3(0.48, 0.88, 1.0) * lines * crack * 1.1;
#endif
#ifdef ACTOR_FX
	// STORM_BODY_EMISSIVE (0x1a8cff) at 0.22; the line: a bright core (0xd8fbff) in a blue band.
	glow = mix(glow, vec3(0.010330, 0.262251, 1.0) * 0.22, body_fx.x);
	float storm_gap = abs(v_fx_height - body_fx.z);
	glow += body_fx.y * (vec3(0.010330, 0.262251, 1.0) * 1.6 * step(storm_gap, 0.24) + vec3(0.686685, 0.964686, 1.0) * 2.0 * step(storm_gap, 0.07));
#endif
#ifdef RANK_BOARD
	glow *= painted;
	// (dithering_fragment: in display colours there; here its share of light, near enough on a bright edge.)
	float glint_at = (map_uv.x + (1.0 - map_uv.y) * 0.42) - (fract(TIME * 0.19) * 2.6 - 0.6);
	glow += vec3(1.0, 0.92, 0.70) * exp(-glint_at * glint_at * 90.0) * 0.18 * made_of.b * max(0.25, dot(albedo, vec3(0.333)));
#else
	if (use_emissive_map) glow *= texture(emissive_map, UV * uv_scale + uv_offset).rgb;
#endif
#ifdef SKIN_SHINE
	float shine_at = mod(TIME, sweep_a.x) / sweep_a.y;
	float head = mix(sweep_a.z, sweep_a.w, shine_at);
	float band = 1.0 - smoothstep(0.0, sweep_b.x, abs(v_shine.x + v_shine.y * 0.6 - head));
	glow += vec3(band * shine_strength * step(shine_at, 1.0));
	if (use_glow) glow += glow_color * texture(glow_map, map_uv).r * (sweep_b.y + sweep_b.z * sin(TIME * 3.0));
#endif
#ifdef FX_STAGE
	EMISSION = mix(hemi_ground, hemi_sky, w) * hemi_intensity * diffuse / PI + glow;
#else
	EMISSION = mix(hemi_ground * day_ground, hemi_sky * day_sky, w) * hemi_intensity * day_hemi * diffuse / PI + glow;
#endif
	ROUGHNESS = roughness_value;
	METALLIC = metalness_value;
#ifdef RANK_BOARD
	ROUGHNESS = made_of.g;
	METALLIC = made_of.b;
#endif
#ifndef FX_STAGE
	if (day_env > 0.0 && !no_specular) {
		vec3 wv = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
		EMISSION += sky_ibl(wn, wv, albedo, ROUGHNESS, METALLIC);
	}
#endif
#ifdef USE_ALPHA
	// Instanced transparent marks (MarkBatch lit): per-instance opacity in the colour's alpha.
#ifdef SOLID_COLOR
	ALPHA = opacity;
#else
	ALPHA = COLOR.a * opacity;
#endif
#ifdef INSTANCE_GLOW
	if (use_map) ALPHA *= texture(albedo_map, map_uv).a;
#endif
#ifdef DISPLAY_ALPHA
	// What it will look like lit by the day (sun from above, the sky), to blend as live's canvas does.
#ifdef FX_STAGE
	vec3 lit = EMISSION;
	for (int i = 0; i < 3; i++) {
		vec3 l = normalize((VIEW_MATRIX * vec4(stage_from[i], 0.0)).xyz);
		vec3 irradiance = stage_light[i] * clamp(dot(NORMAL, l), 0.0, 1.0);
		lit += irradiance * diffuse / PI;
		if (!no_specular) {
			vec3 h = normalize(l + VIEW);
			float r = max(roughness_value, 0.0525);
			vec3 f0 = mix(vec3(0.04), albedo, metalness_value);
			vec3 f = f0 + (1.0 - f0) * pow(1.0 - clamp(dot(VIEW, h), 0.0, 1.0), 5.0);
			lit += irradiance * f * v_smith(r * r, clamp(dot(NORMAL, l), 0.0, 1.0), clamp(abs(dot(NORMAL, VIEW)), 1e-4, 1.0)) * d_ggx(r * r, clamp(dot(NORMAL, h), 0.0, 1.0));
		}
	}
	vec4 land = fx_over(fx_display(lit), clamp(ALPHA, 0.0, 1.0));
	EMISSION = vec3(0.0);
	ALBEDO = land.rgb;
	ALPHA = land.a;
	PREMUL_ALPHA_FACTOR = 1.0;
#else
	ALPHA = fx_alpha(albedo * (vec3(0.75) + hemi_sky * day_sky * hemi_intensity * day_hemi / PI) * 0.8 + glow, ALPHA);
#endif
#endif
#endif
}

#ifndef FX_STAGE
void light() {
	float nl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	vec3 irradiance = ATTENUATION * LIGHT_COLOR * sun_scale * nl;
	// Godot multiplies DIFFUSE_LIGHT by ALBEDO; three's diffuse colour is albedo x (1 - metalness).
	DIFFUSE_LIGHT += irradiance * (1.0 - METALLIC) / PI;
	if (!no_specular) {
		vec3 h = normalize(LIGHT + VIEW);
		float nv = clamp(abs(dot(NORMAL, VIEW)), 1e-4, 1.0);
		float nh = clamp(dot(NORMAL, h), 0.0, 1.0);
		float vh = clamp(dot(VIEW, h), 0.0, 1.0);
		float r = max(ROUGHNESS, 0.0525);
		float alpha = r * r;
		vec3 f0 = mix(vec3(0.04), ALBEDO, METALLIC);
		vec3 f = f0 + (1.0 - f0) * pow(1.0 - vh, 5.0);
		SPECULAR_LIGHT += irradiance * f * v_smith(alpha, nl, nv) * d_ggx(alpha, nh);
	}
}
#endif
