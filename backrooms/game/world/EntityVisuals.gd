# EntityVisuals.gd — charge les sculptures organiques haute-densite (.glb) fideles
# a la biologie du Wiki Backrooms (Skin-Stealer a micro-ventouses, Hound émacié a
# longs cheveux noirs, Smiler a 24 dents ciseleés, Clump a 16 bras, Duller, Wretch,
# Faceling, Bacteria) et anime leur maillage continu sur GPU via EntityDistortion.gdshader.
class_name BkrEntityVisual
extends Node3D

static var _mesh_cache: Dictionary = {}

var species: String = "Bacteria"
var _phase: float = 0.0
var _skin_mats: Array[ShaderMaterial] = []
var _speed_cur: float = 0.0
var _alert_cur: float = 0.0

static func _load_sculpted_mesh(glb_name: String) -> Mesh:
	if _mesh_cache.has(glb_name):
		return _mesh_cache[glb_name]
	var abs_p := ProjectSettings.globalize_path("res://assets/entities/" + glb_name)
	if not FileAccess.file_exists(abs_p):
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(abs_p, state) != OK:
		return null
	var root := doc.generate_scene(state)
	if root == null:
		return null
	var found := _find_mesh_in(root)
	root.free()
	if found != null:
		_mesh_cache[glb_name] = found
	return found

static func _find_mesh_in(n: Node) -> Mesh:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		return (n as MeshInstance3D).mesh
	for c in n.get_children():
		var m := _find_mesh_in(c)
		if m != null:
			return m
	return null

static func create(sp: String, seed_phase: float = 0.0, with_audio: bool = true) -> BkrEntityVisual:
	var e := BkrEntityVisual.new()
	e.species = sp
	e._phase = seed_phase
	e._setup_model()
	if with_audio and sp != "Faceling":
		var ap := AudioStreamPlayer3D.new()
		BkrAudioEngine.configure_3d_loop(ap, BkrAudioSynth.get_entity_loop(), Vector3(0, 1.5, 0), -9.5, 28.0)
		e.add_child(ap)
	return e

func sync_state(world_pos: Vector3, dir_xz: Vector2, speed: float, alert: float, _state: String, look_target: Vector3, dt: float) -> void:
	position = position.lerp(world_pos, clampf(dt * 10.0, 0.0, 1.0)) if position.length_squared() > 0.1 else world_pos
	var target_yaw := atan2(-dir_xz.x, -dir_xz.y)
	rotation.y = lerp_angle(rotation.y, target_yaw, clampf(dt * 6.5, 0.0, 1.0))
	_speed_cur = lerpf(_speed_cur, speed, clampf(dt * 6.0, 0.0, 1.0))
	_alert_cur = alert

	_phase += dt * (1.5 + _speed_cur * 2.3)
	var stride := clampf(_speed_cur / 3.8, 0.03, 1.0)
	var to_t := to_local(look_target)
	var hy := 0.0
	if to_t.length() < 22.0 and species not in ["Faceling", "Clump"]:
		hy = clampf(atan2(-to_t.x, -to_t.z), -0.85, 0.85)

	for sm in _skin_mats:
		sm.set_shader_parameter("anim_phase", _phase)
		sm.set_shader_parameter("stride_amp", stride)
		sm.set_shader_parameter("alert_level", _alert_cur)
		sm.set_shader_parameter("head_yaw", hy)

func _make_bio_shader(tex_set: String, tint: Color, sss: Color, quad: bool, writhe: float, glitch: float, rgh_ov: float = 0.0) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = load("res://world/EntityDistortion.gdshader") as Shader
	sm.set_shader_parameter("base_tint", tint)
	sm.set_shader_parameter("sss_color", sss)
	sm.set_shader_parameter("is_quadruped", 1.0 if quad else 0.0)
	sm.set_shader_parameter("writhe_amp", writhe)
	sm.set_shader_parameter("glitch_amp", glitch)
	sm.set_shader_parameter("rough_override", rgh_ov)
	if tex_set != "":
		var alb := BkrMaterials.load_tex("assets/textures/%s_albedo.png" % tex_set)
		var nrm := BkrMaterials.load_tex("assets/textures/%s_normal.png" % tex_set)
		var orm := BkrMaterials.load_tex("assets/textures/%s_orm.png" % tex_set)
		if alb != null and nrm != null and orm != null:
			sm.set_shader_parameter("albedo_tex", alb)
			sm.set_shader_parameter("normal_tex", nrm)
			sm.set_shader_parameter("orm_tex", orm)
			sm.set_shader_parameter("use_textures", 1.0)
		else:
			sm.set_shader_parameter("use_textures", 0.0)
	else:
		sm.set_shader_parameter("use_textures", 0.0)
	_skin_mats.append(sm)
	return sm

func _teeth_glow_mat(col: Color, energy: float) -> StandardMaterial3D:
	var s := StandardMaterial3D.new()
	s.albedo_color = col
	s.roughness = 0.08
	s.emission_enabled = true
	s.emission = col
	s.emission_energy_multiplier = energy
	return s

func _setup_model() -> void:
	var glb_map := {
		"Skin-Stealer": "skin_stealer.glb",
		"Hound": "hound.glb",
		"Smiler": "smiler.glb",
		"Clump": "clump.glb",
		"Duller": "duller.glb",
		"Wretch": "wretch.glb",
		"Faceling": "faceling.glb",
		"Bacteria": "bacteria.glb",
	}
	var fname: String = glb_map.get(species, "bacteria.glb")
	var mesh := _load_sculpted_mesh(fname)
	if mesh == null:
		return

	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)

	# Sans affichage (headless : tests, simulations), le RenderingServer factice de Godot
	# ne suit pas les materiaux de surface et signale "Parameter material is null" :
	# ces materiaux sont purement visuels, on ne les pose donc qu'avec un vrai rendu.
	if DisplayServer.get_name() == "headless":
		return

	var surf_cnt := mesh.get_surface_count()
	match species:
		"Skin-Stealer":
			mi.set_surface_override_material(0, _make_bio_shader("bio_skinstealer", Color.WHITE, Color(0.65, 0.45, 0.22), false, 0.004, 0.008))
			if surf_cnt > 1:
				mi.set_surface_override_material(1, _teeth_glow_mat(Color(0.92, 0.94, 0.88), 1.6))
		"Hound":
			mi.set_surface_override_material(0, _make_bio_shader("bio_wretch", Color(0.85, 0.80, 0.75), Color(0.45, 0.16, 0.12), true, 0.005, 0.01))
			if surf_cnt > 1:
				# Longs cheveux noirs gras et emmeles devant la tete (Wiki !)
				mi.set_surface_override_material(1, _make_bio_shader("bio_bacteria", Color(0.5, 0.5, 0.5), Color(0.05, 0.05, 0.05), true, 0.012, 0.0, 0.65))
			if surf_cnt > 2:
				mi.set_surface_override_material(2, _teeth_glow_mat(Color(0.92, 0.88, 0.76), 1.8))
		"Smiler":
			mi.set_surface_override_material(0, _make_bio_shader("bio_bacteria", Color(0.18, 0.18, 0.22), Color(0.02, 0.02, 0.03), false, 0.015, 0.035, 0.95))
			if surf_cnt > 1:
				mi.set_surface_override_material(1, _teeth_glow_mat(Color(0.98, 0.98, 0.94), 4.2))
		"Clump":
			mi.set_surface_override_material(0, _make_bio_shader("bio_skinstealer", Color(0.82, 0.68, 0.62), Color(0.55, 0.18, 0.15), true, 0.016, 0.01))
			if surf_cnt > 1:
				mi.set_surface_override_material(1, _teeth_glow_mat(Color(0.90, 0.86, 0.74), 1.4))
		"Duller":
			mi.set_surface_override_material(0, _make_bio_shader("bio_wretch", Color(0.55, 0.58, 0.62), Color(0.20, 0.22, 0.25), false, 0.005, 0.025, 0.72))
		"Wretch":
			mi.set_surface_override_material(0, _make_bio_shader("bio_wretch", Color.WHITE, Color(0.55, 0.10, 0.08), false, 0.007, 0.030))
		"Faceling":
			mi.set_surface_override_material(0, _make_bio_shader("bio_skinstealer", Color(0.92, 0.76, 0.68), Color(0.65, 0.32, 0.25), false, 0.001, 0.0, 0.58))
		_:
			mi.set_surface_override_material(0, _make_bio_shader("bio_bacteria", Color.WHITE, Color(0.10, 0.09, 0.08), false, 0.010, 0.025))
