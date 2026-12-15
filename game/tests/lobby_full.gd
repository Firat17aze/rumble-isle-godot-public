# Dev: the lobby as it will run, the beach with its hero and the chrome over it.
extends Node

func _ready() -> void:
	var view := LobbyView.new()
	add_child(view)
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var screen := LobbyScreen.new()
	layer.add_child(screen)
	view.screen = screen
	screen.set_profile({"guest": 5841})
	screen.tapped.connect(func(name: String) -> void: print("[lobby] tapped ", name))
