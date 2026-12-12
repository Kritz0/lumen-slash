extends VBoxContainer
## The in-game keyboard (German QWERTZ), used where SteamVR's keyboard is not available.

@onready var game: Game = Game.instance


func _ready() -> void:
	for node in find_children("*", "Button", true, false):
		var button := node as Button
		match str(button.name):
			"Backspace":
				button.pressed.connect(func() -> void: game.keyboard._kb_back())
			"Space":
				button.pressed.connect(func() -> void: game.keyboard._kb_type(" "))
			"Clear":
				button.pressed.connect(func() -> void: game.keyboard._kb_set(""))
			_:
				button.pressed.connect(func() -> void: game.keyboard._kb_type(button.text))
