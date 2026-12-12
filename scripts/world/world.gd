class_name World
extends Node3D

## The scenery around the track (scenes/world) and how it reacts to the music.

@onready var game: Game = Game.instance
@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var tunnel_pivot: Node3D = $Tunnel
@onready var tunnel_content: Node3D = $Tunnel/Content
@onready var storm_root: Node3D = $Storm
@onready var haze: Sprite3D = $Tunnel/Content/Haze
@onready var fog_env: Environment = $WorldEnvironment.environment
@onready var env_tunnel: Environment = $WorldEnvironment.environment
@onready var runway_mat: ShaderMaterial = $Tunnel/Content/Runway.material_override
@onready var beam_mat: StandardMaterial3D = $Tunnel/Content/Beam.material_override
@onready var dust_node: MultiMeshInstance3D = $Tunnel/Content/Dust
@onready var dust_mat: ShaderMaterial = $Tunnel/Content/Dust.material_override
@onready var bolt_mesh: ImmediateMesh = $Tunnel/Content/Bolt.mesh

@export var env_storm: Environment
@export var mist_mat: StandardMaterial3D
@export var ring_mat: StandardMaterial3D
@export var deco_mat: StandardMaterial3D
@export var rod_mats: Array[StandardMaterial3D] = []

var rings: Array[MeshInstance3D] = []
var bars: Array[MeshInstance3D] = []
var lasers: Array[Node3D] = []
var deco: Array[Node3D] = []
var light_nodes: Array = []  # [node, own material, light group]

var dust_offset := 0.0
var bolt_timer := 0.0


# light effects colour the glass and its borders for a moment
func _runway_flash(col: Color, amount: float) -> void:
	runway_mat.set_shader_parameter("flash_col", col)
	runway_mat.set_shader_parameter("flash", amount)


# mist, beam and frame edges take the colour of the map's light
func _effects_light(col: Color, flash: float, level: float) -> void:
	if game.lights.light_gain * Settings.light_user < 1.0:  # dimmed lights: calm flashes, but the mist stays
		level = maxf(level, 0.5)
		flash *= game.lights.light_gain * Settings.light_user
	mist_mat.albedo_color = Color(col.r, col.g, col.b, (0.08 + 0.07 * level + 0.07 * flash) * game.motion.fx_level)
	beam_mat.albedo_color = Color(col.r, col.g, col.b, (0.2 + 0.35 * level + 0.45 * flash) * game.lights.light_gain * Settings.light_user)
	fog_env.fog_light_color = col * (0.07 + 0.09 * level + 0.08 * flash)
	if deco_mat:  # a hint of the light colour, so the pylons show against a dark sky
		deco_mat.albedo_color = Color(0.05, 0.045, 0.085) + Color(col.r, col.g, col.b, 0.0) * 0.09
	if dust_mat:
		dust_mat.set_shader_parameter("tint", col)


func _cycle_theme() -> void:
	Palette.theme = (Palette.theme + 1) % 2
	_apply_theme()
	Settings._save_settings()


func _animate_storm(delta: float) -> void:
	env_storm.sky_rotation.y += delta * 0.004


func _animate_world(delta: float) -> void:
	var playing := game.state == Const.State.PLAYING
	if Palette.theme == 1:
		_animate_storm(delta)
		return
	var beat := maxf(game.timing._beat_at(game.song_t) if playing else game.song_t / game.timing.spb, 0.0)
	var phase := fmod(beat, 1.0)
	var beat_i := int(floorf(beat))
	var pulse := pow(1.0 - phase, 3.0) if playing else 0.0
	ring_mat.emission_energy_multiplier = 1.0 + 3.0 * pulse
	var speed := game.timing._njs_now(game.song_t) * 0.5 if playing else 2.0
	var lit := playing and game.lights._has_lights()
	game.lights._set_light_mode(lit)
	if tunnel_pivot:
		var target := 0.0
		if playing and not game.playfield.live_notes.is_empty():
			target = float(game.playfield.live_notes[0].get("yaw", 0.0))
		tunnel_pivot.rotation.y = lerp_angle(tunnel_pivot.rotation.y, target, 1.0 - exp(-5.0 * delta))
	for r in rings:
		r.position.z += speed * delta
		if r.position.z > 6.0:
			r.position.z -= 14.0 * 8.0
	var t_sec := maxf(game.song_t, 0.0) if playing else Time.get_ticks_msec() / 1000.0
	var scheme := (beat_i / 8) % 2
	for k in 2:
		var rc := Palette.COLORS[(k + scheme) % 2].lerp(Color.WHITE, 0.25)
		rod_mats[k].emission = rc
		rod_mats[k].albedo_color = rc
		rod_mats[k].emission_energy_multiplier = 1.2 + (4.0 * pulse if playing else 1.0)
	var haze_col := Palette.COLORS[(1 + scheme) % 2]
	haze.modulate = Color(haze_col.r, haze_col.g * 0.8 + 0.1, haze_col.b, 0.45 + 0.35 * pulse)
	_effects_light(haze_col, pulse * 0.35, 0.3)
	bolt_timer -= delta
	if bolt_timer <= 0.0:
		bolt_timer = randf_range(0.06, 0.3)
		bolt_mesh.clear_surfaces()
		if playing and scheme == 1 and not lit:
			for k in 2:
				var side := 1.0 if randf() < 0.5 else -1.0
				var p := Vector3(side * randf_range(4.0, 8.0), randf_range(0.5, 6.0), -randf_range(8.0, 60.0))
				var dir := Vector3(-side * randf_range(0.1, 0.5), randf_range(-0.6, 0.6), randf_range(-0.3, 0.3)).normalized()
				bolt_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
				bolt_mesh.surface_add_vertex(p)
				for s in 9:
					dir = (dir + Vector3(randf_range(-0.6, 0.6), randf_range(-0.6, 0.6), randf_range(-0.4, 0.4))).normalized()
					p += dir * randf_range(0.4, 1.0)
					bolt_mesh.surface_add_vertex(p)
				bolt_mesh.surface_end()
	dust_offset = fmod(dust_offset + speed * 0.45 * delta, 60.0)
	dust_mat.set_shader_parameter("offset", dust_offset)
	for piece in deco:
		piece.position.z += speed * delta
		if piece.position.z > 6.0:
			piece.position.z -= 9.0 * 11.0
	for rod in lasers:
		rod.position.z += speed * 1.4 * delta * (game.lights._side_speed(0 if rod.position.x < 0.0 else 1) if lit else 1.0)
		if rod.position.z > 6.0:
			rod.position.z -= 160.0
	for i in bars.size():
		var on := ((i + beat_i) % 2 == 0)
		var col := Palette.COLORS[0] if on else Palette.COLORS[1]
		if not lit:
			var m := bars[i].material_override as StandardMaterial3D
			m.emission = col
			m.albedo_color = col
			m.emission_energy_multiplier = 0.2 + (3.0 * pulse if playing else 0.5)
		bars[i].position.z += speed * delta
		if bars[i].position.z > 4.0:
			bars[i].position.z -= 90.0
	if lit:
		game.lights._update_lights()


func _ready() -> void:
	for node in $Tunnel/Content/Rings.get_children():
		rings.append(node as MeshInstance3D)
	for node in $Tunnel/Content/Bars.get_children():
		bars.append(node as MeshInstance3D)
	for node in $Tunnel/Content/Rods.get_children():
		lasers.append(node as Node3D)
	for node in $Tunnel/Content/Pylons.get_children():
		deco.append(node as Node3D)
	# a mesh takes part in the light show by being in one of the groups light_0 ... light_4
	for group in 5:
		for node in tunnel_content.find_children("*", "MeshInstance3D", true, false):
			if node.is_in_group("light_%d" % group):
				light_nodes.append([node, (node as MeshInstance3D).material_override, group])


func _apply_theme() -> void:
	Palette.theme = clampi(Palette.theme, 0, 1)
	var pal: Array = Palette.PALETTES[Palette.theme]
	Palette.COLORS[0] = Palette.map_colors.get("left", pal[0])
	Palette.COLORS[1] = Palette.map_colors.get("right", pal[1])
	Palette.env_col[0] = Palette.map_colors.get("env_left", Palette.COLORS[0])
	Palette.env_col[1] = Palette.map_colors.get("env_right", Palette.COLORS[1])
	Palette.wall_color = Palette.map_colors.get("wall", Color(1.0, 0.1, 0.15))
	var rcol: Color = Palette.map_colors.get("env_right", Color(0.25, 0.4, 1.0))
	ring_mat.albedo_color = rcol
	ring_mat.emission = rcol
	var storm := Palette.theme == 1
	tunnel_content.visible = not storm
	storm_root.visible = storm
	world_env.environment = env_storm if storm else env_tunnel
	for c in 2:
		var col: Color = Palette.COLORS[c]
		game.playfield.mats[c].set_shader_parameter("tint", col)
		var bl: StandardMaterial3D = game.player.saber_mats[c][0]
		bl.albedo_color = Color(col.r, col.g, col.b, 0.5)
		bl.emission = col
		var gd: StandardMaterial3D = game.player.saber_mats[c][1]
		gd.albedo_color = col
		gd.emission = col
