# The lobby's beach (rendering/characters/lobbyBackdrop.ts createPaintedLobbyBeach), baked by
# tools/bake/lobby.ts: the live sky with drifting clouds, the painted land over it, the palms
# swaying, rocks, the sea, the waves running up the sand, and a catcher for the hero's shadow. Lit
# by the picture's own sun; seen from the stage's camera (lobbyCamera.ts), framed on the hero's
# frame as CharacterStage.resize does.
class_name LobbyView
extends Node3D

const DIR := "res://baked/lobby/"
const SKY := preload("res://shaders/lobby/sky.gdshader")
const BACKDROP := preload("res://shaders/lobby/backdrop.gdshader")
const CLOUD := preload("res://shaders/lobby/cloud.gdshader")
const CATCHER := preload("res://shaders/lobby/shadow_catcher.gdshader")
const SWASH := preload("res://shaders/lobby/swash.gdshader")

var sim: SimBridge
var hero: ActorViews
## The chrome over it: the hero stage's box comes from there (LobbyScreen.hero_rect).
var screen: LobbyScreen
## The sign-in screens' beach (lobbyBackdrop.ts createPaintedTitleBeach): nobody on it, its own picture,
## camera, clouds and gulls (baked/lobby/title.json, worked out from lobbyCamera.ts).
var title := false
## The two gulls (the live beachLife.ts, mirrored).
var gulls: SceneMirror
## The hero's dance effects (live EmoteEffects on the stage, mirrored): under the hero, whose root the
## stage rig's is (so they turn with it).
var dance_fx: SceneMirror
var character_id := "rex"
var weapon_id := "ranger"
var camera: Camera3D
var sun: DirectionalLight3D
var environment: Environment
## The hero's frame and the screen, in CSS px (the stage frames the hero on the frame).
var frame_rect := Rect2(320.6, 73.4, 202.8, 241.8)
var scene := {}
var _clouds: Array[MeshInstance3D] = []
var _materials: Array[ShaderMaterial] = []
var _swash: ShaderMaterial
var _time := 0.0
## The screen's height in CSS px (_frame_camera): the dance effects' points are sized by it.
var view_css_height := 390.0
## Dev: --lobby-shots=FROM,TO,STEP,DIR: pictures by the lobby's own clock (dir/lt<ms>.png), for frame-exact
## comparisons with live (the window's --shots-every runs on the wall clock from the engine's start).
var _shots_dir := ""
var _shots_next := 0.0
var _shots_to := 0.0
var _shots_step := 0.1
var _island: IslandView
## The dance's effects' render layer: drawn by the main camera, not into the picture of what is behind them.
const FX_LAYER := 1 << 19
## What lies behind the dance's effects (_refresh_under): the beach and the hero, a quarter size, each frame of a
## dance (the hero's arms move over trees and sand).
var _under_view: SubViewport
var _under_camera: Camera3D
var _was_dancing := false
## The dance points' materials (three_import.gd _emote_points): told of the picture (under_map, under_mapped).
var _point_materials: Array[ShaderMaterial] = []

func _ready() -> void:
	for arg in DevArgs.list():
		if arg.begins_with("--lobby-shots="):
			var v := arg.substr(14).split(",", true, 3)
			if v.size() == 4:
				_shots_next = float(v[0])
				_shots_to = float(v[1])
				_shots_step = maxf(0.02, float(v[2]))
				_shots_dir = v[3]
	Lap.reset()
	scene = JSON.parse_string(FileAccess.get_file_as_string(DIR + "scene.json"))
	if title:
		scene.merge(JSON.parse_string(FileAccess.get_file_as_string(DIR + "title.json")), true)
	Lap.mark("lobby: scene json")
	_build_environment()
	Lap.mark("lobby: environment")
	_build_meshes()
	Lap.mark("lobby: meshes")
	_build_clouds()
	Lap.mark("lobby: clouds")
	if sim == null:
		sim = SimBridge.new()
	sim.lobby_life_reset(title)
	gulls = SceneMirror.new()
	add_child(gulls)
	gulls.add_descriptors(sim.lobby_life_descriptors())
	Lap.mark("lobby: life")
	if not title:
		_build_hero()
		Lap.mark("lobby: hero")
	camera = Camera3D.new()
	add_child(camera)
	camera.current = true
	var cam: Dictionary = scene.camera
	camera.position = _v3(cam.position)
	camera.look_at(_v3(cam.target), Vector3.UP)
	camera.near = 0.1
	camera.far = 400.0
	if title:
		# The land, square to the camera at its far distance.
		var land := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(float(scene.plane.width), float(scene.plane.height))
		land.mesh = quad
		land.position.z = -float(scene.plane.distance)
		land.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		land.extra_cull_margin = 16384.0
		var mat := _shader(BACKDROP, -2)
		mat.set_shader_parameter("picture", load("res://ui/lobby/title-land.webp"))
		mat.set_shader_parameter("flip", 1.0)
		land.material_override = mat
		camera.add_child(land)
	get_viewport().size_changed.connect(_frame_camera)
	_frame_camera()

func _build_hero() -> void:
	hero = ActorViews.new()
	add_child(hero)
	hero.setup_one(sim, character_id, "high")
	# The player's own skin on the lobby gun (characterStage setHeldWeapon: no outline close up).
	hero.weapon_lookup = func(_i: int, id: String) -> Variant:
		var skin := sim.player_weapon_skin(id)
		return [skin, hero.weapons.skinned(sim, id, skin, false) if skin != "" else hero.weapons.parts(id)]
	sim.set_lobby_weapon(weapon_id)
	hero.set_weapon(0, weapon_id)
	# The stage turns the scenery a quarter round (setScenery: PI/2 - yaw) about the hero; seen in
	# the scenery's own frame, the hero is the one turned back.
	hero.rotation.y = -(PI / 2.0 - float(scene.view.yaw))
	dance_fx = SceneMirror.new()
	hero.add_child(dance_fx)
	# What the dance's see-through effects blend over (display_blend.gdshaderinc): the sand round the
	# hero's feet as live shows it (build/ref-fire2, median 0.902 0.773 0.529), in the stage's exposure;
	# its points, over the picture _refresh_under takes as a dance starts.
	RenderingServer.global_shader_parameter_set("fx_under", Vector3(0.90, 0.77, 0.53))
	RenderingServer.global_shader_parameter_set("fx_exposure", 1.15)
	dance_fx.add_descriptors(sim.stage_fx_descriptors())
	# Kept out of the picture of what lies behind them (_refresh_under); the points' materials blend over it.
	_point_materials.clear()
	for node in dance_fx.find_children("*", "VisualInstance3D", true, false):
		(node as VisualInstance3D).layers = FX_LAYER
		var mat := (node as GeometryInstance3D).material_override as ShaderMaterial if node is GeometryInstance3D else null
		if mat and mat.shader and mat.shader.code.contains("under_map"):
			_point_materials.append(mat)

## The hero's gun (the Weapons tab: the last one tapped, or a new skin on it): built again even
## when it's the same gun, so a new skin shows.
func set_weapon(id: String) -> void:
	weapon_id = id
	sim.set_lobby_weapon(id)
	if hero and not hero.views.is_empty():
		hero.views[0].weapon_id = ""
		hero.weapons.forget()
		hero.set_weapon(0, id)

## Another character equipped (the Inventory's SELECT): the hero is rebuilt as them (the last one's
## model freed). The JS side poses whoever sim.set_player_character names.
func set_character(id: String) -> void:
	if id == character_id:
		return
	character_id = id
	if hero:
		hero.queue_free()
	_build_hero()

# --- The team beside the hero (characterStage.ts setCompanions, placeCompanions, teamTagSpots) ----------

## Across the screen from the hero (left negative), back from them: phones, narrow phones, tablets.
const SLOTS := [[-2.3, 0.4], [2.3, 0.4], [-4.3, 1.0]]
const NARROW := [[-1.9, 0.4], [1.45, 1.2], [-3.7, 1.0]]
const TABLET := [[-1.75, 0.5], [1.75, 0.5], [-3.1, 1.3]]
const TAG_HEIGHT := 2.3
var _team: Node3D
## Per teammate {id, key, views}, in the team's order.
var mates: Array = []

## `members`: party.ts teamView's teammates (not the player); [] sends them away.
func set_mates(members: Array) -> void:
	if _team == null:
		if members.is_empty():
			return
		_team = Node3D.new()
		add_child(_team)
	_team.rotation.y = hero.rotation.y
	var next: Array = []
	var looks: Array = []
	for i in mini(members.size(), 3):
		var look: Dictionary = members[i].look
		var key := "%s:%s:%s:%s" % [look.character, look.weapon, look.skin, look.get("rank", "")]
		looks.append({"character": look.character, "weapon": look.weapon})
		if i < mates.size() and mates[i].key == key:
			mates[i].id = members[i].id
			next.append(mates[i])
			continue
		if i < mates.size():
			mates[i].views.queue_free()
		var views := ActorViews.new()
		_team.add_child(views)
		views.setup_one(sim, str(look.character), "high", hero, str(look.get("rank", "recruit")))
		var skin := str(look.skin)
		views.weapon_lookup = func(_i: int, id: String) -> Variant:
			return [skin, hero.weapons.skinned(sim, id, skin, false) if skin != "" else hero.weapons.parts(id)]
		views.set_weapon(0, str(look.weapon))
		next.append({"id": members[i].id, "key": key, "views": views})
	for i in range(next.size(), mates.size()):
		mates[i].views.queue_free()
	mates = next
	sim.mates_set(looks)
	_place_mates()

func mate_dance(id: String, dance: String, ago := 0.0) -> void:
	for i in mates.size():
		if mates[i].id == id:
			sim.mate_dance(i, dance, ago)

func _place_mates() -> void:
	var view := get_viewport().get_visible_rect().size / UiScreen.css_scale(get_viewport().get_visible_rect().size)
	var slots: Array = TABLET if view.x / view.y < 1.62 else (NARROW if view.x < 760.0 else SLOTS)
	var yaw := float(scene.view.yaw)
	for i in mates.size():
		var side: float = slots[i][0]
		var back: float = slots[i][1]
		var node: Node3D = mates[i].views
		node.position = Vector3(side * sin(yaw) - back * cos(yaw), 0.0, -side * cos(yaw) - back * sin(yaw))
		node.rotation.y = -signf(side) * 0.22
	_tell_spots()

## Where each name tag goes, the hero's first: {head, feet} in CSS px (the lobby's chrome draws them).
func _tell_spots() -> void:
	if screen == null or not is_instance_valid(screen) or camera == null:
		return
	var spots: Array = []
	if not mates.is_empty():
		var k := UiScreen.css_scale(get_viewport().get_visible_rect().size)
		for node: Node3D in [null] + mates.map(func(m: Dictionary) -> Node3D: return m.views):
			var at := node.global_position if node else Vector3.ZERO
			spots.append({"head": camera.unproject_position(at + Vector3(0.0, TAG_HEIGHT, 0.0)) / k, "feet": camera.unproject_position(at) / k})
	screen.set_spots(spots)

static func _v3(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

func _build_environment() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	var haze := Color.hex((int(scene.fog.color) << 8) | 0xff)
	e.background_color = haze
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color.BLACK
	e.ambient_light_energy = 0.0
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	NeutralTonemap.apply(e, 1.15)
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_DEPTH
	e.fog_light_color = haze
	e.fog_density = 1.0
	e.fog_depth_begin = float(scene.fog.near)
	e.fog_depth_end = float(scene.fog.far)
	e.fog_depth_curve = 1.0
	e.fog_sky_affect = 0.0
	env.environment = e
	env.compositor = NeutralTonemap.own_pass()
	environment = e
	add_child(env)
	sun = DirectionalLight3D.new()
	var s: Dictionary = scene.sun
	sun.light_color = Color.hex((int(s.color) << 8) | 0xff)
	sun.light_energy = float(s.intensity) / PI
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 30.0
	add_child(sun)
	var target := _v3(s.target)
	sun.look_at_from_position(target + _v3(s.toSun).normalized() * 30.0, target, Vector3.UP)

## The beach's pieces ([meta, mesh]): read once (3 MB), not at every return from a match.
static var _beach: Array = []

func _build_meshes() -> void:
	# The island's own world shaders (palms, rocks, sea), with the beach's fill light.
	_island = IslandView.new()
	IslandView._shared_detail()
	var world := _island._material(IslandView.WORLD_SHADER)
	# The palms' fronds are single sheets seen from both sides (side: DoubleSide).
	var double := ShaderBank.make(IslandView.WORLD_SHADER.code.replace("cull_back", "cull_disabled").replace("	vec3 n = wn;", "	vec3 n = FRONT_FACING ? wn : -wn;"))
	var palms := _island._material(double)
	var water := _island._material(IslandView.WATER_SHADER)
	var fill: Dictionary = scene.fill
	for m in [world, water, palms]:
		m.set_shader_parameter("hemi_sky", _lin(int(fill.sky)))
		m.set_shader_parameter("hemi_ground", _lin(int(fill.ground)))
		m.set_shader_parameter("hemi_intensity", float(fill.intensity))
		_materials.append(m)
	if _beach.is_empty():
		var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "static.json"))
		var buffer := FileAccess.get_file_as_bytes(DIR + "static.bin")
		for entry in manifest.entries:
			_beach.append([entry.meta, IslandView._mesh(buffer, entry)])
	for piece in _beach:
		var meta: Dictionary = piece[0]
		if title and String(meta.name) in ["lobby-backdrop", "lobby-shadow-catcher"]:
			continue
		if String(meta.name) == "lobby-shadow-catcher" and NeutralTonemap.old_binding():
			continue   # (it would be a black hole in the sand there)
		var node := MeshInstance3D.new()
		node.mesh = piece[1]
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat: ShaderMaterial
		match String(meta.name):
			"beach-sky":
				mat = _shader(SKY, -4)
			"lobby-backdrop":
				mat = _shader(BACKDROP, -2)
				mat.set_shader_parameter("picture", load("res://ui/lobby/lobby-backdrop.webp"))
				node.extra_cull_margin = 16384.0
			"lobby-shadow-catcher":
				mat = _shader(CATCHER, 1)
			"beach-swash":
				mat = _shader(SWASH, 2)
				_swash = mat
			_:
				mat = water if meta.variant == "water" else palms if meta.name == "lobby-palms" else world
		node.material_override = mat
		add_child(node)

func _shader(shader: Shader, priority: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.render_priority = priority
	return m

static func _lin(hex: int) -> Vector3:
	var c := Color.hex((hex << 8) | 0xff).srgb_to_linear()
	return Vector3(c.r, c.g, c.b)

func _build_clouds() -> void:
	var cards: Array[ShaderMaterial] = []
	for i in 3:
		var m := _shader(CLOUD, -3)
		m.set_shader_parameter("card", load(DIR + "cloud-%d.png" % i))
		cards.append(m)
	var quad := QuadMesh.new()
	for c in scene.clouds:
		var node := MeshInstance3D.new()
		node.mesh = quad
		node.material_override = cards[int(c.card)]
		node.position = _v3(c.position)
		node.scale = Vector3(float(c.scale[0]), float(c.scale[1]), 1.0)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.extra_cull_margin = 64.0
		add_child(node)
		_clouds.append(node)

## CharacterStage.resize: the lens frames the hero's frame (its aspect), and the view runs on past it
## to fill the screen (three's setViewOffset), as a frustum.
func _frame_camera() -> void:
	var px := get_viewport().get_visible_rect().size
	var k := UiScreen.css_scale(px)
	var view_css := px / k
	if title:
		# (A screen wider than the picture keeps its width, so the land never runs out at the sides.)
		var cam: Dictionary = scene.camera
		camera.keep_aspect = Camera3D.KEEP_HEIGHT
		camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(float(cam.fov)) / 2.0) * minf(1.0, float(cam.aspect) / (px.x / px.y))))
		return
	if screen and is_instance_valid(screen):
		frame_rect = screen.hero_rect()
	else:
		frame_rect.position.x = view_css.x / 2.0 - frame_rect.size.x / 2.0
	view_css_height = view_css.y
	var fov := deg_to_rad(float(scene.camera.fov))
	var near := camera.near
	var top := near * tan(fov / 2.0)
	var height := 2.0 * top
	var aspect := frame_rect.size.x / frame_rect.size.y
	var width := aspect * height
	var left := -width / 2.0
	# The canvas is the whole screen at (0, 0): its offset from the frame.
	var off := -frame_rect.position
	left += off.x * width / frame_rect.size.x
	top -= off.y * height / frame_rect.size.y
	width *= view_css.x / frame_rect.size.x
	height *= view_css.y / frame_rect.size.y
	camera.projection = Camera3D.PROJECTION_FRUSTUM
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = height
	camera.frustum_offset = Vector2(left + width / 2.0, top - height / 2.0)
	if _was_dancing:
		_refresh_under()
	if not mates.is_empty():
		_place_mates()

func _process(delta: float) -> void:
	_time += delta

	var drift := float(scene.cloudDrift)
	var wrap := float(scene.cloudWrap)
	for cloud in _clouds:
		cloud.position.x += drift * minf(delta, 0.1)
		if cloud.position.x > wrap:
			cloud.position.x -= wrap * 2.0
	if _swash:
		_swash.set_shader_parameter("u_time", _time)
	gulls.apply(sim.lobby_life_frame(_time))
	if title:
		return
	if screen and is_instance_valid(screen) and screen.hero_rect() != frame_rect:
		_frame_camera()
	# The hero's dance ends by itself after its length: the menu and the button follow.
	if screen and screen.dancing != "":
		screen.dancing = sim.lobby_dancing()
	if screen and is_instance_valid(screen):
		screen.turn.step(delta)
		hero.rotation.y = -(PI / 2.0 - float(scene.view.yaw)) + screen.turn.angle
	var pose := sim.lobby_pose(_time, hero.camera_spot(camera))
	# (Only for dances that draw: a dance of sounds only needs no picture of what lies behind.)
	var dancing_now := sim.stage_draws()
	if dancing_now and not _was_dancing:
		_refresh_under()
	elif _was_dancing and not dancing_now and _under_view:
		# (Its last effects fade over the last picture.)
		_under_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	_was_dancing = dancing_now
	if _shots_dir != "" and _time >= _shots_next and _time <= _shots_to:
		var nm := "%s/lt%06d.png" % [_shots_dir, roundi(_time * 1000.0)]
		_shots_next += _shots_step
		RenderingServer.frame_post_draw.connect(func() -> void: get_viewport().get_texture().get_image().save_png(nm), CONNECT_ONE_SHOT)
	if pose.size() > 1:
		hero.views[0].scale = pose[0] / ActorViews.VISUAL_SCALE
		hero.apply_pose(pose.slice(1))
		if dance_fx:
			dance_fx.apply(sim.stage_fx_frame(view_css_height / frame_rect.size.y))
	for i in mates.size():
		var place := hero.global_transform.affine_inverse() * (mates[i].views as Node3D).global_transform
		var p := sim.mate_pose(_time, i, mates[i].views.camera_spot(camera), place)
		if p.size() > 1:
			mates[i].views.views[0].scale = p[0] / ActorViews.VISUAL_SCALE
			mates[i].views.apply_pose(p.slice(1))

## Draws the beach and the hero as the camera sees them (on the GPU, nothing read back) into a picture a
## quarter the screen's size, each frame while the hero dances: the dance's points blend over it
## (three_import.gd _emote_points), as live's canvas blends them over whatever is behind. A copy of the main
## camera in a viewport sharing the world, blind to the effects' own layer.
func _refresh_under() -> void:
	if _under_view == null:
		_under_view = SubViewport.new()
		_under_view.world_3d = get_viewport().world_3d
		_under_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_under_camera = Camera3D.new()
		_under_camera.cull_mask = 0xFFFFF & ~FX_LAYER
		_under_view.add_child(_under_camera)
		add_child(_under_view)
		_under_camera.current = true
	var px := get_viewport().get_visible_rect().size
	_under_view.size = Vector2i(maxi(1, int(px.x / 4.0)), maxi(1, int(px.y / 4.0)))
	_under_camera.global_transform = camera.global_transform
	_under_camera.projection = camera.projection
	_under_camera.keep_aspect = camera.keep_aspect
	_under_camera.fov = camera.fov
	_under_camera.size = camera.size
	_under_camera.frustum_offset = camera.frustum_offset
	_under_camera.near = camera.near
	_under_camera.far = camera.far
	_under_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for mat in _point_materials:
		mat.set_shader_parameter("under_map", _under_view.get_texture())
		mat.set_shader_parameter("under_mapped", 1.0)

## Shut while a screen covers the lobby (app.gd disables it under the Inventory, the shop...): the picture behind
## the dance stops being drawn, and fx_under goes back to the project's for whatever draws meanwhile.
func _notification(what: int) -> void:
	if what == NOTIFICATION_DISABLED:
		if _under_view:
			_under_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		RenderingServer.global_shader_parameter_set("fx_under", Vector3(0.72, 0.68, 0.55))
	elif what == NOTIFICATION_ENABLED and hero != null:
		RenderingServer.global_shader_parameter_set("fx_under", Vector3(0.90, 0.77, 0.53))
		RenderingServer.global_shader_parameter_set("fx_exposure", 1.15)
		if _under_view and _was_dancing:
			_under_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS

func _exit_tree() -> void:
	# The lobby's blend ground for effects goes with it (project.godot's defaults; a match sets its own).
	RenderingServer.global_shader_parameter_set("fx_under", Vector3(0.72, 0.68, 0.55))
	RenderingServer.global_shader_parameter_set("fx_exposure", 1.15)
	if _island:
		_island.free()
		_island = null
