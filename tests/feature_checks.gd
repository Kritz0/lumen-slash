extends Node
## Checks the game's features without a headset. Run tests/run_tests.ps1.
## Needs the two test maps (testmap/make_testmap.py) in the game's maps folder.

var g: Game
var failed := 0
var passed := 0


func _ready() -> void:
	_run.call_deferred()


func say(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
	print("CHECK %s  %s" % ["ok  " if ok else "FAIL", what])


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _run() -> void:
	var cfg := "user://settings.cfg"
	var kept := FileAccess.get_file_as_bytes(cfg) if FileAccess.file_exists(cfg) else PackedByteArray()
	g = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(g)
	await wait(2.0)
	if _pick("zz_testmap_a"):
		await _test_menu()
		await _test_pointer()
		await _test_charts()
		await _test_saber_hits()
		await _test_playing()
		await _test_options()
		await _test_keyboard()
		await _test_delete()
		await _test_update()
		await _test_online()
		_test_fog()
		_test_clear_marks()
		_test_dust()
		await _test_hud()
		_test_signals()
	else:
		say(false, "test map zz_testmap_a is installed")
	# leave the player's settings and highscores as they were
	if not kept.is_empty():
		FileAccess.open(cfg, FileAccess.WRITE).store_buffer(kept)
	print("CHECK finished: %d ok, %d failed" % [passed, failed])
	get_tree().quit(1 if failed else 0)


func _pick(key: String) -> bool:
	g.song_panel.lib_search.text = ""
	g.song_panel.refresh_library()
	for i in g.song_panel.lib_items.size():
		if str(g.song_panel.lib_items[i]["key"]) == key:
			g.song_panel.song_list.select(i)
			g.song_panel.song_list.item_selected.emit(i)
			return true
	return false


func button(path: String) -> Button:
	return g.menu.find_child(path, true, false) as Button


func _test_menu() -> void:
	say(g.state == Const.State.MENU and (g.menu.menu_roots["main"] as Control).visible, "starts in the main menu")
	say(g.song_panel.song_label.text.contains("TESTMAP A"), "clicking a song shows it")
	say(g.sound.song_preview, "clicking a song plays its excerpt")
	var before := g.song.song_mode
	g.song_panel.mode_pick.pressed.emit()
	say(g.song.song_mode != before, "mode button switches the mode (%s -> %s)" % [before, g.song.song_mode])
	g.song.apply_mode("Standard")
	g.song_panel.lib_search.text = "no such song"
	g.song_panel.lib_search.text_changed.emit(g.song_panel.lib_search.text)
	say(g.song_panel.song_list.item_count == 0, "song search filters the list")
	g.song_panel.lib_search.text = ""
	g.song_panel.lib_search.text_changed.emit("")
	say(g.song_panel.song_list.item_count > 1, "empty search shows all %d songs" % g.song_panel.song_list.item_count)


# point a saber at a button and pull the trigger, the way it is done in the headset
func _test_pointer() -> void:
	var target: Button = g.options.deco_button
	var was: bool = Settings.deco_on
	await get_tree().process_frame
	await get_tree().process_frame
	var on_screen := target.get_global_transform() * (target.size * 0.5)
	var angle := Const.UI_QUAD.x / Const.UI_RADIUS
	var th := (on_screen.x / Const.UI_SIZE.x - 0.5) * angle
	var y := (0.5 - on_screen.y / Const.UI_SIZE.y) * Const.UI_QUAD.y
	var at := g.vr_menu.ui_quad.global_position + Vector3(sin(th) * Const.UI_RADIUS, y, -cos(th) * Const.UI_RADIUS)
	var hand := g.player.xr_ctrl[1]
	var cal: Vector3 = Settings.sab_cal[1]
	var tilt := Basis.from_euler(Vector3(deg_to_rad(cal.x), deg_to_rad(cal.y), 0.0))
	var from := Vector3(0.0, 1.4, 0.2)
	var aim := Basis.looking_at(at - from, Vector3.UP)
	hand.global_transform = Transform3D(aim * tilt.inverse(), from - aim * Vector3(0, 0, cal.z))
	await get_tree().process_frame
	await get_tree().process_frame
	say(g.vr_menu.vr_pointers[1].visible, "the pointer dot appears on the menu")
	hand.button_pressed.emit("trigger_click")
	await get_tree().process_frame
	await get_tree().process_frame
	hand.button_released.emit("trigger_click")
	await wait(0.2)
	say(Settings.deco_on != was, "pointing and pulling the trigger presses the button")
	target.pressed.emit()
	say(Settings.deco_on == was, "pressing again switches back")
	g.player.stand_in_for_headset()


func _step(t: float) -> void:
	g.song_t = t
	g.playfield.spawn_due()
	g.playfield.update_notes()
	g.playfield.walls.update(1.0 / 30.0)
	g.playfield.arcs.update()
	g.motion.update_effects()
	g.motion.move_player()
	if g.lights.stage and not g.motion.mods.empty():
		g.lights.stage.animate(g.motion.mods, t)
	if g.lights.has_lights():
		g.lights.update_lights()


func _clear() -> void:
	g.playfield.clear_live()
	g.playfield.next_note = 0
	g.playfield.walls.next_index = 0
	g.playfield.arcs.next_index = 0
	g.tally.hits = 0
	g.tally.misses = 0
	g.tally.energy = 1.0


# every chart of both test maps, played through by the autoplayer
func _test_charts() -> void:
	g.set_process(false)
	for key in ["zz_testmap_a", "zz_testmap_b"]:
		if not _pick(key):
			say(false, "%s is installed" % key)
			continue
		for mode_name in g.song.cur_data["modes"].keys():
			g.song.apply_mode(mode_name)
			for diff in g.song.cur_data["diffs"].keys():
				g.load_map(diff)
				_clear()
				g.autoplay = true
				g.state = Const.State.PLAYING
				g.paused = false
				var t := -1.0
				while t < g.song.song_len + 1.0:
					_step(t)
					t += 1.0 / 30.0
				var expected := 0
				for n in g.chart.notes:
					if int(n["kind"]) != Const.Kind.BOMB and not g.chart.is_inert(n):
						expected += 1
				if key == "zz_testmap_a" and mode_name == "Standard" and diff == "ExpertPlus":
					expected -= 1  # one block is made untouchable by an animation
				say(g.tally.hits == expected and g.tally.misses == 0, "%s %s %s: %d of %d blocks cut, %d misses" % [key, mode_name, diff, g.tally.hits, expected, g.tally.misses])
	g.autoplay = false
	g.set_process(true)
	g.back_to_menu()


func _swipe(n: Dictionary, c: int, side: float) -> void:
	var gp: Vector2 = n["gp"]
	var at := Vector3(gp.x + side, gp.y, g.timing.dist_at(g.song_t) - g.timing.dist_at(float(n["t"])))
	for k in 2:
		g.player.sabers[k].visible = k == c
	g.player.base_prev[c] = at + Vector3(0, 0.5, 0.6)
	g.player.seg_tip_prev[c] = at + Vector3(0, 0.5, -0.6)
	g.player.sabers[c].global_transform = Transform3D(Basis.IDENTITY, at + Vector3(0, -0.5, 0.6))
	g.player.tip_vel[c] = Vector3(0, -6.0, 0)


func _prepare(n: Dictionary) -> void:
	g.song_t = float(n["t"]) - 0.05
	g.playfield.clear_live()
	for key in ["bd", "msp", "off", "tp", "lost", "dead"]:
		n.erase(key)
	g.playfield.spawn_note(n)


func _test_saber_hits() -> void:
	g.set_process(false)
	_pick("zz_testmap_a")
	g.song.apply_mode("Standard")
	g.load_map("ExpertPlus")
	g.state = Const.State.PLAYING
	var bomb: Dictionary = g.chart.notes.filter(func(n: Dictionary) -> bool: return int(n["kind"]) == Const.Kind.BOMB)[0]
	_prepare(bomb)
	g.tally.combo = 7
	g.tally.energy = 0.8
	var effects := g.effects.get_child_count()
	_swipe(bomb, 0, 0.1)
	g.playfield.update_notes()
	say(g.playfield.live_notes.is_empty() and g.tally.combo == 0 and g.tally.energy < 0.7 and g.effects.get_child_count() > effects, "cutting a bomb: gone, combo lost, blast shown")
	var links: Array = g.chart.notes.filter(func(n: Dictionary) -> bool: return int(n["kind"]) == Const.Kind.LINK)
	var cut := 0
	for link in links:
		_prepare(link)
		_swipe(link, int(link["c"]), 0.2)
		var had := g.tally.hits
		g.playfield.update_notes()
		cut += g.tally.hits - had
	say(cut == links.size(), "chain links cut by the blade: %d of %d" % [cut, links.size()])
	var note: Dictionary = g.chart.notes.filter(func(n: Dictionary) -> bool: return int(n["kind"]) == Const.Kind.NOTE and int(n["d"]) == 0)[0]
	_prepare(note)
	_swipe(note, int(note["c"]), 0.0)  # downwards against an upward arrow
	var missed := g.tally.misses
	g.playfield.update_notes()
	say(g.tally.misses == missed + 1 and note.get("dead", false), "cutting against the arrow counts as a bad cut")
	g.set_process(true)
	g.back_to_menu()


func _test_playing() -> void:
	_pick("zz_testmap_a")
	g.song.apply_mode("Standard")
	g.song_panel.diff_buttons[4].pressed.emit()
	await wait(3.0)
	say(g.state == Const.State.PLAYING and g.sound.audio.playing and g.song_t > 0.3, "difficulty button starts the song (at %.1f s)" % g.song_t)
	say(not (g.menu.menu_roots["main"] as Control).visible and not g.vr_menu.ui_quad.visible and g.player.sabers[0].visible, "menu gone, sabers there")
	g.player.xr_ctrl[0].button_pressed.emit("menu_button")
	await wait(0.3)
	var at := g.song_t
	await wait(0.5)
	say(g.paused and is_equal_approx(at, g.song_t) and g.vr_menu.ui_quad.visible, "menu button pauses")
	button("Resume").pressed.emit()
	await wait(1.0)
	say(g.paused and g.hud_view.count_label.visible, "resume counts down (%s)" % g.hud_view.count_label.text)
	await wait(2.6)
	say(not g.paused and g.song_t > at, "then the song goes on")
	g.player.xr_ctrl[1].button_pressed.emit("by_button")
	await wait(0.2)
	button("Restart").pressed.emit()
	say(g.state == Const.State.PLAYING and not g.paused and g.song_t < 0.0, "restart begins again")
	g.tally.score = 4321
	g.finish("CLEARED")
	say(g.results.visible and g.results.result_label.text.contains("4321"), "result screen shows the score")
	var key := g.song.hs_key(g.diff_name)
	say(Settings.highs.get(key, []).has(4321), "the score is entered into the highscores")
	button("PlayAgain").pressed.emit()
	say(g.state == Const.State.PLAYING, "play again")
	g.player.xr_ctrl[0].button_pressed.emit("menu_button")
	await wait(0.2)
	button("PauseBack").pressed.emit()
	say(g.state == Const.State.MENU and g.scores.scores_label.text.contains("4321"), "back to menu, highscore listed")


func _test_options() -> void:
	var slider: HSlider = g.options.get_node("%SpeedSlider")
	slider.value = 0.5
	say(Settings.practice == 0.5 and g.options.option_labels["speed"].text == "50%", "practice speed slider")
	g.start_song("ExpertPlus")
	var from := g.song_t
	var real := Time.get_ticks_msec()
	await wait(7.0)
	var rate := (g.song_t - from) / (float(Time.get_ticks_msec() - real) / 1000.0)
	say(absf(rate - 0.5) < 0.06 and is_equal_approx(g.sound.audio.pitch_scale, 0.5), "song runs at %.2f speed" % rate)
	g.back_to_menu()
	slider.value = 1.0
	for off in [200.0, -200.0]:
		Settings.audio_offset = off
		g.start_song("ExpertPlus")
		await wait(4.5)
		var gap: float = g.sound.audio.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency() - g.song_t
		say(absf(gap - off * 0.001) < 0.05, "audio offset %+d ms (measured %+.3f s)" % [off, gap])
		g.back_to_menu()
	Settings.audio_offset = 0.0
	g.options.nofail_button.pressed.emit()
	for carry in [true, false]:
		Settings.no_fail = carry
		g.start_song("ExpertPlus")
		await wait(0.3)
		g.tally.energy = -0.1
		await wait(0.3)
		if carry:
			say(g.state == Const.State.PLAYING and g.tally.energy >= 0.0, "no fail on: the song goes on")
		else:
			say(g.state == Const.State.DONE and g.results.result_label.text.begins_with("FAILED"), "no fail off: the song ends")
		g.back_to_menu()
	say(Settings.bomb_fail and g.options.bombfail_button.text == "Bomb ends song: on", "bomb ends the song by default")
	for ends in [true, false]:
		Settings.no_fail = true
		Settings.bomb_fail = ends
		g.start_song("ExpertPlus")
		await wait(0.3)
		g.playfield.bomb_hit(Vector3(0, 1.2, 0), 0)
		await wait(0.3)
		if ends:
			say(g.state == Const.State.DONE and g.results.result_label.text.begins_with("FAILED"), "bomb switch on: cutting a bomb ends the song")
		else:
			say(g.state == Const.State.PLAYING, "bomb switch off: the song goes on")
		g.back_to_menu()
	g.options.bombfail_button.pressed.emit()
	say(Settings.bomb_fail and g.options.bombfail_button.text.ends_with("on"), "bomb switch button")
	g.options.get_node("%EffectsSlider").value = 0.5
	say(absf(g.sound.bad_sfx.volume_db + 17.0) < 0.1, "effects volume")
	g.options.get_node("%MusicSlider").value = 0.5
	say(absf(g.sound.audio.volume_db - linear_to_db(0.5)) < 0.1, "music volume")
	Settings.deco_on = false
	g.apply_settings()
	say(not g.world.dust_node.visible and g.world.deco.size() == 18 and g.world.deco.all(func(d: Node3D) -> bool: return not d.visible), "decor and particles can be switched off")
	Settings.deco_on = true
	g.apply_settings()
	g.options.mode_button.pressed.emit()
	say(g.options.mode_button.text.ends_with("on" if Settings.mode == 2 else "off"), "any colour button")
	g.options.mode_button.pressed.emit()
	Settings.vib_vol = 0.4
	Settings.save_settings()
	Settings.vib_vol = 1.0
	Settings.load_settings()
	say(Settings.vib_vol == 0.4, "settings are saved and loaded")


func _type(code: int, uni: int) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.unicode = uni if down else 0
		ev.pressed = down
		Input.parse_input_event(ev)
		await get_tree().process_frame


func _test_keyboard() -> void:
	var search := g.browser.browse_search
	search.text = ""
	for c in "abba":
		await _type(c.to_upper().unicode_at(0), c.unicode_at(0))
	await wait(0.1)
	say(search.text == "abba", "a real keyboard types into the search box ('%s')" % search.text)
	g.browser.search_timer.stop()
	# what SteamVR's keyboard helper reports ends up in the search box
	g.keyboard.kb_pid = OS.create_process("ping", ["-n", "4", "127.0.0.1"])
	var file := FileAccess.open(g.keyboard.KB_RESULT, FileAccess.WRITE)
	file.store_string("done\n" + Marshalls.utf8_to_base64("linkin park"))
	file.close()
	await wait(0.6)
	say(search.text == "linkin park", "text from the SteamVR keyboard helper is taken over")
	g.browser.search_timer.stop()
	g.keyboard.close_vr_keyboard()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(g.keyboard.KB_RESULT))
	say(FileAccess.file_exists("res://tools/vr_keyboard.exe"), "the keyboard helper is there")
	# on the headset the menu ignores the controllers while SteamVR's keyboard is open
	g.keyboard.on_headset = true
	g.keyboard.kb_free_at = 0
	say(not g.keyboard.blocks_menu(), "headset: the menu takes clicks without a keyboard")
	var helper := OS.create_process("ping", ["-n", "6", "127.0.0.1"])
	g.keyboard.kb_pid = helper
	g.vr_menu.xr_click = [true, true]
	g.vr_menu.update_vr_menu()
	say(g.keyboard.blocks_menu() and g.vr_menu.xr_click == [false, false], "headset: no clicks while the keyboard is open")
	g.on_xr_button("by_button", 0)
	var stop := "%s.stop-%d" % [g.keyboard.KB_RESULT, helper]
	say(g.keyboard.kb_pid == 0 and FileAccess.file_exists(stop), "headset: B or Y closes the keyboard")
	await wait(0.7)
	say(not g.keyboard.blocks_menu(), "headset: the menu takes clicks again afterwards")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(stop))
	OS.kill(helper)
	g.keyboard.on_headset = false


func _test_delete() -> void:
	var from := "user://maps/zz_testmap_b"
	var to := "user://maps/zz_delete_me"
	DirAccess.make_dir_recursive_absolute(to)
	for f in DirAccess.get_files_at(from):
		DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(to.path_join("meta.json")))
	meta["key"] = "zz_delete_me"
	meta["name"] = "DELETE ME"
	FileAccess.open(to.path_join("meta.json"), FileAccess.WRITE).store_string(JSON.stringify(meta))
	if not _pick("zz_delete_me"):
		say(false, "throw-away copy of a song is listed")
		return
	g.song_panel.lib_delete.pressed.emit()
	say(g.song_panel.lib_delete.text == "Sure?" and DirAccess.dir_exists_absolute(to), "delete asks first")
	g.song_panel.lib_delete.pressed.emit()
	await get_tree().process_frame
	say(not DirAccess.dir_exists_absolute(to), "second press deletes the song")


# a stand-in for GitHub on this PC: answers every request with what is in "served"
var served: Dictionary = {}
var server := TCPServer.new()


func _serve() -> void:
	while server.is_listening():
		if server.is_connection_available():
			var peer := server.take_connection()
			var head := ""
			while not head.contains("\r\n\r\n"):
				await get_tree().process_frame
				peer.poll()
				if peer.get_available_bytes() > 0:
					head += peer.get_utf8_string(peer.get_available_bytes())
			var body: PackedByteArray = served.get(head.get_slice(" ", 1), PackedByteArray())
			var status := "200 OK" if not body.is_empty() else "404 Not Found"
			peer.put_data(("HTTP/1.1 %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [status, body.size()]).to_utf8_buffer())
			peer.put_data(body)
			await get_tree().process_frame
			peer.disconnect_from_host()
		await get_tree().process_frame


func _publish(newest: String, sha: String) -> void:
	served["/lumen-slash.json"] = JSON.stringify({"version": newest, "files": [{"url": "http://127.0.0.1:8931/game.zip", "sha256": sha}]}).to_utf8_buffer()


func _test_update() -> void:
	var update: Button = g.options.get_node("%Update")
	say(update.is_newer("1.10", "1.9") and not update.is_newer("1.0.0", "1.0"), "version numbers are compared as numbers")
	var folder := ProjectSettings.globalize_path("user://update_test")
	DirAccess.make_dir_recursive_absolute(folder)
	for f in ["Game.arm64", "Game.pck"]:
		FileAccess.open(folder.path_join(f), FileAccess.WRITE).store_string("old " + f)
	var zip := ZIPPacker.new()
	zip.open("user://served.zip")
	for f in ["LumenSlash/LumenSlash.arm64", "LumenSlash/LumenSlash.pck"]:
		zip.start_file(f)
		zip.write_file(("new " + f.get_extension()).to_utf8_buffer())
		zip.close_file()
	zip.close()
	served["/game.zip"] = FileAccess.get_file_as_bytes("user://served.zip")
	var sha := FileAccess.get_sha256("user://served.zip")
	server.listen(8931, "127.0.0.1")
	_serve()
	update.manifest_url = "http://127.0.0.1:8931/lumen-slash.json"
	update.beta_manifest_url = "http://127.0.0.1:8931/lumen-slash-beta.json"
	var beta_was: bool = Settings.beta
	Settings.beta = false
	update.channel = "stable"  # the branch "beta" builds with channel "beta"
	update.install_dir = folder
	update.install_name = "Game.arm64"
	var read := func(f: String) -> String: return FileAccess.get_file_as_string(folder.path_join(f))

	_publish(update.version(), sha)
	update.state = 0
	update.pressed.emit()
	await wait(1.5)
	say(update.text.begins_with("Up to date"), "update: same version -> '%s'" % update.text)
	_publish("99.0", sha)
	update.can_install = false
	update.pressed.emit()
	await wait(1.5)
	say(update.text == "99.0 is on GitHub" and read.call("Game.pck") == "old Game.pck", "update on a PC only tells about it")
	update.can_install = true
	_publish("99.0", "0".repeat(64))
	update.pressed.emit()
	await wait(1.5)
	update.pressed.emit()
	await wait(2.0)
	say(update.text == "Download damaged" and read.call("Game.pck") == "old Game.pck", "a file that is not the published one is not installed")
	_publish("99.0", sha)
	update.pressed.emit()
	await wait(1.5)
	say(update.text == "Update to 99.0", "a newer version is offered")
	update.pressed.emit()
	await wait(2.0)
	say(read.call("Game.arm64") == "new arm64" and read.call("Game.pck") == "new pck" and update.text.begins_with("Installed"), "download, check and install")
	# the beta switch: the other channel is offered even with a lower number
	var beta_button: Button = g.options.get_node("%Beta")
	served["/lumen-slash-beta.json"] = JSON.stringify({"version": "0.1", "files": [{"url": "http://127.0.0.1:8931/game.zip", "sha256": sha}]}).to_utf8_buffer()
	update.state = 0
	beta_button.pressed.emit()
	await wait(1.5)
	say(Settings.beta and beta_button.text == "Beta version: on" and update.text == "Install beta 0.1", "beta on: the beta build is offered ('%s')" % update.text)
	update.channel = "beta"
	update.check()
	await wait(1.5)
	say(update.text.begins_with("Up to date") and update.text.contains("beta"), "beta installed, same channel: '%s'" % update.text)
	_publish(update.version(), sha)
	beta_button.pressed.emit()
	await wait(1.5)
	say(not Settings.beta and update.text == "Back to stable %s" % update.version(), "beta off: '%s'" % update.text)
	update.channel = "stable"
	served.erase("/lumen-slash-beta.json")
	beta_button.pressed.emit()
	await wait(1.5)
	say(update.text == "No beta version yet", "no beta published: '%s'" % update.text)
	Settings.beta = beta_was
	Settings.save_settings()
	server.stop()
	for f in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(f))
	DirAccess.remove_absolute(folder)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://served.zip"))


# needs the internet: lists only, nothing is downloaded into the maps folder
func _test_online() -> void:
	g.browser.browse_search.text = ""
	g.browser.do_search()
	await wait(4.0)
	var found := g.browser.browse_list.item_count
	if found == 0:
		print("CHECK skip  BeatSaver did not answer: %s" % g.browser.browse_status.text)
		return
	say(true, "BeatSaver lists %d maps" % found)
	g.browser.browse_list.select(0)
	g.browser.browse_list.item_selected.emit(0)
	say(g.browser.browse_info.text.contains("BPM") and not g.browser.browse_dl.disabled, "picking one shows its details")
	g.browser.more_button.pressed.emit()
	await wait(4.0)
	say(g.browser.browse_list.item_count > found, "more: %d maps" % g.browser.browse_list.item_count)
	for b in [g.browser.len_button, g.browser.nps_button, g.browser.tag_button, g.browser.date_button, g.browser.rank_button]:
		var was: String = b.text
		b.pressed.emit()
		if b.text == was:
			say(false, "filter button %s changes" % was)
	g.browser.pl_button.pressed.emit()
	await wait(4.0)
	say(g.browser.playlist_mode and g.browser.browse_list.item_count > 0, "playlists: %d" % g.browser.browse_list.item_count)
	g.browser.pl_button.pressed.emit()
	await wait(2.0)
	g.browser.update_button.pressed.emit()
	await wait(5.0)
	say(g.browser.browse_status.text.contains("newer") or g.browser.browse_status.text.contains("up to date"), "update check: %s" % g.browser.browse_status.text)


# the fog of the track: always there, in its lightest step
func _test_fog() -> void:
	var fog := g.world.fog
	say(fog.visible and fog.multimesh.instance_count == VolumetricFog.SHEETS, "fog is on (%d sheets)" % fog.multimesh.instance_count)


# the white specks: all there, with a size, and out of the way of the blocks
func _test_dust() -> void:
	var specks := Dust.make_specks()
	var fine := specks.all(func(s: Color) -> bool: return s.a > 0.01 and (absf(s.r) >= 1.4 or s.g >= 2.0))
	say(g.world.dust_node.multimesh.instance_count == Dust.COUNT and fine, "%d white specks float past, none where the blocks come" % specks.size())


# blocks, arrows and dots are left out of the fog, so that they stay clear far away
func _test_clear_marks() -> void:
	var marks := ["note_arrow", "note_dot"].all(func(n: String) -> bool: return (load("res://assets/materials/%s.tres" % n) as StandardMaterial3D).disable_fog)
	var glass := (load("res://shaders/glass.gdshader") as Shader).code.contains("fog_disabled")
	say(marks and glass, "blocks, arrows and dots stay out of the fog")


# combo and score follow the head, the points of a block fade into the score
func _test_hud() -> void:
	var hud := g.hud_view
	say(not hud.view.visible, "no score display in the menu")
	g.start_song("ExpertPlus")
	await wait(0.3)
	var cam := g.player.cam
	var was := cam.rotation
	cam.rotation = Vector3(0.0, 0.6, 0.0)
	await wait(1.0)
	say(hud.view.visible and absf(hud.view.global_rotation.y - cam.global_rotation.y) < 0.05, "the score display follows the head")
	cam.rotation = was
	hud.add_points(115)
	say(hud.gains.get_child_count() > 0, "points of a block appear under the score")
	await wait(1.0)
	say(hud.gains.get_child_count() == 0, "and fade away into it")
	g.tally.score = 1234567
	g.tally.combo = 4
	hud.update_hud()
	say(hud.score_label.text == "1 234 567" and hud.combo_label.text == "4" and hud.multiplier_label.text == "x2", "score, combo and multiplier are shown")
	g.back_to_menu()


# every signal a map can send has something to act on in the scenery
func _test_signals() -> void:
	var w := g.world
	var lit := range(5).filter(func(group: int) -> bool: return w.light_nodes.any(func(e: Array) -> bool: return e[2] == group))
	say(lit == [1, 2, 3, 4], "light groups 1 to 4 have lamps, group 0 is the glow at the end (%s)" % [lit])
	g.start_song("ExpertPlus")
	g.paused = true
	var show := g.lights
	var events: Array = []
	for type: int in [0, 1, 2, 3, 4]:
		events.append([0.0, type, 1, 1.0])
	events.append_array([[0.0, 8, 0, 1.0], [0.0, 9, 0, 1.0], [0.0, 12, 3, 1.0], [0.0, 13, 7, 1.0]])
	show.load_lights(events)
	show.set_light_mode(true)
	g.song_t = 2.0
	var before := w.rings[0].basis
	show.update_lights()
	say(range(5).all(func(i: int) -> bool: return show.light_mats[i].emission_energy_multiplier > 0.5), "light signals 0 to 4 light their lamps")
	say(not w.rings[0].basis.is_equal_approx(before), "ring signals turn and zoom the rings")
	say(w.haze.modulate.a > 0.4, "back light signals light the glow at the end of the track")
	say(not is_equal_approx(show.side_speed(0), show.side_speed(1)), "laser speed signals set the pace of each side")
	var plain: Color = show.light_mats[0].emission
	show.load_lights([[0.0, 0, 1, 1.0], [0.0, 5, 1, 1.0]])
	Palette.map_colors["boost_right"] = Color(0.1, 0.9, 0.2)
	show.update_lights()
	say(not show.light_mats[0].emission.is_equal_approx(plain), "the colour boost signal switches to the boost colours")
	Palette.map_colors.erase("boost_right")
	show.load_lights([[0.0, 6, 1, 1.0], [0.0, 7, 1, 1.0], [0.0, 10, 1, 1.0], [0.0, 11, 1, 1.0]])
	say(range(4).all(func(i: int) -> bool: return show.light_tracks[i].size() == 1), "the extra lanes 6, 7, 10 and 11 fill empty light groups")
	var groups := BeatmapLights.light_events({"lightColorEventBoxGroups": [{"b": 0, "g": 2, "e": [{"e": [{"b": 0, "c": 1, "i": 0, "s": 1.0}]}]}]})
	say(groups.size() == 1 and groups[0][1] == 2, "grouped lights of newer maps become light signals")
	var turn := {"b": 0, "g": 1, "e": [{"a": 0, "l": [{"b": 0, "r": 90.0}]}]}
	say(BeatmapLights.spin_events({"lightRotationEventBoxGroups": [turn]}).size() == 4, "spotlight rotations of newer maps are read")
	g.back_to_menu()
