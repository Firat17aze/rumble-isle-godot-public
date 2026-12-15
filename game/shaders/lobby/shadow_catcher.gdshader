// The sand under the hero (lobbyBackdrop.ts shadowCatcher, a ShadowMaterial 0x1b2a4a at 0.34):
// invisible but for the shadows falling on it. Drawn as a multiply over what is behind (the painted
// sand): 1 where the sun reaches, darker where it is blocked (Godot's shadow_to_opacity does not
// work in the Mobile renderer).
shader_type spatial;
render_mode blend_mul, depth_draw_never, ambient_light_disabled, specular_disabled, fog_disabled, cull_disabled;

// (0.34 in three.js; measured against the live lobby, its shadow reads as about this dark here)
uniform float strength = 0.62;
// The Mobile renderer keeps colour at half scale (RGB10A2 holding 0..2): a multiply of 2 is "none".
uniform float unity = 2.0;
uniform vec3 shade = vec3(0.0105, 0.0232, 0.0666);

void fragment() {
	ALBEDO = vec3(1.0);
}

void light() {
	// ATTENUATION carries the shadow (1 lit, 0 in shadow); no N.L: only the shadow shows.
	float a = strength * (1.0 - ATTENUATION);
	DIFFUSE_LIGHT += unity * mix(vec3(1.0), shade * 4.0, a);
}
