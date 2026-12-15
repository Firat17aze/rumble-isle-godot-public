# One shop card's live 3D (rendering/shopTurntables.ts), drawn into its own transparent viewport the
# size of the card's stage: a weapon skin or a canopy swinging gently about its best side (framed by
# the live code's own maths: tools/sim/shopStage.ts), or a character standing or dancing on the
# player's character (tools/sim/actors.ts cardPose, one rig per slot). The shop keeps a few of these
# and gives them to the cards on screen.
#   lit(): hemisphere 0xffffff / 0x6b5aa8 x1.6 (in the materials), sun 0xfff4e6 x2.4 from (4, 6, 5),
#   rim 0xa6e4ff x1.8 from (-5, 3, -3); ACESFilmic at exposure 1.08. Items: fov 30, the camera at
#   (0, d x 0.28, d) looking at the pivot; dancers: placeDance (fov 26, zoom .6, focusY 1.08, yaw .25)
#   and the contact shadow (1.7 x 1.25 m, rgba(2, 38, 90) .6 / .48 at 50% / .16 at 80% / 0).
class_name ShopStage
extends SubViewport

## shopTurntables: how fast items swing.
const SWING_SPEED := 0.9

var sim: SimBridge
## The slot's rig in the JS (cardCharacter / cardPose).
var slot := 0
## What it shows: "<kind>:<id>[:<character>]", "" nothing.
var key := ""
var kind := ""
var item_id := ""
## Each card's own beat (table.phase: 1.3 s apart), so cards don't swing together.
var phase := 0.0
var _time := 0.0
## Its picture's size; its own viewport stays tiny on an effect card (only the effect's draws).
var _px := Vector2i(4, 4)
var _camera: Camera3D
var _pivot: Node3D
var _fit := {}
var _fit_aspect := -1.0
var _hero: ActorViews
var _guns: WeaponLibrary
var _shadow: MeshInstance3D
var _env: Environment
## An effect card's effect, or a bundle card's third act: drawn by a stage of its own (FxStage), whose
## picture takes this one's place meanwhile.
var _fx: FxStage
## A dancer's own effects (dance_fx_layer.gd: live gives each dancing table an EmoteEffects, tier medium, silent),
## laid over this picture by the shop (dance_picture).
var _dance_fx: DanceFxLayer

func _ready() -> void:
	var t0 := Time.get_ticks_usec()
	_ready_timed()
	FrameCost.since("stage: ready", t0)

func _ready_timed() -> void:
	own_world_3d = true
	transparent_bg = true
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
	NeutralTonemap.apply(_env, 1.08, "aces")
	we.environment = _env
	we.compositor = NeutralTonemap.own_pass()
	add_child(we)
	for l in [[Color("fff4e6"), 2.4, Vector3(4, 6, 5)], [Color("a6e4ff"), 1.8, Vector3(-5, 3, -3)]]:
		var light := DirectionalLight3D.new()
		light.light_color = l[0]
		light.light_energy = l[1] / PI
		light.shadow_enabled = false
		add_child(light)
		light.look_at_from_position(l[2], Vector3.ZERO, Vector3.UP)
	_camera = Camera3D.new()
	_camera.near = 0.1
	_camera.far = 100.0
	_camera.cull_mask = DanceFxLayer.MAIN_MASK
	add_child(_camera)
	_camera.current = true

## Shows `what` for a card ({kind, id, weapon?, character?, dance?}); the same key keeps what it has.
func show_item(what: Dictionary, p_phase: float) -> void:
	var t0 := Time.get_ticks_usec()
	_show_item_timed(what, p_phase)
	FrameCost.since("stage: show", t0)

## What tells one card's 3D from another's (`key`).
static func key_of(what: Dictionary) -> String:
	return "%s:%s:%s:%s" % [what.get("kind", ""), what.get("id", what.get("effect", "")), what.get("character", ""), what.get("dance", "")]

func _show_item_timed(what: Dictionary, p_phase: float) -> void:
	var k := key_of(what)
	if k == key:
		return
	clear()
	key = k
	kind = str(what.get("kind", ""))
	item_id = str(what.get("id", ""))
	phase = p_phase
	_time = 0.0
	size = Vector2i(4, 4) if kind == "effect" else _px
	match kind:
		"weapon-skin", "parachute":
			_build_item(what)
		"emote", "stand", "bundle":
			var effect := str(what.get("effect", ""))
			if effect != "":
				# (Before the rig: the cycle asks for the effect's length.)
				_make_fx()
				_fx.playing = false
				_fx.show_effect("bundle", effect, str(what.get("fx_character", "rex")))
			_build_character(str(what.get("character", "rex")), str(what.get("dance", "")), kind == "bundle", effect != "")
		"effect":
			_make_fx()
			_fx.playing = true
			_fx.show_effect("card", item_id, str(what.get("character", "rex")), {"order": int(what.get("order", 0))})
	_aim()

## Lets go of what it shows (its models, the JS rig).
func clear() -> void:
	if _pivot != null:
		_pivot.queue_free()
		_pivot = null
	if _hero != null:
		_hero.queue_free()
		_hero = null
	if _shadow != null:
		_shadow.queue_free()
		_shadow = null
	if sim != null and kind in ["emote", "stand", "bundle"]:
		sim.card_character(slot, "", "")
	if _fx != null:
		_fx.clear()
	if _dance_fx != null:
		_dance_fx.reset()
	_guns = null
	_fit = {}
	_fit_aspect = -1.0
	key = ""
	kind = ""

func _make_fx() -> void:
	if _fx == null:
		_fx = FxStage.new()
		_fx.sim = sim
		_fx.slot = slot
		add_child(_fx)
	_fx.size = _px

## Steps of an effect card's head start at most (fxStage.ts preroll: 1.12 s, six 30ths a step).
const HEAD_START_STEPS := 10

## All it needs for the very next picture: an item turned as its swing has it, an effect card's head start run
## (`at_once`: the card is on the screen; else it runs a few steps a frame).
func prime(at_once: bool) -> void:
	_turn()
	if kind == "effect" and _fx != null and at_once:
		for i in HEAD_START_STEPS:
			if _fx.frames > 0 or _fx.key == "":
				break
			_fx._process(0.0)

## Whether its 3D can show: an effect card's once its effect has a first picture (its head start runs first).
func ready_to_show() -> bool:
	return kind != "effect" or (_fx != null and _fx.frames > 0)

## No 3D came of it (an effect the live code doesn't know): the card keeps its picture.
func failed() -> bool:
	return kind == "" or (kind == "effect" and (_fx == null or _fx.key == ""))

func on_effect() -> bool:
	return _fx != null and _fx.key != "" and _fx.playing and (kind == "effect" or act() == "effect")

## The picture to show now: its own, or the effect's (already in display colours: fx_stage.gdshader).
func picture() -> ViewportTexture:
	return _fx.get_texture() if on_effect() else get_texture()

## The dance effects' picture to lay over this one, null when none show (or the effect's picture shows instead).
func dance_picture() -> ViewportTexture:
	if _dance_fx == null or not _dance_fx.on or on_effect() or render_target_update_mode == SubViewport.UPDATE_DISABLED:
		return null
	return _dance_fx.texture()

## Drawing or resting (behind a preview).
func rest(resting: bool) -> void:
	render_target_update_mode = SubViewport.UPDATE_DISABLED if resting or kind == "effect" else SubViewport.UPDATE_ALWAYS
	if resting and _dance_fx != null:
		_dance_fx.pause()
	if _fx != null:
		_fx.playing = not resting and _fx.key != "" and (kind == "effect" or act() == "effect")

static func _hemi(m: Material) -> void:
	if m is ShaderMaterial:
		(m as ShaderMaterial).set_shader_parameter("hemi_sky", IslandView._linear3("ffffff"))
		(m as ShaderMaterial).set_shader_parameter("hemi_ground", IslandView._linear3("6b5aa8"))
		(m as ShaderMaterial).set_shader_parameter("hemi_intensity", 1.6)

## Built once a session, whichever stage shows them again: the guns (WeaponLibrary keeps their parts), the
## canopies' exports, and each item's framing. (Each was 10-300 ms of JS on a phone, every time a card came
## back into view.)
static var _shared_guns: WeaponLibrary
static var _canopies := {}
static var _fits := {}

## The shop cards' characters (bodies, atlases, worn props; registered with the JS once): one library for every
## stage and visit. A library per stage rebuilt them all each time a dance card came on screen.
static var _chars: CharacterLibrary = null

static func _characters(p_sim: SimBridge) -> CharacterLibrary:
	if _chars == null:
		_chars = CharacterLibrary.new(p_sim)
		_chars.detail = "high"
	return _chars

## prewarmShop for a dance or character card: its body built and its JS rig made and kept (actors.ts spareRigs).
static func warm_character(p_sim: SimBridge, slot: int, character: String, dance: String) -> void:
	_characters(p_sim).get_entry(character)
	p_sim.card_character(slot, character, dance)
	p_sim.card_pose(slot, 0.0)

## shopTurntables warm (prewarmShop): a canopy's model made ahead, while the lobby is idle.
static func warm_canopy(p_sim: SimBridge, id: String) -> void:
	if not _canopies.has(id):
		_canopies[id] = p_sim.shop_canopy_model(id)

static var _baked: Variant = null

## The framing worked out ahead of time (res://sim/shop_fits.json, tools/shop-fits.sh) for this card shape,
## or {} (an item or shape not in it: the JS works it out).
static func _baked_fit(p_kind: String, id: String, aspect: float) -> Dictionary:
	if _baked == null:
		var text := FileAccess.get_file_as_string("res://sim/shop_fits.json")
		_baked = JSON.parse_string(text) if text != "" else {}
		if not (_baked is Dictionary):
			_baked = {}
	var entry: Variant = (_baked as Dictionary).get("%s:%s" % [p_kind, id])
	if not (entry is Dictionary):
		return {}
	for pair in entry.get("distances", []):
		if absf(float(pair[0]) - aspect) < 0.03:
			var fit: Dictionary = (entry as Dictionary).duplicate()
			fit.erase("distances")
			fit["distance"] = float(pair[1])
			return fit
	return {}

func _build_item(what: Dictionary) -> void:
	_pivot = Node3D.new()
	var model := Node3D.new()
	_pivot.add_child(model)
	if kind == "weapon-skin":
		if _shared_guns == null:
			_shared_guns = WeaponLibrary.new()
		_guns = _shared_guns
		for part in _guns.skinned(sim, str(what.get("weapon", "ranger")), item_id, false):
			var mi := MeshInstance3D.new()
			mi.mesh = part.mesh
			mi.material_override = part.material
			mi.transform = part.xf
			if part.order != 0:
				mi.sorting_offset = float(part.order)
			_hemi(part.material)
			model.add_child(mi)
	else:
		var built: Dictionary = _canopies.get(item_id, {})
		if built.is_empty():
			built = sim.shop_canopy_model(item_id)
			_canopies[item_id] = built
		if built.info is Dictionary:
			var canopy := ThreeImport.build(built.info, built.bytes)
			model.add_child(canopy)
			for mi in canopy.find_children("*", "MeshInstance3D", true, false):
				var m: MeshInstance3D = mi
				if m.material_override != null:
					_hemi(m.material_override)
				for i in (m.mesh.get_surface_count() if m.mesh else 0):
					_hemi(m.get_active_material(i))
	add_child(_pivot)

func _build_character(character: String, dance: String, cycle := false, effect := false) -> void:
	var t0 := Time.get_ticks_usec()
	_build_character_timed(character, dance, cycle, effect)
	FrameCost.since("stage: character", t0)

func _build_character_timed(character: String, dance: String, cycle := false, effect := false) -> void:
	_hero = ActorViews.new()
	add_child(_hero)
	_hero.setup_one(sim, character, "high", null, "", _characters(sim))
	_hero.library.set_light(IslandView._linear3("ffffff"), IslandView._linear3("6b5aa8"), 1.6)
	_hero.views[0].weapon.visible = false
	sim.card_character(slot, character, dance, cycle, effect)
	_shadow = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(1.7, 1.25)
	_shadow.mesh = plane
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://shaders/shop_contact_shadow.gdshader")
	_shadow.material_override = sm
	_shadow.position.y = 0.005
	_shadow.sorting_offset = -1.0
	add_child(_shadow)
	_pose()

## aim(): the item's camera for this viewport's shape; dancers placeDance.
func _aim() -> void:
	if _camera == null or size.y <= 0:
		return
	var aspect := float(size.x) / float(size.y)
	if kind == "weapon-skin" or kind == "parachute":
		if _fit_aspect != aspect:
			var fit_key := "%s:%s:%.3f" % [kind, item_id, aspect]
			if not _fits.has(fit_key):
				var baked := _baked_fit(kind, item_id, aspect)
				_fits[fit_key] = baked if not baked.is_empty() else sim.shop_stage_fit(kind, item_id, aspect)
			_fit = _fits[fit_key]
			_fit_aspect = aspect
			var c: Array = _fit.get("center", [0, 0, 0])
			(_pivot.get_child(0) as Node3D).position = -Vector3(c[0], c[1], c[2])
		var d := float(_fit.get("distance", 3.0))
		_camera.fov = 30.0
		_camera.position = Vector3(0.0, d * float(_fit.get("rise", 0.28)), d)
		_camera.look_at(Vector3.ZERO, Vector3.UP)
	elif kind == "emote" or kind == "stand" or kind == "bundle":
		var zoom := 0.6
		var focus := 1.08
		var yaw := 0.25
		var distance := 9.2 * zoom
		_camera.fov = 26.0
		_camera.position = Vector3(cos(yaw) * distance, focus + 0.9 * zoom, sin(yaw) * distance)
		_camera.look_at(Vector3(0.0, focus, 0.0), Vector3.UP)

func set_stage_size(px: Vector2i) -> void:
	if px == _px:
		return
	_px = px
	if _fx != null:
		_fx.size = px
	if kind != "effect":
		size = px
		_aim()

func _process(delta: float) -> void:
	_time += delta
	_turn()
	_pose()

## An item's swing about its best side.
func _turn() -> void:
	if _pivot != null and not _fit.is_empty():
		var angle := float(_fit.get("yaw", 0.0)) + sin(_time * SWING_SPEED + phase) * float(_fit.get("swing", 0.4))
		# three's Euler XYZ (tilt, then the turn under it): Rx . Ry.
		_pivot.transform.basis = Basis(Vector3.RIGHT, float(_fit.get("tilt", 0.0))) * Basis(Vector3.UP, angle)

func _pose() -> void:
	var t0 := Time.get_ticks_usec()
	_pose_timed()
	FrameCost.since("stage: pose", t0)

func _pose_timed() -> void:
	if _hero == null or sim == null or render_target_update_mode == SubViewport.UPDATE_DISABLED:
		return
	var pose := sim.card_pose(slot, _time + phase)
	if pose.size() > 4:
		_hero.views[0].scale = pose[0] / ActorViews.VISUAL_SCALE
		if _shadow != null:
			_shadow.position = Vector3(pose[1], 0.005, pose[2])
			_shadow.scale = Vector3.ONE * pose[3]
		_hero.apply_pose(pose.slice(4))
	if kind == "emote" or kind == "bundle":
		if _dance_fx == null:
			_dance_fx = DanceFxLayer.new()
			_dance_fx.sim = sim
			_dance_fx.key = "card%d" % slot
			_dance_fx.exposure = 1.08
			add_child(_dance_fx)
		_dance_fx.update(_camera, _hero, size, get_process_delta_time())
	if kind == "bundle" and _fx != null:
		_fx.playing = act() == "effect"

## A bundle card's act now ("stand" / "dance" / "effect"), "" for other cards.
func act() -> String:
	return sim.card_act(slot) if kind == "bundle" and sim != null else ""

func _exit_tree() -> void:
	if sim != null and kind in ["emote", "stand", "bundle"]:
		sim.card_character(slot, "", "")
