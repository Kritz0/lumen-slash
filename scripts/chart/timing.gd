class_name Timing
extends Node

## Time and space of a loaded map: beats and seconds, note speed, lane positions, track turns.

@onready var game: Game = Game.instance

# cut direction of the map format (0-8) as a vector
var dir_vecs: Array[Vector2] = [Vector2(0, 1), Vector2(0, -1), Vector2(-1, 0), Vector2(1, 0),
	Vector2(-1, 1).normalized(), Vector2(1, 1).normalized(),
	Vector2(-1, -1).normalized(), Vector2(1, -1).normalized(), Vector2.ZERO]

var NJS := 18.0
var njs_points: Array = []  # [time, speed, easing] where the map changes the note speed
var njs_path := PackedFloat32Array()  # distance travelled, one entry per NJS_STEP
var njs_from := -5.0
var bpm := 142.0
var spb := 60.0 / 142.0
var tempo: Array = [[0.0, 0.0, 0.5]]  # [beat, seconds, seconds per beat]
var song_offset := 0.0
var jump_dist := 16.0
var grid_shift := 0.0


func load_info() -> void:
	bpm = 120.0
	game.song.song_len = 0.0
	spb = 60.0 / bpm


# ---------------------------------------------------------------- map

func grid_pos(x: float, y: float) -> Vector2:
	return Vector2((x - 1.5) * Const.SPACING, Const.BASE_Y + grid_shift + y * Const.SPACING)


# cut direction including the map's free angle (degrees, counter-clockwise)
func cut_dir(n: Dictionary) -> Vector2:
	return dir_vecs[clampi(int(n["d"]), 0, 8)].rotated(deg_to_rad(float(n.get("a", 0.0))))
var rotations: Array = []  # [seconds, radians after it, early]


func yaw_at(t: float) -> float:
	var yaw := 0.0
	for e in rotations:
		var et := float(e[0])
		if et < t - 0.001 or (bool(e[2]) and et <= t + 0.001):
			yaw = float(e[1])
		elif et > t + 0.001:
			break
	return yaw


# from the straight lane into the world, and back
func world_from_lane(p: Vector3, yaw: float) -> Vector3:
	return p if yaw == 0.0 else Const.PIVOT + (p - Const.PIVOT).rotated(Vector3.UP, yaw)


func lane_from_world(p: Vector3, yaw: float) -> Vector3:
	return p if yaw == 0.0 else Const.PIVOT + (p - Const.PIVOT).rotated(Vector3.UP, -yaw)


# ---------------------------------------------------------------- tempo

# Note speed changes (njsEvents): each event sets an offset to the map's speed, reached at its beat.
func build_njs(events: Array, data: Array) -> void:
	njs_points.clear()
	njs_path.clear()
	var offset := 0.0
	for e in events:
		var i := int(e.get("i", 0))
		var d: Dictionary = data[i] if i < data.size() else {}
		if int(d.get("p", 0)) != 1:  # 1: keep the value before
			offset = float(d.get("d", 0.0))
		njs_points.append([beat_to_sec(float(e.get("b", 0.0))), maxf(NJS + offset, 2.0), int(d.get("e", 0))])
	if njs_points.is_empty():
		return
	njs_points.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var end := float(njs_points[-1][0]) + 30.0
	var stream: AudioStream = game.song.cur_data.get("audio")
	if stream:
		end = maxf(end, stream.get_length() + 30.0)
	var total := NJS * njs_from
	var k := 0
	for step in int((end - njs_from) / Const.NJS_STEP) + 1:
		njs_path.append(total)
		var t := njs_from + (float(step) + 0.5) * Const.NJS_STEP
		while k < njs_points.size() and float(njs_points[k][0]) <= t:
			k += 1
		total += _njs_between(k, t) * Const.NJS_STEP


# speed at time t, where k is the number of events already passed
func _njs_between(k: int, t: float) -> float:
	var from := NJS if k == 0 else float(njs_points[k - 1][1])
	if k >= njs_points.size():
		return from
	var next: Array = njs_points[k]
	var e := int(next[2])
	if e < 0 or k == 0:  # no easing: the speed jumps at the event
		return from
	var start := float(njs_points[k - 1][0])
	var w := clampf((t - start) / maxf(float(next[0]) - start, 0.001), 0.0, 1.0)
	w = Easing.apply_ease(e, w)
	return maxf(lerpf(from, float(next[1]), w), 2.0)  # some curves overshoot


func njs_now(t: float) -> float:
	var k := 0
	while k < njs_points.size() and float(njs_points[k][0]) <= t:
		k += 1
	return _njs_between(k, t)


# how far along the lane time t lies; without speed changes simply speed times time
func dist_at(t: float) -> float:
	if njs_path.is_empty():
		return NJS * t
	var x := (t - njs_from) / Const.NJS_STEP
	if x <= 0.0:
		return njs_path[0] + (t - njs_from) * NJS
	var i := int(x)
	if i >= njs_path.size() - 1:
		return njs_path[-1] + (t - njs_from - float(njs_path.size() - 1) * Const.NJS_STEP) * float(njs_points[-1][1])
	return lerpf(njs_path[i], njs_path[i + 1], x - float(i))


func build_tempo(events: Array) -> void:
	song_offset = float(game.song.cur_data.get("offset", 0.0))
	var regions: Array = game.song.cur_data.get("regions", [])
	if not regions.is_empty():
		tempo = regions
		return
	tempo = [[0.0, 0.0, spb]]
	for e in events:
		if float(e[1]) <= 0.0:
			continue
		var last: Array = tempo[tempo.size() - 1]
		if float(e[0]) <= float(last[0]):
			last[2] = 60.0 / float(e[1])
		else:
			tempo.append([float(e[0]), float(last[1]) + (float(e[0]) - float(last[0])) * float(last[2]), 60.0 / float(e[1])])


func beat_to_sec(beat: float) -> float:
	var i := tempo.size() - 1
	while i > 0 and float(tempo[i][0]) > beat:
		i -= 1
	return float(tempo[i][1]) + (beat - float(tempo[i][0])) * float(tempo[i][2]) + song_offset


func beat_at(t: float) -> float:
	var i := tempo.size() - 1
	while i > 0 and float(tempo[i][1]) + song_offset > t:
		i -= 1
	return float(tempo[i][0]) + (t - song_offset - float(tempo[i][1])) / float(tempo[i][2])


# 90/360 degree lanes
func load_rotations(events: Array) -> void:
	rotations = []
	var yaw := 0.0
	for e in events:
		yaw -= deg_to_rad(float(e[1]))
		rotations.append([beat_to_sec(float(e[0])), yaw, bool(e[2])])
	game.world.tunnel_pivot.rotation.y = 0.0
