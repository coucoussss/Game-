# NetProtocol.gd — protocole du relais multijoueur (pur, sans réseau, testable en headless).
# Le serveur ne simule rien : le monde vient de la graine, seules les positions circulent.
class_name BkrNetProtocol
extends RefCounted

const REGION := 192.0          # côté d'une zone de relais, en mètres (4 chunks de 48 m)
const SEND_HZ := 4.0           # fréquence d'envoi maximale
const MIN_MOVE := 0.15         # déplacement minimal (m) pour justifier un envoi
const MIN_TURN := 0.08         # rotation minimale (rad)

# Clé de la salle du relais pour un niveau et une position : « niveau:cx:cz ».
static func zone_of(level: String, pos: Vector3) -> String:
	return "%s:%d:%d" % [level, floori(pos.x / REGION), floori(pos.z / REGION)]

static func encode_pos(pos: Vector3, yaw: float) -> String:
	return JSON.stringify({"t": "p", "x": snappedf(pos.x, 0.01), "y": snappedf(pos.y, 0.01),
		"z": snappedf(pos.z, 0.01), "r": snappedf(yaw, 0.01)})

# Message du serveur -> dictionnaire validé, ou {} s'il est invalide.
static func decode(msg: String) -> Dictionary:
	var j := JSON.new()
	if j.parse(msg) != OK:           # parse() ne journalise pas d'erreur, contrairement à parse_string()
		return {}
	var v = j.data
	if typeof(v) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = v
	match str(d.get("t", "")):
		"hello", "join", "leave":
			if not d.has("id"): return {}
			return d
		"p":
			for k in ["id", "x", "y", "z", "r"]:
				if not d.has(k): return {}
			for k in ["x", "y", "z", "r"]:
				if typeof(d[k]) != TYPE_FLOAT and typeof(d[k]) != TYPE_INT: return {}
			return d
	return {}

# Un joueur immobile n'envoie rien : c'est ce qui économise le budget gratuit.
static func should_send(last_pos: Vector3, last_yaw: float, last_t: float, pos: Vector3, yaw: float, t: float) -> bool:
	if t - last_t < 1.0 / SEND_HZ:
		return false
	return last_pos.distance_to(pos) >= MIN_MOVE or absf(angle_difference(last_yaw, yaw)) >= MIN_TURN
