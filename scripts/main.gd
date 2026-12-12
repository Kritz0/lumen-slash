class_name Game
extends Node3D

## The game itself: start up, the flow menu -> song -> result, and the order in which the
## parts are updated every frame. Run with -- --vr-sim to test without a headset.

static var instance: Game

var timing: Timing
var song: SongSelection
var chart: Chart
var tally: ScoreKeeper
var motion: ModMotion
var telemetry: Telemetry
var world: World
var lights: LightShow
var player: PlayerRig
var playfield: Playfield
var effects: Effects
var sound: GameAudio
var vr_menu: VrMenu
var menu: MenuScreen
var song_panel: SongPanel
var options: OptionsPanel
var scores: HighscorePanel
var browser: BeatSaverPanel
var pause_menu: PauseMenu
var results: ResultScreen
var keyboard: KeyboardInput
var hud_view: Hud

var paused := false
var lib: SongLibrary
var state: Const.State = Const.State.MENU
var autoplay := false
var quit_after := 0.0
var shot_path := ""
var auto_diff := ""
var song_t := 0.0
var audio_started := false
var diff_name := ""


func _autostart_diff() -> void:
	var diffs: Dictionary = song.cur_data.get("diffs", {})
	var d := auto_diff if auto_diff != "" else "Expert"
	if not diffs.has(d) and not diffs.is_empty():
		d = str(diffs.keys()[diffs.size() - 1])
	_start(d)


func _autotest_search(res: Array, err: String) -> void:
	print("BS search: %d results %s" % [res.size(), err])
	if res.is_empty():
		get_tree().quit()
		return
	print("BS pick: %s by %s, diffs %s" % [res[0]["name"], res[0]["artist"], res[0]["diffs"]])
	lib.preview_done.connect(func(s: AudioStream, e: String) -> void: print("BS preview: %s" % ("ok %.1fs" % s.get_length() if s else e)), CONNECT_ONE_SHOT)
	lib.preview(str(res[0]["preview"]))
	lib.download(res[0])


func _autotest_dl(meta: Dictionary, err: String) -> void:
	print("BS download: %s" % ("ok" if err == "" else err))
	if err != "":
		get_tree().quit()
		return
	song_panel._refresh_library(str(meta["key"]))
	print("BS song: %s" % ("loaded, %.0f BPM, %.0fs, diffs %s" % [timing.bpm, song.song_len, song.cur_data.get("diffs", {}).keys()] if not song.cur_data.is_empty() else "FAILED " + song_panel.main_msg.text))
	autoplay = true
	if not song.cur_data.is_empty():
		_autostart_diff()


func _on_xr_button(button_name: String, idx: int) -> void:
	if button_name == "trigger_click":
		vr_menu.xr_click[idx] = true
	elif button_name == "by_button" and keyboard.blocks_menu():
		keyboard._close_vr_keyboard()
		song_panel.main_msg.text = ""
	elif (button_name == "menu_button" or button_name == "by_button") and state == Const.State.PLAYING:
		_set_paused(not paused or resume_in > 0.0)


func _apply_settings() -> void:
	sound.audio.volume_db = linear_to_db(maxf(Settings.music_vol, 0.0001))
	if sound.prev_player:
		sound.prev_player.volume_db = sound.audio.volume_db
	if options.vol_value:
		options.vol_value.text = "%d%%" % int(Settings.music_vol * 100.0)
	if options.mode_button:
		options.mode_button.text = "Any color: %s" % ("on" if Settings.mode == 2 else "off")
	if sound.bad_sfx:
		sound.bad_sfx.volume_db = -11.0 + linear_to_db(maxf(Settings.sfx_vol, 0.0001))
	if options.nofail_button:
		options.nofail_button.text = "No fail: %s" % ("on" if Settings.no_fail else "off")
	options.bombfail_button.text = "Bomb ends song: %s" % ("on" if Settings.bomb_fail else "off")
	if options.deco_button:
		options.deco_button.text = "Decor & particles: %s" % ("on" if Settings.deco_on else "off")
	for piece in world.deco:
		piece.visible = Settings.deco_on
	if world.dust_node:
		world.dust_node.visible = Settings.deco_on
	if options.option_labels.has("lights"):
		(options.option_labels["lights"] as Label).text = "%d%%" % roundi(Settings.light_user * 100.0)
		(options.option_labels["effects"] as Label).text = "%d%%" % roundi(Settings.sfx_vol * 100.0)
		(options.option_labels["vibration"] as Label).text = "%d%%" % roundi(Settings.vib_vol * 100.0)
		(options.option_labels["speed"] as Label).text = "%d%%" % roundi(Settings.practice * 100.0)
		(options.option_labels["offset"] as Label).text = "%+d ms" % roundi(Settings.audio_offset)
var resume_in := 0.0  # countdown after "Resume"


func _set_paused(on: bool) -> void:
	menu._show_panel("pause" if on else "")
	vr_menu._set_vr_menu_visible(on)
	# while the menu is open the blocks are hidden so they do not cover it
	for list in [playfield.live_notes, playfield.live_walls, playfield.live_arcs]:
		for item in list:
			if item["node"]:
				(item["node"] as Node3D).visible = not on
	if on:
		paused = true
		sound.audio.stream_paused = true
		resume_in = 0.0
		if hud_view.count_label:
			hud_view.count_label.visible = false
	else:
		resume_in = 3.0  # the game continues when the countdown ends


func _count_down(delta: float) -> void:
	resume_in -= delta
	if hud_view.count_label == null:
		hud_view.count_label = Label3D.new()
		hud_view.count_label.pixel_size = 0.004
		hud_view.count_label.font_size = 160
		hud_view.count_label.outline_size = 24
		hud_view.count_label.no_depth_test = true
		hud_view.count_label.position = Vector3(0, 1.8, -2.2)
		add_child(hud_view.count_label)
	hud_view.count_label.visible = resume_in > 0.0
	hud_view.count_label.text = str(ceili(resume_in))
	if resume_in <= 0.0:
		paused = false
		sound.audio.stream_paused = false


func _unpause_now() -> void:
	paused = false
	resume_in = 0.0
	sound.audio.stream_paused = false
	if hud_view.count_label:
		hud_view.count_label.visible = false


func _back_to_menu() -> void:
	motion._reset_player()
	telemetry._tele_close()
	_unpause_now()
	if lights.stage:
		lights.stage.clear()
	sound.audio.stop()
	playfield._clear_live()
	_show_menu()


func _show_menu(extra: String = "") -> void:
	state = Const.State.MENU
	menu._show_panel("main")
	scores._refresh_menu_info()
	song_panel.main_msg.text = extra
	_apply_settings()
	hud_view.energy_bar.visible = false
	hud_view.energy_back.visible = false
	hud_view.combo_label.text = ""
	hud_view.score_label.text = ""
	hud_view.hud.text = ""
	for s in player.sabers:
		s.visible = false
	vr_menu._set_vr_menu_visible(true)


func _start(diff: String) -> void:
	if song.cur_data.is_empty() or not song.cur_data["diffs"].has(diff):
		var why := "Pick a song first (download one on the right)" if song.cur_data.is_empty() else "This song has no %s" % diff
		song_panel.main_msg.text = why
		return
	timing.grid_shift = clampf((player.cam.global_position.y - 1.7) * 0.6, -0.35, 0.35)
	vr_menu._set_vr_menu_visible(false)
	_load_map(diff)
	playfield._clear_live()
	diff_name = diff
	playfield.next_note = 0
	playfield.next_wall = 0
	playfield.next_arc = 0
	tally.score = 0
	tally.combo = 0
	tally.max_combo = 0
	tally.hits = 0
	tally.misses = 0
	tally.energy = 0.5
	tally.failed = false
	tally.bombed = false
	keyboard._close_vr_keyboard()
	sound.audio.pitch_scale = Settings.practice
	song_t = -Const.PRE_ROLL
	audio_started = false
	sound.audio.stop()
	state = Const.State.PLAYING
	paused = false
	sound.audio.stream_paused = false
	menu._show_panel("")
	hud_view.energy_bar.visible = true
	hud_view.energy_back.visible = true
	for s in player.sabers:
		s.visible = true
	player.sabers[0].visible = song.song_mode != "OneSaber"
	telemetry._tele_open()
	print("START %s: %d objects, %d walls, %d arcs, bpm %.3f, max score %d" % [diff, chart.notes.size(), chart.walls.size(), chart.arcs.size(), timing.bpm, tally.scorable])


func _process(delta: float) -> void:
	keyboard._poll_vr_keyboard(delta)
	if song_panel.delete_wait > 0.0:
		song_panel.delete_wait -= delta
		if song_panel.delete_wait <= 0.0:
			song_panel._end_delete()
			song_panel.main_msg.text = ""
	if state == Const.State.MENU:
		menu._fit_main()
		sound._end_song_preview()
	world._animate_world(delta)
	effects._update_debris(delta)
	if quit_after > 0.0:
		quit_after -= delta
		if quit_after <= 0.0:
			if shot_path != "":
				get_viewport().get_texture().get_image().save_png(shot_path)
			print("RESULT score=%d/%d hits=%d misses=%d maxcombo=%d energy=%.2f t=%.1f" % [tally.score, tally.scorable, tally.hits, tally.misses, tally.max_combo, tally.energy, song_t])
			get_tree().quit()
	sound._update_muffle(delta)
	if state == Const.State.PLAYING and resume_in > 0.0:
		_count_down(delta)
		if paused:
			player._update_sabers(delta)
			return
	if state != Const.State.PLAYING or paused:
		vr_menu._update_vr_menu()
		vr_menu._vr_scroll(delta)
		player._update_sabers(delta)  # menu, pause, result screen: sabers follow the hands
	if state != Const.State.PLAYING or paused:
		return
	_advance_clock(delta)
	player._update_head()
	player._update_sabers(delta)
	telemetry._tele_frame()
	playfield._spawn_due()
	playfield._update_notes()
	tally._update_pending(delta)
	playfield._update_walls(delta)
	playfield._update_arcs()
	motion._update_effects()
	motion._move_player()
	if lights.stage and motion.mods and not motion.mods.empty():
		lights.stage.animate(motion.mods, song_t)
	hud_view._update_hud()
	if tally.bombed and Settings.bomb_fail:
		_finish("FAILED")
		return
	if tally.energy <= 0.0 and not tally.failed:
		tally.failed = true
		if not Settings.no_fail:
			_finish("FAILED")
			return
	if Settings.no_fail:
		tally.energy = maxf(tally.energy, 0.0)
	if song_t > song.song_len + 1.0:
		_finish("CLEARED")


func _advance_clock(delta: float) -> void:
	song_t += delta * Settings.practice
	var late := Settings.audio_offset * 0.001 * Settings.practice
	if not audio_started:
		if song_t + late >= 0.0:
			sound.audio.play()
			audio_started = true
	elif sound.audio.playing:
		var at := sound.audio.get_playback_position() + (AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()) * Settings.practice - late
		if absf(at - song_t) > 0.03:
			song_t = lerpf(song_t, at, 0.5)


func _finish(title: String) -> void:
	motion._reset_player()
	telemetry._tele_close()
	state = Const.State.DONE
	sound.audio.stop()
	var pct := 100.0 * float(tally.score) / maxf(float(tally.scorable), 1.0)
	results.result_label.text = "%s  -  %s\n\nRank %s    %.1f%%\nScore %d\nHits %d   Misses %d   Max combo %d" % [title, diff_name, tally._rank_for(tally.score), pct, tally.score, tally.hits, tally.misses, tally.max_combo]
	# slowed down or carried on with no energy left: no highscore
	if not autoplay and tally.score > 0 and Settings.practice >= 1.0 and not (tally.failed and Settings.no_fail):
		var arr: Array = Settings.highs.get(song._hs_key(diff_name), [])
		arr.append(tally.score)
		arr.sort()
		arr.reverse()
		Settings.highs[song._hs_key(diff_name)] = arr.slice(0, 5)
		Settings._save_settings()
	menu._show_panel("result")
	for s in player.sabers:
		s.visible = true
	vr_menu._set_vr_menu_visible(true)
	print("%s score=%d/%d hits=%d misses=%d maxcombo=%d rank=%s" % [title, tally.score, tally.scorable, tally.hits, tally.misses, tally.max_combo, tally._rank_for(tally.score)])


func _enter_tree() -> void:
	instance = self
	lib = $Library
	timing = $Timing
	song = $Song
	chart = $Chart
	tally = $Score
	motion = $ModMotion
	telemetry = $Telemetry
	world = $World
	lights = $LightShow
	player = $Player
	playfield = $Playfield
	effects = $Effects
	sound = $Audio
	vr_menu = $VrMenu
	menu = $VrMenu/Screen/Menu
	song_panel = menu.get_node("%SongPanel")
	options = menu.get_node("%OptionsPanel")
	scores = menu.get_node("%HighscorePanel")
	browser = menu.get_node("%BeatSaverPanel")
	pause_menu = menu.get_node("Pause")
	results = menu.get_node("Result")
	keyboard = $Keyboard
	hud_view = $Hud


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	autoplay = "--autoplay" in args
	for a in args:
		if a.begins_with("--quit-after="):
			quit_after = float(a.get_slice("=", 1))
		elif a.begins_with("--shot="):
			shot_path = a.get_slice("=", 1)
		elif a.begins_with("--diff="):
			auto_diff = a.get_slice("=", 1)
	timing._load_info()
	if not _setup_xr():
		OS.alert("No VR headset found. Start SteamVR, connect the headset, then run play_vr.bat.", "Lumen Slash")
		set_process(false)
		get_tree().quit()
		return
	_close_start_dashboard()
	player.button_pressed.connect(_on_xr_button)
	player.trigger_released.connect(func(hand: int) -> void: vr_menu.xr_release[hand] = true)
	Settings._load_settings()
	options.load_values()
	song_panel._refresh_library()
	_apply_settings()
	world._apply_theme()
	_show_menu()
	var bs_q := ""
	for a in args:
		if a.begins_with("--bs-test="):
			bs_q = a.get_slice("=", 1)
	if "--pl-test" in args:
		browser._toggle_playlists()
	elif bs_q == "" and not autoplay:
		browser._open_browse()  # fill the BeatSaver panel with the top rated maps
	if bs_q != "":
		lib.search_done.connect(_autotest_search, CONNECT_ONE_SHOT)
		lib.download_done.connect(_autotest_dl, CONNECT_ONE_SHOT)
		lib.search(bs_q)
	elif autoplay or auto_diff != "":
		if not song_panel.lib_items.is_empty():
			for a in args:
				if a.begins_with("--song="):
					song_panel._refresh_library(a.get_slice("=", 1))
			_autostart_diff()


func _setup_xr() -> bool:
	var sim := "--vr-sim" in OS.get_cmdline_user_args()  # test only: VR code path without a headset
	if sim:
		player.stand_in_for_headset()
		return true
	var xr := XRServer.find_interface("OpenXR")
	if xr == null:
		push_warning("OpenXR interface not available")
		return false
	if not xr.is_initialized() and not xr.initialize():
		push_warning("OpenXR failed to initialise")
		return false
	get_viewport().use_xr = true
	get_viewport().msaa_3d = Viewport.MSAA_4X
	Engine.max_fps = 0
	return true


# On the headset the game's flat window is up before VR starts, and SteamVR leaves its dashboard open
# for it. SteamVR's own tool closes it (not on a PC, where it does not exist). A few tries: the
# dashboard can come up late.
func _close_start_dashboard() -> void:
	const TOOL := "/opt/steamvr/bin/linuxarm64/vrcmd"
	if "--vr-sim" in OS.get_cmdline_user_args() or not FileAccess.file_exists(TOOL):
		return
	for wait in [1.0, 2.0, 3.0]:
		await get_tree().create_timer(wait).timeout
		OS.create_process(TOOL, ["--hidedashboard"])


# everything a difficulty needs, in the order the parts depend on each other
func _load_map(diff: String) -> void:
	timing.NJS = float(song.cur_data.get("njs", {}).get(diff, 0.0))  # note speed of this map
	if timing.NJS <= 0.0:
		timing.NJS = 16.0 if diff == "ExpertPlus" else (12.0 if diff == "Expert" else 10.0)
	var m: Dictionary = lib.load_map(str(song.cur_data["diffs"][diff]), str(song.cur_data["light"].get(diff, "")))
	timing._build_tempo(m.get("tempo", []))
	# jump distance the way the map asks for it (start beat offset)
	var half_jump := 4.0
	while timing.NJS * timing.spb * half_jump > 17.999 and half_jump > 0.25:
		half_jump /= 2.0
	half_jump = maxf(half_jump + float(song.cur_data["jump"].get(diff, 0.0)), 0.25)
	timing.jump_dist = clampf(timing.NJS * timing.spb * half_jump, 6.0, Const.SPAWN_DIST * 0.8)
	timing._build_njs(m.get("njsEvents", []), m.get("njsEventData", []))
	motion._load_mods(m)
	lights._load_lights(m.get("events", []))
	timing._load_rotations(m.get("rotations", []))
	lights._load_stage(m)
	Palette.map_colors = song.cur_data["colors"].get(diff, {})
	world._apply_theme()
	chart.build(m)
	lights._auto_lights()
