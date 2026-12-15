# Projectiles drawn with the live game's own looks (createProjectileMesh, exported once per look
# through the worker: LookLibrary), pooled per look, placed as
# rendering/systems/projectiles.ts does: interpolated, 0.58 up (rockets 0.68), turned along the
# velocity, the tracer streak growing out of the muzzle.
class_name ProjectileViews
extends Node3D

class Shot:
	var node: Node3D
	var look_id := 0
	var streak: Node3D
	var origin := Vector2.ZERO
	var seen := 0
	## A skin bullet's motion (extras.anim): its moving nodes, and the step it was first drawn.
	var anim_nodes: Array[Node3D] = []
	var born := 0

var looks: LookLibrary
var _pools := {}            # look id -> Array[Shot]
var _shots := {}            # projectile key -> Shot
var _frame_no := 0
var log_anim := false
var _checked := {}

func draw(frame: PackedFloat64Array, prev: PackedFloat64Array, alpha: float) -> void:
	_frame_no += 1
	var count := int(frame[SimBridge.H_PROJECTILES])
	var base := SimBridge.HEADER + int(frame[SimBridge.H_ACTORS]) * SimBridge.ACTOR_STRIDE
	var before := {}
	if prev.size() > SimBridge.HEADER:
		var pc := int(prev[SimBridge.H_PROJECTILES])
		var pb := SimBridge.HEADER + int(prev[SimBridge.H_ACTORS]) * SimBridge.ACTOR_STRIDE
		for i in pc:
			var o := pb + i * SimBridge.PROJECTILE_STRIDE
			before[int(prev[o])] = Vector2(prev[o + 1], prev[o + 2])
	for i in count:
		var o := base + i * SimBridge.PROJECTILE_STRIDE
		var key := int(frame[o])
		var look_id := int(frame[o + 6])
		var look := looks.get_look(look_id)
		if look == null:
			continue
		var shot: Shot = _shots.get(key)
		var now := Vector2(frame[o + 1], frame[o + 2])
		var shown: Vector2 = before[key].lerp(now, alpha) if before.has(key) else now
		if shot == null:
			shot = _take(look_id, look)
			shot.origin = shown
			shot.born = int(frame[0])
			_shots[key] = shot
		if not shot.anim_nodes.is_empty():
			_animate(shot, look.extras.anim, int(frame[0]) - shot.born)
		shot.seen = _frame_no
		shot.node.position = Vector3(shown.x, 0.68 if look.extras.get("splash", false) else 0.58, shown.y)
		shot.node.rotation = Vector3(0, -atan2(frame[o + 4], frame[o + 3]), 0)
		var streak_length := float(look.extras.get("streakLength", 0.0))
		if shot.streak and streak_length > 0.0:
			var flown := shown.distance_to(shot.origin)
			var sc := shot.streak.scale
			sc.x = clampf(flown + 0.35, 0.35, maxf(0.35, streak_length))
			shot.streak.scale = sc
	for key in _shots.keys():
		var shot: Shot = _shots[key]
		if shot.seen != _frame_no:
			shot.node.visible = false
			(_pools[shot.look_id] as Array).append(shot)
			_shots.erase(key)

func _take(look_id: int, look: LookLibrary.Look) -> Shot:
	var pool: Array = _pools.get(look_id, [])
	_pools[look_id] = pool
	if not pool.is_empty():
		var reused: Shot = pool.pop_back()
		reused.node.visible = true
		return reused
	var shot := Shot.new()
	shot.look_id = look_id
	var made := looks.instance(look)
	shot.node = made[0]
	shot.streak = made[1].get("streak")
	var anim: Variant = look.extras.get("anim")
	if anim is Dictionary:
		var order: Array[Node3D] = []
		ThreeImport._walk(shot.node, order)
		for index in anim.nodes:
			shot.anim_nodes.append(order[int(index)] if int(index) < order.size() else null)
		if log_anim and not _checked.has(look_id):
			# Age 0's sample is the pose the model was exported in: a wrong node order shows here.
			_checked[look_id] = true
			var worst := 0.0
			var data: Array = anim.data
			for n in shot.anim_nodes.size():
				var t := shot.anim_nodes[n].transform
				var got := [t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y, t.basis.y.z, t.basis.z.x, t.basis.z.y, t.basis.z.z, t.origin.x, t.origin.y, t.origin.z]
				for k in 12:
					worst = maxf(worst, absf(float(got[k]) - float(data[n * 12 + k])))
			print("[skin] bullet look %d animates %d parts over %d steps, age-0 pose off by %.5f" % [look_id, shot.anim_nodes.size(), int(anim.frames), worst])
	add_child(shot.node)
	return shot

## Poses the moving parts as live's animate(age) left them: age in whole sim steps (live:
## state.elapsed - born), held at the last sample past the bullet's life.
func _animate(shot: Shot, anim: Dictionary, age: int) -> void:
	var data: Array = anim.data
	var count := shot.anim_nodes.size()
	var f := clampi(age, 0, int(anim.frames) - 1)
	for n in count:
		var node := shot.anim_nodes[n]
		if node == null:
			continue
		var o := (f * count + n) * 12
		node.transform = Transform3D(Vector3(data[o], data[o + 1], data[o + 2]), Vector3(data[o + 3], data[o + 4], data[o + 5]),
			Vector3(data[o + 6], data[o + 7], data[o + 8]), Vector3(data[o + 9], data[o + 10], data[o + 11]))
