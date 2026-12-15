// The chest's picture on the page: its viewport holds display (sRGB) colours premultiplied, as live's
// WebGL canvas does (chest_common.gdshaderinc); a browser clamps both.
shader_type canvas_item;
render_mode blend_premul_alpha;
uniform float fade = 1.0;
void fragment() {
	COLOR = clamp(texture(TEXTURE, UV), 0.0, 1.0) * fade;
}
