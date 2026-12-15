// A glint running across one piece of a shoulder board (live .rr-shine): a bright leaning band, seen only
// where the piece's own picture is solid.
shader_type canvas_item;

uniform float at = 0.0;   // 0..1 across

void fragment() {
	// The band: 40% of the frame wide, from 60% of itself before the frame to 260%, skewed -18 degrees.
	float x = UV.x - 0.4 * mix(-0.6, 2.6, at) - (0.5 - UV.y) * 0.3249;
	float k = x / 0.4;
	float shine = (k <= 0.0 || k >= 1.0) ? 0.0 : 1.0 - abs(k - 0.5) * 2.0;
	COLOR = vec4(1.0, 1.0, 1.0, texture(TEXTURE, UV).a * shine * 0.85 * COLOR.a);
}
