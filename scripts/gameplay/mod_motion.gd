class_name ModMotion
extends Node

## Animations a mod map brings along: moving objects, moving player, fog and effect curves.

# some mod maps blow their scenery up without end, which Godot's transforms cannot hold
const FARTHEST := 1.0e5  # metres, also the largest scale

@onready var game: Game = Game.instance

var mods: ModTracks

var fx_keys: Array = []  # [time, value] of the maps effect curves
var fx_level := 1.0
var player_base: Dictionary = {}


# ---------------------------------------------------------------- mod maps

func load_mods(m: Dictionary) -> void:
	if mods == null:
		mods = ModTracks.new()
		mods.ease_func = Easing.apply_ease
	var events: Array = []
	for e in m.get("custom_events", []):
		var at := game.timing.beat_to_sec(float(e[0]))
		events.append([at, maxf(game.timing.beat_to_sec(float(e[0]) + 1.0) - at, 0.01), e[1], e[2]])
	mods.setup(events, m.get("point_defs", {}))
	fx_keys = m.get("fx", []).map(func(k: Array) -> Array: return [game.timing.beat_to_sec(float(k[0])), float(k[1])])
	fx_level = 1.0
	reset_player()


static func _unity_basis(v: Variant) -> Basis:
	return Basis.from_euler(Vector3(-deg_to_rad(float(v[0])), -deg_to_rad(float(v[1])), deg_to_rad(float(v[2]))), EULER_ORDER_YXZ)


func _own_keys(mod: Dictionary) -> Dictionary:
	if not mod.has("keys"):
		var out: Dictionary = {}
		var anim: Dictionary = mod.get("anim", {})
		for raw in anim:
			var prop: String = ModTracks.prop_name(str(raw))
			if ModTracks.DIMS.has(prop):
				out[prop] = mods.keys(anim[raw], int(ModTracks.DIMS[prop]))
		mod["keys"] = out
	return mod["keys"]


# Where an animated object is right now. "lane" is its place in the straight lane without animation.
func mod_state(mod: Dictionary, lane: Vector3, yaw: float, dt: float) -> Dictionary:
	var half := maxf(game.timing.jump_dist / game.timing.NJS + float(mod.get("offset", 0.0)) * game.timing.spb, 0.05)
	var life := clampf(0.5 - dt / (2.0 * half), 0.0, 1.0)
	var v: Dictionary = mods.sample(mod.get("track", []), _own_keys(mod), life, game.song_t)
	var pos := lane
	if mod.has("njs"):
		pos.z = -dt * float(mod["njs"])
	if v.has("time"):
		life = v["time"][0]
		pos.z = -(0.5 - life) * 2.0 * half * float(mod.get("njs", game.timing.NJS))
	if mod.has("flip"):  # appears in another lane and jumps over
		pos.x = lerpf(game.timing.grid_pos(float(mod["flip"]), 0.0).x, lane.x, smoothstep(0.0, 0.2, life))
	if v.has("definitePosition"):
		var d: PackedFloat32Array = v["definitePosition"]
		pos = Vector3(lane.x + d[0] * Const.SPACING, lane.y + d[1] * Const.SPACING, -d[2] * Const.SPACING)
	if v.has("offsetPosition"):
		var o: PackedFloat32Array = v["offsetPosition"]
		pos += Vector3(o[0], o[1], -o[2]) * Const.SPACING
	var world := game.timing.world_from_lane(pos, yaw)
	var turn := Basis.IDENTITY
	if mod.has("worldRot"):
		turn = _unity_basis(mod["worldRot"])
	if v.has("offsetWorldRotation"):
		turn = turn * _unity_basis(v["offsetWorldRotation"])
	world = Const.PIVOT + turn * (world - Const.PIVOT)
	var basis := turn * Basis(Vector3.UP, yaw)
	var roll := 0.0
	if mod.has("localRot"):
		basis = basis * _unity_basis(mod["localRot"])
		roll += deg_to_rad(float(mod["localRot"][2]))
	if v.has("localRotation"):
		basis = basis * _unity_basis(v["localRotation"])
		roll += deg_to_rad(float(v["localRotation"][2]))
	var size := Vector3.ONE
	if mod.has("scale"):
		size = Vector3(mod["scale"][0], mod["scale"][1], mod["scale"][2])
	if v.has("scale"):
		var k: PackedFloat32Array = v["scale"]
		size *= Vector3(k[0], k[1], k[2])
	var animated: bool = mod.has("anim") or mod.has("track") or mod.get("fake", false)
	return {"pos": world.clamp(Vector3.ONE * -FARTHEST, Vector3.ONE * FARTHEST), "basis": basis,
		"size": size.clamp(Vector3.ONE * 0.001, Vector3.ONE * FARTHEST), "roll": roll, "half": half, "values": v,
		"shown": clampf(v["dissolve"][0], 0.0, 1.0) if v.has("dissolve") else 1.0,
		"arrow": v["dissolveArrow"][0] if v.has("dissolveArrow") else 1.0,
		"solid": not v.has("interactable") or v["interactable"][0] >= 1.0,
		"visible": not animated or dt <= half}


func reset_player() -> void:
	if game.world.env_tunnel:
		game.world.env_tunnel.fog_density = 0.014
	for node in player_base:
		if is_instance_valid(node):
			(node as Node3D).transform = player_base[node]


# "AssignPlayerToTrack": the player rides along
func move_player() -> void:
	if mods == null or mods.player_events.is_empty() or game.state != Const.State.PLAYING:
		return
	var rig: Node3D = game.player.cam.get_parent() if game.player.cam.get_parent() == game.player.xr_origin else game.player.cam
	if not player_base.has(rig):
		player_base[rig] = rig.transform
	var home: Transform3D = player_base[rig]
	var v: Dictionary = mods.player(game.song_t)
	var shift := Vector3.ZERO
	for key in ["offsetPosition", "position", "localPosition"]:
		if v.has(key):
			shift += Vector3(v[key][0], v[key][1], -v[key][2]) * Const.SPACING
	var turn := Basis.IDENTITY
	for key in ["offsetWorldRotation", "localRotation", "rotation"]:
		if v.has(key):
			turn = turn * _unity_basis(v[key])
	rig.transform = Transform3D(turn * home.basis, home.origin + shift)


# effect curves of the map drive the mist, its fog animation the thickness of the air
func update_effects() -> void:
	var value := 1.0
	for k in fx_keys:
		if float(k[0]) > game.song_t:
			break
		value = clampf(0.6 + float(k[1]), 0.3, 2.0)
	fx_level = value
	var density := 0.014
	if mods and mods.fog_track != "":
		var v: Dictionary = {}
		mods.track_values(mods.fog_track, game.song_t, v)
		if v.has("attenuation"):
			density = 0.014 * clampf(v["attenuation"][0] / 0.002, 0.0, 5.0)
	game.world.env_tunnel.fog_density = density

