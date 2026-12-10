# SaveStore.gd — sauvegarde par differences. L'univers etant genere depuis des
# graines, on ne stocke QUE ce qui s'ecarte de la generation : objets deplaces,
# murs casses, entites mortes, etat du joueur. La sauvegarde reste minuscule et
# l'univers "se souvient" de tout. (JSON pour l'instant, SQLite plus tard.)
class_name SaveStore
extends RefCounted

var path: String = "user://univers.save.json"
var universe_seed: int = 0
var player: Dictionary = {}       # position, niveau, besoins
var deltas: Dictionary = {}       # "level:cx:cy" -> Array de modifications
var discovered: Dictionary = {}   # num -> true (niveaux visites)
var ent_state: Dictionary = {}    # level -> { entityId -> {alert,last,px,pz,dead} }
var level_seen: Dictionary = {}   # level -> minute de la derniere visite
var inventory: Dictionary = {}    # type -> quantite (ce que le joueur porte, persiste)
var wet: Dictionary = {}          # "level:cx:cy" -> {"at": minute, "rle": grille d'empreintes RLE}

# Rapport 2 (4.2) : compression par plages d'une grille d'octets (presque toujours vide)
# format texte "valeur*longueur,valeur*longueur,..." ; decode -> PackedByteArray de taille n
static func rle_encode(b: PackedByteArray) -> String:
	var out := PackedStringArray()
	var i := 0
	while i < b.size():
		var v := b[i]
		var j := i + 1
		while j < b.size() and b[j] == v:
			j += 1
		out.append("%d*%d" % [v, j - i])
		i = j
	return ",".join(out)

static func rle_decode(s: String, n: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(n)
	var i := 0
	if s == "":
		return b
	for run in s.split(","):
		var kv := run.split("*")
		if kv.size() != 2:
			continue
		var v := int(kv[0])
		var c := int(kv[1])
		for k in c:
			if i >= n:
				return b
			b[i] = v
			i += 1
	return b

func set_wet(level: String, cx: int, cy: int, at_min: float, grid: PackedByteArray) -> void:
	var k := _key(level, cx, cy)
	var any := false
	for v in grid:
		if v != 0:
			any = true
			break
	if any:
		wet[k] = {"at": at_min, "rle": rle_encode(grid)}
	else:
		wet.erase(k)

func wet_for(level: String, cx: int, cy: int) -> Dictionary:
	return wet.get(_key(level, cx, cy), {})

# ce que le joueur porte le suit entre les sessions
func add_to_inventory(type: String, n: int = 1) -> void:
	inventory[type] = int(inventory.get(type, 0)) + n

func use_from_inventory(type: String) -> bool:
	var have := int(inventory.get(type, 0))
	if have <= 0: return false
	inventory[type] = have - 1
	if inventory[type] <= 0: inventory.erase(type)
	return true

func inventory_count(type: String) -> int:
	return int(inventory.get(type, 0))

func memory_for(level: String) -> Dictionary:
	if not ent_state.has(level): ent_state[level] = {}
	return ent_state[level]

func _key(level: String, cx: int, cy: int) -> String:
	return "%s:%d:%d" % [level, cx, cy]

func record(level: String, cx: int, cy: int, change: Dictionary) -> void:
	var k := _key(level, cx, cy)
	if not deltas.has(k): deltas[k] = []
	deltas[k].append(change)

func changes_for(level: String, cx: int, cy: int) -> Array:
	return deltas.get(_key(level, cx, cy), [])

# ensemble des id d'objets deja ramasses dans ce chunk (reconstruit depuis les
# differences). Un objet pris ne reapparait jamais, meme apres rechargement.
func taken_in(level: String, cx: int, cy: int) -> Dictionary:
	var taken := {}
	for ch in changes_for(level, cx, cy):
		if ch.get("op", "") == "take":
			taken[ch.get("id", "")] = true
	return taken

# enregistre qu'un objet a ete ramasse (delta minuscule, horodate)
func take_item(level: String, cx: int, cy: int, id: String, at_min: float) -> void:
	record(level, cx, cy, {"op": "take", "id": id, "at": at_min})

# ensemble des cloisons cassees dans ce chunk (cle "cellx:cellz:dir"). Un passage
# ouvert reste ouvert : au retour comme au prochain lancement. L'univers garde la
# trace des modifications que tu fais a sa structure.
func broken_in(level: String, cx: int, cy: int) -> Dictionary:
	var broken := {}
	for ch in changes_for(level, cx, cy):
		if ch.get("op", "") == "break":
			broken[ch.get("key", "")] = true
	return broken

func break_wall(level: String, cx: int, cy: int, key: String, at_min: float) -> void:
	record(level, cx, cy, {"op": "break", "key": key, "at": at_min})

func mark_discovered(num: String) -> void:
	discovered[num] = true

func save() -> bool:
	var data := {
		"version": 1, "universe_seed": universe_seed,
		"player": player, "deltas": deltas, "discovered": discovered,
		"ent_state": ent_state, "level_seen": level_seen,
		"inventory": inventory, "wet": wet,
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null: return false
	f.store_string(JSON.stringify(data))
	f.close()
	return true

func load_or_new(u_seed: int) -> void:
	universe_seed = u_seed
	if not FileAccess.file_exists(path):
		player = {"level": "0", "pos": [24.0, 1.7, 24.0], "yaw": 0.0,
			"hunger": 0.0, "thirst": 0.0, "fatigue": 0.0, "sanity": 1.0, "minutes": 0.0}
		return
	var f := FileAccess.open(path, FileAccess.READ)
	var j := JSON.new()
	if j.parse(f.get_as_text()) == OK and j.data is Dictionary:
		var d: Dictionary = j.data
		universe_seed = int(d.get("universe_seed", u_seed))
		player = d.get("player", {})
		deltas = d.get("deltas", {})
		discovered = d.get("discovered", {})
		ent_state = d.get("ent_state", {})
		level_seen = d.get("level_seen", {})
		inventory = d.get("inventory", {})
		wet = d.get("wet", {})
	f.close()
