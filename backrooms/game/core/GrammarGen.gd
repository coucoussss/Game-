# GrammarGen.gd — grammaires spatiales des niveaux autres que le Level 0 (rapport Gemini,
# canon/recherche_gemini_architecture_spatiale.md, 6.2 / 7 / 8). Chaque niveau recoit sa
# grammaire depuis data/level_grammar.json (tools/classify_levels.py) :
#   utility / electrical / dark_maze / bunker / sewer / cave : reseau de galeries sur un
#     treillis MONDIAL (troncs tous les 24 m + branches + boucles, toujours connexe), rasterise
#     a 25 cm puis converti en masses pleines ;
#   hotel / mall : peigne (couloir + chambres/boutiques symetriques), ascenseur tous les 72 m ;
#   pool : salles carrelees de 24 m (bassins, forets de piliers, arcades, couloirs en boucle) ;
#   urban / city / open : rues mouillees, maisons traversables, tours, nature ouverte ;
#   hub_doors (L21), atrium (L188), stairwell (L922 / L54).
# Contrat : memes donnees que Level0Gen.generate (ChunkView les comprend), pures, deterministes,
# continues d'un chunk a l'autre (tout est calcule en coordonnees MONDE).
class_name BkrGrammarGen
extends RefCounted

const SPAN: float = 48.0
const TILE: float = 6.0
const RES: float = 0.25
const G0: float = -1.0
const GN: int = 200
const DOOR_W: float = 1.18
const DOOR_H: float = 2.22
const SPAWN := Vector2(17.5, 13.5)

const HANDLED := ["utility", "electrical", "dark_maze", "bunker", "sewer", "cave", "hotel", "mall",
	"pool", "urban", "city", "open", "hub_doors", "atrium", "stairwell", "ascent", "paddy"]

var gen: Level0Gen
var laws: Laws
var useed: int
var lvl: String
var grammar: String
var _ls: int
var _open := PackedByteArray()
# sortie du chunk courant
var cx: int
var cy: int
var ox: float
var oz: float
var blocks: Array
var doors_m: Array
var lintels: Array
var lights_m: Array
var pipes_m: Array
var items: Array
var furniture: Array
var damp: Array
var basins: Array
var stairs: Array
var slides: Array = []
var portals: Array
var labels: Array
var tile_h := PackedFloat32Array()
var free_pts: Array = []
# Poolrooms : puits de lumiere, projecteurs immerges, grilles de machinerie, plages seches
var skylights: Array = []
var uw_lights: Array = []
var grates: Array = []
var dry: Array = []
var ascent: Dictionary = {}   # L16-ID : segments du chemin (hauteurs), embranchements, hotel

static func handles(g: String) -> bool:
	return g in HANDLED

func _init(g: Level0Gen) -> void:
	gen = g
	laws = g.laws
	useed = g.universe_seed
	lvl = g.level_id
	grammar = laws.grammar
	_ls = Seeds.level_seed(useed, lvl)

# ------------------------------------------------------------------ hachage monde
func _hf(a: int, b: int, k: int) -> float:
	var v := Seeds.mix(Seeds.mix(Seeds.mix(_ls, a * 73856093 + 11), b * 19349663 + 7), k * 83492791 + 3)
	return float(posmod(v, 16777216)) / 16777216.0

func _gp(key: String, i: int, dflt: float) -> float:
	var v = laws.gparams.get(key, null)
	if v is Array and v.size() > i:
		return float(v[i])
	return dflt

# ------------------------------------------------------------------ point d'entree
func generate(ccx: int, ccy: int) -> Dictionary:
	cx = ccx; cy = ccy
	ox = cx * SPAN; oz = cy * SPAN
	blocks = []; doors_m = []; lintels = []; lights_m = []; pipes_m = []
	items = []; furniture = []; damp = []; basins = []; stairs = []; portals = []; labels = []; slides = []
	free_pts = []
	skylights = []; uw_lights = []; grates = []; dry = []
	ascent = {}
	door_stats = {"locked": 0, "deadend": 0, "open": 0, "trap": 0}
	tile_h = PackedFloat32Array(); tile_h.resize(100); tile_h.fill(laws.ceiling_height)
	match grammar:
		"utility", "electrical", "dark_maze", "bunker", "sewer", "cave":
			_g_lattice()
		"hotel":
			_g_comb(false)
		"mall":
			_g_comb(true)
		"pool":
			_g_pool()
		"urban", "city":
			_g_streets(grammar == "city")
		"open":
			_g_open()
		"hub_doors":
			_g_hub()
		"atrium":
			_g_atrium()
		"stairwell":
			_g_stairwell()
		"ascent":
			_g_ascent()
		"paddy":
			_g_paddy()
	_place_items()
	var holes: Array = []
	if grammar == "ascent":
		# L16-ID : pas de sol, le chemin surplombe un ravin sans fond
		holes = [{"x": 0.0, "z": 0.0, "w": SPAN, "d": SPAN}]
	return {
		"manila": false,
		"blocks": blocks, "doors_m": doors_m, "lintels": lintels, "lights_m": lights_m, "pipes_m": pipes_m,
		"zones": [], "holes": holes, "hole_mats": [], "open_void": not holes.is_empty(), "dbg_before": 0,
		"ascent": ascent.duplicate(true),
		"level": lvl, "archetype": laws.archetype, "cx": cx, "cy": cy,
		"cells": Level0Gen.CELLS, "cell_size": Level0Gen.CELL, "layout": grammar, "grammar": grammar,
		"walls": [], "headers": [], "pillars": [], "lights": [], "damp": damp, "pipes": [],
		"platforms": [], "items": items, "topo": "standard", "pit_cells": {}, "stairs": stairs,
		"mezzanine": {}, "tunnels": [], "squeezes": [], "slides": slides, "furniture": furniture,
		"portals": portals, "tile_h": tile_h, "balconies": [], "basins": basins, "labels": labels,
		"door_stats": door_stats.duplicate(),
		"skylights": skylights, "uw_lights": uw_lights, "grates": grates, "dry": dry,
	}

# ------------------------------------------------------------------ outils de sortie
func _th(ti: int, tj: int, h: float) -> void:
	if ti >= -1 and ti <= 8 and tj >= -1 and tj <= 8:
		tile_h[(ti + 1) + (tj + 1) * 10] = h

func _th_at(lx: float, lz: float) -> float:
	var ti := clampi(int(floor(lx / TILE)), -1, 8)
	var tj := clampi(int(floor(lz / TILE)), -1, 8)
	return tile_h[(ti + 1) + (tj + 1) * 10]

# bloc en coordonnees LOCALES, decoupe au chunk ; extra : h, y0, kind, nocol, rot
func _blk(x0: float, z0: float, x1: float, z1: float, extra: Dictionary = {}) -> void:
	var a := maxf(minf(x0, x1), 0.0); var b := minf(maxf(x0, x1), SPAN)
	var c := maxf(minf(z0, z1), 0.0); var d := minf(maxf(z0, z1), SPAN)
	if b - a < 0.02 or d - c < 0.02:
		return
	var e := {"x": (a + b) * 0.5, "z": (c + d) * 0.5, "w": b - a, "d": d - c, "kind": "wall", "rot": 0.0}
	e.merge(extra, true)
	blocks.append(e)

func _in(lx: float, lz: float, m: float = 0.0) -> bool:
	return lx >= -m and lx < SPAN + m and lz >= -m and lz < SPAN + m

func _light(lx: float, lz: float, st: int) -> void:
	if _in(lx, lz) and lx > 0.4 and lx < SPAN - 0.4 and lz > 0.4 and lz < SPAN - 0.4:
		lights_m.append([lx, lz, st])

func _light_state(r: float, p_dead: float, p_flick: float) -> int:
	if laws.light_level <= 0.02:
		return 0
	if r < p_dead: return 0
	if r < p_dead + p_flick: return 1
	return 2

# Quotas de portes non critiques (rapport, regle 19 : L2, L21, L188) :
# 50 % verrouillee, 30 % cul-de-sac vide de 2 x 2 m, 15 % piece connectee, 5 % piege.
const DOOR_QUOTA := {"locked": 0.50, "deadend": 0.30, "open": 0.15, "trap": 0.05}
static func door_quota(q: float) -> String:
	if q < 0.50: return "locked"
	if q < 0.80: return "deadend"
	if q < 0.95: return "open"
	return "trap"
var door_stats := {"locked": 0, "deadend": 0, "open": 0, "trap": 0}

func _door(lx: float, lz: float, along_x: bool, state: String, thick: float = 0.2) -> void:
	if not _in(lx, lz) or lx < 0.7 or lx > SPAN - 0.7 or lz < 0.7 or lz > SPAN - 0.7:
		return
	var d := {"x": lx, "z": lz, "along_x": along_x, "door": 0 if state == "frame" else 1, "thick": thick}
	if state == "locked":
		d["state"] = "locked"
	doors_m.append(d)
	var lw := DOOR_W + 0.04
	lintels.append({"x": lx, "z": lz, "w": lw if along_x else thick, "d": thick if along_x else lw})

# mur le long de x (de x0 a x1, a z, epaisseur t) perce d'ouvertures [centre, largeur]
func _wall_x(x0: float, x1: float, z: float, t: float, gaps: Array, extra: Dictionary = {}) -> void:
	var cur := x0
	var gs := gaps.duplicate()
	gs.sort_custom(func(p, q): return float(p[0]) < float(q[0]))
	for g in gs:
		var g0 := float(g[0]) - float(g[1]) * 0.5
		var g1 := float(g[0]) + float(g[1]) * 0.5
		if g0 > cur:
			_blk(cur, z - t * 0.5, minf(g0, x1), z + t * 0.5, extra)
		cur = maxf(cur, g1)
	if cur < x1:
		_blk(cur, z - t * 0.5, x1, z + t * 0.5, extra)

func _wall_z(z0: float, z1: float, x: float, t: float, gaps: Array, extra: Dictionary = {}) -> void:
	var cur := z0
	var gs := gaps.duplicate()
	gs.sort_custom(func(p, q): return float(p[0]) < float(q[0]))
	for g in gs:
		var g0 := float(g[0]) - float(g[1]) * 0.5
		var g1 := float(g[0]) + float(g[1]) * 0.5
		if g0 > cur:
			_blk(x - t * 0.5, cur, x + t * 0.5, minf(g0, z1), extra)
		cur = maxf(cur, g1)
	if cur < z1:
		_blk(x - t * 0.5, cur, x + t * 0.5, z1, extra)

func _furn(lx: float, lz: float, kind: String, yaw: int) -> void:
	if kind != "" and _in(lx, lz) and lx > 1.0 and lx < SPAN - 1.0 and lz > 1.0 and lz < SPAN - 1.0:
		furniture.append({"kind": kind, "x": lx, "y": maxf(0.0, laws.water_height), "z": lz, "yaw": yaw})

# ------------------------------------------------------------------ objets (rapport 8 : eau d'amande
# 1 / 120 m2 dans les refuges, 1 / 600 m2 ailleurs ; reste selon la densite de ravitaillement)
func _place_items() -> void:
	var ri := Seeds.chunk_rng(useed, lvl, cx, cy, "g_items")
	if free_pts.is_empty():
		return
	var area := float(free_pts.size()) * 4.0
	var n := int(floor(area / 600.0 * clampf(laws.supply_density * 3.0, 0.3, 2.0) + ri.next_float()))
	var grammar_i := gen._grammar_of(laws.archetype)
	for i in mini(n, 4):
		var p: Vector2 = free_pts[ri.range_i(0, free_pts.size() - 1)]
		var kind := Items.pick_kind(ri, grammar_i, laws.danger)
		items.append({"id": "%d_%d_g%d" % [cx, cy, i], "x": p.x + ri.range_f(-0.4, 0.4), "z": p.y + ri.range_f(-0.4, 0.4), "kind": kind})

# ================================================================== RASTER (galeries)
func _r_clear() -> void:
	_open.resize(GN * GN)
	_open.fill(0)

func _r_rect(x0: float, z0: float, x1: float, z1: float, v: int = 1) -> void:
	var i0 := clampi(int(round((minf(x0, x1) - G0) / RES)), 0, GN)
	var i1 := clampi(int(round((maxf(x0, x1) - G0) / RES)), 0, GN)
	var j0 := clampi(int(round((minf(z0, z1) - G0) / RES)), 0, GN)
	var j1 := clampi(int(round((maxf(z0, z1) - G0) / RES)), 0, GN)
	for j in range(j0, j1):
		var row := j * GN
		for i in range(i0, i1):
			_open[row + i] = v

func _r_seg(a: Vector2, b: Vector2, r: float, noise_k: float = 0.0) -> void:
	var mn := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(r + noise_k, r + noise_k)
	var mx := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(r + noise_k, r + noise_k)
	var i0 := clampi(int(floor((mn.x - G0) / RES)), 0, GN)
	var i1 := clampi(int(ceil((mx.x - G0) / RES)), 0, GN)
	var j0 := clampi(int(floor((mn.y - G0) / RES)), 0, GN)
	var j1 := clampi(int(ceil((mx.y - G0) / RES)), 0, GN)
	var ab := b - a
	var L2 := maxf(ab.length_squared(), 0.0001)
	for j in range(j0, j1):
		var pz := G0 + (j + 0.5) * RES
		for i in range(i0, i1):
			var px := G0 + (i + 0.5) * RES
			var p := Vector2(px, pz)
			var t := clampf((p - a).dot(ab) / L2, 0.0, 1.0)
			var d := p.distance_to(a + ab * t)
			var rr := r
			if noise_k > 0.0:
				rr += (_vn(px + ox, pz + oz, 1.7) - 0.5) * 2.0 * noise_k
			if d <= rr:
				_open[j * GN + i] = 1

# bruit de valeur monde (bords rocheux des cavernes)
func _vn(x: float, z: float, sc: float) -> float:
	var fx := x / sc; var fz := z / sc
	var ix := int(floor(fx)); var iz := int(floor(fz))
	var tx := fx - ix; var tz := fz - iz
	tx = tx * tx * (3.0 - 2.0 * tx); tz = tz * tz * (3.0 - 2.0 * tz)
	var a := _hf(ix, iz, 901); var b := _hf(ix + 1, iz, 901)
	var c := _hf(ix, iz + 1, 901); var d := _hf(ix + 1, iz + 1, 901)
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)

func _r_get(lx: float, lz: float) -> bool:
	var i := int(floor((lx - G0) / RES)); var j := int(floor((lz - G0) / RES))
	if i < 0 or j < 0 or i >= GN or j >= GN:
		return false
	return _open[j * GN + i] == 1

func _r_free(lx: float, lz: float, m: float) -> bool:
	for p in [Vector2(0, 0), Vector2(m, 0), Vector2(-m, 0), Vector2(0, m), Vector2(0, -m)]:
		if not _r_get(lx + p.x, lz + p.y):
			return false
	return true

# toutes les cellules pleines du chunk -> rectangles maximaux (masses de murs)
func _r_emit(kind: String) -> void:
	var used := PackedByteArray(); used.resize(GN * GN); used.fill(0)
	var lo := int(round((0.0 - G0) / RES)); var hi := int(round((SPAN - G0) / RES))
	for j in range(lo, hi):
		for i in range(lo, hi):
			var k := j * GN + i
			if _open[k] == 1 or used[k] == 1:
				continue
			var w := 1
			while i + w < hi and _open[k + w] == 0 and used[k + w] == 0:
				w += 1
			var h := 1
			var ok := true
			while j + h < hi and ok:
				var row := (j + h) * GN + i
				for q in w:
					if _open[row + q] == 1 or used[row + q] == 1:
						ok = false; break
				if ok:
					h += 1
			for jj in h:
				for q in w:
					used[(j + jj) * GN + i + q] = 1
			var x0 := G0 + i * RES; var z0 := G0 + j * RES
			blocks.append({"x": x0 + w * RES * 0.5, "z": z0 + h * RES * 0.5, "w": w * RES, "d": h * RES, "kind": kind, "rot": 0.0})

# ------------------------------------------------------------------ treillis mondial
var _P: int = 4
var _loop_p: float = 0.2

# Galeries principales espacees IRREGULIEREMENT : une par bloc de (_P + 1) tuiles, a une position
# tiree dans [1, _P - 1] du bloc. Ecart entre deux troncs : de 3 a 2 * _P - 1 tuiles (18-42 m pour
# _P = 4) au lieu d'une grille fixe de 24 m. Chaque noeud remonte toujours vers un tronc (ouest ou
# nord, voir _force) en un nombre fini de pas : le reseau reste connexe.
func _trunk_at(g: int, salt: int) -> bool:
	var B := _P + 1
	var blk := int(floor(float(g) / B))
	var off := 1 + int(_hf(blk, salt, 109) * float(_P - 1) * 0.9999)
	return g - blk * B == off

func _trunk_r(gj: int) -> bool:
	return _trunk_at(gj, 1)

func _trunk_c(gi: int) -> bool:
	return _trunk_at(gi, 2)

func _force(gi: int, gj: int) -> int:
	if _trunk_r(gj) or _trunk_c(gi):
		return 0
	return 1 if _hf(gi, gj, 103) < 0.5 else 2

func _edge_e(gi: int, gj: int) -> bool:
	if _trunk_r(gj): return true
	if _force(gi + 1, gj) == 2: return true
	return _hf(gi, gj, 101) < _loop_p

func _edge_s(gi: int, gj: int) -> bool:
	if _trunk_c(gi): return true
	if _force(gi, gj + 1) == 1: return true
	return _hf(gi, gj, 102) < _loop_p

func _deg(gi: int, gj: int) -> int:
	return int(_edge_e(gi, gj)) + int(_edge_e(gi - 1, gj)) + int(_edge_s(gi, gj)) + int(_edge_s(gi, gj - 1))

var _jit: float = 1.6
var _cave: bool = false

func _node(gi: int, gj: int) -> Vector2:
	if _cave:
		return Vector2(gi * TILE + 3.0 + (_hf(gi, gj, 211) - 0.5) * 3.4, gj * TILE + 3.0 + (_hf(gi, gj, 212) - 0.5) * 3.4)
	# trame irreguliere : chaque colonne / rangee decalee de +-_jit (pas de 4,4 a 7,6 m), plus un
	# petit decrochement propre au noeud (reseau construit par morceaux, jamais parfaitement aligne)
	var jx := (_hf(gi, gj, 205) - 0.5) * 0.6
	var jz := (_hf(gi, gj, 206) - 0.5) * 0.6
	return Vector2(gi * TILE + 3.0 + (_hf(gi, 0, 201) - 0.5) * 2.0 * _jit + jx, gj * TILE + 3.0 + (_hf(0, gj, 202) - 0.5) * 2.0 * _jit + jz)

var _wmin: float = 1.4
var _wmax: float = 2.4

func _wr(gj: int) -> float:
	return lerpf(_wmin, _wmax, _hf(0, gj, 203)) + (0.3 if _trunk_r(gj) else 0.0)

func _wc(gi: int) -> float:
	return lerpf(_wmin, _wmax, _hf(gi, 0, 204)) + (0.3 if _trunk_c(gi) else 0.0)

func _is_spawn_tile(gi: int, gj: int) -> bool:
	return gi == 2 and gj == 2

func _g_lattice() -> void:
	var g := grammar
	_cave = g == "cave"
	_P = 3 if g == "dark_maze" else 4
	_loop_p = {"utility": 0.18, "electrical": 0.22, "dark_maze": 0.38, "bunker": 0.15, "sewer": 0.25, "cave": 0.30}[g]
	_wmin = _gp("corridor_w", 0, {"utility": 1.4, "electrical": 1.4, "dark_maze": 1.2, "bunker": 1.8, "sewer": 0.95, "cave": 2.4}[g])
	_wmax = _gp("corridor_w", 1, {"utility": 2.4, "electrical": 2.2, "dark_maze": 1.8, "bunker": 2.6, "sewer": 1.2, "cave": 4.2}[g])
	var base_h := laws.ceiling_height
	# hauteurs par tuile
	for tj in range(-1, 9):
		for ti in range(-1, 9):
			var gi := cx * 8 + ti; var gj := cy * 8 + tj
			var h := base_h + (_hf(gi, gj, 301) - 0.5) * 0.3
			match g:
				"sewer":
					# egouts voutes de 1,22 m ; chambres de jonction ou l'on se redresse (troncs croises)
					h = 1.22
					if _trunk_r(gj) and _trunk_c(gi):
						h = 2.6
				"cave":
					h = lerpf(2.5, 5.8, _hf(gi, gj, 302))
				"dark_maze":
					h = base_h
			_th(ti, tj, h)
	_r_clear()
	var dead_ends: Array = []   # [gi, gj, dir vers l'unique voisin]
	for tj in range(-2, 10):
		for ti in range(-2, 10):
			var gi := cx * 8 + ti; var gj := cy * 8 + tj
			var a := _node(gi, gj) - Vector2(ox, oz)
			var we := _wr(gj); var wn := _wc(gi)
			if _edge_e(gi, gj):
				var b := _node(gi + 1, gj) - Vector2(ox, oz)
				if _cave:
					_r_seg(a, b, lerpf(_wmin, _wmax, _hf(gi, gj, 221)) * 0.5, 0.55)
				else:
					var wcap := maxf(we, wn) * 0.5
					_r_rect(a.x - wcap, a.y - we * 0.5, b.x + wcap, a.y + we * 0.5)
			if _edge_s(gi, gj):
				var b2 := _node(gi, gj + 1) - Vector2(ox, oz)
				if _cave:
					_r_seg(a, b2, lerpf(_wmin, _wmax, _hf(gi, gj, 222)) * 0.5, 0.55)
				else:
					var wcap2 := maxf(we, wn) * 0.5
					_r_rect(a.x - wn * 0.5, a.y - wcap2, a.x + wn * 0.5, b2.y + wcap2)
			# chambres : jonctions d'egout, salles de cavernes, abris de bunker
			var deg := _deg(gi, gj)
			if _cave and _hf(gi, gj, 231) < 0.22:
				_r_seg(a, a + Vector2(0.01, 0), lerpf(3.0, 5.2, _hf(gi, gj, 232)), 0.9)
			elif g == "sewer" and _trunk_r(gj) and _trunk_c(gi):
				_r_rect(a.x - 2.6, a.y - 2.6, a.x + 2.6, a.y + 2.6)
			elif g in ["utility", "electrical", "bunker"] and deg >= 2 and not _is_spawn_tile(gi, gj) \
					and _hf(gi, gj, 233) < 0.07:
				# local technique traversant (chaufferie, tableau, pompes), de taille variable,
				# decale par rapport au noeud : casse le rythme des galeries
				var rw := lerpf(3.2, 6.8, _hf(gi, gj, 234))
				var rd := lerpf(2.8, 5.2, _hf(gi, gj, 235))
				var rc := a + Vector2((_hf(gi, gj, 236) - 0.5) * 2.0, (_hf(gi, gj, 237) - 0.5) * 2.0)
				_r_rect(rc.x - rw * 0.5, rc.y - rd * 0.5, rc.x + rw * 0.5, rc.y + rd * 0.5)
			if deg == 1 and not _is_spawn_tile(gi, gj) and not _cave:
				var dir := Vector2i(1, 0) if _edge_e(gi, gj) else (Vector2i(-1, 0) if _edge_e(gi - 1, gj) else (Vector2i(0, 1) if _edge_s(gi, gj) else Vector2i(0, -1)))
				dead_ends.append([gi, gj, dir])
	# point d'apparition toujours degage et relie au noeud de sa tuile
	if cx == 0 and cy == 0:
		var sn := _node(2, 2)
		_r_rect(SPAWN.x - 1.4, SPAWN.y - 1.4, SPAWN.x + 1.4, SPAWN.y + 1.4)
		_r_rect(minf(sn.x, SPAWN.x) - 0.8, SPAWN.y - 0.8, maxf(sn.x, SPAWN.x) + 0.8, SPAWN.y + 0.8)
		_r_rect(sn.x - 0.8, minf(sn.y, SPAWN.y) - 0.8, sn.x + 0.8, maxf(sn.y, SPAWN.y) + 0.8)
	# salles annexes (locaux techniques / cages electriques / abris) au bout des impasses,
	# et barreaux sur <= 25 % des impasses (rapport 6.2)
	var p_room: float = {"utility": 0.35, "electrical": 0.55, "dark_maze": 0.1, "bunker": 0.6, "sewer": 0.0, "cave": 0.0}[g]
	var post_doors: Array = []
	var post_bars: Array = []
	for de in dead_ends:
		var gi: int = de[0]; var gj: int = de[1]; var dir: Vector2i = de[2]
		var n := _node(gi, gj) - Vector2(ox, oz)
		var r := _hf(gi, gj, 241)
		if r < p_room:
			var dq := door_quota(_hf(gi, gj, 261))
			# cul-de-sac : reduit vide de 2 x 2 m ; sinon local technique de 3,6-5 m
			var rs := 2.0 if dq == "deadend" else lerpf(3.6, 5.0, _hf(gi, gj, 242))
			var c := n - Vector2(dir) * (rs * 0.5 - 0.6)
			_r_rect(c.x - rs * 0.5, c.y - rs * 0.5, c.x + rs * 0.5, c.y + rs * 0.5)
			var dp := c + Vector2(dir) * (rs * 0.5 + 0.12)
			post_doors.append([dp, dir, gi, gj, dq])
			if dq == "trap" and _in(c.x, c.y):
				portals.append({"x": c.x, "z": c.y, "y": -1.0, "r": 0.8, "kind": "door"})
		elif r < p_room + 0.2:
			post_bars.append([n + Vector2(dir) * 1.6, dir, gi, gj])
	# etranglements : pas de cote (0,8 m) au Level 3 ; boyaux a ramper (sous-plafond 1,25 m)
	var crawl_p := 0.10 if g in ["electrical", "utility", "cave"] else 0.0
	if bool(laws.gparams.get("crawl", false)):
		crawl_p = 0.18
	var post_crawl: Array = []
	for tj in range(-1, 9):
		for ti in range(-1, 9):
			var gi := cx * 8 + ti; var gj := cy * 8 + tj
			if _is_spawn_tile(gi, gj) or _is_spawn_tile(gi + 1, gj) or _is_spawn_tile(gi, gj + 1):
				continue
			for ax: int in [0, 1]:
				var open := _edge_e(gi, gj) if ax == 0 else _edge_s(gi, gj)
				var trunk := _trunk_r(gj) if ax == 0 else _trunk_c(gi)
				if not open or trunk or g == "sewer":
					continue
				var a := _node(gi, gj) - Vector2(ox, oz)
				var b := (_node(gi + 1, gj) if ax == 0 else _node(gi, gj + 1)) - Vector2(ox, oz)
				var m := (a + b) * 0.5
				var rr := _hf(gi, gj, 251 + ax)
				if rr < crawl_p:
					post_crawl.append([m, ax, (_wr(gj) if ax == 0 else _wc(gi)) if not _cave else 3.0])
				elif g == "electrical" and rr < crawl_p + 0.08 and not _cave:
					# pas de cote : le passage se resserre a 0,8 m sur 2 m
					var w := _wr(gj) if ax == 0 else _wc(gi)
					if ax == 0:
						_r_rect(m.x - 1.0, m.y - w * 0.5 - 0.1, m.x + 1.0, m.y - 0.4, 0)
						_r_rect(m.x - 1.0, m.y + 0.4, m.x + 1.0, m.y + w * 0.5 + 0.1, 0)
					else:
						_r_rect(m.x - w * 0.5 - 0.1, m.y - 1.0, m.x - 0.4, m.y + 1.0, 0)
						_r_rect(m.x + 0.4, m.y - 1.0, m.x + w * 0.5 + 0.1, m.y + 1.0, 0)
	# portes : mur de 25 cm en travers du couloir, ouverture de la largeur d'un battant
	for pd in post_doors:
		var dp: Vector2 = pd[0]; var dir: Vector2i = pd[1]
		var gi: int = pd[2]; var gj: int = pd[3]
		var w := (_wr(gj) if dir.x != 0 else _wc(gi)) + 0.6
		if dir.x != 0:
			_r_rect(dp.x - 0.125, dp.y - w * 0.5, dp.x + 0.125, dp.y + w * 0.5, 0)
			_r_rect(dp.x - 0.2, dp.y - (DOOR_W + 0.32) * 0.5, dp.x + 0.2, dp.y + (DOOR_W + 0.32) * 0.5, 1)
		else:
			_r_rect(dp.x - w * 0.5, dp.y - 0.125, dp.x + w * 0.5, dp.y + 0.125, 0)
			_r_rect(dp.x - (DOOR_W + 0.32) * 0.5, dp.y - 0.2, dp.x + (DOOR_W + 0.32) * 0.5, dp.y + 0.2, 1)
		# quotas Gemini (regle 19) : 50 / 30 / 15 / 5
		var dq: String = pd[4]
		if _in(dp.x, dp.y): door_stats[dq] += 1
		_door(dp.x, dp.y, dir.y != 0, "locked" if dq == "locked" else "open", 0.25)
	# murs pleins
	_r_emit("wall")
	# boyaux bas (a franchir accroupi)
	for pc in post_crawl:
		var m: Vector2 = pc[0]; var ax: int = pc[1]; var w: float = pc[2]
		var hh := _th_at(m.x, m.y)
		if hh < 1.9:
			continue
		# regle 16 : hauteur 1,15-1,35 m (1,25 m), largeur 0,75-1,20 m -> joues laterales
		var y0 := 1.25
		var cw := lerpf(0.75, 1.20, _hf(int(m.x * 7.0) + cx * 97, int(m.y * 7.0) + cy * 89, 255))
		var half := maxf(w * 0.5 + 0.4, cw * 0.5)
		# le boyau est centre sur un demi-metre (au plus 0,5 m de l'axe, toujours dans la galerie
		# des que w >= cw + 1) : la grille de connectivite au metre le voit comme un passage
		var cc: float = m.y if ax == 0 else m.x
		var ca: float = floorf(cc) + 0.5
		if absf(ca - cc) > w * 0.5 - cw * 0.5:
			ca = cc
		if ax == 0:
			_blk(m.x - 1.3, m.y - half, m.x + 1.3, m.y + half, {"y0": y0, "h": hh - y0 + 0.02})
			if w > cw:
				_blk(m.x - 1.3, m.y - half, m.x + 1.3, ca - cw * 0.5, {"h": y0 + 0.01})
				_blk(m.x - 1.3, ca + cw * 0.5, m.x + 1.3, m.y + half, {"h": y0 + 0.01})
		else:
			_blk(m.x - half, m.y - 1.3, m.x + half, m.y + 1.3, {"y0": y0, "h": hh - y0 + 0.02})
			if w > cw:
				_blk(m.x - half, m.y - 1.3, ca - cw * 0.5, m.y + 1.3, {"h": y0 + 0.01})
				_blk(ca + cw * 0.5, m.y - 1.3, m.x + half, m.y + 1.3, {"h": y0 + 0.01})
	# barreaux d'acier en travers des impasses
	for pb in post_bars:
		var bp: Vector2 = pb[0]; var dir: Vector2i = pb[1]
		var gi: int = pb[2]; var gj: int = pb[3]
		var w := (_wr(gj) if dir.x != 0 else _wc(gi)) + 0.3
		var hh := _th_at(bp.x, bp.y)
		var nb := int(w / 0.14)
		for k in nb:
			var u := -w * 0.5 + (k + 0.5) * w / nb
			if dir.x != 0:
				_blk(bp.x - 0.02, bp.y + u - 0.018, bp.x + 0.02, bp.y + u + 0.018, {"h": hh, "kind": "frame"})
			else:
				_blk(bp.x + u - 0.018, bp.y - 0.02, bp.x + u + 0.018, bp.y + 0.02, {"h": hh, "kind": "frame"})
		for yy: float in [0.12, 1.05, 2.05]:
			if dir.x != 0:
				_blk(bp.x - 0.035, bp.y - w * 0.5, bp.x + 0.035, bp.y + w * 0.5, {"y0": yy, "h": 0.05, "kind": "frame", "nocol": true})
			else:
				_blk(bp.x - w * 0.5, bp.y - 0.035, bp.x + w * 0.5, bp.y + 0.035, {"y0": yy, "h": 0.05, "kind": "frame", "nocol": true})
	# lumieres (tubes T8 au-dessus des noeuds), tuyaux le long des troncs, flaques
	var lp: Array = {"utility": [0.22, 0.22], "electrical": [0.25, 0.25], "dark_maze": [1.0, 0.0], "bunker": [0.2, 0.15], "sewer": [1.0, 0.0], "cave": [1.0, 0.0]}[g]
	for tj in range(0, 8):
		for ti in range(0, 8):
			var gi := cx * 8 + ti; var gj := cy * 8 + tj
			var n := _node(gi, gj) - Vector2(ox, oz)
			if not _r_get(n.x, n.y):
				continue
			free_pts.append(n)
			if not _cave and float(lp[0]) < 1.0:
				_light(n.x, n.y, _light_state(_hf(gi, gj, 271), lp[0], lp[1]))
			if laws.pipe_density > 0.05 and g != "sewer" and not _cave:
				for ax: int in [0, 1]:
					var open := _edge_e(gi, gj) if ax == 0 else _edge_s(gi, gj)
					if not open or _hf(gi, gj, 281 + ax) > laws.pipe_density * 0.8:
						continue
					var b := (_node(gi + 1, gj) if ax == 0 else _node(gi, gj + 1)) - Vector2(ox, oz)
					var w := (_wr(gj) if ax == 0 else _wc(gi))
					var side := -1.0 if _hf(gi, gj, 283 + ax) < 0.5 else 1.0
					if ax == 0:
						var x0 := clampf(n.x, 0.0, SPAN); var x1 := clampf(b.x, 0.0, SPAN)
						if x1 - x0 > 1.0:
							pipes_m.append({"x": (x0 + x1) * 0.5, "z": n.y + side * w * 0.5, "len": x1 - x0, "along_x": true,
								"off": -side * 0.13, "steam": _hf(gi, gj, 285) < 0.12})
					else:
						var z0 := clampf(n.y, 0.0, SPAN); var z1 := clampf(b.y, 0.0, SPAN)
						if z1 - z0 > 1.0:
							pipes_m.append({"x": n.x + side * w * 0.5, "z": (z0 + z1) * 0.5, "len": z1 - z0, "along_x": false,
								"off": -side * 0.13, "steam": _hf(gi, gj, 286) < 0.12})
			if (g in ["sewer", "cave", "utility"]) and _hf(gi, gj, 291) < 0.25:
				damp.append([n.x, n.y, lerpf(0.7, 1.6, _hf(gi, gj, 292))])
	# flux d'egout : ruisseau continu au centre des troncs
	if g == "sewer":
		for tj in range(0, 8):
			var gj := cy * 8 + tj
			if _trunk_r(gj):
				var z := _node(0, gj).y - oz
				for k in 4:
					damp.append([6.0 + k * 12.0, z, 2.6])

# ================================================================== PEIGNE (hotel / mall)
# Tranches monde de largeurs irregulieres, partagees par toutes les bandes (les couloirs
# transversaux traversent donc tout le batiment). Ancre tous les 64 m ; dans chaque bloc,
# une tranche (d'indice tire entre 0 et 2) est un couloir transversal.
# Renvoie des [x0_monde, x1_monde, id, cross].
func _comb_slots(x_from: float, x_to: float, cross_w: float) -> Array:
	var out: Array = []
	var blk := int(floor(x_from / 64.0))
	while blk * 64.0 < x_to:
		var x := blk * 64.0
		var end := (blk + 1) * 64.0
		var cross_i := int(_hf(blk, 0, 461) * 2.999)
		var i := 0
		while x < end - 0.01:
			var cross := i == cross_i
			var w := cross_w if cross else lerpf(3.4, 5.2, _hf(blk, i, 462))
			# la derniere tranche du bloc absorbe le reste (jamais une chambre de 50 cm)
			if end - (x + w) < 3.4:
				w = end - x
			if x + w > x_from and x < x_to:
				out.append([x, x + w, blk * 32 + i, cross])
			x += w
			i += 1
		blk += 1
	return out

func _g_comb(mall: bool) -> void:
	if not mall:
		_g_hotel()
		return
	_g_comb_regular(true)

# Level 5 « Terror Hotel » : couloirs d'hotel sans fin, chambres numerotees de tailles inegales,
# suites, salons ouverts sur le couloir, couloirs transversaux irreguliers.
func _g_hotel() -> void:
	var cw := lerpf(_gp("corridor_w", 0, 2.4), _gp("corridor_w", 1, 3.0), _hf(0, 0, 401))
	var period := cw + 2.0 * 4.6               # pas moyen des bandes (couloir + deux rangees)
	var zref := SPAWN.y
	var H := laws.ceiling_height
	var t := 0.16
	var rr := Seeds.chunk_rng(useed, lvl, cx, cy, "g_comb")
	var slots := _comb_slots(ox - 8.0, ox + SPAN + 8.0, minf(cw + 0.6, 3.6))
	var k0 := int(floor((oz - zref - period) / period))
	var k1 := int(ceil((oz + SPAN - zref + period) / period))
	var cross_xs: Array = []
	for sl in slots:
		if bool(sl[3]):
			cross_xs.append([(float(sl[0]) + float(sl[1])) * 0.5 - ox, float(sl[1]) - float(sl[0]) - 0.6])
	for k in range(k0, k1 + 1):
		# le couloir n'est pas centre dans sa bande : profondeurs nord / sud differentes
		var zc := zref + k * period + (_hf(k, 0, 463) - 0.5) * 1.1 - oz
		var zn := zc - cw * 0.5; var zs := zc + cw * 0.5
		var zback_n := zref + (k - 0.5) * period - oz
		var zback_s := zref + (k + 0.5) * period - oz
		# mur de fond partage (perce aux couloirs transversaux et a l'interieur des salles de bal)
		var back_gaps: Array = cross_xs.duplicate()
		var gz := int(floor(k / float(HALL_BANDS)))
		if posmod(k, HALL_BANDS) != HALL_BANDS - 1:
			for sl in slots:
				if _hotel_hall(_slot_blk(sl), gz):
					back_gaps.append([(float(sl[0]) + float(sl[1])) * 0.5 - ox, float(sl[1]) - float(sl[0]) + 0.02])
		_wall_x(-0.1, SPAN + 0.1, zback_s, 0.24, back_gaps)
		var gaps_n: Array = []
		var gaps_s: Array = []
		for sl in slots:
			var xa: float = float(sl[0]) - ox
			var xb: float = float(sl[1]) - ox
			var sid: int = sl[2]
			var xm := (xa + xb) * 0.5
			var sw := xb - xa
			var sb := _slot_blk(sl)
			if _hotel_hall(sb, gz):
				_hotel_hall_slot(sl, sb, gz, k, zc, cw, zback_n, zback_s, t, gaps_n, gaps_s, rr)
				continue
			if bool(sl[3]):
				var cwx := sw - 0.6
				gaps_n.append([xm, cwx]); gaps_s.append([xm, cwx])
				_wall_z(zback_n, zn, xa, t, [])
				_wall_z(zback_n, zn, xb, t, [])
				_wall_z(zs, zback_s, xa, t, [])
				_wall_z(zs, zback_s, xb, t, [])
				_light(xm, (zback_n + zn) * 0.5, _light_state(_hf(sid, k, 411), 0.12, 0.15))
				_light(xm, (zs + zback_s) * 0.5, _light_state(_hf(sid, k, 412), 0.12, 0.15))
				free_pts.append(Vector2(xm, (zback_n + zn) * 0.5))
				# ascenseur dans le couloir principal, face au transversal
				_blk(xm - 0.85, zs - 0.02, xm + 0.85, zs + 0.08, {"h": 2.25, "kind": "frame", "nocol": true})
				continue
			for side: int in [-1, 1]:
				var zwall := zn if side < 0 else zs
				var zfar := zback_n if side < 0 else zback_s
				var zr := (zwall + zfar) * 0.5
				var kk := k * 2 + (0 if side < 0 else 1)
				# cloison ouest : absente 14 % du temps -> suite (deux chambres reunies)
				if _hf(sid, kk, 464) >= 0.14:
					_wall_z(minf(zfar, zwall), maxf(zfar, zwall), xa, t * 0.8, [])
				var hs := _hf(sid, kk, 421)
				if _hf(sid, kk, 465) < 0.06:
					# salon / palier ouvert sur le couloir : pas de facade, un ou deux meubles
					var ow := sw - 0.9
					if side < 0: gaps_n.append([xm, ow])
					else: gaps_s.append([xm, ow])
					_blk(xm - ow * 0.5, zwall - t * 0.5, xm + ow * 0.5, zwall + t * 0.5, {"y0": 2.35, "h": maxf(0.3, H - 2.35 + 0.05)})
					free_pts.append(Vector2(xm, zr))
					_furn(xm - sw * 0.2, zr + side * 0.6, gen._pick_furniture(rr, laws.archetype), rr.range_i(0, 3))
					_light(xm, zr, _light_state(_hf(sid, k, 466 + side), 0.2, 0.2))
					continue
				# chambre : porte numerotee, decalee dans la tranche
				var dx := clampf(xm + (_hf(sid, kk, 467) - 0.5) * (sw - 2.0), xa + 0.95, xb - 0.95)
				if side < 0: gaps_n.append([dx, DOOR_W + 0.04])
				else: gaps_s.append([dx, DOOR_W + 0.04])
				# quotas (regle 19) : 50 % verrouillee, 30 % reduit vide 2 x 2 m, 15 % chambre, 5 % piege
				var dq := door_quota(hs)
				var st := "locked" if dq == "locked" else "open"
				if _in(dx, zwall) and dx > 0.7 and dx < SPAN - 0.7: door_stats[dq] += 1
				_door(dx, zwall, true, st, t)
				if dq == "deadend":
					var zb := zwall + side * 2.0
					_blk(dx - 1.2, minf(zwall, zb), dx - 1.0, maxf(zwall, zb))
					_blk(dx + 1.0, minf(zwall, zb), dx + 1.2, maxf(zwall, zb))
					_blk(dx - 1.2, zb - 0.1, dx + 1.2, zb + 0.1)
					st = "locked"
				elif dq == "trap" and _in(dx, zr):
					portals.append({"x": dx, "z": zr, "y": -1.0, "r": 0.8, "kind": "door"})
				# numero : etage tire par bande, puis numero de chambre
				var num := (1 + posmod(k, 9)) * 100 + posmod(sid, 97) + 1
				if _in(dx, zwall) and dx > 0.7 and dx < SPAN - 0.7:
					labels.append({"x": dx + DOOR_W * 0.5 + 0.22, "y": 1.65, "z": zwall - side * (t * 0.5 + 0.012), "text": str(num), "yaw": 0.0 if side > 0 else PI})
				if st != "locked":
					free_pts.append(Vector2(xm, zr))
					_furn(xm + rr.range_f(-sw * 0.25, sw * 0.25), zr + side * 0.8, gen._pick_furniture(rr, laws.archetype), rr.range_i(0, 3))
					_light(xm, zr, _light_state(_hf(sid, k, 441 + side), 0.25, 0.15))
			# appliques du couloir, une tranche sur deux, irregulieres
			if _hf(sid, k, 453) < 0.55:
				_light(xm, zc, _light_state(_hf(sid, k, 454), 0.12, 0.18))
			free_pts.append(Vector2(xm, zc))
		_wall_x(-0.1, SPAN + 0.1, zn, t, gaps_n)
		_wall_x(-0.1, SPAN + 0.1, zs, t, gaps_s)

# Salles de bal : un bloc de 64 m sur HALL_BANDS bandes (environ 40 m), tire par le monde,
# remplace chambres et cloisons par une grande salle a colonnes que les couloirs traversent.
const HALL_BANDS := 4
const HALL_P := 0.11

func _slot_blk(sl: Array) -> int:
	return int(floor((float(sl[0]) + 0.01) / 64.0))

func _hotel_hall(blk: int, gz: int) -> bool:
	return _hf(blk, gz, 470) < HALL_P

func _hotel_hall_slot(sl: Array, blk: int, gz: int, k: int, zc: float, cw: float,
		zback_n: float, zback_s: float, t: float, gaps_n: Array, gaps_s: Array, rr: Rng) -> void:
	var xa: float = float(sl[0]) - ox
	var xb: float = float(sl[1]) - ox
	var xm := (xa + xb) * 0.5
	var sw := xb - xa
	var zn := zc - cw * 0.5; var zs := zc + cw * 0.5
	gaps_n.append([xm, sw + 0.02]); gaps_s.append([xm, sw + 0.02])
	# bords est / ouest de la salle : on referme les chambres voisines
	var first := absf(float(sl[0]) - blk * 64.0) < 0.02
	var last := absf(float(sl[1]) - (blk + 1) * 64.0) < 0.02
	for e: Array in [[first, blk - 1, xa], [last, blk + 1, xb]]:
		if bool(e[0]) and not _hotel_hall(int(e[1]), gz):
			_wall_z(zback_n, zn, float(e[2]), t, [])
			_wall_z(zs, zback_s, float(e[2]), t, [])
	# colonnes sur une grille monde de 6 m, hors de l'axe du couloir
	var g0 := int(ceil((float(sl[0]) - 3.0) / 6.0))
	var g1 := int(floor((float(sl[1]) - 3.0) / 6.0))
	var zw0 := zback_n + oz; var zw1 := zback_s + oz
	for gi in range(g0, g1 + 1):
		var wx := gi * 6.0 + 3.0
		for gj in range(int(ceil(zw0 / 6.0)), int(floor(zw1 / 6.0)) + 1):
			var wz := gj * 6.0
			var lx := wx - ox; var lz := wz - oz
			if absf(lz - zc) < cw * 0.5 + 0.6 or lz - zback_n < 0.8 or zback_s - lz < 0.8:
				continue
			if absf(wx - float(sl[0])) < 0.5 or absf(wx - float(sl[1])) < 0.5:
				continue
			_blk(lx - 0.3, lz - 0.3, lx + 0.3, lz + 0.3, {"kind": "pillar"})
			if _hf(gi, gj, 471) < 0.5:
				_light(lx, lz + 3.0, _light_state(_hf(gi, gj, 472), 0.18, 0.2))
	# mobilier epars (tables rondes, chaises renversees)
	for side: int in [-1, 1]:
		var zr := ((zn + zback_n) * 0.5) if side < 0 else ((zs + zback_s) * 0.5)
		free_pts.append(Vector2(xm, zr))
		if _hf(int(sl[2]), k * 2 + side, 473) < 0.35:
			_furn(xm + rr.range_f(-sw * 0.3, sw * 0.3), zr, gen._pick_furniture(rr, laws.archetype), rr.range_i(0, 3))
	free_pts.append(Vector2(xm, zc))

# version a pas fixe (galerie marchande ; l'hotel l'utilisait avant)
func _g_comb_regular(mall: bool) -> void:
	var cw := lerpf(_gp("corridor_w", 0, 8.0 if mall else 2.4), _gp("corridor_w", 1, 12.0 if mall else 3.0), _hf(0, 0, 401))
	var depth := 10.0 if mall else 4.6        # profondeur des chambres / boutiques
	var slot := 8.0 if mall else 4.0          # largeur d'une chambre / boutique
	var period := cw + 2.0 * depth            # couloir + deux rangees adossees
	var zref := SPAWN.y                       # le point d'apparition est dans un couloir
	var xref := SPAWN.x
	var cross_every := 9 if mall else 18      # couloir transversal tous les 72 m
	var H := laws.ceiling_height
	var t := 0.22 if mall else 0.16
	var rr := Seeds.chunk_rng(useed, lvl, cx, cy, "g_comb")
	# degradation du Level 33 (rapport 7) : D = clamp(distance / 1500, 0, 1)
	var D := clampf(Vector2(ox + 24.0, oz + 24.0).length() / 1500.0, 0.0, 1.0) if lvl == "33" else 0.15
	var k0 := int(floor((oz - zref - period) / period))
	var k1 := int(ceil((oz + SPAN - zref + period) / period))
	for k in range(k0, k1 + 1):
		var zc := zref + k * period - oz            # centre du couloir (local)
		var zn := zc - cw * 0.5; var zs := zc + cw * 0.5
		var zback_n := zn - depth; var zback_s := zs + depth
		# mur de fond partage entre deux rangees
		_blk(-0.1, zback_s - 0.12, SPAN + 0.1, zback_s + 0.12)
		var s0 := int(floor((ox - xref) / slot)) - 1
		var s1 := int(ceil((ox + SPAN - xref) / slot)) + 1
		var gaps_n: Array = []
		var gaps_s: Array = []
		for s in range(s0, s1 + 1):
			var xa := xref + s * slot - slot * 0.5 - ox      # bord ouest de la tranche
			var xm := xa + slot * 0.5
			var cross := posmod(s, cross_every) == 0
			if cross:
				# couloir transversal : ouvertures pleine largeur et murs lateraux
				gaps_n.append([xm, slot - 0.6]); gaps_s.append([xm, slot - 0.6])
				var cwx := minf(cw, slot - 0.6)
				_wall_z(zback_n, zn, xm - cwx * 0.5, t, [])
				_wall_z(zback_n, zn, xm + cwx * 0.5, t, [])
				_wall_z(zs, zback_s, xm - cwx * 0.5, t, [])
				_wall_z(zs, zback_s, xm + cwx * 0.5, t, [])
				_light(xm, zn - depth * 0.5, _light_state(_hf(s, k, 411), 0.1 + 0.5 * D, 0.15))
				_light(xm, zs + depth * 0.5, _light_state(_hf(s, k, 412), 0.1 + 0.5 * D, 0.15))
				free_pts.append(Vector2(xm, zn - depth * 0.5))
				continue
			# cloison entre deux chambres
			_wall_z(zback_n, zn, xa, t * 0.8, [])
			_wall_z(zs, zback_s, xa, t * 0.8, [])
			for side: int in [-1, 1]:
				var zr := zn - depth * 0.5 if side < 0 else zs + depth * 0.5
				var zwall := zn if side < 0 else zs
				var hs := _hf(s, k * 2 + (0 if side < 0 else 1), 421)
				if mall:
					# vitrine : grande ouverture + bandeau ; rideau metallique baisse sur certaines
					var gw := slot - 1.2
					if side < 0: gaps_n.append([xm, gw])
					else: gaps_s.append([xm, gw])
					_blk(xm - gw * 0.5, zwall - t * 0.5, xm + gw * 0.5, zwall + t * 0.5, {"y0": 3.4, "h": maxf(0.3, H - 3.4 + 0.05)})
					if hs < 0.18 + 0.4 * D:
						_blk(xm - gw * 0.5, zwall - 0.04, xm + gw * 0.5, zwall + 0.04, {"h": 3.4, "kind": "frame"})
					else:
						free_pts.append(Vector2(xm, zr))
						var fk := gen._pick_furniture(rr, laws.archetype)
						_furn(xm - 1.8, zr, fk, rr.range_i(0, 3))
						_furn(xm + 1.8, zr + 1.5, gen._pick_furniture(rr, laws.archetype), rr.range_i(0, 3))
					_light(xm, zr, _light_state(_hf(s, k, 431 + side), 0.08 + 0.55 * D, 0.12))
				else:
					# chambre d'hotel : porte numerotee, verrouillee 1 fois sur 2
					var dz := zwall
					if side < 0: gaps_n.append([xm, DOOR_W + 0.04])
					else: gaps_s.append([xm, DOOR_W + 0.04])
					# quotas (regle 19) : 50 % verrouillee, 30 % reduit vide 2 x 2 m, 15 % chambre, 5 % piege
					var dq := door_quota(hs)
					var st := "locked" if dq == "locked" else "open"
					if _in(xm, dz) and xm > 0.7 and xm < SPAN - 0.7: door_stats[dq] += 1
					_door(xm, dz, true, st, t)
					if dq == "deadend":
						var zb := zwall + side * 2.0
						_blk(xm - 1.2, minf(zwall, zb), xm - 1.0, maxf(zwall, zb))
						_blk(xm + 1.0, minf(zwall, zb), xm + 1.2, maxf(zwall, zb))
						_blk(xm - 1.2, zb - 0.1, xm + 1.2, zb + 0.1)
						st = "locked"   # rien a meubler derriere : le reduit reste vide
					elif dq == "trap" and _in(xm, zr):
						portals.append({"x": xm, "z": zr, "y": -1.0, "r": 0.8, "kind": "door"})
					var num := 100 + posmod(s, 900)
					if _in(xm, dz) and xm > 0.7 and xm < SPAN - 0.7:
						labels.append({"x": xm + DOOR_W * 0.5 + 0.22, "y": 1.65, "z": dz - side * (t * 0.5 + 0.012), "text": str(num), "yaw": 0.0 if side > 0 else PI})
					if st != "locked":
						free_pts.append(Vector2(xm, zr))
						_furn(xm + rr.range_f(-1.0, 1.0), zr + side * 1.0, gen._pick_furniture(rr, laws.archetype), rr.range_i(0, 3))
						_light(xm, zr, _light_state(_hf(s, k, 441 + side), 0.25, 0.15))
			# lumieres du couloir
			if mall:
				_light(xm, zc - cw * 0.25, _light_state(_hf(s, k, 451), 0.06 + 0.6 * D, 0.1))
				_light(xm, zc + cw * 0.25, _light_state(_hf(s, k, 452), 0.06 + 0.6 * D, 0.1))
				if posmod(s, 3) == 0:
					_blk(xm - 0.4, zc - 0.4, xm + 0.4, zc + 0.4)   # piliers au centre de la galerie
			elif posmod(s, 2) == 0:
				_light(xm, zc, _light_state(_hf(s, k, 453), 0.12, 0.18))
				# ascenseur tous les 72 m (rapport 6.2 : un escalier ou un ascenseur tous les 60-90 m)
			if not mall and posmod(s, cross_every) == 1:
				_blk(xm - 0.85, zn - 0.08, xm + 0.85, zn + 0.02, {"h": 2.25, "kind": "frame", "nocol": true})
				_blk(xm - 0.02, zn - 0.10, xm + 0.02, zn + 0.03, {"h": 2.25, "kind": "dark", "nocol": true})
			free_pts.append(Vector2(xm, zc))
			if D > 0.3 and rr.next_float() < D * 0.5:
				damp.append([xm, zc + rr.range_f(-cw * 0.3, cw * 0.3), rr.range_f(0.8, 2.0)])
		_wall_x(-0.1, SPAN + 0.1, zn, t, gaps_n)
		_wall_x(-0.1, SPAN + 0.1, zs, t, gaps_s)
	# mur de fond : recoupe la ou passent les couloirs transversaux
	var kept: Array = []
	var xs: Array = []
	var s0b := int(floor((ox - xref) / slot)) - 1
	var s1b := int(ceil((ox + SPAN - xref) / slot)) + 1
	for s in range(s0b, s1b + 1):
		if posmod(s, cross_every) == 0:
			xs.append(xref + s * slot - ox)
	for b in blocks:
		var dict: Dictionary = b
		if not dict.has("h") and float(dict["w"]) > 40.0 and float(dict["d"]) < 0.3 and not xs.is_empty():
			var z := float(dict["z"])
			var bt := float(dict["d"])
			var gs: Array = []
			for xx in xs:
				gs.append([xx, minf(cw, slot - 0.6)])
			# remplace le mur plein par un mur perce
			var save := blocks
			blocks = []
			_wall_x(-0.1, SPAN + 0.1, z, bt, gs)
			kept.append_array(blocks)
			blocks = save
		else:
			kept.append(dict)
	blocks = kept

# ================================================================== POOLROOMS (rapport 6.2)
# ================================================================== POOLROOMS (Level 37 « Sublimity »)
# Rapport Gemini (recherche/poolrooms_gemini.txt), fiche des 30 regles. Le monde est pave de
# cellules de 24 m (4 tuiles) ; chaque cellule tire une typologie parmi les 12 du rapport (regle 14),
# ponderee par une macro-zone de 96 m (5 biomes, tableau « Structure a grande echelle »).
const POOL_C := 24.0
# typologie -> poids de base (regle 14, somme = 100)
const POOL_TYPES := {"corridor": 24.0, "basin": 18.0, "hall": 12.0, "tunnel": 10.0, "arches": 9.0,
	"stairs": 8.0, "plage": 5.0, "pit": 4.0, "mezz": 4.0, "windows": 3.0, "slide": 2.0, "grate": 1.0}
# multiplicateurs par zone : 1 lumineuse, 2 labyrinthe, 3 obscure, 4 profondeurs, 5 galerie
const POOL_ZONE_MUL := {
	1: {"hall": 1.6, "arches": 1.4, "windows": 1.5, "basin": 1.2, "tunnel": 0.4, "pit": 0.0, "grate": 0.5},
	2: {"corridor": 1.8, "plage": 1.6, "stairs": 1.2, "hall": 0.5, "pit": 0.0},
	3: {"tunnel": 3.0, "corridor": 1.5, "hall": 0.3, "windows": 0.0, "pit": 0.5, "slide": 0.0, "mezz": 0.3},
	4: {"pit": 6.0, "stairs": 2.5, "basin": 1.5, "grate": 4.0, "hall": 0.6, "windows": 0.0, "slide": 0.0, "plage": 0.5},
	5: {"windows": 6.0, "mezz": 4.0, "slide": 4.0, "hall": 1.5, "tunnel": 0.3},
}
const POOL_WATER := 0.22  # pellicule de base (cheville) ; voir data/level_grammar.json

func _pool_zone_raw(sx: int, sz: int) -> int:
	# tirages bruts compenses : le tampon de Zone 2 (bords de secteur face a la Zone 1) et la
	# zone d'apparition grignotent les Zones 3-4 ; cibles effectives 45 / 25 / 15 / 10 / 5 %
	var r := _hf(sx, sz, 601)
	if r < 0.40: return 1
	if r < 0.50: return 2
	if r < 0.76: return 3
	if r < 0.92: return 4
	return 5

# zone d'une cellule : apparition en Zone 1, Zones 3-4 au-dela de 40 m, tampon de Zone 2 au bord
# d'un secteur oppose (1 contre 3/4)
func _pool_zone(gx: int, gz: int) -> int:
	var sx := int(floorf(gx / 4.0)); var sz := int(floorf(gz / 4.0))
	var z := _pool_zone_raw(sx, sz)
	if sx == 0 and sz == 0:
		return 1
	var cc := Vector2((gx + 0.5) * POOL_C, (gz + 0.5) * POOL_C)
	if z in [3, 4] and cc.distance_to(SPAWN) < 40.0 + POOL_C * 0.5:
		return 2
	if z in [3, 4]:
		var lx := posmod(gx, 4); var lz := posmod(gz, 4)
		var nb := []
		if lx == 0: nb.append(_pool_zone_raw(sx - 1, sz))
		if lx == 3: nb.append(_pool_zone_raw(sx + 1, sz))
		if lz == 0: nb.append(_pool_zone_raw(sx, sz - 1))
		if lz == 3: nb.append(_pool_zone_raw(sx, sz + 1))
		if 1 in nb:
			return 2
	return z

func _pool_type_raw(gx: int, gz: int) -> String:
	if gx == 0 and gz == 0:
		return "hall"   # cellule d'apparition : grand hall lumineux
	var z := _pool_zone(gx, gz)
	var mul: Dictionary = POOL_ZONE_MUL[z]
	var tot := 0.0
	for k in POOL_TYPES:
		tot += float(POOL_TYPES[k]) * float(mul.get(k, 1.0))
	var r := _hf(gx, gz, 602) * tot
	for k in POOL_TYPES:
		r -= float(POOL_TYPES[k]) * float(mul.get(k, 1.0))
		if r <= 0.0:
			return k
	return "corridor"

# regle 22 : jamais deux grands halls voisins (le hall de plus faible priorite devient une galerie)
func _pool_type(gx: int, gz: int) -> String:
	var t := _pool_type_raw(gx, gz)
	if t == "hall" and not (gx == 0 and gz == 0):
		var me := _hf(gx, gz, 603)
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx := gx + d.x; var nz := gz + d.y
			if _pool_type_raw(nx, nz) == "hall" and ((nx == 0 and nz == 0) or _hf(nx, nz, 603) > me):
				return "arches"
	return t

# hauteur sous plafond (regle 11) : tunnels 2,1 m, couloirs 3,5, salles 5,5, atriums 11-18, puits 18-28
func _pool_height(t: String, gx: int, gz: int) -> float:
	var r := _hf(gx, gz, 604)
	match t:
		"tunnel": return lerpf(2.05, 2.4, r)
		"corridor": return lerpf(2.6, 5.0, r * r)
		"basin": return lerpf(4.0, 8.0, r)
		"hall": return lerpf(7.0, 18.0, r * r * 0.4 + r * 0.6)
		"arches": return lerpf(3.5, 7.5, r)
		"stairs": return lerpf(3.0, 9.0, r)
		"plage": return lerpf(2.8, 6.0, r)
		"pit": return lerpf(14.0, 24.0, r)
		"mezz": return lerpf(8.0, 14.0, r)
		"windows": return lerpf(5.0, 15.0, r)
		"slide": return lerpf(7.5, 12.0, r)
		"grate": return lerpf(3.5, 12.0, r)
	return 4.6

# ouvertures possedees par une cellule (murs ouest = cote 0, nord = cote 1) : [centre local au bord, largeur]
# socket (regle 15) : couloir 3 m, arche large 5 m, tunnel bas 2 m (si l'une des deux cellules est un tunnel)
func _pool_openings(gx: int, gz: int, side: int) -> Array:
	var nx := gx - 1 if side == 0 else gx
	var nz := gz if side == 0 else gz - 1
	var low := _pool_type(gx, gz) == "tunnel" or _pool_type(nx, nz) == "tunnel"
	var wide := (_pool_type(gx, gz) in ["hall", "arches", "windows"]) and (_pool_type(nx, nz) in ["hall", "arches", "windows", "basin"])
	var n := 1 + int(_hf(gx, gz, 611 + side) < 0.55)
	var out: Array = []
	for q in n:
		var w := 2.0 if low else (5.0 if wide and q == 0 else 3.0)
		var c := 4.0 + floorf(_hf(gx, gz, 613 + side * 4 + q) * 16.0)
		if n == 2:
			c = (4.0 + floorf(_hf(gx, gz, 613 + side * 4) * 6.0)) if q == 0 else (14.0 + floorf(_hf(gx, gz, 617 + side * 4) * 6.0))
		out.append([c, w, low])
	return out

func _g_pool() -> void:
	_r_clear()
	_open.fill(1)
	var carve_any := false
	for rj: int in [0, 1]:
		for ri: int in [0, 1]:
			var gx := cx * 2 + ri; var gz := cy * 2 + rj
			var x0 := ri * POOL_C; var z0 := rj * POOL_C
			var t := _pool_type(gx, gz)
			var z := _pool_zone(gx, gz)
			var h := _pool_height(t, gx, gz)
			for tj in 4:
				for ti in 4:
					_th(ri * 4 + ti, rj * 4 + tj, h)
			# murs ouest et nord possedes par la cellule, perces des ouvertures typees
			for side: int in [0, 1]:
				var ops := _pool_openings(gx, gz, side)
				var gaps: Array = []
				for o in ops:
					gaps.append([(z0 if side == 0 else x0) + float(o[0]), float(o[1])])
					if bool(o[2]):
						# linteau du passage bas : on s'avance sous une retombee a 2,1 m
						var oc := (z0 if side == 0 else x0) + float(o[0])
						if side == 0: _blk(x0 - 0.2, oc - 1.0, x0 + 0.2, oc + 1.0, {"y0": 2.1, "h": 40.0})
						else: _blk(oc - 1.0, z0 - 0.2, oc + 1.0, z0 + 0.2, {"y0": 2.1, "h": 40.0})
				if side == 0: _wall_z(z0, z0 + POOL_C, x0, 0.4, gaps)
				else: _wall_x(x0, x0 + POOL_C, z0, 0.4, gaps)
			var lit := _pool_lit(z, gx, gz)
			match t:
				"corridor", "tunnel":
					carve_any = true
					_pool_corridors(gx, gz, x0, z0, t == "tunnel", lit, z)
				"basin":
					_pool_basin_room(gx, gz, x0, z0, h, z, lit, false)
				"grate":
					_pool_basin_room(gx, gz, x0, z0, h, z, lit, true)
				"hall":
					_pool_hall(gx, gz, x0, z0, h, z, lit)
				"arches":
					_pool_arches(gx, gz, x0, z0, h, z, lit)
				"stairs":
					_pool_stair_room(gx, gz, x0, z0, h, z, lit)
				"plage":
					_pool_plage(gx, gz, x0, z0, h, z, lit)
				"pit":
					_pool_pit(gx, gz, x0, z0, h, lit)
				"mezz":
					_pool_mezz(gx, gz, x0, z0, h, lit, false)
				"slide":
					_pool_mezz(gx, gz, x0, z0, h, lit, true)
				"windows":
					_pool_windows(gx, gz, x0, z0, h, z)
			# regle 30 : objets dans moins de 1 % des salles (bouee derivante, frite, planche)
			if _hf(gx, gz, 690) < 0.009 and t in ["basin", "hall", "arches", "stairs", "plage"]:
				var props := ["pool_ring", "pool_buoy", "pool_noodle", "pool_kickboard", "beach_ball"]
				_furn(x0 + 6.0 + _hf(gx, gz, 691) * 12.0, z0 + 6.0 + _hf(gx, gz, 692) * 12.0,
					props[int(_hf(gx, gz, 693) * props.size()) % props.size()], int(_hf(gx, gz, 694) * 4.0))
	if carve_any:
		_r_emit("wall")

# regle 2 : 15 % de secteurs sans lumiere directe ; Zone 3 entierement obscure
func _pool_lit(z: int, gx: int, gz: int) -> bool:
	if gx == 0 and gz == 0: return true
	if z == 3: return false
	return _hf(gx, gz, 605) >= 0.15

# puits zenithal (regle 16) : decale de l'axe median dans 70 % des cas, 5 400-6 200 K, 25-55 deg
func _pool_sky(gx: int, gz: int, k: int, x: float, z: float, w: float, d: float) -> void:
	var r := _hf(gx * 7 + k, gz, 620)
	skylights.append({"x": x, "z": z, "w": w, "d": d, "depth": lerpf(2.0, 6.0, r),
		"kelvin": lerpf(5400.0, 6200.0, _hf(gx, gz * 5 + k, 621)),
		"tilt": lerpf(25.0, 55.0, _hf(gx + k, gz, 622)), "yaw": _hf(gx, gz + k, 623) * TAU})

func _pool_skies(gx: int, gz: int, x0: float, z0: float, frac_lo: float, frac_hi: float, nmax: int) -> void:
	var area := POOL_C * POOL_C * lerpf(frac_lo, frac_hi, _hf(gx, gz, 624))
	var n := 1 + int(_hf(gx, gz, 625) * float(nmax) * 0.999)
	for k in n:
		var a := area / float(n)
		var w := clampf(roundf(sqrt(a) * lerpf(0.7, 1.4, _hf(gx, gz, 626 + k))), 2.0, 12.0)
		var d := clampf(roundf(a / w), 2.0, 12.0)
		var off := _hf(gx, gz, 630 + k) < 0.7
		var cxl := x0 + POOL_C * 0.5 + (((_hf(gx, gz, 632 + k) - 0.5) * (POOL_C - w - 4.0)) if off else 0.0)
		var czl := z0 + POOL_C * 0.5 + (((_hf(gx, gz, 636 + k) - 0.5) * (POOL_C - d - 4.0)) if off else 0.0)
		if n > 1:
			# plusieurs puits : repartis en quinconce dans la salle
			cxl = x0 + 3.0 + w * 0.5 + (POOL_C - 6.0 - w) * _hf(gx * 3 + k, gz, 638)
			czl = z0 + 3.0 + d * 0.5 + (POOL_C - 6.0 - d) * _hf(gx, gz * 3 + k, 639)
		_pool_sky(gx, gz, k, roundf(cxl - w * 0.5), roundf(czl - d * 0.5), w, d)

# bassin rectangulaire : profondeur ponderee (regle 10), marches normees d'un seul cote (regle 25),
# 60 % des bassins profonds sans echelle (regle 26), lignes de nage sombres sur les grands bassins
func _pool_add_basin(gx: int, gz: int, bx: float, bz: float, bw: float, bd: float, dep: float, tile: String) -> void:
	basins.append({"x": bx, "z": bz, "w": bw, "d": bd, "depth": dep, "tile": tile})
	var side := int(_hf(gx, gz, 640) * 4.0) % 4
	var ns := maxi(1, int(ceilf(dep / 0.17)))
	var tread := 0.29
	var sw := minf(bw if side < 2 else bd, 3.6)
	for s in ns:
		var top := -dep + dep * float(ns - s) / float(ns + 1)
		var o := s * tread
		match side:
			0: _blk(bx + (bw - sw) * 0.5, bz + o, bx + (bw + sw) * 0.5, bz + o + tread, {"y0": -dep, "h": top + dep})
			1: _blk(bx + (bw - sw) * 0.5, bz + bd - o - tread, bx + (bw + sw) * 0.5, bz + bd - o, {"y0": -dep, "h": top + dep})
			2: _blk(bx + o, bz + (bd - sw) * 0.5, bx + o + tread, bz + (bd + sw) * 0.5, {"y0": -dep, "h": top + dep})
			_: _blk(bx + bw - o - tread, bz + (bd - sw) * 0.5, bx + bw - o, bz + (bd + sw) * 0.5, {"y0": -dep, "h": top + dep})
	if dep >= 1.2 and _hf(gx, gz, 641) >= 0.6:
		_furn(bx + bw - 0.4, bz + bd * 0.5, "pool_ladder", 1)
	if maxf(bw, bd) >= 9.0 and _hf(gx, gz, 642) < 0.5:
		var nl := 1 + int(_hf(gx, gz, 643) * 2.99)
		for l in nl:
			if bw >= bd:
				var lz := bz + bd * float(l + 1) / float(nl + 1)
				_blk(bx + 1.5, lz - 0.12, bx + bw - 1.5, lz + 0.12, {"y0": -dep, "h": 0.012, "kind": "pool_band", "nocol": true})
			else:
				var lx := bx + bw * float(l + 1) / float(nl + 1)
				_blk(lx - 0.12, bz + 1.5, lx + 0.12, bz + bd - 1.5, {"y0": -dep, "h": 0.012, "kind": "pool_band", "nocol": true})

func _pool_depth(z: int, gx: int, gz: int) -> float:
	# profondeur sous la pellicule de base (POOL_WATER) : 0,35-1,10 m 35 %, 1,15-1,80 m 15 %, >= 2 m (Zone 4)
	var r := _hf(gx, gz, 645)
	var q := _hf(gx, gz, 646)
	if z == 4: return lerpf(1.8, 3.2, q)
	if r < 0.68: return lerpf(0.15, 0.88, q)
	return lerpf(0.93, 1.58, q)

func _pool_tile_for(z: int) -> String:
	if z == 4: return "dark"
	if z == 5: return "blue"
	return ""

# piliers (regle 24) : trame 4-6 m ancree au monde, section 0,6-1,2 m, 15-25 % supprimes ;
# ils surgissent de l'eau des bassins (sans rebord)
func _pool_pillars(gx: int, gz: int, x0: float, z0: float, h: float, inner: Rect2, band: bool) -> void:
	var sp := lerpf(4.0, 6.0, _hf(gx, gz, 650))
	sp = roundf(sp * 2.0) * 0.5
	var sec := roundf(lerpf(0.6, 1.2, _hf(gx, gz, 651)) * 10.0) / 10.0
	var drop := lerpf(0.15, 0.25, _hf(gx, gz, 652))
	var ox0 := inner.position.x + fmod(inner.size.x, sp) * 0.5 + sp * 0.5
	var oz0 := inner.position.y + fmod(inner.size.y, sp) * 0.5 + sp * 0.5
	var px := ox0
	var i := 0
	while px < inner.end.x - sp * 0.3:
		var pz := oz0
		var j := 0
		while pz < inner.end.y - sp * 0.3:
			var keep := _hf(gx * 31 + i, gz * 31 + j, 653) >= drop
			var near_spawn := cx == 0 and cy == 0 and Vector2(px, pz).distance_to(SPAWN) < 2.4
			if keep and not near_spawn:
				var y0 := 0.0
				for bs in basins:
					if Rect2(float(bs["x"]), float(bs["z"]), float(bs["w"]), float(bs["d"])).has_point(Vector2(px, pz)):
						y0 = -float(bs["depth"])
				_blk(px - sec * 0.5, pz - sec * 0.5, px + sec * 0.5, pz + sec * 0.5, {"y0": y0, "h": h - y0 + 0.02})
				if band:
					for by: float in [1.1, 2.6]:
						_blk(px - sec * 0.5 - 0.012, pz - sec * 0.5 - 0.012, px + sec * 0.5 + 0.012, pz + sec * 0.5 + 0.012,
							{"y0": by, "h": 0.3, "kind": "pool_band", "nocol": true})
			else:
				free_pts.append(Vector2(px, pz))
			pz += sp
			j += 1
		px += sp
		i += 1

func _pool_hall(gx: int, gz: int, x0: float, z0: float, h: float, z: int, lit: bool) -> void:
	var spawn_cell := gx == 0 and gz == 0
	if not spawn_cell and _hf(gx, gz, 660) < 0.55:
		var bw := lerpf(10.0, 18.0, _hf(gx, gz, 661)); var bd := lerpf(10.0, 18.0, _hf(gx, gz, 662))
		var bx := x0 + 3.0 + (POOL_C - 6.0 - bw) * _hf(gx, gz, 663)
		var bz := z0 + 3.0 + (POOL_C - 6.0 - bd) * _hf(gx, gz, 664)
		_pool_add_basin(gx, gz, roundf(bx), roundf(bz), roundf(bw), roundf(bd), lerpf(0.18, 1.28, _hf(gx, gz, 665)), _pool_tile_for(z))
	_pool_pillars(gx, gz, x0, z0, h, Rect2(x0 + 1.5, z0 + 1.5, POOL_C - 3.0, POOL_C - 3.0), _hf(gx, gz, 666) < 0.3)
	if lit:
		_pool_skies(gx, gz, x0, z0, 0.12, 0.25, 3)
	for k in 3:
		free_pts.append(Vector2(x0 + 2.0, z0 + 4.0 + k * 7.0))

func _pool_basin_room(gx: int, gz: int, x0: float, z0: float, h: float, z: int, lit: bool, grate: bool) -> void:
	var m := lerpf(2.0, 4.0, _hf(gx, gz, 670))
	var bw := roundf(lerpf(8.0, POOL_C - 2.0 * m, _hf(gx, gz, 671)))
	var bd := roundf(lerpf(10.0, POOL_C - 2.0 * m, _hf(gx, gz, 672)))
	var bx := roundf(x0 + m + (POOL_C - 2.0 * m - bw) * _hf(gx, gz, 673))
	var bz := roundf(z0 + m + (POOL_C - 2.0 * m - bd) * _hf(gx, gz, 674))
	var dep := _pool_depth(z, gx, gz)
	if grate:
		dep = maxf(dep, 1.6)
	_pool_add_basin(gx, gz, bx, bz, bw, bd, dep, _pool_tile_for(z))
	if grate:
		# grille de machinerie 1,5 x 1,5 m sur alcove noire, 0,5 m sous la ligne d'eau (regle 27)
		var gxw := bx + bw * 0.5
		var gy := -dep + 0.15
		_blk(gxw - 0.75, bz + bd - 0.05, gxw + 0.75, bz + bd + 0.02, {"y0": gy, "h": 1.5, "kind": "dark", "nocol": true})
		for s in 9:
			var u := gxw - 0.7 + s * 0.175
			_blk(u - 0.02, bz + bd - 0.09, u + 0.02, bz + bd - 0.05, {"y0": gy, "h": 1.5, "kind": "frame", "nocol": true})
		for yy: float in [0.0, 0.73, 1.46]:
			_blk(gxw - 0.75, bz + bd - 0.1, gxw + 0.75, bz + bd - 0.05, {"y0": gy + yy, "h": 0.04, "kind": "frame", "nocol": true})
		grates.append({"x": gxw, "y": gy + 0.75, "z": bz + bd - 0.1})
	if _hf(gx, gz, 675) < 0.5:
		# colonnade le long des plages
		_pool_pillars(gx, gz, x0, z0, h, Rect2(x0 + 1.0, z0 + 1.0, POOL_C - 2.0, m - 0.6), false)
		_pool_pillars(gx, gz + 7, x0, z0, h, Rect2(x0 + 1.0, z0 + POOL_C - m - 0.4, POOL_C - 2.0, m - 0.6), false)
	if lit:
		_pool_skies(gx, gz, x0, z0, 0.06, 0.14, 2)
	free_pts.append(Vector2(x0 + 1.2, z0 + 1.2))
	free_pts.append(Vector2(x0 + POOL_C - 1.2, z0 + POOL_C - 1.2))

func _pool_arches(gx: int, gz: int, x0: float, z0: float, h: float, z: int, lit: bool) -> void:
	# galerie d'arches plein cintre : piedroits + tympans, travee de 4 a 6 m, une ou deux files
	var bay := roundf(lerpf(4.0, 6.0, _hf(gx, gz, 680)))
	var spring := minf(h - 0.6, lerpf(2.8, 3.6, _hf(gx, gz, 681)))
	var rows := [z0 + 8.0, z0 + 16.0] if _hf(gx, gz, 682) < 0.6 else [z0 + 12.0]
	var along_x := _hf(gx, gz, 683) < 0.5
	for rr in rows:
		var a := 1.0
		while a < POOL_C - 1.0 - 0.5:
			var p0 := a; var p1 := a + 0.8
			var o0 := a + 0.8; var o1 := minf(a + bay, POOL_C - 1.0)
			if along_x:
				_blk(x0 + p0, rr - 0.4, x0 + p1, rr + 0.4)
				if o1 > o0: _blk(x0 + o0, rr - 0.4, x0 + o1, rr + 0.4, {"y0": spring, "h": maxf(0.4, h - spring + 0.02), "kind": "arch_wall", "nocol": true})
			else:
				var cz := float(rr) - z0 + x0
				_blk(cz - 0.4, z0 + p0, cz + 0.4, z0 + p1)
				if o1 > o0: _blk(cz - 0.4, z0 + o0, cz + 0.4, z0 + o1, {"y0": spring, "h": maxf(0.4, h - spring + 0.02), "kind": "arch_wall", "nocol": true})
			free_pts.append(Vector2(x0 + (o0 + o1) * 0.5, float(rr) + 2.0) if along_x else Vector2(float(rr) - z0 + x0 + 2.0, z0 + (o0 + o1) * 0.5))
			a += bay
	if _hf(gx, gz, 684) < 0.55:
		if along_x:
			_pool_add_basin(gx, gz, x0 + 2.0, z0 + 2.0, POOL_C - 4.0, 4.0, lerpf(0.15, 0.6, _hf(gx, gz, 685)), _pool_tile_for(z))
		else:
			_pool_add_basin(gx, gz, x0 + 2.0, z0 + 2.0, 4.0, POOL_C - 4.0, lerpf(0.15, 0.6, _hf(gx, gz, 685)), _pool_tile_for(z))
	if lit:
		_pool_skies(gx, gz, x0, z0, 0.05, 0.12, 2)

func _pool_stair_room(gx: int, gz: int, x0: float, z0: float, h: float, z: int, lit: bool) -> void:
	# escalier carrele qui plonge directement dans un bassin profond (canon) : 0 -> 2,0-2,5 m
	var dep := lerpf(2.0, 2.5, _hf(gx, gz, 700)) if z != 4 else lerpf(2.5, 4.0, _hf(gx, gz, 700))
	var sw := roundf(lerpf(2.0, 6.0, _hf(gx, gz, 701)))
	var run := roundf(dep / 0.17) * 0.29
	var bx := x0 + 4.0; var bz := z0 + 3.0
	var bw := POOL_C - 8.0; var bd := POOL_C - 6.0
	basins.append({"x": bx, "z": bz, "w": bw, "d": bd, "depth": dep, "tile": _pool_tile_for(z)})
	var sx := bx + 1.0 + (bw - sw - 2.0) * _hf(gx, gz, 702) + sw * 0.5
	stairs.append({"x": sx, "y": -dep, "z": bz + run, "dx": 0.0, "dz": -1.0, "w": sw, "rise": dep, "run": run})
	if lit:
		_pool_skies(gx, gz, x0, z0, 0.05, 0.15, 1)
	free_pts.append(Vector2(x0 + 2.0, z0 + 1.5))

func _pool_plage(gx: int, gz: int, x0: float, z0: float, h: float, z: int, lit: bool) -> void:
	# plage seche carrelee (18 % du sol a sec, regle 9) : estrade a 0,28 m au-dessus de l'eau,
	# deux escaliers normes ; les traces de pas mouilles y apparaissent (regle 28)
	var m := 2.0
	var top := POOL_WATER + 0.06
	_blk(x0 + m, z0 + m, x0 + POOL_C - m, z0 + POOL_C - m, {"h": top, "kind": "floor"})
	var run := maxf(0.58, roundf(top / 0.17) * 0.29)
	stairs.append({"x": x0 + POOL_C * 0.5, "y": 0.0, "z": z0 + m - run, "dx": 0.0, "dz": 1.0, "w": 3.0, "rise": top, "run": run})
	stairs.append({"x": x0 + POOL_C * 0.5, "y": 0.0, "z": z0 + POOL_C - m + run, "dx": 0.0, "dz": -1.0, "w": 3.0, "rise": top, "run": run})
	dry.append({"x": x0 + m, "z": z0 + m, "w": POOL_C - 2.0 * m, "d": POOL_C - 2.0 * m, "y": top})
	if lit:
		_pool_skies(gx, gz, x0, z0, 0.04, 0.10, 1)
	free_pts.append(Vector2(x0 + POOL_C * 0.5, z0 + POOL_C * 0.5))

func _pool_pit(gx: int, gz: int, x0: float, z0: float, h: float, lit: bool) -> void:
	# fosse verticale du Deep End (Zone 4) : 4-18 m de cote, 3-9 m de fond, escalier qui plonge
	# dans le noir, carreaux bleu nuit, projecteur immerge 7 000-8 500 K au fond
	var pw := roundf(lerpf(6.0, 16.0, _hf(gx, gz, 710)))
	var dep := lerpf(3.0, 9.0, _hf(gx, gz, 711))
	var bx := roundf(x0 + (POOL_C - pw) * 0.5); var bz := roundf(z0 + 3.0)
	var pd := minf(pw, POOL_C - 6.0)
	basins.append({"x": bx, "z": bz, "w": pw, "d": pd, "depth": dep, "tile": "dark"})
	var run := roundf(dep / 0.17) * 0.29
	var sw := 2.0
	stairs.append({"x": bx + 1.2, "y": -dep, "z": bz + minf(run, pd - 0.5), "dx": 0.0, "dz": -1.0, "w": sw, "rise": dep, "run": minf(run, pd - 0.5)})
	uw_lights.append({"x": bx + pw * 0.5, "y": -dep + 0.4, "z": bz + pd * 0.5, "kelvin": lerpf(7000.0, 8500.0, _hf(gx, gz, 712))})
	if lit and _hf(gx, gz, 713) < 0.4:
		_pool_sky(gx, gz, 0, roundf(bx + pw * 0.5 - 1.5), roundf(bz + pd * 0.5 - 1.5), 3.0, 3.0)
	free_pts.append(Vector2(x0 + 1.5, z0 + POOL_C - 1.5))

func _pool_mezz(gx: int, gz: int, x0: float, z0: float, h: float, lit: bool, slide: bool) -> void:
	# mezzanine a 3,2 m (niveaux superposes) ; variante toboggan colore vers un bassin de reception
	var py := 3.2
	_blk(x0 + 3.0, z0 + 3.0, x0 + 9.0, z0 + 9.0, {"y0": py - 0.3, "h": 0.3, "kind": "floor"})
	for pp in [Vector2(x0 + 3.2, z0 + 3.2), Vector2(x0 + 8.8, z0 + 3.2), Vector2(x0 + 3.2, z0 + 8.8), Vector2(x0 + 8.8, z0 + 8.8)]:
		_blk(pp.x - 0.3, pp.y - 0.3, pp.x + 0.3, pp.y + 0.3, {"h": py - 0.3})
	var run := roundf(py / 0.17) * 0.29
	stairs.append({"x": x0 + 6.0, "y": 0.0, "z": z0 + 9.0 + run, "dx": 0.0, "dz": -1.0, "w": 1.6, "rise": py, "run": run})
	if slide:
		slides.append({"x": x0 + 9.0, "y": py, "z": z0 + 6.0, "dx": 1.0, "dz": 0.0, "drop": py - 0.1, "run": 9.0, "color": int(_hf(gx, gz, 720) * 4.0)})
		_pool_add_basin(gx, gz, x0 + 15.0, z0 + 3.5, 7.0, 5.0, 1.0, "")
	elif _hf(gx, gz, 721) < 0.6:
		_pool_add_basin(gx, gz, x0 + 12.0, z0 + 12.0, 9.0, 9.0, lerpf(0.4, 1.4, _hf(gx, gz, 722)), "")
	if lit:
		_pool_skies(gx, gz, x0, z0, 0.08, 0.18, 2)
	free_pts.append(Vector2(x0 + 14.0, z0 + 20.0))

func _pool_windows(gx: int, gz: int, x0: float, z0: float, h: float, z: int) -> void:
	# fenetres sur le « vide blanc » (6 000-6 800 K) : un mur epais perce de 2-3 baies laiteuses
	var wz := z0 + 16.0
	var t := 0.6
	var nwin := 2 + int(_hf(gx, gz, 730) < 0.5)
	var span0 := x0 + 3.0; var span1 := x0 + POOL_C - 3.0
	var ww := 2.6
	var step := (span1 - span0) / float(nwin)
	var top := minf(h - 0.4, 3.6)
	for k in nwin:
		var c := span0 + step * (k + 0.5)
		_blk(span0 + step * k, wz - t * 0.5, c - ww * 0.5, wz + t * 0.5)
		_blk(c + ww * 0.5, wz - t * 0.5, span0 + step * (k + 1), wz + t * 0.5)
		_blk(c - ww * 0.5, wz - t * 0.5, c + ww * 0.5, wz + t * 0.5, {"h": 0.9})
		_blk(c - ww * 0.5, wz - t * 0.5, c + ww * 0.5, wz + t * 0.5, {"y0": top, "h": maxf(0.4, h - top + 0.02), "nocol": true})
		_blk(c - ww * 0.5, wz - 0.03, c + ww * 0.5, wz + 0.03, {"y0": 0.9, "h": top - 0.9, "kind": "void_white"})
		skylights.append({"x": c - 1.0, "z": wz - 3.0, "w": 2.0, "d": 2.0, "depth": 2.0, "kelvin": lerpf(6000.0, 6800.0, _hf(gx, gz, 731 + k)), "tilt": 40.0, "yaw": PI})
	if _hf(gx, gz, 735) < 0.5:
		_pool_add_basin(gx, gz, x0 + 3.0, z0 + 4.0, POOL_C - 6.0, 9.0, lerpf(0.3, 1.2, _hf(gx, gz, 736)), "blue" if z == 5 else "")
	free_pts.append(Vector2(x0 + 2.0, z0 + 20.0))

# couloirs et tunnels carves dans la cellule : chaque ouverture des 4 bords rejoint un carrefour
# (largeur 3 m, tunnel 2 m) ; 30 % de boucles autour d'un noyau (regle 21)
func _pool_corridors(gx: int, gz: int, x0: float, z0: float, tunnel: bool, lit: bool, z: int) -> void:
	_r_rect(x0, z0, x0 + POOL_C, z0 + POOL_C, 0)
	var cw := 2.0 if tunnel else lerpf(2.4, 4.0, _hf(gx, gz, 740))
	var c := Vector2(x0 + 8.0 + floorf(_hf(gx, gz, 741) * 8.0), z0 + 8.0 + floorf(_hf(gx, gz, 742) * 8.0))
	var ends: Array = []
	for o in _pool_openings(gx, gz, 0): ends.append([Vector2(x0, z0 + float(o[0])), 0])
	for o in _pool_openings(gx, gz, 1): ends.append([Vector2(x0 + float(o[0]), z0), 1])
	for o in _pool_openings(gx + 1, gz, 0): ends.append([Vector2(x0 + POOL_C, z0 + float(o[0])), 0])
	for o in _pool_openings(gx, gz + 1, 1): ends.append([Vector2(x0 + float(o[0]), z0 + POOL_C), 1])
	var hw := cw * 0.5
	for e in ends:
		var p: Vector2 = e[0]
		if int(e[1]) == 0:
			_r_rect(minf(p.x, c.x) - hw, p.y - hw, maxf(p.x, c.x) + hw, p.y + hw, 1)
			_r_rect(c.x - hw, minf(p.y, c.y) - hw, c.x + hw, maxf(p.y, c.y) + hw, 1)
		else:
			_r_rect(p.x - hw, minf(p.y, c.y) - hw, p.x + hw, maxf(p.y, c.y) + hw, 1)
			_r_rect(minf(p.x, c.x) - hw, c.y - hw, maxf(p.x, c.x) + hw, c.y + hw, 1)
	if _hf(gx, gz, 743) < 0.3:
		var rr := lerpf(3.0, 5.0, _hf(gx, gz, 744))
		_r_rect(c.x - rr - hw, c.y - rr - hw, c.x + rr + hw, c.y + rr + hw, 1)
		_r_rect(c.x - rr + hw, c.y - rr + hw, c.x + rr - hw, c.y + rr - hw, 0)
		ends.append([c + Vector2(rr, 0), 2])
	free_pts.append(c + Vector2(0.0, hw * 0.5) if _hf(gx, gz, 743) >= 0.3 else c + Vector2(0.0, lerpf(3.0, 5.0, _hf(gx, gz, 744))))
	# carrefour a eau plus profonde (bassin noye) une fois sur quatre
	if not tunnel and _hf(gx, gz, 745) < 0.25:
		_pool_add_basin(gx, gz, roundf(c.x - hw), roundf(c.y - hw), roundf(cw), roundf(cw), lerpf(0.2, 0.8, _hf(gx, gz, 746)), _pool_tile_for(z))
	# puits de lumiere hors champ : la clarte filtre a un carrefour (rapport C, « source invisible »)
	if lit and not tunnel and _hf(gx, gz, 747) < 0.55:
		_pool_sky(gx, gz, 0, roundf(c.x - 1.0), roundf(c.y - 1.5), 2.0, 3.0)

# ================================================================== RUES (L9 banlieue / L11 ville)
func _g_streets(city: bool) -> void:
	var road := 12.0 if city else 9.0
	var walk := 3.0 if city else 2.2
	var xr := SPAWN.x; var zr := SPAWN.y      # le point d'apparition est sur un carrefour
	var rr := Seeds.chunk_rng(useed, lvl, cx, cy, "g_street")
	# la route passe a x = xr et z = zr dans chaque chunk (pas de 48 m)
	var lot0x := xr + road * 0.5; var lot1x := xr - road * 0.5 + SPAN
	var lot0z := zr + road * 0.5; var lot1z := zr - road * 0.5 + SPAN
	# trottoirs (bordure 12 cm, visuels)
	for e in [[xr - road * 0.5 - walk, xr - road * 0.5], [xr + road * 0.5, xr + road * 0.5 + walk]]:
		_blk(e[0], -0.1, e[1], SPAN + 0.1, {"h": 0.12, "kind": "trim", "nocol": true})
	for e2 in [[zr - road * 0.5 - walk, zr - road * 0.5], [zr + road * 0.5, zr + road * 0.5 + walk]]:
		_blk(-0.1, e2[0], SPAN + 0.1, e2[1], {"h": 0.12, "kind": "trim", "nocol": true})
	# lampadaires eteints ou clignotants (rapport 6.2), tous les 24 m
	for k in 2:
		for side: float in [-1.0, 1.0]:
			var lx := xr + side * (road * 0.5 + 0.6)
			var lz := zr + 12.0 + k * 24.0
			var st := _light_state(_hf(cx * 4 + k, cy * 4 + int(side), 601), 0.40 if not city else 0.15, 0.35 if not city else 0.2)
			_light(lx, fposmod(lz, SPAN), st)
			_blk(lx - 0.07, fposmod(lz, SPAN) - 0.07, lx + 0.07, fposmod(lz, SPAN) + 0.07, {"h": 5.8, "kind": "frame"})
			var lx2 := xr + 12.0 + k * 24.0
			var lz2 := zr + side * (road * 0.5 + 0.6)
			var st2 := _light_state(_hf(cx * 4 + k, cy * 4 + int(side), 602), 0.40 if not city else 0.15, 0.35 if not city else 0.2)
			_light(fposmod(lx2, SPAN), lz2, st2)
			_blk(fposmod(lx2, SPAN) - 0.07, lz2 - 0.07, fposmod(lx2, SPAN) + 0.07, lz2 + 0.07, {"h": 5.8, "kind": "frame"})
	free_pts.append(Vector2(xr, zr + 6.0)); free_pts.append(Vector2(xr + 6.0, zr))
	# ilot : de lot0 a lot1 (34-36 m), decoupe en parcelles
	var ix0 := lot0x + walk; var ix1 := lot1x - walk
	var iz0 := lot0z + walk; var iz1 := lot1z - walk
	if city:
		# gradient radial de densite (rapport 6.2, L11) : tours plus hautes vers le centre
		var dist := Vector2(ox + 24.0, oz + 24.0).length()
		var hmax := lerpf(84.0, 16.0, clampf(dist / 2500.0, 0.0, 1.0))
		var n := 2 if _hf(cx, cy, 611) < 0.5 else 1
		for q in n:
			var bx0 := ix0 if n == 1 else (ix0 if q == 0 else (ix0 + ix1) * 0.5 + 1.0)
			var bx1 := ix1 if n == 1 else (((ix0 + ix1) * 0.5 - 1.0) if q == 0 else ix1)
			var bh := hmax * lerpf(0.45, 1.15, _hf(cx * 3 + q, cy, 612))
			_tower(bx0, iz0, bx1, iz1, bh, cx * 3 + q, cy)
	else:
		var mx := (ix0 + ix1) * 0.5; var mz := (iz0 + iz1) * 0.5
		var lots := [[ix0, iz0, mx, mz], [mx, iz0, ix1, mz], [ix0, mz, mx, iz1], [mx, mz, ix1, iz1]]
		for q in 4:
			var l: Array = lots[q]
			# cloture basse entre parcelles (avec portillon)
			_house(float(l[0]), float(l[1]), float(l[2]), float(l[3]), q, rr)
		_wall_x(ix0, ix1, mz, 0.08, [[ix0 + 4.0, 1.2], [ix1 - 4.0, 1.2]], {"h": 1.1, "kind": "wood"})
		_wall_z(iz0, iz1, mx, 0.08, [[iz0 + 4.0, 1.2], [iz1 - 4.0, 1.2]], {"h": 1.1, "kind": "wood"})

# maison de banlieue (L9) : unique, >= 30 % traversables de part en part
func _house(x0: float, z0: float, x1: float, z1: float, q: int, rr: Rng) -> void:
	var gi := cx * 4 + q; var gj := cy
	var hw := lerpf(7.5, 10.0, _hf(gi, gj, 621)); var hd := lerpf(7.0, 9.5, _hf(gi, gj, 622))
	var cxh := (x0 + x1) * 0.5; var czh := (z0 + z1) * 0.5
	var a := cxh - hw * 0.5; var b := cxh + hw * 0.5
	var c := czh - hd * 0.5; var d := czh + hd * 0.5
	var floors := 1 if _hf(gi, gj, 623) < 0.45 else 2
	var hh := 2.7 * floors
	var traversable := _hf(gi, gj, 624) < 0.4
	if traversable:
		var t := 0.25
		# facades avant (nord) et arriere (sud) avec porte, murs pignons
		var dxp := cxh + (_hf(gi, gj, 625) - 0.5) * (hw - 3.0)
		_wall_x(a, b, c, t, [[dxp, DOOR_W + 0.04]], {"h": 2.7})
		_wall_x(a, b, d, t, [[dxp, DOOR_W + 0.04]], {"h": 2.7})
		_door(dxp, c, true, "open", t)
		_door(dxp, d, true, "open", t)
		_blk(a - t * 0.5, c, a + t * 0.5, d, {"h": 2.7})
		_blk(b - t * 0.5, c, b + t * 0.5, d, {"h": 2.7})
		# cloison interieure avec passage
		_wall_z(c, d, cxh + 0.7, 0.12, [[czh, 1.0]], {"h": 2.6})
		# plafond + etage plein + toit
		_blk(a - 0.2, c - 0.2, b + 0.2, d + 0.2, {"y0": 2.7, "h": 0.22, "kind": "ceil", "nocol": true})
		if floors == 2:
			_blk(a, c, b, d, {"y0": 2.92, "h": 2.5, "nocol": true})
		free_pts.append(Vector2(cxh - 1.5, czh))
		_furn(cxh - 2.0, czh - 1.0, gen._pick_furniture(rr, "vintage_hotel"), rr.range_i(0, 3))
	else:
		_blk(a, c, b, d, {"h": hh})
	# toit en debord (deux gradins) ; fenetres sombres en facade
	_blk(a - 0.45, c - 0.45, b + 0.45, d + 0.45, {"y0": hh, "h": 0.25, "kind": "trim", "nocol": true})
	_blk(a + 0.8, c + 0.8, b - 0.8, d - 0.8, {"y0": hh + 0.25, "h": 0.9, "kind": "trim", "nocol": true})
	for fl in floors:
		var wy := 0.95 + fl * 2.7
		for k in 2:
			var wx := lerpf(a + 1.6, b - 1.6, float(k))
			for zz: float in [c - 0.04, d + 0.04]:
				if not traversable or fl > 0:
					_blk(wx - 0.6, zz - 0.03, wx + 0.6, zz + 0.03, {"y0": wy, "h": 1.25, "kind": "dark", "nocol": true})
	# allee et boite aux lettres
	free_pts.append(Vector2(cxh, c - 2.0))

# tour de la ville (L11) : bandes de fenetres par etage (certaines allumees : la ville ne dort jamais)
func _tower(x0: float, z0: float, x1: float, z1: float, bh: float, gi: int, gj: int) -> void:
	_blk(x0, z0, x1, z1, {"h": bh})
	var floors := mini(int(bh / 3.5), 24)
	for f in range(1, floors):
		var y := f * 3.5 + 0.9
		for face in 4:
			# bande vitree sombre continue, quelques fenetres allumees (la ville ne dort jamais)
			match face:
				0: _blk(x0 + 0.6, z0 - 0.05, x1 - 0.6, z0, {"y0": y, "h": 1.5, "kind": "dark", "nocol": true})
				1: _blk(x0 + 0.6, z1, x1 - 0.6, z1 + 0.05, {"y0": y, "h": 1.5, "kind": "dark", "nocol": true})
				2: _blk(x0 - 0.05, z0 + 0.6, x0, z1 - 0.6, {"y0": y, "h": 1.5, "kind": "dark", "nocol": true})
				3: _blk(x1, z0 + 0.6, x1 + 0.05, z1 - 0.6, {"y0": y, "h": 1.5, "kind": "dark", "nocol": true})
			var L := (x1 - x0) if face < 2 else (z1 - z0)
			var nwin := int((L - 1.2) / 3.0)
			for w in nwin:
				if _hf(gi * 31 + face * 7 + w, gj * 57 + f, 631) > 0.10:
					continue
				var u := 0.6 + (w + 0.5) * (L - 1.2) / float(nwin)
				match face:
					0: _blk(x0 + u - 0.6, z0 - 0.08, x0 + u + 0.6, z0 - 0.05, {"y0": y + 0.2, "h": 1.1, "kind": "lit", "nocol": true})
					1: _blk(x0 + u - 0.6, z1 + 0.05, x0 + u + 0.6, z1 + 0.08, {"y0": y + 0.2, "h": 1.1, "kind": "lit", "nocol": true})
					2: _blk(x0 - 0.08, z0 + u - 0.6, x0 - 0.05, z0 + u + 0.6, {"y0": y + 0.2, "h": 1.1, "kind": "lit", "nocol": true})
					3: _blk(x1 + 0.05, z0 + u - 0.6, x1 + 0.08, z0 + u + 0.6, {"y0": y + 0.2, "h": 1.1, "kind": "lit", "nocol": true})
	# hall d'entree vitre sombre au rez-de-chaussee
	_blk((x0 + x1) * 0.5 - 2.0, z0 - 0.06, (x0 + x1) * 0.5 + 2.0, z0, {"h": 2.8, "kind": "dark", "nocol": true})

# ================================================================== NATURE OUVERTE (exterieurs)
func _g_open() -> void:
	var pal := laws.palette
	var rr := Seeds.chunk_rng(useed, lvl, cx, cy, "g_open")
	var forest := pal == "overgrown"
	var n := rr.range_i(40, 70) if forest else rr.range_i(4, 10)
	for i in n:
		var x := rr.range_f(0.5, SPAN - 0.5); var z := rr.range_f(0.5, SPAN - 0.5)
		if cx == 0 and cy == 0 and Vector2(x, z).distance_to(SPAWN) < 4.0:
			continue
		if forest:
			var w := rr.range_f(0.28, 0.62)
			_blk(x - w * 0.5, z - w * 0.5, x + w * 0.5, z + w * 0.5, {"h": rr.range_f(7.0, 13.0), "kind": "wood", "rot": rr.range_f(0.0, PI)})
		else:
			var w2 := rr.range_f(0.8, 3.2)
			_blk(x - w2 * 0.5, z - w2 * 0.4, x + w2 * 0.5, z + w2 * 0.4, {"h": rr.range_f(0.4, 2.4), "rot": rr.range_f(0.0, PI)})
		free_pts.append(Vector2(x + 1.5, z))
	for t in 100:
		tile_h[t] = 99.0

# ================================================================== LEVEL 14-ID « Land of Earth »
# wiki (CC BY-SA 3.0) : plateau humide et non lineaire, presque entierement fait de rizieres en
# terrasses couvertes de riz de marais. Chaque parcelle de 8 m est une casiere inondee (25 cm d'eau)
# bordee de diguettes de terre ou l'on marche ; 1 parcelle sur 7 est un terre-plein sec (puits,
# banians, camps). Ciel ouvert.
const PADDY := 8.0
func _g_paddy() -> void:
	for t in 100:
		tile_h[t] = 99.0
	var n := int(SPAN / PADDY)
	for j in n:
		for i in n:
			var gi := cx * n + i; var gj := cy * n + j
			var x0 := i * PADDY; var z0 := j * PADDY
			var c := Vector2(x0 + PADDY * 0.5, z0 + PADDY * 0.5)
			# terre-plein sec : spawn degage et 1/7 des parcelles
			# camps de survivants (Garga pres de l'arrivee, Nirwana plus loin) : 16 x 16 m au sec
			var camp := ((cx == 1 and cy == 0) or (cx == -3 and cy == 2)) and i >= 2 and i <= 3 and j >= 2 and j <= 3
			if camp or (cx == 0 and cy == 0 and c.distance_to(SPAWN) < 7.0) or _hf(gi, gj, 1401) < 0.14:
				free_pts.append(c)
				continue
			# diguettes irregulieres (0,5-0,8 m) : la grille ne se repete pas
			var lw := 0.5 + 0.3 * _hf(gi, gj, 1402)
			var le := 0.5 + 0.3 * _hf(gi + 1, gj, 1402)
			var ln := 0.5 + 0.3 * _hf(gi, gj, 1403)
			var ls := 0.5 + 0.3 * _hf(gi, gj + 1, 1403)
			basins.append({"x": x0 + lw, "z": z0 + ln, "w": PADDY - lw - le, "d": PADDY - ln - ls,
				"depth": 0.25 + 0.1 * _hf(gi, gj, 1404), "paddy": true})
			free_pts.append(Vector2(x0 + lw * 0.5, c.y))

# ================================================================== LEVEL 16-ID « Silent Ascent »
# wiki (lemme, CC BY-SA 3.0) : chemin etroit et raide qui monte sans fin, borde de murs de beton et
# d'une vegetation dense ; une barriere basse le separe d'un grand ravin ; au-dela, des structures
# de beton moussues, abandonnees, de hauteurs variees. Le chemin se ramifie comme des branches :
# certaines finissent en cul-de-sac, d'autres se rejoignent. Seule sortie : un hotel abandonne,
# indique par une piste de marques laissees par les survivants.
const ASC_PZ := 13.5      # axe du chemin principal (passe par le point d'apparition)
const ASC_W := 2.4        # chemin etroit
const ASC_RISE := 2.0     # deux volees de 2 m par chunk : +4 m tous les 48 m
const ASC_BASE := -40.0   # pied des maconneries (le fond du ravin n'existe pas)
static func ascent_h0(ccx: int) -> float:
	return 4.0 * float(ccx) if ccx >= 0 else 4.0 * float(-ccx - 1)
static func ascent_dir(ccx: int) -> float:
	return 1.0 if ccx >= 0 else -1.0

func _g_ascent() -> void:
	for t in 100:
		tile_h[t] = 99.0
	var rr := Seeds.chunk_rng(useed, lvl, cx, cy, "g_ascent")
	var segs: Array = []
	var branches: Array = []
	ascent = {"pz": ASC_PZ, "w": ASC_W, "segs": segs, "branches": branches, "hotel": {}, "ruins": []}
	if cy != 0:
		_ascent_ruins(rr, cy > 0, 0.0, SPAN, 0.0, SPAN, 5)
		return
	var dir := ascent_dir(cx)
	var h0 := ascent_h0(cx)
	var ux := func(u: float) -> float: return u if dir > 0.0 else SPAN - u
	var z0 := ASC_PZ - ASC_W * 0.5; var z1 := ASC_PZ + ASC_W * 0.5
	# chemin principal : palier, volee, palier, volee, palier (u = abscisse dans le sens de la montee)
	var plan := [[0.0, 20.0, h0, h0], [20.0, 25.0, h0, h0 + ASC_RISE], [25.0, 36.0, h0 + ASC_RISE, h0 + ASC_RISE],
		[36.0, 41.0, h0 + ASC_RISE, h0 + 2.0 * ASC_RISE], [41.0, SPAN, h0 + 2.0 * ASC_RISE, h0 + 2.0 * ASC_RISE]]
	# embranchements : boucle qui rejoint le chemin (45 %) ou cul-de-sac ; l'hotel au chunk 2
	var gaps: Array = []
	var hotel := cx == 2
	if hotel:
		var bu := 30.0
		branches.append({"u0": bu, "len": 12.0, "h": h0 + ASC_RISE, "dead": true, "hotel": true})
		gaps.append([ux.call(bu), ASC_W + 0.2])
	elif _hf(cx, 0, 1601) < 0.45:
		var ua := 9.0; var ub := 31.0; var zl := 30.0
		branches.append({"u0": ua, "len": zl - z1, "h": h0, "dead": false, "loop_to": ub})
		branches.append({"u0": ub, "len": zl - z1, "h": h0 + ASC_RISE, "dead": false})
		gaps.append([ux.call(ua), ASC_W + 0.2]); gaps.append([ux.call(ub), ASC_W + 0.2])
	else:
		var bu2 := rr.range_f(27.0, 34.0)
		branches.append({"u0": bu2, "len": rr.range_f(8.0, 16.5), "h": h0 + ASC_RISE, "dead": true})
		gaps.append([ux.call(bu2), ASC_W + 0.2])
		if _hf(cx, 0, 1602) < 0.5:
			var bu3 := rr.range_f(5.0, 14.0)
			if not (cx == 0 and absf(ux.call(bu3) - SPAWN.x) < 3.0):
				branches.append({"u0": bu3, "len": rr.range_f(6.0, 14.0), "h": h0, "dead": true})
				gaps.append([ux.call(bu3), ASC_W + 0.2])
	for sg in plan:
		var xa: float = ux.call(float(sg[0])); var xb: float = ux.call(float(sg[1]))
		var xl := minf(xa, xb); var xr := maxf(xa, xb)
		var ha := float(sg[2]); var hb := float(sg[3])
		segs.append({"x0": xl, "x1": xr, "h0": ha if xa <= xb else hb, "h1": hb if xa <= xb else ha})
		if absf(hb - ha) < 0.01:
			# palier : dalle de beton sur une maconnerie qui plonge dans le ravin
			_blk(xl, z0, xr, z1, {"y0": ha - 0.3, "h": 0.3, "kind": "floor"})
			_blk(xl, z0, xr, z1, {"y0": ASC_BASE, "h": ha - 0.3 - ASC_BASE})
		else:
			stairs.append({"x": xa, "y": ha, "z": ASC_PZ, "dx": dir, "dz": 0.0, "w": ASC_W, "rise": hb - ha, "run": xr - xl})
			_blk(xl, z0, xr, z1, {"y0": ASC_BASE, "h": ha - ASC_BASE})
		# mur de beton cote montagne (perce aux embranchements), barriere basse cote ravin
		var wh := 2.8 + (hb - ha)
		var my_gaps: Array = []
		for g in gaps:
			if float(g[0]) > xl and float(g[0]) < xr:
				my_gaps.append(g)
		_wall_x(xl, xr, z1 + 0.15, 0.3, my_gaps, {"y0": ha, "h": wh})
		# barriere basse : montants tous les 2 m, lisse haute et lisse mediane (suivent la pente)
		var nseg := maxi(1, int(ceil((xr - xl) / 2.0)))
		for k in nseg + 1:
			var px := xl + (xr - xl) * float(k) / float(nseg)
			var hp := ha + (hb - ha) * ((px - xa) / (xb - xa) if absf(xb - xa) > 0.01 else 0.0)
			_blk(px - 0.04, z0 - 0.1, px + 0.04, z0 - 0.02, {"y0": hp, "h": 1.0, "kind": "frame"})
		if absf(hb - ha) < 0.01:
			_blk(xl, z0 - 0.09, xr, z0 - 0.03, {"y0": ha + 0.92, "h": 0.06, "kind": "frame"})
			_blk(xl, z0 - 0.08, xr, z0 - 0.04, {"y0": ha + 0.45, "h": 0.04, "kind": "frame"})
		else:
			# sur la volee : lisses en marches (une par marche de 1 m) pour suivre la pente
			var steps_n := int(ceil(xr - xl))
			for k in steps_n:
				var sx0 := xl + float(k) * (xr - xl) / float(steps_n); var sx1 := xl + float(k + 1) * (xr - xl) / float(steps_n)
				var hm := ha + (hb - ha) * ((((sx0 + sx1) * 0.5) - xa) / (xb - xa))
				_blk(sx0, z0 - 0.09, sx1, z0 - 0.03, {"y0": hm + 0.92, "h": 0.06, "kind": "frame"})
				_blk(sx0, z0 - 0.08, sx1, z0 - 0.04, {"y0": hm + 0.45, "h": 0.04, "kind": "frame"})
		# piste de marques des survivants vers l'hotel (peinture sur le mur, tous les paliers)
		if absf(hb - ha) < 0.01 and xr - xl > 6.0 and cx >= -3 and cx <= 6 and not hotel:
			var arrow := "<- HÔTEL" if cx < 2 else "HÔTEL ->"
			for lxc: float in [xl + 2.5, (xl + xr) * 0.5, xr - 2.5]:
				var clear := true
				for g in my_gaps:
					clear = clear and absf(float(g[0]) - lxc) > 2.6
				if clear:
					labels.append({"x": lxc, "y": ha + 1.6, "z": z1 - 0.005, "text": arrow, "yaw": PI})
					break
	# embranchements (vers +z, cote montagne)
	for br in branches:
		var bx: float = ux.call(float(br["u0"]))
		var bh := float(br["h"])
		var bz1 := z1 + float(br["len"])
		_blk(bx - 1.0, z1, bx + 1.0, bz1, {"y0": bh - 0.3, "h": 0.3, "kind": "floor"})
		_blk(bx - 1.0, z1, bx + 1.0, bz1, {"y0": ASC_BASE, "h": bh - 0.3 - ASC_BASE})
		_blk(bx - 1.15, z1 + 0.3, bx - 1.0, bz1, {"y0": bh, "h": 0.5, "kind": "trim"})
		_blk(bx + 1.0, z1 + 0.3, bx + 1.15, bz1, {"y0": bh, "h": 0.5, "kind": "trim"})
		if bool(br.get("dead", false)) and not bool(br.get("hotel", false)):
			_blk(bx - 1.15, bz1, bx + 1.15, bz1 + 0.3, {"y0": bh, "h": 2.4})
		if br.has("loop_to"):
			# traverse qui rejoint l'autre branche (+2 m par une volee)
			var bx2: float = ux.call(float(br["loop_to"]))
			var xl2 := minf(bx, bx2); var xr2 := maxf(bx, bx2)
			var zc := bz1 - 1.0
			var fm := (xl2 + xr2) * 0.5
			var lo_left := (bx < bx2)
			var fa := fm - 2.5; var fb := fm + 2.5
			_blk(xl2 + 1.0, zc - 1.0, fa, zc + 1.0, {"y0": (bh if lo_left else bh + ASC_RISE) - 0.3, "h": 0.3, "kind": "floor"})
			_blk(fb, zc - 1.0, xr2 - 1.0, zc + 1.0, {"y0": (bh + ASC_RISE if lo_left else bh) - 0.3, "h": 0.3, "kind": "floor"})
			_blk(xl2 + 1.0, zc - 1.0, xr2 - 1.0, zc + 1.0, {"y0": ASC_BASE, "h": bh - 0.3 - ASC_BASE})
			stairs.append({"x": fa if lo_left else fb, "y": bh, "z": zc, "dx": 1.0 if lo_left else -1.0, "dz": 0.0, "w": 2.0, "rise": ASC_RISE, "run": fb - fa})
			_blk(xl2 + 1.0, zc + 1.0, xr2 - 1.0, zc + 1.15, {"y0": bh, "h": 0.5 + ASC_RISE, "kind": "trim"})
		if bool(br.get("hotel", false)):
			ascent["hotel"] = {"x": bx, "z": bz1 + 2.2, "y": bh}
			_blk(bx - 4.0, bz1, bx + 4.0, bz1 + 6.0, {"y0": bh - 0.3, "h": 0.3, "kind": "floor"})
			_blk(bx - 4.0, bz1, bx + 4.0, bz1 + 6.0, {"y0": ASC_BASE, "h": bh - 0.3 - ASC_BASE})
	# au-dela du chemin : ruines de beton moussues cote montagne
	_ascent_ruins(rr, true, 0.0, SPAN, 33.0, SPAN, 3)

func _ascent_ruins(rr: Rng, inland: bool, x0: float, x1: float, z0: float, z1: float, n: int) -> void:
	# structures de beton abandonnees, de hauteurs variees ; cote ravin, elles plongent plus bas
	var ruins: Array = ascent["ruins"]
	var href := ascent_h0(cx)
	for i in n:
		var w := rr.range_f(5.0, 11.0); var d := rr.range_f(5.0, 11.0)
		var x := rr.range_f(x0 + w * 0.5, x1 - w * 0.5); var z := rr.range_f(z0 + d * 0.5, z1 - d * 0.5)
		var top := href + (rr.range_f(-4.0, 16.0) if inland else rr.range_f(-26.0, -6.0))
		_blk(x - w * 0.5, z - d * 0.5, x + w * 0.5, z + d * 0.5, {"y0": ASC_BASE, "h": top - ASC_BASE})
		# rangees de fenetres vides (structures abandonnees)
		var fl := int(floor((top - href + 6.0) / 3.2))
		for k in clampi(fl, 0, 8):
			var wy := top - 2.2 - float(k) * 3.2
			_blk(x - w * 0.5 + 0.8, z - d * 0.5 - 0.03, x + w * 0.5 - 0.8, z - d * 0.5 + 0.02, {"y0": wy, "h": 1.1, "kind": "dark", "nocol": true})
		ruins.append({"x": x, "z": z, "w": w, "d": d, "top": top})

# ================================================================== LEVEL 21 (portes numerotees)
func _g_hub() -> void:
	# 4 couloirs d'environ 42 km convergent vers une place centrale sure (rapport 7)
	var cwid := 3.0
	var c0 := 24.0           # axes monde x = 24 et z = 24
	var t := 0.25
	var on_x := cy == 0      # couloir est-ouest
	var on_z := cx == 0      # couloir nord-sud
	var plaza := cx == 0 and cy == 0
	if plaza:
		for tj in range(1, 7):
			for ti in range(1, 7):
				_th(ti, tj, 6.0)
		var p0 := 6.0; var p1 := 42.0
		_wall_x(p0, p1, p0, t, [[c0, cwid]]); _wall_x(p0, p1, p1, t, [[c0, cwid]])
		_wall_z(p0, p1, p0, t, [[c0, cwid]]); _wall_z(p0, p1, p1, t, [[c0, cwid]])
		# couloirs d'acces de la place jusqu'aux bords du chunk
		_hub_corridor(true, 0.0, p0, c0, cwid, t)
		_hub_corridor(true, p1, SPAN, c0, cwid, t)
		_hub_corridor(false, 0.0, p0, c0, cwid, t)
		_hub_corridor(false, p1, SPAN, c0, cwid, t)
		for k in 3:
			for q in 3:
				_light(12.0 + k * 12.0, 12.0 + q * 12.0, 2)
				free_pts.append(Vector2(12.0 + k * 12.0 + 2.0, 12.0 + q * 12.0))
		_furn(24.0, 30.0, "bench", 0)
		_furn(30.0, 24.0, "bench", 1)
		items.append({"id": "%d_%d_plaza0" % [cx, cy], "x": 20.0, "z": 28.0, "kind": "almond_water"})
		return
	if on_x:
		_hub_corridor(true, 0.0, SPAN, c0, cwid, t)
	if on_z:
		_hub_corridor(false, 0.0, SPAN, c0, cwid, t)

func _hub_corridor(along_x: bool, a0: float, a1: float, c0: float, cwid: float, t: float) -> void:
	var lo := c0 - cwid * 0.5; var hi := c0 + cwid * 0.5
	var gaps_lo: Array = []; var gaps_hi: Array = []
	var p := a0 + 2.0
	while p < a1 - 1.0:
		var gpos := (ox if along_x else oz) + p
		var num := int(round(absf(gpos - 24.0) / 4.0))
		for side: int in [0, 1]:
			var q := _hf(int(round(gpos)), side + (0 if along_x else 2), 701)
			# quotas (regle 19) : 50 % verrouillees, 30 % cul-de-sac 2 x 2 m, 15 % pieces, 5 % piege
			var dq := door_quota(q)
			var st := "locked" if dq == "locked" else "open"
			if p >= 0.7 and p <= SPAN - 0.7: door_stats[dq] += 1
			var wz := lo if side == 0 else hi
			if side == 0: gaps_lo.append([p, DOOR_W + 0.04])
			else: gaps_hi.append([p, DOOR_W + 0.04])
			if along_x:
				_door(p, wz, true, st, t)
				labels.append({"x": p, "y": 2.45, "z": wz + (t * 0.5 + 0.012) * (1.0 if side == 0 else -1.0), "text": str(num), "yaw": PI if side == 0 else 0.0})
			else:
				_door(wz, p, false, st, t)
				labels.append({"x": wz + (t * 0.5 + 0.012) * (1.0 if side == 0 else -1.0), "y": 2.45, "z": p, "text": str(num), "yaw": -PI * 0.5 if side == 0 else PI * 0.5})
			if st == "open":
				# derriere la porte : reduit vide de 2 x 2 m (cul-de-sac) ou piece de 3 x 3 m ;
				# la piece piege cache une teleportation interne
				var dirs := -1.0 if side == 0 else 1.0
				var dep := 2.0 if dq == "deadend" else 3.0
				var hw := 1.0 if dq == "deadend" else 1.5
				var b0 := wz + dirs * dep
				if along_x:
					_blk(p - hw - 0.1, minf(wz, b0) - 0.1, p - hw + 0.1, maxf(wz, b0) + 0.1)
					_blk(p + hw - 0.1, minf(wz, b0) - 0.1, p + hw + 0.1, maxf(wz, b0) + 0.1)
					_blk(p - hw - 0.1, b0 - 0.1, p + hw + 0.1, b0 + 0.1)
					if dq == "trap":
						portals.append({"x": p, "z": wz + dirs * 1.6, "y": -1.0, "r": 0.8, "kind": "door"})
				else:
					_blk(minf(wz, b0) - 0.1, p - hw - 0.1, maxf(wz, b0) + 0.1, p - hw + 0.1)
					_blk(minf(wz, b0) - 0.1, p + hw - 0.1, maxf(wz, b0) + 0.1, p + hw + 0.1)
					_blk(b0 - 0.1, p - hw - 0.1, b0 + 0.1, p + hw + 0.1)
					if dq == "trap":
						portals.append({"x": wz + dirs * 1.6, "z": p, "y": -1.0, "r": 0.8, "kind": "door"})
		if posmod(int(round((gpos - 2.0) / 4.0)), 2) == 0:
			if along_x: _light(p, c0, _light_state(_hf(int(gpos), 0, 711), 0.08, 0.12))
			else: _light(c0, p, _light_state(_hf(int(gpos), 1, 711), 0.08, 0.12))
		free_pts.append(Vector2(p, c0) if along_x else Vector2(c0, p))
		p += 4.0
	if along_x:
		_wall_x(a0, a1, lo, t, gaps_lo); _wall_x(a0, a1, hi, t, gaps_hi)
	else:
		_wall_z(a0, a1, lo, t, gaps_lo); _wall_z(a0, a1, hi, t, gaps_hi)

# ================================================================== LEVEL 188 (cour aux fenetres)
func _g_atrium() -> void:
	# cour de 36 m de cote, facades de 30 m percees de 100-200 fenetres (rapport 7) ;
	# un couloir de beton blanc en fait le tour, relie aux cours voisines
	var c0 := 6.0; var c1 := 42.0
	var fh := 30.0
	var t := 0.4
	for tj in range(-1, 9):
		for ti in range(-1, 9):
			var court := ti >= 1 and ti <= 6 and tj >= 1 and tj <= 6
			_th(ti, tj, 99.0 if court else laws.ceiling_height)
	var rr := Seeds.chunk_rng(useed, lvl, cx, cy, "g_atrium")
	# facade sur cour : rez-de-chaussee perce de fenetres (allege 1 m) et d'une porte par cote
	for side in 4:
		var gaps: Array = []
		var wins: Array = []
		var a := c0 + 1.5
		while a < c1 - 1.5:
			wins.append(a)
			a += 3.0
		var door_at := 24.0
		for w in wins:
			if absf(w - door_at) < 1.6:
				continue
			gaps.append([w, 1.4])
		gaps.append([door_at, DOOR_W + 0.04])
		var fx := c0 if side == 0 else c1
		var fz := c0 if side == 2 else c1
		var extra := {"h": 1.0}
		# trumeaux pleine hauteur + allege (1 m) et linteau (2,3 m) a chaque fenetre
		var segs := gaps
		if side < 2:
			_wall_z(c0 - t * 0.5, c1 + t * 0.5, fx, t, segs, {"h": laws.ceiling_height})
			for w in wins:
				if absf(w - door_at) >= 1.6:
					_blk(fx - t * 0.5, w - 0.7, fx + t * 0.5, w + 0.7, extra)
					_blk(fx - t * 0.5, w - 0.7, fx + t * 0.5, w + 0.7, {"y0": 2.3, "h": laws.ceiling_height - 2.3 + 0.02})
			_door(fx, door_at, false, "open", t)
			_blk(fx - t * 0.5, c0 - t * 0.5, fx + t * 0.5, c1 + t * 0.5, {"y0": laws.ceiling_height, "h": fh - laws.ceiling_height, "nocol": true})
		else:
			_wall_x(c0 - t * 0.5, c1 + t * 0.5, fz, t, segs, {"h": laws.ceiling_height})
			for w in wins:
				if absf(w - door_at) >= 1.6:
					_blk(w - 0.7, fz - t * 0.5, w + 0.7, fz + t * 0.5, extra)
					_blk(w - 0.7, fz - t * 0.5, w + 0.7, fz + t * 0.5, {"y0": 2.3, "h": laws.ceiling_height - 2.3 + 0.02})
			_door(door_at, fz, true, "open", t)
			_blk(c0 - t * 0.5, fz - t * 0.5, c1 + t * 0.5, fz + t * 0.5, {"y0": laws.ceiling_height, "h": fh - laws.ceiling_height, "nocol": true})
		# fenetres des etages : embrasures sombres vues depuis la cour
		var inward := 1.0 if (side == 0 or side == 2) else -1.0
		for f in range(1, 8):
			var y := f * 3.6 + 0.9
			for w in wins:
				if side < 2:
					var xx := fx + inward * (t * 0.5 + 0.02)
					_blk(xx - 0.02, w - 0.65, xx + 0.02, w + 0.65, {"y0": y, "h": 1.7, "kind": "dark", "nocol": true})
				else:
					var zz := fz + inward * (t * 0.5 + 0.02)
					_blk(w - 0.65, zz - 0.02, w + 0.65, zz + 0.02, {"y0": y, "h": 1.7, "kind": "dark", "nocol": true})
	# mur arriere du couloir (x = 3 / 45, z = 3 / 45) avec passage vers la cour voisine
	var b0 := 3.0; var b1 := 45.0
	_wall_z(b0, b1, b0, 0.3, [[24.0, 3.0]]); _wall_z(b0, b1, b1, 0.3, [[24.0, 3.0]])
	_wall_x(b0, b1, b0, 0.3, [[24.0, 3.0]]); _wall_x(b0, b1, b1, 0.3, [[24.0, 3.0]])
	for e in [[0.0, b0], [b1, SPAN]]:
		_blk(e[0], 22.35, e[1], 22.65); _blk(e[0], 25.35, e[1], 25.65)
		_blk(22.35, e[0], 22.65, e[1]); _blk(25.35, e[0], 25.65, e[1])
	# masses pleines entre les passages (beton)
	for e2 in [[0.0, b0], [b1, SPAN]]:
		for f2 in [[0.0, 22.35], [25.65, SPAN]]:
			_blk(e2[0], f2[0], e2[1], f2[1])
			_blk(f2[0], e2[0], f2[1], e2[1])
	# lumieres du couloir + cubes de beton blanc dans la cour
	var p := 4.5
	while p < 44.0:
		for e3 in [[4.5, p], [43.5, p], [p, 4.5], [p, 43.5]]:
			_light(e3[0], e3[1], _light_state(_hf(cx * 50 + int(p), cy, 801), 0.15, 0.1))
			free_pts.append(Vector2(e3[0], e3[1]))
		p += 6.0
	for k in rr.range_i(3, 6):
		var s := rr.range_f(1.2, 3.4)
		var x := rr.range_f(9.0, 39.0); var z := rr.range_f(9.0, 39.0)
		if cx == 0 and cy == 0 and Vector2(x, z).distance_to(SPAWN) < 4.0:
			continue
		_blk(x - s * 0.5, z - s * 0.5, x + s * 0.5, z + s * 0.5, {"h": s, "kind": "arch_wall"})
	# lumiere grise du ciel couvert sur la cour
	for k2 in 3:
		for q2 in 3:
			_light(12.0 + k2 * 12.0, 12.0 + q2 * 12.0, 2)
	free_pts.append(SPAWN)

# ================================================================== LEVEL 922 / 54 (escalier sans fin)
func _g_stairwell() -> void:
	# cage d'escalier brutaliste a volees croisees ; la geometrie se repete tous les 4 m :
	# en haut de la 2e boucle, un portail "loop" ramene 4 m plus bas (rapport 8 : boucle tous
	# les 4 m, sortie apres 12 etages)
	var sx0 := 19.0; var sx1 := 29.0; var sz0 := 20.0; var sz1 := 28.0
	var fw := 1.8
	for tj in range(-1, 9):
		for ti in range(-1, 9):
			_th(ti, tj, laws.ceiling_height)
	for tj in range(3, 5):
		for ti in range(3, 5):
			_th(ti, tj, 14.0)
	# murs de la cage (ouverture au rez-de-chaussee cote ouest)
	_wall_x(sx0, sx1, sz0, 0.4, [], {"h": 14.0})
	_wall_x(sx0, sx1, sz1, 0.4, [], {"h": 14.0})
	_wall_z(sz0, sz1, sx1, 0.4, [], {"h": 14.0})
	_wall_z(sz0, sz1, sx0, 0.4, [[24.0, 2.6]], {"h": 14.0})
	_blk(sx0 - 0.2, 22.7, sx0 + 0.2, 25.3, {"y0": 2.4, "h": 11.6})
	var run := 6.4
	for loop in 3:
		var y0 := loop * 4.0
		# volee A (vers +x) le long du mur sud, puis palier est, volee B (vers -x), palier ouest
		stairs.append({"x": sx0 + 2.0, "y": y0, "z": sz0 + 0.2 + fw * 0.5, "dx": 1.0, "dz": 0.0, "w": fw, "rise": 2.0, "run": run})
		_blk(sx1 - 1.6, sz0 + 0.2, sx1 - 0.2, sz1 - 0.2, {"y0": y0 + 1.75, "h": 0.25, "kind": "floor"})
		stairs.append({"x": sx1 - 1.6, "y": y0 + 2.0, "z": sz1 - 0.2 - fw * 0.5, "dx": -1.0, "dz": 0.0, "w": fw, "rise": 2.0, "run": run})
		if loop < 2 or true:
			_blk(sx0 + 0.2, sz0 + 0.2, sx0 + 2.0, sz1 - 0.2, {"y0": y0 + 3.75, "h": 0.25, "kind": "floor"})
		# garde-corps du vide central
		_blk(sx0 + 2.0, sz0 + 0.2 + fw, sx1 - 1.6, sz0 + 0.26 + fw, {"y0": y0 + 1.0, "h": 1.0, "kind": "frame", "nocol": true})
		_blk(sx0 + 2.0, sz1 - 0.26 - fw, sx1 - 1.6, sz1 - 0.2 - fw, {"y0": y0 + 3.0, "h": 1.0, "kind": "frame", "nocol": true})
		_light(sx1 - 0.9, 24.0, 2)
	portals.append({"x": 24.0, "z": 24.0, "y": 4.0 + 0.95, "r": 6.5, "kind": "loop", "drop": 4.0})
	# hall de beton autour des cages : piliers tous les 8 m, ouvertures vers les voisins
	for px: float in [4.0, 12.0, 36.0, 44.0]:
		for pz: float in [4.0, 12.0, 36.0, 44.0]:
			if cx == 0 and cy == 0 and Vector2(px, pz).distance_to(SPAWN) < 3.0:
				continue
			_blk(px - 0.5, pz - 0.5, px + 0.5, pz + 0.5)
	for k in 4:
		for q in 4:
			var lx := 6.0 + k * 12.0; var lz := 6.0 + q * 12.0
			if lx > sx0 - 1.0 and lx < sx1 + 1.0 and lz > sz0 - 1.0 and lz < sz1 + 1.0:
				continue
			_light(lx, lz, _light_state(_hf(cx * 4 + k, cy * 4 + q, 901), 0.1, 0.1))
			free_pts.append(Vector2(lx + 1.0, lz))
