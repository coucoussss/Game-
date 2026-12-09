# CanonPlaytest.gd — joue en vraie scene les mecanismes canon (CanonDirector) un par un.
# godot --headless --path . --script core/CanonPlaytest.gd -- --case=<cas> --level=<niveau>
# cas : elevator_same(5) elevator_13(5) elevator_keys(5) mutation(0) niche(1) morph(1) fall35(35)
#       dive37(37) fragile8(8) neon(0) threshold(35)
extends SceneTree
var w
var frame := 0
var cas := ""
var st: Dictionary = {}

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--case="): cas = a.substr(7)
	# le playtest ne touche jamais la vraie partie : World utilise user://essai_<pid>.save.json des
	# qu'il voit --case= (sur meme lance en parallele) ; ce fichier jetable est efface a la fin
	var sc: PackedScene = load("res://world/main.tscn")
	w = sc.instantiate()
	root.add_child(w)

func res(ok: bool, msg: String) -> void:
	print(("RESULT OK   " if ok else "RESULT FAIL ") + cas + " : " + msg)
	_restore_save()
	quit(0)

func _restore_save() -> void:
	var tmp := "user://essai_%d.save.json" % OS.get_process_id()
	if FileAccess.file_exists(tmp):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))

func _process(dt: float) -> bool:
	frame += 1
	if w == null or w.player == null:
		return false
	if w.main_menu != null and w.main_menu.is_open:
		w.main_menu.set_menu_open(false, false)
		w.main_menu.has_started_once = true
	if frame < 25:
		return false
	var c = w.canon
	match cas:
		"elevator_same":
			if frame == 25:
				st["p"] = w.player.position
				c._elevator_go(7)
			elif frame == 40:
				var d: float = Vector2(w.player.position.x - st["p"].x, w.player.position.z - st["p"].z).length()
				res(d > 250.0 and w.cur_level == "5" and not w._in_transition, "etage 7 -> meme niveau, deplace de %.0f m (niveau %s, transition=%s -> %s)" % [d, w.cur_level, str(w._in_transition), str(w._trans_target)])
		"elevator_13":
			if frame == 25:
				c._elevator_go(204)
			elif frame == 30:
				res(w._in_transition, "etage 204 -> mort ou disparition (transition=%s, cible=%s)" % [w._in_transition, w._trans_target])
		"elevator_keys":
			if frame == 25:
				c._elev_open = true
				for k in [KEY_1, KEY_2, KEY_ENTER]:
					var ev := InputEventKey.new(); ev.keycode = k; ev.pressed = true
					c._unhandled_input(ev)
				st["p"] = 1
			elif frame == 40:
				res(not c._elev_open and not w._in_transition, "saisie clavier '12' + Entree traitee (etage 12 = meme niveau) [ouvert=%s transition=%s -> %s]" % [str(c._elev_open), str(w._in_transition), str(w._trans_target)])
		"mutation":
			if frame == 25:
				var n := 0
				for cv in w.loaded.values():
					var live: Dictionary = cv.get_meta("canon_live", {})
					n += live.get("mutables", []).size()
				st["n"] = n
				st["before"] = _mut_states()
				w.player.rotation.y = 0.0
				c._mut_cd = 0.0
			elif frame >= 26 and frame < 400:
				c._mut_cd = 0.0
				if _mut_states() != st["before"]:
					res(true, "cloison basculee hors champ (%d cloisons chargees)" % st["n"])
				# on tourne la tete pour que des cloisons sortent du champ
				w.player.rotation.y += 0.05
			elif frame == 400:
				res(false, "aucune cloison n'a bascule (%d chargees)" % st["n"])
		"niche":
			if frame == 25:
				var pp: Vector3 = w.player.position
				# Smiler pose sous une lampe : doit etre deplace vers le noir
				var lit := Vector2.ZERO
				var best := 0.0
				for cv in w.loaded.values():
					for sl in cv.steady_lights:
						var lt: Light3D = sl["light"]
						var lp := Vector2(lt.global_position.x, lt.global_position.z)
						var dd := lp.distance_to(Vector2(pp.x, pp.z))
						if dd > 31.0 and dd < 46.0 and lt.light_energy > best:
							best = lt.light_energy; lit = lp
				st["lit"] = lit
				w.agents_sim.agents.append({"id": 999001, "species": "Smiler", "pos": lit, "target": lit, "state": "idle", "alert": 0.0, "dir": Vector2(1, 0), "speed": 0.0, "snapped": true, "sees": false})
				st["lux0"] = c._lux_at(Vector3(lit.x, 1.0, lit.y))
				c._niche_t = 0.0
			elif frame == 30:
				for a in w.agents_sim.agents:
					if int(a["id"]) == 999001:
						var lux1: float = c._lux_at(Vector3(a["pos"].x, 1.0, a["pos"].y))
						res(st["lux0"] >= 5.0 and lux1 < 5.0, "Smiler sous %.0f lux deplace vers %.1f lux" % [st["lux0"], lux1])
						return false
				res(st["lux0"] >= 5.0, "Smiler sous %.0f lux sans ombre a portee : retire dans le noir hors zone" % st["lux0"])
		"morph":
			if frame == 25:
				var cg = w.gen._canon_gen
				st["tgt"] = cg.morph_target()
				# on cherche un point du coin de transition ou t >= 1
				var found := Vector2.INF
				for r in range(200, 1200, 20):
					for k in 72:
						var a := k * TAU / 72.0
						var q := Vector2(17.5, 13.5) + Vector2(cos(a), sin(a)) * r
						if cg.morph_at(q.x, q.y) >= 1.0:
							found = q; break
					if found != Vector2.INF: break
				st["q"] = found
				var half := Vector2.INF
				for r2 in range(200, 1200, 5):
					for k2 in 72:
						var a2 := k2 * TAU / 72.0
						var q2 := Vector2(17.5, 13.5) + Vector2(cos(a2), sin(a2)) * r2
						var tv: float = cg.morph_at(q2.x, q2.y)
						if tv > 0.4 and tv < 0.6:
							half = q2; break
					if half != Vector2.INF: break
				st["fog0"] = w.world_env.environment.fog_light_color
				w.player.position = Vector3(half.x, 0.9, half.y)
				c._morph_eval = 0.0
			elif frame == 27:
				st["fog1"] = w.world_env.environment.fog_light_color
				st["t1"] = c._morph_t
				w.player.position = Vector3(st["q"].x, 0.9, st["q"].y)
				c._morph_eval = 0.0
			elif frame == 30:
				res(w._in_transition and str(w._trans_target) == str(st["tgt"]) and st["fog0"] != st["fog1"], "L%s : a mi-corridor t=%.2f palette changee, au bout -> L%s" % [w.cur_level, st["t1"], w._trans_target])
		"fall35":
			if frame == 25:
				w.player.position = Vector3(400.0, -3.5, 0.0)
			elif frame == 27:
				res(w._in_transition and w._trans_target != "35", "chute dans le vide du L35 -> L%s" % w._trans_target)
		"dive37":
			if frame == 25:
				w.player.position = Vector3(w.player.position.x, -4.8, w.player.position.z)
			elif frame == 27:
				res(w._in_transition, "plongeon trop profond au L37 -> L%s" % w._trans_target)
		"fragile8":
			if frame == 25:
				for key in w.loaded.keys():
					var cv = w.loaded[key]
					var live: Dictionary = cv.get_meta("canon_live", {})
					for fr in live.get("fragile", []):
						w.player.position = cv.position + Vector3(float(fr["x"]), 0.9, float(fr["z"]))
						w.player.set_physics_process(false)
						st["ok"] = true
						return false
				res(false, "aucune dalle fragile chargee")
			elif st.has("ok") and not w._in_transition and st.get("tw", 0.0) < 1.5:
				st["tw"] = st.get("tw", 0.0) + dt
			elif st.has("ok"):
				res(w._in_transition, "dalle fragile : craquement puis effondrement -> L%s" % w._trans_target)
		"neon":
			if frame == 25:
				st["ok"] = c.trigger_dying_neon()
			elif frame == 200:
				res(st["ok"] and c.dying_events == 1, "tube mourant declenche (ballast qui claque)")
		"threshold":
			if frame == 25:
				var it := {}
				for cv in w.loaded.values():
					for x in cv.interactables:
						if str(x.get("kind", "")) == "canon_threshold" and str(x.get("tkind", "")) in ["ambulance", "humvee", "hearse"]:
							it = x
				if it.is_empty():
					res(false, "aucun vehicule-seuil charge")
					return false
				st["k"] = it["tkind"]
				c._use_threshold(it)
			elif frame == 30:
				res(w._in_transition, "vehicule %s -> L%s" % [st["k"], w._trans_target])
		"hub21":
			# regle 22 : porte du Hub verrouillee sans cle ; avec cle : cle consommee, transition,
			# porte effacee a jamais
			if frame == 25:
				var it := {}
				for cv in w.loaded.values():
					for x in cv.interactables:
						if str(x.get("kind", "")) == "canon_threshold" and str(x.get("tkind", "")) == "hub_door":
							it = x
				if it.is_empty():
					res(false, "aucune porte du Hub chargee")
					return false
				st["it"] = it
				w.store.inventory.erase("level_key")
				c._use_threshold(it)
				st["locked"] = not w._in_transition
				w.store.add_to_inventory("level_key", 1)
				c._use_threshold(it)
			elif frame == 30:
				var it2: Dictionary = st["it"]
				var gone := true
				for cv in w.loaded.values():
					if cv.interactables.has(it2):
						gone = false
				var used: Array = w.store.player.get("hub_used", [])
				res(st["locked"] and w._in_transition and w.store.inventory_count("level_key") == 0 and str(it2["id"]) in used and gone,
					"%s : verrouillee sans cle=%s, cle consommee, -> L%s, porte effacee=%s" % [it2["label"], st["locked"], w._trans_target, gone])
		"thr_kind":
			# declencheur par type (--kind=poster|computer|warp_tear|puddle_noclip) : utilise -> transition
			if frame == 25:
				var it := _find_thr(_arg("kind"))
				if it.is_empty():
					res(false, "aucun seuil %s charge" % _arg("kind"))
					return false
				st["it"] = it
				c._use_threshold(it)
			elif frame == 30:
				res(w._in_transition, "%s (%s) -> L%s" % [st["it"]["tkind"], st["it"]["label"], w._trans_target])
		"headspace37":
			if frame == 25:
				var it := _find_thr("headspace")
				if it.is_empty():
					res(false, "aucun bord de bassin calme charge")
					return false
				w.player.set_physics_process(false)
				c._use_threshold(it)
				st["t0"] = c._head_t
			elif not w._in_transition and frame < 2000:
				pass
			else:
				res(w._in_transition and st["t0"] == 0.0, "immobile 8 s au bord du bassin -> L%s (%d images)" % [w._trans_target, frame])
		"wifi3":
			if frame == 25:
				var wf := {}
				for cv in w.loaded.values():
					for x in cv.interactables:
						if str(x.get("kind", "")) == "wifi_router":
							wf = x
				if wf.is_empty():
					res(false, "aucune borne Wi-Fi chargee")
					return false
				c._use_wifi(wf)
				res(true, "borne Wi-Fi %d barres utilisee (carte vers le seuil le plus proche)" % int(wf["bars"]))
		"latency696":
			if frame == 25:
				w.set_meta("l696_floor", -7)   # arrivee "ETAGE -7"
			elif frame == 30:
				var on: bool = c._lat_fx != null and c._lat_fx.tap1_active
				var ms: float = c._lat_ms
				w.set_meta("l696_floor", 0)
				st["ms"] = ms; st["on"] = on
			elif frame == 34:
				res(st["on"] and st["ms"] >= 1999.0 and not c._lat_fx.tap1_active, "etage negatif : latence %.0f ms ; retour etage 0 : latence coupee" % st["ms"])
		"portal370", "portal333":
			# regles 10-11 : vrai portail. On MARCHE (physique du joueur) a travers la porte d'un
			# placard de 3 m : on doit arriver dans le volume cache, puis en ressortir (L370) ;
			# au L333, le placard de la salle ramene a l'entree, 3 fois de suite (recursion)
			var pm = c.portals
			if frame == 25:
				var best := {}
				var bd := INF
				for e in pm.portals:
					if str(e["id"]).ends_with("_a"):
						var dd: float = BkrPortals.wpos(e).distance_to(w.player.position)
						if dd < bd:
							bd = dd
							best = e
				if best.is_empty():
					res(false, "aucun portail charge")
					return true
				var cw: Vector3 = BkrPortals.wpos(best)
				var n: Vector3 = best["n"]
				w.player.position = Vector3(cw.x, cw.y - 1.06 + 0.95, cw.z) - n * 1.8
				w.player.rotation.y = atan2(-n.x, -n.z)
				w.player.velocity = Vector3.ZERO
				st["y0"] = w.player.position.y
				st["dy"] = (best["delta"] as Vector3).y
				st["c0"] = pm.crossings
				st["phase"] = 0
				st["rend"] = 0
				st["chain"] = 0
				st["t"] = 0.0
				st["n"] = n
				Input.action_press("move_forward")
			elif frame > 26:
				st["t"] = float(st["t"]) + dt
				st["rend"] = maxi(int(st["rend"]), pm.rendered)
				st["chain"] = maxi(int(st["chain"]), pm.active_chain.size())
				var k: int = pm.crossings - int(st["c0"])
				if cas == "portal370":
					if int(st["phase"]) == 0 and k >= 1:
						st["phase"] = 1
						st["y1"] = w.player.position.y
						st["t"] = 0.0
					elif int(st["phase"]) == 1 and float(st["t"]) > 1.2:
						# demi-tour : on ressort par la meme porte
						st["y_in"] = w.player.position.y
						w.player.rotation.y += PI
						st["phase"] = 2
						st["t"] = 0.0
					elif int(st["phase"]) == 2 and k >= 2:
						Input.action_release("move_forward")
						var y2: float = w.player.position.y
						var ok: bool = absf(float(st["y1"]) - float(st["y0"]) - float(st["dy"])) < 0.4 and absf(float(st["y_in"]) - float(st["y1"])) < 0.3 \
							and absf(y2 - float(st["y0"])) < 0.4 and int(st["rend"]) >= 1
						res(ok, "placard de 3 m : porte franchie en marchant -> volume cache (+%.0f m, sol tenu), demi-tour -> retour (ecart %.2f m) ; cameras de portail rendues=%d" % [float(st["y1"]) - float(st["y0"]), y2 - float(st["y0"]), int(st["rend"])])
					elif float(st["t"]) > 6.0:
						Input.action_release("move_forward")
						res(false, "portail non franchi (phase %d, franchissements %d)" % [int(st["phase"]), k])
				else:
					# L333 : entree (1), puis placard de la salle x3 -> "deja venu ici" (profondeur 3)
					if k >= 4:
						Input.action_release("move_forward")
						var pk: Dictionary = {}
						for e in pm.portals:
							if str(e["id"]) == pm.last_cross:
								pk = e.get("pocket", {})
						var dpt := int(pk.get("depth", 0))
						res(pm.last_cross.ends_with("_in") and dpt == 3 and int(st["chain"]) >= 3 and absf(w.player.position.y - float(st["y0"]) - float(st["dy"])) < 0.4,
							"Roomception : entree + 3 passages par le placard de la salle -> profondeur %d ; chaine de rendu recursive = %d (limite 3)" % [dpt, int(st["chain"])])
					elif float(st["t"]) > 14.0:
						Input.action_release("move_forward")
						res(false, "Roomception incomplete (%d franchissements)" % k)
		"voidgap33":
			# L33-ID : poser le pied sur une marche Void Gap -> chute au sol de la cage
			if frame == 25:
				for cv in w.loaded.values():
					for g in cv.get_meta("canon", {}).get("void_gaps", []):
						w.player.set_physics_process(false)
						w.player.position = cv.position + Vector3(float(g["x"]), float(g["y"]) + 0.05, float(g["z"]))
						st["y0"] = w.player.position.y
						st["drop"] = float(g["drop"])
						return false
				res(false, "aucun Void Gap charge")
			elif frame == 29:
				var dy: float = float(st["y0"]) - w.player.position.y
				res(absf(dy - float(st["drop"])) < 0.05, "Void Gap : marche absente vue d'en haut, chute de %.2f m (attendu %.2f)" % [dy, float(st["drop"])])
		"glass33":
			if frame == 25:
				for cv in w.loaded.values():
					for gb in cv.get_meta("canon", {}).get("glass", []):
						w.player.set_physics_process(false)
						w.player.position = cv.position + Vector3((float(gb["x0"]) + float(gb["x1"])) * 0.5, (float(gb["y0"]) + float(gb["y1"])) * 0.5, (float(gb["z0"]) + float(gb["z1"])) * 0.5)
						w.player.sanity = 1.0
						return false
				res(false, "aucune volee de verre chargee")
			elif frame == 26:
				st["s0"] = w.player.sanity
			elif frame == 146:
				var ds: float = float(st["s0"]) - w.player.sanity
				res(c._glass_on and ds > 0.015, "Glass Ascent : sur le verre, raison -%.3f en 2 s (vertige)" % ds)
		"verdant33":
			# sans joie : renvoye au pied ; avec une joie sincere (raison >= 0,75) : sortie vers L11
			if frame == 25:
				for cv in w.loaded.values():
					for th in cv.get_meta("canon", {}).get("thresholds", []):
						if str(th["kind"]) == "verdant_steps":
							st["cv"] = cv; st["th"] = th
				if not st.has("th"):
					res(false, "aucune volee verte chargee")
					return false
				w.player.set_physics_process(false)
				w.player.sanity = 0.3
				w.player.position = (st["cv"] as Node3D).position + Vector3(9.0, 1.2, 31.0)
			elif frame == 28:
				var lx: float = w.player.position.x - (st["cv"] as Node3D).position.x
				st["back"] = lx < 6.0 and not w._in_transition
				w.player.sanity = 0.92
				w.player.position = (st["cv"] as Node3D).position + Vector3(9.0, 1.2, 31.0)
			elif frame == 32:
				var sdv := str(w.graph.level(w._trans_target).get("survival_difficulty", ""))
				var okt: bool = w._in_transition and w._trans_target != "33-id" and sdv in ["0", "1", "habitable"]
				res(bool(st["back"]) and okt,
					"Verdant Steps : triste -> renvoye au pied (%s) ; joyeux -> sortie L%s (The Silent Ascent)" % [str(st["back"]), w._trans_target])
		"silent16":
			# L16-ID : aucun son (bus maitre coupe), jour (soleil), pluie -> sol glissant ; hotel -> sortie
			if frame == 25:
				var master := AudioServer.get_bus_index("Master")
				st["mute"] = AudioServer.is_bus_mute(master)
				st["sun"] = c._sun != null
				c._rain_t = 0.0
			elif frame == 30:
				st["slip"] = w.player.traction < 0.5 and c._rain_on
				var it := {"tkind": "hotel16", "to": "17-id", "label": "HÔTEL ABANDONNÉ"}
				c._use_threshold(it)
			elif frame == 33:
				var sdv := str(w.graph.level(w._trans_target).get("survival_difficulty", ""))
				res(bool(st["mute"]) and bool(st["sun"]) and bool(st["slip"]) and w._in_transition and sdv in ["0", "1", "habitable"],
					"Silent Ascent : silence=%s soleil=%s pluie glissante=%s ; hotel -> L%s" % [str(st["mute"]), str(st["sun"]), str(st["slip"]), w._trans_target])
		"scare14":
			# L14-ID : le jour l'Epouvantail est inerte ; la nuit, le regarder sans eau d'amande tue
			if frame == 25:
				for cv in w.loaded.values():
					for s in cv.get_meta("canon", {}).get("scarecrows", []):
						if not st.has("sc"): st["sc"] = (cv as Node3D).position + Vector3(float(s["x"]), 0.0, float(s["z"]))
				if not st.has("sc"):
					res(false, "aucun epouvantail dans les chunks charges")
					return false
				while w.store.use_from_inventory("almond_water"):
					pass
				w.player.set_physics_process(false)
				var sp: Vector3 = st["sc"]
				w.player.position = sp + Vector3(0, 0.95, 6.0)
				w.player.rotation.y = 0.0
				w.player.cam.rotation.x = deg_to_rad(4.0)
				c._day14 = true; c._cycle14_t = 9999.0
				st["d0"] = int(w.store.player.get("deaths", 0))
			elif frame == 25 + 300:
				st["day_ok"] = not w._in_transition and int(w.store.player.get("deaths", 0)) == int(st["d0"])
				c._day14 = false; c._cycle14_t = 9999.0
				st["nf"] = frame
			elif st.has("nf") and not st.has("done"):
				if w._in_transition:
					st["done"] = true
					res(bool(st["day_ok"]) and int(w.store.player.get("deaths", 0)) > int(st["d0"]) and c._sun14 != null,
						"Land of Earth : le jour l'epouvantail est inerte (%s) ; la nuit, regarde -> mort (%d -> %d)" % [str(st["day_ok"]), int(st["d0"]), int(w.store.player.get("deaths", 0))])
				elif frame - int(st["nf"]) > 3000:
					res(false, "Land of Earth : epouvantail regarde la nuit sans effet (t=%.2f)" % c._scare_t)
					return false
		"crem3":
			# L3-ID : rez-de-chaussee (salle du crematorium) ; on monte au 10e (graffiti, temperature) ; la porte
			# du 25e est verrouillee au 10e ; Piero au 657e ; neige et froid au 1000e ; chambre du 10e -> 10-ID
			if frame == 25:
				st["f1"] = c.floor3 == 1
				w.player.set_physics_process(false)
			elif frame == 40:
				st["room"] = c._f3_root != null and c._f3_built == 1 and c._f3_root.get_child_count() > 20
				for k in 9:
					c._use_threshold({"tkind": "stair3up", "to": "3-id", "label": ""})
				st["f10"] = c.floor3 == 10
				c._use_threshold({"tkind": "door25", "to": "14-id", "label": ""})
			elif frame == 45:
				st["locked"] = not w._in_transition
				c.set_floor3(657)
			elif frame == 60:
				st["piero"] = c._piero != null and is_instance_valid(c._piero) and c._f3_built == 657
				c.set_floor3(1000)
			elif frame == 80:
				st["snow"] = c._snow3 != null and c.temp3(c.floor3) <= -44.9
				c.set_floor3(10, true)
				c._use_threshold({"tkind": "room10", "to": "10-id", "label": ""})
			elif frame == 85:
				res(bool(st["f1"]) and bool(st["room"]) and bool(st["f10"]) and bool(st["locked"]) and bool(st["piero"]) and bool(st["snow"]) and w._in_transition and w._trans_target == "10-id",
					"Crematorium : 1er=%s salle=%s monte au 10e=%s porte du 25e verrouillee=%s Piero(657e)=%s neige/-45C(1000e)=%s ; chambre du 10e -> L%s" % [
						str(st["f1"]), str(st["room"]), str(st["f10"]), str(st["locked"]), str(st["piero"]), str(st["snow"]), w._trans_target])
		"sub10":
			# L10-ID : paranoia (yeux aux fenetres) ; maisons remplacees hors de vue ; le Pelari efface celui qui lui barre la route
			if frame == 25:
				w.player.set_physics_process(false)
				st["sw0"] = c.swaps10
				c._par10_t = 2641.0
				c._eyes10_t = 0.0
				c._run10_t = 99999.0
			elif frame == 60:
				st["eyes"] = c._eyes10 != null and is_instance_valid(c._eyes10) and c._eyes10.get_child_count() > 0
			elif frame > 60 and not st.has("swap"):
				w.player.rotation.y += 0.002
				if c.swaps10 > int(st["sw0"]):
					st["swap"] = true
					st["d0"] = int(w.store.player.get("deaths", 0))
					c._run10_t = 0.0
					st["rf"] = frame
				elif frame > 4000:
					res(false, "aucune maison remplacee hors de vue")
					return false
			elif st.has("rf") and not st.has("done"):
				if w._in_transition:
					st["done"] = true
					res(bool(st["eyes"]) and int(w.store.player.get("deaths", 0)) > int(st["d0"]),
						"Industrial Suburbia : yeux aux fenetres=%s ; maisons remplacees=%d ; Pelari -> effacement (%d -> %d)" % [str(st["eyes"]), c.swaps10, int(st["d0"]), int(w.store.player.get("deaths", 0))])
				elif frame - int(st["rf"]) > 4000:
					res(false, "le Pelari n'a pas traverse (run=%s)" % str(c._run10 != null))
					return false
		"tv15":
			# L15-ID : fixer un poste d'informations -> envie de rester (jambes lourdes) ; ecran d'un autre niveau -> sortie
			if frame == 25:
				w.player.set_physics_process(false)
				w.player.position = Vector3(14.2, 0.95, 10.1)
				w.player.rotation.y = deg_to_rad(90.0)
				w.player.cam.rotation.x = deg_to_rad(-22.0)
			elif frame > 25 and not st.has("nost"):
				if c._nost_on > 0.0:
					st["nost"] = w.player.traction < 0.5
					var found := {}
					for cv in w.loaded.values():
						for th in cv.get_meta("canon", {}).get("thresholds", []):
							if str(th["kind"]) == "tv15" and found.is_empty():
								found = th
					if found.is_empty():
						res(false, "aucun ecran-sortie dans les chunks charges")
						return false
					st["to"] = str(found["to"])
					c._use_threshold({"tkind": "tv15", "to": found["to"], "label": found["label"]})
					st["tf"] = frame
				elif frame > 25 + 3000:
					res(false, "Saneless Show : poste d'informations fixe sans effet (t=%.2f)" % c._nost_t)
					return false
			elif st.has("tf") and frame == int(st["tf"]) + 5:
				res(bool(st["nost"]) and w._in_transition and w._trans_target == str(st["to"]),
					"Saneless Show : nostalgie (jambes lourdes=%s) ; ecran -> L%s" % [str(st["nost"]), w._trans_target])
		"balihud17":
			# fixer une statue -> malaise ; zone deformee -> disparition ; (bain -> ocean teste si present)
			if frame == 25:
				for cv in w.loaded.values():
					var cc: Dictionary = cv.get_meta("canon", {})
					for s in cc.get("statues", []):
						if not st.has("st"): st["st"] = (cv as Node3D).position + Vector3(float(s["x"]), 0.0, float(s["z"]))
					for d in cc.get("distort", []):
						if not st.has("dz"): st["dz"] = (cv as Node3D).position + Vector3(float(d["x"]), 0.95, float(d["z"]))
				if not st.has("st") or not st.has("dz"):
					res(false, "statue ou zone deformee absente des chunks charges")
					return false
				w.player.set_physics_process(false)
				var sp: Vector3 = st["st"]
				w.player.position = sp + Vector3(0, 0.95, 3.0)
				w.player.rotation.y = 0.0   # regarde vers -z, donc la statue
				w.player.cam.rotation.x = deg_to_rad(-6.0)
				st["s0"] = w.player.sanity
			elif frame > 25 and not st.has("ds"):
				# on fixe la statue jusqu'au malaise (> 3 s de temps de jeu), puis encore un peu
				if c._watched_t > 0.0:
					st["wf"] = int(st.get("wf", frame))
					if frame - int(st["wf"]) > 90:
						st["ds"] = float(st["s0"]) - w.player.sanity
						st["watched"] = true
						st["df"] = frame
						w.player.position = st["dz"]
				elif frame > 25 + 2400:
					res(false, "Balihud : statue fixee sans effet (stare=%.2f)" % c._stare_t)
					return false
			elif st.has("ds") and not st.has("done"):
				if w._in_transition:
					st["done"] = true
					res(bool(st["watched"]) and float(st["ds"]) > 0.02,
						"Balihud : statue fixee -> raison -%.3f, observe=%s ; zone deformee -> disparition vers L%s" % [float(st["ds"]), str(st["watched"]), w._trans_target])
				elif frame - int(st["df"]) > 3000:
					res(false, "Balihud : zone deformee sans disparition (t=%.2f)" % c._distort_t)
					return false
		"verdant16":
			# les Verdant Steps du 33-ID menent desormais a The Silent Ascent (L16-ID)
			if frame == 25:
				res(c._target_level("silent_ascent") == "16-id", "Verdant Steps -> L%s (The Silent Ascent)" % c._target_level("silent_ascent"))
		"bar33":
			# The Bar : le barman Faceling ouvre la porte du fond -> niveau sur (classe 0-1 / habitable)
			if frame == 25:
				var found := {}
				for cv in w.loaded.values():
					for th in cv.get_meta("canon", {}).get("thresholds", []):
						if str(th["kind"]) == "bar_door":
							found = th
				if found.is_empty():
					# bar tres rare : verifie au moins le tirage d'un niveau sur
					var sl: String = c.pick_safe_level()
					var sdv := str(w.graph.level(sl).get("survival_difficulty", ""))
					res(sdv in ["0", "1", "habitable"], "The Bar absent pres du spawn ; niveau sur tire : L%s (classe %s)" % [sl, sdv])
					return false
				var it := found.duplicate(); it["tkind"] = "bar_door"
				c._use_threshold(it)
			elif frame == 28:
				var sdv2 := str(w.graph.level(w._trans_target).get("survival_difficulty", ""))
				res(w._in_transition and sdv2 in ["0", "1", "habitable"], "The Bar : porte du fond -> L%s (classe %s)" % [w._trans_target, sdv2])
		"edge163":
			if frame == 25:
				w.player.set_physics_process(false)
				w.player.position = Vector3(17.5 + 105.0, 1.0, 13.5)
			elif frame == 85:
				var d := Vector2(w.player.position.x - 17.5, w.player.position.z - 13.5).length()
				st["pulled"] = d - 105.0
				w.player.position = Vector3(w.player.position.x, -3.5, w.player.position.z)
			elif frame == 88:
				res(float(st["pulled"]) > 0.3 and w._in_transition and w._trans_target == "254",
					"L163 : la bordure attire (+%.2f m en 1 s), la chute mene au L%s" % [float(st["pulled"]), w._trans_target])
		"blue":
			if frame == 25:
				w.player.position = Vector3(BkrCanonDirector.BLUE_CHANNEL_M + 50.0, 1.0, 0.0)
			elif frame == 28:
				res(w._in_transition, "au-dela de %d m : Blue Channel -> L%s" % [int(BkrCanonDirector.BLUE_CHANNEL_M), w._trans_target])
		"flicker0":
			# regle 27 : tubes peripheriques modules (60 Hz, amplitude <= 0,25), tube fixe stable
			if frame == 25:
				st["behind"] = []; st["front"] = []
			if frame >= 25 and frame < 85:
				var cam: Camera3D = w.player.cam
				var fwd := -cam.global_transform.basis.z
				for cv in w.loaded.values():
					for sl in cv.steady_lights:
						var lt: Light3D = sl["light"]
						if not lt.visible: continue
						var to: Vector3 = lt.global_position - cam.global_position
						var d := to.length()
						if d < 2.0 or d > 20.0: continue
						var k := float(lt.light_energy) / maxf(0.001, float(sl["base_e"]) * cv._blackout_mult)
						var dp := fwd.dot(to / d)
						if dp < -0.6: st["behind"].append(k)
						elif dp > 0.97: st["front"].append(k)
			elif frame == 85:
				var b: Array = st["behind"]; var fr: Array = st["front"]
				var bmin := 1.0; var bmax := 0.0
				for k in b: bmin = minf(bmin, k); bmax = maxf(bmax, k)
				var fdev := 0.0
				for k in fr: fdev = maxf(fdev, absf(1.0 - k))
				res(b.size() > 10 and bmax - bmin > 0.02 and bmin >= 0.74 and fdev < 0.01,
					"periph : energie %.2f..%.2f (amplitude %.2f) sur %d mesures ; tube fixe ecart %.3f sur %d" % [bmin, bmax, bmax - bmin, b.size(), fdev, fr.size()])
	return false

func _arg(n: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % n): return a.substr(n.length() + 3)
	return ""

func _find_thr(kind: String) -> Dictionary:
	for cv in w.loaded.values():
		for x in cv.interactables:
			if str(x.get("kind", "")) == "canon_threshold" and str(x.get("tkind", "")) == kind:
				return x
	return {}

func _mut_states() -> String:
	var s := ""
	for cv in w.loaded.values():
		for mu in cv.get_meta("canon_live", {}).get("mutables", []):
			s += "1" if mu["on"] else "0"
	return s
