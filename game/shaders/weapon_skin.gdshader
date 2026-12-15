// A skinned gun's batch (MeshStandardMaterial + live's shine patch): see standard_common.gdshaderinc SKIN_SHINE.
shader_type spatial;
render_mode cull_back, depth_draw_opaque, diffuse_lambert, skip_vertex_transform;
// (Marks where bodies and guns are: actor_silhouette.gdshader stays off them.)
stencil_mode write, compare_always, 1;
#define SKIN_SHINE
#include "res://shaders/standard_common.gdshaderinc"
