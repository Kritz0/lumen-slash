class_name SongLibrary
extends Node
# Song library: search and download maps from BeatSaver (public API), unpack them into
# user://maps/<key>/, and turn their Info/beatmap files (v2, v3 or v4) into one internal format.

signal search_done(results: Array, err: String)
signal download_done(meta: Dictionary, err: String)
signal preview_done(stream: AudioStream, err: String)

const HOST := "https://api.beatsaver.com"
const PLAYLIST_API := "https://api.beatsaver.com/playlists"
const ROOT := "user://maps"

signal playlists_done(results: Array, err: String)
signal cover_done(key: String, texture: Texture2D)

var _http_list: HTTPRequest
var _http_cover: HTTPRequest
var _cover_queue: Array = []  # [key, url]
var _cover_current := ""
var covers: Dictionary = {}  # key -> Texture2D
var last_pages := 0  # number of result pages, 0 if the server does not say

var _http_search: HTTPRequest
var _http_dl: HTTPRequest
var _http_prev: HTTPRequest
var _pending: Dictionary = {}


func _ready() -> void:
	_http_search = HTTPRequest.new()
	_http_search.timeout = 20.0
	add_child(_http_search)
	_http_search.request_completed.connect(_on_search)
	_http_dl = HTTPRequest.new()
	_http_dl.timeout = 90.0
	_http_dl.body_size_limit = 120 * 1024 * 1024
	add_child(_http_dl)
	_http_dl.request_completed.connect(_on_download)
	_http_prev = HTTPRequest.new()
	_http_prev.timeout = 20.0
	add_child(_http_prev)
	_http_prev.request_completed.connect(_on_preview)
	_http_list = HTTPRequest.new()
	_http_list.timeout = 20.0
	add_child(_http_list)
	_http_list.request_completed.connect(_on_playlists)
	_http_cover = HTTPRequest.new()
	_http_cover.timeout = 15.0
	_http_cover.body_size_limit = 4 * 1024 * 1024
	add_child(_http_cover)
	_http_cover.request_completed.connect(_on_cover)
	DirAccess.make_dir_recursive_absolute(ROOT)


# ---------------------------------------------------------------- BeatSaver

func preview(url: String) -> void:
	_http_prev.cancel_request()
	if _http_prev.request(url) != OK:
		preview_ready(null, "Preview request failed")


func preview_ready(stream: AudioStream, err: String) -> void:
	preview_done.emit(stream, err)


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
		if not MODES.has(mode):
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
	var err := _extract(_pending, body)
	download_done.emit(_pending, err)


func _extract(meta: Dictionary, body: PackedByteArray) -> String:
	var dir := "%s/%s" % [ROOT, str(meta["key"])]
	DirAccess.make_dir_recursive_absolute(dir)
	var zp := dir + "/_map.zip"
	var f := FileAccess.open(zp, FileAccess.WRITE)
	if f == null:
		return "Cannot write to disk"
	f.store_buffer(body)
	f.close()
	var zr := ZIPReader.new()
	if zr.open(zp) != OK:
		return "Not a valid zip"
	for p in zr.get_files():
		if p.ends_with("/"):
			continue
		var base := p.get_file()
		if base == "":
			continue
		var out := FileAccess.open(dir + "/" + base, FileAccess.WRITE)
		if out:
			out.store_buffer(zr.read_file(p))
			out.close()
	zr.close()
	DirAccess.remove_absolute(zp)
	var mf := FileAccess.open(dir + "/meta.json", FileAccess.WRITE)
	mf.store_string(JSON.stringify(meta))
	mf.close()
	return ""


# ---------------------------------------------------------------- library

# downloaded maps, plus the ones packed next to the program in an exported version
func _roots() -> Array:
	var out := [ROOT]
	if OS.has_feature("template"):
		var packed := OS.get_executable_path().get_base_dir().path_join("maps")
		if DirAccess.dir_exists_absolute(packed):
			out.append(packed)
	return out


func list() -> Array:
	var out: Array = []
	var seen := {}
	for root in _roots():
		var da := DirAccess.open(root)
		if da == null:
			continue
		for d in da.get_directories():
			var mp := "%s/%s/meta.json" % [root, d]
			if not seen.has(d) and FileAccess.file_exists(mp):
				var j: Variant = JSON.parse_string(FileAccess.get_file_as_string(mp))
				if j is Dictionary:
					seen[d] = true
					(j as Dictionary)["dir"] = "%s/%s" % [root, d]
					out.append(j)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["name"]).to_lower() < str(b["name"]).to_lower())
	return out


func remove(meta: Dictionary) -> void:
	var dir := str(meta.get("dir", ""))
	if dir == "":
		return
	var da := DirAccess.open(dir)
	if da:
		for f in da.get_files():
			da.remove(f)
	DirAccess.remove_absolute(dir)


func _find_file(dir: String, wanted: String) -> String:
	var da := DirAccess.open(dir)
	if da == null:
		return ""
	for f in da.get_files():
		if f.to_lower() == wanted.to_lower():
			return dir + "/" + f
	return ""


const MODES: Array[String] = ["Standard", "OneSaber", "NoArrows", "90Degree", "360Degree", "Lawless", "Lightshow", "Legacy"]


func _info(meta: Dictionary) -> Dictionary:
	var ip := _find_file(str(meta.get("dir", "")), "info.dat")
	if ip == "":
		return {}
	var info: Variant = JSON.parse_string(FileAccess.get_file_as_string(ip))
	return info if info is Dictionary else {}


func cover_path(meta: Dictionary) -> String:
	var I := _info(meta)
	var name := str(I.get("_coverImageFilename", I.get("coverImageFilename", "")))
	return "" if name == "" else _find_file(str(meta.get("dir", "")), name)


static func _color(v: Variant) -> Variant:
	if v is Dictionary and (v as Dictionary).has("r"):
		return Color(float(v["r"]), float(v.get("g", 0)), float(v.get("b", 0)))
	if v is String and str(v).length() >= 6:
		return Color(Color.html(str(v)), 1.0)
	return null


# Colours of one difficulty: the map's colour scheme, overridden by its customData.
func _colors(I: Dictionary, d: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var schemes: Array = I.get("_colorSchemes", I.get("colorSchemes", []))
	var idx := int(d.get("_beatmapColorSchemeIdx", d.get("beatmapColorSchemeIdx", -1)))
	if idx >= 0 and idx < schemes.size() and bool(schemes[idx].get("useOverride", false)):
		var sc: Dictionary = schemes[idx].get("colorScheme", schemes[idx])
		for pair in [["left", "saberAColor"], ["right", "saberBColor"], ["env_left", "environmentColor0"], ["env_right", "environmentColor1"],
				["boost_left", "environmentColor0Boost"], ["boost_right", "environmentColor1Boost"], ["wall", "obstaclesColor"]]:
			var c: Variant = _color(sc.get(pair[1]))
			if c != null:
				out[pair[0]] = c
	var cd: Dictionary = d.get("_customData", d.get("customData", {}))
	for pair in [["left", "_colorLeft"], ["right", "_colorRight"], ["env_left", "_envColorLeft"], ["env_right", "_envColorRight"],
			["boost_left", "_envColorLeftBoost"], ["boost_right", "_envColorRightBoost"], ["wall", "_obstacleColor"]]:
		var c2: Variant = _color(cd.get(pair[1]))
		if c2 != null:
			out[pair[0]] = c2
	return out


# Reads Info.dat (v2 or v4) and loads the audio. Returns {} plus "err" on failure.
func load_song(meta: Dictionary) -> Dictionary:
	var dir := str(meta["dir"])
	var I := _info(meta)
	if I.is_empty():
		return {"err": "Info.dat missing or unreadable"}
	var bpm := 0.0
	var audio_name := ""
	var offset := 0.0
	var subtitle := ""
	var mapper := ""
	var regions: Array = []  # v4 tempo map: [beat, seconds, seconds per beat]
	var entries: Array = []  # [mode, difficulty entry, file name, light file name]
	if I.has("audio"):
		var a: Dictionary = I["audio"]
		bpm = float(a.get("bpm", 0))
		audio_name = str(a.get("songFilename", ""))
		subtitle = str(I.get("song", {}).get("subTitle", ""))
		for d in I.get("difficultyBeatmaps", []):
			entries.append([str(d.get("characteristic", "")), d, str(d.get("beatmapDataFilename", "")), str(d.get("lightshowDataFilename", ""))])
			for m in d.get("beatmapAuthors", {}).get("mappers", []):
				mapper = str(m)
		regions = _regions(dir, str(a.get("audioDataFilename", "")))
	else:
		bpm = float(I.get("_beatsPerMinute", 0))
		audio_name = str(I.get("_songFilename", ""))
		offset = float(I.get("_songTimeOffset", 0.0)) / 1000.0
		subtitle = str(I.get("_songSubName", ""))
		mapper = str(I.get("_levelAuthorName", ""))
		for s in I.get("_difficultyBeatmapSets", []):
			for d in s.get("_difficultyBeatmaps", []):
				entries.append([str(s.get("_beatmapCharacteristicName", "")), d, str(d.get("_beatmapFilename", "")), ""])
	var modes: Dictionary = {}
	for mode_name in MODES:
		var set: Dictionary = {"diffs": {}, "njs": {}, "jump": {}, "colors": {}, "labels": {}, "light": {}, "needs": {}}
		for e in entries:
			if e[0] != mode_name:
				continue
			var d: Dictionary = e[1]
			var diff := str(d.get("_difficulty", d.get("difficulty", "")))
			var p := _find_file(dir, str(e[2]))
			if p == "":
				continue
			set["diffs"][diff] = p
			set["njs"][diff] = float(d.get("_noteJumpMovementSpeed", d.get("noteJumpMovementSpeed", 0.0)))
			set["jump"][diff] = float(d.get("_noteJumpStartBeatOffset", d.get("noteJumpStartBeatOffset", 0.0)))
			set["colors"][diff] = _colors(I, d)
			set["labels"][diff] = str(d.get("_customData", d.get("customData", {})).get("_difficultyLabel", ""))
			var custom: Dictionary = d.get("_customData", d.get("customData", {}))
			set["needs"][diff] = custom.get("_requirements", custom.get("requirements", []))
			if str(e[3]) != "":
				set["light"][diff] = _find_file(dir, str(e[3]))
		if not set["diffs"].is_empty():
			modes[mode_name] = set
	if bpm <= 0.0 or audio_name == "" or modes.is_empty():
		return {"err": "No playable difficulties or audio"}
	var ap := _find_file(dir, audio_name)
	if ap == "":
		return {"err": "Audio file missing"}
	var bytes := FileAccess.get_file_as_bytes(ap)
	var stream: AudioStream
	var ext := ap.get_extension().to_lower()
	if ext == "ogg" or ext == "egg":
		stream = AudioStreamOggVorbis.load_from_buffer(bytes)
	elif ext == "mp3":
		var mp := AudioStreamMP3.new()
		mp.data = bytes
		stream = mp
	elif ext == "wav":
		stream = AudioStreamWAV.load_from_buffer(bytes)
	if stream == null:
		return {"err": "Unsupported audio format (%s)" % ext}
	var from := float(I.get("_previewStartTime", 12.0))
	if I.has("audio"):
		from = float((I["audio"] as Dictionary).get("previewStartTime", from))
	if from >= stream.get_length() - 2.0:
		from = 0.0
	var plen := float(I.get("_previewDuration", 15.0))
	if I.has("audio"):
		plen = float((I["audio"] as Dictionary).get("previewDuration", plen))
	return {"preview_len": clampf(plen, 5.0, 60.0), "bpm": bpm, "audio": stream, "length": stream.get_length(), "offset": offset, "preview_start": from,
		"modes": modes, "regions": regions, "subtitle": subtitle, "mapper": mapper, "cover": cover_path(meta)}


func _regions(dir: String, file: String) -> Array:
	var p := _find_file(dir, file) if file != "" else ""
	if p == "":
		return []
	var j: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	if not (j is Dictionary):
		return []
	var freq := float(j.get("songFrequency", 44100))
	var out: Array = []
	for r in j.get("bpmData", []):
		var beats := float(r.get("eb", 0)) - float(r.get("sb", 0))
		if beats > 0.0:
			out.append([float(r.get("sb", 0)), float(r.get("si", 0)) / freq, (float(r.get("ei", 0)) - float(r.get("si", 0))) / freq / beats])
	return out


# ---------------------------------------------------------------- beatmap formats

func load_map(path: String, light_path: String = "") -> Dictionary:
	var j: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (j is Dictionary):
		return {}
	var out := normalize(j)
	out["tempo"] = tempo_events(j)
	out["events"] = light_events(j)
	out["spins"] = spin_events(j) + move_events(j)
	out["spins"].sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var custom: Dictionary = j.get("customData", j.get("_customData", {}))
	out["scenery"] = custom.get("environment", custom.get("_environment", []))
	out["materials"] = custom.get("materials", custom.get("_materials", {}))
	out["rotations"] = rotation_events(j)
	out["custom_events"] = custom_events(j)
	out["point_defs"] = point_defs(j)
	out["fx"] = fx_events(j)
	if light_path != "":
		var l: Variant = JSON.parse_string(FileAccess.get_file_as_string(light_path))
		if l is Dictionary:
			out["events"] = light_events(l)
			out["spins"] = spin_events(l) + move_events(l)
			out["spins"].sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
			out["fx"] = fx_events(l)
	return out


# mod events: [beat, type, data]
static func custom_events(m: Dictionary) -> Array:
	var out: Array = []
	var custom: Dictionary = m.get("customData", m.get("_customData", {}))
	for e in custom.get("customEvents", custom.get("_customEvents", [])):
		out.append([float(e.get("b", e.get("_time", 0))), str(e.get("t", e.get("_type", ""))), e.get("d", e.get("_data", {}))])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out


static func point_defs(m: Dictionary) -> Dictionary:
	var custom: Dictionary = m.get("customData", m.get("_customData", {}))
	var v: Variant = custom.get("pointDefinitions", custom.get("_pointDefinitions", {}))
	if v is Dictionary:
		return v
	var out: Dictionary = {}
	for d in v:
		out[str(d.get("_name", d.get("name", "")))] = d.get("_points", d.get("points", []))
	return out


# float effect curves of the grouped lights: [beat, value]
static func fx_events(m: Dictionary) -> Array:
	var out: Array = []
	var values: Array = m.get("_fxEventsCollection", {}).get("_fl", [])
	for g in m.get("vfxEventBoxGroups", []):
		for box in g.get("e", []):
			for i in box.get("l", []):
				if int(i) < values.size():
					out.append([float(g.get("b", 0)) + float(values[int(i)].get("b", 0)), float(values[int(i)].get("v", 0))])
	var boxes: Array = m.get("fxEventBoxes", [])
	var data: Array = m.get("floatFxEvents", [])
	for g in m.get("eventBoxGroups", []):
		if int(g.get("t", 0)) != 4:
			continue
		for ref in g.get("e", []):
			if int(ref.get("e", 0)) >= boxes.size():
				continue
			for ev in ref.get("l", []):
				var i := int(ev.get("i", 0))
				if i < data.size():
					out.append([float(g.get("b", 0)) + float(ev.get("b", 0)), float(data[i].get("v", 0))])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out


# Tempo changes inside the map: [beat, bpm]
static func tempo_events(m: Dictionary) -> Array:
	var out: Array = []
	for e in m.get("_events", []):
		if int(e.get("_type", 0)) == 100:
			out.append([float(e.get("_time", 0)), float(e.get("_floatValue", 0))])
	for e in m.get("bpmEvents", []):
		out.append([float(e.get("b", 0)), float(e.get("m", 0))])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out


# Lane rotations of the 90/360 degree modes: [beat, degrees clockwise, early]
static func rotation_events(m: Dictionary) -> Array:
	var out: Array = []
	var steps := [-60, -45, -30, -15, 15, 30, 45, 60]
	for e in m.get("_events", []):
		var t := int(e.get("_type", 0))
		if t == 14 or t == 15:
			var v := int(e.get("_value", 0))
			var deg := float(e.get("_floatValue", 0.0))
			if v >= 0 and v < 8:
				deg = float(steps[v])
			elif v >= 1000:
				deg = float(v - 1360)
			out.append([float(e.get("_time", 0)), deg, t == 14])
	for e in m.get("rotationEvents", []):
		out.append([float(e.get("b", 0)), float(e.get("r", 0)), int(e.get("e", 0)) == 0])
	var turns: Array = m.get("spawnRotationsData", [])
	for e in m.get("spawnRotations", []):
		var i := int(e.get("i", 0))
		if i < turns.size():
			out.append([float(e.get("b", 0)), float(turns[i].get("r", 0)), int(turns[i].get("t", 0)) == 0])
	# version 4 puts the lane (in degrees) on every object instead
	var lanes: Array = []
	for list in ["colorNotes", "bombNotes", "obstacles"]:
		for o in m.get(list, []):
			lanes.append([float(o.get("b", 0)), float(o.get("r", 0))])
	if out.is_empty() and lanes.any(func(a: Array) -> bool: return a[1] != 0.0):
		lanes.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		var facing := 0.0
		for lane in lanes:
			if lane[1] != facing:
				out.append([lane[0], lane[1] - facing, true])
				facing = lane[1]
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out


static func _tinted(event: Array, custom: Variant) -> Array:
	var colour: Variant = null
	var extra: Dictionary = {}
	if custom is Dictionary:
		var col: Variant = custom.get("color", custom.get("_color"))
		if col is Array and (col as Array).size() >= 3:
			colour = Color(float(col[0]), float(col[1]), float(col[2]))
		for key in custom:  # ring, laser and fading settings of Chroma
			extra[str(key).trim_prefix("_")] = custom[key]
	event.append(colour)
	event.append(extra)
	return event


# how: 0 instant, 1 transition; colour 0 left, 1 right, 2 white
static func _group_event(out: Array, beat: float, group: int, c: int, how: int, s: float, strobe: float) -> void:
	if c < 0 or c > 2:
		return
	var value: int = [5, 1, 9][c]
	if how == 1:
		value += 3
	elif strobe > 0.0:
		value += 1
	if s <= 0.0 and how != 1:
		value = 0
	out.append([beat, group % 5, value, s, null, {"strobe": strobe} if strobe > 0.0 else {}])


# The newer grouped lights (v3 and v4), reduced to the basic kind so the tunnel can show them.
static func group_lights(m: Dictionary) -> Array:
	var out: Array = []
	for g in m.get("lightColorEventBoxGroups", []):
		for box in g.get("e", []):
			for ev in box.get("e", []):
				var how := int(ev.get("i", 0))
				if how != 2:
					_group_event(out, float(g.get("b", 0)) + float(ev.get("b", 0)), int(g.get("g", 0)),
						int(ev.get("c", 0)), how, float(ev.get("s", 1.0)), float(ev.get("f", 0)))
	var data: Array = m.get("lightColorEvents", [])
	for g in m.get("eventBoxGroups", []):
		if int(g.get("t", 0)) != 1:  # only the colour groups
			continue
		for box in g.get("e", []):
			for ev in box.get("l", []):
				var i := int(ev.get("i", 0))
				if i >= data.size() or int(data[i].get("p", 0)) == 1:
					continue
				var d: Dictionary = data[i]
				_group_event(out, float(g.get("b", 0)) + float(ev.get("b", 0)), int(g.get("g", 0)),
					int(d.get("c", 0)), 0 if int(d.get("e", 0)) == -1 else 1, float(d.get("b", 1.0)), float(d.get("f", 0)))
	return out


# One rotation step of a box, spread over the beams of a set: [beat, set, beam, axis, degrees, jump]
static func _spin(out: Array, group_beat: float, group: int, box: Dictionary, beat: float, data: Dictionary, axis: int, flip: bool) -> void:
	if int(data.get("p", 0)) == 1:
		return  # "extend": keep the previous position
	var turn := float(data.get("r", 0.0)) + 360.0 * float(data.get("l", 0))
	if int(data.get("o", data.get("d", 0))) == 2:
		turn = -turn
	for i in 4:
		# wave (1): the value is the total spread, step (2): the difference from light to light
		var delay := float(box.get("w", 0.0)) * (float(i) / 3.0 if int(box.get("d", 1)) == 1 else float(i))
		var extra := float(box.get("s", 0.0)) * (float(i) / 3.0 if int(box.get("t", 1)) == 1 else float(i))
		var angle := turn + extra
		out.append([group_beat + beat + delay, group % 5, i, axis, -angle if flip else angle, int(data.get("e", 0)) == -1])


# Spotlight rotations of the newer light system (version 3 and 4).
static func spin_events(m: Dictionary) -> Array:
	var out: Array = []
	for g in m.get("lightRotationEventBoxGroups", []):
		for box in g.get("e", []):
			for ev in box.get("l", []):
				_spin(out, float(g.get("b", 0)), int(g.get("g", 0)), box, float(ev.get("b", 0)), ev,
					int(box.get("a", 0)) % 2, int(box.get("r", 0)) == 1)
	var boxes: Array = m.get("lightRotationEventBoxes", [])
	var data: Array = m.get("lightRotationEvents", [])
	for g in m.get("eventBoxGroups", []):
		if int(g.get("t", 0)) != 2:
			continue
		for ref in g.get("e", []):
			var bi := int(ref.get("e", 0))
			if bi >= boxes.size():
				continue
			var box: Dictionary = boxes[bi]
			for ev in ref.get("l", []):
				var i := int(ev.get("i", 0))
				if i < data.size():
					_spin(out, float(g.get("b", 0)), int(g.get("g", 0)), box, float(ev.get("b", 0)), data[i],
						int(box.get("a", 0)) % 2, int(box.get("f", 0)) == 1)
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out


# Moving lamps (translation boxes): the same keys as rotations, axes 2-4 stand for x, y, z.
static func move_events(m: Dictionary) -> Array:
	var out: Array = []
	for grp in m.get("lightTranslationEventBoxGroups", []):
		for box in grp.get("e", []):
			for ev in box.get("l", []):
				if int(ev.get("p", 0)) == 1:
					continue
				for i in 4:
					var delay := float(box.get("w", 0.0)) * float(i) / 3.0
					out.append([float(grp.get("b", 0)) + float(ev.get("b", 0)) + delay, int(grp.get("g", 0)) % 5, i,
						2 + int(box.get("a", 0)) % 3, float(ev.get("t", 0.0)) * (-1.0 if int(box.get("r", 0)) == 1 else 1.0), false])
	var boxes: Array = m.get("lightTranslationEventBoxes", [])
	var data: Array = m.get("lightTranslationEvents", [])
	for grp in m.get("eventBoxGroups", []):
		if int(grp.get("t", 0)) != 3:
			continue
		for ref in grp.get("e", []):
			if int(ref.get("e", 0)) >= boxes.size():
				continue
			var box: Dictionary = boxes[int(ref.get("e", 0))]
			for ev in ref.get("l", []):
				var k := int(ev.get("i", 0))
				if k >= data.size() or int(data[k].get("p", 0)) == 1:
					continue
				for i in 4:
					var delay := float(box.get("w", 0.0)) * float(i) / 3.0
					out.append([float(grp.get("b", 0)) + float(ev.get("b", 0)) + delay, int(grp.get("g", 0)) % 5, i,
						2 + int(box.get("a", 0)) % 3, float(data[k].get("t", 0.0)) * (-1.0 if int(box.get("f", 0)) == 1 else 1.0), false])
	return out


# Lighting events: [beat, type, value, brightness]; type 5 switches the boost colours.
static func light_events(m: Dictionary) -> Array:
	var out: Array = []
	for e in m.get("_events", []):
		out.append(_tinted([float(e.get("_time", 0)), int(e.get("_type", 0)), int(e.get("_value", 0)), float(e.get("_floatValue", 1.0))], e.get("_customData", {})))
	for e in m.get("basicBeatmapEvents", []):
		out.append(_tinted([float(e.get("b", 0)), int(e.get("et", 0)), int(e.get("i", 0)), float(e.get("f", 1.0))], e.get("customData", {})))
	for e in m.get("colorBoostBeatmapEvents", []):
		out.append([float(e.get("b", 0)), 5, 1 if bool(e.get("o", false)) else 0, 1.0])
	var data: Array = m.get("basicEventsData", [])
	for e in m.get("basicEvents", []):
		var i := int(e.get("i", 0))
		if i < data.size():
			out.append([float(e.get("b", 0)), int(data[i].get("t", 0)), int(data[i].get("i", 0)), float(data[i].get("f", 1.0))])
	var boost: Array = m.get("colorBoostEventsData", [])
	for e in m.get("colorBoostEvents", []):
		var k := int(e.get("i", 0))
		if k < boost.size():
			out.append([float(e.get("b", 0)), 5, int(boost[k].get("b", 0)), 1.0])
	if not out.any(func(a: Array) -> bool: return a[1] < 5):
		out.append_array(group_lights(m))
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out


static func _key(b: float, x: int, y: int, c: int) -> String:
	return "%.3f|%d|%d|%d" % [b, x, y, c]


# Precise lane / layer values of the "Mapping Extensions" kind (1000 = 1 lane).
static func _lane(v: float) -> float:
	if v >= 1000.0:
		return v / 1000.0 - 1.0
	if v <= -1000.0:
		return v / 1000.0 + 1.0
	return v


static func _array3(v: Variant, fill: float) -> Array:
	if v is float or v is int:
		return [0.0, float(v), 0.0]
	var out: Array = []
	for i in 3:
		out.append(float(v[i]) if v is Array and (v as Array).size() > i and v[i] != null else fill)
	return out


# The "Noodle Extensions" / "Chroma" settings of one object, both spellings; empty if it has none.
static func _mod(cd: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if cd.is_empty():
		return out
	var get_key := func(name: String) -> Variant: return cd.get(name, cd.get("_" + name))
	var track: Variant = get_key.call("track")
	if track != null:
		out["track"] = track if track is Array else [track]
	var anim: Variant = get_key.call("animation")
	if anim is Dictionary and not (anim as Dictionary).is_empty():
		out["anim"] = anim
	var world: Variant = cd.get("worldRotation", cd.get("_rotation"))
	if world != null:
		out["worldRot"] = _array3(world, 0.0)
	if get_key.call("localRotation") != null:
		out["localRot"] = _array3(get_key.call("localRotation"), 0.0)
	if cd.has("scale") and cd["scale"] is Array:
		out["scale"] = _array3(cd["scale"], 1.0)
	if get_key.call("noteJumpMovementSpeed") != null:
		out["njs"] = float(get_key.call("noteJumpMovementSpeed"))
	if get_key.call("noteJumpStartBeatOffset") != null:
		out["offset"] = float(get_key.call("noteJumpStartBeatOffset"))
	if bool(cd.get("_fake", false)):
		out["fake"] = true
	if bool(cd.get("uninteractable", false)) or not bool(cd.get("_interactable", true)):
		out["ghost"] = true
	var flip: Variant = get_key.call("flip")
	if flip is Array and not (flip as Array).is_empty():
		out["flip"] = float(flip[0])
	for key in ["disableBadCutDirection", "disableBadCutSpeed", "disableBadCutSaberType", "disableDebris", "link"]:
		if cd.has(key):
			out[key] = cd[key]
	var size: Variant = cd.get("size", cd.get("_scale"))
	if size is Array and (size as Array).size() >= 3 and size[2] != null:
		out["length"] = float(size[2])
	return out


# Position, free angle and own colour of a note: plain values plus the mods' customData.
static func _note_data(n: Dictionary, x: float, y: float, c: int, d: int) -> Dictionary:
	var a := float(n.get("a", 0.0))
	if d >= 1000:
		a = -float(d - 1000)  # precise angle, clockwise from "down"
		d = 1
	var out := {"x": _lane(x), "y": _lane(y), "c": c, "d": d, "a": a}
	var cd: Dictionary = n.get("customData", n.get("_customData", {}))
	var pos: Variant = cd.get("coordinates", cd.get("_position"))
	if pos is Array and (pos as Array).size() >= 2:
		out["x"] = float(pos[0]) + 2.0
		out["y"] = float(pos[1])
	if cd.has("_cutDirection"):
		out["d"] = 1
		out["a"] = float(cd["_cutDirection"])
	var col: Variant = cd.get("color", cd.get("_color"))
	if col is Array and (col as Array).size() >= 3:
		out["col"] = Color(float(col[0]), float(col[1]), float(col[2]))
	var mod := _mod(cd)
	if not mod.is_empty():
		out["mod"] = mod
	return out


static func _wall_data(w: Dictionary, x: float, y: float, width: float, height: float) -> Dictionary:
	var out := {"x": _lane(x), "y": y, "w": width, "h": height}
	if width >= 1000.0:
		out["w"] = width / 1000.0 - 1.0
	var cd: Dictionary = w.get("customData", w.get("_customData", {}))
	var pos: Variant = cd.get("coordinates", cd.get("_position"))
	if pos is Array and (pos as Array).size() >= 2:
		out["x"] = float(pos[0]) + 2.0
		out["y"] = float(pos[1])
	var size: Variant = cd.get("size", cd.get("_scale"))
	if size is Array and (size as Array).size() >= 2:
		out["w"] = width if size[0] == null else float(size[0])
		out["h"] = height if size[1] == null else float(size[1])
	var col: Variant = cd.get("color", cd.get("_color"))
	if col is Array and (col as Array).size() >= 3:
		out["col"] = Color(float(col[0]), float(col[1]), float(col[2]))
	var mod := _mod(cd)
	if not mod.is_empty():
		out["mod"] = mod
	return out


# Converts v2 / v3 / v4 beatmaps into the v4-style layout the game reads.
static func normalize(m: Dictionary) -> Dictionary:
	if m.has("colorNotesData"):
		return m
	var o := {"colorNotes": [], "colorNotesData": [], "bombNotes": [], "bombNotesData": [],
		"obstacles": [], "obstaclesData": [], "arcs": [], "arcsData": [], "chains": [], "chainsData": []}
	var index: Dictionary = {}
	if m.has("_notes"):
		for n in m["_notes"]:
			var t := int(n.get("_type", 0))
			var b := float(n.get("_time", 0))
			var x := int(n.get("_lineIndex", 0))
			var y := int(n.get("_lineLayer", 0))
			var data := _note_data(n, x, y, t, int(n.get("_cutDirection", 8)))
			if t == 3:
				o["bombNotes"].append({"b": b, "i": o["bombNotesData"].size()})
				o["bombNotesData"].append(data)
			elif t == 0 or t == 1:
				index[_key(b, x, y, t)] = o["colorNotes"].size()
				o["colorNotes"].append({"b": b, "i": o["colorNotesData"].size()})
				o["colorNotesData"].append(data)
		for w in m.get("_obstacles", []):
			var wt := int(w.get("_type", 0))
			var ly := 0.0 if wt == 0 else 2.0
			var hgt := 5.0 if wt == 0 else 3.0
			if wt == 2:
				ly = float(w.get("_lineLayer", 0))
				hgt = float(w.get("_height", 5))
			elif wt >= 4001:
				ly = float((wt - 4001) % 1000) / 200.0
				hgt = float((wt - 4001) / 1000) / 200.0
			elif wt >= 1000:
				ly = 0.0
				hgt = float(wt - 1000) / 200.0
			o["obstacles"].append({"b": float(w.get("_time", 0)), "i": o["obstaclesData"].size()})
			var wd := _wall_data(w, int(w.get("_lineIndex", 0)), ly, float(w.get("_width", 1)), hgt)
			wd["d"] = float(w.get("_duration", 1))
			o["obstaclesData"].append(wd)
		for s in m.get("_sliders", []):
			var col := int(s.get("_colorType", 0))
			o["arcs"].append({"hb": float(s.get("_headTime", 0)), "tb": float(s.get("_tailTime", 0)), "ai": o["arcsData"].size()})
			o["arcsData"].append({"m": float(s.get("_headControlPointLengthMultiplier", 1.0)),
				"tm": float(s.get("_tailControlPointLengthMultiplier", 1.0)), "mode": int(s.get("_sliderMidAnchorMode", 0)),
				"h": _note_data(s, int(s.get("_headLineIndex", 0)), int(s.get("_headLineLayer", 0)), col, int(s.get("_headCutDirection", 8))),
				"t": _note_data(s, int(s.get("_tailLineIndex", 0)), int(s.get("_tailLineLayer", 0)), col, int(s.get("_tailCutDirection", 8)))})
		return o
	var custom: Dictionary = m.get("customData", {})
	var real_notes: Array = m.get("colorNotes", [])
	var notes_v3: Array = real_notes + custom.get("fakeColorNotes", []).map(_faked)
	var bombs_v3: Array = m.get("bombNotes", []) + custom.get("fakeBombNotes", []).map(_faked)
	var walls_v3: Array = m.get("obstacles", []) + custom.get("fakeObstacles", []).map(_faked)
	var chains_v3: Array = m.get("burstSliders", []) + custom.get("fakeBurstSliders", []).map(_faked)
	for n in notes_v3:
		var b := float(n.get("b", 0))
		var x := int(n.get("x", 0))
		var y := int(n.get("y", 0))
		var c := int(n.get("c", 0))
		index[_key(b, x, y, c)] = o["colorNotes"].size()
		o["colorNotes"].append({"b": b, "i": o["colorNotesData"].size()})
		o["colorNotesData"].append(_note_data(n, x, y, c, int(n.get("d", 8))))
	for n in bombs_v3:
		o["bombNotes"].append({"b": float(n.get("b", 0)), "i": o["bombNotesData"].size()})
		o["bombNotesData"].append(_note_data(n, int(n.get("x", 0)), int(n.get("y", 0)), 0, 8))
	for w in walls_v3:
		var wd := _wall_data(w, int(w.get("x", 0)), float(w.get("y", 0)), float(w.get("w", 1)), float(w.get("h", 5)))
		wd["d"] = float(w.get("d", 1))
		o["obstacles"].append({"b": float(w.get("b", 0)), "i": o["obstaclesData"].size()})
		o["obstaclesData"].append(wd)
	for s in chains_v3:
		var hi: int = index.get(_key(float(s.get("b", 0)), int(s.get("x", 0)), int(s.get("y", 0)), int(s.get("c", 0))), -1)
		if hi < 0:
			continue
		o["chains"].append({"hb": float(s.get("b", 0)), "tb": float(s.get("tb", 0)), "i": hi, "ci": o["chainsData"].size()})
		var cd3: Dictionary = s.get("customData", {})
		var chain := {"tx": int(s.get("tx", 0)), "ty": int(s.get("ty", 0)), "c": int(s.get("sc", 3)), "s": float(s.get("s", 1.0)), "mod": _mod(cd3)}
		var tail_at: Variant = cd3.get("tailCoordinates")
		if tail_at is Array:
			chain["tx"] = float(tail_at[0]) + 2.0
			chain["ty"] = float(tail_at[1])
		o["chainsData"].append(chain)
	for s in m.get("sliders", []):
		var c2 := int(s.get("c", 0))
		var head := _note_data({}, int(s.get("x", 0)), int(s.get("y", 0)), c2, int(s.get("d", 8)))
		var tail := _note_data({}, int(s.get("tx", 0)), int(s.get("ty", 0)), c2, int(s.get("tc", 8)))
		var hi2: int = index.get(_key(float(s.get("b", 0)), int(s.get("x", 0)), int(s.get("y", 0)), c2), -1)
		var ti2: int = index.get(_key(float(s.get("tb", 0)), int(s.get("tx", 0)), int(s.get("ty", 0)), c2), -1)
		if hi2 >= 0:
			head = o["colorNotesData"][o["colorNotes"][hi2]["i"]]
		if ti2 >= 0:
			tail = o["colorNotesData"][o["colorNotes"][ti2]["i"]]
		var cd4: Dictionary = s.get("customData", {})
		for pair in [["coordinates", head], ["tailCoordinates", tail]]:
			var at: Variant = cd4.get(pair[0])
			if at is Array:
				pair[1]["x"] = float(at[0]) + 2.0
				pair[1]["y"] = float(at[1])
		var tint: Variant = cd4.get("color")
		if tint is Array and (tint as Array).size() >= 3:
			head = head.duplicate()
			head["col"] = Color(float(tint[0]), float(tint[1]), float(tint[2]))
		o["arcs"].append({"hb": float(s.get("b", 0)), "tb": float(s.get("tb", 0)), "ai": o["arcsData"].size()})
		o["arcsData"].append({"m": float(s.get("mu", 1.0)), "tm": float(s.get("tmu", 1.0)), "mode": int(s.get("m", 0)), "h": head, "t": tail, "mod": _mod(cd4)})
	return o


static func _faked(o: Dictionary) -> Dictionary:
	var out := o.duplicate()
	var cd: Dictionary = (o.get("customData", {}) as Dictionary).duplicate()
	cd["_fake"] = true
	out["customData"] = cd
	return out
