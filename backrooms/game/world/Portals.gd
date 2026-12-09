extends Node
class_name BkrPortals
# ============================================================================
#  Portails non-euclidiens (rapport Gemini, regle 10 : « chaque couture spatiale par projection
#  oblique, recursionLimit = 3, coupure anticipee ») ; regle 11 : porte d'un placard de 3 m qui
#  donne, sans couture, sur un volume cache 2x a 5x plus profond.
#
#  Rendu : pour chaque portail visible, une camera virtuelle (SubViewport partageant le World3D)
#  placee a l'oeil du joueur + translation du portail, orientee selon la normale du portail, avec
#  un tronc de projection HORS-AXE (Kooima) dont le plan proche EST le plan de la porte et dont le
#  rectangle proche EST l'encadrement : c'est l'equivalent exact du plan proche oblique (rien ne
#  passe devant la sortie), et l'image tombe pile sur la porte (UV de la fenetre).
#  L'ecran est une boite de 15 cm (pas un quad) echantillonnee par intersection rayon/plan : le
#  plan proche de la camera du joueur ne peut jamais la couper quand on la franchit.
#  Recursion : la camera de profondeur k voit les ecrans du calque 11+k ; la profondeur 3 voit un
#  ecran sombre (calque 14) = coupure. Calques : 11 joueur, 12-13 profondeurs, 14 coupure.
#  Teleportation : quand l'oeil traverse le plan de la porte dans l'encadrement -> + translation.
# ============================================================================

const L_MAIN := 11
const MAX_DEPTH := 3
const BOX_DEPTH := 0.15
const RANGE := 45.0
const RES_STEPS := [64, 96, 128, 192, 256, 384, 512, 768, 1024]

const SHADER := "shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled, depth_draw_opaque;
uniform sampler2D tex : filter_linear, repeat_disable;
uniform vec3 center;
uniform vec3 rgt;
uniform vec3 upv;
uniform vec3 nrm;
uniform vec2 size;
uniform vec3 tint = vec3(1.0);
uniform float use_tex = 1.0;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec3 o = CAMERA_POSITION_WORLD;
	vec3 d = wpos - o;
	float dn = dot(d, nrm);
	vec2 uv = vec2(0.5);
	if (abs(dn) > 1e-6) {
		float t = dot(center - o, nrm) / dn;
		vec3 h = o + d * t;
		uv = vec2(dot(h - center, rgt) / size.x + 0.5, 0.5 - dot(h - center, upv) / size.y);
	}
	uv = clamp(uv, vec2(0.001), vec2(0.999));
	ALBEDO = mix(tint, texture(tex, uv).rgb * tint, use_tex);
}
"

var world = null
var portals: Array = []         # {id, cv, lc, n, r, w, h, delta, next, quad, mat, col}
var _shader: Shader = null
var _vps: Array = []            # pool : {vp, cam, depth, bucket}
var _deep_q: Array = []         # ecrans des profondeurs 2, 3 et coupure (calques 12, 13, 14)
var _env: Environment = null
var _env_t := 0.0
var _pp := Vector3.INF
var _registered := {}
var crossings := 0              # compteur (playtests)
var last_cross := ""
var active_chain: Array = []    # ids de la chaine recursive rendue (playtests)
var rendered := 0
var eyes: Array = []            # yeux virtuels (budget de lumieres)
var _eyes_sig := ""

func _init() -> void:
	name = "Portals"

func _ready() -> void:
	_shader = Shader.new()
	_shader.code = SHADER

static func bit(layer: int) -> int:
	return 1 << (layer - 1)

# ------------------------------------------------------------------ enregistrement
func register_chunk(cv: Node3D, built: Dictionary) -> void:
	for pkinfo: Dictionary in built.get("pockets", []):
		for pd: Dictionary in pkinfo.get("portals", []):
			var id := str(pd["id"])
			if _registered.has(id):
				continue
			var e := pd.duplicate()
			e["cv"] = cv
			e["pocket"] = pkinfo
			_make_quad(e)
			portals.append(e)
			_registered[id] = true
			if "--dbg-portals" in OS.get_cmdline_user_args():
				var c := wpos(e)
				print("PORTAL %s c=(%.2f,%.2f,%.2f) n=(%.0f,%.0f) delta=(%.1f,%.1f,%.1f) next=%s" % [id, c.x, c.y, c.z, (e["n"] as Vector3).x, (e["n"] as Vector3).z, (e["delta"] as Vector3).x, (e["delta"] as Vector3).y, (e["delta"] as Vector3).z, str(e["next"])])

func _prune() -> void:
	for i in range(portals.size() - 1, -1, -1):
		var e: Dictionary = portals[i]
		if not is_instance_valid(e["cv"]) or (e["cv"] as Node).is_queued_for_deletion():
			_registered.erase(str(e["id"]))
			if is_instance_valid(e.get("quad")):
				(e["quad"] as Node).queue_free()
			portals.remove_at(i)

func clear() -> void:
	for e: Dictionary in portals:
		if is_instance_valid(e.get("quad")):
			(e["quad"] as Node).queue_free()
	portals.clear()
	_registered.clear()
	_pp = Vector3.INF
	for q in _deep_q:
		(q as MeshInstance3D).visible = false

static func wpos(e: Dictionary) -> Vector3:
	return (e["cv"] as Node3D).global_position + (e["lc"] as Vector3)

func by_id(id: String) -> Dictionary:
	for e: Dictionary in portals:
		if str(e["id"]) == id:
			return e
	return {}

# ecran : boite de BOX_DEPTH derriere le plan de la porte (cote destination)
func _screen(layer: int) -> Array:
	var mi := MeshInstance3D.new()
	mi.layers = bit(layer)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	mi.material_override = mat
	add_child(mi)
	return [mi, mat]

func _place_screen(mi: MeshInstance3D, mat: ShaderMaterial, e: Dictionary) -> void:
	var w := float(e["w"]); var h := float(e["h"])
	var n: Vector3 = e["n"]; var r: Vector3 = e["r"]
	var c := wpos(e)
	if not (mi.mesh is BoxMesh):
		mi.mesh = BoxMesh.new()
	(mi.mesh as BoxMesh).size = Vector3(w - 0.004, h - 0.004, BOX_DEPTH)
	mi.global_transform = Transform3D(Basis(r, Vector3.UP, -n), c + n * (BOX_DEPTH * 0.5))
	mat.set_shader_parameter("center", c)
	mat.set_shader_parameter("rgt", r)
	mat.set_shader_parameter("upv", Vector3.UP)
	mat.set_shader_parameter("nrm", n)
	mat.set_shader_parameter("size", Vector2(w, h))

func _make_quad(e: Dictionary) -> void:
	var s := _screen(L_MAIN)
	e["quad"] = s[0]; e["mat"] = s[1]
	_place_screen(s[0], s[1], e)
	_set_idle(e)

func _set_idle(e: Dictionary) -> void:
	# portail non rendu (trop loin / hors champ) : penombre tiede de la piece cachee
	var mat: ShaderMaterial = e["mat"]
	mat.set_shader_parameter("use_tex", 0.0)
	var col: Color = e.get("col", Color(0.30, 0.27, 0.20))
	mat.set_shader_parameter("tint", Vector3(col.r, col.g, col.b))

# ------------------------------------------------------------------ cameras virtuelles
func _vp(i: int) -> Dictionary:
	while _vps.size() <= i:
		var vp := SubViewport.new()
		vp.size = Vector2i(64, 128)
		vp.use_hdr_2d = true
		vp.msaa_3d = Viewport.MSAA_2X
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		vp.positional_shadow_atlas_size = 2048
		var cam := Camera3D.new()
		cam.keep_aspect = Camera3D.KEEP_HEIGHT
		cam.projection = Camera3D.PROJECTION_FRUSTUM
		cam.far = 300.0
		vp.add_child(cam)
		add_child(vp)
		_vps.append({"vp": vp, "cam": cam, "bucket": -1})
	return _vps[i]

func _deep(i: int) -> Array:
	while _deep_q.size() <= i:
		var s := _screen(L_MAIN + 1 + _deep_q.size())
		(s[0] as MeshInstance3D).visible = false
		_deep_q.append(s[0])
	var mi: MeshInstance3D = _deep_q[i]
	return [mi, mi.material_override]

func _portal_env() -> Environment:
	var src: Environment = null
	if world != null and world.world_env != null:
		src = world.world_env.environment
	if src == null:
		return null
	if _env == null or _env_t <= 0.0:
		_env = src.duplicate()
		# l'image du portail reste en lumiere de scene (HDR lineaire) : le ton, le glow et les
		# ajustements sont appliques UNE fois, par la camera du joueur, sur l'ecran du portail
		_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		_env.tonemap_exposure = 1.0
		_env.glow_enabled = false
		_env.adjustment_enabled = false
		_env_t = 1.0
	return _env

# camera hors-axe : oeil v, fenetre de sortie (centre c, normale n, droite r, w x h)
static func kooima_params(v: Vector3, c: Vector3, n: Vector3, r: Vector3, h: float) -> Dictionary:
	var d := (c - v).dot(n)
	if d < 0.002:
		return {}
	return {"xform": Transform3D(Basis(r, Vector3.UP, -n), v), "size": h, "near": d,
		"off": Vector2((c - v).dot(r), (c - v).dot(Vector3.UP))}

static func kooima(cam: Camera3D, v: Vector3, c: Vector3, n: Vector3, r: Vector3, _w: float, h: float) -> bool:
	var kp := kooima_params(v, c, n, r, h)
	if kp.is_empty():
		return false
	cam.global_transform = kp["xform"]
	cam.set_frustum(h, kp["off"], kp["near"], 300.0)
	return true

func _bucket(px: float) -> int:
	for i in RES_STEPS.size():
		if px <= RES_STEPS[i]:
			return i
	return RES_STEPS.size() - 1

func _render(slot: int, eye: Vector3, e: Dictionary, px: float, env: Environment, mask: int) -> bool:
	var s := _vp(slot)
	var cam: Camera3D = s["cam"]
	var vp: SubViewport = s["vp"]
	var delta: Vector3 = e["delta"]
	if not kooima(cam, eye + delta, wpos(e) + delta, e["n"], e["r"], float(e["w"]), float(e["h"])):
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return false
	cam.cull_mask = mask
	cam.environment = env
	var b := _bucket(px)
	if b != int(s["bucket"]):
		s["bucket"] = b
		var hh: int = RES_STEPS[b]
		vp.size = Vector2i(maxi(16, int(round(hh * float(e["w"]) / float(e["h"])))), hh)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	rendered += 1
	return true

func _px(eye: Vector3, e: Dictionary, main: Camera3D) -> float:
	var dist := maxf(0.05, eye.distance_to(wpos(e)))
	var sh := float(main.get_viewport().get_visible_rect().size.y)
	return sh * float(e["h"]) / (2.0 * dist * tan(deg_to_rad(main.fov) * 0.5))

func _on_screen(main: Camera3D, e: Dictionary) -> bool:
	var c := wpos(e)
	if main.global_position.distance_to(c) < 2.5:
		return true
	var r: Vector3 = e["r"]
	var hw := float(e["w"]) * 0.5; var hh := float(e["h"]) * 0.5
	for k in [Vector2.ZERO, Vector2(-hw, -hh), Vector2(hw, -hh), Vector2(-hw, hh), Vector2(hw, hh)]:
		if main.is_position_in_frustum(c + r * k.x + Vector3.UP * k.y):
			return true
	return false

# ------------------------------------------------------------------ boucle
func step(_dt: float) -> void:
	rendered = 0
	_prune()
	if world == null or world.player == null:
		return
	_step_cross()
	var main: Camera3D = world.player.cam
	if main == null:
		return
	# masques : joueur = calques normaux + 11 ; profondeur k = normaux + 11+k
	var base := main.cull_mask & ~(bit(11) | bit(12) | bit(13) | bit(14))
	main.cull_mask = base | bit(L_MAIN)
	_env_t -= _dt
	var env := _portal_env()
	var eye := main.global_position
	# portails eligibles : oeil du bon cote, meme etage, a portee, dans le champ
	var elig: Array = []
	for e: Dictionary in portals:
		var c := wpos(e)
		var d := (c - eye).dot(e["n"] as Vector3)
		var dist := eye.distance_to(c)
		# l'ecran n'existe que du cote d'entree (de l'autre cote, la vraie piece est derriere)
		(e["quad"] as MeshInstance3D).visible = d > 0.0
		if d > 0.0 and absf(eye.y - c.y) < 6.0 and dist < RANGE and _on_screen(main, e):
			elig.append([dist, e])
		else:
			_set_idle(e)
	elig.sort_custom(func(a, b): return a[0] < b[0])
	# yeux virtuels pour le budget de lumieres (World._step_light_lod) : la piece cachee derriere
	# une porte proche est eclairee meme si l'on n'y est pas
	var new_eyes: Array = []
	var pp: Vector3 = world.player.position
	for e: Dictionary in portals:
		var c2 := wpos(e)
		if (c2 - eye).dot(e["n"] as Vector3) > 0.0 and absf(eye.y - c2.y) < 6.0 and eye.distance_to(c2) < 26.0:
			var ve := pp + (e["delta"] as Vector3)
			new_eyes.append(ve)
			var nx0 := by_id(str(e.get("next", "")))
			if not nx0.is_empty():
				new_eyes.append(ve + (nx0["delta"] as Vector3))
	var sig := ""
	for ve: Vector3 in new_eyes:
		sig += "%d,%d,%d;" % [int(ve.x / 4.0), int(ve.y / 4.0), int(ve.z / 4.0)]
	eyes = new_eyes
	if sig != _eyes_sig:
		_eyes_sig = sig
		world._step_light_lod()
	# tete de chaine recursive : le plus proche qui a une suite, sinon le plus proche
	var head := -1
	for i in elig.size():
		if str((elig[i][1] as Dictionary).get("next", "")) != "":
			head = i
			break
	if head < 0 and not elig.is_empty():
		head = 0
	var slot := 0
	active_chain = []
	var used_deep := 0
	var order: Array = []
	if head >= 0:
		order.append(head)
	for i in elig.size():
		if i != head:
			order.append(i)
	var singles := 0
	for i: int in order:
		var e: Dictionary = elig[i][1]
		if i != head:
			singles += 1
			if singles > 2:
				_set_idle(e)
				continue
		var px := clampf(_px(eye, e, main), 48.0, 1024.0)
		var mat: ShaderMaterial = e["mat"]
		if _render(slot, eye, e, px, env, base | bit(L_MAIN + 1)):
			mat.set_shader_parameter("tex", (_vp(slot)["vp"] as SubViewport).get_texture())
			mat.set_shader_parameter("use_tex", 1.0)
			mat.set_shader_parameter("tint", Vector3.ONE)
			slot += 1
			if i == head:
				active_chain = [str(e["id"])]
				# profondeurs 2..3 : la fenetre suivante vue depuis l'oeil virtuel
				var v := eye + (e["delta"] as Vector3)
				var cur := e
				for k in range(2, MAX_DEPTH + 1):
					var nx := by_id(str(cur.get("next", "")))
					if nx.is_empty():
						break
					var dq := _deep(k - 2)
					var qmi: MeshInstance3D = dq[0]; var qmat: ShaderMaterial = dq[1]
					_place_screen(qmi, qmat, nx)
					var pxk := clampf(_px(v, nx, main) / (1.0 + 0.6 * (k - 1)), 32.0, 768.0)
					if not _render(slot, v, nx, pxk, env, base | bit(L_MAIN + k)):
						break
					qmat.set_shader_parameter("tex", (_vp(slot)["vp"] as SubViewport).get_texture())
					qmat.set_shader_parameter("use_tex", 1.0)
					qmat.set_shader_parameter("tint", Vector3.ONE)
					qmi.visible = true
					used_deep = k - 1
					slot += 1
					active_chain.append(str(nx["id"]))
					v += nx["delta"] as Vector3
					cur = nx
				# coupure anticipee : au-dela de la profondeur 3, la porte suivante est sombre
				var last := by_id(str(cur.get("next", "")))
				if not last.is_empty() and active_chain.size() >= MAX_DEPTH:
					var cq := _deep(MAX_DEPTH - 1)
					_place_screen(cq[0], cq[1], last)
					(cq[1] as ShaderMaterial).set_shader_parameter("use_tex", 0.0)
					(cq[1] as ShaderMaterial).set_shader_parameter("tint", Vector3(0.02, 0.02, 0.018))
					(cq[0] as MeshInstance3D).visible = true
					used_deep = MAX_DEPTH
		else:
			_set_idle(e)
	for j in range(used_deep, _deep_q.size()):
		(_deep_q[j] as MeshInstance3D).visible = false
	for j in range(slot, _vps.size()):
		((_vps[j] as Dictionary)["vp"] as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED

# ------------------------------------------------------------------ franchissement
func _step_cross() -> void:
	var p: Vector3 = world.player.position
	if _pp == Vector3.INF or _pp.distance_to(p) > 3.0:
		_pp = p
		return
	for e: Dictionary in portals:
		var c := wpos(e)
		var n: Vector3 = e["n"]
		var a := (_pp - c).dot(n)
		var b := (p - c).dot(n)
		if a < 0.0 and b >= 0.0:
			var x := _pp.lerp(p, a / (a - b))
			var lat := (x - c).dot(e["r"] as Vector3)
			var eye_y := x.y + 0.72
			if absf(lat) <= float(e["w"]) * 0.5 + 0.08 and eye_y > c.y - float(e["h"]) * 0.5 - 0.2 and eye_y < c.y + float(e["h"]) * 0.5 + 0.6:
				var delta: Vector3 = e["delta"]
				crossings += 1
				last_cross = str(e["id"])
				if world.canon != null:
					world.canon._portal_warp(delta, e)
				else:
					world.player.position += delta
				_pp = world.player.position
				return
	_pp = p
