// A skinned gun (double-sided parts), see-through: the player's own while hiding in a bush (actorMesh.ts prepareActorFade: one pass,
// depth still written; its opacity as live's canvas shows it).
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_always, diffuse_lambert, skip_vertex_transform;
#define ACTOR_FX
#define SKIN_SHINE
#define USE_ALPHA
#define SOLID_COLOR
#include "res://shaders/display_blend.gdshaderinc"
#include "res://shaders/standard_common.gdshaderinc"
