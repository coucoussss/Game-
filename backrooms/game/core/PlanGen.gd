# PlanGen.gd — plan HORIZONTAL en forme libre, ANCRE DANS LE MONDE (aucune couture).
#
# Constats (canon/analyse_irregularite.md : Escape the Backrooms, Kane Pixels, wiki) :
#  - les Backrooms ne sont pas des cloisons fines sur une grille : ce sont des MASSES de
#    mur epaisses, de tailles toutes differentes, decalees, aux aretes jamais alignees ;
#  - couloirs bordes de blocs en saillie (alcoves), halls a piliers irreguliers, salles a
#    decrochements, placards absurdes, fragments isoles, grands vides inutiles ;
#  - pas de denivele : toute la variete est dans le plan.
#
# Architecture :
#  1. ZONES = regions de Voronoi deformees (sites tous les ~56 m, gigue + domaine tordu
#     par du bruit) : des quartiers de 30 a 90 m aux frontieres organiques, qui ignorent
#     totalement le decoupage en chunks ;
#  2. chaque zone a un STYLE (8) et ses propres parametres (axe, pas, epaisseurs), tires
#     depuis la graine du site, biaises par l'archetype et un bruit mondial basse frequence ;
#  3. chaque style produit des structures en COORDONNEES MONDE (lignes de murs, reseaux de
#     piliers, grilles de salles irregulieres...) : un chunk n'en evalue que la partie qui
#     le traverse puis la decoupe a ses bords -> continuite parfaite entre chunks ;
#  4. une structure n'existe que dans les tuiles (6 m) de sa zone : les styles se
#     rencontrent aux frontieres de Voronoi, jamais aux bords de chunk ;
#  5. connectivite : toute poche fermee qui ne touche pas le bord du chunk est ouverte.
class_name BkrPlanGen
extends RefCounted

const SPAN: float = 48.0
const G: int = 48           # grille de connectivite (1 m)
const TILE: float = 6.0     # resolution du masque de zones
const NT: int = 8           # tuiles par cote de chunk
const SITE_P: float = 56.0  # pas moyen des sites de Voronoi
const CLEAR: float = 1.15

const STYLES := ["block_maze", "stagger", "pillar_field", "jog_rooms", "void", "closets", "diagonal", "long_corridor", "arch_rooms", "hole_field"]

# Categories de composition (rapport Gemini, regle 6 / tableau 1.3) :
# salles segmentees 45-55 %, couloirs 15-20 %, halls/espaces ouverts 12-18 %,
# arches/transitions 8-10 %, fosses/ruptures 5-8 % (poches rares 1-2 % : Level0Gen)
const CATEGORY := {
	"jog_rooms": "rooms", "block_maze": "rooms", "closets": "rooms", "diagonal": "rooms",
	"long_corridor": "corridors", "stagger": "corridors",
	"pillar_field": "halls", "void": "halls",
	"arch_rooms": "arches",
	"hole_field": "pits",
}
# Macro-secteurs (regle 2) : Voronoi de ~280 m deforme par fBM 2 octaves d'amplitude ~45 m.
# Chaque secteur a une categorie dominante (Pillar vs Arch vs Holes vs bureaux...) qui
# oriente 70 % de ses quartiers ; les 30 % restants suivent les poids globaux, de sorte
# que les proportions globales restent celles du tableau.
const SECTOR_P: float = 280.0
const SECTOR_WARP: float = 45.0
const SECTOR_BIAS: float = 0.70

# ------------------------------------------------------------------ VERTICALITE (rapport Gemini)
# 6.2 : bureaux 2,7-3,2 m, curseur Size de 1,22 m (boyau) a 9-14 m (hall) ;
# regle 740 : chaque super-chunk de 128 m x 128 m a au moins 2 hauteurs sous plafond
# (ecart >= 1,5 m) et 1 lien vertical -> interdit tout plan strictement plat.
const SUPER: float = 128.0
var ceil_base: float = 2.8
var tile_h: PackedFloat32Array = PackedFloat32Array()  # 10x10 : tuiles -1..8 (anneau des voisins)
var _zh_cache: Dictionary = {}

func _is_quota_site(site: Vector2i) -> bool:
	var p := _site_pos(site.x, site.y)
	var c := Vector2i(int(floor(p.x / SUPER)), int(floor(p.y / SUPER)))
	for di in range(-1, 2):
		for dj in range(-1, 2):
			var cc := Vector2((c.x + di + 0.5) * SUPER, (c.y + dj + 0.5) * SUPER)
			if zone_site_at(cc.x, cc.y) == site:
				return true
	return false

func zone_ceiling(site: Vector2i) -> float:
	if _zh_cache.has(site):
		return _zh_cache[site]
	var cat: String = CATEGORY.get(_style_of_site(site), "rooms")
	var b := ceil_base
	var u := h01(_seed ^ 0xCE11, site.x, site.y, 1)
	var h := b
	# gabarit structurel N-WFC (regle 1) : 1 voxel = 3,2 m (le faux plafond 2,7-3,2 m s'y loge),
	# super-module 3x3x2 = 6,4 m, 4x4x3 = 9,6 m (+ volumes empiles jusqu'a 12,8 m)
	var vh := 3.2
	var p := _site_pos(site.x, site.y)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			vh = maxf(vh, float(_wfc().voxel_at(p.x + dx * BkrNWFC.VX, p.y + dz * BkrNWFC.VZ, 0)["height"]))
	match cat:
		"rooms": h = b + lerpf(-0.10, 0.40, u)
		"corridors": h = b + lerpf(-0.30, 0.15, u)
		"halls":
			if vh >= 9.6:
				h = lerpf(9.4, 14.0, u)          # volume geant (4x4x3 et plus)
			elif vh >= 6.4:
				h = lerpf(5.2, 6.4, u)           # atrium double hauteur (3x3x2)
			else:
				h = b + lerpf(0.4, 1.6, u)       # hall a piliers dans un voxel sureleve (2x2x1)
		"arches": h = b + lerpf(0.4, 1.1, u)
		"pits": h = b + lerpf(0.6, 1.6, u)
	if _is_quota_site(site):
		h = maxf(h, b + lerpf(1.8, 3.8, h01(_seed ^ 0xCE11, site.x, site.y, 3)))
	h = clampf(h, 2.2, 14.0)
	_zh_cache[site] = h
	return h

func ceil_at(wx: float, wz: float) -> float:
	return zone_ceiling(zone_site_at(wx, wz))

func _compute_tile_h() -> void:
	tile_h.resize(100)
	for j in range(-1, NT + 1):
		for i in range(-1, NT + 1):
			tile_h[(i + 1) + (j + 1) * 10] = ceil_at(_ox + (i + 0.5) * TILE, _oz + (j + 0.5) * TILE)

var holes: Array = []      # fosses individuelles {x,z,w,d} (local)
var hole_mats: Array = []  # matrices {x,z,w,d,n,m,s,mg} (coin min local, taille)

var blocks: Array = []   # {x,z,w,d,rot,kind}   (coordonnees locales au chunk)
var doors: Array = []    # {x,z,along_x,door,thick}
var lintels: Array = []  # {x,z,w,d}
var zones: Array = []    # {site:Vector2i, style:String, tiles:int}
var lights: Array = []   # [x, z, etat]
var reserved: Array = []
var door_picker: Callable

var debug_before: int = 0
var _seed: int = 0
var _ox: float = 0.0
var _oz: float = 0.0
var _weights: Dictionary = {}
var _tile_zone: Array = []   # NT*NT -> index dans zones
var _zone_params: Array = [] # parametres par zone

# ------------------------------------------------------------------ hachage / bruit
static func h01(s: int, a: int, b: int, c: int = 0) -> float:
	var h := Seeds.mix(Seeds.mix(Seeds.mix(s, a * 73856093), b * 19349663), c * 83492791)
	return float(h & 0xFFFFFF) / float(0xFFFFFF)

static func hr(s: int, a: int, b: int, c: int, lo: float, hi: float) -> float:
	return lerpf(lo, hi, h01(s, a, b, c))

static func macro_noise(s: int, wx: float, wz: float, scale: float) -> float:
	var fx := wx / scale
	var fz := wz / scale
	var ix := int(floor(fx))
	var iz := int(floor(fz))
	var tx := fx - ix
	var tz := fz - iz
	tx = tx * tx * (3.0 - 2.0 * tx)
	tz = tz * tz * (3.0 - 2.0 * tz)
	return lerpf(lerpf(h01(s, ix, iz), h01(s, ix + 1, iz), tx), lerpf(h01(s, ix, iz + 1), h01(s, ix + 1, iz + 1), tx), tz)

# ------------------------------------------------------------------ zones (Voronoi monde)
func _site_pos(si: int, sj: int) -> Vector2:
	return Vector2((si + hr(_seed, si, sj, 1, 0.1, 0.9)) * SITE_P, (sj + hr(_seed, si, sj, 2, 0.1, 0.9)) * SITE_P)

func zone_site_at(wx: float, wz: float) -> Vector2i:
	# domaine tordu : frontieres organiques
	var wwx := wx + (macro_noise(_seed ^ 0x1111, wx, wz, 23.0) - 0.5) * 18.0
	var wwz := wz + (macro_noise(_seed ^ 0x2222, wx, wz, 23.0) - 0.5) * 18.0
	var ci := int(floor(wwx / SITE_P))
	var cj := int(floor(wwz / SITE_P))
	var best := Vector2i(ci, cj)
	var bd := INF
	for di in range(-1, 2):
		for dj in range(-1, 2):
			var p := _site_pos(ci + di, cj + dj)
			var d := p.distance_squared_to(Vector2(wwx, wwz))
			if d < bd:
				bd = d
				best = Vector2i(ci + di, cj + dj)
	return best

# fBM 2 octaves (domain warping facon Inigo Quilez, regle 2)
static func fbm2(s: int, wx: float, wz: float, scale: float) -> float:
	return macro_noise(s, wx, wz, scale) * 0.667 + macro_noise(s ^ 0x3C3C, wx, wz, scale * 0.5) * 0.333

func _sector_pos(si: int, sj: int) -> Vector2:
	return Vector2((si + hr(_seed ^ 0x5EC7, si, sj, 1, 0.15, 0.85)) * SECTOR_P, (sj + hr(_seed ^ 0x5EC7, si, sj, 2, 0.15, 0.85)) * SECTOR_P)

func sector_at(wx: float, wz: float) -> Vector2i:
	var wwx := wx + (fbm2(_seed ^ 0x4141, wx, wz, 160.0) - 0.5) * 2.0 * SECTOR_WARP
	var wwz := wz + (fbm2(_seed ^ 0x4242, wx, wz, 160.0) - 0.5) * 2.0 * SECTOR_WARP
	var ci := int(floor(wwx / SECTOR_P))
	var cj := int(floor(wwz / SECTOR_P))
	var best := Vector2i(ci, cj)
	var bd := INF
	for di in range(-1, 2):
		for dj in range(-1, 2):
			var d := _sector_pos(ci + di, cj + dj).distance_squared_to(Vector2(wwx, wwz))
			if d < bd:
				bd = d
				best = Vector2i(ci + di, cj + dj)
	return best

func _cat_weights() -> Dictionary:
	var cw := {}
	for st in STYLES:
		var c: String = CATEGORY.get(st, "rooms")
		cw[c] = float(cw.get(c, 0.0)) + maxf(0.0, float(_weights.get(st, 0.0)))
	return cw

# categorie dominante d'un macro-secteur, tiree selon les proportions cibles
func sector_category(sec: Vector2i) -> String:
	var cw := _cat_weights()
	# seuls salles / couloirs / halls forment des secteurs thematiques ; les sas en arches
	# et les fosses sont des RUPTURES ponctuelles semees partout (voir _style_of_site)
	cw.erase("arches"); cw.erase("pits")
	var tot := 0.0
	for c in cw: tot += float(cw[c])
	if tot <= 0.0:
		return "rooms"
	var r := h01(_seed ^ 0x5EC7, sec.x, sec.y, 3) * tot
	var keys: Array = cw.keys()
	keys.sort()
	for c in keys:
		r -= float(cw[c])
		if r <= 0.0:
			return c
	return keys[keys.size() - 1]

func _pick_weighted(w: Dictionary, u: float) -> String:
	var tot := 0.0
	for st in STYLES:
		tot += maxf(0.0, float(w.get(st, 0.0)))
	if tot <= 0.0:
		return "block_maze"
	var r := u * tot
	for st in STYLES:
		r -= maxf(0.0, float(w.get(st, 0.0)))
		if r <= 0.0:
			return st
	return "block_maze"

# ------------------------------------------------------------------ N-WFC (regles 1 et 3)
# La STRUCTURE (categorie du module + gabarit vertical) de chaque quartier est lue dans la grille de
# voxels 4 x 4 x 3,2 m resolue par BkrNWFC (chunks 8x8x4 sans backtracking, super-modules). Les
# macro-secteurs ponderent les modules WFC (rapport l. 477). PlanGen dessine ensuite les murs du style.
static var _wfc_by_seed: Dictionary = {}

func sector_cat_at(wx: float, wz: float) -> String:
	return sector_category(sector_at(wx, wz))

func _wfc() -> BkrNWFC:
	var key := "%d|%s" % [_seed, str(_weights.hash())]
	if _wfc_by_seed.has(key):
		return (_wfc_by_seed[key] as Dictionary)["wfc"]
	if _wfc_by_seed.size() > 8:
		_wfc_by_seed.clear()
	# oracle : copie stable de ce plan (graine + poids) pour la modulation par secteur
	var oracle := BkrPlanGen.new()
	oracle._seed = _seed
	oracle._weights = _weights.duplicate()
	var w := BkrNWFC.new(_seed, "")
	w.sector_fn = oracle.sector_cat_at
	var cw := _cat_weights()
	var tot := 0.0
	for k in cw: tot += float(cw[k])
	if tot > 0.0:
		var sh := {}
		for k in ["rooms", "corridors", "halls", "arches"]:
			sh[k] = float(cw.get(k, 0.0)) / tot
		w.cat_share = sh
	_wfc_by_seed[key] = {"wfc": w, "oracle": oracle}
	return w

func wfc_voxel(s: Vector2i) -> Dictionary:
	var c := _site_pos(s.x, s.y)
	return _wfc().voxel_at(c.x, c.y, 0)

func _style_of_site(s: Vector2i) -> String:
	var v := wfc_voxel(s)
	var cat: String = v["cat"]
	if cat == "pits" and float(_weights.get("hole_field", 0.0)) <= 0.0:
		cat = "rooms"   # archetypes sans fosses canoniques (eau, hotel)
	if cat == "arches" and float(_weights.get("arch_rooms", 0.0)) > 0.0:
		return "arch_rooms"
	if cat == "pits":
		return "hole_field"
	var wc := {}
	for st in STYLES:
		if CATEGORY.get(st, "rooms") == cat and st not in ["arch_rooms", "hole_field"]:
			wc[st] = _weights.get(st, 0.0)
	var pick := _pick_weighted(wc, h01(_seed, s.x, s.y, 7))
	if float(_weights.get(pick, 0.0)) > 0.0 and CATEGORY.get(pick, "") == cat:
		return pick
	return _style_of_site_legacy(s)

func _style_of_site_legacy(s: Vector2i) -> String:
	var c := _site_pos(s.x, s.y)
	var cat := sector_category(sector_at(c.x, c.y))
	# ruptures (arches 8-10 %, fosses 5-8 %) tirees a leur part globale, independamment du secteur
	var cw := _cat_weights()
	var tot := 0.0
	for k in cw: tot += float(cw[k])
	if tot > 0.0:
		var u := h01(_seed, s.x, s.y, 10) * tot
		var pa := float(cw.get("arches", 0.0))
		var pp := float(cw.get("pits", 0.0))
		if u < pa and float(_weights.get("arch_rooms", 0.0)) > 0.0:
			return "arch_rooms"
		if u < pa + pp and float(_weights.get("hole_field", 0.0)) > 0.0:
			return "hole_field"
	if h01(_seed, s.x, s.y, 8) < SECTOR_BIAS:
		var wc := {}
		for st in STYLES:
			if CATEGORY.get(st, "rooms") == cat:
				wc[st] = _weights.get(st, 0.0)
		var pick := _pick_weighted(wc, h01(_seed, s.x, s.y, 7))
		if float(_weights.get(pick, 0.0)) > 0.0:
			return pick
	var wg := _weights.duplicate()
	wg.erase("arch_rooms"); wg.erase("hole_field")
	return _pick_weighted(wg, h01(_seed, s.x, s.y, 9))

func _params_of_site(s: Vector2i, style: String) -> Dictionary:
	var k := s.x * 7919 + s.y * 104729
	return {
		"style": style,
		"key": k,
		"axis_x": h01(_seed, s.x, s.y, 11) < 0.5,
		"pitch": hr(_seed, s.x, s.y, 12, 0.0, 1.0),
		"thick": hr(_seed, s.x, s.y, 13, 0.0, 1.0),
		"phase": hr(_seed, s.x, s.y, 14, 0.0, 100.0),
		"lp": hr(_seed, s.x, s.y, 15, 2.5, 4.4),       # pas des dalles lumineuses
		"lph": hr(_seed, s.x, s.y, 16, 0.0, 4.0),      # decalage des dalles
	}

# ------------------------------------------------------------------ entree
func generate(r: Rng, weights: Dictionary, reserved_m: Array, world_seed: int, wx: float, wz: float, light_rates: Dictionary) -> void:
	_seed = world_seed
	_ox = wx
	_oz = wz
	_weights = weights
	reserved = reserved_m
	blocks.clear(); doors.clear(); lintels.clear(); zones.clear(); lights.clear()
	holes.clear(); hole_mats.clear()
	_tile_zone.clear(); _zone_params.clear()
	var site_index := {}
	for tj in NT:
		for ti in NT:
			var s := zone_site_at(_ox + (ti + 0.5) * TILE, _oz + (tj + 0.5) * TILE)
			var key := "%d,%d" % [s.x, s.y]
			if not site_index.has(key):
				site_index[key] = zones.size()
				var st := _style_of_site(s)
				zones.append({"site": s, "style": st, "tiles": 0})
				_zone_params.append(_params_of_site(s, st))
			var zi: int = site_index[key]
			zones[zi]["tiles"] = int(zones[zi]["tiles"]) + 1
			_tile_zone.append(zi)
	for zi in zones.size():
		_build_zone(zi, r)
	debug_before = blocks.size()
	_ensure_connected()
	for zi in zones.size():
		_zone_lights(zi, light_rates)
	_zh_cache.clear()
	_compute_tile_h()
	for z in zones:
		z["h"] = zone_ceiling(z["site"])

# ------------------------------------------------------------------ masque de zone
func _zone_at_local(x: float, z: float) -> int:
	var ti := clampi(int(floor(x / TILE)), 0, NT - 1)
	var tj := clampi(int(floor(z / TILE)), 0, NT - 1)
	return _tile_zone[ti + tj * NT]

# coupe un segment (le long d'un axe) en morceaux restant dans la zone zi et dans le chunk
func _line_in_zone(zi: int, a: float, b: float, at: float, along_x: bool, thick: float, kind: String = "wall") -> void:
	a = maxf(a, 0.0)
	b = minf(b, SPAN)
	if at < -thick or at > SPAN + thick or b - a < 0.2:
		return
	var step := 0.5
	var t := a
	var run_start := -1.0
	var atc := clampf(at, 0.0, SPAN - 0.01)
	while t < b:
		var probe := minf(t + step * 0.5, b - 0.001)
		var inside := (_zone_at_local(probe, atc) if along_x else _zone_at_local(atc, probe)) == zi
		if inside and run_start < 0.0:
			# entree dans la zone : recul aleatoire (ancre monde) pour casser la trame des tuiles
			run_start = t if t <= a else t + _zone_cut(t, at, along_x, 1)
		elif not inside and run_start >= 0.0:
			_emit_run(run_start, t - _zone_cut(t, at, along_x, 2), at, along_x, thick, kind)
			run_start = -1.0
		t += step
	if run_start >= 0.0:
		_emit_run(run_start, b, at, along_x, thick, kind)

# decalage deterministe (monde) d'une extremite de mur coupee par une frontiere de zone
func _zone_cut(t: float, at: float, along_x: bool, salt: int) -> float:
	var wa := (t + _ox) if along_x else (t + _oz)
	var wb := (at + _oz) if along_x else (at + _ox)
	return hr(_seed, int(round(wa * 2.0)), int(round(wb * 10.0)), 7700 + salt, 0.15, 1.6)

func _emit_run(s0: float, s1: float, at: float, along_x: bool, thick: float, kind: String) -> void:
	if s1 - s0 <= 0.3:
		return
	if along_x:
		_add((s0 + s1) * 0.5, at, s1 - s0, thick, kind)
	else:
		_add(at, (s0 + s1) * 0.5, thick, s1 - s0, kind)

# ------------------------------------------------------------------ primitives
func _rect_of(b: Dictionary, pad: float = 0.0) -> Rect2:
	var w: float = b["w"]
	var d: float = b["d"]
	var rot: float = b.get("rot", 0.0)
	if absf(rot) > 0.001:
		var c := absf(cos(rot)); var s := absf(sin(rot))
		var ww := w * c + d * s
		var dd := w * s + d * c
		w = ww; d = dd
	return Rect2(float(b["x"]) - w * 0.5 - pad, float(b["z"]) - d * 0.5 - pad, w + pad * 2.0, d + pad * 2.0)

func _hits_reserved(rc: Rect2) -> bool:
	for rr in reserved:
		if (rr as Rect2).intersects(rc):
			return true
	return false

func _add(x: float, z: float, w: float, d: float, kind: String = "wall", rot: float = 0.0, clearance: float = -1.0) -> bool:
	# decoupe au bord du chunk (les blocs tournes doivent tenir entierement dedans)
	if absf(rot) < 0.001:
		var x0 := maxf(x - w * 0.5, 0.0)
		var x1 := minf(x + w * 0.5, SPAN)
		var z0 := maxf(z - d * 0.5, 0.0)
		var z1 := minf(z + d * 0.5, SPAN)
		if x1 - x0 < 0.12 or z1 - z0 < 0.12:
			return false
		x = (x0 + x1) * 0.5; z = (z0 + z1) * 0.5; w = x1 - x0; d = z1 - z0
	var b := {"x": x, "z": z, "w": w, "d": d, "rot": rot, "kind": kind}
	var rc := _rect_of(b)
	if absf(rot) > 0.001 and (rc.position.x < 0.2 or rc.position.y < 0.2 or rc.end.x > SPAN - 0.2 or rc.end.y > SPAN - 0.2):
		return false
	if _hits_reserved(rc.grow(0.6)):
		return false
	if clearance > 0.0:
		var g := rc.grow(clearance)
		for o in blocks:
			if _rect_of(o).intersects(g):
				return false
	blocks.append(b)
	return true

func _lx(wx: float) -> float: return wx - _ox
func _lz(wz: float) -> float: return wz - _oz

# ------------------------------------------------------------------ styles
func _build_zone(zi: int, r: Rng) -> void:
	var p: Dictionary = _zone_params[zi]
	match str(p["style"]):
		"block_maze": _st_block_maze(zi, p)
		"stagger": _st_lines(zi, p, false)
		"long_corridor": _st_lines(zi, p, true)
		"pillar_field": _st_pillars(zi, p)
		"jog_rooms": _st_rooms(zi, p)
		"closets": _st_closets(zi, p)
		"void": _st_void(zi, p)
		"diagonal": _st_diagonal(zi, p)
		"arch_rooms": _st_arches(zi, p)
		"hole_field": _st_holes(zi, p)

# ARCH VARIATION (canon L0) : murs pales perces d'arches, salles de transition et
# impasses ; geometrie stable. Grille monde irreguliere de 4 a 9 m, 1 ou 2 arches par mur
func _st_arches(zi: int, p: Dictionary) -> void:
	var k: int = p["key"] + 400
	var xs := _irregular_lines(k + 1, _ox - 12.0, _ox + SPAN + 12.0, 4.0, 9.0)
	var zs := _irregular_lines(k + 2, _oz - 12.0, _oz + SPAN + 12.0, 4.0, 9.0)
	var th := lerpf(0.28, 0.5, float(p["thick"]))
	for ii in xs.size():
		for jj in range(zs.size() - 1):
			_arch_edge(zi, k, false, xs[ii], zs[jj], zs[jj + 1], th)
	for jj in zs.size():
		for ii in range(xs.size() - 1):
			_arch_edge(zi, k, true, zs[jj], xs[ii], xs[ii + 1], th)

func _arch_edge(zi: int, k: int, along_x: bool, at_w: float, s0_w: float, s1_w: float, th: float) -> void:
	var hid := int(at_w * 10.0)
	var hb := int(s0_w * 10.0)
	if h01(_seed, hid, hb, k + 20) < 0.15:
		return
	var at := (at_w - _oz) if along_x else (at_w - _ox)
	var s0 := (s0_w - _ox) if along_x else (s0_w - _oz)
	var s1 := (s1_w - _ox) if along_x else (s1_w - _oz)
	var L := s1 - s0
	var n_open := 1 if L < 6.5 else 2
	var cuts: Array = [s0]
	for o in n_open:
		var ow := hr(_seed, hid, hb, k + 30 + o, 1.6, 2.6)
		var seg0 := s0 + L * float(o) / n_open
		var seg1 := s0 + L * float(o + 1) / n_open
		if seg1 - seg0 < ow + 1.0:
			continue
		var oc := lerpf(seg0 + 0.5 + ow * 0.5, seg1 - 0.5 - ow * 0.5, h01(_seed, hid, hb, k + 40 + o))
		cuts.append(oc - ow * 0.5); cuts.append(oc + ow * 0.5)
		var lx := oc if along_x else at
		var lz := at if along_x else oc
		if lx > 0.3 and lz > 0.3 and lx < SPAN - 0.3 and lz < SPAN - 0.3 and _zone_at_local(lx, lz) == zi:
			lintels.append({"x": lx, "z": lz, "w": (ow if along_x else th), "d": (th if along_x else ow), "arch": true})
	cuts.append(s1)
	var i := 0
	while i + 1 < cuts.size():
		_line_in_zone(zi, cuts[i], cuts[i + 1], at, along_x, th, "arch_wall")
		i += 2

# HOLE VARIATION (canon L0 / Pitfalls Kane Pixels, regle 15) : matrices de 2x2 a 5x5
# fosses carrees de 1,8-2,5 m separees de margelles de 0,45-0,70 m, noir absolu au fond
func _st_holes(zi: int, p: Dictionary) -> void:
	var k: int = p["key"] + 700
	var pitch := 15.0
	var ph: float = p["phase"]
	var i0 := int(floor((_ox - ph) / pitch)) - 1
	var i1 := int(ceil((_ox + SPAN - ph) / pitch))
	var j0 := int(floor((_oz - ph) / pitch)) - 1
	var j1 := int(ceil((_oz + SPAN - ph) / pitch))
	for i in range(i0, i1 + 1):
		for j in range(j0, j1 + 1):
			if h01(_seed, i, j, k + 1) > 0.6:
				continue
			var n := int(hr(_seed, i, j, k + 2, 2.0, 5.99))
			var m := int(hr(_seed, i, j, k + 3, 2.0, 5.99))
			var s := hr(_seed, i, j, k + 4, 1.8, 2.5)
			var mg := hr(_seed, i, j, k + 5, 0.45, 0.70)
			var W := n * s + (n + 1) * mg
			var D := m * s + (m + 1) * mg
			var x0 := _lx(ph + i * pitch + hr(_seed, i, j, k + 6, 0.0, maxf(0.1, pitch - W)))
			var z0 := _lz(ph + j * pitch + hr(_seed, i, j, k + 7, 0.0, maxf(0.1, pitch - D)))
			var rc := Rect2(x0, z0, W, D)
			if x0 < 0.6 or z0 < 0.6 or rc.end.x > SPAN - 0.6 or rc.end.y > SPAN - 0.6:
				continue
			var ok := true
			for c in [rc.position, Vector2(rc.end.x, z0), Vector2(x0, rc.end.y), rc.end, rc.get_center()]:
				if _zone_at_local(clampf(c.x, 0, SPAN - 0.01), clampf(c.y, 0, SPAN - 0.01)) != zi:
					ok = false
			if not ok or _hits_reserved(rc.grow(1.5)):
				continue
			for hm in hole_mats:
				if Rect2(hm["x"], hm["z"], hm["w"], hm["d"]).grow(1.5).intersects(rc):
					ok = false
			if not ok:
				continue
			hole_mats.append({"x": x0, "z": z0, "w": W, "d": D, "n": n, "m": m, "s": s, "mg": mg})
			for a in n:
				for b in m:
					holes.append({"x": x0 + mg + a * (s + mg), "z": z0 + mg + b * (s + mg), "w": s, "d": s})
	# quelques fragments de murs isoles, jamais au bord des fosses
	for t in _zone_tiles(zi):
		if h01(_seed, t.x, t.y, k + 20) > 0.10:
			continue
		var L := hr(_seed, t.x, t.y, k + 21, 1.5, 6.0)
		var th := hr(_seed, t.x, t.y, k + 22, 0.3, 1.0)
		var lx := _lx((t.x + 0.5) * TILE)
		var lz := _lz((t.y + 0.5) * TILE)
		var ax := h01(_seed, t.x, t.y, k + 23) < 0.5
		var w := L if ax else th
		var d := th if ax else L
		var br := Rect2(lx - w * 0.5, lz - d * 0.5, w, d)
		var clear := true
		for hm in hole_mats:
			if Rect2(hm["x"], hm["z"], hm["w"], hm["d"]).grow(1.4).intersects(br):
				clear = false
		if clear:
			_add(lx, lz, w, d, "wall", 0.0, 2.0)

func in_hole(x: float, z: float, margin: float = 0.0) -> bool:
	for hm in hole_mats:
		if Rect2(hm["x"], hm["z"], hm["w"], hm["d"]).grow(margin).has_point(Vector2(x, z)):
			return true
	return false

# tuiles de 6 m de la zone, en coordonnees monde (pour les styles "par tuile")
func _zone_tiles(zi: int) -> Array:
	var out: Array = []
	for tj in NT:
		for ti in NT:
			if _tile_zone[ti + tj * NT] == zi:
				out.append(Vector2i(int(round(_ox / TILE)) + ti, int(round(_oz / TILE)) + tj))
	return out

# « randomly segmented rooms, hallways » (wiki L0) : trame monde irreguliere de cloisons fines.
# Chaque arete de la trame porte un mur avec une probabilite pw ; la plupart des murs sont
# incomplets (bouts rognes), ce qui donne des salles ouvertes les unes sur les autres et des
# couloirs improvises, sans grille visible. Quelques massifs (gaines, poteaux noyes) aux noeuds.
func _st_block_maze(zi: int, p: Dictionary) -> void:
	var k: int = p["key"]
	var xs := _irregular_lines(k + 1, _ox - 12.0, _ox + SPAN + 12.0, 2.8, 5.5)
	var zs := _irregular_lines(k + 2, _oz - 12.0, _oz + SPAN + 12.0, 2.8, 5.5)
	var th0 := lerpf(0.18, 0.34, float(p["thick"]))
	var pw := lerpf(0.42, 0.56, float(p["pitch"]))
	# murs paralleles a z, poses sur les lignes x
	for ii in xs.size():
		for jj in range(zs.size() - 1):
			_maze_edge(zi, k, xs[ii], zs[jj], zs[jj + 1], false, th0, pw)
	# murs paralleles a x, poses sur les lignes z
	for jj in zs.size():
		for ii in range(xs.size() - 1):
			_maze_edge(zi, k, zs[jj], xs[ii], xs[ii + 1], true, th0, pw)
	# massifs aux noeuds
	for ii in xs.size():
		for jj in zs.size():
			var hx := int(round(float(xs[ii]) * 10.0))
			var hz := int(round(float(zs[jj]) * 10.0))
			if h01(_seed, hx, hz, k + 40) >= 0.10:
				continue
			var lx := _lx(xs[ii]); var lz := _lz(zs[jj])
			if lx < 0.0 or lz < 0.0 or lx >= SPAN or lz >= SPAN or _zone_at_local(lx, lz) != zi:
				continue
			var m := hr(_seed, hx, hz, k + 41, 0.55, 1.15)
			_add(lx, lz, m * hr(_seed, hx, hz, k + 42, 0.8, 1.6), m, "wall")

func _maze_edge(zi: int, k: int, at_w: float, s0w: float, s1w: float, along_x: bool, th0: float, pw: float) -> void:
	var ha := int(round(at_w * 10.0)) + (500000 if along_x else 0)
	var hb := int(round(s0w * 10.0))
	if h01(_seed, ha, hb, k + 30) >= pw:
		return
	var L := s1w - s0w
	var a := s0w
	var b := s1w
	if h01(_seed, ha, hb, k + 31) < 0.62:
		a += L * hr(_seed, ha, hb, k + 32, 0.0, 0.42)
		b -= L * hr(_seed, ha, hb, k + 33, 0.0, 0.42)
	if b - a < 0.6:
		return
	var th := th0 * hr(_seed, ha, hb, k + 34, 0.85, 1.25)
	var at := (at_w - _oz) if along_x else (at_w - _ox)
	var o := _ox if along_x else _oz
	_line_in_zone(zi, a - o, b - o, at, along_x, th)

# ancienne version : masses epaisses isolees (conservee pour comparaison)
func _st_block_maze_legacy(zi: int, p: Dictionary) -> void:
	var k: int = p["key"]
	for t in _zone_tiles(zi):
		var n := int(hr(_seed, t.x, t.y, k + 1, 0.0, 2.99))
		for i in n:
			var long := hr(_seed, t.x, t.y, k + 10 + i, 0.8, 8.0)
			var thick := hr(_seed, t.x, t.y, k + 20 + i, 0.45, 2.6) if h01(_seed, t.x, t.y, k + 30 + i) < 0.7 else hr(_seed, t.x, t.y, k + 40 + i, 0.25, 0.45)
			var w := long; var d := thick
			if h01(_seed, t.x, t.y, k + 50 + i) < 0.5:
				w = thick; d = long
			var wx: float = (t.x + hr(_seed, t.x, t.y, k + 60 + i, 0.0, 1.0)) * TILE
			var wz: float = (t.y + hr(_seed, t.x, t.y, k + 70 + i, 0.0, 1.0)) * TILE
			var lx := _lx(wx); var lz := _lz(wz)
			if _zone_at_local(clampf(lx, 0, SPAN - 0.01), clampf(lz, 0, SPAN - 0.01)) != zi:
				continue
			if _add(lx, lz, w, d, "wall", 0.0, CLEAR + hr(_seed, t.x, t.y, k + 80 + i, 0.0, 1.2)):
				if h01(_seed, t.x, t.y, k + 90 + i) < 0.28:
					var l2 := hr(_seed, t.x, t.y, k + 95 + i, 1.0, 3.6)
					var sg := 1.0 if h01(_seed, t.x, t.y, k + 96 + i) < 0.5 else -1.0
					if w > d:
						_add(lx + sg * (w * 0.5 - d * 0.5), lz + sg * (d * 0.5 + l2 * 0.5), d, l2)
					else:
						_add(lx + sg * (w * 0.5 + l2 * 0.5), lz + sg * (d * 0.5 - w * 0.5), l2, w)

# lignes de murs monde : couloirs a alcoves (stagger) ou couloirs interminables
func _st_lines(zi: int, p: Dictionary, corridor: bool) -> void:
	var k: int = p["key"]
	var ax: bool = p["axis_x"]           # les murs courent le long de x
	var pitch := lerpf(4.8, 9.0, float(p["pitch"])) if not corridor else lerpf(10.0, 17.0, float(p["pitch"]))
	var base_th := lerpf(0.3, 1.2, float(p["thick"]))
	var across0 := _oz if ax else _ox
	var along0 := _ox if ax else _oz
	var phase: float = p["phase"]
	var l_first := int(floor((across0 - phase - pitch * 2.0) / pitch))
	var l_last := int(ceil((across0 + SPAN - phase + pitch * 2.0) / pitch))
	for li in range(l_first, l_last + 1):
		var line_w := phase + li * pitch + hr(_seed, li, k, 1, -pitch * 0.22, pitch * 0.22)
		var th := base_th * hr(_seed, li, k, 2, 0.7, 1.4)
		if corridor:
			# epaisseur propre a l'archetype : bureaux = cloisons, sinon murs porteurs/gaines
			th = hr(_seed, li, k, 2, float(_weights.get("_corr_th_lo", 0.6)), float(_weights.get("_corr_th_hi", 2.2)))
		var cw := hr(_seed, li, k, 3, 1.5, 2.5)  # largeur du couloir (couloirs interminables)
		var Q := hr(_seed, li, k, 4, 4.0, 8.0)
		var m0 := int(floor((along0 - 12.0) / Q))
		var m1 := int(ceil((along0 + SPAN + 12.0) / Q))
		for m in range(m0, m1 + 1):
			# bornes partagees entre morceaux voisins -> murs contigus, jamais alignes sur une grille
			var s0 := m * Q + hr(_seed, li, m, k + 5, -1.4, 1.4)
			var s1 := (m + 1) * Q + hr(_seed, li, m + 1, k + 5, -1.4, 1.4)
			var roll := h01(_seed, li, m, k + 6)
			if roll < (0.27 if not corridor else 0.10):
				continue  # passage sans porte
			var off := hr(_seed, li, m, k + 7, -0.6, 0.6)
			var a := s0 - along0
			var b := s1 - along0
			if corridor:
				for side in [-1.0, 1.0]:
					var at: float = line_w - across0 + side * (cw * 0.5 + th * 0.5) + off * 0.3
					_line_in_zone(zi, a, b, at, ax, th)
			else:
				var at2 := line_w - across0 + off
				var pth := th * hr(_seed, li, m, k + 13, 0.5, 1.7) * (1.8 if roll > 0.9 else 1.0)
				_line_in_zone(zi, a, b, at2, ax, pth)
				# mur transversal vers la ligne suivante : alcoves et salles a moitie ouvertes
				if h01(_seed, li, m, k + 14) < 0.16:
					var cl := hr(_seed, li, m, k + 15, pitch * 0.35, pitch * 0.9)
					var cx := lerpf(a, b, h01(_seed, li, m, k + 16))
					var cth := hr(_seed, li, m, k + 17, 0.25, 0.9)
					_line_in_zone(zi, at2, at2 + cl, cx, not ax, cth)
				# saillie dans le couloir
				if h01(_seed, li, m, k + 8) < 0.42:
					var pj := hr(_seed, li, m, k + 9, 0.4, 1.4)
					var pw := hr(_seed, li, m, k + 10, 0.6, 2.2)
					var pc := lerpf(a, b, h01(_seed, li, m, k + 11))
					var sgn := 1.0 if h01(_seed, li, m, k + 12) < 0.5 else -1.0
					var pat := at2 + sgn * (th * 0.5 + pj * 0.5)
					_line_in_zone(zi, pc - pw * 0.5, pc + pw * 0.5, pat, ax, pj)

# halls a piliers : GRILLE PARFAITE (wiki L0 : « always appear in a lattice or grid pattern »,
# colonnes parfaitement espacees sur des kilometres ; rapport Gemini : trame de 6 m).
# La trame est ancree sur le macro-secteur : deux zones a piliers voisines du meme secteur
# partagent exactement la meme grille, donc le champ continue d'une zone a l'autre.
# Asymetrie rare (« after shifting ») : quelques piliers manquants ou deplaces.
func _st_pillars(zi: int, p: Dictionary) -> void:
	var site: Vector2i = zones[zi]["site"]
	var c := _site_pos(site.x, site.y)
	var sec := sector_at(c.x, c.y)
	var sk := _seed ^ 0x9111
	var s := lerpf(float(_weights.get("_pillar_lo", 3.6)), float(_weights.get("_pillar_hi", 7.2)), h01(sk, sec.x, sec.y, 1))
	var base := lerpf(float(_weights.get("_pillar_w_lo", 0.75)), float(_weights.get("_pillar_w_hi", 1.45)), h01(sk, sec.x, sec.y, 2))
	var phx := h01(sk, sec.x, sec.y, 3) * s
	var phz := h01(sk, sec.x, sec.y, 4) * s
	var k: int = sec.x * 7919 + sec.y * 104729 + 7000
	var i0 := int(floor((_ox - phx) / s)) - 1
	var i1 := int(ceil((_ox + SPAN - phx) / s)) + 1
	var j0 := int(floor((_oz - phz) / s)) - 1
	var j1 := int(ceil((_oz + SPAN - phz) / s)) + 1
	for i in range(i0, i1 + 1):
		for j in range(j0, j1 + 1):
			if h01(sk, i, j, k + 1) < 0.035:
				continue  # pilier manquant
			var wx := phx + i * s
			var wz := phz + j * s
			if h01(sk, i, j, k + 2) < 0.03:
				wx += hr(sk, i, j, k + 3, -0.28, 0.28) * s
				wz += hr(sk, i, j, k + 4, -0.28, 0.28) * s
			var lx := _lx(wx)
			var lz := _lz(wz)
			if lx < 0.0 or lz < 0.0 or lx >= SPAN or lz >= SPAN:
				continue
			if _zone_at_local(lx, lz) != zi:
				continue
			_add(lx, lz, base, base, "pillar")
			# rare cloison basse tendue jusqu'au pilier suivant
			if h01(sk, i, j, k + 5) < 0.025:
				if h01(sk, i, j, k + 6) < 0.5:
					_add(lx + s * 0.5, lz, s - base, 0.22)
				else:
					_add(lx, lz + s * 0.5, 0.22, s - base)

# ancienne version (gigue, tailles melees) conservee pour comparaison
func _st_pillars_legacy(zi: int, p: Dictionary) -> void:
	var k: int = p["key"]
	# trame propre a l'archetype (rapport 6.2 : bureaux grille ~6 m, entrepots travees 8-12 m)
	var s := lerpf(float(_weights.get("_pillar_lo", 3.6)), float(_weights.get("_pillar_hi", 7.2)), float(p["pitch"]))
	var base := lerpf(float(_weights.get("_pillar_w_lo", 0.75)), float(_weights.get("_pillar_w_hi", 1.45)), float(p["thick"]))
	var ph: float = p["phase"]
	var jit := s * 0.18
	var i0 := int(floor((_ox - ph) / s)) - 1
	var i1 := int(ceil((_ox + SPAN - ph) / s)) + 1
	var j0 := int(floor((_oz - ph) / s)) - 1
	var j1 := int(ceil((_oz + SPAN - ph) / s)) + 1
	for i in range(i0, i1 + 1):
		for j in range(j0, j1 + 1):
			if h01(_seed, i, j, k + 1) > 0.82:
				continue
			var lx := _lx(ph + i * s + hr(_seed, i, j, k + 2, -jit, jit))
			var lz := _lz(ph + j * s + hr(_seed, i, j, k + 3, -jit, jit))
			if lx < 0.0 or lz < 0.0 or lx >= SPAN or lz >= SPAN:
				continue
			if _zone_at_local(lx, lz) != zi:
				continue
			var sz := base * (hr(_seed, i, j, k + 4, 0.6, 1.9) if h01(_seed, i, j, k + 5) < 0.12 else hr(_seed, i, j, k + 6, 0.92, 1.08))
			var w := sz; var d := sz
			if h01(_seed, i, j, k + 7) < 0.12:
				w *= hr(_seed, i, j, k + 8, 1.5, 3.0)
			_add(lx, lz, w, d, "pillar")
			if h01(_seed, i, j, k + 9) < 0.05:
				_add(lx + s * 0.5, lz, s - sz, hr(_seed, i, j, k + 10, 0.25, 0.5))

# salles : grille MONDE irreguliere (pas cumules 3,5–9 m), murs a decrochements,
# chaque mur perce d'une ouverture ou d'une porte
func _st_rooms(zi: int, p: Dictionary) -> void:
	var k: int = p["key"]
	var xs := _irregular_lines(k + 1, _ox - 12.0, _ox + SPAN + 12.0, 3.5, 9.5)
	var zs := _irregular_lines(k + 2, _oz - 12.0, _oz + SPAN + 12.0, 3.5, 9.5)
	var th_base := lerpf(0.2, 0.55, float(p["thick"]))
	# murs paralleles a z (sur les lignes x), entre deux lignes z
	for ii in xs.size():
		for jj in range(zs.size() - 1):
			_room_edge(zi, k, ii, jj, false, xs[ii], zs[jj], zs[jj + 1], th_base)
	for jj in zs.size():
		for ii in range(xs.size() - 1):
			_room_edge(zi, k, ii + 1000, jj, true, zs[jj], xs[ii], xs[ii + 1], th_base)

func _irregular_lines(key: int, from_w: float, to_w: float, lo: float, hi: float) -> Array:
	# suite deterministe de positions monde : ancre tous les 64 m, pas aleatoires entre
	var out: Array = []
	var anchor := int(floor(from_w / 64.0))
	var pos := anchor * 64.0
	var idx := 0
	while pos < to_w:
		if pos >= from_w:
			out.append(pos)
		pos += hr(_seed, anchor, idx, key, lo, hi)
		idx += 1
		if pos >= (anchor + 1) * 64.0:
			anchor += 1
			pos = anchor * 64.0
			idx = 0
	return out

func _room_edge(zi: int, k: int, a: int, b: int, along_x: bool, at_w: float, s0_w: float, s1_w: float, th_base: float) -> void:
	var hid := int(at_w * 10.0)
	var hb := int(s0_w * 10.0)
	if h01(_seed, hid, hb, k + 20) < 0.22:
		return  # mur absent : salles fusionnees en formes en L / U
	var th := th_base * hr(_seed, hid, hb, k + 21, 0.8, 1.3)
	var at := (at_w - _oz) if along_x else (at_w - _ox)
	var s0 := (s0_w - _ox) if along_x else (s0_w - _oz)
	var s1 := (s1_w - _ox) if along_x else (s1_w - _oz)
	var L := s1 - s0
	# decrochement : la deuxieme moitie du mur est decalee
	var jog := hr(_seed, hid, hb, k + 22, -1.1, 1.1) if h01(_seed, hid, hb, k + 23) < 0.35 else 0.0
	var mid := s0 + L * hr(_seed, hid, hb, k + 24, 0.35, 0.65)
	# ouverture
	var ow := hr(_seed, hid, hb, k + 25, 1.0, 2.4)
	var is_door := h01(_seed, hid, hb, k + 26) < 0.35 and th < 0.45 and L > 2.6
	if is_door:
		ow = 1.18
	var oc := lerpf(s0 + 0.5 + ow * 0.5, s1 - 0.5 - ow * 0.5, h01(_seed, hid, hb, k + 27))
	if L < ow + 1.2:
		_line_in_zone(zi, s0, s1, at, along_x, th)
		return
	var oa := oc - ow * 0.5
	var ob := oc + ow * 0.5
	var segs: Array = [[s0, oa], [ob, s1]]
	for sg in segs:
		var a0: float = sg[0]
		var a1: float = sg[1]
		if a1 - a0 < 0.2:
			continue
		if jog != 0.0 and a0 < mid and a1 > mid:
			_line_in_zone(zi, a0, mid, at, along_x, th)
			_line_in_zone(zi, mid, a1, at + jog, along_x, th)
			if along_x:
				_add(mid, at + jog * 0.5, th, absf(jog) + th)
			else:
				_add(at + jog * 0.5, mid, absf(jog) + th, th)
		else:
			var aat := at + (jog if a0 >= mid else 0.0)
			_line_in_zone(zi, a0, a1, aat, along_x, th)
	if is_door and door_picker.is_valid():
		var dat := at + (jog if oc >= mid else 0.0)
		var dx := oc if along_x else dat
		var dz := dat if along_x else oc
		if dx > 0.8 and dz > 0.8 and dx < SPAN - 0.8 and dz < SPAN - 0.8 and _zone_at_local(dx, dz) == zi and not _hits_reserved(Rect2(dx - 1, dz - 1, 2, 2)):
			doors.append({"x": dx, "z": dz, "along_x": along_x, "door": int(door_picker.call()), "thick": th})
			lintels.append({"x": dx, "z": dz, "w": (ow if along_x else th), "d": (th if along_x else ow)})

# placards : bandes monde alternant couloir et rangee de cellules de largeurs inegales
func _st_closets(zi: int, p: Dictionary) -> void:
	var k: int = p["key"]
	var ax: bool = p["axis_x"]
	var across0 := _oz if ax else _ox
	var along0 := _ox if ax else _oz
	var bands := _irregular_lines(k + 3, across0 - 12.0, across0 + SPAN + 12.0, 1.6, 3.6)
	var th := lerpf(0.18, 0.32, float(p["thick"]))
	for bi in range(bands.size() - 1):
		var bw: float = bands[bi]
		var depth: float = bands[bi + 1] - bw
		if h01(_seed, int(bw * 10), k, 1) < 0.45:
			continue  # bande couloir
		var at_back := bw - across0
		var hbw := int(round(bw * 10.0))
		var cells := _irregular_lines(k + 4 + bi, along0 - 8.0, along0 + SPAN + 8.0, 1.9, 3.8)
		# la rangee est coupee en ilots de 2 a 5 cellules : entre deux ilots, un passage
		# traversant, et chaque ilot a son propre recul (le dos des placards n'est plus une regle)
		var group_left := 0
		var jog := 0.0
		var skip := false
		for ci in range(cells.size() - 1):
			var hc := int(round(float(cells[ci]) * 10.0))
			if group_left <= 0:
				group_left = int(hr(_seed, hc, hbw, k + 8, 2.0, 5.99))
				jog = hr(_seed, hc, hbw, k + 9, -0.55, 0.55)
				skip = h01(_seed, hc, hbw, k + 10) < 0.22   # trou d'un ilot entier
			group_left -= 1
			if skip:
				continue
			var c0: float = cells[ci] - along0
			var c1: float = cells[ci + 1] - along0
			var back := at_back + jog
			var last := group_left == 0
			# dos de la cellule (le dernier de l'ilot s'arrete court : passage)
			_line_in_zone(zi, c0, c1 - (hr(_seed, hc, hbw, k + 11, 0.9, 1.6) if last else 0.0), back, ax, th)
			if h01(_seed, hc, bi, k + 6) < 0.3:
				continue  # cellule double : pas de cloison
			# cloison de separation, longueur variable
			var reach := depth * hr(_seed, hc, bi, k + 5, 0.35, 1.0)
			var c := c0 + hr(_seed, hc, bi, k + 7, -0.25, 0.25)
			_line_in_zone(zi, back, back + reach, c, not ax, th)
			# facade partielle : certaines cellules ont un retour de mur cote couloir (vrai placard)
			if reach > depth * 0.8 and h01(_seed, hc, bi, k + 12) < 0.35:
				var fl := (c1 - c0) * hr(_seed, hc, bi, k + 13, 0.25, 0.45)
				_line_in_zone(zi, c, c + fl, back + reach, ax, th)

func _st_void(zi: int, p: Dictionary) -> void:
	var k: int = p["key"]
	for t in _zone_tiles(zi):
		if h01(_seed, t.x, t.y, k + 1) > 0.07:
			continue
		var L := hr(_seed, t.x, t.y, k + 2, 1.5, 8.0)
		var th := hr(_seed, t.x, t.y, k + 3, 0.25, 1.2)
		var lx := _lx((t.x + 0.5) * TILE)
		var lz := _lz((t.y + 0.5) * TILE)
		if h01(_seed, t.x, t.y, k + 4) < 0.5:
			_add(lx, lz, L, th, "wall", 0.0, 2.0)
		else:
			_add(lx, lz, th, L, "wall", 0.0, 2.0)

func _st_diagonal(zi: int, p: Dictionary) -> void:
	var k: int = p["key"]
	for t in _zone_tiles(zi):
		if h01(_seed, t.x, t.y, k + 1) > 0.22:
			continue
		var L := hr(_seed, t.x, t.y, k + 2, 3.5, 11.0)
		var th := hr(_seed, t.x, t.y, k + 3, 0.3, 0.9)
		var rot := deg_to_rad(hr(_seed, t.x, t.y, k + 4, 12.0, 68.0)) * (1.0 if h01(_seed, t.x, t.y, k + 5) < 0.5 else -1.0)
		_add(_lx((t.x + 0.5) * TILE), _lz((t.y + 0.5) * TILE), L, th, "wall", rot, 1.6)
		# quelques masses droites pour ne pas laisser un champ vide
		if h01(_seed, t.x, t.y, k + 6) < 0.3:
			_add(_lx((t.x + 0.2) * TILE), _lz((t.y + 0.8) * TILE), hr(_seed, t.x, t.y, k + 7, 0.8, 3.0), hr(_seed, t.x, t.y, k + 8, 0.8, 3.0), "wall", 0.0, CLEAR)

# ------------------------------------------------------------------ connectivite
func _cell_blocked_by(b: Dictionary, px: float, pz: float) -> bool:
	var rot: float = b.get("rot", 0.0)
	var dx := px - float(b["x"])
	var dz := pz - float(b["z"])
	if absf(rot) > 0.001:
		var c := cos(-rot); var s := sin(-rot)
		var lx := dx * c - dz * s
		var lz := dx * s + dz * c
		dx = lx; dz = lz
	return absf(dx) <= float(b["w"]) * 0.5 and absf(dz) <= float(b["d"]) * 0.5

func occupancy() -> PackedInt32Array:
	var occ := PackedInt32Array()
	occ.resize(G * G)
	occ.fill(-1)
	for bi in blocks.size():
		var b: Dictionary = blocks[bi]
		var rc := _rect_of(b)
		for i in range(maxi(0, int(floor(rc.position.x))), mini(G, int(ceil(rc.end.x)))):
			for j in range(maxi(0, int(floor(rc.position.y))), mini(G, int(ceil(rc.end.y)))):
				if _cell_blocked_by(b, i + 0.5, j + 0.5):
					occ[i + j * G] = bi
	return occ

func _components(occ: PackedInt32Array) -> PackedInt32Array:
	var comp := PackedInt32Array()
	comp.resize(G * G)
	comp.fill(-1)
	var cid := 0
	var stack: Array = []
	for start in G * G:
		if occ[start] != -1 or comp[start] != -1:
			continue
		comp[start] = cid
		stack.append(start)
		while not stack.is_empty():
			var c: int = stack.pop_back()
			var ci := c % G
			var cj := c / G
			for nb in [[ci + 1, cj], [ci - 1, cj], [ci, cj + 1], [ci, cj - 1]]:
				if nb[0] < 0 or nb[1] < 0 or nb[0] >= G or nb[1] >= G:
					continue
				var kk: int = nb[0] + nb[1] * G
				if occ[kk] == -1 and comp[kk] == -1:
					comp[kk] = cid
					stack.append(kk)
		cid += 1
	return comp

# une poche est "ouverte" si elle touche le bord du chunk (le voisin la prolonge) ;
# une poche fermee a l'interieur du chunk est percee en retirant le plus petit bloc qui la borde
var _occ := PackedInt32Array()

func _ensure_connected() -> void:
	for it in 10:
		var occ := occupancy()
		var comp := _components(occ)
		var on_border := {}
		for i in G:
			for kk in [i, i + (G - 1) * G, i * G, i * G + G - 1]:
				if comp[kk] >= 0:
					on_border[comp[kk]] = true
		# pour CHAQUE poche fermee : le plus petit bloc qui la borde
		var victim_of := {}
		var area_of := {}
		for kk in G * G:
			var cc := comp[kk]
			if cc < 0 or on_border.has(cc):
				continue
			var ci := kk % G
			var cj := kk / G
			for nb in [[ci + 1, cj], [ci - 1, cj], [ci, cj + 1], [ci, cj - 1]]:
				if nb[0] < 0 or nb[1] < 0 or nb[0] >= G or nb[1] >= G:
					continue
				var bi: int = occ[nb[0] + nb[1] * G]
				if bi >= 0:
					var ar: float = float(blocks[bi]["w"]) * float(blocks[bi]["d"])
					if ar < float(area_of.get(cc, INF)):
						area_of[cc] = ar
						victim_of[cc] = bi
		if victim_of.is_empty():
			_occ = occ
			return
		var victims: Array = []
		for cc2 in victim_of:
			if not victims.has(victim_of[cc2]):
				victims.append(victim_of[cc2])
		victims.sort()
		victims.reverse()
		for v in victims:
			blocks.remove_at(int(v))
	_occ = occupancy()

# ------------------------------------------------------------------ eclairage par zone (monde)
func is_free_point(x: float, z: float, margin: float = 0.0) -> bool:
	if in_hole(x, z, maxf(margin, 0.3)):
		return false
	# rapide : grille d'occupation 1 m (marge arrondie a la cellule)
	if _occ.size() == G * G and margin > 0.0:
		var r := int(ceil(margin))
		var ci := int(floor(x))
		var cj := int(floor(z))
		for i in range(ci - r, ci + r + 1):
			for j in range(cj - r, cj + r + 1):
				if i >= 0 and j >= 0 and i < G and j < G and _occ[i + j * G] != -1:
					if Vector2(i + 0.5, j + 0.5).distance_to(Vector2(x, z)) <= margin + 0.71:
						return false
		return true
	for b in blocks:
		if margin > 0.0:
			if _rect_of(b, margin).has_point(Vector2(x, z)):
				return false
		elif _cell_blocked_by(b, x, z):
			return false
	return true

func _zone_lights(zi: int, rates: Dictionary) -> void:
	var p: Dictionary = _zone_params[zi]
	var s: float = p["lp"]
	if str(p["style"]) in ["pillar_field", "void"]:
		s = minf(s, 3.0)
	var ph: float = p["lph"]
	var dead: float = rates.get("dead", 0.06)
	var flick: float = rates.get("flicker", 0.07)
	var all_off: bool = rates.get("off", false)
	var k: int = p["key"]
	var i0 := int(floor((_ox - ph) / s))
	var i1 := int(ceil((_ox + SPAN - ph) / s))
	var j0 := int(floor((_oz - ph) / s))
	var j1 := int(ceil((_oz + SPAN - ph) / s))
	for i in range(i0, i1 + 1):
		for j in range(j0, j1 + 1):
			var lx := _lx(ph + i * s)
			var lz := _lz(ph + j * s)
			if lx < 0.3 or lz < 0.3 or lx > SPAN - 0.3 or lz > SPAN - 0.3:
				continue
			if _zone_at_local(lx, lz) != zi:
				continue
			if not is_free_point(lx, lz, 0.7) or h01(_seed, i, j, k + 50) > 0.93:
				continue
			var st := 2
			var q := h01(_seed, i, j, k + 51)
			# Blackout Zones (canon L0) : poches de plusieurs dizaines de metres sans aucune lumiere,
			# bordees d'une frange de neons agonisants
			var bo := macro_noise(_seed + 991, ph + i * s, ph + j * s, 55.0)
			if all_off or bo > 0.80: st = 0
			elif bo > 0.74 and q < 0.5: st = 1
			elif q < dead: st = 0
			elif q < dead + flick: st = 1
			lights.append([lx, lz, st])
