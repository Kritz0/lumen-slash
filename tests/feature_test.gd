extends SceneTree
## Entry point for --script: the checks are loaded after the autoloads exist.


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	root.add_child((load("res://tests/feature_checks.gd") as GDScript).new())
