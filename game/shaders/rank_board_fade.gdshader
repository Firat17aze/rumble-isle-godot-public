// A soldier's shoulder board (live rendering/characters/rankBoards.ts rankBoardMaterial): matt cloth with raised,
// shining metal on it, and a slow glint over the metal. See-through, as character_fade.
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_always, diffuse_lambert, skip_vertex_transform;
#define ACTOR_FX
#define RANK_BOARD
#define USE_ALPHA
#define SOLID_COLOR
#include "res://shaders/display_blend.gdshaderinc"
#include "res://shaders/standard_common.gdshaderinc"
