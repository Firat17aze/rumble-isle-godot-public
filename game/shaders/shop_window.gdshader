// A shop card's window (styles/shop.css .shop-card--item .shop-card__window and its featured, bundle
// and pack variants), drawn in sRGB as CSS does: radial-gradient(ellipse RX RY at CX CY, inner 0%,
// outer STOP), the ellipse's radii a fraction of the box; the card's inner corners (12 px: 14 less
// the 2 px border) rounded on the top only, or on none.
shader_type canvas_item;

uniform vec2 box_size = vec2(280.0, 220.0);   // CSS px
uniform float px_per_css = 2.0;
uniform vec3 inner = vec3(0.663, 0.333, 0.966);
uniform vec3 outer = vec3(0.518, 0.196, 0.941);
uniform vec2 center_at = vec2(0.5, 0.4);
uniform vec2 radii = vec2(0.82, 0.74);
uniform float stop = 0.78;
// A circle to the farthest corner instead of the ellipse (the packs: "circle at 40% 50%").
uniform bool farthest_circle = false;
uniform float top_radius = 12.0;


// The rect's modulate (the shop card's pop-in fades it): COLOR set below would drop it.
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec2 p = UV * box_size;
	vec2 c = center_at * box_size;
	float t;
	if (farthest_circle) {
		vec2 far = max(c, box_size - c);
		t = length(p - c) / length(far);
	} else {
		t = length((p - c) / (radii * box_size));
	}
	vec3 col = mix(inner, outer, clamp(t / stop, 0.0, 1.0));
	// The top corners.
	float a = 1.0;
	if (top_radius > 0.0 && p.y < top_radius) {
		vec2 k = vec2(p.x < top_radius ? top_radius : (p.x > box_size.x - top_radius ? box_size.x - top_radius : p.x), top_radius);
		float d = length(p - k) - top_radius;
		a = clamp(0.5 - d * px_per_css, 0.0, 1.0);
	}
	COLOR = vec4(col, a * tint.a);
}
