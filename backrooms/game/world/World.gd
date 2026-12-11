# World.gd — orchestrateur Univers Backrooms (616 niveaux canoniques).
# Relie la simulation (Laws, Level0Gen, WorldGraph, RealityField, SaveStore, BkrAgents)
# au rendu AAA Forward+ (ChunkView 5x5 multi-etages, Luminaires T8 SpotLight3D, PostFX,
# Transition CRT/VHS de decrassage cathodique, Menu Principal 616 niveaux, Main 3D)
# et au moteur acoustique 360Â° a occlusion murale temps reel (BkrAudioEngine).
extends Node3D

const UNIVERSE_SEED: int = 0xBACC_0000_1234
const RADIUS: int = 2  # 5x5 chunks = 240 m x 240 m

var gen: Level0Gen
var mats: BkrMaterials
var laws: Laws
var graph: WorldGraph
var store: SaveStore
var reality: RealityField
var agents_sim: BkrAgents
var nav := BkrNav.new()          # grille de navigation des entites (collisions reelles)
var _nav_dirty: bool = true
var _wp_timer: float = 0.0
var audio_eng: BkrAudioEngine
var main_menu: BkrMainMenu
var canon: BkrCanonDirector

var loaded: Dictionary = {}
var entity_nodes: Dictionary = {}  # id -> Node3D
var cur_level: String = "0"
var current_thinness: float = 0.0
var noclip_ready: bool = false
var nearest_prompt: String = ""
var _nearest_item: Dictionary = {}
var _nearest_chunk_key: String = ""
var flash: String = ""
var _flash_t: float = 0.0
var vhs_mode: bool = false
var codex_open: bool = false

var shot_mode: bool = false
var shot_path: String = ""
var _shot_torch: bool = false
var _shot_vhs: bool = false
var _shot_menu: bool = false
var _shot_menu_archive: bool = false
var _shot_hand: bool = false
var _shot_crt: bool = false
var _shot_topo: String = ""
var _shot_entity: String = ""
var _shot_pos: Vector3 = Vector3(17.5, 0.90, 13.5)
var _shot_yaw: float = 180.0
var _shot_pitch: float = 2.0
# --sim-run=SECONDES : vraie boucle de jeu sans menu, sur une sauvegarde jetable,
# avec aller-retour entre niveaux, pour verifier au runtime que l'univers evolue hors-champ.
var _sim_run_s: float = 0.0
var _sim_t: float = 0.0
var _sim_log_t: float = 0.0
var _sim_phase: int = 0
var _sim_start_min: float = -1.0
var _sim_away_min: float = 30.0
var _sim_home: String = ""
var _sim_leave: Dictionary = {}     # pop_id -> alerte au depart
var _sim_seen: Dictionary = {}      # pop_ids rencontres
var _sim_mismatch: int = 0
var _sim_checks: int = 0
var _sim_restored: Dictionary = {}  # pop_id -> alerte au retour

var _post_mat: ShaderMaterial
var _trans_mat: ShaderMaterial
var _trans_lbl: Label
var _fx_audio: AudioStreamPlayer
var _in_transition: bool = false
var _trans_phase: int = 0
var _trans_t: float = 0.0
var _trans_target: String = ""
var _trans_caption: String = ""

var _dying: bool = false
var _death_eid: int = -1
var _death_t: float = 0.0
var _death_look_pos: Vector3 = Vector3.ZERO
var _pending_exit_t: float = -1.0
var _menu_orbit_t: float = 0.0

var _agent_spawn_timer: float = 3.0
var _noclip_push_t: float = 0.0
var _blackout_active: bool = false
var _blackout_timer: float = 48.0
var _tremor_timer: float = 22.0
var _light_lod_timer: float = 0.0
var _door_alt_toggle: bool = false

@onready var player: CharacterBody3D = $Player
@onready var world_env: WorldEnvironment = $WorldEnvironment

# multijoueur (prototype) : actif seulement avec --net=ws://hôte:port ou la variable BKR_NET
var _net_url := ""

func _start_net() -> void:
	if _net_url == "":
		_net_url = OS.get_environment("BKR_NET")
	if _net_url == "" or get_node_or_null("NetClient") != null or shot_mode:
		return
	var nc := BkrNetClient.new()
	nc.setup(_net_url, player, self)
	add_child(nc)

func _ready() -> void:
	var force_level := ""
	for a in OS.get_cmdline_user_args():
		if a == "--shot": shot_mode = true
		elif a.begins_with("--shot-path="): shot_path = a.substr(12)
		elif a.begins_with("--level="): force_level = a.substr(8)
		elif a.begins_with("--net="): _net_url = a.substr(6)
		elif a == "--torch": _shot_torch = true
		elif a == "--vhs": _shot_vhs = true
		elif a == "--menu-shot": _shot_menu = true
		elif a == "--menu-archive": _shot_menu = true; _shot_menu_archive = true
		elif a == "--hand-shot": _shot_hand = true
		elif a == "--crt-shot": _shot_crt = true
		elif a.begins_with("--find-topo="): _shot_topo = a.substr(12)
		elif a.begins_with("--spawn-entity="): _shot_entity = a.substr(15)
		elif a.begins_with("--sim-run="): _sim_run_s = float(a.substr(10))
		elif a.begins_with("--sim-start-min="): _sim_start_min = float(a.substr(16))
		elif a.begins_with("--sim-away-min="): _sim_away_min = float(a.substr(15))
		elif a.begins_with("--yaw="): _shot_yaw = float(a.substr(6))
		elif a.begins_with("--pitch="): _shot_pitch = float(a.substr(8))
		elif a.begins_with("--pos="):
			var parts := a.substr(6).split(",")
			if parts.size() == 3:
				_shot_pos = Vector3(float(parts[0]), float(parts[1]), float(parts[2]))
	if shot_path == "": shot_path = "user://capture.png"

	var post_rect := get_node_or_null("PostFXLayer/PostFXRect") as ColorRect
	if post_rect != null and post_rect.material is ShaderMaterial:
		_post_mat = post_rect.material as ShaderMaterial

	var trans_layer := get_node_or_null("TransitionLayer") as CanvasLayer
	var trans_rect := get_node_or_null("TransitionLayer/TransitionRect") as ColorRect
	if trans_rect != null and trans_rect.material is ShaderMaterial:
		_trans_mat = trans_rect.material as ShaderMaterial
	if trans_layer != null:
		_trans_lbl = Label.new()
		_trans_lbl.set_anchors_preset(Control.PRESET_CENTER)
		_trans_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_trans_lbl.offset_left = -360; _trans_lbl.offset_right = 360
		_trans_lbl.offset_top = -24; _trans_lbl.offset_bottom = 24
		var tls := LabelSettings.new()
		tls.font_size = 16
		tls.font_color = Color(0.92, 0.90, 0.84, 0.90)
		_trans_lbl.label_settings = tls
		_trans_lbl.visible = false
		trans_layer.add_child(_trans_lbl)

	_fx_audio = AudioStreamPlayer.new()
	_fx_audio.volume_db = -5.5
	add_child(_fx_audio)

	audio_eng = BkrAudioEngine.new()
	add_child(audio_eng)
	audio_eng.setup(player.get_node("Camera3D") as Camera3D)
	# couche canon (CanonGen/CanonView) : espaces impossibles, seuils, rythme, niches
	canon = BkrCanonDirector.new(self)
	add_child(canon)

	store = SaveStore.new()
	# playtests (--case=) et captures (--shot) : sauvegarde jetable propre a chaque processus, pour
	# que des essais lances en parallele ne lisent ni n'ecrivent jamais la vraie partie du joueur
	for ua in OS.get_cmdline_user_args():
		if ua.begins_with("--case=") or ua == "--shot":
			store.path = "user://essai_%d.save.json" % OS.get_process_id()
			if FileAccess.file_exists(store.path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(store.path))
			break
	if _sim_run_s > 0.0:
		# sauvegarde jetable : la vraie partie du joueur n'est jamais touchee
		store.path = "user://simrun.save.json"
		if FileAccess.file_exists(store.path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(store.path))
	store.load_or_new(UNIVERSE_SEED)
	# captures et playtests gardent les reglages par defaut (resultats reproductibles)
	if store.path.find("essai_") < 0 and _sim_run_s <= 0.0:
		BkrPoolGen.load_settings()
	if _sim_run_s > 0.0 and _sim_start_min >= 0.0:
		store.player["minutes"] = _sim_start_min
	graph = WorldGraph.new()
	graph.load_from("res://data")

	cur_level = force_level if force_level != "" else str(store.player.get("level", "0"))
	_build_level(cur_level, force_level == "")

	main_menu = BkrMainMenu.new()
	add_child(main_menu)
	main_menu.setup(self, ((not shot_mode) and _sim_run_s <= 0.0) or _shot_menu)

	print("Univers Backrooms | graine=", store.universe_seed, " | niveau=", cur_level,
		" (", laws.title, ") | graphe=", graph.count(), " niveaux")
	if shot_mode:
		_run_shot()

func _build_level(level_id: String, use_saved_pos: bool) -> void:
	_bg_wait()
	_bg_key = ""
	_bg_out = {}
	_wet_grids = {}
	cur_level = level_id
	_stair_loops = 0
	laws = Laws.for_level(level_id)
	mats = BkrMaterials.for_laws(laws)
	if laws.archetype == "poolrooms":
		BkrArchExtras.warm_pool_assets_async(mats)
	gen = Level0Gen.new(store.universe_seed, level_id)
	reality = RealityField.new(store.universe_seed, level_id)
	agents_sim = BkrAgents.new(store.universe_seed, level_id, laws)
	nav = BkrNav.new()
	_nav_dirty = true
	_restore_entities(level_id)
	store.mark_discovered(level_id)

	player.surface_kind = mats.surface_kind
	player.shot_mode = shot_mode
	player.apply_laws(laws)
	_start_net()
	player.velocity = Vector3.ZERO
	player.set_wall_brace(0.0)
	_apply_atmosphere(laws)
	audio_eng.apply_level(laws, shot_mode)

	if use_saved_pos and store.player.has("pos"):
		var p = store.player["pos"]
		player.position = Vector3(float(p[0]), maxf(0.90, float(p[1])), float(p[2]))
	else:
		# Place le joueur a hauteur d'yeux reelle (1.62m) face a l'atrium mezzanine, l'escalier et le toboggan !
		player.position = Vector3(17.5, maxf(0.90, laws.water_height + 0.90), 13.5)
		player.rotation.y = deg_to_rad(180.0)
		if player.cam != null:
			player.cam.rotation = Vector3.ZERO

	for key in loaded.keys():
		loaded[key].queue_free()
	loaded.clear()
	for ek in entity_nodes.keys():
		entity_nodes[ek].queue_free()
	entity_nodes.clear()
	_stream(true)
	_step_light_lod()

func set_vhs_mode(on: bool) -> void:
	vhs_mode = on
	if _post_mat != null:
		_post_mat.set_shader_parameter("vhs_mode", 1.0 if vhs_mode else 0.0)
	# rapport 2 (3.6) : bavement de chrominance et bruit de tete dans le tampon HDR (CompositorEffect)
	if world_env != null:
		if _vhs_fx == null and on:
			_vhs_fx = BkrVhsCompositor.new()
			var comp := Compositor.new()
			comp.compositor_effects = [_vhs_fx]
			world_env.compositor = comp
		if _vhs_fx != null:
			_vhs_fx.enabled = on

var _vhs_fx: BkrVhsCompositor

func _play_fx_2d(fname: String, db: float = -5.5, pitch: float = 1.0) -> void:
	if _fx_audio == null or shot_mode:
		return
	var st := BkrAudioSynth.load_wav(fname, false)
	if st != null:
		_fx_audio.stream = st
		_fx_audio.volume_db = db
		_fx_audio.pitch_scale = pitch
		_fx_audio.play()

func play_crt_wake_pulse() -> void:
	_play_fx_2d("vhs_degauss.wav", -6.5, 1.06)
	_in_transition = true
	_trans_phase = 3
	_trans_t = 0.0

func transition_to_level(target: String, custom_caption: String = "") -> void:
	if _in_transition or target == "":
		return
	if "--dbg-trans" in OS.get_cmdline_user_args():
		print("TRANSITION -> %s (%s) depuis %s" % [target, custom_caption, str(get_stack().slice(1, 4))])
	_in_transition = true
	_trans_phase = 1
	_trans_t = 0.0
	_trans_target = target
	var target_laws := Laws.for_level(target)
	_trans_caption = custom_caption if custom_caption != "" else target_laws.title.to_upper()
	player.menu_locked = true
	_play_fx_2d("vhs_degauss.wav", -4.5, randf_range(0.95, 1.04))

func _step_crt_transition(dt: float) -> void:
	if not _in_transition:
		return
	_trans_t += dt
	if _trans_phase == 1:
		# Phase 1 (0.48s) : decrassage VHS + ecrasement du tube cathodique vers le noir total
		var u := clampf(_trans_t / 0.48, 0.0, 1.0)
		if _trans_mat != null:
			_trans_mat.set_shader_parameter("progress", u * 0.5)
			_trans_mat.set_shader_parameter("intensity", clampf(u * 1.25, 0.0, 1.0))
		if u >= 1.0:
			_remember_entities(cur_level)
			store.player["level"] = _trans_target
			store.player.erase("pos")
			store.save()
			_build_level(_trans_target, false)
			_dying = false
			_trans_phase = 2
			_trans_t = 0.0
			if _trans_lbl != null:
				_trans_lbl.text = _trans_caption
				_trans_lbl.visible = true
	elif _trans_phase == 2:
		# Phase 2 (0.26s) : maintien de l'ecran noir cathodique pur
		if _trans_mat != null:
			_trans_mat.set_shader_parameter("progress", 0.5)
			_trans_mat.set_shader_parameter("intensity", 1.0)
		if _trans_t >= 0.26:
			if _trans_lbl != null:
				_trans_lbl.visible = false
			_trans_phase = 3
			_trans_t = 0.0
	elif _trans_phase == 3:
		# Phase 3 (0.48s) : rallumage du tube cathodique dans le nouveau niveau
		var u3 := clampf(_trans_t / 0.48, 0.0, 1.0)
		if _trans_mat != null:
			_trans_mat.set_shader_parameter("progress", 0.5 + u3 * 0.5)
			_trans_mat.set_shader_parameter("intensity", 1.0 - u3)
		if u3 >= 1.0:
			if _trans_mat != null:
				_trans_mat.set_shader_parameter("progress", 0.0)
				_trans_mat.set_shader_parameter("intensity", 0.0)
			_in_transition = false
			if main_menu == null or not main_menu.is_open:
				player.menu_locked = false
			_notify(laws.title, 3.2)

var _urban_sky: Sky = null
func _urban_night_sky() -> Sky:
	if _urban_sky == null:
		var m := ProceduralSkyMaterial.new()
		m.sky_top_color = Color(0.012, 0.010, 0.012)
		m.sky_horizon_color = Color(0.34, 0.19, 0.08)
		m.sky_curve = 0.06
		m.ground_horizon_color = Color(0.20, 0.11, 0.05)
		m.ground_bottom_color = Color(0.02, 0.015, 0.01)
		m.sun_angle_max = 0.0
		m.sky_energy_multiplier = 0.55
		var nz := FastNoiseLite.new()
		nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		nz.fractal_octaves = 5
		nz.frequency = 0.006
		nz.seed = 1111
		var nt := NoiseTexture2D.new()
		nt.width = 1024; nt.height = 512; nt.seamless = true; nt.noise = nz
		var ramp := Gradient.new()
		ramp.set_color(0, Color(0, 0, 0, 1)); ramp.set_offset(0, 0.40)
		ramp.set_color(1, Color(1, 1, 1, 1)); ramp.set_offset(1, 0.85)
		nt.color_ramp = ramp
		m.sky_cover = nt
		m.sky_cover_modulate = Color(0.42, 0.24, 0.12, 0.85)   # nuages eclaires par la ville
		_urban_sky = Sky.new()
		_urban_sky.sky_material = m
		_urban_sky.radiance_size = Sky.RADIANCE_SIZE_64
	return _urban_sky

func _apply_atmosphere(l: Laws) -> void:
	if world_env == null or world_env.environment == null:
		return
	var env := world_env.environment
	env.fog_density = l.fog_density
	env.volumetric_fog_density = clampf(l.fog_density * 0.85, 0.008, 0.045)
	env.tonemap_exposure = 1.0
	# valeurs de default_env.tres : remises a chaque niveau (les Poolrooms les changent)
	env.tonemap_white = 7.4
	env.ssao_intensity = 2.65
	env.volumetric_fog_anisotropy = 0.2
	env.ssr_max_steps = 32
	env.ssr_depth_tolerance = 0.3
	env.ssr_fade_in = 0.15
	# un ciel de ville pose par un niveau precedent ne doit pas rester sur les autres
	if l.palette != "urban" and _urban_sky != null and env.sky == _urban_sky:
		env.background_mode = Environment.BG_COLOR

	match l.palette:
		"yellow":
			# Canon Kane Pixels : dalles fluo surexposees a bloom doux, teinte fluo jaune-verdatre,
			# brouillard tres leger, et ambiance abaissee pour creuser le contraste des zones d'ombre
			# et assombrir naturellement le sommet des grands halls de 9 a 14 m !
			env.tonemap_exposure = 1.16
			env.fog_density = l.fog_density * 0.32
			env.volumetric_fog_density = clampf(l.fog_density * 0.22, 0.003, 0.009)
			env.background_color = Color(0.12, 0.12, 0.06, 1)
			# photo d'origine : jaune chaud (rouge >= vert), pas le vert-de-gris des neons froids
			env.ambient_light_color = Color(0.38, 0.35, 0.19, 1)
			env.ambient_light_energy = 0.42
			env.fog_light_color = Color(0.62, 0.58, 0.33, 1)
			env.volumetric_fog_albedo = Color(0.93, 0.90, 0.64, 1)
			env.volumetric_fog_emission = Color(0.08, 0.08, 0.03, 1)
		"concrete":
			env.background_color = Color(0.08, 0.09, 0.11, 1)
			env.ambient_light_color = Color(0.19, 0.21, 0.25, 1)
			env.ambient_light_energy = 0.33
			env.tonemap_exposure = 1.14  # SDFGI ecrase l'ambiance : on ouvre l'iris
			env.fog_light_color = Color(0.28, 0.31, 0.35, 1)
			env.volumetric_fog_albedo = Color(0.70, 0.74, 0.80, 1)
			env.volumetric_fog_emission = Color(0.06, 0.07, 0.09, 1)
		"utility":
			# Tunnels techniques : ombres profondes mais lisibles (lueur sodium/tungstene residuelle
			# qui decoupe tuyaux et parois au lieu d'un aplat noir)
			env.background_color = Color(0.10, 0.065, 0.04, 1)
			env.ambient_light_color = Color(0.30, 0.20, 0.12, 1)
			env.ambient_light_energy = 0.40
			env.tonemap_exposure = 1.38
			env.fog_light_color = Color(0.52, 0.34, 0.19, 1)
			env.volumetric_fog_albedo = Color(0.90, 0.74, 0.55, 1)
			env.volumetric_fog_emission = Color(0.12, 0.07, 0.03, 1)
		"brick":
			env.background_color = Color(0.08, 0.06, 0.05, 1)
			env.ambient_light_color = Color(0.18, 0.16, 0.14, 1)
			env.ambient_light_energy = 0.24
			env.fog_light_color = Color(0.32, 0.30, 0.26, 1)
			env.volumetric_fog_albedo = Color(0.75, 0.74, 0.68, 1)
			env.volumetric_fog_emission = Color(0.06, 0.06, 0.05, 1)
		"office_clean", "remodeled", "crematorium":
			env.background_color = Color(0.14, 0.16, 0.19, 1)
			env.ambient_light_color = Color(0.28, 0.30, 0.34, 1)
			env.ambient_light_energy = 0.36
			env.fog_light_color = Color(0.55, 0.58, 0.64, 1)
			env.volumetric_fog_albedo = Color(0.90, 0.92, 0.96, 1)
			env.volumetric_fog_emission = Color(0.12, 0.13, 0.15, 1)
		"hotel", "party":
			env.background_color = Color(0.14, 0.08, 0.06, 1)
			env.ambient_light_color = Color(0.28, 0.18, 0.12, 1)
			env.ambient_light_energy = 0.30
			env.fog_light_color = Color(0.52, 0.34, 0.20, 1)
			env.volumetric_fog_albedo = Color(0.92, 0.76, 0.58, 1)
			env.volumetric_fog_emission = Color(0.12, 0.07, 0.04, 1)
		"dark_metal":
			env.background_color = Color(0.005, 0.005, 0.008, 1)
			env.ambient_light_color = Color(0.01, 0.01, 0.015, 1)
			env.ambient_light_energy = 0.02
			env.fog_light_color = Color(0.02, 0.02, 0.03, 1)
			env.volumetric_fog_albedo = Color(0.45, 0.48, 0.52, 1)
			env.volumetric_fog_emission = Color(0.0, 0.0, 0.0, 1)
		"pool_tile":
			# rapport Poolrooms (regles 1 et 17) : ambiance quasi nulle (0,02-0,05) pour que les
			# recoins sans vue sur un puits de lumiere tombent dans le noir ; tout vient du SDFGI
			# (rebonds 0,80 sur la ceramique) ; brume humide tres legere #DCEAEF, anisotropie 0,65
			env.background_color = Color(0.02, 0.025, 0.03, 1)
			env.ambient_light_color = Color(0.80, 0.86, 0.90, 1)
			# 0,05 laissait les murs d'un atrium eclaire presque noirs a cote de piliers satures :
			# un fond diffus faible rend aux carreaux leur blanc, les recoins restent sombres
			# esthetique « Dream Pools » : image claire, carrelage blanc qui renvoie la lumiere partout ;
			# le noir reste reserve aux salles canoniquement eteintes (lit = false, famille sombre)
			# 0,34 laissait un mur blanc hors des faisceaux a ~0,58 sRGB (gris moyen, passes m11-m14) ;
			# 0,6 le remonte vers 0,75 : ceramique blanche partout, les puits gardent leur eclat
			env.ambient_light_energy = 0.6
			env.tonemap_exposure = 1.12
			# AgX avec un blanc a 7,4 tassait les tons moyens : la ceramique blanche sortait gris moyen
			# dans presque toutes les salles (passes m11-m13) ; blanc plus proche et occlusion moins
			# appuyee (les joints et les angles restent lisibles)
			env.tonemap_white = 4.2
			env.ssao_intensity = 1.5
			# carreaux emailles tres lisses : plus de pas SSR, sinon stries obliques sur les murs
			env.ssr_max_steps = 64
			env.ssr_depth_tolerance = 0.12
			env.ssr_fade_in = 0.08
			env.fog_density = l.fog_density * 0.12
			env.fog_light_color = Color(0.45, 0.50, 0.53, 1)
			env.volumetric_fog_density = 0.005
			env.volumetric_fog_albedo = Color(0.863, 0.918, 0.937, 1)
			env.volumetric_fog_emission = Color(0.0, 0.0, 0.0, 1)
			env.volumetric_fog_anisotropy = 0.65
		"aquatic", "cavern":
			env.background_color = Color(0.03, 0.07, 0.10, 1)
			env.ambient_light_color = Color(0.10, 0.18, 0.24, 1)
			env.ambient_light_energy = 0.22
			env.fog_light_color = Color(0.14, 0.26, 0.34, 1)
			env.volumetric_fog_albedo = Color(0.55, 0.75, 0.85, 1)
			env.volumetric_fog_emission = Color(0.03, 0.06, 0.09, 1)
		"urban":
			# Ville nocturne : halo de pollution lumineuse sodium dans le ciel (plus de ciel noir
			# d'encre) et ambiance urbaine un peu plus haute pour lire les facades.
			env.background_color = Color(0.13, 0.085, 0.06, 1)
			env.ambient_light_color = Color(0.24, 0.18, 0.15, 1)
			env.ambient_light_energy = 0.36
			env.tonemap_exposure = 1.26
			env.fog_light_color = Color(0.50, 0.34, 0.20, 1)
			env.volumetric_fog_albedo = Color(0.88, 0.72, 0.52, 1)
			env.volumetric_fog_emission = Color(0.13, 0.075, 0.035, 1)
			# vrai ciel nocturne de ville : zenith presque noir, halo sodium a l'horizon,
			# plafond nuageux bas eclaire par en dessous
			env.sky = _urban_night_sky()
			env.background_mode = Environment.BG_SKY
		_:
			var wt: Array = l.dna.get("wall_tint", [1.0, 1.0, 1.0])
			var tint := Color(float(wt[0]), float(wt[1]), float(wt[2]))
			env.background_color = Color(0.16, 0.14, 0.08, 1) * tint
			env.ambient_light_color = Color(0.36, 0.32, 0.21, 1) * tint
			env.ambient_light_energy = 0.48
			env.fog_light_color = Color(0.56, 0.50, 0.30, 1) * tint
			env.volumetric_fog_albedo = Color(0.92, 0.86, 0.64, 1) * tint
			env.volumetric_fog_emission = Color(0.13, 0.11, 0.05, 1) * tint
	# Poolrooms sans SDFGI : ses cascades grossieres marbraient les plafonds de taches grises,
	# l'occlusion et l'ambiance x 0,72 plongeaient les salles dans une nuit grise ; sans lui (captures
	# R07 et R13 avant/apres) : carrelage blanc lisible, eau turquoise, et bien moins de calcul.
	# Les rebonds viennent des omnis douces sous puits et luminaires, et du VoxelGI des grands halls.
	env.sdfgi_enabled = l.archetype != "poolrooms"
	# eclairage global SDFGI : la lumiere des neons rebondit sur murs/moquette ;
	# l'ambiance uniforme baisse pour laisser apparaitre coins sombres et taches de lumiere
	if env.sdfgi_enabled:
		env.ambient_light_energy *= 0.72
		env.ssao_intensity = 1.6
		env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
		env.sdfgi_min_cell_size = 0.15
		env.sdfgi_energy = 2.05
		env.sdfgi_bounce_feedback = 0.80

func _unhandled_input(event: InputEvent) -> void:
	if shot_mode:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if main_menu != null and not _in_transition and not _dying:
				main_menu.set_menu_open(not main_menu.is_open, false)
			return
		if (main_menu != null and main_menu.is_open) or _in_transition or _dying:
			return
		match event.keycode:
			KEY_E: _interact_nearest()
			KEY_V:
				set_vhs_mode(not vhs_mode)
				_notify("Capteur : " + ("Caméscope VHS 1996" if vhs_mode else "Pellicule 35mm"))
			KEY_U:
				$CanvasLayer.visible = not $CanvasLayer.visible
			KEY_R:
				_use_inventory_item()
			KEY_TAB:
				codex_open = not codex_open
			KEY_F1: transition_to_level("0")
			KEY_F2: transition_to_level("1")
			KEY_F3: transition_to_level("2")
			KEY_F4: transition_to_level("3")
			KEY_F5: transition_to_level("4")
			KEY_F6: transition_to_level("5")
			KEY_F7: transition_to_level("6")
			KEY_F8: transition_to_level("37")

func _notify(msg: String, dur: float = 2.6) -> void:
	flash = msg
	_flash_t = dur

func _process(dt: float) -> void:
	if _vhs_fx != null:
		_vhs_fx.time_s += dt
	if shot_mode: return
	_step_crt_transition(dt)
	if _sim_run_s > 0.0:
		_step_sim_run(dt)

	# Travelling lent hypnotique dans l'atrium 3D pendant que le Menu d'accueil est affiche !
	if main_menu != null and main_menu.is_open and not main_menu.has_started_once:
		_menu_orbit_t += dt
		player.position = Vector3(17.5 + sin(_menu_orbit_t * 0.16) * 2.2, maxf(0.92, laws.water_height + 0.92), 13.5 + cos(_menu_orbit_t * 0.12) * 1.6)
		player.rotation.y = deg_to_rad(180.0 + sin(_menu_orbit_t * 0.19) * 12.0)
		if player.cam != null:
			player.cam.rotation.x = deg_to_rad(2.0 + sin(_menu_orbit_t * 0.27) * 2.5)
		_stream(false)
		return

	if main_menu != null and main_menu.is_open:
		return

	if _dying:
		_step_death_sequence(dt)
		return

	if _pending_exit_t >= 0.0:
		_pending_exit_t -= dt
		if _pending_exit_t <= 0.0:
			_pending_exit_t = -1.0
			transition_to_level(_pick_exit())

	_stream(false)
	_light_lod_timer -= dt
	if _light_lod_timer <= 0.0:
		_light_lod_timer = 0.20
		_step_light_lod()
	_update_player_damp()
	_update_player_slide(dt)
	_update_pool_motion(dt)
	_update_hall_gi(dt)
	_update_nearest_interactable()
	_step_phenomena(dt)
	_step_entities(dt)

	# Chute dans un gouffre profond / Pitfalls -> bascule naturelle vers un niveau souterrain !
	# regle 15 : la lumiere s'eteint a -3 m (FogVolume negatif + fond noir), la strate
	# inferieure est atteinte entre -6 et -15 m (puits de 12 m) -> bascule a -6,5 m
	if player.position.y < -6.5 and not _in_transition:
		audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("noclip_tear.wav", false), player.position, -3.0, 0.85, 30.0)
		transition_to_level(_pick_improbable() if randf() < 0.4 else _pick_exit_by_fall(), "VOUS AVEZ CHUTÉ DANS LE VIDE...")
		return

	if _check_portals():
		return
	_step_random_noclip(dt)
	_step_hum_surge(dt)
	_step_blackout_cycle(dt)

	current_thinness = reality.thinness(player.position.x, player.position.z)
	noclip_ready = reality.is_thin(player.position.x, player.position.z, laws.reality_thinness)
	if _post_mat != null:
		var warp := clampf((current_thinness - 0.74) * 3.2, 0.0, 1.0) if not noclip_ready else 0.78
		_post_mat.set_shader_parameter("reality_warp", warp)
		_post_mat.set_shader_parameter("sanity_level", player.sanity)

	# Main 3D en appui contre un mur instable + Noclip physique vers un autre niveau
	var near_thin_wall := false
	if noclip_ready:
		var space := get_world_3d().direct_space_state
		if space != null:
			var fwd := -player.global_transform.basis.z
			var q := PhysicsRayQueryParameters3D.create(player.position, player.position + fwd * 1.05)
			q.exclude = [player.get_rid()]
			near_thin_wall = not space.intersect_ray(q).is_empty()

	if noclip_ready and (player.is_on_wall() or near_thin_wall) and Vector2(player.velocity.x, player.velocity.z).length() > 0.85:
		_noclip_push_t += dt
		player.set_wall_brace(clampf(0.35 + _noclip_push_t * 1.4, 0.0, 1.0))
		if _noclip_push_t >= 0.48:
			_noclip_push_t = 0.0
			_try_noclip()
	else:
		_noclip_push_t = maxf(0.0, _noclip_push_t - dt * 1.8)
		player.set_wall_brace(0.30 if near_thin_wall else 0.0)

	if Input.is_action_just_pressed("noclip") and not _in_transition:
		_try_noclip()
	if _flash_t > 0.0:
		_flash_t -= dt
		if _flash_t <= 0.0: flash = ""

func _update_player_slide(dt: float) -> void:
	var pc := _player_chunk()
	var key := "%d,%d" % [pc.x, pc.y]
	var cv := loaded.get(key) as ChunkView
	if cv == null or cv.slide_zones.is_empty():
		return
	for sz in cv.slide_zones:
		var s0: Vector3 = cv.position + (sz["start"] as Vector3)
		var s1: Vector3 = cv.position + (sz["end"] as Vector3)
		var seg := s1 - s0
		var slen2 := seg.length_squared()
		if slen2 < 0.1: continue
		var u := clampf((player.position - s0).dot(seg) / slen2, 0.0, 1.0)
		if u >= 0.96: continue
		var closest := s0 + seg * u
		var d_horiz := Vector2(player.position.x - closest.x, player.position.z - closest.z).length()
		if d_horiz < 1.25 and absf(player.position.y - (closest.y + 0.9)) < 1.65:
			var sdir: Vector3 = sz["dir"]
			player.velocity = player.velocity.lerp(sdir * 7.8, clampf(6.5 * dt, 0.0, 1.0))
			return

# Poolrooms (rapport 2) : courant de la riviere lente (0,4-0,6 m/s) et echelles praticables
# VoxelGI des grands halls (rapport 2, 3.2 : « choix principal pour R14-R20 ») : calcule a
# l'entree dans un hall de la famille 3, pour la seule salle courante et la precedente (2 sondes
# au plus). Ailleurs, le SDFGI anti-fuite reste l'eclairage global de fond.
var hall_gi_enabled := true
# « salles cles » (rapport 2, 3.2) en plus des halls R14-R20 : grands volumes eclaires par le haut
const HALL_GI_KEY_ROOMS := ["R10", "R12", "R41", "R44", "R46", "R47"]
var _hall_gi: Array = []        # [{key, node}]
var _hall_t := 0.0

func _update_hall_gi(dt: float) -> void:
	_hall_t -= dt
	if _hall_t > 0.0 or not hall_gi_enabled or laws == null or laws.archetype != "poolrooms":
		return
	_hall_t = 0.5
	var span: float = Level0Gen.CELLS * Level0Gen.CELL
	var pc := _player_chunk()
	var cv := loaded.get("%d,%d" % [pc.x, pc.y]) as ChunkView
	if cv == null:
		return
	var lp := player.position - cv.position
	for cell in cv.pool_cells:
		var x0 := float(cell["x0"]); var z0 := float(cell["z0"])
		if lp.x < x0 or lp.x >= x0 + 24.0 or lp.z < z0 or lp.z >= z0 + 24.0:
			continue
		if int(cell.get("fam", 0)) != 3 and not str(cell.get("id", "")) in HALL_GI_KEY_ROOMS:
			return
		if not bool(cell.get("lit", true)):
			return
		var key := "%s:%d,%d" % [cur_level, int(cell["gx"]), int(cell["gz"])]
		for e in _hall_gi:
			if e["key"] == key and is_instance_valid(e["node"]):
				return
		var h := float(cell.get("h", 8.0))
		var vg := VoxelGI.new()
		vg.subdiv = VoxelGI.SUBDIV_64
		vg.size = Vector3(24.0, h + 1.0, 24.0)
		vg.position = Vector3(x0 + 12.0, (h + 1.0) * 0.5 - 0.6, z0 + 12.0)
		vg.data = VoxelGIData.new()
		cv.add_child(vg)
		# 2,4 : rebond du carrelage blanc (albedo ~0,85) ; mesure R14 (luminance moyenne) :
		# sans GI 88, 1,1 -> 108, 2,6 -> 124, 8 -> 150 (delave). A 1,1, piliers et murs a contre-jour
		# restaient gris, loin du « tout blanc » des Dream Pools
		vg.data.energy = 2.4
		vg.data.propagation = 0.7
		vg.data.normal_bias = 0.6
		vg.bake(cv)
		_hall_gi.append({"key": key, "node": vg})
		while _hall_gi.size() > 2:
			var old: Dictionary = _hall_gi.pop_front()
			if is_instance_valid(old["node"]):
				(old["node"] as Node).queue_free()
		return

func _update_pool_motion(dt: float) -> void:
	var pc := _player_chunk()
	var cv := loaded.get("%d,%d" % [pc.x, pc.y]) as ChunkView
	if cv == null:
		return
	var lp := player.position - cv.position
	if float(player.get("water_sub")) > 0.15:
		for cz in cv.current_zones:
			if Rect2(float(cz["x"]), float(cz["z"]), float(cz["w"]), float(cz["d"])).has_point(Vector2(lp.x, lp.z)):
				var flow := Vector3(float(cz["vx"]), 0.0, float(cz["vz"]))
				player.velocity += flow * 1.6 * dt
				player.position += flow * dt * 0.55
				break
	var fwd := Input.is_action_pressed("move_forward") or Input.is_physical_key_pressed(KEY_W) or Input.is_key_pressed(KEY_Z) or Input.is_key_pressed(KEY_UP)
	for cl in cv.climb_zones:
		var d := Vector2(lp.x - float(cl["x"]), lp.z - float(cl["z"])).length()
		if d < 0.75 and lp.y > float(cl["y0"]) - 1.4 and lp.y < float(cl["y1"]):
			if fwd:
				player.velocity.y = 2.3
				if lp.y > float(cl["y1"]) - 1.0:
					player.velocity.x = float(cl["nx"]) * 2.0
					player.velocity.z = float(cl["nz"]) * 2.0
			elif player.velocity.y < -0.5:
				player.velocity.y = -0.5   # on reste agrippe a l'echelle
			break

func _step_phenomena(dt: float) -> void:
	if laws == null:
		return
	if laws.has_phenomenon("blackout_cycle"):
		_blackout_timer -= dt
		if _blackout_timer <= 0.0:
			_blackout_active = not _blackout_active
			_blackout_timer = randf_range(14.0, 22.0) if _blackout_active else randf_range(50.0, 85.0)
			var mult := 0.02 if _blackout_active else 1.0
			for cv in loaded.values():
				(cv as ChunkView).set_blackout_factor(mult)
			if mats != null and mats.panel_on != null:
				mats.panel_on.emission_energy_multiplier = 0.05 if _blackout_active else 3.4
			audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("distant_thud_0.wav", false), player.position + Vector3(0, 3, 0), -6.0, 0.7, 30.0)
	elif _blackout_active:
		_blackout_active = false

	if laws.has_phenomenon("steam_heatwave"):
		player.thirst = clampf(player.thirst + dt * 0.0018, 0.0, 1.0)
		player.fatigue = clampf(player.fatigue + dt * 0.0008, 0.0, 1.0)

	if laws.has_phenomenon("subterranean_tremor"):
		_tremor_timer -= dt
		if _tremor_timer <= 0.0:
			_tremor_timer = randf_range(18.0, 36.0)
			player._land_dip = 0.08
			audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("distant_thud_1.wav", false), player.position + Vector3(randf_range(-10, 10), 2, randf_range(-10, 10)), -4.0, 0.65, 40.0)

	if laws.has_phenomenon("pool_serenity"):
		player.sanity = clampf(player.sanity + dt * 0.006, 0.0, 1.0)

const SIM_MIN_PER_SEC: float = 1.0  # 1 s reelle = 1 min in-game (rattrapage observable)

func _now_min() -> float:
	return float(store.player.get("minutes", 0.0))

# L'univers SE SOUVIENT : a la sortie d'un niveau, l'etat vivant des entites (alerte,
# position, espece) est fige en differences, horodate. Rien n'est "en pause" : le temps
# passe pendant l'absence fera retomber l'alerte (catch_up au retour).
func _remember_entities(level: String) -> void:
	if agents_sim == null:
		return
	var now := _now_min()
	var mem := store.memory_for(level)
	for a in agents_sim.agents:
		var id := str(int(a["id"]))
		var rec: Dictionary = mem.get(id, {})
		rec["alert"] = float(a.get("alert", 0.0))
		rec["last"] = now
		rec["px"] = float((a["pos"] as Vector2).x)
		rec["pz"] = float((a["pos"] as Vector2).y)
		rec["species"] = str(a.get("species", "Skin-Stealer"))
		# dernier endroit ou elle t'a repere : elle continuera d'y aller hors-champ
		var tgt: Vector2 = a.get("target", a["pos"])
		rec["tx"] = tgt.x
		rec["tz"] = tgt.y
		rec["dead"] = rec.get("dead", false)
		mem[id] = rec
	store.level_seen[level] = now
	store.save()

# Au retour, le temps ecoule hors-champ est applique (l'alerte a diminue), puis les
# entites encore agitees sont REINJECTEES a l'identique : celle qui te traquait te
# traque encore si tu reviens vite, s'est calmee si tu es parti longtemps.
func _restore_entities(level: String) -> void:
	if agents_sim == null:
		return
	var mem := store.memory_for(level)
	if mem.is_empty():
		return
	var before := {}
	if _sim_run_s > 0.0:
		for id0 in mem.keys():
			before[id0] = [float(mem[id0].get("alert", 0.0)), _now_min() - float(mem[id0].get("last", _now_min())), Vector2(float(mem[id0].get("px", 0.0)), float(mem[id0].get("pz", 0.0))), Vector2(float(mem[id0].get("tx", 0.0)), float(mem[id0].get("tz", 0.0)))]
	LevelMemory.catch_up(mem, _now_min())
	if _sim_run_s > 0.0:
		for id1 in before.keys():
			var b: Array = before[id1]
			var theo := float(b[0]) * pow(0.5, float(b[1]) / LevelMemory.ALERT_HALFLIFE_MIN)
			print("SIMRUN RESTAURE entite %s : alerte au depart=%.3f, absence=%.1f min, alerte au retour=%.3f (theorie %.3f)" % [str(id1), float(b[0]), float(b[1]), float(mem[id1].get("alert", 0.0)), theo])
			var p1 := Vector2(float(mem[id1].get("px", 0.0)), float(mem[id1].get("pz", 0.0)))
			print("SIMRUN DEPLACEMENT entite %s : distance a la cible avant=%.1f m, apres=%.1f m (marche hors-champ %.1f m)" % [str(id1), (b[2] as Vector2).distance_to(b[3]), p1.distance_to(b[3]), (b[2] as Vector2).distance_to(p1)])
	var restored := 0
	for id in mem.keys():
		if restored >= 3:
			break
		var rec: Dictionary = mem[id]
		if rec.get("dead", false):
			continue
		var alert := float(rec.get("alert", 0.0))
		if alert <= 0.08:
			continue  # calmee et partie : se fond dans les apparitions ambiantes
		agents_sim.agents.append({
			"id": int(str(id).to_int()),
			"name": str(rec.get("species", "Skin-Stealer")),
			"species": str(rec.get("species", "Skin-Stealer")),
			"pos": Vector2(float(rec.get("px", 0.0)), float(rec.get("pz", 0.0))),
			"dir": Vector2(1, 0),
			"state": "investigate" if alert > 0.18 else "patrol",
			"speed": 1.32 if alert > 0.18 else 0.78,
			"alert": alert,
			"target": Vector2(float(rec.get("tx", rec.get("px", 0.0))), float(rec.get("tz", rec.get("pz", 0.0)))),
			"phase": 0.0,
		})
		restored += 1

# Verification runtime : chaque entite presente doit provenir de la population
# hors-champ ; on quitte le niveau (entites alertees), on s'absente, on revient, et on
# mesure ce dont le niveau s'est souvenu et comment le temps ecoule l'a change.
func _step_sim_run(dt: float) -> void:
	_sim_t += dt
	if _sim_home == "":
		_sim_home = cur_level
	var now := _now_min()
	if agents_sim != null and not _in_transition:
		var pxz := Vector2(player.position.x, player.position.z)
		var pop_ids := {}
		for e in agents_sim.population.near(pxz, 220.0, now):
			pop_ids[str(e["id"])] = true
		for a in agents_sim.agents:
			var pid := str(a.get("pop_id", ""))
			if pid == "":
				continue  # entite restauree depuis la memoire (id numerique)
			_sim_checks += 1
			_sim_seen[pid] = true
			if not pop_ids.has(pid):
				_sim_mismatch += 1
	_sim_log_t -= dt
	if _sim_log_t <= 0.0:
		_sim_log_t = 2.0
		var lst: Array = []
		if agents_sim != null:
			for a in agents_sim.agents:
				lst.append("%s(%s,a=%.2f)" % [str(a.get("pop_id", "mem:" + str(a["id"]))), str(a["species"]), float(a["alert"])])
		print("SIMRUN t=%.1fs min=%.1f niveau=%s entites=%d %s" % [_sim_t, now, cur_level, lst.size(), str(lst)])
	match _sim_phase:
		0:
			if _sim_t >= 12.0 and agents_sim != null:
				# les entites presentes ont repere le joueur : il s'enfuit vers un autre niveau
				for a in agents_sim.agents:
					a["alert"] = 0.9
					_sim_leave[str(int(a["id"]))] = 0.9
				print("SIMRUN DEPART: ", _sim_leave.size(), " entites alertees laissees derriere au niveau ", cur_level)
				transition_to_level("2" if _sim_home != "2" else "1")
				_sim_phase = 1
		1:
			if _sim_t >= 18.0 and not _in_transition:
				store.player["minutes"] = now + _sim_away_min
				print("SIMRUN ABSENCE: +%.0f min passees ailleurs" % _sim_away_min)
				transition_to_level(_sim_home)
				_sim_phase = 2
		2:
			if _sim_t >= 21.0 and not _in_transition and agents_sim != null:
				for a in agents_sim.agents:
					var k := str(int(a["id"]))
					if _sim_leave.has(k):
						_sim_restored[k] = float(a["alert"])
				print("SIMRUN RETOUR: ", _sim_restored.size(), "/", _sim_leave.size(), " entites retrouvees : ", _sim_restored)
				_sim_phase = 3
		3:
			if _sim_t >= _sim_run_s:
				var expect := 0.9 * pow(0.5, _sim_away_min / LevelMemory.ALERT_HALFLIFE_MIN)
				print("SIMRUN BILAN: verifs=%d incoherences=%d entites_rencontrees=%d retrouvees=%d/%d alerte_attendue=%.3f" % [_sim_checks, _sim_mismatch, _sim_seen.size(), _sim_restored.size(), _sim_leave.size(), expect])
				get_tree().quit()

func _step_entities(dt: float) -> void:
	if agents_sim == null:
		return
	# dans un volume cache (y >= 52 m) : les entites de la surface ne voient ni ne suivent
	if canon != null and canon.in_pocket():
		return
	store.player["minutes"] = _now_min() + dt * SIM_MIN_PER_SEC
	var pxz := Vector2(player.position.x, player.position.z)
	var fwd3 := -player.global_transform.basis.z
	var pfwd := Vector2(fwd3.x, fwd3.z).normalized()
	_agent_spawn_timer -= dt
	if _agent_spawn_timer <= 0.0:
		_agent_spawn_timer = 3.5
		agents_sim.ensure_near(pxz, 3, _now_min())

	var prev_positions := {}
	_wp_timer -= dt
	var recompute := _wp_timer <= 0.0
	if recompute:
		_wp_timer = 0.3
	for a0 in agents_sim.agents:
		# jamais d'entite coincee dans un mur (population placee sans connaitre le decor)
		if nav.ready and not a0.get("snapped", false):
			a0["pos"] = nav.nearest_free(a0["pos"], 12)
			a0["target"] = a0["pos"]
			a0["snapped"] = true
		prev_positions[int(a0["id"])] = a0["pos"]
		if recompute and nav.ready:
			var apos: Vector2 = a0["pos"]
			var d := apos.distance_to(pxz)
			# VUE : regard bloque par les murs (ligne de vue sur la grille reelle)
			a0["sees"] = d < 30.0 and nav.line_free(apos, pxz)
			# destination de patrouille toujours dans un espace praticable
			if not nav.is_free(a0["target"]):
				a0["target"] = nav.nearest_free(a0["target"], 10)
			a0["wp"] = nav.next_waypoint(apos, a0["target"])

	var threat := agents_sim.step(dt, pxz, pfwd, player.noise_emitted, player.flashlight_on, _blackout_active)
	if threat > 0.05:
		player.sanity = clampf(player.sanity - threat * dt * 0.035, 0.0, 1.0)

	var space := get_world_3d().direct_space_state
	var alive := {}
	for a in agents_sim.agents:
		var eid: int = int(a["id"])
		alive[eid] = true
		var old_p: Vector2 = prev_positions.get(eid, a["pos"])
		var new_p: Vector2 = a["pos"]

		# Garde physique : le CORPS (sphere 0,32 m) est balaye le long du deplacement ;
		# il s'arrete au contact et glisse le long du mur. Impossible de traverser.
		if space != null and old_p.distance_squared_to(new_p) > 0.00001:
			new_p = _entity_sweep(space, old_p, new_p, a)
			a["pos"] = new_p

		var ev := entity_nodes.get(eid) as BkrEntityVisual
		if ev == null:
			ev = BkrEntityVisual.create(str(a["species"]), float(a.get("phase", 0.0)), not shot_mode)
			add_child(ev)
			entity_nodes[eid] = ev
		var adir: Vector2 = a["dir"]
		var wpos := Vector3(new_p.x, _ground_y(space, new_p, float(a.get("gy", 0.0))), new_p.y)
		a["gy"] = wpos.y
		ev.sync_state(wpos, adir, float(a["speed"]), float(a["alert"]), str(a["state"]), player.position + Vector3(0, 1.5, 0), dt)

	for eid in entity_nodes.keys():
		if not alive.has(eid):
			entity_nodes[eid].queue_free()
			entity_nodes.erase(eid)

	# Verification de capture letale (sans mur entre l'entite et le joueur !)
	if not agents_sim.caught_agent.is_empty() and not _dying and not _in_transition:
		var cpos2: Vector2 = agents_sim.caught_agent["pos"]
		if cpos2.distance_to(pxz) < 1.32:
			var clear_los := true
			if nav.ready:
				clear_los = nav.line_free(cpos2, pxz) or cpos2.distance_to(pxz) < 0.9
			elif space != null:
				var qlos := PhysicsRayQueryParameters3D.create(
					Vector3(cpos2.x, maxf(1.3, laws.water_height + 1.2), cpos2.y),
					player.cam.global_position
				)
				qlos.exclude = [player.get_rid()]
				clear_los = space.intersect_ray(qlos).is_empty()
			if clear_los:
				_trigger_entity_death(agents_sim.caught_agent)

var _sweep_shape: SphereShape3D = null

# balayage de sphere : avance jusqu'au contact, puis essaie de glisser le long de l'obstacle
func _entity_sweep(space: PhysicsDirectSpaceState3D, old_p: Vector2, new_p: Vector2, a: Dictionary) -> Vector2:
	if _sweep_shape == null:
		_sweep_shape = SphereShape3D.new()
		_sweep_shape.radius = 0.32
	var gy := float(a.get("gy", 0.0))
	var y := gy + 1.05
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _sweep_shape
	q.exclude = [player.get_rid()]
	var motion := Vector3(new_p.x - old_p.x, 0.0, new_p.y - old_p.y)
	q.transform = Transform3D(Basis(), Vector3(old_p.x, y, old_p.y))
	q.motion = motion
	var res := space.cast_motion(q)
	if res.size() == 2 and float(res[0]) >= 0.999:
		return new_p
	var safe := float(res[0]) if res.size() == 2 else 0.0
	var p := old_p + Vector2(motion.x, motion.z) * safe * 0.95
	# glissement : on retente les composantes x puis z separement
	for comp in [Vector3(motion.x, 0, 0), Vector3(0, 0, motion.z)]:
		if comp.length_squared() < 1e-8:
			continue
		q.transform = Transform3D(Basis(), Vector3(p.x, y, p.y))
		q.motion = comp * (1.0 - safe)
		var r2 := space.cast_motion(q)
		if r2.size() == 2:
			p += Vector2(comp.x, comp.z) * (1.0 - safe) * float(r2[0]) * 0.95
	return p

# hauteur du sol sous une entite (suit escaliers, fosses, reliefs)
func _ground_y(space: PhysicsDirectSpaceState3D, p: Vector2, prev: float) -> float:
	if space == null:
		return prev
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, prev + 1.4, p.y), Vector3(p.x, prev - 3.0, p.y))
	q.exclude = [player.get_rid()]
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return prev
	return (hit["position"] as Vector3).y

func _trigger_entity_death(agent: Dictionary) -> void:
	_dying = true
	_death_t = 0.0
	_death_eid = int(agent.get("id", -1))
	player.menu_locked = true
	var apos: Vector2 = agent["pos"]
	_death_look_pos = Vector3(apos.x, maxf(1.65, laws.water_height + 1.55), apos.y)
	_play_fx_2d("entity_attack.wav", -1.5, randf_range(0.95, 1.04))
	if _post_mat != null:
		_post_mat.set_shader_parameter("reality_warp", 1.0)
		_post_mat.set_shader_parameter("sanity_level", 0.0)

func _step_death_sequence(dt: float) -> void:
	_death_t += dt
	# Arrachement visuel violent du regard vers le visage de l'entite avant la coupure bande !
	var cam_d := player.get_node_or_null("Camera3D") as Camera3D
	if cam_d != null:
		var cur_xform: Transform3D = cam_d.global_transform
		var desired: Transform3D = cur_xform.looking_at(_death_look_pos, Vector3.UP)
		cam_d.global_transform.basis = cur_xform.basis.slerp(desired.basis, clampf(16.0 * dt, 0.0, 1.0))
		cam_d.rotation.z = sin(_death_t * 48.0) * 0.16
	# l'entite se jette sur toi : elle remplit le champ de vision, a 0,6 m du visage
	var ev_d := entity_nodes.get(_death_eid) as BkrEntityVisual
	if ev_d != null and cam_d != null:
		var fw := -cam_d.global_transform.basis.z
		var lunge := clampf(_death_t / 0.35, 0.0, 1.0)
		var face := cam_d.global_position + fw * lerpf(1.3, 0.55, lunge)
		ev_d.global_position = Vector3(face.x, face.y - 1.55, face.z) + Vector3(randf_range(-0.03, 0.03), randf_range(-0.03, 0.03), 0.0)
		ev_d.look_at(Vector3(cam_d.global_position.x, ev_d.global_position.y, cam_d.global_position.z), Vector3.UP)
		_death_look_pos = face
	if _trans_mat != null:
		_trans_mat.set_shader_parameter("intensity", clampf((_death_t - 0.9) * 1.6, 0.0, 1.0))
		_trans_mat.set_shader_parameter("progress", clampf((_death_t - 0.9) * 0.6, 0.0, 0.45))
	if _post_mat != null:
		_post_mat.set_shader_parameter("reality_warp", 1.0 + sin(_death_t * 60.0) * 0.5)
	if _death_t >= 1.55:
		player.sanity = 0.88
		player.thirst = 0.15
		player.fatigue = 0.15
		if cam_d != null:
			cam_d.rotation.z = 0.0
		store.player["deaths"] = int(store.player.get("deaths", 0)) + 1
		transition_to_level(cur_level, "VOUS ÊTES MORT   —   SUJET PERDU  (mort n°%d)" % int(store.player["deaths"]))

func _update_nearest_interactable() -> void:
	nearest_prompt = ""
	_nearest_item = {}
	var pc := _player_chunk()
	var best_d := 2.35
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var key := "%d,%d" % [pc.x + dx, pc.y + dy]
			var cv := loaded.get(key) as ChunkView
			if cv == null: continue
			for it in cv.interactables:
				var wpos: Vector3 = cv.position + (it["pos"] as Vector3)
				var d := player.position.distance_to(wpos)
				if d < best_d:
					best_d = d
					_nearest_item = it
					_nearest_chunk_key = key
	if not _nearest_item.is_empty():
		match str(_nearest_item["kind"]):
			"door": nearest_prompt = "E  —  Fermer" if _nearest_item["open"] else "E  —  Ouvrir"
			"exit_door": nearest_prompt = "E  —  Pousser la porte de seuil"
			"almond_water": nearest_prompt = "E  —  Eau d'Amande"
			"crate": nearest_prompt = "E  —  Fouiller la caisse"
			"battery": nearest_prompt = "E  —  Pile lithium"

func _interact_nearest() -> void:
	if _nearest_item.is_empty():
		return
	var kind := str(_nearest_item["kind"])
	var cv := loaded.get(_nearest_chunk_key) as ChunkView
	var wpos: Vector3 = (cv.position if cv != null else Vector3.ZERO) + (_nearest_item["pos"] as Vector3)

	match kind:
		"door":
			var is_open: bool = not bool(_nearest_item["open"])
			_nearest_item["open"] = is_open
			_nearest_item["target_yaw"] = deg_to_rad(88.0 if is_open else 0.0)
			var col := _nearest_item["col"] as CollisionShape3D
			if col != null:
				col.disabled = is_open
			_nav_dirty = true
			_refresh_nav()
			player.trigger_hand_gesture("door_push")
			# vrais enregistrements selon le TYPE de porte (lie a l'endroit) :
			# metal (industriel, entrepot, Poolrooms), bois (bureaux, hotel), grincement parfois
			var metal := laws.archetype in ["pipe_corridors", "electrical_brick", "concrete_warehouse", "lights_out", "poolrooms"]
			var fam := ("door_metal_open" if metal else "door_wood_open") if is_open else ("door_metal_close" if metal else "door_wood_close")
			var snd := BkrAudioSynth.real(fam)
			if snd == null:
				snd = BkrAudioSynth.load_wav("door_open.wav" if is_open else "door_close.wav", false)
			var vdb := -4.5 if metal else -6.5
			audio_eng.play_3d_oneshot(snd, wpos, vdb, randf_range(0.95, 1.05), 22.0 if metal else 18.0)
			# vieilles portes de bois des bureaux / de l'hotel : grincement 1 fois sur 3
			if is_open and not metal and randf() < 0.33:
				audio_eng.play_3d_oneshot(BkrAudioSynth.real("door_creak"), wpos, -9.0, randf_range(0.9, 1.05), 16.0)
		"exit_door":
			_nearest_item["open"] = true
			_nearest_item["target_yaw"] = deg_to_rad(52.0)
			player.trigger_hand_gesture("door_push")
			var xs := BkrAudioSynth.real("door_metal_slam")
			audio_eng.play_3d_oneshot(xs if xs != null else BkrAudioSynth.load_wav("door_heavy_metal.wav", false), wpos, -3.5, 0.92, 26.0)
			_pending_exit_t = 0.26
		"almond_water":
			player.almond_count += 1
			player.trigger_hand_gesture("pickup")
			_play_fx_2d("ui_hover.wav", -9.0, 0.85)
			_consume_chunk_item(_nearest_chunk_key, _nearest_item)
			_notify("Eau d'Amande récupérée  (H pour boire)")
		"battery":
			player.battery = 1.0
			player.trigger_hand_gesture("pickup")
			_play_fx_2d("flashlight_click.wav", -8.0, 0.90)
			_consume_chunk_item(_nearest_chunk_key, _nearest_item)
			_notify("Pile lithium insérée — Lampe 100%")
		"crate":
			player.almond_count += 1
			player.battery = clampf(player.battery + 0.5, 0.0, 1.0)
			player.trigger_hand_gesture("pickup")
			_play_fx_2d("door_close.wav", -9.0, 1.18)
			_consume_chunk_item(_nearest_chunk_key, _nearest_item)
			_notify("Caisse M.E.G. : +1 Eau d'Amande, +50% Pile")
		_:
			# Butin canonique du wiki (sel de feu, silence liquide, rations royales,
			# douleur liquide, sang de vie, note...) -> inventaire persistant.
			if Items.has(kind):
				store.add_to_inventory(kind, 1)
				player.trigger_hand_gesture("pickup")
				_play_fx_2d("ui_hover.wav", -9.0, 0.9)
				_consume_chunk_item(_nearest_chunk_key, _nearest_item)
				var verbe := " ramassé" if Items.is_consumable(kind) else " trouvé"
				_notify(Items.display_name(kind) + verbe + "  (R pour utiliser)")

func _consume_chunk_item(ckey: String, item: Dictionary) -> void:
	var n := item.get("node") as Node3D
	if n != null:
		n.queue_free()
	var cv := loaded.get(ckey) as ChunkView
	if cv != null:
		cv.interactables.erase(item)
	var parts := ckey.split(",")
	if parts.size() == 2:
		store.record(cur_level, int(parts[0]), int(parts[1]), {"consumed": str(item["id"])})
		store.save()

func _use_inventory_item() -> void:
	# Consomme le meilleur objet porte (ordre d'utilite canonique) et applique ses
	# effets aux besoins du joueur. Les besoins persistent dans la sauvegarde.
	for kind in Items.USE_ORDER:
		if store.inventory_count(kind) <= 0:
			continue
		store.use_from_inventory(kind)
		var fx := Items.effects_of(kind)
		for need in fx:
			var cur := float(store.player.get(need, 0.0 if need != "sanity" else 1.0))
			store.player[need] = clampf(cur + float(fx[need]), 0.0, 1.0)
		store.save()
		player.trigger_hand_gesture("pickup")
		_play_fx_2d("almond_drink.wav", -6.0, 1.0)
		_notify(Items.display_name(kind) + " consommé")
		return
	_notify("Inventaire vide")

func _update_player_damp() -> void:
	var pc := _player_chunk()
	var key := "%d,%d" % [pc.x, pc.y]
	var cv := loaded.get(key) as ChunkView
	if cv == null:
		player.on_damp = false
		return
	var span: float = Level0Gen.CELLS * Level0Gen.CELL
	var lx := player.position.x - pc.x * span
	var lz := player.position.z - pc.y * span
	for d in cv.damp_zones:
		var dv: Vector3 = d
		var dx: float = lx - dv.x
		var dz: float = lz - dv.y
		if dx * dx + dz * dz <= dv.z * dv.z:
			player.on_damp = true
			return
	player.on_damp = false

func _try_noclip() -> void:
	if not noclip_ready:
		_notify("La paroi est parfaitement solide ici.", 2.0)
		return
	var target := _pick_exit()
	if target == "":
		return
	audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("noclip_tear.wav", false), player.position, -4.0, 1.0, 30.0)
	transition_to_level(target)

func _pick_exit() -> String:
	var exits := graph.exits_of(cur_level)
	if cur_level == "0" and graph.has_level("1"):
		return "1"
	if exits.size() > 0:
		var idx := posmod(int(player.position.x + player.position.z), exits.size())
		var cand := str(exits[idx]["to"])
		if graph.has_level(cand) and cand != cur_level:
			return cand
	for e in exits:
		if graph.has_level(str(e["to"])) and str(e["to"]) != cur_level:
			return str(e["to"])
	return "1" if graph.has_level("1") else "0"

# niveau "improbable" : n'importe lequel des 616, pas forcement relie a celui-ci
func _pick_improbable() -> String:
	var keys: Array = graph.levels.keys()
	for _i in 12:
		var k := str(keys[randi() % keys.size()])
		if k != cur_level and graph.has_level(k):
			return k
	return _pick_exit()

# escaliers qui traversent le plafond, toboggans qui avalent
var _stair_loops: int = 0
func stair_exit_threshold() -> int:
	return 94 if cur_level == "922" else 12

# Porte de sortie du palier ouest (cage 19..29 x 20..28 de GrammarGen._g_stairwell),
# a l'etage de la premiere boucle : seule porte valide de la cage, a sens unique.
func _spawn_stair_exit(cv: ChunkView) -> void:
	var lp := Vector3(19.22, 4.0, 24.0)
	var door := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = Vector3(0.06, 2.1, 0.95)
	door.mesh = bm
	door.material_override = mats.exit_door_mat if mats.exit_door_mat != null else mats.door_mat
	door.position = lp + Vector3(0.0, 1.05, 0.0)
	cv.add_child(door)
	var exit_lbl := Label3D.new()
	exit_lbl.text = "EXIT"; exit_lbl.modulate = Color(1.0, 0.15, 0.1); exit_lbl.font_size = 48; exit_lbl.pixel_size = 0.004
	exit_lbl.position = lp + Vector3(0.05, 2.35, 0.0); exit_lbl.rotation.y = PI * 0.5
	cv.add_child(exit_lbl)
	cv.interactables.append({"kind": "canon_loop_exit", "pos": lp + Vector3(0.4, 1.0, 0.0), "node": door,
		"pocket": {"type": "stair", "count": 1, "n": 1}})
	_notify("Une porte vient d'apparaître sur le palier. Étage %d." % _stair_loops, 4.0)
func _check_portals() -> bool:
	if _in_transition:
		return false
	var cv := loaded.get("%d,%d" % [_player_chunk().x, _player_chunk().y]) as ChunkView
	if cv == null or cv.portals.is_empty():
		return false
	for pt in cv.portals:
		var c := Vector2(cv.position.x + float(pt["x"]), cv.position.z + float(pt["z"]))
		if Vector2(player.position.x, player.position.z).distance_to(c) < float(pt["r"]) and player.position.y > float(pt["y"]):
			var pk := str(pt["kind"])
			if pk == "pool_spiral":
				# colimacon sans fin des Poolrooms (rapport 2.4, redirection hors champ) : un tour plus
				# bas, la cage est identique ; le joueur monte indefiniment
				player.position.y -= float(pt.get("drop", 2.72))
				return false
			if pk == "exit":
				audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("noclip_tear.wav", false), player.position, -4.0, 1.0, 20.0)
				transition_to_level(_pick_exit(), "L'ASCENSEUR S'OUVRE SUR UN AUTRE NIVEAU.")
				return true
			if pk == "loop":
				# escalier sans fin (L922 / L54, regle 12) : la cage se repete tous les 4 m ;
				# floorIndex +1 a chaque traversee. La porte de sortie valide n'apparait qu'au
				# seuil : 12 etages en exploration, 94 en mode Level 922.
				if _stair_loops >= stair_exit_threshold():
					return false   # la porte est la : la cage ne boucle plus
				player.position.y -= float(pt.get("drop", 4.0))
				_stair_loops += 1
				# unstable no-clip (rapport 3.1) : trebucher en devalant l'escalier peut projeter
				# vers le Level 834 (absent : niveau improbable)
				if (Input.is_action_pressed("sprint") or Input.is_key_pressed(KEY_SHIFT)) and randf() < 0.03:
					audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("noclip_tear.wav", false), player.position, -4.0, 0.8, 20.0)
					transition_to_level("834" if graph.has_level("834") else _pick_improbable(), "VOUS TRÉBUCHEZ DANS L'ESCALIER... ET VOUS NE TOMBEZ PAS OÙ PRÉVU.")
					return true
				if _stair_loops >= stair_exit_threshold():
					_spawn_stair_exit(cv)
				return false
			audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("noclip_tear.wav", false), player.position, -2.0, 0.9, 30.0)
			var msg := "VOUS AVEZ TRAVERSÉ LE PLAFOND..." if pk == "ceiling" else ("CETTE PORTE NE MENAIT PAS OÙ VOUS CROYIEZ..." if pk == "door" else "LE TOBOGGAN VOUS A AVALÉ...")
			transition_to_level(_pick_improbable(), msg)
			return true
	return false

# n'importe quel mur peut ceder : pousser longtemps contre un mur donne une petite chance de no-clip
var _push_any_t: float = 0.0
func _step_random_noclip(dt: float) -> void:
	if _in_transition or noclip_ready:
		return
	if cur_level == "16-id":
		return   # Silent Ascent : l'hotel abandonne est la seule sortie (wiki)
	# Regles Gemini (8, no-clip) :
	#  - Stable : une zone sure tous les 400-700 m de parcours (le prochain mur pousse cede, vers la sortie canon)
	#  - Unstable : 1-3 % par EVENEMENT contextuel (poussee soutenue contre un mur, flaque)
	#  - Erratic : 0,05 % par minute, spontane
	var hv := Vector2(player.velocity.x, player.velocity.z)
	_nc_dist += hv.length() * dt
	if _nc_goal <= 0.0:
		_nc_goal = randf_range(400.0, 700.0)
	var pushing := player.is_on_wall() and hv.length() > 0.5
	if pushing:
		_push_any_t += dt
		if _push_any_t > 1.2 and not _push_event_done:
			_push_event_done = true   # un evenement par poussee
			if _nc_dist >= _nc_goal:
				_nc_dist = 0.0; _nc_goal = randf_range(400.0, 700.0)
				_noclip_now(_pick_exit(), "NO-CLIP : CE MUR N'ÉTAIT PAS SOLIDE...")
				return
			if randf() < 0.02:
				_noclip_now(_pick_improbable() if randf() < 0.3 else _pick_exit(), "NO-CLIP : LA RÉALITÉ A CÉDÉ...")
				return
	else:
		_push_any_t = 0.0
		_push_event_done = false
	# flaque : evenement a l'entree dans la zone humide
	var in_damp := false
	var pc := _player_chunk()
	var cv := loaded.get("%d,%d" % [pc.x, pc.y]) as ChunkView
	if cv != null:
		for dz: Vector3 in cv.damp_zones:
			if Vector2(player.position.x - cv.position.x - dz.x, player.position.z - cv.position.z - dz.y).length() < dz.z:
				in_damp = true
	if in_damp and not _was_in_damp and randf() < 0.02:
		_noclip_now(_pick_exit(), "NO-CLIP : LA FLAQUE VOUS A ENGLOUTI...")
		return
	_was_in_damp = in_damp
	if randf() < 0.0005 * dt / 60.0:
		_noclip_now(_pick_improbable(), "NO-CLIP SPONTANÉ...")

# Bourdonnement (Gemini 8) : en Level 0, 1 % par minute d'une montee a saturation de 3 s
# suivie d'un silence absolu de 6 a 12 s.
var _hum_phase := 0      # 0 normal, 1 surtension, 2 silence
var _hum_t := 0.0
func _step_hum_surge(dt: float) -> void:
	var bus := AudioServer.get_bus_index("Master")
	match _hum_phase:
		0:
			if cur_level == "0" and not _in_transition and randf() < 0.01 * dt / 60.0:
				_hum_phase = 1; _hum_t = 3.0
		1:
			_hum_t -= dt
			AudioServer.set_bus_volume_db(bus, lerpf(9.0, 0.0, clampf(_hum_t / 3.0, 0.0, 1.0)))
			if _hum_t <= 0.0:
				_hum_phase = 2; _hum_t = randf_range(6.0, 12.0)
				AudioServer.set_bus_mute(bus, true)
		2:
			_hum_t -= dt
			if _hum_t <= 0.0 or _in_transition:
				_hum_phase = 0
				AudioServer.set_bus_mute(bus, false)
				AudioServer.set_bus_volume_db(bus, 0.0)

# Cycles de blackout (Gemini 8) en Level 1 / 141 : toutes les 8-15 min, rayon 40-80 m,
# duree 45-120 s, precede de 5 s de scintillement.
var _bo_next := -1.0
var _bo_t := 0.0
var _bo_phase := 0       # 0 attente, 1 pre-scintillement, 2 noir
var _bo_center := Vector3.ZERO
var _bo_r := 60.0
var _bo_lights: Array = []
func _step_blackout_cycle(dt: float) -> void:
	if not (cur_level in ["1", "141"]):
		if _bo_phase != 0: _bo_restore()
		return
	if _bo_next < 0.0:
		_bo_next = randf_range(480.0, 900.0)
	match _bo_phase:
		0:
			_bo_next -= dt
			if _bo_next <= 0.0:
				_bo_phase = 1; _bo_t = 5.0
				_bo_center = player.position; _bo_r = randf_range(40.0, 80.0)
				# vacillement SONORE + lumineux de 5 s : ballasts qui claquent et bourdonnement qui grésille
				for k in 3:
					var sp := _bo_center + Vector3(randf_range(-12.0, 12.0), 2.6, randf_range(-12.0, 12.0))
					audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("canon_ballast_clack.wav", false), sp, -6.0, randf_range(0.85, 1.1), 30.0)
				var bz := BkrAudioSynth.load_wav("real/neon_buzz_0.wav", false)   # non boucle : one-shot
				if bz != null:
					audio_eng.play_3d_oneshot(bz, _bo_center + Vector3(0, 2.6, 0), -8.0, 1.0, 40.0)
				_bo_lights.clear()
				for cv in loaded.values():
					for l in (cv as Node).find_children("*", "Light3D", true, false):
						if (l as Light3D).global_position.distance_to(_bo_center) < _bo_r:
							_bo_lights.append([l, (l as Light3D).light_energy])
		1:
			_bo_t -= dt
			for e in _bo_lights:
				if is_instance_valid(e[0]):
					(e[0] as Light3D).light_energy = float(e[1]) * (0.0 if randf() < 0.45 else 1.0)
			if _bo_t <= 0.0:
				_bo_phase = 2; _bo_t = randf_range(45.0, 120.0)
				for e in _bo_lights:
					if is_instance_valid(e[0]): (e[0] as Light3D).light_energy = 0.0
		2:
			_bo_t -= dt
			if _bo_t <= 0.0:
				_bo_restore()

func _bo_restore() -> void:
	for e in _bo_lights:
		if is_instance_valid(e[0]): (e[0] as Light3D).light_energy = float(e[1])
	_bo_lights.clear(); _bo_phase = 0; _bo_next = randf_range(480.0, 900.0)

var _nc_dist := 0.0
var _nc_goal := 0.0
var _push_event_done := false
var _was_in_damp := false

func _noclip_now(dst: String, msg: String) -> void:
	audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("noclip_tear.wav", false), player.position, -3.0, 1.1, 30.0)
	transition_to_level(dst, msg)

func _pick_exit_by_fall() -> String:
	# Chuter dans un puits / gouffre Pitfalls mene aux niveaux profonds ou connectes du Wiki !
	var exits := graph.exits_of(cur_level)
	for e in exits:
		var via := str(e.get("via", "")).to_lower()
		var dst := str(e.get("to", ""))
		if graph.has_level(dst) and dst != cur_level and (via.contains("fall") or via.contains("hole") or via.contains("pit") or via.contains("floor")):
			return dst
	var deep_candidates := ["2", "8", "6", "3", "27", "1"]
	for dc in deep_candidates:
		if dc != cur_level and graph.has_level(dc):
			return dc
	return _pick_exit()

func _player_chunk() -> Vector2i:
	var span: float = Level0Gen.CELLS * Level0Gen.CELL
	return Vector2i(int(floor(player.position.x / span)), int(floor(player.position.z / span)))

# Empreintes mouillees persistantes (rapport 2, 4.2) : grille de 0,5 m par chunk (96 x 96), deux
# octets par case (orientation 1-16, hauteur x 20), compressee en RLE dans la sauvegarde.
# Elles sechent en 30-50 minutes de jeu (3-5 min reelles) : au rechargement, seules les fraiches reviennent.
const WET_N := 96
const WET_LIFE_MIN := 50.0
var _wet_grids: Dictionary = {}   # "cx,cy" -> PackedByteArray

func note_wet_print(p: Vector3, yaw: float) -> void:
	var span: float = Level0Gen.CELLS * Level0Gen.CELL
	var cx := int(floor(p.x / span))
	var cy := int(floor(p.z / span))
	var k := "%d,%d" % [cx, cy]
	if not _wet_grids.has(k):
		var w := store.wet_for(cur_level, cx, cy)
		var fresh := not w.is_empty() and _now_min() - float(w.get("at", -999.0)) < WET_LIFE_MIN
		_wet_grids[k] = SaveStore.rle_decode(str(w.get("rle", "")) if fresh else "", WET_N * WET_N * 2)
	var g: PackedByteArray = _wet_grids[k]
	var ix := clampi(int((p.x - cx * span) / 0.5), 0, WET_N - 1)
	var iz := clampi(int((p.z - cy * span) / 0.5), 0, WET_N - 1)
	var i := (iz * WET_N + ix) * 2
	g[i] = 1 + (int(round(fposmod(yaw, TAU) / TAU * 16.0)) % 16)
	g[i + 1] = clampi(int(round(p.y * 20.0)), 0, 255)
	_wet_grids[k] = g
	store.set_wet(cur_level, cx, cy, _now_min(), g)

func _restore_wet(cv: Node3D, cx: int, cy: int) -> void:
	var w := store.wet_for(cur_level, cx, cy)
	if w.is_empty() or player == null:
		return
	var age := _now_min() - float(w.get("at", 0.0))
	if age >= WET_LIFE_MIN or age < 0.0:
		return
	var g := SaveStore.rle_decode(str(w.get("rle", "")), WET_N * WET_N * 2)
	var life := (WET_LIFE_MIN - age) * 6.0
	for iz in WET_N:
		for ix in WET_N:
			var i := (iz * WET_N + ix) * 2
			if g[i] == 0:
				continue
			var pos := cv.position + Vector3(ix * 0.5 + 0.25, g[i + 1] / 20.0, iz * 0.5 + 0.25)
			player.spawn_print_at(pos, float(g[i] - 1) / 16.0 * TAU, life * randf_range(0.8, 1.0))

func _consumed_for(cx: int, cy: int) -> Dictionary:
	var res := {}
	for ch in store.changes_for(cur_level, cx, cy):
		if ch is Dictionary and ch.has("consumed"):
			res[str(ch["consumed"])] = true
	return res

func _stream(build_all_now: bool = false) -> void:
	var pc := _player_chunk()
	var want: Dictionary = {}
	var span: float = Level0Gen.CELLS * Level0Gen.CELL
	var built_this_frame := 0
	for r in range(0, RADIUS + 1):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var cx := pc.x + dx
				var cy := pc.y + dy
				var key := "%d,%d" % [cx, cy]
				want[key] = true
				if not loaded.has(key):
					if not build_all_now and built_this_frame >= 1:
						continue
					var d: Dictionary = {}
					if build_all_now or r <= 1 or shot_mode:
						d = _bg_take(key)
						if d.is_empty():
							d = gen.generate(cx, cy)
					else:
						# anneaux lointains : plan calcule sur un thread de travail, construit ici ensuite
						d = _bg_poll(key, cx, cy)
						if d.is_empty():
							continue
					var cv := ChunkView.new()
					cv.position = Vector3(cx * span, 0, cy * span)
					add_child(cv)
					cv.build(d, mats, laws, not shot_mode, _consumed_for(cx, cy))
					_restore_wet(cv, cx, cy)
					loaded[key] = cv
					built_this_frame += 1
	for key in loaded.keys():
		if not want.has(key):
			loaded[key].queue_free()
			loaded.erase(key)
	_refresh_nav()

# Rapport 2 (4.1) : generation threadee. Un seul plan a la fois sur un WorkerThreadPool, avec son
# propre generateur (memes graines, donc memes plans). Toute generation sur le thread principal attend
# d'abord la fin de la tache : les caches statiques ne sont jamais ecrits par deux threads a la fois.
var _bg_gen: Level0Gen
var _bg_level := ""
var _bg_task: int = -1
var _bg_key := ""
var _bg_out: Dictionary = {}

func _bg_wait() -> void:
	if _bg_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_bg_task)
		_bg_task = -1

# rend le plan si la tache en cours portait sur ce chunk (en l'attendant), sinon vide
func _bg_take(key: String) -> Dictionary:
	_bg_wait()
	if _bg_key == key and not _bg_out.is_empty():
		var d := _bg_out
		_bg_out = {}
		_bg_key = ""
		return d
	return {}

func _bg_poll(key: String, cx: int, cy: int) -> Dictionary:
	if _bg_task >= 0:
		if not WorkerThreadPool.is_task_completed(_bg_task):
			return {}
		_bg_wait()
	if _bg_key == key and not _bg_out.is_empty():
		return _bg_take(key)
	if _bg_gen == null or _bg_level != cur_level:
		_bg_gen = Level0Gen.new(store.universe_seed, cur_level)
		_bg_level = cur_level
	_bg_key = key
	_bg_out = {}
	var g := _bg_gen
	_bg_task = WorkerThreadPool.add_task(func(): _bg_out = g.generate(cx, cy), false, "plan de chunk")
	return {}

# reconstruit la grille de navigation quand l'ensemble des chunks proches change
func _refresh_nav() -> void:
	var pc := _player_chunk()
	var span: float = Level0Gen.CELLS * Level0Gen.CELL
	var chunks: Array = []
	var sig := "%s|%d,%d" % [cur_level, pc.x, pc.y]
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var key := "%d,%d" % [pc.x + dx, pc.y + dy]
			if loaded.has(key):
				chunks.append(loaded[key])
				sig += "|" + key
	if sig == nav.signature and not _nav_dirty:
		return
	nav.signature = sig
	_nav_dirty = false
	nav.rebuild(chunks, span, pc, 1)

# Budget lumieres & ombres haute-frequence (120+ FPS : max 14 SpotLight3D actifs + 4 ombres 2D proches !)
func _step_light_lod() -> void:
	var ppos := player.position
	# portails (regles 10-11) : la piece vue a travers une porte est eclairee comme si l'on y etait
	var eyes: Array = []
	if canon != null and canon.portals != null:
		eyes = canon.portals.eyes
	var candidates: Array = []
	# Poolrooms : salles de 24 m, souvent voisines d'une salle a 20 luminaires (R01, R11) qui raflait
	# tout le budget ; les lampes de la salle ou l'on se tient passent d'abord (R40 sortait noire)
	var pool := laws != null and laws.archetype == "poolrooms"
	var pcell := Vector2i(floori(ppos.x / 24.0), floori(ppos.z / 24.0))
	for cv_var in loaded.values():
		var cv := cv_var as ChunkView
		if cv == null: continue
		for sl in cv.steady_lights:
			var lt := sl["light"] as Light3D
			if lt == null or not is_instance_valid(lt): continue
			var d2 := ppos.distance_squared_to(lt.global_position)
			if pool:
				var lp := lt.global_position
				if Vector2i(floori(lp.x / 24.0), floori(lp.z / 24.0)) == pcell:
					d2 *= 0.15
			for ev: Vector3 in eyes:
				d2 = minf(d2, ev.distance_squared_to(lt.global_position) * 1.15)
			lt.visible = false
			lt.shadow_enabled = false
			lt.light_volumetric_fog_energy = 0.0
			if d2 < 900.0: # 30 m
				candidates.append({"d2": d2, "lt": lt})
		for fl in cv._flickers:
			var flt := fl["light"] as Light3D
			if flt == null or not is_instance_valid(flt): continue
			var fd2 := ppos.distance_squared_to(flt.global_position)
			flt.visible = (fd2 < 324.0) # 18 m
	candidates.sort_custom(func(a, b): return a["d2"] < b["d2"])
	for i in mini(28 if pool else 20, candidates.size()):
		var clt := candidates[i]["lt"] as Light3D
		clt.visible = true
		if i < 5:
			clt.light_volumetric_fog_energy = 0.55
		if i < 6 and float(candidates[i]["d2"]) < 330.0:
			clt.shadow_enabled = true

func _run_shot() -> void:
	$CanvasLayer.visible = false
	player.set_physics_process(false)
	var cam: Camera3D = player.get_node("Camera3D")
	cam.position = Vector3(0, 0.72, 0)
	if _shot_topo != "":
		var found_topo := false
		for r_s in range(0, 6):
			if found_topo: break
			for dx_s in range(-r_s, r_s + 1):
				if found_topo: break
				for dy_s in range(-r_s, r_s + 1):
					_bg_wait()
					var d_chk := gen.generate(dx_s, dy_s)
					if str(d_chk.get("topo", "")) == _shot_topo:
						var ox := float(dx_s) * 48.0
						var oz := float(dy_s) * 48.0
						if _shot_topo == "pitfalls":
							_shot_pos = Vector3(ox + 7.2, 0.90, oz + 7.2)
							_shot_yaw = 225.0
							_shot_pitch = -18.0
						elif _shot_topo == "round_tunnel" and d_chk["tunnels"].size() > 0:
							var tn0: Dictionary = d_chk["tunnels"][0]
							if bool(tn0["along_x"]):
								_shot_pos = Vector3(ox + 15.2, maxf(0.90, laws.water_height + 0.90), oz + 14.0)
								_shot_yaw = -90.0
							else:
								_shot_pos = Vector3(ox + 24.0, maxf(0.90, laws.water_height + 0.90), oz + 5.2)
								_shot_yaw = 180.0
							_shot_pitch = -1.5
						found_topo = true
						break
	player.position = _shot_pos
	player.rotation.y = deg_to_rad(_shot_yaw)
	cam.rotation.x = deg_to_rad(_shot_pitch)
	_stream(true)
	_step_light_lod()
	if OS.get_cmdline_user_args().has("--dbg-decals"):
		var nd := 0
		var best := INF
		for c in find_children("*", "Decal", true, false):
			nd += 1
			best = minf(best, (c as Node3D).global_position.distance_to(player.position))
		print("DBG decals=", nd, " plus proche=", best)

	if _shot_menu and main_menu != null:
		main_menu.set_menu_open(true, false)
		main_menu._anim_t = 8.4
		if _shot_menu_archive:
			main_menu._sub_archive.visible = true
			main_menu._populate_level_list("")
	elif main_menu != null:
		main_menu.set_menu_open(false, false)

	if _shot_torch or laws.light_level <= 0.02:
		player.set_flashlight(true, false)
		if player._torch_pivot != null:
			player._torch_pivot.position = cam.position
			player._torch_pivot.rotation = cam.rotation
	if _shot_vhs and _post_mat != null:
		set_vhs_mode(true)
	if _shot_crt and _trans_mat != null:
		_trans_mat.set_shader_parameter("progress", 0.30)
		_trans_mat.set_shader_parameter("intensity", 0.90)
	if _shot_hand:
		# Place une porte entrouverte eclairee juste devant la main 3D en plein geste d'ouverture !
		var fwd_h := -player.global_transform.basis.z
		var right_h := player.global_transform.basis.x
		var droot := Node3D.new()
		droot.position = player.position + fwd_h * 0.78 - right_h * 0.42 - Vector3(0, player.position.y, 0)
		droot.rotation.y = player.rotation.y + deg_to_rad(24.0)
		add_child(droot)
		var dmi := MeshInstance3D.new()
		var dbm := BoxMesh.new()
		dbm.size = Vector3(1.14, 2.22, 0.06)
		dmi.mesh = dbm
		dmi.material_override = mats.door_mat
		dmi.position = Vector3(0.57, 1.11, 0.0)
		droot.add_child(dmi)
		var hmi := MeshInstance3D.new()
		var hbm := BoxMesh.new()
		hbm.size = Vector3(0.14, 0.04, 0.16)
		hmi.mesh = hbm
		hmi.material_override = mats.fixture_frame
		hmi.position = Vector3(0.96, 1.02, 0.0)
		droot.add_child(hmi)
		var warm_fill := OmniLight3D.new()
		warm_fill.position = player.position + Vector3(0.2, 1.1, 0.2)
		warm_fill.light_color = Color(1.0, 0.90, 0.72)
		warm_fill.light_energy = 1.6
		warm_fill.omni_range = 4.5
		add_child(warm_fill)
		player.trigger_hand_gesture("door_push")
		player._update_hand_anim(0.19)
	if _shot_entity != "":
		var fwd := -player.global_transform.basis.z
		var epos := player.position + fwd * 2.55
		epos.y = maxf(0.0, laws.water_height)
		var ev := BkrEntityVisual.create(_shot_entity, 0.9, false)
		add_child(ev)
		ev.sync_state(epos, Vector2(-fwd.x, -fwd.z).normalized(), 2.4, 0.85, "stalk", player.position + Vector3(0, 1.5, 0), 0.1)
	if "--hall-gi" in OS.get_cmdline_user_args():
		_hall_t = 0.0
		_update_hall_gi(1.0)
	# --shot-list=fichier : plusieurs vues dans un seul lancement (une ligne par vue :
	# « nom x,y,z lacet tangage »), images ecrites a cote de --shot-path
	var list_p := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot-list="): list_p = a.substr(12)
	if list_p != "":
		await _capture_list(list_p)
		return
	await _capture_after_frames(130)

func _capture_list(list_p: String) -> void:
	var f := FileAccess.open(list_p, FileAccess.READ)
	if f == null:
		get_tree().quit(1)
		return
	var dir := shot_path.get_base_dir()
	for line in f.get_as_text().split("\n"):
		var parts := line.strip_edges().split(" ", false)
		if parts.size() < 4 or parts[0].begins_with("#"):
			continue
		var xyz := parts[1].split(",")
		player.position = Vector3(float(xyz[0]), float(xyz[1]), float(xyz[2]))
		player.velocity = Vector3.ZERO
		player.rotation.y = deg_to_rad(float(parts[2]))
		(player.get_node("Camera3D") as Camera3D).rotation.x = deg_to_rad(float(parts[3]))
		_stream(true)
		_step_light_lod()
		_hall_t = 0.0
		_update_hall_gi(1.0)
		for i in 110:
			player.position = Vector3(float(xyz[0]), float(xyz[1]), float(xyz[2]))
			if i % 10 == 0:
				_step_light_lod()
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var out := dir.path_join(parts[0] + ".png")
		get_viewport().get_texture().get_image().save_png(out)
		print("CAPTURE_SAVED: ", out)
	get_tree().quit()

func _capture_after_frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(shot_path)
	print("RENDER_FPS: ", Engine.get_frames_per_second(), " | CAPTURE_SAVED: ", ProjectSettings.globalize_path(shot_path))
	get_tree().quit()
