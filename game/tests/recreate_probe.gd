extends SceneTree
func _init() -> void:
	var sim := SimBridge.new()
	var a := sim.create_match({"seed": 11, "maxPlayers": 40, "island": "", "drop": {"target": null}})
	var b := sim.create_match({"seed": 11, "maxPlayers": 40, "island": "", "drop": {"target": {"x": 0, "z": 18}}})
	var ids_a := []
	var ids_b := []
	for l in a.loot: ids_a.append(str(l.id))
	for l in b.loot: ids_b.append(str(l.id))
	print("loot ", ids_a.size(), " vs ", ids_b.size(), " same=", ids_a == ids_b, " first ", ids_a.slice(0, 3), " ", ids_b.slice(0, 3))
	var act_a := []
	var act_b := []
	for x in a.actors: act_a.append(str(x.id))
	for x in b.actors: act_b.append(str(x.id))
	print("actors same=", act_a == act_b, " ", act_a.slice(0, 3), " ", act_b.slice(0, 3))
	var da := sim.view_descriptors()
	print("view descriptors ", str(da).length())
	quit()
