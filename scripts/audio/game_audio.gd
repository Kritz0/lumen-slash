class_name GameAudio
extends Node

## Music, the short "bad cut" sound, the song preview and the muffling inside walls.

@onready var game: Game = Game.instance
@onready var audio: AudioStreamPlayer = $Music
@onready var bad_sfx: AudioStreamPlayer = $BadCut
@onready var prev_player: AudioStreamPlayer = $Preview

var song_preview := false  # prev_player currently plays the excerpt of the clicked song


func _play_song_preview() -> void:
	if game.autoplay or game.state == Const.State.PLAYING or game.song.cur_data.is_empty() or prev_player == null:
		return
	prev_player.stream = game.song.cur_data["audio"]
	prev_player.volume_db = linear_to_db(maxf(Settings.music_vol, 0.0001))
	prev_player.play(float(game.song.cur_data.get("preview_start", 0.0)))
	song_preview = true
	game.browser.browse_prev.disabled = false
	game.browser.browse_prev.text = "Stop preview"


func _end_song_preview() -> void:
	# one 15 second excerpt, then silence
	if not song_preview:
		return
	var from := float(game.song.cur_data.get("preview_start", 0.0))
	if not prev_player.playing or prev_player.get_playback_position() > from + float(game.song.cur_data.get("preview_len", 15.0)):
		song_preview = false
		prev_player.stop()
		game.browser.browse_prev.text = "Play preview"
var muffle := 0.0  # 0 clear, 1 head inside a wall
var muffle_bus := 0
var muffle_filter: AudioEffectLowPassFilter


# a soft puff for a block cut the wrong way or missed: a little muffled air, barely there
func _make_puff() -> AudioStreamWAV:
	var rate := 44100
	var n := int(rate * 0.22)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var a := 0.0
	var b := 0.0
	for i in n:
		var t := float(i) / float(rate)
		var k := lerpf(0.16, 0.035, t / 0.22)  # gets duller as it dies away
		a += (rng.randf_range(-1.0, 1.0) - a) * k
		b += (a - b) * k
		var env := minf(t / 0.018, 1.0) * exp(-t * 19.0) * clampf((0.22 - t) / 0.04, 0.0, 1.0)
		data.encode_s16(i * 2, int(clampf(b * env * 3.2, -1.0, 1.0) * 24000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w


func _stop_preview() -> void:
	song_preview = false
	prev_player.stop()
	game.browser.browse_prev.disabled = true


func _toggle_preview() -> void:
	if prev_player.playing:
		song_preview = false
		prev_player.stop()
		game.browser.browse_prev.text = "Play preview"
	elif not game.song.cur_data.is_empty() and prev_player.stream == game.song.cur_data.get("audio"):
		_play_song_preview()
	elif prev_player.stream:
		prev_player.play()
		game.browser.browse_prev.text = "Stop preview"


func _on_preview_done(stream: AudioStream, err: String) -> void:
	if err != "" or stream == null:
		game.browser.browse_status.text = err
		game.browser.browse_prev.disabled = true
		return
	if game.state == Const.State.PLAYING:
		return
	song_preview = false
	prev_player.stream = stream
	prev_player.volume_db = linear_to_db(maxf(Settings.music_vol, 0.0001))
	prev_player.play()
	game.browser.browse_prev.disabled = false
	game.browser.browse_prev.text = "Stop preview"
	game.browser.browse_status.text = "Preview playing"


func _update_muffle(delta: float) -> void:
	var on := game.playfield.in_wall and game.state == Const.State.PLAYING and not game.paused
	var goal := 1.0 if on else 0.0
	if muffle == goal:
		return
	muffle = move_toward(muffle, goal, delta * (9.0 if on else 5.0))
	AudioServer.set_bus_effect_enabled(muffle_bus, 0, muffle > 0.0)
	muffle_filter.cutoff_hz = exp(lerpf(log(20000.0), log(420.0), muffle))
	AudioServer.set_bus_volume_db(muffle_bus, -4.0 * muffle)


func _ready() -> void:
	muffle_bus = AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(muffle_bus, "Game")
	muffle_filter = AudioEffectLowPassFilter.new()
	muffle_filter.db = AudioEffectFilter.FILTER_24DB
	AudioServer.add_bus_effect(muffle_bus, muffle_filter)
	AudioServer.set_bus_effect_enabled(muffle_bus, 0, false)
	audio.bus = &"Game"
	bad_sfx.stream = _make_puff()
	bad_sfx.bus = &"Game"
