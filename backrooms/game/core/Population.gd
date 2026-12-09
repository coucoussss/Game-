# Population.gd — la population des entites comme FONCTION DETERMINISTE DU TEMPS.
# C'est ce qui fait vivre les ~616 niveaux meme ceux ou le joueur n'a JAMAIS mis les
# pieds : a tout instant t, chaque entite de chaque region de chaque niveau a une
# existence et une position bien definies, calculees depuis la graine et t. On ne
# simule pas image par image les niveaux non observes : on EVALUE leur etat a la
# demande. Aucun stockage : l'univers entier est peuple a cout zero.
#
# Complementaire de LevelMemory (qui, elle, ne couvre que les niveaux deja visites) :
# ici c'est le peuplement de fond, partout, tout le temps.
class_name BkrPopulation
extends RefCounted

const REGION: float = 96.0           # metres : grille grossiere de peuplement
const APPEAR_SPAN: float = 80000.0   # fenetre d'arrivees (min in-game, ~1300 h)
const LIFE_MIN: float = 20000.0
const LIFE_MAX: float = 120000.0

var universe_seed: int
var level_id: String
var capacity: int = 0   # population instantanee max par region (0 = niveau sans entites)
var species_pool: Array = ["Skin-Stealer", "Hound", "Smiler", "Bacteria", "Faceling"]

func _init(u_seed: int, lvl: String, laws: Laws = null) -> void:
	universe_seed = u_seed
	level_id = lvl
	var density := laws.entity_density if laws != null else 0.0
	var danger := laws.danger if laws != null else 1
	# bestiaire canonique du niveau (wiki) quand il est connu
	if laws != null and laws.entity_roster.size() > 0:
		species_pool = laws.entity_roster.duplicate()
	# la densite canonique du wiki fixe l'abondance ; le danger la renforce legerement
	capacity = clampi(roundi(density * 5.0) + (1 if danger >= 3 else 0), 0, 7)

# reservoir d'une region sur TOUTE la duree de l'univers. Chaque entite a une fenetre
# d'existence (arrivee + duree de vie) et une derive de migration : la population se
# renouvelle avec le temps. Definition stable, independante de l'instant demande.
func _roster(rx: int, ry: int) -> Array:
	if capacity <= 0:
		return []
	var r := Seeds.chunk_rng(universe_seed, level_id, rx, ry, "population")
	var out: Array = []
	var pool := capacity * 2 + 1  # reservoir plus large que la population instantanee
	for i in pool:
		var home_x := rx * REGION + r.range_f(4.0, REGION - 4.0)
		var home_z := ry * REGION + r.range_f(4.0, REGION - 4.0)
		var ang := r.range_f(0.0, TAU)
		var mig := r.range_f(0.0, 0.015)  # vitesse de migration (m / min)
		out.append({
			"id": "%d:%d:%d" % [rx, ry, i],
			"species": str(species_pool[r.range_i(0, species_pool.size() - 1)]),
			"home": Vector2(home_x, home_z),
			"radius": r.range_f(6.0, 28.0),
			"speed": r.range_f(0.6, 3.2),     # metres / minute
			"phase": r.range_f(0.0, TAU),
			"appear": r.range_f(-LIFE_MAX, APPEAR_SPAN),  # certaines deja la a t=0
			"life": r.range_f(LIFE_MIN, LIFE_MAX),
			"drift": Vector2(cos(ang), sin(ang)) * mig,
		})
	return out

# une entite existe-t-elle a cet instant ? (arrivee <= t < arrivee + duree de vie)
func is_active(a: Dictionary, minutes: float) -> bool:
	var ap: float = a["appear"]
	return minutes >= ap and minutes < ap + float(a["life"])

# position a l'instant "minutes" : errance autour d'un foyer qui MIGRE lentement.
func state_at(a: Dictionary, minutes: float) -> Dictionary:
	var sp: float = a["speed"]
	var ph: float = a["phase"]
	var rad: float = a["radius"]
	var age := maxf(0.0, minutes - float(a["appear"]))
	var hx: float = a["home"].x + a["drift"].x * age
	var hz: float = a["home"].y + a["drift"].y * age
	var t := minutes * sp * 0.05
	var x := hx + rad * sin(t + ph)
	var z := hz + rad * cos(t * 0.8 + ph * 1.3)
	return {"id": a["id"], "species": a["species"], "x": x, "z": z}

# recensement d'une region a un instant : entites EN VIE (independant de toute visite).
func census(rx: int, ry: int, minutes: float) -> Array:
	var out: Array = []
	for a in _roster(rx, ry):
		if is_active(a, minutes):
			out.append(state_at(a, minutes))
	return out

# entites vivantes autour d'un point (toutes regions touchees) a un instant donne.
func near(center: Vector2, radius: float, minutes: float) -> Array:
	var out: Array = []
	var r0x := int(floor((center.x - radius) / REGION))
	var r1x := int(floor((center.x + radius) / REGION))
	var r0y := int(floor((center.y - radius) / REGION))
	var r1y := int(floor((center.y + radius) / REGION))
	for rx in range(r0x, r1x + 1):
		for ry in range(r0y, r1y + 1):
			for e in census(rx, ry, minutes):
				if Vector2(float(e["x"]), float(e["z"])).distance_to(center) <= radius:
					out.append(e)
	return out

# combien d'entites vivantes dans la region a cet instant.
func count_in_region(rx: int, ry: int, minutes: float) -> int:
	return census(rx, ry, minutes).size()
