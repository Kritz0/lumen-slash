extends Node

## Autoload "Settings": options, saber calibration and highscores (user://settings.cfg).
var music_vol := 0.8
var sfx_on := true
var highs: Dictionary = {}
var mode := 0
# options menu
var audio_offset := 0.0  # ms; above 0 the blocks come later
var no_fail := false
var bomb_fail := true  # cutting a bomb ends the song, even with "No fail"
var light_user := 1.0
var sfx_vol := 1.0
var vib_vol := 1.0
var practice := 1.0  # song speed
var deco_on := true
var beta := false  # updates come from the beta channel
# Saber offset per hand: x = tilt up (deg), y = turn (deg), z = pivot behind the controller (m)
var sab_cal: Array[Vector3] = [Vector3(37.7, -10.6, 0.17), Vector3(42.4, 6.7, 0.17)]
# ---------------------------------------------------------------- menus

const SETTINGS_PATH := "user://settings.cfg"


func _load_settings() -> void:
	# first start of an exported version: take over the settings and highscores packed with it
	var packed := OS.get_executable_path().get_base_dir().path_join("settings.cfg")
	if OS.has_feature("template") and not FileAccess.file_exists(SETTINGS_PATH) and FileAccess.file_exists(packed):
		DirAccess.copy_absolute(packed, ProjectSettings.globalize_path(SETTINGS_PATH))
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) == OK:
		music_vol = float(cf.get_value("audio", "music", music_vol))
		sfx_on = bool(cf.get_value("audio", "sfx", sfx_on))
		mode = 2 if int(cf.get_value("game", "mode", mode)) == 2 else 0
		audio_offset = float(cf.get_value("options", "offset", audio_offset))
		no_fail = bool(cf.get_value("options", "no_fail", no_fail))
		bomb_fail = bool(cf.get_value("options", "bomb_fail", bomb_fail))
		light_user = float(cf.get_value("options", "lights", light_user))
		sfx_vol = float(cf.get_value("options", "effects", 1.0 if sfx_on else 0.0))
		sfx_on = sfx_vol > 0.0
		vib_vol = float(cf.get_value("options", "vibration", vib_vol))
		practice = float(cf.get_value("options", "speed", practice))
		deco_on = bool(cf.get_value("options", "deco", deco_on))
		beta = bool(cf.get_value("options", "beta", beta))
		for c in 2:
			sab_cal[c] = cf.get_value("saber", "hand_%d" % c, sab_cal[c])
		var hv: Variant = cf.get_value("scores", "highs", {})
		if hv is Dictionary:
			highs = hv


func _save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("audio", "music", music_vol)
	cf.set_value("audio", "sfx", sfx_on)
	cf.set_value("game", "mode", mode)
	cf.set_value("options", "offset", audio_offset)
	cf.set_value("options", "no_fail", no_fail)
	cf.set_value("options", "bomb_fail", bomb_fail)
	cf.set_value("options", "lights", light_user)
	cf.set_value("options", "effects", sfx_vol)
	cf.set_value("options", "vibration", vib_vol)
	cf.set_value("options", "speed", practice)
	cf.set_value("options", "deco", deco_on)
	cf.set_value("options", "beta", beta)
	cf.set_value("scores", "highs", highs)
	for c in 2:
		cf.set_value("saber", "hand_%d" % c, sab_cal[c])
	cf.save(SETTINGS_PATH)

