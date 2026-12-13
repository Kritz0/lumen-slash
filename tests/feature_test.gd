extends SceneTree
## Entry point for --script: the checks are loaded after the autoloads exist.


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	var script := load("res://tests/feature_checks.gd") as GDScript
	if script == null or not script.can_instantiate():  # a broken script must end the run, not hang it
		printerr("res://tests/feature_checks.gd does not load")
		quit(1)
		return
	root.add_child(script.new())
