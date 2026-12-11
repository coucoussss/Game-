# CanonDirector.gd — fait vivre la couche canon (core/CanonGen.gd + world/CanonView.gd) :
#  - sas coudes : zone Z (ni porte ni fond visibles) -> copie cachee hors grille, et retour ;
#  - couloirs qui bouclent (N >= 3 passages), Red Rooms, Roomception du L333 ;
#  - cecite au changement : cloisons qui bougent / portes EXIT du L4 qui disparaissent,
#    UNIQUEMENT hors du champ de vision, sans ligne de vue, a >= 12 m, 1 fois / 90 s ;
#  - seuils (vehicules, portes d'embarquement, train encastre, ascenseur a 382 boutons...) ;
#  - dalles fragiles (craquement 0,4 s puis chute), vide du L35, plongeon du L37 ;
#  - rythme 180-350 m (60 % calme / 20 % indices / 20 % danger), niches ecologiques des entites ;
#  - corridors de transition (palette, temperature, lampes), scintillement peripherique,
#    micro-coupures temporelles, No!-clip rarissime, lueur verte quand la realite est mince ;
#  - L6 (torche etouffee), L696 (teinte par etage, echo retarde sous 0), coups pendant les
#    coupures, haut-parleur Kane Pixels, flaques electrifiees (L3).
class_name BkrCanonDirector
extends Node

const G := preload("res://core/CanonGen.gd")

var world   # World.gd (non type : acces dynamique a ses champs)
var _lvl: String = ""
var _latch: bool = false            # empeche de re-teleporter tant qu'on n'est pas sorti de la zone
var _mut_cd: float = 30.0
var _frag: Dictionary = {}          # dalle en cours d'effondrement
var _frag_t: float = 0.0
var _walked: float = 0.0            # distance totale marchee dans ce niveau (L350 : 10 km)
var _last_pos: Vector3 = Vector3.ZERO
var _level_t: float = 0.0
var _win188_t: float = 150.0
# rythme
var _pace_len: float = 260.0
var _pace_d: float = 0.0
var _pace_phase: String = "calme"
var _clue_t: float = 6.0
# ascenseur
var _elev_open: bool = false
var _elev_buf: String = ""
# morph / atmosphere
var _env_base: Dictionary = {}
var _morph_t: float = 0.0
var _morph_eval: float = 0.0
var _morph_done: bool = false
# divers
var _stutter_t: float = 0.0
var _stutter_end: int = 0
var _knock_t: float = 8.0
var _speaker_t: float = 40.0
var _niche_t: float = 2.0
var _haz_t: float = 0.0
var _green: OmniLight3D
var _flick_amp: float = 0.18
var _torch_base: float = 14.5
var _predelay_base: float = -1.0
var _head_t: float = -1.0           # L37 : meditation en cours (s)
var _head_pos: Vector3 = Vector3.ZERO
var _blue_k: float = 0.0            # proximite de la meta-frontiere (Blue Channel)
var _lat_fx: AudioEffectDelay       # latence sonore des etages negatifs du L696
const BLUE_CHANNEL_M := 8000.0

func _init(w) -> void:
	world = w
	name = "CanonDirector"

func _ready() -> void:
	_green = OmniLight3D.new()
	_green.light_color = Color(0.35, 1.0, 0.45)
	_green.light_energy = 0.0
	_green.omni_range = 6.0
	_green.shadow_enabled = false
	add_child(_green)
	portals = BkrPortals.new()
	add_child(portals)

# portails non-euclidiens (regles 10-11) : franchissement de la porte -> translation
var portals: BkrPortals = null
func _portal_warp(delta: Vector3, e: Dictionary) -> void:
	_warp(delta)
	var pk: Dictionary = e.get("pocket", {})
	var id := str(e["id"])
	if id.ends_with("_in"):
		pk["depth"] = int(pk.get("depth", 0)) + 1
		if int(pk["depth"]) >= 3:
			world._notify("Vous êtes déjà venu ici. (%d)" % int(pk["depth"]), 2.4)
	elif id.ends_with("_a"):
		pk["depth"] = 0

# ================================================================== boucle principale
func _process(dt: float) -> void:
	if world == null or world.laws == null or world.player == null:
		return
	if world.cur_level != _lvl:
		_on_level_changed()
	_build_pending()
	_step_floor_visuals()
	if portals != null:
		portals.world = world
		portals.step(dt)
	if world.shot_mode:
		return
	if world.main_menu != null and world.main_menu.is_open:
		return
	if world._in_transition or world._dying:
		return
	var p: Vector3 = world.player.position
	var hv := Vector2(p.x - _last_pos.x, p.z - _last_pos.z).length()
	if hv < 3.0:
		_walked += hv
		_pace_d += hv
	_last_pos = p
	_level_t += dt
	if _step_sas():
		return
	_step_loops()
	if _step_falls(dt):
		return
	if _step_alley():
		return
	_step_prompt()
	_step_mutations(dt)
	_step_pacing(dt)
	_step_niches(dt)
	_step_morph(dt)
	_step_peripheral_flicker()
	_step_stutter(dt)
	_step_dying_neons(dt)
	_step_level_specifics(dt)
	_step_hum_mod(dt)
	_step_headspace(dt)
	if _step_melancholic(dt):
		return
	_step_void_edge(dt)
	_step_silent_ascent(dt)
	if _step_land_of_earth(dt):
		return
	_step_tv_maze(dt)
	if _step_crematorium(dt):
		return
	if _step_suburbia(dt):
		return
	if _step_balihud(dt):
		return
	if _step_blue_channel():
		return

# ------------------------------------------------------------------ L33-ID : Melancholic Steps
var _glass_on := false
var _bar_on := false
var _verdant_t := 0.0
var _calm_note_t := -1.0
# L16-ID « Silent Ascent »
var _silenced := false
var _sun: DirectionalLight3D = null
var _rain: GPUParticles3D = null
var _rain_on := false
var _rain_t := 0.0
var _asc_note_t := -1.0
# L17-ID « Balihud Hotel »
var _stare_t := 0.0
var _watched_t := 0.0
var _watch_note_t := 0.0
var _distort_t := 0.0
var _fov_base := -1.0
var _bath_t := 0.0
var _bath_note := -1
func _step_melancholic(dt: float) -> bool:
	if _lvl != "33-id":
		return false
	var cv := _cur_cv()
	if cv == null:
		return false
	var c: Dictionary = cv.get_meta("canon", {})
	var p: Vector3 = world.player.position
	var lp := p - cv.position
	if _calm_note_t > 0.0:
		_calm_note_t -= dt
		if _calm_note_t <= 0.0:
			world._notify("Odeur de peinture fraîche, murs crème. Un calme étrange vous envahit dès l'entrée.", 3.6)
	# Void Gaps : la marche n'existe pas vue d'en haut -> chute d'une volee
	for g: Dictionary in c.get("void_gaps", []):
		if absf(lp.x - float(g["x"])) < float(g["w"]) * 0.5 and absf(lp.z - float(g["z"])) < float(g["d"]) * 0.5:
			var dy := lp.y - float(g["y"])
			if dy > -0.35 and dy < 0.8:
				world.player.position.y -= float(g["drop"])
				if "velocity" in world.player:
					world.player.velocity = Vector3.ZERO
				world.player.reset_physics_interpolation()
				_last_pos = world.player.position
				world.player.sanity = clampf(world.player.sanity - 0.06, 0.0, 1.0)
				world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("noclip_tear.wav", false), p, -9.0, 0.55, 14.0)
				world._notify("La marche n'existait que vue d'en dessous. Vous chutez d'une volée.", 2.8)
				return true
	# Glass Ascent : le vide visible sous les pieds ronge la raison
	var on_glass := false
	for gb: Dictionary in c.get("glass", []):
		if lp.x > float(gb["x0"]) and lp.x < float(gb["x1"]) and lp.z > float(gb["z0"]) and lp.z < float(gb["z1"]) \
				and lp.y > float(gb["y0"]) - 0.4 and lp.y < float(gb["y1"]) + 0.6:
			on_glass = true
	if on_glass:
		world.player.sanity = clampf(world.player.sanity - 0.035 * dt, 0.0, 1.0)
		if not _glass_on:
			world._notify("Marches de verre. Sous vos pieds, le vide vous regarde monter.", 3.0)
	_glass_on = on_glass
	# The Bar : un repit taille dans le beton
	var at_bar := false
	for b: Dictionary in c.get("bars", []):
		if Vector2(lp.x - float(b["x"]), lp.z - float(b["z"])).length() < float(b["r"]):
			at_bar = true
	if at_bar:
		world.player.sanity = clampf(world.player.sanity + 0.02 * dt, 0.0, 1.0)
		if not _bar_on:
			world._notify("THE BAR — un comptoir creusé dans le béton. Un instant, la mélancolie se tait.", 3.4)
	_bar_on = at_bar
	# Verdant Steps : on ne les gravit qu'en eprouvant une joie authentique
	_verdant_t = maxf(_verdant_t - dt, 0.0)
	for th: Dictionary in c.get("thresholds", []):
		if str(th["kind"]) != "verdant_steps":
			continue
		if lp.x > float(th["fx0"]) and lp.x < float(th["fx1"]) and absf(lp.z - float(th["fz"])) < float(th["fhw"]) and lp.y > 0.35:
			return _verdant_try(th, cv)
	return false

func _joyful() -> bool:
	return world.player.sanity >= 0.75

func _verdant_try(th: Dictionary, cv: ChunkView) -> bool:
	if _joyful():
		world.transition_to_level(_target_level(str(th.get("to", "silent_ascent"))), "UNE JOIE SINCÈRE VOUS PORTE. VOUS GRAVISSEZ LES MARCHES VERTES JUSQU'À THE SILENT ASCENT...")
		return true
	if cv != null:
		world.player.position = cv.position + Vector3(float(th["x"]) - 0.6, 0.05, float(th["z"]))
		if "velocity" in world.player:
			world.player.velocity = Vector3.ZERO
		world.player.reset_physics_interpolation()
		_last_pos = world.player.position
	if _verdant_t <= 0.0:
		_verdant_t = 4.0
		world._notify("La mousse se dérobe sous vos pas. Seule une joie authentique permet de gravir ces marches.", 3.4)
	return true

# ------------------------------------------------------------------ L16-ID : Silent Ascent
# wiki : toujours le jour ; froid et humide ; il pleut parfois et le chemin devient tres glissant ;
# le niveau ne produit AUCUN son (pas, voix : rien), au point que l'on se croit sourd.
func _setup_silent_ascent(on: bool) -> void:
	var master := AudioServer.get_bus_index("Master")
	if on and not _silenced:
		AudioServer.set_bus_mute(master, true)
		_silenced = true
	elif not on and _silenced:
		AudioServer.set_bus_mute(master, false)
		_silenced = false
	if world.player != null:
		world.player.traction = 1.0
	if not on:
		if _sun != null:
			_sun.queue_free(); _sun = null
		if _rain != null:
			_rain.queue_free(); _rain = null
		_rain_on = false
		_asc_note_t = -1.0
		return
	# lumiere du jour couverte : soleil voile + ciel gris-bleu froid
	if _sun == null:
		_sun = DirectionalLight3D.new()
		# la lumiere vient du ravin (cote -z, degage) et frappe le chemin et le mur de beton
		_sun.rotation = Vector3(deg_to_rad(-42.0), deg_to_rad(155.0), 0.0)
		_sun.light_color = Color(0.92, 0.95, 1.0)
		_sun.light_energy = 2.1
		_sun.shadow_enabled = true
		_sun.directional_shadow_max_distance = 120.0
		_sun.light_volumetric_fog_energy = 0.4
		world.add_child(_sun)
	var env: Environment = world.world_env.environment if world.world_env != null else null
	if env != null:
		env.background_color = Color(0.64, 0.69, 0.73)
		env.ambient_light_color = Color(0.58, 0.63, 0.66)
		env.ambient_light_energy = 1.25
		env.tonemap_exposure = 1.1
		env.fog_light_color = Color(0.72, 0.76, 0.80)
		env.volumetric_fog_albedo = Color(0.88, 0.91, 0.94)
		env.volumetric_fog_emission = Color(0.10, 0.11, 0.12)
	# pluie : particules qui suivent l'errant, actives par intermittence
	if _rain == null:
		_rain = GPUParticles3D.new()
		_rain.amount = 2400
		_rain.lifetime = 1.1
		_rain.visibility_aabb = AABB(Vector3(-20, -20, -20), Vector3(40, 40, 40))
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = Vector3(16, 0.5, 16)
		pm.direction = Vector3(0.08, -1, 0.04)
		pm.spread = 3.0
		pm.initial_velocity_min = 13.0; pm.initial_velocity_max = 16.0
		pm.gravity = Vector3(0, -9.8, 0)
		_rain.process_material = pm
		var qm := QuadMesh.new(); qm.size = Vector2(0.012, 0.42)
		var sm := StandardMaterial3D.new()
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.albedo_color = Color(0.80, 0.85, 0.90, 0.32)
		qm.material = sm
		_rain.draw_pass_1 = qm
		_rain.emitting = false
		world.add_child(_rain)
	_rain_on = false
	_rain_t = randf_range(25.0, 60.0)
	_asc_note_t = 2.5

func _step_silent_ascent(dt: float) -> void:
	if _lvl != "16-id":
		return
	if _asc_note_t > 0.0:
		_asc_note_t -= dt
		if _asc_note_t <= 0.0:
			world._notify("Silence total. Vos pas, votre voix : plus rien. Vous n'êtes pas sourd. Ne paniquez pas.", 4.5)
	_rain_t -= dt
	if _rain_t <= 0.0:
		_rain_on = not _rain_on
		_rain_t = randf_range(40.0, 90.0) if _rain_on else randf_range(60.0, 150.0)
		world._notify("Il pleut. Le chemin devient glissant." if _rain_on else "La pluie cesse.", 2.6)
	if _rain != null:
		_rain.emitting = _rain_on
		_rain.global_position = world.player.global_position + Vector3(0, 9.0, 0)
	# beton mouille : l'adherence chute sous la pluie (accelerations et freinages lents)
	world.player.traction = 0.22 if _rain_on else 1.0
	# froid et humide : leger refroidissement de la raison sous l'averse
	if _rain_on:
		world.player.sanity = clampf(world.player.sanity - 0.002 * dt, 0.0, 1.0)

# ------------------------------------------------------------------ L14-ID : Land of Earth
# wiki : cycle jour/nuit irregulier (jour 3-6 h, nuit 12-16 h : ici 1 h = 1 min de jeu), brume
# nocturne qui couvre le paysage ; la nuit, l'Epouvantail attaque celui qui le regarde. A l'abri
# d'un camp de survivants on ne risque rien ; une eau d'amande sur soi protege une fois.
var _sun14: DirectionalLight3D = null
var _day14 := true
var _cycle14_t := 0.0
var _scare_t := 0.0
var _scare_cd := 0.0
var _nost_t := 0.0
var _nost_on := 0.0
var _dizzy_t := 0.0
var _dz_fov := 75.0

var _sky14: ProceduralSkyMaterial = null
var _sky14_prev := {}

# ------------------------------------------------------------------ L188 : ciel couvert
# Canon : atrium de ~45 m sur 30 m de haut, beton peint en blanc, ciel gris uniforme.
# Lumiere diffuse zenithale (soleil invisible, ombres tres douces) + ambiance remontee.
var _sky188: Sky = null
var _sun188: DirectionalLight3D = null
var _sky188_prev := {}

func _setup_atrium188(on: bool) -> void:
	var env0: Environment = world.world_env.environment if world.world_env != null else null
	if not on:
		if _sun188 != null:
			_sun188.queue_free(); _sun188 = null
		if env0 != null and not _sky188_prev.is_empty() and env0.sky == _sky188:
			env0.background_mode = _sky188_prev["mode"]
			env0.sky = _sky188_prev["sky"]
			env0.ambient_light_source = _sky188_prev["amb_src"]
			env0.reflected_light_source = _sky188_prev["refl_src"]
		_sky188_prev = {}
		return
	if env0 != null:
		if _sky188_prev.is_empty():
			_sky188_prev = {"mode": env0.background_mode, "sky": env0.sky,
				"amb_src": env0.ambient_light_source, "refl_src": env0.reflected_light_source}
		if _sky188 == null:
			var m := ProceduralSkyMaterial.new()
			var nz := FastNoiseLite.new()
			nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
			nz.fractal_octaves = 4
			nz.frequency = 0.006
			nz.seed = 188
			var nt := NoiseTexture2D.new()
			nt.width = 1024; nt.height = 512
			nt.seamless = true
			nt.noise = nz
			m.sky_cover = nt
			m.sky_cover_modulate = Color(0.80, 0.81, 0.83, 0.55)
			m.sky_top_color = Color(0.56, 0.58, 0.61)
			m.sky_horizon_color = Color(0.70, 0.71, 0.72)
			m.sky_curve = 0.25
			m.ground_horizon_color = Color(0.70, 0.71, 0.72)
			m.ground_bottom_color = Color(0.30, 0.30, 0.31)
			m.sun_angle_max = 0.0
			m.sky_energy_multiplier = 1.0
			_sky188 = Sky.new()
			_sky188.sky_material = m
			_sky188.radiance_size = Sky.RADIANCE_SIZE_128
		env0.sky = _sky188
		env0.background_mode = Environment.BG_SKY
		env0.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env0.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
		env0.ambient_light_sky_contribution = 1.0
		env0.ambient_light_energy = 0.55
		env0.tonemap_exposure = 1.05
		env0.fog_light_color = Color(0.66, 0.67, 0.69)
		env0.volumetric_fog_albedo = Color(0.92, 0.93, 0.95)
		env0.volumetric_fog_emission = Color(0.05, 0.05, 0.055)
	if _sun188 == null:
		_sun188 = DirectionalLight3D.new()
		# lumiere du ciel couvert : quasi zenithale, disque tres large -> penombre douce
		_sun188.rotation = Vector3(deg_to_rad(-78.0), deg_to_rad(20.0), 0.0)
		_sun188.light_color = Color(0.93, 0.95, 1.0)
		_sun188.light_energy = 1.1
		_sun188.light_angular_distance = 22.0
		_sun188.shadow_enabled = true
		_sun188.directional_shadow_max_distance = 90.0
		_sun188.light_volumetric_fog_energy = 0.15
		world.add_child(_sun188)

func _setup_land_of_earth(on: bool) -> void:
	var env0: Environment = world.world_env.environment if world.world_env != null else null
	if not on:
		if _sun14 != null:
			_sun14.queue_free(); _sun14 = null
		# rend le fond uni aux autres niveaux
		# (seulement si le ciel du 14-ID est encore en place : le niveau suivant a pu poser le sien)
		if env0 != null and not _sky14_prev.is_empty() and env0.sky != null and env0.sky.sky_material == _sky14:
			env0.background_mode = _sky14_prev["mode"]
			env0.sky = _sky14_prev["sky"]
			env0.ambient_light_source = _sky14_prev["amb_src"]
			env0.reflected_light_source = _sky14_prev["refl_src"]
			_sky14_prev = {}
		return
	# vrai ciel tropical : degrade zenith -> horizon brumeux, nuages (couverture de bruit),
	# disque solaire calque sur la lumiere directionnelle
	if env0 != null:
		if _sky14_prev.is_empty():
			_sky14_prev = {"mode": env0.background_mode, "sky": env0.sky,
				"amb_src": env0.ambient_light_source, "refl_src": env0.reflected_light_source}
		if _sky14 == null:
			_sky14 = ProceduralSkyMaterial.new()
			var nz := FastNoiseLite.new()
			nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
			nz.fractal_octaves = 5
			nz.frequency = 0.004
			nz.seed = 1414
			var nt := NoiseTexture2D.new()
			nt.width = 1024; nt.height = 512
			nt.seamless = true
			nt.noise = nz
			var ramp := Gradient.new()
			ramp.set_color(0, Color(0, 0, 0, 1)); ramp.set_offset(0, 0.48)
			ramp.set_color(1, Color(1, 1, 1, 1)); ramp.set_offset(1, 0.78)
			nt.color_ramp = ramp
			_sky14.sky_cover = nt
			_sky14.sky_curve = 0.12
			_sky14.ground_curve = 0.04
			_sky14.sun_angle_max = 18.0
			_sky14.sun_curve = 0.08
		var sk := Sky.new()
		sk.sky_material = _sky14
		sk.radiance_size = Sky.RADIANCE_SIZE_128
		env0.sky = sk
		env0.background_mode = Environment.BG_SKY
		env0.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env0.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	if _sun14 == null:
		_sun14 = DirectionalLight3D.new()
		_sun14.rotation = Vector3(deg_to_rad(-55.0), deg_to_rad(35.0), 0.0)
		_sun14.light_color = Color(1.0, 0.95, 0.85)
		_sun14.shadow_enabled = true
		_sun14.directional_shadow_max_distance = 140.0
		_sun14.light_volumetric_fog_energy = 0.3
		world.add_child(_sun14)
	_day14 = true
	_cycle14_t = randf_range(180.0, 360.0)   # le jour dure 3 a 6 "heures"
	_scare_t = 0.0
	_scare_cd = 0.0
	_apply_day14(1.0)

func _apply_day14(k: float) -> void:
	# k = 1 plein jour humide et chaud ; k = 0 nuit froide sous la brume
	if _sun14 != null:
		_sun14.light_energy = lerpf(0.06, 2.3, k)
		_sun14.light_color = Color(0.55, 0.62, 0.85).lerp(Color(1.0, 0.95, 0.85), k)
	var env: Environment = world.world_env.environment if world.world_env != null else null
	if env != null:
		env.background_color = Color(0.05, 0.06, 0.09).lerp(Color(0.62, 0.74, 0.86), k)
		if _sky14 != null:
			_sky14.sky_top_color = Color(0.010, 0.013, 0.025).lerp(Color(0.22, 0.40, 0.70), k)
			_sky14.sky_horizon_color = Color(0.05, 0.06, 0.08).lerp(Color(0.80, 0.84, 0.86), k)
			_sky14.ground_horizon_color = _sky14.sky_horizon_color
			_sky14.ground_bottom_color = Color(0.02, 0.025, 0.02).lerp(Color(0.20, 0.24, 0.16), k)
			_sky14.sky_cover_modulate = Color(0.10, 0.11, 0.14, 0.9).lerp(Color(1.0, 1.0, 1.0, 0.75), k)
			_sky14.sky_energy_multiplier = lerpf(0.25, 1.0, k)
			_sky14.sun_angle_max = lerpf(4.0, 18.0, k)
		env.ambient_light_color = Color(0.20, 0.23, 0.30).lerp(Color(0.66, 0.70, 0.62), k)
		env.ambient_light_energy = lerpf(0.35, 1.2, k)
		env.fog_light_color = Color(0.40, 0.43, 0.48).lerp(Color(0.80, 0.84, 0.86), k)
		env.fog_density = lerpf(0.06, 0.006, k)
		env.volumetric_fog_albedo = Color(0.75, 0.78, 0.82)

func _step_land_of_earth(dt: float) -> bool:
	if _lvl != "14-id" or _sun14 == null:
		return false
	_cycle14_t -= dt
	if _cycle14_t <= 0.0:
		_day14 = not _day14
		_cycle14_t = randf_range(180.0, 360.0) if _day14 else randf_range(720.0, 960.0)
		world._notify("L'aube perce la brume." if _day14 else "La nuit tombe. Une brume froide couvre les rizières. Ne regardez pas les épouvantails.", 4.0)
	var target := 1.0 if _day14 else 0.0
	var cur := clampf(_sun14.light_energy / 2.3, 0.0, 1.0)
	_apply_day14(move_toward(cur, target, dt * 0.08))
	_scare_cd = maxf(_scare_cd - dt, 0.0)
	if _day14:
		_scare_t = 0.0
		return false
	var cam: Camera3D = world.player.cam
	var fwd := -cam.global_transform.basis.z
	var staring := false
	for cv in world.loaded.values():
		for s: Dictionary in (cv as Node3D).get_meta("canon", {}).get("scarecrows", []):
			var to_s := ((cv as Node3D).position + Vector3(float(s["x"]), 1.9, float(s["z"]))) - cam.global_position
			if to_s.length() < 40.0 and fwd.dot(to_s.normalized()) > 0.97:
				staring = true
	_scare_t = (_scare_t + dt) if staring else maxf(_scare_t - dt, 0.0)
	if _scare_t > 1.5 and _scare_cd <= 0.0:
		_scare_t = 0.0
		if _near_outpost(20.0):
			world._notify("L'épouvantail tourne la tête... mais la lumière du camp le tient à distance.", 3.0)
			_scare_cd = 30.0
		elif world.store.use_from_inventory("almond_water"):
			world.player.sanity = clampf(world.player.sanity - 0.2, 0.0, 1.0)
			world._notify("L'épouvantail fond sur vous ! Vous buvez votre eau d'amande : il recule dans la brume.", 3.4)
			_scare_cd = 60.0
		else:
			_canon_death("L'ÉPOUVANTAIL A SENTI VOTRE REGARD.")
			return true
	return false

func _near_outpost(rad: float) -> bool:
	for cv in world.loaded.values():
		for op: Dictionary in (cv as Node3D).get_meta("canon", {}).get("outposts", []):
			var q := (cv as Node3D).position + Vector3(float(op["x"]), 0.0, float(op["z"]))
			if Vector2(q.x, q.z).distance_to(Vector2(world.player.position.x, world.player.position.z)) < rad:
				return true
	return false

func is_night14() -> bool:
	return _lvl == "14-id" and not _day14

# ------------------------------------------------------------------ outils communs
func _ray_len(a: Vector3, dir: Vector3, maxd: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(a, a + dir * maxd)
	if world.player is CollisionObject3D:
		q.exclude = [(world.player as CollisionObject3D).get_rid()]
	var hit := (world.player as Node3D).get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return maxd
	return a.distance_to(hit["position"])

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, body: StaticBody3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = size
	mi.mesh = bm; mi.material_override = mat; mi.position = pos
	parent.add_child(mi)
	if body != null:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new(); sh.size = size
		cs.shape = sh; cs.position = pos
		body.add_child(cs)
	return mi

func _mat(c: Color, emit: float = 0.0, rough: float = 0.75) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c; m.roughness = rough
	if emit > 0.0:
		m.emission_enabled = true; m.emission = c; m.emission_energy_multiplier = emit
	return m

# ------------------------------------------------------------------ L3-ID : Crematorium
# wiki : etages sans limite et semblables ; graffitis noirs de numero d'etage dans l'escalier ; le
# rez-de-chaussee n'est eclaire qu'autour de la salle du crematorium, brume et odeur d'encens ; plus haut
# il fait de plus en plus froid (neige des le 650e, -45 C au 1000e, plus haut explore), plus bas de plus en
# plus chaud (33 C au -87e, plus bas explore) ; panneau du 350e qui interdit d'aller plus bas ; voix de
# Hound plus aigue ; Piero, chaton en smoking, suit de loin et s'assoit quand on s'arrete, s'en va si on
# l'approche. Sorties : une chambre du 10e (10-ID), une porte du 25e (14-ID), la salle du crematorium (22-ID) ;
# la chambre [REDACTED] mene au 1000e ; le televiseur du 15-ID depose au 35e.
var floor3 := 1
var _f3_root: Node3D = null
var _f3_built := -99999
var _snow3: GPUParticles3D = null
var _cold3_t := 0.0
var _howl3_t := 40.0
var _howl3_heard := false
var _piero: Node3D = null
var _piero_state := ""
var _piero_t := 0.0
var _crem_burnt := false
var _f3_fog0 := -1.0
const FLOOR3_TOP := 1000
const FLOOR3_BOTTOM := -87

static func temp3(f: int) -> float:
	if f >= 1:
		return 20.0 - float(f - 1) * (65.0 / 999.0)
	return 20.0 + float(-f) * (13.0 / 87.0)

static func floor3_step(f: int, n: int) -> int:
	# il n'y a pas d'etage 0 : sous le 1er vient le -1
	var v := f + n
	if f >= 1 and v <= 0:
		v -= 1
	elif f <= -1 and v >= 0:
		v += 1
	return clampi(v, FLOOR3_BOTTOM, FLOOR3_TOP)

func _setup_crematorium(on: bool, prev: String) -> void:
	if _f3_root != null:
		_f3_root.queue_free(); _f3_root = null
	if _snow3 != null:
		_snow3.queue_free(); _snow3 = null
	_piero = null
	_f3_built = -99999
	if not on:
		return
	floor3 = 35 if prev == "15-id" else (25 if prev == "14-id" else 1)
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--floor3="):
			floor3 = int(str(a).substr(9))
	_cold3_t = 0.0
	_howl3_t = randf_range(30.0, 70.0)
	_howl3_heard = false
	_crem_burnt = false
	var env: Environment = world.world_env.environment if world.world_env != null else null
	_f3_fog0 = env.fog_density if env != null else -1.0

func set_floor3(f: int, quiet := false) -> void:
	floor3 = clampi(f, FLOOR3_BOTTOM, FLOOR3_TOP)
	if floor3 == 0:
		floor3 = 1
	_cold3_t = minf(_cold3_t, 30.0)
	if quiet:
		return
	var t := temp3(floor3)
	var msg := "ÉTAGE %d  —  %d °C" % [floor3, roundi(t)]
	if floor3 == 1:
		msg += "\nBrume et odeur d'encens. Seule la salle du crématorium est éclairée."
	elif floor3 == 350:
		msg += "\nUn panneau d'avertissement barre le palier."
	elif floor3 >= FLOOR3_TOP:
		msg += "\nLe palier est scellé. Personne n'est allé plus haut : six errants y sont morts de froid."
	elif floor3 >= 650:
		msg += "\nDe la neige recouvre les marches."
	elif floor3 <= FLOOR3_BOTTOM:
		msg += "\nLes marches s'arrêtent dans une chaleur moite. Personne n'est allé plus bas."
	world._notify(msg, 3.2)

func _crem_cv() -> ChunkView:
	return world.loaded.get("0,0") as ChunkView

func _step_floor_visuals() -> void:
	if _lvl != "3-id":
		return
	if _f3_built == floor3 and _f3_root != null and is_instance_valid(_f3_root):
		return
	var cv := _crem_cv()
	if cv == null or not cv.has_meta("canon_live"):
		return
	var c: Dictionary = cv.get_meta("canon", {})
	if _f3_root != null and is_instance_valid(_f3_root):
		_f3_root.queue_free()
	_f3_root = Node3D.new()
	_f3_root.name = "Floor3"
	cv.add_child(_f3_root)
	_f3_built = floor3
	_piero = null
	var body := StaticBody3D.new()
	_f3_root.add_child(body)
	# graffiti noir du numero d'etage sur le mur de l'escalier
	var st: Dictionary = c.get("stair3", {})
	if not st.is_empty():
		for k in 2:
			var lab := Label3D.new()
			lab.text = str(floor3)
			lab.font_size = 150
			lab.pixel_size = 0.0035
			lab.modulate = Color(0.03, 0.03, 0.03)
			lab.outline_size = 0
			lab.position = Vector3(float(st["x"]) + (k * 2 - 1) * 0.9, 1.5, float(st["z"]) - 0.98)
			_f3_root.add_child(lab)
	if floor3 == 1:
		var cr: Dictionary = c.get("crem", {})
		if not cr.is_empty():
			_build_crem_room(Vector3(float(cr["x"]), 0.0, float(cr["z"])), body)
	if floor3 == 350:
		var bd: Dictionary = c.get("board3", {})
		if not bd.is_empty():
			var bp := Vector3(float(bd["x"]), 0.0, float(bd["z"]))
			_box(_f3_root, Vector3(0.08, 1.6, 0.08), bp + Vector3(0, 0.8, 0), _mat(Color(0.2, 0.2, 0.2)), body)
			_box(_f3_root, Vector3(1.3, 0.8, 0.04), bp + Vector3(0, 1.55, 0.05), _mat(Color(0.95, 0.95, 0.9)))
			var wl := Label3D.new()
			wl.text = "ÉTAGE 350\nINTERDIT DE DESCENDRE\nPLUS BAS"
			wl.font_size = 40; wl.pixel_size = 0.004; wl.modulate = Color(0.75, 0.05, 0.05); wl.outline_size = 0
			wl.position = bp + Vector3(0, 1.55, 0.08)
			wl.double_sided = true
			_f3_root.add_child(wl)
	# Piero, vu au 657e et au -70e (et sur le televiseur du 15-ID qui mene au 35e), jamais au rez-de-chaussee
	if floor3 != 1 and (floor3 == 35 or floor3 == 657 or floor3 == -70 or ((floor3 >= 600 or floor3 <= -50) and randf() < 0.6)):
		_spawn_piero(c)
	_apply_floor_env()

func _build_crem_room(p: Vector3, body: StaticBody3D) -> void:
	var steel := _mat(Color(0.42, 0.43, 0.45), 0.0, 0.35)
	var dark := _mat(Color(0.02, 0.02, 0.02), 0.0, 1.0)
	var cream := _mat(Color(0.93, 0.88, 0.76), 0.0, 0.9)
	# deux incinerateurs (aucune trace de combustion)
	for k in 2:
		var ip := p + Vector3(-1.2 + k * 2.4, 0.0, -1.0)
		_box(_f3_root, Vector3(1.6, 1.7, 1.9), ip + Vector3(0, 0.85, 0), steel, body)
		_box(_f3_root, Vector3(0.9, 0.7, 0.03), ip + Vector3(0, 0.95, 0.96), dark)
		_box(_f3_root, Vector3(1.0, 0.08, 0.06), ip + Vector3(0, 1.36, 0.97), steel)
		var pipe := MeshInstance3D.new()
		var pm := CylinderMesh.new(); pm.top_radius = 0.18; pm.bottom_radius = 0.18; pm.height = 1.25
		pipe.mesh = pm; pipe.material_override = steel; pipe.position = ip + Vector3(0, 2.3, -0.4)
		_f3_root.add_child(pipe)
	# table, lettre, batonnets d'encens
	_box(_f3_root, Vector3(1.0, 0.05, 0.6), p + Vector3(0, 0.75, 1.2), _mat(Color(0.45, 0.32, 0.2)), body)
	for q in [Vector3(-0.42, 0.37, 0.95), Vector3(0.42, 0.37, 0.95), Vector3(-0.42, 0.37, 1.45), Vector3(0.42, 0.37, 1.45)]:
		_box(_f3_root, Vector3(0.04, 0.74, 0.04), p + q, _mat(Color(0.3, 0.22, 0.14)))
	_box(_f3_root, Vector3(0.21, 0.005, 0.3), p + Vector3(-0.2, 0.78, 1.2), _mat(Color(0.95, 0.93, 0.85)))
	for k in 3:
		_box(_f3_root, Vector3(0.008, 0.22, 0.008), p + Vector3(0.25 + k * 0.05, 0.89, 1.25), _mat(Color(0.5, 0.2, 0.1)))
		_box(_f3_root, Vector3(0.012, 0.012, 0.012), p + Vector3(0.25 + k * 0.05, 1.0, 1.25), _mat(Color(1.0, 0.4, 0.1), 6.0))
	var note := Label3D.new()
	note.text = "Une lettre : « À nos amis, tués par les créatures.\nNous brûlons ce qui reste, pour dire que nous sommes vivants. »"
	note.font_size = 22; note.pixel_size = 0.0028; note.modulate = Color(1, 0.95, 0.85)
	note.position = p + Vector3(0, 1.15, 1.2); note.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_f3_root.add_child(note)
	# bureau du crematorium (a droite de la salle) : deux employes
	var op := p + Vector3(3.4, 0.0, 0.2)
	_box(_f3_root, Vector3(1.4, 0.75, 0.7), op + Vector3(0, 0.375, 0), cream, body)
	_box(_f3_root, Vector3(0.5, 0.35, 0.05), op + Vector3(0, 0.95, -0.2), dark)
	var ol := Label3D.new()
	ol.text = "BUREAU DU CRÉMATORIUM"
	ol.font_size = 40; ol.pixel_size = 0.004; ol.modulate = Color(0.2, 0.15, 0.1); ol.outline_size = 0
	ol.position = op + Vector3(0, 1.6, 0); ol.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_f3_root.add_child(ol)
	for k in 2:
		_add_staff(op + Vector3(-0.4 + k * 0.8, 0.0, -0.75), k)
	var cl := Label3D.new()
	cl.text = "CRÉMATORIUM"
	cl.font_size = 56; cl.pixel_size = 0.004; cl.modulate = Color(0.85, 0.75, 0.55)
	cl.position = p + Vector3(0, 2.55, -1.95)
	_f3_root.add_child(cl)
	# seule lumiere de l'etage : chaude, autour de la salle
	for k in 2:
		var lt := OmniLight3D.new()
		lt.light_color = Color(1.0, 0.78, 0.5); lt.light_energy = 2.2; lt.omni_range = 9.0
		lt.shadow_enabled = k == 0
		lt.position = p + Vector3(-1.5 + k * 3.0, 2.5, 0.4)
		_f3_root.add_child(lt)

func _add_staff(p: Vector3, k: int) -> void:
	# employe du crematorium : blouse grise, debout derriere le comptoir
	var coat := _mat(Color(0.5, 0.5, 0.52) if k == 0 else Color(0.3, 0.32, 0.36))
	var skin := _mat(Color(0.62, 0.46, 0.34))
	_box(_f3_root, Vector3(0.38, 0.85, 0.24), p + Vector3(0, 1.15, 0), coat)
	_box(_f3_root, Vector3(0.15, 0.75, 0.16), p + Vector3(-0.1, 0.38, 0), _mat(Color(0.12, 0.12, 0.14)))
	_box(_f3_root, Vector3(0.15, 0.75, 0.16), p + Vector3(0.1, 0.38, 0), _mat(Color(0.12, 0.12, 0.14)))
	var head := MeshInstance3D.new()
	var hs := SphereMesh.new(); hs.radius = 0.12; hs.height = 0.27
	head.mesh = hs; head.material_override = skin; head.position = p + Vector3(0, 1.73, 0)
	_f3_root.add_child(head)

func _apply_floor_env() -> void:
	var env: Environment = world.world_env.environment if world.world_env != null else null
	if env == null or _env_base.is_empty():
		return
	var t := temp3(floor3)
	var cold := clampf((10.0 - t) / 55.0, 0.0, 1.0)
	var hot := clampf((t - 22.0) / 11.0, 0.0, 1.0)
	var fogc: Color = _env_base["fog"]
	fogc = fogc.lerp(Color(0.78, 0.86, 1.0), cold).lerp(Color(1.0, 0.82, 0.62), hot)
	env.fog_light_color = fogc
	env.ambient_light_color = (_env_base["amb"] as Color).lerp(Color(0.7, 0.8, 1.0), cold * 0.6).lerp(Color(1.0, 0.85, 0.7), hot * 0.5)
	env.ambient_light_energy = float(_env_base["amb_e"]) * (0.35 if floor3 == 1 else 1.0)
	if _f3_fog0 >= 0.0:
		env.fog_density = _f3_fog0 * (5.0 if floor3 == 1 else 1.0) + cold * 0.01
		if floor3 == 1:
			env.fog_light_color = Color(0.85, 0.82, 0.75)

func _spawn_piero(c: Dictionary) -> void:
	var st: Dictionary = c.get("stair3", {"x": 17.5, "z": 13.5})
	_piero = Node3D.new()
	_piero.name = "Piero"
	_piero.position = Vector3(float(st["x"]) + 1.0, 0.0, float(st["z"]) + 4.0)
	_f3_root.add_child(_piero)
	var black := _mat(Color(0.03, 0.03, 0.035), 0.0, 0.6)
	var white := _mat(Color(0.95, 0.95, 0.93), 0.0, 0.7)
	_box(_piero, Vector3(0.16, 0.15, 0.36), Vector3(0, 0.2, 0), black)                 # corps
	_box(_piero, Vector3(0.12, 0.1, 0.06), Vector3(0, 0.2, 0.18), white)                # plastron (smoking)
	for q in [Vector3(-0.05, 0.07, 0.13), Vector3(0.05, 0.07, 0.13), Vector3(-0.05, 0.07, -0.13), Vector3(0.05, 0.07, -0.13)]:
		_box(_piero, Vector3(0.04, 0.14, 0.04), q, white if q.z > 0.0 else black)       # pattes (blanches devant)
	var head := MeshInstance3D.new()
	var hs := SphereMesh.new(); hs.radius = 0.08; hs.height = 0.15
	head.mesh = hs; head.material_override = black; head.position = Vector3(0, 0.33, 0.2)
	_piero.add_child(head)
	_box(_piero, Vector3(0.06, 0.04, 0.04), Vector3(0, 0.3, 0.27), white)               # museau blanc
	for ex in [-0.035, 0.035]:
		var ear := MeshInstance3D.new()
		var em := PrismMesh.new(); em.size = Vector3(0.05, 0.06, 0.02)
		ear.mesh = em; ear.material_override = black; ear.position = Vector3(ex, 0.42, 0.19)
		_piero.add_child(ear)
		_box(_piero, Vector3(0.018, 0.018, 0.01), Vector3(ex, 0.35, 0.275), _mat(Color(0.75, 0.85, 0.3), 1.5))  # yeux
	var tail := _box(_piero, Vector3(0.025, 0.025, 0.26), Vector3(0, 0.3, -0.27), black)
	tail.rotation.x = -0.7
	_piero_state = "follow"
	_piero_t = 0.0

func _step_piero(dt: float) -> void:
	if _piero == null or not is_instance_valid(_piero):
		return
	var pp: Vector3 = world.player.global_position
	var cp := _piero.global_position
	var rel := Vector3(pp.x - cp.x, 0.0, pp.z - cp.z)
	var d := rel.length()
	var moving := Vector2(world.player.velocity.x, world.player.velocity.z).length() > 0.6 if "velocity" in world.player else true
	_piero_t += dt
	if _piero_state == "leave":
		_piero.global_position -= rel.normalized() * 3.5 * dt
		if _piero_t > 2.5:
			_piero.queue_free(); _piero = null
		return
	if d < 1.8:
		_piero_state = "leave"
		_piero_t = 0.0
		world._notify("Piero s'éloigne sans un bruit. Il ne faut pas l'approcher.", 2.6)
		return
	_piero.look_at(Vector3(pp.x, cp.y, pp.z), Vector3.UP, true)
	if not moving:
		if _piero_state != "sit":
			_piero_state = "sit"
		_piero.scale = Vector3(1, 0.85, 0.85)
		return
	_piero.scale = Vector3.ONE
	_piero_state = "follow"
	if d > 5.5:
		if _ray_len(cp + Vector3(0, 0.3, 0), rel.normalized(), d) >= d - 0.6:
			_piero.global_position += rel.normalized() * minf(3.0 * dt, d - 5.0)
		elif d > 9.0:
			# hors de vue derriere un mur : il reprend sa place, a distance, dans le dos de l'errant
			var back: Vector3 = -((world.player.cam as Camera3D).global_transform.basis.z * Vector3(1, 0, 1)).normalized()
			var tgt: Vector3 = Vector3(pp.x, cp.y, pp.z) + back * 6.0
			if _ray_len(pp + Vector3(0, 0.3, 0), back, 6.0) >= 5.9:
				_piero.global_position = tgt

func _step_crematorium(dt: float) -> bool:
	if _lvl != "3-id":
		return false
	var t := temp3(floor3)
	if t < -20.0:
		world.player.sanity = clampf(world.player.sanity - 0.004 * dt * (1.0 + (-20.0 - t) / 25.0), 0.0, 1.0)
	if t <= -40.0:
		_cold3_t += dt
		if _cold3_t > 60.0 and _cold3_t - dt <= 60.0:
			world._notify("Vos doigts ne répondent plus. Redescendez.", 3.0)
		if _cold3_t > 150.0:
			_canon_death("LE FROID DE L'ÉTAGE %d VOUS A EMPORTÉ." % floor3)
			return true
	else:
		_cold3_t = maxf(_cold3_t - dt, 0.0)
	if t > 30.0:
		world.player.sanity = clampf(world.player.sanity - 0.001 * dt, 0.0, 1.0)
	# neige au-dessus du 650e
	if floor3 >= 650:
		if _snow3 == null:
			_snow3 = GPUParticles3D.new()
			_snow3.amount = 900
			_snow3.lifetime = 4.0
			_snow3.visibility_aabb = AABB(Vector3(-12, -6, -12), Vector3(24, 12, 24))
			var pm := ParticleProcessMaterial.new()
			pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
			pm.emission_box_extents = Vector3(9, 0.2, 9)
			pm.direction = Vector3(0.1, -1, 0.05); pm.spread = 25.0
			pm.initial_velocity_min = 0.5; pm.initial_velocity_max = 1.1
			pm.gravity = Vector3(0, -0.4, 0)
			_snow3.process_material = pm
			var qm := QuadMesh.new(); qm.size = Vector2(0.03, 0.03)
			var sm := StandardMaterial3D.new()
			sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			sm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
			sm.albedo_color = Color(0.95, 0.97, 1.0)
			qm.material = sm
			_snow3.draw_pass_1 = qm
			world.add_child(_snow3)
		_snow3.global_position = world.player.global_position + Vector3(0, 2.6, 0)
	elif _snow3 != null:
		_snow3.queue_free(); _snow3 = null
	# voix de Hound plus aigue, dans les etages extremes
	if floor3 >= 350 or floor3 <= -50:
		_howl3_t -= dt
		if _howl3_t <= 0.0:
			_howl3_t = randf_range(40.0, 90.0)
			var a := randf() * TAU
			world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("canon_warp_whistle.wav", false), world.player.position + Vector3(cos(a) * 18.0, 1.0, sin(a) * 18.0), -12.0, 1.8, 40.0)
			if not _howl3_heard:
				_howl3_heard = true
				world._notify("Un hurlement, plus aigu que celui d'un Hound, monte de la cage d'escalier.", 3.2)
	_step_piero(dt)
	return false

# ------------------------------------------------------------------ L10-ID : Industrial Suburbia
# wiki : toujours la nuit ; les maisons hors de vue disparaissent et sont remplacees (pas les boutiques) ;
# au-dela de 44 h d'exposition (1 h = 1 min de jeu, comme au 14-ID), paranoia et hallucinations : des yeux
# aux fenetres ; l'avant-poste Abiprasada soigne (therapie) ; le Pelari traverse les rues en courant, et lui
# barrer la route, c'est l'effacement total.
const PAR10_ONSET := 2640.0
var _par10_t := 0.0
var _par10_note := 0
var _swap10_t := 1.5
var swaps10 := 0
var _eyes10: Node3D = null
var _eyes10_t := 0.0
var _run10: Node3D = null
var _run10_t := 90.0
var _run10_dir := Vector3.ZERO
var _run10_left := 0.0
var _run10_step := 0.0
var _sub_note_t := -1.0

func _setup_suburbia(on: bool) -> void:
	if _eyes10 != null and is_instance_valid(_eyes10):
		_eyes10.queue_free()
	_eyes10 = null
	if _run10 != null and is_instance_valid(_run10):
		_run10.queue_free()
	_run10 = null
	_par10_t = 0.0
	_par10_note = 0
	_run10_t = randf_range(70.0, 130.0)
	_sub_note_t = 2.5 if on else -1.0
	if on:
		var env: Environment = world.world_env.environment if world.world_env != null else null
		if env != null:
			env.background_color = Color(0.02, 0.025, 0.045)
			env.ambient_light_color = Color(0.32, 0.36, 0.5)

func _step_suburbia(dt: float) -> bool:
	if _lvl != "10-id":
		return false
	if _sub_note_t > 0.0:
		_sub_note_t -= dt
		if _sub_note_t <= 0.0:
			world._notify("Une banlieue industrielle, la nuit. Les pavés sont froids et secs. Ne regardez pas trop les fenêtres.", 4.0)
	_par10_t += dt
	if _near_outpost(22.0):
		if _par10_t > 120.0:
			world._notify("Les psychologues d'Abiprasada vous examinent. La paranoïa reflue.", 3.0)
		_par10_t = 0.0
		_par10_note = 0
	if _par10_t > PAR10_ONSET:
		var k := 1.0 if _par10_t < PAR10_ONSET + 1200.0 else 2.5
		world.player.sanity = clampf(world.player.sanity - 0.003 * k * dt, 0.0, 1.0)
		if _par10_note == 0:
			_par10_note = 1
			world._notify("Quarante-quatre heures. Aux fenêtres, des yeux vous fixent. Gagnez l'avant-poste Abiprasada.", 4.0)
		elif _par10_note == 1 and k > 1.0:
			_par10_note = 2
			world._notify("Vous n'arrivez plus à avaler quoi que ce soit. Quittez ce niveau.", 3.6)
		_eyes10_t -= dt
		if _eyes10_t <= 0.0:
			_eyes10_t = 5.0
			_place_eyes10()
	elif _eyes10 != null and is_instance_valid(_eyes10):
		_eyes10.queue_free(); _eyes10 = null
	_swap10_t -= dt
	if _swap10_t <= 0.0:
		_swap10_t = 1.5
		_swap_houses10()
	return _step_runner10(dt)

func _swap_houses10() -> void:
	var cam: Camera3D = world.player.cam
	var fwd := -cam.global_transform.basis.z
	for cv in world.loaded.values():
		for ch in (cv as Node3D).get_children():
			if not (ch is Node3D) or not ch.has_meta("house10"):
				continue
			var hp: Vector3 = (ch as Node3D).global_position + Vector3(0, 1.5, 0)
			var to := hp - cam.global_position
			if to.length() < 14.0:
				continue
			if fwd.dot(to.normalized()) > 0.2:
				continue   # dans le champ de vision : la maison reste
			if randf() > 0.25:
				continue
			var vis := -1
			for i in 4:
				if (ch.get_child(i) as Node3D).visible:
					vis = i
			var nv := (vis + 1 + randi() % 3) % 4
			for i in 4:
				(ch.get_child(i) as Node3D).visible = i == nv
			swaps10 += 1

func _place_eyes10() -> void:
	if _eyes10 != null and is_instance_valid(_eyes10):
		_eyes10.queue_free()
	_eyes10 = Node3D.new()
	world.add_child(_eyes10)
	var pp: Vector3 = world.player.global_position
	var white := _mat(Color(0.9, 0.9, 0.85), 1.2)
	var pupil := _mat(Color(0.0, 0.0, 0.0))
	var n := 0
	for cv in world.loaded.values():
		for ch in (cv as Node3D).get_children():
			if n >= 8 or not (ch is Node3D) or not ch.has_meta("house10"):
				continue
			var h := ch as Node3D
			if h.global_position.distance_to(pp) > 28.0:
				continue
			var vis := 0
			for i in 4:
				if (h.get_child(i) as Node3D).visible:
					vis = i
			# fenetre de droite (toujours presente) ; la facade avant regarde +z local
			var bsz := Vector3(5.2, 3.0, 4.2)
			for mi in (h.get_child(vis) as Node3D).get_children():
				if mi is MeshInstance3D and (mi as MeshInstance3D).mesh is BoxMesh and ((mi as MeshInstance3D).mesh as BoxMesh).size.y > 2.5:
					bsz = ((mi as MeshInstance3D).mesh as BoxMesh).size
					break
			var wpos := h.global_transform * Vector3(bsz.x * 0.3, 1.58, bsz.z * 0.5 + 0.09)
			var look := (pp + Vector3(0, 1.6, 0) - wpos).normalized()
			for s in [-0.09, 0.09]:
				var side: Vector3 = h.global_transform.basis.x.normalized() * float(s)
				var e := MeshInstance3D.new()
				var es := SphereMesh.new(); es.radius = 0.035; es.height = 0.05
				e.mesh = es; e.material_override = white; e.position = wpos + side
				_eyes10.add_child(e)
				var pu := MeshInstance3D.new()
				var ps := SphereMesh.new(); ps.radius = 0.016; ps.height = 0.03
				pu.mesh = ps; pu.material_override = pupil; pu.position = wpos + side + look * 0.03
				_eyes10.add_child(pu)
			n += 1

func _step_runner10(dt: float) -> bool:
	if _run10 == null:
		_run10_t -= dt
		if _run10_t <= 0.0:
			_run10_t = randf_range(80.0, 160.0)
			if not _spawn_runner10():
				_run10_t = 15.0
		return false
	var sp := 11.0
	_run10.global_position += _run10_dir * sp * dt
	_run10_left -= sp * dt
	var ph := _level_t * 14.0
	for i in _run10.get_child_count():
		var ch := _run10.get_child(i) as Node3D
		if ch.has_meta("leg"):
			ch.rotation.x = sin(ph + float(ch.get_meta("leg")) * PI) * 0.8
	_run10_step -= dt
	if _run10_step <= 0.0:
		_run10_step = 0.17
		world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("step_concrete_%d.wav" % (randi() % 4), false), _run10.global_position, -1.0, 1.15, 50.0)
	var rel: Vector3 = world.player.global_position - _run10.global_position
	rel.y = 0.0
	if rel.length() < 0.85:
		_run10.queue_free(); _run10 = null
		_canon_death("LE PELARI VOUS A EFFACÉ. IL NE FALLAIT PAS LUI BARRER LA ROUTE.")
		return true
	if _run10_left <= 0.0:
		_run10.queue_free(); _run10 = null
	return false

func _spawn_runner10() -> bool:
	var base: Vector3 = world.player.global_position
	var pp := base + Vector3(0, 1.0, 0)
	var best := Vector3.ZERO
	var best_d := 0.0
	for dv: Vector3 in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var d := _ray_len(pp, dv, 60.0)
		if d > best_d:
			best_d = d; best = dv
	if best_d < 25.0:
		return false
	var back := _ray_len(pp, -best, 40.0)
	_run10_dir = -best
	_run10_left = (best_d - 2.0) + maxf(back - 2.0, 0.0)
	_run10 = Node3D.new()
	_run10.name = "Pelari"
	world.add_child(_run10)
	_run10.global_position = Vector3(base.x, base.y, base.z) + best * (best_d - 2.0)
	_run10.look_at(_run10.global_position + _run10_dir, Vector3.UP, true)
	var skin := _mat(Color(0.05, 0.05, 0.06), 0.0, 0.9)
	_box(_run10, Vector3(0.34, 0.85, 0.22), Vector3(0, 1.45, 0), skin)
	var head := MeshInstance3D.new()
	var hs := SphereMesh.new(); hs.radius = 0.13; hs.height = 0.3
	head.mesh = hs; head.material_override = skin; head.position = Vector3(0, 2.05, 0.05)
	_run10.add_child(head)
	for ex in [-0.045, 0.045]:
		_box(_run10, Vector3(0.03, 0.02, 0.01), Vector3(ex, 2.08, 0.18), _mat(Color(0.95, 0.95, 0.9), 3.0))
	for k in 2:
		var leg := Node3D.new()
		leg.position = Vector3(-0.1 + k * 0.2, 1.05, 0)
		leg.set_meta("leg", k)
		_run10.add_child(leg)
		_box(leg, Vector3(0.11, 1.05, 0.11), Vector3(0, -0.52, 0), skin)
		var arm := Node3D.new()
		arm.position = Vector3(-0.24 + k * 0.48, 1.8, 0)
		arm.set_meta("leg", 1 - k)
		_run10.add_child(arm)
		_box(arm, Vector3(0.08, 0.8, 0.08), Vector3(0, -0.4, 0), skin)
	world._notify("Des pas de course martèlent les pavés... Le Pelari ! Écartez-vous de sa route.", 3.0)
	return true

# ------------------------------------------------------------------ L15-ID : Tayangan Nirwaras
# wiki : regarder longtemps les informations donne l'impression d'etre chez soi et l'envie de ne
# plus repartir (comme une drogue ; l'eau d'amande aide) ; la lumiere de la Tete de Tube donne le vertige.
func _step_tv_maze(dt: float) -> void:
	if _lvl != "15-id":
		return
	var cam: Camera3D = world.player.cam
	var fwd := -cam.global_transform.basis.z
	var watching := false
	var dazzled := false
	for cv in world.loaded.values():
		var cc: Dictionary = (cv as Node3D).get_meta("canon", {})
		for s: Dictionary in cc.get("tvnews", []):
			var to_s := ((cv as Node3D).position + Vector3(float(s["x"]), 0.5, float(s["z"]))) - cam.global_position
			if to_s.length() < 4.0 and fwd.dot(to_s.normalized()) > 0.93:
				watching = true
		for s: Dictionary in cc.get("tubeheads", []):
			var to_h := ((cv as Node3D).position + Vector3(float(s["x"]), 3.0, float(s["z"]))) - cam.global_position
			if to_h.length() < 22.0 and fwd.dot(to_h.normalized()) > 0.95:
				dazzled = true
	_nost_t = (_nost_t + dt) if watching else maxf(_nost_t - dt * 0.5, 0.0)
	if _nost_t > 8.0 and _nost_on <= 0.0:
		_nost_on = 60.0
		world._notify("Les vieilles informations vous bercent. Vous vous sentez chez vous... pourquoi repartir ?", 3.6)
	if _nost_on > 0.0:
		_nost_on -= dt
		world.player.sanity = clampf(world.player.sanity + 0.004 * dt, 0.0, 1.0)
		world.player.traction = 0.35   # les jambes ne veulent plus partir
		var cured := false
		if _nost_on > 0.0 and _nost_on < 50.0 and world.store.inventory_count("almond_water") > 0:
			cured = world.store.use_from_inventory("almond_water")
			if cured:
				world._notify("L'eau d'amande dissipe l'envie de rester.", 2.4)
		if cured or _nost_on <= 0.0:
			_nost_on = 0.0
			world.player.traction = 1.0
	if dazzled:
		if _dizzy_t <= 0.0:
			_dz_fov = cam.fov
			world._notify("Une lumière blanche vous transperce. Tout tourne.", 2.6)
		_dizzy_t += dt
		cam.fov = _dz_fov + sin(_level_t * 3.1) * 10.0 * minf(_dizzy_t, 1.0)
		world.player.sanity = clampf(world.player.sanity - 0.03 * dt, 0.0, 1.0)
	elif _dizzy_t > 0.0:
		_dizzy_t = 0.0
		cam.fov = _dz_fov

# ------------------------------------------------------------------ L17-ID : Balihud Hotel
# wiki : ne jamais fixer les statues (malaise puis sentiment durable d'etre observe) ; entrer dans
# une zone deformee deforme le corps comme les structures, s'y attarder fait disparaitre ; tremper
# plus d'une heure dans le bain mene a l'ocean.
func _step_balihud(dt: float) -> bool:
	var cam: Camera3D = world.player.cam if "cam" in world.player else null
	if _lvl != "17-id":
		if _fov_base > 0.0 and cam != null:
			cam.fov = _fov_base
		_fov_base = -1.0
		return false
	var cv := _cur_cv()
	if cv == null or cam == null:
		return false
	if _fov_base < 0.0:
		_fov_base = cam.fov
	var c: Dictionary = cv.get_meta("canon", {})
	var p: Vector3 = world.player.position
	var lp := p - cv.position
	# regard sur les statues
	var fwd := -cam.global_transform.basis.z
	var staring := false
	for s: Dictionary in c.get("statues", []):
		var to_s := (cv.position + Vector3(float(s["x"]), 1.3, float(s["z"]))) - cam.global_position
		if to_s.length() < 9.0 and fwd.dot(to_s.normalized()) > 0.965:
			staring = true
	_stare_t = (_stare_t + dt) if staring else maxf(_stare_t - dt * 0.5, 0.0)
	if _stare_t > 3.0:
		world.player.sanity = clampf(world.player.sanity - 0.05 * dt, 0.0, 1.0)
		if _watched_t <= 0.0:
			world._notify("Un malaise vous serre la gorge. Ne fixez jamais les statues.", 3.2)
		_watched_t = 90.0
	if _watched_t > 0.0:
		_watched_t -= dt
		_watch_note_t -= dt
		world.player.sanity = clampf(world.player.sanity - 0.004 * dt, 0.0, 1.0)
		if _watch_note_t <= 0.0:
			_watch_note_t = randf_range(18.0, 30.0)
			world._notify("Vous vous sentez observé.", 2.0)
	# zone deformee
	var in_d := false
	for d: Dictionary in c.get("distort", []):
		if absf(lp.x - float(d["x"])) < float(d["w"]) * 0.5 and absf(lp.z - float(d["z"])) < float(d["d"]) * 0.5:
			in_d = true
	if in_d:
		if _distort_t == 0.0:
			world._notify("Le couloir se tord... et votre corps avec lui. Sortez de la zone !", 3.0)
		_distort_t += dt
		cam.fov = _fov_base + sin(_level_t * 2.3) * 14.0 * minf(_distort_t, 1.0)
		world.player.sanity = clampf(world.player.sanity - 0.03 * dt, 0.0, 1.0)
		if _distort_t > 6.0:
			_distort_t = 0.0
			cam.fov = _fov_base
			world.transition_to_level(world._pick_improbable(), "VOUS AVEZ PRIS LE MAUVAIS COULOIR. PERSONNE NE VOUS REVERRA À L'HÔTEL.")
			return true
	elif _distort_t > 0.0:
		_distort_t = 0.0
		cam.fov = _fov_base
	# bain : le temps se dilate dans l'eau chaude (1 s = 1 min) ; au-dela d'une heure -> l'ocean
	var in_b := false
	for b: Dictionary in c.get("baths", []):
		if absf(lp.x - float(b["x"])) < float(b["w"]) * 0.5 - 0.1 and absf(lp.z - float(b["z"])) < float(b["d"]) * 0.5 - 0.1:
			in_b = true
	if in_b:
		_bath_t += dt
		var mins := int(_bath_t)
		if mins / 15 != _bath_note:
			_bath_note = mins / 15
			world._notify("Vous trempez dans l'eau chaude... %d min" % mins, 2.0)
		world.player.sanity = clampf(world.player.sanity + 0.01 * dt, 0.0, 1.0)
		if _bath_t > 60.0:
			_bath_t = 0.0
			world.transition_to_level(_target_level("7"), "PLUS D'UNE HEURE DANS LE BAIN... L'EAU DEVIENT SALÉE, PUIS L'OCÉAN VOUS EMPORTE.")
			return true
	else:
		_bath_t = 0.0
		_bath_note = -1
	return false

# ------------------------------------------------------------------ L163 : la bordure qui attire
# ilot fini (CanonGen.VOID_R) : dans les 30 derniers metres, le vide tire l'errant vers le bord ;
# la chute mene au Level 254 (theorie interne du rapport).
func _step_void_edge(dt: float) -> void:
	if _lvl != "163":
		return
	var p: Vector3 = world.player.position
	var off := Vector2(p.x - 17.5, p.z - 13.5)
	var d := off.length()
	var edge: float = float(G.VOID_R["163"]) - 24.0
	var k := clampf((d - (edge - 30.0)) / 30.0, 0.0, 1.0)
	if k <= 0.0 or d < 0.01:
		return
	var push := off / d * (0.25 + 1.1 * k * k) * dt
	world.player.position += Vector3(push.x, 0.0, push.y)
	if k > 0.5 and _level_t - _edge_note_t > 12.0:
		_edge_note_t = _level_t
		world._notify("Le bord du monde vous attire. Le vide en dessous semble vous appeler.", 3.0)
var _edge_note_t := -99.0

# ------------------------------------------------------------------ L37 : le bon etat d'esprit
func _step_headspace(dt: float) -> void:
	if _head_t < 0.0:
		return
	var p: Vector3 = world.player.position
	if Vector2(p.x - _head_pos.x, p.z - _head_pos.z).length() > 0.45 or world.player.sanity < 0.25:
		_head_t = -1.0
		world._notify("Le calme vous échappe. L'eau reprend son vacarme.", 2.2)
		return
	_head_t += dt
	if _head_t >= 8.0:
		_head_t = -1.0
		world.transition_to_level(_target_level("exit"), "VOUS AVEZ TROUVÉ LE BON ÉTAT D'ESPRIT. LE BASSIN VOUS LAISSE PARTIR.")

# ------------------------------------------------------------------ The Blue Channel
# meta-enveloppe externe accessible aux limites de tout niveau : a l'approche (dernier 600 m),
# le brouillard vire au bleu absolu ; au-dela de la limite, on quitte le niveau.
func _step_blue_channel() -> bool:
	var p: Vector3 = world.player.position
	var d := Vector2(p.x - 17.5, p.z - 13.5).length()
	var k := clampf((d - (BLUE_CHANNEL_M - 600.0)) / 600.0, 0.0, 1.0)
	if absf(k - _blue_k) > 0.01 and world.world_env != null and not _env_base.is_empty():
		var env: Environment = world.world_env.environment
		env.fog_light_color = (_env_base.get("fog", env.fog_light_color) as Color).lerp(Color(0.05, 0.16, 0.55), k)
	_blue_k = k
	if d > BLUE_CHANNEL_M:
		world.transition_to_level(world._pick_improbable(), "VOUS AVEZ ATTEINT THE BLUE CHANNEL. LE NIVEAU N'A PLUS DE BORD.")
		return true
	return false

# ------------------------------------------------------------------ latence sonore (L696, etages negatifs)
# deux AudioEffectDelay en serie (chacun plafonne a 1,5 s par Godot), son direct coupe.
var _lat_fx2: AudioEffectDelay
var _lat_ms: float = -1.0
func _set_latency(ms: float) -> void:
	if absf(ms - _lat_ms) < 1.0:
		return
	_lat_ms = ms
	var idx := AudioServer.get_bus_index(BkrAudioEngine.BUS_NAME)
	if idx < 0:
		return
	if _lat_fx == null:
		_lat_fx = AudioEffectDelay.new(); _lat_fx2 = AudioEffectDelay.new()
		for fx: AudioEffectDelay in [_lat_fx, _lat_fx2]:
			fx.dry = 0.0
			fx.tap1_level_db = 0.0
			fx.tap1_pan = 0.0
			fx.tap2_active = false
			fx.feedback_active = false
			AudioServer.add_bus_effect(idx, fx, 0)
	var on := ms > 1.0
	for fx: AudioEffectDelay in [_lat_fx, _lat_fx2]:
		fx.tap1_active = on
		fx.tap1_delay_ms = maxf(ms * 0.5, 1.0)
	for i in AudioServer.get_bus_effect_count(idx):
		var e := AudioServer.get_bus_effect(idx, i)
		if e == _lat_fx or e == _lat_fx2:
			AudioServer.set_bus_effect_enabled(idx, i, on)

# ------------------------------------------------------------------ Wi-Fi stable (rapport 4.3)
func _use_wifi(it: Dictionary) -> void:
	var p: Vector3 = world.player.position
	var best := INF
	var bp := Vector3.ZERO
	var label := ""
	for cv: ChunkView in _live_chunks():
		for th in (cv.get_meta("canon_live") as Dictionary)["thresholds"]:
			var tp: Vector3 = cv.position + (th["pos"] as Vector3)
			var dd := tp.distance_to(p)
			if dd < best and cv.interactables.has(th):
				best = dd; bp = tp; label = str(th.get("label", "seuil"))
	if best == INF:
		world._notify("Wi-Fi : %d barres. Aucune sortie cartographiée à portée." % int(it.get("bars", 3)), 3.0)
		return
	var fwd: Vector3 = -(world.player.global_transform.basis.z as Vector3)
	var to: Vector3 = bp - p
	to.y = 0.0
	var ang := rad_to_deg(Vector2(fwd.x, fwd.z).angle_to(Vector2(to.x, to.z)))
	var side := "devant vous" if absf(ang) < 45.0 else ("derrière vous" if absf(ang) > 135.0 else ("à votre droite" if ang > 0.0 else "à votre gauche"))
	world._notify("Wi-Fi : %d barres. Carte téléchargée — %s à %d m, %s." % [int(it.get("bars", 3)), label, int(best), side], 5.0)

# Regle 30 : le bourdonnement des neons est module par un bruit lent entre -6 et +12 dB
# (moyenne ramenee a 0 dB autour du niveau de mixage choisi).
var _hum_noise: FastNoiseLite
var _hum_mod_t := 0.0
var _hum_clock := 0.0
var hum_mod_db := 0.0
func _step_hum_mod(dt: float) -> void:
	_hum_clock += dt
	_hum_mod_t -= dt
	if _hum_mod_t > 0.0:
		return
	_hum_mod_t = 0.1
	if _hum_noise == null:
		_hum_noise = FastNoiseLite.new()
		_hum_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		_hum_noise.frequency = 0.04   # une ondulation toutes les ~25 s
		_hum_noise.seed = 6060
	var n := clampf(_hum_noise.get_noise_1d(_hum_clock) * 0.85 + 0.5, 0.0, 1.0)
	hum_mod_db = lerpf(-6.0, 12.0, n)
	for ap in get_tree().get_nodes_in_group("neon_hum"):
		(ap as AudioStreamPlayer3D).volume_db = float(ap.get_meta("hum_base_db", -19.5)) + hum_mod_db - 3.0

func in_pocket() -> bool:
	return world != null and world.player != null and world.player.position.y > G.POCKET_Y - 8.0

# ------------------------------------------------------------------ changement de niveau
func _on_level_changed() -> void:
	var prev_lvl := _lvl
	_lvl = world.cur_level
	_latch = false
	if portals != null:
		portals.clear()
	_frag = {}
	_walked = 0.0
	_level_t = 0.0
	_win188_t = randf_range(120.0, 180.0)
	_pace_len = randf_range(180.0, 350.0)
	_pace_d = 0.0
	_pace_phase = "calme"
	_morph_t = 0.0
	_morph_done = false
	_elev_open = false
	_head_t = -1.0
	_blue_k = 0.0
	_setup_silent_ascent(_lvl == "16-id")
	_setup_land_of_earth(_lvl == "14-id")
	_setup_atrium188(_lvl == "188")
	_setup_crematorium(_lvl == "3-id", prev_lvl)
	_setup_suburbia(_lvl == "10-id")
	_nost_t = 0.0
	_nost_on = 0.0
	if _dizzy_t > 0.0 and world.player != null:
		world.player.cam.fov = _dz_fov
	_dizzy_t = 0.0
	# L33-ID (wiki) : anomalie cognitive, l'errant se sent immediatement calme en entrant
	_calm_note_t = -1.0
	if _lvl == "33-id" and world.player != null:
		world.player.sanity = clampf(world.player.sanity + 0.3, 0.0, 1.0)
		_calm_note_t = 3.0
	if _lvl != "696":
		world.set_meta("l696_floor", 0)
		_set_latency(0.0)
	_flick_amp = randf_range(0.12, 0.25)
	_last_pos = world.player.position
	var env: Environment = world.world_env.environment if world.world_env != null else null
	_env_base = {}
	if env != null:
		_env_base = {"fog": env.fog_light_color, "amb": env.ambient_light_color, "amb_e": env.ambient_light_energy, "bg": env.background_color}
	# L6 : obscurite qui etouffe meme la torche (x0,12)
	var fl: SpotLight3D = world.player._flashlight
	if fl != null:
		fl.light_energy = _torch_base * (0.12 if _lvl == "6" else 1.0)
		fl.spot_range = 32.0 * (0.35 if _lvl == "6" else 1.0)
	_apply_acoustic_mismatch()

# acousticMismatch (rapport 6.4) : la reverb ne correspond pas a la piece vue
func _apply_acoustic_mismatch() -> void:
	var ae = world.audio_eng
	if ae == null or ae._reverb == null:
		return
	var rv: AudioEffectReverb = ae._reverb
	if _predelay_base < 0.0:
		_predelay_base = rv.predelay_msec
	rv.predelay_msec = _predelay_base
	rv.predelay_feedback = 0.4
	match _lvl:
		"37":
			# Poolrooms : la reverb suit le bus de l'archetype (rapports Poolrooms, 6 bus, « silence
			# reverberant ») ; l'etouffement anormal ne vaut que pour le bus Sublimity_Anomalous et le
			# reglage joueur « Sublimity ». Le son sec force partout (RT60 ~0,25 s) ecrasait les 6 bus :
			# couloir R01 mesure a 1,3 s au lieu de ~6 s (reponse impulsionnelle, --write-movie)
			ae.mismatch = {}
		"6":
			# Lights Out : ITDG > 45 ms + echo metallique
			rv.predelay_msec = 62.0
			rv.predelay_feedback = 0.62
			ae.mismatch = {"size": 0.55, "damp": 0.08, "wet": 0.34}
		"188", "21":
			# atrium / couloirs de portes : quasi-silence, aucune queue de reverb
			ae.mismatch = {"size": 0.05, "damp": 1.0, "wet": 0.02}
		_:
			ae.mismatch = {}

# ------------------------------------------------------------------ construction des chunks
func _build_pending() -> void:
	var any := false
	for key in world.loaded.keys():
		var cv := world.loaded[key] as ChunkView
		if cv == null or cv.has_meta("canon_built"):
			continue
		cv.set_meta("canon_built", true)
		var c: Dictionary = cv.get_meta("canon", {})
		if c.is_empty():
			continue
		var parts := str(key).split(",")
		var consumed: Dictionary = world._consumed_for(int(parts[0]), int(parts[1]))
		var built := BkrCanonView.build(cv, c, world.mats, world.laws, consumed)
		cv.set_meta("canon_live", built)
		if portals != null:
			portals.register_chunk(cv, built)
		any = true
		if not world.shot_mode:
			for em in built["emitters"]:
				if bool(em.get("loop", true)):
					var ap := AudioStreamPlayer3D.new()
					var st := BkrAudioSynth.load_wav(str(em["snd"]), true)
					if st != null:
						BkrAudioEngine.configure_3d_loop(ap, st, Vector3(float(em["x"]), float(em["y"]), float(em["z"])), float(em["db"]), float(em["maxd"]))
						cv.add_child(ap)
		if not built["mutables"].is_empty():
			world._nav_dirty = true
	if any:
		world._step_light_lod()   # les lampes canon entrent tout de suite dans le budget

func _live_chunks() -> Array:
	var res: Array = []
	for cv in world.loaded.values():
		if cv != null and is_instance_valid(cv) and (cv as Node).has_meta("canon_live"):
			res.append(cv)
	return res

func _cur_cv() -> ChunkView:
	var pc: Vector2i = world._player_chunk()
	return world.loaded.get("%d,%d" % [pc.x, pc.y]) as ChunkView

# ================================================================== sas coudes
func _in_zone(cv: ChunkView, s: Vector3, dir: int, p: Vector3) -> bool:
	if p.y < s.y - 0.6 or p.y > s.y + 2.4:
		return false
	var q := G.local_to_sas(Vector2(s.x, s.z), dir, Vector2(p.x - cv.position.x, p.z - cv.position.z))
	return G.SAS_ZONE.has_point(q)

func _step_sas() -> bool:
	var p: Vector3 = world.player.position
	var any := false
	for cv: ChunkView in _live_chunks():
		var live: Dictionary = cv.get_meta("canon_live")
		for pk: Dictionary in live["pockets"]:
			if str(pk.get("mode", "")) == "portal":
				continue   # porte-portail : geree par BkrPortals
			var dir := int(pk["dir"])
			var s0: Vector3 = pk["s0"]; var s1: Vector3 = pk["s1"]
			var inner: Vector3 = pk["inner"]
			var z0 := _in_zone(cv, s0, dir, p)
			var z1 := _in_zone(cv, s1, dir, p)
			var z2 := str(pk["type"]) == "l333" and inner != Vector3.ZERO and _in_zone(cv, inner, dir, p)
			if not (z0 or z1 or z2):
				continue
			any = true
			if _latch:
				continue
			var delta := Vector3.ZERO
			if z0:
				delta = s1 - s0            # entree : copie cachee
				pk["count"] = 0
				pk["depth"] = 0
			elif z1:
				delta = s0 - s1            # retour a la surface
			elif z2:
				delta = s1 - inner         # Roomception : le placard du fond ramene a l'entree
				pk["depth"] = int(pk["depth"]) + 1
				if int(pk["depth"]) >= 3:
					world._notify("Vous êtes déjà venu ici. (%d)" % int(pk["depth"]), 2.4)
			_warp(delta)
			return true
	if not any:
		_latch = false
	return false

func _warp(delta: Vector3) -> void:
	world.player.position += delta
	world.player.reset_physics_interpolation()
	_last_pos = world.player.position
	_latch = true

# ================================================================== couloirs qui bouclent / Red Rooms
func _step_loops() -> void:
	if not in_pocket():
		return
	var p: Vector3 = world.player.position
	for cv: ChunkView in _live_chunks():
		var live: Dictionary = cv.get_meta("canon_live")
		for pk: Dictionary in live["pockets"]:
			var typ := str(pk["type"])
			if typ != "loop" and typ != "red":
				continue
			var s1: Vector3 = pk["s1"]
			if absf(p.y - s1.y) > 3.0:
				continue
			var dir := int(pk["dir"])
			var q := G.local_to_sas(Vector2(s1.x, s1.z), dir, Vector2(p.x - cv.position.x, p.z - cv.position.z))
			var seg := float(pk["seg"]); var step := float(pk["step"]); var hw := float(pk["hw"])
			var o0: Vector2 = pk["o0"]
			var o3 := o0 + Vector2(-3.0 * seg, 3.0 * step)
			if int(pk["count"]) >= int(pk["n"]):
				continue
			# dans H3, au-dela de 1,2 m : on est renvoye a la meme position dans H2 (decor identique)
			if absf(q.y - o3.y) <= hw and q.x < o3.x - 1.2 and q.x > o3.x - seg:
				var back := G.sas_to_local(Vector2.ZERO, dir, seg, -step)
				world.player.position += Vector3(back.x, 0.0, back.y)
				world.player.reset_physics_interpolation()
				_last_pos = world.player.position
				pk["count"] = int(pk["count"]) + 1
				if typ == "red" and int(pk["count"]) == 2:
					world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("canon_knocks.wav", false), p + Vector3(0, 1.0, 0), -10.0, 0.8, 18.0)
				return

# ================================================================== invite (E) sur les seuils canon
func _step_prompt() -> void:
	var it: Dictionary = world._nearest_item
	if it.is_empty():
		return
	match str(it.get("kind", "")):
		"canon_threshold":
			var tk := str(it["tkind"])
			var verb := "Entrer"
			match tk:
				"ambulance", "humvee", "hearse": verb = "Monter à bord"
				"car_sit": verb = "S'asseoir"
				"grate": verb = "Soulever la grille"
				"ladder": verb = "Grimper"
				"sleep": verb = "Dormir"
				"voidstone": verb = "Toucher la roche"
				"brick_wall": verb = "Enfoncer"
				"sewer_window", "window_back": verb = "Passer la fenêtre"
				"elevator": verb = "Appeler l'ascenseur"
				"ceiling_door": verb = "Atteindre la porte"
				"train": verb = "Monter dans le wagon"
				"poster": verb = "Toucher l'affiche"
				"computer": verb = "Ouvrir l'ordinateur"
				"warp_tear": verb = "Traverser la déchirure"
				"headspace": verb = "S'asseoir et faire le vide" if _head_t < 0.0 else "Ne bougez plus..."
				"puddle_noclip": verb = "Marcher dans la flaque"
				"marine_door": verb = "Ouvrir la porte à hublot"
				"verdant_steps": verb = "Gravir les marches vertes" if _joyful() else "Gravir... (il faut une joie sincère)"
				"bar_door": verb = "Demander au barman d'ouvrir la porte du fond"
				"hotel16": verb = "Entrer dans l'hôtel abandonné"
				"tv17": verb = "Toucher l'écran du téléviseur"
				"ricefield": verb = "Toucher l'image de rizière"
				"well14": verb = "Descendre dans le puits"
				"banyan": verb = "Se glisser dans le tronc du banian"
				"tv15": verb = "Plonger dans l'écran"
				"stair3up": verb = "Monter d'un étage  (Maj+E : 25 étages)"
				"stair3dn": verb = "Descendre d'un étage  (Maj+E : 25 étages)"
				"room10": verb = "Entrer dans la chambre"
				"door25": verb = "Ouvrir la porte"
				"redacted3": verb = "Entrer dans la chambre"
				"crem3":
					if floor3 != 1:
						world.nearest_prompt = ""
						return
					verb = "Brûler un objet personnel" if not _crem_burnt else "Sortir par le fond de la salle"
				"bridge10": verb = "Traverser le pont pavé"
				"teak10": verb = "Ouvrir la porte en teck"
				"alley10": verb = "Suivre la ruelle balisée"
				"hub_door":
					verb = "Ouvrir avec une Clé de niveau" if world.store.inventory_count("level_key") > 0 else "Verrouillée — il faut une Clé de niveau"
			world.nearest_prompt = "E  —  %s  (%s)" % [verb, str(it.get("label", ""))]
		"canon_loop_exit":
			var pk: Dictionary = it.get("pocket", {})
			world.nearest_prompt = "E  —  Ouvrir la porte" if int(pk.get("count", 0)) >= int(pk.get("n", 3)) else "La porte est verrouillée..."
		"level_key", "bottled_lightning", "ariadne_string", "deuclidator", "firesalt", "royal_rations", "liquid_pain":
			world.nearest_prompt = "E  —  %s" % Items.display_name(str(it["kind"]))
		"wifi_router":
			world.nearest_prompt = "E  —  Se connecter au Wi-Fi  (%d barres, stable)" % int(it.get("bars", 3))

func _unhandled_input(event: InputEvent) -> void:
	if world == null or world.shot_mode:
		return
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k := (event as InputEventKey).keycode
	if _elev_open:
		get_viewport().set_input_as_handled()
		if k >= KEY_0 and k <= KEY_9:
			if _elev_buf.length() < 3:
				_elev_buf += str(k - KEY_0)
		elif k == KEY_BACKSPACE:
			_elev_buf = _elev_buf.substr(0, maxi(0, _elev_buf.length() - 1))
		elif k == KEY_ESCAPE:
			_elev_open = false
			world._notify("Les portes se referment.", 1.6)
			return
		elif k == KEY_ENTER or k == KEY_KP_ENTER:
			_elev_open = false
			_elevator_go(int(_elev_buf) if _elev_buf != "" else 1)
			return
		world._notify("ASCENSEUR — 382 boutons — étage : %s_   (Entrée)" % _elev_buf, 30.0)
		return
	if k != KEY_E or world._in_transition or world._dying:
		return
	if world.main_menu != null and world.main_menu.is_open:
		return
	var it: Dictionary = world._nearest_item
	if it.is_empty():
		return
	match str(it.get("kind", "")):
		"canon_threshold":
			_use_threshold(it)
		"wifi_router":
			_use_wifi(it)
		"canon_loop_exit":
			var pk: Dictionary = it.get("pocket", {})
			if int(pk.get("count", 0)) < int(pk.get("n", 3)):
				world._notify("Verrouillée. Le couloir n'a pas fini de se répéter.", 2.0)
				return
			if str(pk.get("type", "")) == "red":
				# les Red Rooms relachent le joueur dans son placard de depart
				var cv := it.get("cv") as ChunkView
				var s0: Vector3 = pk["s0"]
				world.player.position = (cv.position if cv != null else Vector3.ZERO) + G_spos(s0, int(pk["dir"]), 0.0, -0.9, 0.95)
				world.player.reset_physics_interpolation()
				_latch = true
				world._notify("Vous ressortez du placard. Il n'y a plus de rouge.", 2.6)
			elif str(pk.get("type", "")) == "stair":
				world._stair_loops = 0
				world.transition_to_level(world._pick_exit(), "L'ESCALIER S'ARRÊTE ENFIN...")
			else:
				world.transition_to_level(world._pick_exit(), "LE COULOIR S'OUVRE ENFIN...")

static func G_spos(o: Vector3, dir: int, u: float, v: float, y: float) -> Vector3:
	var q := G.sas_to_local(Vector2(o.x, o.z), dir, u, v)
	return Vector3(q.x, o.y + y, q.y)

# niveau "sur" au hasard : survie de classe 0-1 ou habitable selon la fiche du wiki
func pick_safe_level() -> String:
	var safe: Array = []
	for num in world.graph.levels.keys():
		var sdv := str(world.graph.levels[num].get("survival_difficulty", ""))
		if (sdv == "0" or sdv == "1" or sdv == "habitable") and str(num) != world.cur_level:
			safe.append(str(num))
	if safe.is_empty():
		return world._pick_exit()
	safe.sort()
	return safe[randi() % safe.size()]

func _target_level(to: String) -> String:
	if to == "exit" or to == "back" or to == "":
		return world._pick_exit()
	if to == "safe":
		return pick_safe_level()
	if to == "17-id" and not world.graph.has_level("17-id"):
		# Balihud Hotel (17-ID) n'est pas au catalogue : un niveau sur l'attend
		return pick_safe_level()
	if to == "silent_ascent":
		# The Silent Ascent n'est pas au catalogue (l'intro du wiki renvoie au "niveau silencieux",
		# Level 16-ID, absent lui aussi) : lieu de repos -> on debouche sur un niveau sur et calme
		if world.graph.has_level("16-id"):
			return "16-id"
		return pick_safe_level()
	if world.graph.has_level(to):
		return to
	if to.ends_with("-id"):
		# niveaux du wiki indonesien sans fiche (14-ID, 15-ID...) : on debouche sur un niveau sur
		return pick_safe_level()
	return world._pick_improbable()

func _canon_death(caption: String) -> void:
	world.store.player["deaths"] = int(world.store.player.get("deaths", 0)) + 1
	world._play_fx_2d("entity_attack.wav", -4.0, 0.7)
	world.transition_to_level(world.cur_level, "%s   (mort n°%d)" % [caption, int(world.store.player["deaths"])])

func _use_threshold(it: Dictionary) -> void:
	var tk := str(it["tkind"])
	var to := str(it.get("to", ""))
	world.player.trigger_hand_gesture("door_push")
	match tk:
		"elevator":
			_elev_open = true
			_elev_buf = ""
			world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("ui_hover.wav", false), world.player.position, -8.0, 0.6, 10.0)
			world._notify("ASCENSEUR — 382 boutons — étage : _   (chiffres puis Entrée)", 30.0)
			return
		"window_back":
			world.transition_to_level(_target_level("back"), "VOUS REPASSEZ LA FENÊTRE...")
			return
		"headspace":
			# L37 : seul le bon etat d'esprit fait sortir. Rester immobile et serein 8 s.
			if _head_t < 0.0:
				_head_t = 0.0
				_head_pos = world.player.position
				world._notify("Vous vous asseyez au bord de l'eau. Ne bougez plus. Respirez.", 3.0)
			return
		"marine_door":
			if to == "same":
				world.audio_eng.play_3d_oneshot(BkrAudioSynth.real("door_locked_rattle"), world.player.position, -8.0, 0.8, 12.0)
				world._notify("Derrière le hublot : du béton nu. La porte ne mène nulle part.", 2.4)
				return
		"verdant_steps":
			_verdant_t = 0.0
			_verdant_try(it, _cur_cv())
			return
		"tv17":
			# wiki : faible chance de no-clip a travers le televiseur -> Saneless Show (15-ID)
			if randf() < 0.15:
				world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("noclip_tear.wav", false), world.player.position, -4.0, 1.1, 20.0)
				world.transition_to_level(_target_level(to), "VOTRE MAIN TRAVERSE L'ÉCRAN... LA NEIGE VOUS AVALE.")
			else:
				world._notify("Neige statique. L'écran reste froid sous vos doigts.", 2.2)
			return
		"well14":
			# wiki : redescendre dans le puits ramene au 10-ID
			world.transition_to_level(_target_level(to), "VOUS DESCENDEZ L'ÉCHELLE DU PUITS... L'EAU N'A PAS DE FOND.")
			return
		"banyan":
			# wiki : no-clip dans le banian pres du camp abandonne des Mautilus -> 3-ID
			world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("noclip_tear.wav", false), world.player.position, -4.0, 0.8, 20.0)
			world.transition_to_level(_target_level(to), "L'ÉCORCE CÈDE COMME DE L'EAU...")
			return
		"stair3up", "stair3dn":
			var n := 25 if Input.is_key_pressed(KEY_SHIFT) else 1
			var nf := floor3_step(floor3, n if tk == "stair3up" else -n)
			if nf == floor3:
				world._notify("Les marches s'arrêtent là. Personne n'est jamais allé plus loin.", 2.4)
				return
			world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("step_concrete_%d.wav" % (randi() % 4), false), world.player.position, -8.0, 1.0, 10.0)
			set_floor3(nf)
			return
		"room10":
			# wiki : une chambre au hasard du 10e etage peut mener a une maison du 10-ID
			if floor3 == 10:
				world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("door_wood_open_%d.wav" % (randi() % 8), false), world.player.position, -6.0, 1.0, 12.0)
				world.transition_to_level(_target_level(to), "LA CHAMBRE DU 10e ÉTAGE DONNE SUR UNE MAISON VIDE. DEHORS, UNE RUE PAVÉE, LA NUIT...")
			else:
				world._notify("Une chambre blanche et vide. Comme toutes les autres de cet étage.", 2.2)
			return
		"door25":
			# wiki : une porte du 25e etage mene au 14-ID
			if floor3 == 25:
				world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("door_wood_open_%d.wav" % (randi() % 8), false), world.player.position, -6.0, 1.0, 12.0)
				world.transition_to_level(_target_level(to), "LA PORTE DU 25e ÉTAGE S'OUVRE SUR DES RIZIÈRES EN TERRASSES...")
			else:
				world.audio_eng.play_3d_oneshot(BkrAudioSynth.real("door_locked_rattle"), world.player.position, -8.0, 1.0, 12.0)
				world._notify("Verrouillée. Ce n'est pas le bon étage.", 2.0)
			return
		"redacted3":
			# wiki : la chambre marquee [REDACTED] mene au 1000e etage
			world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("noclip_tear.wav", false), world.player.position, -6.0, 0.6, 16.0)
			set_floor3(FLOOR3_TOP)
			return
		"crem3":
			if floor3 != 1:
				return
			if not _crem_burnt:
				# rite des errants : bruler un objet en signe qu'on est vivant ; il ne reste aucune trace
				_crem_burnt = true
				world.player.sanity = clampf(world.player.sanity + 0.12, 0.0, 1.0)
				world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("canon_propane_hiss.wav", false), world.player.position, -8.0, 0.8, 14.0)
				world._notify("Vous brûlez un objet personnel, pour dire que vous êtes vivant. L'incinérateur ne garde aucune trace.", 3.6)
				return
			world.transition_to_level(_target_level(to), "EN SORTANT DE LA SALLE DU CRÉMATORIUM, LE COULOIR N'EST PLUS LE MÊME...")
			return
		"bridge10":
			# wiki : suivre le pont pave mene au 11-ID
			world.transition_to_level(_target_level(to), "VOUS SUIVEZ LE PONT PAVÉ. LA BANLIEUE S'EFFACE DERRIÈRE VOUS...")
			return
		"teak10", "alley10":
			# wiki : la porte en teck d'une ecole, ou la ruelle balisee par Abiprasada, mene au 9-ID
			world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("door_wood_open_%d.wav" % (randi() % 8), false), world.player.position, -6.0, 1.0, 12.0)
			world.transition_to_level(_target_level(to), "LA PORTE EN TECK GRINCE ET S'OUVRE SUR UNE AUTRE PORTE..." if tk == "teak10" else "LA RUELLE BALISÉE PAR ABIPRASADA SE RESSERRE, PUIS S'OUVRE...")
			return
		"tv15":
			# wiki : seule sortie du 15-ID, plonger dans un ecran qui montre un autre niveau
			world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("noclip_tear.wav", false), world.player.position, -4.0, 1.2, 20.0)
			world.transition_to_level(_target_level(to), "VOUS PLONGEZ DANS L'IMAGE. LE VERRE DU TUBE NE VOUS RETIENT PAS.")
			return
		"ricefield":
			# wiki : toucher l'image de riziere du couloir -> Land of Earth (14-ID)
			world.transition_to_level(_target_level(to), "LA RIZIÈRE DU TABLEAU S'OUVRE SOUS VOS DOIGTS...")
			return
		"hotel16":
			# wiki : seule sortie du L16-ID -> Level 17-ID « Balihud Hotel »
			world.transition_to_level(_target_level(to), "VOUS POUSSEZ LA PORTE DE L'HÔTEL. LES SONS REVIENNENT D'UN COUP...")
			return
		"bar_door":
			# wiki : le barman Faceling deverrouille la porte du coin -> niveau sur au hasard
			world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("door_heavy_metal.wav", false), world.player.position, -10.0, 1.2, 14.0)
			world.transition_to_level(_target_level("safe"), "LE BARMAN SANS VISAGE HOCHE LA TÊTE ET DÉVERROUILLE LA PORTE DU FOND...")
			return
		"puddle_noclip":
			world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("noclip_tear.wav", false), world.player.position, -4.0, 0.7, 20.0)
			world.transition_to_level(_target_level(to), "VOTRE PIED NE TOUCHE PAS LE FOND DE LA FLAQUE...")
			return
		"warp_tear":
			world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("noclip_tear.wav", false), world.player.position, -3.0, 1.4, 20.0)
			world.transition_to_level(_target_level(to), "LE SIFFLEMENT VOUS TRAVERSE LE CRÂNE...")
			return
		"hub_door":
			# regle 22 : la Cle de niveau est consommee, la porte est a sens unique et
			# disparait definitivement apres la traversee (despawnOnExit)
			if not world.store.use_from_inventory("level_key"):
				world._notify("Verrouillée. Une Clé de niveau l'ouvrirait.", 2.2)
				world.audio_eng.play_3d_oneshot(BkrAudioSynth.real("door_locked_rattle"), world.player.position, -8.0, 1.0, 12.0)
				return
			hub_door_despawn(str(it.get("id", "")))
			world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("door_heavy_metal.wav", false), world.player.position, -6.0, 0.95, 20.0)
			world.transition_to_level(_target_level(to), "LA CLÉ SE BRISE DANS LA SERRURE. LA PORTE N'EXISTE PLUS.")
			return
	if to == "death":
		_canon_death("CE " + str(it.get("label", "SEUIL")) + " NE MENAIT NULLE PART")
		return
	if to == "696":
		var nfl := randi_range(1, 9)
		world.set_meta("l696_floor", -nfl)
		world.transition_to_level("696", "ÉTAGE -%d" % nfl)
		return
	var caption := ""
	match tk:
		"sleep": caption = "VOUS VOUS ENDORMEZ DANS LE NOIR..."
		"ambulance": caption = "LES PORTES DE L'AMBULANCE SE REFERMENT..."
		"humvee": caption = "LE HUMVEE DÉMARRE TOUT SEUL..."
		"car_sit": caption = "VOUS FERMEZ LES YEUX AU VOLANT..."
		"train": caption = "LE WAGON TRAVERSE LE MUR..."
		"voidstone": caption = "LA ROCHE DE FOND VOUS ASPIRE..."
		"poster": caption = "L'AFFICHE DEVIENT UNE PORTE..."
		"computer": caption = "L'ÉCRAN VOUS ASPIRE, VOUS ET L'ORDINATEUR..."
		"marine_door": caption = "UNE ODEUR DE SEL... LA LUMIÈRE D'UN PHARE..."
	world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("door_heavy_metal.wav", false), world.player.position, -6.0, 0.9, 20.0)
	world.transition_to_level(_target_level(to), caption)

# ------------------------------------------------------------------ portes du Hub (regle 22)
func hub_door_despawn(id: String) -> void:
	var used: Array = world.store.player.get("hub_used", [])
	if id != "" and not id in used:
		used.append(id)
	world.store.player["hub_used"] = used
	world.store.save()
	_hide_used_hub_doors()

func _hide_used_hub_doors() -> void:
	var used: Array = world.store.player.get("hub_used", [])
	if used.is_empty():
		return
	for cv: ChunkView in _live_chunks():
		for th in (cv.get_meta("canon_live") as Dictionary)["thresholds"]:
			if str(th["tkind"]) == "hub_door" and str(th.get("id", "")) in used and cv.interactables.has(th):
				var n := th.get("node") as Node3D
				if n != null and is_instance_valid(n):
					n.visible = false
				cv.interactables.erase(th)

# ascenseur du L5 / L13 : 1-12 = meme niveau (ailleurs), 13+ = mort ou disparition
func _elevator_go(floor_n: int) -> void:
	world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("door_heavy_metal.wav", false), world.player.position, -7.0, 0.7, 14.0)
	if floor_n >= 1 and floor_n <= 12:
		var ang := randf() * TAU
		_relocate(Vector2(cos(ang), sin(ang)) * randf_range(300.0, 900.0))
		world._notify("Étage %d. Les portes s'ouvrent sur le même hôtel." % floor_n, 3.0)
	elif randf() < 0.5:
		_canon_death("ÉTAGE %d : LA CABINE NE S'EST JAMAIS ARRÊTÉE" % floor_n)
	else:
		world.transition_to_level(world._pick_improbable(), "ÉTAGE %d : VOUS AVEZ DISPARU DES REGISTRES" % floor_n)

# deplacement lointain dans le meme niveau, sur un point praticable
func _relocate(jump: Vector2) -> void:
	var p: Vector3 = world.player.position
	var y := maxf(0.9, world.laws.water_height + 0.9)
	var target := Vector2(p.x + jump.x, p.z + jump.y)
	# un saut ne doit jamais deposer le joueur dans le secteur de metamorphose : la transition
	# "sans que vous le remarquiez" doit rester progressive, a pied
	var cg: BkrCanonGen = world.gen._canon_gen
	if cg != null and cg.morph_target() != "":
		var base_m := cg.morph_at(p.x, p.z)
		for k in 16:
			var j := jump.rotated(TAU * float(k) / 16.0)
			var t := Vector2(p.x + j.x, p.z + j.y)
			if cg.morph_at(t.x, t.y) <= base_m:
				target = t
				break
	world.player.position = Vector3(target.x, y, target.y)
	world._stream(true)
	# point d'arrivee sur : jamais au-dessus d'une fosse, d'un puits ou d'un toboggan (sinon on
	# changeait de niveau des l'ouverture des portes)
	var best := target
	for k in 24:
		var q := target + (Vector2.ZERO if k == 0 else Vector2(randf_range(-14.0, 14.0), randf_range(-14.0, 14.0)))
		if world.nav.ready:
			q = world.nav.nearest_free(q, 24)
		if _spot_safe(q):
			best = q
			break
	world.player.position = Vector3(best.x, y, best.y)
	world.player.velocity = Vector3.ZERO
	world.player.reset_physics_interpolation()
	_last_pos = world.player.position

func _spot_safe(q: Vector2) -> bool:
	for cv_v in world.loaded.values():
		var cv := cv_v as ChunkView
		if cv == null:
			continue
		for pt in cv.portals:
			var c := Vector2(cv.position.x + float(pt["x"]), cv.position.z + float(pt["z"]))
			if q.distance_to(c) < float(pt["r"]) + 2.0:
				return false
	return true

# ================================================================== ruelles du L990 (2-5 km)
func _step_alley() -> bool:
	if _lvl != "990":
		return false
	var cv := _cur_cv()
	if cv == null or not cv.has_meta("canon_live"):
		return false
	var p: Vector3 = world.player.position
	for th: Dictionary in (cv.get_meta("canon_live") as Dictionary)["thresholds"]:
		if str(th["tkind"]) != "alley_warp":
			continue
		var lp := Vector2(p.x - cv.position.x, p.z - cv.position.z)
		if absf(lp.x - float(th["x"])) < float(th["w"]) * 0.5 and absf(lp.y - float(th["z"])) < float(th["d"]) * 0.5:
			if _latch:
				return false
			_relocate(th["jump"])
			_latch = true
			world._notify("La ruelle débouche %.1f km plus loin." % ((th["jump"] as Vector2).length() / 1000.0), 3.0)
			return true
	return false

# ================================================================== chutes inter-niveaux
func _step_falls(dt: float) -> bool:
	var p: Vector3 = world.player.position
	if _lvl == "35" and p.y < -3.0:
		world.transition_to_level(_target_level("254"), "VOUS AVEZ FRANCHI LE BORD DU MONDE...")
		return true
	if _lvl == "163" and p.y < -3.0:
		world.transition_to_level(_target_level("254"), "LE VIDE VOUS A ATTIRÉ. VOUS TOMBEZ VERS LES ÉTOILES...")
		return true
	if _lvl == "37" and p.y < -4.6:
		world.transition_to_level(_target_level("130"), "VOUS AVEZ PLONGÉ TROP PROFOND...")
		return true
	# L350 : apres 10 km de marche, le sol cede
	if _lvl == "350" and _walked > 10000.0:
		_walked = 0.0
		world.transition_to_level(_target_level("61"), "APRÈS DIX KILOMÈTRES, LE SOL CÈDE...")
		return true
	# dalles fragiles
	if not _frag.is_empty():
		_frag_t -= dt
		if _frag_t <= 0.0:
			var to := str(_frag["to"])
			_frag = {}
			var ok := true
			if _lvl == "141":
				ok = world._bo_phase == 2 or world._blackout_active
				if ok and randf() < 0.3:
					to = world._pick_improbable()
			if ok:
				world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("noclip_tear.wav", false), p, -3.0, 0.7, 30.0)
				if to == "696":
					world.set_meta("l696_floor", -randi_range(1, 9))
				world.transition_to_level(_target_level(to) if to != "696" else "696", "LE SOL S'EST EFFONDRÉ SOUS VOS PIEDS...")
				return true
		return false
	var cv := _cur_cv()
	if cv == null or not cv.has_meta("canon_live") or p.y > 1.5:
		return false
	var lp := Vector2(p.x - cv.position.x, p.z - cv.position.z)
	for fr: Dictionary in (cv.get_meta("canon_live") as Dictionary)["fragile"]:
		var hs := float(fr["s"]) * 0.5
		if absf(lp.x - float(fr["x"])) < hs and absf(lp.y - float(fr["z"])) < hs:
			if _lvl == "350" and _walked < 10000.0:
				continue
			_frag = fr
			_frag_t = 0.4
			world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("canon_floor_crack.wav", false), p, -4.0, 1.0, 20.0)
			world.player._land_dip = 0.06
			return false
	return false

# ================================================================== cecite au changement
func _hidden_from_player(wpos: Vector3) -> bool:
	var cam: Camera3D = world.player.cam
	if cam == null:
		return false
	if cam.global_position.distance_to(wpos) < 12.0:
		return false
	if cam.is_position_in_frustum(wpos) or cam.is_position_in_frustum(wpos + Vector3(0, 1.4, 0)):
		return false
	var space := get_viewport().world_3d.direct_space_state if get_viewport() != null else null
	if space != null:
		var q := PhysicsRayQueryParameters3D.create(cam.global_position, wpos + Vector3(0, 1.2, 0))
		q.exclude = [world.player.get_rid()]
		if space.intersect_ray(q).is_empty():
			return false   # ligne de vue degagee : interdit
	return true

func _step_mutations(dt: float) -> void:
	_mut_cd -= dt
	if _mut_cd > 0.0 or in_pocket():
		return
	var cands: Array = []
	for cv: ChunkView in _live_chunks():
		var live: Dictionary = cv.get_meta("canon_live")
		for mu: Dictionary in live["mutables"]:
			var body := mu["body"] as StaticBody3D
			if body != null and is_instance_valid(body):
				cands.append({"cv": cv, "mu": mu, "pos": body.global_position - Vector3(0, body.position.y, 0)})
		if _lvl == "4":
			for it in cv.interactables:
				if str(it.get("kind", "")) == "exit_door" and it.get("node") != null:
					cands.append({"cv": cv, "door": it, "pos": cv.position + (it["pos"] as Vector3)})
	cands.shuffle()
	for c in cands:
		if not _hidden_from_player(c["pos"]):
			continue
		if c.has("mu"):
			var mu: Dictionary = c["mu"]
			var on := not bool(mu["on"])
			# jamais sur le joueur ni sur une entite
			if on and Vector2(world.player.position.x, world.player.position.z).distance_to(Vector2(c["pos"].x, c["pos"].z)) < 3.0:
				continue
			mu["on"] = on
			(mu["body"] as StaticBody3D).visible = on
			(mu["shape"] as CollisionShape3D).disabled = not on
			world._nav_dirty = true
		else:
			# la porte de sortie du L4 n'est plus la quand on revient
			var it: Dictionary = c["door"]
			var n := it.get("node") as Node3D
			if n != null:
				n.visible = false
			var col := it.get("col") as CollisionShape3D
			if col != null:
				col.disabled = true
			(c["cv"] as ChunkView).interactables.erase(it)
		_mut_cd = randf_range(90.0, 150.0)
		return
	_mut_cd = 6.0

# ================================================================== rythme (regle 6.3)
func _step_pacing(dt: float) -> void:
	if _pace_d >= _pace_len:
		_pace_d = 0.0
		_pace_len = randf_range(180.0, 350.0)
	var u := _pace_d / _pace_len
	_pace_phase = "calme" if u < 0.6 else ("indices" if u < 0.8 else "danger")
	if in_pocket():
		world._agent_spawn_timer = maxf(world._agent_spawn_timer, 1.0)
		return
	match _pace_phase:
		"calme":
			world._agent_spawn_timer = maxf(world._agent_spawn_timer, 1.0)   # aucune nouvelle entite
		"indices":
			world._agent_spawn_timer = maxf(world._agent_spawn_timer, 1.0)
			_clue_t -= dt
			if _clue_t <= 0.0:
				_clue_t = randf_range(5.0, 11.0)
				var p: Vector3 = world.player.position
				var ang := randf() * TAU
				var fname: String = ["distant_footsteps.wav", "distant_thud_0.wav", "distant_thud_2.wav", "canon_knocks.wav"][randi() % 4]
				world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav(fname, false), p + Vector3(cos(ang) * 14.0, 1.2, sin(ang) * 14.0), -12.0, randf_range(0.85, 1.0), 30.0)
				_flicker_one_near(p)
		"danger":
			world._agent_spawn_timer = minf(world._agent_spawn_timer, 2.0)

func _flicker_one_near(p: Vector3) -> void:
	var cv := _cur_cv()
	if cv == null or cv.steady_lights.is_empty():
		return
	var sl: Dictionary = cv.steady_lights[randi() % cv.steady_lights.size()]
	var lt := sl["light"] as Light3D
	if lt == null or not is_instance_valid(lt) or lt.global_position.distance_to(p) > 22.0:
		return
	var tw := create_tween()
	var base := float(sl["base_e"]) * cv._blackout_mult
	for i in 5:
		tw.tween_property(lt, "light_energy", base * 0.05, 0.05)
		tw.tween_property(lt, "light_energy", base, 0.07)

# ================================================================== niches ecologiques (regle 18)
func _lux_at(p: Vector3) -> float:
	var lux := 0.0
	for cv in world.loaded.values():
		for sl in (cv as ChunkView).steady_lights:
			var lt := sl["light"] as Light3D
			if lt == null or not is_instance_valid(lt):
				continue
			var d := lt.global_position.distance_to(p)
			var rng := 8.0
			if lt is OmniLight3D: rng = (lt as OmniLight3D).omni_range
			elif lt is SpotLight3D: rng = (lt as SpotLight3D).spot_range
			if d < rng:
				# eclairement ~ E / d^2 (dalle de base_e 4 a 2,5 m ~ 300 lux, valeur de bureau reelle),
				# avec extinction douce au bord de la portee ; on compte la lampe meme hors budget LOD
				var e := float(sl["base_e"]) * (cv as ChunkView)._blackout_mult
				lux += e * 500.0 / (d * d + 0.5) * pow(1.0 - d / rng, 2.0)
	return lux

func _niche_ok(species: String, p2: Vector2) -> bool:
	var p := Vector3(p2.x, 1.0, p2.y)
	match species:
		"Smiler":
			return _lux_at(p) < 5.0
		"Deathmoth", "Deathmoths":
			return _lux_at(p) > 80.0 or world.laws.has_phenomenon("steam_heatwave")
		"Clump":
			return _junction_degree(p2) >= 3
		"Window", "Windows":
			# murs peripheriques, toujours a plus de 15 m du joueur
			return p2.distance_to(Vector2(world.player.position.x, world.player.position.z)) > 15.0 and _junction_degree(p2) <= 1
	return true

func _junction_degree(p: Vector2) -> int:
	if not world.nav.ready or not world.nav.is_free(p):
		return 0
	var deg := 0
	for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		if world.nav.is_free(p + d * 1.5) and world.nav.is_free(p + d * 3.0):
			# largeur <= 2,2 m : les cotes perpendiculaires sont bloques a 1,1 m
			var perp := Vector2(-d.y, d.x)
			if not world.nav.is_free(p + d * 2.0 + perp * 1.15) or not world.nav.is_free(p + d * 2.0 - perp * 1.15):
				deg += 1
	return deg

func _step_niches(dt: float) -> void:
	_niche_t -= dt
	if _niche_t > 0.0 or world.agents_sim == null or not world.nav.ready:
		return
	_niche_t = 2.0
	var pxz := Vector2(world.player.position.x, world.player.position.z)
	var retreat: Array = []
	for a in world.agents_sim.agents:
		var sp := str(a.get("species", ""))
		if not sp in ["Smiler", "Deathmoth", "Deathmoths", "Clump", "Window", "Windows"]:
			continue
		var ap: Vector2 = a["pos"]
		if bool(a.get("sees", false)) or ap.distance_to(pxz) < 15.0:
			continue   # jamais de deplacement sous les yeux du joueur
		if _niche_ok(sp, ap):
			continue
		# cherche la niche la plus proche ; a defaut, le meilleur point trouve (le plus sombre
		# pour un Smiler, le plus lumineux pour une Deathmoth)
		var best := Vector2.INF
		var best_s := -INF
		for i in 28:
			var rad := 8.0 + float(i) * 2.0
			var c: Vector2 = world.nav.nearest_free(ap + Vector2(randf_range(-rad, rad), randf_range(-rad, rad)), 8)
			if c.distance_to(pxz) <= 15.0 or not world.nav.is_free(c):
				continue
			if _niche_ok(sp, c):
				best = c
				break
			var lx := _lux_at(Vector3(c.x, 1.0, c.y))
			var sc := -lx if sp == "Smiler" else lx
			if sp in ["Smiler", "Deathmoth", "Deathmoths"] and sc > best_s:
				best_s = sc
				best = c
		if best != Vector2.INF and _niche_ok(sp, best):
			a["pos"] = best
			a["target"] = best
			a["snapped"] = true
		elif sp == "Smiler":
			# aucune ombre a portee : un Smiler ne reste jamais dans la lumiere, il se retire dans
			# le noir hors de la zone chargee (la population le replacera dans une zone obscure)
			retreat.append(a)
		elif best != Vector2.INF:
			a["pos"] = best
			a["target"] = best
			a["snapped"] = true
	for a2 in retreat:
		world.agents_sim.agents.erase(a2)

# ================================================================== corridor de transition (regle 20)
const MORPH_PAL := {
	"2": [Color(0.42, 0.40, 0.36), Color(0.20, 0.19, 0.17)],
	"6": [Color(0.02, 0.02, 0.03), Color(0.01, 0.01, 0.015)],
	"10": [Color(0.62, 0.56, 0.32), Color(0.34, 0.30, 0.16)],
	"38": [Color(0.50, 0.44, 0.52), Color(0.24, 0.22, 0.26)],
}

func _step_morph(dt: float) -> void:
	_morph_eval -= dt
	if _morph_eval > 0.0:
		return
	_morph_eval = 0.4
	var cg: BkrCanonGen = world.gen._canon_gen
	if cg == null or _morph_done or in_pocket():
		return
	var tgt := cg.morph_target()
	if tgt == "":
		return
	var p: Vector3 = world.player.position
	_morph_t = cg.morph_at(p.x, p.z)
	var env: Environment = world.world_env.environment if world.world_env != null else null
	if env != null and not _env_base.is_empty() and MORPH_PAL.has(tgt):
		var pal: Array = MORPH_PAL[tgt]
		env.fog_light_color = (_env_base["fog"] as Color).lerp(pal[0], _morph_t)
		env.ambient_light_color = (_env_base["amb"] as Color).lerp(pal[1], _morph_t)
		env.ambient_light_energy = lerpf(float(_env_base["amb_e"]), float(_env_base["amb_e"]) * (0.15 if tgt == "6" else 0.8), _morph_t)
	# temperature : chaleur de chaufferie vers 2 / 6
	if tgt in ["2", "6"] and _morph_t > 0.2:
		world.player.thirst = clampf(world.player.thirst + 0.4 * 0.003 * _morph_t, 0.0, 1.0)
	if _morph_t >= 1.0:
		_morph_done = true
		world.transition_to_level(_target_level(tgt), "LE COULOIR A CHANGÉ DE NATURE SANS QUE VOUS LE REMARQUIEZ...")

# ================================================================== scintillement peripherique
func _step_peripheral_flicker() -> void:
	if world._blackout_active or world._bo_phase != 0:
		return
	var cam: Camera3D = world.player.cam
	if cam == null:
		return
	var fwd := -cam.global_transform.basis.z
	var cp := cam.global_position
	var t := Time.get_ticks_msec() * 0.001
	var cv := _cur_cv()
	if cv == null:
		return
	for sl in cv.steady_lights:
		var lt := sl["light"] as Light3D
		if lt == null or not is_instance_valid(lt) or not lt.visible:
			continue
		var to := lt.global_position - cp
		var d := to.length()
		if d > 25.0 or d < 0.5:
			continue
		var periph := smoothstep(0.25, 0.75, 1.0 - fwd.dot(to / d))
		# regle 27 : porteuse 60 Hz (secteur) avec phase propre a chaque tube ; echantillonnee
		# a la cadence d'image elle produit le battement visible des vieux ballasts
		var ph := lt.global_position.x * 3.1 + lt.global_position.z * 1.7
		var n := 0.5 + 0.5 * sin(TAU * 60.0 * t + ph)
		lt.light_energy = float(sl["base_e"]) * cv._blackout_mult * (1.0 - _flick_amp * periph * n)

# ================================================================== micro-coupures, No!-clip, lueur verte
func _step_stutter(dt: float) -> void:
	if _stutter_end > 0 and Time.get_ticks_msec() >= _stutter_end:
		Engine.time_scale = 1.0
		_stutter_end = 0
	if _lvl in ["0", "4", "37"] and _stutter_end == 0:
		_stutter_t -= dt
		if _stutter_t <= 0.0:
			_stutter_t = randf_range(240.0, 540.0)
			if _level_t > 30.0:
				Engine.time_scale = 0.05
				_stutter_end = Time.get_ticks_msec() + 110
	# No!-clip : chute accidentelle a travers le sol, <= 0,01 % par seconde
	if randf() < 0.0001 * dt and not in_pocket() and _level_t > 60.0:
		world.transition_to_level(world._pick_exit_by_fall(), "NO!-CLIP : LE SOL VOUS A LÂCHÉ...")
	# lueur verte quand la realite est mince
	var target := 0.35 if world.noclip_ready else 0.0
	_green.light_energy = lerpf(_green.light_energy, target, clampf(dt * 2.0, 0.0, 1.0))
	_green.position = world.player.position + Vector3(0, 1.1, 0)
	_green.visible = _green.light_energy > 0.01

# ================================================================== tubes mourants + ballast qui claque
# Un tube proche hesite a s'allumer (ballast qui claque a chaque tentative), puis se rallume
# en bourdonnant ou meurt pour de bon (base_e = 0 : il reste eteint, meme apres une coupure).
var _dying_t: float = 25.0
var dying_events: int = 0   # compteur (tests)

func _step_dying_neons(dt: float) -> void:
	_dying_t -= dt
	if _dying_t > 0.0 or in_pocket():
		return
	_dying_t = randf_range(35.0, 80.0)
	if world.laws.light_level <= 0.01 or world._blackout_active or world._bo_phase != 0:
		return
	trigger_dying_neon()

func trigger_dying_neon() -> bool:
	var p: Vector3 = world.player.position
	var cands: Array = []
	for cv in world.loaded.values():
		for sl in (cv as ChunkView).steady_lights:
			var lt := sl["light"] as Light3D
			if lt == null or not is_instance_valid(lt) or float(sl["base_e"]) <= 0.0:
				continue
			var d := lt.global_position.distance_to(p)
			if d > 5.0 and d < 22.0:
				cands.append([cv, sl])
	if cands.is_empty():
		return false
	var pick: Array = cands[randi() % cands.size()]
	var cv: ChunkView = pick[0]
	var sl: Dictionary = pick[1]
	var lt := sl["light"] as Light3D
	var base := float(sl["base_e"]) * cv._blackout_mult
	var dies := randf() < 0.35
	var clack := BkrAudioSynth.load_wav("canon_ballast_clack.wav", false)
	var tw := create_tween()
	var tries := randi_range(3, 7)
	for i in tries:
		tw.tween_property(lt, "light_energy", 0.0, 0.03)
		tw.tween_interval(randf_range(0.15, 0.9))
		tw.tween_callback(func() -> void:
			if is_instance_valid(lt):
				world.audio_eng.play_3d_oneshot(clack, lt.global_position, -11.0, randf_range(0.9, 1.1), 18.0))
		tw.tween_property(lt, "light_energy", base * randf_range(0.3, 1.1), 0.02)
		tw.tween_interval(randf_range(0.04, 0.4))
	if dies:
		tw.tween_property(lt, "light_energy", 0.0, 0.05)
		sl["base_e"] = 0.0
		if sl.get("bounce") != null:
			(sl["bounce"] as OmniLight3D).light_energy = 0.0
		for ch in lt.get_children():
			if ch is Light3D and ch.has_meta("base_e"):
				ch.set_meta("base_e", 0.0)
				(ch as Light3D).light_energy = 0.0
	else:
		tw.tween_property(lt, "light_energy", base, 0.3)
	dying_events += 1
	return true

# ================================================================== particularites par niveau
func _step_level_specifics(dt: float) -> void:
	var p: Vector3 = world.player.position
	# coups frappes dans les murs pendant les coupures
	if world._blackout_active or world._bo_phase == 2:
		_knock_t -= dt
		if _knock_t <= 0.0:
			_knock_t = randf_range(6.0, 14.0)
			var ang := randf() * TAU
			world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("canon_knocks.wav", false), p + Vector3(cos(ang) * 4.0, 1.3, sin(ang) * 4.0), -8.0, randf_range(0.85, 1.05), 18.0)
	# haut-parleur Kane Pixels / sons non bouclés : rejoues periodiquement a portee
	_speaker_t -= dt
	if _speaker_t <= 0.0:
		_speaker_t = randf_range(40.0, 90.0)
		for cv: ChunkView in _live_chunks():
			for em in (cv.get_meta("canon_live") as Dictionary)["emitters"]:
				if bool(em.get("loop", true)):
					continue
				var ep := cv.position + Vector3(float(em["x"]), float(em["y"]), float(em["z"]))
				if ep.distance_to(p) < float(em["maxd"]):
					world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav(str(em["snd"]), false), ep, float(em["db"]), 1.0, float(em["maxd"]))
	# fenetre d'arrivee du L188 : disparait 120-180 s apres l'entree
	if _lvl == "188" and _win188_t > 0.0:
		_win188_t -= dt
		if _win188_t <= 0.0:
			for cv: ChunkView in _live_chunks():
				for th in (cv.get_meta("canon_live") as Dictionary)["thresholds"]:
					if str(th["tkind"]) == "window_back":
						var n := th.get("node") as Node3D
						if n != null and is_instance_valid(n):
							n.visible = false
						cv.interactables.erase(th)
	# Hub (L21) : les portes deja traversees n'existent plus
	if _lvl == "21":
		_hide_used_hub_doors()
	# L696 : teinte par etage ; echo retarde sous 0
	if _lvl == "696":
		var fl := mini(floori(p.y / 3.2), int(world.get_meta("l696_floor", 0)) + floori(p.y / 3.2))
		var env: Environment = world.world_env.environment if world.world_env != null else null
		if env != null and not _env_base.is_empty():
			var tint := Color(0.3, 0.45, 1.0) if fl == 0 else Color.from_hsv(fposmod(fl * 0.13, 1.0), 0.35, 1.0)
			env.ambient_light_color = (_env_base["amb"] as Color).lerp((_env_base["amb"] as Color) * tint, 0.6)
		if world.audio_eng != null and world.audio_eng._reverb != null:
			world.audio_eng._reverb.predelay_msec = 140.0 if fl < 0 else maxf(_predelay_base, 0.0)
		# sous 0 : les sons du monde arrivent en retard, jusqu'a 2 s (rapport 1.2 / 7)
		_set_latency(clampf(-fl * 400.0, 0.0, 2000.0) if fl < 0 else 0.0)
	elif _lat_fx != null and _lat_fx.tap1_active:
		_set_latency(0.0)
	# flaques electrifiees du L3
	var cv0 := _cur_cv()
	if cv0 != null and p.y < 0.8:
		var c: Dictionary = cv0.get_meta("canon", {})
		_haz_t -= dt
		for hz in c.get("hazards", []):
			var lp := Vector2(p.x - cv0.position.x, p.z - cv0.position.z)
			if lp.distance_to(Vector2(float(hz["x"]), float(hz["z"]))) < float(hz["r"]) and _haz_t <= 0.0:
				_haz_t = 1.2
				world.player.sanity = clampf(world.player.sanity - 0.08, 0.0, 1.0)
				world.player._land_dip = 0.1
				world.audio_eng.play_3d_oneshot(BkrAudioSynth.load_wav("noclip_tear.wav", false), p, -9.0, 2.2, 10.0)
				world._notify("Une décharge électrique remonte de la flaque !", 1.6)
