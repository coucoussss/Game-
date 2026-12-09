# LevelMemory.gd — ce dont un niveau SE SOUVIENT entre deux visites. L'univers ne
# se contente pas d'etre evalue : ce qui arrive aux entites (alerte, mort,
# deplacement) est enregistre en differences, et le temps ecoule PENDANT l'absence
# fait evoluer cet etat (rattrapage). Une entite qui te traquait te traque encore
# au retour ; si tu es parti longtemps, elle s'est calmee.
class_name LevelMemory
extends RefCounted

const ALERT_HALFLIFE_MIN: float = 90.0  # l'alerte diminue de moitie en 90 min in-game
const SEARCH_ALERT: float = 0.18         # au-dessus : l'entite cherche encore activement
const SEARCH_SPEED_M_PER_MIN: float = 30.0  # marche de recherche (~0,5 m/s)

# enregistre qu'une entite a repere le joueur (etat persiste)
static func mark_alert(state: Dictionary, id: String, now_min: float, px: float, pz: float) -> void:
	var rec: Dictionary = state.get(id, {})
	rec["alert"] = 1.0
	rec["last"] = now_min
	rec["px"] = px
	rec["pz"] = pz
	rec["dead"] = rec.get("dead", false)
	state[id] = rec

static func mark_dead(state: Dictionary, id: String) -> void:
	var rec: Dictionary = state.get(id, {})
	rec["dead"] = true
	state[id] = rec

static func record(state: Dictionary, id: String) -> Dictionary:
	return state.get(id, {})

static func is_dead(state: Dictionary, id: String) -> bool:
	return state.get(id, {}).get("dead", false)

static func alert_of(state: Dictionary, id: String) -> float:
	return state.get(id, {}).get("alert", 0.0)

# rattrapage : fait avancer l'etat enregistre jusqu'a "now_min". C'est ici que le
# temps passe pendant l'absence a un effet reel (l'alerte retombe, etc.).
static func catch_up(state: Dictionary, now_min: float) -> void:
	for id in state.keys():
		var rec: Dictionary = state[id]
		if rec.get("dead", false):
			continue
		var a: float = rec.get("alert", 0.0)
		if a <= 0.0:
			continue
		var dt: float = maxf(0.0, now_min - float(rec.get("last", now_min)))
		# deplacement hors-champ : tant qu'elle reste en chasse (alerte > seuil), l'entite
		# marche vers le dernier endroit ou elle t'a repere, puis y reste a fouiller.
		if rec.has("tx") and a > SEARCH_ALERT:
			var hunt_min := minf(dt, ALERT_HALFLIFE_MIN * log(a / SEARCH_ALERT) / log(2.0))
			var p := Vector2(float(rec.get("px", 0.0)), float(rec.get("pz", 0.0)))
			var t := Vector2(float(rec["tx"]), float(rec["tz"]))
			p = p.move_toward(t, SEARCH_SPEED_M_PER_MIN * hunt_min)
			rec["px"] = p.x
			rec["pz"] = p.y
		rec["alert"] = a * pow(0.5, dt / ALERT_HALFLIFE_MIN)
		rec["last"] = now_min
		state[id] = rec
