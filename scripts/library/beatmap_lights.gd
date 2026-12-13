class_name BeatmapLights
extends RefCounted

## Reads what a beatmap file says about lights, spotlights and effects (basic events of v2 to v4
## and the grouped lights of v3 and v4). BeatmapFormat reads the rest.


static func _tinted(event: Array, custom: Variant) -> Array:
	var colour: Variant = null
	var extra: Dictionary = {}
	if custom is Dictionary:
		var col: Variant = custom.get("color", custom.get("_color"))
		if col is Array and (col as Array).size() >= 3:
			colour = Color(float(col[0]), float(col[1]), float(col[2]))
		for key in custom:  # ring, laser and fading settings of Chroma
			extra[str(key).trim_prefix("_")] = custom[key]
	event.append(colour)
	event.append(extra)
	return event


# how: 0 instant, 1 transition; colour 0 left, 1 right, 2 white
static func _group_event(out: Array, beat: float, group: int, c: int, how: int, s: float, strobe: float) -> void:
	if c < 0 or c > 2:
		return
	var value: int = [5, 1, 9][c]
	if how == 1:
		value += 3
	elif strobe > 0.0:
		value += 1
	if s <= 0.0 and how != 1:
		value = 0
	out.append([beat, group % 5, value, s, null, {"strobe": strobe} if strobe > 0.0 else {}])


# The newer grouped lights (v3 and v4), reduced to the basic kind so the tunnel can show them.
static func group_lights(m: Dictionary) -> Array:
	var out: Array = []
	for g in m.get("lightColorEventBoxGroups", []):
		for box in g.get("e", []):
			for ev in box.get("e", []):
				var how := int(ev.get("i", 0))
				if how != 2:
					_group_event(out, float(g.get("b", 0)) + float(ev.get("b", 0)), int(g.get("g", 0)),
						int(ev.get("c", 0)), how, float(ev.get("s", 1.0)), float(ev.get("f", 0)))
	var data: Array = m.get("lightColorEvents", [])
	for g in m.get("eventBoxGroups", []):
		if int(g.get("t", 0)) != 1:  # only the colour groups
			continue
		for box in g.get("e", []):
			for ev in box.get("l", []):
				var i := int(ev.get("i", 0))
				if i >= data.size() or int(data[i].get("p", 0)) == 1:
					continue
				var d: Dictionary = data[i]
				_group_event(out, float(g.get("b", 0)) + float(ev.get("b", 0)), int(g.get("g", 0)),
					int(d.get("c", 0)), 0 if int(d.get("e", 0)) == -1 else 1, float(d.get("b", 1.0)), float(d.get("f", 0)))
	return out


# One rotation step of a box, spread over the beams of a set: [beat, set, beam, axis, degrees, jump]
static func _spin(out: Array, group_beat: float, group: int, box: Dictionary, beat: float, data: Dictionary, axis: int, flip: bool) -> void:
	if int(data.get("p", 0)) == 1:
		return  # "extend": keep the previous position
	var turn := float(data.get("r", 0.0)) + 360.0 * float(data.get("l", 0))
	if int(data.get("o", data.get("d", 0))) == 2:
		turn = -turn
	for i in 4:
		# wave (1): the value is the total spread, step (2): the difference from light to light
		var delay := float(box.get("w", 0.0)) * (float(i) / 3.0 if int(box.get("d", 1)) == 1 else float(i))
		var extra := float(box.get("s", 0.0)) * (float(i) / 3.0 if int(box.get("t", 1)) == 1 else float(i))
		var angle := turn + extra
		out.append([group_beat + beat + delay, group % 5, i, axis, -angle if flip else angle, int(data.get("e", 0)) == -1])


# Spotlight rotations of the newer light system (version 3 and 4).
static func spin_events(m: Dictionary) -> Array:
	var out: Array = []
	for g in m.get("lightRotationEventBoxGroups", []):
		for box in g.get("e", []):
			for ev in box.get("l", []):
				_spin(out, float(g.get("b", 0)), int(g.get("g", 0)), box, float(ev.get("b", 0)), ev,
					int(box.get("a", 0)) % 2, int(box.get("r", 0)) == 1)
	var boxes: Array = m.get("lightRotationEventBoxes", [])
	var data: Array = m.get("lightRotationEvents", [])
	for g in m.get("eventBoxGroups", []):
		if int(g.get("t", 0)) != 2:
			continue
		for ref in g.get("e", []):
			var bi := int(ref.get("e", 0))
			if bi >= boxes.size():
				continue
			var box: Dictionary = boxes[bi]
			for ev in ref.get("l", []):
				var i := int(ev.get("i", 0))
				if i < data.size():
					_spin(out, float(g.get("b", 0)), int(g.get("g", 0)), box, float(ev.get("b", 0)), data[i],
						int(box.get("a", 0)) % 2, int(box.get("f", 0)) == 1)
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out


# Moving lamps (translation boxes): the same keys as rotations, axes 2-4 stand for x, y, z.
static func move_events(m: Dictionary) -> Array:
	var out: Array = []
	for grp in m.get("lightTranslationEventBoxGroups", []):
		for box in grp.get("e", []):
			for ev in box.get("l", []):
				if int(ev.get("p", 0)) == 1:
					continue
				for i in 4:
					var delay := float(box.get("w", 0.0)) * float(i) / 3.0
					out.append([float(grp.get("b", 0)) + float(ev.get("b", 0)) + delay, int(grp.get("g", 0)) % 5, i,
						2 + int(box.get("a", 0)) % 3, float(ev.get("t", 0.0)) * (-1.0 if int(box.get("r", 0)) == 1 else 1.0), false])
	var boxes: Array = m.get("lightTranslationEventBoxes", [])
	var data: Array = m.get("lightTranslationEvents", [])
	for grp in m.get("eventBoxGroups", []):
		if int(grp.get("t", 0)) != 3:
			continue
		for ref in grp.get("e", []):
			if int(ref.get("e", 0)) >= boxes.size():
				continue
			var box: Dictionary = boxes[int(ref.get("e", 0))]
			for ev in ref.get("l", []):
				var k := int(ev.get("i", 0))
				if k >= data.size() or int(data[k].get("p", 0)) == 1:
					continue
				for i in 4:
					var delay := float(box.get("w", 0.0)) * float(i) / 3.0
					out.append([float(grp.get("b", 0)) + float(ev.get("b", 0)) + delay, int(grp.get("g", 0)) % 5, i,
						2 + int(box.get("a", 0)) % 3, float(data[k].get("t", 0.0)) * (-1.0 if int(box.get("f", 0)) == 1 else 1.0), false])
	return out


# Lighting events: [beat, type, value, brightness]; type 5 switches the boost colours.
static func light_events(m: Dictionary) -> Array:
	var out: Array = []
	for e in m.get("_events", []):
		out.append(_tinted([float(e.get("_time", 0)), int(e.get("_type", 0)), int(e.get("_value", 0)), float(e.get("_floatValue", 1.0))], e.get("_customData", {})))
	for e in m.get("basicBeatmapEvents", []):
		out.append(_tinted([float(e.get("b", 0)), int(e.get("et", 0)), int(e.get("i", 0)), float(e.get("f", 1.0))], e.get("customData", {})))
	for e in m.get("colorBoostBeatmapEvents", []):
		out.append([float(e.get("b", 0)), 5, 1 if bool(e.get("o", false)) else 0, 1.0])
	var data: Array = m.get("basicEventsData", [])
	for e in m.get("basicEvents", []):
		var i := int(e.get("i", 0))
		if i < data.size():
			out.append([float(e.get("b", 0)), int(data[i].get("t", 0)), int(data[i].get("i", 0)), float(data[i].get("f", 1.0))])
	var boost: Array = m.get("colorBoostEventsData", [])
	for e in m.get("colorBoostEvents", []):
		var k := int(e.get("i", 0))
		if k < boost.size():
			out.append([float(e.get("b", 0)), 5, int(boost[k].get("b", 0)), 1.0])
	if not out.any(func(a: Array) -> bool: return a[1] < 5):
		out.append_array(group_lights(m))
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out


# float effect curves of the grouped lights: [beat, value]
static func fx_events(m: Dictionary) -> Array:
	var out: Array = []
	var values: Array = m.get("_fxEventsCollection", {}).get("_fl", [])
	for g in m.get("vfxEventBoxGroups", []):
		for box in g.get("e", []):
			for i in box.get("l", []):
				if int(i) < values.size():
					out.append([float(g.get("b", 0)) + float(values[int(i)].get("b", 0)), float(values[int(i)].get("v", 0))])
	var boxes: Array = m.get("fxEventBoxes", [])
	var data: Array = m.get("floatFxEvents", [])
	for g in m.get("eventBoxGroups", []):
		if int(g.get("t", 0)) != 4:
			continue
		for ref in g.get("e", []):
			if int(ref.get("e", 0)) >= boxes.size():
				continue
			for ev in ref.get("l", []):
				var i := int(ev.get("i", 0))
				if i < data.size():
					out.append([float(g.get("b", 0)) + float(ev.get("b", 0)), float(data[i].get("v", 0))])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out
