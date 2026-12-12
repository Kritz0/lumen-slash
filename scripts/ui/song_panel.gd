class_name SongPanel
extends PanelContainer

## Middle of the main menu: the installed songs, search, delete and the difficulty buttons.

@onready var game: Game = Game.instance
@onready var song_list: ItemList = %SongList
@onready var lib_search: LineEdit = %SongSearch
@onready var lib_delete: Button = %Delete
@onready var song_label: Label = %SongInfo
@onready var mode_pick: Button = %ModePick
@onready var cover_rect: TextureRect = %Cover
@onready var diff_info: Label = %DifficultyInfo
@onready var clock_label: Label = %Clock
@onready var main_msg: Label = %Message

var diff_buttons: Array[Button] = []

var lib_items: Array = []
var lib_all: Array = []  # every installed song with its cover path, read once and filtered in memory
var delete_key := ""  # the song "delete" was pressed on once
var delete_wait := 0.0


func _refresh_library(select_key: String = "", reread: bool = true) -> void:
	if select_key != "":
		lib_search.text = ""  # a new download is shown even if it does not match the filter
	if reread:
		lib_all = game.lib.list()
		for m in lib_all:
			m["cover"] = game.lib.cover_path(m)
	var words := lib_search.text.to_lower().split(" ", false)
	lib_items = lib_all.filter(func(m: Dictionary) -> bool:
		var about := ("%s %s %s" % [m.get("name", ""), m.get("artist", ""), m.get("mapper", "")]).to_lower()
		for w in words:
			if not about.contains(w):
				return false
		return true)
	song_list.clear()
	var sel := -1
	for i in lib_items.size():
		var it: Dictionary = lib_items[i]
		song_list.add_item("%s  -  %s" % [str(it["name"]), str(it["artist"])])
		song_list.set_item_icon(song_list.item_count - 1, _cover_texture(str(it["cover"]), 48))
		if select_key != "" and str(it["key"]) == select_key:
			sel = i
		elif select_key == "" and str(it["key"]) == str(game.song.cur_meta.get("key", "")):
			sel = i
	if sel < 0 and select_key == "" and words.is_empty() and not lib_items.is_empty():
		sel = 0
	if sel >= 0:
		song_list.select(sel)
		if str(lib_items[sel]["key"]) != str(game.song.cur_meta.get("key", "")):
			game.song._select_song(lib_items[sel])
	elif lib_all.is_empty():
		game.song.cur_meta = {}
		game.song.cur_data = {}
		_update_song_ui()


# deletes the highlighted song; the first press only asks
func _delete_song() -> void:
	var marked := song_list.get_selected_items()
	if marked.is_empty():
		main_msg.text = "Select a song first"
		return
	var meta: Dictionary = lib_items[marked[0]]
	if delete_key != str(meta["key"]):
		delete_key = str(meta["key"])
		delete_wait = 5.0
		lib_delete.text = "Sure?"
		main_msg.text = "Delete \"%s\"? Press again" % str(meta["name"]).left(32)
		return
	_end_delete()
	game.sound.song_preview = false
	game.sound.prev_player.stop()
	game.sound.audio.stop()
	game.sound.audio.stream = null
	game.lib.remove(meta)
	game.song.cur_meta = {}
	game.song.cur_data = {}
	_refresh_library()
	if game.song.cur_meta.is_empty():
		_update_song_ui()
	main_msg.text = "Deleted: %s" % str(meta["name"]).left(32)


func _end_delete() -> void:
	delete_key = ""
	delete_wait = 0.0
	lib_delete.text = "Delete"


func _cover_texture(path: String, size: int) -> Texture2D:
	if path == "":
		return null
	var key := "%s@%d" % [path, size]
	if not cover_cache.has(key):
		# go by the content, not the name: some maps ship a JPEG called cover.png
		var bytes := FileAccess.get_file_as_bytes(path)
		var img := Image.new()
		if bytes.size() > 3 and bytes[0] == 0xFF and bytes[1] == 0xD8:
			img.load_jpg_from_buffer(bytes)
		elif bytes.size() > 3 and bytes[0] == 0x89 and bytes[1] == 0x50:
			img.load_png_from_buffer(bytes)
		if img.is_empty():
			cover_cache[key] = null
		else:
			img.resize(size, size, Image.INTERPOLATE_LANCZOS)
			cover_cache[key] = ImageTexture.create_from_image(img)
	return cover_cache[key]


func _update_song_ui() -> void:
	if game.song.cur_data.is_empty():
		song_label.text = "No song yet  -  download one on the right"
	else:
		var sub := str(game.song.cur_data.get("subtitle", ""))
		song_label.text = "%s%s\n%s\n%.0f BPM   -   %d:%02d%s" % [str(game.song.cur_meta["name"]), "" if sub == "" else "  " + sub,
			str(game.song.cur_meta["artist"]), game.timing.bpm, int(game.song.song_len) / 60, int(game.song.song_len) % 60,
			"" if str(game.song.cur_data.get("mapper", "")) == "" else "\nmapped by " + str(game.song.cur_data["mapper"])]
	if cover_rect:
		cover_rect.texture = _cover_texture(str(game.song.cur_data.get("cover", "")), 256)
		cover_rect.visible = cover_rect.texture != null
	if mode_pick:
		mode_pick.visible = not game.song.cur_data.is_empty() and game.song.cur_data["modes"].size() > 1
		mode_pick.text = "Mode: %s" % game.song.song_mode
	if diff_info:
		var named: Array[String] = []
		for d in Const.DIFFS:
			var label := str(game.song.cur_data.get("labels", {}).get(d, ""))
			if label != "":
				named.append("%s: %s" % [d if d != "ExpertPlus" else "Expert+", label])
		var missing: Array[String] = []
		for need_list in game.song.cur_data.get("needs", {}).values():
			for need in need_list:
				if str(need) in ["Vivify", "Cinema"] and not missing.has(str(need)):
					missing.append(str(need))
		if not missing.is_empty():
			named.append("Needs %s - will not play as intended" % ", ".join(PackedStringArray(missing)))
		diff_info.text = "\n".join(named)
		diff_info.visible = not named.is_empty()
	var diffs: Dictionary = game.song.cur_data.get("diffs", {})
	for i in Const.DIFFS.size():
		diff_buttons[i].disabled = not diffs.has(Const.DIFFS[i])
	if game.scores.scores_label:
		game.scores._refresh_menu_info()
var cover_cache: Dictionary = {}


func _ready() -> void:
	for d in Const.DIFFS:
		var button := get_node("%" + d) as Button
		button.pressed.connect(func() -> void: game._start(d))
		diff_buttons.append(button)
	lib_search.text_changed.connect(func(_s: String) -> void: _refresh_library("", false))
	lib_search.gui_input.connect(func(ev: InputEvent) -> void:
		var click := ev as InputEventMouseButton
		if click and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			game.keyboard._open_vr_keyboard(lib_search))
	lib_delete.pressed.connect(func() -> void: _delete_song())
	song_list.item_selected.connect(func(i: int) -> void:
		_end_delete()
		main_msg.text = ""
		game.song._select_song(lib_items[i])
		game.sound._play_song_preview())
	mode_pick.pressed.connect(func() -> void: game.song._cycle_song_mode())
