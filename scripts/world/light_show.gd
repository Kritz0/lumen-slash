class_name LightShow
extends Node3D

## The light show: the light events of the map, or a generated show for maps without one.

@onready var game: Game = Game.instance

var stage: Stage

var light_extra_ring: Dictionary = {}  # ring turn time -> Chroma settings
var zoom_kicks: Array = []  # [time, settings]
var light_tracks: Array = [[], [], [], [], [], []]  # groups 0-4 lights, 5 colour boost
var light_idx: Array[int] = [-1, -1, -1, -1, -1, -1]
var ring_kicks: Array = []
var speed_events: Array = [[], []]
var light_gain := 1.0  # below 1 for automatically made lights
var light_mats: Array[StandardMaterial3D] = []
var light_on := false


# ---------------------------------------------------------------- light show (events from the map)

func load_lights(events: Array) -> void:
	light_tracks = [[], [], [], [], [], []]
	light_idx = [-1, -1, -1, -1, -1, -1]
	ring_kicks = []
	light_extra_ring = {}
	zoom_kicks = []
	speed_events = [[], []]
	light_gain = 1.0
	var spare: Dictionary = {6: [], 7: [], 10: [], 11: []}  # extra lanes of some environments
	for e in events:
		var t := game.timing.beat_to_sec(float(e[0]))
		var type := int(e[1])
		var colour: Variant = e[4] if e.size() > 4 else null
		var extra: Dictionary = e[5] if e.size() > 5 else {}
		if type >= 0 and type <= 5:
			light_tracks[type].append([t, int(e[2]), float(e[3]), colour, extra])
		elif spare.has(type):
			spare[type].append([t, int(e[2]), float(e[3]), colour, extra])
		elif type == 8:
			ring_kicks.append(t)
			light_extra_ring[t] = extra
		elif type == 9:
			zoom_kicks.append([t, extra])
		elif type == 12 or type == 13:
			var speed := float(extra.get("speed", extra.get("preciseSpeed", e[2])))
			speed_events[type - 12].append([t, int(roundf(speed))])
	for pair in [[6, 2], [7, 3], [10, 0], [11, 1]]:
		if light_tracks[pair[1]].is_empty():
			light_tracks[pair[1]] = spare[pair[0]]


# Maps with no or hardly any light signals get a show made from their blocks and the beat.
# A map that brings its own lights stays exactly as its mapper built it.
func auto_lights() -> void:
	if game.chart.notes.is_empty():
		return
	var own := 0
	for g in 5:
		for e in light_tracks[g]:
			if int(e[1]) > 0:
				own += 1
	var first := game.timing.beat_at(float(game.chart.notes[0]["t"]))
	var last := game.timing.beat_at(float(game.chart.notes[-1]["t"]))
	if own >= maxi(8, int((last - first) / 16.0)):  # at least one signal every four bars
		return
	for g in 5:
		light_tracks[g] = []
	light_gain = 0.4
	var make_rings := ring_kicks.is_empty()
	var make_speed: bool = speed_events[0].is_empty() and speed_events[1].is_empty()
	# moments of the map: time and which hands have something to cut
	var hits: Array = []
	for n in game.chart.notes:
		if int(n["kind"]) != Const.Kind.NOTE:
			continue
		var t := float(n["t"])
		if hits.is_empty() or t - float(hits[-1][0]) > 0.02:
			hits.append([t, 0])
		hits[-1][1] = int(hits[-1][1]) | (1 << clampi(int(n["c"]), 0, 1))
	if hits.is_empty():
		return
	# how busy each bar is, compared with the whole map
	var bars: Dictionary = {}
	for h in hits:
		var bar := int(floorf(game.timing.beat_at(float(h[0])) / 4.0))
		bars[bar] = int(bars.get(bar, 0)) + 1
	var usual := float(hits.size()) / float(maxi(bars.size(), 1))
	# every block moment flashes the centre and the laser of its side
	var last_flash := -10.0
	var last_side := [-10.0, -10.0]
	for h in hits:
		var t := float(h[0])
		var both := int(h[1]) == 3
		var strength := clampf(float(bars.get(int(floorf(game.timing.beat_at(t) / 4.0)), 0)) / maxf(usual, 1.0), 0.6, 1.25)
		if t - last_flash >= 0.9:
			light_tracks[4].append([t, 10 if both else (2 if int(h[1]) == 2 else 6), 0.3 * strength, null])
			last_flash = t
		for c in 2:
			if int(h[1]) & (1 << c) and t - float(last_side[c]) >= 0.9:
				light_tracks[2 + c].append([t, 3 if c == 1 else 7, 0.35 * strength, null])
				last_side[c] = t
	# every bar: back light and rings change colour; quiet stretches stay dimmed
	var from_bar := int(floorf(first / 4.0))
	for bar in range(from_bar, int(floorf(last / 4.0)) + 1):
		var t := game.timing.beat_to_sec(float(bar) * 4.0)
		var busy := float(bars.get(bar, 0)) / maxf(usual, 1.0)
		var right := bar % 2 == 0
		light_tracks[0].append([t, (3 if right else 7) if busy > 0.25 else (1 if right else 5),
			clampf(busy * 0.3, 0.15, 0.35) if busy > 0.25 else 0.12, null])
		light_tracks[1].append([t, 5 if right else 1, clampf(0.12 + 0.15 * busy, 0.12, 0.35), null])
		if make_rings and busy > 0.25 and bar % 8 == 0:
			ring_kicks.append(t)
		if make_speed and bar % 4 == 0:
			for side in 2:
				speed_events[side].append([t, clampi(int(1.0 + busy), 1, 3)])
	light_tracks[1].sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	print("automatic lights: the map brings %d light signals" % own)


func has_lights() -> bool:
	for g in 5:
		if not light_tracks[g].is_empty():
			return true
	return false


func set_light_mode(on: bool) -> void:
	if on == light_on:
		return
	light_on = on
	if not on:
		game.world.runway_flash(Color.WHITE, 0.0)
	for entry in game.world.light_nodes:
		(entry[0] as MeshInstance3D).material_override = light_mats[entry[2]] if on else entry[1]
	# octagonal rings during a light show, so their turning can be seen
	for r in game.world.rings:
		(r.mesh as TorusMesh).rings = 8 if on else 64
		r.basis = Basis(Vector3.RIGHT, PI / 2.0)


func side_speed(side: int) -> float:
	var v := -1
	for e in speed_events[side]:
		if float(e[0]) > game.song_t:
			break
		v = int(e[1])
	return 1.0 if v < 0 else 0.3 + 0.25 * float(mini(v, 12))


# event value: 1-4 right colour, 5-8 left colour, 9-12 white; on / flash / fade / transition
func _event_color(v: int, boost: bool) -> Color:
	if v >= 9:
		return Color(0.9, 0.92, 1.0)
	var side := 1 if v <= 4 else 0
	if boost:
		return Palette.map_colors.get("boost_right" if side == 1 else "boost_left", Palette.env_col[1 - side])
	return Palette.env_col[side]


func _light_idx(g: int) -> int:
	var track: Array = light_tracks[g]
	var i := light_idx[g]
	while i + 1 < track.size() and float(track[i + 1][0]) <= game.song_t:
		i += 1
	light_idx[g] = i
	return i


func update_lights() -> void:
	var bi := _light_idx(5)
	var boost := bi >= 0 and int(light_tracks[5][bi][1]) > 0
	var now_colors: Array = []
	var now_levels: Array = []
	for g in 5:
		var track: Array = light_tracks[g]
		var i := _light_idx(g)
		var col := Palette.env_col[1]
		var level := 0.0
		if i >= 0:
			var e: Array = track[i]
			var v := int(e[1])
			var age := game.song_t - float(e[0])
			if v > 0:
				col = _event_color(v, boost) if e[3] == null else e[3]
				match (v - 1) % 4:
					1: level = (1.0 + 1.2 * exp(-age * 6.0)) * float(e[2])
					2: level = 1.8 * exp(-age * 2.2) * float(e[2])
					_: level = float(e[2])
				var strobe := float((e[4] as Dictionary).get("strobe", 0.0)) if e.size() > 4 else 0.0
				if strobe > 0.0 and fmod(age / maxf(game.timing.spb, 0.05) * strobe, 1.0) >= 0.5:
					level *= 0.08
		# a "transition" event blends towards itself from whatever is lit now
		if i + 1 < track.size() and int(track[i + 1][1]) > 0 and (int(track[i + 1][1]) - 1) % 4 == 3:
			var nxt: Array = track[i + 1]
			var from := float(track[i][0]) if i >= 0 else 0.0
			var w := clampf((game.song_t - from) / maxf(float(nxt[0]) - from, 0.001), 0.0, 1.0)
			var fade: Dictionary = nxt[4] if nxt.size() > 4 else {}
			if fade.has("easing"):
				w = Easing.apply_ease(maxi(ModTracks.ease_index(str(fade["easing"])), 0), w)
			var goal: Color = _event_color(int(nxt[1]), boost) if nxt[3] == null else nxt[3]
			if str(fade.get("lerpType", "")) == "HSV":
				col = Color.from_hsv(lerpf(col.h, goal.h, w), lerpf(col.s, goal.s, w), lerpf(col.v, goal.v, w))
			else:
				col = col.lerp(goal, w)
			level = lerpf(level, float(nxt[2]), w)
		level *= light_gain * Settings.light_user
		now_colors.append(col)
		now_levels.append(level)
		var mat := light_mats[g]
		var shown := clampf(level, 0.0, 1.0)
		mat.albedo_color = Color(0.015, 0.015, 0.025) + col * shown * 0.8
		mat.emission = col
		mat.emission_energy_multiplier = level * 2.6
		if g == 4:
			# a short flash at each effect, then clear glass again
			var flash := 0.0
			if i >= 0 and int(track[i][1]) > 0:
				flash = exp(-maxf(game.song_t - float(track[i][0]), 0.0) * 3.0) * clampf(float(track[i][2]), 0.0, 1.0)
			game.world.runway_flash(col, flash * light_gain * Settings.light_user)
			game.world.effects_light(col, flash, clampf(level, 0.0, 1.0))
		if g == 0:
			game.world.haze.modulate = Color(col.r, col.g, col.b, (0.12 + 0.6 * shown) * light_gain)
	if stage:
		stage.update(game.song_t, now_colors, now_levels)
	var kick := 0.0
	for t in ring_kicks:
		if float(t) > game.song_t:
			break
		kick = exp(-(game.song_t - float(t)) * 5.0)
	# every ring event turns the rings a step further, one ring after the other
	for i in game.world.rings.size():
		var turn := 0.0
		for t in ring_kicks:
			var age := game.song_t - float(t) - 0.04 * float(i)
			if age < 0.0:
				break
			var set: Dictionary = light_extra_ring.get(t, {})
			var amount := deg_to_rad(float(set.get("rotation", 22.5))) + deg_to_rad(float(set.get("step", 0.0))) * float(i)
			if int(set.get("direction", 1)) == 0:
				amount = -amount
			turn += amount * (1.0 - exp(-age * 4.0 * float(set.get("speed", 1.0))))
		game.world.rings[i].basis = Basis(Vector3.RIGHT, PI / 2.0) * Basis(Vector3.UP, turn) * Basis.from_scale(Vector3.ONE * (1.0 + 0.12 * kick) * _ring_zoom())


# ring zoom signals widen and narrow the rings in turn
func _ring_zoom() -> float:
	var size := 1.0
	var wide := false
	for z in zoom_kicks:
		var age := game.song_t - float(z[0])
		if age < 0.0:
			break
		wide = not wide
		var far := 1.0 + clampf(float((z[1] as Dictionary).get("step", 2.5)) * 0.1, 0.05, 0.8)
		size = lerpf(size, far if wide else 1.0, 1.0 - exp(-age * 4.0 * float((z[1] as Dictionary).get("speed", 1.0))))
	return size


# scenery and spotlights that come with the map
func load_stage(m: Dictionary) -> void:
	if stage == null:
		stage = Stage.new()
		add_child(stage)
	stage.clear()
	var items: Variant = m.get("scenery", [])
	var named: Variant = m.get("materials", {})
	if items is Array and not (items as Array).is_empty():
		var built: int = stage.build_scenery(items, named if named is Dictionary else {})
		print("STAGE %d pieces from the map" % built)
	var keys: Array = m.get("spins", []).map(func(k: Array) -> Array: return [game.timing.beat_to_sec(float(k[0])), k[1], k[2], k[3], k[4], k[5]])
	stage.build_spots(keys)


func _ready() -> void:
	for i in 5:
		light_mats.append(Materials.emissive(Color(0.1, 0.1, 0.12), 0.0))
