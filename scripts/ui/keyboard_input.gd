class_name KeyboardInput
extends Node

## Text input: the game's own keyboard, SteamVR's keyboard (tools/vr_keyboard.exe) and a real one.

@onready var game: Game = Game.instance

var kb_target: LineEdit  # the search field the keyboard types into
var kb_pid := 0  # the helper that shows SteamVR's keyboard, see tools/vr_keyboard.cs
var kb_wait := 0.0
var steam_kb_asked := -10000  # msec
const KB_RESULT := "user://vr_keyboard.txt"


# SteamVR's keyboard needs the Windows helper; on the headset itself the game shows its own
func _own_keyboard() -> bool:
	return OS.get_name() != "Windows" or "--own-keyboard" in OS.get_cmdline_user_args()


func _kb_type(ch: String) -> void:
	_kb_set(_kb_field().text + ch)


func _kb_back() -> void:
	var t := _kb_field().text
	_kb_set(t.left(maxi(t.length() - 1, 0)))


# the search field touched last, BeatSaver's until then
func _kb_field() -> LineEdit:
	return kb_target if kb_target != null else game.browser.browse_search


func _kb_set(t: String) -> void:
	var field := _kb_field()
	field.text = t
	field.caret_column = t.length()
	if field == game.song_panel.lib_search:
		game.song_panel._refresh_library("", false)
	else:
		game.browser.search_timer.start()


# ---------------------------------------------------------------- input / loop

# Typing from outside the game (SteamVR's keyboard, a real keyboard) goes into the search box.
# The game window has to have the focus on the PC.
func _unhandled_key_input(ev: InputEvent) -> void:
	if game.state != Const.State.MENU or game.browser.browse_search == null or not game.browser.browse_search.is_visible_in_tree():
		return
	if (ev as InputEventKey).pressed and not game.browser.browse_search.is_editing() and not game.song_panel.lib_search.is_editing():
		game.browser.browse_search.grab_focus()
		game.browser.browse_search.edit()
		game.browser.browse_search.caret_column = game.browser.browse_search.text.length()
	game.vr_menu.ui_vp.push_input(ev.duplicate())


# SteamVR's own keyboard: OpenXR cannot ask for it, a small OpenVR helper does.
func _open_vr_keyboard(field: LineEdit) -> void:
	if field != _kb_field():
		_close_vr_keyboard()
	kb_target = field
	_open_steam_keyboard()
	if _own_keyboard() or "--vr-sim" in OS.get_cmdline_user_args() or (kb_pid > 0 and OS.is_process_running(kb_pid)):
		return
	var exe := ProjectSettings.globalize_path("res://tools/vr_keyboard.exe")
	if not FileAccess.file_exists(exe):
		return
	DirAccess.remove_absolute(ProjectSettings.globalize_path(KB_RESULT))
	var spot := _keyboard_spot()
	var numbers := PackedStringArray()
	for row in 3:  # row by row: the three axes, then the position
		for value in [spot.basis.x[row], spot.basis.y[row], spot.basis.z[row], spot.origin[row]]:
			numbers.append("%.4f" % value)
	kb_pid = OS.create_process(exe, [ProjectSettings.globalize_path(KB_RESULT), str(OS.get_process_id()),
		",".join(numbers), Marshalls.utf8_to_base64(field.text)])
	game.song_panel.main_msg.text = "SteamVR keyboard open - confirm with \"Done\""


# On the headset itself (SteamOS): ask Steam for its keyboard, as on the Steam Deck. Its keys arrive
# like those of a real keyboard. A trial: the game's own keyboard stays in case Steam shows nothing.
func _open_steam_keyboard() -> void:
	if OS.get_name() != "Linux" or "--vr-sim" in OS.get_cmdline_user_args():
		return
	var now := Time.get_ticks_msec()
	if now - steam_kb_asked > 1500:  # one click reports more than once
		steam_kb_asked = now
		OS.shell_open("steam://open/keyboard")


# in front of the player, below the eyes, tilted back; in the tracking space SteamVR shares with us
func _keyboard_spot() -> Transform3D:
	var ahead := -game.player.cam.transform.basis.z
	ahead.y = 0.0
	ahead = Vector3(0, 0, -1) if ahead.length() < 0.1 else ahead.normalized()
	var at := game.player.cam.position + ahead * 0.8
	at.y = maxf(game.player.cam.position.y - 0.55, 0.3)
	return Transform3D(Basis.looking_at(ahead, Vector3.UP) * Basis(Vector3.RIGHT, deg_to_rad(-35.0)), at)


func _poll_vr_keyboard(delta: float) -> void:
	if kb_pid <= 0:
		return
	kb_wait -= delta
	if kb_wait > 0.0:
		return
	kb_wait = 0.1
	var running := OS.is_process_running(kb_pid)
	var lines := FileAccess.get_file_as_string(KB_RESULT).split("\n") if FileAccess.file_exists(KB_RESULT) else PackedStringArray()
	if lines.size() >= 2:
		var status := lines[0]
		if status.begins_with("error"):
			game.song_panel.main_msg.text = "SteamVR keyboard: " + status
		elif status == "open" or status == "done":
			var text := Marshalls.base64_to_utf8(lines[1]) if lines[1] != "" else ""
			if text != _kb_field().text:
				_kb_set(text)
	if not running:
		kb_pid = 0
		if game.song_panel.main_msg.text.begins_with("SteamVR keyboard open"):
			game.song_panel.main_msg.text = ""


func _close_vr_keyboard() -> void:
	if kb_pid > 0 and OS.is_process_running(kb_pid):
		OS.kill(kb_pid)
	kb_pid = 0

