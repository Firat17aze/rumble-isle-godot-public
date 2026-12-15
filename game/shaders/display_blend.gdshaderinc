#ifdef FX_STAGE
// A menu's effect stage (fx_stage.gd): its own see-through picture, with nothing under it. Everything in it
// is unshaded and writes DISPLAY colours, so pieces blend just as on live's canvas (premultiplied; additive
// ones in shaders with blend_add: their alpha adds up as three's does). ACESFilmic, as those stages use.
uniform float stage_exposure = 1.08;
const vec3 fx_under = vec3(0.5);
const float fx_exposure = 1.0;
vec3 fx_encode(vec3 c) {
	c = clamp(c, 0.0, 1.0);
	return mix(1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, c * 12.92, lessThanEqual(c, vec3(0.0031308)));
}
vec3 fx_display(vec3 c) {
	c = max(c, vec3(0.0)) * stage_exposure / 0.6;
	c = vec3(dot(c, vec3(0.59719, 0.35458, 0.04823)), dot(c, vec3(0.07600, 0.90834, 0.01566)), dot(c, vec3(0.02840, 0.13383, 0.83777)));
	c = (c * (c + 0.0245786) - 0.000090537) / (c * (0.983729 * c + 0.4329510) + 0.238081);
	return fx_encode(vec3(dot(c, vec3(1.60475, -0.53108, -0.07367)), dot(c, vec3(-0.10208, 1.10813, -0.00605)), dot(c, vec3(-0.00327, -0.07276, 1.07602))));
}
vec3 fx_fog(vec3 display, float depth) {
	return display;
}
vec3 fx_stacked(vec4 stack) {
	return fx_under;
}
vec4 fx_over_on(vec3 d, float a, vec3 under) {
	return vec4(d * a, a);
}
vec4 fx_over(vec3 d, float a) {
	return vec4(d * a, a);
}
vec4 fx_add(vec3 d, float a) {
	float root = sqrt(a);
	return vec4(d * root, root);
}
vec4 fx_add_on(vec3 d, float a, vec3 under) {
	return fx_add(d, a);
}
vec4 fx_premultiplied(vec3 d, float a) {
	return vec4(d, a);
}
float fx_alpha(vec3 scene, float a) {
	return a;
}
#else
// three.js draws straight to its sRGB canvas: see-through pieces are tone mapped one by one and
// blended in DISPLAY colours. Godot blends in scene light and tone maps afterwards, which leaves
// flashes, rings, glows and scorch marks visibly weaker. These give, over ground of the colour `fx_under`
// (what lies under the view's middle: match_view.gd _apply_fx_under), exactly what live shows there, and
// nearly that over anything else. For shaders with blend_premul_alpha and fog_disabled; unshaded ones.
global uniform vec3 fx_under;      // display (sRGB) colour under the effects
global uniform float fx_exposure;  // scene light -> NeutralToneMapping's input
global uniform vec3 fx_fog_color;  // display colour
global uniform vec2 fx_fog_range;  // begin, end

vec3 fx_encode(vec3 c) {
	c = clamp(c, 0.0, 1.0);
	return mix(1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, c * 12.92, lessThanEqual(c, vec3(0.0031308)));
}

vec3 fx_decode(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThanEqual(c, vec3(0.04045)));
}

/** What live's canvas shows of scene light (NeutralToneMapping, then sRGB). */
vec3 fx_display(vec3 c) {
	c *= fx_exposure;
	float x = min(c.r, min(c.g, c.b));
	c -= x < 0.08 ? x - 6.25 * x * x : 0.04;
	float peak = max(c.r, max(c.g, c.b));
	if (peak >= 0.76) {
		float shown = 1.0 - 0.0576 / (peak + 0.24 - 0.76);
		c *= shown / peak;
		c = mix(c, vec3(shown), 1.0 - 1.0 / (0.15 * (peak - shown) + 1.0));
	}
	return fx_encode(c);
}

/** The scene light that ends up as this display colour (fx_display backwards; pure white as near as it gets). */
vec3 fx_scene(vec3 d) {
	vec3 c = min(fx_decode(clamp(d, 0.0, 1.0)), vec3(0.97));
	float shown = max(c.r, max(c.g, c.b));
	if (shown >= 0.76) {
		float peak = 0.0576 / (1.0 - shown) - 0.24 + 0.76;
		float g = 1.0 - 1.0 / (0.15 * (peak - shown) + 1.0);
		c = max((c - shown * g) / (1.0 - g), vec3(0.0)) * peak / shown;
	}
	float x = min(c.r, min(c.g, c.b));
	c += x < 0.04 ? sqrt(x / 6.25) - x : 0.04;
	return c / fx_exposure;
}

/** The colour under a piece that lies on others (fxScene.ts `stack`: rgb on top, a = share of the ground). */
vec3 fx_stacked(vec4 stack) {
	return clamp(fx_under * stack.a + stack.rgb, vec3(0.03), vec3(0.97));
}

vec3 fx_fog(vec3 display, float depth) {
	return mix(display, fx_fog_color, smoothstep(fx_fog_range.x, fx_fog_range.y, depth));
}

/** How to land on `target` from the ground's colour when `keep` of the ground should show: rgb to add, alpha. */
vec4 fx_land(vec3 target, float keep, vec3 under) {
	vec3 to = fx_scene(target);
	vec3 from = fx_scene(under);
	keep = min(keep, min(1.0, min(to.r / from.r, min(to.g / from.g, to.b / from.b))));
	return vec4(to - keep * from, 1.0 - keep);
}

/** Normal blending of a display colour. */
vec4 fx_over_on(vec3 d, float a, vec3 under) {
	vec3 target = mix(under, d, a);
	// The same change of the ground must still show through as much: the display curve's slope.
	const vec3 luma = vec3(0.3, 0.55, 0.15);
	return fx_land(target, (1.0 - a) * pow(dot(target, luma) / dot(under, luma), 1.2), under);
}
vec4 fx_over(vec3 d, float a) {
	return fx_over_on(d, a, fx_under);
}

/** Additive blending of a display colour. (Not to pure white: that takes so much light that anything
 *  darker than the ground under it would turn white too.) */
vec4 fx_add_on(vec3 d, float a, vec3 under) {
	return fx_land(min(min(under + d * a, vec3(0.99)), max(under + 0.02, vec3(0.965))), 1.0, under);
}
vec4 fx_add(vec3 d, float a) {
	return fx_add_on(d, a, fx_under);
}

/** The alpha a lit piece of about this scene light needs in Godot's blending to look like live's `a`. */
float fx_alpha(vec3 scene, float a) {
	scene = min(scene, vec3(3.0));
	vec3 from = fx_scene(fx_under);
	vec3 span = scene - from;
	float size = dot(span, span);
	if (size < 0.0004) return a;
	return clamp(dot(fx_scene(mix(fx_under, fx_display(scene), a)) - from, span) / size, a * 0.35, 1.0);
}
/** Premultiplied blending (CustomBlending: one, one minus alpha). */
vec4 fx_premultiplied(vec3 d, float a) {
	vec3 target = min(d + (1.0 - a) * fx_under, vec3(1.0));
	const vec3 luma = vec3(0.3, 0.55, 0.15);
	return fx_land(target, (1.0 - a) * pow(dot(target, luma) / dot(fx_under, luma), 1.2), fx_under);
}
#endif
