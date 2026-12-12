extends Node

## Steam Frame only: the game's flat window is up before VR starts, and SteamVR opens its dashboard
## for it. SteamVR's own tool closes the dashboard, but needs about two seconds to get there. So it is
## sent from the very start and again and again for a few seconds; the first call that arrives after the
## dashboard opened closes it. Quitting brings the dashboard back right away. On a PC the tool does not
## exist and nothing happens.

const TOOL := "/opt/steamvr/bin/linuxarm64/vrcmd"
const CALLS := 13
const PAUSE := 500  # msec
const SHOW_TIME := 2.5  # sec, until the dashboard is there; the game stays on screen meanwhile

var _thread: Thread
var _stop := false
var _quitting := false


func _available() -> bool:
	return not "--vr-sim" in OS.get_cmdline_user_args() and FileAccess.file_exists(TOOL)


func _ready() -> void:
	if not _available():
		return
	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr:
		xr.session_begun.connect(_hide, CONNECT_ONE_SHOT)
	# its own thread: loading the game would hold back a timer
	_thread = Thread.new()
	_thread.start(_repeat)


func _repeat() -> void:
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
