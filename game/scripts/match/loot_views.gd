# Ground loot with the live game's looks (createLootMesh via LookLibrary), bobbing and spinning as
# rendering/systems/loot.ts does; loot far from the camera is not drawn.
class_name LootViews
extends Node3D

## loot.ts VIEW_DISTANCE-like cut (world units from the camera focus).
const VIEW_RADIUS := 70.0

class Item:
	var look_id := 0
	var pos := Vector2.ZERO
	var spin := 0.0
	var node: Node3D
	var scale := 1.0
	var spin_speed := 1.0
	## The ring that fills while someone stands on the item (updateLootPickupFill): its two layers.
	var fill: MeshInstance3D
	var edge: MeshInstance3D
	var ring := Vector2.ZERO
	var progress := 0   # 48ths
	var shown := 0

## lootMesh.ts PICKUP_STEPS, PICKUP_EDGE.
const PICKUP_STEPS := 48
const PICKUP_EDGE := 0.05
## Ring pieces by inner, outer and step, shared by every item (live's geo.ring cache).
static var _rings := {}

var looks: LookLibrary
var _items := {}

func add_item(item: Dictionary) -> void:
	var it := Item.new()
	it.look_id = int(item.get("look", -1))
	it.pos = Vector2(item.x, item.z)
	it.spin = randf() * TAU
	_items[item.id] = it

func remove_item(id: String) -> void:
	var it: Item = _items.get(id)
	if it == null:
		return
	if it.node:
		it.node.queue_free()
	_items.erase(id)

func draw(delta: float, focus: Vector3) -> void:
	for id in _items:
		var it: Item = _items[id]
		var near := it.pos.distance_to(Vector2(focus.x, focus.z)) < VIEW_RADIUS
		if it.node == null:
			if not near or it.look_id < 0:
				continue
			var look := looks.get_look(it.look_id)
			if look == null:
				continue
			var made := looks.instance(look)
			it.node = made[0]
			add_child(it.node)
			it.spin_speed = float(look.extras.get("spinSpeed", 1.0))
			it.scale = float(look.extras.get("scale", 1.0))
			it.fill = made[1].get("pickupFill")
			it.edge = made[1].get("pickupEdge")
			var ring: Array = look.extras.get("ring", [0.0, 0.0])
			it.ring = Vector2(ring[0], ring[1])
		it.node.visible = near
		if not near:
			continue
		it.spin += delta * it.spin_speed
		it.node.transform = Transform3D(Basis(Vector3.UP, it.spin).scaled(Vector3.ONE * it.scale),
			Vector3(it.pos.x, 0.4 + sin(it.spin * 2.1) * 0.08, it.pos.y))
		if it.shown != it.progress:
			it.shown = it.progress
			it.fill.visible = it.progress > 0
			it.edge.visible = it.progress > 0
			if it.progress > 0:
				it.fill.mesh = _ring(it.ring.x, it.ring.y, it.progress)
				it.edge.mesh = _ring(it.ring.x - PICKUP_EDGE, it.ring.y + PICKUP_EDGE, it.progress)

func set_progress(id: String, step: int) -> void:
	var it: Item = _items.get(id)
	if it:
		it.progress = step

## three's RingGeometry from -90 degrees round to `step` 48ths, in its XY plane facing +Z.
static func _ring(inner: float, outer: float, step: int) -> ArrayMesh:
	var key := Vector3(inner, outer, step)
	if _rings.has(key):
		return _rings[key]
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var index := PackedInt32Array()
	for i in step + 1:
		var d := Vector3(cos(-PI / 2.0 + TAU * i / PICKUP_STEPS), sin(-PI / 2.0 + TAU * i / PICKUP_STEPS), 0.0)
		points.append(d * inner)
		points.append(d * outer)
		normals.append(Vector3.BACK)
		normals.append(Vector3.BACK)
		if i < step:
			var v := i * 2
			index.append_array([v, v + 2, v + 1, v + 1, v + 2, v + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_rings[key] = mesh
	return mesh
