class_name VrMenu
extends Node3D

## The menu as a curved screen in the room, operated by pointing the sabers at it.

@onready var game: Game = Game.instance
@onready var ui_vp: SubViewport = $Screen
@onready var ui_quad: MeshInstance3D = $Panel
@onready var vr_pointers: Array[MeshInstance3D] = [$PointerLeft, $PointerRight]

var xr_click: Array[bool] = [false, false]
var xr_down: Array[bool] = [false, false]
var xr_release: Array[bool] = [false, false]
var ui_last := Vector2.ZERO
var ui_hover: Array[Vector2] = [Vector2(-1, -1), Vector2(-1, -1)]
var scroll_t := 0.0


func _curved_panel() -> ArrayMesh:
	# A slice of a cylinder: UI_QUAD.x is the length of the arc, UI_QUAD.y the height.
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var angle := Const.UI_QUAD.x / Const.UI_RADIUS
	for i in 49:
		var f := float(i) / 48.0
		var th := (f - 0.5) * angle
		for v in 2:
			verts.append(Vector3(sin(th) * Const.UI_RADIUS, (0.5 - float(v)) * Const.UI_QUAD.y, -cos(th) * Const.UI_RADIUS))
			uvs.append(Vector2(f, float(v)))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arr)
	return mesh


func _set_vr_menu_visible(on: bool) -> void:
	ui_quad.visible = on
	if on:
		for s in game.player.sabers:
			s.visible = true
	for p in vr_pointers:
		p.visible = false  # shown per frame while a blade points at the menu
	game.hud_view.vr_energy.visible = not on
	xr_down = [false, false]
	xr_click = [false, false]


func _vr_scroll(delta: float) -> void:
	# Thumbstick up/down scrolls the list under the pointer (mouse wheel events).
	scroll_t -= delta
	for i in 2:
		if ui_hover[i].x < 0.0:
			continue
		var y := game.player.xr_ctrl[i].get_vector2("primary").y
		if absf(y) < 0.45 or scroll_t > 0.0:
			continue
		scroll_t = 0.09
		var wb := InputEventMouseButton.new()
		wb.button_index = MOUSE_BUTTON_WHEEL_UP if y > 0.0 else MOUSE_BUTTON_WHEEL_DOWN
		wb.pressed = true
		wb.position = ui_hover[i]
		wb.global_position = ui_hover[i]
		wb.factor = 1.0
		ui_vp.push_input(wb)
		var wr := wb.duplicate() as InputEventMouseButton
		wr.pressed = false
		ui_vp.push_input(wr)


func _ui_event(i: int, pos: Vector2, pressed: bool, is_button: bool) -> void:
	if is_button:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = pressed
		mb.position = pos
		mb.global_position = pos
		mb.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		ui_vp.push_input(mb)
	else:
		var mm := InputEventMouseMotion.new()
		mm.position = pos
		mm.global_position = pos
		mm.relative = pos - ui_last
		mm.button_mask = MOUSE_BUTTON_MASK_LEFT if xr_down[i] else 0
		ui_vp.push_input(mm)
	ui_last = pos


func _update_vr_menu() -> void:
	var centre := ui_quad.global_position
	var half_angle := Const.UI_QUAD.x / Const.UI_RADIUS * 0.5
	if game.keyboard.blocks_menu():
		_drop_pointers()
		return
	for i in 2:
		var hand_xf := game.player._vr_saber_xf(i)  # point along the blade
		var o := hand_xf.origin
		var d := -hand_xf.basis.z.normalized()
		var reach := 3.0
		var hit := false
		var pos := Vector2.ZERO
		# ray against the cylinder, seen from inside: take the far solution
		var rel := o - centre
		var qa := d.x * d.x + d.z * d.z
		var qb := 2.0 * (rel.x * d.x + rel.z * d.z)
		var qc := rel.x * rel.x + rel.z * rel.z - Const.UI_RADIUS * Const.UI_RADIUS
		var disc := qb * qb - 4.0 * qa * qc
		if qa > 0.000001 and disc >= 0.0:
			var t := (-qb + sqrt(disc)) / (2.0 * qa)
			var p := rel + d * t
			var th := atan2(p.x, -p.z)
			if t > 0.0 and absf(th) <= half_angle and absf(p.y) <= Const.UI_QUAD.y * 0.5:
				hit = true
				reach = t
				pos = Vector2((th / (half_angle * 2.0) + 0.5) * Const.UI_SIZE.x, (0.5 - p.y / Const.UI_QUAD.y) * Const.UI_SIZE.y)
		vr_pointers[i].visible = hit
		ui_hover[i] = pos if hit else Vector2(-1, -1)
		if hit:
			vr_pointers[i].global_position = o + d * reach
			_ui_event(i, pos, false, false)
			if xr_click[i]:
				xr_click[i] = false
				xr_down[i] = true
				_ui_event(i, pos, true, true)
			if xr_down[i] and xr_release[i]:
				xr_down[i] = false
				xr_release[i] = false
				_ui_event(i, pos, false, true)
		else:
			xr_click[i] = false
			if xr_down[i]:
				xr_down[i] = false
				_ui_event(i, ui_last, false, true)
			xr_release[i] = false


# no pointing and no clicking; a button still held down is let go
func _drop_pointers() -> void:
	for i in 2:
		vr_pointers[i].visible = false
		ui_hover[i] = Vector2(-1, -1)
		xr_click[i] = false
		xr_release[i] = false
		if xr_down[i]:
			xr_down[i] = false
			_ui_event(i, ui_last, false, true)


func _ready() -> void:
	ui_vp.size = Vector2i(Const.UI_SIZE)
	ui_quad.mesh = _curved_panel()
	(ui_quad.material_override as StandardMaterial3D).albedo_texture = ui_vp.get_texture()
