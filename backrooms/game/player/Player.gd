# Player.gd — corps physiologique cinema : controles PC universels (ZQSD/WASD/Fleches),
# main droite 3D sculptee (player_hand.glb) pour ouvrir physiquement les portes,
# ramasser/boire l'Eau d'Amande et effleurer les parois en zone de realite fine,
# lampe torche a lentille projetee + vrais bruitages foley multi-surfaces.
extends CharacterBody3D

const SPEED: float = 3.75
const SPRINT: float = 6.15
const CROUCH_SPEED: float = SPEED * 0.55   # regle 16 : multiplicateur 0,55x dans les boyaux
const ACCEL: float = 10.5
const DECEL: float = 13.5
const EYE_STAND_Y: float = 0.72
const EYE_CROUCH_Y: float = 0.12
const HAND_REST_POS := Vector3(0.32, -0.44, 0.05)
const HAND_REST_ROT := Vector3(0.55, 0.25, 0.15)

var mouse_sens: float = 0.0021
var gravity: float = 9.8
var sanity_drain: float = 0.0
var water_height: float = 0.0
var surface_kind: String = "carpet"
var shot_mode: bool = false
var menu_locked: bool = false
var on_damp: bool = false
var traction: float = 1.0
var crouching: bool = false
var low_ceiling: bool = false
const STAND_H: float = 1.7
const CROUCH_H: float = 1.1   # boyaux de 1,15-1,35 m praticables accroupi (rapport Gemini 8)
var _shape_crouched: bool = false

# Etat physiologique & equipement
var hunger: float = 0.0
var thirst: float = 0.0
var fatigue: float = 0.0
var sanity: float = 1.0
var battery: float = 1.0
var almond_count: int = 1
var minutes: float = 0.0
var flashlight_on: bool = false
var noise_emitted: float = 0.0

var _bob_t: float = 0.0
var _last_sin: float = 0.0
var _step_idx: int = 0
var _was_on_floor: bool = true
var _land_dip: float = 0.0
var _breath_t: float = 0.0
var _handheld_noise := FastNoiseLite.new()
var _step_player: AudioStreamPlayer
var _sfx_player: AudioStreamPlayer
var _flashlight: SpotLight3D
var _torch_pivot: Node3D
var _hand_rig: Node3D
var _gesture_kind: String = ""
var _gesture_t: float = 0.0
var _gesture_dur: float = 0.38
var _wall_brace: float = 0.0
var _dust: GPUParticles3D

# Eau (Poolrooms, salles inondees, bassins) : trainee hydrodynamique quadratique
# F = 1/2 rho Cd A v^2 (A = largeur des jambes x profondeur immergee) + poussee d'Archimede
var water_depth: float = 0.0   # profondeur d'eau aux pieds (m)
var water_sub: float = 0.0     # fraction du corps immergee (0..1)
var _water_prev_depth: float = 0.0
var _wfx: Node                 # world/WaterFX.gd (ondes, sillage, gouttes, clapotis)
const WATER_RHO: float = 1000.0
const BODY_MASS: float = 78.0
const LEG_WIDTH: float = 0.42   # largeur frontale jambes + bassin (m)
const WADE_CD: float = 1.05     # cylindres verticaux, Re ~ 1e5
const SWIM_AREA: float = 0.12   # nage : corps allonge, petite section frontale
const FLOAT_DENSITY: float = 0.90  # corps/eau poumons pleins : flotte les yeux juste hors de l'eau
const DIVE_DENSITY: float = 1.06   # accroupi (C) en eau profonde : on expire et on coule

@onready var cam: Camera3D = $Camera3D

func apply_laws(laws: Laws) -> void:
	gravity = laws.gravity
	sanity_drain = laws.sanity_drain
	water_height = laws.water_height
	_setup_water_fx()
	# egouts du Level 34 (1,22 m, rapport Gemini 6.2) : on y entre accroupi
	low_ceiling = laws.ceiling_height < 1.6
	if low_ceiling:
		crouching = true
		_sync_crouch_shape()
	if laws.light_level <= 0.02 and battery > 0.05 and not shot_mode:
		set_flashlight(true, false)

func _ready() -> void:
	_register_pc_inputs()
	_handheld_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_handheld_noise.frequency = 0.65
	_setup_audio()
	_setup_flashlight()
	_setup_first_person_hand()
	_setup_dust()
	var _body: Node3D = load("res://world/PlayerBody.gd").new()   # corps 3D complet (ombres/reflets)
	_body.name = "PlayerBody"; add_child(_body)

func _register_pc_inputs() -> void:
	_bind_keys("move_forward", [KEY_Z, KEY_W, KEY_UP], [KEY_W])
	_bind_keys("move_back", [KEY_S, KEY_DOWN], [KEY_S])
	_bind_keys("move_left", [KEY_Q, KEY_A, KEY_LEFT], [KEY_A])
	_bind_keys("move_right", [KEY_D, KEY_RIGHT], [KEY_D])
	_bind_keys("jump", [KEY_SPACE], [])
	_bind_keys("sprint", [KEY_SHIFT], [])
	_bind_keys("noclip", [KEY_F], [])

func _bind_keys(action: String, keycodes: Array, phys_codes: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	else:
		InputMap.action_erase_events(action)
	for kc in keycodes:
		var ev := InputEventKey.new()
		ev.keycode = kc
		InputMap.action_add_event(action, ev)
	for pk in phys_codes:
		var ep := InputEventKey.new()
		ep.physical_keycode = pk
		InputMap.action_add_event(action, ep)

func _setup_audio() -> void:
	_step_player = AudioStreamPlayer.new()
	_step_player.bus = BkrAudioEngine.BUS_NAME
	_step_player.volume_db = -8.5
	add_child(_step_player)

	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.bus = BkrAudioEngine.BUS_NAME
	_sfx_player.volume_db = -6.5
	add_child(_sfx_player)

func _setup_flashlight() -> void:
	_torch_pivot = Node3D.new()
	add_child(_torch_pivot)

	_flashlight = SpotLight3D.new()
	_flashlight.light_color = Color(1.0, 0.96, 0.88)
	_flashlight.light_energy = 14.5
	_flashlight.light_volumetric_fog_energy = 0.55
	_flashlight.spot_range = 32.0
	_flashlight.spot_angle = 38.0
	_flashlight.spot_angle_attenuation = 1.05
	_flashlight.spot_attenuation = 0.95
	_flashlight.shadow_enabled = true
	_flashlight.shadow_bias = 0.035
	var cookie := BkrMaterials.load_tex("assets/textures/flashlight_cookie.png")
	if cookie != null:
		_flashlight.light_projector = cookie
	_flashlight.position = Vector3(-0.18, -0.15, -0.18)
	_flashlight.visible = flashlight_on
	_torch_pivot.add_child(_flashlight)

func _setup_first_person_hand() -> void:
	_hand_rig = Node3D.new()
	_hand_rig.position = HAND_REST_POS
	_hand_rig.rotation = HAND_REST_ROT
	_hand_rig.visible = false
	cam.add_child(_hand_rig)

	var hmesh := BkrEntityVisual._load_sculpted_mesh("player_hand.glb")
	if hmesh == null:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = hmesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Manche de veste sombre tissee (surface 0) + peau humaine réaliste (surface 1)
	var sleeve_mat := StandardMaterial3D.new()
	sleeve_mat.albedo_color = Color(0.14, 0.15, 0.13)
	sleeve_mat.roughness = 0.86
	var c_nrm := BkrMaterials.load_tex("assets/textures/carpet_yellow_normal.png")
	if c_nrm != null:
		sleeve_mat.normal_enabled = true
		sleeve_mat.normal_texture = c_nrm
		sleeve_mat.normal_scale = 0.65
	mi.set_surface_override_material(0, sleeve_mat)

	if hmesh.get_surface_count() > 1:
		var skin_mat := StandardMaterial3D.new()
		skin_mat.albedo_color = Color(0.82, 0.66, 0.56)
		skin_mat.roughness = 0.48
		var s_nrm := BkrMaterials.load_tex("assets/textures/bio_skinstealer_normal.png")
		if s_nrm != null:
			skin_mat.normal_enabled = true
			skin_mat.normal_texture = s_nrm
			skin_mat.normal_scale = 0.22
		mi.set_surface_override_material(1, skin_mat)
	_hand_rig.add_child(mi)

# Declenche un geste rapide et naturel de la main 3D (porte, objet, boisson)
func trigger_hand_gesture(kind: String) -> void:
	_gesture_kind = kind
	_gesture_t = 0.001
	match kind:
		"door_push": _gesture_dur = 0.42
		"pickup": _gesture_dur = 0.34
		"drink": _gesture_dur = 0.62
		_: _gesture_dur = 0.38
	if _hand_rig != null:
		_hand_rig.visible = true

func set_wall_brace(amount: float) -> void:
	_wall_brace = clampf(amount, 0.0, 1.0)

func _update_hand_anim(dt: float) -> void:
	if _hand_rig == null:
		return
	if _gesture_t > 0.0:
		_gesture_t += dt
		var u := _gesture_t / _gesture_dur
		if u >= 1.0:
			_gesture_t = 0.0
			_gesture_kind = ""
		else:
			_hand_rig.visible = true
			# Courbe vive aller-retour sans lourdeur (sinus asymetrique rapide)
			var reach := sin(pow(u, 0.68) * PI)
			match _gesture_kind:
				"door_push":
					var target_p := Vector3(0.22 - u * 0.04, -0.22 + reach * 0.05, -0.04 - reach * 0.08)
					var target_r := Vector3(0.26 - reach * 0.12, 0.34 + u * 0.08, 0.14)
					_hand_rig.position = HAND_REST_POS.lerp(target_p, reach)
					_hand_rig.rotation = HAND_REST_ROT.lerp(target_r, reach)
				"pickup":
					var target_p2 := Vector3(0.20, -0.28 - reach * 0.03, -0.06 - reach * 0.06)
					var target_r2 := Vector3(-0.12, 0.32, 0.10)
					_hand_rig.position = HAND_REST_POS.lerp(target_p2, reach)
					_hand_rig.rotation = HAND_REST_ROT.lerp(target_r2, reach)
				"drink":
					var target_p3 := Vector3(0.16, -0.18, -0.04)
					var target_r3 := Vector3(0.58, 0.48, 0.28)
					_hand_rig.position = HAND_REST_POS.lerp(target_p3, reach)
					_hand_rig.rotation = HAND_REST_ROT.lerp(target_r3, reach)
			return

	if _wall_brace > 0.02:
		_hand_rig.visible = true
		var bp := Vector3(0.23, -0.22, -0.08)
		var br := Vector3(0.28, 0.30, 0.12)
		_hand_rig.position = _hand_rig.position.lerp(HAND_REST_POS.lerp(bp, _wall_brace), clampf(10.0 * dt, 0.0, 1.0))
		_hand_rig.rotation = _hand_rig.rotation.lerp(HAND_REST_ROT.lerp(br, _wall_brace), clampf(10.0 * dt, 0.0, 1.0))
	else:
		_hand_rig.position = _hand_rig.position.lerp(HAND_REST_POS, clampf(14.0 * dt, 0.0, 1.0))
		_hand_rig.rotation = _hand_rig.rotation.lerp(HAND_REST_ROT, clampf(14.0 * dt, 0.0, 1.0))
		if _hand_rig.position.distance_to(HAND_REST_POS) < 0.015:
			_hand_rig.visible = false

func _setup_dust() -> void:
	_dust = GPUParticles3D.new()
	_dust.amount = 65
	_dust.lifetime = 8.0
	_dust.preprocess = 4.0
	_dust.visibility_aabb = AABB(Vector3(-8, -2, -8), Vector3(16, 6, 16))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(6.5, 1.8, 6.5)
	pm.direction = Vector3(0.1, 0.05, 0.05)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.015
	pm.initial_velocity_max = 0.06
	pm.gravity = Vector3(0, -0.003, 0)
	pm.scale_min = 0.25
	pm.scale_max = 0.55
	pm.color = Color(1.0, 0.95, 0.80, 0.14)
	_dust.process_material = pm

	var qm := QuadMesh.new()
	qm.size = Vector2(0.005, 0.005)
	var dmat := StandardMaterial3D.new()
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.albedo_color = Color(1.0, 0.95, 0.80, 0.14)
	qm.material = dmat
	_dust.draw_pass_1 = qm
	add_child(_dust)

func _unhandled_input(event: InputEvent) -> void:
	if shot_mode or menu_locked:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * mouse_sens)
		cam.rotate_x(-event.relative.y * mouse_sens)
		cam.rotation.x = clamp(cam.rotation.x, -1.48, 1.48)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			set_flashlight(not flashlight_on, true)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_L:
			set_flashlight(not flashlight_on, true)
		elif event.keycode in [KEY_C, KEY_CTRL]:
			if crouching:
				if _can_stand():
					crouching = false
			else:
				crouching = true
		elif event.keycode == KEY_H:
			drink_almond_water()

# capsule raccourcie accroupi (pieds fixes) : permet les boyaux bas, et on ne se releve
# que s'il y a la place au-dessus de la tete
func _sync_crouch_shape() -> void:
	if crouching == _shape_crouched:
		return
	var cs := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs == null or not (cs.shape is CapsuleShape3D):
		return
	if not crouching and not _can_stand():
		crouching = true
		return
	_shape_crouched = crouching
	var cap := cs.shape as CapsuleShape3D
	if not cap.resource_local_to_scene:
		cap = cap.duplicate()
		cap.resource_local_to_scene = true
		cs.shape = cap
	cap.height = CROUCH_H if crouching else STAND_H
	cs.position.y = -(STAND_H - cap.height) * 0.5

func _can_stand() -> bool:
	if not _shape_crouched:
		return true
	return not test_move(global_transform, Vector3(0, STAND_H - CROUCH_H + 0.02, 0))

func set_flashlight(on: bool, play_click: bool = true) -> void:
	if on and battery <= 0.01:
		on = false
	flashlight_on = on
	if _flashlight != null:
		_flashlight.visible = flashlight_on
	if play_click and _sfx_player != null:
		_sfx_player.stream = BkrAudioSynth.load_wav("flashlight_click.wav", false)
		_sfx_player.pitch_scale = randf_range(0.95, 1.05)
		_sfx_player.play()

func drink_almond_water() -> bool:
	if almond_count <= 0:
		return false
	almond_count -= 1
	thirst = clampf(thirst - 0.50, 0.0, 1.0)
	hunger = clampf(hunger - 0.18, 0.0, 1.0)
	sanity = clampf(sanity + 0.32, 0.0, 1.0)
	fatigue = clampf(fatigue - 0.20, 0.0, 1.0)
	trigger_hand_gesture("drink")
	if _sfx_player != null:
		_sfx_player.stream = BkrAudioSynth.load_wav("almond_drink.wav", false)
		_sfx_player.pitch_scale = 1.0
		_sfx_player.play()
	return true

func _physics_process(dt: float) -> void:
	if shot_mode:
		if _torch_pivot != null:
			_torch_pivot.position = cam.position
			_torch_pivot.rotation = cam.rotation
		return
	if menu_locked:
		_update_hand_anim(dt)
		return

	_sync_crouch_shape()
	var floored := is_on_floor()
	_update_water_state()
	if not floored:
		_water_vertical(dt)
	else:
		if not _was_on_floor and velocity.y < -1.5:
			_land_dip = clampf(-velocity.y * 0.028, 0.03, 0.15)
			_play_step(true)
		if (Input.is_action_just_pressed("jump") or Input.is_key_pressed(KEY_SPACE)) and floored and velocity.y <= 0.05 and not crouching:
			if Input.is_action_just_pressed("jump"):
				velocity.y = 4.10 * (1.0 - 0.55 * water_sub)   # jambes freinees par l'eau
				if water_depth > 0.05 and _wfx != null:
					_wfx.splash(_feet_pos(), 0.35 + water_sub)
	_was_on_floor = floored

	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if input.length_squared() < 0.001:
		var rx := (1.0 if (Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D)) else 0.0) \
			- (1.0 if (Input.is_key_pressed(KEY_Q) or Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_A)) else 0.0)
		var ry := (1.0 if (Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_S)) else 0.0) \
			- (1.0 if (Input.is_key_pressed(KEY_Z) or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_W)) else 0.0)
		input = Vector2(rx, ry).limit_length(1.0)

	var dir := (transform.basis * Vector3(input.x, 0, input.y)).normalized()
	var sprinting := (Input.is_action_pressed("sprint") or Input.is_key_pressed(KEY_SHIFT)) and not crouching and dir.length() > 0.1 and fatigue < 0.95
	var base_spd := CROUCH_SPEED if crouching else (SPRINT if sprinting else SPEED)
	var target_spd := base_spd * (1.0 - maxf(0.0, fatigue - 0.72) * 0.38)
	var swimming := not floored and water_sub > 0.55
	if swimming:
		target_spd = SPEED * 0.6   # brasse

	var accel := ACCEL if dir.length() > 0.05 else DECEL
	if not floored:
		accel = 2.4 if swimming else 3.5
	else:
		accel *= traction   # < 1 : sol mouille et glissant (L16-ID sous la pluie)
		accel *= water_accel_factor(water_sub, dir.length() > 0.05)
	velocity.x = lerpf(velocity.x, dir.x * target_spd, clampf(accel * dt, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, dir.z * target_spd, clampf(accel * dt, 0.0, 1.0))
	if water_depth > 0.0:
		var hv := water_drag_step(Vector2(velocity.x, velocity.z), water_drag_k(water_depth, _body_h(), swimming), dt)
		velocity.x = hv.x
		velocity.z = hv.y
	move_and_slide()

	var h_speed := Vector2(velocity.x, velocity.z).length()
	var moving := h_speed > 0.30 and floored
	noise_emitted = (1.0 if sprinting else (0.18 if crouching else 0.45)) if moving else 0.02
	if water_depth > 0.05 and moving:
		noise_emitted += 0.15 + minf(water_depth, 1.0) * 0.2
	if _wfx != null:
		_wfx.update_wader(_feet_pos(), water_depth, water_sub, Vector2(velocity.x, velocity.z), floored, dt)

	var t_sec := Time.get_ticks_msec() * 0.001
	var hx := _handheld_noise.get_noise_2d(t_sec, 10.0) * (0.0035 + (1.0 - sanity) * 0.008)
	var hy := _handheld_noise.get_noise_2d(t_sec, 42.0) * (0.0035 + fatigue * 0.006)

	_breath_t += dt * (1.55 + fatigue * 1.45)
	_land_dip = lerpf(_land_dip, 0.0, clampf(10.0 * dt, 0.0, 1.0))
	var base_eye := EYE_CROUCH_Y if crouching else EYE_STAND_Y
	var bob_y := sin(_breath_t) * (0.006 + fatigue * 0.008)
	var bob_x := 0.0
	if moving:
		var freq := 12.2 if sprinting else (6.5 if crouching else 8.6)
		# pataugeage : cadence plus lente, foulees hautes et lourdes, balancement lateral du bassin
		var wade := clampf(water_depth / 1.0, 0.0, 1.0)
		freq *= 1.0 - 0.34 * wade
		_bob_t += dt * freq * clampf(h_speed / SPEED, 0.45, 1.45)
		var s_val := sin(_bob_t)
		bob_y += (absf(s_val) * (0.036 if sprinting else 0.022) - 0.014) * (1.0 + 0.55 * wade)
		bob_x = cos(_bob_t * 0.5) * 0.017 * (1.0 + 1.3 * wade)
		if _last_sin >= 0.0 and s_val < 0.0:
			_play_step(false)
		_last_sin = s_val

	cam.position.x = lerpf(cam.position.x, bob_x, clampf(12.0 * dt, 0.0, 1.0))
	cam.position.y = lerpf(cam.position.y, base_eye + bob_y - _land_dip, clampf(14.0 * dt, 0.0, 1.0))
	cam.rotation.z = lerpf(cam.rotation.z, -input.x * 0.018 + hx, clampf(8.0 * dt, 0.0, 1.0))
	cam.rotation.x = clamp(cam.rotation.x + hy * 0.06, -1.48, 1.48)

	_update_hand_anim(dt)

	if _torch_pivot != null:
		_torch_pivot.position = _torch_pivot.position.lerp(cam.position, clampf(18.0 * dt, 0.0, 1.0))
		_torch_pivot.rotation.x = lerpf(_torch_pivot.rotation.x, cam.rotation.x, clampf(13.0 * dt, 0.0, 1.0))
		_torch_pivot.rotation.y = lerpf(_torch_pivot.rotation.y, 0.0, clampf(13.0 * dt, 0.0, 1.0))

	if flashlight_on:
		battery = clampf(battery - dt * 0.0022, 0.0, 1.0)
		if battery <= 0.0:
			set_flashlight(false, true)
		elif battery < 0.12 and _flashlight != null:
			_flashlight.light_energy = 14.5 * (0.4 + 0.6 * absf(sin(t_sec * 17.0)))
		elif _flashlight != null:
			_flashlight.light_energy = 14.5

	_update_underwater()
	minutes += dt / 6.0
	hunger = clampf(hunger + dt * 0.0007, 0, 1)
	thirst = clampf(thirst + dt * 0.0012, 0, 1)
	fatigue = clampf(fatigue + dt * (0.0028 if sprinting else (0.0009 if moving else -0.0010)), 0, 1)
	sanity = clampf(sanity - (sanity_drain / 60.0) * dt * 0.018, 0, 1)

# tete sous l'eau (bassins profonds des Poolrooms) : vraie boucle de bulles etouffee,
# et le reste du mixage passe derriere un filtre passe-bas
var _uw_player: AudioStreamPlayer
var _uw_on := false
func _update_underwater() -> void:
	var eye_y := position.y + (cam.position.y if cam != null else 1.6)
	var under := water_height > 0.04 and eye_y < water_height
	if under == _uw_on:
		return
	_uw_on = under
	if _uw_player == null:
		_uw_player = AudioStreamPlayer.new()
		# boucle sous-marine CC0 (DCSFX, Freesound 366159), repli sur l'ancienne boucle
		var st := BkrAudioSynth.load_wav("real/pool_underwater_dcsfx.wav", true)
		if st == null:
			st = BkrAudioSynth.load_wav("real/underwater_loop.wav", true)
		_uw_player.stream = st
		_uw_player.volume_db = -4.0
		add_child(_uw_player)
	# rapport 2 (3.5) : passe-bas 350-500 Hz sur le Master tant que la tete est sous l'eau
	var bi := 0
	if under:
		_uw_player.play()
		var lp := AudioEffectLowPassFilter.new()
		lp.cutoff_hz = 420.0
		lp.resonance = 0.6
		AudioServer.add_bus_effect(bi, lp)
	else:
		_uw_player.stop()
		for k in range(AudioServer.get_bus_effect_count(bi) - 1, -1, -1):
			if AudioServer.get_bus_effect(bi, k) is AudioEffectLowPassFilter:
				AudioServer.remove_bus_effect(bi, k)

func _play_step(heavy: bool) -> void:
	if _step_player == null:
		return
	_step_idx += 1
	# profondeur d'eau aux pieds (origine du joueur = pieds) : chaque tranche a son vrai son
	# profondeur reelle aux pieds (l'origine du corps est au centre de la capsule)
	var depth := water_depth
	var in_water := depth > 0.03
	# traces de pas mouilles en sortant de l'eau (rapport Poolrooms regle 28 : 8-12 pas, 180-300 s)
	if depth > 0.1:
		_wet_steps = 8 + randi() % 5
	elif not in_water and _wet_steps > 0 and water_height > 0.04:
		_wet_steps -= 1
		_spawn_wet_print()
	if depth > 1.45:
		return  # on nage : plus de pas (boucle sous-marine geree a part)
	var surf := surface_kind
	if depth > 0.75: surf = "water_waist"
	elif depth > 0.30: surf = "water_knee"
	elif in_water: surf = "water_ankle"
	_step_player.stream = BkrAudioSynth.get_footstep(surf, on_damp, _step_idx)
	_step_player.pitch_scale = randf_range(0.92, 1.07) * (0.92 if depth > 0.75 else 1.0)
	var db := -6.5 if heavy else (-13.5 if crouching else -9.0)
	if on_damp or in_water:
		db += 2.0
	if depth > 0.75:
		db += 1.5   # brassage de l'eau a la taille, plus present que l'impact
	if in_water:
		# plus on va vite, plus la jambe fend l'eau fort ; a la taille, foulee lente et grave
		var hs := Vector2(velocity.x, velocity.z).length()
		db += clampf((hs - 1.6) * 1.6, -5.0, 3.5)
		_step_player.pitch_scale *= lerpf(1.0, 0.86, clampf(depth / 1.0, 0.0, 1.0))
		if _wfx != null:
			_wfx.on_step(_feet_pos(), depth, hs, heavy)
	_step_player.volume_db = db
	_step_player.play()

var _wet_steps: int = 0
static var _print_tex: ImageTexture = null
static var _print_orm: ImageTexture = null

func _ensure_print_tex() -> void:
	if _print_tex == null:
		# empreinte de pied nu : semelle ovale + talon, humidite qui assombrit a peine le carreau
		var img := Image.create(32, 64, false, Image.FORMAT_RGBA8)
		var orm := Image.create(32, 64, false, Image.FORMAT_RGB8)
		for y in 64:
			for x in 32:
				var u := (x - 15.5) / 11.0
				var v1 := (y - 20.0) / 18.0
				var v2 := (y - 50.0) / 11.0
				var sole := 1.0 - clampf(u * u + v1 * v1, 0.0, 1.0)
				var heel := 1.0 - clampf(u * u * 1.4 + v2 * v2, 0.0, 1.0)
				var a := clampf(maxf(sole, heel) * 3.0, 0.0, 1.0) * 0.32
				img.set_pixel(x, y, Color(0.55, 0.58, 0.58, a))
				orm.set_pixel(x, y, Color(1.0, 0.08, 0.0))
		_print_tex = ImageTexture.create_from_image(img)
		_print_orm = ImageTexture.create_from_image(orm)

func _spawn_wet_print() -> void:
	var f := _feet_pos()
	var fwd := Vector3(velocity.x, 0.0, velocity.z)
	var yaw := atan2(fwd.x, fwd.z) if fwd.length() > 0.1 else rotation.y
	var side := 0.09 if _step_idx % 2 == 0 else -0.09
	var pos := f + Vector3(cos(yaw), 0.0, -sin(yaw)) * side + Vector3(0, 0.02, 0)
	var life := randf_range(180.0, 300.0)
	spawn_print_at(pos, yaw, life)
	var host := get_parent()
	if host != null and host.has_method("note_wet_print"):
		host.note_wet_print(pos, yaw)

# empreinte mouillee (aussi recreee par World depuis la sauvegarde RLE)
func spawn_print_at(pos: Vector3, yaw: float, life: float) -> void:
	_ensure_print_tex()
	var dc := Decal.new()
	dc.texture_albedo = _print_tex
	dc.texture_orm = _print_orm
	dc.size = Vector3(0.12, 0.3, 0.26)
	dc.upper_fade = 0.2
	dc.lower_fade = 0.2
	dc.position = pos
	dc.rotation.y = yaw
	var host := get_parent()
	if host == null:
		return
	host.add_child(dc)
	get_tree().create_timer(life).timeout.connect(dc.queue_free)

# ---------------------------------------------------------------- eau : physique
func _setup_water_fx() -> void:
	if _wfx != null:
		_wfx.queue_free()
		_wfx = null
	if water_height <= 0.04:
		return
	_wfx = (load("res://world/WaterFX.gd") as GDScript).new()
	_wfx.name = "WaterFX"
	add_child(_wfx)
	_wfx.setup(water_height)

func _body_h() -> float:
	var cs := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs != null and cs.shape is CapsuleShape3D:
		return (cs.shape as CapsuleShape3D).height
	return STAND_H

func _feet_pos() -> Vector3:
	var cs := get_node_or_null("CollisionShape3D") as CollisionShape3D
	var oy := cs.position.y if cs != null else 0.0
	return Vector3(global_position.x, global_position.y + oy - _body_h() * 0.5, global_position.z)

func _update_water_state() -> void:
	_water_prev_depth = water_depth
	if water_height <= 0.04:
		water_depth = 0.0
		water_sub = 0.0
		return
	water_depth = maxf(0.0, water_height - _feet_pos().y)
	water_sub = clampf(water_depth / _body_h(), 0.0, 1.0)
	# entree dans l'eau en chute (saut, rebord de bassin) : gerbe proportionnelle a la vitesse
	if _water_prev_depth <= 0.0 and water_depth > 0.0 and velocity.y < -1.2 and _wfx != null:
		_wfx.splash(Vector3(global_position.x, water_height, global_position.z), clampf(-velocity.y / 4.5, 0.3, 1.6))

# coefficient k (1/m) de la trainee quadratique horizontale : a = k |v| v
static func water_drag_k(depth: float, body_h: float, swimming: bool) -> float:
	if depth <= 0.0:
		return 0.0
	var area := SWIM_AREA if swimming else LEG_WIDTH * minf(depth, body_h)
	return 0.5 * WATER_RHO * WADE_CD * area / BODY_MASS

# pas implicite (stable a tout dt) de dv/dt = -k |v| v
static func water_drag_step(v: Vector2, k: float, dt: float) -> Vector2:
	return v / (1.0 + k * v.length() * dt)

# appuis delestes par la poussee d'Archimede : on accelere plus lentement et on freine
# beaucoup moins (glisse, inertie de la masse d'eau entrainee)
static func water_accel_factor(sub: float, driving: bool) -> float:
	return (1.0 - 0.55 * sub) if driving else (1.0 - 0.85 * sub)

# vitesse d'equilibre au sol (propulsion vs trainee) pour une profondeur donnee : sert aux tests
static func wade_equilibrium_speed(depth: float, base_spd: float) -> float:
	var sub := clampf(depth / STAND_H, 0.0, 1.0)
	var k := water_drag_k(depth, STAND_H, false)
	var a := ACCEL * water_accel_factor(sub, true)
	var v := Vector2.ZERO
	for i in 240:
		v.x = lerpf(v.x, base_spd, clampf(a / 60.0, 0.0, 1.0))
		v = water_drag_step(v, k, 1.0 / 60.0)
	return v.x

func _water_vertical(dt: float) -> void:
	if water_sub <= 0.0:
		velocity.y -= gravity * dt
		return
	# Archimede : g_net = g (1 - V_imm/V * rho_eau/rho_corps) ; plonger = accroupi (C)
	var dens := DIVE_DENSITY if crouching else FLOAT_DENSITY
	velocity.y -= gravity * (1.0 - water_sub / dens) * dt
	# brasse vers le haut (saut maintenu)
	if water_sub > 0.5 and (Input.is_action_pressed("jump") or Input.is_key_pressed(KEY_SPACE)):
		velocity.y += 5.2 * dt
	# trainee verticale quadratique (entree pieds en premier, A ~ 0,11 m2) + amortissement de houle
	var kv := 0.5 * WATER_RHO * 1.0 * 0.11 / BODY_MASS
	velocity.y /= 1.0 + (kv * absf(velocity.y) + 0.9 * water_sub) * dt
