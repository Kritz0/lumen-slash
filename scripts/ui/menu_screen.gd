class_name MenuScreen
extends CanvasLayer

## Everything drawn on the menu panel: main menu, pause, result, and the red hit flash.
## Open scenes/ui/menu_screen.tscn to change the layout.

@onready var game: Game = Game.instance
@onready var menu_dim: ColorRect = $Dim
@onready var main_row: HBoxContainer = $Main/Row
@onready var menu_roots: Dictionary = {"main": $Main, "pause": $Pause, "result": $Result}



func _fit_main() -> void:
	# the four panels share the whole menu surface, in width and height
	var area := (menu_roots["main"] as Control).size
	var need := main_row.get_combined_minimum_size()
	if need.x <= 0.0 or area.x <= 0.0:
		return
	var room := area - Vector2(16, 16)
	var s := minf(room.x / need.x, room.y / need.y)
	main_row.size = room / s
	main_row.scale = Vector2(s, s)
	main_row.position = Vector2(8, 8)


func _show_panel(which: String) -> void:
	if which != "main" and game.sound.prev_player:
		game.sound.song_preview = false
		game.sound.prev_player.stop()
	if menu_dim:
		menu_dim.visible = which == "main"
	for k in menu_roots.keys():
		(menu_roots[k] as Control).visible = (k == which)

