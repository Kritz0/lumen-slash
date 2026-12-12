class_name ScoreKeeper
extends Node

## Score, combo, energy and the points that are still being counted.

@onready var game: Game = Game.instance

var pending: Array[Dictionary] = []
var score := 0
var combo := 0
var max_combo := 0
var hits := 0
var misses := 0
var scorable := 0
var energy := 0.5
var failed := false
var bombed := false  # a bomb was cut in this run


func _multiplier(cmb: int) -> int:
	return 1 if cmb < 2 else (2 if cmb < 6 else (4 if cmb < 14 else 8))


func _update_pending(delta: float) -> void:
	for i in range(pending.size() - 1, -1, -1):
		var p := pending[i]
		p["age"] = float(p["age"]) + delta
		var c := int(p["saber"])
		if c >= 0:
			p["post_path"] = float(p["post_path"]) + game.player.tip_prev[c].distance_to(game.player.tip_prev[c] - game.player.tip_vel[c] * delta)
		if float(p["age"]) >= 0.2:
			var post := clampf(float(p["post_path"]) / 0.9, 0.0, 1.0) * 30.0
			if bool(p["autoplay_post"]):
				post = 30.0
			var total := int(float(p["pre"]) + post + float(p["acc"]))
			if int(p["kind"]) == Const.Kind.LINK:
				total = 20
			score += total * int(p["mult"])
			game.effects._popup(p["pos"], str(total), Palette.COLORS[clampi(int(p["color"]), 0, 1)])
			pending.remove_at(i)


func _rank_for(s: int) -> String:
	var p := 100.0 * float(s) / maxf(float(scorable), 1.0)
	if p >= 90.0:
		return "SS"
	if p >= 80.0:
		return "S"
	if p >= 65.0:
		return "A"
	if p >= 50.0:
		return "B"
	if p >= 35.0:
		return "C"
	if p >= 20.0:
		return "D"
	return "E"

