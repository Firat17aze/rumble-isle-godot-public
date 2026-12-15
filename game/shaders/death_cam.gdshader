// The death cam drains the colour out of the moment (spectate.css: body[data-spectate="deathcam"]
// #game { filter: saturate(0.3) contrast(1.08) }, faded in and out over 600 ms). CSS filters work
// on the canvas's display values, as Godot's 2D does on its screen copy. `amount` 0..1 is the fade.
shader_type canvas_item;

uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform float amount = 0.0;

void fragment() {
	vec3 c = textureLod(screen, SCREEN_UV, 0.0).rgb;
	float s = mix(1.0, 0.3, amount);
	// Filter Effects saturate() matrix.
	vec3 o = vec3(
		(0.213 + 0.787 * s) * c.r + (0.715 - 0.715 * s) * c.g + (0.072 - 0.072 * s) * c.b,
		(0.213 - 0.213 * s) * c.r + (0.715 + 0.285 * s) * c.g + (0.072 - 0.072 * s) * c.b,
		(0.213 - 0.213 * s) * c.r + (0.715 - 0.715 * s) * c.g + (0.072 + 0.928 * s) * c.b);
	float k = mix(1.0, 1.08, amount);
	o = (o - 0.5) * k + 0.5;
	COLOR = vec4(clamp(o, 0.0, 1.0), 1.0);
}
