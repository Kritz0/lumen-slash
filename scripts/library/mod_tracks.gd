class_name ModTracks
extends RefCounted
# Object animations of modded maps (the "Noodle Extensions" / "Chroma" data format): point
# definitions, AnimateTrack, AssignPathAnimation, track parents and the player track.
# Values stay in the map's own units; main.gd converts them into the scene.

# how many numbers one point of a property has
const DIMS := {"offsetPosition": 3, "definitePosition": 3, "position": 3, "localPosition": 3, "offsetWorldRotation": 3,
	"rotation": 3, "localRotation": 3, "scale": 3, "dissolve": 1, "dissolveArrow": 1, "interactable": 1, "time": 1,
	"color": 4, "attenuation": 1}
const EASES: Array[String] = ["Linear", "InQuad", "OutQuad", "InOutQuad", "InSine", "OutSine", "InOutSine",
	"InCubic", "OutCubic", "InOutCubic", "InQuart", "OutQuart", "InOutQuart", "InQuint", "OutQuint", "InOutQuint",
	"InExpo", "OutExpo", "InOutExpo", "InCirc", "OutCirc", "InOutCirc", "InBack", "OutBack", "InOutBack",
	"InElastic", "OutElastic", "InOutElastic", "InBounce", "OutBounce", "InOutBounce"]

var ease_func: Callable  # Easing.apply_ease(type, w)
var defs: Dictionary = {}
var anims: Dictionary = {}  # track -> property -> [[start, duration, keys, easing, repeat]]
var paths: Dictionary = {}  # the same for path animations
var parents: Dictionary = {}  # child track -> parent track
var player_events: Array = []  # [start, track]
var fog_track := ""


# v2 names carry an underscore and two of them mean something narrower
static func prop_name(raw: String) -> String:
	var name := raw.trim_prefix("_")
	if raw.begins_with("_"):
		if name == "position":
			return "offsetPosition"
		if name == "rotation":
			return "offsetWorldRotation"
	return name


static func ease_index(name: String) -> int:
	if name == "easeStep":
		return -2
	var i := EASES.find(name.trim_prefix("ease"))
	return maxi(i, 0)


func empty() -> bool:
	return anims.is_empty() and paths.is_empty() and player_events.is_empty()


# events: [[seconds, seconds per beat, type, data]]
func setup(events: Array, point_defs: Dictionary) -> void:
	defs = point_defs
	anims.clear()
	paths.clear()
	parents.clear()
	player_events.clear()
	fog_track = ""
	for e in events:
		var type := str(e[2])
		var data: Dictionary = e[3]
		var track: Variant = data.get("track", data.get("_track"))
		if type == "AssignTrackParent":
			var parent := str(data.get("parentTrack", data.get("_parentTrack", "")))
			for child in data.get("childrenTracks", data.get("_childrenTracks", [])):
				parents[str(child)] = parent
			continue
		if type == "AssignPlayerToTrack":
			player_events.append([float(e[0]), str(track)])
			continue
		if type == "AssignFogTrack":
			fog_track = str(track)
			continue
		if type != "AnimateTrack" and type != "AssignPathAnimation" and type != "AnimateComponent":
			continue
		var into := paths if type == "AssignPathAnimation" else anims
		var duration := float(data.get("duration", data.get("_duration", 0.0))) * float(e[1])
		var easing := ease_index(str(data.get("easing", data.get("_easing", "easeLinear"))))
		var repeat := int(data.get("repeat", 0))
		var props: Dictionary = {}
		for key in data:
			if type == "AnimateComponent" and data[key] is Dictionary:  # e.g. the fog component
				for field in data[key]:
					props[prop_name(str(field))] = data[key][field]
			elif DIMS.has(prop_name(str(key))):
				props[prop_name(str(key))] = data[key]
		var tracks: Array = track if track is Array else [track]
		if type == "AnimateComponent":
			if track == null:
				tracks = ["_fog"]
			if props.has("attenuation"):
				fog_track = str(tracks[0])
		for t in tracks:
			for p in props:
				if not into.has(str(t)):
					into[str(t)] = {}
				if not into[str(t)].has(p):
					into[str(t)][p] = []
				into[str(t)][p].append([float(e[0]), duration, keys(props[p], int(DIMS.get(p, 1))), easing, repeat])


# one property value of a map -> [[time, numbers, easing, spline, hsv]]
func keys(v: Variant, dim: int) -> Array:
	if v is String:
		v = defs.get(v, [])
		if v is String:
			return []
	if v is float or v is int:
		v = [v]
	if not (v is Array) or (v as Array).is_empty():
		return []
	var list: Array = v
	var flat := true
	for x in list:
		if x is Array:
			flat = false
	if flat:
		list = [list]
	var out: Array = []
	for point in list:
		if not (point is Array):
			continue
		var numbers := PackedFloat32Array()
		var easing := 0
		var spline := false
		var hsv := false
		for x in point:
			if x is float or x is int:
				numbers.append(float(x))
			elif x is String:
				if str(x).begins_with("ease"):
					easing = ease_index(str(x))
				elif str(x) == "splineCatmullRom":
					spline = true
				elif str(x) == "lerpHSV":
					hsv = true
		if numbers.is_empty():
			continue
		var time := 0.0
		if numbers.size() > dim:
			time = numbers[dim]
		while numbers.size() < dim:
			numbers.append(1.0)
		out.append([time, numbers.slice(0, dim), easing, spline, hsv])
	return out


func value(k: Array, x: float) -> PackedFloat32Array:
	if k.is_empty():
		return PackedFloat32Array()
	if x <= float(k[0][0]):
		return k[0][1]
	for i in range(1, k.size()):
		if float(k[i][0]) <= x:
			continue
		var a: Array = k[i - 1]
		var b: Array = k[i]
		var w := clampf((x - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.0001), 0.0, 1.0)
		if int(b[2]) == -2:
			return a[1]
		if int(b[2]) > 0:
			w = float(ease_func.call(int(b[2]), w))
		var va: PackedFloat32Array = a[1]
		var vb: PackedFloat32Array = b[1]
		var out := PackedFloat32Array()
		out.resize(va.size())
		if bool(b[4]) and va.size() == 4:
			var ca := Color(va[0], va[1], va[2], va[3])
			var cb := Color(vb[0], vb[1], vb[2], vb[3])
			var c := Color.from_hsv(lerpf(ca.h, cb.h, w), lerpf(ca.s, cb.s, w), lerpf(ca.v, cb.v, w), lerpf(ca.a, cb.a, w))
			return PackedFloat32Array([c.r, c.g, c.b, c.a])
		for j in va.size():
			if bool(b[3]):  # smooth curve through the neighbouring points
				var p0: float = k[maxi(i - 2, 0)][1][j]
				var p3: float = k[mini(i + 1, k.size() - 1)][1][j]
				out[j] = cubic_interpolate(va[j], vb[j], p0, p3, w)
			else:
				out[j] = lerpf(va[j], vb[j], w)
		return out
	return k[-1][1]


# offsets add up, factors multiply, the others replace
static func mix(into: Dictionary, prop: String, v: PackedFloat32Array) -> void:
	if v.is_empty():
		return
	if not into.has(prop):
		into[prop] = v
		return
	var old: PackedFloat32Array = into[prop]
	if prop in ["offsetPosition", "offsetWorldRotation", "localRotation", "rotation", "position", "localPosition"]:
		for j in mini(old.size(), v.size()):
			old[j] += v[j]
		into[prop] = old
	elif prop in ["scale", "dissolve", "dissolveArrow", "interactable"]:
		for j in mini(old.size(), v.size()):
			old[j] *= v[j]
		into[prop] = old
	else:
		into[prop] = v


# the last event that has started; the lists are in time order, so big mod maps are searched by halves
func _latest(list: Array, now: float) -> Array:
	var after := list.bsearch_custom(now, func(value_now: float, ev: Array) -> bool: return value_now < float(ev[0]), false)
	return [] if after == 0 else list[after - 1]


# what a track's running animations say right now
func track_values(track: String, now: float, into: Dictionary) -> void:
	var seen := 0
	while track != "" and seen < 8:
		var props: Dictionary = anims.get(track, {})
		for p in props:
			var ev := _latest(props[p], now)
			if ev.is_empty():
				continue
			var x := 1.0
			if float(ev[1]) > 0.0:
				var turns := (now - float(ev[0])) / float(ev[1])
				x = fmod(turns, 1.0) if turns < float(ev[4]) + 1.0 else 1.0
			if int(ev[3]) > 0:
				x = float(ease_func.call(int(ev[3]), x))
			mix(into, p, value(ev[2], x))
		track = str(parents.get(track, ""))
		seen += 1


# everything that applies to one object; life runs 0 (appears) - 0.5 (hit time) - 1 (gone)
func sample(tracks: Array, own: Dictionary, life: float, now: float) -> Dictionary:
	var out: Dictionary = {}
	for p in own:
		mix(out, p, value(own[p], life))
	for t in tracks:
		var props: Dictionary = paths.get(str(t), {})
		for p in props:
			var ev := _latest(props[p], now)
			if not ev.is_empty():
				mix(out, p, value(ev[2], life))
		track_values(str(t), now, out)
	return out


func player(now: float) -> Dictionary:
	var out: Dictionary = {}
	var ev := _latest(player_events, now)
	if not ev.is_empty():
		track_values(str(ev[1]), now, out)
	return out
