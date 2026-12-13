class_name TestRun
extends Node

## Start options for testing without a headset, given after "--":
##   --autoplay            the game cuts the blocks itself
##   --diff=Expert         start a song right away (also with --autoplay)
##   --song=KEY            which installed map to start
##   --quit-after=SECONDS  print the result and close
##   --shot=FILE.png       save a picture of the window before closing
##   --bs-test=QUERY       search BeatSaver, download the first hit and play it
##   --pl-test             open the playlists
## Without any of these the node does nothing.

var _query := ""
var _diff := ""
var _song := ""
var _shot := ""
var _quit_after := 0.0

@onready var game: Game = Game.instance


func _ready() -> void:
	set_process(false)


# true if the run is going to use the BeatSaver panel (or nobody is there to look at it)
func takes_browser() -> bool:
	var args := OS.get_cmdline_user_args()
	return "--autoplay" in args or "--pl-test" in args or Array(args).any(func(a: String) -> bool: return a.begins_with("--bs-test="))


# called once the game is ready
func start() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		var value := a.get_slice("=", 1)
		if a.begins_with("--quit-after="):
			_quit_after = float(value)
		elif a.begins_with("--shot="):
			_shot = value
		elif a.begins_with("--diff="):
			_diff = value
		elif a.begins_with("--song="):
			_song = value
		elif a.begins_with("--bs-test="):
			_query = value
	game.autoplay = "--autoplay" in args
	set_process(_quit_after > 0.0)
	if "--pl-test" in args:
		game.browser.toggle_playlists()
	if _query != "":
		game.beatsaver.search_done.connect(_on_search, CONNECT_ONE_SHOT)
		game.beatsaver.download_done.connect(_on_download, CONNECT_ONE_SHOT)
		game.beatsaver.search(_query)
	elif (game.autoplay or _diff != "") and not game.song_panel.lib_items.is_empty():
		if _song != "":
			game.song_panel.refresh_library(_song)
		_start_song()


func _process(delta: float) -> void:
	_quit_after -= delta
	if _quit_after > 0.0:
		return
	if _shot != "":
		get_viewport().get_texture().get_image().save_png(_shot)
	var tally := game.tally
	print("RESULT score=%d/%d hits=%d misses=%d maxcombo=%d energy=%.2f t=%.1f" % [tally.score, tally.scorable, tally.hits, tally.misses, tally.max_combo, tally.energy, game.song_t])
	get_tree().quit()


func _start_song() -> void:
	var diffs: Dictionary = game.song.cur_data.get("diffs", {})
	var diff := _diff if _diff != "" else "Expert"
	if not diffs.has(diff) and not diffs.is_empty():
		diff = str(diffs.keys()[diffs.size() - 1])
	game.start_song(diff)


func _on_search(res: Array, err: String) -> void:
	print("BS search: %d results %s" % [res.size(), err])
	if res.is_empty():
		get_tree().quit()
		return
	print("BS pick: %s by %s, diffs %s" % [res[0]["name"], res[0]["artist"], res[0]["diffs"]])
	game.beatsaver.preview_done.connect(func(s: AudioStream, e: String) -> void: print("BS preview: %s" % ("ok %.1fs" % s.get_length() if s else e)), CONNECT_ONE_SHOT)
	game.beatsaver.preview(str(res[0]["preview"]))
	game.beatsaver.download(res[0])


func _on_download(meta: Dictionary, err: String) -> void:
	print("BS download: %s" % ("ok" if err == "" else err))
	if err != "":
		get_tree().quit()
		return
	game.song_panel.refresh_library(str(meta["key"]))
	var song := game.song
	print("BS song: %s" % ("loaded, %.0f BPM, %.0fs, diffs %s" % [game.timing.bpm, song.song_len, song.cur_data.get("diffs", {}).keys()] if not song.cur_data.is_empty() else "FAILED " + game.song_panel.main_msg.text))
	game.autoplay = true
	if not song.cur_data.is_empty():
		_start_song()