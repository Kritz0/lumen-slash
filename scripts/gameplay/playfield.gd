class_name Playfield
extends Node3D

## The blocks and bombs flying toward the player: spawning, moving, cutting, missing.
## Walls and arcs have their own scripts on the child nodes.
## The look of a block, bomb or chain link is in scenes/notes, its colours in assets/materials.

@export var note_scene: PackedScene
@export var dot_note_scene: PackedScene
@export var bomb_scene: PackedScene
@export var chain_link_scene: PackedScene
@export var mats: Array[ShaderMaterial] = []  # left, right
@export var bomb_mat: StandardMaterial3D
@export var cube_mesh: Mesh

@onready var game: Game = Game.instance
@onready var walls: Walls = $Walls
@onready var arcs: Arcs = $Arcs

var glass_shader: Shader = preload("res://shaders/glass.gdshader")

var next_note := 0
var live_notes: Array[Dictionary] = []
var grey_mat: StandardMaterial3D
var custom_mats: Dictionary = {}  # blocks with their own colour


func _glass(col: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = glass_shader
	m.set_shader_parameter("tint", col)
	return m


func clear_live() -> void:
	for n in live_notes:
		if n["node"]:
			(n["node"] as Node).queue_free()
	for d in game.effects.debris:
		(d["node"] as Node).queue_free()
	live_notes.clear()
	walls.clear()
	arcs.clear()
	game.tally.pending.clear()
	game.effects.debris.clear()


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


func _next_live_note() -> Dictionary:
	for n in live_notes:
		if int(n["kind"]) != Const.Kind.BOMB:
			return n
	return {}


func spawn_due() -> void:
	var limit := game.timing.dist_at(game.song_t) + Const.SPAWN_DIST  # everything closer than this exists
	while next_note < game.chart.notes.size() and game.timing.dist_at(float(game.chart.notes[next_note]["t"])) <= limit:
		spawn_note(game.chart.notes[next_note])
		next_note += 1
	walls.spawn_due(limit)
	arcs.spawn_due(limit)


# ---------------------------------------------------------------- judging

func update_notes() -> void:
	var jd := game.timing.jump_dist
	if not game.timing.njs_points.is_empty():
		jd = minf(game.timing.jump_dist * maxf(game.timing.njs_now(game.song_t) / game.timing.NJS, 1.0), Const.SPAWN_DIST * 0.9)
	for i in range(live_notes.size() - 1, -1, -1):
		var n := live_notes[i]
		var dt := float(n["t"]) - game.song_t
		var node: Node3D = n["node"]
		var yaw := float(n.get("yaw", 0.0))
		var gp: Vector2 = n["gp"]
		var local := Vector3(gp.x, gp.y, game.timing.dist_at(game.song_t) - game.timing.dist_at(float(n["t"])))
		var mod: Variant = n.get("mod")
		var appear := clampf((Const.SPAWN_DIST + local.z) / 6.0, 0.0, 1.0)
		# the note has turned to its direction once it is jump_dist away
		var p := clampf((Const.SPAWN_DIST + local.z) / (Const.SPAWN_DIST - jd), 0.0, 1.0)
		if mod == null:  # a mod note gets its whole transform below
			node.position = game.timing.world_from_lane(local, yaw)
			node.scale = Vector3.ONE * float(n["scale"]) * lerpf(0.2, 1.0, appear)
			node.rotation.z = float(n.get("dir_rot", 0.0)) + float(n.get("rot0", 0.0)) * (1.0 - p * p * (3.0 - 2.0 * p))
		var kind := int(n["kind"])
		var lifetime_half := Const.HIT_WINDOW
		if mod != null:
			var st := game.motion.mod_state(mod, Vector3(gp.x, gp.y, local.z), yaw, dt)
			var rz := float(n.get("dir_rot", 0.0))
			if not (mod as Dictionary).has("disableNoteLook"):
				rz += float(n.get("rot0", 0.0)) * (1.0 - p * p * (3.0 - 2.0 * p))
			var size: Vector3 = st["size"] * float(n["scale"]) * lerpf(0.2, 1.0, appear)
			node.transform = Transform3D((st["basis"] as Basis) * Basis(Vector3.BACK, rz) * Basis.from_scale(size.max(Vector3.ONE * 0.001)), st["pos"])
			node.visible = st["visible"]
			local = game.timing.lane_from_world(node.position, yaw)
			n["roll"] = st["roll"]
			n["solid"] = st["solid"] and not game.chart.is_inert(n)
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
				game.telemetry.tele_note(n, "miss", -1)
				_register_miss(node.position)
				_lose_tail(n)
			node.queue_free()
			live_notes.remove_at(i)
			continue
		if game.autoplay:
			if dt <= 0.02 and kind != Const.Kind.BOMB:
				var dv: Vector2 = game.timing.cut_dir(n)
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
			var a := game.timing.lane_from_world(game.player.blade_base(c), yaw)
			var b := game.timing.lane_from_world(game.player.blade_tip(c), yaw)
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
				game.telemetry.tele_note(n, "bomb", c)
				bomb_hit(node.position, c)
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
			var dv2: Vector2 = game.timing.cut_dir(n).rotated(float(n.get("roll", 0.0)))
			var dir_ok: bool = (kind == Const.Kind.LINK) or dv2 == Vector2.ZERO or swing.dot(dv2) > Const.CUT_TOLERANCE or bool(rules.get("disableBadCutDirection", false))
			if color_ok and dir_ok:
				if not chain.is_empty() and local.z > center.z:
					node.position = game.timing.world_from_lane(center, yaw)  # debris where it was swung, in sight
				game.telemetry.tele_note(n, "hit", c)
				_cut(n, swing, sp, game.player.path_len(c), 0.0, dist)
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
				game.telemetry.tele_note(n, "wrong_color" if not color_ok else "wrong_dir", c)
				_register_miss(node.position)
				game.player.buzz(game.player.xr_ctrl[c], 0.4, 0.12)  # felt only when the blade touched the block
				game.effects.spawn_bad_cut(node.position)
				_lose_tail(n)
				n["dead"] = true
				_grey_out(node)
				break
			node.queue_free()
			live_notes.remove_at(i)
			break


# the blade of saber c somewhere between the last frame and this one touches the box
func _blade_swept(c: int, center: Vector3, reach: float, yaw: float) -> bool:
	var a := game.timing.lane_from_world(game.player.blade_base(c), yaw)
	var b := game.timing.lane_from_world(game.player.blade_tip(c), yaw)
	for k in 5:
		var f := float(k) / 4.0
		if _segment_hits_box(game.timing.lane_from_world(game.player.base_prev[c], yaw).lerp(a, f), game.timing.lane_from_world(game.player.seg_tip_prev[c], yaw).lerp(b, f), center, reach):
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
	var at := game.timing.lane_from_world(node.position, yaw)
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
	var mult := game.tally.multiplier(game.tally.combo)
	var pre := clampf(pre_path / 1.4, 0.0, 1.0) * 70.0
	var acc := clampf(1.0 - dist / 0.28, 0.0, 1.0) * 15.0
	var node: Node3D = n["node"]
	game.tally.pending.append({"mult": mult, "pre": pre, "acc": acc, "post_path": post_path, "age": 0.0,
		"pos": node.position, "color": int(n["c"]), "kind": kind, "saber": -1, "autoplay_post": game.autoplay})
	game.tally.energy = minf(1.0, game.tally.energy + (0.01 if kind == Const.Kind.LINK else 0.02))
	var quiet: bool = n.get("mod") != null and bool((n["mod"] as Dictionary).get("disableDebris", false))
	if not quiet:
		game.effects.spawn_slice(node.position, int(n["c"]), swing, 1.0 if kind == Const.Kind.NOTE else 0.55)
	var ctrl_i := int(n["c"])
	if ctrl_i < game.player.xr_ctrl.size():
			game.player.buzz(game.player.xr_ctrl[ctrl_i], 0.8, 0.08)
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


func bomb_hit(at: Vector3, hand: int) -> void:
	if Settings.sfx_on:
		game.sound.bad_sfx.play()
	if hand < game.player.xr_ctrl.size():
		game.player.buzz(game.player.xr_ctrl[hand], 1.0, 0.25)
		game.player.touch_t[clampi(hand, 0, 1)] = 0.25
	game.effects.spawn_blast(at)
	game.tally.bombed = true
	game.tally.combo = 0
	game.tally.energy -= 0.15
	game.hud_view.flash.color = Color(1, 0.4, 0, 0.35)
	create_tween().tween_property(game.hud_view.flash, "color:a", 0.0, 0.4)


func spawn_note(n: Dictionary) -> void:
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
	n["solid"] = not game.chart.is_inert(n)
	n["roll"] = 0.0
	n["rot0"] = randf_range(0.7, 1.4) * (1.0 if randf() < 0.5 else -1.0)
	if kind == Const.Kind.LINK or (kind == Const.Kind.NOTE and int(n["d"]) != 8):
		var v := game.timing.cut_dir(n)
		n["dir_rot"] = atan2(-v.x, v.y)
	if kind == Const.Kind.NOTE and not (n.get("links", []) as Array).is_empty():
		body.scale = Vector3(1.0, 0.72, 1.0)
		mark.position.y *= 0.6
	root.scale = Vector3.ONE * (1.0 if kind == Const.Kind.LINK else sc)
	var gp := Vector2(float(n["px"]), float(n["py"])) if kind == Const.Kind.LINK else game.timing.grid_pos(float(n["x"]), float(n["y"]))
	n["yaw"] = game.timing.yaw_at(float(n["t"]))
	root.position = game.timing.world_from_lane(Vector3(gp.x, gp.y, -Const.SPAWN_DIST), float(n["yaw"]))
	root.rotation.y = float(n["yaw"])
	add_child(root)
	n["node"] = root
	n["gp"] = gp
	live_notes.append(n)
