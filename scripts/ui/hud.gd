class_name Hud
extends Node3D

## What is shown while playing: score and combo beside the track, energy bar, countdown.

@onready var game: Game = Game.instance
@onready var combo_label: Label3D = $Combo
@onready var score_label: Label3D = $Score
@onready var vr_energy: MeshInstance3D = $Energy
@onready var count_label: Label3D = $Countdown

# the flat parts are drawn on the menu screen
var flash: ColorRect:
	get: return game.menu.get_node("Flash")
var hud: Label:
	get: return game.menu.get_node("Accuracy")
var energy_bar: ColorRect:
	get: return game.menu.get_node("EnergyBar")
var energy_back: ColorRect:
	get: return game.menu.get_node("EnergyBack")



func _update_hud() -> void:
	var total := game.tally.hits + game.tally.misses
	var acc := 100.0 * float(game.tally.hits) / maxf(float(total), 1.0)
	var mult := game.tally._multiplier(game.tally.combo)
	combo_label.text = "COMBO\n%d" % game.tally.combo
	score_label.text = "%s\n%d\nx%d  %s" % [game.diff_name, game.tally.score, mult, game.tally._rank_for(game.tally.score)]
	hud.text = "%.0f%%" % acc
	var e := clampf(game.tally.energy, 0.0, 1.0)
	vr_energy.scale.x = maxf(e, 0.001) * 3.0
	(vr_energy.material_override as StandardMaterial3D).emission = Color(1, 0.3, 0.3) if e < 0.3 else Color(0.4, 1.0, 0.5)
	energy_bar.size.x = 400.0 * e
	energy_bar.color = Color(1, 0.3, 0.3, 0.9) if e < 0.3 else Color(0.4, 1, 0.5, 0.9)
	energy_back.position.x = (get_viewport().get_visible_rect().size.x - 400.0) * 0.5
	energy_bar.position.x = energy_back.position.x

