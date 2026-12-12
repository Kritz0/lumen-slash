class_name PauseMenu
extends CenterContainer

## Shown while a song is paused.

@onready var game: Game = Game.instance



func _ready() -> void:
	%Resume.pressed.connect(func() -> void: game._set_paused(false))
	%Restart.pressed.connect(func() -> void:
		game._unpause_now()
		game._start(game.diff_name))
	%PauseBack.pressed.connect(func() -> void: game._back_to_menu())
