# The Inventory's 3D preview (rendering/characters/characterStage.ts without scenery): the focused
# character standing in the studio light, seen through its own transparent viewport over the
# showcase. One model at a time: a new character frees the last (its mesh, atlas and the JS rig).
#   Light: hemisphere 0xffffff / 0x6b5aa8 x1.55 (in the material), key 0xfff4e6 x2.3 from (5, 7, 4),
#   fill 0xbfd8ff x0.7 from (3, 2, -5), rim 0xa6e4ff x2.2 from (-6, 4, -1); no shadows but the
#   contact disk; ACESFilmic at exposure 1.12. The disk (0.85 m, createShadowTexture) is drawn by the
#   showcase in 2D under the picture (shadow_ellipse): the mobile renderer keeps 2 bits of alpha in a
#   transparent viewport, which made its soft edge a hard ring.
#   Camera: STUDIO_FOV 26, placeCamera for the Inventory's view {yaw .36, zoom .95, focusY 1.12, liftY .04}.
#   Drag to turn (StageRotation: 0.012 rad per px, a flick carries on and slows, exp(-7.5 t)).
class_name CharacterPreview
extends SubViewport

const VIEW := {"yaw": 0.36, "zoom": 0.95, "focus_y": 1.12, "lift_y": 0.04}

var sim: SimBridge
var character_id := ""
## StageRotation: the turn the player gave it, and a flick's speed (rad/s).
var angle := 0.0
var velocity := 0.0
var dragging := false
## The tab's view of the stage ({yaw, zoom, focus_y, lift_y}: VIEW, emotesTab EMOTE_VIEW,
## parachutesTab PARACHUTE_VIEW).
var view: Dictionary = VIEW:
	set(v):
		view = v
		if _camera:
			_place_camera()
## StageRotation tiltable (a parachute): dragging up and down tips it towards the viewer.
var tilt := 0.0
var parachute_id := ""
## showEliminationEffect: the effect playing over and over on the character ("" none). It is drawn by a
## stage of its own (FxStage), whose picture takes this one's place on `shown` once it is in.
var effect := ""
var shown: TextureRect
var _warming := false
var _fx: FxStage
var _fx_mat: ShaderMaterial
var _own_mat: Material
static var _slots := 100
var _canopy: SceneMirror
## The contact shadow's spot (x, z, in the stage) and scale: it follows a dancer who travels.
var _spot := Vector3(0, 0, 1)

var _hero: ActorViews
var _holder: Node3D
## showWeapon: the gun on show in place of the character, its parts' library (its own: the stage's
## light is set on the materials), and which gun and skin it is.
var _gun: Node3D
var _guns: WeaponLibrary
var weapon_key := ""
var _camera: Camera3D
var _time := 0.0
var _env: Environment

## A dance's effects (dance_fx_layer.gd), laid over this picture while they show.
var _dance_fx: DanceFxLayer
var _fx_rect: TextureRect

func _ready() -> void:
	own_world_3d = true
	transparent_bg = true
	# 16-bit float: the mobile renderer's default target keeps 2 bits of alpha (soft edges fringed).
	use_hdr_2d = true
	msaa_3d = Viewport.MSAA_4X
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var we := WorldEnvironment.new()
	_env = Environment.new()
	_env.background_mode = Environment.BG_CLEAR_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color.BLACK
	_env.ambient_light_energy = 0.0
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	NeutralTonemap.apply(_env, 1.12, "aces")
	we.environment = _env
	we.compositor = NeutralTonemap.own_pass()
	add_child(we)
	for l in [[Color("fff4e6"), 2.3, Vector3(5, 7, 4)], [Color("bfd8ff"), 0.7, Vector3(3, 2, -5)], [Color("a6e4ff"), 2.2, Vector3(-6, 4, -1)]]:
		var light := DirectionalLight3D.new()
		light.light_color = l[0]
		# (Godot's light colour carries PI that three's doesn't: see the match's sun)
		light.light_energy = l[1] / PI
		light.shadow_enabled = false
		add_child(light)
		light.look_at_from_position(l[2], Vector3.ZERO, Vector3.UP if absf(l[2].normalized().y) < 0.99 else Vector3.FORWARD)
	_holder = Node3D.new()
	add_child(_holder)
	_camera = Camera3D.new()
	_camera.fov = 26.0
	_camera.near = 0.1
	_camera.far = 60.0
	_camera.cull_mask = DanceFxLayer.MAIN_MASK
	add_child(_camera)
	_camera.current = true
	_place_camera()

## characterStage.placeCamera (no scenery, no effect).
func _place_camera() -> void:
	var distance := 9.2 * float(view.zoom)
	var yaw := float(view.yaw)
	_camera.position = Vector3(cos(yaw) * distance, float(view.focus_y) + 0.9 * float(view.zoom), sin(yaw) * distance)
	_camera.look_at(Vector3(0, float(view.focus_y) + float(view.lift_y), 0), Vector3.UP)

## Shows `id` (the last one's model is freed first).
func show_character(id: String) -> void:
	if id == character_id and _hero != null:
		return
	character_id = id
	if _hero != null:
		_hero.queue_free()
		_hero = null
	_hero = ActorViews.new()
	_holder.add_child(_hero)
	_hero.setup_one(sim, id, "high")
	_hero.library.set_light(IslandView._linear3("ffffff"), IslandView._linear3("6b5aa8"), 1.55)
	sim.preview_set(id)
	_give_gun()
	_pose()

## The character's face reacts (CharacterStage.react): "pleased" (tapped, picked) or "delighted" (equipped, won).
func react(kind: String) -> void:
	if sim != null and _hero != null and _hero.visible:
		sim.stage_react("preview", kind)

## setHoldWeapon: the gun in their hands, in the skin it wears ("" none, as on every tab but Effects).
var gun := "":
	set(v):
		if v != gun:
			gun = v
			_give_gun()

func _give_gun() -> void:
	if _hero == null:
		return
	sim.preview_hold(gun)
	_hero.views[0].weapon.visible = gun != ""
	if gun == "":
		return
	var skin := sim.player_weapon_skin(gun)
	_hero.weapon_lookup = func(_i: int, id: String) -> Variant:
		return [skin, _hero.weapons.skinned(sim, id, skin, false) if skin != "" else _hero.weapons.parts(id)]
	_hero.views[0].weapon_id = ""
	_hero.set_weapon(0, gun)
	for mi in _hero.views[0].weapon.get_children():
		var m: ShaderMaterial = (mi as MeshInstance3D).material_override
		if m != null:
			m.set_shader_parameter("hemi_sky", IslandView._linear3("ffffff"))
			m.set_shader_parameter("hemi_ground", IslandView._linear3("6b5aa8"))
			m.set_shader_parameter("hemi_intensity", 1.55)

## The contact disk's outline on the picture (viewport px): the box round a 0.85 m circle on the ground.
func shadow_ellipse() -> Rect2:
	if _camera == null or on_effect():
		return Rect2()
	# (The holder turns with the drag: the spot turns with it.)
	var c := Vector3(_spot.x, 0.0, _spot.y).rotated(Vector3.UP, angle)
	var rad := 0.85 * _spot.z
	var box := Rect2(_camera.unproject_position(c + Vector3(rad, 0.0, 0.0)), Vector2.ZERO)
	for i in 32:
		var a := TAU * i / 32.0
		box = box.expand(_camera.unproject_position(c + Vector3(cos(a) * rad, 0.005, sin(a) * rad)))
	return box

## StageRotation.reset (the Inventory opens facing front).
func reset_turn() -> void:
	angle = 0.0
	tilt = 0.0
	velocity = 0.0

## showWeapon: gun `id` in `skin` ("" its own finish) big in place of the character (hidden
## meanwhile), centred and sized as live (showcase_weapon_fit), outline off; id "" brings the
## character back and lets the built guns go.
func show_weapon(id: String, skin: String) -> void:
	var key := "" if id == "" else "%s:%s" % [id, skin]
	if key == weapon_key:
		return
	weapon_key = key
	if _gun != null:
		_gun.queue_free()
		_gun = null
	if _hero != null:
		_hero.visible = id == ""
	if id == "":
		_guns = null
		return
	if _guns == null:
		_guns = WeaponLibrary.new()
	var fit := sim.showcase_weapon_fit(id, skin)
	var scale_by := float(fit.get("scale", 1.0))
	var c: Array = fit.get("center", [0, 0, 0])
	_gun = Node3D.new()
	_gun.position.y = float(fit.get("height", 1.15))
	var model := Node3D.new()
	model.scale = Vector3.ONE * scale_by
	model.position = -Vector3(c[0], c[1], c[2]) * scale_by
	_gun.add_child(model)
	for part in _guns.skinned(sim, id, skin, false):
		var mi := MeshInstance3D.new()
		mi.mesh = part.mesh
		mi.material_override = part.material
		mi.transform = part.xf
		if part.order != 0:
			mi.sorting_offset = float(part.order)
		# The stage's hemisphere (white sky, violet ground x1.55), as on the character.
		part.material.set_shader_parameter("hemi_sky", IslandView._linear3("ffffff"))
		part.material.set_shader_parameter("hemi_ground", IslandView._linear3("6b5aa8"))
		part.material.set_shader_parameter("hemi_intensity", 1.55)
		model.add_child(mi)
	_holder.add_child(_gun)
	_spot = Vector3(0, 0, 1)

## showParachute: the canopy in place of the character (hidden meanwhile); "" takes it away.
func show_parachute(id: String) -> void:
	if id == parachute_id and (_canopy != null or id == ""):
		return
	if _canopy != null:
		_canopy.free_all()
		_canopy.queue_free()
		_canopy = null
	parachute_id = id
	sim.showcase_parachute(id)
	if _hero != null:
		_hero.visible = id == ""
	if id == "":
		return
	_spot = Vector3(0, 0, 1)
	_canopy = SceneMirror.new()
	add_child(_canopy)
	_canopy.add_descriptors(sim.showcase_descriptors())
	# The stage's hemisphere (white sky, violet ground x1.55) on its fabric.
	for part in _canopy._parts:
		if part != null and part.material != null:
			part.material.set_shader_parameter("hemi_sky", IslandView._linear3("ffffff"))
			part.material.set_shader_parameter("hemi_ground", IslandView._linear3("6b5aa8"))
			part.material.set_shader_parameter("hemi_intensity", 1.55)
	_canopy.apply(sim.showcase_frame(angle, tilt, float(view.yaw)))

## `id` played on `character` again and again, with its sound each time ("" stops it; the character is back).
func show_effect(id: String, character := "", silent := false) -> void:
	effect = id
	if _warming:
		_fx.clear()
	_warming = false
	if id == "":
		if _fx != null:
			_fx.clear()
		_wear_picture(false)
		return
	if _fx == null:
		_fx = FxStage.new()
		_fx.sim = sim
		_slots += 1
		_fx.slot = _slots
		add_child(_fx)
	_fx.size = size
	_fx.show_effect("preview", id, character if character != "" else character_id,
		{"silent": silent, "view": {"yaw": view.yaw, "zoom": view.zoom, "focusY": view.focus_y, "liftY": view.lift_y}})

## warmEffect: `id` drawn out of sight for a few frames, so its act starts without a hitch.
func warm_effect(id: String, character: String) -> void:
	if effect != "" or id == "":
		return
	show_effect(id, character, true)
	effect = ""
	_warming = true

func _wear_picture(of_effect: bool) -> void:
	if shown == null:
		return
	if _own_mat == null:
		_own_mat = shown.material
		_fx_mat = ShaderMaterial.new()
		_fx_mat.shader = preload("res://shaders/fx_stage.gdshader")
	if of_effect:
		var fade: Variant = (_own_mat as ShaderMaterial).get_shader_parameter("fade")
		_fx_mat.set_shader_parameter("fade", 1.0 if fade == null else fade)
	if of_effect != (shown.material == _fx_mat):
		shown.material = _fx_mat if of_effect else _own_mat
		shown.texture = _fx.get_texture() if of_effect else get_texture()
		# (Only one of the two draws.)
		render_target_update_mode = SubViewport.UPDATE_DISABLED if of_effect else SubViewport.UPDATE_ALWAYS

## An effect has the screen now: no character, no shadow.
func on_effect() -> bool:
	return effect != "" and _fx.frames > 2

func _process(delta: float) -> void:
	_time += delta
	if _warming and _fx.frames > 4:
		_warming = false
		_fx.clear()
	if effect != "":
		if _fx.size != size:
			_fx.size = size
		if on_effect():
			_wear_picture(true)
			return
	if not dragging and velocity != 0.0:
		var decay := exp(-7.5 * delta)
		angle += velocity * (1.0 - decay) / 7.5
		velocity *= decay
		if absf(velocity) < 0.001:
			velocity = 0.0
	_holder.rotation.y = angle
	if _canopy != null:
		# (The canopy's turn and tip are applied by the live code: showcase.ts.)
		_canopy.apply(sim.showcase_frame(angle, tilt, float(view.yaw)))
		return
	_pose()

func _pose() -> void:
	if _hero == null or sim == null:
		return
	var pose := sim.preview_pose(_time, _hero.camera_spot(_camera))
	if pose.size() > 4:
		_hero.views[0].scale = pose[0] / ActorViews.VISUAL_SCALE
		_spot = Vector3(pose[1], pose[2], pose[3])
		_hero.apply_pose(pose.slice(4))
	_dance_effects()

func _dance_effects() -> void:
	if _dance_fx == null:
		_dance_fx = DanceFxLayer.new()
		_dance_fx.sim = sim
		_dance_fx.key = "preview"
		_dance_fx.exposure = 1.12
		_holder.add_child(_dance_fx)
	var on := _dance_fx.update(_camera, _hero, size, get_process_delta_time())
	if on and _fx_rect == null and shown != null:
		_fx_rect = TextureRect.new()
		_fx_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		_fx_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_fx_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fx_rect.texture = _dance_fx.texture()
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/fx_stage.gdshader")
		_fx_rect.material = mat
		shown.add_child(_fx_rect)
	if _fx_rect != null:
		_fx_rect.visible = on
		# Faded as the picture is (the purchase reveal's punch, the bundle's fade: preview_composite's "fade").
		var fade: Variant = (shown.material as ShaderMaterial).get_shader_parameter("fade") if shown.material is ShaderMaterial else null
		(_fx_rect.material as ShaderMaterial).set_shader_parameter("fade", 1.0 if fade == null else float(fade))

## The Emotes tab: `id` danced once from the top ("" stops).
func dance(id: String) -> void:
	if sim != null:
		sim.preview_dance(id)

func _exit_tree() -> void:
	if sim != null:
		sim.preview_set("")
		sim.preview_hold("")
		sim.showcase_parachute("")
