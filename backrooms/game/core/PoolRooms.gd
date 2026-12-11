# PoolRooms.gd — constructeurs des 48 archetypes des Poolrooms (rapport Gemini n°2, familles 1 a 8).
# Chaque constructeur pose la geometrie, l'eau, la lumiere (type, lux, K) et le graphe interne d'une
# salle de 24 m. Les dimensions, profondeurs et eclairements viennent de data/pool_archetypes.json.
class_name BkrPoolRooms
extends RefCounted

const C := BkrPoolGen.C
const DRY_Y := BkrPoolGen.DRY_Y

static func build(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	match c.id:
		"R01": _r01(pg, c)
		"R02": _r02(pg, c)
		"R03": _r03(pg, c)
		"R04": _r04(pg, c)
		"R05": _r05(pg, c)
		"R06": _r06(pg, c)
		"R07": _r07(pg, c)
		"R08": _r08(pg, c)
		"R09": _round(pg, c, 7.0, false)
		"R10": _round(pg, c, 5.0, true)
		"R11": _r11(pg, c)
		"R12": _r12(pg, c)
		"R13": _r13(pg, c)
		"R14": _r14(pg, c)
		"R15": _r15(pg, c)
		"R16": _r16(pg, c)
		"R17": _r17(pg, c)
		"R18": _r18(pg, c)
		"R19": _r19(pg, c)
		"R20": _r20(pg, c)
		"R21": _r21(pg, c)
		"R22": _r22(pg, c)
		"R23": _r23(pg, c)
		"R24": _r24(pg, c)
		"R25": _r25(pg, c)
		"R26": _r26(pg, c)
		"R27": _r27(pg, c)
		"R28": _r28(pg, c)
		"R29": _r29(pg, c)
		"R30": _r30(pg, c)
		"R31": _r31(pg, c)
		"R32": _r32(pg, c)
		"R33": _r33(pg, c)
		"R34": _r34(pg, c)
		"R35": _r35(pg, c)
		"R36": _r36(pg, c)
		"R37": _r37(pg, c)
		"R38": _r38(pg, c)
		"R39": _biome(pg, c, "pool_black", "black", Color(0.35, 0.75, 0.70), 2)
		"R40": _biome(pg, c, "pool_red", "red", Color(0.85, 0.10, 0.08), 3)
		"R41": _r41(pg, c)
		"R42": _r42(pg, c)
		"R43": _r43(pg, c)
		"R44": _r44(pg, c)
		"R45": _r45(pg, c)
		"R46": _r46(pg, c)
		"R47": _r47(pg, c)
		"R48": _r48(pg, c)
		_: _r07(pg, c)
	_sas(pg, c)

# ================================================================== outils communs
static func _cc(c: BkrPoolGen.Cell) -> Vector2:
	return Vector2(c.x0 + C * 0.5, c.z0 + C * 0.5)

static func _h(pg: BkrPoolGen, c: BkrPoolGen.Cell, k: int) -> float:
	return pg.hf(c.gx, c.gz, 2100 + k)

# dimensions de l'archetype, bornees a la salle (24 m moins les murs et une plage de 1 m)
static func _dims(c: BkrPoolGen.Cell, margin: float = 1.2) -> Vector2:
	var d: Array = BkrPoolGen.room(c.id).get("dims", [12.0, 8.0, 4.0])
	return Vector2(minf(float(d[0]), C - 2.0 * margin), minf(float(d[1]), C - 2.0 * margin))

static func _depth(pg: BkrPoolGen, c: BkrPoolGen.Cell, k: int = 0) -> float:
	var d: Array = BkrPoolGen.room(c.id).get("depth", [0.3, 0.6])
	# la pellicule de base (0,22 m) est deja la : le bassin ajoute la difference
	return maxf(0.0, lerpf(float(d[0]), float(d[1]), _h(pg, c, 30 + k)) - BkrPoolGen.WATER)

# bassin ; dans une salle seche, la plage est percee a son emplacement
static func _basin(pg: BkrPoolGen, c: BkrPoolGen.Cell, r: Rect2, dep: float, tile: String, opts: Dictionary = {}) -> Dictionary:
	if dep < 0.05:
		return {}
	r = Rect2(Vector2(roundf(r.position.x * 2.0) * 0.5, roundf(r.position.y * 2.0) * 0.5), Vector2(roundf(r.size.x * 2.0) * 0.5, roundf(r.size.y * 2.0) * 0.5))
	if c.dry:
		pg.slab_hole(c, r.grow(0.0))
	return pg.basin_r(c, r, dep, tile, opts)

static func _rect_c(center: Vector2, size: Vector2) -> Rect2:
	return Rect2(center - size * 0.5, size)

# piliers sur trame 4-6 m ancree au monde, 15-25 % supprimes ; ils surgissent de l'eau des bassins
static func _pillars(pg: BkrPoolGen, c: BkrPoolGen.Cell, inner: Rect2, band: bool, sec_lo: float = 0.6, sec_hi: float = 1.2) -> void:
	var g := pg.g
	var sp := roundf(lerpf(4.0, 6.0, _h(pg, c, 1)) * 2.0) * 0.5
	var sec := roundf(lerpf(sec_lo, sec_hi, _h(pg, c, 2)) * 10.0) / 10.0
	var drop := lerpf(0.15, 0.25, _h(pg, c, 3))
	var px := inner.position.x + fmod(inner.size.x, sp) * 0.5 + sp * 0.5
	var i := 0
	while px < inner.end.x - sp * 0.3:
		var pz := inner.position.y + fmod(inner.size.y, sp) * 0.5 + sp * 0.5
		var j := 0
		while pz < inner.end.y - sp * 0.3:
			var keep := pg.hf(c.gx * 31 + i, c.gz * 31 + j, 2153) >= drop
			var near_spawn := g.cx == 0 and g.cy == 0 and Vector2(px, pz).distance_to(BkrGrammarGen.SPAWN) < 2.4
			var near_door := false
			for o in c.ops:
				if (o["p"] as Vector2).distance_to(Vector2(px, pz)) < 2.6:
					near_door = true
			if keep and not near_spawn and not near_door:
				var y0 := 0.0
				for bs in g.basins:
					if Rect2(float(bs["x"]), float(bs["z"]), float(bs["w"]), float(bs["d"])).has_point(Vector2(px, pz)):
						y0 = -float(bs["depth"])
				g._blk(px - sec * 0.5, pz - sec * 0.5, px + sec * 0.5, pz + sec * 0.5, {"y0": y0, "h": c.h - y0 + 0.02})
				if band:
					for by: float in [1.1, 2.6]:
						g._blk(px - sec * 0.5 - 0.012, pz - sec * 0.5 - 0.012, px + sec * 0.5 + 0.012, pz + sec * 0.5 + 0.012,
							{"y0": by, "h": 0.3, "kind": "pool_band", "nocol": true})
			else:
				g.free_pts.append(Vector2(px, pz))
			pz += sp
			j += 1
		px += sp
		i += 1

# creuse la salle dans la masse : chaque ouverture rejoint le carrefour par un couloir en L de la
# largeur du seuil (rapport 1.3, famille 1) ; renvoie les segments [a, b, largeur]
static func _carve(pg: BkrPoolGen, c: BkrPoolGen.Cell, cw: float, hub: Vector2) -> Array:
	var g := pg.g
	g._r_rect(c.x0, c.z0, c.x0 + C, c.z0 + C, 0)
	var segs: Array = []
	for o in c.ops:
		var p: Vector2 = o["p"]; var n: Vector2 = o["n"]
		var w := maxf(float(o["w"]), 1.4) if bool(o["sub"]) else maxf(float(o["w"]), cw)
		if bool(o["sub"]):
			# la fosse du conduit noye doit rester ouverte dans la masse
			var a := p - Vector2(-n.y, n.x) * 0.9
			var b := p + n * 4.4 + Vector2(-n.y, n.x) * 0.9
			g._r_rect(minf(a.x, b.x), minf(a.y, b.y), maxf(a.x, b.x), maxf(a.y, b.y), 1)
			continue
		var hw := w * 0.5
		var hcw := cw * 0.5
		if absf(n.x) > 0.5:
			g._r_rect(minf(p.x, hub.x) - hcw, p.y - hw, maxf(p.x, hub.x) + hcw, p.y + hw, 1)
			g._r_rect(hub.x - hcw, minf(p.y, hub.y) - hcw, hub.x + hcw, maxf(p.y, hub.y) + hcw, 1)
			segs.append([p, Vector2(hub.x, p.y), w])
			segs.append([Vector2(hub.x, p.y), hub, cw])
		else:
			g._r_rect(p.x - hw, minf(p.y, hub.y) - hcw, p.x + hw, maxf(p.y, hub.y) + hcw, 1)
			g._r_rect(minf(p.x, hub.x) - hcw, hub.y - hcw, maxf(p.x, hub.x) + hcw, hub.y + hcw, 1)
			segs.append([p, Vector2(p.x, hub.y), w])
			segs.append([Vector2(p.x, hub.y), hub, cw])
	g.free_pts.append(hub)
	# points de couloir tous les 5 m (le budget de lumiere y pose des puits si la salle est trop sombre)
	for sg in segs:
		var a: Vector2 = sg[0]; var b: Vector2 = sg[1]
		var L := a.distance_to(b)
		for t in range(1, int(L / 5.0) + 1):
			c.walk_pts.append(a.lerp(b, float(t) * 5.0 / maxf(L, 0.001)))
	return segs

static func _hub(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> Vector2:
	return Vector2(c.x0 + 7.0 + floorf(_h(pg, c, 4) * 10.0), c.z0 + 7.0 + floorf(_h(pg, c, 5) * 10.0))

# luminaires repartis le long des segments d'un couloir creuse
static func _seg_lights(pg: BkrPoolGen, c: BkrPoolGen.Cell, segs: Array, t: String, step: float, lux: float, k: float, extra: Dictionary = {}) -> void:
	for s in segs:
		var a: Vector2 = s[0]; var b: Vector2 = s[1]
		var L := a.distance_to(b)
		var n := int(L / step)
		for i in n:
			var p := a.lerp(b, (float(i) + 0.5) / float(maxi(n, 1)))
			if p.distance_to(a) < 1.5:
				continue
			var e := extra.duplicate()
			e["along_x"] = absf(b.x - a.x) > absf(b.y - a.y)
			pg.fix(t, p.x, c.h, p.y, lux, k, e)

# grille de luminaires de plafond (plafonniers IP65, dalles, tubes)
static func _ceil_grid(pg: BkrPoolGen, c: BkrPoolGen.Cell, area: Rect2, step: float, t: String, lux: float, k: float, extra: Dictionary = {}, y: float = -1.0) -> void:
	var nx := maxi(1, int(area.size.x / step)); var nz := maxi(1, int(area.size.y / step))
	for j in nz:
		for i in nx:
			var x := area.position.x + (float(i) + 0.5) * area.size.x / float(nx)
			var z := area.position.y + (float(j) + 0.5) * area.size.y / float(nz)
			pg.fix(t, x, c.h if y < 0.0 else y, z, lux, k, extra)

# parement interieur d'une salle d'une autre matiere (biomes du lore, hotel, sauna) : murs, sol,
# plafond doubles de 2 cm, perces aux seuils
static func _lining(pg: BkrPoolGen, c: BkrPoolGen.Cell, kind: String, with_floor: bool = true, with_ceil: bool = true, h: float = -1.0) -> void:
	var g := pg.g
	var hh := c.h if h < 0.0 else h
	var x0 := c.x0 + 0.2; var z0 := c.z0 + 0.2; var x1 := c.x0 + C - 0.2; var z1 := c.z0 + C - 0.2
	var t := 0.03
	for side in ["N", "S", "W", "E"]:
		var gaps: Array = []
		for o in c.ops:
			if str(o["side"]) == side and not bool(o["sub"]):
				var p: Vector2 = o["p"]
				gaps.append([p.x if side in ["N", "S"] else p.y, float(o["w"])])
		var ex := {"h": hh, "kind": kind, "nocol": true}
		match side:
			"N": g._wall_x(x0, x1, z0 + t * 0.5, t, gaps, ex)
			"S": g._wall_x(x0, x1, z1 - t * 0.5, t, gaps, ex)
			"W": g._wall_z(z0, z1, x0 + t * 0.5, t, gaps, ex)
			"E": g._wall_z(z0, z1, x1 - t * 0.5, t, gaps, ex)
	if with_floor and not c.dry:
		var rects: Array = [Rect2(x0, z0, x1 - x0, z1 - z0)]
		for bs in g.basins:
			rects = BkrPoolGen.rect_sub(rects, Rect2(float(bs["x"]), float(bs["z"]), float(bs["w"]), float(bs["d"])))
		for r: Rect2 in rects:
			g._blk(r.position.x, r.position.y, r.end.x, r.end.y, {"y0": 0.0, "h": 0.006, "kind": kind, "nocol": true})
	if with_ceil:
		g._blk(x0, z0, x1, z1, {"y0": hh - 0.012, "h": 0.012, "kind": kind, "nocol": true})

# mur circulaire lisse (salles circulaires, tours) : segments tangents, ouverts face aux seuils
static func _ring(pg: BkrPoolGen, c: BkrPoolGen.Cell, ctr: Vector2, r: float, h: float, gaps: Array, kind: String = "wall", y0: float = 0.0) -> void:
	var n := 40
	var seg := TAU * r / float(n) + 0.06
	for i in n:
		var a := (float(i) + 0.5) * TAU / float(n)
		var dir := Vector2(cos(a), sin(a))
		var skip := false
		for gp: float in gaps:
			if absf(wrapf(a - gp, -PI, PI)) < 0.32 * 7.0 / r:
				skip = true
		if skip:
			continue
		var p := ctr + dir * (r + 0.15)
		pg.g.blocks.append({"x": p.x, "z": p.y, "w": 0.3, "d": seg, "h": h - y0, "y0": y0, "kind": kind, "rot": -a})

# ouvertures de la salle : angle vu du centre (portes des salles circulaires)
static func _door_angles(c: BkrPoolGen.Cell, ctr: Vector2) -> Array:
	var out: Array = []
	for o in c.ops:
		if not bool(o["sub"]):
			var p: Vector2 = o["p"]
			out.append((p - ctr).angle())
	return out

# sas obligatoires de la matrice d'exclusion (rapport 2.2)
static func _sas(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	var g := pg.g
	for o in c.ops:
		if bool(o["sub"]):
			continue
		var nb := str(o["nb"])
		var p: Vector2 = o["p"]; var n: Vector2 = o["n"]
		var tang := Vector2(-n.y, n.x)
		var w := float(o["w"])
		var need_dark := c.id in ["R39", "R40"] and not (nb in ["R04", "R37", "R38", "R39", "R40"])
		var need_glass := c.id == "R43" and not (nb in ["R17", "R27"])
		if not (need_dark or need_glass):
			continue
		# vestibule de 4 m : deux joues et, pour le sas sombre, un plafond bas a 2,1 m sans lumiere
		var L := 4.0
		for s: float in [-1.0, 1.0]:
			var a := p + tang * s * (w * 0.5 + 0.1) + n * 0.2
			var b := a + n * L
			var ext := {"kind": "pool_black" if need_dark else "wall"}
			g._blk(minf(a.x, b.x) - 0.1, minf(a.y, b.y) - 0.1, maxf(a.x, b.x) + 0.1, maxf(a.y, b.y) + 0.1, ext)
		var r0 := p - tang * (w * 0.5 + 0.2) + n * 0.2
		var r1 := p + tang * (w * 0.5 + 0.2) + n * (0.2 + L)
		if need_dark:
			g._blk(minf(r0.x, r1.x), minf(r0.y, r1.y), maxf(r0.x, r1.x), maxf(r1.y, r0.y), {"y0": 2.1, "h": c.h - 2.1 + 0.02, "kind": "pool_black"})
			pg.fogs.append({"x": (r0.x + r1.x) * 0.5, "z": (r0.y + r1.y) * 0.5, "w": absf(r1.x - r0.x), "d": absf(r1.y - r0.y), "y": 1.0, "h": 2.2, "density": 1.2, "albedo": [0.0, 0.0, 0.0]})
		else:
			# porte vitree vers la piscine exterieure : panneaux laiteux de part et d'autre
			for s2: float in [-1.0, 1.0]:
				var q := p + tang * s2 * (w * 0.5 + 0.02) + n * (0.2 + L * 0.5)
				g._blk(q.x - absf(n.x) * L * 0.45 - absf(tang.x) * 0.03, q.y - absf(n.y) * L * 0.45 - absf(tang.y) * 0.03,
					q.x + absf(n.x) * L * 0.45 + absf(tang.x) * 0.03, q.y + absf(n.y) * L * 0.45 + absf(tang.y) * 0.03,
					{"y0": 0.4, "h": 2.4, "kind": "void_white", "nocol": true})

# ================================================================== famille 1 : circulations
static func _r01(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	var hub := _hub(pg, c)
	var segs := _carve(pg, c, 3.0, hub)
	# fond legerement plus creux au milieu des couloirs (une marche normee de 12 cm)
	for s in segs:
		var a: Vector2 = s[0]; var b: Vector2 = s[1]
		if a.distance_to(b) > 7.0:
			var m0 := a.lerp(b, 0.25); var m1 := a.lerp(b, 0.75)
			var w := float(s[2]) - 0.4
			var r := Rect2(Vector2(minf(m0.x, m1.x), minf(m0.y, m1.y)) - Vector2(w, w) * 0.5 * Vector2(float(absf(m1.y - m0.y) > 0.1), float(absf(m1.x - m0.x) > 0.1)),
				Vector2(absf(m1.x - m0.x), absf(m1.y - m0.y)) + Vector2(w, w) * Vector2(float(absf(m1.y - m0.y) > 0.1), float(absf(m1.x - m0.x) > 0.1)))
			_basin(pg, c, r, _depth(pg, c) * 0.5 + 0.06, "", {"steps_max": 0.17})
	if c.lit:
		_seg_lights(pg, c, segs, "slot", 4.0, pg.lux_of(c), pg.kelvin_of(c))

static func _r02(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	var hub := _hub(pg, c)
	var segs := _carve(pg, c, 3.0, hub)
	var g := pg.g
	if _h(pg, c, 6) < 0.35:
		# boucle autour d'un noyau (rapport : couloir en boucle)
		var rr := lerpf(3.0, 5.0, _h(pg, c, 7))
		g._r_rect(hub.x - rr - 1.5, hub.y - rr - 1.5, hub.x + rr + 1.5, hub.y + rr + 1.5, 1)
		g._r_rect(hub.x - rr + 1.5, hub.y - rr + 1.5, hub.x + rr - 1.5, hub.y + rr - 1.5, 0)
		g.free_pts.append(hub + Vector2(rr, 0))
	if c.lit:
		# degrade : clair pres des seuils, l'angle du carrefour reste sombre
		for s in segs:
			var a: Vector2 = s[0]; var b: Vector2 = s[1]
			if a.distance_to(b) > 3.0:
				var p := a.lerp(b, 0.25)
				pg.fix("ceil", p.x, c.h, p.y, pg.lux_of(c, 1), pg.kelvin_of(c), {"w": 1.2, "d": 1.2})

static func _r03(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	var hub := _hub(pg, c)
	_carve(pg, c, 3.0, hub)
	pg.g._r_rect(hub.x - 3.0, hub.y - 3.0, hub.x + 3.0, hub.y + 3.0, 1)
	if c.lit:
		pg.sky(c, hub.x - 1.5, hub.y - 1.5, 3.0, 3.0, pg.lux_of(c), pg.kelvin_of(c), 10.0)

static func _r04(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	var hub := _hub(pg, c)
	var segs := _carve(pg, c, 2.0, hub)
	for s in segs:
		var a: Vector2 = s[0]; var b: Vector2 = s[1]
		if a.distance_to(b) > 8.0:
			var m := a.lerp(b, 0.5)
			var along := absf(b.x - a.x) > absf(b.y - a.y)
			_basin(pg, c, _rect_c(m, Vector2(4.0, 1.6) if along else Vector2(1.6, 4.0)), 0.15, "", {"steps_max": 0.17})
	# aucun luminaire interne : la clarte vient des extremites (retro-eclairage)

static func _r05(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# couloir dont le plafond plonge sous l'eau : on traverse en apnee (C) un chenal de 2 m
	var g := pg.g
	var hub := _hub(pg, c)
	var axis_x := _h(pg, c, 8) < 0.5
	var west := hub - (Vector2(4.5, 0) if axis_x else Vector2(0, 4.5))
	var east := hub + (Vector2(4.5, 0) if axis_x else Vector2(0, 4.5))
	g._r_rect(c.x0, c.z0, c.x0 + C, c.z0 + C, 0)
	for o in c.ops:
		var p: Vector2 = o["p"]
		var to_w := (p.x - hub.x if axis_x else p.y - hub.y) < 0.0
		var tgt := west if to_w else east
		var cw := maxf(float(o["w"]), 2.0)
		g._r_rect(minf(p.x, tgt.x) - cw * 0.5, minf(p.y, tgt.y) - cw * 0.5, maxf(p.x, tgt.x) + cw * 0.5, maxf(p.y, tgt.y) + cw * 0.5, 1)
		c.door_map[str(o["node"])] = "floor" if to_w else "far"
	g._r_rect(minf(west.x, east.x) - 1.0, minf(west.y, east.y) - 1.0, maxf(west.x, east.x) + 1.0, maxf(west.y, east.y) + 1.0, 1)
	# deux demi-chenaux de 2,0 m ouverts l'un sur l'autre sous le linteau noye
	var half := Vector2(4.0, 2.0) if axis_x else Vector2(2.0, 4.0)
	var r_w := Rect2(hub - (Vector2(4.0, 1.0) if axis_x else Vector2(1.0, 4.0)), half)
	var r_e := Rect2(hub - (Vector2(0.0, 1.0) if axis_x else Vector2(1.0, 0.0)), half)
	var dep := 2.0 - BkrPoolGen.WATER
	pg.basin_r(c, r_w, dep, "", {"steps_dir": Vector2(1, 0) if axis_x else Vector2(0, 1), "open": [3 if axis_x else 1]})
	pg.basin_r(c, r_e, dep, "", {"steps_dir": Vector2(-1, 0) if axis_x else Vector2(0, -1), "open": [2 if axis_x else 0]})
	if axis_x:
		g._blk(hub.x - 0.3, hub.y - 1.1, hub.x + 0.3, hub.y + 1.1, {"y0": BkrPoolGen.SUB_TOP, "h": c.h - BkrPoolGen.SUB_TOP + 0.02})
	else:
		g._blk(hub.x - 1.1, hub.y - 0.3, hub.x + 1.1, hub.y + 0.3, {"y0": BkrPoolGen.SUB_TOP, "h": c.h - BkrPoolGen.SUB_TOP + 0.02})
	c.edge("B0", "B1", true)
	c.edge("far", "B1", false)
	c.edge("B1", "far", false)
	# hublots immerges IP68 : seule lumiere, bleutee
	g.uw_lights.append({"x": hub.x, "y": -1.6, "z": hub.y, "kelvin": 6500.0, "lux": 30.0})

static func _r06(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# couloir courbe en S (Wavy Room) : ondulation sinusoidale de 3,5 m de large
	var g := pg.g
	var hub := _cc(c)
	_carve(pg, c, 3.0, hub)
	var axis_x := _h(pg, c, 9) < 0.5
	var amp := lerpf(2.5, 4.5, _h(pg, c, 10))
	var prev := Vector2.ZERO
	var pts: Array = []
	for i in 25:
		var u := float(i) / 24.0
		var along := c.x0 + 1.0 + u * (C - 2.0) if axis_x else c.z0 + 1.0 + u * (C - 2.0)
		var off := sin(u * TAU * 1.0) * amp
		var p := Vector2(along, hub.y + off) if axis_x else Vector2(hub.x + off, along)
		if i > 0:
			g._r_seg(prev, p, 1.75)
		pts.append(p)
		prev = p
	if c.lit:
		# rubans diffus caches en corniche, 150-250 lx
		for i in range(2, 23, 3):
			var q: Vector2 = pts[i]
			pg.fix("strip", q.x, c.h - 0.25, q.y, pg.lux_of(c), pg.kelvin_of(c), {"len": 2.6, "along_x": axis_x})

# ================================================================== famille 2 : bassins
static func _r07(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	var d := _dims(c, 2.5)
	var ctr := _cc(c) + Vector2((_h(pg, c, 11) - 0.5) * (C - 5.0 - d.x), (_h(pg, c, 12) - 0.5) * (C - 5.0 - d.y))
	_basin(pg, c, _rect_c(ctr, d), _depth(pg, c), _tile(pg, c), {"lanes": _h(pg, c, 13) < 0.5})
	if _h(pg, c, 14) < 0.5:
		_pillars(pg, c, Rect2(c.x0 + 1.0, c.z0 + 1.0, C - 2.0, 2.0), false)
	if c.lit:
		# verriere laterale : rangee de puits le long d'un grand cote + spots rasants
		var n := 2 + int(_h(pg, c, 15) * 2.0)
		for k in n:
			var x := c.x0 + 3.0 + (C - 6.0) * (float(k) + 0.5) / float(n)
			pg.sky(c, x - 1.5, c.z0 + 1.5, 3.0, 2.0, pg.lux_of(c, k), pg.kelvin_of(c), 40.0)
	pg.g.free_pts.append(Vector2(c.x0 + 1.4, c.z0 + C - 1.4))

static func _tile(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> String:
	if c.zone == 4: return "dark"
	if c.zone == 5: return "blue"
	return "mosaic" if _h(pg, c, 16) < 0.15 else ""

static func _r08(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# bassin en L asymetrique : une branche peu profonde (marche), une plus creuse ; ilot sec
	var x0 := c.x0 + 2.5; var z0 := c.z0 + 2.5
	var a := Rect2(x0, z0, 14.0, 6.0)
	var b := Rect2(x0, z0 + 6.0, 6.0, 9.0)
	# la branche creuse l'est toujours plus que la marche (sinon marches de hauteur negative)
	var dep_b := maxf(_depth(pg, c), 0.67)
	pg.basin_r(c, a, 0.5, _tile(pg, c), {"open": [1], "steps_dir": Vector2(-1, 0)})
	pg.basin_r(c, b, dep_b, _tile(pg, c), {"open": [0], "steps_dir": Vector2(0, -1)})
	# le passage entre les deux branches : la difference de fond se fait par des marches de 17 cm
	var g := pg.g
	var ns := maxi(1, int(ceilf((dep_b - 0.5) / 0.17)))
	for s in ns:
		var top := -0.5 - (dep_b - 0.5) * float(s + 1) / float(ns + 1)
		g._blk(x0, z0 + 6.0 + s * 0.29, x0 + 6.0, z0 + 6.29 + s * 0.29, {"y0": -dep_b, "h": top + dep_b})
	c.edge("B0", "B1", true)
	g._blk(c.x0 + 15.0, c.z0 + 13.0, c.x0 + 20.0, c.z0 + 18.0, {"h": DRY_Y, "kind": "floor"})
	if c.lit:
		pg.fix("flood", c.x0 + 1.0, c.h - 0.6, c.z0 + 1.0, pg.lux_of(c), pg.kelvin_of(c), {"yaw": PI * 0.25, "pitch": -35.0})

static func _round(pg: BkrPoolGen, c: BkrPoolGen.Cell, r: float, pillar: bool) -> void:
	var g := pg.g
	var ctr := _cc(c)
	_carve(pg, c, 3.0, ctr)
	g._r_seg(ctr, ctr, r + 0.4)
	_ring(pg, c, ctr, r, c.h, _door_angles(c, ctr))
	if pillar:
		pg.cyls.append({"x": ctr.x, "z": ctr.y, "r": 0.8, "y0": 0.0, "h": c.h, "kind": "wall"})
		_basin(pg, c, _rect_c(ctr + Vector2(2.6, 0), Vector2(2.0, 5.0)), _depth(pg, c), "")
		if c.lit:
			for k in 4:
				var a := float(k) * TAU / 4.0 + 0.4
				pg.fix("glow", ctr.x + cos(a) * 1.1, c.h - 0.5, ctr.y + sin(a) * 1.1, pg.lux_of(c, k), pg.kelvin_of(c), {"range": 5.0})
	else:
		_basin(pg, c, _rect_c(ctr, Vector2(6.5, 6.5)), _depth(pg, c), _tile(pg, c), {"steps_w": 2.4})
		if c.lit:
			pg.sky(c, ctr.x - 1.5, ctr.y - 1.5, 3.0, 3.0, pg.lux_of(c), pg.kelvin_of(c), 8.0)
	g.free_pts.append(ctr + Vector2(0, r - 1.2))

static func _r11(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# pataugeoire (norme <= 0,40 m) : plage seche autour, bassin pellicule bordé d'une marche de 14 cm
	var g := pg.g
	var inner := c.rect()
	var d := _dims(c, 3.0)
	var pool := _rect_c(_cc(c), d)
	var rects := BkrPoolGen.rect_sub([inner], pool)
	for r: Rect2 in rects:
		g._blk(r.position.x, r.position.y, r.end.x, r.end.y, {"h": DRY_Y, "kind": "floor"})
	# marche intermediaire tout autour, puis une plage d'eau a 10 cm sur une moitie
	var ring := pool.grow(-0.0)
	for e in [Rect2(ring.position.x, ring.position.y, ring.size.x, 0.4), Rect2(ring.position.x, ring.end.y - 0.4, ring.size.x, 0.4),
			Rect2(ring.position.x, ring.position.y, 0.4, ring.size.y), Rect2(ring.end.x - 0.4, ring.position.y, 0.4, ring.size.y)]:
		var er: Rect2 = e
		g._blk(er.position.x, er.position.y, er.end.x, er.end.y, {"h": 0.14, "kind": "floor"})
	g._blk(pool.position.x + 0.4, pool.position.y + 0.4, pool.position.x + pool.size.x * 0.5, pool.end.y - 0.4, {"h": 0.12, "kind": "floor"})
	if c.lit:
		_ceil_grid(pg, c, inner.grow(-2.0), 4.0, "ceil", pg.lux_of(c), pg.kelvin_of(c), {"w": 2.4, "d": 2.4})
	g.free_pts.append(pool.get_center())

# objet pose sur la plage seche (DRY_Y) ou au sol : modeles Poly Haven CC0 (ArchExtras)
static func _prop(pg: BkrPoolGen, x: float, z: float, kind: String, yaw: int, y: float = DRY_Y) -> void:
	var g := pg.g
	if g._in(x, z) and x > 0.6 and x < BkrGrammarGen.SPAN - 0.6 and z > 0.6 and z < BkrGrammarGen.SPAN - 0.6:
		g.furniture.append({"kind": kind, "x": x, "y": y, "z": z, "yaw": yaw})

# mobilier d'une plage : panneau « sol glissant », chaises, poubelle, bouee murale (rare et epars)
static func _deck_props(pg: BkrPoolGen, c: BkrPoolGen.Cell, salt: int) -> void:
	if _h(pg, c, salt) < 0.55:
		_prop(pg, c.x0 + 3.0 + 18.0 * _h(pg, c, salt + 1), c.z0 + 2.2, "wet_sign", int(_h(pg, c, salt + 2) * 4.0))
	if _h(pg, c, salt + 3) < 0.4:
		for k in 1 + int(_h(pg, c, salt + 4) * 2.99):
			_prop(pg, c.x0 + C - 2.0, c.z0 + 4.0 + k * 1.1, "pool_chair", 3)
	if _h(pg, c, salt + 5) < 0.35:
		_prop(pg, c.x0 + 1.2, c.z0 + C - 1.2, "trash_can", 0)
	if _h(pg, c, salt + 6) < 0.5:
		_prop(pg, c.x0 + 6.0 + 12.0 * _h(pg, c, salt + 7), c.z0 + 0.32, "lifebuoy", 0)

static func _r12(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# bassin a vagues : plage en pente douce de 10 % (marches de 5 cm tous les 50 cm) jusqu'a 2,2 m,
	# grille de machinerie au fond (submecanophobie), projecteurs lateraux
	var g := pg.g
	var inner := c.rect()
	pg.slab(c, inner, DRY_Y)
	var bx := c.x0 + 2.0; var bz := c.z0 + 4.0
	var bw := C - 4.0; var bd := C - 6.0
	var dep := 2.2 - BkrPoolGen.WATER
	var bs := _basin(pg, c, Rect2(bx, bz, bw, bd), dep, _tile(pg, c), {"no_steps": true})
	var n := int(bd / 0.5)
	for k in n:
		var top := -dep * float(k) / float(n)
		if top + dep > 0.01:
			g._blk(bx, bz + k * 0.5, bx + bw, bz + (k + 1) * 0.5, {"y0": -dep, "h": top + dep})
	c.edges.append(["B%d" % (c.nb_basin - 1), "floor", ""])
	# grille au fond du grand bain + bourdonnement de pompe
	var gxw := bx + bw * 0.5
	g._blk(gxw - 1.5, bz + bd - 0.05, gxw + 1.5, bz + bd + 0.02, {"y0": -dep + 0.15, "h": 1.5, "kind": "dark", "nocol": true})
	for s in 17:
		var u := gxw - 1.45 + s * 0.18
		g._blk(u - 0.02, bz + bd - 0.09, u + 0.02, bz + bd - 0.05, {"y0": -dep + 0.15, "h": 1.5, "kind": "frame", "nocol": true})
	g.grates.append({"x": gxw, "y": -dep + 0.9, "z": bz + bd - 0.1})
	_deck_props(pg, c, 300)
	pg.paints.append({"t": "waves", "x": bx, "z": bz, "w": bw, "d": bd, "amp": 0.06})
	if c.lit:
		for s2: float in [0.0, 1.0]:
			pg.fix("flood", c.x0 + 0.6 + s2 * (C - 1.2), c.h - 1.0, c.z0 + C * 0.5, pg.lux_of(c), pg.kelvin_of(c),
				{"yaw": -PI * 0.5 if s2 < 0.5 else PI * 0.5, "pitch": -40.0})
	if bs.is_empty():
		return

static func _r13(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# riviere lente : chenal en boucle de 3,5 m, 1 m de fond, courant de 0,5 m/s ; ilot central sec
	var g := pg.g
	var o := 2.0; var w := 3.5
	var dep := 1.0 - BkrPoolGen.WATER
	var X0 := c.x0 + o; var Z0 := c.z0 + o; var X1 := c.x0 + C - o; var Z1 := c.z0 + C - o
	var nrect := Rect2(X0, Z0, X1 - X0, w)
	var srect := Rect2(X0, Z1 - w, X1 - X0, w)
	var wrect := Rect2(X0, Z0 + w, w, Z1 - Z0 - 2.0 * w)
	var erect := Rect2(X1 - w, Z0 + w, w, Z1 - Z0 - 2.0 * w)
	pg.basin_r(c, nrect, dep, "blue", {"open": [1], "steps_dir": Vector2(0, 1)})
	pg.basin_r(c, srect, dep, "blue", {"open": [0], "steps_dir": Vector2(0, -1)})
	pg.basin_r(c, wrect, dep, "blue", {"open": [0, 1], "no_steps": true})
	pg.basin_r(c, erect, dep, "blue", {"open": [0, 1], "no_steps": true})
	c.edge("B0", "B2", true); c.edge("B2", "B1", true); c.edge("B1", "B3", true); c.edge("B3", "B0", true)
	# parois immergees de l'ilot (les cotes ouverts des chenaux)
	var isl := Rect2(X0 + w, Z0 + w, X1 - X0 - 2.0 * w, Z1 - Z0 - 2.0 * w)
	for e in [Rect2(isl.position.x, isl.position.y - 0.1, isl.size.x, 0.2), Rect2(isl.position.x, isl.end.y - 0.1, isl.size.x, 0.2),
			Rect2(isl.position.x - 0.1, isl.position.y, 0.2, isl.size.y), Rect2(isl.end.x - 0.1, isl.position.y, 0.2, isl.size.y)]:
		var er: Rect2 = e
		g._blk(er.position.x, er.position.y, er.end.x, er.end.y, {"y0": -dep, "h": dep})
	g._blk(isl.position.x, isl.position.y, isl.end.x, isl.end.y, {"h": DRY_Y, "kind": "floor"})
	# courant horaire (vecteur applique au joueur, rapport : 0,4-0,6 m/s)
	var v := lerpf(0.4, 0.6, _h(pg, c, 17))
	pg.currents.append({"x": nrect.position.x, "z": nrect.position.y, "w": nrect.size.x, "d": nrect.size.y, "vx": v, "vz": 0.0})
	pg.currents.append({"x": erect.position.x, "z": erect.position.y - w, "w": erect.size.x, "d": erect.size.y + w, "vx": 0.0, "vz": v})
	pg.currents.append({"x": srect.position.x, "z": srect.position.y, "w": srect.size.x, "d": srect.size.y, "vx": -v, "vz": 0.0})
	pg.currents.append({"x": wrect.position.x, "z": wrect.position.y, "w": wrect.size.x, "d": wrect.size.y + w, "vx": 0.0, "vz": -v})
	if c.lit:
		for k in 8:
			var a := float(k) / 8.0
			var side := k % 4
			var px := c.x0 + 0.35 if side == 0 else (c.x0 + C - 0.35 if side == 1 else c.x0 + 4.0 + a * 16.0)
			var pz := c.z0 + 4.0 + a * 16.0 if side < 2 else (c.z0 + 0.35 if side == 2 else c.z0 + C - 0.35)
			pg.fix("sconce", px, 2.4, pz, pg.lux_of(c), pg.kelvin_of(c))
		pg.sky(c, isl.get_center().x - 1.5, isl.get_center().y - 1.5, 3.0, 3.0, pg.lux_of(c) * 1.5, 5500.0, 5.0)
	g.free_pts.append(isl.get_center())

# ================================================================== famille 3 : grands halls
static func _r14(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	var g := pg.g
	var spawn_cell := c.gx == 0 and c.gz == 0
	if not spawn_cell and _h(pg, c, 18) < 0.6:
		var bw := lerpf(10.0, 18.0, _h(pg, c, 19)); var bd := lerpf(10.0, 18.0, _h(pg, c, 20))
		var bx := c.x0 + 3.0 + (C - 6.0 - bw) * _h(pg, c, 21)
		var bz := c.z0 + 3.0 + (C - 6.0 - bd) * _h(pg, c, 22)
		_basin(pg, c, Rect2(roundf(bx), roundf(bz), roundf(bw), roundf(bd)), _depth(pg, c), _tile(pg, c))
	_pillars(pg, c, Rect2(c.x0 + 1.5, c.z0 + 1.5, C - 3.0, C - 3.0), _h(pg, c, 23) < 0.3)
	if c.lit:
		# baies hautes (vide blanc en partie haute d'un mur) + puits zenithaux : contre-jour des piliers
		var wz := c.z0 + 0.25
		for k in 3:
			var x := c.x0 + 4.0 + k * 8.0
			g._blk(x - 1.6, wz - 0.03, x + 1.6, wz + 0.03, {"y0": c.h - 3.4, "h": 2.6, "kind": "void_white", "nocol": true})
		var n := 1 + int(_h(pg, c, 24) * 2.99)
		for k2 in n:
			var w := lerpf(3.0, 6.0, _h(pg, c, 25 + k2))
			pg.sky(c, c.x0 + 3.0 + (C - 6.0 - w) * pg.hf(c.gx * 3 + k2, c.gz, 2638), c.z0 + 3.0 + (C - 6.0 - w) * pg.hf(c.gx, c.gz * 3 + k2, 2639), w, w, pg.lux_of(c, k2), pg.kelvin_of(c))
	for k3 in 3:
		g.free_pts.append(Vector2(c.x0 + 2.0, c.z0 + 4.0 + k3 * 7.0))
	pg.probes.append({"x": c.x0 + C * 0.5, "z": c.z0 + C * 0.5, "w": C - 0.4, "d": C - 0.4, "h": c.h})

static func _r15(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# galerie d'arches plein cintre : piedroits + tympans, travee de 4 a 6 m
	var g := pg.g
	var bay := roundf(lerpf(4.0, 6.0, _h(pg, c, 26)))
	var spring := minf(c.h - 0.6, lerpf(2.8, 3.6, _h(pg, c, 27)))
	var rows := [c.z0 + 8.0, c.z0 + 16.0] if _h(pg, c, 28) < 0.6 else [c.z0 + 12.0]
	var along_x := _h(pg, c, 29) < 0.5
	for rr in rows:
		var a := 1.0
		while a < C - 1.5:
			var p0 := a; var p1 := a + 0.8
			var o0 := a + 0.8; var o1 := minf(a + bay, C - 1.0)
			if along_x:
				g._blk(c.x0 + p0, rr - 0.4, c.x0 + p1, rr + 0.4)
				if o1 > o0: g._blk(c.x0 + o0, rr - 0.4, c.x0 + o1, rr + 0.4, {"y0": spring, "h": maxf(0.4, c.h - spring + 0.02), "kind": "arch_wall", "nocol": true})
			else:
				var cz := float(rr) - c.z0 + c.x0
				g._blk(cz - 0.4, c.z0 + p0, cz + 0.4, c.z0 + p1)
				if o1 > o0: g._blk(cz - 0.4, c.z0 + o0, cz + 0.4, c.z0 + o1, {"y0": spring, "h": maxf(0.4, c.h - spring + 0.02), "kind": "arch_wall", "nocol": true})
			g.free_pts.append(Vector2(c.x0 + (o0 + o1) * 0.5, float(rr) + 2.0) if along_x else Vector2(float(rr) - c.z0 + c.x0 + 2.0, c.z0 + (o0 + o1) * 0.5))
			if c.lit:
				# lumieres rasantes qui traversent les travees
				var fx := c.x0 + (o0 + o1) * 0.5 if along_x else float(rr) - c.z0 + c.x0
				var fz := float(rr) if along_x else c.z0 + (o0 + o1) * 0.5
				if pg.hf(c.gx * 13 + int(a), c.gz, 2170) < 0.35:
					pg.fix("slot", fx, c.h, fz, pg.lux_of(c), pg.kelvin_of(c), {"along_x": not along_x})
			a += bay
	if _h(pg, c, 31) < 0.55:
		var r := Rect2(c.x0 + 2.0, c.z0 + 2.0, C - 4.0, 4.0) if along_x else Rect2(c.x0 + 2.0, c.z0 + 2.0, 4.0, C - 4.0)
		_basin(pg, c, r, _depth(pg, c), _tile(pg, c))

static func _r16(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# puits de lumiere zenithal unique (Therme de Vals) : faisceau directionnel 500-800 lx
	var d := _dims(c, 4.0)
	var ctr := _cc(c)
	_basin(pg, c, _rect_c(ctr, d * 0.6), _depth(pg, c), _tile(pg, c))
	pg.g._blk(c.x0 + 2.0, c.z0 + 2.0, c.x0 + 6.0, c.z0 + 6.0, {"h": DRY_Y, "kind": "floor"})
	if c.lit:
		pg.sky(c, ctr.x - 2.0, ctr.y - 2.0, 4.0, 4.0, pg.lux_of(c), pg.kelvin_of(c), lerpf(18.0, 32.0, _h(pg, c, 32)))

static func _r17(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# fenetres sur le « vide blanc » (6 000-6 800 K) : mur epais perce de 2-3 baies laiteuses
	var g := pg.g
	var wz := c.z0 + 16.0
	var t := 0.6
	var nwin := 2 + int(_h(pg, c, 33) < 0.5)
	var span0 := c.x0 + 3.0; var span1 := c.x0 + C - 3.0
	var ww := 2.6
	var step := (span1 - span0) / float(nwin)
	var top := minf(c.h - 0.4, 3.6)
	for k in nwin:
		var x := span0 + step * (k + 0.5)
		g._blk(span0 + step * k, wz - t * 0.5, x - ww * 0.5, wz + t * 0.5)
		g._blk(x + ww * 0.5, wz - t * 0.5, span0 + step * (k + 1), wz + t * 0.5)
		g._blk(x - ww * 0.5, wz - t * 0.5, x + ww * 0.5, wz + t * 0.5, {"h": 0.9})
		g._blk(x - ww * 0.5, wz - t * 0.5, x + ww * 0.5, wz + t * 0.5, {"y0": top, "h": maxf(0.4, c.h - top + 0.02), "nocol": true})
		g._blk(x - ww * 0.5, wz - 0.03, x + ww * 0.5, wz + 0.03, {"y0": 0.9, "h": top - 0.9, "kind": "void_white"})
		g.skylights.append({"x": x - 1.0, "z": wz - 3.0, "w": 2.0, "d": 2.0, "depth": 2.0, "kelvin": 6500.0, "lux": pg.lux_of(c, k), "tilt": 40.0, "yaw": PI})
	# passage d'un cote a l'autre du mur perce
	g._blk(c.x0 + 0.2, wz - t * 0.5, span0, wz + t * 0.5)
	if _h(pg, c, 34) < 0.5:
		_basin(pg, c, Rect2(c.x0 + 3.0, c.z0 + 4.0, C - 6.0, 9.0), _depth(pg, c), "blue" if c.zone == 5 else "")
	g.free_pts.append(Vector2(c.x0 + 2.0, c.z0 + 20.0))

static func _r18(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# cathedrale a mezzanines superposees : coursives a 4,5 m et 9 m reliees par des volees normees
	var g := pg.g
	var y1 := 4.5; var y2 := minf(9.0, c.h - 3.0)
	var bw := 4.0
	g.blocks.append({"x": c.x0 + 0.2 + bw * 0.5, "z": c.z0 + C * 0.5, "w": bw, "d": C - 0.4, "kind": "floor", "rot": 0.0, "y0": y1 - 0.3, "h": 0.3})
	g.blocks.append({"x": c.x0 + C * 0.5, "z": c.z0 + 0.2 + bw * 0.5, "w": C - 0.4, "d": bw, "kind": "floor", "rot": 0.0, "y0": y2 - 0.3, "h": 0.3})
	# garde-corps (verre laiteux, sans collision au-dessus de 1,05 m)
	g._blk(c.x0 + 0.2 + bw, c.z0 + 0.2, c.x0 + 0.26 + bw, c.z0 + C - 0.2, {"y0": y1, "h": 1.05, "kind": "frame"})
	g._blk(c.x0 + 0.2, c.z0 + 0.2 + bw, c.x0 + C - 0.2, c.z0 + 0.26 + bw, {"y0": y2, "h": 1.05, "kind": "frame"})
	var run1 := roundf(y1 / 0.17) * 0.29
	g.stairs.append({"x": c.x0 + 6.0, "y": 0.0, "z": c.z0 + C - 1.0 - run1, "dx": 0.0, "dz": 1.0, "w": 1.8, "rise": y1, "run": run1})
	var run2 := roundf((y2 - y1) / 0.17) * 0.29
	g.stairs.append({"x": c.x0 + 0.2 + bw * 0.5, "y": y1, "z": c.z0 + C - 1.0 - run2, "dx": 0.0, "dz": -1.0, "w": 1.8, "rise": y2 - y1, "run": run2})
	c.edge("floor", "mezz1", true); c.edge("mezz1", "mezz2", true)
	_basin(pg, c, Rect2(c.x0 + 8.0, c.z0 + 8.0, 13.0, 11.0), _depth(pg, c), _tile(pg, c))
	if c.lit:
		# eclairage stratifie : haut brillant (450 lx), fond sombre (60 lx)
		pg.sky(c, c.x0 + 12.0, c.z0 + 10.0, 5.0, 5.0, 450.0, pg.kelvin_of(c), 15.0)
		# (plus de grille d'appliques a 2,6 m : sous une nef de 10 m elles flottaient en plein vide ;
		# le budget de lumiere complete par des puits zenithaux doux)
	pg.probes.append({"x": c.x0 + C * 0.5, "z": c.z0 + C * 0.5, "w": C - 0.4, "d": C - 0.4, "h": c.h})

static func _r19(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# cour-bassin a ilots et plateformes reliees par des ponts secs
	var g := pg.g
	var b := Rect2(c.x0 + 2.0, c.z0 + 2.0, C - 4.0, C - 4.0)
	var dep := _depth(pg, c)
	_basin(pg, c, b, dep, _tile(pg, c))
	var n := 2 + int(_h(pg, c, 35) * 2.99)
	for k in n:
		var s := lerpf(3.0, 5.0, pg.hf(c.gx * 7 + k, c.gz, 2180))
		var p := Vector2(b.position.x + 2.5 + (b.size.x - 5.0 - s) * pg.hf(c.gx, c.gz * 7 + k, 2181), b.position.y + 2.5 + (b.size.y - 5.0 - s) * pg.hf(c.gx + k, c.gz, 2182))
		p = Vector2(roundf(p.x), roundf(p.y))
		g._blk(p.x, p.y, p.x + s, p.y + s, {"y0": -dep, "h": dep + DRY_Y})
		# pont jusqu'au bord le plus proche (dalle de 1,2 m)
		var ctr := p + Vector2(s, s) * 0.5
		if absf(ctr.x - b.position.x) < absf(b.end.x - ctr.x):
			g._blk(b.position.x - 0.3, ctr.y - 0.6, p.x, ctr.y + 0.6, {"y0": DRY_Y - 0.2, "h": 0.2, "kind": "floor"})
		else:
			g._blk(p.x + s, ctr.y - 0.6, b.end.x + 0.3, ctr.y + 0.6, {"y0": DRY_Y - 0.2, "h": 0.2, "kind": "floor"})
		c.edge("floor", "ile%d" % k, true)
		g.free_pts.append(ctr)
	if c.lit:
		pg.sky(c, c.x0 + 9.0, c.z0 + 9.0, 6.0, 6.0, pg.lux_of(c), pg.kelvin_of(c), 5.0)

static func _r20(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# halle sportive : bassin de 20 x 10 m a 6 couloirs, plots de depart, gradins, rampes EN 12193
	var g := pg.g
	pg.slab(c, c.rect(), DRY_Y)
	var b := Rect2(c.x0 + 2.0, c.z0 + 7.0, 20.0, 10.0)
	_basin(pg, c, b, _depth(pg, c), "", {"lanes": true, "steps_w": 1.2})
	for l in 6:
		var lz := b.position.y + (float(l) + 0.5) * b.size.y / 6.0
		g._furn(b.position.x - 0.45, lz, "pool_start", 1)
	# gradins : 4 rangs de 45 cm sur 80 cm
	for k in 4:
		g._blk(c.x0 + 2.0, c.z0 + 18.6 + k * 0.8, c.x0 + C - 2.0, c.z0 + 19.4 + k * 0.8, {"h": DRY_Y + 0.45 * float(k + 1), "kind": "floor"})
	if c.lit:
		for k2 in 4:
			pg.fix("flood", c.x0 + 3.0 + k2 * 6.0, c.h - 0.5, c.z0 + 0.6, pg.lux_of(c, k2), pg.kelvin_of(c), {"yaw": 0.0, "pitch": -55.0})
	_deck_props(pg, c, 310)
	pg.probes.append({"x": c.x0 + C * 0.5, "z": c.z0 + C * 0.5, "w": C - 0.4, "d": C - 0.4, "h": c.h})

# ================================================================== famille 4 : verticalite
static func _r21(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# escalier carrele qui plonge dans un bassin profond (canon) : 0 -> 1,8 m
	var g := pg.g
	var dep := lerpf(1.6, 1.8, _h(pg, c, 36)) - BkrPoolGen.WATER + (1.2 if c.zone == 4 else 0.0)
	var sw := roundf(lerpf(2.0, 3.5, _h(pg, c, 37)))
	var run := roundf(dep / 0.17) * 0.29
	var b := Rect2(c.x0 + 4.0, c.z0 + 3.0, C - 8.0, C - 6.0)
	_basin(pg, c, b, dep, _tile(pg, c), {"no_steps": true})
	var sx := b.position.x + 1.0 + (b.size.x - sw - 2.0) * _h(pg, c, 38) + sw * 0.5
	g.stairs.append({"x": sx, "y": -dep, "z": b.position.y + run, "dx": 0.0, "dz": -1.0, "w": sw, "rise": dep, "run": run})
	c.edges.append(["B%d" % (c.nb_basin - 1), "floor", ""])
	if c.lit:
		# lumiere haute qui decline vers le bas
		pg.sky(c, sx - 1.5, b.position.y - 1.0, 3.0, 3.0, pg.lux_of(c), pg.kelvin_of(c), 30.0)
	g.free_pts.append(Vector2(c.x0 + 2.0, c.z0 + 1.5))

static func _r22(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# escalier monumental en ziggourat (La Muralla Roja) : gradins de 17 cm sur 29 cm vers une terrasse
	var g := pg.g
	var ctr := _cc(c)
	var n := mini(18, int((c.h - 3.0) / 0.17))
	var s0 := 16.0
	for k in n:
		var s := s0 - 2.0 * 0.29 * float(k)
		if s < 3.0:
			break
		g._blk(ctr.x - s * 0.5, ctr.y - s * 0.5, ctr.x + s * 0.5, ctr.y + s * 0.5, {"h": 0.17 * float(k + 1), "kind": "floor"})
	c.edge("floor", "terrasse", true)
	if c.lit:
		pg.sky(c, ctr.x - 2.5, ctr.y - 2.5, 5.0, 5.0, pg.lux_of(c), pg.kelvin_of(c), 12.0)
	g.free_pts.append(ctr)

static func _r23(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# tour d'escalier en colimacon (The Towers) : 16 marches de 17 cm par tour, sans fin vers le haut
	var g := pg.g
	var ctr := _cc(c)
	_carve(pg, c, 2.4, ctr)
	g._r_seg(ctr, ctr, 3.4)
	_ring(pg, c, ctr, 3.0, c.h, _door_angles(c, ctr))
	pg.cyls.append({"x": ctr.x, "z": ctr.y, "r": 0.55, "y0": 0.0, "h": c.h, "kind": "wall"})
	var per_turn := 16
	var rise := 0.17
	var nsteps := int((c.h - 2.4) / rise)
	for i in nsteps:
		var a := float(i) * TAU / float(per_turn) + _h(pg, c, 39) * TAU
		var rm := 1.75
		var p := ctr + Vector2(cos(a), sin(a)) * rm
		var y := rise * float(i + 1)
		if y < 2.3:
			# premier quart de tour au sol : on garde le passage des portes libre
			continue
		g.blocks.append({"x": p.x, "z": p.y, "w": 2.3, "d": 0.78, "kind": "floor", "rot": -a, "y0": y - 0.17, "h": 0.17})
	# depart : volee droite jusqu'au premier palier
	var a0 := _h(pg, c, 39) * TAU + 14.0 * TAU / float(per_turn)
	var start := ctr + Vector2(cos(a0), sin(a0)) * 1.75
	g.stairs.append({"x": start.x, "y": 0.0, "z": start.y, "dx": 0.0, "dz": 0.0 + 1.0, "w": 1.6, "rise": 0.0001, "run": 0.3})
	var turn_h := rise * float(per_turn)
	# boucle sans fin : arrive deux tours plus haut, on est ramene un tour plus bas (hors de vue)
	g.portals.append({"x": ctr.x, "z": ctr.y, "y": 2.3 + turn_h * 2.0, "r": 3.0, "kind": "pool_spiral", "drop": turn_h})
	c.edge("floor", "spirale", true)
	if c.lit or true:
		for k in int(c.h / 3.5):
			var ak := float(k) * 1.9
			# le modele sort du mur vers +z : tourne vers l'axe du colimacon
			pg.fix("sconce", ctr.x + cos(ak) * 2.85, 1.8 + k * 3.5, ctr.y + sin(ak) * 2.85, pg.lux_of(c, k), pg.kelvin_of(c), {"yaw": atan2(-cos(ak), -sin(ak))})

static func _r24(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# cage d'escaliers carres superposes autour d'un vide central (POOLS ch. 3) ; toboggan dans le vide
	var g := pg.g
	var ctr := _cc(c)
	_carve(pg, c, 2.4, ctr)
	var hs := 4.0
	g._r_rect(ctr.x - hs - 0.2, ctr.y - hs - 0.2, ctr.x + hs + 0.2, ctr.y + hs + 0.2, 1)
	var fl := 1.53
	var floors := mini(3, int((c.h - 2.5) / (fl * 4.0)) + 1)
	var y := 0.0
	var dirs := [Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1)]
	for f in floors * 4:
		var d: Vector2 = dirs[f % 4]
		var side := Vector2(-d.y, d.x)
		var start := ctr - d * (hs - 1.2) - side * (hs - 0.7)
		var run := roundf(fl / 0.17) * 0.29
		g.stairs.append({"x": start.x, "y": y, "z": start.y, "dx": d.x, "dz": d.y, "w": 1.2, "rise": fl, "run": run})
		y += fl
		var land := start + d * (run + 0.6)
		g._blk(land.x - 0.7, land.y - 0.7, land.x + 0.7, land.y + 0.7, {"y0": y - 0.25, "h": 0.25, "kind": "floor"})
	c.edge("floor", "palier", true)
	if _h(pg, c, 40) < 0.5 and y > 3.0:
		g.slides.append({"x": ctr.x, "y": y, "z": ctr.y - 1.0, "dx": 0.0, "dz": 1.0, "drop": y - 0.2, "run": hs - 0.5, "color": int(_h(pg, c, 41) * 4.0)})
		c.edge("palier", "floor", false)
	if c.lit:
		pg.sky(c, ctr.x - 1.5, ctr.y - 1.5, 3.0, 3.0, pg.lux_of(c), pg.kelvin_of(c), 0.0)

static func _r25(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# salle de toboggans (tubes verts/jaunes) : depart en hauteur, 1 a 3 tubes vers un bassin de reception
	var g := pg.g
	var py := minf(c.h - 2.6, 4.2)
	g._blk(c.x0 + 2.0, c.z0 + 2.0, c.x0 + 8.0, c.z0 + 10.0, {"y0": py - 0.3, "h": 0.3, "kind": "floor"})
	for pp in [Vector2(c.x0 + 2.2, c.z0 + 2.2), Vector2(c.x0 + 7.8, c.z0 + 2.2), Vector2(c.x0 + 2.2, c.z0 + 9.8), Vector2(c.x0 + 7.8, c.z0 + 9.8)]:
		var q: Vector2 = pp
		g._blk(q.x - 0.25, q.y - 0.25, q.x + 0.25, q.y + 0.25, {"h": py - 0.3})
	var run := roundf(py / 0.17) * 0.29
	g.stairs.append({"x": c.x0 + 5.0, "y": 0.0, "z": c.z0 + 10.0 + run, "dx": 0.0, "dz": -1.0, "w": 1.6, "rise": py, "run": run})
	var recv := Rect2(c.x0 + 14.0, c.z0 + 3.0, 8.0, 16.0)
	_basin(pg, c, recv, _depth(pg, c), "blue")
	var ns := 1 + int(_h(pg, c, 42) * 2.99)
	for k in ns:
		g.slides.append({"x": c.x0 + 8.0, "y": py, "z": c.z0 + 3.5 + k * 3.0, "dx": 1.0, "dz": 0.0, "drop": py - 0.1, "run": 6.5 + k, "color": (int(_h(pg, c, 43) * 4.0) + k) % 4})
	c.edge("floor", "depart", true)
	c.edge("depart", "B0", false)
	if c.lit:
		_ceil_grid(pg, c, Rect2(c.x0 + 2.0, c.z0 + 2.0, C - 4.0, C - 4.0), 8.0, "ceil", pg.lux_of(c), pg.kelvin_of(c), {"w": 1.8, "d": 1.8})

static func _r26(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# fosse de plongeon (FINA) : bassin de 3,7-4,5 m, tour a plateformes 3 / 5 / 7,5 / 10 m (echelles)
	var g := pg.g
	pg.slab(c, c.rect(), DRY_Y)
	var b := Rect2(c.x0 + 2.0, c.z0 + 6.0, 20.0, 15.0)
	var dep := _depth(pg, c)
	_basin(pg, c, b, dep, "dark" if c.zone == 4 else "", {"steps_max": 1.6, "ladder": true})
	var tx := c.x0 + 9.0; var tz := c.z0 + 2.2
	g._blk(tx, tz, tx + 3.0, tz + 3.0, {"h": c.h, "kind": "wall"})
	var levels := [3.0, 5.0, 7.5, 10.0]
	for k in levels.size():
		var ly: float = levels[k]
		if ly > c.h - 2.6:
			break
		g._blk(tx - 0.5, tz + 3.0, tx + 3.5, tz + 3.0 + 1.5 + k * 0.6, {"y0": DRY_Y + ly - 0.25, "h": 0.25, "kind": "floor"})
		pg.climbs.append({"x": tx + 3.2, "z": tz + 1.5, "y0": DRY_Y, "y1": DRY_Y + ly + 0.3, "nx": -1.0, "nz": 0.0})
	g._furn(c.x0 + 4.0, b.position.y - 0.3, "diving_board", 0)
	c.edge("floor", "tour", true)
	c.edge("tour", "B0", false)
	if c.lit:
		for k2 in 3:
			pg.fix("flood", c.x0 + 0.6, c.h - 0.8, c.z0 + 7.0 + k2 * 5.0, pg.lux_of(c, k2), pg.kelvin_of(c), {"yaw": -PI * 0.5, "pitch": -45.0})
	pg.probes.append({"x": c.x0 + C * 0.5, "z": c.z0 + C * 0.5, "w": C - 0.4, "d": C - 0.4, "h": c.h})

# ================================================================== famille 5 : annexes seches
# toutes posent une plage carrelee a DRY_Y : le passage par une plage (R27) est donc inclus (sas)
static func _dry_base(pg: BkrPoolGen, c: BkrPoolGen.Cell, kind: String = "floor") -> void:
	pg.slab(c, c.rect(), DRY_Y, kind)

static func _r27(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# plage seche carrelee (9 x 4,5 x 3,8 m au rapport) : une piece de transition creusee dans la
	# masse, un bord de bassin peu profond (SHW x 1) le long du mur sud, des flaques, plafonniers IP65
	# (c'etait un hall vide de 24 m, capture m19)
	var g := pg.g
	_dry_base(pg, c)
	var r := _annex_room(pg, c, Vector2(12.0, 8.0))
	var wet := _h(pg, c, 44) < 0.6
	if wet:
		_basin(pg, c, Rect2(r.position.x + 1.5, r.end.y - 3.0, r.size.x - 3.0, 2.5), lerpf(0.3, 0.9, _h(pg, c, 45)), "")
	for k in 3:
		g.damp.append([r.position.x + 2.0 + 3.5 * k, r.position.y + 1.5 + 2.0 * pg.hf(c.gx + k, c.gz, 2190), 0.5 + 0.5 * pg.hf(c.gx, c.gz + k, 2191)])
	# mobilier adosse aux murs de la piece, hors des bandes de passage : premier emplacement libre
	var x0 := r.position.x; var x1 := r.end.x; var z0 := r.position.y; var z1 := r.end.y
	var sets := [
		["lifebuoy", [[Vector2(x0 + 2.0, z0 + 0.32), 0], [Vector2(x1 - 2.0, z0 + 0.32), 0], [Vector2(x0 + 0.32, z0 + 2.5), 1], [Vector2(x1 - 0.32, z0 + 2.5), 3]]],
		["pool_chair", [[Vector2(x1 - 0.6, z0 + 1.6), 3], [Vector2(x0 + 0.6, z0 + 1.6), 1], [Vector2(x1 - 0.6, z1 - 3.6), 3]]],
		["pool_chair", [[Vector2(x1 - 0.6, z0 + 2.7), 3], [Vector2(x0 + 0.6, z0 + 2.7), 1], [Vector2(x0 + 0.6, z1 - 3.6), 1]]],
		["trash_can", [[Vector2(x0 + 0.6, z0 + 0.6), 0], [Vector2(x1 - 0.6, z0 + 0.6), 0], [Vector2(x0 + 0.6, z1 - 3.4), 0]]],
	]
	for st in sets:
		for cand in st[1]:
			var q: Vector2 = cand[0]
			if _clear_of_ops(c, r, q) and not _taken(pg, q):
				_prop(pg, q.x, q.y, st[0], cand[1])
				break
	_prop(pg, x0 + 2.5 + 7.0 * _h(pg, c, 322), z0 + 2.6, "wet_sign", int(_h(pg, c, 323) * 4.0))
	if c.lit:
		_ceil_grid(pg, c, r.grow(-1.5), 3.0, "ceil", pg.lux_of(c), pg.kelvin_of(c), {"w": 0.6, "d": 0.6})
	g.free_pts.append(Vector2(r.get_center().x, r.position.y + 2.0))

static func _taken(pg: BkrPoolGen, q: Vector2) -> bool:
	for f in pg.g.furniture:
		if Vector2(float(f["x"]), float(f["z"])).distance_to(q) < 0.9:
			return true
	return false

# vrai si p (contre un mur de la piece r) n'est dans aucune bande d'entree des couloirs de _carve :
# abscisse des seuils nord/sud et du centre sur les murs nord/sud, ordonnee des seuils est/ouest
static func _clear_of_ops(c: BkrPoolGen.Cell, r: Rect2, p: Vector2) -> bool:
	var ctr := r.get_center()
	var near_ns := minf(absf(p.y - r.position.y), absf(p.y - r.end.y)) < 1.2
	var near_ew := minf(absf(p.x - r.position.x), absf(p.x - r.end.x)) < 1.2
	if near_ns and absf(p.x - ctr.x) < 1.9:
		return false
	for o in c.ops:
		var q: Vector2 = o["p"]; var n: Vector2 = o["n"]
		var hw := maxf(float(o["w"]), 2.4) * 0.5 + 0.7
		if absf(n.x) > 0.5:
			if near_ew and absf(p.y - q.y) < hw:
				return false
		elif near_ns and absf(p.x - q.x) < hw:
			return false
	return true

# annexe seche a l'echelle du rapport : la piece (dims de l'archetype) est creusee dans la masse au
# centre de la salle, reliee aux seuils par des couloirs de 2,4 m (les vestiaires, douches et WC
# occupaient toute la cellule de 24 m : un hall vide avec une rangee de casiers, capture m19)
static func _annex_room(pg: BkrPoolGen, c: BkrPoolGen.Cell, size: Vector2) -> Rect2:
	var ctr := _cc(c)
	_carve(pg, c, 2.4, ctr)
	var r := _rect_c(ctr, size)
	pg.g._r_rect(r.position.x, r.position.y, r.end.x, r.end.y, 1)
	pg.g.free_pts.append(ctr)
	return r

# rangee de mobilier le long de x, decoupee hors des bandes de passage : les couloirs de _carve
# entrent a l'abscisse de chaque seuil nord/sud et a l'ordonnee de chaque seuil est/ouest ;
# aucune rangee adossee a un mur ne doit les boucher
static func _row_x(pg: BkrPoolGen, c: BkrPoolGen.Cell, x0: float, x1: float, z0: float, z1: float, extra: Dictionary, wall: bool = true) -> void:
	if not wall:
		# rangee interieure, ouverte a ses deux bouts : on la contourne toujours
		pg.g._blk(x0, z0, x1, z1, extra)
		return
	var bx: Array = []
	var bz: Array = []
	for o in c.ops:
		var p: Vector2 = o["p"]; var n: Vector2 = o["n"]
		var hw := maxf(float(o["w"]), 2.4) * 0.5 + 0.2
		if absf(n.x) > 0.5:
			bz.append([p.y - hw, p.y + hw])
		else:
			bx.append([p.x - hw, p.x + hw])
	for iv in bz:
		if z1 > float(iv[0]) and z0 < float(iv[1]):
			return
	var parts: Array = [[x0, x1]]
	for iv in bx:
		var nxt: Array = []
		for q in parts:
			var a := float(q[0]); var b := float(q[1])
			if b <= float(iv[0]) or a >= float(iv[1]):
				nxt.append(q)
				continue
			if float(iv[0]) - a > 0.3: nxt.append([a, float(iv[0])])
			if b - float(iv[1]) > 0.3: nxt.append([float(iv[1]), b])
		parts = nxt
	for q in parts:
		pg.g._blk(float(q[0]), z0, float(q[1]), z1, extra)

static func _r28(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# vestiaires collectifs (14 x 6 m au rapport) : casiers adosses aux deux longs murs et deux
	# rangees de part et d'autre de l'allee centrale, tubes 4 000 K
	var g := pg.g
	_dry_base(pg, c)
	var r := _annex_room(pg, c, Vector2(14.0, 8.0))
	var lx0 := r.position.x + 0.6; var lx1 := r.end.x - 0.6
	var lk := {"y0": DRY_Y, "h": 1.9, "kind": "locker"}
	# casiers adosses aux deux longs murs et une rangee de part et d'autre de l'axe, hors passages
	for z: float in [r.position.y + 0.3, r.end.y - 0.3]:
		_row_x(pg, c, lx0, lx1, z - 0.25, z + 0.25, lk)
	var cz := r.get_center().y
	for side: float in [-1.0, 1.0]:
		_row_x(pg, c, lx0 + 1.2, lx1 - 1.2, cz + side * 1.6 - 0.25, cz + side * 1.6 + 0.25, lk, false)
	if c.lit:
		_ceil_grid(pg, c, r.grow(-1.0), 3.0, "tube", pg.lux_of(c), pg.kelvin_of(c), {"len": 1.5})
	g.free_pts.append(Vector2(r.get_center().x, r.position.y + 1.6))

static func _r29(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# galerie de douches (10 x 4 m au rapport) et pediluve (longueur >= 2,20 m, mains courantes a
	# 0,80 et 1,00 m)
	var g := pg.g
	_dry_base(pg, c)
	var r := _annex_room(pg, c, Vector2(12.0, 7.0))
	var z0 := r.position.y + 0.15
	_row_x(pg, c, r.position.x + 0.8, r.end.x - 0.8, z0 - 0.1, z0 + 0.1, {"y0": DRY_Y, "h": 2.0, "kind": "pool_subway"})
	var n := int((r.size.x - 2.0) / 1.2)
	for k in n:
		var x := r.position.x + 1.4 + k * 1.2
		g._blk(x - 0.04, z0 + 0.1, x + 0.04, z0 + 0.4, {"y0": DRY_Y + 2.05, "h": 0.06, "kind": "frame", "nocol": true})
		g._blk(x - 0.015, z0 + 0.1, x + 0.015, z0 + 0.14, {"y0": DRY_Y + 0.9, "h": 1.15, "kind": "frame", "nocol": true})
	# pediluve au bout de la galerie : le fond descend a 0,16 m, sous le plan d'eau (6 cm d'eau)
	var pd := Rect2(r.get_center().x - 2.0, r.end.y - 2.8, 4.0, 2.6)
	pg.slab_hole(c, pd)
	g._blk(pd.position.x, pd.position.y, pd.end.x, pd.end.y, {"h": DRY_Y - 0.12, "kind": "floor"})
	for hy: float in [0.8, 1.0]:
		for sx: float in [0.0, 4.0]:
			g._blk(pd.position.x + sx - 0.025, pd.position.y, pd.position.x + sx + 0.025, pd.end.y, {"y0": DRY_Y + hy, "h": 0.04, "kind": "inox", "nocol": true})
	if c.lit:
		_ceil_grid(pg, c, Rect2(r.position.x + 1.0, z0, r.size.x - 2.0, 1.5), 2.4, "ceil", pg.lux_of(c), pg.kelvin_of(c), {"w": 0.3, "d": 0.3})
		_ceil_grid(pg, c, Rect2(r.position.x + 1.0, z0 + 2.5, r.size.x - 2.0, 3.5), 3.0, "ceil", pg.lux_of(c), pg.kelvin_of(c), {"w": 0.3, "d": 0.3})

static func _r30(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# sanitaires carreles (7 x 5 m au rapport) : 5 cabines au fond, lavabos et miroir sombre en face,
	# reglettes froides bourdonnantes
	var g := pg.g
	_dry_base(pg, c)
	var r := _annex_room(pg, c, Vector2(8.0, 6.0))
	var x0 := r.position.x + 0.9; var z0 := r.position.y + 0.1
	# cabines : cloisons et portes fermees (sans collision : elles ne bouchent jamais un passage)
	for k in 6:
		g._blk(x0 + k * 1.2 - 0.025, z0, x0 + k * 1.2 + 0.025, z0 + 1.6, {"y0": DRY_Y + 0.15, "h": 1.85, "kind": "locker", "nocol": true})
	_row_x(pg, c, x0 - 0.02, x0 + 6.0, z0 + 1.6, z0 + 1.65, {"y0": DRY_Y + 0.15, "h": 1.85, "kind": "locker"})
	var zs := r.end.y - 0.1
	for k2 in 4:
		_row_x(pg, c, x0 + 0.3 + k2 * 1.5, x0 + 0.9 + k2 * 1.5, zs - 0.45, zs, {"y0": DRY_Y + 0.75, "h": 0.12, "kind": "trim"})
	g._blk(x0, zs - 0.05, x0 + 6.2, zs, {"y0": DRY_Y + 1.1, "h": 0.9, "kind": "dark", "nocol": true})
	g.damp.append([r.get_center().x, r.get_center().y + 0.8, 0.6])
	if c.lit:
		_ceil_grid(pg, c, r.grow(-1.0), 2.5, "tube", pg.lux_of(c), pg.kelvin_of(c), {"len": 1.2, "buzz": true})

static func _r31(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# sauna bois (lambris 15 x 90 mm, 2,0-2,3 m sous plafond) et vapeur ; porte vitree
	var g := pg.g
	_dry_base(pg, c)
	# antichambre de 14 x 12 m creusee dans la masse autour de la cabine (elle tronait seule dans
	# un hall de 24 m) ; 2 a 4 m de degagement autour de la cabine, porte au nord
	var ante := _annex_room(pg, c, Vector2(14.0, 12.0))
	var r := Rect2(c.x0 + 8.0, c.z0 + 8.0, 8.0, 6.0)
	var hh := 2.3
	var door_c := r.position.x + 4.0
	g._wall_x(r.position.x, r.end.x, r.position.y, 0.12, [[door_c, 1.0]], {"y0": DRY_Y, "h": hh, "kind": "sauna"})
	g._wall_x(r.position.x, r.end.x, r.end.y, 0.12, [], {"y0": DRY_Y, "h": hh, "kind": "sauna"})
	g._wall_z(r.position.y, r.end.y, r.position.x, 0.12, [], {"y0": DRY_Y, "h": hh, "kind": "sauna"})
	g._wall_z(r.position.y, r.end.y, r.end.x, 0.12, [], {"y0": DRY_Y, "h": hh, "kind": "sauna"})
	g._blk(door_c - 0.5, r.position.y - 0.06, door_c + 0.5, r.position.y + 0.06, {"y0": DRY_Y + 2.0, "h": hh - 2.0, "kind": "sauna"})
	g._blk(r.position.x - 0.06, r.position.y - 0.06, r.end.x + 0.06, r.end.y + 0.06, {"y0": DRY_Y + hh, "h": 0.1, "kind": "sauna", "nocol": true})
	g._blk(r.position.x + 0.1, r.end.y - 1.6, r.end.x - 0.1, r.end.y - 0.1, {"y0": DRY_Y, "h": 0.45, "kind": "sauna"})
	g._blk(r.position.x + 0.1, r.end.y - 0.9, r.end.x - 0.1, r.end.y - 0.1, {"y0": DRY_Y, "h": 0.9, "kind": "sauna"})
	pg.fix("strip", r.get_center().x, DRY_Y + 0.35, r.end.y - 1.65, pg.lux_of(c), pg.kelvin_of(c), {"len": 7.0, "along_x": true})
	pg.fogs.append({"x": r.get_center().x, "z": r.get_center().y, "w": r.size.x, "d": r.size.y, "y": DRY_Y + hh * 0.5, "h": hh, "density": 0.35, "albedo": [0.95, 0.93, 0.9]})
	c.edge("floor", "sauna", true)
	if c.lit:
		_ceil_grid(pg, c, ante.grow(-1.0), 4.0, "ceil", 200.0, 4500.0, {"w": 0.6, "d": 0.6})

static func _r32(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# local technique de filtration (DIN 19643) : filtres a sable cylindriques, tuyauteries, vannes
	var g := pg.g
	_dry_base(pg, c, "concrete")
	var n := 3 + int(_h(pg, c, 46) * 2.99)
	for k in n:
		var rr := lerpf(0.5, 0.8, pg.hf(c.gx * 5 + k, c.gz, 2200))
		var p := Vector2(c.x0 + 4.0 + k * 3.6, c.z0 + 6.0)
		pg.cyls.append({"x": p.x, "z": p.y, "r": rr, "y0": DRY_Y, "h": lerpf(1.8, 2.4, pg.hf(c.gx, c.gz * 5 + k, 2201)), "kind": "tank"})
		g._blk(p.x - 0.07, p.y + rr, p.x + 0.07, c.z0 + 10.0, {"y0": DRY_Y + 0.7, "h": 0.14, "kind": "pipe"})
		g._blk(p.x - 0.12, c.z0 + 9.0, p.x + 0.12, c.z0 + 9.06, {"y0": DRY_Y + 0.62, "h": 0.3, "kind": "valve", "nocol": true})
	g._blk(c.x0 + 2.0, c.z0 + 9.93, c.x0 + C - 2.0, c.z0 + 10.07, {"y0": DRY_Y + 0.7, "h": 0.14, "kind": "pipe"})
	g.pipes_m.append({"x": c.x0 + C * 0.5, "z": c.z0 + C - 0.3, "along_x": true, "len": C - 1.0, "off": -0.1, "steam": false})
	g.grates.append({"x": c.x0 + C * 0.5, "y": 1.2, "z": c.z0 + 6.0})
	c.recolor = "concrete"
	# armoires electriques, etageres et tuyauterie apparente (Poly Haven, CC0)
	for k in 2:
		_prop(pg, c.x0 + 3.0 + k * 1.4, c.z0 + C - 0.45, "power_box", 2)
	for k in 2:
		_prop(pg, c.x0 + C - 3.0 - k * 1.3, c.z0 + C - 0.7, "shelves", 0)
	_prop(pg, c.x0 + C * 0.5, c.z0 + 14.0, "pipes", 0)
	if c.lit:
		_ceil_grid(pg, c, c.rect().grow(-2.0), 6.0, "cage", pg.lux_of(c), pg.kelvin_of(c))

static func _r33(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# galerie sous-bassin et bac tampon : couloir de 4 m sous 2,6 m, hublots bleus sur la piscine voisine
	var g := pg.g
	var hub := _hub(pg, c)
	var segs := _carve(pg, c, 4.0, hub)
	c.recolor = "concrete"
	var k := 0
	for s in segs:
		var a: Vector2 = s[0]; var b: Vector2 = s[1]
		var L := a.distance_to(b)
		var along := absf(b.x - a.x) > absf(b.y - a.y)
		var n := int(L / 3.0)
		for i in n:
			var p := a.lerp(b, (float(i) + 0.5) / float(maxi(1, n)))
			var off := Vector2(0, 1.98) if along else Vector2(1.98, 0)
			g._blk(p.x + off.x - 0.3 * float(along), p.y + off.y - 0.3 * float(not along), p.x + off.x + 0.3 * float(along) + 0.04 * float(not along),
				p.y + off.y + 0.3 * float(not along) + 0.04 * float(along), {"y0": 1.1, "h": 0.6, "kind": "porthole", "nocol": true})
			if i % 2 == 0:
				pg.fix("glow", p.x + off.x * 0.8, 1.4, p.y + off.y * 0.8, 40.0, 0.0, {"col": [0.35, 0.75, 1.0], "range": 3.5})
			k += 1
	if c.lit:
		_seg_lights(pg, c, segs, "cage", 6.0, pg.lux_of(c), pg.kelvin_of(c))
	g.damp.append([hub.x, hub.y, 1.2])

# ================================================================== famille 6 : profondeurs
static func _r34(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# puits vertical noye : 6-12 m de fond ; la lumiere du haut s'eteint sous 4 m d'eau
	var ctr := _cc(c)
	var dep := lerpf(6.0, 12.0, _h(pg, c, 47))
	var b := _rect_c(ctr, Vector2(10.0, 10.0))
	_basin(pg, c, b, dep, "dark", {"steps_max": 2.0, "ladder": true})
	pg.fogs.append({"x": ctr.x, "z": ctr.y, "w": 10.0, "d": 10.0, "y": -4.0 - (dep - 4.0) * 0.5, "h": dep - 4.0, "density": 2.5, "albedo": [0.0, 0.02, 0.04]})
	if c.lit:
		pg.sky(c, ctr.x - 2.0, ctr.y - 2.0, 4.0, 4.0, 250.0, pg.kelvin_of(c), 0.0)
	pg.g.free_pts.append(Vector2(c.x0 + 1.5, c.z0 + C - 1.5))

static func _r35(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# bassin sans rebord : eau profonde de mur a mur ; on ne sort qu'aux paliers des portes
	var g := pg.g
	var inner := c.rect()
	var dep := _depth(pg, c)
	_basin(pg, c, inner, dep, _tile(pg, c), {"no_steps": true})
	var bname := "B%d" % (c.nb_basin - 1)
	var li := 0
	for o in c.ops:
		if bool(o["sub"]):
			continue
		var p: Vector2 = o["p"]; var n: Vector2 = o["n"]
		var tang := Vector2(-n.y, n.x)
		var w := float(o["w"]) + 0.6
		var a := p + n * 0.2 - tang * w * 0.5
		var b := p + n * 2.4 + tang * w * 0.5
		g._blk(minf(a.x, b.x), minf(a.y, b.y), maxf(a.x, b.x), maxf(a.y, b.y), {"y0": -dep, "h": dep})
		# volee immergee le long du palier
		var ns := mini(12, int(ceilf(minf(dep, 2.0) / 0.17)))
		for s in ns:
			var top := -minf(dep, 2.0) * float(s + 1) / float(ns + 1)
			var q0 := p + n * (2.4 + s * 0.29) - tang * w * 0.5
			var q1 := p + n * (2.69 + s * 0.29) + tang * w * 0.5
			g._blk(minf(q0.x, q1.x), minf(q0.y, q1.y), maxf(q0.x, q1.x), maxf(q0.y, q1.y), {"y0": -dep, "h": top + dep})
		var ln := "L%d" % li
		c.door_map[str(o["node"])] = ln
		c.edge(ln, bname, false)
		c.edge(bname, ln, false)
		li += 1
	if c.lit:
		_ceil_grid(pg, c, inner.grow(-3.0), 7.0, "ceil", pg.lux_of(c), pg.kelvin_of(c), {"w": 1.2, "d": 1.2})

static func _r36(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# chambre a grille de machinerie : contre-jour blafard derriere la grille, bourdonnement de pompe
	var g := pg.g
	var b := Rect2(c.x0 + 3.0, c.z0 + 3.0, C - 6.0, C - 8.0)
	var dep := _depth(pg, c)
	_basin(pg, c, b, dep, "dark")
	var gxw := b.position.x + b.size.x * 0.5
	var gy := -dep + 0.15
	g._blk(gxw - 1.0, b.end.y - 0.05, gxw + 1.0, b.end.y + 0.02, {"y0": gy, "h": 1.5, "kind": "dark", "nocol": true})
	for s in 11:
		var u := gxw - 0.95 + s * 0.19
		g._blk(u - 0.02, b.end.y - 0.09, u + 0.02, b.end.y - 0.05, {"y0": gy, "h": 1.5, "kind": "frame", "nocol": true})
	for yy: float in [0.0, 0.73, 1.46]:
		g._blk(gxw - 1.0, b.end.y - 0.1, gxw + 1.0, b.end.y - 0.05, {"y0": gy + yy, "h": 0.04, "kind": "frame", "nocol": true})
	g.grates.append({"x": gxw, "y": gy + 0.75, "z": b.end.y - 0.1})
	g.uw_lights.append({"x": gxw, "y": gy + 0.75, "z": b.end.y + 0.25, "kelvin": 6800.0, "lux": pg.lux_of(c)})

static func _r37(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# tunnel sombre ferme : 2 m de large, 2,2 m sous plafond, aucune lumiere ; un creux de 50 cm
	var hub := _hub(pg, c)
	var segs := _carve(pg, c, 2.0, hub)
	for s in segs:
		var a: Vector2 = s[0]; var b: Vector2 = s[1]
		if a.distance_to(b) > 9.0:
			var m := a.lerp(b, 0.5)
			var along := absf(b.x - a.x) > absf(b.y - a.y)
			var sz := Vector2(3.0, 1.6) if along else Vector2(1.6, 3.0)
			var d1 := Vector2(1.5, 0) if along else Vector2(0, 1.5)
			pg.basin_r(c, Rect2(m - d1 - sz * 0.5 + d1 * 0.0, sz), 0.5, "dark", {"steps_dir": d1.normalized(), "open": [3 if along else 1]})
			pg.basin_r(c, Rect2(m + d1 - sz * 0.5, sz), 0.5, "dark", {"steps_dir": -d1.normalized(), "open": [2 if along else 0]})
			c.edge("B%d" % (c.nb_basin - 2), "B%d" % (c.nb_basin - 1), true)
	for s2 in segs:
		var a2: Vector2 = s2[0]; var b2: Vector2 = s2[1]
		var m2 := a2.lerp(b2, 0.5)
		pg.fogs.append({"x": m2.x, "z": m2.y, "w": maxf(absf(b2.x - a2.x), 2.0), "d": maxf(absf(b2.y - a2.y), 2.0), "y": 1.1, "h": 2.2, "density": 0.8, "albedo": [0.0, 0.0, 0.0]})

static func _r38(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# sous-sol obscur / egout-donjon : galeries de 4 m en beton, veilleuses de secours rares
	var g := pg.g
	var hub := _hub(pg, c)
	var segs := _carve(pg, c, 4.0, hub)
	c.recolor = "concrete"
	var k := 0
	for s in segs:
		var a: Vector2 = s[0]; var b: Vector2 = s[1]
		if a.distance_to(b) > 6.0 and pg.hf(c.gx * 9 + k, c.gz, 2210) < 0.5:
			var p := a.lerp(b, 0.5)
			pg.fix("glow", p.x, 2.6, p.y, 12.0, 0.0, {"col": [1.0, 0.25, 0.08], "range": 6.0})
		var along := absf(b.x - a.x) > absf(b.y - a.y)
		if a.distance_to(b) > 8.0:
			var m := a.lerp(b, 0.5)
			g.pipes_m.append({"x": m.x, "z": m.y + (1.85 if along else 0.0), "along_x": along, "len": a.distance_to(b) - 1.0, "off": 0.0, "steam": k == 0})
		k += 1
	g.damp.append([hub.x + 1.0, hub.y, 1.5])

# ================================================================== famille 7 : biomes du lore
static func _biome(pg: BkrPoolGen, c: BkrPoolGen.Cell, kind: String, tile: String, col: Color, salt: int) -> void:
	var d := _dims(c, 3.0)
	_basin(pg, c, _rect_c(_cc(c) + Vector2(0, 1.0), d * 0.7), _depth(pg, c), tile)
	_lining(pg, c, kind)
	var n := 3 + int(_h(pg, c, 50 + salt) * 2.99)
	for k in n:
		var a := float(k) * TAU / float(n) + _h(pg, c, 51)
		var p := _cc(c) + Vector2(cos(a), sin(a)) * 7.5
		# les 10-50 lx du rapport donnaient 0,15 d'energie Godot : une salle d'un noir total (capture R40).
		# lueur sourde mais visible, comme a l'oeil dans une salle a 30 lx. A 6 m de haut et x 3,5 puis
		# x 8, la salle restait noire (captures R40) : lumiere rouge sur carrelage rouge sombre, presque
		# rien n'est renvoye. Lueurs a hauteur d'applique (3,4 m au plus) et x 12
		pg.fix("glow", p.x, minf(c.h - 0.6, 3.4), p.y, pg.lux_of(c, k) * 12.0, 0.0, {"col": [col.r, col.g, col.b], "range": 12.0})
	if c.id == "R40":
		# escalier vers le haut, dans le noir (liaison verticale)
		pg.g.stairs.append({"x": c.x0 + 2.0, "y": 0.0, "z": c.z0 + 3.0, "dx": 0.0, "dz": 1.0, "w": 1.4, "rise": minf(c.h - 2.3, 3.4), "run": roundf(minf(c.h - 2.3, 3.4) / 0.17) * 0.29})
	pg.fogs.append({"x": _cc(c).x, "z": _cc(c).y, "w": C - 0.6, "d": C - 0.6, "y": c.h * 0.5, "h": c.h, "density": 0.035, "albedo": [col.r * 0.5, col.g * 0.5, col.b * 0.5]})

static func _r41(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# atrium ultraviolet (37.3) ou lueur verte (Found Footage #2) ; echelles qui montent sans fin
	var g := pg.g
	var green := _h(pg, c, 52) < 0.5
	var col := Color(0.30, 1.0, 0.45) if green else Color(0.55, 0.20, 1.0)
	var d := _dims(c, 3.0)
	_basin(pg, c, _rect_c(_cc(c), d * 0.6), _depth(pg, c), "")
	_pillars(pg, c, Rect2(c.x0 + 1.5, c.z0 + 1.5, C - 3.0, C - 3.0), false)
	for k in 3:
		var x := c.x0 + 4.0 + k * 7.0
		for s: float in [-0.22, 0.22]:
			g._blk(x + s - 0.02, c.z0 + 0.25, x + s + 0.02, c.z0 + 0.32, {"y0": 0.0, "h": c.h, "kind": "inox", "nocol": true})
		var r := 0.3
		while r < c.h:
			g._blk(x - 0.22, c.z0 + 0.26, x + 0.22, c.z0 + 0.3, {"y0": r, "h": 0.025, "kind": "inox", "nocol": true})
			r += 0.3
		pg.climbs.append({"x": x, "z": c.z0 + 0.55, "y0": 0.0, "y1": c.h - 0.3, "nx": 0.0, "nz": 1.0})
	for k2 in 5:
		var p := _cc(c) + Vector2(cos(k2 * 1.26), sin(k2 * 1.26)) * 6.0
		pg.fix("glow", p.x, c.h - 0.5, p.y, pg.lux_of(c, k2), 0.0, {"col": [col.r, col.g, col.b], "range": 10.0})

static func _r42(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# grotte thermale / bassins pollues (37.73, 37.9) : parois rocheuses, eau trouble, vapeur ocre
	var g := pg.g
	var ctr := _cc(c)
	_carve(pg, c, 3.0, ctr)
	for k in 6:
		var a := float(k) * TAU / 6.0
		g._r_seg(ctr, ctr + Vector2(cos(a), sin(a)) * 6.0, 3.2, 1.2)
	c.recolor = "pool_stained"
	_basin(pg, c, _rect_c(ctr, Vector2(7.0, 6.0)), _depth(pg, c), "stained")
	pg.fogs.append({"x": ctr.x, "z": ctr.y, "w": 14.0, "d": 14.0, "y": c.h * 0.5, "h": c.h, "density": 0.25, "albedo": [0.85, 0.70, 0.45]})
	g.stairs.append({"x": ctr.x - 5.0, "y": 0.0, "z": ctr.y + 3.0, "dx": 0.0, "dz": 1.0, "w": 1.2, "rise": minf(c.h - 2.3, 2.0), "run": 3.5})
	for k2 in 3:
		var p := ctr + Vector2(cos(k2 * 2.1), sin(k2 * 2.1)) * 4.5
		pg.fix("glow", p.x, c.h - 0.8, p.y, pg.lux_of(c, k2), pg.kelvin_of(c), {"range": 7.0})
	g._spawn_steam_at(ctr)

static func _r43(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# piscine au coucher de soleil sous un faux ciel (Level -37) : 18 m, ciel fige orange/rose/or
	var g := pg.g
	var b := Rect2(c.x0 + 3.0, c.z0 + 5.0, C - 6.0, 12.0)
	_basin(pg, c, b, _depth(pg, c), "blue")
	g._blk(c.x0 + 0.2, c.z0 + 18.5, c.x0 + C - 0.2, c.z0 + C - 0.2, {"h": DRY_Y, "kind": "floor"})
	pg.paints.append({"t": "sunset", "x": c.x0 + 0.2, "z": c.z0 + 0.2, "w": C - 0.4, "d": C - 0.4, "y": c.h})
	pg.fix("sun", c.x0 + C * 0.5, c.h - 1.0, c.z0 + 0.6, pg.lux_of(c), pg.kelvin_of(c), {"yaw": 0.0, "pitch": -14.0})
	g._furn(c.x0 + 5.0, c.z0 + 20.0, "pool_ring", 1)

# ================================================================== famille 8 : galerie surrealiste
static func _r44(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# salle echiquier : damier noir et blanc de 2 m sur 16 x 16 m, quelques cases decalees
	var g := pg.g
	var ctr := _cc(c)
	var sq := Rect2(ctr - Vector2(8, 8), Vector2(16, 16))
	var border := BkrPoolGen.rect_sub([c.rect()], sq)
	for r: Rect2 in border:
		pg.slab(c, r, DRY_Y)
	for j in 8:
		for i in 8:
			var black := (i + j + g.cx + g.cy) % 2 == 0
			var shift := 0.0
			if pg.hf(c.gx * 8 + i, c.gz * 8 + j, 2220) < 0.08:
				shift = 0.14 if pg.hf(c.gx + i, c.gz + j, 2221) < 0.5 else -0.14
			g._blk(sq.position.x + i * 2.0, sq.position.y + j * 2.0, sq.position.x + i * 2.0 + 2.0, sq.position.y + j * 2.0 + 2.0,
				{"h": DRY_Y + shift, "kind": "chess_b" if black else "chess_w"})
	if c.lit:
		for k in 4:
			pg.sky(c, ctr.x - 6.0 + (k % 2) * 9.0, ctr.y - 6.0 + int(k / 2) * 9.0, 3.0, 3.0, pg.lux_of(c, k), pg.kelvin_of(c), 0.0)
	g.free_pts.append(ctr)

static func _r45(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# hotel inonde (POOLS ch. 0) : couloir boise a papier peint, portes de chambres, canape rouge
	var g := pg.g
	var hub := _hub(pg, c)
	var segs := _carve(pg, c, 2.6, hub)
	c.recolor = "hotel_wall"
	var k := 0
	for s in segs:
		var a: Vector2 = s[0]; var b: Vector2 = s[1]
		var along := absf(b.x - a.x) > absf(b.y - a.y)
		var L := a.distance_to(b)
		var n := int(L / 3.5)
		for i in n:
			var p := a.lerp(b, (float(i) + 0.5) / float(maxi(1, n)))
			if p.distance_to(a) < 2.0 or p.distance_to(hub) < 2.0:
				continue
			var side := 1.0 if (i + k) % 2 == 0 else -1.0
			var wp := p + (Vector2(0, side * 1.42) if along else Vector2(side * 1.42, 0))
			g._door(wp.x, wp.y, along, "locked", 0.12)
			pg.fix("sconce", wp.x + (1.0 if along else 0.0), 2.0, wp.y + (0.0 if along else 1.0), pg.lux_of(c, i), pg.kelvin_of(c))
		k += 1
	g._furn(hub.x + 0.6, hub.y + 0.6, "sofa_lamp", 0)

static func _r46(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# plancher de verre sur un bassin (Glass Pools), escalator vers une galerie, caustiques
	var g := pg.g
	var ctr := _cc(c)
	var b := _rect_c(ctr, Vector2(12.0, 8.0))
	pg.slab(c, c.rect(), DRY_Y)
	_basin(pg, c, b, 1.2, "blue", {"no_steps": true})
	g._blk(b.position.x, b.position.y, b.end.x, b.end.y, {"y0": DRY_Y - 0.04, "h": 0.04, "kind": "glass"})
	# le verre couvre le bassin : on le voit, on n'y tombe pas
	var bn := "B%d" % (c.nb_basin - 1)
	c.edges = c.edges.filter(func(e): return not (str(e[1]) == bn and str(e[2]) == ""))
	c.edges.append([bn, "floor", "verre"])
	c.edges.append(["floor", bn, "verre"])
	g.uw_lights.append({"x": ctr.x, "y": -0.9, "z": ctr.y, "kelvin": 6000.0, "lux": 120.0})
	var py := minf(c.h - 2.4, 3.4)
	g._blk(c.x0 + 0.2, c.z0 + 0.2, c.x0 + C - 0.2, c.z0 + 3.2, {"y0": py - 0.3, "h": 0.3, "kind": "floor"})
	var run := roundf(py / 0.17) * 0.29
	g.stairs.append({"x": c.x0 + 4.0, "y": DRY_Y, "z": c.z0 + 3.2 + run, "dx": 0.0, "dz": -1.0, "w": 1.1, "rise": py - DRY_Y, "run": run, "metal": true})
	c.edge("floor", "galerie", true)
	if c.lit:
		pg.sky(c, ctr.x - 3.0, ctr.y - 2.0, 6.0, 4.0, pg.lux_of(c), pg.kelvin_of(c), 0.0)
		g.skylights[g.skylights.size() - 1]["aqua"] = true

static func _r47(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# diorama surrealiste : statues blanches, canards geants, gravite renversee, eclairage museal
	var g := pg.g
	var ctr := _cc(c)
	_basin(pg, c, _rect_c(ctr, Vector2(10.0, 8.0)), _depth(pg, c), "")
	g._blk(c.x0 + 2.0, c.z0 + 2.0, c.x0 + 7.0, c.z0 + 7.0, {"h": DRY_Y, "kind": "floor"})
	var items := ["statue", "duck", "statue", "beach_ball", "duck"]
	for k in items.size():
		var a := float(k) * TAU / float(items.size()) + _h(pg, c, 53)
		var p := ctr + Vector2(cos(a), sin(a)) * 8.0
		g._furn(p.x, p.y, str(items[k]), k % 4)
		pg.fix("flood", p.x, c.h - 0.3, p.y, pg.lux_of(c, k), pg.kelvin_of(c), {"yaw": 0.0, "pitch": -89.0, "angle": 18.0})
	# gravite renversee : un canard et une bouee colles au plafond
	g.furniture.append({"kind": "duck", "x": ctr.x + 2.0, "y": c.h, "z": ctr.y - 2.0, "yaw": 1, "ceil": true})
	g.furniture.append({"kind": "pool_ring", "x": ctr.x - 3.0, "y": c.h, "z": ctr.y + 1.0, "yaw": 0, "ceil": true})

static func _r48(pg: BkrPoolGen, c: BkrPoolGen.Cell) -> void:
	# salle de sortie : couloir rouge vers un ascenseur (afficheur 7 segments) qui mene hors du niveau
	var g := pg.g
	var hub := _hub(pg, c)
	var segs := _carve(pg, c, 4.0, hub)
	c.recolor = "red_paint"
	g._r_rect(hub.x - 2.0, hub.y - 2.0, hub.x + 2.0, hub.y + 3.0, 1)
	var door := Vector2(hub.x, hub.y + 3.0)
	g._blk(door.x - 0.8, door.y - 0.06, door.x + 0.8, door.y + 0.06, {"h": 2.3, "kind": "inox", "nocol": true})
	g._blk(door.x - 0.01, door.y - 0.08, door.x + 0.01, door.y + 0.08, {"h": 2.3, "kind": "dark", "nocol": true})
	g.labels.append({"text": "37", "x": door.x, "y": 2.6, "z": door.y - 0.1, "yaw": PI, "color": [1.0, 0.1, 0.05], "emissive": true})
	g.portals.append({"x": door.x, "z": door.y - 0.5, "y": -1.0, "r": 0.6, "kind": "exit"})
	_seg_lights(pg, c, segs, "sign", 3.0, pg.lux_of(c), 0.0, {"col": [1.0, 0.08, 0.05]})
	pg.fix("sign", door.x, 2.9, door.y - 0.2, 300.0, 4500.0, {"col": [1.0, 0.95, 0.9]})
	c.edge("floor", "sortie", false)
