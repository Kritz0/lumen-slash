@tool
extends Node3D
## One saber. The two materials take the colour of the hand, so each saber has its own.

@export var blade_material: StandardMaterial3D:
	set(value):
		blade_material = value
		_paint()
@export var guard_material: StandardMaterial3D:
	set(value):
		guard_material = value
		_paint()


func _ready() -> void:
	_paint()


func _paint() -> void:
	if is_node_ready():
		$Blade.material_override = blade_material
		$Guard.material_override = guard_material
