# PlayerBody.gd — corps 3D complet du joueur (Quaternius, CC0 : corps « Universal Base Characters »,
# animations « Universal Animation Library », assembles par core/BuildPlayerBody.gd).
# Visible dans les ombres, reflets, miroirs et en regardant ses pieds.
# La tete est sur le calque 15, exclu de la camera principale (pas de 11-14 : portails).
extends Node3D

const MODEL_PATH := "res://assets/models/player/player_body.glb"
const HEAD_LAYER := 15           # calque 15 : tete (invisible a la camera FPS)
const BODY_HEIGHT := 1.74
const FEET_Y := -0.85            # bas de la capsule (STAND_H 1,7 / 2)
const BACK_OFFSET := 0.16        # recule le torse pour que la camera ne le traverse pas
const ANIM_IDLE := "Idle_Loop"
const ANIM_WALK := "Walk_Loop"
const ANIM_RUN := "Jog_Fwd_Loop"
const ANIM_SPRINT := "Sprint_Loop"
const ANIM_CROUCH := "Crouch_Idle_Loop"
const ANIM_CROUCH_MOVE := "Crouch_Fwd_Loop"
const ANIM_SWIM := "Swim_Idle_Loop"
const ANIM_SWIM_MOVE := "Swim_Fwd_Loop"
const NECK_K := 0.56             # camera FPS : jambes et bassin seulement (le buste vu d'en haut bouchait la vue)

const CLIP_SHADER := """
shader_type spatial;
uniform sampler2D alb : source_color, filter_linear_mipmap;
uniform sampler2D nrm : hint_normal, filter_linear_mipmap;
uniform sampler2D rgh : hint_default_white, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
uniform float clip_y = 1000.0;
varying float ly;
void vertex() { ly = VERTEX.y; }
void fragment() {
	if (ly > clip_y) discard;
	ALBEDO = texture(alb, UV).rgb * tint.rgb;
	NORMAL_MAP = texture(nrm, UV).rgb;
	ROUGHNESS = texture(rgh, UV).g;
}
"""

var player: CharacterBody3D
var _root: Node3D
var _anim: AnimationPlayer
var _skel: Skeleton3D
var _cur: String = ""
var _crouch_k: float = 0.0
var _bones := {}

func _ready() -> void:
	player = get_parent() as CharacterBody3D
	# la version portable n'embarque pas .godot/imported : on lit le glTF directement
	# si la ressource importee n'existe pas
	var ps: PackedScene = load(MODEL_PATH) as PackedScene if ResourceLoader.exists(MODEL_PATH) else null
	if ps != null:
		_root = ps.instantiate() as Node3D
	else:
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_file((MODEL_PATH), st) == OK:
			_root = doc.generate_scene(st) as Node3D
	if _root == null:
		push_warning("PlayerBody: modele introuvable " + MODEL_PATH)
		return
	add_child(_root)
	_root.rotation.y = PI   # modele regarde +Z, Godot avance en -Z
	_anim = _root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_skel = _root.find_child("Skeleton3D", true, false) as Skeleton3D
	var aabb := AABB()
	var first := true
	var meshes := _root.find_children("*", "MeshInstance3D", true, false)
	for mi in meshes:
		var m := mi as MeshInstance3D
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		var b: AABB = m.global_transform * m.get_aabb() if m.is_inside_tree() else m.get_aabb()
		aabb = b if first else aabb.merge(b)
		first = false
	# ombres, reflets et miroirs : le corps entier (calque tete, exclu de la camera FPS) ;
	# camera FPS : une copie sans ombre dont tout ce qui depasse le cou est coupe dans le shader
	for mi in meshes:
		var m := mi as MeshInstance3D
		m.layers = 1 << (HEAD_LAYER - 1)
		var nm := m.name.to_lower()
		if nm.contains("eye"):
			continue
		var cp := m.duplicate() as MeshInstance3D
		cp.name = m.name + "_FPS"
		cp.layers = 1
		cp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var sm := ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = CLIP_SHADER
		sm.shader = sh
		var src := m.get_active_material(0) as BaseMaterial3D
		if src != null:
			sm.set_shader_parameter("alb", src.albedo_texture)
			sm.set_shader_parameter("nrm", src.normal_texture)
			sm.set_shader_parameter("rgh", src.roughness_texture)
			sm.set_shader_parameter("tint", src.albedo_color)
		var lb := m.get_aabb()
		sm.set_shader_parameter("clip_y", lb.position.y + lb.size.y * NECK_K)
		cp.material_override = sm
		m.get_parent().add_child(cp)
	# mise a l'echelle : hauteur reelle ~1,74 m, pieds au sol
	var h := maxf(aabb.size.y, 0.001)
	var s := BODY_HEIGHT / h
	_root.scale = Vector3.ONE * s
	var local_min := (aabb.position.y - global_position.y) * s
	_root.position = Vector3(0, FEET_Y - local_min, BACK_OFFSET)
	# la camera FPS ne voit pas la tete
	var cam: Camera3D = player.get("cam") if player else null
	if cam:
		cam.cull_mask &= ~(1 << (HEAD_LAYER - 1))
	if _anim:
		for n in [ANIM_IDLE, ANIM_WALK, ANIM_RUN, ANIM_SPRINT, ANIM_CROUCH, ANIM_CROUCH_MOVE, ANIM_SWIM, ANIM_SWIM_MOVE]:
			if _anim.has_animation(n):
				_anim.get_animation(n).loop_mode = Animation.LOOP_LINEAR
		_anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		_play(ANIM_IDLE)
	if _skel:
		for bn in ["thigh_l", "thigh_r", "calf_l", "calf_r", "spine_01"]:
			_bones[bn] = _skel.find_bone(bn)

func _play(n: String, blend: float = 0.25) -> void:
	if _anim == null or n == _cur or not _anim.has_animation(n):
		return
	_cur = n
	_anim.play(n, blend)

func _process(dt: float) -> void:
	if _anim == null or player == null:
		return
	var v := player.velocity
	var hs := Vector2(v.x, v.z).length()
	var crouch: bool = player.get("crouching") == true
	_crouch_k = move_toward(_crouch_k, 1.0 if crouch else 0.0, dt * 4.0)
	var swim := float(player.get("water_depth") if player.get("water_depth") != null else 0.0) > 1.45
	if swim:
		_play(ANIM_SWIM_MOVE if hs > 0.4 else ANIM_SWIM)
		_anim.speed_scale = clampf(hs / 2.2, 0.6, 1.3) if hs > 0.4 else 1.0
	elif crouch:
		_play(ANIM_CROUCH_MOVE if hs > 0.25 else ANIM_CROUCH)
		_anim.speed_scale = clampf(hs / 1.6, 0.5, 1.3) if hs > 0.25 else 1.0
	elif hs < 0.25:
		_play(ANIM_IDLE)
		_anim.speed_scale = 1.0
	elif hs > 4.9:
		_play(ANIM_SPRINT)
		_anim.speed_scale = clampf(hs / 6.0, 0.7, 1.3)
	elif hs > 2.8:
		# marche du joueur a 3,75 m/s : allure de petite foulee
		_play(ANIM_RUN)
		_anim.speed_scale = clampf(hs / 3.6, 0.7, 1.3)
	else:
		_play(ANIM_WALK)
		_anim.speed_scale = clampf(hs / 1.5, 0.45, 1.6)
	_anim.advance(dt)

var _by: float = INF
func _base_y() -> float:
	if _by == INF and _root:
		_by = _root.position.y
	return _by
