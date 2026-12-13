class_name Chart
extends Node

## The objects of the loaded difficulty as plain data: notes, bombs, chain links, walls, arcs.

@onready var game: Game = Game.instance

var notes: Array[Dictionary] = []
var walls: Array[Dictionary] = []
var arcs: Array[Dictionary] = []


# the block at the start of an arc or chain, empty if it starts in the open
func _head_note(t: float, h: Dictionary) -> Dictionary:
	for n in notes:
		if int(n["kind"]) == Const.Kind.NOTE and absf(float(n["t"]) - t) < 0.03 and int(n["c"]) == int(h["c"]) \
				and is_equal_approx(float(n["x"]), float(h["x"])) and is_equal_approx(float(n["y"]), float(h["y"])):
			return n
	return {}


# a fake or untouchable object: shown, never judged
func is_inert(n: Dictionary) -> bool:
	var mod: Variant = n.get("mod")
	return mod != null and (bool((mod as Dictionary).get("fake", false)) or bool((mod as Dictionary).get("ghost", false)))


func _arc_end(d: Dictionary) -> Dictionary:
	return {"x": float(d.get("x", 0)), "y": float(d.get("y", 0)), "d": int(d.get("d", 8)), "a": float(d.get("a", 0.0)), "col": d.get("col"), "mod": d.get("mod"),
		"c": 1 if game.song.song_mode == "OneSaber" else int(d.get("c", 0))}


# one end of a chain or arc, from a note's position entry (colorNotesData)
func _note_end(dd: Dictionary) -> Dictionary:
	return {"x": float(dd.get("x", 0)), "y": float(dd.get("y", 0)), "a": float(dd.get("a", 0.0)), "col": dd.get("col"), "mod": dd.get("mod"),
		"c": 1 if game.song.song_mode == "OneSaber" else int(dd.get("c", 0)), "d": int(dd.get("d", 0))}


# notes, walls and arcs of a loaded beatmap
func build(m: Dictionary) -> void:
	notes.clear()
	walls.clear()
	arcs.clear()
	var cd: Array = m.get("colorNotesData", [])
	var raw: Array[Dictionary] = []
	for e in m.get("colorNotes", []):
		var idx := int(e.get("i", 0))
		var dd: Dictionary = cd[idx] if idx < cd.size() else {}
		raw.append({"t": game.timing.beat_to_sec(float(e["b"])), "x": float(dd.get("x", 0)), "y": float(dd.get("y", 0)), "a": float(dd.get("a", 0.0)), "col": dd.get("col"), "mod": dd.get("mod"),
			"c": 1 if game.song.song_mode == "OneSaber" else int(dd.get("c", 0)), "d": int(dd.get("d", 0)), "kind": Const.Kind.NOTE, "node": null, "scale": 1.0})
	for r in raw:
		notes.append(r.duplicate())
	var bd: Array = m.get("bombNotesData", [])
	for e in m.get("bombNotes", []):
		var idx := int(e.get("i", 0))
		var dd: Dictionary = bd[idx] if idx < bd.size() else {}
		notes.append({"t": game.timing.beat_to_sec(float(e["b"])), "x": float(dd.get("x", 0)), "y": float(dd.get("y", 0)),
			"c": 0, "d": 8, "kind": Const.Kind.BOMB, "node": null, "scale": 1.0, "col": dd.get("col"), "mod": dd.get("mod")})
	var chd: Array = m.get("chainsData", [])
	for e in m.get("chains", []):
		var head_i := int(e.get("i", 0))
		if head_i >= cd.size():
			continue
		var h: Dictionary = _note_end(cd[head_i])
		var dd: Dictionary = chd[int(e.get("ci", 0))] if int(e.get("ci", 0)) < chd.size() else {}
		var links := maxi(int(dd.get("c", 3)) - 1, 1)
		var t0 := game.timing.beat_to_sec(float(e["hb"]))
		var t1 := game.timing.beat_to_sec(float(e["tb"]))
		var p0 := game.timing.grid_pos(float(h["x"]), float(h["y"]))
		var p1 := game.timing.grid_pos(float(dd.get("tx", h["x"])), float(dd.get("ty", h["y"])))
		# the chain curves out of the head's cut direction; "s" squeezes it along that curve
		var cut_dir := game.timing.cut_dir(h)
		if cut_dir == Vector2.ZERO:
			cut_dir = Vector2(0, -1)
		var ctrl := p0 + cut_dir * p0.distance_to(p1) * 0.5
		var squish := float(dd.get("s", 1.0))
		if squish <= 0.0:
			squish = 1.0
		var base_dir := game.timing.dir_vecs[clampi(int(h["d"]), 0, 8)]
		var first_block := _head_note(t0, h)
		var chain_links: Array = []
		var chain_mod: Variant = dd.get("mod")
		if chain_mod == null or (chain_mod as Dictionary).is_empty():
			chain_mod = cd[head_i].get("mod")
		for k in range(1, links + 1):
			var f := float(k) / float(links)
			var u := f * squish
			var p := p0 * (1.0 - u) * (1.0 - u) + ctrl * 2.0 * (1.0 - u) * u + p1 * u * u
			var tangent := (ctrl - p0) * 2.0 * (1.0 - u) + (p1 - ctrl) * 2.0 * u
			var turn := float(h["a"]) if base_dir == Vector2.ZERO or tangent == Vector2.ZERO else rad_to_deg(base_dir.angle_to(tangent))
			notes.append({"t": lerpf(t0, t1, f) + 0.012 * float(k), "x": 0, "y": 0, "px": p.x, "py": p.y,
				"c": int(h["c"]), "d": int(h["d"]), "a": turn, "col": h["col"], "mod": chain_mod, "kind": Const.Kind.LINK, "node": null, "scale": 1.0})
			chain_links.append(notes[-1])
		if not first_block.is_empty():
			first_block["links"] = chain_links
	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["t"]) < float(b["t"]))
	game.tally.scorable = 0
	var cmb := 0
	var max_total := 0
	for n in notes:
		if int(n["kind"]) == Const.Kind.BOMB or is_inert(n):
			continue
		cmb += 1
		var mult := game.tally.multiplier(cmb)
		max_total += (115 if int(n["kind"]) == Const.Kind.NOTE else 20) * mult
	game.tally.scorable = max_total
	var od: Array = m.get("obstaclesData", [])
	for e in m.get("obstacles", []):
		var idx := int(e.get("i", 0))
		var dd: Dictionary = od[idx] if idx < od.size() else {}
		walls.append({"t": game.timing.beat_to_sec(float(e["b"])), "dur": game.timing.beat_to_sec(float(e["b"]) + float(dd.get("d", 1.0))) - game.timing.beat_to_sec(float(e["b"])),
			"x": float(dd.get("x", 0)), "y": float(dd.get("y", 0)), "col": dd.get("col"),
			"w": float(dd.get("w", 1)), "h": float(dd.get("h", 5)), "node": null, "mod": dd.get("mod")})
	walls.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["t"]) < float(b["t"]))
	var ad: Array = m.get("arcsData", [])
	for e in m.get("arcs", []):
		var da: Dictionary = ad[int(e.get("ai", 0))] if int(e.get("ai", 0)) < ad.size() else {}
		var head: Dictionary
		var tail: Dictionary
		if da.has("h"):
			head = _arc_end(da["h"])
			tail = _arc_end(da["t"])
		else:  # v4: the ends are note entries of the map; a 0 is left out of the file
			var hi := int(e.get("hi", 0))
			var ti := int(e.get("ti", 0))
			if hi >= cd.size() or ti >= cd.size():
				continue
			head = _note_end(cd[hi])
			tail = _note_end(cd[ti])
		var arc_mod: Variant = da.get("mod")
		if arc_mod == null or (arc_mod as Dictionary).is_empty():
			arc_mod = head.get("mod")
		arcs.append({"mod": arc_mod, "h": head, "t": tail, "hm": float(da.get("m", 1.0)), "tm": float(da.get("tm", 1.0)),
			"mode": int(da.get("mode", da.get("a", 0))), "t0": game.timing.beat_to_sec(float(e["hb"])), "t1": game.timing.beat_to_sec(float(e["tb"])), "node": null})
	arcs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["t0"]) < float(b["t0"]))
	for a in arcs:  # an arc that starts on a block only comes alive when that block is cut
		var first_block := _head_note(float(a["t0"]), a["h"])
		if not first_block.is_empty() and not is_inert(first_block):
			if not first_block.has("arcs"):
				first_block["arcs"] = []
			first_block["arcs"].append(a)
			a["needs_head"] = true

