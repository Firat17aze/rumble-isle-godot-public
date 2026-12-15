// The fallen in an elimination effect (live eliminationFx.ts ensureVictimRig: the character's own
// material, tinted, glowing and fading, with Petrify's stone, cracks and grey on top).
shader_type spatial;
render_mode cull_disabled, depth_draw_always, blend_mix, diffuse_lambert, skip_vertex_transform;
#define USE_ALPHA
#define SOLID_COLOR
#define FALLEN
#define DISPLAY_ALPHA
#include "res://shaders/standard_common.gdshaderinc"
