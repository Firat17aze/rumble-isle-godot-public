// Peeking Rex front-pass gripping hands (live rexPeekScene.ts): identical lighting to back-pass
// hands (standard_common) with exact 3D ledge + upper sightline clip matching boxOccluder + topBlocker.
shader_type spatial;
render_mode diffuse_lambert, skip_vertex_transform, cull_back, depth_draw_opaque, fog_disabled;
#define REX_LEDGE_CLIP
#include "res://shaders/standard_common.gdshaderinc"
