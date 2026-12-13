class_name PlayerRig
extends XROrigin3D

## The player: head, both hands, the sabers with their trails, the hit geometry and vibration.

signal button_pressed(button_name: String, hand: int)
signal trigger_released(hand: int)

@onready var game: Game = Game.instance
@onready var xr_origin: XROrigin3D = self
@onready var cam: Camera3D = $XRCamera3D
@onready var xr_ctrl: Array[XRController3D] = [$LeftHand, $RightHand]
@onready var sabers: Array[Node3D] = [$SaberLeft, $SaberRight]

var saber_mats: Array = []
var trails: Array[ImmediateMesh] = []

var base_prev: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _base_last: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var seg_tip_prev: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var trail_hist: Array = [[], []]
var tip_prev: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var tip_vel: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var head := Vector2(0, 1.7)


func update_head() -> void:
	var hp := cam.global_position
	head = Vector2(hp.x, hp.y)


func update_sabers(delta: float) -> void:
	for c in 2:
		sabers[c].global_transform = vr_saber_xf(c)
	for c in 2:
		var tip := blade_tip(c)
		base_prev[c] = _base_last[c]
		_base_last[c] = blade_base(c)
		seg_tip_prev[c] = tip_prev[c]
		tip_vel[c] = tip_vel[c].lerp((tip - tip_prev[c]) / maxf(delta, 0.0001), 0.6)
		tip_prev[c] = tip
		var hist: Array = trail_hist[c]
		# the trail ends where the visible blade ends (the hit test reaches a bit further)
		var blade_end := blade_base(c) - sabers[c].global_transform.basis.z.normalized() * (Const.BLADE_LEN + 0.065)
		hist.append([blade_base(c).lerp(blade_end, 0.12), blade_end])
		while hist.size() > 22:
			hist.pop_front()
		if not sabers[c].visible:
			hist.clear()
		_draw_trail(c)
	_update_touch(delta)
var touch_t: Array[float] = [0.0, 0.0]


func buzz(ctrl: XRController3D, strength: float, seconds: float) -> void:
	if Settings.vib_vol > 0.0:
		ctrl.trigger_haptic_pulse("haptic", 0.0, strength * Settings.vib_vol, seconds, 0.0)


func _update_touch(delta: float) -> void:
	# Blade against blade: only while they really touch AND move against each other,
	# stronger the faster. Arcs: while the blade follows its arc, rising towards the end.
	var amp: Array[float] = [0.0, 0.0]
	var clash := _blade_clash(delta)
	if clash > 0.0:
		amp = [clash, clash]
	if game.state == Const.State.PLAYING and not game.paused:
		for a in game.playfield.arcs.live:
			var t0 := float(a["t0"])
			var t1 := float(a["t1"])
			if game.song_t < t0 - 0.05 or game.song_t > t1 + 0.05:
				continue
			if a.get("lost", false) or (a.get("needs_head", false) and not a.get("head_cut", false)):
				continue
			var strength := lerpf(0.2, 1.0, clampf((game.song_t - t0) / maxf(t1 - t0, 0.01), 0.0, 1.0))
			var color := clampi(int(a["h"]["c"]), 0, 1)
			var pts: PackedVector3Array = a["pts"]
			var shift := Vector3(0, 0, float(a.get("shift", 0.0)))
			for c in 2:
				if Settings.mode != 2 and c != color:
					continue
				for i in pts.size() - 1:
					var p := Geometry3D.get_closest_points_between_segments(game.timing.lane_from_world(blade_base(c), float(a.get("yaw", 0.0))), game.timing.lane_from_world(blade_tip(c), float(a.get("yaw", 0.0))), pts[i] + shift, pts[i + 1] + shift)
					if p[0].distance_to(p[1]) < 0.55:
						amp[c] = maxf(amp[c], strength)
						break
	for c in 2:
		touch_t[c] -= delta
		if amp[c] > 0.0 and touch_t[c] <= 0.0:
			touch_t[c] = 0.05
			buzz(xr_ctrl[c], amp[c], 0.07)


func _blade_clash(delta: float) -> float:
	# Returns the vibration strength (0 = none). The blade glow is about 2 cm thick.
	const TOUCH := 0.035
	if not sabers[0].visible:
		return 0.0
	for k in range(1, 5):  # sub-steps, so fast crossings between two frames count too
		var f := float(k) / 4.0
		var a0 := base_prev[0].lerp(blade_base(0), f)
		var b0 := seg_tip_prev[0].lerp(blade_tip(0), f)
		var a1 := base_prev[1].lerp(blade_base(1), f)
		var b1 := seg_tip_prev[1].lerp(blade_tip(1), f)
		var cl := Geometry3D.get_closest_points_between_segments(a0.lerp(b0, 0.1), b0, a1.lerp(b1, 0.1), b1)
		if cl[0].distance_to(cl[1]) >= TOUCH:
			continue
		# no vibration if the contact is outside the field of view (about 100 degrees)
		var to_contact := (cl[0] - cam.global_position).normalized()
		if to_contact.dot(-cam.global_transform.basis.z.normalized()) < 0.64:
			return 0.0
		# relative speed of the two blade points that touch
		var s0 := clampf((cl[0] - a0).dot(b0 - a0) / maxf((b0 - a0).length_squared(), 0.0001), 0.0, 1.0)
		var s1 := clampf((cl[1] - a1).dot(b1 - a1) / maxf((b1 - a1).length_squared(), 0.0001), 0.0, 1.0)
		var v0 := blade_base(0).lerp(blade_tip(0), s0) - base_prev[0].lerp(seg_tip_prev[0], s0)
		var v1 := blade_base(1).lerp(blade_tip(1), s1) - base_prev[1].lerp(seg_tip_prev[1], s1)
		var speed := (v0 - v1).length() / maxf(delta, 0.001)
		if speed < 0.2:
			return 0.0
		return clampf(0.15 + speed / 4.0, 0.15, 1.0)
	return 0.0


func vr_saber_xf(c: int) -> Transform3D:
	# Controller pose plus the per-hand saber calibration (same in game and in the menu).
	var cal := Settings.sab_cal[c]
	var rot := Basis.from_euler(Vector3(deg_to_rad(cal.x), deg_to_rad(cal.y), 0.0))
	var cx := xr_ctrl[c].global_transform
	return Transform3D(cx.basis * rot, cx * (rot * Vector3(0, 0, cal.z)))


func blade_base(c: int) -> Vector3:
	return sabers[c].global_position


func blade_tip(c: int) -> Vector3:
	return sabers[c].global_position - sabers[c].global_transform.basis.z.normalized() * (Const.BLADE_LEN + 0.14)


func _draw_trail(c: int) -> void:
	var im := trails[c]
	im.clear_surfaces()
	var h: Array = trail_hist[c]
	var moving := clampf((tip_vel[c].length() - 0.4) / 2.0, 0.0, 1.0)  # no sliver while the hand rests
	if h.size() < 2 or moving <= 0.0:
		return
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in h.size():
		var col := Palette.COLORS[c]
		col.a = pow(float(i) / float(h.size() - 1), 1.5) * 0.75 * moving
		im.surface_set_color(col)
		im.surface_add_vertex(h[i][0])
		im.surface_set_color(col)
		im.surface_add_vertex(h[i][1])
	im.surface_end()


func path_len(c: int) -> float:
	var h: Array = trail_hist[c]
	var total := 0.0
	for i in range(1, h.size()):
		total += (h[i][1] as Vector3).distance_to(h[i - 1][1] as Vector3)
	return total


func _ready() -> void:
	for hand in 2:
		xr_ctrl[hand].button_pressed.connect(func(button_name: String) -> void: button_pressed.emit(button_name, hand))
		xr_ctrl[hand].button_released.connect(func(button_name: String) -> void:
			if button_name == "trigger_click":
				trigger_released.emit(hand))
		saber_mats.append([sabers[hand].blade_material, sabers[hand].guard_material])
		var trail := get_node("TrailLeft" if hand == 0 else "TrailRight") as MeshInstance3D
		trails.append(trail.mesh as ImmediateMesh)


# for tests on a PC without a headset: put the head and the hands where a player would have them
func stand_in_for_headset() -> void:
	cam.position = Vector3(0, 1.7, 0)
	for hand in 2:
		xr_ctrl[hand].position = Vector3(-0.3 if hand == 0 else 0.3, 1.15, -0.35)
		xr_ctrl[hand].rotation_degrees = Vector3(-35, 0, 0)
