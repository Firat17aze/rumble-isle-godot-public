// Double-sided skinned batch: see weapon_skin.gdshader.
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_lambert, skip_vertex_transform;
// (Marks where bodies and guns are: actor_silhouette.gdshader stays off them.)
stencil_mode write, compare_always, 1;
#define SKIN_SHINE
#include "res://shaders/standard_common.gdshaderinc"
