# AudioEngine.gd — moteur acoustique spatial 360° temps reel :
# 1. Bus "Room3D" avec reverberation morphing mesuree par 6 raycasts acoustiques.
# 2. Occlusion murale dynamique par raycast entre chaque source 3D et les oreilles.
# 3. Paysage sonore 360° autonome (gouttes d'eau, grincements de conduites, bruits lointains).
class_name BkrAudioEngine
extends Node3D

const BUS_NAME := "Room3D"
# couche 1 + couche 20 : les Area3D de salle des Poolrooms (couche 20) envoient les sources 3D vers
# le bus de reverberation de leur archetype ; sans ce masque l'envoi n'avait jamais lieu (traine mesuree
# a -35 dB sous le son direct, alors que le banc donne RT60 ~6 s pour room_size 0,98)
const AREA_MASK_3D := 1 | (1 << 19)
# version web : un seul fil pour l'image et le mixage. Six reverberations de plus et 12 voix
# faisaient grésiller le son sur iPad (tampon vide quand l'image rame) : un seul bus reverbere
# (Room3D, regle par salle) et 8 voix
static func web_light() -> bool:
	return OS.has_feature("web")

var laws: Laws
var listener_cam: Camera3D
var _reverb: AudioEffectReverb
var _room_player: AudioStreamPlayer
var _occl_cursor: int = 0
var _probe_timer: float = 0.0
var _event_timer: float = 4.5
var _drip_timer: float = 1.2
var _measured_openness: float = 0.45
var _rng := RandomNumberGenerator.new()
var mismatch: Dictionary = {}   # {size, damp, wet} : reverb volontairement fausse (CanonDirector)
# Poolrooms (rapport, regles 18-20 et 30) : bus de reverberation selon le volume de la salle,
# poches etouffees, gouttes lentes, montee rare du bruit de l'eau
var _lowpass: AudioEffectLowPassFilter
var _ceil_h: float = 3.0
var _pool_mode := ""            # bus de reverberation de la salle courante (rapport 2, 3.4)
var _pool_id := ""
var _hvac: AudioStreamPlayer     # souffle de ventilation des annexes seches (CC0, Sadiquecat)
var _pool_rev: Dictionary = {}   # nom de bus -> reglages (pool_archetypes.json)
var _voices: Array = []          # voix 3D recyclees (pas d'instanciation par son ponctuel)
var _voice_i: int = 0
const VOICES := 12
var _swell: AudioStreamPlayer
var _swell_t: float = -1.0
var _swell_len: float = 30.0
var _swell_check: float = 10.0

func setup(cam: Camera3D) -> void:
	listener_cam = cam
	_rng.randomize()
	_ensure_bus()
	_room_player = AudioStreamPlayer.new()
	_room_player.bus = BUS_NAME
	_room_player.volume_db = -17.0
	add_child(_room_player)
	if not web_light():
		ensure_pool_buses()
	for k in (8 if web_light() else VOICES):
		var ap := AudioStreamPlayer3D.new()
		ap.bus = BUS_NAME
		ap.unit_size = 3.0
		ap.panning_strength = 1.35
		ap.attenuation_filter_cutoff_hz = 2400.0
		ap.area_mask = AREA_MASK_3D
		ap.add_to_group("bkr_3d_audio")
		add_child(ap)
		_voices.append(ap)

# Les 6 bus de reverberation du rapport 2 (3.4) : envoi pur (dry 0), alimentes par les Area3D de
# chaque salle des Poolrooms. Le bus anomal du mode « Sublimity » est presque sec et coupe a 2,2 kHz.
static func ensure_pool_buses() -> Dictionary:
	var rb: Dictionary = BkrPoolGen.data().get("reverb_buses", {})
	for name in rb:
		if AudioServer.get_bus_index(name) >= 0:
			continue
		var cfg: Dictionary = rb[name]
		AudioServer.add_bus()
		var bi := AudioServer.bus_count - 1
		AudioServer.set_bus_name(bi, name)
		AudioServer.set_bus_send(bi, "Master")
		var rv := AudioEffectReverb.new()
		rv.room_size = float(cfg.get("room_size", 0.7))
		rv.damping = float(cfg.get("damping", 0.3))
		rv.spread = 1.0
		rv.dry = 0.0
		rv.wet = float(cfg.get("wet", 0.55))
		rv.predelay_msec = clampf(float(cfg.get("rt60", 4.0)) * 9.0, 8.0, 120.0)
		rv.hipass = 0.08
		AudioServer.add_bus_effect(bi, rv)
		if cfg.has("lowpass_hz"):
			var lp := AudioEffectLowPassFilter.new()
			lp.cutoff_hz = float(cfg["lowpass_hz"])
			AudioServer.add_bus_effect(bi, lp)
	return rb

# Bascule live Realisme / Anomalie Sublimity : chaque zone de salle change de bus
func apply_acoustic_mode() -> void:
	for ar in get_tree().get_nodes_in_group("bkr_pool_reverb"):
		if ar is Area3D and is_instance_valid(ar):
			(ar as Area3D).reverb_bus_name = BkrPoolGen.reverb_bus(str(ar.get_meta("pool_id", "R01")))
	_pool_id = ""
func _ensure_bus() -> void:
	var idx := AudioServer.get_bus_index(BUS_NAME)
	if idx == -1:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, BUS_NAME)
		AudioServer.set_bus_send(idx, "Master")
		_reverb = AudioEffectReverb.new()
		_reverb.room_size = 0.55
		_reverb.damping = 0.65
		_reverb.spread = 1.0
		_reverb.wet = 0.22
		_reverb.dry = 0.92
		_reverb.predelay_msec = 22.0
		AudioServer.add_bus_effect(idx, _reverb)
		_lowpass = AudioEffectLowPassFilter.new()
		_lowpass.cutoff_hz = 1500.0
		AudioServer.add_bus_effect(idx, _lowpass)
		AudioServer.set_bus_effect_enabled(idx, 1, false)

		var comp := AudioEffectCompressor.new()
		comp.threshold = -10.0
		comp.ratio = 3.0
		AudioServer.add_bus_effect(0, comp)
	else:
		_reverb = AudioServer.get_bus_effect(idx, 0) as AudioEffectReverb
		if AudioServer.get_bus_effect_count(idx) > 1:
			_lowpass = AudioServer.get_bus_effect(idx, 1) as AudioEffectLowPassFilter

func apply_level(l: Laws, silent: bool = false) -> void:
	laws = l
	if silent or _room_player == null:
		return
	var st := BkrAudioSynth.get_room_tone(l.reverb)
	if st != null and _room_player.stream != st:
		_room_player.stream = st
		_room_player.play()
	_update_reverb_preset(0.5, 1.0)

func _process(dt: float) -> void:
	if listener_cam == null or laws == null:
		return
	_probe_timer -= dt
	if _probe_timer <= 0.0:
		_probe_timer = 0.16
		_probe_room_geometry()

	_step_occlusion_batch()
	_step_360_events(dt)
	if _hvac != null:
		var tgt := float(_hvac.get_meta("target", -60.0)) if laws.archetype == "poolrooms" else -80.0
		_hvac.volume_db = move_toward(_hvac.volume_db, tgt, dt * 12.0)

# Mesure par 6 rayons la taille reelle de la piece autour du joueur pour adapter la reverb !
func _probe_room_geometry() -> void:
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var origin := listener_cam.global_position
	var dirs := [
		Vector3(1, 0, 0), Vector3(-1, 0, 0),
		Vector3(0, 0, 1), Vector3(0, 0, -1),
		Vector3(0.7, 0.2, 0.7).normalized(), Vector3(-0.7, 0.2, -0.7).normalized()
	]
	var total_d := 0.0
	for d in dirs:
		var q := PhysicsRayQueryParameters3D.create(origin, origin + d * 24.0)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			total_d += 24.0
		else:
			total_d += origin.distance_to(hit["position"])
	var avg_d := total_d / float(dirs.size())
	_measured_openness = clampf(avg_d / 18.0, 0.12, 1.0)
	# hauteur sous plafond (rayon vertical) : tunnel bas / salle / atrium
	var qu := PhysicsRayQueryParameters3D.create(origin, origin + Vector3.UP * 30.0)
	var hu := space.intersect_ray(qu)
	_ceil_h = 30.0 if hu.is_empty() else (hu["position"] as Vector3).y
	if laws.archetype == "poolrooms":
		_probe_pool_room(space, origin)
	_update_reverb_preset(_measured_openness, 0.18)

# archetype de la salle ou se trouve l'auditeur (Area3D de ChunkView, couche 20)
func _probe_pool_room(space: PhysicsDirectSpaceState3D, origin: Vector3) -> void:
	var pq := PhysicsPointQueryParameters3D.new()
	pq.position = origin
	pq.collide_with_areas = true
	pq.collide_with_bodies = false
	pq.collision_mask = 1 << 19
	var res := space.intersect_point(pq, 4)
	var id := _pool_id
	for r in res:
		var co: Object = r.get("collider")
		if co != null and co.has_meta("pool_id"):
			id = str(co.get_meta("pool_id"))
			break
	if id == "" or id == _pool_id:
		return
	_pool_id = id
	_pool_mode = BkrPoolGen.reverb_bus(id)
	if _pool_rev.is_empty():
		_pool_rev = BkrPoolGen.data().get("reverb_buses", {})
	var bi := AudioServer.get_bus_index(BUS_NAME)
	if bi >= 0 and AudioServer.get_bus_effect_count(bi) > 1:
		var anom := _pool_mode == "Reverb_Sublimity_Anomalous"
		AudioServer.set_bus_effect_enabled(bi, 1, anom)
		if anom and _lowpass != null:
			_lowpass.cutoff_hz = 2200.0
	# ventilation : annexes seches et locaux techniques seulement (rapport 2, famille 5 et 6)
	var hum := BkrPoolGen.fam(id) in [5, 6]
	if hum and _hvac == null:
		var st := BkrAudioSynth.load_wav("real/pool_hvac_sadiquecat.wav", true)
		if st != null:
			_hvac = AudioStreamPlayer.new()
			_hvac.bus = BUS_NAME
			_hvac.stream = st
			_hvac.volume_db = -60.0
			add_child(_hvac)
			_hvac.play()
	if _hvac != null:
		_hvac.set_meta("target", -24.0 if hum else -60.0)

func _update_reverb_preset(openness: float, weight: float) -> void:
	if _reverb == null or laws == null:
		return
	var target_size := 0.45 + openness * 0.35
	var target_damp := 0.68
	var target_wet := 0.20 + openness * 0.10
	match laws.reverb:
		"tile_hall":
			target_size = 0.72 + openness * 0.22
			target_damp = 0.12
			target_wet = 0.38
			# Poolrooms : trois bus physiques + poche etouffee canonique (RT60 percus 2,5-9 s)
			# reglages du bus de l'archetype courant (rapport 2, 3.4)
			if _pool_mode != "":
				if _pool_rev.is_empty():
					_pool_rev = BkrPoolGen.data().get("reverb_buses", {})
				var cfg: Dictionary = _pool_rev.get(_pool_mode, {})
				target_size = float(cfg.get("room_size", 0.8))
				target_damp = float(cfg.get("damping", 0.15))
				target_wet = float(cfg.get("wet", 0.30 + 0.30 * target_size))
				_reverb.predelay_msec = clampf(float(cfg.get("rt60", 4.0)) * 7.0, 5.0, 100.0)
		"warehouse":
			target_size = 0.76 + openness * 0.20
			target_damp = 0.30
			target_wet = 0.32
		"narrow_pipe":
			target_size = 0.34 + openness * 0.22
			target_damp = 0.20
			target_wet = 0.28
		"urban_open":
			target_size = 0.88
			target_damp = 0.45
			target_wet = 0.26
		"dead_dark":
			target_size = 0.32
			target_damp = 0.82
			target_wet = 0.16
		_:
			# Moquette + plafond acoustique Level 0
			target_size = 0.42 + openness * 0.30
			target_damp = 0.74
			target_wet = 0.19
	# acousticMismatch (rapport 6.4, regle par niveau posee par CanonDirector)
	if not mismatch.is_empty():
		target_size = float(mismatch["size"])
		target_damp = float(mismatch["damp"])
		target_wet = float(mismatch["wet"])
	_reverb.room_size = lerpf(_reverb.room_size, target_size, weight)
	_reverb.damping = lerpf(_reverb.damping, target_damp, weight)
	_reverb.wet = lerpf(_reverb.wet, target_wet, weight)

# Occlusion murale temps reel : etouffe les hautes frequences si un mur separe la source du joueur
func _step_occlusion_batch() -> void:
	var emitters := get_tree().get_nodes_in_group("bkr_3d_audio")
	if emitters.is_empty():
		return
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var ears := listener_cam.global_position
	var checks := mini(6, emitters.size())
	for k in checks:
		_occl_cursor = (_occl_cursor + 1) % emitters.size()
		var ap := emitters[_occl_cursor] as AudioStreamPlayer3D
		if ap == null or not is_instance_valid(ap):
			continue
		var src := ap.global_position
		var dist := ears.distance_to(src)
		if dist > ap.max_distance or dist < 0.4:
			continue
		var q := PhysicsRayQueryParameters3D.create(src, ears)
		var hit1 := space.intersect_ray(q)
		var walls_hit := 0
		if not hit1.is_empty() and hit1["position"].distance_to(ears) > 0.55:
			walls_hit = 1
			var mid: Vector3 = hit1["position"] + (ears - src).normalized() * 0.35
			if mid.distance_to(ears) > 0.5:
				var q2 := PhysicsRayQueryParameters3D.create(mid, ears)
				var hit2 := space.intersect_ray(q2)
				if not hit2.is_empty() and hit2["position"].distance_to(ears) > 0.55:
					walls_hit = 2

		var target_cut := 16000.0
		var target_db := -4.0
		if walls_hit == 1:
			target_cut = 880.0
			target_db = -18.0
		elif walls_hit >= 2:
			target_cut = 360.0
			target_db = -28.0
		ap.attenuation_filter_cutoff_hz = lerpf(ap.attenuation_filter_cutoff_hz, target_cut, 0.35)
		ap.attenuation_filter_db = lerpf(ap.attenuation_filter_db, target_db, 0.35)

func _step_360_events(dt: float) -> void:
	var ears := listener_cam.global_position
	# Gouttes d'eau 360° dans les niveaux humides / Poolrooms / cavernes / tuyaux
	if laws.water_height > 0.01 or laws.pipe_density > 0.2 or laws.archetype in ["cavern", "concrete_warehouse"]:
		_drip_timer -= dt
		if _drip_timer <= 0.0:
			# Poolrooms : cadence basse et irreguliere, 0,1-0,5 Hz
			_drip_timer = _rng.randf_range(2.0, 10.0) if laws.archetype == "poolrooms" else _rng.randf_range(0.9, 3.4)
			var ang := _rng.randf_range(0.0, TAU)
			var r := _rng.randf_range(3.5, 14.0)
			var pos := Vector3(ears.x + cos(ang) * r, laws.water_height + 0.05, ears.z + sin(ang) * r)
			var w := BkrAudioSynth.load_wav("water_drip_%d.wav" % _rng.randi_range(0, 3), false)
			var pitch := _rng.randf_range(0.88, 1.15)
			# Poolrooms : la goutte proche se voit tomber du plafond et ride l'eau (vie du niveau sans entite)
			var wfx: Node = listener_cam.get_parent().get_node_or_null("WaterFX") if listener_cam.get_parent() != null else null
			if laws.archetype == "poolrooms" and r < 9.0 and wfx != null and wfx.has_method("drip"):
				wfx.drip(pos.x, pos.z, minf(_ceil_h, ears.y + 8.0), func() -> void: play_3d_oneshot(w, pos, -11.0, pitch, 20.0))
			else:
				play_3d_oneshot(w, pos, -11.0, pitch, 20.0)

	if laws.archetype == "poolrooms":
		_step_pool_swell(dt)
		return   # canon : isolement total, aucun pas ni choc lointain
	# Evenements liminaux lointains a 360° derriere les murs
	_event_timer -= dt
	if _event_timer <= 0.0:
		_event_timer = _rng.randf_range(9.0, 22.0)
		var ang2 := _rng.randf_range(0.0, TAU)
		var r2 := _rng.randf_range(20.0, 38.0)
		var pos2 := Vector3(ears.x + cos(ang2) * r2, 1.4, ears.z + sin(ang2) * r2)
		var pick := _rng.randf()
		var fname := "distant_thud_%d.wav" % _rng.randi_range(0, 2)
		if laws.pipe_density > 0.15 and pick < 0.45:
			fname = "distant_pipe_groan_0.wav"
		elif pick > 0.72:
			fname = "distant_footsteps.wav"
		play_3d_oneshot(BkrAudioSynth.load_wav(fname, false), pos2, -8.0, _rng.randf_range(0.90, 1.06), 48.0)

# canon : le murmure de l'eau enfle rarement jusqu'a couvrir tout le reste (2 % par 10 min, 20-40 s)
func _step_pool_swell(dt: float) -> void:
	if _swell_t >= 0.0:
		_swell_t += dt
		var u := _swell_t / _swell_len
		var env := sin(clampf(u, 0.0, 1.0) * PI)
		_swell.volume_db = lerpf(-40.0, -2.0, pow(env, 0.6))
		if u >= 1.0:
			_swell.stop()
			_swell_t = -1.0
		return
	_swell_check -= dt
	if _swell_check > 0.0:
		return
	_swell_check = 10.0
	if _rng.randf() < 0.02 / 60.0:
		if _swell == null:
			_swell = AudioStreamPlayer.new()
			_swell.bus = BUS_NAME
			add_child(_swell)
		_swell.stream = BkrAudioSynth.load_wav("room_tone_pool.wav", true)
		_swell.volume_db = -40.0
		_swell.play()
		_swell_len = _rng.randf_range(20.0, 40.0)
		_swell_t = 0.0

func play_3d_oneshot(stream: AudioStream, world_pos: Vector3, vol_db: float = -8.0, pitch: float = 1.0, max_d: float = 28.0) -> void:
	if stream == null:
		return
	# voix recyclee (la plus ancienne) : aucun noeud cree ni libere par son ponctuel
	var ap: AudioStreamPlayer3D = null
	if not _voices.is_empty():
		ap = _voices[_voice_i]
		_voice_i = (_voice_i + 1) % _voices.size()
	else:
		ap = AudioStreamPlayer3D.new()
		ap.bus = BUS_NAME
		ap.unit_size = 3.0
		ap.panning_strength = 1.35
		ap.area_mask = AREA_MASK_3D
		add_child(ap)
		ap.finished.connect(ap.queue_free)
	ap.stream = stream
	ap.global_position = world_pos
	ap.volume_db = vol_db
	ap.pitch_scale = pitch
	ap.max_distance = max_d
	ap.attenuation_filter_cutoff_hz = 2400.0
	ap.attenuation_filter_db = -24.0
	ap.play()

static func configure_3d_loop(ap: AudioStreamPlayer3D, stream: AudioStream, pos: Vector3, db: float, max_d: float = 16.0) -> void:
	ap.stream = stream
	ap.bus = BUS_NAME
	ap.area_mask = AREA_MASK_3D
	ap.position = pos
	ap.volume_db = db
	ap.unit_size = 2.4
	ap.max_distance = max_d
	ap.panning_strength = 1.35
	ap.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE
	ap.attenuation_filter_cutoff_hz = 12000.0
	ap.attenuation_filter_db = -8.0
	ap.autoplay = true
	ap.add_to_group("bkr_3d_audio")
