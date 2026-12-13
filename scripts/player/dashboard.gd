extends Node

## Steam Frame only: the game's flat window is up before VR starts, and SteamVR opens its dashboard
## for it. That window shows the Godot logo (project.godot, boot_splash/minimum_display_time).
## SteamVR's own tool closes the dashboard. It is called three times in all: twice at the end of the
## logo (the tool needs about two seconds to get there) and once as the very first thing when VR has
## started. Quitting brings the dashboard back. On a PC the tool does not exist and nothing happens.
const TOOL := "/opt/steamvr/bin/linuxarm64/vrcmd"
const CALLS := 2  # while the logo is up
const PAUSE := 1000  # msec between them: one before the end of the logo, one at its end
const LEAD := 1000  # msec before the logo ends: any earlier and the tool would close the logo
const SHOW_TIME := 2.5  # sec, until the dashboard is there; the game stays on screen meanwhile

var _thread: Thread
var _stop := false
var _quitting := false


func _available() -> bool:
	return not "--vr-sim" in OS.get_cmdline_user_args() and FileAccess.file_exists(TOOL)


# _init and not _ready: Godot holds the logo between the two
func _init() -> void:
	if not _available():
		return
	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr:
		xr.session_begun.connect(_hide, CONNECT_ONE_SHOT)
	# its own thread: loading the game would hold back a timer
	_thread = Thread.new()
	_thread.start(_repeat)


func _repeat() -> void:
	var logo: int = ProjectSettings.get_setting("application/boot_splash/minimum_display_time", 0)
	while Time.get_ticks_msec() < logo - LEAD and not _stop:
		OS.delay_msec(100)
	for i in CALLS:
		if _stop:
			return
		_hide()
		OS.delay_msec(PAUSE)


func _hide() -> void:
	if not _quitting:
		OS.create_process(TOOL, ["--hidedashboard"])


# for the buttons that end the game
func quit_game() -> void:
	if _quitting:
		return
	_quitting = true
	_stop = true
	if _available():
		OS.create_process(TOOL, ["--showdashboard"])
		await get_tree().create_timer(SHOW_TIME).timeout
	get_tree().quit()


func _exit_tree() -> void:
	_stop = true
	if _thread:
		_thread.wait_to_finish()
