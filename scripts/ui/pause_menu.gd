class_name PauseMenu
extends CenterContainer

## Shown while a song is paused.

@onready var game: Game = Game.instance



func _ready() -> void:
	%Resume.pressed.connect(func() -> void: game.set_paused(false))
	%Restart.pressed.connect(func() -> void:
		game.unpause_now()
		game.start_song(game.diff_name))
	%PauseBack.pressed.connect(func() -> void: game.back_to_menu())
