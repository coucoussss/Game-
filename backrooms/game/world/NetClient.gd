# NetClient.gd — client du relais multijoueur : envoie sa position, affiche les autres en fantômes.
# Désactivé par défaut : actif seulement avec --net=ws://hôte:port (ou la variable BKR_NET).
class_name BkrNetClient
extends Node

var url := ""
var player: Node3D
var world: Node                      # lit world.cur_level
var ws := WebSocketPeer.new()
var my_id := ""
var zone := ""
var ghosts: Dictionary = {}          # id -> {node, target, yaw}
var sent := 0
var received := 0
var connected := false
var _clock := 0.0
var _last_t := -10.0
var _last_pos := Vector3(1e9, 0, 0)
var _last_yaw := 0.0
var _closing: Array = []             # anciennes connexions, interrogées jusqu'à leur fermeture propre

func setup(p_url: String, p_player: Node3D, p_world: Node) -> void:
	url = p_url.rstrip("/")
	player = p_player
	world = p_world
	name = "NetClient"

func current_zone() -> String:
	var lvl := str(world.get("cur_level")) if world != null else "0"
	return BkrNetProtocol.zone_of(lvl, player.global_position)

func _connect(z: String) -> void:
	if ws.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		ws.close()
		_closing.append(ws)       # le départ doit atteindre le serveur pour que les autres voient « leave »
	_clear_ghosts()
	ws = WebSocketPeer.new()
	zone = z
	connected = false
	my_id = ""
	_last_pos = Vector3(1e9, 0, 0)
	ws.connect_to_url("%s/ws?zone=%s" % [url, z.uri_encode()])

func _clear_ghosts() -> void:
	for id in ghosts.keys():
		(ghosts[id]["node"] as Node).queue_free()
	ghosts.clear()

func _process(dt: float) -> void:
	if player == null:
		return
	_clock += dt
	var z := current_zone()
	# changement de zone (de salle) : on se reconnecte, au plus une fois par seconde
	if z != zone and _clock - _last_t > 1.0:
		_connect(z)
	for old in _closing.duplicate():
		old.poll()
		if old.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_closing.erase(old)
	ws.poll()
	match ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			connected = true
			while ws.get_available_packet_count() > 0:
				_on_message(ws.get_packet().get_string_from_utf8())
			var pos := player.global_position
			var yaw := player.global_rotation.y
			if BkrNetProtocol.should_send(_last_pos, _last_yaw, _last_t, pos, yaw, _clock):
				ws.send_text(BkrNetProtocol.encode_pos(pos, yaw))
				sent += 1
				_last_pos = pos; _last_yaw = yaw; _last_t = _clock
		WebSocketPeer.STATE_CLOSED:
			connected = false
			if _clock - _last_t > 3.0:       # reconnexion douce après une coupure
				_last_t = _clock
				_connect(current_zone())
	for id in ghosts.keys():
		var g: Dictionary = ghosts[id]
		var n := g["node"] as Node3D
		n.position = n.position.lerp(g["target"], clampf(dt * 8.0, 0.0, 1.0))
		n.rotation.y = lerp_angle(n.rotation.y, g["yaw"], clampf(dt * 8.0, 0.0, 1.0))

func _on_message(s: String) -> void:
	var m := BkrNetProtocol.decode(s)
	if m.is_empty():
		return
	received += 1
	match str(m["t"]):
		"hello":
			my_id = str(m["id"])
		"p":
			var id := str(m["id"])
			var target := Vector3(float(m["x"]), float(m["y"]), float(m["z"]))
			if not ghosts.has(id):
				var n := _make_ghost()
				add_child(n)
				n.position = target
				ghosts[id] = {"node": n, "target": target, "yaw": float(m["r"])}
			else:
				ghosts[id]["target"] = target
				ghosts[id]["yaw"] = float(m["r"])
		"leave":
			var id := str(m["id"])
			if ghosts.has(id):
				(ghosts[id]["node"] as Node).queue_free()
				ghosts.erase(id)

# Silhouette pâle et translucide : on croise des présences, pas des avatars détaillés.
func _make_ghost() -> Node3D:
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.28
	cap.height = 1.7
	mi.mesh = cap
	mi.position = Vector3(0, -0.05, 0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.9, 0.93, 0.95, 0.35)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	return root
