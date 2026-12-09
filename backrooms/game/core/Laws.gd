# Laws.gd — lois locales et identite canonique des 616 niveaux du wiki Backrooms.
class_name Laws
extends RefCounted

static var _rich_db: Dictionary = {}
static var _loaded: bool = false

var level_id: String = "0"
var title: String = "Level 0 - \"Threshold\""
var archetype: String = "yellow_office"
var palette: String = "yellow"
var sd: int = 1
var danger: int = 1   # alias de 'sd' (0-4) pour le noyau de simulation fusionne
var gravity: float = 9.8
var time_scale: float = 1.0
var light_level: float = 0.85
var temperature: float = 23.0
var air_quality: float = 1.0
var sanity_drain: float = 0.38
var reality_thinness: float = 0.035
var fog_density: float = 0.024
var ceiling_height: float = 3.0
var cell_size: float = 4.0
var water_height: float = 0.0
var pipe_density: float = 0.0
var entity_density: float = 0.0
var supply_density: float = 0.14
var reverb: String = "carpet_rooms"
var lore: String = ""
var entity_mentions: Array = []
var phenomena: Array = []
var entity_roster: Array = []
var dna: Dictionary = {}
# grammaire spatiale du rapport Gemini (6.2 / 7) attribuee par tools/classify_levels.py
var grammar: String = "office"
var gparams: Dictionary = {}
static var _grammar_db: Dictionary = {}

func has_phenomenon(p: String) -> bool:
	return phenomena.has(p)

static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var path := "res://data/levels_rich.json"
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var j := JSON.new()
	if j.parse(f.get_as_text()) == OK and j.data is Dictionary:
		_rich_db = j.data
	f.close()
	var gp := "res://data/level_grammar.json"
	if FileAccess.file_exists(gp):
		var gf := FileAccess.open(gp, FileAccess.READ)
		if gf != null:
			var gj := JSON.new()
			if gj.parse(gf.get_as_text()) == OK and gj.data is Dictionary:
				_grammar_db = gj.data
			gf.close()

static func for_level(id: String) -> Laws:
	_ensure_loaded()
	var l := Laws.new()
	l.level_id = id
	if id == "fun":
		l.title = "Level Fun =)"
		l.archetype = "vintage_hotel"
		l.palette = "party"
		l.light_level = 1.0
		l.sanity_drain = 1.2
		l.entity_density = 0.45
		return l
	if _rich_db.has(id):
		var d: Dictionary = _rich_db[id]
		l.title = str(d.get("title", "Level " + id))
		l.archetype = str(d.get("archetype", "yellow_office"))
		l.palette = str(d.get("palette", "yellow"))
		l.sd = int(d.get("sd", 1))
		l.danger = clampi(l.sd, 0, 4)
		l.light_level = float(d.get("light_level", 0.85))
		l.temperature = float(d.get("temperature", 20.0))
		l.sanity_drain = float(d.get("sanity_drain", 0.35))
		l.reality_thinness = float(d.get("reality_thinness", 0.02))
		l.fog_density = float(d.get("fog_density", 0.024))
		l.ceiling_height = float(d.get("ceiling_height", 3.0))
		l.cell_size = float(d.get("cell_size", 4.0))
		l.water_height = float(d.get("water_height", 0.0))
		l.pipe_density = float(d.get("pipe_density", 0.0))
		l.entity_density = float(d.get("entity_density", 0.0))
		l.supply_density = float(d.get("supply_density", 0.2))
		l.reverb = str(d.get("reverb", "carpet_rooms"))
		l.lore = str(d.get("lore", ""))
		l.entity_mentions = d.get("entity_mentions", [])
		l.phenomena = d.get("phenomena", [])
		l.entity_roster = d.get("entity_roster", [])
		l.dna = d.get("dna", {})
	if _grammar_db.has(id):
		var g: Dictionary = _grammar_db[id]
		l.grammar = str(g.get("grammar", "office"))
		l.gparams = g
		l.archetype = str(g.get("archetype", l.archetype))
		if g.has("palette") and (str(g["palette"]) != l.palette or str(l.dna.get("surf_pair", l.palette)) != l.palette):
			l.palette = str(g["palette"])
			l.dna = l.dna.duplicate()
			l.dna["surf_pair"] = l.palette
		for k in ["ceiling_height", "water_height", "light_level", "pipe_density", "temperature"]:
			if g.has(k):
				l.set(k, float(g[k]))
	return l

func to_dict() -> Dictionary:
	return {
		"level_id": level_id, "title": title, "archetype": archetype,
		"gravity": gravity, "time_scale": time_scale, "light_level": light_level,
		"temperature": temperature, "air_quality": air_quality,
		"sanity_drain": sanity_drain, "reality_thinness": reality_thinness,
		"fog_density": fog_density, "ceiling_height": ceiling_height,
		"cell_size": cell_size, "water_height": water_height,
		"pipe_density": pipe_density, "entity_density": entity_density,
		"supply_density": supply_density, "reverb": reverb, "palette": palette,
	}
