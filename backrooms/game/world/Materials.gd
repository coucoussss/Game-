# Materials.gd — materiaux PBR 1K sans repetition parametres par l'ADN unique
# de chacun des 616 niveaux du Wiki Backrooms (BackroomsPBR.gdshader).
class_name BkrMaterials
extends RefCounted

static var _tex_cache: Dictionary = {}
static var _pbr_shader: Shader

var carpet: Material
var wallpaper: Material
var pillar: Material
var baseboard: Material
var door_mat: Material
var exit_door_mat: Material
var ceiling: Material
var fixture_frame: StandardMaterial3D
var panel_on: StandardMaterial3D
var panel_flicker: StandardMaterial3D
var panel_dead: StandardMaterial3D
var pipe_mat: Material
var crate_mat: StandardMaterial3D
var almond_mat: StandardMaterial3D
var damp: StandardMaterial3D
var outlet: StandardMaterial3D
var water_mat: ShaderMaterial
# Poolrooms : carrelages par zone (Deep End bleu nuit, mosaique bleue rare, bandeaux sombres)
var pool_dark: Material
var pool_blue: Material
var pool_band: Material
var skylight: StandardMaterial3D
var _pool_kinds: Dictionary = {}
var _pool_seed: float = 0.0
var _pool_H: float = 3.0
var _pool_wl: float = 0.0
var floor_uv_scale: float = 0.52
var wall_uv_scale: float = 0.42
var ceil_uv_scale: float = 0.42
var surface_kind: String = "carpet"

static func load_tex(rel_path: String) -> Texture2D:
	if _tex_cache.has(rel_path):
		return _tex_cache[rel_path]
	var abs_p := ("res://" + rel_path)
	if FileAccess.file_exists(abs_p):
		var img := Image.load_from_file(abs_p)
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			var t := ImageTexture.create_from_image(img)
			_tex_cache[rel_path] = t
			return t
	if ResourceLoader.exists("res://" + rel_path):
		var r := load("res://" + rel_path) as Texture2D
		_tex_cache[rel_path] = r
		return r
	return null

# Photoscans REELS CC0 (ambientCG, 4K 4096x4096) : assets/textures/real/<set>_{albedo,normal,orm}.jpg
# [mode de pavage (-1 = garder), repetitions par metre (taille physique reelle), dalles/les par texture]
const REAL := {
	"carpet_yellow": [0, 0.80, 1.0],          # Carpet011 4K, moquette rase ~1,25 m par texture
	"ceiling_acoustic": [3, 1.0 / 3.66, 6.0],  # OfficeCeiling001 4K : 6x6 dalles de 61 cm (2 pieds)
	"wallpaper_yellow": [2, 1.0 / 1.59, 3.0],  # Wallpaper001A 4K : 3 les physiques exacts de 53 cm (1,59 m)
	"pool_tiles": [3, 0.66, 12.0],            # Tiles133A 4K : carreaux de 12,5 cm
	"brick_industrial": [3, 0.50, 8.0],       # Bricks105 4K
	"concrete_industrial": [0, 0.40, 1.0],    # Concrete047A 4K
	"plaster_aged": [0, 0.45, 1.0],           # PaintedPlaster015 4K
	"wood_planks": [-1, 0.50, 1.0],           # WoodFloor043 4K
	"metal_rust": [0, 0.50, 1.0],             # Metal041B 4K
	"rock_cavern": [0, 0.30, 1.0],            # Rock058 4K
	"urban_asphalt": [0, 0.35, 1.0],          # Asphalt033 4K
	"office_carpet": [0, 0.80, 1.0],          # Carpet012 4K
	"hotel_carpet": [3, 0.50, 1.0],           # Carpet005 4K (motif : pas de distorsion)
	# Poolrooms (CC0, voir recherche/poolrooms_assets.md) : mode 4 = carrelage clinique
	"pool_white": [4, 1.0, 8.0],              # ambientCG Tiles107 : 8 carreaux de 12,5 cm par metre
	"pool_dark": [4, 1.0 / 1.2, 12.0],        # ambientCG Tiles135A : carreaux de 10 cm bleu nuit
	"pool_blue": [4, 1.0 / 0.6, 12.0],        # ambientCG Tiles132A : mosaique de 5 cm
	"pool_band": [4, 1.0 / 0.8, 16.0],        # Amini Allight small-tile : mosaique sombre de 5 cm
	# rapport 2 (3.2), ambientCG et Poly Haven, CC0
	"pool_black": [4, 1.0, 8.0],              # Tiles108 : carreaux noirs de 12,5 cm (Deep End, damier)
	"pool_hex": [4, 1.0 / 0.6, 10.0],         # Tiles072 : hexagones noirs
	"pool_green": [4, 1.0 / 0.6, 8.0],        # Tiles032 : metro vert 7,5 x 15 cm (lueur verte)
	"pool_stained": [3, 1.0 / 1.2, 6.0],      # Tiles141 : carreaux beiges taches de 20 cm (37.9)
	"pool_subway": [4, 1.0 / 1.25, 10.0],     # Tiles036 : carreaux blancs de vestiaire
	"pool_mosaic": [4, 1.0 / 0.6, 12.0],      # Tiles020 : mosaique cyan de 5 cm (fonds, Red Pools teintees)
	"pool_inox": [0, 1.0, 1.0],               # Metal032 : inox des echelles et mains courantes
	"pool_grate": [0, 0.8, 1.0],              # Fence008B : tole de machinerie
	"pool_concrete": [0, 0.9, 1.0],           # Concrete034 : beton clair des locaux techniques
	"pool_wood_dark": [0, 0.8, 1.0],          # Wood051 : boiseries de l'hotel inonde
	"pool_rust": [0, 0.7, 1.0],               # Poly Haven rusty_metal_sheet : machinerie corrodee
	"pool_sauna": [0, 1.0 / 1.5, 1.0],        # Poly Haven wood_floor_worn : lambris du sauna
	"pool_checker": [0, 1.0 / 2.0, 1.0],      # Poly Haven checkered_pavement_tiles
}

static func _make_surface_mat(set_name: String, tint: Color, nrm_scale: float, mode: int, wall_flag: bool, seed_val: float, wear_val: float, wet_val: float, ceil_h: float) -> Material:
	if _pbr_shader == null:
		_pbr_shader = load("res://world/BackroomsPBR.gdshader") as Shader
	var real_alb := load_tex("assets/textures/real/%s_albedo.jpg" % set_name) if REAL.has(set_name) else null
	var alb: Texture2D
	var nrm: Texture2D
	var orm: Texture2D
	var uv_real := 0.0
	var tiles := 6.0
	if real_alb != null:
		alb = real_alb
		nrm = load_tex("assets/textures/real/%s_normal.jpg" % set_name)
		orm = load_tex("assets/textures/real/%s_orm.jpg" % set_name)
		var cfg: Array = REAL[set_name]
		if int(cfg[0]) >= 0:
			mode = int(cfg[0])
		uv_real = float(cfg[1])
		tiles = float(cfg[2])
	else:
		alb = load_tex("assets/textures/%s_albedo.png" % set_name)
		nrm = load_tex("assets/textures/%s_normal.png" % set_name)
		orm = load_tex("assets/textures/%s_orm.png" % set_name)
	if _pbr_shader != null and alb != null and nrm != null and orm != null:
		var sm := ShaderMaterial.new()
		sm.shader = _pbr_shader
		sm.set_shader_parameter("albedo_tex", alb)
		sm.set_shader_parameter("normal_tex", nrm)
		sm.set_shader_parameter("orm_tex", orm)
		sm.set_shader_parameter("tint_color", tint)
		sm.set_shader_parameter("normal_strength", nrm_scale)
		sm.set_shader_parameter("tiling_mode", mode)
		sm.set_shader_parameter("is_wall", 1.0 if wall_flag else 0.0)
		sm.set_shader_parameter("level_seed", seed_val)
		sm.set_shader_parameter("wear_amount", wear_val)
		sm.set_shader_parameter("wetness_boost", wet_val)
		sm.set_shader_parameter("ceiling_height", ceil_h)
		sm.set_shader_parameter("tile_count", tiles)
		if uv_real > 0.0:
			sm.set_meta("uv_scale", uv_real)
		return sm
	var s := StandardMaterial3D.new()
	s.albedo_color = tint
	if alb != null: s.albedo_texture = alb
	return s

static func for_palette(palette: String) -> BkrMaterials:
	var l := Laws.new()
	l.palette = palette
	return for_laws(l)

static func for_laws(laws: Laws) -> BkrMaterials:
	var m := BkrMaterials.new()
	var dna: Dictionary = laws.dna
	var surf_pair: String = str(dna.get("surf_pair", laws.palette))
	var wt_arr: Array = dna.get("wall_tint", [1.0, 1.0, 1.0])
	var ft_arr: Array = dna.get("floor_tint", [1.0, 1.0, 1.0])
	var w_tint := Color(float(wt_arr[0]), float(wt_arr[1]), float(wt_arr[2]))
	var f_tint := Color(float(ft_arr[0]), float(ft_arr[1]), float(ft_arr[2]))
	var p_seed: float = float(dna.get("pattern_seed", 0.0))
	var wear: float = float(dna.get("wear", 0.30))
	var wet: float = float(dna.get("wetness", 0.25))
	var uv_mod: float = float(dna.get("uv_scale_mod", 1.0))
	var H: float = laws.ceiling_height
	if laws.level_id == "188":
		# canon : beton peint d'un blanc austere (l'ADN tire au hasard donnait un brun-rouge)
		w_tint = Color(0.98, 0.98, 0.99)
		f_tint = Color(0.92, 0.92, 0.93)
		wear = minf(wear, 0.18)

	m.floor_uv_scale = 0.52 * uv_mod
	m.wall_uv_scale = 0.42 * uv_mod
	m.ceil_uv_scale = 0.42

	var light_col := Color(1.0, 0.97, 0.80)   # tubes fluo blanc chaud vieillis (diffuseur jauni)
	var light_e := 5.6

	match surf_pair:
		"concrete":
			m.carpet = _make_surface_mat("concrete_industrial", Color(0.88, 0.90, 0.92) * f_tint, 1.3, 0, false, p_seed, wear, maxf(wet, 0.55), H)
			m.wallpaper = _make_surface_mat("concrete_industrial", Color(1.02, 1.03, 1.05) * w_tint, 1.2, 0, true, p_seed + 7.1, wear, wet, H)
			m.ceiling = _make_surface_mat("concrete_industrial", Color(0.76, 0.78, 0.80), 1.0, 0, false, p_seed + 3.3, wear, 0.0, H)
			m.baseboard = _plain_pbr(Color(0.20, 0.18, 0.08), 0.55, 0.1)
			m.surface_kind = "concrete"
			light_col = Color(0.92, 0.96, 1.0)
		"utility":
			m.carpet = _make_surface_mat("concrete_industrial", Color(0.65, 0.60, 0.55) * f_tint, 1.35, 0, false, p_seed, wear, maxf(wet, 0.65), H)
			m.wallpaper = _make_surface_mat("plaster_aged", Color(0.68, 0.62, 0.54) * w_tint, 1.35, 0, true, p_seed + 5.2, maxf(wear, 0.55), wet, H)
			m.ceiling = _make_surface_mat("metal_rust", Color(0.75, 0.70, 0.65), 1.2, 0, false, p_seed, wear, 0.0, H)
			m.baseboard = _make_surface_mat("metal_rust", Color(0.6, 0.5, 0.45), 1.1, 0, true, p_seed, wear, 0.0, H)
			m.surface_kind = "concrete"
			light_col = Color(1.0, 0.78, 0.46); light_e = 2.8
		"brick":
			m.carpet = _make_surface_mat("concrete_industrial", Color(0.62, 0.60, 0.58) * f_tint, 1.35, 0, false, p_seed, wear, maxf(wet, 0.60), H)
			m.wallpaper = _make_surface_mat("brick_industrial", w_tint, 1.50, 2, true, p_seed, wear, wet, H)
			m.ceiling = _make_surface_mat("concrete_industrial", Color(0.55, 0.54, 0.52), 1.1, 0, false, p_seed, wear, 0.0, H)
			m.baseboard = _make_surface_mat("metal_rust", Color(0.55, 0.55, 0.58), 1.0, 0, true, p_seed, wear, 0.0, H)
			m.surface_kind = "concrete"
			m.wall_uv_scale = 0.52 * uv_mod
			light_col = Color(0.90, 0.98, 0.86)
		"crematorium":
			# L3-ID : murs blancs, sol de carrelage blanc, plafond acoustique, neons de couloir froids
			m.carpet = _make_surface_mat("pool_tiles", Color(0.97, 0.97, 0.96) * f_tint, 1.0, 1, false, p_seed, 0.04, 0.05, H)
			m.wallpaper = _plain_pbr(Color(0.9, 0.9, 0.88) * w_tint, 0.62, 0.0)
			m.ceiling = _make_surface_mat("ceiling_acoustic", Color(1.04, 1.04, 1.06), 1.1, 1, false, p_seed, 0.05, 0.0, H)
			m.baseboard = _plain_pbr(Color(0.86, 0.86, 0.85), 0.4, 0.0)
			m.surface_kind = "concrete"
			m.floor_uv_scale = 0.6
			light_col = Color(0.95, 0.98, 1.0)
		"office_clean", "sterile_lab":
			m.carpet = _make_surface_mat("office_carpet", f_tint, 1.15, 1, false, p_seed, wear * 0.5, wet * 0.3, H)
			m.wallpaper = _make_surface_mat("plaster_aged", Color(0.94, 0.95, 0.97) * w_tint, 0.95, 0, true, p_seed, wear * 0.4, wet * 0.2, H)
			m.ceiling = _make_surface_mat("ceiling_acoustic", Color(1.03, 1.03, 1.05), 1.1, 1, false, p_seed, wear * 0.4, 0.0, H)
			m.baseboard = _plain_pbr(Color(0.16, 0.18, 0.21), 0.48, 0.05)
			m.surface_kind = "carpet"
			light_col = Color(0.96, 0.98, 1.0)
		"remodeled":
			m.carpet = _make_surface_mat("carpet_yellow", Color(1.15, 0.30, 0.32) * f_tint, 1.2, 0, false, p_seed, wear, 0.1, H)
			m.wallpaper = _make_surface_mat("plaster_aged", Color(0.95, 0.95, 0.96) * w_tint, 1.0, 0, true, p_seed, wear, 0.1, H)
			m.ceiling = _make_surface_mat("ceiling_acoustic", Color.WHITE, 1.1, 1, false, p_seed, wear, 0.0, H)
			m.baseboard = _plain_pbr(Color(0.32, 0.10, 0.10), 0.45, 0.0)
			m.surface_kind = "carpet"
		"hotel", "party":
			m.carpet = _make_surface_mat("hotel_carpet", f_tint, 1.25, 0, false, p_seed, wear, 0.08, H)
			m.wallpaper = _make_surface_mat("hotel_wall", w_tint, 1.15, 2, true, p_seed, wear, 0.12, H)
			m.ceiling = _make_surface_mat("plaster_aged", Color(0.86, 0.80, 0.70), 0.9, 0, false, p_seed, wear * 0.5, 0.0, H)
			m.baseboard = _make_surface_mat("wood_planks", Color(0.55, 0.35, 0.26), 1.1, 2, true, p_seed, 0.15, 0.0, H)
			m.surface_kind = "carpet"
			light_col = Color(1.0, 0.82, 0.52)
		"timber":
			m.carpet = _make_surface_mat("wood_planks", f_tint, 1.3, 2, false, p_seed, wear, wet * 0.4, H)
			m.wallpaper = _make_surface_mat("wood_planks", w_tint, 1.3, 2, true, p_seed + 4.4, wear, wet * 0.3, H)
			m.ceiling = _make_surface_mat("wood_planks", Color(0.7, 0.65, 0.6), 1.2, 2, false, p_seed, wear, 0.0, H)
			m.baseboard = _plain_pbr(Color(0.18, 0.11, 0.06), 0.5, 0.0)
			m.surface_kind = "carpet"
			light_col = Color(1.0, 0.80, 0.50)
		"overgrown":
			m.carpet = _make_surface_mat("carpet_yellow", Color(0.45, 0.72, 0.42) * f_tint, 1.4, 0, false, p_seed, 0.6, 0.45, H)
			m.wallpaper = _make_surface_mat("rock_cavern", Color(0.65, 0.78, 0.62) * w_tint, 1.4, 0, true, p_seed, 0.65, 0.45, H)
			m.ceiling = _make_surface_mat("rock_cavern", Color(0.5, 0.6, 0.5), 1.3, 0, false, p_seed, 0.5, 0.0, H)
			m.baseboard = m.wallpaper
			m.surface_kind = "carpet"
			light_col = Color(0.88, 0.98, 0.82)
		"dark_metal":
			m.carpet = _make_surface_mat("metal_rust", Color(0.48, 0.49, 0.53) * f_tint, 1.35, 0, false, p_seed, wear, maxf(wet, 0.5), H)
			m.wallpaper = _make_surface_mat("metal_rust", Color(0.58, 0.59, 0.63) * w_tint, 1.35, 0, true, p_seed + 2.9, wear, wet, H)
			m.ceiling = _make_surface_mat("metal_rust", Color(0.40, 0.41, 0.44), 1.2, 0, false, p_seed, wear, 0.0, H)
			m.baseboard = _plain_pbr(Color(0.08, 0.08, 0.09), 0.6, 0.6)
			m.surface_kind = "metal"
		"pool_tile":
			# rapport Poolrooms (regles 3, 4, 12) : carreaux de 12,5 cm, blanc #EAECEB (jamais #FFFFFF),
			# murs R 0,22, plages R 0,48, plafond R 0,30 ; aucune salissure (wear 0)
			# rapport 2 (3.1) : blanc casse legerement froid #E6ECEF-#F2F6F7 (jamais 1,0, qui ecrete le
			# bloom), ceramique R 0,08-0,18, joints mats (shader)
			var wl := laws.water_height
			var white := Color(0.922, 0.941, 0.949)
			m._pool_seed = p_seed; m._pool_H = H; m._pool_wl = wl
			m.carpet = _pool_mat("pool_white", white, 0.18, wl, 1.0, false, p_seed, H)
			m.wallpaper = _pool_mat("pool_white", white, 0.10, wl, 1.0, true, p_seed, H)
			# plafond R 0,30 comme le dit le rapport (0,16 en faisait un miroir : canard et bouee
			# s'y refletaient a l'envers par le SSR, capture m27)
			m.ceiling = _pool_mat("pool_white", Color(0.93, 0.945, 0.952), 0.30, wl, 1.0, false, p_seed, H)
			m.baseboard = _pool_mat("pool_white", Color(0.94, 0.955, 0.96), 0.12, wl, 1.0, true, p_seed, H)
			m.pool_dark = _pool_mat("pool_dark", Color(1, 1, 1), 0.14, wl, 0.6, true, p_seed, H)
			m.pool_blue = _pool_mat("pool_blue", Color(0.85, 0.95, 1.0), 0.16, wl, 1.0, true, p_seed, H)
			m.pool_band = _pool_mat("pool_band", Color(1, 1, 1), 0.16, wl, 0.8, true, p_seed, H)
			m.surface_kind = "water_tile"
			# eau : turquoise #38B6C4 vers 1-2 m, bleu-vert profond #0B3B49 au-dela de 4 m
			m.water_mat = _make_water_mat(Color(0.22, 0.71, 0.77), Color(0.043, 0.231, 0.286), 1.4)
			# clapotis permanent (regle 13) : 10 mm crete-a-crete, 0,15-0,35 m/s, sans ecume. Vitesse de
			# phase des normales = 1,9 x wave_speed / (4,2 x wave_scale) : 0,4 donnait 0,11 m/s (eau
			# figee) ; 0,65 donne 0,18 m/s pour l'onde principale
			m.water_mat.set_shader_parameter("wave_amp", 0.005)
			m.water_mat.set_shader_parameter("wave_speed", 0.65)
			# eau de bassin calme : les lignes de nage du fond ondulent a peine (0,35 les tordait en gribouillis)
			m.water_mat.set_shader_parameter("refr_strength", 0.12)
			m.water_mat.set_shader_parameter("refr_depth", 1.0)
			m.water_mat.set_shader_parameter("emit_refr", 1.0)
			m.water_mat.set_shader_parameter("caust_web", 1.0)
			# lumiere du jour neutre 5 400-6 200 K (puits zenithaux), jamais de neon
			light_col = Color(0.97, 0.985, 1.0); light_e = 4.2
		"aquatic", "arctic":
			m.carpet = _make_surface_mat("concrete_industrial", Color(0.65, 0.78, 0.86) * f_tint, 1.3, 0, false, p_seed, wear, 0.85, H)
			m.wallpaper = _make_surface_mat("plaster_aged", Color(0.72, 0.84, 0.92) * w_tint, 1.25, 0, true, p_seed, wear, 0.6, H)
			m.ceiling = _make_surface_mat("rock_cavern", Color(0.70, 0.82, 0.90), 1.3, 0, false, p_seed, wear, 0.0, H)
			m.baseboard = _plain_pbr(Color(0.14, 0.20, 0.24), 0.35, 0.1)
			m.surface_kind = "water_tile"
			m.water_mat = _make_water_mat(Color(0.14, 0.36, 0.46), Color(0.02, 0.08, 0.15), 2.4)
			light_col = Color(0.72, 0.90, 1.0)
		"cavern":
			m.carpet = _make_surface_mat("rock_cavern", Color(0.85, 0.84, 0.82) * f_tint, 1.5, 0, false, p_seed, wear, 0.65, H)
			m.wallpaper = _make_surface_mat("rock_cavern", w_tint, 1.6, 0, true, p_seed + 6.1, wear, 0.4, H)
			m.ceiling = _make_surface_mat("rock_cavern", Color(0.75, 0.75, 0.78), 1.5, 0, false, p_seed, wear, 0.0, H)
			m.baseboard = m.wallpaper
			m.surface_kind = "concrete"
			light_col = Color(0.76, 0.88, 0.96)
		"urban":
			m.carpet = _make_surface_mat("urban_asphalt", f_tint, 1.4, 0, false, p_seed, wear, maxf(wet, 0.65), H)
			m.wallpaper = _make_surface_mat("brick_industrial", Color(0.82, 0.80, 0.82) * w_tint, 1.4, 2, true, p_seed, wear, wet, H)
			m.ceiling = _plain_pbr(Color(0.06, 0.07, 0.10), 1.0, 0.0)
			m.baseboard = _make_surface_mat("concrete_industrial", Color(0.9, 0.9, 0.9), 1.1, 0, true, p_seed, wear, 0.0, H)
			m.surface_kind = "concrete"
			light_col = Color(1.0, 0.72, 0.36)
		_:
			# Level 0 "Threshold" & variantes de bureaux jaunes (chaque niveau garde son propre ADN !)
			# photo d'origine : papier peint moutarde sature (pas creme) et moquette brun-moutarde
			m.carpet = _make_surface_mat("carpet_yellow", Color(0.93, 0.87, 0.72) * f_tint, 1.35, 0, false, p_seed, wear, wet, H)
			m.wallpaper = _make_surface_mat("wallpaper_yellow", Color(1.05, 0.99, 0.76) * w_tint, 0.95, 2, true, p_seed, wear, wet, H)
			m.ceiling = _make_surface_mat("ceiling_acoustic", Color.WHITE, 1.25, 1, false, p_seed, wear, 0.0, H)
			# Plinthe vinyle souple commerciale & huisserie acier peint taupe-olive satiné (realiste, non noir charbon !)
			m.baseboard = _make_surface_mat("plaster_aged", Color(0.32, 0.28, 0.20), 0.32, 0, true, p_seed + 2.1, 0.38, 0.14, H)
			m.surface_kind = "carpet"

	# echelle physique reelle des photoscans (sinon fibres / dalles a la mauvaise taille)
	if laws.level_id == "22-id":
		# Fashion Store (canon : decor moderne) : murs blanc casse mats, sol de resine polie,
		# eclairage de boutique 3500 K plus genereux que dans les bureaux
		m.wallpaper = _plain_pbr(Color(0.90, 0.89, 0.87), 0.72, 0.0)
		m.carpet = _plain_pbr(Color(0.62, 0.60, 0.58), 0.16, 0.0)
		m.baseboard = _plain_pbr(Color(0.14, 0.14, 0.15), 0.4, 0.2)
		light_col = Color(1.0, 0.93, 0.84); light_e = 7.5
	if m.carpet != null and m.carpet.has_meta("uv_scale"): m.floor_uv_scale = float(m.carpet.get_meta("uv_scale"))
	if m.wallpaper != null and m.wallpaper.has_meta("uv_scale"): m.wall_uv_scale = float(m.wallpaper.get_meta("uv_scale"))
	if m.ceiling != null and m.ceiling.has_meta("uv_scale"): m.ceil_uv_scale = float(m.ceiling.get_meta("uv_scale"))
	m.pillar = m.wallpaper
	m.fixture_frame = _plain_pbr(Color(0.76, 0.75, 0.72), 0.32, 0.58)
	m.pipe_mat = _make_surface_mat("metal_rust", Color(0.95, 0.85, 0.78), 1.25, 0, true, p_seed, 0.55, 0.2, H)
	m.door_mat = _make_surface_mat("wood_planks", Color(0.85, 0.72, 0.58), 1.1, 2, true, p_seed, 0.25, 0.0, H)
	m.exit_door_mat = _make_surface_mat("metal_rust", Color(0.75, 0.78, 0.82), 1.2, 0, true, p_seed + 9.0, 0.45, 0.1, H)
	m.crate_mat = _plain_pbr(Color(0.46, 0.35, 0.20), 0.78, 0.0)
	m.almond_mat = _plain_pbr(Color(0.88, 0.82, 0.65), 0.18, 0.05)
	m.outlet = _plain_pbr(Color(0.72, 0.69, 0.58), 0.42, 0.08)

	m.panel_on = _panel_on_mat(light_col, light_e)
	m.panel_flicker = _panel_on_mat(light_col.darkened(0.08), light_e * 0.75)
	# Diffuseur acrylique prismatique KSH-12 eteint (blanc-gris translucide poussiereux laissant deviner les 4 tubes T8 eteints !)
	m.panel_dead = _panel_dead_mat()
	m.damp = _damp_decal_mat()
	return m

# matieres des archetypes du rapport 2 (biomes, annexes, galerie) pour les blocs et les bassins
var _kind_mx := Mutex.new()   # pool_kind est aussi appele par le prechargement (thread de travail)

func pool_kind(kind: String) -> Material:
	_kind_mx.lock()
	var hit: Material = _pool_kinds.get(kind)
	_kind_mx.unlock()
	if hit != null:
		return hit
	var wl := _pool_wl; var sd := _pool_seed; var H := _pool_H
	var mt: Material = null
	match kind:
		"pool_black", "black", "chess_b": mt = _pool_mat("pool_black", Color(1, 1, 1), 0.10, wl, 0.6, true, sd, H)
		"pool_hex": mt = _pool_mat("pool_hex", Color(1, 1, 1), 0.14, wl, 0.6, true, sd, H)
		"pool_green", "green": mt = _pool_mat("pool_green", Color(1, 1, 1), 0.10, wl, 0.7, true, sd, H)
		"pool_stained", "stained": mt = _pool_mat("pool_stained", Color(0.95, 0.92, 0.85), 0.32, wl, 0.4, true, sd, H)
		"pool_subway": mt = _pool_mat("pool_subway", Color(0.97, 0.98, 0.99), 0.12, wl, 0.8, true, sd, H)
		"mosaic": mt = _pool_mat("pool_mosaic", Color(1, 1, 1), 0.14, wl, 1.0, true, sd, H)
		# carrelage blanc teinte (la mosaique bleu-vert x rouge donnait un brun presque noir, et la
		# lueur cramoisie de R40 ne s'y renvoyait pas : salle noire sur toutes les captures)
		"pool_red", "red": mt = _pool_mat("pool_white", Color(0.86, 0.30, 0.26), 0.14, wl, 0.6, true, sd, H)
		"chess_w": mt = _pool_mat("pool_white", Color(0.95, 0.96, 0.965), 0.10, wl, 0.8, false, sd, H)
		"inox": mt = _make_surface_mat("pool_inox", Color(0.86, 0.88, 0.9), 0.6, 0, true, sd, 0.0, 0.0, H)
		"concrete": mt = _make_surface_mat("pool_concrete", Color(0.82, 0.83, 0.84), 1.0, 0, true, sd, 0.25, 0.3, H)
		"rust", "valve": mt = _make_surface_mat("pool_rust", Color(1, 1, 1), 1.0, 0, true, sd, 0.3, 0.2, H)
		"tank": mt = _plain_pbr(Color(0.16, 0.36, 0.58), 0.45, 0.35)
		"pipe": mt = _make_surface_mat("pool_inox", Color(0.7, 0.72, 0.75), 0.6, 0, true, sd, 0.0, 0.0, H)
		"sauna": mt = _make_surface_mat("pool_sauna", Color(1.0, 0.92, 0.82), 1.0, 0, true, sd, 0.1, 0.0, H)
		"wood_dark": mt = _make_surface_mat("pool_wood_dark", Color(1, 1, 1), 1.0, 0, true, sd, 0.15, 0.0, H)
		"hotel_wall": mt = _make_surface_mat("wallpaper_yellow", Color(0.78, 0.55, 0.45), 1.0, 2, true, sd, 0.35, 0.4, H)
		"red_paint": mt = _plain_pbr(Color(0.42, 0.03, 0.03), 0.55, 0.0)
		"locker": mt = _plain_pbr(Color(0.20, 0.42, 0.62), 0.38, 0.55)
		"statue": mt = _plain_pbr(Color(0.93, 0.93, 0.91), 0.35, 0.0)
		"duck": mt = _plain_pbr(Color(1.0, 0.82, 0.08), 0.3, 0.0)
		"glass":
			var gm := StandardMaterial3D.new()
			gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			gm.albedo_color = Color(0.85, 0.95, 1.0, 0.16)
			gm.roughness = 0.03
			gm.metallic_specular = 0.9
			mt = gm
		"porthole", "emit_blue":
			var pm := StandardMaterial3D.new()
			pm.albedo_color = Color(0.25, 0.65, 1.0)
			pm.emission_enabled = true
			pm.emission = Color(0.25, 0.65, 1.0)
			pm.emission_energy_multiplier = 2.2
			mt = pm
		"emit_red":
			var rm := StandardMaterial3D.new()
			rm.albedo_color = Color(1.0, 0.08, 0.05)
			rm.emission_enabled = true
			rm.emission = Color(1.0, 0.08, 0.05)
			rm.emission_energy_multiplier = 3.0
			mt = rm
		_:
			mt = wallpaper
	_kind_mx.lock()
	_pool_kinds[kind] = mt
	_kind_mx.unlock()
	return mt

# carrelage de piscine clinique (mode 4 du shader) : rugosite cible, ligne d'eau, caustiques
static func _pool_mat(set_name: String, tint: Color, rough: float, water_y: float, caust: float, wall: bool, seed_val: float, H: float) -> Material:
	var mt := _make_surface_mat(set_name, tint, 0.9, 4, wall, seed_val, 0.0, 0.0, H)
	if mt is ShaderMaterial:
		var sm := mt as ShaderMaterial
		sm.set_shader_parameter("rough_target", rough)
		sm.set_shader_parameter("water_line", water_y)
		sm.set_shader_parameter("caustic_amount", caust)
	return mt

static func _make_water_mat(shallow: Color, deep: Color, clar: float) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = load("res://world/Water.gdshader") as Shader
	sm.set_shader_parameter("shallow_color", shallow)
	sm.set_shader_parameter("deep_color", deep)
	sm.set_shader_parameter("clarity", clar)
	return sm

static func _panel_on_mat(col: Color, energy: float) -> StandardMaterial3D:
	# Diffuseur prismatique KSH-12 256x256 a vraie dynamique HDR :
	# 4 tubes T8 distincts (coeurs incandescents + bagues cathodiques sombres aux extremites),
	# vallées acryliques non saturees laissant lire la structure interne sous AgX, joint noir et moucherons/poussieres !
	var w := 256; var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	for y in h:
		var vy := float(y) / float(h)
		var d1 := absf(vy - 0.14)
		var d2 := absf(vy - 0.36)
		var d3 := absf(vy - 0.64)
		var d4 := absf(vy - 0.86)
		var d_min := minf(minf(d1, d2), minf(d3, d4))
		# Coeur T8 tres lumineux (1.0) et vallees inter-tubes a 0.075 pour lire distinctement les 4 tubes fluo sous AgX !
		var tubes := 0.075 + 0.925 * exp(-pow(d_min * 15.0, 2.0))
		var edge_y := clampf(minf(vy, 1.0 - vy) * 28.0, 0.08, 1.0)
		for x in w:
			var vx := float(x) / float(w)
			var edge_x := clampf(minf(vx, 1.0 - vx) * 28.0, 0.08, 1.0)
			# Douilles/cathodes plus sombres aux deux bouts des tubes T8 (vx < 4.5% et vx > 95.5%)
			var cathode_end := 0.22 + 0.78 * clampf((minf(vx, 1.0 - vx) - 0.012) * 24.0, 0.0, 1.0)
			var gasket := edge_x * edge_y
			# Micro-facettes diamant KSH-12
			var prism := 0.88 + 0.12 * sin((vx + vy) * 220.0) * sin((vx - vy) * 220.0)
			# Quelques rares poussieres / insectes pieges sur le dessus de la plaque acrylique
			var d_bug1 := Vector2(vx - 0.31, vy - 0.42).length()
			var d_bug2 := Vector2(vx - 0.73, vy - 0.69).length()
			var bug := clampf(minf(d_bug1, d_bug2) * 95.0, 0.28, 1.0)
			var lum := clampf(tubes * cathode_end * gasket * prism * bug, 0.03, 1.0)
			# Les vallees plus faibles tirent legerement sur l'ivoire-vert de l'acrylique vieilli
			var c_px := Color(
				col.r * lum,
				col.g * pow(lum, 0.93),
				col.b * pow(lum, 1.16)
			)
			img.set_pixel(x, y, c_px)
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	var s := StandardMaterial3D.new()
	s.albedo_texture = tex; s.roughness = 0.26
	s.emission_enabled = true; s.emission_texture = tex
	s.emission = Color.WHITE; s.emission_energy_multiplier = energy * 0.92
	return s

static func _panel_dead_mat() -> StandardMaterial3D:
	# Plaque acrylique prismatique KSH-12 eteinte : gris-ivoire clair translucide (aligne sur le faux plafond)
	# laissant entrevoir la silhouette mate des 4 tubes T8 hors tension et le joint peripherique !
	var w := 128; var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	for y in h:
		var vy := float(y) / float(h)
		var d_min := minf(minf(absf(vy - 0.14), absf(vy - 0.36)), minf(absf(vy - 0.64), absf(vy - 0.86)))
		var tube_sil := 0.88 + 0.12 * exp(-pow(d_min * 16.0, 2.0))
		var edge_y := clampf(minf(vy, 1.0 - vy) * 26.0, 0.42, 1.0)
		for x in w:
			var vx := float(x) / float(w)
			var edge_x := clampf(minf(vx, 1.0 - vx) * 26.0, 0.42, 1.0)
			var prism := 0.94 + 0.06 * sin((vx + vy) * 180.0) * sin((vx - vy) * 180.0)
			var v := tube_sil * edge_x * edge_y * prism
			img.set_pixel(x, y, Color(0.76 * v, 0.76 * v, 0.72 * v))
	img.generate_mipmaps()
	var s := StandardMaterial3D.new()
	s.albedo_texture = ImageTexture.create_from_image(img)
	s.roughness = 0.28
	s.metallic = 0.04
	return s

static func _damp_decal_mat() -> StandardMaterial3D:
	var s := StandardMaterial3D.new()
	var dtex := load_tex("assets/textures/damp_decal.png")
	if dtex != null: s.albedo_texture = dtex
	else: s.albedo_color = Color(0.1, 0.08, 0.04, 0.6)
	s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	s.roughness = 0.46; s.metallic = 0.0
	return s

static func _plain_pbr(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var s := StandardMaterial3D.new()
	s.albedo_color = col; s.roughness = rough; s.metallic = metal
	return s
