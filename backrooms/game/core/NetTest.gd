# NetTest.gd — test d'intégration du relais multijoueur (nécessite le relais local lancé).
#   cd multi && npm run dev          (dans un autre terminal)
#   godot --headless --path game --script core/NetTest.gd -- --net=ws://127.0.0.1:8787
# Hors de la suite principale : elle ne doit pas dépendre d'un serveur.
extends SceneTree

class FakeWorld extends Node:
	var cur_level := "37"

var _t := 0.0
var _a: BkrNetClient
var _b: BkrNetClient
var _pa: Node3D
var _pb: Node3D
var _fails := 0
var _phase := 0
var _b_seen_x := 0.0

func _check(c: bool, n: String) -> void:
	print(("  OK   " if c else "  FAIL ") + n)
	if not c: _fails += 1

func _initialize() -> void:
	var url := "ws://127.0.0.1:8787"
	for ua in OS.get_cmdline_user_args():
		if ua.begins_with("--net="): url = ua.substr(6)
	var w := FakeWorld.new()
	root.add_child(w)
	_pa = Node3D.new(); _pb = Node3D.new()
	_pa.position = Vector3(10, 1.7, 10); _pb.position = Vector3(20, 1.7, 20)
	root.add_child(_pa); root.add_child(_pb)
	_a = BkrNetClient.new(); _b = BkrNetClient.new()
	_a.setup(url, _pa, w); _b.setup(url, _pb, w)
	root.add_child(_a); root.add_child(_b)
	print("-- relais multijoueur : %s" % url)

func _process(dt: float) -> bool:
	_t += dt
	# A marche en cercle, B reste immobile
	if _phase < 2:
		_pa.position = Vector3(10 + sin(_t * 1.5) * 4.0, 1.7, 10 + cos(_t * 1.5) * 4.0)
	if _phase == 0 and _t > 3.0:
		_check(_a.connected and _b.connected, "les deux joueurs sont connectés")
		_check(_a.my_id != "" and _b.my_id != "" and _a.my_id != _b.my_id, "identifiants distincts")
		_check(_b.ghosts.size() == 1 and _b.ghosts.has(_a.my_id), "B voit le fantôme de A")
		_check(_a.ghosts.size() == 1 and _a.ghosts.has(_b.my_id), "A voit B (une seule annonce à son arrivée)")
		_b_seen_x = (_a.ghosts[_b.my_id]["target"] as Vector3).x if _a.ghosts.has(_b.my_id) else 0.0
		var sent_b: int = _b.sent
		_check(sent_b <= 1, "un joueur immobile n'envoie presque rien (%d)" % sent_b)
		var g = _b.ghosts.get(_a.my_id, null)
		if g != null:
			var gp: Vector3 = (g["node"] as Node3D).position
			_check(gp.distance_to(_pa.position) < 3.0, "le fantôme suit A (écart %.2f m)" % gp.distance_to(_pa.position))
		_check(_a.sent >= 6 and _a.sent <= 16, "A envoie à ~4 Hz (%d messages en 3 s)" % _a.sent)
		_phase = 1
		_pb.position += Vector3(3, 0, 0)     # B bouge : A doit le voir
	elif _phase == 1 and _t > 5.0:
		var bx: float = (_a.ghosts[_b.my_id]["target"] as Vector3).x if _a.ghosts.has(_b.my_id) else -999.0
		_check(bx - _b_seen_x > 2.5, "le fantôme de B avance quand B bouge (%.1f m)" % (bx - _b_seen_x))
		_pa.position = Vector3(500, 1.7, 500)   # A change de zone : B doit voir son départ
		_phase = 2
	elif _phase == 2 and _t > 8.0:
		_check(_b.ghosts.is_empty(), "B ne voit plus A après son changement de zone")
		_check(_a.zone == BkrNetProtocol.zone_of("37", _pa.position), "A s'est reconnecté dans sa nouvelle zone")
		_phase = 3
	elif _phase == 3:
		print("\n==== ", ("TEST OK" if _fails == 0 else str(_fails) + " ECHEC(S)"), " ====")
		quit(_fails)
	return false
