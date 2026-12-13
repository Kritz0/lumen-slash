class_name OptionsPanel
extends PanelContainer

## Left of the main menu: the options.

@onready var game: Game = Game.instance
@onready var vol_value: Label = %MusicValue
@onready var mode_button: Button = %AnyColor
@onready var nofail_button: Button = %NoFail
@onready var bombfail_button: Button = %BombFail
@onready var deco_button: Button = %Decor
@onready var beta_button: Button = %Beta
@onready var option_labels := {"effects": %EffectsValue, "vibration": %VibrationValue, "lights": %LightsValue,
	"offset": %OffsetValue, "speed": %SpeedValue}



func _cycle_mode() -> void:
	Settings.mode = 0 if Settings.mode == 2 else 2
	game.apply_settings()
	Settings.save_settings()


func _ready() -> void:
	_on_slider(%MusicSlider, func(v: float) -> void: Settings.music_vol = v)
	_on_slider(%EffectsSlider, func(v: float) -> void:
		Settings.sfx_vol = v
		Settings.sfx_on = v > 0.0)
	_on_slider(%VibrationSlider, func(v: float) -> void: Settings.vib_vol = v)
	_on_slider(%LightsSlider, func(v: float) -> void: Settings.light_user = v)
	_on_slider(%OffsetSlider, func(v: float) -> void: Settings.audio_offset = v)
	_on_slider(%SpeedSlider, func(v: float) -> void: Settings.practice = v)
	mode_button.pressed.connect(func() -> void: _cycle_mode())
	nofail_button.pressed.connect(func() -> void:
		Settings.no_fail = not Settings.no_fail
		_changed())
	bombfail_button.pressed.connect(func() -> void:
		Settings.bomb_fail = not Settings.bomb_fail
		_changed())
	deco_button.pressed.connect(func() -> void:
		Settings.deco_on = not Settings.deco_on
		_changed())
	beta_button.pressed.connect(func() -> void: _toggle_beta())
	%Quit.pressed.connect(func() -> void: Dashboard.quit_game())


func _toggle_beta() -> void:
	var update := %Update
	if update.state == update.DOWNLOADING:
		return
	Settings.beta = not Settings.beta
	Settings.save_settings()
	_show_beta()
	update.check()

# the texts next to the sliders and on the switches
func show_values() -> void:
	vol_value.text = "%d%%" % int(Settings.music_vol * 100.0)
	mode_button.text = "Any color: %s" % ("on" if Settings.mode == 2 else "off")
	nofail_button.text = "No fail: %s" % ("on" if Settings.no_fail else "off")
	bombfail_button.text = "Bomb ends song: %s" % ("on" if Settings.bomb_fail else "off")
	deco_button.text = "Decor & particles: %s" % ("on" if Settings.deco_on else "off")
	option_labels["lights"].text = "%d%%" % roundi(Settings.light_user * 100.0)
	option_labels["effects"].text = "%d%%" % roundi(Settings.sfx_vol * 100.0)
	option_labels["vibration"].text = "%d%%" % roundi(Settings.vib_vol * 100.0)
	option_labels["speed"].text = "%d%%" % roundi(Settings.practice * 100.0)
	option_labels["offset"].text = "%+d ms" % roundi(Settings.audio_offset)


func _show_beta() -> void:
	beta_button.text = "Beta version: %s" % ("on" if Settings.beta else "off")


func _on_slider(slider: HSlider, store: Callable) -> void:
	slider.value_changed.connect(func(v: float) -> void:
		store.call(v)
		_changed())


func _changed() -> void:
	game.apply_settings()
	Settings.save_settings()


# puts the saved values on the sliders without saving them again
func load_values() -> void:
	%MusicSlider.set_value_no_signal(Settings.music_vol)
	%EffectsSlider.set_value_no_signal(Settings.sfx_vol)
	%VibrationSlider.set_value_no_signal(Settings.vib_vol)
	%LightsSlider.set_value_no_signal(Settings.light_user)
	%OffsetSlider.set_value_no_signal(Settings.audio_offset)
	%SpeedSlider.set_value_no_signal(Settings.practice)
	_show_beta()
