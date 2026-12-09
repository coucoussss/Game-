extends SceneTree
# Plan de trailer enregistre via Movie Maker de Godot :
#   godot --path . --write-movie out.avi --fixed-fps 30 --script core/TrailerShot.gd -- --level=X --mode=walk|menu --dur=4 [--torch] [--vhs]
# Les WARM premieres secondes (chargement / streaming) sont coupees au montage.
const WARM := 2.5
var w
var t := 0.0
var mode := "walk"
var dur := 4.0
var torch := false
var vhs := false
var seed_yaw := 0.0
var started := false
var p0 := Vector3.ZERO
var dir := Vector3.FORWARD
var travel := 6.0
var yaw0 := 0.0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mode="): mode = a.substr(7)
		elif a.begins_with("--dur="): dur = float(a.substr(6))
		elif a == "--torch": torch = true
		elif a == "--vhs": vhs = true
		elif a.begins_with("--yawseed="): seed_yaw = float(a.substr(10))
	w = (load("res://world/main.tscn") as PackedScene).instantiate()
	root.add_child(w)

func _free_dist(from: Vector3, d: Vector3, maxd: float) -> float:
	var space = w.player.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, from + d * maxd)
	q.exclude = [w.player.get_rid()]
	var hit: Dictionary = space.intersect_ray(q)
	return maxd if hit.is_empty() else from.distance_to(hit["position"])

func _setup_walk() -> void:
	w.main_menu.set_menu_open(false, false)
	w.get_node("CanvasLayer").visible = false
	w.player.set_physics_process(false)
	w.player.menu_locked = true
	if torch: w.player.set_flashlight(true, false)
	if vhs: w.set_vhs_mode(true)
	p0 = w.player.position
	# direction la plus degagee (on garde une marge pour finir avant le mur)
	var best := -1.0
	for k in 24:
		var a := deg_to_rad(seed_yaw + k * 15.0)
		var d := Vector3(-sin(a), 0.0, -cos(a))
		var fd: float = minf(_free_dist(p0 + Vector3(0, 0.3, 0), d, 40.0), _free_dist(p0 + Vector3(0, -0.4, 0), d, 40.0))
		if fd > best:
			best = fd; dir = d; yaw0 = a
	travel = clampf(best - 2.0, 1.5, dur * 1.6)

func _process(dt: float) -> bool:
	t += dt
	if w == null or w.player == null or w.main_menu == null:
		return false
	if mode == "menu":
		if t > WARM + dur: quit(0)
		return false
	if not started and t > 0.4:
		_setup_walk()
		started = true
	if started:
		var u := clampf((t - WARM) / dur, 0.0, 1.0)
		var e := u * u * (3.0 - 2.0 * u) * 0.35 + u * 0.65   # travelling doux
		w.player.position = p0 + dir * travel * e + Vector3(0, sin(t * 1.7) * 0.025, 0)
		w.player.rotation.y = yaw0 + sin(t * 0.45) * 0.07
		w.player.cam.rotation.x = deg_to_rad(1.5 + sin(t * 0.6) * 1.2)
	if t > WARM + dur:
		quit(0)
	return false
