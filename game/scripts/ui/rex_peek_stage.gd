# Live 3D peeking Rex over the "What's New" pop-up (live ui/components/rexPeek.ts, rexPeekData.ts,
# rendering/characters/rexPeekScene.ts, rexPeekMotion.ts, rexPeekHands.ts).
#
# Runs live's RexPeekController + RexPeekScene in the JS bundle (tools/sim/rexPeek.ts): high-detail
# Rex with smoothed front-of-face normals and stripped original hands, plus procedural gripping hands
# with GPU blend shapes ("open" / "squeeze") imported through ThreeImport. Two small transparent HDR
# SubViewports share one World3D via visual layers:
# - Layer 1 (back_vp -> rex_back_slot): full Rex + both hands behind the card.
# - Layer 2 (front_vp -> rex_front_slot): front-clipped gripping fingers + flat hard-edged contact shadow.
# Everything (SubViewports, World3D, Environment+LUT, meshes, Rex atlas, JS scene) is freed on close.
class_name RexPeekStage
extends Node

const REX_JSON := "res://baked/characters/rex.json"
const REX_BIN := "res://baked/characters/rex.bin"

const COMPOSITE_SHADER := preload("res://shaders/rex_peek_composite.gdshader")
const FRONT_HAND_SHADER := preload("res://shaders/rex_peek_hand_front.gdshader")
const CHARACTER_SHADER := preload("res://shaders/character.gdshader")

## Hot-phone 30 fps throttle with 2 ms slack (rexPeek.ts HOT_FRAME_MS).
const HOT_FRAME_SEC := 1.0 / 30.0 - 0.002
const MAX_STEP_DT := 0.1

var sim: SimBridge
var screen: WhatsNewScreen
var back_slot: Control
var front_slot: Control

# Reference frame & camera metrics populated from live PEEK_CONFIG / REX_PEEK_METRICS.
var _ref_w := 360.0
var _ref_h := 369.0
var _pad_top := 27.0
var _frame_w := 456.0
var _frame_h := 396.0
var _frame_back_h := 331.0
var _frame_front_off_y := 321.0
var _frame_front_h := 75.0
var _frame_ledge_y := 325.0
var _frame_scale := 3.0
var _css_width := 152.0
var _css_height := 132.0
var _css_ledge_y := 325.0 / 3.0
var _cam_fov := 20.1
var _cam_pos := Vector3(3.65, 1.84, 0.0)
var _cam_look := Vector3(0.0, 1.595, 0.0)
var _cam_near := 0.1
var _cam_far := 30.0
var _shadow_dx_css := 0.45
var _shadow_dy_css := 0.95

# 3D scene resources (created lazily on open, freed completely on release).
var _world: World3D
var _env: Environment
var _back_vp: SubViewport
var _front_vp: SubViewport
var _back_cam: Camera3D
var _front_cam: Camera3D
var _rig_root: Node3D
var _skeleton: Skeleton3D
var _body_mi: MeshInstance3D
var _body_mat: ShaderMaterial
var _hand_r_root: Node3D
var _hand_l_root: Node3D
var _hand_r_meshes: Array[MeshInstance3D] = []
var _hand_l_meshes: Array[MeshInstance3D] = []
var _front_hand_r: Array[MeshInstance3D] = []
var _front_hand_l: Array[MeshInstance3D] = []
var _back_mat: ShaderMaterial
var _front_mat: ShaderMaterial

# Measured rects and backing sizes (updated only in measure(), zero per-frame layout reads).
var _full_w := 0
var _full_h := 0
var _back_h := 0
var _front_off_y := 0
var _front_h := 0
var _back_rect := Rect2()
var _front_rect := Rect2()

# Runtime state.
var _open := false
var _stopped := false
var _paused := false
var _reduced := false
var _shown := false
var _front_has_hands := false
var _face_active := false
var _force_front := true
var _reduced_paints := 0
var _hot_accum := 0.0

func attach(target_screen: WhatsNewScreen, bridge: SimBridge, back: Control, front: Control) -> void:
	screen = target_screen
	sim = bridge
	back_slot = back
	front_slot = front
	if back_slot and not back_slot.draw.is_connected(_draw_back):
		back_slot.draw.connect(_draw_back)
	if front_slot and not front_slot.draw.is_connected(_draw_front):
		front_slot.draw.connect(_draw_front)

func open(reduced_motion: bool) -> void:
	release()
	if sim == null or back_slot == null or front_slot == null:
		return
	var rex_text := FileAccess.get_file_as_string(REX_JSON)
	var rex_bytes := FileAccess.get_file_as_bytes(REX_BIN)
	if rex_text.is_empty() or rex_bytes.is_empty():
		push_error("RexPeekStage: rex baked assets missing")
		return
	var built := sim.rex_peek_open(rex_text, rex_bytes, reduced_motion)
	if built.is_empty():
		return
	var info: Dictionary = built.info
	var bytes: PackedByteArray = built.bytes
	_read_config(info)
	_build_scene(info, bytes)

	_open = true
	_stopped = false
	_paused = false
	_reduced = reduced_motion
	_shown = reduced_motion
	_front_has_hands = false
	_face_active = false
	_force_front = true
	_reduced_paints = 3 if reduced_motion else 0
	_hot_accum = 0.0

	measure()
	# Initial warm pass: compiles shaders and uploads buffers during the 300 ms rise delay (zero stutter).
	var out := sim.rex_peek_step(0.0)
	_apply_frame(out, true)
	if _back_vp:
		_back_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	if _front_vp:
		_front_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_redraw_slots()

## Stops stepping immediately on close while keeping the last painted frame visible during the 140 ms exit fade.
func stop() -> void:
	if not _open or _stopped:
		return
	_stopped = true
	if sim != null:
		sim.rex_peek_do({"op": "stop"})
	if _back_vp:
		_back_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _front_vp:
		_front_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED

## Frees both SubViewports, the shared World3D, all meshes/atlas/LUT, and the JS RexPeekScene.
func release() -> void:
	var was_open := _open
	_open = false
	_stopped = false
	_paused = false
	_shown = false
	_front_has_hands = false
	_face_active = false
	_reduced_paints = 0
	_hot_accum = 0.0
	_full_w = 0
	_full_h = 0
	_back_h = 0
	_front_off_y = 0
	_front_h = 0

	if is_instance_valid(back_slot):
		back_slot.material = null
		back_slot.queue_redraw()
	if is_instance_valid(front_slot):
		front_slot.material = null
		front_slot.queue_redraw()

	_hand_r_meshes.clear()
	_hand_l_meshes.clear()
	_front_hand_r.clear()
	_front_hand_l.clear()
	_rig_root = null
	_skeleton = null
	_body_mi = null
	_body_mat = null
	_hand_r_root = null
	_hand_l_root = null
	_back_cam = null
	_front_cam = null
	_back_mat = null
	_front_mat = null

	if is_instance_valid(_front_vp):
		_front_vp.world_3d = null
		_front_vp.queue_free()
	_front_vp = null
	if is_instance_valid(_back_vp):
		_back_vp.world_3d = null
		_back_vp.queue_free()
	_back_vp = null
	if _world != null:
		_world.environment = null
		_world = null
	_env = null

	if was_open and sim != null and not sim.worker_owned:
		sim.rex_peek_do({"op": "release"})

func set_paused(paused: bool) -> void:
	_paused = paused
	if paused:
		if _back_vp:
			_back_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if _front_vp:
			_front_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	elif _open and not _stopped:
		measure()
		_hot_accum = 0.0
		if _reduced:
			_reduced_paints = 2

func set_reduced_motion(reduced_motion: bool) -> void:
	if not _open or reduced_motion == _reduced:
		return
	_reduced = reduced_motion
	if sim != null:
		sim.rex_peek_do({"op": "reduced", "on": reduced_motion})
	_force_front = true
	_hot_accum = 0.0
	if reduced_motion:
		_reduced_paints = 3
		var out := sim.rex_peek_step(0.0)
		_apply_frame(out, true)
	else:
		_reduced_paints = 0
		var out := sim.rex_peek_step(0.0)
		_apply_frame(out, true)

func on_action(kind: String) -> void:
	if _open and not _stopped and not _reduced and sim != null:
		sim.rex_peek_do({"op": "action", "kind": kind})

func on_slide_changed(direction: int) -> void:
	if _open and not _stopped and not _reduced and sim != null:
		sim.rex_peek_do({"op": "slide", "dir": direction})

func on_drag(ratio: float) -> void:
	if _open and not _stopped and not _reduced and sim != null:
		sim.rex_peek_do({"op": "drag", "ratio": ratio})

func on_film_motion(x: float, y: float, stage: String) -> void:
	if _open and not _stopped and not _reduced and sim != null:
		sim.rex_peek_do({"op": "film", "x": x, "y": y, "stage": stage})

func on_film_loop() -> void:
	if _open and not _stopped and sim != null:
		sim.rex_peek_do({"op": "loop"})

func on_film_hit() -> void:
	if _open and not _stopped and not _reduced and sim != null:
		sim.rex_peek_do({"op": "hit"})

## Updates backing SubViewport sizes, camera frustums, CSS draw rects and front shadow offset (never per frame).
func measure() -> void:
	if not _open or screen == null or _back_vp == null or _front_vp == null:
		return
	var m := screen.rex_metrics()
	var rex_scale := float(m.get("rex_scale", 1.0))
	var rex_x := float(m.get("rex_x", 0.0))
	var ledge_y := float(m.get("ledge_y", 0.0))
	var dpr := minf(maxf(1.0, screen.ui_scale), _frame_scale)

	var full_css_w := _css_width * rex_scale
	var full_css_h := _css_height * rex_scale
	var full_w := maxi(2, roundi(full_css_w * dpr))
	var full_h := maxi(2, roundi(float(full_w) * _frame_h / _frame_w))
	var back_h := mini(full_h, maxi(2, roundi(float(full_h) * _frame_back_h / _frame_h)))
	var front_off_y := roundi(float(full_h) * _frame_front_off_y / _frame_h)
	var front_h := mini(full_h - front_off_y, maxi(2, roundi(float(full_h) * _frame_front_h / _frame_h)))

	var resized := full_w != _full_w or full_h != _full_h or back_h != _back_h or front_off_y != _front_off_y or front_h != _front_h
	_full_w = full_w
	_full_h = full_h
	_back_h = back_h
	_front_off_y = front_off_y
	_front_h = front_h

	# Place back and front rects in exact backing-pixel fractions of the full frame so row ledgeY aligns to 0.0 px.
	var full_top_y := ledge_y - _css_ledge_y * rex_scale
	var x := rex_x - full_css_w * 0.5
	_back_rect = Rect2(x, full_top_y, full_css_w, full_css_h * (float(back_h) / float(full_h)))
	_front_rect = Rect2(
		x,
		full_top_y + full_css_h * (float(front_off_y) / float(full_h)),
		full_css_w,
		full_css_h * (float(front_h) / float(full_h))
	)

	if resized:
		_back_vp.size = Vector2i(full_w, back_h)
		_front_vp.size = Vector2i(full_w, front_h)
		_sync_cameras()
		_sync_front_shadow()
		_force_front = true
		if sim != null:
			sim.rex_peek_do({"op": "invalidate"})
		if _reduced:
			_reduced_paints = 2
	_redraw_slots()

func _process(delta: float) -> void:
	if not _open or _stopped or _paused or sim == null:
		return
	if _reduced:
		if _reduced_paints > 0:
			_reduced_paints -= 1
			if _back_vp:
				_back_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
			if _front_vp and _front_has_hands:
				_front_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		return

	var step_dt := minf(delta, MAX_STEP_DT)
	var hot := GraphicsQuality.level >= 2 or GraphicsQuality.low_power
	if hot:
		_hot_accum += step_dt
		if _hot_accum < HOT_FRAME_SEC:
			return
		step_dt = minf(_hot_accum, MAX_STEP_DT)
		_hot_accum = 0.0

	var out := sim.rex_peek_step(step_dt)
	_apply_frame(out, false)

func _exit_tree() -> void:
	release()

# --- Scene construction (live PEEK_CONFIG camera, lighting, tonemapping, threeExport meshes) ------

func _read_config(info: Dictionary) -> void:
	var cfg: Dictionary = info.get("config", {})
	var f: Dictionary = cfg.get("frame", {})
	var cam: Dictionary = cfg.get("camera", {})
	var sh: Dictionary = cfg.get("shadow", {})
	var met: Dictionary = info.get("metrics", {})
	var mf: Dictionary = met.get("frame", {})

	_ref_w = float(f.get("refWidth", 360.0))
	_ref_h = float(f.get("refHeight", 369.0))
	_pad_top = float(f.get("padTop", 27.0))
	_frame_w = float(f.get("width", 456.0))
	_frame_h = float(f.get("height", 396.0))
	_frame_back_h = float(f.get("backHeight", 331.0))
	_frame_front_off_y = float(f.get("frontOffsetY", 321.0))
	_frame_front_h = float(f.get("frontHeight", 75.0))
	_frame_scale = float(f.get("scale", 3.0))
	_frame_ledge_y = float(mf.get("ledgeY", 325.0))
	_css_width = float(mf.get("cssWidth", 152.0))
	_css_height = float(mf.get("cssHeight", 132.0))
	_css_ledge_y = _frame_ledge_y / _frame_scale

	_cam_fov = float(cam.get("fov", 20.1))
	_cam_pos = Vector3(float(cam.get("x", 3.65)), float(cam.get("y", 1.84)), 0.0)
	_cam_look = Vector3(0.0, float(cam.get("lookY", 1.595)), 0.0)
	_cam_near = float(cam.get("near", 0.1))
	_cam_far = float(cam.get("far", 30.0))

	_shadow_dx_css = float(sh.get("dxCss", 0.45))
	_shadow_dy_css = float(sh.get("dyCss", 0.95))

func _build_scene(info: Dictionary, bytes: PackedByteArray) -> void:
	var cfg: Dictionary = info.get("config", {})
	var lt: Dictionary = cfg.get("light", {})
	var ledge: Dictionary = cfg.get("ledge", {})
	var msaa := Viewport.MSAA_DISABLED if GraphicsQuality.tier == "low" else Viewport.MSAA_4X

	_env = Environment.new()
	_env.background_mode = Environment.BG_CLEAR_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color.BLACK
	_env.ambient_light_energy = 0.0
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	NeutralTonemap.apply(_env, float(lt.get("exposure", 1.15)), "neutral")

	_world = World3D.new()
	_world.environment = _env

	_back_vp = SubViewport.new()
	_back_vp.name = "RexPeekBackVP"
	_back_vp.world_3d = _world
	_back_vp.transparent_bg = true
	_back_vp.use_hdr_2d = true
	_back_vp.msaa_3d = msaa
	_back_vp.positional_shadow_atlas_size = 0
	_back_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_back_vp)

	_front_vp = SubViewport.new()
	_front_vp.name = "RexPeekFrontVP"
	_front_vp.world_3d = _world
	_front_vp.transparent_bg = true
	_front_vp.use_hdr_2d = true
	_front_vp.msaa_3d = msaa
	_front_vp.positional_shadow_atlas_size = 0
	_front_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_front_vp)

	# Sunny lobby-matched directional lights (warm sun + soft sky fill, zero rim, zero shadows).
	var sun_dir_arr: Array = lt.get("sunDir", [0.68, 0.62, -0.48])
	var fill_dir_arr: Array = lt.get("fillDir", [0.7, 0.25, 0.65])
	var lights := [
		[_hex_color(int(lt.get("sunColor", 0xfff0d4))), float(lt.get("sunIntensity", 2.75)), Vector3(float(sun_dir_arr[0]), float(sun_dir_arr[1]), float(sun_dir_arr[2]))],
		[_hex_color(int(lt.get("fillColor", 0xe6f2ff))), float(lt.get("fillIntensity", 0.65)), Vector3(float(fill_dir_arr[0]), float(fill_dir_arr[1]), float(fill_dir_arr[2]))]
	]
	for spec in lights:
		var light := DirectionalLight3D.new()
		light.light_color = spec[0]
		light.light_energy = float(spec[1]) / PI
		light.shadow_enabled = false
		light.layers = 3   # both passes: a camera's cull_mask drops lights too, and the front one sees layer 2 only
		_back_vp.add_child(light)
		var dir_pos := (spec[2] as Vector3).normalized() * 10.0
		light.look_at_from_position(dir_pos, Vector3.ZERO, Vector3.UP)

	# Cameras sharing identical world pose, split by visual layer (1 = back pass, 2 = front pass).
	_back_cam = Camera3D.new()
	_back_cam.compositor = NeutralTonemap.own_pass()
	_back_cam.cull_mask = 1
	_back_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_back_vp.add_child(_back_cam)
	_back_cam.look_at_from_position(_cam_pos, _cam_look, Vector3.UP)
	_back_cam.current = true

	_front_cam = Camera3D.new()
	_front_cam.compositor = NeutralTonemap.own_pass()
	_front_cam.cull_mask = 2
	_front_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_front_vp.add_child(_front_cam)
	_front_cam.look_at_from_position(_cam_pos, _cam_look, Vector3.UP)
	_front_cam.current = true

	var hemi_sky := _hex_linear3(int(lt.get("hemiSky", 0xeef6ff)))
	var hemi_ground := _hex_linear3(int(lt.get("hemiGround", 0xa89b82)))
	var hemi_intensity := float(lt.get("hemiIntensity", 1.55))

	# Import live threeExport meshes: [0] smoothed/hand-stripped Rex body, [1..4] procedural hands with morphs.
	var scene_desc: Dictionary = info.scene
	var meshes: Array[ArrayMesh] = []
	for g in scene_desc.geometries:
		meshes.append(ThreeImport._mesh(g, bytes))

	# 1. Rex skinned body (Layer 1 only).
	var body_node_desc: Dictionary = scene_desc.nodes[0]
	var body_mesh: ArrayMesh = meshes[int(body_node_desc.mesh.geometry)]
	_rig_root = Node3D.new()
	_rig_root.name = "RexPeekRig"
	_back_vp.add_child(_rig_root)

	_skeleton = Skeleton3D.new()
	_rig_root.add_child(_skeleton)
	var skin := Skin.new()
	var bone_order: Array = info.boneOrder
	var joints: Dictionary = info.joints
	var digits: Dictionary = info.digitJoints if info.digitJoints is Dictionary else {}
	for b in bone_order.size():
		var bname := str(bone_order[b])
		_skeleton.add_bone(bname)
		var j: Array = joints.get(bname, digits.get(bname, [0.0, 0.0, 0.0]))
		skin.add_bind(b, Transform3D(Basis(), -Vector3(float(j[0]), float(j[1]), float(j[2]))))

	_body_mat = ShaderMaterial.new()
	_body_mat.shader = CHARACTER_SHADER
	var atlas := CharacterLibrary.picture("rex")
	if atlas != null:
		_body_mat.set_shader_parameter("albedo_map", atlas)
		_body_mat.set_shader_parameter("use_map", true)
	_body_mat.set_shader_parameter("use_vertex_color", bool(info.get("vertexColors", true)))
	_body_mat.set_shader_parameter("roughness_value", float(info.get("roughness", 0.82)))
	_body_mat.set_shader_parameter("hemi_sky", hemi_sky)
	_body_mat.set_shader_parameter("hemi_ground", hemi_ground)
	_body_mat.set_shader_parameter("hemi_intensity", hemi_intensity)
	var face := sim.character_face("rex")
	for key in face:
		var v: Array = face[key]
		_body_mat.set_shader_parameter(key, Vector4(float(v[0]), float(v[1]), float(v[2]), float(v[3])) if v.size() == 4 else Vector3(float(v[0]), float(v[1]), float(v[2])))

	_body_mi = MeshInstance3D.new()
	_body_mi.name = "RexBody"
	_body_mi.mesh = body_mesh
	_body_mi.material_override = _body_mat
	_body_mi.layers = 1
	_body_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body_mi.extra_cull_margin = 4.0
	_skeleton.add_child(_body_mi)
	_body_mi.skin = skin
	_body_mi.skeleton = NodePath("..")

	# 2. Procedural gripping hands (shared ArrayMeshes with GPU blend shapes on Layer 1 back & Layer 2 front).
	var front_x := float(ledge.get("frontX", 0.345))
	var cut_y := float(ledge.get("y", 1.255)) + float(ledge.get("occludePadY", 0.002))
	var back_mats := {}
	var front_mats := {}

	_hand_r_root = Node3D.new()
	_hand_r_root.name = "RexGripHandR"
	_back_vp.add_child(_hand_r_root)
	_hand_l_root = Node3D.new()
	_hand_l_root.name = "RexGripHandL"
	_back_vp.add_child(_hand_l_root)

	# Nodes 1, 2 = handR (glove, skin); nodes 3, 4 = handL (glove, skin).
	for idx in range(1, mini(5, scene_desc.nodes.size())):
		var nd: Dictionary = scene_desc.nodes[idx]
		var hand_mesh: ArrayMesh = meshes[int(nd.mesh.geometry)]
		var mat_id := int(nd.mesh.material)
		var md: Dictionary = scene_desc.materials[mat_id]

		if not back_mats.has(mat_id):
			var bm := ThreeImport._material(md, [], {}) as ShaderMaterial
			bm.set_shader_parameter("hemi_sky", hemi_sky)
			bm.set_shader_parameter("hemi_ground", hemi_ground)
			bm.set_shader_parameter("hemi_intensity", hemi_intensity)
			back_mats[mat_id] = bm

			var fm := ShaderMaterial.new()
			fm.shader = FRONT_HAND_SHADER
			var c: Array = md.color
			fm.set_shader_parameter("base_color", Vector3(float(c[0]), float(c[1]), float(c[2])))
			fm.set_shader_parameter("use_vertex_color", bool(md.vertexColors))
			fm.set_shader_parameter("roughness_value", float(md.roughness))
			fm.set_shader_parameter("metalness_value", float(md.metalness))
			fm.set_shader_parameter("hemi_sky", hemi_sky)
			fm.set_shader_parameter("hemi_ground", hemi_ground)
			fm.set_shader_parameter("hemi_intensity", hemi_intensity)
			fm.set_shader_parameter("ledge_cam", _cam_pos)
			fm.set_shader_parameter("ledge_cut", Vector2(front_x, cut_y))
			front_mats[mat_id] = fm

		var parent_root := _hand_r_root if idx <= 2 else _hand_l_root
		var target_all := _hand_r_meshes if idx <= 2 else _hand_l_meshes
		var target_front := _front_hand_r if idx <= 2 else _front_hand_l

		var mi_back := MeshInstance3D.new()
		mi_back.mesh = hand_mesh
		mi_back.material_override = back_mats[mat_id]
		mi_back.layers = 1
		mi_back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi_back.extra_cull_margin = 4.0
		parent_root.add_child(mi_back)
		target_all.append(mi_back)

		var mi_front := MeshInstance3D.new()
		mi_front.mesh = hand_mesh
		mi_front.material_override = front_mats[mat_id]
		mi_front.layers = 2
		mi_front.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi_front.extra_cull_margin = 4.0
		parent_root.add_child(mi_front)
		target_all.append(mi_front)
		target_front.append(mi_front)

	# 3. 2D composite materials for back and front slots.
	_back_mat = ShaderMaterial.new()
	_back_mat.shader = COMPOSITE_SHADER
	_back_mat.set_shader_parameter("shadow_enabled", false)
	back_slot.material = _back_mat

	_front_mat = ShaderMaterial.new()
	_front_mat.shader = COMPOSITE_SHADER
	_front_mat.set_shader_parameter("shadow_enabled", true)
	front_slot.material = _front_mat

func _sync_cameras() -> void:
	if _back_cam == null or _front_cam == null or _full_h <= 0:
		return
	# Exact equivalent of three.js PerspectiveCamera(fov, refW/refH) + setViewOffset(refW, refH, -padL, -padT, fullW, fullH).
	var height0 := 2.0 * _cam_near * tan(deg_to_rad(_cam_fov) * 0.5)
	var full_top := height0 * (0.5 + _pad_top / _ref_h)
	var full_bottom := -height0 * 0.5
	var px_h := (full_top - full_bottom) / float(_full_h)

	var back_size := float(_back_h) * px_h
	var back_off_y := full_top - 0.5 * back_size
	_back_cam.set_frustum(back_size, Vector2(0.0, back_off_y), _cam_near, _cam_far)

	var front_size := float(_front_h) * px_h
	var front_off_y := full_top - (float(_front_off_y) + 0.5 * float(_front_h)) * px_h
	_front_cam.set_frustum(front_size, Vector2(0.0, front_off_y), _cam_near, _cam_far)

func _sync_front_shadow() -> void:
	if _front_mat == null or _full_w <= 0 or _front_h <= 0:
		return
	var css_scale := float(_full_w) / _css_width
	var dx_px := maxf(1.0, roundf(_shadow_dx_css * css_scale))
	var dy_px := maxf(1.0, roundf(_shadow_dy_css * css_scale))
	var local_ledge_y := (float(_full_h) * _frame_ledge_y) / _frame_h - float(_front_off_y)
	_front_mat.set_shader_parameter("shadow_uv_offset", Vector2(dx_px / float(_full_w), dy_px / float(_front_h)))
	_front_mat.set_shader_parameter("ledge_v", clampf(local_ledge_y / float(_front_h), 0.0, 1.0))

# --- Per-frame pose application (zero allocations) ------------------------------------------------

func _apply_frame(out: PackedFloat32Array, force_redraw: bool) -> void:
	if out.size() < 56 or _skeleton == null:
		return
	var now_shown := out[0] > 0.5
	var front_dirty := (out[1] > 0.5) or _force_front
	var hand_r_front := out[2] > 0.5
	var hand_l_front := out[3] > 0.5
	var r_open := out[4]
	var r_squeeze := out[5]
	var l_open := out[6]
	var l_squeeze := out[7]

	_hand_r_root.transform = _xf(out, 8)
	_hand_l_root.transform = _xf(out, 20)
	for mi in _hand_r_meshes:
		if mi.get_blend_shape_count() >= 2:
			mi.set_blend_shape_value(0, r_open)
			mi.set_blend_shape_value(1, r_squeeze)
	for mi in _hand_l_meshes:
		if mi.get_blend_shape_count() >= 2:
			mi.set_blend_shape_value(0, l_open)
			mi.set_blend_shape_value(1, l_squeeze)
	for mi in _front_hand_r:
		mi.visible = hand_r_front
	for mi in _front_hand_l:
		mi.visible = hand_l_front

	# Face uniforms (exact same layout as ActorViews._face / characterFace.ts FaceLayer.apply).
	var moving := false
	for i in 11:
		if absf(out[32 + i]) > 0.002:
			moving = true
			break
	if moving:
		_face_active = true
		_body_mi.set_instance_shader_parameter("face_lid", Vector4(out[32], out[33], out[34], out[35]))
		_body_mi.set_instance_shader_parameter("face_look", Vector4(out[36], out[37], out[38], out[39]))
		_body_mi.set_instance_shader_parameter("face_move", Vector4(out[40], out[41], out[42], 1.0))
	elif _face_active:
		_face_active = false
		_body_mi.set_instance_shader_parameter("face_move", Vector4.ZERO)

	_rig_root.transform = _xf(out, 43)
	var bone_count := mini(int(out[55]), _skeleton.get_bone_count())
	var at := 56
	for b in bone_count:
		if at + 12 > out.size():
			break
		_skeleton.set_bone_pose(b, _xf(out, at))
		at += 12

	var any_front := now_shown and (hand_r_front or hand_l_front)
	var slots_dirty := force_redraw or (now_shown != _shown) or (any_front != _front_has_hands)
	_shown = now_shown
	_front_has_hands = any_front

	if now_shown:
		if _back_vp:
			_back_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		if front_dirty:
			_force_front = false
			if _front_vp and any_front:
				_front_vp.render_target_update_mode = SubViewport.UPDATE_ONCE

	if slots_dirty:
		_redraw_slots()

func _redraw_slots() -> void:
	if is_instance_valid(back_slot):
		back_slot.queue_redraw()
	if is_instance_valid(front_slot):
		front_slot.queue_redraw()

func _draw_back() -> void:
	if not _open or not _shown or _back_vp == null or not _back_rect.has_area():
		return
	back_slot.draw_texture_rect(_back_vp.get_texture(), _back_rect, false)

func _draw_front() -> void:
	if not _open or not _shown or not _front_has_hands or _front_vp == null or not _front_rect.has_area():
		return
	front_slot.draw_texture_rect(_front_vp.get_texture(), _front_rect, false)

static func _xf(a: PackedFloat32Array, o: int) -> Transform3D:
	return Transform3D(
		Vector3(a[o], a[o + 1], a[o + 2]),
		Vector3(a[o + 3], a[o + 4], a[o + 5]),
		Vector3(a[o + 6], a[o + 7], a[o + 8]),
		Vector3(a[o + 9], a[o + 10], a[o + 11])
	)

static func _hex_color(hex: int) -> Color:
	return Color(float((hex >> 16) & 255) / 255.0, float((hex >> 8) & 255) / 255.0, float(hex & 255) / 255.0)

static func _hex_linear3(hex: int) -> Vector3:
	var c := _hex_color(hex).srgb_to_linear()
	return Vector3(c.r, c.g, c.b)
