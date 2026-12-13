class_name SongLibrary
extends Node

## The songs on disk, unpacked in user://maps/<key>/: list, install, delete and load them.
## BeatSaverClient downloads them, BeatmapFormat reads the difficulty files.

const ROOT := "user://maps"
const MODES: Array[String] = ["Standard", "OneSaber", "NoArrows", "90Degree", "360Degree", "Lawless", "Lightshow", "Legacy"]


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ROOT)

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


# unpacks a downloaded zip into the song's folder; returns the error text, "" if it worked
func install(meta: Dictionary, body: PackedByteArray) -> String:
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
# A v2 scheme is switched on as a whole (useOverride), a v4 one for notes and lights apart.
func _colors(I: Dictionary, d: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var schemes: Array = I.get("_colorSchemes", I.get("colorSchemes", []))
	var idx := int(d.get("_beatmapColorSchemeIdx", d.get("beatmapColorSchemeIdx", -1)))
	if idx >= 0 and idx < schemes.size():
		var entry: Dictionary = schemes[idx]
		var sc: Dictionary = entry.get("colorScheme", entry)
		var whole := bool(entry.get("useOverride", false))
		if whole or bool(entry.get("overrideNotes", false)):
			_take_colors(out, sc, [["left", "saberAColor"], ["right", "saberBColor"], ["wall", "obstaclesColor"]])
		if whole or bool(entry.get("overrideLights", false)):
			_take_colors(out, sc, [["env_left", "environmentColor0"], ["env_right", "environmentColor1"],
				["boost_left", "environmentColor0Boost"], ["boost_right", "environmentColor1Boost"]])
	var cd: Dictionary = _custom(d)
	for pair in [["left", "colorLeft"], ["right", "colorRight"], ["env_left", "envColorLeft"], ["env_right", "envColorRight"],
			["boost_left", "envColorLeftBoost"], ["boost_right", "envColorRightBoost"], ["wall", "obstacleColor"]]:
		var colour: Variant = _color(cd.get("_" + pair[1], cd.get(pair[1])))
		if colour != null:
			out[pair[0]] = colour
	return out


static func _take_colors(out: Dictionary, from: Dictionary, pairs: Array) -> void:
	for pair in pairs:
		var colour: Variant = _color(from.get(pair[1]))
		if colour != null:
			out[pair[0]] = colour


static func _custom(d: Dictionary) -> Dictionary:
	return d.get("_customData", d.get("customData", {}))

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
			var custom: Dictionary = _custom(d)
			set["labels"][diff] = str(custom.get("_difficultyLabel", custom.get("difficultyLabel", "")))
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
