class_name BeatSaverClient
extends Node

## Talks to BeatSaver (public API): search, playlists, covers, previews and downloads.
## A finished download is handed to the song library. The HTTPRequest nodes are in the scene.

signal search_done(results: Array, err: String)
signal playlists_done(results: Array, err: String)
signal cover_done(key: String, texture: Texture2D)
signal preview_done(stream: AudioStream, err: String)
signal download_done(meta: Dictionary, err: String)

const HOST := "https://api.beatsaver.com"
const PLAYLIST_API := "https://api.beatsaver.com/playlists"

@export var library: SongLibrary

var covers: Dictionary = {}  # key -> Texture2D
var last_pages := 0  # number of result pages, 0 if the server does not say

var _cover_queue: Array = []  # [key, url]
var _cover_current := ""
var _pending: Dictionary = {}

@onready var _http_search: HTTPRequest = $Search
@onready var _http_list: HTTPRequest = $Playlists
@onready var _http_cover: HTTPRequest = $Cover
@onready var _http_prev: HTTPRequest = $Preview
@onready var _http_dl: HTTPRequest = $Download

func preview(url: String) -> void:
	_http_prev.cancel_request()
	if _http_prev.request(url) != OK:
		preview_done.emit(null, "Preview request failed")


func _on_preview(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or body.is_empty():
		preview_done.emit(null, "No preview available")
		return
	var mp := AudioStreamMP3.new()
	mp.data = body
	preview_done.emit(mp, "")


# filters: extra API parameters such as minNps, maxDuration, tags or from
func search(q: String, sort: String = "Relevance", filters: Dictionary = {}, page: int = 0) -> void:
	_http_search.cancel_request()
	var order := sort if (q.strip_edges() != "" or sort != "Relevance") else "Rating"
	var url := "%s/search/text/%d?q=%s&order=%s&sortOrder=%s" % [HOST, page, q.strip_edges().uri_encode(), order, order]
	for k in filters:
		url += "&%s=%s" % [k, str(filters[k]).uri_encode()]
	_get_maps(url)


func _get_maps(url: String) -> void:
	_http_search.cancel_request()
	var err := _http_search.request(url)
	if err != OK:
		search_done.emit([], "Request failed (%d)" % err)


func playlists(q: String, page: int = 0) -> void:
	_http_list.cancel_request()
	var url := "%s/search/%d?q=%s&order=%s&sortOrder=%s" % [PLAYLIST_API, page, q.strip_edges().uri_encode(),
		"Rating" if q.strip_edges() == "" else "Relevance", "Rating" if q.strip_edges() == "" else "Relevance"]
	if _http_list.request(url) != OK:
		playlists_done.emit([], "Request failed")


func playlist_maps(id: int, page: int = 0) -> void:
	_get_maps("%s/id/%d/%d" % [PLAYLIST_API, id, page])


func uploader_maps(id: int, page: int = 0) -> void:
	_get_maps("%s/maps/uploader/%d/%d" % [HOST, id, page])


# current server records of installed maps (up to 50), to spot newer versions
func maps_by_id(ids: Array) -> void:
	var real := ids.filter(func(k: Variant) -> bool: return str(k).is_valid_hex_number())  # not the local test maps
	_get_maps("%s/maps/ids/%s" % [HOST, ",".join(PackedStringArray(real.slice(0, 50)))])


func _on_playlists(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	var j: Variant = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS and code == 200 else null
	if not (j is Dictionary):
		playlists_done.emit([], "No answer from BeatSaver (%d / HTTP %d)" % [result, code])
		return
	var out: Array = []
	for d in j.get("docs", []):
		out.append({"id": int(d.get("playlistId", 0)), "name": str(d.get("name", "?")), "owner": str(d.get("owner", {}).get("name", "")),
			"maps": int(d.get("stats", {}).get("totalMaps", 0)), "description": str(d.get("description", "")),
			"cover_url": str(d.get("playlistImage", ""))})
	last_pages = int(j.get("info", {}).get("pages", 0))
	playlists_done.emit(out, "")


# one map record of the API -> what the game needs; {} if it cannot be played
func _entry(d: Dictionary) -> Dictionary:
	var versions: Array = d.get("versions", [])
	if versions.is_empty():
		return {}
	var v: Dictionary = versions[0]
	for cand in versions:
		if str(cand.get("createdAt", "")) > str(v.get("createdAt", "")):
			v = cand
	var diffs: Array = []
	var details: Array = []
	var mods: Array = []
	for df in v.get("diffs", []):
		for pair in [["vivify", "Vivify"]]:
			if bool(df.get(pair[0], false)) and not mods.has(pair[1]):
				mods.append(pair[1])
		var mode := str(df.get("characteristic", ""))
		if not SongLibrary.MODES.has(mode):
			continue
		var name := str(df.get("difficulty", ""))
		if not diffs.has(name):
			diffs.append(name)
		details.append("%s%s %.1f/s" % ["" if mode == "Standard" else mode + " ", "Expert+" if name == "ExpertPlus" else name, float(df.get("nps", 0.0))])
	if diffs.is_empty() or str(v.get("downloadURL", "")) == "":
		return {}
	var md: Dictionary = d.get("metadata", {})
	var st: Dictionary = d.get("stats", {})
	return {"key": str(d.get("id", "")), "name": str(md.get("songName", d.get("name", "?"))),
		"artist": str(md.get("songAuthorName", "")), "mapper": str(md.get("levelAuthorName", "")),
		"bpm": float(md.get("bpm", 0)), "duration": float(md.get("duration", 0)),
		"url": str(v["downloadURL"]), "preview": str(v.get("previewURL", "")), "diffs": diffs,
		"cover_url": str(v.get("coverURL", "")), "details": details, "mods": mods,
		"uploader": int(d.get("uploader", {}).get("id", 0)), "uploader_name": str(d.get("uploader", {}).get("name", "")),
		"description": str(d.get("description", "")), "curated": d.get("curatedAt") != null,
		"up": int(st.get("upvotes", 0)), "down": int(st.get("downvotes", 0)),
		"rating": float(st.get("score", 0.0))}


func _on_search(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		search_done.emit([], "No answer from BeatSaver (%d / HTTP %d)" % [result, code])
		return
	var j: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (j is Dictionary):
		search_done.emit([], "Unreadable answer")
		return
	var J: Dictionary = j
	var docs: Array = J.get("docs", [])
	if J.has("maps"):  # contents of a playlist
		docs = (J["maps"] as Array).map(func(m: Dictionary) -> Dictionary: return m.get("map", {}))
	elif not J.has("docs"):  # asked by id: one record, or a dictionary id -> record
		docs = [J] if J.has("versions") else J.values()
	last_pages = int(J.get("info", {}).get("pages", 0))
	var out: Array = []
	for d in docs:
		var e := _entry(d)
		if not e.is_empty():
			out.append(e)
	search_done.emit(out, "")


# thumbnails, fetched one after the other
func request_covers(wanted: Array) -> void:
	_cover_queue = wanted.filter(func(w: Array) -> bool: return str(w[1]).begins_with("https://") and not covers.has(w[0]))
	if _cover_current == "":
		_next_cover()


func _next_cover() -> void:
	_cover_current = ""
	while not _cover_queue.is_empty():
		var w: Array = _cover_queue.pop_front()
		if _http_cover.request(str(w[1])) == OK:
			_cover_current = str(w[0])
			return


func _on_cover(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	var key := _cover_current
	if result == HTTPRequest.RESULT_SUCCESS and code == 200 and body.size() > 4:
		var img := Image.new()
		var err := ERR_FILE_UNRECOGNIZED
		if body[0] == 0xFF and body[1] == 0xD8:
			err = img.load_jpg_from_buffer(body)
		elif body[0] == 0x89 and body[1] == 0x50:
			err = img.load_png_from_buffer(body)
		if err == OK and not img.is_empty():
			img.resize(96, 96, Image.INTERPOLATE_LANCZOS)
			covers[key] = ImageTexture.create_from_image(img)
			cover_done.emit(key, covers[key])
	_next_cover()


func download(meta: Dictionary) -> void:
	_pending = meta
	_http_dl.cancel_request()
	var err := _http_dl.request(str(meta["url"]))
	if err != OK:
		download_done.emit(meta, "Request failed (%d)" % err)


func _on_download(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		download_done.emit(_pending, "Download failed (%d / HTTP %d)" % [result, code])
		return
	var err := library.install(_pending, body)
	download_done.emit(_pending, err)
