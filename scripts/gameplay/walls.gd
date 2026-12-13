class_name Walls
extends Node3D

## The walls flying toward the player. Standing inside one costs energy.

const SHADER := preload("res://shaders/wall.gdshader")

var next_index := 0  # of the chart's walls, the next one to appear
var live: Array[Dictionary] = []
var inside := false  # the player's head is in a wall

@onready var game: Game = Game.instance


func clear() -> void:
	for w in live:
		if w["node"]:
			(w["node"] as Node).queue_free()
	live.clear()


# creates the walls that are closer than the limit (a distance along the track)
func spawn_due(limit: float) -> void:
	while next_index < game.chart.walls.size() and game.timing.dist_at(float(game.chart.walls[next_index]["t"])) <= limit:
		_spawn(game.chart.walls[next_index])
		next_index += 1

func _wall_material(tint: Color, size: Vector3) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("tint", Color(tint.r, tint.g, tint.b))
	m.set_shader_parameter("half_size", size * 0.5)
	return m


func _spawn(w: Dictionary) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	var length := maxf(game.timing.dist_at(float(w["t"]) + float(w["dur"])) - game.timing.dist_at(float(w["t"])), 0.1)
	var mod: Variant = w.get("mod")
	if mod != null and (mod as Dictionary).has("length"):
		length = maxf(float(mod["length"]) * Const.SPACING, 0.1)
	var width := float(w["w"]) * Const.SPACING
	var height := float(w["h"]) * Const.SPACING
	bm.size = Vector3(width, height, length)
	mi.mesh = bm
	var tint: Color = Palette.wall_color if w.get("col") == null else w["col"]
	mi.material_override = _wall_material(tint, bm.size)
	w["yaw"] = game.timing.yaw_at(float(w["t"]))
	var x0 := (float(w["x"]) - 1.5) * Const.SPACING - Const.SPACING * 0.5
	var y0 := Const.BASE_Y + game.timing.grid_shift + float(w["y"]) * Const.SPACING - Const.SPACING * 0.5
	w["cx"] = x0 + width * 0.5
	w["cy"] = y0 + height * 0.5
	w["len"] = length
	w["half_w"] = width * 0.5
	w["half_h"] = height * 0.5
	# hologram-style edge lines
	var edges := ImmediateMesh.new()
	edges.surface_begin(Mesh.PRIMITIVE_LINES)
	var hx := width * 0.5
	var hy := height * 0.5
	var hz := length * 0.5
	var corners: Array[Vector3] = []
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				corners.append(Vector3(hx * sx, hy * sy, hz * sz))
	for i in 8:
		for j in range(i + 1, 8):
			var diff := (corners[i] - corners[j]).abs()
			var changed := int(diff.x > 0.001) + int(diff.y > 0.001) + int(diff.z > 0.001)
			if changed == 1:
				edges.surface_add_vertex(corners[i])
				edges.surface_add_vertex(corners[j])
	edges.surface_end()
	var emi := MeshInstance3D.new()
	emi.mesh = edges
	var em := StandardMaterial3D.new()
	em.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	em.albedo_color = tint.lerp(Color.WHITE, 0.15)
	emi.material_override = em
	mi.add_child(emi)
	w["edges"] = emi
	add_child(mi)
	w["node"] = mi
	live.append(w)


func update(delta: float) -> void:
	inside = false
	for i in range(live.size() - 1, -1, -1):
		var w := live[i]
		var node: Node3D = w["node"]
		var front := game.timing.dist_at(game.song_t) - game.timing.dist_at(float(w["t"]))
		var length: float = w["len"]
		var yaw := float(w.get("yaw", 0.0))
		var mod: Variant = w.get("mod")
		if mod != null:
			var st := game.motion.mod_state(mod, Vector3(float(w["cx"]), float(w["cy"]), front - length * 0.5), yaw, float(w["t"]) - game.song_t)
			node.transform = Transform3D((st["basis"] as Basis) * Basis.from_scale(st["size"]), st["pos"])
			node.visible = st["visible"]
			(node as MeshInstance3D).set_instance_shader_parameter("shown", st["shown"])
			(w["edges"] as MeshInstance3D).visible = st["shown"] > 0.5
			if game.song_t > float(w["t"]) + float(w["dur"]) + maxf(float(st["half"]), 4.0 / game.timing.NJS):
				node.queue_free()
				live.remove_at(i)
				continue
			if game.chart.is_inert(w) or not st["solid"] or st["shown"] <= 0.01:
				continue
			var eye := game.player.cam.global_position
			var at: Vector3 = node.transform.affine_inverse() * eye
			if absf(at.x) < float(w["half_w"]) and absf(at.y) < float(w["half_h"]) and absf(at.z) < length * 0.5:
				inside = true
				game.tally.energy -= 0.6 * delta
				game.tally.combo = 0
				game.hud_view.flash.color = Color(1, 0, 0, 0.18)
			continue
		# (only here: moving a mod wall part by part would take its huge or flat basis apart)
		node.position = game.timing.world_from_lane(Vector3(float(w["cx"]), float(w["cy"]), front - length * 0.5), yaw)
		node.rotation.y = yaw
		if front - length > 4.0:
			node.queue_free()
			live.remove_at(i)
			continue
		if front >= -0.2 and front - length <= 0.2:
			if yaw != 0.0:
				var hl := game.timing.lane_from_world(game.player.cam.global_position, yaw)
				game.player.head = Vector2(hl.x, hl.y)
			if absf(game.player.head.x - float(w["cx"])) < float(w["half_w"]) + 0.15 and absf(game.player.head.y - float(w["cy"])) < float(w["half_h"]):
				inside = true
				game.tally.energy -= 0.6 * delta
				game.tally.combo = 0
				game.hud_view.flash.color = Color(1, 0, 0, 0.18)
