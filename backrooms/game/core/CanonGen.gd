# CanonGen.gd — couche 4 du rapport Gemini (canon/recherche_gemini_architecture_spatiale.md) :
# espaces impossibles, seuils canoniques, avant-postes, ecologie des objets, sons fantomes,
# curseurs de Diel & Lewis et corridors de transition. Ajoute a chaque chunk (Level0Gen ET
# GrammarGen) un dictionnaire data["canon"], pur et deterministe, que world/CanonView.gd
# construit et que world/CanonDirector.gd fait vivre.
#
# Espaces impossibles = SAS COUDE (Suma et al. 2012) : un placard autonome de 3 x 3,2 m
# dont l'interieur a deux chicanes. Depuis la zone Z (bande du milieu, cote droit) on ne voit
# NI la porte NI l'ouverture du fond (verifie par tests/visibilite) : le joueur y est teleporte
# vers une copie identique du sas posee hors grille (y = POCKET_Y...), qui debouche sur un
# volume cache (salle plus grande dedans, couloir qui boucle, Red Rooms, Roomception...).
class_name BkrCanonGen
extends RefCounted

const SPAN: float = 48.0
const POCKET_Y: float = 60.0
const POCKET_STEP: float = 14.0
# geometrie du sas (repere local u = droite, v = vers l'interieur ; porte sur v = -SAS_V)
const SAS_U: float = 1.5
const SAS_V: float = 1.6
const SAS_H: float = 2.55
const SAS_T: float = 0.12
const SAS_DOOR := Vector2(-0.55, 0.55)     # ouverture de porte (u)
const SAS_A_V: float = -0.45               # chicane A : v, de u = -0.45 au mur droit
const SAS_A_U0: float = -0.45
const SAS_B_V: float = 0.55                # chicane B : v, du mur gauche a u = 0.55
const SAS_B_U1: float = 0.55
const SAS_OPEN := Vector2(0.75, 1.45)      # ouverture du fond dans le mur GAUCHE (v)
const SAS_ZONE := Rect2(0.45, -0.40, 1.05, 0.55)   # zone Z : u in [0.45,1.5], v in [-0.40,0.15]
const SAS_FOOT: float = 3.6                # emprise au sol (avec murs) arrondie

# no-clip / transitions canon du rapport (3.2) : niveau -> cibles
const MORPH := {"1": "2", "5": "6", "9": "10", "9-1": "10"}
# niveaux ou un avant-poste humain est permis (regle 26) et lesquels
const OUTPOSTS := {
	"1": [["BASE ALPHA", "M.E.G.", "entry"], ["TRADER'S KEEP", "B.N.T.G.", "gild"]],
	"2": [["OFFICE SPACE EL3A", "B.N.T.G.", "rare"]],
	"3": [["BASE GAMMA", "M.E.G.", "entry"], ["STORAGE FACILITY", "B.N.T.G.", "rare"]],
	"11": [["THE CAPITAL", "M.E.G.", "radial"], ["BASE BETA", "M.E.G.", "radial"], ["MALT MART", "B.N.T.G.", "radial"]],
	"24": [["PLASTICWORKS", "B.N.T.G.", "rare"]],
}
const NO_OUTPOST := ["0", "37", "6", "21", "188", "94"]
const OUTPOST_ANCHOR_M := 150.0   # regle 26 : distance max au noeud d'entree
const OUTPOST_RADIAL_M := 500.0   # regle 26 : debut de la decroissance radiale

var gen: Level0Gen
var laws: Laws
var useed: int
var lvl: String
var _ls: int
var _occ: Array = []     # Rect2 occupes (coordonnees locales)
var _data: Dictionary
var cx: int
var cy: int

const VOID_R := {"35": 170.0, "163": 140.0, "3-id": 30.0}

func _init(g: Level0Gen) -> void:
	gen = g
	laws = g.laws
	useed = g.universe_seed
	lvl = g.level_id
	_ls = Seeds.level_seed(useed, lvl) ^ 0xCA90E

func _hf(a: int, b: int, k: int) -> float:
	var v := Seeds.mix(Seeds.mix(Seeds.mix(_ls, a * 73856093 + 17), b * 19349663 + 5), k * 83492791 + 9)
	return float(posmod(v, 16777216)) / 16777216.0

# ================================================================== point d'entree
func augment(data: Dictionary) -> Dictionary:
	_data = data
	cx = int(data.get("cx", 0)); cy = int(data.get("cy", 0))
	var r := Seeds.chunk_rng(useed, lvl, cx, cy, "canon")
	var c := {"pockets": [], "mutables": [], "fragile": [], "thresholds": [], "outposts": [],
		"emitters": [], "signs": [], "clights": [], "props": [], "void": false, "sector": "",
		"cursors": {}, "morph": 0.0, "morph_to": "", "wifi": []}
	# niveau fini (Level 35) : au-dela du rayon limite, abime noir (regle Void)
	# Level 163 « Amidst The Void » : ilot fini dont la bordure attire vers le vide (-> L254)
	if VOID_R.has(lvl) and Vector2(cx * SPAN + 24.0, cy * SPAN + 24.0).distance_to(Vector2(17.5, 13.5)) > float(VOID_R[lvl]):
		c["void"] = true
		data["blocks"] = []; data["lights_m"] = []; data["lights"] = []; data["furniture"] = []
		data["items"] = []; data["walls"] = []; data["pillars"] = []; data["doors_m"] = []; data["lintels"] = []
		data["holes"] = [{"x": 0.0, "z": 0.0, "w": SPAN, "d": SPAN}]
		data["stairs"] = []; data["slides"] = []; data["portals"] = []
		data["mezzanine"] = {}; data["balconies"] = []; data["pit_cells"] = {}
		var sky := PackedFloat32Array(); sky.resize(100); sky.fill(99.0)
		data["tile_h"] = sky
		data["hole_mats"] = [{"x": 0.0, "z": 0.0, "w": SPAN, "d": SPAN}]
		return c
	if lvl == "14-id":
		# Land of Earth : plateau de rizieres a ciel ouvert, ni sas ni portes
		_build_occ(data)
		_land_of_earth(data, c, r)
		return c
	if lvl == "3-id":
		# Crematorium : un seul batiment (le chunk d'arrivee), etages geres par le directeur
		_build_occ(data)
		_crematorium(data, c, r)
		return c
	if lvl == "10-id":
		# Industrial Suburbia : banlieue industrielle nocturne
		_build_occ(data)
		_suburbia(data, c, r)
		return c
	if lvl == "16-id":
		# Silent Ascent : ni objets ni entites (wiki) ; seuls la vegetation et l'hotel s'ajoutent
		_silent_ascent(data, c, r)
		return c
	_build_occ(data)
	_cursors(data, c, r)
	_pockets(c, r)
	_mutables(c, r)
	_fragile(c, r)
	_thresholds(c, r)
	_outposts(c, r)
	_emitters(c, r)
	_level_specials(data, c, r)
	_morph(data, c, r)
	_resources(data, c, r)
	return c

# ================================================================== occupation du sol
func _build_occ(data: Dictionary) -> void:
	_occ = []
	for b in data.get("blocks", []):
		if b.has("y0") and float(b["y0"]) > 2.2:
			continue
		var w := float(b["w"]); var d := float(b["d"])
		if absf(float(b.get("rot", 0.0))) > 0.001:
			var e := maxf(w, d); w = e; d = e
		_occ.append(Rect2(float(b["x"]) - w * 0.5, float(b["z"]) - d * 0.5, w, d))
	for h in data.get("holes", []):
		_occ.append(Rect2(float(h["x"]), float(h["z"]), float(h["w"]), float(h["d"])).grow(0.6))
	for bz in data.get("basins", []):
		_occ.append(Rect2(float(bz["x"]), float(bz["z"]), float(bz["w"]), float(bz["d"])).grow(0.4))
	for f in data.get("furniture", []):
		_occ.append(Rect2(float(f["x"]) - 1.2, float(f["z"]) - 1.2, 2.4, 2.4))
	for it in data.get("items", []):
		_occ.append(Rect2(float(it["x"]) - 0.6, float(it["z"]) - 0.6, 1.2, 1.2))
	for s in data.get("stairs", []):
		var p := Vector2(float(s["x"]), float(s["z"]))
		var dv := Vector2(float(s["dx"]), float(s["dz"]))
		var L := float(s.get("run", 0.3)) * 14.0 + 2.0
		var q := p + dv * L
		_occ.append(Rect2(minf(p.x, q.x) - 1.5, minf(p.y, q.y) - 1.5, absf(q.x - p.x) + 3.0, absf(q.y - p.y) + 3.0))
	for sl in data.get("slides", []):
		var p2 := Vector2(float(sl["x"]), float(sl["z"]))
		var q2 := p2 + Vector2(float(sl["dx"]), float(sl["dz"])) * float(sl["run"])
		_occ.append(Rect2(minf(p2.x, q2.x) - 2.0, minf(p2.y, q2.y) - 2.0, absf(q2.x - p2.x) + 4.0, absf(q2.y - p2.y) + 4.0))
	for pt in data.get("portals", []):
		_occ.append(Rect2(float(pt["x"]) - 2.0, float(pt["z"]) - 2.0, 4.0, 4.0))
	var cs: float = float(data.get("cell_size", 4.0))
	for w0 in data.get("walls", []):
		var wcx := float(w0["cx"]) * cs; var wcz := float(w0["cz"]) * cs
		if int(w0["dir"]) == 0:
			_occ.append(Rect2(wcx, wcz - 0.35, cs, 0.7))
		else:
			_occ.append(Rect2(wcx - 0.35, wcz, 0.7, cs))
	for p0 in data.get("pillars", []):
		_occ.append(Rect2(float(p0[0]) * cs + cs * 0.5 - 0.8, float(p0[1]) * cs + cs * 0.5 - 0.8, 1.6, 1.6))
	for pk in data.get("pit_cells", {}).keys():
		var parts := str(pk).split(",")
		_occ.append(Rect2(float(parts[0]) * cs - 0.5, float(parts[1]) * cs - 0.5, cs + 1.0, cs + 1.0))
	if cx == 0 and cy == 0:
		_occ.append(Rect2(17.5 - 6.0, 13.5 - 6.0, 12.0, 12.0))   # point d'apparition degage

func _free(rc: Rect2) -> bool:
	if rc.position.x < 0.8 or rc.position.y < 0.8 or rc.end.x > SPAN - 0.8 or rc.end.y > SPAN - 0.8:
		return false
	for o: Rect2 in _occ:
		if o.intersects(rc):
			return false
	return true

func _ceil_at(lx: float, lz: float) -> float:
	var th = _data.get("tile_h", [])
	if th is PackedFloat32Array and th.size() == 100:
		var ti := clampi(int(floor(lx / 6.0)), -1, 8)
		var tj := clampi(int(floor(lz / 6.0)), -1, 8)
		return th[(ti + 1) + (tj + 1) * 10]
	return laws.ceiling_height

# cherche un emplacement libre (w x d, marge m) ; renvoie Vector2(-1,-1) si echec
func _find_spot(r: Rng, w: float, d: float, m: float, tries: int = 28, near := Vector2(-1, -1), near_r: float = 0.0, min_ceil: float = 0.0) -> Vector2:
	for _i in tries:
		var p: Vector2
		if near.x >= 0.0:
			p = near + Vector2(r.range_f(-near_r, near_r), r.range_f(-near_r, near_r))
		else:
			p = Vector2(r.range_f(m + w * 0.5 + 1.0, SPAN - m - w * 0.5 - 1.0), r.range_f(m + d * 0.5 + 1.0, SPAN - m - d * 0.5 - 1.0))
		var rc := Rect2(p.x - w * 0.5 - m, p.y - d * 0.5 - m, w + 2.0 * m, d + 2.0 * m)
		if _free(rc) and (min_ceil <= 0.0 or _ceil_at(p.x, p.y) >= min_ceil):
			return p
	return Vector2(-1, -1)

func _claim(p: Vector2, w: float, d: float, m: float = 0.3) -> void:
	_occ.append(Rect2(p.x - w * 0.5 - m, p.y - d * 0.5 - m, w + 2.0 * m, d + 2.0 * m))

# ================================================================== Diel & Lewis (5.3)
# quatre curseurs 0..1 modules par champ de bruit monde : Size, Placement, Repetition, Lack
func _cursors(data: Dictionary, c: Dictionary, r: Rng) -> void:
	var wx := cx * SPAN + 24.0; var wz := cy * SPAN + 24.0
	var cur := {
		"size": BkrPlanGen.fbm2(_ls ^ 0x51, wx, wz, 230.0),
		"placement": BkrPlanGen.fbm2(_ls ^ 0x52, wx, wz, 190.0),
		"repetition": BkrPlanGen.fbm2(_ls ^ 0x53, wx, wz, 260.0),
		"lack": BkrPlanGen.fbm2(_ls ^ 0x54, wx, wz, 210.0),
	}
	c["cursors"] = cur
	var furn: Array = data.get("furniture", [])
	# Lack : soustraction d'attributs attendus (bureaux demeubles du L4)
	if float(cur["lack"]) > 0.62 or lvl == "4":
		for k in range(furn.size() - 1, -1, -1):
			if r.chance(0.65 if lvl != "4" else 0.8):
				furn.remove_at(k)
	# Size : etirement vertical du mobilier x1,6-2,4 (Kane Pixels)
	if float(cur["size"]) > 0.68:
		for f in furn:
			if not f.has("sy") and r.chance(0.35):
				f["sy"] = r.range_f(1.6, 2.4)
	# Repetition : periodicite excessive (rangee de meubles identiques)
	if float(cur["repetition"]) > 0.72 and laws.grammar in ["office", "office_empty", "warehouse", "hotel", "mall"]:
		var p := _find_spot(r, 14.0, 2.4, 0.8)
		if p.x >= 0.0:
			var kind := "desk_crt" if laws.grammar != "warehouse" else "shelf_rack"
			for i in 6:
				furn.append({"kind": kind, "x": p.x - 6.25 + i * 2.5, "y": maxf(0.0, laws.water_height), "z": p.y, "yaw": 0})
			_claim(p, 14.0, 2.4)
	# Placement : equipement hors contexte (lampadaire seul, mur isole meuble du L94)
	if float(cur["placement"]) > 0.70 and laws.grammar != "sewer":
		var p2 := _find_spot(r, 4.0, 3.0, 1.0)
		if p2.x >= 0.0:
			c["props"].append({"kind": "lone_wall", "x": p2.x, "z": p2.y, "w": 3.6, "d": 0.18, "h": 2.6, "yaw": 0.0, "col": true})
			furn.append({"kind": "sofa_lamp", "x": p2.x, "y": 0.0, "z": p2.y + 0.9, "yaw": 2})
			_claim(p2, 4.0, 3.0)
	data["furniture"] = furn

# ================================================================== espaces impossibles
# disque de Poisson de 80 m entre anomalies majeures (regle 8) : ancre jitteree par chunk,
# rang aleatoire ; une ancre n'est retenue que si aucune ancre de rang superieur n'est a < 100 m.
func pocket_candidate(ccx: int, ccy: int) -> bool:
	return _hf(ccx, ccy, 31) < _pocket_rate()

func _anchor(ccx: int, ccy: int) -> Vector2:
	return Vector2(ccx * SPAN + 12.0 + _hf(ccx, ccy, 32) * 24.0, ccy * SPAN + 12.0 + _hf(ccx, ccy, 33) * 24.0)

func pocket_allowed(ccx: int, ccy: int) -> bool:
	if lvl in ["333", "370"]:
		return true   # niveaux dedies : 100 % (rapport)
	if not pocket_candidate(ccx, ccy):
		return false
	var a := _anchor(ccx, ccy)
	var rk := _hf(ccx, ccy, 34)
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			if dx == 0 and dy == 0:
				continue
			if pocket_candidate(ccx + dx, ccy + dy) and _anchor(ccx + dx, ccy + dy).distance_to(a) < 100.0:
				var rk2 := _hf(ccx + dx, ccy + dy, 34)
				if rk2 > rk or (rk2 == rk and (dx > 0 or (dx == 0 and dy > 0))):
					return false
	return true

func _pocket_rate() -> float:
	match lvl:
		"0": return 0.34   # regle 6 : poches rares = 1-2 % des modules (mesure dans Tests.gd)
		"1": return 0.36
		"37": return 0.42
		"4": return 0.30
		"21": return 0.30
		"333", "370": return 1.0
		"7-7": return 0.45   # Forsaken Debris : edifice nettement plus vaste dedans que dehors
		"696": return 0.30
	match laws.grammar:
		"hotel", "urban", "city", "office", "office_empty", "warehouse", "mall": return 0.16
		"sewer", "open", "stairwell": return 0.0
	return 0.08

func _pocket_type(r: Rng) -> String:
	match lvl:
		"0":
			var u := r.next_float()
			# couloir homothetique (regle 17, style Kane Pixels) : chaque travee x0,88
			# salle furtive (regle 9) : a peine trop grande, auto-chevauchement <= 55 %
			return "red" if u < 0.28 else ("loop" if u < 0.52 else ("homothetic" if u < 0.64 else ("furtive" if u < 0.80 else "bigger")))
		"1":
			var u1 := r.next_float()
			return "loop" if u1 < 0.45 else ("furtive" if u1 < 0.70 else "bigger")
		"4": return "furtive" if r.chance(0.5) else "bigger"
		"37": return "loop" if r.chance(0.7) else "bigger"
		"333": return "l333"
		"370": return "box370"
		"21": return "exit21"
	return "bigger"

# recherche d'un emplacement de salle furtive (regle 9) : le spot tire puis jusqu'a 16 autres,
# 4 orientations dont la porte donne sur du libre, salle de 9 m a 4 m de long
func _furtive_search(r: Rng, p0: Vector2, dir0: int, anchor: Vector2) -> Dictionary:
	var ras := raster_blocks(_data)
	var cands: Array = [p0]
	for i in 16:
		# pres de l'ancre de la cellule de Poisson (regle 8 : 80 m entre anomalies)
		var q := _find_spot(r, SAS_FOOT, SAS_FOOT + 0.2, 1.3, 20, anchor, 11.0, 2.7)
		if q.x >= 0.0:
			cands.append(q)
	for p: Vector2 in cands:
		for k in 4:
			var dk := (dir0 + k) % 4
			var fk := p - _dir_vec(dk) * (SAS_V + 1.6)
			if not _free(Rect2(fk.x - 0.9, fk.y - 0.9, 1.8, 1.8)):
				continue
			var vis := isovist(ras, p, dk)
			var Lf := 9.0
			while Lf >= 4.0:
				var Wf := clampf(Lf * 0.85, 3.4, 8.0)
				var ov := pocket_overlap(_data, p, dk, Rect2(-(SAS_U + SAS_T) - 0.25 - Lf, 1.1 - Wf * 0.5, Lf, Wf), vis)
				if ov <= FURTIVE_MAX:
					return {"p": p, "dir": dk, "L": Lf, "W": Wf, "ov": ov}
				Lf -= 0.5
	return {}

func _pocket_y() -> float:
	return POCKET_Y + POCKET_STEP * float(posmod(cx, 3) + 3 * posmod(cy, 3))

func _pockets(c: Dictionary, r: Rng) -> void:
	if laws.ceiling_height < 2.6 and not lvl in ["333", "370"]:
		return
	if not pocket_allowed(cx, cy):
		return
	var a := _anchor(cx, cy) - Vector2(cx * SPAN, cy * SPAN)
	var p := _find_spot(r, SAS_FOOT, SAS_FOOT + 0.2, 1.3, 40, a, 11.0, 2.7)
	if p.x < 0.0:
		p = _find_spot(r, SAS_FOOT, SAS_FOOT + 0.2, 1.3, 40, Vector2(-1, -1), 0.0, 2.7)
	if p.x < 0.0:
		return
	var typ := _pocket_type(r)
	var dir := r.range_i(0, 3)
	# la porte doit donner sur un espace libre (2 m devant)
	for k in 4:
		var fwd := _dir_vec((dir + k) % 4)
		var front := p - fwd * (SAS_V + 1.6)
		if _free(Rect2(front.x - 0.9, front.y - 0.9, 1.8, 1.8)):
			dir = (dir + k) % 4
			break
	var fur := {}
	if typ == "furtive":
		fur = _furtive_search(r, p, dir, a)
		if not fur.is_empty():
			p = fur["p"]
			dir = int(fur["dir"])
	_claim(p, SAS_FOOT, SAS_FOOT + 0.2, 0.9)
	var pk := {"type": typ, "id": "%d_%d_pk" % [cx, cy], "x": p.x, "z": p.y, "dir": dir, "py": _pocket_y()}
	match typ:
		"bigger", "exit21":
			# dilatation interieure 2x a 5x l'emprise apparente (regle 11)
			var f := r.range_f(2.0, 5.0)
			pk["factor"] = f
			pk["len"] = clampf(SAS_FOOT * f, 7.2, 18.0)
			pk["wid"] = clampf(SAS_FOOT * f * r.range_f(0.6, 1.0), 6.0, 15.0)
			pk["h"] = minf(laws.ceiling_height + (r.range_f(0.0, 2.5) if typ == "bigger" else 0.0), 8.0)
		"box370":
			pk["factor"] = 5.0
			pk["len"] = 15.0   # box de 3 m -> 15 m de profondeur (Level 370)
			pk["wid"] = 3.0
			pk["h"] = 3.0
		"loop", "red":
			pk["n"] = 5 if typ == "red" else r.range_i(3, 6)   # sortie apres N >= 3 passages (regle 9)
			pk["seg"] = r.range_f(6.0, 8.0)
			pk["step"] = r.range_f(3.0, 3.6)
			pk["periods"] = 6
		"l333":
			pk["len"] = 11.0; pk["wid"] = 9.0; pk["h"] = 3.0
		"furtive":
			# regle 9 : salle fermee reliee par le sas coude, a peine trop grande ; emplacement,
			# orientation et taille choisis (avant le _claim, voir plus haut) pour que
			# l'auto-chevauchement avec l'espace visible depuis la porte reste <= 55 % ;
			# sinon la poche redevient une anomalie franche
			var best := Vector4(0.0, 0.0, 1.0, -1.0)
			if not fur.is_empty():
				best = Vector4(float(fur["L"]), float(fur["W"]), float(fur["ov"]), float(fur["dir"]))
			if best.w < 0.0:
				typ = "bigger"
				pk["type"] = typ
				var f2 := r.range_f(2.0, 5.0)
				pk["factor"] = f2
				pk["len"] = clampf(SAS_FOOT * f2, 7.2, 18.0)
				pk["wid"] = clampf(SAS_FOOT * f2 * r.range_f(0.6, 1.0), 6.0, 15.0)
				pk["h"] = minf(laws.ceiling_height + r.range_f(0.0, 2.5), 8.0)
			else:
				pk["dir"] = int(best.w)
				pk["len"] = best.x; pk["wid"] = best.y; pk["overlap"] = best.z
				pk["h"] = laws.ceiling_height
				pk["factor"] = best.x * best.y / (SAS_FOOT * SAS_FOOT)
		"homothetic":
			# regle 17 : 5 a 8 travees, echelle de chaque travee = 0,88 x la precedente
			var ns := r.range_i(5, 8)
			pk["spans"] = ns
			pk["ratio"] = HOMOTHETIC_RATIO
			pk["l0"] = minf(3.6, 17.5 * (1.0 - HOMOTHETIC_RATIO) / (1.0 - pow(HOMOTHETIC_RATIO, ns)))
			pk["w0"] = 3.0
			pk["h0"] = clampf(laws.ceiling_height, 2.6, 3.2)
	if typ == "exit21":
		# couloirs sombres au-dela de la porte EXIT rouge : objets rares (rapport 4.3)
		var loot: Array = []
		for i in r.range_i(2, 4):
			loot.append(r.pick(["firesalt", "level_key", "bottled_lightning", "royal_rations", "liquid_pain", "ariadne_string", "deuclidator"]))
		pk["loot"] = loot
		c["signs"].append({"text": "EXIT", "col": "red", "x": p.x, "z": p.y, "dir": dir, "on_sas": true})
	c["pockets"].append(pk)

static func _dir_vec(d: int) -> Vector2:
	# direction "vers l'interieur" du sas (de la porte vers le fond) ; la porte est en -fwd
	match posmod(d, 4):
		0: return Vector2(0, 1)
		1: return Vector2(-1, 0)
		2: return Vector2(0, -1)
	return Vector2(1, 0)

# repere local -> monde-local (au chunk) : u (droite), v (interieur)
static func sas_to_local(p: Vector2, dir: int, u: float, v: float) -> Vector2:
	var f := _dir_vec(dir)
	var rgt := Vector2(-f.y, f.x)
	return p + rgt * u + f * v

static func local_to_sas(p: Vector2, dir: int, q: Vector2) -> Vector2:
	var f := _dir_vec(dir)
	var rgt := Vector2(-f.y, f.x)
	var d := q - p
	return Vector2(d.dot(rgt), d.dot(f))

# ================================================================== murs mobiles hors champ
# cloisons qui apparaissent / disparaissent quand personne ne regarde (L0, L4, L21, L188) ;
# jamais dans les zones verrouillees (arches stables, Manila : isGeometryLocked).
func _mutables(c: Dictionary, r: Rng) -> void:
	if not lvl in ["0", "4", "21", "188"]:
		return
	for _i in r.range_i(1, 2):
		var p := _find_spot(r, 6.0, 4.0, 0.6)
		if p.x < 0.0:
			return
		if _near_locked(p, 7.0):
			continue
		var along_x := r.chance(0.5)
		c["mutables"].append({"x": p.x, "z": p.y, "w": 3.2 if along_x else 0.14, "d": 0.14 if along_x else 3.2,
			"on": r.chance(0.5), "id": "%d_%d_mu%d" % [cx, cy, c["mutables"].size()]})
		_claim(p, 6.0, 4.0)

func _near_locked(p: Vector2, rad: float) -> bool:
	for b in _data.get("blocks", []):
		if str(b.get("kind", "")) in ["arch_wall", "manila_wall"] and Vector2(float(b["x"]), float(b["z"])).distance_to(p) < rad:
			return true
	return false

# ================================================================== dalles fragiles (chutes inter-niveaux)
func _fragile(c: Dictionary, r: Rng) -> void:
	var to := ""
	match lvl:
		"8": to = "9"          # effondrement du sol L8 -> L9
		"141": to = "272"      # pendant un blackout (le directeur verifie)
		"350": to = "61"       # apres 10 km de marche (le directeur verifie)
		"696": to = "696"      # sous-sols negatifs
	if to == "" or not r.chance(0.55):
		return
	for _i in r.range_i(1, 2):
		var p := _find_spot(r, 2.2, 2.2, 0.4)
		if p.x < 0.0:
			return
		c["fragile"].append({"x": p.x, "z": p.y, "s": 2.0, "to": to, "id": "%d_%d_fr%d" % [cx, cy, c["fragile"].size()]})
		_claim(p, 2.2, 2.2, 0.1)

# ================================================================== seuils canoniques (3.2)
func _thr(c: Dictionary, r: Rng, kind: String, to: String, label: String, w: float, d: float, extra: Dictionary = {}) -> bool:
	var p := _find_spot(r, w, d, 1.0)
	if p.x < 0.0:
		return false
	var e := {"kind": kind, "to": to, "label": label, "x": p.x, "z": p.y, "w": w, "d": d,
		"yaw": float(r.range_i(0, 3)) * PI * 0.5, "id": "%d_%d_th%d" % [cx, cy, c["thresholds"].size()]}
	e.merge(extra, true)
	c["thresholds"].append(e)
	_claim(p, w, d)
	return true

func _thresholds(c: Dictionary, r: Rng) -> void:
	match lvl:
		"11":
			# batiments specialises : centre commercial -> 33, aeroport -> 36, egout -> 34, lycee -> 52
			if r.chance(0.40):
				var k := posmod(cx * 7 + cy * 13, 4)
				var spec: Array = [["building", "33", "CENTRE COMMERCIAL"], ["building", "36", "AÉROPORT"],
					["grate", "34", "GRILLE D'ÉGOUT"], ["building", "52", "LYCÉE"]][k]
				_thr(c, r, str(spec[0]), str(spec[1]), str(spec[2]), 4.0 if spec[0] == "building" else 1.6, 2.0 if spec[0] == "building" else 1.6)
		"35":
			# vehicules : Ambulance -> 14, Humvee -> 49, Corbillard -> mort ; + voitures garees
			if r.chance(0.45):
				var v: Array = r.pick([["ambulance", "14", "AMBULANCE"], ["humvee", "49", "HUMVEE"], ["hearse", "death", "CORBILLARD"]])
				_thr(c, r, str(v[0]), str(v[1]), str(v[2]), 2.1, 5.2)
			for _i in r.range_i(2, 6):
				var p := _find_spot(r, 2.0, 4.6, 0.5)
				if p.x >= 0.0:
					c["props"].append({"kind": "car", "x": p.x, "z": p.y, "w": 1.85, "d": 4.4, "h": 1.45, "yaw": float(r.range_i(0, 1)) * PI, "col": true, "tint": r.range_i(0, 5)})
					_claim(p, 2.0, 4.6, 0.2)
		"36":
			# portes d'embarquement par compagnie (archive) : American -> 4, Delta -> 0, Spirit -> 34,
			# Southwest -> 42, United -> mort
			if r.chance(0.6):
				var g: Array = r.pick([["AMERICAN", "4"], ["DELTA", "0"], ["SPIRIT", "34"], ["SOUTHWEST", "42"], ["UNITED", "death"]])
				_thr(c, r, "gate", str(g[1]), "PORTE %s  —  %s" % [str(r.range_i(1, 48)), str(g[0])], 3.2, 1.2)
		"54":
			if r.chance(0.16):
				_thr(c, r, "train", "61", "TRAIN ENCASTRÉ", 3.0, 9.0)
		"3":
			if r.chance(0.14):
				_thr(c, r, "car_sit", "69", "VOITURE (S'ASSEOIR)", 2.1, 4.6)
		"34":
			if r.chance(0.16):
				_thr(c, r, "brick_wall", "35", "MUR DE BRIQUES FRAGILE", 2.4, 0.5)
			if r.chance(0.05):
				_thr(c, r, "sewer_window", "99", "FENÊTRE", 1.4, 0.4)
			if r.chance(0.10):
				_thr(c, r, "ladder", "exit", "ÉCHELLE VERS UNE TRAPPE", 0.9, 0.9)
		"5", "13":
			# ascenseur retro a 382 boutons (1-12 : meme niveau ; 13+ : mort / disparition)
			if r.chance(0.30):
				_thr(c, r, "elevator", "elev382", "ASCENSEUR (382 BOUTONS)", 2.2, 1.0)
			# porte au plafond vers la foret (L63)
			if lvl == "5" and r.chance(0.12):
				_thr(c, r, "ceiling_door", "63", "PORTE AU PLAFOND", 1.2, 1.2)
		"21":
			# portes du Hub (regle 22) : sens unique, ouvertes par une Cle de niveau consommee,
			# disparaissent apres la traversee (despawnOnExit)
			if r.chance(0.35):
				var dest: String = r.pick(HUB_DESTS)
				_thr(c, r, "hub_door", dest, "PORTE N°%d  —  NIVEAU %s" % [r.range_i(100, 999), dest], 1.4, 0.4)
		"22-id":
			# Fashion Store : portants de vetements (concentres vers le centre du magasin),
			# cabines d'essayage ; la vitre d'une cabine mene au 18-ID
			for _i in r.range_i(14, 24):
				var rp := _find_spot(r, 1.6, 0.7, 0.6)
				if rp.x >= 0.0:
					c["props"].append({"kind": "rack22", "x": rp.x, "z": rp.y, "w": 1.5, "d": 0.6, "h": 1.6,
						"yaw": float(r.range_i(0, 1)) * PI * 0.5, "col": true, "tint": r.range_i(0, 7)})
					_claim(rp, 1.6, 0.7, 0.2)
			if r.chance(0.35):
				_thr(c, r, "sewer_window", "18-id", "VITRE DE LA CABINE D'ESSAYAGE", 1.4, 0.4)
		"188":
			# fenetre d'arrivee : disparait 120-180 s apres l'entree (regle 22)
			if cx == 0 and cy == 0:
				c["thresholds"].append({"kind": "window_back", "to": "back", "label": "FENÊTRE (RETOUR)",
					"x": 17.5, "z": 9.0, "w": 1.6, "d": 0.3, "yaw": 0.0, "id": "0_0_win188"})
		"0":
			# Voidstone (Object 50) : roche de fond derriere les murs de la Manila Room -> L287
			if bool(_data.get("manila", false)):
				for it in _data.get("items", []):
					if str(it["id"]).contains("manila"):
						c["thresholds"].append({"kind": "voidstone", "to": "287", "label": "ROCHE DE FOND (VOIDSTONE)",
							"x": float(it["x"]) + 4.0, "z": float(it["z"]) - 1.1, "w": 0.7, "d": 0.3, "yaw": 0.0, "id": "%d_%d_void" % [cx, cy]})
						break
	# lits / coins sombres pour s'endormir (L350 -> 133, L114 -> 9)
	if lvl in ["350", "114"] and r.chance(0.25):
		_thr(c, r, "sleep", "133" if lvl == "350" else "9", "S'ALLONGER DANS LE NOIR", 1.0, 2.0)
	_noclip_triggers(c, r)

# ================================================================== no-clip par objets (3.1)
# Stable : un objet + une action d'un niveau A vers un niveau B (affiche de recrutement L11 -> 49,
# ordinateur L350 -> 4). Instable par convergence : flaque -> 66, porte marine -> phare du 7.7 (faible
# probabilite). Dechirures warp (L13 <-> L21, sifflement aigu). L37 : trouver le bon etat d'esprit.
# Un niveau cible absent du graphe retombe sur un niveau improbable (CanonDirector._target_level).
func _noclip_triggers(c: Dictionary, r: Rng) -> void:
	match lvl:
		"11":
			if r.chance(0.12):
				_thr(c, r, "poster", "49", "AFFICHE DE RECRUTEMENT MILITAIRE", 0.9, 0.12)
		"350":
			if r.chance(0.18):
				_thr(c, r, "computer", "4", "ORDINATEUR ALLUMÉ", 1.2, 0.8)
		"13", "21":
			if r.chance(0.10):
				var ok := _thr(c, r, "warp_tear", "21" if lvl == "13" else "13", "DÉCHIRURE (SIFFLEMENT AIGU)", 0.5, 0.5)
				if ok:
					var t: Dictionary = c["thresholds"][c["thresholds"].size() - 1]
					c["emitters"].append({"snd": "canon_warp_whistle.wav", "x": t["x"], "y": 1.6, "z": t["z"], "db": -11.0, "maxd": 14.0, "loop": true})
		"37":
			if r.chance(0.25):
				_thr(c, r, "headspace", "exit", "BORD DU BASSIN, CALME ABSOLU", 1.6, 1.6)
	# flaque d'unstable no-clip (convergence vers le Level 66), niveaux humides
	if lvl in ["1", "2", "3", "8", "34", "141"] and r.chance(0.05):
		_thr(c, r, "puddle_noclip", "66", "FLAQUE ANORMALEMENT PROFONDE", 1.4, 1.4)
	# porte a thematique marine : faible chance d'atteindre le phare du Level 7.7, sinon cul-de-sac
	if lvl in ["5", "37", "11", "4"] and r.chance(0.03):
		_thr(c, r, "marine_door", "7-7" if r.chance(0.25) else "same", "PORTE À HUBLOT", 1.2, 0.3)
	# Wi-Fi stable 3-4 barres : ressource rare des zones a haut risque (L3, couloirs du L21)
	if lvl in ["3", "21"] and r.chance(0.08):
		var p := _find_spot(r, 0.8, 0.8, 0.5)
		if p.x >= 0.0:
			c["wifi"].append({"x": p.x, "z": p.y, "bars": r.range_i(3, 4), "id": "%d_%d_wifi" % [cx, cy]})
			_claim(p, 0.8, 0.8)

# ================================================================== avant-postes humains (4.3 / regle 26)
func outpost_spec(ccx: int, ccy: int) -> Array:
	if lvl in NO_OUTPOST or not OUTPOSTS.has(lvl):
		return []
	var cc := Vector2(ccx * SPAN + 24.0, ccy * SPAN + 24.0)
	var dsp := cc.distance_to(Vector2(17.5, 13.5))
	for spec in OUTPOSTS[lvl]:
		var mode := str(spec[2])
		match mode:
			"entry":
				# goulot d'entree : <= 150 m du point d'arrivee, un seul chunk fixe
				if ccx == 1 and ccy == 0 and dsp <= 150.0:
					return spec
			"gild":
				if _sector_name(cc) == "gild" and _hf(ccx, ccy, 61) < 0.10:
					return spec
			"rare":
				# regle 26 : ancre a <= 150 m du noeud d'entree (hors chunk d'arrivee)
				if dsp > 60.0 and dsp <= OUTPOST_ANCHOR_M and _hf(ccx, ccy, 62) < 0.12:
					return spec
			"radial":
				# densite pleine jusqu'a 500 m du centre, puis decroissance radiale (modele Level 11)
				var p := 0.45 * exp(-maxf(0.0, dsp - OUTPOST_RADIAL_M) / 300.0)
				if _hf(ccx, ccy, 63) < p:
					return [str(spec[0]) if _hf(ccx, ccy, 64) < 0.5 else str(OUTPOSTS[lvl][int(_hf(ccx, ccy, 65) * 3.0) % 3][0]), spec[1], mode]
	return []

func _outposts(c: Dictionary, r: Rng) -> void:
	var spec := outpost_spec(cx, cy)
	if spec.is_empty():
		return
	var p := _find_spot(r, 9.0, 7.0, 0.8, 80)
	if p.x < 0.0:
		p = _find_spot(r, 9.0, 7.0, 0.2, 120)
	if p.x < 0.0 and str(spec[2]) == "entry":
		# goulot d'entree garanti : on degage la place (rayonnages / meubles retires)
		for cand in [Vector2(24, 24), Vector2(14, 24), Vector2(34, 24), Vector2(24, 14), Vector2(24, 34), Vector2(14, 14), Vector2(34, 34)]:
			var rc0 := Rect2(cand.x - 5.5, cand.y - 4.5, 11.0, 9.0)
			var bad := cx == 0 and cy == 0 and rc0.intersects(Rect2(11.5, 7.5, 12.0, 12.0))
			for key2 in ["holes", "basins"]:
				for h in _data.get(key2, []):
					if Rect2(float(h["x"]), float(h["z"]), float(h["w"]), float(h["d"])).grow(0.6).intersects(rc0):
						bad = true
			for s in _data.get("stairs", []) + _data.get("slides", []) + _data.get("portals", []):
				if rc0.grow(3.0).has_point(Vector2(float(s["x"]), float(s["z"]))):
					bad = true
			if not bad:
				p = cand
				break
	if p.x < 0.0:
		return
	if str(spec[2]) == "entry":
		var clear := Rect2(p.x - 5.5, p.y - 4.5, 11.0, 9.0)
		for key in ["blocks", "furniture", "items"]:
			var keep: Array = []
			for e in _data.get(key, []):
				var w := float(e.get("w", 1.0)); var d := float(e.get("d", 1.0))
				if not Rect2(float(e["x"]) - w * 0.5, float(e["z"]) - d * 0.5, w, d).intersects(clear):
					keep.append(e)
			_data[key] = keep
	c["outposts"].append({"name": str(spec[0]), "org": str(spec[1]), "x": p.x, "z": p.y, "yaw": float(r.range_i(0, 3)) * PI * 0.5})
	_claim(p, 9.0, 7.0)
	# ressources stockees (eau d'amande, rations)
	for i in 4:
		var q := p + Vector2(r.range_f(-3.5, 3.5), r.range_f(-2.5, 2.5))
		_data["items"].append({"id": "%d_%d_op%d" % [cx, cy, i], "x": q.x, "z": q.y, "kind": "almond_water" if i < 3 else "royal_rations"})

# ================================================================== secteurs du Level 1 (Aquila / Gild ...)
func _sector_name(wc: Vector2) -> String:
	if lvl != "1":
		return ""
	var pg := BkrPlanGen.new()
	pg._seed = Seeds.level_seed(useed, lvl)
	var s := pg.sector_at(wc.x, wc.y)
	var h := _hf(s.x, s.y, 71)
	if h < 0.42: return "aquila"
	if h < 0.72: return "gild"
	if h < 0.82: return "gothic"
	if h < 0.90: return "garden"
	if h < 0.95: return "ouroboros"
	return "fabled"

# ================================================================== sons fantomes (Phenomenon 27)
func _emitters(c: Dictionary, r: Rng) -> void:
	var blocks: Array = _data.get("blocks", [])
	match lvl:
		"5", "13":
			# conversations de fete derriere les cloisons
			if r.chance(0.5) and not blocks.is_empty():
				var b: Dictionary = blocks[r.range_i(0, blocks.size() - 1)]
				c["emitters"].append({"snd": "canon_party_wall.wav", "x": float(b["x"]), "y": 1.4, "z": float(b["z"]), "db": -9.0, "maxd": 18.0, "loop": true})
		"141":
			if r.chance(0.4):
				var p := Vector2(r.range_f(4, 44), r.range_f(4, 44))
				c["emitters"].append({"snd": "canon_propane_hiss.wav", "x": p.x, "y": 2.0, "z": p.y, "db": -12.0, "maxd": 14.0, "loop": true})
		"54":
			if posmod(cx + cy * 3, 3) == 0:
				c["emitters"].append({"snd": "canon_ocean_rumble.wav", "x": 24.0, "y": 2.5, "z": 24.0, "db": -8.0, "maxd": 30.0, "loop": true, "orb": true})
		"21":
			if r.chance(0.25):
				var p2 := Vector2(r.range_f(4, 44), r.range_f(4, 44))
				c["emitters"].append({"snd": "canon_warp_whistle.wav", "x": p2.x, "y": 1.6, "z": p2.y, "db": -14.0, "maxd": 16.0, "loop": true})
		"0":
			if bool(_data.get("manila", false)):
				for it in _data.get("items", []):
					if str(it["id"]).contains("manila"):
						c["emitters"].append({"snd": "canon_music_far.wav", "x": float(it["x"]) + 2.5, "y": 1.6, "z": float(it["z"]) + 2.0, "db": -15.0, "maxd": 16.0, "loop": true})
						break
			if r.chance(0.04):
				var p3 := Vector2(r.range_f(4, 44), r.range_f(4, 44))
				c["emitters"].append({"snd": "canon_speaker.wav", "x": p3.x, "y": 2.6, "z": p3.y, "db": -10.0, "maxd": 26.0, "loop": false})
	if lvl == "13" and r.chance(0.25):
		c["emitters"].append({"snd": "canon_warp_whistle.wav", "x": r.range_f(4, 44), "y": 1.6, "z": r.range_f(4, 44), "db": -14.0, "maxd": 16.0, "loop": true})

# ================================================================== niveaux remarquables (7)
func _level_specials(data: Dictionary, c: Dictionary, r: Rng) -> void:
	var wc := Vector2(cx * SPAN + 24.0, cy * SPAN + 24.0)
	match lvl:
		"1":
			var sec := _sector_name(wc)
			c["sector"] = sec
			# repere visuel colore tous les ~25 m (navigation par landmarks, regle 6.2)
			var col: int = {"aquila": 0, "gild": 1, "gothic": 2, "garden": 3, "ouroboros": 4, "fabled": 5}.get(sec, 0)
			var letter: String = ["A", "G", "H", "J", "O", "F"][col]
			for i in 4:
				var p := _find_spot(r, 1.0, 1.0, 0.5, 14, Vector2(12.0 + 24.0 * (i % 2), 12.0 + 24.0 * (i / 2)), 7.0)
				if p.x >= 0.0:
					c["props"].append({"kind": "landmark", "x": p.x, "z": p.y, "w": 0.5, "d": 0.5, "h": 2.4, "yaw": 0.0, "col": true, "tint": col,
						"text": "%s-%d" % [letter, posmod(cx * 5 + cy * 11 + i, 60) + 1]})
					_claim(p, 1.0, 1.0)
			if sec == "aquila":
				# flaques non potables + fuites
				for _i in r.range_i(2, 4):
					data["damp"].append([r.range_f(3, 45), r.range_f(3, 45), r.range_f(1.2, 2.6)])
			elif sec == "gild":
				# caisses empilees colorees
				for _i in r.range_i(3, 7):
					var q := _find_spot(r, 1.4, 1.4, 0.3)
					if q.x >= 0.0:
						c["props"].append({"kind": "crate_stack", "x": q.x, "z": q.y, "w": 1.2, "d": 1.2, "h": r.range_f(1.0, 2.6), "yaw": r.range_f(0, 0.5), "col": true, "tint": r.range_i(0, 3)})
						_claim(q, 1.4, 1.4, 0.1)
		"4":
			# bureaux vides aux fenetres occultees
			for _i in r.range_i(1, 3):
				var p4 := _find_spot(r, 2.0, 0.4, 0.5)
				if p4.x >= 0.0:
					c["props"].append({"kind": "blind_window", "x": p4.x, "z": p4.y, "w": 1.8, "d": 0.12, "h": 1.3, "y0": 0.95, "yaw": 0.0, "col": true})
					_claim(p4, 2.0, 0.4)
		"94":
			# collines de murs isoles meubles, sans plafond ; chateau flottant
			for _i in r.range_i(1, 3):
				var p5 := _find_spot(r, 5.0, 3.0, 1.0)
				if p5.x >= 0.0:
					c["props"].append({"kind": "lone_wall", "x": p5.x, "z": p5.y, "w": 4.2, "d": 0.2, "h": 2.7, "yaw": r.range_f(0, PI), "col": true})
					data["furniture"].append({"kind": r.pick(["sofa_lamp", "desk_crt", "shelf_rack"]), "x": p5.x, "y": 0.0, "z": p5.y + 1.0, "yaw": 2})
					_claim(p5, 5.0, 3.0)
			if posmod(cx, 6) == 0 and posmod(cy, 6) == 0:
				c["props"].append({"kind": "castle", "x": 24.0, "z": 24.0, "w": 26.0, "d": 22.0, "h": 18.0, "y0": 70.0, "yaw": 0.0, "col": false})
		"310":
			# Anapoda : une seconde ville en ruine, renversee, face a la premiere
			for _i in r.range_i(2, 4):
				var hx := r.range_f(4, 44); var hz := r.range_f(4, 44)
				var hh := r.range_f(25, 70)
				c["props"].append({"kind": "inv_tower", "x": hx, "z": hz, "w": r.range_f(8, 16), "d": r.range_f(8, 16), "h": hh, "y0": 190.0 - hh, "yaw": 0.0, "col": false})
		"990":
			# ruelles qui debouchent a plusieurs km : zone de teleportation
			if r.chance(0.18):
				var p6 := _find_spot(r, 2.5, 2.5, 0.6)
				if p6.x >= 0.0:
					c["thresholds"].append({"kind": "alley_warp", "to": "self", "label": "", "x": p6.x, "z": p6.y, "w": 2.5, "d": 2.5, "yaw": 0.0,
						"id": "%d_%d_aw" % [cx, cy], "jump": Vector2(r.range_f(-1, 1), r.range_f(-1, 1)).normalized() * r.range_f(2000.0, 5000.0)})
		"38":
			# Fold Point : degradation D = clamp(d / 1500) (regle 4) — fissures, objets encastres
			var D := clampf(wc.length() / 1500.0, 0.0, 1.0)
			c["degrade"] = D
			for f in data.get("furniture", []):
				if r.chance(D * 0.6):
					f["sink"] = r.range_f(0.15, 0.45)
			for _i in int(D * 6.0):
				var p7 := _find_spot(r, 1.5, 1.5, 0.3)
				if p7.x >= 0.0:
					c["props"].append({"kind": "embedded", "x": p7.x, "z": p7.y, "w": r.range_f(0.6, 1.6), "d": r.range_f(0.6, 1.6), "h": r.range_f(0.4, 1.5), "y0": -0.4, "yaw": r.range_f(0, 1.2), "col": true, "tint": r.range_i(0, 5)})
		"33-id":
			_melancholic(data, c, r)
		"17-id":
			_balihud(c, r)
		"15-id":
			_tv_maze(c, r)
		"7-7":
			# la lanterne du phare (destination de la porte a hublot) : une seule, pres de l'arrivee
			if cx == 0 and cy == 0:
				var pl := _find_spot(r, 2.4, 2.4, 0.6, 40, Vector2(24.0, 24.0), 14.0)
				if pl.x < 0.0:
					pl = _find_spot(r, 1.5, 1.5, 0.1, 400)
				if pl.x >= 0.0:
					c["props"].append({"kind": "lighthouse_lens", "x": pl.x, "z": pl.y, "w": 1.2, "d": 1.2, "h": 2.2, "yaw": 0.0, "col": true})
					c["clights"].append({"x": pl.x, "y": 1.9, "z": pl.y, "col": "lighthouse", "e": 3.2, "r": 16.0})
					_claim(pl, 1.5, 1.5)
		"6":
			c["flashlight_mult"] = 0.12   # obscurite qui neutralise meme les lampes torches
		"3":
			# generateurs lumineux, boitiers de disjoncteurs ; flaques electrifiees
			for _i in r.range_i(0, 2):
				var p8 := _find_spot(r, 1.6, 1.0, 0.4)
				if p8.x >= 0.0:
					c["props"].append({"kind": "generator", "x": p8.x, "z": p8.y, "w": 1.4, "d": 0.9, "h": 1.2, "yaw": 0.0, "col": true})
					c["clights"].append({"x": p8.x, "y": 1.5, "z": p8.y, "col": "orange", "e": 1.4, "r": 7.0})
					_claim(p8, 1.6, 1.0)
			if r.chance(0.35) and not data.get("damp", []).is_empty():
				var dmp: Array = data["damp"][0]
				c["hazards"] = [{"kind": "electric", "x": float(dmp[0]), "z": float(dmp[1]), "r": float(dmp[2])}]

# ================================================================== Level 33-ID « Melancholic Steps »
# La cage d'escalier infinie (grammaire stairwell) enrichie de micro-anomalies modulaires :
#  - Void Gaps : une marche intacte vue par-dessous, gouffre vue d'en haut (on chute d'une volee) ;
#  - Glass Ascent : une volee de verre au-dessus du vide central (vertige paranoiaque) ;
#  - Verdant Steps : volee moussue qu'on ne gravit qu'avec une joie authentique (-> sortie) ;
#  - The Bar : rare refuge excave dans le beton (Very rare, rapport 2.3).
func _flight_box(f: Dictionary) -> Dictionary:
	var dir := Vector2(float(f["dx"]), float(f["dz"]))
	var a := Vector2(float(f["x"]), float(f["z"]))
	var b := a + dir * float(f["run"])
	var hw := float(f["w"]) * 0.5
	var along_x := absf(dir.x) > 0.5
	return {"x0": minf(a.x, b.x) - (0.0 if along_x else hw), "x1": maxf(a.x, b.x) + (0.0 if along_x else hw),
		"z0": minf(a.y, b.y) - (hw if along_x else 0.0), "z1": maxf(a.y, b.y) + (hw if along_x else 0.0),
		"y0": float(f["y"]), "y1": float(f["y"]) + float(f["rise"])}

# Level 17-ID « Balihud Hotel » (wiki, lemme, CC BY-SA 3.0) : hotel balinais moderne sans fin ;
# statues qu'il ne faut pas fixer, zones deformees balisees, Wi-Fi partout, sorties : ruelle de la
# reception (-> 16-ID), televiseur des chambres (faible chance -> 15-ID), bain de plus d'une heure
# (-> l'ocean), image de riziere du couloir (-> 14-ID). Aucune entite, aucun ravitaillement.
func _balihud(c: Dictionary, r: Rng) -> void:
	c["distort"] = []
	c["statues"] = []
	c["baths"] = []
	# les chambres d'hotel sont petites : on cherche longtemps, puis on reduit l'empreinte
	if cx == 0 and cy == 0:
		# la reception est toujours la : la ruelle vers 16-ID ne doit jamais manquer
		var pg := Vector2(-1, -1)
		for sz: Vector2 in [Vector2(2.4, 0.6), Vector2(1.6, 0.5), Vector2(1.2, 0.4)]:
			pg = _find_spot(r, sz.x, sz.y, 0.4, 400)
			if pg.x >= 0.0:
				c["thresholds"].append({"kind": "gate", "to": "16-id", "label": "RUELLE DE LA RÉCEPTION", "x": pg.x, "z": pg.y,
					"w": sz.x, "d": sz.y, "yaw": float(r.range_i(0, 3)) * PI * 0.5, "id": "%d_%d_th%d" % [cx, cy, c["thresholds"].size()]})
				_claim(pg, sz.x, sz.y)
				break
		if pg.x < 0.0:
			# dernier recours : au point d'arrivee (centre du chunk de spawn, toujours libre)
			c["thresholds"].append({"kind": "gate", "to": "16-id", "label": "RUELLE DE LA RÉCEPTION", "x": SPAN * 0.5 + 2.0, "z": SPAN * 0.5,
				"w": 1.2, "d": 0.4, "yaw": 0.0, "id": "%d_%d_th%d" % [cx, cy, c["thresholds"].size()]})
	if r.chance(0.75):
		var pt := _find_spot(r, 1.2, 0.7, 0.5, 120)
		if pt.x >= 0.0:
			c["thresholds"].append({"kind": "tv17", "to": "15-id", "label": "TÉLÉVISEUR DE LA CHAMBRE", "x": pt.x, "z": pt.y, "w": 1.2, "d": 0.7,
				"yaw": float(r.range_i(0, 3)) * PI * 0.5, "id": "%d_%d_th%d" % [cx, cy, c["thresholds"].size()]})
			_claim(pt, 1.2, 0.7)
	if r.chance(0.4):
		var pr := _find_spot(r, 1.0, 0.3, 0.4, 120)
		if pr.x >= 0.0:
			c["thresholds"].append({"kind": "ricefield", "to": "14-id", "label": "IMAGE DE RIZIÈRE", "x": pr.x, "z": pr.y, "w": 1.0, "d": 0.3,
				"yaw": float(r.range_i(0, 3)) * PI * 0.5, "id": "%d_%d_th%d" % [cx, cy, c["thresholds"].size()]})
			_claim(pr, 1.0, 0.3)
	if r.chance(0.3):
		var pb := _find_spot(r, 2.3, 1.6, 0.35, 160)
		if pb.x >= 0.0:
			c["props"].append({"kind": "bath17", "x": pb.x, "z": pb.y, "w": 2.1, "d": 1.4, "h": 0.55, "col": false})
			c["baths"].append({"x": pb.x, "z": pb.y, "w": 2.1, "d": 1.4})
			c["clights"].append({"x": pb.x, "y": 2.1, "z": pb.y, "col": "amber", "e": 1.5, "r": 6.0})
			_claim(pb, 2.3, 1.6)
	# statues et ornements balinais (gardiens de pierre, parfois difformes)
	for k in r.range_i(2, 4):
		# marge large : jamais dans un couloir de chambres (la statue le boucherait), seulement
		# dans les halls, salons et chambres ; un projecteur au sol l'eclaire par en dessous
		var ps := _find_spot(r, 0.9, 0.9, 0.95, 80)
		if ps.x >= 0.0:
			var swollen := r.chance(0.3)
			c["props"].append({"kind": "statue17", "x": ps.x, "z": ps.y, "w": 0.8, "d": 0.8, "h": 1.9, "yaw": float(r.range_i(0, 3)) * PI * 0.5,
				"swollen": swollen, "col": true})
			c["statues"].append({"x": ps.x, "z": ps.y})
			c["clights"].append({"x": ps.x + 0.55, "y": 0.25, "z": ps.y + 0.55, "col": "amber", "e": 0.9, "r": 4.0})
			_claim(ps, 0.9, 0.9)
	# zone deformee : barrieres et panneaux d'avertissement ; elle change de place d'un etage a l'autre
	if r.chance(0.45):
		for zs: float in [4.0, 3.0, 2.4]:
			var pd := _find_spot(r, zs, zs, 0.3, 160)
			if pd.x >= 0.0:
				c["distort"].append({"x": pd.x, "z": pd.y, "w": zs - 0.6, "d": zs - 0.6})
				c["props"].append({"kind": "barrier17", "x": pd.x, "z": pd.y, "w": zs - 0.2, "d": zs - 0.2, "h": 1.0, "col": false})
				_claim(pd, zs, zs)
				break
	# Wi-Fi tres rapide dans toutes les chambres
	var pw := _find_spot(r, 0.5, 0.5, 0.2, 120)
	if pw.x < 0.0:
		pw = Vector2(SPAN * 0.5, SPAN * 0.5)
	c["wifi"].append({"x": pw.x, "z": pw.y, "bars": 4, "id": "%d_%d_wifi17" % [cx, cy]})

# Level 14-ID « Land of Earth » (wiki, CC BY-SA 3.0) : rizieres en terrasses a perte de vue ; la nuit,
# une brume couvre tout et l'Epouvantail s'eveille : il attaque quand on le regarde. Camps de
# survivants Garga (eau d'amande) et Nirwana ; un puits ramene au 10-ID, le banian pres du camp
# abandonne du culte Mautilus mene au 3-ID.
func _land_of_earth(data: Dictionary, c: Dictionary, r: Rng) -> void:
	c["scarecrows"] = []
	var paddies: Array = []
	for bz in data.get("basins", []):
		if bool(bz.get("paddy", false)):
			paddies.append(bz)
			c["props"].append({"kind": "rice", "x": float(bz["x"]), "z": float(bz["z"]), "w": float(bz["w"]), "d": float(bz["d"]),
				"h": float(bz["depth"]), "col": false})
	# l'Epouvantail : plante au milieu d'une casiere, immobile le jour
	if not paddies.is_empty() and (r.chance(0.45) or (cx == 0 and cy == 1)):
		var bz: Dictionary = paddies[r.range_i(0, paddies.size() - 1)]
		var sp := Vector2(float(bz["x"]) + float(bz["w"]) * 0.5, float(bz["z"]) + float(bz["d"]) * 0.5)
		c["props"].append({"kind": "scarecrow14", "x": sp.x, "z": sp.y, "w": 1.6, "d": 0.4, "h": 2.4, "y0": -float(bz["depth"]),
			"yaw": r.range_f(0.0, TAU), "col": true})
		c["scarecrows"].append({"x": sp.x, "z": sp.y})
	# camps de survivants
	if (cx == 1 and cy == 0) or (cx == -3 and cy == 2):
		var garga := cx == 1
		var oname := "BASE DE SURVIVANTS GARGA" if garga else "BASE DE SURVIVANTS NIRWANA"
		c["outposts"].append({"name": oname, "org": "Garga" if garga else "Nirwana", "x": 24.0, "z": 24.0, "yaw": 0.0})
		_claim(Vector2(24.0, 24.0), 14.0, 14.0)
		for i in 5:
			var q := Vector2(24.0 + r.range_f(-4.0, 4.0), 24.0 + r.range_f(-3.0, 3.0))
			data["items"].append({"id": "%d_%d_camp%d" % [cx, cy, i], "x": q.x, "z": q.y, "kind": "almond_water" if i < 4 else "royal_rations"})
		c["clights"].append({"x": 24.0, "y": 2.6, "z": 24.0, "col": "orange", "e": 2.4, "r": 16.0})
	# le puits (-> 10-ID) : a environ 1 km de Garga, et quelques autres
	if (cx == 2 and cy == -1) or _hf(cx, cy, 1410) < 0.05:
		_thr(c, r, "well14", "10-id", "VIEUX PUITS", 1.8, 1.8)
	# le banian geant (-> 3-ID) pres du camp abandonne des Mautilus
	if (cx == -2 and cy == -2) or _hf(cx, cy, 1411) < 0.04:
		if _thr(c, r, "banyan", "3-id", "BANIAN GÉANT", 3.2, 3.2):
			var bt: Dictionary = c["thresholds"].back()
			c["props"].append({"kind": "mautilus_camp", "x": clampf(float(bt["x"]) + 4.5, 2.0, SPAN - 2.0), "z": float(bt["z"]), "w": 3.0, "d": 3.0, "h": 1.8, "col": false})
	# rares bouteilles d'eau d'amande sur les diguettes
	if r.chance(0.2):
		var pa := _find_spot(r, 0.5, 0.5, 0.1, 60)
		if pa.x >= 0.0:
			data["items"].append({"id": "%d_%d_aw14" % [cx, cy], "x": pa.x, "z": pa.y, "kind": "almond_water"})

# Level 15-ID « Tayangan Nirwaras » (wiki indonesien, CC BY-SA 3.0) : boutique de televiseurs des
# annees 80-90 ; une caisse au depart, puis un dedale de rayonnages charges de vieux postes (1930-1990).
# Bien eclaire pres de l'entree, de plus en plus sombre ; seuls quelques postes s'allument sans
# courant. Plus loin, les postes fusionnent en grottes et en gouffres, certains flottent. Regarder
# trop longtemps les informations donne envie de ne plus repartir. Le seul moyen de sortir : plonger
# dans un ecran qui montre un autre niveau. Au fond rode le Kepala Tabung (« Tete de Tube »).
const TV15_DEST := ["0", "1", "2", "4", "5", "6", "9", "11", "37", "188", "14-id", "16-id", "3-id"]
func _tv_maze(c: Dictionary, r: Rng) -> void:
	c["tvnews"] = []
	c["tubeheads"] = []
	var depth := maxi(absi(cx), absi(cy))
	var deep := depth >= 4
	if cx == 0 and cy == 0:
		# la caisse : une vraie piece degagee autour de l'arrivee (le dedale commence a ses bords),
		# comptoir, bibelots, vitrines qui ne montrent qu'une lumiere blanche
		var room := Rect2(11.0, 6.5, 13.0, 13.0)
		var keep: Array = []
		for b in _data.get("blocks", []):
			var bw := float(b["w"]); var bd := float(b["d"])
			if not Rect2(float(b["x"]) - bw * 0.5, float(b["z"]) - bd * 0.5, bw, bd).intersects(room):
				keep.append(b)
		_data["blocks"] = keep
		var keep_d: Array = []
		for dm in _data.get("doors_m", []):
			if not room.grow(0.5).has_point(Vector2(float(dm.get("x", -99.0)), float(dm.get("z", -99.0)))):
				keep_d.append(dm)
		_data["doors_m"] = keep_d
		_occ.append(room)
		c["props"].append({"kind": "counter15", "x": 17.5, "z": 8.6, "w": 3.0, "d": 0.8, "h": 1.0, "col": true})
		c["clights"].append({"x": 17.5, "y": 2.6, "z": 11.0, "col": "amber", "e": 2.6, "r": 14.0})
		c["clights"].append({"x": 14.0, "y": 2.6, "z": 16.0, "col": "amber", "e": 1.8, "r": 10.0})
		# coin des vieux postes de la boutique
		for k in 4:
			c["props"].append({"kind": "tvstack", "x": 12.2, "z": 9.0 + k * 1.1, "w": 0.9, "d": 0.55, "h": 1.0, "n": 2 + k % 2,
				"yaw": PI * 0.5, "on": k == 1, "news": k == 1, "warp": false, "seed": 1500 + k, "col": true})
		c["tvnews"].append({"x": 12.2, "z": 10.1})
	# l'ecran qui montre un autre niveau : seule sortie
	var n_ex := 1 if r.chance(0.55) else 0
	if cx == 0 and cy == 0:
		n_ex = 1
	for k in n_ex:
		var dest: String = TV15_DEST[r.range_i(0, TV15_DEST.size() - 1)]
		var pe := _find_spot(r, 1.0, 0.7, 0.3, 200)
		if pe.x >= 0.0:
			c["thresholds"].append({"kind": "tv15", "to": dest, "label": "L'ÉCRAN MONTRE : LEVEL %s" % dest.to_upper(), "x": pe.x, "z": pe.y,
				"w": 1.0, "d": 0.7, "yaw": float(r.range_i(0, 3)) * PI * 0.5, "id": "%d_%d_th%d" % [cx, cy, c["thresholds"].size()]})
			_claim(pe, 1.0, 0.7)
	# Kepala Tabung : seulement dans les profondeurs
	if depth >= 3 and _hf(cx, cy, 1501) < 0.18:
		var pt := _find_spot(r, 1.4, 1.4, 0.2, 200)
		if pt.x >= 0.0:
			c["props"].append({"kind": "tubehead", "x": pt.x, "z": pt.y, "w": 1.4, "d": 1.4, "h": 3.6, "yaw": r.range_f(0.0, TAU), "col": true})
			c["tubeheads"].append({"x": pt.x, "z": pt.y})
			_claim(pt, 1.6, 1.6)
	var n_st := r.range_i(10, 18) if not deep else r.range_i(18, 28)
	for k in n_st:
		# marge 0,5 m : une pile ne bouche jamais un couloir du dedale (on resterait enferme)
		var ps := _find_spot(r, 1.0, 0.6, 0.5, 60)
		if ps.x < 0.0:
			continue
		var stack := r.range_i(1, 4) if not deep else r.range_i(3, 7)
		var on := r.chance(0.18 if not deep else 0.08)
		var news := on and r.chance(0.6)
		var pr := {"kind": "tvstack", "x": ps.x, "z": ps.y, "w": 0.9, "d": 0.55, "h": float(stack) * 0.5, "n": stack,
			"yaw": float(r.range_i(0, 3)) * PI * 0.5, "on": on, "news": news, "warp": deep, "seed": r.range_i(0, 99999), "col": true}
		if deep and r.chance(0.25):
			# poste qui flotte, gravite rompue
			pr["y0"] = r.range_f(1.2, 2.6); pr["col"] = false; pr["n"] = 1
		c["props"].append(pr)
		if news:
			c["tvnews"].append({"x": ps.x, "z": ps.y})
		_claim(ps, 1.0, 0.6, 0.3)
	# eclairage : bon pres de l'entree, nul au fond (seuls les postes allumes eclairent)
	if depth <= 1:
		for k in 2:
			var pl := _find_spot(r, 0.4, 0.4, 0.1, 30)
			if pl.x >= 0.0:
				c["clights"].append({"x": pl.x, "y": 2.4, "z": pl.y, "col": "amber", "e": 1.4, "r": 9.0})

# emplacement libre (sinon marge reduite, sinon repli impose) ; l'emplacement est reserve
func _spot_or(r: Rng, w: float, d: float, m: float, fb: Vector2) -> Vector2:
	var p := _find_spot(r, w, d, m, 400)
	if p.x < 0.0:
		p = _find_spot(r, w, d, 0.05, 400)
	if p.x < 0.0:
		p = fb
	_claim(p, w, d)
	return p

func _carve(rect: Rect2) -> void:
	var keep: Array = []
	for b in _data.get("blocks", []):
		var bw := float(b["w"]); var bd := float(b["d"])
		if not Rect2(float(b["x"]) - bw * 0.5, float(b["z"]) - bd * 0.5, bw, bd).intersects(rect):
			keep.append(b)
	_data["blocks"] = keep
	var keep_d: Array = []
	for dm in _data.get("doors_m", []):
		if not rect.grow(0.5).has_point(Vector2(float(dm.get("x", -99.0)), float(dm.get("z", -99.0)))):
			keep_d.append(dm)
	_data["doors_m"] = keep_d
	var keep_t: Array = []
	for lt in _data.get("lintels", []):
		var lw := float(lt["w"]); var ld := float(lt["d"])
		if not Rect2(float(lt["x"]) - lw * 0.5, float(lt["z"]) - ld * 0.5, lw, ld).intersects(rect):
			keep_t.append(lt)
	_data["lintels"] = keep_t
	var keep_l: Array = []
	for lm in _data.get("lights_m", []):
		if not rect.has_point(Vector2(float(lm[0]), float(lm[1]))):
			keep_l.append(lm)
	_data["lights_m"] = keep_l
	_occ.append(rect)

# Level 3-ID « Crematorium » (wiki, CC BY-SA 3.0) : un batiment unique aux etages sans limite, tous
# semblables (200 m2, vingt chambres, un escalier) ; murs blancs, carrelage blanc, neons de couloir ;
# une palissade de bois borde le vide. Au rez-de-chaussee, la salle du crematorium (deux incinerateurs
# qui ne laissent aucune trace) et le bureau de ses deux employes. Le directeur gere l'etage courant :
# graffitis de l'escalier, temperature, neige, Piero, panneau du 350e, sorties propres a certains etages.
func _crematorium(data: Dictionary, c: Dictionary, r: Rng) -> void:
	# palissade de bois en bordure : au-dela, le vide
	for e: Array in [[SPAN * 0.5, 0.25, SPAN, 0.2], [SPAN * 0.5, SPAN - 0.25, SPAN, 0.2], [0.25, SPAN * 0.5, 0.2, SPAN], [SPAN - 0.25, SPAN * 0.5, 0.2, SPAN]]:
		c["props"].append({"kind": "fence3", "x": float(e[0]), "z": float(e[1]), "w": float(e[2]), "d": float(e[3]), "h": 1.3, "col": true})
	if cx != 0 or cy != 0:
		return
	# le palier de l'escalier, juste a cote de l'arrivee, et la salle du crematorium, au centre :
	# deux espaces degages, identiques a chaque etage (le reste du plan aussi)
	_carve(Rect2(19.6, 8.0, 4.4, 4.2))
	_carve(Rect2(8.6, 15.8, 10.4, 6.8))
	_data["lights_m"].append([21.8, 11.6, 2])
	var st := Vector2(21.8, 10.4)
	_claim(st, 3.6, 2.4)
	c["thresholds"].append({"kind": "stair3up", "to": "3-id", "label": "ESCALIER — MONTER", "x": st.x - 0.9, "z": st.y, "w": 1.6, "d": 1.8, "yaw": 0.0, "id": "0_0_up3"})
	c["thresholds"].append({"kind": "stair3dn", "to": "3-id", "label": "ESCALIER — DESCENDRE", "x": st.x + 0.9, "z": st.y, "w": 1.6, "d": 1.8, "yaw": 0.0, "id": "0_0_dn3"})
	c["stair3"] = {"x": st.x, "z": st.y}
	# la salle du crematorium (rez-de-chaussee seulement) : son seuil mene au 22-ID
	var cr := Vector2(12.6, 19.6)
	c["thresholds"].append({"kind": "crem3", "to": "22-id", "label": "SALLE DU CRÉMATORIUM", "x": cr.x, "z": cr.y, "w": 5.2, "d": 3.8, "yaw": 0.0, "id": "0_0_crem3"})
	c["crem"] = {"x": cr.x, "z": cr.y}
	# une chambre du 10e etage (-> 10-ID), une porte du 25e (-> 14-ID), la chambre « [REDACTED] » (-> 1000e)
	var specs := [["room10", "10-id", "CHAMBRE", Vector2(12.5, 9.0)], ["door25", "14-id", "PORTE DE SERVICE", Vector2(22.5, 18.0)],
		["redacted3", "3-id", "[REDACTED]", Vector2(17.5, 19.0)]]
	for sp: Array in specs:
		var pd := _spot_or(r, 2.0, 0.6, 0.6, sp[3])
		c["thresholds"].append({"kind": str(sp[0]), "to": str(sp[1]), "label": str(sp[2]), "x": pd.x, "z": pd.y, "w": 1.8, "d": 0.3,
			"yaw": float(r.range_i(0, 3)) * PI * 0.5, "id": "0_0_%s" % str(sp[0])})
	var bd := _spot_or(r, 1.4, 0.5, 0.4, Vector2(17.5, 8.5))
	c["board3"] = {"x": bd.x, "z": bd.y}

# Level 10-ID « Industrial Suburbia » (wiki, CC BY-SA 3.0) : banlieue residentielle sans fin dans une
# zone industrielle indonesienne, toujours la nuit ; maisons, boutiques, superettes, usines, ruelles de
# paves froids et secs. Les maisons hors de vue disparaissent et sont remplacees (pas les boutiques).
# Avant-poste Abiprasada Cemani (QG de 115 m entoure de petites usines). Sorties : le pont pave
# (-> 11-ID), la porte en teck d'une ecole et la ruelle balisee par Abiprasada (-> 9-ID).
const SHOP10 := ["WARUNG", "TOKO KELONTONG", "MINIMARKET"]
const WIFI10 := ["MAHIRA", "DINANDRA", "AGUS"]
func _suburbia(data: Dictionary, c: Dictionary, r: Rng) -> void:
	c["houses"] = []
	if cx == 1 and cy == 0:
		_carve(Rect2(14.0, 10.0, 20.0, 28.0))
		c["props"].append({"kind": "tower10", "x": 24.0, "z": 18.0, "w": 12.0, "d": 10.0, "h": 115.0, "col": true})
		c["outposts"].append({"name": "AVANT-POSTE ABIPRASADA CÊMANI", "org": "Abiprasada", "x": 24.0, "z": 30.0, "yaw": 0.0})
		for i in 5:
			data["items"].append({"id": "%d_%d_abi%d" % [cx, cy, i], "x": 21.0 + i * 1.5, "z": 33.5, "kind": "almond_water" if i < 3 else "royal_rations"})
		c["clights"].append({"x": 24.0, "y": 2.8, "z": 30.0, "col": "orange", "e": 2.6, "r": 16.0})
		c["props"].append({"kind": "factory10", "x": 34.5, "z": 30.0, "w": 6.0, "d": 7.0, "h": 6.0, "col": true})
		_claim(Vector2(34.5, 30.0), 6.0, 7.0)
		_thr(c, r, "alley10", "9-id", "RUELLE BALISÉE ABIPRASADA", 2.0, 1.0)
	# maisons simples de lotissement industriel (elles changent quand on ne les regarde pas)
	for k in r.range_i(2, 4):
		var ph := _find_spot(r, 6.0, 5.0, 0.7, 60)
		if ph.x < 0.0:
			ph = _find_spot(r, 4.6, 4.0, 0.5, 60)
			if ph.x < 0.0:
				continue
			var yaw0 := float(r.range_i(0, 1)) * PI
			c["props"].append({"kind": "house10", "x": ph.x, "z": ph.y, "w": 4.0, "d": 3.4, "h": 2.8, "yaw": yaw0, "var": r.range_i(0, 3), "hid": "%d_%d_h%d" % [cx, cy, k], "col": true})
			c["houses"].append({"x": ph.x, "z": ph.y, "yaw": yaw0, "w": 4.0, "d": 3.4, "hid": "%d_%d_h%d" % [cx, cy, k]})
			_claim(ph, 4.6, 4.0)
			continue
		var yaw := float(r.range_i(0, 1)) * PI
		c["props"].append({"kind": "house10", "x": ph.x, "z": ph.y, "w": 5.2, "d": 4.2, "h": 3.0, "yaw": yaw, "var": r.range_i(0, 3), "hid": "%d_%d_h%d" % [cx, cy, k], "col": true})
		c["houses"].append({"x": ph.x, "z": ph.y, "yaw": yaw, "w": 5.2, "d": 4.2, "hid": "%d_%d_h%d" % [cx, cy, k]})
		_claim(ph, 6.0, 5.0)
	# boutique / superette : eau d'amande et nourriture en quantite limitee ; Wi-Fi sans mot de passe connu
	if r.chance(0.5) or (cx == 0 and cy == 0):
		var pw := _find_spot(r, 4.2, 3.2, 0.5, 80)
		if pw.x >= 0.0:
			c["props"].append({"kind": "warung10", "x": pw.x, "z": pw.y, "w": 3.8, "d": 2.8, "h": 2.8, "yaw": 0.0,
				"name": SHOP10[r.range_i(0, 2)], "wifi": WIFI10[r.range_i(0, 2)], "col": true})
			data["items"].append({"id": "%d_%d_shop10a" % [cx, cy], "x": pw.x - 0.6, "z": pw.y + 1.9, "kind": "almond_water"})
			if r.chance(0.5):
				data["items"].append({"id": "%d_%d_shop10b" % [cx, cy], "x": pw.x + 0.6, "z": pw.y + 1.9, "kind": "royal_rations"})
			c["clights"].append({"x": pw.x, "y": 2.5, "z": pw.y + 1.2, "col": "white", "e": 1.8, "r": 9.0})
			_claim(pw, 4.2, 3.2)
	# eclairage public au sodium : l'eclairage du niveau est constant (source inconnue, wiki)
	for k in 4:
		var pl := _find_spot(r, 0.5, 0.5, 0.15, 40)
		if pl.x < 0.0:
			continue
		c["props"].append({"kind": "lamp10", "x": pl.x, "z": pl.y, "w": 0.2, "d": 0.2, "h": 5.0, "yaw": r.range_f(0.0, TAU), "col": true})
		c["clights"].append({"x": pl.x, "y": 4.6, "z": pl.y, "col": "orange", "e": 2.4, "r": 14.0})
		_claim(pl, 0.5, 0.5)
	# usines
	if r.chance(0.3):
		var pf := _find_spot(r, 9.0, 7.0, 0.6, 60)
		if pf.x >= 0.0:
			c["props"].append({"kind": "factory10", "x": pf.x, "z": pf.y, "w": 8.0, "d": 6.0, "h": 7.0, "col": true})
			c["clights"].append({"x": pf.x, "y": 3.0, "z": pf.y + 3.6, "col": "orange", "e": 1.6, "r": 10.0})
			_claim(pf, 9.0, 7.0)
	# kiosque a essence (Pom Mini) et distributeur, presque toujours hors service
	if r.chance(0.2):
		var pp := _find_spot(r, 1.4, 1.0, 0.4, 40)
		if pp.x >= 0.0:
			c["props"].append({"kind": "pommini10", "x": pp.x, "z": pp.y, "w": 0.9, "d": 0.6, "h": 1.7, "yaw": 0.0, "col": true})
			_claim(pp, 1.4, 1.0)
	if r.chance(0.15):
		var pa := _find_spot(r, 1.2, 1.0, 0.4, 40)
		if pa.x >= 0.0:
			c["props"].append({"kind": "atm10", "x": pa.x, "z": pa.y, "w": 0.8, "d": 0.6, "h": 1.9, "yaw": 0.0, "col": true})
			_claim(pa, 1.2, 1.0)
	# le pont pave (-> 11-ID)
	if (cx == -2 and cy == 1) or _hf(cx, cy, 1001) < 0.035:
		var ok := false
		for sz: Vector2 in [Vector2(3.0, 8.0), Vector2(2.6, 6.0), Vector2(2.2, 4.0)]:
			if _thr(c, r, "bridge10", "11-id", "JEMBATAN — LE PONT PAVÉ", sz.x, sz.y):
				ok = true
				break
		if not ok and cx == -2 and cy == 1:
			c["thresholds"].append({"kind": "bridge10", "to": "11-id", "label": "JEMBATAN — LE PONT PAVÉ", "x": SPAN * 0.5, "z": SPAN * 0.5, "w": 2.2, "d": 4.0, "yaw": 0.0, "id": "%d_%d_br10" % [cx, cy]})
	# l'ecole et sa porte en teck (-> 9-ID)
	if (cx == 0 and cy == -2) or _hf(cx, cy, 1002) < 0.04:
		if not _thr(c, r, "teak10", "9-id", "SEKOLAH — PORTE EN TECK", 4.0, 2.0):
			_thr(c, r, "teak10", "9-id", "SEKOLAH — PORTE EN TECK", 2.4, 1.0)

# Level 16-ID « Silent Ascent » : vegetation dense des deux cotes, mousse sur les ruines, hotel
func _silent_ascent(data: Dictionary, c: Dictionary, r: Rng) -> void:
	var asc: Dictionary = data.get("ascent", {})
	if asc.is_empty():
		return
	var pz := float(asc["pz"]); var hw := float(asc["w"]) * 0.5
	for sg: Dictionary in asc["segs"]:
		var x0 := float(sg["x0"]); var x1 := float(sg["x1"])
		var h0 := float(sg["h0"]); var h1 := float(sg["h1"])
		var flat := absf(h1 - h0) < 0.01
		var x := x0 + r.range_f(0.4, 1.4)
		while x < x1 - 0.4:
			var hx := h0
			# buissons sur la crete du mur (cote montagne) et arbustes le long de la barriere
			c["props"].append({"kind": "bush", "x": x, "z": pz + hw + 0.25, "w": r.range_f(0.9, 1.6), "d": 0.9,
				"h": r.range_f(0.8, 1.5), "y0": maxf(h0, h1) + 2.8 if not flat else h0 + 2.8, "col": false})
			if flat and r.next_float() < 0.55:
				c["props"].append({"kind": "bush", "x": x + r.range_f(-0.3, 0.3), "z": pz - hw + 0.22, "w": r.range_f(0.4, 0.8), "d": 0.4,
					"h": r.range_f(0.35, 0.7), "y0": hx, "col": false})
			x += r.range_f(1.6, 3.0)
	for ru: Dictionary in asc.get("ruins", []):
		# mousse et arbustes au sommet des structures abandonnees
		for k in r.range_i(2, 4):
			c["props"].append({"kind": "bush", "x": float(ru["x"]) + r.range_f(-0.35, 0.35) * float(ru["w"]),
				"z": float(ru["z"]) + r.range_f(-0.35, 0.35) * float(ru["d"]), "w": r.range_f(1.2, 2.6), "d": 1.4,
				"h": r.range_f(0.6, 1.6), "y0": float(ru["top"]), "col": false})
	var ho: Dictionary = asc.get("hotel", {})
	if not ho.is_empty():
		# seule sortie : l'hotel abandonne (-> Level 17-ID « Balihud Hotel »)
		c["thresholds"].append({"kind": "hotel16", "to": "17-id", "label": "HÔTEL ABANDONNÉ", "x": float(ho["x"]), "z": float(ho["z"]),
			"y": float(ho["y"]), "w": 7.0, "d": 3.6, "yaw": 0.0, "id": "%d_%d_hotel16" % [cx, cy]})

func _melancholic(data: Dictionary, c: Dictionary, r: Rng) -> void:
	var st: Array = data.get("stairs", [])
	c["void_gaps"] = []
	c["glass"] = []
	c["bars"] = []
	# Glass Ascent : les volees A de chaque boucle deviennent de verre (un chunk sur deux) ; la
	# cage boucle tous les 4 m (portail loop), il faut donc la meme volee a chaque boucle
	if st.size() >= 6 and _hf(cx, cy, 71) < 0.5:
		for gi in [0, 2, 4]:
			var g: Dictionary = st[gi]
			g["glass"] = true
			c["glass"].append(_flight_box(g))
	# Void Gaps : une marche de la volee B (2 a 4 m) n'existe que vue d'en dessous ; on retombe
	# au sol de la cage, sous la volee (degagement >= 2,5 m)
	if st.size() >= 2 and _hf(cx, cy, 72) < 0.6:
		var f: Dictionary = st[1]
		var k := r.range_i(4, 11)
		var sd := float(f["run"]) / 14.0
		var sh := float(f["rise"]) / 14.0
		var dir := Vector2(float(f["dx"]), float(f["dz"]))
		var cp := Vector2(float(f["x"]), float(f["z"])) + dir * (float(k) + 0.5) * sd
		var top := float(f["y"]) + float(k + 1) * sh
		var along_x := absf(dir.x) > 0.5
		var gw := (sd + 0.03) if along_x else float(f["w"])
		var gd := float(f["w"]) if along_x else (sd + 0.03)
		c["void_gaps"].append({"x": cp.x, "z": cp.y, "w": gw, "d": gd, "y": top, "drop": top - 0.05})
		c["props"].append({"kind": "void_gap", "x": cp.x, "z": cp.y, "w": gw - 0.01, "d": gd - 0.01, "h": 0.0, "y0": top + 0.036, "col": false})
	# Verdant Steps : volee moussue dans le hall, baignee d'une lumiere de jour
	if _hf(cx, cy, 73) < 0.4 and _free(Rect2(4.6, 29.4, 8.8, 3.2)):
		data["stairs"].append({"x": 6.0, "y": 0.0, "z": 31.0, "dx": 1.0, "dz": 0.0, "w": 1.6, "rise": 2.2, "run": 6.0, "verdant": true})
		# wiki : l'une des deux sorties ; en joie, on monte jusqu'a The Silent Ascent (non catalogue)
		c["thresholds"].append({"kind": "verdant_steps", "to": "silent_ascent", "label": "VERDANT STEPS", "x": 5.4, "z": 31.0, "w": 1.0, "d": 1.6,
			"yaw": 0.0, "id": "%d_%d_verdant" % [cx, cy], "fx0": 6.4, "fx1": 12.0, "fz": 31.0, "fhw": 0.8})
		c["clights"].append({"x": 11.5, "y": 2.7, "z": 31.0, "col": "daylight", "e": 1.6, "r": 7.0})
		_claim(Vector2(9.0, 31.0), 8.8, 3.2, 0.0)
	# The Bar : tres rare, excave dans le beton du hall
	if _hf(cx, cy, 74) < 0.12:
		var pb := _find_spot(r, 5.0, 3.4, 0.6)
		if pb.x >= 0.0:
			c["props"].append({"kind": "bar33", "x": pb.x, "z": pb.y, "w": 4.6, "d": 3.0, "h": 2.6, "yaw": 0.0, "col": true})
			c["bars"].append({"x": pb.x, "z": pb.y, "r": 3.4})
			# wiki : le barman Faceling deverrouille, sur demande, la porte du coin du fond
			# -> un niveau sur au hasard (seconde sortie du 33-ID)
			c["thresholds"].append({"kind": "bar_door", "to": "safe", "label": "BARMAN FACELING", "x": pb.x, "z": pb.y + 0.9,
				"w": 0.8, "d": 0.4, "yaw": 0.0, "id": "%d_%d_bar" % [cx, cy], "bx": pb.x, "bz": pb.y})
			c["clights"].append({"x": pb.x, "y": 2.2, "z": pb.y - 0.2, "col": "amber", "e": 1.8, "r": 8.0})
			_claim(pb, 5.0, 3.4)

# ================================================================== corridors de transition (regle 20)
# un coin angulaire du niveau (90 deg) mene, entre 260 et 260+L m (L = 80-150 m), du niveau
# courant au niveau cible : tuyaux, cadrans, lampes qui meurent, temperature, palette.
func morph_target() -> String:
	if MORPH.has(lvl):
		return str(MORPH[lvl])
	if lvl.is_valid_int() and int(lvl) >= 0 and int(lvl) <= 37 and lvl != "38" and _hf(1, 2, 81) < 0.35:
		return "38"
	return ""

func morph_at(wx: float, wz: float) -> float:
	var tgt := morph_target()
	if tgt == "":
		return 0.0
	var d0 := 260.0 if tgt != "38" else 520.0
	var L := 80.0 + _hf(3, 4, 82) * 70.0
	var p := Vector2(wx - 17.5, wz - 13.5)
	var a0 := _hf(5, 6, 83) * TAU
	var da := absf(wrapf(p.angle() - a0, -PI, PI))
	var wedge := 1.0 - smoothstep(PI * 0.22, PI * 0.28, da)
	return clampf((p.length() - d0) / L, 0.0, 1.0) * wedge

func morph_length() -> float:
	return 80.0 + _hf(3, 4, 82) * 70.0

func _morph(data: Dictionary, c: Dictionary, r: Rng) -> void:
	var tgt := morph_target()
	if tgt == "":
		return
	var t := morph_at(cx * SPAN + 24.0, cy * SPAN + 24.0)
	c["morph"] = t
	c["morph_to"] = tgt
	if t <= 0.01:
		return
	match tgt:
		"2":
			# tuyaux et cadrans envahissent les murs de beton
			var pm: Array = data.get("pipes_m", [])
			for b in data.get("blocks", []):
				var L2 := maxf(float(b["w"]), float(b["d"]))
				if str(b.get("kind", "wall")) == "wall" and not b.has("h") and L2 >= 2.5 and r.chance(t * 0.85):
					pm.append({"x": b["x"], "z": b["z"], "len": L2, "along_x": float(b["w"]) >= float(b["d"]),
						"off": minf(float(b["w"]), float(b["d"])) * 0.5 + 0.10, "steam": r.chance(0.1 + t * 0.2)})
			data["pipes_m"] = pm
		"6":
			# extinction graduelle des lampes (Boiler Room -> Lights Out)
			for lm in data.get("lights_m", []):
				if r.chance(t):
					lm[2] = 0
			for l in data.get("lights", []):
				if r.chance(t):
					l[2] = 0
		"38":
			for f in data.get("furniture", []):
				if r.chance(t * 0.5):
					f["sink"] = r.range_f(0.15, 0.45)

# ================================================================== ressources (regle 25)
# Eau d'Amande : 1 / 120 m2 dans les refuges (L4, secteur Gild du L1), 0 au L0 hors Manila.
func _resources(data: Dictionary, c: Dictionary, r: Rng) -> void:
	var refuge := lvl == "4" or (lvl == "1" and str(c.get("sector", "")) == "gild")
	if refuge:
		var free_area := SPAN * SPAN
		for o: Rect2 in _occ:
			free_area -= o.get_area()
		var n := int(clampf(free_area, 0.0, SPAN * SPAN) / 120.0)
		var have := 0
		for it in data["items"]:
			if str(it["kind"]) == "almond_water":
				have += 1
		for i in range(have, mini(n, 18)):
			var p := _find_spot(r, 0.6, 0.6, 0.2, 10)
			if p.x < 0.0:
				break
			data["items"].append({"id": "%d_%d_aw%d" % [cx, cy, i], "x": p.x, "z": p.y, "kind": "almond_water"})
			_claim(p, 0.6, 0.6, 0.6)
	if lvl == "0":
		var keep: Array = []
		for it in data["items"]:
			if str(it["kind"]) != "almond_water" or str(it["id"]).contains("manila"):
				keep.append(it)
		data["items"] = keep
	elif not refuge:
		# niveaux intermediaires : 1 unite / 600 m2 de sol (on complete ou on retire)
		var free2 := SPAN * SPAN
		for o: Rect2 in _occ:
			free2 -= o.get_area()
		var n2 := int(round(clampf(free2, 0.0, SPAN * SPAN) / 600.0))
		var aws: Array = []
		for it in data["items"]:
			if str(it["kind"]) == "almond_water":
				aws.append(it)
		while aws.size() > n2:
			data["items"].erase(aws.pop_back())
		for i in range(aws.size(), n2):
			var p2 := _find_spot(r, 0.6, 0.6, 0.2, 10)
			if p2.x < 0.0:
				break
			data["items"].append({"id": "%d_%d_aw%d" % [cx, cy, i], "x": p2.x, "z": p2.y, "kind": "almond_water"})
			_claim(p2, 0.6, 0.6, 0.6)
	# objets rares (Firesalt, Level Keys) reserves aux zones a forte densite d'entites (L3, L21)
	if not rare_allowed():
		for it in data["items"]:
			if str(it["kind"]) in RARE_KINDS:
				it["kind"] = "royal_rations"

const HOMOTHETIC_RATIO := 0.88
const FURTIVE_MAX := 0.55   # regle 9 : salles fermees reliees par sas coude

# Auto-chevauchement (regle 9, Suma et al.) : part de la salle cachee B qui recouvre l'espace
# PERCU depuis la piece d'origine A, c'est-a-dire l'isovist (zone visible) depuis le seuil
# du sas, rayon 12 m, arretee par les murs et par le sas lui-meme. Grille de 0,5 m couvrant
# le chunk + 12 m de marge ; hors du chunk l'espace est suppose vide et visible (pessimiste).
const ORIGIN_R := 12.0
const RAS_RES := 0.5
const RAS_M := 12.0
const RAS_N := 144   # (48 + 2 x 12) / 0.5

static func raster_blocks(data: Dictionary) -> PackedByteArray:
	var g := PackedByteArray(); g.resize(RAS_N * RAS_N)
	for b in data.get("blocks", []):
		if b.has("y0") and float(b["y0"]) > 2.2:
			continue   # linteaux / retombees : on voit dessous
		var x0 := float(b["x"]) - float(b["w"]) * 0.5; var x1 := float(b["x"]) + float(b["w"]) * 0.5
		var z0 := float(b["z"]) - float(b["d"]) * 0.5; var z1 := float(b["z"]) + float(b["d"]) * 0.5
		for j in range(maxi(0, int(floor((z0 + RAS_M) / RAS_RES))), mini(RAS_N, int(ceil((z1 + RAS_M) / RAS_RES)))):
			for i in range(maxi(0, int(floor((x0 + RAS_M) / RAS_RES))), mini(RAS_N, int(ceil((x1 + RAS_M) / RAS_RES)))):
				g[i + j * RAS_N] = 1
	return g

static func isovist(ras: PackedByteArray, p: Vector2, dir: int) -> Dictionary:
	var own := Rect2(p.x - SAS_FOOT * 0.5, p.y - (SAS_FOOT + 0.2) * 0.5, SAS_FOOT, SAS_FOOT + 0.2)
	var eye := p - _dir_vec(dir) * (SAS_V + 0.6)
	var vis := {}
	for k in 360:
		var dv := Vector2(cos(deg_to_rad(k)), sin(deg_to_rad(k)))
		var t := 0.0
		while t <= ORIGIN_R:
			var q := eye + dv * t
			if own.has_point(q):
				break
			var c := Vector2i(int(floor((q.x + RAS_M) / RAS_RES)), int(floor((q.y + RAS_M) / RAS_RES)))
			if c.x >= 0 and c.y >= 0 and c.x < RAS_N and c.y < RAS_N and ras[c.x + c.y * RAS_N] == 1:
				break
			vis[c] = true
			t += 0.25
	return vis

static func pocket_overlap(data: Dictionary, p: Vector2, dir: int, room: Rect2, vis: Dictionary = {}) -> float:
	if vis.is_empty():
		vis = isovist(raster_blocks(data), p, dir)
	var n := 0; var over := 0
	var u := room.position.x + 0.25
	while u < room.end.x:
		var v := room.position.y + 0.25
		while v < room.end.y:
			var q := sas_to_local(p, dir, u, v)
			n += 1
			if vis.has(Vector2i(int(floor((q.x + RAS_M) / RAS_RES)), int(floor((q.y + RAS_M) / RAS_RES)))):
				over += 1
			v += 0.5
		u += 0.5
	return float(over) / maxf(1.0, float(n))
const HUB_DESTS := ["0", "1", "2", "3", "4", "5", "6", "11", "37", "188"]
const RARE_KINDS := ["firesalt", "level_key"]
const RARE_LEVELS := ["3", "21"]
func rare_allowed() -> bool:
	return lvl in RARE_LEVELS or laws.danger >= 4
