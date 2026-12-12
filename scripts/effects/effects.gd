class_name Effects
extends Node3D

## Short effects: cut halves, sparks, bomb blast, score numbers. Scenes in scenes/effects.

const CUT_SPARKS := preload("res://scenes/effects/cut_sparks.tscn")
const BAD_CUT := preload("res://scenes/effects/bad_cut.tscn")
const BOMB_SPARKS := preload("res://scenes/effects/bomb_sparks.tscn")
const BOMB_GLOW := preload("res://scenes/effects/bomb_glow.tscn")
const SCORE_POPUP := preload("res://scenes/effects/score_popup.tscn")

@onready var game: Game = Game.instance

var debris: Array[Dictionary] = []


func _spawn_slice(pos: Vector3, c: int, swing: Vector2, scale_mul: float = 1.0) -> void:
	var ang := atan2(swing.y, swing.x)
	for s in [-1.0, 1.0]:
		var piece := Node3D.new()
		piece.position = pos
		piece.rotation.z = ang
		var mi := MeshInstance3D.new()
		mi.mesh = game.playfield.cube_mesh
		mi.material_override = game.playfield.mats[clampi(c, 0, 1)]
		mi.scale = Vector3(1.0, 0.5, 1.0) * scale_mul
		mi.position = Vector3(0, 0.125 * s * scale_mul, 0)
		piece.add_child(mi)
		var face := MeshInstance3D.new()
		var fb := BoxMesh.new()
		fb.size = Vector3(0.47, 0.012, 0.47) * scale_mul
		face.mesh = fb
		face.material_override = Materials.emissive(Palette.COLORS[clampi(c, 0, 1)].lerp(Color.WHITE, 0.35), 2.0)
		face.position = Vector3(0, -0.008 * s, 0)  # just off the cut, not inside it
		piece.add_child(face)
		add_child(piece)
		var side := Vector3(-swing.y, swing.x, 0.0) * float(s)
		debris.append({"node": piece, "vel": side * 1.3 + Vector3(swing.x * 0.8, swing.y * 0.8, -3.0),
			"spin": Vector3(randf_range(-4, 4), randf_range(-4, 4), s * 3.0), "life": 0.55})
	var slash := MeshInstance3D.new()
	var sb := BoxMesh.new()
	sb.size = Vector3(1.6 * scale_mul, 0.014, 0.008)
	slash.mesh = sb
	slash.material_override = Materials.emissive(Palette.COLORS[clampi(c, 0, 1)].lerp(Color.WHITE, 0.45), 3.0)
	slash.position = pos
	slash.rotation.z = ang
	add_child(slash)
	var fade := slash.create_tween()
	fade.tween_property(slash, "scale", Vector3(1.5, 0.0, 1.0), 0.16)
	fade.tween_callback(slash.queue_free)
	var p := CUT_SPARKS.instantiate() as CPUParticles3D
	p.position = pos
	p.direction = Vector3(swing.x, swing.y, 0.3)
	p.material_override = Materials.emissive(Color(1.0, 0.85, 0.7).lerp(Palette.COLORS[clampi(c, 0, 1)], 0.35), 5.0)
	add_child(p)
	p.emitting = true
	get_tree().create_timer(0.8).timeout.connect(p.queue_free)


func _update_debris(delta: float) -> void:
	for i in range(debris.size() - 1, -1, -1):
		var d := debris[i]
		var node: Node3D = d["node"]
		var vel: Vector3 = d["vel"]
		vel.y -= 5.0 * delta
		d["vel"] = vel
		node.position += vel * delta
		node.rotation += (d["spin"] as Vector3) * delta
		d["life"] = float(d["life"]) - delta
		node.scale = Vector3.ONE * 0.8 * clampf(float(d["life"]) / 0.3, 0.0, 1.0)
		if float(d["life"]) <= 0.0:
			node.queue_free()
			debris.remove_at(i)


# what is left of a bomb: a short orange glow and flying sparks
func _spawn_blast(pos: Vector3) -> void:
	var glow := BOMB_GLOW.instantiate() as MeshInstance3D
	var look := glow.material_override.duplicate() as StandardMaterial3D
	glow.material_override = look
	glow.position = pos
	add_child(glow)
	var fade := create_tween().set_parallel(true)
	fade.tween_property(glow, "scale", Vector3.ONE * 3.0, 0.22)
	fade.tween_property(look, "albedo_color:a", 0.0, 0.22)
	fade.chain().tween_callback(glow.queue_free)
	var sparks := BOMB_SPARKS.instantiate() as CPUParticles3D
	sparks.position = pos
	add_child(sparks)
	sparks.emitting = true
	get_tree().create_timer(0.8).timeout.connect(sparks.queue_free)


func _spawn_bad_cut(pos: Vector3) -> void:
	var p := BAD_CUT.instantiate() as CPUParticles3D
	p.position = pos
	add_child(p)
	p.emitting = true
	get_tree().create_timer(0.7).timeout.connect(p.queue_free)


func _popup(pos: Vector3, text: String, col: Color) -> void:
	var l := SCORE_POPUP.instantiate() as Label3D
	l.text = text
	l.modulate = col.lerp(Color.WHITE, 0.5)
	l.position = Vector3(pos.x, pos.y + 0.2, minf(pos.z, 0.4))
	add_child(l)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y + 0.6, 0.6)
	tw.tween_property(l, "modulate:a", 0.0, 0.6)
	tw.chain().tween_callback(l.queue_free)
