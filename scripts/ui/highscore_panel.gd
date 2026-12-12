class_name HighscorePanel
extends PanelContainer

## Right of the main menu: the highscores of the picked song, and the clock.

@onready var game: Game = Game.instance
@onready var scores_label: Label = %Scores



func _refresh_menu_info() -> void:
	var t := Time.get_time_dict_from_system()
	game.song_panel.clock_label.text = "%d:%02d %s" % [(int(t["hour"]) + 11) % 12 + 1, int(t["minute"]), "PM" if int(t["hour"]) >= 12 else "AM"]
	var txt := ""
	for d in Const.DIFFS:
		if not game.song.cur_data.get("diffs", {}).has(d):
			continue
		var arr: Array = Settings.highs.get(game.song._hs_key(d), [])
		txt += "%s\n" % (d if d != "ExpertPlus" else "Expert +")
		if arr.is_empty():
			txt += "   -\n"
		for i in mini(arr.size(), 3):
			txt += "   %d.  %d\n" % [i + 1, int(arr[i])]
	scores_label.text = txt

