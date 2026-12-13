class_name Telemetry
extends Node

## Recording of every VR song for later analysis:
## user://vr_frames.csv  : controller pose and saber base/tip every frame
## user://vr_events.csv  : one row per note (hit / miss / wrong colour / wrong direction / bomb)

@onready var game: Game = Game.instance

# ---------------------------------------------------------------- telemetry (VR only)
# user://vr_frames.csv  : controller pose and saber base/tip every frame
# user://vr_events.csv  : one row per note (hit / miss / wrong colour / wrong direction / bomb)

var tele_f: FileAccess
var tele_ev: FileAccess
var tele_n := 0


func tele_open() -> void:
	tele_close()
	tele_f = FileAccess.open("user://vr_frames.csv", FileAccess.WRITE)
	tele_ev = FileAccess.open("user://vr_events.csv", FileAccess.WRITE)
	if tele_f == null or tele_ev == null:
		return
	tele_ev.store_line("# cal0=%s cal1=%s njs=%.1f diff=%s" % [Settings.sab_cal[0], Settings.sab_cal[1], game.timing.NJS, game.diff_name])
	tele_f.store_line("t,hx,hy,hz,c0x,c0y,c0z,c0qx,c0qy,c0qz,c0qw,b0x,b0y,b0z,t0x,t0y,t0z,c1x,c1y,c1z,c1qx,c1qy,c1qz,c1qw,b1x,b1y,b1z,t1x,t1y,t1z")
	tele_ev.store_line("t,outcome,kind,note_c,dir,nx,ny,nz,bd0,bd1,msp0,msp1,off0x,off0y,off0z,off1x,off1y,off1z,tp0,tp1,used")
	tele_n = 0


func tele_close() -> void:
	if tele_f:
		tele_f.close()
		tele_f = null
	if tele_ev:
		tele_ev.close()
		tele_ev = null


func tele_frame() -> void:
	if tele_f == null:
		return
	var h := game.player.cam.global_position
	var row := "%.4f,%.3f,%.3f,%.3f" % [game.song_t, h.x, h.y, h.z]
	for c in 2:
		var x := game.player.xr_ctrl[c].global_transform
		var q := Quaternion(x.basis.orthonormalized())
		var bs := game.player.blade_base(c)
		var tp := game.player.blade_tip(c)
		row += ",%.4f,%.4f,%.4f,%.5f,%.5f,%.5f,%.5f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f" % [x.origin.x, x.origin.y, x.origin.z, q.x, q.y, q.z, q.w, bs.x, bs.y, bs.z, tp.x, tp.y, tp.z]
	tele_f.store_line(row)
	tele_n += 1
	if tele_n % 90 == 0:
		tele_f.flush()
		if tele_ev:
			tele_ev.flush()


func tele_note(n: Dictionary, outcome: String, used: int) -> void:
	if tele_ev == null:
		return
	var nd: Node3D = n["node"]
	var bd: Array = n.get("bd", [9.0, 9.0])
	var ms: Array = n.get("msp", [0.0, 0.0])
	var of: Array = n.get("off", [Vector3.ZERO, Vector3.ZERO])
	var tpp: Array = n.get("tp", [0.0, 0.0])
	tele_ev.store_line("%.3f,%s,%d,%d,%d,%.3f,%.3f,%.3f,%.3f,%.3f,%.2f,%.2f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.2f,%.2f,%d" % [
		game.song_t, outcome, int(n["kind"]), int(n["c"]), int(n["d"]), nd.position.x, nd.position.y, nd.position.z,
		bd[0], bd[1], ms[0], ms[1], of[0].x, of[0].y, of[0].z, of[1].x, of[1].y, of[1].z, tpp[0], tpp[1], used])

