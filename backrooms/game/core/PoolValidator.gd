# PoolValidator.gd — validation anti-blocage des Poolrooms (rapport Gemini n°2, section 2.3).
# Chaque secteur est un graphe oriente etiquete : un sommet par noeud de salle (sol, bassins,
# paliers, mezzanines, seuils), une arete dirigee par deplacement possible du joueur (une porte cree
# deux aretes inverses, un toboggan ou une chute une seule ; l'entree d'une salle noire exige la lampe).
# En O(|V| + |E|) :
#   1. composantes fortement connexes (Tarjan iteratif) ;
#   2. accessibilite depuis l'apparition, puis co-accessibilite (graphe inverse) : tout noeud
#      atteignable doit pouvoir revenir a l'apparition, sinon c'est un piege (softlock) ;
#   3. prerequis : la meme analyse sans la lampe donne les zones qui exigent la lampe.
class_name BkrPoolValidator
extends RefCounted

static func _global(name: String) -> bool:
	return name.begins_with("V:") or name.begins_with("H:") or name.begins_with("sub:")

# cells : entrees "pool_cells" de la generation ; items : objets possedes (ex. ["lampe"])
static func build_graph(cells: Array, items: Array) -> Dictionary:
	var idx := {}
	var names: Array = []
	var adj: Array = []
	var radj: Array = []
	var n_edges := 0
	for c in cells:
		var pre := "%d,%d:" % [int(c["gx"]), int(c["gz"])]
		for e in c["edges"]:
			var gate := str(e[2])
			if gate == "verre":
				continue   # plancher de verre : on voit le bassin, on n'y descend pas
			if gate == "lampe" and not ("lampe" in items):
				continue
			var a := str(e[0]); var b := str(e[1])
			a = a if _global(a) else pre + a
			b = b if _global(b) else pre + b
			for nm in [a, b]:
				if not idx.has(nm):
					idx[nm] = names.size(); names.append(nm); adj.append([]); radj.append([])
			(adj[int(idx[a])] as Array).append(int(idx[b]))
			(radj[int(idx[b])] as Array).append(int(idx[a]))
			n_edges += 1
	return {"idx": idx, "names": names, "adj": adj, "radj": radj, "edges": n_edges}

static func _bfs(start: int, adj: Array) -> PackedByteArray:
	var seen := PackedByteArray(); seen.resize(adj.size()); seen.fill(0)
	if start < 0:
		return seen
	var q: Array = [start]
	seen[start] = 1
	var h := 0
	while h < q.size():
		var v: int = q[h]; h += 1
		for w in adj[v]:
			if seen[int(w)] == 0:
				seen[int(w)] = 1
				q.append(int(w))
	return seen

# Tarjan iteratif : nombre de composantes fortement connexes
static func tarjan(adj: Array) -> int:
	var n := adj.size()
	var index := PackedInt32Array(); index.resize(n); index.fill(-1)
	var low := PackedInt32Array(); low.resize(n)
	var on := PackedByteArray(); on.resize(n); on.fill(0)
	var stack: Array = []
	var counter := 0
	var comps := 0
	for s in n:
		if index[s] != -1:
			continue
		var work: Array = [[s, 0]]
		while not work.is_empty():
			var top: Array = work[work.size() - 1]
			var v: int = top[0]; var i: int = top[1]
			if i == 0:
				index[v] = counter; low[v] = counter; counter += 1
				stack.append(v); on[v] = 1
			var nb: Array = adj[v]
			if i < nb.size():
				top[1] = i + 1
				var w: int = nb[i]
				if index[w] == -1:
					work.append([w, 0])
				elif on[w] == 1:
					low[v] = mini(low[v], index[w])
			else:
				work.pop_back()
				if not work.is_empty():
					var u: int = (work[work.size() - 1] as Array)[0]
					low[u] = mini(low[u], low[v])
				if low[v] == index[v]:
					comps += 1
					while true:
						var x: int = stack.pop_back()
						on[x] = 0
						if x == v:
							break
	return comps

# rapport : noeuds, aretes, composantes, pieges (atteignables sans retour), noeuds exigeant la lampe
static func validate(cells: Array, spawn: String) -> Dictionary:
	var gl := build_graph(cells, ["lampe"])
	var idx: Dictionary = gl["idx"]
	var s := int(idx.get(spawn, -1))
	var fwd := _bfs(s, gl["adj"])
	var back := _bfs(s, gl["radj"])
	var traps: Array = []
	var reach := 0
	for i in (gl["names"] as Array).size():
		if fwd[i] == 1:
			reach += 1
			if back[i] == 0:
				traps.append(gl["names"][i])
	var g0 := build_graph(cells, [])
	var s0 := int((g0["idx"] as Dictionary).get(spawn, -1))
	var fwd0 := _bfs(s0, g0["adj"])
	var reach0 := 0
	for i2 in fwd0.size():
		reach0 += int(fwd0[i2])
	return {"nodes": (gl["names"] as Array).size(), "edges": int(gl["edges"]), "scc": tarjan(gl["adj"]),
		"reach": reach, "traps": traps, "reach_sans_lampe": reach0}
