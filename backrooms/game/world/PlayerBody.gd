# PlayerBody.gd — corps 3D complet du joueur (Quaternius "Hoodie Character", CC0).
# Visible dans les ombres, reflets, miroirs et en regardant ses pieds.
# La tete est sur le calque 15, exclu de la camera principale (pas de 11-14 : portails).
extends Node3D

const MODEL_PATH := "res://assets/models/player/player_body.glb"
const HEAD_LAYER := 15           # calque 15 : tete (invisible a la camera FPS)
const BODY_HEIGHT := 1.74
const FEET_Y := -0.85            # bas de la capsule (STAND_H 1,7 / 2)
const BACK_OFFSET := 0.16        # recule le torse pour que la camera ne le traverse pas
const ANIM_IDLE := "CharacterArmature|Idle_Neutral"
const ANIM_WALK := "CharacterArmature|Walk"
const ANIM_RUN := "CharacterArmature|Run"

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
		if doc.append_from_file(ProjectSettings.globalize_path(MODEL_PATH), st) == OK:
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
	for mi in _root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		# vue FPS : seules les jambes et les pieds sont vus par la camera ; la tete et le
		# buste (qui bouchaient le bas de l'ecran) restent dans les ombres et les reflets
		var nm := m.name.to_lower()
		if nm.contains("head") or nm.contains("body"):
			m.layers = 1 << (HEAD_LAYER - 1)
		var b: AABB = m.global_transform * m.get_aabb() if m.is_inside_tree() else m.get_aabb()
		aabb = b if first else aabb.merge(b)
		first = false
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
		for n in [ANIM_IDLE, ANIM_WALK, ANIM_RUN]:
			if _anim.has_animation(n):
				_anim.get_animation(n).loop_mode = Animation.LOOP_LINEAR
		_anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		_play(ANIM_IDLE)
	if _skel:
		for bn in ["UpperLeg.L", "UpperLeg.R", "LowerLeg.L", "LowerLeg.R", "Torso"]:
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
	if hs < 0.25:
		_play(ANIM_IDLE)
		_anim.speed_scale = 1.0
	elif hs > 4.9 and not crouch:
		_play(ANIM_RUN)
		_anim.speed_scale = clampf(hs / 6.15, 0.7, 1.3)
	else:
		_play(ANIM_WALK)
		_anim.speed_scale = clampf(hs / 3.75, 0.45, 1.3)
	_anim.advance(dt)
	_apply_crouch()

# accroupi procedural : bassin abaisse, genoux plies (pas d'anim crouch dans le pack)
func _apply_crouch() -> void:
	if _skel == null or _crouch_k <= 0.001:
		if _root: _root.position.y = _base_y()
		return
	var k := _crouch_k
	_root.position.y = _base_y() - 0.42 * k
	for side in ["L", "R"]:
		var up: int = _bones.get("UpperLeg." + side, -1)
		var lo: int = _bones.get("LowerLeg." + side, -1)
		if up >= 0:
			_skel.set_bone_pose_rotation(up, _skel.get_bone_pose_rotation(up) * Quaternion(Vector3.RIGHT, -1.35 * k))
		if lo >= 0:
			_skel.set_bone_pose_rotation(lo, _skel.get_bone_pose_rotation(lo) * Quaternion(Vector3.RIGHT, 1.9 * k))
	var t: int = _bones.get("Torso", -1)
	if t >= 0:
		_skel.set_bone_pose_rotation(t, _skel.get_bone_pose_rotation(t) * Quaternion(Vector3.RIGHT, 0.35 * k))

var _by: float = INF
func _base_y() -> float:
	if _by == INF and _root:
		_by = _root.position.y
	return _by
