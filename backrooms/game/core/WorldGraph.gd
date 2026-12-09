# WorldGraph.gd — le graphe des niveaux (nœuds + aretes), issu du wiki.
# L'univers est un graphe, pas un seul espace : chaque niveau est relie a
# d'autres par des moyens d'entrer/sortir (noclip, portes, chutes...).
class_name WorldGraph
extends RefCounted

var levels: Dictionary = {}     # num -> fiche
var edges: Array = []           # {from, to, via}
var out_edges: Dictionary = {}  # num -> Array de {to, via}

func load_from(data_dir: String) -> bool:
	var lv = _read_json(data_dir + "/levels.json")
	var gr = _read_json(data_dir + "/graph.json")
	if lv == null or gr == null: return false
	for l in lv:
		if l.get("num") != null:
			levels[str(l["num"])] = l
	edges = gr
	for e in edges:
		var f := str(e["from"])
		if not out_edges.has(f): out_edges[f] = []
		out_edges[f].append({"to": str(e["to"]), "via": e.get("via", "")})
	return true

func has_level(num: String) -> bool:
	return levels.has(num)

func level(num: String) -> Dictionary:
	return levels.get(num, {})

func exits_of(num: String) -> Array:
	return out_edges.get(num, [])

func count() -> int:
	return levels.size()

func _read_json(path: String):
	if not FileAccess.file_exists(path): return null
	var f := FileAccess.open(path, FileAccess.READ)
	var txt := f.get_as_text()
	f.close()
	var j := JSON.new()
	if j.parse(txt) != OK: return null
	return j.data
