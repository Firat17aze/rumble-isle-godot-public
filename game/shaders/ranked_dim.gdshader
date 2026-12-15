// A rank not reached yet on the Rewards ladder (.rk-reward[data-state=locked]): 55% there and 40% of its
// colour. Its layers are stacked, so it is mixed with the card's own colour instead of made see-through.
shader_type canvas_item;

uniform vec3 card = vec3(0.737, 0.847, 0.969);

void fragment() {
	float grey = dot(COLOR.rgb, vec3(0.213, 0.715, 0.072));
	COLOR.rgb = mix(card, mix(vec3(grey), COLOR.rgb, 0.4), 0.55);
}
