# NWFC.gd — Wave Function Collapse 3D deterministe SANS backtracking (rapport Gemini, regles 1 et 3).
#
# Regle 1 : voxel de base 4,0 m x 4,0 m x 3,2 m ; super-modules multi-voxels 2x2x1 (halls a piliers),
#           3x3x2 (atriums), 4x4x3 (volumes geants / piscines).
# Regle 3 : solveur 3D sur des chunks de 8x8x4 voxels, indexe par hash(worldSeed, levelId, cx, cy, cz),
#           sur un jeu de tuiles a 6 connecteurs de face (N, S, E, W, Haut, Bas) facon N-WFC (Nie 2023).
#
# Pourquoi il n'y a jamais de backtracking : le jeu de tuiles est COMPLET sur l'alphabet des connecteurs
# (3 valeurs horizontales : mur / ouvert / porte ; 2 verticales : dalle / vide) : 3^4 x 2^2 = 324 tuiles.
# Toute combinaison de contraintes sur les 6 faces admet donc au moins une tuile (a fortiori la
# condition « sous-complete » de Nie : >= 2 tuiles valides pour toute paire de contraintes adjacentes
# tant qu'une face reste libre). La propagation (arc-consistance AC-3 par masques de bits) ne peut
# jamais vider un domaine : la grille se pave en une seule passe, quel que soit l'ordre.
#
# Pas de couture entre chunks WFC : le connecteur porte par une face de BORD de chunk est un hash de la
# face elle-meme (coordonnees monde) ; les deux chunks qui la partagent lisent la meme valeur, et chacun
# se resout independamment des autres (aucun ordre de generation, aucune regeneration sous le joueur).
#
# Les macro-secteurs (regle 2, rapport l. 477) « modulent les ponderations des modules WFC » : le
# secteur du centre du chunk multiplie le poids des tuiles de sa categorie dominante.
class_name BkrNWFC
extends RefCounted

const VX: float = 4.0     # voxel : 4,0 m
const VY: float = 3.2     #         3,2 m (hauteur structurelle ; le faux plafond se loge dedans)
const VZ: float = 4.0
const CX: int = 8         # chunk WFC : 8 x 8 x 4 voxels
const CY: int = 4
const CZ: int = 8
const NT: int = 324       # 3^4 * 2^2 tuiles
const WB: int = 54        # bits utilises par mot (6 mots x 54 = 324)
const NW: int = 6

# connecteurs
const H_WALL := 0
const H_OPEN := 1
const H_DOOR := 2
const V_SLAB := 0
const V_VOID := 1
# faces : 0 +X, 1 -X, 2 +Z, 3 -Z, 4 +Y (haut), 5 -Y (bas)
const OPP := [1, 0, 3, 2, 5, 4]
const DIRS := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i(0, 1, 0), Vector3i(0, -1, 0)]

const CATS := ["rooms", "corridors", "halls", "arches", "pits", "upper"]
# super-modules (regle 1) : taille en voxels et probabilite par chunk WFC
const SUPER := [
	{"size": Vector3i(2, 1, 2), "kind": "pillar_hall", "p": 0.30},
	{"size": Vector3i(3, 2, 3), "kind": "atrium", "p": 0.16},
	{"size": Vector3i(4, 3, 4), "kind": "giant", "p": 0.07},
]
# probabilite qu'une face de sol (bas de la couche 0) soit un vide : fosse / rupture (5-8 %)
const PIT_P: float = 0.062
# etalonnage mesure (Tests.gd) : la propagation favorise les tuiles tres connectees (halls) et
# penalise les couloirs (2 faces imposees) ; ces facteurs ramenent les frequences sur le tableau
const CAL := {"rooms": 1.0, "corridors": 1.6, "halls": 0.58, "arches": 1.3}

# ------------------------------------------------------------------ tables statiques
static var _conn: PackedInt32Array = PackedInt32Array()     # NT*6
static var _cat: PackedInt32Array = PackedInt32Array()      # NT
static var _face_mask: Array = []                           # [face][value] -> PackedInt64Array(NW)
static var _allow: Array = []                               # [face][ensemble de valeurs] -> masque voisin
static var _cat_mask: Array = []                          # [cat] -> PackedInt64Array(NW)
static var _cat_count: PackedInt32Array = PackedInt32Array()

static func conn_of(t: int, f: int) -> int:
	match f:
		0: return t % 3
		1: return (t / 3) % 3
		2: return (t / 9) % 3
		3: return (t / 27) % 3
		4: return (t / 81) % 2
		_: return (t / 162) % 2

static func tile_of(c: Array) -> int:
	return int(c[0]) + 3 * int(c[1]) + 9 * int(c[2]) + 27 * int(c[3]) + 81 * int(c[4]) + 162 * int(c[5])

# categorie d'une tuile d'apres ses connecteurs (tableau 1.3 / regle 6)
static func _classify(t: int) -> int:
	if conn_of(t, 5) == V_VOID:
		return 4  # le sol s'ouvre : fosse / rupture (ou etage superieur d'un grand volume, voir layer)
	var o := 0
	var d := 0
	for f in 4:
		var v := conn_of(t, f)
		if v == H_OPEN: o += 1
		elif v == H_DOOR: d += 1
	if o >= 3:
		return 2  # hall / espace ouvert
	if o == 2 and d == 0 and ((conn_of(t, 0) == H_OPEN and conn_of(t, 1) == H_OPEN) or (conn_of(t, 2) == H_OPEN and conn_of(t, 3) == H_OPEN)):
		return 1  # couloir : deux ouvertures opposees
	if d >= 1 and o >= 1 and ((conn_of(t, 0) != H_WALL and conn_of(t, 1) != H_WALL) or (conn_of(t, 2) != H_WALL and conn_of(t, 3) != H_WALL)):
		return 3  # sas / arche de transition : passage traversant porte + ouvert
	return 0      # salle segmentee

static func _ensure_tables() -> void:
	if _conn.size() == NT * 6:
		return
	_pc16.resize(65536)
	for k in range(1, 65536):
		_pc16[k] = _pc16[k >> 1] + (k & 1)
	_conn.resize(NT * 6)
	_cat.resize(NT)
	_cat_count.resize(CATS.size())
	_cat_count.fill(0)
	for t in NT:
		for f in 6:
			_conn[t * 6 + f] = conn_of(t, f)
		_cat[t] = _classify(t)
		_cat_count[_cat[t]] += 1
	_face_mask = []
	for f in 6:
		var per: Array = []
		for v in 3:
			var m := PackedInt64Array(); m.resize(NW); m.fill(0)
			for t in NT:
				if _conn[t * 6 + f] == v:
					m[t / WB] |= (1 << (t % WB))
			per.append(m)
		_face_mask.append(per)
	# masque des tuiles voisines admises, par face et par ensemble de valeurs possibles (3 bits)
	_allow = []
	for f in 6:
		var per2: Array = []
		for vs in 8:
			var m2 := PackedInt64Array(); m2.resize(NW); m2.fill(0)
			for v in 3:
				if vs & (1 << v) != 0 and (f < 4 or v < 2):
					var om: PackedInt64Array = _face_mask[OPP[f]][v]
					for w in NW:
						m2[w] |= om[w]
			per2.append(m2)
		_allow.append(per2)
	_cat_mask = []
	for c in CATS.size():
		var m := PackedInt64Array(); m.resize(NW); m.fill(0)
		for t in NT:
			if _cat[t] == c:
				m[t / WB] |= (1 << (t % WB))
		_cat_mask.append(m)

static var _pc16: PackedByteArray = PackedByteArray()
static func _popcount(x: int) -> int:
	return _pc16[x & 0xFFFF] + _pc16[(x >> 16) & 0xFFFF] + _pc16[(x >> 32) & 0xFFFF] + _pc16[(x >> 48) & 0xFFFF]

# ------------------------------------------------------------------ instance
var wseed: int = 0
var level_id: String = "0"
var cat_share: Dictionary = {"rooms": 0.50, "corridors": 0.175, "halls": 0.15, "arches": 0.09}
var sector_fn: Callable          # (wx, wz) -> String : categorie dominante du macro-secteur
var sector_gain: float = 2.4     # multiplicateur du poids de la categorie du secteur
var _cache: Dictionary = {}
var stats := {"chunks": 0, "contradictions": 0, "backtracks": 0}

func _init(world_seed: int = 0, lvl: String = "0") -> void:
	wseed = world_seed
	level_id = lvl
	_ensure_tables()

func _h(a: int, b: int, c: int, d: int) -> int:
	return Seeds.mix(Seeds.mix(Seeds.mix(Seeds.mix(wseed ^ level_id.hash(), a * 73856093), b * 19349663), c * 83492791), d * 2654435761)

func _hf(a: int, b: int, c: int, d: int) -> float:
	return float(_h(a, b, c, d) & 0xFFFFFF) / float(0xFFFFFF)

# connecteur d'une face de BORD de chunk, fonction de la seule face (monde) -> partage par les 2 chunks
# axis 0 : face entre x-1 et x ; axis 1 : entre y-1 et y ; axis 2 : entre z-1 et z
func border_conn(axis: int, gx: int, gy: int, gz: int) -> int:
	var u := _hf(gx, gy, gz, 1000 + axis)
	if axis == 1:
		if gy <= 0:
			return V_VOID if u < PIT_P else V_SLAB   # sol : fosses
		return V_SLAB   # plafond du chunk (4 couches = 12,8 m) : dalle
	# bords horizontaux : ouvert 42 %, porte 22 %, mur 36 % (graphe cyclique, regle 7)
	return H_OPEN if u < 0.42 else (H_DOOR if u < 0.64 else H_WALL)

# ------------------------------------------------------------------ resolution d'un chunk
func chunk(cx: int, cy: int, cz: int) -> Dictionary:
	var key := Vector3i(cx, cy, cz)
	if _cache.has(key):
		return _cache[key]
	if _cache.size() > 256:
		_cache.clear()
	var res := _solve(cx, cy, cz)
	_cache[key] = res
	return res

func _idx(x: int, y: int, z: int) -> int:
	return x + CX * (z + CZ * y)

func _solve(cx: int, cy: int, cz: int) -> Dictionary:
	var n := CX * CY * CZ
	var dom: Array = []          # n x PackedInt64Array(NW)
	dom.resize(n)
	var full := PackedInt64Array(); full.resize(NW)
	for w in NW:
		full[w] = (1 << WB) - 1 if (w + 1) * WB <= NT else (1 << (NT - w * WB)) - 1
	for i in n:
		dom[i] = full.duplicate()
	var fixed := PackedInt32Array(); fixed.resize(n); fixed.fill(-1)
	var smod := PackedInt32Array(); smod.resize(n); smod.fill(-1)   # index du super-module (ou -1)
	var gx0 := cx * CX
	var gy0 := cy * CY
	var gz0 := cz * CZ
	var rng_s := _h(cx, cy, cz, 7)

	# 1. contraintes de bord (faces partagees avec les chunks voisins)
	for y in CY:
		for z in CZ:
			for x in CX:
				var i := _idx(x, y, z)
				if x == 0: _restrict(dom[i], 1, border_conn(0, gx0, gy0 + y, gz0 + z))
				if x == CX - 1: _restrict(dom[i], 0, border_conn(0, gx0 + CX, gy0 + y, gz0 + z))
				if z == 0: _restrict(dom[i], 3, border_conn(2, gx0 + x, gy0 + y, gz0))
				if z == CZ - 1: _restrict(dom[i], 2, border_conn(2, gx0 + x, gy0 + y, gz0 + CZ))
				if y == 0: _restrict(dom[i], 5, border_conn(1, gx0 + x, gy0, gz0 + z))
				if y == CY - 1: _restrict(dom[i], 4, border_conn(1, gx0 + x, gy0 + CY, gz0 + z))

	# 2. super-modules (regle 1) : volume ouvert d'un seul tenant, faces internes ouvertes / vides
	var supers: Array = []
	var used := {}
	for si in SUPER.size():
		var sm: Dictionary = SUPER[si]
		if _hf(cx, cy, cz, 20 + si) >= float(sm["p"]):
			continue
		var sz: Vector3i = sm["size"]
		if cy != 0 and sz.y > 1:
			continue   # les volumes multi-etages partent du sol
		var ox := int(_hf(cx, cy, cz, 30 + si) * float(CX - sz.x + 1))
		var oz := int(_hf(cx, cy, cz, 40 + si) * float(CZ - sz.z + 1))
		var clash := false
		for y in sz.y:
			for z in sz.z:
				for x in sz.x:
					if used.has(_idx(ox + x, y, oz + z)):
						clash = true
		if clash:
			continue
		var smi := supers.size()
		supers.append({"kind": sm["kind"], "pos": Vector3i(gx0 + ox, gy0, gz0 + oz), "size": sz})
		for y in sz.y:
			for z in sz.z:
				for x in sz.x:
					var i := _idx(ox + x, y, oz + z)
					used[i] = true
					smod[i] = smi
					# faces internes : ouvertes (horizontal) / vides (vertical)
					if x > 0: _restrict(dom[i], 1, H_OPEN)
					if x < sz.x - 1: _restrict(dom[i], 0, H_OPEN)
					if z > 0: _restrict(dom[i], 3, H_OPEN)
					if z < sz.z - 1: _restrict(dom[i], 2, H_OPEN)
					if y > 0: _restrict(dom[i], 5, V_VOID)
					if y < sz.y - 1: _restrict(dom[i], 4, V_VOID)
					# (le sol suit le bord : une fosse peut s'ouvrir dans un hall, jamais de conflit)
					if y == sz.y - 1 and y + 1 < CY: _restrict(dom[i], 4, V_SLAB)
	# toute la grille est arc-consistante avant le premier effondrement
	var queue: Array = []
	for i in n:
		queue.append(i)
	_propagate(dom, queue)

	# 3. ponderations : parts du tableau + modulation par le macro-secteur du chunk
	var wcat := PackedFloat32Array(); wcat.resize(CATS.size())
	var sec := ""
	if sector_fn.is_valid():
		sec = str(sector_fn.call((gx0 + CX * 0.5) * VX, (gz0 + CZ * 0.5) * VZ))
	for c in CATS.size():
		var nm: String = CATS[c]
		var share := float(cat_share.get(nm, 0.0)) * float(CAL.get(nm, 1.0))
		if nm == "pits" or nm == "upper":
			share = 0.04   # imposes par les bords / super-modules, poids neutre
		if nm == sec:
			share *= sector_gain
		wcat[c] = maxf(share, 0.0005) / float(maxi(1, _cat_count[c]))

	# 4. effondrement par entropie de Shannon minimale ; jamais de retour en arriere
	_wcat = wcat
	_ent = PackedFloat32Array(); _ent.resize(n)
	for i in n:
		_ent[i] = _entropy(dom[i], wcat)
	# bruit de departage deterministe, tire une fois par cellule
	var tie := PackedFloat32Array(); tie.resize(n)
	for i in n:
		tie[i] = float(Seeds.mix(rng_s, i + 1) & 0xFFFF) / 65535.0 * 1e-3
	var collapsed := 0
	var rs := rng_s
	while collapsed < n:
		var best := -1
		var best_e := INF
		for i in n:
			if fixed[i] >= 0:
				continue
			var e: float = _ent[i] + tie[i]
			if e < best_e:
				best_e = e
				best = i
		if best < 0:
			break
		rs = Seeds.mix(rs, 0x5EED)
		var t := _pick(dom[best], wcat, float(rs & 0xFFFFFF) / float(0xFFFFFF))
		if t < 0:
			stats["contradictions"] = int(stats["contradictions"]) + 1
			t = 0
		var m := PackedInt64Array(); m.resize(NW); m.fill(0)
		m[t / WB] = 1 << (t % WB)
		dom[best] = m
		fixed[best] = t
		collapsed += 1
		_propagate(dom, [best])
	stats["chunks"] = int(stats["chunks"]) + 1

	# 5. sortie : tuile, categorie, hauteur libre de la colonne (empilement de vides)
	var tiles := PackedInt32Array(); tiles.resize(n)
	var cats := PackedInt32Array(); cats.resize(n)
	for i in n:
		tiles[i] = fixed[i]
		var c := _cat[fixed[i]]
		var y := i / (CX * CZ)
		if y > 0 and _conn[fixed[i] * 6 + 5] == V_VOID:
			c = 5   # etage superieur d'un volume a double / triple hauteur
		elif smod[i] >= 0:
			c = 2   # le sol d'un super-module est un hall (piliers, atrium, volume geant)
		cats[i] = c
	var height := PackedFloat32Array(); height.resize(CX * CZ)
	for z in CZ:
		for x in CX:
			var k := 1
			var y := 0
			while y + 1 < CY and _conn[fixed[_idx(x, y, z)] * 6 + 4] == V_VOID:
				k += 1
				y += 1
			height[x + CX * z] = k * VY
	return {"tiles": tiles, "cats": cats, "height": height, "supers": supers, "smod": smod, "sector": sec}

func _restrict(d: PackedInt64Array, f: int, v: int) -> void:
	var m: PackedInt64Array = _face_mask[f][v]
	for w in NW:
		d[w] &= m[w]

# AC-3 : pour chaque cellule modifiee, restreint les voisins aux tuiles dont la face opposee porte une
# valeur encore possible de ce cote-ci
var _ent := PackedFloat32Array()
var _wcat := PackedFloat32Array()

func _propagate(dom: Array, start: Array) -> void:
	var q: Array = start.duplicate()
	var inq := {}
	for i in q:
		inq[i] = true
	while not q.is_empty():
		var i: int = q.pop_back()
		inq.erase(i)
		var x := i % CX
		var z := (i / CX) % CZ
		var y := i / (CX * CZ)
		var d: PackedInt64Array = dom[i]
		for f in 6:
			var dv: Vector3i = DIRS[f]
			var nx := x + dv.x
			var ny := y + dv.y
			var nz := z + dv.z
			if nx < 0 or ny < 0 or nz < 0 or nx >= CX or ny >= CY or nz >= CZ:
				continue
			var j := _idx(nx, ny, nz)
			# ensemble des valeurs encore possibles sur la face f de i (3 bits) -> masque precalcule
			var vs := 0
			var nv := 2 if f >= 4 else 3
			for v in nv:
				var fm: PackedInt64Array = _face_mask[f][v]
				for w in NW:
					if d[w] & fm[w] != 0:
						vs |= 1 << v
						break
			var allow: PackedInt64Array = _allow[f][vs]
			var dj: PackedInt64Array = dom[j]
			var changed := false
			var any := false
			for w in NW:
				var nw := dj[w] & allow[w]
				if nw != dj[w]:
					changed = true
					dj[w] = nw
				if nw != 0:
					any = true
			if not any:
				stats["contradictions"] = int(stats["contradictions"]) + 1
			if changed and _ent.size() == dom.size():
				_ent[j] = _entropy(dj, _wcat)
			if changed and not inq.has(j):
				q.append(j)
				inq[j] = true

func _entropy(d: PackedInt64Array, wcat: PackedFloat32Array) -> float:
	var sw := 0.0
	var swl := 0.0
	var cnt := 0
	for c in CATS.size():
		var cm: PackedInt64Array = _cat_mask[c]
		var k := 0
		for w in NW:
			k += _popcount(d[w] & cm[w])
		if k > 0:
			var wt := wcat[c]
			sw += wt * k
			swl += k * wt * log(wt)
			cnt += k
	if cnt <= 1:
		return -1.0   # une seule tuile possible : a poser tout de suite
	return log(sw) - swl / sw

func _pick(d: PackedInt64Array, wcat: PackedFloat32Array, u: float) -> int:
	var tot := 0.0
	for t in NT:
		if d[t / WB] & (1 << (t % WB)) != 0:
			tot += wcat[_cat[t]]
	if tot <= 0.0:
		return -1
	var r := u * tot
	var last := -1
	for t in NT:
		if d[t / WB] & (1 << (t % WB)) != 0:
			last = t
			r -= wcat[_cat[t]]
			if r <= 0.0:
				return t
	return last

# ------------------------------------------------------------------ requetes monde
func voxel_at(wx: float, wz: float, gy: int = 0) -> Dictionary:
	var gx := int(floor(wx / VX))
	var gz := int(floor(wz / VZ))
	var cx := int(floor(float(gx) / CX))
	var cz := int(floor(float(gz) / CZ))
	var cy := int(floor(float(gy) / CY))
	var ch := chunk(cx, cy, cz)
	var lx := gx - cx * CX
	var lz := gz - cz * CZ
	var ly := gy - cy * CY
	var i := _idx(lx, ly, lz)
	var smi: int = (ch["smod"] as PackedInt32Array)[i]
	return {
		"tile": (ch["tiles"] as PackedInt32Array)[i],
		"cat": CATS[(ch["cats"] as PackedInt32Array)[i]],
		"height": (ch["height"] as PackedFloat32Array)[lx + CX * lz],
		"super": "" if smi < 0 else str((ch["supers"] as Array)[smi]["kind"]),
	}
