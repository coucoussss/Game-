# Level0Gen.gd — generateur multi-archetypes deterministe pour les 616 niveaux.
# Contrat de donnees pures (aucun nœud Godot). Deux axes de variete independants :
#  - le PLAN du chunk (hall a piliers, couloirs paralleles, salles subdivisees,
#    labyrinthe dense, standard) : ce qui casse la repetition d'un chunk a l'autre ;
#  - la TOPOLOGIE 3D rare (mezzanine, fosse, puits Pitfalls, tunnel rond), placee a
#    une position ALEATOIRE dans le chunk (plus aucune coordonnee fixe).
# Fidelite canon (analyse Kane Pixels, canon/analyse_video_kane_pixels.md) :
# Level 0 = halls jaunes, piliers, dalles lumineuses carrees ; jamais de toboggan
# hors des Poolrooms ; aucune topologie forcee au point d'apparition.
class_name Level0Gen
extends RefCounted

const CELLS: int = 12
const CELL: float = 4.0
const SPAWN_CLEAR := Rect2i(3, 2, 3, 3)  # cellules libres autour du point d'apparition (chunk 0,0)

var universe_seed: int = 0
var level_id: String = "0"
var laws: Laws

func _init(u_seed: int, lvl: String = "0") -> void:
	universe_seed = u_seed
	level_id = lvl
	laws = Laws.for_level(lvl)

func chunk_span() -> float:
	return CELLS * CELL

var _grammar_gen: BkrGrammarGen = null
var _canon_gen: BkrCanonGen = null

# couche 4 du rapport (core/CanonGen.gd) ajoutee a chaque chunk, quelle que soit la grammaire
func generate(cx: int, cy: int) -> Dictionary:
	var data := _generate_base(cx, cy)
	if _canon_gen == null:
		_canon_gen = BkrCanonGen.new(self)
	data["canon"] = _canon_gen.augment(data)
	return data

func _generate_base(cx: int, cy: int) -> Dictionary:
	# niveaux autres que bureaux/entrepots : grammaire spatiale du rapport (core/GrammarGen.gd)
	if BkrGrammarGen.handles(laws.grammar):
		if _grammar_gen == null:
			_grammar_gen = BkrGrammarGen.new(self)
		return _grammar_gen.generate(cx, cy)
	var rw := Seeds.chunk_rng(universe_seed, level_id, cx, cy, "walls")
	var rl := Seeds.chunk_rng(universe_seed, level_id, cx, cy, "lights")
	var rp := Seeds.chunk_rng(universe_seed, level_id, cx, cy, "props")
	var rd := Seeds.chunk_rng(universe_seed, level_id, cx, cy, "doors")
	var ri := Seeds.chunk_rng(universe_seed, level_id, cx, cy, "items")
	var rt := Seeds.chunk_rng(universe_seed, level_id, cx, cy, "topology3d")
	var ry := Seeds.chunk_rng(universe_seed, level_id, cx, cy, "layout")

	var arch := laws.archetype
	var topo := _pick_topology(rt, arch, cx, cy)
	var layout := _pick_layout(ry, arch)
	var tp := _topology_params(rt, topo, arch)
	var reserved: Array = tp["reserved"]
	if cx == 0 and cy == 0:
		reserved.append(SPAWN_CLEAR)
	# Manila Room (rapport Gemini 2.2 / 8) : sanctuaire carre au papier peint beige,
	# seule source d'eau d'amande du Level 0 ; ~12 % de chances cumulees de la croiser
	# avant de quitter le niveau (regle 18, calibre et mesure dans Tests.gd).
	var manila := Rect2()
	if level_id == "0" and topo == "standard" and not (cx == 0 and cy == 0) \
			and Seeds.chunk_rng(universe_seed, level_id, cx, cy, "manila").chance(MANILA_P):
		var rm := Seeds.chunk_rng(universe_seed, level_id, cx, cy, "manila_pos")
		var mi := Vector2i(rm.range_i(1, CELLS - 4), rm.range_i(1, CELLS - 4))
		reserved.append(Rect2i(mi, Vector2i(3, 3)))
		manila = Rect2(mi.x * CELL + 1.5, mi.y * CELL + 1.5, 9.0, 9.0)

	var walls: Array = []
	var headers: Array = []
	var pillars: Array = []
	var occupied := {}

	# ---------------------------------------------------------------- plan libre (defaut)
	# La grande majorite des chunks n'utilise plus la grille : masses de murs libres,
	# zones de styles differents, region mondiale coherente (core/PlanGen.gd).
	var plan: BkrPlanGen = null
	if _use_freeform(ry, arch):
		layout = "freeform"
		plan = BkrPlanGen.new()
		plan.ceil_base = laws.ceiling_height
		# moins de portes qu'avec la grille : les portes de seuil y sont un peu plus probables
		plan.door_picker = func() -> int: return 2 if rd.chance(0.06) else _pick_door_type(rd, arch)
		var res_m: Array = []
		for rr in reserved:
			var ri2 := rr as Rect2i
			res_m.append(Rect2(Vector2(ri2.position) * CELL, Vector2(ri2.size) * CELL))
		plan.generate(rw, _style_weights(arch), res_m, Seeds.level_seed(universe_seed, level_id),
			cx * CELLS * CELL, cy * CELLS * CELL, _light_rates(arch))

	# ---------------------------------------------------------------- plan des murs (grille)
	match ("none" if plan != null else layout):
		"none":
			pass
		"rooms":
			_layout_rooms(rw, rd, arch, reserved, occupied, walls, headers)
		"corridors":
			_layout_corridors(rw, rd, arch, reserved, occupied, walls, headers)
		"open_hall":
			_layout_runs(rw, rd, arch, reserved, occupied, walls, headers, 1, 3)
		"maze":
			_layout_runs(rw, rd, arch, reserved, occupied, walls, headers, 15, 21)
		_:
			var mn := 9
			var mx := 13
			if arch in ["pipe_corridors", "electrical_brick", "lights_out"]:
				mn = 13; mx = 18
			elif arch == "concrete_warehouse":
				mn = 3; mx = 6
			elif arch == "poolrooms":
				mn = 5; mx = 8
			_layout_runs(rw, rd, arch, reserved, occupied, walls, headers, mn, mx)

	# ---------------------------------------------------------------- piliers
	if plan != null:
		pass  # les piliers font partie des masses du plan libre
	elif arch == "concrete_warehouse":
		for px in range(2, CELLS, 4):
			for pz in range(2, CELLS, 4):
				if not _is_reserved(reserved, px, pz):
					pillars.append([px, pz])
	elif layout == "open_hall":
		# Hall a piliers facon Kane Pixels : grille lache, decalee, avec des trous
		var stepp := rp.range_i(2, 3)
		var off := rp.range_i(0, 1)
		for px in range(off + 1, CELLS - 1, stepp):
			for pz in range(off + 1, CELLS - 1, stepp):
				if rp.chance(0.78) and not _is_reserved(reserved, px, pz):
					pillars.append([px, pz])
	else:
		var n_pil := rp.range_i(0, 3) if layout in ["corridors", "rooms"] else rp.range_i(2, 6)
		if arch == "poolrooms":
			n_pil = rp.range_i(4, 8)
		for i in n_pil:
			var cpx := rp.range_i(0, CELLS - 1)
			var cpz := rp.range_i(0, CELLS - 1)
			if not _is_reserved(reserved, cpx, cpz):
				pillars.append([cpx, cpz])

	# ---------------------------------------------------------------- dalles lumineuses
	var lights: Array = []
	var dense := layout == "open_hall" and arch in ["yellow_office", "empty_office"]
	var step := 2 if dense else (3 if arch not in ["concrete_warehouse", "urban"] else 4)
	var l_off := rl.range_i(0, 1) if dense else 1
	# poche d'ombre rare : un secteur dont les dalles sont mortes (panne locale)
	var dark_c := Vector2(-99, -99)
	var dark_r := 0.0
	if arch in ["yellow_office", "empty_office"] and rl.chance(0.12):
		dark_c = Vector2(rl.range_f(1.0, CELLS - 1.0), rl.range_f(1.0, CELLS - 1.0))
		dark_r = rl.range_f(2.0, 4.5)
	var lights_m: Array = plan.lights if plan != null else []
	for lx in (range(l_off, CELLS, step) if plan == null else []):
		for lz in range(l_off, CELLS, step):
			var near_wall := occupied.has("%d,%d,0" % [lx, lz]) or occupied.has("%d,%d,1" % [lx, lz])
			var st := 2
			var r := rl.next_float()
			if laws.light_level <= 0.02 or arch == "lights_out":
				st = 0
			elif Vector2(lx, lz).distance_to(dark_c) < dark_r:
				st = 0 if r < 0.85 else 1
			elif arch in ["pipe_corridors", "electrical_brick", "cavern"]:
				if r < 0.24: st = 0
				elif r < 0.48: st = 1
			elif arch == "concrete_warehouse":
				if r < 0.25: st = 0
				elif r < 0.42: st = 1
			else:
				# Level 0 canon : la grande majorite allumee, quelques defaillances
				if r < 0.06 or (near_wall and r < 0.16): st = 0
				elif r < 0.13: st = 1
			lights.append([lx, lz, st])

	# ---------------------------------------------------------------- humidite
	var damp: Array = []
	var n_damp := rp.range_i(1, 4) if laws.water_height <= 0.01 else 0
	for i in n_damp:
		damp.append([rp.range_f(2.0, CELLS * CELL - 2.0), rp.range_f(2.0, CELLS * CELL - 2.0), rp.range_f(1.1, 2.8)])

	# ---------------------------------------------------------------- tuyauteries
	var pipes: Array = []
	if laws.pipe_density > 0.05:
		for w in walls:
			if ri.chance(laws.pipe_density * 0.65):
				pipes.append({"cx": w["cx"], "cz": w["cz"], "dir": w["dir"], "steam": ri.chance(0.18)})

	# ---------------------------------------------------------------- plateformes (eau)
	var platforms: Array = []
	if laws.water_height > 0.05:
		var n_plat := ri.range_i(2, 4)
		for i in n_plat:
			platforms.append({
				"x": ri.range_f(6.0, CELLS * CELL - 6.0),
				"z": ri.range_f(6.0, CELLS * CELL - 6.0),
				"w": ri.range_f(4.0, 9.0),
				"d": ri.range_f(4.0, 9.0),
				"h": laws.water_height + 0.18,
			})

	# ---------------------------------------------------------------- butin canonique
	var items: Array = []
	if ri.chance(laws.supply_density):
		var grammar := _grammar_of(arch)
		var n_it := ri.range_i(1, 3 if laws.supply_density > 0.45 else 1)
		for i in n_it:
			var ix := ri.range_f(3.0, CELLS * CELL - 3.0)
			var iz := ri.range_f(3.0, CELLS * CELL - 3.0)
			var kind := "crate" if (arch == "concrete_warehouse" and ri.chance(0.35)) else Items.pick_kind(ri, grammar, laws.danger)
			if level_id == "0" and kind == "almond_water":
				continue  # au Level 0, l'eau d'amande n'existe que dans la Manila Room
			items.append({"id": "%d_%d_%d" % [cx, cy, i], "x": ix, "z": iz, "kind": kind})

	# ---------------------------------------------------------------- mobilier
	var pit_cells: Dictionary = tp["pit_cells"]
	var furniture: Array = []
	var n_furn := rt.range_i(1, 4) if arch not in ["lights_out", "cavern"] else rt.range_i(0, 1)
	for f_i in n_furn:
		var fx := rt.range_f(6.0, CELLS * CELL - 6.0)
		var fz := rt.range_f(6.0, CELLS * CELL - 6.0)
		var fci := int(fx / CELL)
		var fcj := int(fz / CELL)
		if pit_cells.has("%d,%d" % [fci, fcj]) or _is_reserved(reserved, fci, fcj):
			continue
		var fkind := _pick_furniture(rt, arch)
		if fkind != "":
			var fe := {"kind": fkind, "x": fx, "y": maxf(0.0, laws.water_height), "z": fz, "yaw": rt.range_i(0, 3)}
			# homotheties Kane Pixels (Gemini 8) : 3-5 % des meubles etires (scaleY 1,6-2,4)
			# ou enfonces de 15-45 % dans le sol
			var hr := rt.next_float()
			if hr < 0.02:
				fe["sy"] = rt.range_f(1.6, 2.4)
			elif hr < 0.04:
				fe["sink"] = rt.range_f(0.15, 0.45)
			furniture.append(fe)

	# ---------------------------------------------------------------- plan libre : finitions
	var blocks: Array = []
	var doors_m: Array = []
	var lintels: Array = []
	var pipes_m: Array = []
	if plan != null:
		blocks = plan.blocks
		lintels = plan.lintels
		# une porte n'existe que si ses deux montants sont encore des murs
		for d in plan.doors:
			var ax: bool = d["along_x"]
			var o := Vector2(0.95, 0.0) if ax else Vector2(0.0, 0.95)
			if not plan.is_free_point(float(d["x"]) + o.x, float(d["z"]) + o.y) and not plan.is_free_point(float(d["x"]) - o.x, float(d["z"]) - o.y):
				# quotas Gemini (L2 / L21 / L188) : 15-30 % des portes non critiques tirees
				# 50 % verrouillees, 30 % cul-de-sac, 15 % valides, 5 % piege
				if level_id in ["2", "21", "188"] and rd.chance(0.25):
					var q := rd.next_float()
					d["state"] = "locked" if q < 0.5 else ("deadend" if q < 0.8 else ("open" if q < 0.95 else "trap"))
					if str(d["state"]) == "deadend":
						d["state"] = "locked"   # cul-de-sac : vue comme fermee depuis le couloir (beton derriere)
					if str(d["state"]) == "trap":
						tp["portals"].append({"x": float(d["x"]), "z": float(d["z"]), "y": -1.0, "r": 0.7, "kind": "door"})
					if str(d["state"]) != "open":
						d["door"] = 1
				doors_m.append(d)
		# objets et mobilier jamais pris dans un mur
		var rr := Seeds.chunk_rng(universe_seed, level_id, cx, cy, "relocate")
		for arr in [items, furniture]:
			for k in range(arr.size() - 1, -1, -1):
				var e: Dictionary = arr[k]
				var ok := plan.is_free_point(float(e["x"]), float(e["z"]), 0.6)
				var tries := 0
				while not ok and tries < 16:
					e["x"] = rr.range_f(2.0, CELLS * CELL - 2.0)
					e["z"] = rr.range_f(2.0, CELLS * CELL - 2.0)
					ok = plan.is_free_point(float(e["x"]), float(e["z"]), 0.6)
					tries += 1
				if not ok:
					arr.remove_at(k)
		# tuyauteries le long des grands murs (niveaux industriels)
		if laws.pipe_density > 0.05:
			for b in blocks:
				var L := maxf(float(b["w"]), float(b["d"]))
				if str(b["kind"]) == "wall" and absf(float(b.get("rot", 0.0))) < 0.01 and L >= 3.0 and ri.chance(laws.pipe_density * 0.65):
					pipes_m.append({"x": b["x"], "z": b["z"], "len": L, "along_x": float(b["w"]) >= float(b["d"]),
						"off": minf(float(b["w"]), float(b["d"])) * 0.5 + 0.10, "steam": ri.chance(0.18)})

	# ---------------------------------------------------------------- verticalite (Gemini 6.2 / 740)
	var tile_h := PackedFloat32Array()
	var balconies: Array = []
	if plan != null:
		tile_h = plan.tile_h.duplicate()
		var mz: Dictionary = tp["mezzanine"]
		if not mz.is_empty():
			var mh := float(mz["ceil_h"])
			for tj in range(1, 9):
				for ti in range(1, 9):
					tile_h[ti + tj * 10] = maxf(tile_h[ti + tj * 10], mh)
		if arch != "urban" and laws.water_height <= 0.05 and topo == "standard":
			balconies = _balconies(tile_h, plan, tp["stairs"], Seeds.chunk_rng(universe_seed, level_id, cx, cy, "balcony"))

	if manila.size.x > 0.0:
		var t := 0.2
		var p0 := manila.position; var sz := manila.size
		var gap := 1.3
		var half := (sz.x - gap) * 0.5
		blocks.append({"x": p0.x + sz.x * 0.5, "z": p0.y, "w": sz.x, "d": t, "kind": "manila_wall", "rot": 0.0})
		blocks.append({"x": p0.x, "z": p0.y + sz.y * 0.5, "w": t, "d": sz.y, "kind": "manila_wall", "rot": 0.0})
		blocks.append({"x": p0.x + sz.x, "z": p0.y + sz.y * 0.5, "w": t, "d": sz.y, "kind": "manila_wall", "rot": 0.0})
		# mur sud avec l'unique ouverture
		blocks.append({"x": p0.x + half * 0.5, "z": p0.y + sz.y, "w": half, "d": t, "kind": "manila_wall", "rot": 0.0})
		blocks.append({"x": p0.x + sz.x - half * 0.5, "z": p0.y + sz.y, "w": half, "d": t, "kind": "manila_wall", "rot": 0.0})
		for k in 3:
			items.append({"id": "%d_%d_manila%d" % [cx, cy, k], "x": p0.x + 2.0 + k * 2.5, "z": p0.y + 2.0, "kind": "almond_water"})
	return {
		"manila": manila.size.x > 0.0,
		"blocks": blocks, "doors_m": doors_m, "lintels": lintels, "lights_m": lights_m, "pipes_m": pipes_m,
		"zones": (plan.zones if plan != null else []),
		"holes": (plan.holes if plan != null else []), "hole_mats": (plan.hole_mats if plan != null else []),
		"dbg_before": (plan.debug_before if plan != null else 0),
		"level": level_id, "archetype": arch, "cx": cx, "cy": cy,
		"cells": CELLS, "cell_size": CELL, "layout": layout,
		"walls": walls, "headers": headers, "pillars": pillars,
		"lights": lights, "damp": damp, "pipes": pipes,
		"platforms": platforms, "items": items,
		"topo": topo, "pit_cells": pit_cells, "stairs": tp["stairs"],
		"mezzanine": tp["mezzanine"], "tunnels": tp["tunnels"], "squeezes": tp["squeezes"],
		"slides": tp["slides"], "furniture": furniture, "portals": tp["portals"],
		"tile_h": tile_h, "balconies": balconies,
	}

# Galeries en balcon (rapport Gemini 6.2) : dans les volumes >= 7,5 m, une coursive a 3,75 m
# longe chaque bord donnant sur une zone plus basse ; un escalier par chunk y monte.
const BALC_Y: float = 3.75
const BALC_D: float = 2.0

func _balc_at(th: PackedFloat32Array, i: int, j: int, d: Vector2i) -> bool:
	if i < 0 or j < 0 or i > 7 or j > 7:
		return false
	var h := th[(i + 1) + (j + 1) * 10]
	# le plafond voisin doit passer sous la dalle (sinon la coursive surplomberait un vide)
	return h >= 7.5 and th[(i + 1 + d.x) + (j + 1 + d.y) * 10] <= BALC_Y - 0.3

func _balconies(th: PackedFloat32Array, plan: BkrPlanGen, stairs: Array, rb: Rng) -> Array:
	var out: Array = []
	if th.size() != 100:
		return out
	var T := BkrPlanGen.TILE
	var stair_done := false
	for j in 8:
		for i in 8:
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if not _balc_at(th, i, j, d):
					continue
				var r: Rect2
				if d.x == 1: r = Rect2((i + 1) * T - BALC_D, j * T, BALC_D, T)
				elif d.x == -1: r = Rect2(i * T, j * T, BALC_D, T)
				elif d.y == 1: r = Rect2(i * T, (j + 1) * T - BALC_D, T, BALC_D)
				else: r = Rect2(i * T, j * T, T, BALC_D)
				# extremites : ouvertes si la coursive continue (tuile voisine le long du bord)
				# ou si elle tourne a angle droit dans la meme tuile
				var e := Vector2i(0, 1) if d.x != 0 else Vector2i(1, 0)
				var end_lo := not (_balc_at(th, i - e.x, j - e.y, d) or _balc_at(th, i, j, -e))
				var end_hi := not (_balc_at(th, i + e.x, j + e.y, d) or _balc_at(th, i, j, e))
				var b := {"x": r.position.x, "z": r.position.y, "w": r.size.x, "d": r.size.y, "y": BALC_Y,
					"nx": d.x, "nz": d.y, "end_lo": end_lo, "end_hi": end_hi, "gap": -1.0}
				# escalier perpendiculaire montant vers le bord interieur de la coursive
				if not stair_done:
					var run := 6.2
					var bi := Vector2i(i - d.x, j - d.y)
					var behind_ok := bi.x >= 0 and bi.y >= 0 and bi.x <= 7 and bi.y <= 7 and th[(bi.x + 1) + (bi.y + 1) * 10] >= 5.0
					if behind_ok:
						var along := rb.range_f(1.2, T - 1.2)
						var inner: Vector2
						if d.x != 0:
							inner = Vector2(r.position.x + (0.0 if d.x > 0 else r.size.x), r.position.y + along)
						else:
							inner = Vector2(r.position.x + along, r.position.y + (0.0 if d.y > 0 else r.size.y))
						var start := inner - Vector2(d) * run
						var free := true
						for k in 9:
							var p := start.lerp(inner, float(k) / 8.0)
							if not plan.is_free_point(p.x, p.y, 0.85):
								free = false
								break
						if free:
							stairs.append({"x": start.x, "y": 0.0, "z": start.y, "dx": float(d.x), "dz": float(d.y),
								"w": 1.3, "rise": BALC_Y, "run": run})
							b["gap"] = along
							stair_done = true
				out.append(b)
	return out

# ==================================================================== plans de murs

func _place_wall(ci: int, cj: int, dir: int, is_gap: bool, rd: Rng, arch: String, reserved: Array, occupied: Dictionary, walls: Array, headers: Array) -> void:
	if ci < 0 or cj < 0 or ci >= CELLS or cj >= CELLS:
		return
	var key := "%d,%d,%d" % [ci, cj, dir]
	if occupied.has(key) or _is_reserved(reserved, ci, cj):
		return
	occupied[key] = true
	if is_gap:
		headers.append({"cx": ci, "cz": cj, "dir": dir, "door": _pick_door_type(rd, arch)})
	else:
		walls.append({"cx": ci, "cz": cj, "dir": dir})

# Cloisons aleatoires a une ouverture (plan historique, densite parametrable)
func _layout_runs(rw: Rng, rd: Rng, arch: String, reserved: Array, occupied: Dictionary, walls: Array, headers: Array, min_runs: int, max_runs: int) -> void:
	var n_runs := rw.range_i(min_runs, max_runs)
	for i in n_runs:
		var along_x := rw.chance(0.5)
		var length := rw.range_i(3, 7) if arch in ["pipe_corridors", "vintage_hotel"] else rw.range_i(2, 6)
		var gap := rw.range_i(0, length - 1)
		if along_x:
			var sx := rw.range_i(0, CELLS - length)
			var sz := rw.range_i(0, CELLS - 1)
			for k in length:
				_place_wall(sx + k, sz, 0, k == gap, rd, arch, reserved, occupied, walls, headers)
		else:
			var sx2 := rw.range_i(0, CELLS - 1)
			var sz2 := rw.range_i(0, CELLS - length)
			for k in length:
				_place_wall(sx2, sz2 + k, 1, k == gap, rd, arch, reserved, occupied, walls, headers)

# Couloirs paralleles : longues cloisons regulierement espacees, percees de passages
func _layout_corridors(rw: Rng, rd: Rng, arch: String, reserved: Array, occupied: Dictionary, walls: Array, headers: Array) -> void:
	var along_x := rw.chance(0.5)
	var spacing := rw.range_i(2, 3)
	var start := rw.range_i(1, spacing)
	for line in range(start, CELLS, spacing):
		var n_gaps := rw.range_i(1, 2)
		var gaps := {}
		for g in n_gaps:
			gaps[rw.range_i(0, CELLS - 1)] = true
		var skip_from := rw.range_i(0, CELLS - 1) if rw.chance(0.3) else -1  # cloison interrompue
		for k in CELLS:
			if skip_from >= 0 and k >= skip_from and k < skip_from + 2:
				continue
			if along_x:
				_place_wall(k, line, 0, gaps.has(k), rd, arch, reserved, occupied, walls, headers)
			else:
				_place_wall(line, k, 1, gaps.has(k), rd, arch, reserved, occupied, walls, headers)
	# quelques traverses pour relier les couloirs
	for c in rw.range_i(1, 3):
		var cross := rw.range_i(1, CELLS - 2)
		var c0 := rw.range_i(0, CELLS - 4)
		var clen := rw.range_i(2, 4)
		for k in clen:
			if along_x:
				_place_wall(cross, c0 + k, 1, k == 0, rd, arch, reserved, occupied, walls, headers)
			else:
				_place_wall(c0 + k, cross, 0, k == 0, rd, arch, reserved, occupied, walls, headers)

# Salles subdivisees (partition binaire) : chaque cloison de separation a une porte
func _layout_rooms(rw: Rng, rd: Rng, arch: String, reserved: Array, occupied: Dictionary, walls: Array, headers: Array) -> void:
	var stack: Array = [Rect2i(0, 0, CELLS, CELLS)]
	var splits := 0
	while not stack.is_empty() and splits < 9:
		var r: Rect2i = stack.pop_back()
		var can_x := r.size.x >= 6
		var can_z := r.size.y >= 6
		if not can_x and not can_z:
			continue
		if rw.chance(0.18) and splits > 2:
			continue  # grande salle laissee entiere
		var split_x := can_x and (not can_z or rw.chance(0.5))
		splits += 1
		if split_x:
			var at := rw.range_i(r.position.x + 3, r.position.x + r.size.x - 3)
			var door := rw.range_i(r.position.y, r.position.y + r.size.y - 1)
			var door2 := rw.range_i(r.position.y, r.position.y + r.size.y - 1) if r.size.y > 7 else -1
			for k in range(r.position.y, r.position.y + r.size.y):
				_place_wall(at, k, 1, k == door or k == door2, rd, arch, reserved, occupied, walls, headers)
			stack.append(Rect2i(r.position.x, r.position.y, at - r.position.x, r.size.y))
			stack.append(Rect2i(at, r.position.y, r.position.x + r.size.x - at, r.size.y))
		else:
			var at2 := rw.range_i(r.position.y + 3, r.position.y + r.size.y - 3)
			var door3 := rw.range_i(r.position.x, r.position.x + r.size.x - 1)
			var door4 := rw.range_i(r.position.x, r.position.x + r.size.x - 1) if r.size.x > 7 else -1
			for k in range(r.position.x, r.position.x + r.size.x):
				_place_wall(k, at2, 0, k == door3 or k == door4, rd, arch, reserved, occupied, walls, headers)
			stack.append(Rect2i(r.position.x, r.position.y, r.size.x, at2 - r.position.y))
			stack.append(Rect2i(r.position.x, at2, r.size.x, r.position.y + r.size.y - at2))

# ==================================================================== choix plan / topologie

func _pick_layout(ry: Rng, arch: String) -> String:
	var r := ry.next_float()
	match arch:
		"yellow_office", "empty_office":
			if r < 0.24: return "open_hall"
			elif r < 0.46: return "rooms"
			elif r < 0.64: return "corridors"
			elif r < 0.76: return "maze"
			return "standard"
		"pipe_corridors", "electrical_brick", "lights_out":
			if r < 0.40: return "corridors"
			elif r < 0.65: return "maze"
			return "standard"
		"vintage_hotel":
			if r < 0.50: return "corridors"
			elif r < 0.85: return "rooms"
			return "standard"
		"concrete_warehouse", "poolrooms", "urban":
			if r < 0.55: return "standard"
			return "open_hall"
		_:
			if r < 0.30: return "rooms"
			elif r < 0.55: return "corridors"
			return "standard"

# probabilite par chunk "standard" du L0 ; calibree pour ~12 % cumules sur un parcours
# de 400-700 m (distance entre deux no-clips stables, regle 21) -> regle 18
const MANILA_P: float = 0.017   # ~8 chunks "standard" traverses par parcours -> ~12 % (mesure)

# meme tirage que _generate_base, sans generer le chunk (mesure de la regle 18)
func has_manila(cx: int, cy: int) -> bool:
	if level_id != "0" or (cx == 0 and cy == 0):
		return false
	var rt := Seeds.chunk_rng(universe_seed, level_id, cx, cy, "topology3d")
	if _pick_topology(rt, laws.archetype, cx, cy) != "standard":
		return false
	return Seeds.chunk_rng(universe_seed, level_id, cx, cy, "manila").chance(MANILA_P)

# regle 5 : chaque super-chunk de 128 m doit contenir au moins 1 lien vertical. Le chunk
# qui contient le centre du super-chunk (entierement inclus dedans) recoit une fosse avec
# escalier s'il etait plat.
func is_vertical_quota_chunk(cx: int, cy: int) -> bool:
	var sx := floori(cx * 48.0 / 128.0); var sy := floori(cy * 48.0 / 128.0)
	for ox in range(sx - 1, sx + 2):
		for oy in range(sy - 1, sy + 2):
			var c := Vector2((ox + 0.5) * 128.0, (oy + 0.5) * 128.0)
			if floori(c.x / 48.0) == cx and floori(c.y / 48.0) == cy:
				return true
	return false

func _pick_topology(rt: Rng, arch: String, cx: int, cy: int) -> String:
	var t := _pick_topology_base(rt, arch, cx, cy)
	if t == "standard" and not (cx == 0 and cy == 0) and is_vertical_quota_chunk(cx, cy):
		return "sunken_pit"
	return t

func _pick_topology_base(rt: Rng, arch: String, cx: int, cy: int) -> String:
	var r := rt.next_float()
	# Chunk d'apparition : aucun element 3D (fosse/tunnel/mezzanine) ne doit recouvrir
	# le joueur. Sa variete vient du PLAN de salle, tire au hasard comme ailleurs.
	if cx == 0 and cy == 0:
		return "standard"
	match arch:
		"poolrooms":
			if r < 0.30: return "mezzanine_slide"
			elif r < 0.50: return "round_tunnel"
			elif r < 0.62: return "sunken_pit"
			return "standard"
		"pipe_corridors", "electrical_brick", "cavern":
			if r < 0.18: return "round_tunnel"
			elif r < 0.30: return "sunken_pit"
			elif r < 0.38: return "pitfalls"
			return "standard"
		_:
			# frequences du rapport Gemini (tableau 2.3, par chunk) :
			# mezzanines 8-12 % des grands volumes (~4 % des chunks), toboggans 1-2 %,
			# escalier vers le plafond 0,3-1 %, vide interieur 0,2 %, fosses ~2 % en topologie
			# (les matrices de fosses 4-6 % viennent des zones "hole_field" du plan)
			# anomalies MAJEURES (toboggan, escalier-plafond, vide) seulement dans le chunk
			# porteur de sa cellule Poisson (1 sur 4) : taux x4 pour garder la moyenne Gemini
			if _anomaly_allowed(cx, cy):
				var a := rt.next_float()
				if a < 0.06: return "mezzanine_slide" if arch in ["yellow_office", "empty_office"] else "slide_free"
				elif a < 0.12: return "slide_free"
				elif a < 0.145: return "stairs_ceiling"
				elif a < 0.153: return "void_pit"
			if r < 0.04: return "mezzanine"
			elif r < 0.06: return "pitfalls"
			elif r < 0.08: return "sunken_pit"
			elif r < 0.10: return "round_tunnel"
			return "standard"

# Poisson 80 m entre anomalies majeures (rapport 8, regle pacing) : un seul chunk
# "porteur" par cellule de 2x2 chunks (96 m), choisi de facon deterministe.
func _anomaly_allowed(cx: int, cy: int) -> bool:
	var gx := int(floor(cx / 2.0)); var gy := int(floor(cy / 2.0))
	var h := Seeds.chunk_rng(universe_seed, level_id, gx, gy, "poisson80")
	var px := gx * 2 + h.range_i(0, 1)
	var py := gy * 2 + h.range_i(0, 1)
	return cx == px and cy == py

# Positions ALEATOIRES des elements 3D + zones reservees (en cellules) a garder libres.
func _topology_params(rt: Rng, topo: String, _arch: String) -> Dictionary:
	var out := {
		"pit_cells": {}, "stairs": [], "mezzanine": {}, "tunnels": [],
		"squeezes": [], "slides": [], "reserved": [], "portals": [],
	}
	var span := CELLS * CELL
	match topo:
		"void_pit":
			# gouffre sans fond de forme irreguliere (marche aleatoire de cellules) :
			# y tomber fait basculer dans un niveau profond / improbable
			var c := Vector2i(rt.range_i(2, CELLS - 3), rt.range_i(2, CELLS - 3))
			var mn := c; var mx := c
			var n := rt.range_i(4, 11)
			for _i in n:
				out["pit_cells"]["%d,%d" % [c.x, c.y]] = "open"
				mn = Vector2i(mini(mn.x, c.x), mini(mn.y, c.y)); mx = Vector2i(maxi(mx.x, c.x), maxi(mx.y, c.y))
				var d4: Vector2i = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)][rt.range_i(0, 3)]
				c = Vector2i(clampi(c.x + d4.x, 1, CELLS - 2), clampi(c.y + d4.y, 1, CELLS - 2))
			out["reserved"].append(Rect2i(mn - Vector2i.ONE, mx - mn + Vector2i(3, 3)))
		"stairs_ceiling":
			# escalier qui monte et s'enfonce dans le plafond : arrive en haut, on le traverse
			var H := laws.ceiling_height
			var run := H * 2.3
			var d := _rand_dir(rt)
			var o := _fit_origin(rt, d, run, span)
			out["stairs"].append({"x": o.x, "y": 0.0, "z": o.y, "dx": d.x, "dz": d.y, "w": rt.range_f(1.3, 2.4), "rise": H + 0.6, "run": run})
			var top := o + d * run * 0.82
			out["portals"].append({"x": top.x, "z": top.y, "y": H * 0.55, "r": 1.5, "kind": "ceiling"})
			out["reserved"].append(_res_rect(o, d, run, 2.6))
		"slide_free":
			# toboggan isole : escalier jusqu'a 2,6 m, glissade ; une fois sur deux il t'avale
			var R := minf(2.6, laws.ceiling_height - 0.5)
			var srun := 5.5
			var lrun := rt.range_f(7.0, 10.0)
			var d2 := _rand_dir(rt)
			var o2 := _fit_origin(rt, d2, srun + lrun + 1.0, span)
			out["stairs"].append({"x": o2.x, "y": 0.0, "z": o2.y, "dx": d2.x, "dz": d2.y, "w": 1.5, "rise": R, "run": srun})
			var t2 := o2 + d2 * srun
			out["slides"].append({"x": t2.x, "y": R, "z": t2.y, "dx": d2.x, "dz": d2.y, "drop": R, "run": lrun, "color": rt.range_i(0, 3)})
			if rt.chance(0.5):
				var e2 := t2 + d2 * (lrun - 0.6)
				out["portals"].append({"x": e2.x, "z": e2.y, "y": 0.0, "r": 1.3, "kind": "slide"})
			out["reserved"].append(_res_rect(o2, d2, srun + lrun + 1.0, 3.0))
		"pitfalls":
			var sz := rt.range_i(3, 5)
			var ox := rt.range_i(1, CELLS - sz - 1)
			var oz := rt.range_i(1, CELLS - sz - 1)
			for ix in range(ox, ox + sz):
				for iz in range(oz, oz + sz):
					out["pit_cells"]["%d,%d" % [ix, iz]] = "beam"
			out["reserved"].append(Rect2i(ox - 1, oz - 1, sz + 2, sz + 2))
		"sunken_pit":
			var sz2 := rt.range_i(3, 5)
			var ox2 := rt.range_i(1, CELLS - sz2 - 1)
			var oz2 := rt.range_i(1, CELLS - sz2 - 1)
			for ix in range(ox2, ox2 + sz2):
				for iz in range(oz2, oz2 + sz2):
					out["pit_cells"]["%d,%d" % [ix, iz]] = "sunken"
			var well := Vector2i(ox2 + rt.range_i(0, sz2 - 1), oz2 + (sz2 - 1 if rt.chance(0.5) else 0))
			out["pit_cells"]["%d,%d" % [well.x, well.y]] = "open"
			out["stairs"].append({
				"x": ox2 * CELL + sz2 * CELL * 0.5, "y": -2.8, "z": oz2 * CELL + 0.2,
				"dx": 0.0, "dz": 1.0, "w": 1.8, "rise": 2.8, "run": 6.5,
			})
			out["reserved"].append(Rect2i(ox2 - 1, oz2 - 1, sz2 + 2, sz2 + 2))
		"mezzanine", "mezzanine_slide":
			var z0 := CELL * rt.range_i(6, 8)
			var my := rt.range_f(2.9, 3.4)
			var run := 7.5
			var sx := CELL * rt.range_i(1, 9) + CELL * 0.5
			var gaps: Array = [[sx - 1.25, sx + 1.25]]
			out["stairs"].append({"x": sx, "y": 0.0, "z": z0 - run, "dx": 0.0, "dz": 1.0, "w": 1.9, "rise": my, "run": run})
			var res_x0 := int((sx - 2.0) / CELL)
			var res_x1 := int((sx + 2.0) / CELL)
			if topo == "mezzanine_slide":
				var slx := sx
				while absf(slx - sx) < 8.0:
					slx = CELL * rt.range_i(1, 10) + CELL * 0.5
				out["slides"].append({
					"x": slx, "y": my, "z": z0, "dx": 0.0, "dz": -1.0,
					"drop": my - laws.water_height, "run": 9.2, "color": rt.range_i(0, 3),
				})
				gaps.append([slx - 1.3, slx + 1.3])
				res_x0 = mini(res_x0, int((slx - 2.0) / CELL))
				res_x1 = maxi(res_x1, int((slx + 2.0) / CELL))
			out["mezzanine"] = {"x0": 0.0, "z0": z0, "x1": span, "z1": span, "y": my, "ceil_h": laws.ceiling_height + my, "gaps": gaps}
			var zc0 := int((z0 - run - 2.5) / CELL)
			out["reserved"].append(Rect2i(res_x0, zc0, res_x1 - res_x0 + 1, int(z0 / CELL) - zc0))
		"round_tunnel":
			var along := rt.chance(0.5)
			var tl := rt.range_f(11.0, 17.0)
			var tx := rt.range_f(tl * 0.5 + 4.0, span - tl * 0.5 - 4.0) if along else rt.range_f(8.0, span - 8.0)
			var tz := rt.range_f(8.0, span - 8.0) if along else rt.range_f(tl * 0.5 + 4.0, span - tl * 0.5 - 4.0)
			out["tunnels"].append({"x": tx, "y": 1.35 + laws.water_height, "z": tz, "r": 1.42, "len": tl, "along_x": along})
			var hx := tl * 0.5 + 1.0 if along else 2.6
			var hz := 2.6 if along else tl * 0.5 + 1.0
			var r0 := Vector2i(int((tx - hx) / CELL), int((tz - hz) / CELL))
			var r1 := Vector2i(int((tx + hx) / CELL), int((tz + hz) / CELL))
			out["reserved"].append(Rect2i(r0, r1 - r0 + Vector2i.ONE))
			out["squeezes"].append({"x": rt.range_f(10.0, span - 10.0), "z": rt.range_f(10.0, span - 10.0), "len": rt.range_f(6.0, 10.0), "along_x": not along})
	return out

func _rand_dir(rt: Rng) -> Vector2:
	return [Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0)][rt.range_i(0, 3)]

# origine (m) d'un element lineaire de longueur L dans la direction d, qui tient dans le chunk
func _fit_origin(rt: Rng, d: Vector2, L: float, span: float) -> Vector2:
	var m := 4.0
	var x := rt.range_f(m, span - m)
	var z := rt.range_f(m, span - m)
	if d.x > 0.5: x = rt.range_f(m, span - m - L)
	elif d.x < -0.5: x = rt.range_f(m + L, span - m)
	if d.y > 0.5: z = rt.range_f(m, span - m - L)
	elif d.y < -0.5: z = rt.range_f(m + L, span - m)
	return Vector2(x, z)

# cellules reservees autour d'un element lineaire (origine o, direction d, longueur L, demi-largeur hw)
func _res_rect(o: Vector2, d: Vector2, L: float, hw: float) -> Rect2i:
	var e := o + d * L
	var x0 := minf(o.x, e.x) - hw; var x1 := maxf(o.x, e.x) + hw
	var z0 := minf(o.y, e.y) - hw; var z1 := maxf(o.y, e.y) + hw
	var a := Vector2i(int(floor(x0 / CELL)), int(floor(z0 / CELL)))
	var b := Vector2i(int(floor(x1 / CELL)), int(floor(z1 / CELL)))
	return Rect2i(a, b - a + Vector2i.ONE)

func _is_reserved(reserved: Array, ix: int, iz: int) -> bool:
	for rr in reserved:
		if (rr as Rect2i).has_point(Vector2i(ix, iz)):
			return true
	return false

func _grammar_of(arch: String) -> String:
	# Traduit l'archetype canonique en bucket de butin pour Items.pick_kind.
	match arch:
		"concrete_warehouse", "pipe_corridors", "electrical_brick":
			return "concrete"
		"lights_out", "cavern":
			return "dark"
		"poolrooms", "flooded_ruins":
			return "water"
		"urban":
			return "outdoor"
		_:
			return "office"

func _pick_furniture(rt: Rng, arch: String) -> String:
	var r := rt.next_float()
	# anomalies purement Backrooms (meuble au plafond / escalier vers nulle part), rares
	if r < 0.05: return "anomaly_ceiling_desk"
	if r < 0.09: return "anomaly_stairs_nowhere"
	match arch:
		"concrete_warehouse", "pipe_corridors", "electrical_brick":
			return "shelf_rack"
		"vintage_hotel":
			return "sofa_lamp" if r < 0.7 else "desk_crt"
		"poolrooms", "flooded_ruins":
			return ""
		"yellow_office":
			# Level 0 canon : salles vides ; mobilier rare
			return "desk_crt" if r < 0.25 else ""
		_:
			if r < 0.52: return "desk_crt"
			elif r < 0.80: return "sofa_lamp"
			return "shelf_rack"

func _pick_door_type(rd: Rng, arch: String) -> int:
	# 0 = encadrement ouvert avec linteau, 1 = porte battante, 2 = porte de sortie inter-niveau (rare)
	var r := rd.next_float()
	if r < 0.035:
		return 2
	if arch == "vintage_hotel" and r < 0.55:
		return 1
	if arch in ["empty_office", "electrical_brick"] and r < 0.22:
		return 1
	return 0

func signature(cx: int, cy: int) -> String:
	var d := generate(cx, cy)
	return "%d|%d|%d|%d|%d|%s" % [d["walls"].size(), d["blocks"].size(), d["pillars"].size(), d["lights"].size() + d["lights_m"].size(), d["damp"].size(), d["layout"]]

# ==================================================================== plan libre

func _use_freeform(ry: Rng, arch: String) -> bool:
	if arch == "urban":
		return false
	# la grille historique n'est plus qu'une rarete (hotel : ses portes en enfilade)
	var p := 0.75 if arch == "vintage_hotel" else 1.0
	return ry.chance(p)

# Ratios de composition Gemini (regle 8.1) : salles 45-55 %, couloirs 15-20 %,
# halls 12-18 %, sas/arches 8-10 %, fosses/ruptures 5-8 %. Les poids "bruts" par
# archetype ne fixent plus que la repartition INTERNE a chaque categorie.
const CAT_SHARE := {"rooms": 0.50, "corridors": 0.175, "halls": 0.15, "arches": 0.09, "pits": 0.065}

func _style_weights(arch: String) -> Dictionary:
	var raw := _style_weights_raw(arch)
	raw["arch_rooms"] = 1.0
	raw["hole_field"] = 1.0
	# archetypes sans fosses canoniques (eau, hotel) : leur part retombe sur les salles
	var share := CAT_SHARE.duplicate()
	if arch in ["poolrooms", "flooded_ruins", "vintage_hotel", "urban"]:
		share["rooms"] = float(share["rooms"]) + float(share["pits"]); share["pits"] = 0.0
	# Level 1 (wiki) : entrepot/parking en beton a perte de vue, forets de piliers ; pas de fosses.
	# Les halls dominent, les salles ne sont que des enclos et des rangees de stockage.
	if arch == "concrete_warehouse":
		share = {"rooms": 0.20, "corridors": 0.10, "halls": 0.66, "arches": 0.04, "pits": 0.0}
	# Level 4 (wiki) : immeuble de bureaux vide, salles et couloirs ; pas de fosses ni de diagonales.
	elif arch == "empty_office":
		share = {"rooms": 0.60, "corridors": 0.24, "halls": 0.08, "arches": 0.08, "pits": 0.0}
	var tot := {}
	for st in raw:
		var c: String = BkrPlanGen.CATEGORY.get(st, "rooms")
		tot[c] = float(tot.get(c, 0.0)) + float(raw[st])
	var out := {}
	for st in raw:
		var c: String = BkrPlanGen.CATEGORY.get(st, "rooms")
		out[st] = float(raw[st]) / maxf(0.0001, float(tot[c])) * float(share.get(c, 0.0)) * 10.0
	# trame des piliers par archetype (rapport 6.2 : bureaux ~6 m, entrepots travees 8-12 m)
	if arch == "concrete_warehouse":
		out["_pillar_lo"] = 8.0; out["_pillar_hi"] = 12.0; out["_pillar_w_lo"] = 0.9; out["_pillar_w_hi"] = 1.6
	elif arch in ["yellow_office", "empty_office"]:
		out["_pillar_lo"] = 4.8; out["_pillar_hi"] = 7.2
	# L4 : couloirs de bureaux bordes de cloisons, pas de murs de 2 m
	if arch == "empty_office":
		out["_corr_th_lo"] = 0.18; out["_corr_th_hi"] = 0.45
	return out

# poids internes des styles par archetype
func _style_weights_raw(arch: String) -> Dictionary:
	match arch:
		"yellow_office":
			return {"block_maze": 3.0, "stagger": 3.0, "pillar_field": 2.2, "jog_rooms": 2.5, "void": 1.2, "closets": 0.8, "diagonal": 0.35, "long_corridor": 1.0}
		"empty_office":
			return {"block_maze": 2.0, "stagger": 1.2, "pillar_field": 1.0, "jog_rooms": 3.5, "void": 0.4, "closets": 1.5, "diagonal": 0.0, "long_corridor": 1.2}
		"electrical_brick", "pipe_corridors", "lights_out":
			return {"block_maze": 2.5, "stagger": 3.0, "pillar_field": 0.5, "jog_rooms": 1.0, "void": 0.3, "closets": 1.0, "diagonal": 0.3, "long_corridor": 3.0}
		"concrete_warehouse":
			return {"block_maze": 1.0, "stagger": 0.8, "pillar_field": 4.0, "jog_rooms": 0.6, "void": 1.0, "closets": 1.2, "diagonal": 0.0, "long_corridor": 0.8}
		"poolrooms":
			return {"block_maze": 0.8, "stagger": 0.6, "pillar_field": 2.5, "jog_rooms": 1.5, "void": 2.0, "closets": 0.2, "diagonal": 0.3, "long_corridor": 0.8}
		"flooded_ruins":
			return {"block_maze": 2.5, "stagger": 1.0, "pillar_field": 1.2, "jog_rooms": 0.8, "void": 1.5, "closets": 0.3, "diagonal": 1.5, "long_corridor": 0.6}
		"cavern":
			return {"block_maze": 3.0, "stagger": 0.6, "pillar_field": 1.0, "jog_rooms": 0.2, "void": 1.5, "closets": 0.0, "diagonal": 3.0, "long_corridor": 0.4}
		"vintage_hotel":
			return {"block_maze": 0.5, "stagger": 1.0, "pillar_field": 0.3, "jog_rooms": 3.0, "void": 0.3, "closets": 2.5, "diagonal": 0.2, "long_corridor": 3.0}
		_:
			return {"block_maze": 2.0, "stagger": 2.0, "pillar_field": 1.5, "jog_rooms": 2.0, "void": 1.0, "closets": 0.8, "diagonal": 0.4, "long_corridor": 1.0}

func _light_rates(arch: String) -> Dictionary:
	if laws.light_level <= 0.02 or arch == "lights_out":
		return {"off": true}
	match arch:
		"pipe_corridors", "electrical_brick", "cavern":
			return {"dead": 0.24, "flicker": 0.24}
		"concrete_warehouse":
			return {"dead": 0.25, "flicker": 0.17}
		_:
			return {"dead": 0.06, "flicker": 0.07}
