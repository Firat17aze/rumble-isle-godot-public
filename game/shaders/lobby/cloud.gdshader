// A painted cloud card (beachSky.ts cloudSprite), facing the camera, in the haze like the hills.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, skip_vertex_transform;

uniform sampler2D card : source_color, filter_linear;

void vertex() {
	// A billboard: the quad's corners laid out in view space around its centre.
	vec3 centre = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec2 scale = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	VERTEX = centre + vec3(VERTEX.xy * scale, 0.0);
}

void fragment() {
	vec4 c = texture(card, UV);
	ALBEDO = c.rgb;
	ALPHA = c.a;
}
