# Items.gd — catalogue des ressources du canon Backrooms (confirmees par le wiki
# crawle : almond water, firesalt, liquid silence, liquid pain, royal rations,
# lifeblood). Chaque ressource a un effet sur le corps ; leur presence depend du
# TYPE de niveau et de son danger (firesalt la ou les entites rodent, etc.).
class_name Items
extends RefCounted

# type -> { nom, marqueur, consommable, effets {thirst,hunger,fatigue,sanity} }
const CATALOG := {
	"almond_water":  {"nom": "Eau d'amande",    "marqueur": "bouteille", "consommable": true,  "fx": {"thirst": -0.40, "sanity": 0.15}},
	"royal_rations": {"nom": "Rations royales",  "marqueur": "boite",     "consommable": true,  "fx": {"hunger": -0.45, "thirst": -0.10}},
	"liquid_silence":{"nom": "Silence liquide",  "marqueur": "bouteille", "consommable": true,  "fx": {"sanity": 0.35}},
	"liquid_pain":   {"nom": "Douleur liquide",  "marqueur": "bouteille", "consommable": true,  "fx": {"fatigue": -0.50, "sanity": -0.12}},
	"lifeblood":     {"nom": "Sang de vie",      "marqueur": "bouteille", "consommable": true,  "fx": {"sanity": 0.50, "fatigue": -0.20}},
	"firesalt":      {"nom": "Sel de feu",       "marqueur": "sel",       "consommable": false, "fx": {}},
	"battery":       {"nom": "Pile",             "marqueur": "boite",     "consommable": false, "fx": {}},
	"note":          {"nom": "Note",             "marqueur": "note",      "consommable": false, "fx": {}},
	# objets rares / spatiaux du rapport (4.3) : zones a haut risque (L3, au-dela de l'EXIT du L21)
	"level_key":     {"nom": "Clé de niveau",    "marqueur": "boite",     "consommable": false, "fx": {}},
	"bottled_lightning": {"nom": "Éclair en bouteille", "marqueur": "bouteille", "consommable": false, "fx": {}},
	"ariadne_string":{"nom": "Fil d'Ariane",     "marqueur": "boite",     "consommable": false, "fx": {}},
	"deuclidator":   {"nom": "Déuclidateur",     "marqueur": "boite",     "consommable": false, "fx": {}},
}

# priorite de consommation (touche U) : on utilise d'abord la plus utile/courante
const USE_ORDER := ["almond_water", "royal_rations", "liquid_silence", "lifeblood", "liquid_pain"]

static func has(type: String) -> bool:
	return CATALOG.has(type)

static func display_name(type: String) -> String:
	return CATALOG.get(type, {}).get("nom", type)

static func marker_shape(type: String) -> String:
	return CATALOG.get(type, {}).get("marqueur", "note")

static func is_consumable(type: String) -> bool:
	return CATALOG.get(type, {}).get("consommable", false)

static func effects_of(type: String) -> Dictionary:
	return CATALOG.get(type, {}).get("fx", {})

# poids d'apparition d'une ressource selon le type de niveau (grammaire) et le
# danger. C'est ce qui rend le butin fidele : le sel de feu abonde la ou ca mord.
static func _weights(grammar: String, danger: int) -> Dictionary:
	var w := {
		"almond_water": 50, "royal_rations": 12, "liquid_silence": 8,
		"firesalt": 8, "liquid_pain": 4, "lifeblood": 1, "battery": 10, "note": 10,
	}
	match grammar:
		"dark":
			w["firesalt"] += 18; w["liquid_silence"] += 8; w["liquid_pain"] += 6
		"water":
			w["liquid_silence"] += 12; w["almond_water"] += 6
		"outdoor":
			w["royal_rations"] += 12; w["almond_water"] += 6
		"concrete":
			w["battery"] += 8; w["firesalt"] += 4
	if danger >= 3:
		w["liquid_pain"] += 8; w["firesalt"] += 10; w["lifeblood"] += 2
	elif danger <= 0:
		w["almond_water"] += 12
	return w

# tire un type de ressource de maniere deterministe (via le Rng fourni)
static func pick_kind(rng: Rng, grammar: String, danger: int) -> String:
	var w := _weights(grammar, danger)
	var total := 0
	for k in w: total += int(w[k])
	var roll := rng.range_i(0, total - 1)
	var acc := 0
	for k in w:
		acc += int(w[k])
		if roll < acc:
			return k
	return "almond_water"
