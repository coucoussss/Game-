# Agents.gd — simulation canonique d'entites autonomes Backrooms.
# Comportements fideles au wiki et vitesses de traque reequilibrees (lentes, lourdes, letales) :
# - Smiler : attire par la lumiere (eteindre la torche le fait perdre la trace)
# - Hound : intimide/fige si le joueur maintient un contact visuel direct
# - Faceling : passif/errant tant qu'on ne le provoque pas
# - Bacteria / Skin-Stealer / Wretch / Clump / Duller : traque acoustique, contournement et capture letale
class_name BkrAgents
extends RefCounted

var agents: Array = []
var caught_agent: Dictionary = {}
var _rng: Rng
var _density: float = 0.0
var _roster: Array = ["Skin-Stealer", "Hound", "Smiler", "Bacteria"]
var population: BkrPopulation   # peuplement hors-champ (fonction du temps) du niveau

const SPAWN_MIN_DIST: float = 18.0  # jamais d'apparition sous les yeux du joueur
const SPAWN_MAX_DIST: float = 70.0

func _init(universe_seed: int, level_id: String, laws: Laws) -> void:
	_rng = Rng.new(Seeds.level_seed(universe_seed, level_id) ^ 0xE47171E5)
	_density = laws.entity_density
	if laws.entity_roster.size() > 0:
		_roster = laws.entity_roster.duplicate()
	elif laws.entity_mentions.size() > 0:
		_roster = ["Skin-Stealer", "Hound", "Smiler", "Bacteria"]
	population = BkrPopulation.new(universe_seed, level_id, laws)

# id entier stable d'une entite de la population (meme entite => meme id)
static func pop_int_id(pop_id: String) -> int:
	return pop_id.hash() & 0xFFFFFF

func _has_id(id: int) -> bool:
	for a in agents:
		if int(a["id"]) == id:
			return true
	return false

# Fait apparaitre autour du joueur les entites que la POPULATION place la, a cet
# instant. Ce que tu croises est donc le resultat de ce qui a evolue hors-champ
# (arrivees, departs, migrations) : pas un tirage au hasard. Sans horloge fournie
# (minutes < 0), repli sur l'ancien tirage aleatoire.
func ensure_near(player_xz: Vector2, max_agents: int = 3, minutes: float = -1.0) -> void:
	if _density <= 0.01 or _roster.is_empty():
		agents.clear()
		return
	for i in range(agents.size() - 1, -1, -1):
		if (agents[i]["pos"] as Vector2).distance_to(player_xz) > 85.0:
			agents.remove_at(i)

	if minutes >= 0.0 and population != null and population.capacity > 0:
		var cands := population.near(player_xz, SPAWN_MAX_DIST, minutes)
		cands.sort_custom(func(a, b): return Vector2(float(a["x"]), float(a["z"])).distance_to(player_xz) < Vector2(float(b["x"]), float(b["z"])).distance_to(player_xz))
		for e in cands:
			if agents.size() >= max_agents:
				break
			var epos := Vector2(float(e["x"]), float(e["z"]))
			if epos.distance_to(player_xz) < SPAWN_MIN_DIST:
				continue
			var iid := pop_int_id(str(e["id"]))
			if _has_id(iid):
				continue
			var ang0 := _rng.range_f(0.0, TAU)
			agents.append({
				"id": iid,
				"pop_id": str(e["id"]),
				"name": str(e["species"]),
				"species": str(e["species"]),
				"pos": epos,
				"dir": Vector2(cos(ang0), sin(ang0)),
				"state": "patrol",
				"speed": 0.78,
				"alert": 0.0,
				"target": epos,
				"phase": _rng.range_f(0.0, TAU),
			})
		return

	if agents.size() < max_agents and _rng.next_float() < _density * 0.42:
		var ang := _rng.range_f(0.0, TAU)
		var dist := _rng.range_f(24.0, 52.0)
		var spawn_pos := player_xz + Vector2(cos(ang), sin(ang)) * dist
		var species := str(_roster[_rng.range_i(0, _roster.size() - 1)])
		agents.append({
			"id": _rng.next_u64() & 0xFFFFFF,
			"name": species,
			"species": species,
			"pos": spawn_pos,
			"dir": Vector2(cos(ang + PI), sin(ang + PI)),
			"state": "patrol",
			"speed": 0.78,
			"alert": 0.0,
			"target": spawn_pos,
			"phase": _rng.range_f(0.0, TAU),
		})

func step(dt: float, player_xz: Vector2, player_fwd_xz: Vector2, player_noise: float, flashlight_on: bool, blackout: bool = false) -> float:
	var max_threat := 0.0
	caught_agent = {}
	for a in agents:
		var pos: Vector2 = a["pos"]
		var species: String = str(a["species"])
		var to_p := player_xz - pos
		var dist := to_p.length()
		var dir_from_player := (-to_p / maxf(dist, 0.01))
		var player_looking := player_fwd_xz.dot(dir_from_player) > 0.85 and dist < 24.0

		if species == "Faceling":
			# Passif : deambule lentement dans les couloirs
			a["state"] = "patrol"
			a["speed"] = 0.82
			if pos.distance_to(a["target"]) < 2.2:
				var ang := _rng.range_f(0.0, TAU)
				a["target"] = pos + Vector2(cos(ang), sin(ang)) * 20.0
		else:
			var hear_range := 10.0 + player_noise * 20.0 + (12.0 if blackout else 0.0)
			if species == "Smiler":
				hear_range = (26.0 if flashlight_on else 4.2) + player_noise * 8.0
			elif flashlight_on:
				hear_range += 6.5

			# VUE : ligne de vue reelle fournie par la navigation (les murs bloquent le regard)
			var sees: bool = a.get("sees", false)
			if species == "Smiler" and not flashlight_on and dist > 5.0:
				sees = false
			if sees:
				a["alert"] = clampf(float(a["alert"]) + dt * 0.95, 0.0, 1.0)
				a["target"] = player_xz
				a["last_seen"] = player_xz
			elif dist < hear_range:
				var gain := 0.65 if blackout else 0.42
				if species == "Smiler" and not flashlight_on:
					gain = -0.55
				a["alert"] = clampf(float(a["alert"]) + dt * gain, 0.0, 1.0)
				if float(a["alert"]) > 0.15:
					a["target"] = player_xz
			else:
				# en chasse, elle s'acharne : l'alerte retombe lentement et elle fouille
				# le dernier endroit ou elle t'a vu
				var decay := 0.55 if (species == "Smiler" and not flashlight_on) else (0.06 if float(a["alert"]) > 0.62 else 0.18)
				a["alert"] = clampf(float(a["alert"]) - dt * decay, 0.0, 1.0)

			# Canon Hound : fige/recule tant qu'on le fixe droit dans les yeux a distance moyenne
			if species == "Hound" and player_looking and dist > 3.2:
				a["state"] = "hesitate"
				a["speed"] = 0.16
			elif float(a["alert"]) > 0.62:
				a["state"] = "stalk"
				if species in ["Hound", "Bacteria"]:
					a["speed"] = 2.72
				elif species in ["Clump", "Wretch"]:
					a["speed"] = 2.15
				else:
					a["speed"] = 2.48
			elif float(a["alert"]) > 0.18:
				a["state"] = "investigate"
				a["speed"] = 1.32
			else:
				a["state"] = "patrol"
				a["speed"] = 0.78
				if pos.distance_to(a["target"]) < 2.0:
					var ang2 := _rng.range_f(0.0, TAU)
					a["target"] = pos + Vector2(cos(ang2), sin(ang2)) * 18.0

		# point de passage calcule par la navigation (contourne murs/piliers, passe les portes)
		var goal: Vector2 = a.get("wp", a["target"])
		var goal_dir := goal - pos
		if goal_dir.length() > 0.20:
			var nd := goal_dir.normalized()
			a["dir"] = (a["dir"] as Vector2).lerp(nd, clampf(dt * 3.2, 0.0, 1.0)).normalized()
			if dist > 0.52 or species == "Faceling":
				a["pos"] = pos + (a["dir"] as Vector2) * float(a["speed"]) * dt

		if species != "Faceling":
			if dist < 26.0:
				max_threat = maxf(max_threat, clampf(1.0 - dist / 26.0, 0.0, 1.0))
			# Contact letal : l'entite hostile rattrape physiquement le joueur !
			if dist < 1.28 and (float(a["alert"]) > 0.35 or dist < 0.88) and caught_agent.is_empty():
				caught_agent = a
	return max_threat
