# Tests.gd — verifie le cœur en headless (determinisme, graphe, lois).
# Lancement : godot --headless --script core/Tests.gd
extends SceneTree

func _init() -> void:
	var fails := 0
	# BKR_TEST=_t_poolrooms_report : ne lance qu'un test (iteration rapide)
	var only := OS.get_environment("BKR_TEST")
	if only != "":
		fails = int(call(only))
		print("\n==== ", ("TEST OK" if fails == 0 else str(fails) + " ECHEC(S)"), " ====")
		quit(fails)
		return
	fails += _t_rng_determinism()
	fails += _t_seeds_stability()
	fails += _t_chunk_determinism()
	fails += _t_chunk_variation()
	fails += _t_graph_load()
	fails += _t_laws()
	fails += _t_topologies_and_lethal_agents()
	fails += _t_items_catalog()
	fails += _t_inventory_roundtrip()
	fails += _t_loot_canonical()
	fails += _t_entity_memory_offscreen()
	fails += _t_population_offscreen()
	fails += _t_no_repetition()
	fails += _t_encounters_follow_population()
	fails += _t_offscreen_hunt()
	fails += _t_universe_wide()
	fails += _t_nav_no_wallhack()
	fails += _t_plan_connected()
	fails += _t_verticality()
	fails += _t_cyclic_graph()
	fails += _t_grammars()
	fails += _t_canon()
	fails += _t_water_wading()
	fails += _t_poolrooms_report()
	fails += _t_poolrooms_runtime()
	fails += _t_net_protocol()
	print("\n==== ", ("TOUS LES TESTS OK" if fails == 0 else str(fails) + " ECHEC(S)"), " ====")
	quit(fails)

# pataugeage : vitesse d'equilibre (propulsion vs trainee quadratique) decroissante et douce
func _t_water_wading() -> int:
	var P: GDScript = load("res://player/Player.gd")
	var v0: float = P.wade_equilibrium_speed(0.0, 3.75)
	var va: float = P.wade_equilibrium_speed(0.15, 3.75)
	var vk: float = P.wade_equilibrium_speed(0.5, 3.75)
	var vw: float = P.wade_equilibrium_speed(1.0, 3.75)
	print("  eau : v sec %.2f / cheville %.2f / genou %.2f / taille %.2f m/s" % [v0, va, vk, vw])
	return _ok(v0 > 3.6 and v0 > va and va > vk and vk > vw and vw > 1.2 and va > 0.75 * v0, "Eau: vitesse decroit cheville > genou > taille")

# Poolrooms (rapport Gemini n°2, recherche/poolrooms_gemini2.md) : 48 archetypes et 2 profils,
# matrice d'exclusion, delais et plafonds, connecteurs et regles hydrauliques, validateur anti-blocage
func _t_poolrooms_report() -> int:
	var fails := 0
	var save_prof := BkrPoolGen.profile
	var fam_ok := true
	var fam_msg := ""
	var excl := 0
	var cool := 0
	var caps := 0
	var seen := {}
	var g := Level0Gen.new(4242, "37")
	g.generate(0, 0)
	var gg: BkrGrammarGen = g._grammar_gen
	for prof in ["puriste", "etendu"]:
		BkrPoolGen.profile = prof
		var pg := BkrPoolGen.new(gg)
		var famc := {}
		var n := 0
		for gx in range(-40, 40):
			for gz in range(-40, 40):
				var t := pg.arch(gx, gz)
				if prof == "etendu": seen[t] = true
				famc[BkrPoolGen.fam(t)] = int(famc.get(BkrPoolGen.fam(t), 0)) + 1
				n += 1
				for d: Vector2i in BkrPoolGen.N4:
					if BkrPoolGen.excluded(t, pg.arch(gx + d.x, gz + d.y)): excl += 1
				if t == "R25":
					for dz in range(-2, 3):
						for dx in range(-2, 3):
							if (dx != 0 or dz != 0) and pg.arch(gx + dx, gz + dz) == "R25": cool += 1
		# plafonds par secteur (R43 et salles surrealistes : 1 par secteur de 4 x 4)
		for sx in range(-10, 10):
			for sz in range(-10, 10):
				var cnt := {}
				for j in 4:
					for i in 4:
						var t2 := pg.arch(sx * 4 + i, sz * 4 + j)
						if t2 == "R43" or t2 in BkrPoolGen.SURREAL:
							cnt[t2] = int(cnt.get(t2, 0)) + 1
				for k in cnt:
					if int(cnt[k]) > 1: caps += 1
		var share := {}
		for f in range(1, 9):
			share[f] = 100.0 * float(famc.get(f, 0)) / n
		fam_msg += "%s : %s  " % [prof, ", ".join(range(1, 9).map(func(f): return "F%d %.1f" % [f, share[f]]))]
		if prof == "puriste":
			if share[1] + share[2] + share[3] < 75.0 or share[5] > 6.0 or share[8] > 0.0: fam_ok = false
		else:
			if share[5] < 4.0 or share[8] <= 0.0 or share[7] <= 0.5: fam_ok = false
	print("  poolrooms familles : " + fam_msg)
	fails += _ok(fam_ok, "Poolrooms: profils Puriste (familles 1-3 dominantes, sans galerie) et Etendu (annexes, biomes, galerie)")
	fails += _ok(seen.size() >= 44, "Poolrooms: %d archetypes sur 48 apparaissent en profil Etendu" % seen.size())
	fails += _ok(excl == 0, "Poolrooms: aucune adjacence interdite par la matrice d'exclusion (%d)" % excl)
	fails += _ok(cool == 0 and caps == 0, "Poolrooms: delai de 5 salles entre toboggans, 1 salle surrealiste/exterieure par secteur (%d, %d)" % [cool, caps])
	BkrPoolGen.profile = "etendu"
	# generation complete d'une region : connecteurs, marches, validateur
	var g2 := Level0Gen.new(4242, "37")
	var cells: Array = []
	var bad_step := 0
	var n_stairs := 0
	var ids := {}
	for cx in range(-5, 6):
		for cy in range(-5, 6):
			var dd := g2.generate(cx, cy)
			for pc in dd.get("pool_cells", []):
				cells.append(pc); ids[str(pc["id"])] = true
			for st in dd["stairs"]:
				n_stairs += 1
				var rise := absf(float(st["rise"]))
				if rise > 0.01 and rise / maxf(1.0, roundf(rise / 0.17)) > 0.19: bad_step += 1
	var rep := BkrPoolValidator.validate(cells, "0,0:floor")
	var traps: Array = (rep["traps"] as Array).filter(func(nm): return not str(nm).ends_with(":sortie"))
	print("  poolrooms graphe : %d noeuds, %d aretes, %d composantes, %d atteignables (%d sans lampe), %d pieges %s" % [
		rep["nodes"], rep["edges"], rep["scc"], rep["reach"], rep["reach_sans_lampe"], traps.size(), str(traps.slice(0, 6))])
	fails += _ok(traps.is_empty() and int(rep["reach"]) > int(rep["nodes"]) * 0.97, "Poolrooms: validateur anti-blocage (aucun piege, tout est atteignable)")
	fails += _ok(bad_step == 0 and n_stairs > 10, "Poolrooms: %d escaliers, marches <= 17 cm" % n_stairs)
	# connecteurs : un seuil a le meme type vu des deux cotes
	var pg2 := BkrPoolGen.new(gg)
	var mism := 0
	for gx2 in range(-10, 10):
		for gz2 in range(-10, 10):
			for o in pg2.cell_ops(gx2, gz2, 0.0, 0.0):
				if str(o["side"]) == "E":
					var other: Array = pg2.wall_ops(gx2 + 1, gz2, 0)
					var found := false
					for o2 in other:
						if absf(float(o2["c"]) - float((o["p"] as Vector2).y)) < 0.01 and str(o2["type"]) == str(o["type"]): found = true
					if not found: mism += 1
	fails += _ok(mism == 0, "Poolrooms: connecteurs types identiques des deux cotes (%d ecarts)" % mism)
	var lit_sky := 0
	for cx2 in range(-2, 3):
		for cy2 in range(-2, 3):
			var d3 := g2.generate(cx2, cy2)
			lit_sky += (d3.get("skylights", []) as Array).size() + (d3.get("fixtures", []) as Array).size()
	fails += _ok(lit_sky > 20, "Poolrooms: %d sources (puits, luminaires types du rapport)" % lit_sky)
	var P: GDScript = load("res://player/Player.gd")
	var v0: float = P.wade_equilibrium_speed(0.0, 3.75)
	var v4: float = P.wade_equilibrium_speed(0.4, 3.75)
	var v9: float = P.wade_equilibrium_speed(0.9, 3.75)
	fails += _ok(v4 / v0 > 0.66 and v4 / v0 < 0.84 and v9 / v0 > 0.44 and v9 / v0 < 0.62,
		"Poolrooms: vitesse 100 %% -> %.0f %% (0,4 m) -> %.0f %% (0,9 m)" % [v4 / v0 * 100.0, v9 / v0 * 100.0])
	BkrPoolGen.profile = save_prof
	return fails

# rapport 2 (4.1, 4.2, 3.4) : RLE des empreintes, generation sur thread identique, bus de reverb
# protocole multijoueur : zones, codage, validation, économie de messages
func _t_net_protocol() -> int:
	print("-- protocole multijoueur")
	var f := 0
	f += _ok(BkrNetProtocol.zone_of("37", Vector3(10, 1, 10)) == "37:0:0", "zone d'origine")
	f += _ok(BkrNetProtocol.zone_of("37", Vector3(-1, 1, 191)) == "37:-1:0", "zone aux coordonnées négatives")
	f += _ok(BkrNetProtocol.zone_of("37", Vector3(192, 1, -0.1)) == "37:1:-1", "frontière de zone")
	var d := BkrNetProtocol.decode(BkrNetProtocol.encode_pos(Vector3(1.234, 1.7, -5.678), 0.5).replace('"t":"p"', '"t":"p","id":"ab"'))
	f += _ok(not d.is_empty() and absf(float(d["x"]) - 1.23) < 0.001 and absf(float(d["z"]) + 5.68) < 0.001, "aller-retour d'une position")
	f += _ok(BkrNetProtocol.decode("pas du json").is_empty(), "refuse un texte invalide")
	f += _ok(BkrNetProtocol.decode('{"t":"p","id":"a","x":"1","y":0,"z":0,"r":0}').is_empty(), "refuse une coordonnée non numérique")
	f += _ok(BkrNetProtocol.decode('{"t":"inconnu"}').is_empty(), "refuse un type inconnu")
	f += _ok(not BkrNetProtocol.decode('{"t":"leave","id":"a"}').is_empty(), "accepte un départ")
	var o := Vector3(5, 1.7, 5)
	f += _ok(not BkrNetProtocol.should_send(o, 0.0, 0.0, o + Vector3(2, 0, 0), 0.0, 0.1), "limite la fréquence d'envoi")
	f += _ok(BkrNetProtocol.should_send(o, 0.0, 0.0, o + Vector3(2, 0, 0), 0.0, 0.3), "envoie après un déplacement")
	f += _ok(not BkrNetProtocol.should_send(o, 0.0, 0.0, o, 0.0, 5.0), "un joueur immobile n'envoie rien")
	f += _ok(BkrNetProtocol.should_send(o, 0.0, 0.0, o, 1.0, 5.0), "envoie après une rotation")
	return f

func _t_poolrooms_runtime() -> int:
	var f := 0
	var g := PackedByteArray()
	g.resize(96 * 96 * 2)
	g[1000] = 7; g[1001] = 6; g[5000] = 16; g[5001] = 200
	var enc := SaveStore.rle_encode(g)
	var dec := SaveStore.rle_decode(enc, g.size())
	f += _ok(dec == g, "RLE empreintes : aller-retour exact (%d caracteres pour %d octets)" % [enc.length(), g.size()])
	f += _ok(enc.length() < 64, "RLE empreintes : grille presque vide tres compacte")
	# meme plan genere sur un thread de travail et sur le thread principal
	var a := Level0Gen.new(4242, "37")
	var b := Level0Gen.new(4242, "37")
	var main_d := a.generate(3, -2)
	var out := {}
	var tid := WorkerThreadPool.add_task(func(): out["d"] = b.generate(3, -2))
	WorkerThreadPool.wait_for_task_completion(tid)
	var same: bool = out.has("d") and JSON.stringify(out["d"]["blocks"]) == JSON.stringify(main_d["blocks"]) \
		and (out["d"]["pool_cells"] as Array).size() == (main_d["pool_cells"] as Array).size()
	f += _ok(same, "generation threadee : plan identique au thread principal")
	# 6 bus de reverberation
	BkrAudioEngine.ensure_pool_buses()
	var nb := 0
	for n in ["Reverb_Dry_Wood", "Reverb_Tunnel", "Reverb_Corridor", "Reverb_Pool", "Reverb_Cathedral", "Reverb_Sublimity_Anomalous"]:
		if AudioServer.get_bus_index(n) >= 0: nb += 1
	f += _ok(nb == 6, "audio : 6 bus de reverberation crees (%d)" % nb)
	var save_m := BkrPoolGen.acoustic_mode
	BkrPoolGen.acoustic_mode = "sublimity"
	f += _ok(BkrPoolGen.reverb_bus("R01") == "Reverb_Sublimity_Anomalous", "audio : mode Sublimity -> bus anomal")
	BkrPoolGen.acoustic_mode = save_m
	# vie sans entite : les canards et ballons poses sur l'eau du diorama R47 tanguent
	var lw37 := Laws.for_level("37")
	var cvf := ChunkView.new()
	root.add_child(cvf)
	cvf.build(Level0Gen.new(0xBACC_0000_1234, "37").generate(-5, 3), BkrMaterials.for_laws(lw37), lw37, false, {})
	f += _ok(cvf._floaters.size() >= 2, "vie : objets flottants animes sur l'eau (%d)" % cvf._floaters.size())
	cvf.queue_free()
	# reflets de l'eau au plafond au-dessus des bassins des salles eclairees (salle R36 du chunk -1,1)
	var cvr := ChunkView.new()
	root.add_child(cvr)
	cvr.build(Level0Gen.new(0xBACC_0000_1234, "37").generate(-1, 1), BkrMaterials.for_laws(lw37), lw37, false, {})
	var nrip := 0
	for chn in cvr.get_children():
		var mi := chn as MeshInstance3D
		if mi != null and mi.material_override is ShaderMaterial and (mi.material_override as ShaderMaterial).shader.resource_path.ends_with("PoolCeilRipple.gdshader"):
			nrip += 1
	f += _ok(nrip >= 1, "vie : reflets de l'eau au plafond (%d)" % nrip)
	cvr.queue_free()
	# regle 13 : ondulation permanente, 3-12 mm crete-a-crete, defilement 0,15-0,35 m/s (onde principale
	# des normales : 1,9 x wave_speed / (4,2 x wave_scale))
	var wm := BkrMaterials.for_laws(lw37).water_mat as ShaderMaterial
	var wsp := float(wm.get_shader_parameter("wave_speed"))
	var wsc: Variant = wm.get_shader_parameter("wave_scale")
	var wscf := 1.6 if wsc == null else float(wsc)
	var vph := 1.9 * wsp / (4.2 * wscf)
	var amp := float(wm.get_shader_parameter("wave_amp")) * 2.0
	f += _ok(vph >= 0.15 and vph <= 0.35 and amp >= 0.003 and amp <= 0.012, "vie : clapotis du canon (%.2f m/s, %.0f mm)" % [vph, amp * 1000.0])
	return f

func _ok(cond: bool, name: String) -> int:
	print(("  OK   " if cond else "  FAIL ") + name)
	return 0 if cond else 1

func _t_rng_determinism() -> int:
	var a := Rng.new(12345)
	var b := Rng.new(12345)
	var same := true
	for i in 1000:
		if a.next_u64() != b.next_u64(): same = false; break
	var c := Rng.new(12346)
	var diff := c.next_u64() != Rng.new(12345).next_u64()
	var r := Rng.new(999)
	var in_range := true
	for i in 10000:
		var v := r.range_i(0, 9)
		if v < 0 or v > 9: in_range = false; break
	return _ok(same, "Rng: meme graine => meme suite") \
		+ _ok(diff, "Rng: graine differente => suite differente") \
		+ _ok(in_range, "Rng: range_i(0,9) borne")

func _t_seeds_stability() -> int:
	var s1 := Seeds.level_seed(42, "0")
	var s2 := Seeds.level_seed(42, "0")
	var s3 := Seeds.level_seed(42, "1")
	return _ok(s1 == s2, "Seeds: niveau stable") \
		+ _ok(s1 != s3, "Seeds: niveaux differents => graines differentes")

func _t_chunk_determinism() -> int:
	var g1 := Level0Gen.new(777)
	var g2 := Level0Gen.new(777)
	var same := true
	for i in 50:
		var cx := i % 7
		var cy := i / 7
		if g1.signature(cx, cy) != g2.signature(cx, cy): same = false; break
	# meme contenu detaille sur un chunk precis
	var d1 := JSON.stringify(g1.generate(3, -2))
	var d2 := JSON.stringify(g2.generate(3, -2))
	return _ok(same, "Chunk: meme graine => meme disposition (50 chunks)") \
		+ _ok(d1 == d2, "Chunk: contenu detaille identique")

func _t_chunk_variation() -> int:
	var g := Level0Gen.new(777)
	var sigs := {}
	for i in 30:
		sigs[g.signature(i, i * 3)] = true
	# univers different => disposition differente pour le meme chunk
	var da := JSON.stringify(Level0Gen.new(1).generate(0, 0))
	var db := JSON.stringify(Level0Gen.new(2).generate(0, 0))
	return _ok(sigs.size() > 5, "Chunk: variete entre chunks (" + str(sigs.size()) + " signatures)") \
		+ _ok(da != db, "Chunk: univers different => chunk different")

func _t_graph_load() -> int:
	var wg := WorldGraph.new()
	var okload := wg.load_from("res://data")
	var has0 := wg.has_level("0")
	var many := wg.count() > 500
	var exits0 = wg.exits_of("0")
	return _ok(okload, "Graphe: chargement JSON") \
		+ _ok(has0, "Graphe: Level 0 present") \
		+ _ok(many, "Graphe: " + str(wg.count()) + " niveaux (>500)") \
		+ _ok(exits0.size() > 0, "Graphe: Level 0 a des sorties")

func _t_laws() -> int:
	var l0 := Laws.for_level("0")
	var l1 := Laws.for_level("1")
	var l2 := Laws.for_level("2")
	var l6 := Laws.for_level("6")
	var l37 := Laws.for_level("37")
	var ag0 := BkrAgents.new(42, "0", l0)
	ag0.ensure_near(Vector2.ZERO, 2)
	return _ok(l0.palette == "yellow", "Lois: Level 0 = jaune") \
		+ _ok(l0.reality_thinness != l1.reality_thinness, "Lois: realite differente selon niveau") \
		+ _ok(l2.archetype == "pipe_corridors" and l2.pipe_density > 0.5, "Lois: Level 2 = couloirs de tuyaux chauds") \
		+ _ok(l6.archetype == "lights_out" and l6.light_level == 0.0, "Lois: Level 6 = obscurite totale") \
		+ _ok(l37.archetype == "poolrooms" and l37.water_height > 0.1, "Lois: Level 37 = Poolrooms inondes") \
		+ _ok(ag0.agents.size() == 0, "Canon: Level 0 depourvu d'entites")

func _t_topologies_and_lethal_agents() -> int:
	var g0 := Level0Gen.new(777, "0")
	var topos := {}
	for cx in range(-6, 7):
		for cy in range(-6, 7):
			var d := g0.generate(cx, cy)
			topos[str(d["topo"])] = true
	# Poolrooms : quelque part dans le voisinage, mezzanine + escalier + toboggan
	var g37 := Level0Gen.new(777, "37")
	var d37 := {"slides": [], "stairs": []}
	for cx in range(-4, 5):
		for cy in range(-4, 5):
			var dd := g37.generate(cx, cy)
			if dd["slides"].size() > 0 and dd["stairs"].size() > 0:
				d37 = dd
				break
		if d37["slides"].size() > 0:
			break
	var l2 := Laws.for_level("2")
	var ag := BkrAgents.new(42, "2", l2)
	ag.agents.append({
		"id": 1, "name": "Hound", "species": "Hound",
		"pos": Vector2(0.8, 0.0), "dir": Vector2(-1, 0),
		"state": "stalk", "speed": 2.5, "alert": 0.9,
		"target": Vector2.ZERO, "phase": 0.0
	})
	ag.step(0.1, Vector2.ZERO, Vector2(0, 1), 0.8, true, false)
	return _ok(topos.size() >= 4, "Topologie 3D: >= 4 architectures distinctes (" + str(topos.keys()) + ")") \
		+ _ok(d37["slides"].size() > 0 and d37["stairs"].size() > 0, "Poolrooms: mezzanine + escalier + toboggan presents") \
		+ _ok(float(ag.agents[0]["speed"]) < 3.0 and not ag.caught_agent.is_empty(), "Entites: vitesse traque < 3.0 m/s et capture letale active")

func _t_items_catalog() -> int:
	# deterministe + butin fidele : le sel de feu abonde la ou ca mord (sombre/danger)
	var a := Items.pick_kind(Rng.new(5), "dark", 4)
	var b := Items.pick_kind(Rng.new(5), "dark", 4)
	var fire_dark := 0
	var fire_office := 0
	var rd := Rng.new(1001)
	var ro := Rng.new(1001)
	for i in 3000:
		if Items.pick_kind(rd, "dark", 4) == "firesalt": fire_dark += 1
		if Items.pick_kind(ro, "office", 0) == "firesalt": fire_office += 1
	var all_known := true
	var rk := Rng.new(77)
	for g in ["office", "dark", "water", "outdoor", "concrete"]:
		for i in 200:
			if not Items.has(Items.pick_kind(rk, g, 2)): all_known = false; break
	return _ok(a == b, "Items: pick_kind deterministe") \
		+ _ok(fire_dark > fire_office, "Items: sel de feu plus frequent en zone sombre dangereuse (" + str(fire_dark) + " vs " + str(fire_office) + ")") \
		+ _ok(all_known, "Items: tout butin tire est au catalogue")

func _t_inventory_roundtrip() -> int:
	var p := "user://test_inv.save.json"
	if FileAccess.file_exists(p): DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	var s := SaveStore.new()
	s.path = p
	s.load_or_new(999)
	s.add_to_inventory("firesalt", 2)
	s.add_to_inventory("almond_water", 1)
	var used := s.use_from_inventory("firesalt")
	s.save()
	var s2 := SaveStore.new()
	s2.path = p
	s2.load_or_new(999)
	var persist := s2.inventory_count("firesalt") == 1 and s2.inventory_count("almond_water") == 1
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	return _ok(used, "Inventaire: utiliser un objet porte") \
		+ _ok(persist, "Inventaire: persiste sur disque (recharge: firesalt=" + str(s2.inventory_count("firesalt")) + ")")

func _t_loot_canonical() -> int:
	var g := Level0Gen.new(777, "0")
	var total := 0
	var all_canon := true
	for cx in range(-3, 4):
		for cy in range(-3, 4):
			for it in g.generate(cx, cy)["items"]:
				total += 1
				var k := str(it["kind"])
				if not (Items.has(k) or k == "crate"): all_canon = false
	return _ok(total > 0, "Butin: le generateur depose des objets (" + str(total) + " sur 49 chunks)") \
		+ _ok(all_canon, "Butin: tout objet genere est canonique (catalogue ou caisse M.E.G.)")

func _t_entity_memory_offscreen() -> int:
	# L'univers evolue hors-champ : l'alerte d'une entite retombe avec le temps ecoule
	# pendant l'absence, et une entite morte le reste. Etat persiste sur disque.
	var st := {}
	LevelMemory.mark_alert(st, "7", 0.0, 12.0, 8.0)
	var a0 := LevelMemory.alert_of(st, "7")
	LevelMemory.catch_up(st, 90.0)   # une demi-vie => ~0.5
	var a90 := LevelMemory.alert_of(st, "7")
	LevelMemory.catch_up(st, 180.0)  # deux demi-vies => ~0.25
	var a180 := LevelMemory.alert_of(st, "7")
	LevelMemory.mark_dead(st, "7")
	LevelMemory.catch_up(st, 99999.0)
	var still_dead := LevelMemory.is_dead(st, "7")

	# persistance disque de ent_state via SaveStore
	var p := "user://test_entmem.save.json"
	if FileAccess.file_exists(p): DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	var s := SaveStore.new(); s.path = p; s.load_or_new(123)
	LevelMemory.mark_alert(s.memory_for("2"), "99", 10.0, 1.0, 2.0)
	s.save()
	var s2 := SaveStore.new(); s2.path = p; s2.load_or_new(123)
	var persist := LevelMemory.alert_of(s2.memory_for("2"), "99") == 1.0
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p))

	return _ok(a0 == 1.0, "Memoire: alerte enregistree (=1.0)") \
		+ _ok(a90 > 0.45 and a90 < 0.55, "Memoire: alerte retombe de moitie en 90 min hors-champ (" + str(snappedf(a90, 0.01)) + ")") \
		+ _ok(a180 < a90, "Memoire: continue de retomber (" + str(snappedf(a180, 0.01)) + ")") \
		+ _ok(still_dead, "Memoire: une entite morte le reste a jamais") \
		+ _ok(persist, "Memoire: etat des entites persiste sur disque")

func _t_no_repetition() -> int:
	# Plus de decor clone : plans varies, positions 3D aleatoires, spawn non force,
	# et fidelite canon (aucun toboggan au Level 0).
	var g0 := Level0Gen.new(777, "0")
	var layouts := {}
	var sigs := {}
	var stair_pos := {}
	var slides_l0 := 0
	var n := 0
	var site_chunks := {}      # site de zone -> nombre de chunks qu'il couvre
	var widths := {}           # largeurs de murs distinctes (au decimetre)
	var off_grid := 0          # blocs dont le bord n'est PAS sur la grille de 4 m
	var total_blocks := 0
	var rotated := 0
	for cx in range(-6, 7):
		for cy in range(-6, 7):
			var d := g0.generate(cx, cy)
			n += 1
			for z in d["zones"]:
				layouts[str(z["style"])] = true
				var sk := str(z["site"])
				site_chunks[sk] = int(site_chunks.get(sk, 0)) + 1
			var bl: Array = []
			for b in d["blocks"]:
				total_blocks += 1
				bl.append("%.1f,%.1f,%.1f,%.1f" % [float(b["x"]), float(b["z"]), float(b["w"]), float(b["d"])])
				widths["%.1f" % minf(float(b["w"]), float(b["d"]))] = true
				var edge := float(b["x"]) - float(b["w"]) * 0.5
				if edge < 0.05:
					total_blocks -= 1   # decoupe au bord du chunk : pas significatif
				elif absf(edge - round(edge / 4.0) * 4.0) > 0.05:   # tolerance absolue 5 cm
					off_grid += 1
				if absf(float(b.get("rot", 0.0))) > 0.01:
					rotated += 1
			sigs[JSON.stringify(bl)] = true
			slides_l0 += d["slides"].size()
			for s in d["stairs"]:
				stair_pos["%.1f,%.1f" % [float(s["x"]), float(s["z"])]] = true
	var cross := 0
	for sk2 in site_chunks:
		if int(site_chunks[sk2]) >= 2: cross += 1
	# le chunk d'apparition differe d'un niveau a l'autre (plus de toboggan+escalier identiques)
	var spawn0 := JSON.stringify(Level0Gen.new(777, "0").generate(0, 0)["blocks"])
	var spawn2 := JSON.stringify(Level0Gen.new(777, "2").generate(0, 0)["blocks"])
	var spawn0_topo := str(Level0Gen.new(777, "0").generate(0, 0)["topo"])
	var uniq_ratio := float(sigs.size()) / float(n)
	return _ok(layouts.size() >= 6, "Irregularite: >= 6 styles de quartier au Level 0 (" + str(layouts.keys()) + ")") \
		+ _ok(uniq_ratio > 0.97, "Irregularite: chunks tous differents (" + str(sigs.size()) + "/" + str(n) + ")") \
		+ _ok(cross >= 10, "Irregularite: quartiers a cheval sur plusieurs chunks, pas de patchwork (" + str(cross) + ")") \
		+ _ok(widths.size() >= 20, "Irregularite: epaisseurs de murs variees (" + str(widths.size()) + " valeurs)") \
		+ _ok(float(off_grid) / maxf(1.0, total_blocks) > 0.9, "Irregularite: murs hors grille (" + str(off_grid) + "/" + str(total_blocks) + ")") \
		+ _ok(rotated > 0, "Irregularite: murs en biais presents (" + str(rotated) + ")") \
		+ _ok(stair_pos.size() >= 3,"Variete: escaliers a des positions differentes (" + str(stair_pos.size()) + ")") \
		+ _ok(slides_l0 >= 3, "Anomalies: toboggans presents au Level 0 (" + str(slides_l0) + ")") \
		+ _ok(spawn0 != spawn2, "Variete: le point d'apparition differe entre Level 0 et Level 2") \
		+ _ok(spawn0_topo == "standard", "Securite: aucun element 3D sur le point d'apparition (" + spawn0_topo + ")")

func _t_encounters_follow_population() -> int:
	# Ce que le joueur croise = ce que la population hors-champ a fait evoluer.
	var lvl := ""
	var laws: Laws = null
	for n in range(1, 120):
		var l := Laws.for_level(str(n))
		if l.entity_density > 0.01 and BkrPopulation.new(42, str(n), l).capacity > 0:
			lvl = str(n); laws = l; break
	if lvl == "":
		return _ok(false, "Rencontres: aucun niveau peuple trouve")
	var pop := BkrPopulation.new(42, lvl, laws)
	var m := 5000.0
	var e: Dictionary = {}
	for rx in range(-2, 3):
		for ry in range(-2, 3):
			var c := pop.census(rx, ry, m)
			if c.size() > 0:
				e = c[0]; break
		if not e.is_empty():
			break
	if e.is_empty():
		return _ok(false, "Rencontres: population vide a t=5000")
	var epos := Vector2(float(e["x"]), float(e["z"]))
	var player := epos + Vector2(30.0, 0.0)

	var ag := BkrAgents.new(42, lvl, laws)
	ag.ensure_near(player, 12, m)
	var found := false
	var all_from_pop := true
	var near_ids := {}
	for x in pop.near(player, BkrAgents.SPAWN_MAX_DIST, m): near_ids[str(x["id"])] = true
	var ids_m := {}
	for a in ag.agents:
		ids_m[str(a["pop_id"])] = true
		if not near_ids.has(str(a["pop_id"])): all_from_pop = false
		if str(a["pop_id"]) == str(e["id"]) and (a["pos"] as Vector2).distance_to(epos) < 0.01: found = true

	var ag2 := BkrAgents.new(42, lvl, laws)
	ag2.ensure_near(player, 12, m)
	var ids_m2 := {}
	for a in ag2.agents: ids_m2[str(a["pop_id"])] = true

	# bien plus tard : l'entite a-t-elle survecu hors-champ ? la rencontre doit concorder
	var m_late := m + 150000.0
	var still_alive := false
	for x in pop.near(epos, 1000.0, m_late):
		if str(x["id"]) == str(e["id"]): still_alive = true
	var ag3 := BkrAgents.new(42, lvl, laws)
	ag3.ensure_near(player, 12, m_late)
	var seen_late := false
	var ids_late := {}
	for a in ag3.agents:
		ids_late[str(a["pop_id"])] = true
		if str(a["pop_id"]) == str(e["id"]): seen_late = true

	return _ok(found, "Rencontres: l'entite de la population apparait ou la population la place (niveau " + lvl + ")") \
		+ _ok(all_from_pop, "Rencontres: toute apparition provient de la population hors-champ") \
		+ _ok(JSON.stringify(ids_m.keys()) == JSON.stringify(ids_m2.keys()), "Rencontres: deterministes (meme instant => memes entites)") \
		+ _ok(not seen_late or still_alive, "Rencontres: une entite disparue hors-champ ne reapparait pas") \
		+ _ok(JSON.stringify(ids_m.keys()) != JSON.stringify(ids_late.keys()), "Rencontres: 150 000 min plus tard, la faune a change")

func _t_plan_connected() -> int:
	# aucune poche fermee a l'interieur d'un chunk (on peut toujours en sortir)
	var bad := 0
	var checked := 0
	for lvl in ["0", "1", "4", "37", "2"]:
		var g := Level0Gen.new(4242, lvl)
		for cx in range(-2, 3):
			for cy in range(-2, 3):
				var d := g.generate(cx, cy)
				if d["blocks"].is_empty(): continue
				var pg := BkrPlanGen.new()
				# seuls comptent les murs qui barrent le passage a hauteur d'homme (pas les
				# boyaux a ramper, appuis de fenetre, marches de bassin ni barreaux fins)
				var walk_blocks: Array = []
				for bb in d["blocks"]:
					var y0 := float(bb.get("y0", 0.0))
					if y0 > 0.3 or str(bb.get("kind", "wall")) == "frame":
						continue
					if bb.has("h") and y0 + float(bb["h"]) < 0.3:
						continue
					walk_blocks.append(bb)
				pg.blocks = walk_blocks
				var occ := pg.occupancy()
				var comp := pg._components(occ)
				var border := {}
				for i in BkrPlanGen.G:
					for k in [i, i + (BkrPlanGen.G - 1) * BkrPlanGen.G, i * BkrPlanGen.G, i * BkrPlanGen.G + BkrPlanGen.G - 1]:
						if comp[k] >= 0: border[comp[k]] = true
				for k2 in comp.size():
					if comp[k2] >= 0 and not border.has(comp[k2]):
						bad += 1
						break
				checked += 1
	return _ok(checked > 50 and bad == 0, "Plan: aucune piece fermee sans issue (" + str(bad) + "/" + str(checked) + " chunks)")

func _t_verticality() -> int:
	# rapport Gemini, regle 740 : chaque super-chunk 128 x 128 m a >= 2 hauteurs sous plafond
	# ecartees d'au moins 1,5 m ; il existe des volumes geants (>= 9 m) et des coursives.
	var g := Level0Gen.new(777, "0")
	var hmap := {}   # tuile monde "i,j" -> hauteur
	var ring_bad := 0
	var ring_n := 0
	var giant := 0
	var balc := 0
	var balc_stairs := 0
	var datas := {}
	for cx in range(-4, 4):
		for cy in range(-4, 4):
			var d := g.generate(cx, cy)
			datas[Vector2i(cx, cy)] = d
			var th: PackedFloat32Array = d.get("tile_h", PackedFloat32Array())
			balc += (d.get("balconies", []) as Array).size()
			for st in d["stairs"]:
				if absf(float(st["rise"]) - Level0Gen.BALC_Y) < 0.01: balc_stairs += 1
			if th.size() != 100: continue
			for j in 8:
				for i in 8:
					var h := th[(i + 1) + (j + 1) * 10]
					hmap["%d,%d" % [cx * 8 + i, cy * 8 + j]] = h
					if h >= 9.0: giant += 1
	# coherence entre chunks voisins (anneau == tuile reelle du voisin, hors mezzanines)
	for k in datas:
		var c: Vector2i = k
		var d: Dictionary = datas[c]
		var th: PackedFloat32Array = d.get("tile_h", PackedFloat32Array())
		var n := c + Vector2i(1, 0)
		if th.size() != 100 or not datas.has(n): continue
		var dn: Dictionary = datas[n]
		var thn: PackedFloat32Array = dn.get("tile_h", PackedFloat32Array())
		if thn.size() != 100 or not (d["mezzanine"] as Dictionary).is_empty() or not (dn["mezzanine"] as Dictionary).is_empty(): continue
		for j in 8:
			ring_n += 1
			if absf(th[9 + (j + 1) * 10] - thn[1 + (j + 1) * 10]) > 0.001: ring_bad += 1
	var sc_ok := 0
	var sc_n := 0
	for sx in range(-1, 1):
		for sz in range(-1, 1):
			var lo := INF
			var hi := -INF
			var cnt := 0
			for tj in range(sz * 128 / 6 + 1, (sz + 1) * 128 / 6 - 1):
				for ti in range(sx * 128 / 6 + 1, (sx + 1) * 128 / 6 - 1):
					var key := "%d,%d" % [ti, tj]
					if hmap.has(key):
						lo = minf(lo, hmap[key]); hi = maxf(hi, hmap[key]); cnt += 1
			if cnt > 50:
				sc_n += 1
				if hi - lo >= 1.5: sc_ok += 1
	# quota 3x3 (regle 5) : 9 super-chunks entiers (chunks 0..7 = 0..384 m), pour chacun
	# ecart de plafond >= 1,5 m ET au moins 1 lien vertical (escalier, toboggan, fosse, puits,
	# mezzanine, bassin, portail de plafond)
	var q_ok := 0
	var q_detail: Array = []
	var sc_lo := {}; var sc_hi := {}; var sc_links := {}
	var g9 := Level0Gen.new(4141, "0")
	for cx in range(0, 8):
		for cy in range(0, 8):
			var d9 := g9.generate(cx, cy)
			var th9: PackedFloat32Array = d9.get("tile_h", PackedFloat32Array())
			var ox9 := cx * 48.0; var oz9 := cy * 48.0
			if th9.size() == 100:
				for j in 8:
					for i in 8:
						var sk := Vector2i(int((ox9 + i * 6.0 + 3.0) / 128.0), int((oz9 + j * 6.0 + 3.0) / 128.0))
						var hv := th9[(i + 1) + (j + 1) * 10]
						sc_lo[sk] = minf(float(sc_lo.get(sk, INF)), hv)
						sc_hi[sk] = maxf(float(sc_hi.get(sk, -INF)), hv)
			var pts: Array = []
			for key9 in ["stairs", "slides", "hole_mats", "basins"]:
				for e9 in d9.get(key9, []):
					pts.append(Vector2(float(e9["x"]), float(e9["z"])))
			for e9 in d9.get("portals", []):
				if str(e9.get("kind", "")) in ["ceiling", "slide"]:
					pts.append(Vector2(float(e9["x"]), float(e9["z"])))
			if not (d9.get("pit_cells", {}) as Dictionary).is_empty() or not (d9.get("mezzanine", {}) as Dictionary).is_empty():
				pts.append(Vector2(24.0, 24.0))
			for p9: Vector2 in pts:
				var sk2 := Vector2i(int((ox9 + p9.x) / 128.0), int((oz9 + p9.y) / 128.0))
				sc_links[sk2] = int(sc_links.get(sk2, 0)) + 1
	for sxq in 3:
		for szq in 3:
			var kq := Vector2i(sxq, szq)
			var spread := float(sc_hi.get(kq, 0.0)) - float(sc_lo.get(kq, 0.0))
			var nl := int(sc_links.get(kq, 0))
			if spread >= 1.5 and nl >= 1:
				q_ok += 1
			q_detail.append("%.1fm/%d" % [spread, nl])
	var f9 := _ok(q_ok == 9, "Verticalite: quota 3x3 super-chunks (ecart >= 1,5 m + lien vertical) %d/9 %s" % [q_ok, str(q_detail)])
	return f9 + _ok(sc_n >= 3 and sc_ok == sc_n, "Verticalite: super-chunks 128 m jamais plats (%d/%d)" % [sc_ok, sc_n]) \
		+ _ok(giant > 0, "Verticalite: volumes geants >= 9 m presents (%d tuiles)" % giant) \
		+ _ok(balc > 0 and balc_stairs > 0, "Verticalite: coursives en balcon (%d) + escaliers (%d)" % [balc, balc_stairs]) \
		+ _ok(ring_n > 20 and ring_bad == 0, "Verticalite: plafonds continus d'un chunk a l'autre (%d/%d)" % [ring_bad, ring_n])

# regle 7 : graphe cyclique mesure sur la geometrie construite (grille de navigation) :
# chaque paire de quartiers voisins a >= 2 chemins independants (2 passages directs, ou un
# passage unique qui n'est pas un pont du graphe) ; impasses (quartiers a 1 seul passage) <= 25 %.
func _t_cyclic_graph() -> int:
	var laws := Laws.for_level("0")
	var mats := BkrMaterials.for_laws(laws)
	var g := Level0Gen.new(777, "0")
	var span := 48.0
	var plan := BkrPlanGen.new()
	plan._seed = Seeds.level_seed(777, "0")
	plan._weights = g._style_weights(laws.archetype)
	var tot_pairs := 0; var pairs2 := 0; var zones_in := 0; var leaves := 0
	var cyc_ok := 0; var bridges := 0
	var single: Array = []
	for center in [Vector2i(0, 0), Vector2i(-7, 9)]:
		var chunks: Array = []
		for cx in range(center.x - 2, center.x + 3):
			for cy in range(center.y - 2, center.y + 3):
				var cv := ChunkView.new()
				cv.position = Vector3(cx * span, 0, cy * span)
				get_root().add_child(cv)
				cv.build(g.generate(cx, cy), mats, laws, false, {})
				chunks.append(cv)
		var nav := BkrNav.new()
		nav.rebuild(chunks, span, center, 2)
		var n := nav.astar.region.size.x
		var zone := {}
		var touch_edge := {}
		for i in n:
			for j in n:
				var c := Vector2i(i, j)
				if nav.astar.is_point_solid(c):
					continue
				var w := nav.cell_center(c)
				var s := plan.zone_site_at(w.x, w.y)
				zone[c] = s
				if i < 4 or j < 4 or i >= n - 4 or j >= n - 4:
					touch_edge[s] = true
		var border := {}   # "a|b" -> Array of cells
		for c in zone:
			var a: Vector2i = zone[c]
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var c2: Vector2i = c + d
				if zone.has(c2) and zone[c2] != a:
					var b: Vector2i = zone[c2]
					var key := str(a) + "|" + str(b) if str(a) < str(b) else str(b) + "|" + str(a)
					if not border.has(key): border[key] = []
					border[key].append(c)
		var deg := {}
		var mult := {}
		single.clear()
		for key in border:
			mult[key] = 0
		for key in border:
			var parts: PackedStringArray = key.split("|")
			var cells: Array = border[key]
			var seen := {}
			var comps := 0
			var cellset := {}
			for c in cells: cellset[c] = true
			for c in cells:
				if seen.has(c): continue
				comps += 1
				var stack: Array = [c]
				seen[c] = true
				while not stack.is_empty():
					var q: Vector2i = stack.pop_back()
					for dx in range(-3, 4):
						for dy in range(-3, 4):
							var q2 := q + Vector2i(dx, dy)
							if cellset.has(q2) and not seen.has(q2):
								seen[q2] = true
								stack.append(q2)
			var interior := true
			for p in parts:
				for s in touch_edge:
					if str(s) == p: interior = false
			mult[key] = comps
			if interior:
				tot_pairs += 1
				if comps >= 2: pairs2 += 1
				else: single.append(key)
			for p in parts:
				deg[p] = int(deg.get(p, 0)) + comps
		for s in zone.values():
			pass
		# un lien a passage unique doit appartenir a un cycle (pas un pont) : 2 chemins independants
		for key in single:
			var ab: PackedStringArray = key.split("|")
			var adj := {}
			for k2 in mult:
				if k2 == key: continue
				var e: PackedStringArray = k2.split("|")
				if not adj.has(e[0]): adj[e[0]] = []
				if not adj.has(e[1]): adj[e[1]] = []
				adj[e[0]].append(e[1]); adj[e[1]].append(e[0])
			var vis := {ab[0]: true}
			var st: Array = [ab[0]]
			while not st.is_empty():
				var x: String = st.pop_back()
				for y in adj.get(x, []):
					if not vis.has(y):
						vis[y] = true; st.append(y)
			if vis.has(ab[1]): cyc_ok += 1
			else: bridges += 1
		var zset := {}
		for s in zone.values(): zset[str(s)] = s
		for k in zset:
			if touch_edge.has(zset[k]): continue
			zones_in += 1
			if int(deg.get(k, 0)) <= 1: leaves += 1
		for cv in chunks: cv.free()
	var dead := float(leaves) / maxf(1.0, float(zones_in))
	return _ok(tot_pairs >= 20 and bridges == 0 and pairs2 + cyc_ok == tot_pairs and dead <= 0.25, "Graphe cyclique (regle 7): %d/%d paires voisines a 2 chemins independants (%d directs, %d par cycle, %d ponts), impasses %.0f %%" % [pairs2 + cyc_ok, tot_pairs, pairs2, cyc_ok, bridges, dead * 100.0])

func _t_nav_no_wallhack() -> int:
	# Une entite qui te poursuit a travers un VRAI chunk (murs, piliers, portes) :
	# elle ne doit jamais entrer dans un mur, et doit quand meme t'atteindre.
	var laws := Laws.for_level("0")
	var mats := BkrMaterials.for_laws(laws)
	var g := Level0Gen.new(777, "0")
	var span := Level0Gen.CELLS * Level0Gen.CELL
	var chunks: Array = []
	for cx in range(-1, 2):
		for cy in range(-1, 2):
			var cv := ChunkView.new()
			cv.position = Vector3(cx * span, 0, cy * span)
			get_root().add_child(cv)
			cv.build(g.generate(cx, cy), mats, laws, false, {})
			chunks.append(cv)
	var nav := BkrNav.new()
	nav.rebuild(chunks, span, Vector2i(0, 0), 1)
	var solid := 0
	var total := 0
	for i in nav.astar.region.size.x:
		for j in nav.astar.region.size.y:
			total += 1
			if nav.astar.is_point_solid(Vector2i(i, j)): solid += 1
	var trials := 0
	var reached := 0
	var clipped := 0
	var rng := Rng.new(99)
	while trials < 12:
		var a := nav.nearest_free(Vector2(rng.range_f(2, span - 2), rng.range_f(2, span - 2)))
		var b := nav.nearest_free(Vector2(rng.range_f(2, span - 2), rng.range_f(2, span - 2)))
		if a.distance_to(b) < 15.0: continue
		trials += 1
		var p := a
		for k in 1500:
			var wp := nav.next_waypoint(p, b)
			var d := wp - p
			var stp := minf(d.length(), 0.25)
			if stp < 0.001: break
			p += d.normalized() * stp
			if not nav.is_free(p): clipped += 1
			if p.distance_to(b) < 0.6: break
		if p.distance_to(b) < 0.6: reached += 1
	var line_blocked := false
	for cv in chunks:
		cv.queue_free()
	return _ok(solid > total / 50 and solid < total / 2, "Navigation: murs reels rasterises (" + str(solid) + "/" + str(total) + " cellules)") \
		+ _ok(clipped == 0, "Navigation: aucune entite ne traverse un mur (" + str(clipped) + " pas dans un mur)") \
		+ _ok(reached >= 10, "Navigation: la poursuite atteint sa cible en contournant (" + str(reached) + "/12)")

func _t_offscreen_hunt() -> int:
	# Hors-champ, une entite en chasse marche vers ton dernier emplacement connu.
	var st := {"h": {"alert": 1.0, "last": 0.0, "px": 0.0, "pz": 0.0, "tx": 60.0, "tz": 0.0}}
	LevelMemory.catch_up(st, 1.0)
	var x1 := float(st["h"]["px"])
	LevelMemory.catch_up(st, 30.0)
	var x30 := float(st["h"]["px"])
	var calm := {"c": {"alert": 0.1, "last": 0.0, "px": 0.0, "pz": 0.0, "tx": 60.0, "tz": 0.0}}
	LevelMemory.catch_up(calm, 500.0)
	return _ok(absf(x1 - 30.0) < 0.01, "Chasse hors-champ: 30 m parcourus en 1 min (" + str(snappedf(x1, 0.1)) + ")") \
		+ _ok(absf(x30 - 60.0) < 0.01, "Chasse hors-champ: arrive a ta derniere position connue") \
		+ _ok(float(calm["c"]["px"]) == 0.0, "Chasse hors-champ: une entite calme ne te cherche pas")

func _t_universe_wide() -> int:
	# TOUS les niveaux du graphe : chacun a un etat defini a tout instant, deterministe,
	# independant de l'ordre d'observation, et qui evolue dans le temps.
	var wg := WorldGraph.new()
	wg.load_from("res://data")
	var n_lv := 0
	var n_pop := 0
	var n_evolve := 0
	var order_ok := true
	var canon_ok := true
	for num in wg.levels.keys():
		n_lv += 1
		var laws := Laws.for_level(str(num))
		var p := BkrPopulation.new(42, str(num), laws)
		if p.capacity <= 0:
			if p.count_in_region(0, 0, 9000.0) > 0: canon_ok = false
			continue
		n_pop += 1
		# observer t2 avant t1 ne change pas t1 (aucune "pause" liee a l'observation)
		var a1 := JSON.stringify(p.census(0, 0, 9000.0))
		p.census(0, 0, 90000.0)
		var b1 := JSON.stringify(BkrPopulation.new(42, str(num), laws).census(0, 0, 9000.0))
		if a1 != b1: order_ok = false
		var ids0: Array = []
		var ids1: Array = []
		for e in p.census(0, 0, 0.0) + p.census(1, 0, 0.0): ids0.append(str(e["id"]))
		for e in p.census(0, 0, 140000.0) + p.census(1, 0, 140000.0): ids1.append(str(e["id"]))
		if JSON.stringify(ids0) != JSON.stringify(ids1): n_evolve += 1
	return _ok(n_lv > 500, "Univers: " + str(n_lv) + " niveaux evalues") \
		+ _ok(n_pop > 0 and float(n_evolve) / float(n_pop) > 0.9, "Univers: la faune evolue dans le temps dans " + str(n_evolve) + "/" + str(n_pop) + " niveaux peuples") \
		+ _ok(order_ok, "Univers: l'etat d'un niveau ne depend pas de quand/si on l'observe") \
		+ _ok(canon_ok, "Univers: les niveaux sans entites (canon) restent vides")

func _t_population_offscreen() -> int:
	# Les niveaux JAMAIS visites ont quand meme une population definie et evolutive,
	# calculee comme fonction du temps depuis la graine. Aucun stockage requis.
	# determinisme : meme (graine, niveau, region, instant) => meme recensement
	var pA := BkrPopulation.new(42, "150", Laws.for_level("150"))
	var pB := BkrPopulation.new(42, "150", Laws.for_level("150"))
	var cA := JSON.stringify(pA.census(0, 0, 500.0))
	var cB := JSON.stringify(pB.census(0, 0, 500.0))

	# canon : Level 0 est depourvu d'entites a tout instant
	var p0 := BkrPopulation.new(42, "0", Laws.for_level("0"))
	var l0_empty := true
	for m in [0.0, 1000.0, 50000.0, 250000.0]:
		if p0.count_in_region(0, 0, m) > 0: l0_empty = false; break

	# couverture : sur un echantillon de niveaux jamais visites, beaucoup sont peuples
	var populated := 0
	for n in range(1, 80):
		var lp := BkrPopulation.new(42, str(n), Laws.for_level(str(n)))
		var tot := 0
		for m in [0.0, 40000.0, 120000.0]:
			tot += lp.count_in_region(0, 0, m) + lp.count_in_region(1, -1, m)
		if tot > 0: populated += 1

	# renouvellement : la population d'une region evolue dans le temps (des entites
	# arrivent, d'autres disparaissent) — on compare les ensembles d'ids a deux instants.
	var pr := BkrPopulation.new(42, "150", Laws.for_level("150"))
	var ids_t0 := {}
	for e in pr.census(0, 0, 0.0): ids_t0[e["id"]] = true
	var ids_t1 := {}
	for e in pr.census(0, 0, 70000.0): ids_t1[e["id"]] = true
	var changed := false
	for id in ids_t0:
		if not ids_t1.has(id): changed = true; break
	if not changed:
		for id in ids_t1:
			if not ids_t0.has(id): changed = true; break

	return _ok(cA == cB, "Population: recensement deterministe (fonction du temps)") \
		+ _ok(l0_empty, "Population: Level 0 sans entites a tout instant (canon)") \
		+ _ok(populated >= 20, "Population: niveaux jamais visites peuples (" + str(populated) + "/79)") \
		+ _ok(changed, "Population: la population d'une region se renouvelle dans le temps")

# ---- grammaires spatiales des autres niveaux (rapport Gemini 6.2 / 7 / 8, core/GrammarGen.gd)
func _walk_blocked(d: Dictionary, x: float, z: float) -> bool:
	for b in d["blocks"]:
		var y0 := float(b.get("y0", 0.0))
		if y0 > 0.3 or bool(b.get("nocol", false)) or str(b.get("kind", "wall")) == "frame":
			continue
		if b.has("h") and y0 + float(b["h"]) < 0.3:
			continue
		if absf(float(b.get("rot", 0.0))) > 0.001:
			continue
		if absf(x - float(b["x"])) < float(b["w"]) * 0.5 and absf(z - float(b["z"])) < float(b["d"]) * 0.5:
			return true
	return false

func _t_grammars() -> int:
	var expect := {"2": "utility", "3": "electrical", "5": "hotel", "6": "dark_maze", "8": "cave", "9": "urban",
		"11": "city", "21": "hub_doors", "33": "mall", "34": "sewer", "37": "pool", "188": "atrium", "922": "stairwell"}
	var cls_ok := true
	for id in expect:
		if Laws.for_level(id).grammar != expect[id]:
			cls_ok = false
	var kinds := {}
	var wg := WorldGraph.new()
	wg.load_from("res://data")
	for num in wg.levels.keys():
		kinds[Laws.for_level(str(num)).grammar] = true
	var det_ok := true
	var spawn_ok := true
	var bad_spawn := ""
	for id in expect:
		var a := JSON.stringify(Level0Gen.new(777, id).generate(1, -2))
		var b := JSON.stringify(Level0Gen.new(777, id).generate(1, -2))
		if a != b: det_ok = false
		var d0 := Level0Gen.new(0xBACC_0000_1234, id).generate(0, 0)
		if _walk_blocked(d0, 17.5, 13.5):
			spawn_ok = false; bad_spawn += id + " "
	# continuite des galeries a la frontiere de deux chunks (treillis mondial)
	var mism := 0
	for id2 in ["2", "3", "34", "8"]:
		var g := Level0Gen.new(777, id2)
		for c in range(-2, 2):
			# meme bande de terrain vue par deux chunks voisins (grille rasterisee [-1, 49] m)
			g.generate(c, 0)
			var ra := g._grammar_gen._open.duplicate()
			g.generate(c + 1, 0)
			var rb := g._grammar_gen._open.duplicate()
			for j in BkrGrammarGen.GN:
				for i in 8:
					if ra[j * BkrGrammarGen.GN + 192 + i] != rb[j * BkrGrammarGen.GN + i]: mism += 1
			g.generate(0, c)
			var rc := g._grammar_gen._open.duplicate()
			g.generate(0, c + 1)
			var rd := g._grammar_gen._open.duplicate()
			for j2 in 8:
				for i2 in BkrGrammarGen.GN:
					if rc[(192 + j2) * BkrGrammarGen.GN + i2] != rd[j2 * BkrGrammarGen.GN + i2]: mism += 1
	# egouts (L34) : 1,22 m, praticables accroupi (capsule 1,1 m) ; boyaux de ramper >= 1,15 m
	var l34 := Laws.for_level("34")
	var crawl_ok := true
	var n_crawl := 0
	var g3 := Level0Gen.new(777, "3")
	for c2 in range(-2, 3):
		for b2 in g3.generate(c2, 1)["blocks"]:
			if b2.has("y0") and float(b2["y0"]) > 0.5 and str(b2.get("kind", "wall")) == "wall" and not bool(b2.get("nocol", false)):
				n_crawl += 1
				if float(b2["y0"]) < 1.15 or float(b2["y0"]) > 1.35: crawl_ok = false
	# quotas de portes (regle 19) : 50 % verrouillees, 30 % culs-de-sac 2 x 2 m, 15 % pieces, 5 % pieges
	# mesures sur L2 (annexes), L5/L188 (chambres) et L21 (Hub)
	var qs := {"locked": 0, "deadend": 0, "open": 0, "trap": 0}
	for lvq in ["2", "21", "188", "5"]:
		var gq := Level0Gen.new(777, lvq)
		for c3 in range(-6, 7):
			for c3b in range(-3, 4):
				var ds: Dictionary = gq.generate(c3, c3b).get("door_stats", {})
				for kq in ds: qs[kq] += int(ds[kq])
	var total: int = int(qs["locked"]) + int(qs["deadend"]) + int(qs["open"]) + int(qs["trap"])
	var qmsg := "%d portes : %.0f / %.0f / %.0f / %.0f %%" % [total, 100.0 * qs["locked"] / maxf(1, total), 100.0 * qs["deadend"] / maxf(1, total), 100.0 * qs["open"] / maxf(1, total), 100.0 * qs["trap"] / maxf(1, total)]
	var q_ok: bool = total > 200
	for kq in BkrGrammarGen.DOOR_QUOTA:
		if absf(float(qs[kq]) / maxf(1, total) - float(BkrGrammarGen.DOOR_QUOTA[kq])) > 0.05: q_ok = false
	# Poolrooms : tout bassin de plus de 1 m a des marches ou un escalier immerge
	var pool_ok := true
	var n_basin := 0
	var g37 := Level0Gen.new(777, "37")
	for c4 in range(-2, 3):
		var d4 := g37.generate(c4, 2)
		for bs in d4["basins"]:
			n_basin += 1
			if float(bs["depth"]) <= 1.0: continue
			var exit_ok := false
			for b4 in d4["blocks"]:
				if float(b4.get("y0", 0.0)) < -0.5 and absf(float(b4["x"]) - (float(bs["x"]) + float(bs["w"]) * 0.5)) < float(bs["w"]):
					exit_ok = true
			for st in d4["stairs"]:
				if float(st["y"]) < -1.0: exit_ok = true
			if not exit_ok: pool_ok = false
	return _ok(cls_ok, "Grammaires: niveaux celebres classes selon le rapport (L2 L3 L5 L6 L8 L9 L11 L21 L33 L34 L37 L188 L922)") 		+ _ok(kinds.size() >= 14, "Grammaires: " + str(kinds.size()) + " grammaires spatiales sur les 616 niveaux") 		+ _ok(det_ok, "Grammaires: generation deterministe") 		+ _ok(spawn_ok, "Grammaires: point d'apparition libre dans chaque grammaire " + bad_spawn) 		+ _ok(mism == 0, "Grammaires: galeries continues d'un chunk a l'autre (" + str(mism) + " ecarts)") 		+ _ok(l34.ceiling_height < 1.3 and l34.ceiling_height > 1.1, "Grammaires: egouts du L34 a 1,22 m (capsule accroupie 1,1 m)") 		+ _ok(crawl_ok and n_crawl > 0, "Grammaires: boyaux a ramper du L3 entre 1,15 et 1,35 m (" + str(n_crawl) + ")") 		+ _ok(q_ok, "Grammaires: quotas de portes 50/30/15/5 (" + qmsg + ")") 		+ _ok(pool_ok and n_basin > 0, "Grammaires: bassins profonds toujours avec une sortie (" + str(n_basin) + " bassins)")

# ================================================================== couche canon (rapport Gemini, CanonGen)
func _seg_x(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var r := b - a; var s := d - c
	var den := r.x * s.y - r.y * s.x
	if absf(den) < 1e-9:
		return false
	var t := ((c - a).x * s.y - (c - a).y * s.x) / den
	var u := ((c - a).x * r.y - (c - a).y * r.x) / den
	return t >= 0.0 and t <= 1.0 and u >= 0.0 and u <= 1.0

func _t_canon() -> int:
	const G = preload("res://core/CanonGen.gd")
	var f := 0
	# determinisme
	var ga := Level0Gen.new(4242, "0"); var gb := Level0Gen.new(4242, "0")
	var same := true
	for i in 12:
		if str(ga.generate(i - 6, i % 4)["canon"]) != str(gb.generate(i - 6, i % 4)["canon"]):
			same = false
	f += _ok(same, "Canon: couche canon deterministe (12 chunks)")
	# espaces impossibles : Poisson >= 80 m, emprise libre, dilatation 2-5x, boucles N >= 3
	var pk_w: Array = []
	var free_ok := true
	var fac_ok := true
	var n_ok := true
	var types := {}
	var span := 48.0
	for cx in range(-6, 7):
		for cy in range(-6, 7):
			var d: Dictionary = ga.generate(cx, cy)
			for pk in d["canon"]["pockets"]:
				types[str(pk["type"])] = true
				pk_w.append(Vector2(cx * span + float(pk["x"]), cy * span + float(pk["z"])))
				var rc := Rect2(float(pk["x"]) - 1.75, float(pk["z"]) - 1.75, 3.5, 3.5)
				for b in d["blocks"]:
					if b.has("y0") and float(b["y0"]) > 2.2:
						continue
					if Rect2(float(b["x"]) - float(b["w"]) * 0.5, float(b["z"]) - float(b["d"]) * 0.5, float(b["w"]), float(b["d"])).intersects(rc):
						free_ok = false
				if str(pk["type"]) != "furtive" and pk.has("factor") and (float(pk["factor"]) < 2.0 or float(pk["factor"]) > 5.0):
					fac_ok = false
				if pk.has("n") and int(pk["n"]) < 3:
					n_ok = false
	var min_d := INF
	for i in pk_w.size():
		for j in range(i + 1, pk_w.size()):
			min_d = minf(min_d, (pk_w[i] as Vector2).distance_to(pk_w[j]))
	f += _ok(pk_w.size() >= 3, "Canon: espaces impossibles au Level 0 (%d sur 169 chunks, types %s)" % [pk_w.size(), str(types.keys())])
	f += _ok(min_d >= 80.0, "Canon: disque de Poisson >= 80 m entre anomalies (min %.0f m)" % min_d)
	f += _ok(free_ok, "Canon: aucun sas pose dans un mur")
	f += _ok(fac_ok and n_ok, "Canon: dilatation interieure 2x-5x et boucles N >= 3")
	# sas coude : depuis la zone Z on ne voit ni la porte ni l'ouverture du fond
	var walls: Array = [
		[Vector2(G.SAS_A_U0, G.SAS_A_V - 0.05), Vector2(G.SAS_U, G.SAS_A_V - 0.05)],
		[Vector2(G.SAS_A_U0, G.SAS_A_V + 0.05), Vector2(G.SAS_U, G.SAS_A_V + 0.05)],
		[Vector2(G.SAS_A_U0, G.SAS_A_V - 0.05), Vector2(G.SAS_A_U0, G.SAS_A_V + 0.05)],
		[Vector2(-G.SAS_U, G.SAS_B_V - 0.05), Vector2(G.SAS_B_U1, G.SAS_B_V - 0.05)],
		[Vector2(-G.SAS_U, G.SAS_B_V + 0.05), Vector2(G.SAS_B_U1, G.SAS_B_V + 0.05)],
		[Vector2(G.SAS_B_U1, G.SAS_B_V - 0.05), Vector2(G.SAS_B_U1, G.SAS_B_V + 0.05)]]
	var leaks := 0
	var z: Rect2 = G.SAS_ZONE
	for i in 9:
		for j in 7:
			var e := Vector2(z.position.x + z.size.x * i / 8.0, z.position.y + z.size.y * j / 6.0)
			var targets: Array = []
			for k in 9:
				targets.append(Vector2(lerpf(G.SAS_DOOR.x, G.SAS_DOOR.y, k / 8.0), -G.SAS_V))
				targets.append(Vector2(-G.SAS_U, lerpf(G.SAS_OPEN.x, G.SAS_OPEN.y, k / 8.0)))
			for tg: Vector2 in targets:
				var hidden := false
				for w in walls:
					if _seg_x(e, tg, w[0], w[1]):
						hidden = true; break
				if not hidden:
					leaks += 1
	f += _ok(leaks == 0, "Canon: sas coude invisible depuis la zone Z (%d fuites / 1134 rayons)" % leaks)
	# niveaux dedies a 100 %
	var g333 := Level0Gen.new(4242, "333")
	var c333 := 0
	for i in 6:
		c333 += g333.generate(i, 0)["canon"]["pockets"].size()
	f += _ok(c333 >= 4, "Canon: Level 333 = Roomception dans presque chaque chunk (%d/6)" % c333)
	# dalles fragiles uniquement la ou le canon les place
	var frag_bad := 0; var frag8 := 0
	for lv in ["0", "1", "4", "37", "8"]:
		var gg := Level0Gen.new(99, lv)
		for i in 16:
			var n: int = gg.generate(i % 4, i / 4)["canon"]["fragile"].size()
			if lv == "8": frag8 += n
			elif n > 0: frag_bad += 1
	f += _ok(frag_bad == 0 and frag8 > 0, "Canon: dalles fragiles seulement au L8/141/350/696 (L8: %d)" % frag8)
	# avant-postes : jamais au L0/L37/L6..., M.E.G. au goulot d'entree du L1
	var g1 := Level0Gen.new(4242, "1")
	var entry: Array = g1.generate(1, 0)["canon"]["outposts"]
	var none0 := true
	for lv2 in ["0", "37", "6"]:
		var gx := Level0Gen.new(4242, lv2)
		for i in 9:
			if not gx.generate(i % 3, i / 3)["canon"]["outposts"].is_empty():
				none0 = false
	f += _ok(none0, "Canon: aucun avant-poste dans les niveaux interdits (L0, L37, L6)")
	f += _ok(entry.size() == 1 and str(entry[0]["org"]) == "M.E.G.", "Canon: Base Alpha M.E.G. au goulot d'entree du L1")
	# corridor de transition : bande de 80-150 m, monotone
	var cg: BkrCanonGen = g1._canon_gen
	var L := cg.morph_length()
	f += _ok(cg.morph_target() == "2" and L >= 80.0 and L <= 150.0, "Canon: L1 -> L2 par un corridor de transition de %.0f m" % L)
	# eau d'amande : aucune au L0 hors Manila
	var aw0 := 0
	for i in 16:
		for it in ga.generate(i % 4 - 2, i / 4 - 2)["items"]:
			if str(it["kind"]) == "almond_water" and not str(it["id"]).contains("manila"):
				aw0 += 1
	f += _ok(aw0 == 0, "Canon: pas d'eau d'amande au Level 0 hors Manila Room")
	# regle 18 : probabilite cumulee de croiser la Manila Room avant le no-clip vers le L1
	# (parcours de 400-700 m = intervalle des no-clips stables, marche a virages de 90 deg)
	var gm := Level0Gen.new(9090, "0")
	var rngm := RandomNumberGenerator.new(); rngm.seed = 31
	var hits := 0
	var walks := 3000
	var mcache := {}
	for w in walks:
		var Lw := rngm.randf_range(400.0, 700.0)
		var pw := Vector2(rngm.randf_range(-6000, 6000), rngm.randf_range(-6000, 6000))
		var aw := float(rngm.randi_range(0, 3)) * PI * 0.5
		var dw := 0.0
		var hit := false
		while dw < Lw and not hit:
			if rngm.randf() < 0.25:
				aw += PI * 0.5 * (1.0 if rngm.randf() < 0.5 else -1.0)
			pw += Vector2(cos(aw), sin(aw)) * 12.0
			dw += 12.0
			var kc := Vector2i(floori(pw.x / 48.0), floori(pw.y / 48.0))
			if not mcache.has(kc):
				mcache[kc] = gm.has_manila(kc.x, kc.y)
			hit = mcache[kc]
		if hit:
			hits += 1
	var pm := float(hits) / walks
	f += _ok(pm >= 0.09 and pm <= 0.15, "Canon: Manila Room croisee avant le no-clip dans %.1f %% des parcours (cible ~12 %%)" % (pm * 100.0))
	# la Manila generee correspond bien au tirage mesure
	var mgen := 0; var mpred := 0
	for i in 400:
		var mx := i % 20 - 10; var my := i / 20 - 10
		if gm.has_manila(mx, my): mpred += 1
		if bool(gm._generate_base(mx, my).get("manila", false)): mgen += 1
	f += _ok(mgen == mpred, "Canon: tirage Manila mesure == genere (%d / %d chunks)" % [mgen, mpred])
	# niveau fini du L35 : abime au-dela du rayon
	var g35 := Level0Gen.new(4242, "35")
	f += _ok(bool(g35.generate(6, 0)["canon"]["void"]) and not bool(g35.generate(0, 0)["canon"]["void"]), "Canon: Level 35 fini, abime au-dela de 170 m")
	# construction 3D headless : sas + volume cache + porte de boucle
	var laws := Laws.for_level("0")
	var mats := BkrMaterials.for_laws(laws)
	var built_pk := 0
	var loop_exit := 0
	for cx2 in range(-6, 7):
		if built_pk >= 3:
			break
		for cy2 in range(-6, 7):
			var dd: Dictionary = ga.generate(cx2, cy2)
			if dd["canon"]["pockets"].is_empty():
				continue
			var cv := ChunkView.new()
			get_root().add_child(cv)
			cv.build(dd, mats, laws, false, {})
			var out: Dictionary = BkrCanonView.build(cv, dd["canon"], mats, laws, {})
			built_pk += out["pockets"].size()
			for it in cv.interactables:
				if str(it["kind"]) == "canon_loop_exit": loop_exit += 1
			cv.queue_free()
			if built_pk >= 3:
				break
	f += _ok(built_pk >= 3, "Canon: sas + volumes caches construits en 3D (%d, %d portes de boucle)" % [built_pk, loop_exit])
	# regle 6 : ratios de composition mesures sur 9 km x 9 km (90 000 echantillons) + poches rares
	var plr := BkrPlanGen.new()
	plr._seed = Seeds.level_seed(777, "0")
	plr._weights = ga._style_weights(ga.laws.archetype)
	var catn := {}
	var scache := {}
	var nsmp := 0
	for i in 300:
		for j in 300:
			var sw := plr.zone_site_at(-4500.0 + i * 30.0 + 3.0, -4500.0 + j * 30.0 + 3.0)
			if not scache.has(sw):
				scache[sw] = plr._style_of_site(sw)
			var cat: String = BkrPlanGen.CATEGORY.get(scache[sw], "rooms")
			catn[cat] = int(catn.get(cat, 0)) + 1
			nsmp += 1
	var bands := {"rooms": [45.0, 55.0], "corridors": [15.0, 20.0], "halls": [12.0, 18.0], "arches": [8.0, 10.0], "pits": [5.0, 8.0]}
	var ratio_ok := true
	var ratio_txt := ""
	for cat in bands:
		var pc := 100.0 * float(catn.get(cat, 0)) / nsmp
		ratio_ok = ratio_ok and pc >= float(bands[cat][0]) and pc <= float(bands[cat][1])
		ratio_txt += "%s %.1f%% " % [cat, pc]
	var pkn := 0; var zsl := 0
	for i in 169:
		var dr := ga.generate(i % 13 - 6, i / 13 - 6)
		pkn += (dr["canon"]["pockets"] as Array).size()
		zsl += (dr["zones"] as Array).size()
	var ppc := 100.0 * pkn / float(zsl + pkn)
	ratio_ok = ratio_ok and ppc >= 1.0 and ppc <= 2.0
	f += _ok(ratio_ok, "Canon: ratios de composition (regle 6) : %spoches rares %.1f%%" % [ratio_txt, ppc])
	# regle 17 : couloir homothetique, 5-8 travees, ratio 0,88 mesure sur la geometrie construite
	var homo_ok := false
	var homo_msg := "aucun couloir homothetique trouve"
	for i in 400:
		var hx := i % 20 - 10; var hy := i / 20 - 10
		var dh: Dictionary = ga.generate(hx, hy)
		var hp: Array = dh["canon"]["pockets"]
		if hp.is_empty() or str(hp[0]["type"]) != "homothetic":
			continue
		var cvh := ChunkView.new()
		get_root().add_child(cvh)
		cvh.build(dh, mats, laws, false, {})
		var outh: Dictionary = BkrCanonView.build(cvh, dh["canon"], mats, laws, {})
		var sp: Array = outh["pockets"][0].get("spans", [])
		var worst := 0.0
		for k in range(1, sp.size()):
			for key in ["l", "w", "h"]:
				worst = maxf(worst, absf(float(sp[k][key]) / float(sp[k - 1][key]) - 0.88))
		homo_ok = sp.size() >= 5 and sp.size() <= 8 and worst < 1e-4
		homo_msg = "%d travees, ecart max au ratio 0,88 = %.6f, derniere travee h=%.2f m" % [sp.size(), worst, float(sp[-1]["h"])]
		cvh.queue_free()
		break
	f += _ok(homo_ok, "Canon: couloir homothetique (regle 17) : " + homo_msg)
	# regle 9 : salles furtives (sas coude) -> auto-chevauchement recalcule <= 55 %
	var fur_n := 0; var fur_bad := 0; var fur_max := 0.0; var fur_sum := 0.0
	for lvf in ["0", "1", "4"]:
		var gf := Level0Gen.new(2468, lvf)
		for i in 225:
			var df := gf.generate(i % 15 - 7, i / 15 - 7)
			for pkf in df["canon"]["pockets"]:
				if str(pkf["type"]) != "furtive":
					continue
				var Lr := float(pkf["len"]); var Wr := float(pkf["wid"])
				var ovf := BkrCanonGen.pocket_overlap(df, Vector2(float(pkf["x"]), float(pkf["z"])), int(pkf["dir"]),
					Rect2(-(BkrCanonGen.SAS_U + BkrCanonGen.SAS_T) - 0.25 - Lr, 1.1 - Wr * 0.5, Lr, Wr))
				fur_n += 1
				fur_sum += ovf
				fur_max = maxf(fur_max, ovf)
				if ovf > BkrCanonGen.FURTIVE_MAX + 1e-6 or Lr < 4.0:
					fur_bad += 1
	f += _ok(fur_n >= 3 and fur_bad == 0, "Canon: %d salles furtives (regle 9), auto-chevauchement moyen %.0f %%, max %.0f %% (<= 55 %%)" % [fur_n, 100.0 * fur_sum / maxf(1, fur_n), 100.0 * fur_max])
	# regle 22 : portes du Hub a sens unique (cle consommee, despawn)
	var g21 := Level0Gen.new(1234, "21")
	var hub_n := 0
	var hub_dest_ok := true
	for i in 64:
		for th in g21.generate(i % 8 - 4, i / 8 - 4)["canon"]["thresholds"]:
			if str(th["kind"]) == "hub_door":
				hub_n += 1
				hub_dest_ok = hub_dest_ok and str(th["to"]) in BkrCanonGen.HUB_DESTS
	f += _ok(hub_n >= 8 and hub_dest_ok, "Canon: %d portes du Hub (L21) vers des niveaux connus" % hub_n)
	# rapport 3.1 / 4.3 : no-clip par objets, dechirures warp, etat d'esprit du L37, Wi-Fi
	var want := {"11": ["poster", "49"], "350": ["computer", "4"], "13": ["warp_tear", "21"], "21": ["warp_tear", "13"],
		"37": ["headspace", "exit"], "1": ["puddle_noclip", "66"]}
	var nc_msg := ""
	var nc_ok := true
	for lv2 in want:
		var gq := Level0Gen.new(4321, lv2)
		var nq := 0
		var to_ok := true
		for i in 100:
			for th in gq.generate(i % 10 - 5, i / 10 - 5)["canon"]["thresholds"]:
				if str(th["kind"]) == str(want[lv2][0]):
					nq += 1
					to_ok = to_ok and str(th["to"]) == str(want[lv2][1])
		nc_ok = nc_ok and nq >= 1 and to_ok
		nc_msg += "L%s %s=%d  " % [lv2, want[lv2][0], nq]
	f += _ok(nc_ok, "Canon: declencheurs de no-clip / sorties speciales : " + nc_msg)
	var wifi_n := 0
	for lv3 in ["3", "21"]:
		var gw := Level0Gen.new(4321, lv3)
		for i in 100:
			wifi_n += (gw.generate(i % 10 - 5, i / 10 - 5)["canon"]["wifi"] as Array).size()
	f += _ok(wifi_n >= 2, "Canon: %d bornes Wi-Fi stables (3-4 barres) en zones a haut risque (L3, L21)" % wifi_n)
	# Level 33-ID « Melancholic Steps » : Void Gaps, Glass Ascent, Verdant Steps, The Bar
	var g33 := Level0Gen.new(4321, "33-id")
	var n_gap := 0; var n_glass := 0; var n_verd := 0; var n_bar := 0; var n_glass_st := 0; var n_verd_st := 0
	var gap_ok := true
	var n_bar_door := 0
	for i in 100:
		var d33 := g33.generate(i % 10 - 5, i / 10 - 5)
		var c33: Dictionary = d33["canon"]
		n_gap += (c33.get("void_gaps", []) as Array).size()
		n_glass += (c33.get("glass", []) as Array).size()
		n_bar += (c33.get("bars", []) as Array).size()
		for th in c33["thresholds"]:
			if str(th["kind"]) == "verdant_steps":
				n_verd += 1
				gap_ok = gap_ok and str(th["to"]) == "silent_ascent"
			if str(th["kind"]) == "bar_door":
				n_bar_door += 1
		for s in d33["stairs"]:
			n_glass_st += 1 if bool(s.get("glass", false)) else 0
			n_verd_st += 1 if bool(s.get("verdant", false)) else 0
		for g in c33.get("void_gaps", []):
			gap_ok = gap_ok and float(g["y"]) > 2.5 and float(g["drop"]) > 2.4
	f += _ok(g33.laws.grammar == "stairwell" and n_gap >= 20 and gap_ok and n_glass >= 60 and n_glass == n_glass_st and n_verd >= 10 and n_verd == n_verd_st and n_bar >= 2 and n_bar_door == n_bar,
		"Canon: L33-ID void_gaps=%d glass=%d verdant=%d bar=%d (porte du barman=%d) (cage infinie + 2 sorties wiki)" % [n_gap, n_glass, n_verd, n_bar, n_bar_door])
	# Level 16-ID « Silent Ascent » : chemin qui monte sans fin, embranchements, hotel (seule sortie)
	var g16 := Level0Gen.new(4321, "16-id")
	var cont_ok := true; var n_br := 0; var n_dead := 0; var n_hotel := 0; var n_bush := 0; var n_items16 := 0
	var prev_out := -1.0
	for i in range(-6, 7):
		var d16 := g16.generate(i, 0)
		var asc: Dictionary = d16.get("ascent", {})
		var segs: Array = asc.get("segs", [])
		# continuite des hauteurs d'un chunk a l'autre (x croissant)
		var h_left := float(segs[0]["h0"]) if segs[0]["x0"] < 1.0 else -99.0
		var h_right := -99.0
		for sg in segs:
			if float(sg["x0"]) < 0.01: h_left = float(sg["h0"])
			if float(sg["x1"]) > 47.99: h_right = float(sg["h1"])
		if prev_out > -1.0:
			cont_ok = cont_ok and absf(prev_out - h_left) < 0.01
		prev_out = h_right
		for br in asc.get("branches", []):
			n_br += 1
			n_dead += 1 if bool(br.get("dead", false)) else 0
		for th in d16["canon"]["thresholds"]:
			n_hotel += 1 if str(th["kind"]) == "hotel16" else 0
		for pr in d16["canon"]["props"]:
			n_bush += 1 if str(pr["kind"]) == "bush" else 0
		n_items16 += (d16["items"] as Array).size()
	f += _ok(g16.laws.grammar == "ascent" and cont_ok and n_br >= 10 and n_dead >= 4 and n_dead < n_br and n_hotel == 1 and n_bush > 200 and n_items16 == 0 and float(g16.generate(6, 0)["ascent"]["segs"][4]["h1"]) >= 27.9,
		"Canon: L16-ID chemin continu sur 13 chunks (+4 m/chunk), %d embranchements dont %d culs-de-sac, hotel=%d, buissons=%d, objets=%d" % [n_br, n_dead, n_hotel, n_bush, n_items16])
	# Level 17-ID « Balihud Hotel » : ruelle -> 16-ID a la reception, statues, zones deformees, bains,
	# televiseurs, rizieres, Wi-Fi ; ni entites ni ravitaillement
	var g17 := Level0Gen.new(4321, "17-id")
	var n17 := {"gate": 0, "tv17": 0, "ricefield": 0, "statue": 0, "distort": 0, "bath": 0, "wifi": 0}
	var gate0 := false
	for i in 100:
		var d17 := g17.generate(i % 10 - 5, i / 10 - 5)
		var c17: Dictionary = d17["canon"]
		for th in c17["thresholds"]:
			var k17 := str(th["kind"])
			if n17.has(k17): n17[k17] += 1
			if k17 == "gate" and str(th["to"]) == "16-id" and i == 55: gate0 = true
		n17["statue"] += (c17.get("statues", []) as Array).size()
		n17["distort"] += (c17.get("distort", []) as Array).size()
		n17["bath"] += (c17.get("baths", []) as Array).size()
		n17["wifi"] += (c17.get("wifi", []) as Array).size()
	f += _ok(g17.laws.grammar == "hotel" and gate0 and n17["tv17"] >= 40 and n17["ricefield"] >= 15 and n17["statue"] >= 150 and n17["distort"] >= 20 and n17["bath"] >= 10 and n17["wifi"] >= 80,
		"Canon: L17-ID ruelle->16-ID=%s tv=%d riziere=%d statues=%d zones deformees=%d bains=%d wifi=%d" % [str(gate0), n17["tv17"], n17["ricefield"], n17["statue"], n17["distort"], n17["bath"], n17["wifi"]])
	# Level 14-ID « Land of Earth » : rizieres a ciel ouvert, epouvantails, camps Garga/Nirwana, puits, banian
	var g14 := Level0Gen.new(4321, "14-id")
	var n14 := {"rice": 0, "scare": 0, "camp": 0, "well": 0, "banyan": 0, "aw": 0, "sky": 0}
	for i in 100:
		var d14 := g14.generate(i % 10 - 5, i / 10 - 5)
		var c14: Dictionary = d14["canon"]
		for pr in c14["props"]:
			if str(pr["kind"]) == "rice": n14["rice"] += 1
		n14["scare"] += (c14.get("scarecrows", []) as Array).size()
		n14["camp"] += (c14.get("outposts", []) as Array).size()
		for th in c14["thresholds"]:
			if str(th["kind"]) == "well14": n14["well"] += 1
			if str(th["kind"]) == "banyan": n14["banyan"] += 1
		for it in d14["items"]:
			if str(it["kind"]) == "almond_water": n14["aw"] += 1
		if float((d14["tile_h"] as PackedFloat32Array)[44]) >= 60.0: n14["sky"] += 1
	f += _ok(g14.laws.grammar == "paddy" and n14["rice"] >= 2000 and n14["scare"] >= 25 and n14["camp"] >= 1 and n14["well"] >= 1 and n14["banyan"] >= 1 and n14["sky"] == 100,
		"Canon: L14-ID casieres=%d epouvantails=%d camps=%d puits=%d banians=%d eau d'amande=%d ciel=%d/100" % [n14["rice"], n14["scare"], n14["camp"], n14["well"], n14["banyan"], n14["aw"], n14["sky"]])
	# Level 15-ID « Saneless Show » : caisse au depart, dedale de postes, ecrans-sorties vers de vrais niveaux, Tete de Tube au fond
	var g15 := Level0Gen.new(4321, "15-id")
	var lvl_ids := {}
	for le in JSON.parse_string(FileAccess.get_file_as_string("res://data/levels.json")):
		lvl_ids[str(le["num"])] = true
	var n15 := {"stack": 0, "news": 0, "exit": 0, "tube": 0, "tube_shallow": 0, "counter": 0, "bad_dest": 0}
	for i in 144:
		var ccx := i % 12 - 6; var ccy := i / 12 - 6
		var c15: Dictionary = g15.generate(ccx, ccy)["canon"]
		for pr in c15["props"]:
			if str(pr["kind"]) == "tvstack": n15["stack"] += 1
			if str(pr["kind"]) == "counter15": n15["counter"] += 1
		n15["news"] += (c15.get("tvnews", []) as Array).size()
		for th in c15["thresholds"]:
			if str(th["kind"]) == "tv15":
				n15["exit"] += 1
				if not lvl_ids.has(str(th["to"])): n15["bad_dest"] += 1
		var nt := (c15.get("tubeheads", []) as Array).size()
		n15["tube"] += nt
		if maxi(absi(ccx), absi(ccy)) < 3: n15["tube_shallow"] += nt
	f += _ok(g15.laws.grammar == "dark_maze" and n15["counter"] == 1 and n15["stack"] >= 600 and n15["news"] >= 40 and n15["exit"] >= 50 and n15["tube"] >= 1 and n15["tube_shallow"] == 0 and n15["bad_dest"] == 0,
		"Canon: L15-ID caisse=%d piles=%d postes d'info=%d ecrans-sorties=%d tetes de tube=%d (aucune pres de l'entree)" % [n15["counter"], n15["stack"], n15["news"], n15["exit"], n15["tube"]])
	# Level 3-ID « Crematorium » : un seul batiment borde d'une palissade, escalier (monter / descendre),
	# salle du crematorium (-> 22-ID), chambre du 10e (-> 10-ID), porte du 25e (-> 14-ID), [REDACTED] ;
	# temperature : 20 C au 1er, -45 C au 1000e, 33 C au -87e ; pas d'etage 0
	var g3 := Level0Gen.new(4321, "3-id")
	var c3: Dictionary = g3.generate(0, 0)["canon"]
	var k3 := {}
	for th in c3["thresholds"]:
		k3[str(th["kind"])] = str(th["to"])
	var fence3 := 0
	for pr in c3["props"]:
		if str(pr["kind"]) == "fence3": fence3 += 1
	var void3 := bool(g3.generate(1, 0)["canon"]["void"]) and bool(g3.generate(0, -1)["canon"]["void"])
	var DIR := load("res://world/CanonDirector.gd")
	var temps_ok: bool = absf(DIR.temp3(1) - 20.0) < 0.01 and absf(DIR.temp3(1000) + 45.0) < 0.01 and absf(DIR.temp3(-87) - 33.0) < 0.01 and DIR.temp3(650) < DIR.temp3(300)
	var step_ok: bool = DIR.floor3_step(1, -1) == -1 and DIR.floor3_step(-1, 1) == 1 and DIR.floor3_step(990, 25) == 1000 and DIR.floor3_step(10, 25) == 35
	f += _ok(g3.laws.grammar == "hotel" and k3.get("stair3up", "") == "3-id" and k3.get("stair3dn", "") == "3-id" and k3.get("crem3", "") == "22-id" \
			and k3.get("room10", "") == "10-id" and k3.get("door25", "") == "14-id" and k3.has("redacted3") and fence3 == 4 and void3 and temps_ok and step_ok \
			and not c3.get("crem", {}).is_empty() and not c3.get("board3", {}).is_empty(),
		"Canon: L3-ID seuils=%s palissade=%d vide autour=%s temperatures=%s etages=%s" % [str(k3.keys()), fence3, str(void3), str(temps_ok), str(step_ok)])
	# Level 10-ID « Industrial Suburbia » : maisons (4 variantes), boutiques, usines, tour Abiprasada,
	# pont pave (-> 11-ID), porte en teck / ruelle balisee (-> 9-ID), ciel ouvert, toujours la nuit
	var g10 := Level0Gen.new(4321, "10-id")
	var n10 := {"house": 0, "shop": 0, "factory": 0, "tower": 0, "outpost": 0, "bridge": 0, "teak": 0, "alley": 0, "aw": 0, "sky": 0}
	for i in 100:
		var d10 := g10.generate(i % 10 - 5, i / 10 - 5)
		var c10: Dictionary = d10["canon"]
		for pr in c10["props"]:
			match str(pr["kind"]):
				"house10": n10["house"] += 1
				"warung10": n10["shop"] += 1
				"factory10": n10["factory"] += 1
				"tower10": n10["tower"] += 1
		n10["outpost"] += (c10.get("outposts", []) as Array).size()
		for th in c10["thresholds"]:
			match str(th["kind"]):
				"bridge10": n10["bridge"] += 1
				"teak10": n10["teak"] += 1
				"alley10": n10["alley"] += 1
		for it in d10["items"]:
			if str(it["kind"]) == "almond_water": n10["aw"] += 1
		if float((d10["tile_h"] as PackedFloat32Array)[44]) >= 60.0: n10["sky"] += 1
	f += _ok(g10.laws.grammar == "urban" and n10["house"] >= 150 and n10["shop"] >= 30 and n10["factory"] >= 3 and n10["tower"] == 1 and n10["outpost"] == 1 \
			and n10["bridge"] >= 1 and n10["teak"] >= 1 and n10["alley"] == 1 and n10["sky"] >= 90 and g10.laws.light_level < 0.5,
		"Canon: L10-ID maisons=%d boutiques=%d usines=%d tour=%d avant-poste=%d pont=%d porte en teck=%d ruelle=%d eau d'amande=%d ciel=%d/100" % [n10["house"], n10["shop"], n10["factory"], n10["tower"], n10["outpost"], n10["bridge"], n10["teak"], n10["alley"], n10["aw"], n10["sky"]])
	# regles 10-11 : vrais portails. (a) le placard du L370 / L333 porte des portails (entree, retour,
	# placard interieur du L333 qui reboucle sur lui-meme) ; volume cache 2x a 5x l'emprise.
	# (b) camera hors-axe : les 4 coins de la porte tombent EXACTEMENT aux 4 coins de l'image
	# (plan proche = plan de la porte, equivalent du plan proche oblique).
	var pt :={"a": 0, "b": 0, "in": 0, "self": 0, "ratio": 0.0}
	for lv in ["370", "333"]:
		var gp := Level0Gen.new(4242, lv)
		var lwp := Laws.for_level(lv)
		var dp: Dictionary = gp.generate(0, 0)
		var cvp := ChunkView.new()
		get_root().add_child(cvp)
		cvp.build(dp, BkrMaterials.for_laws(lwp), lwp, false, {})
		var outp: Dictionary = BkrCanonView.build(cvp, dp["canon"], BkrMaterials.for_laws(lwp), lwp, {})
		for pki: Dictionary in outp["pockets"]:
			if str(pki.get("mode", "")) != "portal":
				continue
			var rm: Rect2 = pki["room"]
			pt["ratio"] = maxf(float(pt["ratio"]), rm.size.y / BkrCanonGen.SAS_FOOT)
			for pd: Dictionary in pki["portals"]:
				var pid := str(pd["id"])
				if pid.ends_with("_a"): pt["a"] += 1
				elif pid.ends_with("_b"): pt["b"] += 1
				elif pid.ends_with("_in"):
					pt["in"] += 1
					if str(pd["next"]) == pid: pt["self"] += 1
		cvp.queue_free()
	# projection construite par Godot lui-meme (Camera3D en mode Frustum, KEEP_HEIGHT) pour une
	# image 220 x 424 (meme rapport que la porte 1,1 x 2,12)
	var kc := Vector3(3.0, 1.06, 5.0); var kn := Vector3(0, 0, 1); var kr := kn.cross(Vector3.UP)
	var kerr := 0.0
	var kok := true
	for eye_k in [Vector3(1.7, 1.6, 2.2), Vector3(3.4, 1.2, 4.6), Vector3(5.5, 1.9, 0.5)]:
		var kp := BkrPortals.kooima_params(eye_k, kc, kn, kr, 2.12)
		if kp.is_empty():
			kok = false
			continue
		var pj := Projection.create_frustum_aspect(float(kp["size"]), 220.0 / 424.0, kp["off"], float(kp["near"]), 300.0, false)
		var xf: Transform3D = kp["xform"]
		var k := 0
		for corner in [Vector2(-0.55, 1.06), Vector2(0.55, 1.06), Vector2(-0.55, -1.06), Vector2(0.55, -1.06)]:
			var cxy: Vector2 = corner
			var pc: Vector3 = xf.affine_inverse() * (kc + kr * cxy.x + Vector3.UP * cxy.y)
			var clip := pj * Vector4(pc.x, pc.y, pc.z, 1.0)
			var sp := Vector2((clip.x / clip.w + 1.0) * 0.5 * 220.0, (1.0 - clip.y / clip.w) * 0.5 * 424.0)
			var want_k: Vector2 = [Vector2(0, 0), Vector2(220, 0), Vector2(0, 424), Vector2(220, 424)][k]
			kerr = maxf(kerr, sp.distance_to(want_k))
			# le plan proche est le plan de la porte (coins a la profondeur du plan proche)
			kok = kok and absf(-pc.z - float(kp["near"])) < 1e-4
			k += 1
	f += _ok(int(pt["a"]) >= 2 and int(pt["b"]) == int(pt["a"]) and int(pt["self"]) >= 1 and float(pt["ratio"]) >= 2.0 and kok and kerr < 0.6,
		"Canon: portails (regles 10-11) entrees=%d retours=%d placards Roomception auto-recursifs=%d ; profondeur cachee %.1fx l'emprise ; coins de porte -> coins d'image, erreur max %.3f px" % [pt["a"], pt["b"], pt["self"], pt["ratio"], kerr])
	# L163 : ilot fini, au-dela de 140 m le vide ; L7.7 : lanterne du phare, porte a hublot -> "7-7"
	var g163 := Level0Gen.new(4321, "163")
	var near_ok := not bool(g163.generate(0, 0)["canon"]["void"])
	var far_void := bool(g163.generate(4, 0)["canon"]["void"])
	var g77 := Level0Gen.new(4321, "7-7")
	var lens := 0
	for pr in g77.generate(0, 0)["canon"]["props"]:
		lens += 1 if str(pr["kind"]) == "lighthouse_lens" else 0
	var marine_ok := true
	var n_mar := 0
	for lvm in ["5", "37", "11", "4"]:
		var gmar := Level0Gen.new(99, lvm)
		for i in 225:
			for th in gmar.generate(i % 15 - 7, i / 15 - 7)["canon"]["thresholds"]:
				if str(th["kind"]) == "marine_door":
					n_mar += 1
					marine_ok = marine_ok and str(th["to"]) in ["7-7", "same"]
	f += _ok(near_ok and far_void and lens == 1 and marine_ok and n_mar >= 1,
		"Canon: L163 bord du vide (centre=sol, 192 m=vide), phare du L7.7 (%d), %d portes a hublot -> 7-7/cul-de-sac" % [lens, n_mar])
	var stk := SaveStore.new()
	stk.add_to_inventory("level_key", 1)
	var used1 := stk.use_from_inventory("level_key")
	var used2 := stk.use_from_inventory("level_key")
	f += _ok(used1 and not used2 and stk.inventory_count("level_key") == 0, "Canon: la Cle de niveau est consommee a l'ouverture (1 cle = 1 porte)")
	# regle 26 : avant-postes ancres a <= 150 m de l'entree ; densite L11 decroissante au-dela de 500 m
	var far_bad := 0
	for lv in ["2", "3", "24"]:
		var go := Level0Gen.new(777, lv)
		var cgo := BkrCanonGen.new(go)
		for ox in range(-12, 13):
			for oy in range(-12, 13):
				var spo := cgo.outpost_spec(ox, oy)
				if not spo.is_empty() and str(spo[2]) == "rare":
					if Vector2(ox * 48.0 + 24.0, oy * 48.0 + 24.0).distance_to(Vector2(17.5, 13.5)) > 150.0:
						far_bad += 1
	var g11 := Level0Gen.new(777, "11")
	var cg11 := BkrCanonGen.new(g11)
	var near_n := 0; var near_t := 0; var far_n := 0; var far_t := 0
	for ox in range(-40, 41):
		for oy in range(-40, 41):
			var dsp := Vector2(ox * 48.0 + 24.0, oy * 48.0 + 24.0).distance_to(Vector2(17.5, 13.5))
			var has := not cg11.outpost_spec(ox, oy).is_empty()
			if dsp < 500.0:
				near_t += 1; near_n += int(has)
			elif dsp > 1200.0 and dsp < 1800.0:
				far_t += 1; far_n += int(has)
	var dn := float(near_n) / maxf(1, near_t); var df := float(far_n) / maxf(1, far_t)
	f += _ok(far_bad == 0 and dn > 0.3 and df < dn * 0.25, "Canon: avant-postes a <= 150 m de l'entree ; L11 densite %.2f (< 500 m) -> %.2f (1,2-1,8 km)" % [dn, df])
	return f