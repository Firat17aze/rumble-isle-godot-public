// Port of the web game's island material (upstream/src/rendering/materials/worldMaterial.ts).
// Geometry carries CUSTOM0 = (surface id, wind weight, tree index or -1, alpha) and, on the ground,
// CUSTOM1 = blend weights (grass, sand, snow, rock). Lighting matches three.js r184:
// hemisphere ambient (sky/ground by normal) + one sun, Lambert diffuse (albedo / PI).

uniform sampler2DArray detail_tex : repeat_enable, filter_linear_mipmap;
uniform vec4 surf[27];
uniform float smooth_surf[27];
uniform vec3 hemi_sky = vec3(0.76, 0.84, 1.0);
uniform vec3 hemi_ground = vec3(0.16, 0.2, 0.1);
uniform float hemi_intensity = 1.75;
// The time of day (match_view.gd, from the live day/night keys): this hemisphere's colours and
// strength as a share of the morning's (1 outside a match).
global uniform vec3 day_sky;
global uniform vec3 day_ground;
global uniform float day_hemi;
uniform float sun_scale = 1.0;
uniform sampler2D hidden_tex : filter_nearest;
uniform float hidden_count = 0.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec4 v_custom;
#ifdef WORLD_GROUND
varying vec4 v_weights;
#endif

const float RECIPROCAL_PI = 0.3183098861837907;

void world_vertex(inout vec3 vertex, vec3 normal, vec4 custom0, mat4 model, float time, out vec3 world_pos, out vec3 world_normal) {
	// Trees (and anything else tagged with an index) knocked out of their batch collapse to nothing.
	if (custom0.z >= 0.0 && hidden_count > 0.0) {
		float u = (custom0.z + 0.5) / hidden_count;
		if (texture(hidden_tex, vec2(u, 0.5)).r > 0.5) {
			vertex = vec3(0.0);
		}
	}
	vec4 wp = model * vec4(vertex, 1.0);
#ifdef WORLD_WIND
	if (custom0.y > 0.0) {
		float height = max(wp.y, 0.0);
		float phase = time * 1.6 + wp.x * 0.23 + wp.z * 0.19;
		float sway = (sin(phase) * 0.65 + sin(phase * 2.3 + 1.3) * 0.35) * custom0.y;
		vertex.x += sway * 0.04 * height;
		vertex.z += sway * 0.026 * height;
		wp = model * vec4(vertex, 1.0);
	}
#endif
	world_pos = wp.xyz;
	world_normal = normalize((model * vec4(normal, 0.0)).xyz);
}

float channel_of(vec4 texel, int channel) {
	return channel == 0 ? texel.r : channel == 1 ? texel.g : channel == 2 ? texel.b : texel.a;
}

vec3 hemisphere(vec3 wn) {
	float w = 0.5 * wn.y + 0.5;
	return mix(hemi_ground * day_ground, hemi_sky * day_sky, w) * hemi_intensity * day_hemi;
}
