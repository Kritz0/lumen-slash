class_name SongSelection
extends Node

## The song picked in the menu and the data loaded for it.

@onready var game: Game = Game.instance

var cur_meta: Dictionary = {}
var cur_data: Dictionary = {}


func _hs_key(diff: String) -> String:
	var key := "%s:%s" % [str(cur_meta.get("key", "-")), diff]
	return key if song_mode == "Standard" else key + ":" + song_mode


func _select_song(meta: Dictionary) -> void:
	var d := game.lib.load_song(meta)
	if d.has("err"):
		cur_meta = {}
		cur_data = {}
		game.song_panel.main_msg.text = "%s: %s" % [str(meta.get("name", "?")), str(d["err"])]
		game.song_panel._update_song_ui()
		return
	cur_meta = meta
	cur_data = d
	game.timing.bpm = float(d["bpm"])
	_apply_mode("Standard" if d["modes"].has("Standard") else str(d["modes"].keys()[0]))
	game.timing.spb = 60.0 / game.timing.bpm
	song_len = float(d["length"])
	game.sound.audio.stream = d["audio"]
	game.song_panel.main_msg.text = ""
	game.song_panel._update_song_ui()


func _apply_mode(mode_name: String) -> void:
	song_mode = mode_name
	cur_data.merge(cur_data["modes"][mode_name], true)
	# colours of the hardest difficulty while browsing; _start takes the chosen one
	var found: Dictionary = {}
	for d in Const.DIFFS:
		if cur_data["diffs"].has(d):
			found = cur_data["colors"][d]
	Palette.map_colors = found
	game.world._apply_theme()


func _cycle_song_mode() -> void:
	if cur_data.is_empty():
		return
	var keys: Array = cur_data["modes"].keys()
	_apply_mode(str(keys[(keys.find(song_mode) + 1) % keys.size()]))
	game.song_panel._update_song_ui()
var song_len := 0.0
var song_mode := "Standard"

