// A soldier's shoulder board (live rendering/characters/rankBoards.ts rankBoardMaterial): matt cloth with raised,
// shining metal on it, and a slow glint over the metal.
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_lambert, skip_vertex_transform;
stencil_mode write, compare_always, 1;
#define ACTOR_FX
#define RANK_BOARD
#include "res://shaders/standard_common.gdshaderinc"
