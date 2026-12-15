# The results' character on their stand (live CharacterStage.renderResultsPictures): whoever was played, rifle in
# hand in the skin it wears, with the face of the result. The live code poses and frames them
# (tools/sim/resultsHero.ts); this draws them once, see-through, in the studio's light.
class_name ResultsHero
extends CharacterPreview

## Where the feet stand in the picture (shares of its width and height), how wide 1 m is there (share of the
## width) and the stand's four tufts.
var feet := Vector2(0.4909, 0.7546)
var metre := 1.0
var tufts: Array[Vector2] = []
var _drawn := 0

func take(with: SimBridge, id: String, mood: String, wide: int, aspect: float) -> bool:
	sim = with
	size = Vector2i(wide, roundi(wide * aspect))
	_hero = ActorViews.new()
	_holder.add_child(_hero)
	_hero.setup_one(sim, id, "high")
	var skin := sim.player_weapon_skin("ranger")
	var pose := sim.results_hero({"id": id, "skin": skin, "mood": mood, "aspect": aspect})
	if pose.size() < 18:
		return false
	_hero.weapon_lookup = func(_i: int, gun_id: String) -> Variant:
		return [skin, _hero.weapons.skinned(sim, gun_id, skin, false) if skin != "" else _hero.weapons.parts(gun_id)]
	_hero.set_weapon(0, "ranger")
	_hero.library.set_light(IslandView._linear3("ffffff"), IslandView._linear3("6b5aa8"), 1.55)
	var lit: Array = []
	for mi in _hero.views[0].weapon.get_children():
		if (mi as MeshInstance3D).material_override is ShaderMaterial:
			lit.append((mi as MeshInstance3D).material_override)
	for m: ShaderMaterial in lit:
		m.set_shader_parameter("hemi_sky", IslandView._linear3("ffffff"))
		m.set_shader_parameter("hemi_ground", IslandView._linear3("6b5aa8"))
		m.set_shader_parameter("hemi_intensity", 1.55)
	_hero.views[0].scale = pose[0] / ActorViews.VISUAL_SCALE
	_camera.position = Vector3(pose[1], pose[2], pose[3])
	_camera.look_at(Vector3(pose[4], pose[5], pose[6]), Vector3.UP)
	# Square to the camera, carried on downward for the stand (setViewOffset).
	var near := 0.1
	var half := near * tan(deg_to_rad(13.0))
	_camera.keep_aspect = Camera3D.KEEP_WIDTH
	_camera.set_frustum(half * 2.0, Vector2(0.0, half * (1.0 - aspect)), near, 60.0)
	feet = Vector2(pose[7], pose[8])
	metre = pose[9]
	for i in 4:
		tufts.append(Vector2(pose[10 + i * 2], pose[11 + i * 2]))
	_hero.apply_pose(pose.slice(18))
	return true

func _process(_delta: float) -> void:
	# A picture: once everything is in, it isn't drawn again.
	_drawn += 1
	if _drawn > 6:
		render_target_update_mode = SubViewport.UPDATE_DISABLED
		set_process(false)

func _exit_tree() -> void:
	pass
