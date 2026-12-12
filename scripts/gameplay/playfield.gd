class_name Playfield
extends Node3D

## The objects flying toward the player: spawning, moving, cutting, missing.
## The look of a block, bomb or chain link is in scenes/notes, its colours in assets/materials.

@export var note_scene: PackedScene
@export var dot_note_scene: PackedScene
@export var bomb_scene: PackedScene
@export var chain_link_scene: PackedScene
@export var mats: Array[ShaderMaterial] = []  # left, right
@export var bomb_mat: StandardMaterial3D
@export var cube_mesh: Mesh

@onready var game: Game = Game.instance

var glass_shader: Shader = preload("res://shaders/glass.gdshader")
var wall_shader: Shader = preload("res://shaders/wall.gdshader")

var next_note := 0
var next_wall := 0
var next_arc := 0
var live_notes: Array[Dictionary] = []
var live_walls: Array[Dictionary] = []
var live_arcs: Array[Dictionary] = []
var grey_mat: StandardMaterial3D
var in_wall := false


func _glass(col: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = glass_shader
	m.set_shader_parameter("tint", col)
	return m


func _clear_live() -> void:
	for n in live_notes:
		if n["node"]:
			(n["node"] as Node).queue_free()
	for w in live_walls:
		if w["node"]:
			(w["node"] as Node).queue_free()
	for a in live_arcs:
		if a["node"]:
			(a["node"] as Node).queue_free()
	for d in game.effects.debris:
		(d["node"] as Node).queue_free()
	live_notes.clear()
	live_walls.clear()
	live_arcs.clear()
	game.tally.pending.clear()
	game.effects.debris.clear()
var custom_mats: Dictionary = {}


# notes may carry their own colour (mod data)
func _note_mat(n: Dictionary) -> Material:
	var c := clampi(int(n["c"]), 0, 1)
	var col: Variant = n.get("col")
	if col == null:
		return mats[c]
	var key := "%d %s" % [c, (col as Color).to_html()]
	if not custom_mats.has(key):
		custom_mats[key] = _glass(col)
	return custom_mats[key]


func _wall_material(tint: Color, size: Vector3) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = wall_shader
	m.set_shader_parameter("tint", Color(tint.r, tint.g, tint.b))
	m.set_shader_parameter("half_size", size * 0.5)
	return m


func _spawn_wall(w: Dictionary) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	var length := maxf(game.timing._dist(float(w["t"]) + float(w["dur"])) - game.timing._dist(float(w["t"])), 0.1)
	var mod: Variant = w.get("mod")
	if mod != null and (mod as Dictionary).has("length"):
		length = maxf(float(mod["length"]) * Const.SPACING, 0.1)
	var width := float(w["w"]) * Const.SPACING
	var height := float(w["h"]) * Const.SPACING
	bm.size = Vector3(width, height, length)
	mi.mesh = bm
	var tint: Color = Palette.wall_color if w.get("col") == null else w["col"]
	mi.material_override = _wall_material(tint, bm.size)
	w["yaw"] = game.timing._yaw_at(float(w["t"]))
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
	live_walls.append(w)


func _spawn_arc(a: Dictionary) -> void:
	var h: Dictionary = a["h"]
	var t: Dictionary = a["t"]
	var p0 := game.timing._grid_pos(float(h["x"]), float(h["y"]))
	var p3 := game.timing._grid_pos(float(t["x"]), float(t["y"]))
	a["yaw"] = game.timing._yaw_at(float(a["t0"]))
	a["shift"] = -Const.SPAWN_DIST
	var p1 := p0 + game.timing._dir(h) * float(a["hm"]) * 1.1
	var p2 := p3 - game.timing._dir(t) * float(a["tm"]) * 1.1
	var anchor := int(a.get("mode", 0))  # 1 / 2: the arc loops round one side
	if anchor != 0:
		var side := game.timing._dir(h).orthogonal() * (0.9 if anchor == 1 else -0.9)
		p1 += side
		p2 += side
	var im := ImmediateMesh.new()
	var pts := PackedVector3Array()  # curve in node space: drawing, bending and touch test
	var segs := clampi(int((float(a["t1"]) - float(a["t0"])) * game.timing.NJS / 0.12), 40, 200)
	for i in segs + 1:
		var f := float(i) / float(segs)
		var q := p0 * pow(1 - f, 3) + p1 * 3.0 * f * pow(1 - f, 2) + p2 * 3.0 * f * f * (1 - f) + p3 * pow(f, 3)
		pts.append(Vector3(q.x, q.y, -game.timing._dist(lerpf(float(a["t0"]), float(a["t1"]), f))))
	a["pts"] = pts
	a["alpha"] = _arc_fade(pts)
	a["im"] = im
	a["bent"] = false
	a["tint"] = Palette.COLORS[clampi(int(h["c"]), 0, 1)] if h.get("col") == null else h["col"]
	_draw_arc(im, pts, a["tint"], a["alpha"])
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
	live_arcs.append(a)


# opacity along an arc: nothing at the cubes, rising after the head and falling before the tail
func _arc_fade(pts: PackedVector3Array) -> PackedFloat32Array:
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


func _draw_arc(im: ImmediateMesh, pts: PackedVector3Array, col: Color, alpha: PackedFloat32Array) -> void:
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


func _bend_arc(a: Dictionary, shift_z: float) -> void:
	# Pull the part of an arc that is near the saber of its colour a little towards the blade.
	const RADIUS := 0.45
	var color := clampi(int(a["h"]["c"]), 0, 1)
	var pts: PackedVector3Array = a["pts"]
	var out := pts.duplicate()
	var bent := false
	for c in 2:
		if (Settings.mode != 2 and c != color) or not game.player.sabers[c].visible:
			continue
		var base := game.timing._loc(game.player._base(c), float(a.get("yaw", 0.0)))
		var tip := game.timing._loc(game.player._tip(c), float(a.get("yaw", 0.0)))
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
		_draw_arc(a["im"], out, a["tint"], a["alpha"])
		a["bent"] = bent


func _next_live_note() -> Dictionary:
	for n in live_notes:
		if int(n["kind"]) != Const.Kind.BOMB:
			return n
	return {}


func _spawn_due() -> void:
	var limit := game.timing._dist(game.song_t) + Const.SPAWN_DIST  # everything closer than this exists
	while next_note < game.chart.notes.size() and game.timing._dist(float(game.chart.notes[next_note]["t"])) <= limit:
		_spawn_note(game.chart.notes[next_note])
		next_note += 1
	while next_wall < game.chart.walls.size() and game.timing._dist(float(game.chart.walls[next_wall]["t"])) <= limit:
		_spawn_wall(game.chart.walls[next_wall])
		next_wall += 1
	while next_arc < game.chart.arcs.size() and game.timing._dist(float(game.chart.arcs[next_arc]["t0"])) <= limit:
		_spawn_arc(game.chart.arcs[next_arc])
		next_arc += 1


# ---------------------------------------------------------------- judging

func _update_notes() -> void:
	var jd := game.timing.jump_dist
	if not game.timing.njs_points.is_empty():
		jd = minf(game.timing.jump_dist * maxf(game.timing._njs_now(game.song_t) / game.timing.NJS, 1.0), Const.SPAWN_DIST * 0.9)
	for i in range(live_notes.size() - 1, -1, -1):
		var n := live_notes[i]
		var dt := float(n["t"]) - game.song_t
		var node: Node3D = n["node"]
		var yaw := float(n.get("yaw", 0.0))
		var gp: Vector2 = n["gp"]
		var local := Vector3(gp.x, gp.y, game.timing._dist(game.song_t) - game.timing._dist(float(n["t"])))
		node.position = game.timing._wld(local, yaw)
		var appear := clampf((Const.SPAWN_DIST + local.z) / 6.0, 0.0, 1.0)
		node.scale = Vector3.ONE * float(n["scale"]) * lerpf(0.2, 1.0, appear)
		# the note has turned to its direction once it is jump_dist away
		var p := clampf((Const.SPAWN_DIST + local.z) / (Const.SPAWN_DIST - jd), 0.0, 1.0)
		node.rotation.z = float(n.get("dir_rot", 0.0)) + float(n.get("rot0", 0.0)) * (1.0 - p * p * (3.0 - 2.0 * p))
		var kind := int(n["kind"])
		var mod: Variant = n.get("mod")
		var lifetime_half := Const.HIT_WINDOW
		if mod != null:
			var st := game.motion._mod_state(mod, Vector3(gp.x, gp.y, local.z), yaw, dt)
			var rz := float(n.get("dir_rot", 0.0))
			if not (mod as Dictionary).has("disableNoteLook"):
				rz += float(n.get("rot0", 0.0)) * (1.0 - p * p * (3.0 - 2.0 * p))
			var size: Vector3 = st["size"] * float(n["scale"]) * lerpf(0.2, 1.0, appear)
			node.transform = Transform3D((st["basis"] as Basis) * Basis(Vector3.BACK, rz) * Basis.from_scale(size.max(Vector3.ONE * 0.001)), st["pos"])
			node.visible = st["visible"]
			local = game.timing._loc(node.position, yaw)
			n["roll"] = st["roll"]
			n["solid"] = st["solid"] and not game.chart._inert(n)
			lifetime_half = st["half"]
			var body: MeshInstance3D = n["body"]
			if body.material_override is ShaderMaterial:
				body.set_instance_shader_parameter("shown", st["shown"])
				body.visible = st["shown"] > 0.01
			else:
				body.visible = st["shown"] > 0.5
			(n["mark"] as MeshInstance3D).visible = st["arrow"] > 0.5 and st["shown"] > 0.5
		if n.get("linked", false):
			_cut(n, Vector2(0, -1), 6.0, 1.0, 1.0, 0.0)
			node.queue_free()
			live_notes.remove_at(i)
			continue
		if n.get("lost", false):  # chain link whose first block was not cut
			n["fade"] = float(n.get("fade", 1.0)) - get_process_delta_time() / 0.9
			node.scale *= maxf(float(n["fade"]), 0.0)
			if float(n["fade"]) <= 0.0:
				node.queue_free()
				live_notes.remove_at(i)
			continue
		if n.get("dead", false):  # cut the wrong way: flies on in one piece
			if dt < -0.4:
				node.queue_free()
				live_notes.remove_at(i)
			continue
		if n.has("swiped"):  # chain link the swing through its head has already passed through
			if dt <= 0.02:
				var sw: Array = n["swiped"]
				_cut(n, sw[0], sw[1], 1.0, 1.0, 0.0)
				node.queue_free()
				live_notes.remove_at(i)
				continue
		elif n.has("swipe"):
			_swipe_link(n, yaw)
		if mod != null and not n.get("solid", true):
			if dt < -maxf(lifetime_half, Const.HIT_WINDOW):
				node.queue_free()
				live_notes.remove_at(i)
			continue
		if dt > Const.HIT_WINDOW:
			continue
		# a chain head stays cuttable while its links are still coming: the player swings at the chain as a whole
		var chain: Array = n.get("links", [])
		var last_chance := -Const.HIT_WINDOW
		if kind == Const.Kind.NOTE and not chain.is_empty():
			last_chance = float(n["t"]) - float(chain[-1]["t"]) - Const.HIT_WINDOW
		if dt < last_chance:
			if kind != Const.Kind.BOMB:
				game.telemetry._tele_note(n, "miss", -1)
				_register_miss(node.position)
				_lose_tail(n)
			node.queue_free()
			live_notes.remove_at(i)
			continue
		if game.autoplay:
			if dt <= 0.02 and kind != Const.Kind.BOMB:
				var dv: Vector2 = game.timing._dir(n)
				_cut(n, dv if dv != Vector2.ZERO else Vector2(0, -1), 6.0, 1.0, 1.0, 0.0)
				node.queue_free()
				live_notes.remove_at(i)
			continue
		var center := local
		if not chain.is_empty():
			center.z = minf(center.z, 0.0)  # a late swing counts where the head passed, not behind the player
		var half := float(n["scale"]) * Const.NOTE_SIZE * 0.5 + 0.04
		if not n.has("bd"):
			n["bd"] = [9.0, 9.0]
			n["msp"] = [0.0, 0.0]
			n["off"] = [Vector3.ZERO, Vector3.ZERO]
			n["tp"] = [0.0, 0.0]
		for c in 2:
			if not game.player.sabers[c].visible:
				continue
			var a := game.timing._loc(game.player._base(c), yaw)
			var b := game.timing._loc(game.player._tip(c), yaw)
			var vel: Vector3 = game.player.tip_vel[c].rotated(Vector3.UP, -yaw)
			var cp0 := Geometry3D.get_closest_point_to_segment(center, a, b)
			var dd := cp0.distance_to(center)
			if dd < float(n["bd"][c]):
				n["bd"][c] = dd
				n["off"][c] = cp0 - center
				n["tp"][c] = cp0.distance_to(a) / maxf(a.distance_to(b), 0.001)
			if dd < 0.6:
				n["msp"][c] = maxf(float(n["msp"][c]), Vector2(vel.x, vel.y).length())
			# a more forgiving hit box, but only for the saber of the note's own colour.
			var reach := half + (0.1 if kind != Const.Kind.BOMB and c == int(n["c"]) else 0.0)
			if not _blade_swept(c, center, reach, yaw):
				continue
			var sp := Vector2(vel.x, vel.y).length()
			if kind == Const.Kind.BOMB:
				game.telemetry._tele_note(n, "bomb", c)
				_bomb_hit(node.position, c)
				node.queue_free()
				live_notes.remove_at(i)
				break
			var rules: Dictionary = mod if mod != null else {}
			if sp < (0.1 if rules.get("disableBadCutSpeed", false) else Const.MIN_SWING):
				continue
			var swing := Vector2(vel.x, vel.y).normalized()
			var closest := Geometry3D.get_closest_point_to_segment(center, a, b)
			var dist := closest.distance_to(center)
			var color_ok: bool = (Settings.mode == 2) or (c == int(n["c"])) or bool(rules.get("disableBadCutSaberType", false))
			var dv2: Vector2 = game.timing._dir(n).rotated(float(n.get("roll", 0.0)))
			var dir_ok: bool = (kind == Const.Kind.LINK) or dv2 == Vector2.ZERO or swing.dot(dv2) > Const.CUT_TOLERANCE or bool(rules.get("disableBadCutDirection", false))
			if color_ok and dir_ok:
				if not chain.is_empty() and local.z > center.z:
					node.position = game.timing._wld(center, yaw)  # debris where it was swung, in sight
				game.telemetry._tele_note(n, "hit", c)
				_cut(n, swing, sp, game.player._path_len(c), 0.0, dist)
				game.tally.pending[game.tally.pending.size() - 1]["saber"] = c
				for link in n.get("links", []):  # the links follow: the same swing may run on through them
					link["swipe"] = {"c": c, "plane": center.z, "until": game.song_t + Const.SWIPE_TIME}
					_swipe_link(link, yaw)
				if rules.has("link"):  # linked blocks are cut together
					for other in live_notes:
						var om: Variant = other.get("mod")
						if other != n and om != null and (om as Dictionary).get("link") == rules["link"] and absf(float(other["t"]) - float(n["t"])) < 0.05:
							other["linked"] = true
			elif dt < -Const.HIT_WINDOW:
				continue  # a late chain head is not spoiled by the back swing
			else:
				game.telemetry._tele_note(n, "wrong_color" if not color_ok else "wrong_dir", c)
				_register_miss(node.position)
				game.player._buzz(game.player.xr_ctrl[c], 0.4, 0.12)  # felt only when the blade touched the block
				game.effects._spawn_bad_cut(node.position)
				_lose_tail(n)
				n["dead"] = true
				_grey_out(node)
				break
			node.queue_free()
			live_notes.remove_at(i)
			break


# the blade of saber c somewhere between the last frame and this one touches the box
func _blade_swept(c: int, center: Vector3, reach: float, yaw: float) -> bool:
	var a := game.timing._loc(game.player._base(c), yaw)
	var b := game.timing._loc(game.player._tip(c), yaw)
	for k in 5:
		var f := float(k) / 4.0
		if _segment_hits_box(game.timing._loc(game.player.base_prev[c], yaw).lerp(a, f), game.timing._loc(game.player.seg_tip_prev[c], yaw).lerp(b, f), center, reach):
			return true
	return false


# Chain links arrive up to a few tenths of a second after their head, when a quick swing is long over.
# So the swing that cut the head also counts for every link whose place it runs through.
func _swipe_link(n: Dictionary, yaw: float) -> void:
	var sw: Dictionary = n["swipe"]
	var node: Variant = n.get("node")  # a link cut before its head has no node any more
	if not is_instance_valid(node) or node.is_queued_for_deletion() or n.has("swiped") or n.get("lost", false) or game.song_t > float(sw["until"]):
		return
	var c := int(sw["c"])
	var v: Vector3 = game.player.tip_vel[c].rotated(Vector3.UP, -yaw)
	var flat := Vector2(v.x, v.y)
	if not game.player.sabers[c].visible or flat.length() < Const.MIN_SWING:
		return
	var at := game.timing._loc(node.position, yaw)
	if _blade_swept(c, Vector3(at.x, at.y, float(sw["plane"])), float(n["scale"]) * Const.NOTE_SIZE * 0.5 + 0.14, yaw):
		n["swiped"] = [flat.normalized(), flat.length()]


func _segment_hits_box(a: Vector3, b: Vector3, center: Vector3, half: float) -> bool:
	var lo := center - Vector3.ONE * half
	var hi := center + Vector3.ONE * half
	var d := b - a
	var t0 := 0.0
	var t1 := 1.0
	for axis in 3:
		var da := d[axis]
		var oa := a[axis]
		if absf(da) < 0.00001:
			if oa < lo[axis] or oa > hi[axis]:
				return false
		else:
			var ta := (lo[axis] - oa) / da
			var tb := (hi[axis] - oa) / da
			if ta > tb:
				var tmp := ta
				ta = tb
				tb = tmp
			t0 = maxf(t0, ta)
			t1 = minf(t1, tb)
			if t0 > t1:
				return false
	return true


func _cut(n: Dictionary, swing: Vector2, speed: float, pre_path: float, post_path: float, dist: float) -> void:
	for a in n.get("arcs", []):
		a["head_cut"] = true
	game.tally.hits += 1
	game.tally.combo += 1
	game.tally.max_combo = maxi(game.tally.max_combo, game.tally.combo)
	var kind := int(n["kind"])
	var mult := game.tally._multiplier(game.tally.combo)
	var pre := clampf(pre_path / 1.4, 0.0, 1.0) * 70.0
	var acc := clampf(1.0 - dist / 0.28, 0.0, 1.0) * 15.0
	var node: Node3D = n["node"]
	game.tally.pending.append({"mult": mult, "pre": pre, "acc": acc, "post_path": post_path, "age": 0.0,
		"pos": node.position, "color": int(n["c"]), "kind": kind, "saber": -1, "autoplay_post": game.autoplay})
	game.tally.energy = minf(1.0, game.tally.energy + (0.01 if kind == Const.Kind.LINK else 0.02))
	var quiet: bool = n.get("mod") != null and bool((n["mod"] as Dictionary).get("disableDebris", false))
	if not quiet:
		game.effects._spawn_slice(node.position, int(n["c"]), swing, 1.0 if kind == Const.Kind.NOTE else 0.55)
	var ctrl_i := int(n["c"])
	if ctrl_i < game.player.xr_ctrl.size():
			game.player._buzz(game.player.xr_ctrl[ctrl_i], 0.8, 0.08)
			game.player.touch_t[clampi(ctrl_i, 0, 1)] = 0.09  # let the hit pulse finish before an arc takes over


func _register_miss(at: Vector3) -> void:
	if Settings.sfx_on:
		game.sound.bad_sfx.play()
	game.tally.misses += 1
	game.tally.combo = 0
	game.tally.energy -= 0.1
	game.hud_view.flash.color = Color(1, 0, 0, 0.2)
	create_tween().tween_property(game.hud_view.flash, "color:a", 0.0, 0.25)


func _lose_tail(n: Dictionary) -> void:
	for a in n.get("arcs", []):
		a["lost"] = true
	for link in n.get("links", []):
		link["lost"] = true


func _grey_out(node: Node3D) -> void:
	if grey_mat == null:
		grey_mat = StandardMaterial3D.new()
		grey_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		grey_mat.albedo_color = Color(0.16, 0.16, 0.19)
	for part in node.get_children():
		if part is MeshInstance3D:
			(part as MeshInstance3D).material_override = grey_mat


func _bomb_hit(at: Vector3, hand: int) -> void:
	if Settings.sfx_on:
		game.sound.bad_sfx.play()
	if hand < game.player.xr_ctrl.size():
		game.player._buzz(game.player.xr_ctrl[hand], 1.0, 0.25)
		game.player.touch_t[clampi(hand, 0, 1)] = 0.25
	game.effects._spawn_blast(at)
	game.tally.bombed = true
	game.tally.combo = 0
	game.tally.energy -= 0.15
	game.hud_view.flash.color = Color(1, 0.4, 0, 0.35)
	create_tween().tween_property(game.hud_view.flash, "color:a", 0.0, 0.4)


func _update_walls(delta: float) -> void:
	in_wall = false
	for i in range(live_walls.size() - 1, -1, -1):
		var w := live_walls[i]
		var node: Node3D = w["node"]
		var front := game.timing._dist(game.song_t) - game.timing._dist(float(w["t"]))
		var length: float = w["len"]
		var yaw := float(w.get("yaw", 0.0))
		node.position = game.timing._wld(Vector3(float(w["cx"]), float(w["cy"]), front - length * 0.5), yaw)
		node.rotation.y = yaw
		var mod: Variant = w.get("mod")
		if mod != null:
			var st := game.motion._mod_state(mod, Vector3(float(w["cx"]), float(w["cy"]), front - length * 0.5), yaw, float(w["t"]) - game.song_t)
			node.transform = Transform3D((st["basis"] as Basis) * Basis.from_scale(st["size"]), st["pos"])
			node.visible = st["visible"]
			(node as MeshInstance3D).set_instance_shader_parameter("shown", st["shown"])
			(w["edges"] as MeshInstance3D).visible = st["shown"] > 0.5
			if game.song_t > float(w["t"]) + float(w["dur"]) + maxf(float(st["half"]), 4.0 / game.timing.NJS):
				node.queue_free()
				live_walls.remove_at(i)
				continue
			if game.chart._inert(w) or not st["solid"] or st["shown"] <= 0.01:
				continue
			var eye := game.player.cam.global_position
			var at: Vector3 = node.transform.affine_inverse() * eye
			if absf(at.x) < float(w["half_w"]) and absf(at.y) < float(w["half_h"]) and absf(at.z) < length * 0.5:
				in_wall = true
				game.tally.energy -= 0.6 * delta
				game.tally.combo = 0
				game.hud_view.flash.color = Color(1, 0, 0, 0.18)
			continue
		if front - length > 4.0:
			node.queue_free()
			live_walls.remove_at(i)
			continue
		if front >= -0.2 and front - length <= 0.2:
			if yaw != 0.0:
				var hl := game.timing._loc(game.player.cam.global_position, yaw)
				game.player.head = Vector2(hl.x, hl.y)
			if absf(game.player.head.x - float(w["cx"])) < float(w["half_w"]) + 0.15 and absf(game.player.head.y - float(w["cy"])) < float(w["half_h"]):
				in_wall = true
				game.tally.energy -= 0.6 * delta
				game.tally.combo = 0
				game.hud_view.flash.color = Color(1, 0, 0, 0.18)


func _update_arcs() -> void:
	for i in range(live_arcs.size() - 1, -1, -1):
		var a := live_arcs[i]
		var node: Node3D = a["node"]
		var yaw := float(a.get("yaw", 0.0))
		if a.get("lost", false):
			a["fade"] = float(a.get("fade", 1.0)) - get_process_delta_time() / 1.5
			var look := (node as MeshInstance3D).material_override as StandardMaterial3D
			look.albedo_color.a = Const.ARC_ALPHA * maxf(float(a["fade"]), 0.0)
			if float(a["fade"]) <= 0.0:
				node.queue_free()
				live_arcs.remove_at(i)
				continue
		a["shift"] = game.timing._dist(game.song_t)
		node.position = game.timing._wld(Vector3(0, 0, game.timing._dist(game.song_t)), yaw)
		node.rotation.y = yaw
		if a.get("mod") != null and not a.get("lost", false):
			var st := game.motion._mod_state(a["mod"], Vector3(0, 0, game.timing._dist(game.song_t)), yaw, float(a["t0"]) - game.song_t)
			node.transform = Transform3D(st["basis"], st["pos"])
			((node as MeshInstance3D).material_override as StandardMaterial3D).albedo_color.a = Const.ARC_ALPHA * float(st["shown"])
		if float(a["t1"]) < game.song_t - 0.3:
			node.queue_free()
			live_arcs.remove_at(i)
		elif float(a["t0"]) - game.song_t < 0.25 and not a.get("lost", false):
			_bend_arc(a, float(a["shift"]))


func _spawn_note(n: Dictionary) -> void:
	var kind := int(n["kind"])
	var sc := float(n["scale"])
	var scene := note_scene
	if kind == Const.Kind.BOMB:
		scene = bomb_scene
	elif kind == Const.Kind.LINK:
		scene = chain_link_scene
	elif int(n["d"]) == 8:
		scene = dot_note_scene
	var root := scene.instantiate() as Node3D
	var body := root.get_node("Body") as MeshInstance3D
	var mark := root.get_node("Mark") as MeshInstance3D
	if kind != Const.Kind.BOMB:
		body.material_override = _note_mat(n)
	elif n.get("col") != null:
		body.material_override = Materials.emissive(n["col"], 0.5)
	n["body"] = body
	n["mark"] = mark
	n["solid"] = not game.chart._inert(n)
	n["roll"] = 0.0
	n["rot0"] = randf_range(0.7, 1.4) * (1.0 if randf() < 0.5 else -1.0)
	if kind == Const.Kind.LINK or (kind == Const.Kind.NOTE and int(n["d"]) != 8):
		var v := game.timing._dir(n)
		n["dir_rot"] = atan2(-v.x, v.y)
	if kind == Const.Kind.NOTE and not (n.get("links", []) as Array).is_empty():
		body.scale = Vector3(1.0, 0.72, 1.0)
		mark.position.y *= 0.6
	root.scale = Vector3.ONE * (1.0 if kind == Const.Kind.LINK else sc)
	var gp := Vector2(float(n["px"]), float(n["py"])) if kind == Const.Kind.LINK else game.timing._grid_pos(float(n["x"]), float(n["y"]))
	n["yaw"] = game.timing._yaw_at(float(n["t"]))
	root.position = game.timing._wld(Vector3(gp.x, gp.y, -Const.SPAWN_DIST), float(n["yaw"]))
	root.rotation.y = float(n["yaw"])
	add_child(root)
	n["node"] = root
	n["gp"] = gp
	live_notes.append(n)
