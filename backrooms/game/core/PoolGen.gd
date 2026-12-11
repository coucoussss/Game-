# PoolGen.gd — generateur des Poolrooms (Level 37 « Sublimity ») selon le rapport Gemini n°2
# (recherche/poolrooms_gemini2.md) : 48 archetypes R01-R48 en 8 familles (data/pool_archetypes.json),
# deux profils de ponderation (Puriste / Etendu), connecteurs types (DRY SHW WAD DEP SUB VRT SLD PRT),
# continuite hydraulique, matrice d'exclusion (interdictions dures, sas obligatoires, penalites,
# delais de reapparition, plafonds par secteur) et graphe oriente de chaque salle pour le validateur
# anti-blocage (core/PoolValidator.gd).
#
# Le monde est pave de salles de 24 m (2 x 2 par chunk de 48 m). Tout est calcule en coordonnees
# MONDE et par hachage : une salle et ses ouvertures sont identiques vues de chaque cote.
#
# Les 4 regles de continuite hydraulique (rapport 2.2), appliquees a chaque seuil :
#   1. un seul plan d'eau (cote WATER) de part et d'autre du seuil ;
#   2. le fond au seuil est fixe par le type du connecteur, identique des deux cotes
#      (DRY 0,28 m au-dessus du sol, SHW au sol, WAD chenal a -0,70 m, SUB conduit sous -0,9 m) ;
#   3. toute rupture de profondeur se fait par un escalier norme (marches <= 17 cm) ou une pente
#      <= 10 %, jamais par une marche nue au seuil ;
#   4. une plage seche (DRY) depasse le plan d'eau d'au moins 6 cm et rejoint l'eau par des marches.
class_name BkrPoolGen
extends RefCounted

const C := 24.0
const WATER := 0.22
const DRY_Y := 0.28
const WAD_Y := -0.70
const SUB_TOP := -0.90
const SECTOR := 4          # secteur macro de 4 x 4 salles (96 m)

# reglages du joueur (Options) ; lus par le generateur et le moteur audio
static var profile: String = "etendu"          # "puriste" | "etendu"
static var acoustic_mode: String = "realisme"  # "realisme" | "sublimity"

const SETTINGS_PATH := "user://reglages_poolrooms.cfg"

# reglages persistants, dans un fichier a part (jamais dans la sauvegarde de partie)
static func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) != OK:
		return
	var p := str(cf.get_value("poolrooms", "profil", profile))
	if p in ["puriste", "etendu"]: profile = p
	var a := str(cf.get_value("poolrooms", "acoustique", acoustic_mode))
	if a in ["realisme", "sublimity"]: acoustic_mode = a

static func save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("poolrooms", "profil", profile)
	cf.set_value("poolrooms", "acoustique", acoustic_mode)
	cf.save(SETTINGS_PATH)

static var _data: Dictionary = {}
static var _ids: Array = []

static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open("res://data/pool_archetypes.json", FileAccess.READ)
		if f != null:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_data = parsed
		_ids = []
		for k in (_data.get("rooms", {}) as Dictionary).keys():
			_ids.append(str(k))
		_ids.sort()
	return _data

static func ids() -> Array:
	data()
	return _ids

static func room(id: String) -> Dictionary:
	return (data().get("rooms", {}) as Dictionary).get(id, {})

static func fam(id: String) -> int:
	return int(room(id).get("fam", 1))

static func rt60(id: String) -> float:
	return float(room(id).get("rt60", 6.0))

# bus de reverberation (rapport 3.4) d'apres le RT60 d'Eyring de l'archetype
static func reverb_bus(id: String) -> String:
	if acoustic_mode == "sublimity":
		return "Reverb_Sublimity_Anomalous"
	var t := rt60(id)
	if t < 3.0: return "Reverb_Dry_Wood"
	if t < 5.2: return "Reverb_Tunnel"
	if t < 8.0: return "Reverb_Corridor"
	if t < 12.7: return "Reverb_Pool"
	return "Reverb_Cathedral"

static func has_conn(id: String, t: String) -> bool:
	return (room(id).get("conn", {}) as Dictionary).has(t)

# salles a sol sec (plage surelevee a DRY_Y) : annexes, damier, plancher de verre, gradins...
const DRY_ROOMS := ["R12", "R20", "R24", "R26", "R27", "R28", "R29", "R30", "R31", "R32", "R44", "R46"]
# salles creusees dans la masse (couloirs, tunnels, sous-sols) ; les autres occupent toute la salle
const CARVED := ["R01", "R02", "R03", "R04", "R05", "R06", "R09", "R10", "R23", "R24", "R27", "R28", "R29", "R30", "R31", "R33", "R37", "R38", "R42", "R45", "R48"]
const BIG := ["R14", "R18", "R20"]
const DARK := ["R04", "R37", "R38"]
const ANNEX := ["R28", "R29", "R30", "R31"]
const SURREAL := ["R44", "R45", "R46", "R47"]

static func is_dry(id: String) -> bool:
	return id in DRY_ROOMS

# multiplicateurs des 5 macro-zones (rapport 1 : lumineuse, labyrinthe, obscure, profondeurs,
# galerie) par archetype ("R..") ou par famille ("f1".."f8")
const ZONE_MUL := {
	1: {"f3": 1.6, "R16": 1.5, "R17": 1.5, "f6": 0.3, "R04": 0.4, "R37": 0.2, "R38": 0.2},
	2: {"f1": 1.8, "R27": 1.6, "f3": 0.5},
	3: {"R04": 3.0, "R37": 3.0, "R38": 3.0, "R39": 2.0, "R41": 1.5, "f1": 1.5, "f3": 0.3, "R16": 0.0, "R17": 0.0, "R43": 0.0},
	4: {"R34": 5.0, "R35": 5.0, "R36": 5.0, "R05": 3.0, "R21": 2.5, "R26": 3.0, "R39": 2.0, "f3": 0.6, "R16": 0.0, "R17": 0.0},
	5: {"R17": 4.0, "R18": 3.0, "R25": 3.0, "R22": 2.0, "R43": 3.0, "f8": 4.0, "R04": 0.3},
}

var g: BkrGrammarGen
var _cache_raw0: Dictionary = {}
var _cache_raw: Dictionary = {}
var _cache_res: Dictionary = {}
var _cache_fin: Dictionary = {}

func _init(gg: BkrGrammarGen) -> void:
	g = gg
	data()

func hf(a: int, b: int, k: int) -> float:
	return g._hf(a, b, k)

func _purge() -> void:
	if _cache_raw0.size() > 30000:
		_cache_raw0.clear(); _cache_raw.clear(); _cache_res.clear(); _cache_fin.clear()

# ------------------------------------------------------------------ macro-zones (rapport 1)
func zone_raw(sx: int, sz: int) -> int:
	var r := hf(sx, sz, 601)
	if r < 0.40: return 1
	if r < 0.50: return 2
	if r < 0.76: return 3
	if r < 0.92: return 4
	return 5

func zone(gx: int, gz: int) -> int:
	var sx := int(floorf(gx / float(SECTOR))); var sz := int(floorf(gz / float(SECTOR)))
	var z := zone_raw(sx, sz)
	if sx == 0 and sz == 0:
		return 1
	var cc := Vector2((gx + 0.5) * C, (gz + 0.5) * C)
	if z in [3, 4] and cc.distance_to(BkrGrammarGen.SPAWN) < 40.0 + C * 0.5:
		return 2
	if z in [3, 4]:
		var lx := posmod(gx, SECTOR); var lz := posmod(gz, SECTOR)
		var nb := []
		if lx == 0: nb.append(zone_raw(sx - 1, sz))
		if lx == SECTOR - 1: nb.append(zone_raw(sx + 1, sz))
		if lz == 0: nb.append(zone_raw(sx, sz - 1))
		if lz == SECTOR - 1: nb.append(zone_raw(sx, sz + 1))
		if 1 in nb:
			return 2
	return z

# ------------------------------------------------------------------ tirage pondere (rapport 1.3)
func weight(id: String, z: int, gx: int, gz: int, near_corridor: bool) -> float:
	var R := room(id)
	var wv: Array = R.get("w", [0.0, 0.0])
	var w := float(wv[0 if profile == "puriste" else 1])
	if w <= 0.0:
		return 0.0
	var zm: Dictionary = ZONE_MUL.get(z, {})
	w *= float(zm.get(id, zm.get("f%d" % int(R.get("fam", 1)), 1.0)))
	# penalites douces de la matrice d'exclusion (rapport 2.2)
	if id in ANNEX and near_corridor:
		w *= 0.25                                   # vers R01/R02 sans sas plage
	if id in ["R32", "R33"] and z == 1 and profile == "puriste":
		w *= 0.30                                   # local technique en zone lumineuse puriste
	if id in ["R39", "R40"] and maxi(absi(gx), absi(gz)) < 6:
		w *= 0.15                                   # biomes hostiles a moins de 6 salles du depart
	return w

func _draw(gx: int, gz: int, near_corridor: bool) -> String:
	var z := zone(gx, gz)
	var tot := 0.0
	var ws: Array = []
	for id in _ids:
		var w := weight(str(id), z, gx, gz, near_corridor)
		ws.append(w)
		tot += w
	var r := hf(gx, gz, 2002) * tot
	for i in _ids.size():
		r -= float(ws[i])
		if r <= 0.0 and float(ws[i]) > 0.0:
			return str(_ids[i])
	return "R01"

func raw0(gx: int, gz: int) -> String:
	var k := Vector2i(gx, gz)
	if _cache_raw0.has(k):
		return _cache_raw0[k]
	_purge()
	var t := "R14" if (gx == 0 and gz == 0) else _draw(gx, gz, false)
	_cache_raw0[k] = t
	return t

const N4 := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

func raw(gx: int, gz: int) -> String:
	var k := Vector2i(gx, gz)
	if _cache_raw.has(k):
		return _cache_raw[k]
	var t := raw0(gx, gz)
	if not (gx == 0 and gz == 0):
		var near := false
		for d: Vector2i in N4:
			if raw0(gx + d.x, gz + d.y) in ["R01", "R02"]:
				near = true
		if near:
			t = _draw(gx, gz, true)
	_cache_raw[k] = t
	return t

func prio(gx: int, gz: int) -> float:
	if gx == 0 and gz == 0:
		return 2.0
	return hf(gx, gz, 2003)

# interdiction dure d'adjacence (rapport 2.2, tableau de la matrice d'exclusion)
static func excluded(a: String, b: String) -> bool:
	for rule in data().get("exclusion", []):
		var grp: Array = rule.get("group", [])
		if bool(rule.get("forbid_self", false)) and a == b and a in grp:
			return true
		if bool(rule.get("forbid_group", false)) and a in grp and b in grp and a != b:
			return true
		var fb: Array = rule.get("forbid", [])
		if (a in grp and b in fb) or (b in grp and a in fb):
			return true
	if a in BIG and b in BIG:
		return true   # jamais deux grands halls voisins (rapport 1, regle 22)
	return false

static func fallback(id: String) -> String:
	match fam(id):
		5: return "R27"
		6, 7: return "R37"
		8: return "R15"
		4: return "R21"
		3: return "R15"
		2: return "R07"
	return "R01"

func resolved(gx: int, gz: int) -> String:
	var k := Vector2i(gx, gz)
	if _cache_res.has(k):
		return _cache_res[k]
	var t := raw(gx, gz)
	var me := prio(gx, gz)
	if not (gx == 0 and gz == 0):
		# 1. interdictions dures face a un voisin plus prioritaire
		for d: Vector2i in N4:
			var nb := raw(gx + d.x, gz + d.y)
			if excluded(t, nb) and prio(gx + d.x, gz + d.y) > me:
				t = fallback(t)
				break
		# 2. delai de 5 salles entre deux salles de toboggans (rayon de Tchebychev 2)
		if t == "R25":
			for dz in range(-2, 3):
				for dx in range(-2, 3):
					if (dx != 0 or dz != 0) and raw(gx + dx, gz + dz) == "R25" and prio(gx + dx, gz + dz) > me:
						t = fallback(t)
		# 3. plafonds par secteur macro : 1 piscine exterieure, 1 occurrence par salle surrealiste
		if t == "R43" or t in SURREAL:
			var sx := int(floorf(gx / float(SECTOR))) * SECTOR
			var sz := int(floorf(gz / float(SECTOR))) * SECTOR
			for j in SECTOR:
				for i in SECTOR:
					if (sx + i != gx or sz + j != gz) and raw(sx + i, sz + j) == t and prio(sx + i, sz + j) > me:
						t = fallback(t)
		# 4. une salle surrealiste est encadree par au moins 2 salles des familles 1-3
		if t in SURREAL:
			var core := 0
			for d: Vector2i in N4:
				if fam(raw(gx + d.x, gz + d.y)) <= 3:
					core += 1
			if core < 2:
				t = fallback(t)
	_cache_res[k] = t
	return t

# type definitif : un repli qui heurterait encore un voisin devient un couloir inonde (R01, neutre)
func arch(gx: int, gz: int) -> String:
	var k := Vector2i(gx, gz)
	if _cache_fin.has(k):
		return _cache_fin[k]
	var t := resolved(gx, gz)
	if not (gx == 0 and gz == 0):
		for d: Vector2i in N4:
			if excluded(t, resolved(gx + d.x, gz + d.y)):
				t = "R01"
				break
	_cache_fin[k] = t
	return t

func height(id: String, gx: int, gz: int) -> float:
	var dims: Array = room(id).get("dims", [12.0, 6.0, 4.0])
	var h := float(dims[2]) * lerpf(0.88, 1.15, hf(gx, gz, 2004))
	return clampf(h, 2.05, 28.0)

# 15 % de salles sans lumiere directe (rapport 1, regle 2) ; Zone 3 et salles noires entierement obscures
func lit(id: String, z: int, gx: int, gz: int) -> bool:
	if gx == 0 and gz == 0: return true
	if id in DARK or id in ["R05"]: return false
	if id == "R16": return true  # salle à puits zénithal : toujours baignée de jour
	if z == 3: return false
	return hf(gx, gz, 2005) >= 0.15

# ------------------------------------------------------------------ connecteurs types (rapport 2.2)
# Ouvertures d'un mur (cote 0 = mur ouest de (gx,gz), cote 1 = mur nord), calculees a l'identique
# des deux cotes : [{c: position le long du mur (0..24), w, type, low, service, vest_a, vest_b}]
func wall_ops(gx: int, gz: int, side: int) -> Array:
	var nx := gx - 1 if side == 0 else gx
	var nz := gz if side == 0 else gz - 1
	var a := arch(gx, gz); var b := arch(nx, nz)
	var low := a in ["R04", "R37"] or b in ["R04", "R37"]
	var wide := (a in BIG or a in ["R15", "R17", "R19"]) and (b in BIG or b in ["R15", "R17", "R07", "R19"])
	# porte de service seche du local technique (rapport 2.2) hors de ses voisins autorises
	var service := (a in ["R32", "R33"] and not (b in ["R20", "R27", "R36", "R38", "R32", "R33"])) \
		or (b in ["R32", "R33"] and not (a in ["R20", "R27", "R36", "R38", "R32", "R33"]))
	var n := 1 + int(hf(gx, gz, 2011 + side) < 0.55)
	if service: n = 1
	var t := conn_type(a, b, hf(gx, gz, 2013 + side))
	if service: t = "DRY"
	var out: Array = []
	for q in n:
		var w := 1.2 if service else (2.0 if low else (5.0 if wide and q == 0 else 3.0))
		var c := 4.0 + floorf(hf(gx, gz, 2015 + side * 4 + q) * 16.0)
		if n == 2:
			c = (4.0 + floorf(hf(gx, gz, 2015 + side * 4) * 6.0)) if q == 0 else (14.0 + floorf(hf(gx, gz, 2019 + side * 4) * 6.0))
		out.append({"c": c, "w": w, "type": t, "low": low, "service": service, "sub": false})
	# conduit subaquatique supplementaire entre deux salles qui en possedent (jamais le seul lien)
	if has_conn(a, "SUB") and has_conn(b, "SUB") and hf(gx, gz, 2023 + side) < 0.6:
		var used: Array = []
		for o in out: used.append(float(o["c"]))
		var sc := 3.0 if used.min() > 8.0 else 20.0
		out.append({"c": sc, "w": 1.6, "type": "SUB", "low": false, "service": false, "sub": true})
	return out

static func conn_type(a: String, b: String, r: float) -> String:
	if is_dry(a) and is_dry(b):
		return "DRY"
	if not is_dry(a) and not is_dry(b) and has_conn(a, "WAD") and has_conn(b, "WAD") and r < 0.5:
		return "WAD"
	return "SHW"

# les 4 bords d'une salle, en coordonnees locales du chunk : W, N (possedes), E, S (du voisin)
# chaque entree : {side, p (Vector2 milieu du seuil, sur le mur), n (normale vers l'interieur), along_x, ...}
func cell_ops(gx: int, gz: int, x0: float, z0: float) -> Array:
	var res: Array = []
	for o in wall_ops(gx, gz, 0):
		var e: Dictionary = (o as Dictionary).duplicate()
		e["side"] = "W"; e["p"] = Vector2(x0, z0 + float(o["c"])); e["n"] = Vector2(1, 0); e["node"] = "V:%d,%d:%d" % [gx, gz, int(o["c"])]
		e["nb"] = arch(gx - 1, gz)
		res.append(e)
	for o in wall_ops(gx, gz, 1):
		var e2: Dictionary = (o as Dictionary).duplicate()
		e2["side"] = "N"; e2["p"] = Vector2(x0 + float(o["c"]), z0); e2["n"] = Vector2(0, 1); e2["node"] = "H:%d,%d:%d" % [gx, gz, int(o["c"])]
		e2["nb"] = arch(gx, gz - 1)
		res.append(e2)
	for o in wall_ops(gx + 1, gz, 0):
		var e3: Dictionary = (o as Dictionary).duplicate()
		e3["side"] = "E"; e3["p"] = Vector2(x0 + C, z0 + float(o["c"])); e3["n"] = Vector2(-1, 0); e3["node"] = "V:%d,%d:%d" % [gx + 1, gz, int(o["c"])]
		e3["nb"] = arch(gx + 1, gz)
		res.append(e3)
	for o in wall_ops(gx, gz + 1, 1):
		var e4: Dictionary = (o as Dictionary).duplicate()
		e4["side"] = "S"; e4["p"] = Vector2(x0 + float(o["c"]), z0 + C); e4["n"] = Vector2(0, -1); e4["node"] = "H:%d,%d:%d" % [gx, gz + 1, int(o["c"])]
		e4["nb"] = arch(gx, gz + 1)
		res.append(e4)
	return res

# ------------------------------------------------------------------ generation d'un chunk
var fixtures: Array = []
var cells_out: Array = []
var currents: Array = []
var climbs: Array = []
var cyls: Array = []
var fogs: Array = []
var probes: Array = []
var paints: Array = []
var _recolor: Array = []

class Cell:
	var gx: int
	var gz: int
	var x0: float
	var z0: float
	var id: String
	var zone: int
	var h: float
	var lit: bool
	var dry: bool
	var ops: Array = []
	var edges: Array = []      # [de, vers, condition] ; condition "" ou "lampe"
	var nb_basin: int = 0
	var door_map: Dictionary = {}  # noeud de porte -> noeud interne (sinon "floor")
	var recolor: String = ""       # matiere des masses creusees (beton, roche, papier peint...)
	var walk_pts: Array = []       # points au milieu des couloirs creuses (budget de lumiere)
	func rect(m: float = 0.2) -> Rect2:
		return Rect2(x0 + m, z0 + m, C - 2.0 * m, C - 2.0 * m)
	func edge(a: String, b: String, both: bool = true, gate: String = "") -> void:
		edges.append([a, b, gate])
		if both:
			edges.append([b, a, gate])

func generate() -> void:
	fixtures = []; cells_out = []; currents = []; climbs = []; cyls = []; fogs = []; probes = []; paints = []
	g._r_clear()
	g._open.fill(1)
	var carve_any := false
	for rj: int in [0, 1]:
		for ri: int in [0, 1]:
			var c := Cell.new()
			c.gx = g.cx * 2 + ri; c.gz = g.cy * 2 + rj
			c.x0 = ri * C; c.z0 = rj * C
			c.id = arch(c.gx, c.gz)
			c.zone = zone(c.gx, c.gz)
			c.h = height(c.id, c.gx, c.gz)
			c.lit = lit(c.id, c.zone, c.gx, c.gz)
			c.dry = is_dry(c.id)
			c.ops = cell_ops(c.gx, c.gz, c.x0, c.z0)
			for tj in 4:
				for ti in 4:
					g._th(ri * 4 + ti, rj * 4 + tj, c.h)
			_walls(c)
			if c.id in CARVED:
				carve_any = true
			BkrPoolRooms.build(self, c)
			_thresholds(c)
			_door_edges(c)
			_repair(c)
			_light_budget(c)
			if c.recolor != "":
				_recolor.append([Rect2(c.x0 - 0.01, c.z0 - 0.01, C + 0.02, C + 0.02), c.recolor])
			cells_out.append({"gx": c.gx, "gz": c.gz, "x0": c.x0, "z0": c.z0, "id": c.id, "fam": fam(c.id),
				"zone": c.zone, "lit": c.lit, "h": c.h, "rt60": rt60(c.id), "bus": reverb_bus(c.id),
				"dark": (c.id in DARK) or not c.lit, "edges": c.edges, "dry": c.dry})
			# regle 30 (rapport 1) : objets flottants dans moins de 1 % des salles
			if hf(c.gx, c.gz, 2090) < 0.009 and fam(c.id) in [2, 3]:
				var props := ["pool_ring", "pool_buoy", "pool_noodle", "pool_kickboard", "beach_ball"]
				g._furn(c.x0 + 6.0 + hf(c.gx, c.gz, 2091) * 12.0, c.z0 + 6.0 + hf(c.gx, c.gz, 2092) * 12.0,
					props[int(hf(c.gx, c.gz, 2093) * props.size()) % props.size()], int(hf(c.gx, c.gz, 2094) * 4.0))
	emit_slabs()
	if carve_any:
		var nb0 := g.blocks.size()
		g._r_emit("wall")
		# masses creusees : matiere propre a la salle (sous-sol en beton, grotte, hotel...)
		for k in range(nb0, g.blocks.size()):
			var b: Dictionary = g.blocks[k]
			for co in _recolor:
				var r: Rect2 = co[0]
				if r.has_point(Vector2(float(b["x"]), float(b["z"]))):
					b["kind"] = str(co[1])
	_recolor.clear()

# murs ouest et nord de la salle, perces des ouvertures typees
func _walls(c: Cell) -> void:
	for side: int in [0, 1]:
		var gaps: Array = []
		for o in wall_ops(c.gx, c.gz, side):
			var oc := (c.z0 if side == 0 else c.x0) + float(o["c"])
			gaps.append([oc, float(o["w"])])
			var top := -1.0
			if bool(o["sub"]):
				top = SUB_TOP           # conduit noye : linteau sous l'eau, on plonge (C)
			elif bool(o["low"]):
				top = 2.1               # passage bas
			elif bool(o["service"]):
				top = BkrGrammarGen.DOOR_H
			if top > -1.0:
				var hw := float(o["w"]) * 0.5
				if side == 0: g._blk(c.x0 - 0.2, oc - hw, c.x0 + 0.2, oc + hw, {"y0": top, "h": 40.0})
				else: g._blk(oc - hw, c.z0 - 0.2, oc + hw, c.z0 + 0.2, {"y0": top, "h": 40.0})
		if side == 0: g._wall_z(c.z0, c.z0 + C, c.x0, 0.4, gaps)
		else: g._wall_x(c.x0, c.x0 + C, c.z0, 0.4, gaps)

# regle hydraulique 2 et 3 : le fond au seuil suit le connecteur. Salle seche + connecteur SHW :
# marches de 14 cm qui descendent au seuil (sas) ; WAD : demi-chenal a -0,70 m de chaque cote ;
# SUB : fosse de plongee de 2,2 m contre le mur, avec marches.
func _thresholds(c: Cell) -> void:
	for o in c.ops:
		var p: Vector2 = o["p"]; var n: Vector2 = o["n"]
		var w := float(o["w"])
		var t := str(o["type"])
		var tang := Vector2(-n.y, n.x)
		var inner := p + n * 0.2
		if bool(o["sub"]):
			# la fosse part de l'axe du mur : les deux demi-fosses se rejoignent sous le linteau
			var a := p - tang * 0.8
			var r := Rect2(minf(a.x, a.x + n.x * 4.2 + tang.x * 1.6), minf(a.y, a.y + n.y * 4.2 + tang.y * 1.6), 0, 0)
			r = Rect2(r.position, Vector2(absf(n.x * 4.2 + tang.x * 1.6), absf(n.y * 4.2 + tang.y * 1.6)))
			var bs := basin_r(c, r, 2.2, "", {"steps_dir": -n, "open": [_open_side(n)], "steps_max": 2.2})
			bs["sub"] = true
			c.edge("floor", "sub:" + str(o["node"]), true)
			c.edge(str(o["node"]) + ":sub", "sub:" + str(o["node"]), true)
			continue
		if t == "WAD" and not c.dry:
			var a2 := p - tang * (w * 0.5)
			var size := Vector2(absf(n.x) * 2.7 + absf(tang.x) * w, absf(n.y) * 2.7 + absf(tang.y) * w)
			var corner := Vector2(minf(a2.x, a2.x + n.x * 2.7), minf(a2.y, a2.y + n.y * 2.7))
			basin_r(c, Rect2(corner, size), -WAD_Y, "", {"open": [_open_side(n)], "steps_dir": -n})
		elif c.dry and t == "SHW":
			# sas : la plage seche descend au seuil par 2 marches de 14 cm
			var run := 0.58
			var sw := w + 0.2
			g.stairs.append({"x": inner.x + n.x * 0.0, "y": 0.0, "z": inner.y + n.y * 0.0, "dx": n.x, "dz": n.y, "w": sw, "rise": DRY_Y, "run": run})
			_slab_hole(c, Rect2(Vector2(minf(inner.x, inner.x + n.x * run) - absf(tang.x) * sw * 0.5, minf(inner.y, inner.y + n.y * run) - absf(tang.y) * sw * 0.5),
				Vector2(absf(n.x) * run + absf(tang.x) * sw, absf(n.y) * run + absf(tang.y) * sw)))

static func _open_side(n: Vector2) -> int:
	# cote du bassin colle au mur (0 = nord/z min, 1 = sud, 2 = ouest/x min, 3 = est)
	if n.x > 0.5: return 2
	if n.x < -0.5: return 3
	if n.y > 0.5: return 0
	return 1

func _door_edges(c: Cell) -> void:
	for o in c.ops:
		if bool(o["sub"]):
			continue
		var gate := "lampe" if ((c.id in DARK) or not c.lit) else ""
		var inner: String = str(c.door_map.get(str(o["node"]), "floor"))
		c.edges.append([str(o["node"]), inner, gate])
		c.edges.append([inner, str(o["node"]), ""])

# reparation locale (rapport 2.3) : tout noeud interne doit pouvoir rejoindre le sol de la salle ;
# un bassin sans sortie recoit un escalier immerge
func _repair(c: Cell) -> void:
	var out := {}
	for e in c.edges:
		out[str(e[0])] = true
	var nodes := {}
	for e in c.edges:
		nodes[str(e[0])] = true; nodes[str(e[1])] = true
	for nd in nodes:
		var name := str(nd)
		if name.begins_with("B") and not out.has(name):
			c.edge(name, "floor", false)
			c.edges.append([name, "floor", "repare"])

# ------------------------------------------------------------------ outils de construction
var _slabs: Dictionary = {}   # cle "gx,gz" -> {rect, y, holes}

func slab(c: Cell, r: Rect2, y: float, kind: String = "floor") -> void:
	var k := "%d,%d" % [c.gx, c.gz]
	if not _slabs.has(k):
		_slabs[k] = {"rects": [], "y": y, "holes": [], "kind": kind}
	(_slabs[k]["rects"] as Array).append(r)

func slab_hole(c: Cell, r: Rect2) -> void:
	_slab_hole(c, r)

func _slab_hole(c: Cell, r: Rect2) -> void:
	var k := "%d,%d" % [c.gx, c.gz]
	if _slabs.has(k):
		(_slabs[k]["holes"] as Array).append(r)

func emit_slabs() -> void:
	for k in _slabs:
		var s: Dictionary = _slabs[k]
		var rects: Array = s["rects"]
		for hole: Rect2 in s["holes"]:
			rects = rect_sub(rects, hole)
		for r: Rect2 in rects:
			g._blk(r.position.x, r.position.y, r.end.x, r.end.y, {"h": float(s["y"]), "kind": str(s.get("kind", "floor"))})
	_slabs.clear()

static func rect_sub(rects: Array, h: Rect2) -> Array:
	var out: Array = []
	for r: Rect2 in rects:
		if not r.intersects(h):
			out.append(r); continue
		var i := r.intersection(h)
		if i.position.y > r.position.y: out.append(Rect2(r.position.x, r.position.y, r.size.x, i.position.y - r.position.y))
		if i.end.y < r.end.y: out.append(Rect2(r.position.x, i.end.y, r.size.x, r.end.y - i.end.y))
		if i.position.x > r.position.x: out.append(Rect2(r.position.x, i.position.y, i.position.x - r.position.x, i.size.y))
		if i.end.x < r.end.x: out.append(Rect2(i.end.x, i.position.y, r.end.x - i.end.x, i.size.y))
	var clean: Array = []
	for r2: Rect2 in out:
		if r2.size.x > 0.02 and r2.size.y > 0.02:
			clean.append(r2)
	return clean

# bassin : marches normees (<= 17 cm, giron 29 cm) d'un cote ; opts : steps_dir (Vector2 vers
# l'interieur du bassin), steps_max (hauteur couverte par les marches), no_steps, open (cotes sans
# paroi), ladder, lanes ; renvoie le dictionnaire du bassin
func basin_r(c: Cell, r: Rect2, dep: float, tile: String, opts: Dictionary = {}) -> Dictionary:
	var bx := r.position.x; var bz := r.position.y; var bw := r.size.x; var bd := r.size.y
	var bs := {"x": bx, "z": bz, "w": bw, "d": bd, "depth": dep, "tile": tile}
	if opts.has("open"):
		bs["open"] = opts["open"]
	g.basins.append(bs)
	var name := "B%d" % c.nb_basin
	c.nb_basin += 1
	c.edge("floor", name, false)
	if bool(opts.get("no_steps", false)):
		if bool(opts.get("swim_exit", false)):
			c.edges.append([name, "floor", "nage"])
		return bs
	var side := int(hf(c.gx * 5 + c.nb_basin, c.gz, 2040) * 4.0) % 4
	if opts.has("steps_dir"):
		var sd: Vector2 = opts["steps_dir"]
		side = 0 if sd.y > 0.5 else (1 if sd.y < -0.5 else (2 if sd.x > 0.5 else 3))
	var rise := minf(dep, float(opts.get("steps_max", 99.0)))
	var ns := maxi(1, int(ceilf(rise / 0.17)))
	var tread := 0.29
	var sw := minf(bw if side < 2 else bd, float(opts.get("steps_w", 3.6)))
	var span_len := bd if side < 2 else bw
	ns = mini(ns, int(span_len / tread) - 1)
	if ns >= 1:
		for s in ns:
			var top := -rise * float(s + 1) / float(ns + 1)
			var o := s * tread
			match side:
				0: g._blk(bx + (bw - sw) * 0.5, bz + o, bx + (bw + sw) * 0.5, bz + o + tread, {"y0": -dep, "h": top + dep})
				1: g._blk(bx + (bw - sw) * 0.5, bz + bd - o - tread, bx + (bw + sw) * 0.5, bz + bd - o, {"y0": -dep, "h": top + dep})
				2: g._blk(bx + o, bz + (bd - sw) * 0.5, bx + o + tread, bz + (bd + sw) * 0.5, {"y0": -dep, "h": top + dep})
				_: g._blk(bx + bw - o - tread, bz + (bd - sw) * 0.5, bx + bw - o, bz + (bd + sw) * 0.5, {"y0": -dep, "h": top + dep})
		c.edge(name, "floor", false)
	if bool(opts.get("ladder", false)) or (dep >= 1.2 and hf(c.gx, c.gz * 3 + c.nb_basin, 2041) >= 0.6):
		# echelle inox (montee praticable, ArchExtras / Player)
		var lx := bx + bw - 0.35 if side != 3 else bx + 0.35
		var lz := bz + bd * 0.5
		g._furn(lx, lz, "pool_ladder", 1 if side != 3 else 3)
		climbs.append({"x": lx, "z": lz, "y0": -dep, "y1": 0.4, "nx": -1.0 if side != 3 else 1.0, "nz": 0.0})
		c.edge(name, "floor", false)
	if bool(opts.get("lanes", false)) and maxf(bw, bd) >= 9.0:
		var nl := 1 + int(hf(c.gx, c.gz, 2043) * 2.99)
		for l in nl:
			if bw >= bd:
				var lz2 := bz + bd * float(l + 1) / float(nl + 1)
				g._blk(bx + 1.5, lz2 - 0.12, bx + bw - 1.5, lz2 + 0.12, {"y0": -dep, "h": 0.012, "kind": "pool_band", "nocol": true})
			else:
				var lx2 := bx + bw * float(l + 1) / float(nl + 1)
				g._blk(lx2 - 0.12, bz + 1.5, lx2 + 0.12, bz + bd - 1.5, {"y0": -dep, "h": 0.012, "kind": "pool_band", "nocol": true})
	return bs

# luminaire type du rapport (t : ceil, slot, sconce, flood, strip, glow, cage, sign, uw) ; lux et
# temperature de couleur (K) ; ChunkView._build_fixture convertit lux -> energie
func fix(t: String, x: float, y: float, z: float, lux: float, kelvin: float, extra: Dictionary = {}) -> void:
	if not g._in(x, z):
		return
	var f := {"t": t, "x": x, "y": y, "z": z, "lux": lux, "k": kelvin}
	f.merge(extra, true)
	fixtures.append(f)

# puits zenithal (rapport 1 : sources ambigues, 5 400-6 500 K) ; lux = eclairement vise au sol
func sky(c: Cell, x: float, z: float, w: float, d: float, lux: float, kelvin: float, tilt: float = -1.0) -> void:
	var k := c.nb_basin * 7 + g.skylights.size()
	g.skylights.append({"x": roundf(x), "z": roundf(z), "w": w, "d": d, "depth": lerpf(2.0, 6.0, hf(c.gx * 7 + k, c.gz, 2050)),
		"kelvin": kelvin, "lux": lux,
		"tilt": tilt if tilt >= 0.0 else lerpf(25.0, 55.0, hf(c.gx + k, c.gz, 2051)), "yaw": hf(c.gx, c.gz + k, 2052) * TAU})

# Budget de lumiere : une salle eclairee de 24 x 24 m n'a parfois qu'un puits ou deux luminaires, et
# sort presque noire. On complete jusqu'a un score de 8 (puits = 4, luminaire = 1) par des puits
# zenithaux doux poses sur des points libres de la salle, loin des sources existantes.
const LIGHT_KEEP := ["R34", "R35", "R39", "R40", "R41", "R46", "R48"]   # penombre voulue
func _light_budget(c: Cell) -> void:
	if c.id in DARK or c.id == "R05" or (c.lit and c.id in LIGHT_KEEP):
		return
	# salle « non eclairee » : penombre de jour (puits voiles), jamais un trou noir
	# (0,3 et un seul puits : R13 non eclairee restait une nuit noire, capture m4)
	# les grands volumes (halls de 8-10 m) demandent plus de puits : deux puits laissaient R14
	# gris, piliers presque noirs (capture m11, R14a)
	var target := 8.0 + clampf((c.h - 4.5) * 1.0, 0.0, 6.0)
	var gain := 0.9 if c.lit else 0.45
	var r := c.rect()
	var pts: Array = []
	# un luminaire compte selon ce qu'il eclaire vraiment : une applique de 140 lx (portee 6 m)
	# ne vaut pas une dalle de plafond ; R13 et ses 8 appliques sortaient presque noires
	var score := 0.0
	for f in fixtures:
		if r.has_point(Vector2(float(f["x"]), float(f["z"]))):
			pts.append(Vector2(float(f["x"]), float(f["z"])))
			var wt := clampf(float(f.get("lux", 150.0)) / 350.0, 0.3, 1.0)
			if str(f.get("t", "")) in ["sconce", "strip", "sign", "glow"]:
				wt *= 0.6
			score += wt
	for sk in g.skylights:
		var ctr := Vector2(float(sk["x"]) + float(sk["w"]) * 0.5, float(sk["z"]) + float(sk["d"]) * 0.5)
		if r.has_point(ctr):
			pts.append(ctr)
			score += 4.0
	if score >= target:
		return
	# candidats : points libres de la salle, puis grille 3 x 3 (salles ouvertes seulement)
	var cands: Array = c.walk_pts.duplicate()
	for fp in g.free_pts:
		if r.grow(-2.0).has_point(fp):
			cands.append(fp)
	if not c.id in CARVED:
		for j in 3:
			for i in 3:
				cands.append(Vector2(c.x0 + 5.0 + i * 7.0, c.z0 + 5.0 + j * 7.0))
	var k := 0
	for p: Vector2 in cands:
		if score >= target:
			break
		var far := true
		for q: Vector2 in pts:
			if q.distance_to(p) < 6.5:
				far = false
				break
		if not far:
			continue
		var w := 2.5 if c.id in CARVED else 3.0
		sky(c, p.x - w * 0.5, p.y - w * 0.5, w, w, lux_of(c, 40 + k) * gain, kelvin_of(c) if kelvin_of(c) > 0.0 else 5500.0, 0.0)
		pts.append(p)
		score += 4.0
		k += 1

# lux tire dans la fourchette de l'archetype (rapport, colonne eclairage)
func lux_of(c: Cell, salt: int = 0) -> float:
	var L: Array = room(c.id).get("light", ["", 100, 200, 5000])
	return lerpf(float(L[1]), float(L[2]), hf(c.gx, c.gz, 2060 + salt))

func kelvin_of(c: Cell) -> float:
	var L: Array = room(c.id).get("light", ["", 100, 200, 5000])
	return float(L[3])
