# Dev: the results screen alone with a made-up result (like the live debug_results), for screenshots.
extends Node
func _ready() -> void:
	var sim := SimBridge.new()
	var spec := {"outcome": "defeat", "placement": 12, "eliminations": 2, "damageDealt": 340, "survivalTimeSeconds": 168, "xpEarned": 55, "currencyEarned": 15}
	for arg in OS.get_cmdline_user_args():
		if arg == "--win":
			spec = {"outcome": "victory", "placement": 1, "eliminations": 7, "damageDealt": 1265, "survivalTimeSeconds": 512, "xpEarned": 140, "currencyEarned": 60}
		elif arg == "--levelup":
			spec.xpEarned = 330
	var layer := CanvasLayer.new()
	add_child(layer)
	var screen := ResultsScreen.new()
	layer.add_child(screen)
	screen.show_result(sim.results({"profile": {"level": 1, "xp": 0}, "spec": spec}))
