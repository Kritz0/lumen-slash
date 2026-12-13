extends Node
## Plays every installed map, every mode and difficulty, from start to end, much faster than real
## time, and compares what the game loaded with what the files hold. Run tests/run_map_sweep.ps1.
## A line starting with "SWEEP FAIL" is a problem; script errors show up in the error output.
##   --only=<key>   just this song
##   --part=2/4     every fourth song, starting with the second: several of these run side by side

const STEP := 1.0 / 30.0  # game time per simulated frame
const STEPS_PER_FRAME := 20  # simulated frames between two drawn ones

var g: Game
var failed := 0
var played := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var cfg := "user://settings.cfg"
	var kept := FileAccess.get_file_as_bytes(cfg) if FileAccess.file_exists(cfg) else PackedByteArray()
	g = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(g)
	await get_tree().create_timer(1.0).timeout
	Settings.no_fail = true
	Settings.practice = 1.0
	Settings.bomb_fail = false
	g.autoplay = true
	g.set_process(false)  # the game only moves when this sweep steps it
	var only := ""
	var part := 0
	var parts := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
		elif a.begins_with("--part="):
			part = int(a.trim_prefix("--part=").get_slice("/", 0)) - 1
			parts = maxi(int(a.get_slice("/", 1)), 1)
	var songs := g.lib.list()
	var taken := 0
	for i in songs.size():
		if i % parts == part and (only == "" or str(songs[i]["key"]) == only):
			taken += 1
			await _song(songs[i])
	if not kept.is_empty():
		FileAccess.open(cfg, FileAccess.WRITE).store_buffer(kept)
	print("SWEEP finished: %d songs, %d charts played, %d failures" % [taken, played, failed])
	get_tree().quit(1 if failed else 0)


func _fail(what: String) -> void:
	failed += 1
	print("SWEEP FAIL %s" % what)
	printerr("SWEEP FAIL %s" % what)


func _song(meta: Dictionary) -> void:
	var name := "%s \"%s\"" % [str(meta["key"]), str(meta["name"])]
	printerr("SWEEP song %s" % name)  # so that script errors can be told apart
	g.song.select_song(meta)
	if g.song.cur_data.is_empty():
		_fail("%s does not load: %s" % [name, g.song_panel.main_msg.text])
		return
	for mode_name: String in g.song.cur_data["modes"].keys():
		g.song.apply_mode(mode_name)
		for diff: String in g.song.cur_data["diffs"].keys():
			printerr("SWEEP chart %s %s %s" % [str(meta["key"]), mode_name, diff])
			await _chart("%s %s %s" % [name, mode_name, diff], diff)


func _chart(what: String, diff: String) -> void:
	g.start_song(diff)
	if g.state != Const.State.PLAYING:
		_fail("%s does not start" % what)
		return
	played += 1
	_compare(what, diff)
	g.audio_started = true  # no music: the clock follows the steps alone
	g.sound.audio.stop()
	var steps := int((g.song.song_len + 20.0) / STEP)
	while g.state == Const.State.PLAYING and steps > 0:
		for i in STEPS_PER_FRAME:
			if g.state == Const.State.PLAYING:
				g._process(STEP)
				steps -= 1
		await get_tree().process_frame
	if g.state == Const.State.PLAYING:
		_fail("%s never ends" % what)
	var last_end := 0.0
	for n in g.chart.notes:
		last_end = maxf(last_end, float(n["t"]))
	var blocks := g.chart.notes.filter(func(n: Dictionary) -> bool: return int(n["kind"]) != Const.Kind.BOMB and not g.chart.is_inert(n)).size()
	if last_end < g.song.song_len and g.tally.hits + g.tally.misses < int(blocks * 0.98):
		_fail("%s: only %d of %d blocks ever reach the player" % [what, g.tally.hits + g.tally.misses, blocks])
	print("SWEEP played %s: %d/%d cut, %d walls, %d arcs, lights %d" % [what, g.tally.hits, blocks, g.chart.walls.size(), g.chart.arcs.size(), _light_count()])
	g.back_to_menu()
	await get_tree().process_frame


func _light_count() -> int:
	var n := 0
	for track: Array in g.lights.light_tracks:
		n += track.size()
	return n


func _read(path: String) -> Dictionary:
	var j: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return j if j is Dictionary else {}


func _info() -> Dictionary:
	var dir := str(g.song.cur_meta["dir"])
	for file in DirAccess.get_files_at(dir):
		if file.to_lower() == "info.dat":
			return _read(dir + "/" + file)
	return {}


# one setting of the played difficulty, from Info.dat
func _setting(diff: String, old_key: String, key: String, fallback: Variant) -> Variant:
	var info := _info()
	var all: Array = info.get("difficultyBeatmaps", [])
	for s: Dictionary in info.get("_difficultyBeatmapSets", []):
		if str(s.get("_beatmapCharacteristicName", "")) == g.song.song_mode:
			all = s.get("_difficultyBeatmaps", [])
	for d: Dictionary in all:
		if str(d.get("_difficulty", d.get("difficulty", ""))) == diff and str(d.get("characteristic", g.song.song_mode)) == g.song.song_mode:
			return d.get(old_key, d.get(key, fallback))
	return fallback


func _size(m: Dictionary, keys: Array) -> int:
	var n := 0
	var custom: Dictionary = m.get("customData", {})
	for key: String in keys:
		n += (m.get(key, []) as Array).size()
		if custom.has("fake" + key.left(1).to_upper() + key.substr(1)):
			n += (custom["fake" + key.left(1).to_upper() + key.substr(1)] as Array).size()
	return n


# counted straight from the files, without the game's own reader
func _compare(what: String, diff: String) -> void:
	var m := _read(str(g.song.cur_data["diffs"][diff]))
	if m.is_empty():
		_fail("%s: chart is not readable JSON" % what)
		return
	var old_notes: Array = m.get("_notes", [])
	var expected := {
		"blocks": old_notes.filter(func(n: Dictionary) -> bool: return int(n.get("_type", 0)) <= 1).size() + _size(m, ["colorNotes"]),
		"bombs": old_notes.filter(func(n: Dictionary) -> bool: return int(n.get("_type", 0)) == 3).size() + _size(m, ["bombNotes"]),
		"walls": _size(m, ["_obstacles", "obstacles"]),
		"arcs": _size(m, ["_sliders", "sliders", "arcs"]),
		"chains": _size(m, ["burstSliders", "chains"])}
	var kinds := func(kind: int) -> int: return g.chart.notes.filter(func(n: Dictionary) -> bool: return int(n["kind"]) == kind).size()
	var links: int = kinds.call(Const.Kind.LINK)
	var got := {"blocks": kinds.call(Const.Kind.NOTE), "bombs": kinds.call(Const.Kind.BOMB), "walls": g.chart.walls.size(), "arcs": g.chart.arcs.size()}
	for key: String in got:
		if got[key] != expected[key]:
			_fail("%s: %s %d in the file, %d in the game" % [what, key, expected[key], got[key]])
	if expected["chains"] > 0 and links < expected["chains"]:
		_fail("%s: %d chains in the file, only %d links in the game" % [what, expected["chains"], links])
	# the map's own lights: in the chart file, or in the separate lightshow file of version 4
	var light_path := str(g.song.cur_data["light"].get(diff, ""))
	var l := _read(light_path) if light_path != "" else m
	var events := _size(l, ["_events", "basicBeatmapEvents", "basicEvents", "colorBoostBeatmapEvents", "colorBoostEvents"])
	var groups := _size(l, ["lightColorEventBoxGroups", "eventBoxGroups"])
	if BeatmapLights.light_events(l).size() < events:
		_fail("%s: %d light events in the file, only %d read" % [what, events, BeatmapLights.light_events(l).size()])
	var scheme := int(_setting(diff, "_beatmapColorSchemeIdx", "beatmapColorSchemeIdx", -1))
	var info := _info()
	var schemes: Array = info.get("_colorSchemes", info.get("colorSchemes", []))
	if scheme >= 0 and scheme < schemes.size():
		var s: Dictionary = schemes[scheme]
		if (s.get("useOverride", false) or s.get("overrideNotes", false)) and not Palette.map_colors.has("left"):
			_fail("%s: the map sets its own block colours, the game does not use them" % what)
	if events + groups > 0 and BeatmapLights.light_events(l).is_empty() and BeatmapLights.spin_events(l).is_empty() \
			and BeatmapLights.move_events(l).is_empty() and BeatmapLights.fx_events(l).is_empty():
		_fail("%s: %d light events and %d light groups in the file, nothing read" % [what, events, groups])
