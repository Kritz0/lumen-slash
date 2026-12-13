class_name ResultScreen
extends CenterContainer

## Shown when a song ends.

@onready var game: Game = Game.instance
@onready var result_label: Label = %ResultText



func _ready() -> void:
	%PlayAgain.pressed.connect(func() -> void: game.start_song(game.diff_name))
	%ResultBack.pressed.connect(func() -> void: game.back_to_menu())
