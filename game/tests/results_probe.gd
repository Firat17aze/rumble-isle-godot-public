extends SceneTree
func _init() -> void:
	var sim := SimBridge.new()
	print(sim.results({"profile": {"level": 1, "xp": 0}, "spec": {"outcome": "defeat", "placement": 12, "eliminations": 2, "damageDealt": 340, "survivalTimeSeconds": 168, "xpEarned": 55, "currencyEarned": 15}}))
	sim.create_match({"seed": 5, "maxPlayers": 40, "island": "", "drop": null})
	for i in 200:
		sim.step(Vector2.ZERO, null, false, false, 8)
	print(sim.results({"profile": {"level": 3, "xp": 10}}))
	quit()
