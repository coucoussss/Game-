# WaterFX.gd — l'eau reagit au corps du joueur (Poolrooms, salles inondees, bassins) :
#  - anneaux d'ondes capillaires-gravite (tampon circulaire de 24 impacts -> uniforms de
#    Water.gdshader : fx_ripples / fx_time / fx_wader), sillage en V par trainee d'anneaux,
#    ecume brisee autour des jambes ;
#  - gerbe de gouttelettes a l'entree / au saut, embruns aux genoux quand on force le pas ;
#  - sons : gerbe d'entree, ressac de l'eau deplacee apres chaque pas profond, clapotis
#    discret quand on reste immobile (vrais enregistrements CC0 de assets/audio/real).
# Cree par Player._setup_water_fx() ; noeud top_level (coordonnees monde).
extends Node3D

const MAX_RIPPLES := 24

var water_y: float = 0.0
var _rip := PackedVector4Array()
var _rip_i := 0
var _t: float = 0.0
var _mat: ShaderMaterial
var _wader := Vector4.ZERO
var _wake_acc: float = 0.0
var _last_feet := Vector3.ZERO
var _idle_t: float = 1.5
var _stroke_t: float = 0.0
var _slosh_t: float = -1.0
var _slosh_db: float = -20.0
var _splash: GPUParticles3D
var _spray: GPUParticles3D
var _snd_splash: AudioStreamPlayer
var _snd_drops: AudioStreamPlayer
var _snd_slosh: AudioStreamPlayer
var _snd_lap: AudioStreamPlayer

func setup(wh: float) -> void:
	water_y = wh
	top_level = true
	global_transform = Transform3D.IDENTITY
	_rip.resize(MAX_RIPPLES)
	for i in MAX_RIPPLES:
		_rip[i] = Vector4(0, 0, -100.0, 0.0)
	_splash = _make_drops(56, 1.0, true)
	_spray = _make_drops(22, 0.55, false)
	_snd_splash = _make_snd(-4.0)
	_snd_drops = _make_snd(-10.0)
	_snd_slosh = _make_snd(-18.0)
	_snd_lap = _make_snd(-27.0)

func _make_snd(db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = BkrAudioEngine.BUS_NAME
	p.volume_db = db
	add_child(p)
	return p

func _make_drops(amount: int, life: float, one_shot: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = one_shot
	p.explosiveness = 0.9 if one_shot else 0.0
	p.emitting = false
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-4, -1, -4), Vector3(8, 5, 8))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 34.0 if one_shot else 55.0
	pm.initial_velocity_min = 1.3 if one_shot else 0.5
	pm.initial_velocity_max = 3.8 if one_shot else 1.5
	pm.gravity = Vector3(0, -9.81, 0)
	pm.damping_min = 0.1
	pm.damping_max = 0.6
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = 0.30 if one_shot else 0.2
	pm.emission_ring_inner_radius = 0.08
	pm.emission_ring_height = 0.02
	pm.scale_min = 0.45
	pm.scale_max = 1.5
	var fade := Curve.new()
	fade.add_point(Vector2(0.0, 1.0))
	fade.add_point(Vector2(1.0, 0.35))
	var fc := CurveTexture.new()
	fc.curve = fade
	pm.scale_curve = fc
	p.process_material = pm
	var sm := SphereMesh.new()
	sm.radius = 0.010
	sm.height = 0.020
	sm.radial_segments = 6
	sm.rings = 3
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.86, 0.95, 1.0, 0.5)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.04
	m.metallic_specular = 0.9
	m.rim_enabled = true
	m.rim = 0.6
	sm.material = m
	p.draw_pass_1 = sm
	add_child(p)
	return p

func add_ripple(x: float, z: float, amp: float, delay: float = 0.0) -> void:
	_rip[_rip_i] = Vector4(x, z, _t + delay, amp)
	_rip_i = (_rip_i + 1) % MAX_RIPPLES

# goutte qui tombe du plafond (Poolrooms) : on la voit filer, puis rond dans l'eau et son a l'impact
var _drop_mesh: Mesh
var _drop_mat: StandardMaterial3D
func drip(x: float, z: float, ceil_y: float, on_hit: Callable) -> void:
	if _drop_mesh == null:
		var cm := CapsuleMesh.new(); cm.radius = 0.006; cm.height = 0.05
		_drop_mesh = cm
		_drop_mat = StandardMaterial3D.new()
		_drop_mat.albedo_color = Color(0.85, 0.95, 1.0, 0.55)
		_drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_drop_mat.roughness = 0.02
		_drop_mat.emission_enabled = true
		_drop_mat.emission = Color(0.7, 0.85, 0.9)
		_drop_mat.emission_energy_multiplier = 0.35
	var mi := MeshInstance3D.new()
	mi.mesh = _drop_mesh
	mi.material_override = _drop_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var y0 := ceil_y - 0.05
	var y1 := water_y + 0.01
	mi.global_position = Vector3(x, y0, z)
	var t := sqrt(2.0 * maxf(0.2, y0 - y1) / 9.81)
	var tw := mi.create_tween()
	tw.tween_property(mi, "global_position:y", y1, t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		add_ripple(x, z, 0.35)
		add_ripple(x, z, 0.2, 0.25)
		if on_hit.is_valid():
			on_hit.call()
		mi.queue_free())

# gerbe : saut dans l'eau, chute dans un bassin, appel d'un saut depuis l'eau
func splash(pos: Vector3, strength: float) -> void:
	var s := clampf(strength, 0.1, 1.8)
	add_ripple(pos.x, pos.z, 1.2 * s)
	add_ripple(pos.x, pos.z, 0.8 * s, 0.22)
	add_ripple(pos.x, pos.z, 0.5 * s, 0.5)
	if _splash != null:
		_splash.global_position = Vector3(pos.x, water_y + 0.02, pos.z)
		_splash.amount_ratio = clampf(0.3 + s * 0.45, 0.2, 1.0)
		var pm := _splash.process_material as ParticleProcessMaterial
		pm.initial_velocity_max = 2.2 + 1.6 * s
		_splash.restart()
	if _snd_splash != null:
		# grosse gerbe : vrai enregistrement (Freesound 269003, lwdickens, CC BY 4.0), sinon pas dans l'eau
		var big := BkrAudioSynth.load_wav("real/pool_splash_lwdickens.wav", false) if s > 0.7 else null
		_snd_splash.stream = big if big != null else BkrAudioSynth.real("step_water_waist")
		_snd_splash.pitch_scale = randf_range(0.92, 1.06) if big != null else randf_range(0.66, 0.78)
		_snd_splash.volume_db = -9.0 + 7.0 * minf(s, 1.2)
		_snd_splash.play()
		_snd_drops.stream = BkrAudioSynth.real("step_water_ankle")
		_snd_drops.pitch_scale = randf_range(1.15, 1.3)   # pluie de gouttes qui retombent
		_snd_drops.volume_db = -16.0 + 6.0 * minf(s, 1.2)
		_slosh_t = -1.0
		get_tree().create_timer(0.28).timeout.connect(func():
			if is_instance_valid(_snd_drops): _snd_drops.play())

# appele a chaque pas dans l'eau (Player._play_step)
func on_step(feet: Vector3, depth: float, speed: float, heavy: bool) -> void:
	var side := 0.12 if randf() < 0.5 else -0.12
	add_ripple(feet.x + side, feet.z, clampf(0.35 + speed * 0.18 + (0.4 if heavy else 0.0), 0.2, 1.3))
	# genou / taille : la masse d'eau deplacee revient contre les jambes une fraction de s plus tard
	if depth > 0.28:
		_slosh_t = lerpf(0.10, 0.22, clampf(depth, 0.0, 1.0))
		_slosh_db = -21.0 + clampf(depth, 0.0, 1.0) * 7.0 + clampf(speed - 1.5, -1.0, 2.0) * 2.0
	if depth > 0.35 and speed > 2.2 and _spray != null:
		_spray.global_position = Vector3(feet.x, water_y + 0.03, feet.z)
		_spray.restart()
		_spray.emitting = true

# appele a chaque image physique par le joueur
func update_wader(feet: Vector3, depth: float, sub: float, hvel: Vector2, floored: bool, dt: float) -> void:
	var speed := hvel.length()
	if depth <= 0.01 or sub >= 0.97:
		_wader = Vector4(feet.x, feet.z, 0.0, 0.0)
		_last_feet = feet
		return
	var leg_r := 0.16 + 0.05 * minf(depth, 1.0)
	_wader = Vector4(feet.x, feet.z, leg_r, clampf(0.15 + speed * 0.28, 0.0, 1.0))
	# sillage : un anneau tous les ~20 cm parcourus -> les fronts se superposent en V (Kelvin)
	var moved := Vector2(feet.x - _last_feet.x, feet.z - _last_feet.z).length()
	_last_feet = feet
	if moved < 1.0:
		_wake_acc += moved
	if _wake_acc > 0.2 and speed > 0.25:
		_wake_acc = 0.0
		var fwd := hvel.normalized() * leg_r
		add_ripple(feet.x + fwd.x, feet.z + fwd.y, clampf(0.25 + speed * 0.14, 0.2, 0.9))
	# nage : battements reguliers
	if not floored and sub > 0.55:
		_stroke_t -= dt
		if _stroke_t <= 0.0:
			_stroke_t = 0.85
			add_ripple(feet.x, feet.z, 0.7)
			if _snd_slosh != null:
				_snd_slosh.stream = BkrAudioSynth.real("step_water_knee")
				_snd_slosh.pitch_scale = randf_range(0.8, 0.9)
				_snd_slosh.volume_db = -17.0
				_snd_slosh.play()
	# immobile : le corps oscille, petites vaguelettes et clapotis contre les jambes / les murs
	if speed < 0.25 and floored:
		_idle_t -= dt
		if _idle_t <= 0.0:
			_idle_t = randf_range(1.4, 3.4)
			add_ripple(feet.x + randf_range(-0.1, 0.1), feet.z + randf_range(-0.1, 0.1), 0.18)
			if _snd_lap != null:
				_snd_lap.stream = BkrAudioSynth.real("step_water_ankle")
				_snd_lap.pitch_scale = randf_range(0.52, 0.68)
				_snd_lap.volume_db = -29.0 + minf(depth, 1.0) * 4.0
				_snd_lap.play()
	if _spray != null and _spray.emitting:
		_spray.global_position = Vector3(feet.x, water_y + 0.03, feet.z)
		if speed < 1.8 or depth < 0.3:
			_spray.emitting = false

func _process(dt: float) -> void:
	_t += dt
	if _slosh_t > 0.0:
		_slosh_t -= dt
		if _slosh_t <= 0.0 and _snd_slosh != null:
			_snd_slosh.stream = BkrAudioSynth.real("step_water_knee")
			_snd_slosh.pitch_scale = randf_range(0.62, 0.74)
			_snd_slosh.volume_db = _slosh_db
			_snd_slosh.play()
	if _mat == null:
		var w := get_parent().get_parent() if get_parent() != null else null
		if w != null and w.get("mats") != null:
			_mat = w.mats.water_mat
		if _mat == null:
			return
	_mat.set_shader_parameter("fx_time", _t)
	_mat.set_shader_parameter("fx_ripples", _rip)
	_mat.set_shader_parameter("fx_wader", _wader)
