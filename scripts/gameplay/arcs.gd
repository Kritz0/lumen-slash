class_name Arcs
extends Node3D

## The curved guides from one block to another. They bend toward the blade that follows them.

var next_index := 0  # of the chart's arcs, the next one to appear
var live: Array[Dictionary] = []

@onready var game: Game = Game.instance


func clear() -> void:
	for a in live:
		if a["node"]:
			(a["node"] as Node).queue_free()
	live.clear()


# creates the arcs that start closer than the limit (a distance along the track)
func spawn_due(limit: float) -> void:
	while next_index < game.chart.arcs.size() and game.timing.dist_at(float(game.chart.arcs[next_index]["t0"])) <= limit:
		_spawn(game.chart.arcs[next_index])
		next_index += 1

func _spawn(a: Dictionary) -> void:
	var h: Dictionary = a["h"]
	var t: Dictionary = a["t"]
	var p0 := game.timing.grid_pos(float(h["x"]), float(h["y"]))
	var p3 := game.timing.grid_pos(float(t["x"]), float(t["y"]))
	a["yaw"] = game.timing.yaw_at(float(a["t0"]))
	a["shift"] = -Const.SPAWN_DIST
	var p1 := p0 + game.timing.cut_dir(h) * float(a["hm"]) * 1.1
	var p2 := p3 - game.timing.cut_dir(t) * float(a["tm"]) * 1.1
	var anchor := int(a.get("mode", 0))  # 1 / 2: the arc loops round one side
	if anchor != 0:
		var side := game.timing.cut_dir(h).orthogonal() * (0.9 if anchor == 1 else -0.9)
		p1 += side
		p2 += side
	var im := ImmediateMesh.new()
	var pts := PackedVector3Array()  # curve in node space: drawing, bending and touch test
	var segs := clampi(int((float(a["t1"]) - float(a["t0"])) * game.timing.NJS / 0.12), 40, 200)
	for i in segs + 1:
		var f := float(i) / float(segs)
		var q := p0 * pow(1 - f, 3) + p1 * 3.0 * f * pow(1 - f, 2) + p2 * 3.0 * f * f * (1 - f) + p3 * pow(f, 3)
		pts.append(Vector3(q.x, q.y, -game.timing.dist_at(lerpf(float(a["t0"]), float(a["t1"]), f))))
	a["pts"] = pts
	a["alpha"] = _fade(pts)
	a["im"] = im
	a["bent"] = false
	a["tint"] = Palette.COLORS[clampi(int(h["c"]), 0, 1)] if h.get("col") == null else h["col"]
	_draw(im, pts, a["tint"], a["alpha"])
	var mi := MeshInstance3D.new()
	mi.mesh = im
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(1, 1, 1, Const.ARC_ALPHA)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = mat
	add_child(mi)
	a["node"] = mi
	live.append(a)


# opacity along an arc: nothing at the cubes, rising after the head and falling before the tail
func _fade(pts: PackedVector3Array) -> PackedFloat32Array:
	var run := PackedFloat32Array([0.0])
	for i in range(1, pts.size()):
		run.append(run[i - 1] + pts[i].distance_to(pts[i - 1]))
	var total := run[run.size() - 1]
	var gap := minf(0.3, total * 0.12)
	var ramp := maxf(minf(1.6, total * 0.45), gap + 0.01)
	var out := PackedFloat32Array()
	for d in run:
		out.append(smoothstep(gap, ramp, d) * smoothstep(gap, ramp, total - d))
	return out


func _draw(im: ImmediateMesh, pts: PackedVector3Array, col: Color, alpha: PackedFloat32Array) -> void:
	im.clear_surfaces()
	for off in [Vector3(0.022, 0, 0), Vector3(0, 0.022, 0)]:
		im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for i in pts.size():
			var c := Color(col, alpha[i])
			im.surface_set_color(c)
			im.surface_add_vertex(pts[i] + off)
			im.surface_set_color(c)
			im.surface_add_vertex(pts[i] - off)
		im.surface_end()


func _bend(a: Dictionary, shift_z: float) -> void:
	# Pull the part of an arc that is near the saber of its colour a little towards the blade.
	const RADIUS := 0.45
	var color := clampi(int(a["h"]["c"]), 0, 1)
	var pts: PackedVector3Array = a["pts"]
	var out := pts.duplicate()
	var bent := false
	for c in 2:
		if (Settings.mode != 2 and c != color) or not game.player.sabers[c].visible:
			continue
		var base := game.timing.lane_from_world(game.player.blade_base(c), float(a.get("yaw", 0.0)))
		var tip := game.timing.lane_from_world(game.player.blade_tip(c), float(a.get("yaw", 0.0)))
		for i in pts.size():
			var w := Vector3(out[i].x, out[i].y, out[i].z + shift_z)
			if w.z < -2.0 or w.z > 1.6:
				continue
			var cp := Geometry3D.get_closest_point_to_segment(w, base, tip)
			var d := cp.distance_to(w)
			if d >= RADIUS:
				continue
			var k := 0.22 * (1.0 - d / RADIUS)
			out[i] = Vector3(out[i].x + (cp.x - w.x) * k, out[i].y + (cp.y - w.y) * k, out[i].z)
			bent = true
	if bent or bool(a["bent"]):
		_draw(a["im"], out, a["tint"], a["alpha"])
		a["bent"] = bent


func update() -> void:
	for i in range(live.size() - 1, -1, -1):
		var a := live[i]
		var node: Node3D = a["node"]
		var yaw := float(a.get("yaw", 0.0))
		if a.get("lost", false):
			a["fade"] = float(a.get("fade", 1.0)) - get_process_delta_time() / 1.5
			var look := (node as MeshInstance3D).material_override as StandardMaterial3D
			look.albedo_color.a = Const.ARC_ALPHA * maxf(float(a["fade"]), 0.0)
			if float(a["fade"]) <= 0.0:
				node.queue_free()
				live.remove_at(i)
				continue
		a["shift"] = game.timing.dist_at(game.song_t)
		if a.get("mod") == null or a.get("lost", false):
			node.position = game.timing.world_from_lane(Vector3(0, 0, game.timing.dist_at(game.song_t)), yaw)
			node.rotation.y = yaw
		else:
			var st := game.motion.mod_state(a["mod"], Vector3(0, 0, game.timing.dist_at(game.song_t)), yaw, float(a["t0"]) - game.song_t)
			node.transform = Transform3D(st["basis"], st["pos"])
			((node as MeshInstance3D).material_override as StandardMaterial3D).albedo_color.a = Const.ARC_ALPHA * float(st["shown"])
		if float(a["t1"]) < game.song_t - 0.3:
			node.queue_free()
			live.remove_at(i)
		elif float(a["t0"]) - game.song_t < 0.25 and not a.get("lost", false):
			_bend(a, float(a["shift"]))
