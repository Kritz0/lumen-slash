class_name BeatSaverPanel
extends PanelContainer

## Fourth panel of the main menu: finding and downloading maps from BeatSaver.

const KEYBOARD := preload("res://scenes/ui/keyboard.tscn")

@onready var game: Game = Game.instance
@onready var browse_list: ItemList = %Results
@onready var browse_info: Label = %Info
@onready var browse_status: Label = %Status
@onready var browse_search: LineEdit = %Search
@onready var browse_dl: Button = %Download
@onready var browse_prev: Button = %Preview
@onready var browse_sort: OptionButton = %Sort
@onready var browse_pic: TextureRect = %Picture
@onready var more_button: Button = %More
@onready var all_button: Button = %GetAll
@onready var mapper_button: Button = %ByMapper
@onready var update_button: Button = %Updates
@onready var tag_button: Button = %Tag
@onready var date_button: Button = %Date
@onready var rank_button: Button = %Rank
@onready var pl_button: Button = %Playlists
@onready var len_button: Button = %Length
@onready var nps_button: Button = %Speed
@onready var search_timer: Timer = %SearchTimer

var browse_results: Array = []
var playlist_mode := false  # the list shows playlists instead of maps
var source := {"kind": "search", "id": 0, "page": 0}  # where the list comes from, for "More"
var appending := false
var tag_filter := 0
var date_filter := 0
var rank_filter := 0
var dl_queue: Array = []
var dl_total := 0
var want_all := false
const TAG_FILTERS := ["any tag", "tech", "speed", "accuracy", "balanced", "challenge", "dance-style", "fitness", "electronic", "anime", "j-pop", "pop", "rock", "metal", "hip-hop-rap"]
const DATE_FILTERS := [["any date", 0], ["last week", 7], ["last month", 31], ["last year", 365]]
const RANK_FILTERS := [["all maps", {}], ["curated only", {"curated": "true"}], ["ranked only", {"leaderboard": "Ranked"}], ["verified mappers", {"verified": "true"}]]
var len_filter := 0
var nps_filter := 0
const LEN_FILTERS := [["any length", {}], ["under 2 min", {"maxDuration": 120}], ["2 - 4 min", {"minDuration": 120, "maxDuration": 240}], ["over 4 min", {"minDuration": 240}]]
const NPS_FILTERS := [["any speed", {}], ["up to 3 blocks/s", {"maxNps": 3}], ["3 - 6 blocks/s", {"minNps": 3, "maxNps": 6}], ["over 6 blocks/s", {"minNps": 6}]]


func _open_browse() -> void:
	if browse_results.is_empty():
		_do_search()


func _do_search() -> void:
	search_timer.stop()
	want_all = false
	source = {"kind": "playlists" if playlist_mode else "search", "id": 0, "page": 0}
	_request_page(false)


func _search_filters() -> Dictionary:
	var filters: Dictionary = {}
	filters.merge(LEN_FILTERS[len_filter][1])
	filters.merge(NPS_FILTERS[nps_filter][1])
	filters.merge(RANK_FILTERS[rank_filter][1])
	if tag_filter > 0:
		filters["tags"] = TAG_FILTERS[tag_filter]
	var days := int(DATE_FILTERS[date_filter][1])
	if days > 0:
		var from := int(Time.get_unix_time_from_system()) - days * 86400
		filters["from"] = Time.get_datetime_string_from_unix_time(from) + "+00:00"
	if browse_sort.get_item_text(browse_sort.selected) == "Curated":
		filters["curated"] = "true"
	return filters


func _request_page(append: bool) -> void:
	appending = append
	browse_status.text = "Searching..."
	more_button.disabled = true
	if not append:
		browse_dl.disabled = true
		mapper_button.disabled = true
	var page := int(source["page"])
	match str(source["kind"]):
		"playlists": game.lib.playlists(browse_search.text, page)
		"playlist": game.lib.playlist_maps(int(source["id"]), page)
		"mapper": game.lib.uploader_maps(int(source["id"]), page)
		_: game.lib.search(browse_search.text, browse_sort.get_item_text(browse_sort.selected), _search_filters(), page)


func _load_more() -> void:
	source["page"] = int(source["page"]) + 1
	_request_page(true)


func _cycle_more_filter(which: int) -> void:
	if which == 0:
		tag_filter = (tag_filter + 1) % TAG_FILTERS.size()
		tag_button.text = TAG_FILTERS[tag_filter]
	elif which == 1:
		date_filter = (date_filter + 1) % DATE_FILTERS.size()
		date_button.text = str(DATE_FILTERS[date_filter][0])
	else:
		rank_filter = (rank_filter + 1) % RANK_FILTERS.size()
		rank_button.text = str(RANK_FILTERS[rank_filter][0])
	_set_playlist_mode(false)
	search_timer.start()


func _by_mapper() -> void:
	var sel := browse_list.get_selected_items()
	if sel.is_empty() or playlist_mode:
		return
	var r: Dictionary = browse_results[sel[0]]
	want_all = false
	source = {"kind": "mapper", "id": int(r.get("uploader", 0)), "page": 0}
	_request_page(false)


# compares installed maps with the server: newer versions are listed for download
func _check_updates() -> void:
	var ids: Array = []
	for m in game.lib.list():
		ids.append(str(m.get("key", "")))
	if ids.is_empty():
		browse_status.text = "No maps installed"
		return
	_set_playlist_mode(false)
	want_all = false
	source = {"kind": "updates", "id": 0, "page": 0}
	appending = false
	browse_status.text = "Checking %d maps..." % ids.size()
	game.lib.maps_by_id(ids)


func _installed() -> Dictionary:
	var out: Dictionary = {}
	for m in game.lib.list():
		out[str(m.get("key", ""))] = str(m.get("url", ""))
	return out


# downloads everything in the list (a playlist is loaded to its end first); again = stop
func _get_all() -> void:
	if not dl_queue.is_empty() or want_all:
		dl_queue.clear()
		want_all = false
		all_button.text = "Get all"
		browse_status.text = "Stopped"
		return
	if playlist_mode or browse_results.is_empty():
		return
	want_all = true
	all_button.text = "Stop"
	if str(source["kind"]) == "playlist" and not more_button.disabled:
		_load_more()
	else:
		_start_queue()


func _start_queue() -> void:
	want_all = false
	var have := _installed()
	dl_queue = browse_results.filter(func(r: Dictionary) -> bool: return str(have.get(str(r["key"]), "")) != str(r["url"])).slice(0, 200)
	dl_total = dl_queue.size()
	if dl_queue.is_empty():
		all_button.text = "Get all"
		browse_status.text = "All of these are installed already"
		return
	_next_download()


func _next_download() -> void:
	var r: Dictionary = dl_queue[0]
	browse_status.text = "Downloading %d/%d: %s" % [dl_total - dl_queue.size() + 1, dl_total, str(r["name"])]
	browse_dl.disabled = true
	game.lib.download(r)


func _cycle_filter(length: bool) -> void:
	if length:
		len_filter = (len_filter + 1) % LEN_FILTERS.size()
		len_button.text = str(LEN_FILTERS[len_filter][0])
	else:
		nps_filter = (nps_filter + 1) % NPS_FILTERS.size()
		nps_button.text = str(NPS_FILTERS[nps_filter][0])
	_set_playlist_mode(false)
	search_timer.start()


func _set_playlist_mode(on: bool) -> void:
	playlist_mode = on
	pl_button.text = "Back to maps" if on else "Playlists"


func _toggle_playlists() -> void:
	_set_playlist_mode(not playlist_mode)
	_do_search()


# fills (or extends) the list with maps or playlists and asks for their pictures
func _fill_browse(results: Array, lines: Array) -> void:
	if not appending:
		browse_results = []
		browse_list.clear()
		browse_info.text = ""
		browse_pic.texture = null
		browse_dl.disabled = true
	var wanted: Array = []
	for i in results.size():
		var key := str(results[i].get("key", "pl%d" % int(results[i].get("id", 0))))
		results[i]["pic"] = key
		browse_results.append(results[i])
		browse_list.add_item(str(lines[i]), game.lib.covers.get(key))
	for r in browse_results:
		wanted.append([str(r["pic"]), str(r.get("cover_url", ""))])
	game.lib.request_covers(wanted)
	var pages := int(game.lib.last_pages)
	more_button.disabled = results.is_empty() or str(source["kind"]) == "updates" or (pages > 0 and int(source["page"]) + 1 >= pages)


func _on_cover_done(key: String, texture: Texture2D) -> void:
	for i in mini(browse_results.size(), browse_list.item_count):
		if str(browse_results[i].get("pic", "")) == key:
			browse_list.set_item_icon(i, texture)
	var sel := browse_list.get_selected_items()
	if not sel.is_empty() and str(browse_results[sel[0]].get("pic", "")) == key:
		browse_pic.texture = texture


func _on_playlists_done(results: Array, err: String) -> void:
	if not playlist_mode:
		return
	if err != "":
		browse_status.text = err
		return
	_fill_browse(results, results.map(func(r: Dictionary) -> String: return "%s   (%d)   [%s]" % [str(r["name"]), int(r["maps"]), str(r["owner"])]))
	browse_status.text = "%d playlists" % browse_results.size() if not browse_results.is_empty() else "Nothing found"


func _on_search_done(results: Array, err: String) -> void:
	if err != "":
		browse_status.text = err
		want_all = false
		all_button.text = "Get all"
		return
	var have := _installed()
	if str(source["kind"]) == "updates":
		results = results.filter(func(r: Dictionary) -> bool: return have.has(str(r["key"])) and str(have[str(r["key"])]) != str(r["url"]))
	_fill_browse(results, results.map(func(r: Dictionary) -> String:
		var mark := ""
		if have.has(str(r["key"])):
			mark = "(installed) " if str(have[str(r["key"])]) == str(r["url"]) else "(update) "
		if not (r.get("mods", []) as Array).is_empty():
			mark += "(mods!) "
		return "%s%s  -  %s   [%s]" % [mark, str(r["name"]), str(r["artist"]), str(r["mapper"])]))
	if str(source["kind"]) == "updates":
		browse_status.text = "%d maps have a newer version" % results.size() if not results.is_empty() else "All installed maps are up to date"
	else:
		browse_status.text = "%d maps" % browse_results.size() if not browse_results.is_empty() else "Nothing found"
	if want_all:  # still collecting a whole playlist
		if not results.is_empty() and not more_button.disabled and browse_results.size() < 200:
			_load_more()
		else:
			_start_queue()


func _browse_pick(i: int) -> void:
	var r: Dictionary = browse_results[i]
	browse_pic.texture = game.lib.covers.get(str(r.get("pic", "")))
	if playlist_mode:  # open the playlist
		_set_playlist_mode(false)
		source = {"kind": "playlist", "id": int(r["id"]), "page": 0}
		_request_page(false)
		return
	var seconds := int(float(r["duration"]))
	var text := "%.0f BPM  |  %d:%02d  |  %d%% (+%d / -%d)%s\n%s" % [float(r["bpm"]), seconds / 60, seconds % 60,
		roundi(float(r["rating"]) * 100.0), int(r["up"]), int(r["down"]), "  |  curated" if bool(r["curated"]) else "",
		",  ".join(PackedStringArray(r["details"]))]
	if not (r.get("mods", []) as Array).is_empty():
		text += "\nNeeds %s - will not play as intended here" % ", ".join(PackedStringArray(r["mods"]))
	var about := str(r["description"]).replace("\r", "").replace("\n", " ").strip_edges()
	if about != "":
		text += "\n" + about.left(140)
	browse_info.text = text
	browse_dl.disabled = not dl_queue.is_empty()
	mapper_button.disabled = int(r.get("uploader", 0)) == 0
	game.sound._stop_preview()
	if str(r["preview"]) != "":
		browse_status.text = "Loading preview..."
		game.lib.preview(str(r["preview"]))


func _do_download() -> void:
	var sel := browse_list.get_selected_items()
	if sel.is_empty() or playlist_mode or not dl_queue.is_empty():
		return
	browse_status.text = "Downloading..."
	browse_dl.disabled = true
	game.lib.download(browse_results[sel[0]])


func _on_download_done(meta: Dictionary, err: String) -> void:
	browse_dl.disabled = false
	if not dl_queue.is_empty():
		dl_queue.pop_front()
		if err == "":
			game.song_panel._refresh_library()
		if not dl_queue.is_empty():
			_next_download()
			return
		all_button.text = "Get all"
		browse_status.text = "Finished %d downloads" % dl_total
		return
	if err != "":
		browse_status.text = err
		return
	browse_status.text = "Downloaded: %s" % str(meta["name"])
	game.song_panel._refresh_library(str(meta["key"]))


func _ready() -> void:
	game.lib.search_done.connect(_on_search_done)
	game.lib.download_done.connect(_on_download_done)
	game.lib.preview_done.connect(func(stream: AudioStream, err: String) -> void: game.sound._on_preview_done(stream, err))
	game.lib.playlists_done.connect(_on_playlists_done)
	game.lib.cover_done.connect(_on_cover_done)
	browse_search.text_submitted.connect(func(_s: String) -> void: _do_search())
	browse_search.text_changed.connect(func(_s: String) -> void: search_timer.start())
	browse_search.gui_input.connect(func(ev: InputEvent) -> void:
		var click := ev as InputEventMouseButton
		if click and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			game.keyboard._open_vr_keyboard(browse_search))
	browse_sort.get_popup().add_theme_font_size_override("font_size", 24)
	browse_sort.item_selected.connect(func(_i: int) -> void: _do_search())
	%SearchButton.pressed.connect(func() -> void: _do_search())
	len_button.pressed.connect(func() -> void: _cycle_filter(true))
	nps_button.pressed.connect(func() -> void: _cycle_filter(false))
	pl_button.pressed.connect(func() -> void: _toggle_playlists())
	tag_button.pressed.connect(func() -> void: _cycle_more_filter(0))
	date_button.pressed.connect(func() -> void: _cycle_more_filter(1))
	rank_button.pressed.connect(func() -> void: _cycle_more_filter(2))
	search_timer.timeout.connect(_do_search)
	browse_list.item_selected.connect(func(i: int) -> void: _browse_pick(i))
	browse_dl.pressed.connect(func() -> void: _do_download())
	browse_prev.pressed.connect(func() -> void: game.sound._toggle_preview())
	more_button.pressed.connect(func() -> void: _load_more())
	all_button.pressed.connect(func() -> void: _get_all())
	mapper_button.pressed.connect(func() -> void: _by_mapper())
	update_button.pressed.connect(func() -> void: _check_updates())
	if game.keyboard._own_keyboard():
		browse_list.custom_minimum_size.y = 170
		browse_pic.custom_minimum_size = Vector2(92, 92)
		browse_info.custom_minimum_size = Vector2(320, 92)
		%Box.add_child(KEYBOARD.instantiate())
