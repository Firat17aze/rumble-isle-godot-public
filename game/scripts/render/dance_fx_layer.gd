# A menu dancer's own dance effects (tools/sim/emoteFx.ts emoteFxOwn*): the Inventory's preview and each
# dancing shop card. Their menus draw the character into a see-through, tone-mapped picture of its own world;
# live adds these effects to that canvas in display colours. So here a second camera, copying the menu's, draws
# only the effects (FX_LAYER) into a see-through picture of their own, in display colours (FxScene._staged,
# display_blend FX_STAGE), which the menu lays over its picture (fx_stage.gdshader). The character still hides what
# is behind it: a depth-only stand-in of its meshes (same skins, HOLDOUT_LAYER) is drawn first in that picture.
# The menu's own camera must leave both layers out (MAIN_MASK).
class_name DanceFxLayer
extends Node3D

const FX_LAYER := 1 << 19
const HOLDOUT_LAYER := 1 << 18
## For the menu's camera: everything but the effects and the stand-in.
const MAIN_MASK := 0xFFFFF & ~(FX_LAYER | HOLDOUT_LAYER)
## Seconds the picture goes on drawing after the effects report none (rings fading).
const TAIL := 0.8

var sim: SimBridge
## "preview" or "card<slot>".
var key := ""
## The menu's exposure (its ACES curve), for the effects' own tone mapping.
var exposure := 1.0
## Drawing now (the menu shows the picture only then).
var on := false

var _mirror: SceneMirror
var _view: SubViewport
var _camera: Camera3D
var _holdouts: Array[MeshInstance3D] = []
var _holdout_of: Node
var _tail := 0.0
static var _holdout_material: ShaderMaterial

## The effects' picture (in display colours, premultiplied: fx_stage.gdshader shows it as it is).
func texture() -> ViewportTexture:
	_ensure()
	return _view.get_texture()

## Each frame after the dancer's pose: follows `camera` at `px`, the stand-in follows `hero`. Returns `on`.
func update(camera: Camera3D, hero: Node, px: Vector2i, delta: float) -> bool:
	var t0 := Time.get_ticks_usec()
	var out := _update_timed(camera, hero, px, delta)
	FrameCost.since("dance fx: update", t0)
	return out

func _update_timed(camera: Camera3D, hero: Node, px: Vector2i, delta: float) -> bool:
	if sim == null:
		return false
	var busy := sim.own_fx_busy(key)
	if busy:
		_tail = TAIL
	elif _tail > 0.0:
		_tail -= delta
	on = busy or _tail > 0.0
	if not on and _mirror == null:
		return false
	_ensure()
	_mirror.apply(sim.own_fx_frame(key))
	if on and _holdout_of != hero:
		_build_holdout(hero)
	for h in _holdouts:
		if is_instance_valid(h):
			h.visible = on
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	if on and camera != null:
		if _view.size != px:
			_view.size = px
		_camera.global_transform = camera.global_transform
		_camera.fov = camera.fov
		_camera.near = camera.near
		_camera.far = camera.far
	return on

## Stops drawing until the next update (the menu shows a still meanwhile).
func pause() -> void:
	if _view != null:
		_view.render_target_update_mode = SubViewport.UPDATE_DISABLED

## The dancer went: its effects (in the JS too) and stand-in with it.
func reset() -> void:
	if sim != null and _mirror != null:
		sim.own_fx_reset(key)
	if _mirror != null:
		_mirror.queue_free()
		_mirror = null
	_drop_holdouts()
	_tail = 0.0
	on = false
	if _view != null:
		_view.render_target_update_mode = SubViewport.UPDATE_DISABLED

func _exit_tree() -> void:
	if sim != null and _mirror != null:
		sim.own_fx_reset(key)

func _ensure() -> void:
	if _view == null:
		_view = SubViewport.new()
		_view.world_3d = get_world_3d()
		_view.transparent_bg = true
		_view.use_hdr_2d = true
		_view.msaa_3d = Viewport.MSAA_4X
		_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_camera = Camera3D.new()
		_camera.cull_mask = FX_LAYER | HOLDOUT_LAYER
		var env := Environment.new()
		env.background_mode = Environment.BG_CLEAR_COLOR
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color.BLACK
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		_camera.environment = env
		_camera.compositor = NeutralTonemap.own_pass()
		_view.add_child(_camera)
		add_child(_view)
		_camera.current = true
	if _mirror == null:
		_mirror = SceneMirror.new()
		add_child(_mirror)
		_mirror.add_descriptors(sim.own_fx_descriptors(key))
		for node in _mirror.find_children("*", "VisualInstance3D", true, false):
			(node as VisualInstance3D).layers = FX_LAYER
			if node is GeometryInstance3D and (node as GeometryInstance3D).material_override is ShaderMaterial:
				# (A copy: the coins' material is shared with the lobby's and the match's.)
				var mat := ((node as GeometryInstance3D).material_override as ShaderMaterial).duplicate() as ShaderMaterial
				mat.shader = FxScene._staged(mat.shader.code)
				mat.set_shader_parameter("stage_exposure", exposure)
				(node as GeometryInstance3D).material_override = mat

func _drop_holdouts() -> void:
	for h in _holdouts:
		if is_instance_valid(h):
			h.queue_free()
	_holdouts.clear()
	_holdout_of = null

## The character's meshes again, depth only, on the stand-in's layer (seen by the effects' camera alone): drawn
## first among the see-through pieces (render priority), so effects behind the character fail the depth test.
func _build_holdout(hero: Node) -> void:
	_drop_holdouts()
	_holdout_of = hero
	if hero == null:
		return
	if _holdout_material == null:
		var shader := ShaderBank.make("""shader_type spatial;
render_mode unshaded, cull_back, depth_draw_always, blend_premul_alpha, shadows_disabled, fog_disabled;
void fragment() {
	ALBEDO = vec3(0.0);
	ALPHA = 0.0;
}
""")
		_holdout_material = ShaderMaterial.new()
		_holdout_material.shader = shader
		_holdout_material.render_priority = Material.RENDER_PRIORITY_MIN
	for node in hero.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.layers & HOLDOUT_LAYER or mi.mesh == null:
			continue
		var h := MeshInstance3D.new()
		h.mesh = mi.mesh
		h.skin = mi.skin
		h.layers = HOLDOUT_LAYER
		h.material_override = _holdout_material
		h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.add_child(h)
		if not mi.skeleton.is_empty() and mi.has_node(mi.skeleton):
			h.skeleton = h.get_path_to(mi.get_node(mi.skeleton))
		_holdouts.append(h)
