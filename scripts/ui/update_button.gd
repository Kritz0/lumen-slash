extends Button

## "Update" button in the options: asks GitHub for a newer release and installs it.
## The release is described by lumen-slash.json in the repository (the same file the FrameDrop and
## FramePort install buttons use); tools/make_release.ps1 writes it.
## With "Beta version: on" it reads lumen-slash-beta.json on the branch "beta" instead. Switching the
## channel installs that channel's build, whatever its number.
## Installing only happens in the exported Linux build on the headset. On a PC the game runs from the
## project folder, which is never touched.

enum { IDLE, CHECKING, CURRENT, AVAILABLE, DOWNLOADING, INSTALLED }

const MANIFEST := "lumen-slash.json"
const BETA_MANIFEST := "lumen-slash-beta.json"
const ZIP_PATH := "user://update.zip"

var state := IDLE
var latest := ""
var manifest_url := ""
var beta_manifest_url := ""
var channel := str(ProjectSettings.get_setting("application/config/channel", "stable"))  # of this build
# tests point these somewhere else
var install_dir := OS.get_executable_path().get_base_dir()
var install_name := OS.get_executable_path().get_file()
var can_install := OS.has_feature("template") and OS.get_name() == "Linux"

var _url := ""
var _sha := ""
var _request: HTTPRequest


func _ready() -> void:
	var repository := str(ProjectSettings.get_setting("application/config/repository", ""))
	if repository != "":
		manifest_url = "https://raw.githubusercontent.com/%s/main/%s" % [repository, MANIFEST]
		beta_manifest_url = "https://raw.githubusercontent.com/%s/beta/%s" % [repository, BETA_MANIFEST]
	pressed.connect(_press)
	_show("Version %s" % installed(), false)
	if manifest_url != "" and not "--autoplay" in OS.get_cmdline_user_args():
		check.call_deferred()
	else:
		disabled = manifest_url == ""


static func version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0"))


# "1.2" or "1.2 beta"
func installed() -> String:
	return version() + (" beta" if channel == "beta" else "")


# "1.10" is newer than "1.9"
static func is_newer(a: String, b: String) -> bool:
	var x := a.split(".")
	var y := b.split(".")
	for i in maxi(x.size(), y.size()):
		var p := int(x[i]) if i < x.size() else 0
		var q := int(y[i]) if i < y.size() else 0
		if p != q:
			return p > q
	return false


func _press() -> void:
	match state:
		IDLE, CURRENT:
			check()
		AVAILABLE:
			_download()
		INSTALLED:
			Dashboard.quit_game()


func _show(label: String, enabled: bool = true) -> void:
	text = label
	disabled = not enabled


func _new_request(file: String = "") -> HTTPRequest:
	if _request:
		_request.queue_free()
	_request = HTTPRequest.new()
	_request.timeout = 0.0 if file != "" else 15.0
	_request.download_file = file
	add_child(_request)
	return _request


func check() -> void:
	state = CHECKING
	_show("Checking ...", false)
	var req := _new_request()
	req.request_completed.connect(_on_manifest)
	if req.request(beta_manifest_url if Settings.beta else manifest_url, ["User-Agent: LumenSlash"]) != OK:
		_fail("Update check failed")


func _on_manifest(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var data: Variant = null
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		data = JSON.parse_string(body.get_string_from_utf8())
	if code == 404 and Settings.beta:
		_fail("No beta version yet")
		return
	if not data is Dictionary or not (data.get("files") is Array) or data["files"].is_empty():
		_fail("Update check failed")
		return
	latest = str(data.get("version", ""))
	_url = str(data["files"][0].get("url", ""))
	_sha = str(data["files"][0].get("sha256", "")).to_lower()
	var switching := Settings.beta != (channel == "beta")
	var offered := latest + (" beta" if Settings.beta else "")
	if not switching and not is_newer(latest, version()):
		state = CURRENT
		_show("Up to date (%s)" % installed())
	elif not can_install:
		state = CURRENT
		_show("%s is on GitHub" % offered)
	else:
		state = AVAILABLE
		if not switching:
			_show("Update to %s" % offered)
		elif Settings.beta:
			_show("Install beta %s" % latest)
		else:
			_show("Back to stable %s" % latest)


func _fail(message: String) -> void:
	state = IDLE
	set_process(false)
	_show(message)


func _download() -> void:
	state = DOWNLOADING
	_show("Downloading ...", false)
	var req := _new_request(ZIP_PATH)
	req.request_completed.connect(_on_download)
	if req.request(_url, ["User-Agent: LumenSlash"]) != OK:
		_fail("Download failed")
		return
	set_process(true)


func _process(_delta: float) -> void:
	if state != DOWNLOADING or _request == null:
		set_process(false)
		return
	var total := _request.get_body_size()
	if total > 0:
		text = "Downloading %d%%" % (100 * _request.get_downloaded_bytes() / total)


func _on_download(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	set_process(false)
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_fail("Download failed")
		return
	# never install a file that is not exactly the published one
	if _sha == "" or FileAccess.get_sha256(ZIP_PATH) != _sha:
		_fail("Download damaged")
	elif not _install():
		_fail("Install failed")
	else:
		state = INSTALLED
		_show("Installed - tap to quit")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ZIP_PATH))


# replaces the program and its data file; both are written completely before either one is swapped
func _install() -> bool:
	var zip := ZIPReader.new()
	if zip.open(ZIP_PATH) != OK:
		return false
	var targets := {}  # entry in the zip -> file to replace
	for entry in zip.get_files():
		if entry.ends_with(".arm64"):
			targets[entry] = install_dir.path_join(install_name)
		elif entry.ends_with(".pck"):
			targets[entry] = install_dir.path_join(install_name.get_basename() + ".pck")
	var ok := targets.size() == 2
	for entry in targets:
		if not ok:
			break
		var file := FileAccess.open(str(targets[entry]) + ".new", FileAccess.WRITE)
		ok = file != null and file.store_buffer(zip.read_file(entry))
	zip.close()
	for entry in targets:
		var target: String = targets[entry]
		if not ok:
			DirAccess.remove_absolute(target + ".new")
			continue
		if entry.ends_with(".arm64") and OS.get_name() != "Windows":
			FileAccess.set_unix_permissions(target + ".new", 0x1ED)  # rwxr-xr-x
		ok = DirAccess.rename_absolute(target + ".new", target) == OK
	return ok
