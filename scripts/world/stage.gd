class_name Stage
extends Node3D
# What a map adds to the tunnel: its own scenery (primitive shapes placed by the mapper)
# and swinging spotlights driven by the rotation events of the newer light system.

const UNIT := 0.6          # one lane of the map in metres
const MAX_PIECES := 800
const SETS := 5            # one set of spotlights per light group
const BEAMS := 4           # beams in a set: two on each side

var _scenery: Node3D
var _spot_root: Node3D
var _beams: Array = []     # {node, mat, set, side, base, tracks: [turn x, turn y, move x, move y, move z]}
var _moving: Array = []    # geometry that follows a track


func clear() -> void:
	if _scenery:
		_scenery.queue_free()
		_scenery = null
	if _spot_root:
		_spot_root.queue_free()
		_spot_root = null
	_beams = []
	_moving = []


# ---------------------------------------------------------------- scenery

static func _vec(v: Variant, fallback: Vector3) -> Vector3:
	if v is Array and (v as Array).size() >= 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return fallback


static func _mesh(type: String) -> Mesh:
	match type.to_lower():
		"cube":
			return BoxMesh.new()
		"sphere":
			var s := SphereMesh.new()
			s.radius = 0.5
			s.height = 1.0
			s.radial_segments = 16
			s.rings = 8
			return s
		"cylinder":
			var c := CylinderMesh.new()
			c.top_radius = 0.5
			c.bottom_radius = 0.5
			c.height = 2.0
			c.radial_segments = 16
			return c
		"capsule":
			var k := CapsuleMesh.new()
			k.radius = 0.5
			k.height = 2.0
			return k
		"plane":
			var p := PlaneMesh.new()
			p.size = Vector2(10, 10)
			return p
		"quad":
			return QuadMesh.new()
		"triangle":
			var t := PrismMesh.new()
			t.size = Vector3(1, 1, 0.02)
			return t
	return null


static func _material(spec: Variant, named: Dictionary) -> StandardMaterial3D:
	var d: Dictionary = {}
	if spec is String:
		d = named.get(spec, {})
	elif spec is Dictionary:
		d = spec
	var shader := str(d.get("shader", d.get("_shader", "Standard")))
	var col := Color(0.5, 0.5, 0.55)
	var c: Variant = d.get("color", d.get("_color"))
	if c is Array and (c as Array).size() >= 3:
		col = Color(float(c[0]), float(c[1]), float(c[2]), float(c[3]) if (c as Array).size() > 3 else 1.0)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col.r, col.g, col.b, 1.0)
	if shader.contains("Light") or shader.contains("Glow"):
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.emission_enabled = true
		m.emission = Color(col.r, col.g, col.b)
		m.emission_energy_multiplier = clampf(col.a, 0.2, 3.0) * 1.5
	else:
		m.roughness = 0.5
		m.metallic = 0.3
	return m


# items: the map's environment list; named: its material table
func build_scenery(items: Array, named: Dictionary) -> int:
	_scenery = Node3D.new()
	add_child(_scenery)
	var count := 0
	for it in items:
		if count >= MAX_PIECES or not (it is Dictionary):
			continue
		var g: Variant = it.get("geometry", it.get("_geometry"))
		if not (g is Dictionary):
			continue  # changes to another game's own objects: nothing to apply them to
		var mesh := _mesh(str(g.get("type", g.get("_type", ""))))
		if mesh == null:
			continue
		var node := MeshInstance3D.new()
		node.mesh = mesh
		node.material_override = _material(g.get("material", g.get("_material")), named)
		# version 2 counts positions in lanes, version 3 in metres
		var old: bool = it.has("_geometry")
		var pos := _vec(it.get("position", it.get("localPosition", it.get("_position", it.get("_localPosition")))), Vector3.ZERO)
		if old:
			pos *= UNIT
		var rot := _vec(it.get("rotation", it.get("localRotation", it.get("_rotation", it.get("_localRotation")))), Vector3.ZERO)
		var size := _vec(it.get("scale", it.get("_scale")), Vector3.ONE)
		# the map's forward axis points the other way than Godot's
		node.position = Vector3(pos.x, pos.y, -pos.z)
		node.rotation_degrees = Vector3(-rot.x, -rot.y, rot.z)
		node.scale = size
		_scenery.add_child(node)
		count += 1
		var track: Variant = it.get("track", it.get("_track"))
		if track != null:
			_moving.append({"node": node, "tracks": track if track is Array else [track], "old": old,
				"pos": node.position, "rot": rot, "size": size})
	return count


# geometry on an animated track
func animate(mods: RefCounted, now: float) -> void:
	for m in _moving:
		var v: Dictionary = mods.sample(m["tracks"], {}, 0.5, now)
		var node: MeshInstance3D = m["node"]
		var unit := UNIT if bool(m["old"]) else 1.0
		var pos: Vector3 = m["pos"]
		for key in ["position", "localPosition"]:
			if v.has(key):
				var p: PackedFloat32Array = v[key]
				pos = Vector3(p[0], p[1], -p[2]) * unit
		if v.has("offsetPosition"):
			var o: PackedFloat32Array = v["offsetPosition"]
			pos = (pos if not bool(m["old"]) else Vector3.ZERO) + Vector3(o[0], o[1], -o[2]) * unit
		var rot: Vector3 = m["rot"]
		for key in ["rotation", "localRotation", "offsetWorldRotation"]:
			if v.has(key):
				var r: PackedFloat32Array = v[key]
				rot = Vector3(r[0], r[1], r[2])
		var size: Vector3 = m["size"]
		if v.has("scale"):
			var s: PackedFloat32Array = v["scale"]
			size = Vector3(s[0], s[1], s[2])
		node.position = pos
		node.rotation_degrees = Vector3(-rot.x, -rot.y, rot.z)
		node.scale = size.max(Vector3.ONE * 0.001)
		node.visible = not v.has("dissolve") or v["dissolve"][0] > 0.05


# ---------------------------------------------------------------- spotlights

# keys: [seconds, set, beam, axis, degrees, jump]
func build_spots(keys: Array) -> void:
	if keys.is_empty():
		return
	_spot_root = Node3D.new()
	add_child(_spot_root)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.55
	cone.bottom_radius = 0.04
	cone.height = 34.0
	cone.radial_segments = 10
	cone.rings = 1
	cone.cap_top = false
	cone.cap_bottom = false
	var used: Dictionary = {}
	for k in keys:
		used[int(k[1])] = true
	for s in SETS:
		if not used.has(s):
			continue
		for b in BEAMS:
			var side := -1.0 if b < 2 else 1.0
			var pivot := Node3D.new()
			pivot.position = Vector3(side * (6.4 + float(b % 2) * 1.6), 0.1, -14.0 - float(s) * 8.0 - float(b % 2) * 4.0)
			var beam := MeshInstance3D.new()
			beam.mesh = cone
			beam.position = Vector3(0, cone.height * 0.5, 0)
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat.albedo_color = Color(0, 0, 0, 0)
			beam.material_override = mat
			beam.visible = false
			pivot.add_child(beam)
			_spot_root.add_child(pivot)
			var tracks: Array = [[], [], [], [], []]
			for k in keys:
				if int(k[1]) == s and int(k[2]) == b:
					tracks[int(k[3])].append([float(k[0]), float(k[4]), bool(k[5])])
			_beams.append({"node": pivot, "beam": beam, "mat": mat, "set": s, "side": side, "base": pivot.position, "tracks": tracks})


static func _angle(track: Array, t: float) -> float:
	var prev_t := 0.0
	var prev_a := 0.0
	for k in track:
		var kt := float(k[0])
		if kt <= t:
			prev_t = kt
			prev_a = float(k[1])
			continue
		if bool(k[2]):
			return prev_a
		var w := clampf((t - prev_t) / maxf(kt - prev_t, 0.001), 0.0, 1.0)
		return lerpf(prev_a, float(k[1]), w * w * (3.0 - 2.0 * w))
	return prev_a


# colors / levels: what the five light groups show right now
func update(t: float, colors: Array, levels: Array) -> void:
	for b in _beams:
		var s := int(b["set"])
		var level := clampf(float(levels[s]), 0.0, 1.6)
		var beam: MeshInstance3D = b["beam"]
		beam.visible = level > 0.02
		if not beam.visible:
			continue
		var col: Color = colors[s]
		(b["mat"] as StandardMaterial3D).albedo_color = Color(col.r, col.g, col.b, 0.16 * level)
		var side := float(b["side"])
		var ax := deg_to_rad(_angle(b["tracks"][0], t))
		var ay := deg_to_rad(_angle(b["tracks"][1], t))
		var move := Vector3(_angle(b["tracks"][2], t), _angle(b["tracks"][3], t), -_angle(b["tracks"][4], t))
		(b["node"] as Node3D).position = (b["base"] as Vector3) + move.clamp(Vector3.ONE * -8.0, Vector3.ONE * 8.0)
		(b["node"] as Node3D).basis = Basis(Vector3.UP, -side * ay) * Basis(Vector3.RIGHT, -ax) * Basis(Vector3.BACK, side * 0.5)
