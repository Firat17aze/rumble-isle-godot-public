// Characters (double-sided in the models): standard_common with the atlas and baked-AO vertex colours.
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_lambert, skip_vertex_transform;
// (Marks where bodies and guns are: actor_silhouette.gdshader stays off them.)
stencil_mode write, compare_always, 1;
#define ACTOR_FX
#define FACE
#include "res://shaders/standard_common.gdshaderinc"
