class_name Hud
extends Node3D

## What is shown while playing (scenes/ui/hud.tscn): combo and score on the left, multiplier in its
## ring on the right, the energy bar below. It follows the head, a little behind, so it rests calmly
## in view. Points of a cut block fade into the score from below.

const FOLLOW := 9.0  # how quickly it catches up with the head
const GAIN_TIME := 0.55
const MULTIPLIER_STEPS: Array[int] = [0, 2, 6, 14]  # combo at which the multiplier rises

@onready var game: Game = Game.instance
@onready var view: Node3D = $View
@onready var combo_label: Label3D = $View/Left/Combo
@onready var score_label: Label3D = $View/Left/Score
@onready var gains: Node3D = $View/Left/Gains
@onready var multiplier_label: Label3D = $View/Multiplier/Value
@onready var ring_mat: ShaderMaterial = $View/Multiplier/Ring.material_override
@onready var energy_fill: MeshInstance3D = $View/Energy/Fill
@onready var energy_mat: StandardMaterial3D = $View/Energy/Fill.material_override
@onready var energy_width: float = ($View/Energy/Back.mesh as QuadMesh).size.x
@onready var count_label: Label3D = $Countdown

# the red hit flash is drawn on the menu screen
var flash: ColorRect:
	get: return game.menu.get_node("Flash")


func set_shown(on: bool) -> void:
	if on and not view.visible:
		_follow(1.0)  # no swinging in from where the head was last time
	view.visible = on
	if not on:
		for gain in gains.get_children():
			gain.queue_free()


# counts down the seconds before a paused song goes on
func show_countdown(seconds_left: float) -> void:
	count_label.visible = seconds_left > 0.0
	count_label.text = str(ceili(seconds_left))


func hide_countdown() -> void:
	count_label.visible = false


# the points of a block: rise into the score and are gone
func add_points(points: int) -> void:
	if not view.visible:
		return
	var label: Label3D = $GainTemplate.duplicate()
	label.text = "+%d" % points
	label.position = Vector3(0.0, -0.055 * mini(gains.get_child_count(), 3), 0.0)
	label.visible = true
	gains.add_child(label)
	var tween := label.create_tween().set_parallel(true)
	tween.tween_property(label, "position:y", 0.11, GAIN_TIME).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(label, "modulate:a", 0.0, GAIN_TIME).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
	tween.chain().tween_callback(label.queue_free)


func update_hud() -> void:
	combo_label.text = str(game.tally.combo)
	score_label.text = _grouped(game.tally.score)
	multiplier_label.text = "x%d" % game.tally.multiplier(game.tally.combo)
	ring_mat.set_shader_parameter("progress", _multiplier_progress(game.tally.combo))
	var e := clampf(game.tally.energy, 0.0, 1.0)
	energy_fill.scale.x = maxf(e, 0.001)
	energy_fill.position.x = (e - 1.0) * energy_width * 0.5  # grows from the left
	energy_mat.albedo_color = Color(1.0, 0.3, 0.3, 0.75) if e < 0.3 else Color(0.9, 0.95, 1.0, 0.65)


func _multiplier_progress(combo: int) -> float:
	for i in range(1, MULTIPLIER_STEPS.size()):
		if combo < MULTIPLIER_STEPS[i]:
			return float(combo - MULTIPLIER_STEPS[i - 1]) / float(MULTIPLIER_STEPS[i] - MULTIPLIER_STEPS[i - 1])
	return 1.0


# 1234567 -> 1 234 567
func _grouped(number: int) -> String:
	var text := str(number)
	for at in range(text.length() - 3, 0, -3):
		text = text.insert(at, " ")
	return text


# turns towards where the head looks (without tilting along); `weight` 1 jumps there
func _follow(weight: float) -> void:
	var head := game.player.cam.global_transform
	var look := -head.basis.z
	var target := Basis.from_euler(Vector3(asin(clampf(look.y, -0.95, 0.95)), atan2(-look.x, -look.z), 0.0))
	view.global_basis = view.global_basis.orthonormalized().slerp(target, weight)
	view.global_position = head.origin


func _process(delta: float) -> void:
	if view.visible:
		_follow(1.0 - exp(-FOLLOW * delta))
