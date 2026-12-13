class_name BeatmapFormat
extends RefCounted

## Reads the beatmap files (v2, v3 or v4, with the usual mod data) into the one layout the game uses.
## Only static functions: nothing here keeps state.


static func load_file(path: String, light_path: String = "") -> Dictionary:
	var j: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (j is Dictionary):
		return {}
	var out := normalize(j)
	out["tempo"] = tempo_events(j)
	out["events"] = BeatmapLights.light_events(j)
	out["spins"] = BeatmapLights.spin_events(j) + BeatmapLights.move_events(j)
	out["spins"].sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var custom: Dictionary = j.get("customData", j.get("_customData", {}))
	out["scenery"] = custom.get("environment", custom.get("_environment", []))
	out["materials"] = custom.get("materials", custom.get("_materials", {}))
	out["rotations"] = rotation_events(j)
	out["custom_events"] = custom_events(j)
	out["point_defs"] = point_defs(j)
	out["fx"] = BeatmapLights.fx_events(j)
	if light_path != "":
		var l: Variant = JSON.parse_string(FileAccess.get_file_as_string(light_path))
		if l is Dictionary:
			out["events"] = BeatmapLights.light_events(l)
			out["spins"] = BeatmapLights.spin_events(l) + BeatmapLights.move_events(l)
			out["spins"].sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
			out["fx"] = BeatmapLights.fx_events(l)
	return out


# mod events: [beat, type, data]
static func custom_events(m: Dictionary) -> Array:
	var out: Array = []
	var custom: Dictionary = m.get("customData", m.get("_customData", {}))
	for e in custom.get("customEvents", custom.get("_customEvents", [])):
		out.append([float(e.get("b", e.get("_time", 0))), str(e.get("t", e.get("_type", ""))), e.get("d", e.get("_data", {}))])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out


static func point_defs(m: Dictionary) -> Dictionary:
	var custom: Dictionary = m.get("customData", m.get("_customData", {}))
	var v: Variant = custom.get("pointDefinitions", custom.get("_pointDefinitions", {}))
	if v is Dictionary:
		return v
	var out: Dictionary = {}
	for d in v:
		out[str(d.get("_name", d.get("name", "")))] = d.get("_points", d.get("points", []))
	return out


# Tempo changes inside the map: [beat, bpm]
static func tempo_events(m: Dictionary) -> Array:
	var out: Array = []
	for e in m.get("_events", []):
		if int(e.get("_type", 0)) == 100:
			out.append([float(e.get("_time", 0)), float(e.get("_floatValue", 0))])
	for e in m.get("bpmEvents", []):
		out.append([float(e.get("b", 0)), float(e.get("m", 0))])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out


# Lane rotations of the 90/360 degree modes: [beat, degrees clockwise, early]
static func rotation_events(m: Dictionary) -> Array:
	var out: Array = []
	var steps := [-60, -45, -30, -15, 15, 30, 45, 60]
	for e in m.get("_events", []):
		var t := int(e.get("_type", 0))
		if t == 14 or t == 15:
			var v := int(e.get("_value", 0))
			var deg := float(e.get("_floatValue", 0.0))
			if v >= 0 and v < 8:
				deg = float(steps[v])
			elif v >= 1000:
				deg = float(v - 1360)
			out.append([float(e.get("_time", 0)), deg, t == 14])
	for e in m.get("rotationEvents", []):
		out.append([float(e.get("b", 0)), float(e.get("r", 0)), int(e.get("e", 0)) == 0])
	var turns: Array = m.get("spawnRotationsData", [])
	for e in m.get("spawnRotations", []):
		var i := int(e.get("i", 0))
		if i < turns.size():
			out.append([float(e.get("b", 0)), float(turns[i].get("r", 0)), int(turns[i].get("t", 0)) == 0])
	# version 4 puts the lane (in degrees) on every object instead
	var lanes: Array = []
	for list in ["colorNotes", "bombNotes", "obstacles"]:
		for o in m.get(list, []):
			lanes.append([float(o.get("b", 0)), float(o.get("r", 0))])
	if out.is_empty() and lanes.any(func(a: Array) -> bool: return a[1] != 0.0):
		lanes.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		var facing := 0.0
		for lane in lanes:
			if lane[1] != facing:
				out.append([lane[0], lane[1] - facing, true])
				facing = lane[1]
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out


static func _key(b: float, x: int, y: int, c: int) -> String:
	return "%.3f|%d|%d|%d" % [b, x, y, c]


# Precise lane / layer values of the "Mapping Extensions" kind (1000 = 1 lane).
static func _lane(v: float) -> float:
	if v >= 1000.0:
		return v / 1000.0 - 1.0
	if v <= -1000.0:
		return v / 1000.0 + 1.0
	return v


static func _array3(v: Variant, fill: float) -> Array:
	if v is float or v is int:
		return [0.0, float(v), 0.0]
	var out: Array = []
	for i in 3:
		out.append(float(v[i]) if v is Array and (v as Array).size() > i and v[i] != null else fill)
	return out


# The "Noodle Extensions" / "Chroma" settings of one object, both spellings; empty if it has none.
static func _mod(cd: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if cd.is_empty():
		return out
	var get_key := func(name: String) -> Variant: return cd.get(name, cd.get("_" + name))
	var track: Variant = get_key.call("track")
	if track != null:
		out["track"] = track if track is Array else [track]
	var anim: Variant = get_key.call("animation")
	if anim is Dictionary and not (anim as Dictionary).is_empty():
		out["anim"] = anim
	var world: Variant = cd.get("worldRotation", cd.get("_rotation"))
	if world != null:
		out["worldRot"] = _array3(world, 0.0)
	if get_key.call("localRotation") != null:
		out["localRot"] = _array3(get_key.call("localRotation"), 0.0)
	if cd.has("scale") and cd["scale"] is Array:
		out["scale"] = _array3(cd["scale"], 1.0)
	if get_key.call("noteJumpMovementSpeed") != null:
		out["njs"] = float(get_key.call("noteJumpMovementSpeed"))
	if get_key.call("noteJumpStartBeatOffset") != null:
		out["offset"] = float(get_key.call("noteJumpStartBeatOffset"))
	if bool(cd.get("_fake", false)):
		out["fake"] = true
	if bool(cd.get("uninteractable", false)) or not bool(cd.get("_interactable", true)):
		out["ghost"] = true
	var flip: Variant = get_key.call("flip")
	if flip is Array and not (flip as Array).is_empty():
		out["flip"] = float(flip[0])
	for key in ["disableBadCutDirection", "disableBadCutSpeed", "disableBadCutSaberType", "disableDebris", "link"]:
		if cd.has(key):
			out[key] = cd[key]
	var size: Variant = cd.get("size", cd.get("_scale"))
	if size is Array and (size as Array).size() >= 3 and size[2] != null:
		out["length"] = float(size[2])
	return out


# Position, free angle and own colour of a note: plain values plus the mods' customData.
static func _note_data(n: Dictionary, x: float, y: float, c: int, d: int) -> Dictionary:
	var a := float(n.get("a", 0.0))
	if d >= 1000:
		a = -float(d - 1000)  # precise angle, clockwise from "down"
		d = 1
	var out := {"x": _lane(x), "y": _lane(y), "c": c, "d": d, "a": a}
	var cd: Dictionary = n.get("customData", n.get("_customData", {}))
	var pos: Variant = cd.get("coordinates", cd.get("_position"))
	if pos is Array and (pos as Array).size() >= 2:
		out["x"] = float(pos[0]) + 2.0
		out["y"] = float(pos[1])
	if cd.has("_cutDirection"):
		out["d"] = 1
		out["a"] = float(cd["_cutDirection"])
	var col: Variant = cd.get("color", cd.get("_color"))
	if col is Array and (col as Array).size() >= 3:
		out["col"] = Color(float(col[0]), float(col[1]), float(col[2]))
	var mod := _mod(cd)
	if not mod.is_empty():
		out["mod"] = mod
	return out


static func _wall_data(w: Dictionary, x: float, y: float, width: float, height: float) -> Dictionary:
	var out := {"x": _lane(x), "y": y, "w": width, "h": height}
	if width >= 1000.0:
		out["w"] = width / 1000.0 - 1.0
	var cd: Dictionary = w.get("customData", w.get("_customData", {}))
	var pos: Variant = cd.get("coordinates", cd.get("_position"))
	if pos is Array and (pos as Array).size() >= 2:
		out["x"] = float(pos[0]) + 2.0
		out["y"] = float(pos[1])
	var size: Variant = cd.get("size", cd.get("_scale"))
	if size is Array and (size as Array).size() >= 2:
		out["w"] = width if size[0] == null else float(size[0])
		out["h"] = height if size[1] == null else float(size[1])
	var col: Variant = cd.get("color", cd.get("_color"))
	if col is Array and (col as Array).size() >= 3:
		out["col"] = Color(float(col[0]), float(col[1]), float(col[2]))
	var mod := _mod(cd)
	if not mod.is_empty():
		out["mod"] = mod
	return out


# Converts v2 / v3 / v4 beatmaps into the v4-style layout the game reads.
static func normalize(m: Dictionary) -> Dictionary:
	if m.has("colorNotesData"):
		return m
	var o := {"colorNotes": [], "colorNotesData": [], "bombNotes": [], "bombNotesData": [],
		"obstacles": [], "obstaclesData": [], "arcs": [], "arcsData": [], "chains": [], "chainsData": []}
	var index: Dictionary = {}
	if m.has("_notes"):
		for n in m["_notes"]:
			var t := int(n.get("_type", 0))
			var b := float(n.get("_time", 0))
			var x := int(n.get("_lineIndex", 0))
			var y := int(n.get("_lineLayer", 0))
			var data := _note_data(n, x, y, t, int(n.get("_cutDirection", 8)))
			if t == 3:
				o["bombNotes"].append({"b": b, "i": o["bombNotesData"].size()})
				o["bombNotesData"].append(data)
			elif t == 0 or t == 1:
				index[_key(b, x, y, t)] = o["colorNotes"].size()
				o["colorNotes"].append({"b": b, "i": o["colorNotesData"].size()})
				o["colorNotesData"].append(data)
		for w in m.get("_obstacles", []):
			var wt := int(w.get("_type", 0))
			var ly := 0.0 if wt == 0 else 2.0
			var hgt := 5.0 if wt == 0 else 3.0
			if wt == 2:
				ly = float(w.get("_lineLayer", 0))
				hgt = float(w.get("_height", 5))
			elif wt >= 4001:
				ly = float((wt - 4001) % 1000) / 200.0
				hgt = float((wt - 4001) / 1000) / 200.0
			elif wt >= 1000:
				ly = 0.0
				hgt = float(wt - 1000) / 200.0
			o["obstacles"].append({"b": float(w.get("_time", 0)), "i": o["obstaclesData"].size()})
			var wd := _wall_data(w, int(w.get("_lineIndex", 0)), ly, float(w.get("_width", 1)), hgt)
			wd["d"] = float(w.get("_duration", 1))
			o["obstaclesData"].append(wd)
		for s in m.get("_sliders", []):
			var col := int(s.get("_colorType", 0))
			o["arcs"].append({"hb": float(s.get("_headTime", 0)), "tb": float(s.get("_tailTime", 0)), "ai": o["arcsData"].size()})
			o["arcsData"].append({"m": float(s.get("_headControlPointLengthMultiplier", 1.0)),
				"tm": float(s.get("_tailControlPointLengthMultiplier", 1.0)), "mode": int(s.get("_sliderMidAnchorMode", 0)),
				"h": _note_data(s, int(s.get("_headLineIndex", 0)), int(s.get("_headLineLayer", 0)), col, int(s.get("_headCutDirection", 8))),
				"t": _note_data(s, int(s.get("_tailLineIndex", 0)), int(s.get("_tailLineLayer", 0)), col, int(s.get("_tailCutDirection", 8)))})
		return o
	var custom: Dictionary = m.get("customData", {})
	var real_notes: Array = m.get("colorNotes", [])
	var notes_v3: Array = real_notes + custom.get("fakeColorNotes", []).map(_faked)
	var bombs_v3: Array = m.get("bombNotes", []) + custom.get("fakeBombNotes", []).map(_faked)
	var walls_v3: Array = m.get("obstacles", []) + custom.get("fakeObstacles", []).map(_faked)
	var chains_v3: Array = m.get("burstSliders", []) + custom.get("fakeBurstSliders", []).map(_faked)
	for n in notes_v3:
		var b := float(n.get("b", 0))
		var x := int(n.get("x", 0))
		var y := int(n.get("y", 0))
		var c := int(n.get("c", 0))
		index[_key(b, x, y, c)] = o["colorNotes"].size()
		o["colorNotes"].append({"b": b, "i": o["colorNotesData"].size()})
		o["colorNotesData"].append(_note_data(n, x, y, c, int(n.get("d", 8))))
	for n in bombs_v3:
		o["bombNotes"].append({"b": float(n.get("b", 0)), "i": o["bombNotesData"].size()})
		o["bombNotesData"].append(_note_data(n, int(n.get("x", 0)), int(n.get("y", 0)), 0, 8))
	for w in walls_v3:
		var wd := _wall_data(w, int(w.get("x", 0)), float(w.get("y", 0)), float(w.get("w", 1)), float(w.get("h", 5)))
		wd["d"] = float(w.get("d", 1))
		o["obstacles"].append({"b": float(w.get("b", 0)), "i": o["obstaclesData"].size()})
		o["obstaclesData"].append(wd)
	for s in chains_v3:
		var hi: int = index.get(_key(float(s.get("b", 0)), int(s.get("x", 0)), int(s.get("y", 0)), int(s.get("c", 0))), -1)
		if hi < 0:
			continue
		o["chains"].append({"hb": float(s.get("b", 0)), "tb": float(s.get("tb", 0)), "i": hi, "ci": o["chainsData"].size()})
		var cd3: Dictionary = s.get("customData", {})
		var chain := {"tx": int(s.get("tx", 0)), "ty": int(s.get("ty", 0)), "c": int(s.get("sc", 3)), "s": float(s.get("s", 1.0)), "mod": _mod(cd3)}
		var tail_at: Variant = cd3.get("tailCoordinates")
		if tail_at is Array:
			chain["tx"] = float(tail_at[0]) + 2.0
			chain["ty"] = float(tail_at[1])
		o["chainsData"].append(chain)
	for s in m.get("sliders", []):
		var c2 := int(s.get("c", 0))
		var head := _note_data({}, int(s.get("x", 0)), int(s.get("y", 0)), c2, int(s.get("d", 8)))
		var tail := _note_data({}, int(s.get("tx", 0)), int(s.get("ty", 0)), c2, int(s.get("tc", 8)))
		var hi2: int = index.get(_key(float(s.get("b", 0)), int(s.get("x", 0)), int(s.get("y", 0)), c2), -1)
		var ti2: int = index.get(_key(float(s.get("tb", 0)), int(s.get("tx", 0)), int(s.get("ty", 0)), c2), -1)
		if hi2 >= 0:
			head = o["colorNotesData"][o["colorNotes"][hi2]["i"]]
		if ti2 >= 0:
			tail = o["colorNotesData"][o["colorNotes"][ti2]["i"]]
		var cd4: Dictionary = s.get("customData", {})
		for pair in [["coordinates", head], ["tailCoordinates", tail]]:
			var at: Variant = cd4.get(pair[0])
			if at is Array:
				pair[1]["x"] = float(at[0]) + 2.0
				pair[1]["y"] = float(at[1])
		var tint: Variant = cd4.get("color")
		if tint is Array and (tint as Array).size() >= 3:
			head = head.duplicate()
			head["col"] = Color(float(tint[0]), float(tint[1]), float(tint[2]))
		o["arcs"].append({"hb": float(s.get("b", 0)), "tb": float(s.get("tb", 0)), "ai": o["arcsData"].size()})
		o["arcsData"].append({"m": float(s.get("mu", 1.0)), "tm": float(s.get("tmu", 1.0)), "mode": int(s.get("m", 0)), "h": head, "t": tail, "mod": _mod(cd4)})
	return o


static func _faked(o: Dictionary) -> Dictionary:
	var out := o.duplicate()
	var cd: Dictionary = (o.get("customData", {}) as Dictionary).duplicate()
	cd["_fake"] = true
	out["customData"] = cd
	return out
