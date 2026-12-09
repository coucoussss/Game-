# CanonView.gd — construit la couche canon d'un chunk (data["canon"], core/CanonGen.gd) :
# sas coudes + volumes caches hors grille (salles plus grandes dedans, couloirs qui bouclent,
# Red Rooms, Roomception, boxes du Level 370, couloirs sombres de l'EXIT du L21), cloisons
# mobiles, dalles fragiles, seuils (vehicules, portes d'embarquement, train encastre,
# ascenseur a 382 boutons...), avant-postes humains, reperes colores, sons fantomes.
# Tout est rattache au ChunkView (meme repere local) ; CanonDirector anime le reste.
class_name BkrCanonView
extends RefCounted

const RES: float = 0.25
const G := preload("res://core/CanonGen.gd")

static var _mat_cache: Dictionary = {}

# feuillage (L16-ID) : vert sombre mouille, relief de bruit, eclaire des deux faces
static var _leaf_m: StandardMaterial3D = null
static var _leaf_sphere: SphereMesh = null
static func _leaf_mat() -> StandardMaterial3D:
	if _leaf_m == null:
		_leaf_m = StandardMaterial3D.new()
		_leaf_m.albedo_color = Color(0.16, 0.30, 0.11)
		_leaf_m.roughness = 0.62
		_leaf_m.normal_enabled = true
		var nt := NoiseTexture2D.new()
		nt.as_normal_map = true; nt.bump_strength = 6.0; nt.seamless = true
		var fn := FastNoiseLite.new(); fn.frequency = 0.09
		nt.noise = fn
		_leaf_m.normal_texture = nt
		_leaf_m.uv1_scale = Vector3(3, 3, 3)
		_leaf_m.backlight_enabled = true
		_leaf_m.backlight = Color(0.12, 0.22, 0.05)
	return _leaf_m

static var _rice_m: ShaderMaterial = null
# carte de feuillage : ~26 feuilles de riz fines et arquees par touffe (alpha), dessinees une fois
# au demarrage ; R = eclairement propre a chaque feuille, A = couverture
static func _rice_card_tex() -> ImageTexture:
	var W := 256
	var H := 512
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new(); rng.seed = 0x51CE
	for leaf in 40:
		var bx := W * 0.5 + rng.randf_range(-22.0, 22.0)
		var lean := rng.randf_range(-1.0, 1.0)
		var reach := rng.randf_range(0.62, 1.0)        # feuilles longues et courtes
		var droop := rng.randf_range(0.15, 0.55)       # la pointe retombe
		var wid := rng.randf_range(3.6, 5.4)
		var shade := rng.randf_range(0.70, 1.0)
		var steps := 140
		for s in steps:
			var t := float(s) / float(steps - 1)
			var y := H - 1 - t * reach * (H - 8)
			# arc : s'ecarte en montant puis la pointe s'incline
			var x := bx + lean * (t * 70.0 + pow(t, 2.2) * droop * 140.0)
			y += pow(t, 3.0) * droop * 90.0
			var half := wid * (1.0 - pow(t, 1.6)) + 0.35
			for dx in range(int(floor(x - half - 1)), int(ceil(x + half + 1))):
				if dx < 0 or dx >= W or y < 0 or y >= H:
					continue
				var cov := clampf(half + 0.5 - absf(float(dx) - x), 0.0, 1.0)
				if cov <= 0.0:
					continue
				var old := img.get_pixel(dx, int(y))
				# nervure centrale plus claire
				var vein := 1.0 + 0.12 * (1.0 - clampf(absf(float(dx) - x) / maxf(half, 0.5), 0.0, 1.0))
				img.set_pixel(dx, int(y), Color(maxf(old.r, shade * vein * 0.9), 0, 0, maxf(old.a, cov)))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

const RICE_SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
uniform sampler2D card : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 root_col = vec3(0.05, 0.09, 0.03);
uniform vec3 mid_col = vec3(0.11, 0.27, 0.04);
uniform vec3 tip_col = vec3(0.27, 0.46, 0.07);
varying float vh;
varying vec3 wpos;
void vertex() {
	vh = UV.y;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// vent : houle lente qui traverse la riziere + frisson rapide des pointes
	float gust = sin(TIME * 0.55 + wpos.x * 0.09 + wpos.z * 0.05) * 0.5 + 0.5;
	float sway = sin(TIME * 1.9 + wpos.x * 0.8 + wpos.z * 0.6) * (0.05 + 0.09 * gust)
		+ sin(TIME * 5.3 + wpos.x * 3.1) * 0.012;
	float bend = vh * vh;
	VERTEX.x += sway * bend;
	VERTEX.z += sway * 0.6 * bend;
	VERTEX.y -= abs(sway) * 0.25 * bend;
	// normales arrondies vers le ciel : eclairage doux de prairie, sans cartes noires
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.65));
}
void fragment() {
	vec4 t = texture(card, vec2(UV.x, 1.0 - UV.y));
	if (t.a < 0.3) { discard; }
	vec3 c = vh < 0.4 ? mix(root_col, mid_col, vh / 0.4) : mix(mid_col, tip_col, (vh - 0.4) / 0.6);
	c *= COLOR.rgb * (0.65 + 0.35 * t.r);
	// pointes jaunies (riz qui murit) selon la touffe
	c = mix(c, vec3(0.55, 0.52, 0.18), smoothstep(0.82, 1.0, vh) * COLOR.a * 0.6);
	ALBEDO = c;
	ROUGHNESS = 0.55;
	SPECULAR = 0.35;
	BACKLIGHT = c * 0.9;
	AO = mix(0.35, 1.0, smoothstep(0.0, 0.45, vh));
	AO_LIGHT_AFFECT = 0.6;
}
"""

static func _rice_mat() -> ShaderMaterial:
	if _rice_m == null:
		var sh := Shader.new()
		sh.code = RICE_SHADER
		_rice_m = ShaderMaterial.new()
		_rice_m.shader = sh
		_rice_m.set_shader_parameter("card", _rice_card_tex())
	return _rice_m

static var _paddy_water_m: StandardMaterial3D = null
static func _paddy_water_mat() -> StandardMaterial3D:
	if _paddy_water_m == null:
		_paddy_water_m = StandardMaterial3D.new()
		_paddy_water_m.albedo_color = Color(0.05, 0.06, 0.04, 0.88)
		_paddy_water_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_paddy_water_m.roughness = 0.02
		_paddy_water_m.metallic_specular = 0.75
	return _paddy_water_m

# casiere de riz : eau boueuse + touffes en rangees (3 lames croisees par touffe, un seul maillage)
static func _add_rice(ctx: Dictionary, pr: Dictionary) -> void:
	var cv: ChunkView = ctx["cv"]
	var x0 := float(pr["x"]); var z0 := float(pr["z"]); var w := float(pr["w"]); var d := float(pr["d"])
	var dep := float(pr["h"])
	var water := MeshInstance3D.new()
	var pm := PlaneMesh.new(); pm.size = Vector2(w, d)
	water.mesh = pm; water.material_override = _paddy_water_mat()
	water.position = Vector3(x0 + w * 0.5, -0.06, z0 + d * 0.5)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cv.add_child(water)
	var st: SurfaceTool = ctx["rice"]
	var rng := RandomNumberGenerator.new(); rng.seed = int(x0 * 733.0 + z0 * 157.0)
	var gap := 0.36
	var z := z0 + 0.25
	while z < z0 + d - 0.2:
		var x := x0 + 0.25 + rng.randf_range(0.0, 0.1)
		while x < x0 + w - 0.2:
			var base := Vector3(x + rng.randf_range(-0.05, 0.05), -dep, z + rng.randf_range(-0.05, 0.05))
			var hh := dep + rng.randf_range(0.75, 1.05)
			# teinte propre a la touffe (vigueur) ; alpha = maturite des pointes
			var vig := rng.randf_range(0.82, 1.12)
			var col := Color(vig * rng.randf_range(0.92, 1.06), vig, vig * rng.randf_range(0.85, 1.0), rng.randf_range(0.0, 0.55))
			# 3 cartes de feuillage croisees ; chacune porte ~26 feuilles fines (texture alpha)
			var a0 := rng.randf_range(0.0, PI)
			var half_w := rng.randf_range(0.26, 0.34)
			for k in 3:
				var a := a0 + float(k) * PI / 3.0 + rng.randf_range(-0.15, 0.15)
				var dv := Vector3(cos(a), 0, sin(a)) * half_w
				var n := Vector3(-sin(a), 0, cos(a))
				var lean := Vector3(rng.randf_range(-0.08, 0.08), 0, rng.randf_range(-0.08, 0.08))
				var top := Vector3(0, hh, 0) + lean
				var q := [[base - dv, Vector2(0, 0)], [base + dv, Vector2(1, 0)], [base + dv + top, Vector2(1, 1)],
					[base - dv, Vector2(0, 0)], [base + dv + top, Vector2(1, 1)], [base - dv + top, Vector2(0, 1)]]
				for v in q:
					st.set_color(col); st.set_normal(n); st.set_uv(v[1]); st.add_vertex(v[0])
			x += gap
		z += gap

# pile de vieux postes (1930-1990) : caisses bois/plastique, ecrans eteints, quelques-uns allumes
static func _add_tvstack(ctx: Dictionary, pr: Dictionary) -> void:
	var cv: ChunkView = ctx["cv"]
	var wox: float = ctx["wox"]; var woz: float = ctx["woz"]
	var p := Vector3(float(pr["x"]), float(pr.get("y0", 0.0)), float(pr["z"]))
	var yaw := float(pr.get("yaw", 0.0))
	var n := int(pr.get("n", 1))
	var rng := RandomNumberGenerator.new(); rng.seed = int(pr.get("seed", 1))
	var fwd := Vector3(0, 0, 1).rotated(Vector3.UP, yaw)
	var y := 0.0
	var lit := false
	for k in n:
		var wv := rng.randf_range(0.5, 0.85); var hv := rng.randf_range(0.38, 0.6); var dv := rng.randf_range(0.4, 0.55)
		var off := Vector3(rng.randf_range(-0.06, 0.06), 0, rng.randf_range(-0.05, 0.05))
		if bool(pr.get("warp", false)):
			off += Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.15, 0.15))
		var st: SurfaceTool = ctx["wood"] if rng.randf() < 0.5 else ctx["dark"]
		var c := p + off + Vector3(0, y + hv * 0.5, 0)
		cv._add_box_st(st, Vector3(wv, hv, dv), c, 0.6, wox, woz)
		var on := bool(pr.get("on", false)) and k == n - 1
		var scr := MeshInstance3D.new()
		var sb := BoxMesh.new(); sb.size = Vector3(wv * 0.72, hv * 0.7, 0.01)
		scr.mesh = sb
		if on:
			scr.material_override = _col_mat("tv_news" if bool(pr.get("news", false)) else "tv_snow",
				Color(0.85, 0.75, 0.55) if bool(pr.get("news", false)) else Color(0.75, 0.8, 0.85), 3.0)
			lit = true
		else:
			scr.material_override = _col_mat("tv_dead", Color(0.06, 0.07, 0.07), 0.0, 0.15)
		scr.position = c + fwd * (dv * 0.5 + 0.006)
		scr.rotation.y = yaw
		cv.add_child(scr)
		y += hv
	if bool(pr.get("col", true)):
		cv._add_col(Vector3(0.9, y, 0.9), p + Vector3(0, y * 0.5, 0))
	if lit:
		_light(ctx, p + Vector3(0, y - 0.2, 0) + fwd * 0.6, Color(0.8, 0.82, 0.9), 0.7, 4.5)

static var _poleng_m: StandardMaterial3D = null
static func _poleng_mat() -> StandardMaterial3D:
	if _poleng_m == null:
		var img := Image.create(8, 8, false, Image.FORMAT_RGB8)
		for y in 8:
			for x in 8:
				img.set_pixel(x, y, Color(0.92, 0.9, 0.86) if ((x / 2) + (y / 2)) % 2 == 0 else Color(0.06, 0.06, 0.06))
		_poleng_m = StandardMaterial3D.new()
		_poleng_m.albedo_texture = ImageTexture.create_from_image(img)
		_poleng_m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		_poleng_m.uv1_scale = Vector3(3, 1, 1)
		_poleng_m.roughness = 0.85
	return _poleng_m

static func _add_bush(ctx: Dictionary, p: Vector3, size: Vector3, seed_v: int) -> void:
	# touffe : 4 a 6 lobes deformes empiles dans un seul maillage par chunk
	if _leaf_sphere == null:
		_leaf_sphere = SphereMesh.new()
		_leaf_sphere.radial_segments = 10; _leaf_sphere.rings = 6
		_leaf_sphere.radius = 0.5; _leaf_sphere.height = 1.0
	var st: SurfaceTool = ctx["leaf"]
	var rng := RandomNumberGenerator.new(); rng.seed = seed_v
	var n := rng.randi_range(4, 6)
	for i in n:
		var off := Vector3(rng.randf_range(-0.38, 0.38) * size.x, rng.randf_range(0.25, 0.7) * size.y, rng.randf_range(-0.38, 0.38) * size.z)
		var sc := Vector3(size.x * rng.randf_range(0.45, 0.75), size.y * rng.randf_range(0.55, 0.9), size.z * rng.randf_range(0.5, 0.8))
		var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(sc)
		st.append_from(_leaf_sphere, 0, Transform3D(b, p + off))

static func _col_mat(key: String, c: Color, emit: float = 0.0, rough: float = 0.75) -> StandardMaterial3D:
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emit
	_mat_cache[key] = m
	return m

const TINTS := [Color(0.62, 0.12, 0.10), Color(0.95, 0.72, 0.15), Color(0.22, 0.36, 0.62), Color(0.25, 0.52, 0.28), Color(0.55, 0.30, 0.62), Color(0.85, 0.85, 0.82)]

# ------------------------------------------------------------------ point d'entree
static func build(cv: ChunkView, c: Dictionary, mats: BkrMaterials, laws: Laws, consumed: Dictionary) -> Dictionary:
	var out := {"pockets": [], "mutables": [], "lights": [], "thresholds": [], "fragile": [], "emitters": []}
	if c.is_empty():
		return out
	var wox := cv.position.x; var woz := cv.position.z
	var st_wall := cv._begin_st()
	var st_floor := cv._begin_st()
	var st_ceil := cv._begin_st()
	var st_trim := cv._begin_st()
	var st_lamp := cv._begin_st()
	var st_dark := cv._begin_st()
	var st_wood := cv._begin_st()
	var st_metal := cv._begin_st()
	var st_red := cv._begin_st()
	var st_leaf := cv._begin_st()
	var st_rice := cv._begin_st()
	var ctx := {"cv": cv, "wox": wox, "woz": woz, "mats": mats, "laws": laws, "out": out,
		"wall": st_wall, "floor": st_floor, "ceil": st_ceil, "trim": st_trim, "lamp": st_lamp,
		"dark": st_dark, "wood": st_wood, "metal": st_metal, "red": st_red, "leaf": st_leaf, "rice": st_rice, "consumed": consumed}
	for pk in c.get("pockets", []):
		_build_pocket(ctx, pk)
	for mu in c.get("mutables", []):
		out["mutables"].append(_build_mutable(ctx, mu))
	for fr in c.get("fragile", []):
		var fsz := Vector3(float(fr["s"]), 0.02, float(fr["s"]))
		cv._add_box_st(st_dark, fsz, Vector3(float(fr["x"]), 0.004, float(fr["z"])), 1.0, wox, woz)
		out["fragile"].append(fr)
	for th in c.get("thresholds", []):
		_build_threshold(ctx, th)
	for wf in c.get("wifi", []):
		# borne Wi-Fi stable (3-4 barres) : routeur pose au sol, LED verte
		var wp := Vector3(float(wf["x"]), 0.0, float(wf["z"]))
		cv._add_box_st(st_dark, Vector3(0.32, 0.06, 0.22), wp + Vector3(0, 0.03, 0), 1.0, wox, woz)
		for k in 2:
			cv._add_box_st(st_metal, Vector3(0.015, 0.22, 0.015), wp + Vector3(-0.1 + k * 0.2, 0.17, -0.08), 1.0, wox, woz)
		var led := MeshInstance3D.new()
		var lm := BoxMesh.new(); lm.size = Vector3(0.03, 0.012, 0.012)
		led.mesh = lm
		led.material_override = _col_mat("wifi_led", Color(0.2, 1.0, 0.35), 4.0)
		led.position = wp + Vector3(0.1, 0.065, 0.11)
		cv.add_child(led)
		var went: Dictionary = (wf as Dictionary).duplicate()
		went["kind"] = "wifi_router"
		went["pos"] = wp + Vector3(0, 0.4, 0)
		went["col"] = null
		cv.interactables.append(went)
	for op in c.get("outposts", []):
		_build_outpost(ctx, op)
	for pr in c.get("props", []):
		_build_prop(ctx, pr)
	for sg in c.get("signs", []):
		# panneau EXIT rouge lumineux au-dessus de la porte du sas (L21)
		var sp := _spos(Vector3(float(sg["x"]), 0.0, float(sg["z"])), int(sg["dir"]), 0.0, -G.SAS_V - G.SAS_T - 0.03, 2.32)
		var lbl := Label3D.new()
		lbl.text = str(sg["text"])
		lbl.font_size = 64; lbl.pixel_size = 0.004
		lbl.modulate = _named_col(str(sg["col"]))
		lbl.shaded = false
		lbl.position = sp
		lbl.rotation.y = atan2(-G._dir_vec(int(sg["dir"])).x, -G._dir_vec(int(sg["dir"])).y)
		lbl.double_sided = true
		cv.add_child(lbl)
		_light(ctx, sp + Vector3(0, -0.1, 0) - Vector3(G._dir_vec(int(sg["dir"])).x, 0, G._dir_vec(int(sg["dir"])).y) * 0.4, _named_col(str(sg["col"])), 0.9, 4.0)
	for cl in c.get("clights", []):
		_light(ctx, Vector3(float(cl["x"]), float(cl["y"]), float(cl["z"])), _named_col(str(cl["col"])), float(cl["e"]), float(cl["r"]))
	for em in c.get("emitters", []):
		out["emitters"].append(em)
		if bool(em.get("orb", false)):
			# orbe bleu du Level 54 (rumeur d'ocean)
			var orb := MeshInstance3D.new()
			var sm := SphereMesh.new(); sm.radius = 0.35; sm.height = 0.7
			orb.mesh = sm
			orb.material_override = _col_mat("orb", Color(0.25, 0.5, 1.0), 6.0)
			orb.position = Vector3(float(em["x"]), float(em["y"]), float(em["z"]))
			cv.add_child(orb)
			_light(ctx, orb.position, Color(0.3, 0.55, 1.0), 2.2, 9.0)
	cv._commit_st(st_wall, mats.wallpaper)
	cv._commit_st(st_floor, mats.carpet)
	cv._commit_st(st_ceil, mats.ceiling)
	cv._commit_st(st_trim, mats.baseboard)
	cv._commit_st(st_lamp, mats.panel_on)
	cv._commit_st(st_dark, mats.panel_dead)
	cv._commit_st(st_wood, mats.door_mat)
	cv._commit_st(st_metal, mats.fixture_frame)
	cv._commit_st(st_red, cv._tinted_wall(mats.wallpaper, Color(0.72, 0.10, 0.08), 0.92, "redroom"))
	cv._commit_st(st_leaf, _leaf_mat())
	cv._commit_st(st_rice, _rice_mat())
	return out

static func _named_col(n: String) -> Color:
	match n:
		"red": return Color(1.0, 0.12, 0.08)
		"blue": return Color(0.3, 0.5, 1.0)
		"green": return Color(0.3, 1.0, 0.45)
		"orange": return Color(1.0, 0.55, 0.15)
		"amber": return Color(1.0, 0.68, 0.32)
		"daylight": return Color(0.92, 1.0, 0.86)
		"lighthouse": return Color(1.0, 0.93, 0.70)
	return Color(1.0, 0.95, 0.85)

static func _light(ctx: Dictionary, pos: Vector3, col: Color, e: float, r: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = col
	l.light_energy = e
	l.omni_range = r
	l.shadow_enabled = false
	l.light_volumetric_fog_energy = 0.0
	l.visible = false
	(ctx["cv"] as Node3D).add_child(l)
	ctx["out"]["lights"].append({"light": l, "base_e": e})
	# budget lumieres (World._step_light_lod) + coupures (set_blackout_factor)
	(ctx["cv"] as ChunkView).steady_lights.append({"light": l, "bounce": null, "base_e": e})
	return l

# boite dans le repere d'un sas (u, v) -> repere local du chunk
static func _sbox(ctx: Dictionary, st: SurfaceTool, o: Vector3, dir: int, u0: float, u1: float, v0: float, v1: float, y0: float, h: float, col: bool = true) -> void:
	var a := G.sas_to_local(Vector2(o.x, o.z), dir, u0, v0)
	var b := G.sas_to_local(Vector2(o.x, o.z), dir, u1, v1)
	var mn := Vector2(minf(a.x, b.x), minf(a.y, b.y)); var mx := Vector2(maxf(a.x, b.x), maxf(a.y, b.y))
	var size := Vector3(mx.x - mn.x, h, mx.y - mn.y)
	if size.x < 0.005 or size.z < 0.005:
		return
	var center := Vector3((mn.x + mx.x) * 0.5, o.y + y0 + h * 0.5, (mn.y + mx.y) * 0.5)
	var m_ref: BkrMaterials = ctx["mats"]
	var uv_s := m_ref.floor_uv_scale if st == ctx["floor"] else (m_ref.ceil_uv_scale if st == ctx["ceil"] else (m_ref.wall_uv_scale if (st == ctx["wall"] or st == ctx["red"]) else 0.5))
	(ctx["cv"] as ChunkView)._add_box_st(st, size, center, uv_s, ctx["wox"], ctx["woz"])
	if col:
		(ctx["cv"] as ChunkView)._add_col(size, center)

static func _spos(o: Vector3, dir: int, u: float, v: float, y: float) -> Vector3:
	var q := G.sas_to_local(Vector2(o.x, o.z), dir, u, v)
	return Vector3(q.x, o.y + y, q.y)

# ------------------------------------------------------------------ sas coude
# left_open : ouverture du fond (copie cachee) ; door_open : porte d'entree (copie de surface)
static func _build_sas(ctx: Dictionary, o: Vector3, dir: int, left_open: bool, door_open: bool, st_w: SurfaceTool) -> void:
	var U := G.SAS_U; var V := G.SAS_V; var H := G.SAS_H; var T := G.SAS_T
	var dh := 2.12
	# sol + plafond
	_sbox(ctx, ctx["floor"], o, dir, -U, U, -V, V, 0.0, 0.03, false)
	_sbox(ctx, ctx["ceil"], o, dir, -U - T, U + T, -V - T, V + T, H, 0.08)
	if o.y > 1.0:
		_sbox(ctx, ctx["floor"], o, dir, -U - T, U + T, -V - T, V + T, -0.25, 0.25)   # dalle porteuse hors grille
	# mur avant (porte)
	_sbox(ctx, st_w, o, dir, -U - T, G.SAS_DOOR.x, -V - T, -V, 0.0, H)
	_sbox(ctx, st_w, o, dir, G.SAS_DOOR.y, U + T, -V - T, -V, 0.0, H)
	_sbox(ctx, st_w, o, dir, G.SAS_DOOR.x, G.SAS_DOOR.y, -V - T, -V, dh, H - dh)
	if not door_open:
		_sbox(ctx, st_w, o, dir, G.SAS_DOOR.x, G.SAS_DOOR.y, -V - T, -V, 0.0, dh)
	_sbox(ctx, ctx["trim"], o, dir, G.SAS_DOOR.x - 0.06, G.SAS_DOOR.x, -V - T - 0.02, -V + 0.02, 0.0, dh, false)
	_sbox(ctx, ctx["trim"], o, dir, G.SAS_DOOR.y, G.SAS_DOOR.y + 0.06, -V - T - 0.02, -V + 0.02, 0.0, dh, false)
	# mur arriere, mur droit
	_sbox(ctx, st_w, o, dir, -U - T, U + T, V, V + T, 0.0, H)
	_sbox(ctx, st_w, o, dir, U, U + T, -V, V, 0.0, H)
	# mur gauche (avec ou sans l'ouverture du fond)
	if left_open:
		_sbox(ctx, st_w, o, dir, -U - T, -U, -V, G.SAS_OPEN.x, 0.0, H)
		_sbox(ctx, st_w, o, dir, -U - T, -U, G.SAS_OPEN.y, V, 0.0, H)
		_sbox(ctx, st_w, o, dir, -U - T, -U, G.SAS_OPEN.x, G.SAS_OPEN.y, dh, H - dh)
	else:
		_sbox(ctx, st_w, o, dir, -U - T, -U, -V, V, 0.0, H)
	# chicanes A et B (epaisseur 0,1 m)
	_sbox(ctx, st_w, o, dir, G.SAS_A_U0, U, G.SAS_A_V - 0.05, G.SAS_A_V + 0.05, 0.0, H)
	_sbox(ctx, st_w, o, dir, -U, G.SAS_B_U1, G.SAS_B_V - 0.05, G.SAS_B_V + 0.05, 0.0, H)
	# plinthes
	for seg in [[-U, U, V - 0.02, V], [U - 0.02, U, -V, V], [G.SAS_A_U0, U, G.SAS_A_V - 0.07, G.SAS_A_V + 0.07], [-U, G.SAS_B_U1, G.SAS_B_V - 0.07, G.SAS_B_V + 0.07]]:
		_sbox(ctx, ctx["trim"], o, dir, seg[0], seg[1], seg[2], seg[3], 0.0, 0.08, false)
	# dalle lumineuse au centre (identique dans toutes les copies)
	_sbox(ctx, ctx["lamp"], o, dir, -0.3, 0.3, -0.3, 0.3, H - 0.02, 0.02, false)

static func _sas_lights(ctx: Dictionary, o: Vector3, dir: int, col: Color, e: float) -> void:
	_light(ctx, _spos(o, dir, 0.0, 0.0, G.SAS_H - 0.3), col, e, 4.5)
	_light(ctx, _spos(o, dir, 0.0, 1.1, G.SAS_H - 0.3), col, e * 0.6, 3.5)

# ------------------------------------------------------------------ volume cache (raster)
# open_rects : Rect2 dans le repere du sas ; bbox : Rect2 englobant (u_max = bord du sas)
static func _raster_room(ctx: Dictionary, o: Vector3, dir: int, open_rects: Array, bbox: Rect2, h: float, st_w: SurfaceTool) -> void:
	var nu := int(ceil(bbox.size.x / RES)); var nv := int(ceil(bbox.size.y / RES))
	var grid := PackedByteArray(); grid.resize(nu * nv); grid.fill(0)
	for rc: Rect2 in open_rects:
		var i0 := clampi(int(round((rc.position.x - bbox.position.x) / RES)), 0, nu)
		var i1 := clampi(int(round((rc.end.x - bbox.position.x) / RES)), 0, nu)
		var j0 := clampi(int(round((rc.position.y - bbox.position.y) / RES)), 0, nv)
		var j1 := clampi(int(round((rc.end.y - bbox.position.y) / RES)), 0, nv)
		for j in range(j0, j1):
			for i in range(i0, i1):
				grid[j * nu + i] = 1
	var used := PackedByteArray(); used.resize(nu * nv); used.fill(0)
	for j in nv:
		for i in nu:
			var k := j * nu + i
			if grid[k] == 1 or used[k] == 1:
				continue
			var w := 1
			while i + w < nu and grid[k + w] == 0 and used[k + w] == 0:
				w += 1
			var hh := 1
			var ok := true
			while j + hh < nv and ok:
				var row := (j + hh) * nu + i
				for q in w:
					if grid[row + q] == 1 or used[row + q] == 1:
						ok = false; break
				if ok:
					hh += 1
			for jj in hh:
				for q in w:
					used[(j + jj) * nu + i + q] = 1
			var u0 := bbox.position.x + i * RES; var v0 := bbox.position.y + j * RES
			_sbox(ctx, st_w, o, dir, u0, u0 + w * RES, v0, v0 + hh * RES, 0.0, h)
	# sol, plafond, dalle porteuse
	_sbox(ctx, ctx["floor"], o, dir, bbox.position.x, bbox.end.x, bbox.position.y, bbox.end.y, 0.0, 0.03, false)
	_sbox(ctx, ctx["floor"], o, dir, bbox.position.x, bbox.end.x, bbox.position.y, bbox.end.y, -0.25, 0.25)
	_sbox(ctx, ctx["ceil"], o, dir, bbox.position.x, bbox.end.x, bbox.position.y, bbox.end.y, h, 0.1)

# ------------------------------------------------------------------ poches
static func _build_pocket(ctx: Dictionary, pk: Dictionary) -> void:
	var typ := str(pk["type"])
	var dir := int(pk["dir"])
	var s0 := Vector3(float(pk["x"]), 0.0, float(pk["z"]))
	var py := float(pk["py"])
	var s1 := Vector3(s0.x, py, s0.z)
	var red := typ == "red"
	var st_w: SurfaceTool = ctx["red"] if red else ctx["wall"]
	var lcol := Color(1.0, 0.35, 0.3) if red else Color(1.0, 0.96, 0.86)
	var le := 0.0 if typ == "exit21" else (1.1 if red else 1.5)
	if typ in PORTAL_TYPES:
		# regles 10-11 : vrai portail dans l'encadrement (BkrPortals), pas de sas coude
		var pinfo := {"type": typ, "dir": dir, "s0": s0, "s1": s1, "py": py, "id": str(pk["id"]),
			"n": int(pk.get("n", 0)), "count": 0, "inner": Vector3.ZERO, "depth": 0, "mode": "portal", "portals": []}
		_build_portal_pocket(ctx, pk, s0, s1, dir, st_w, lcol, pinfo)
		ctx["out"]["pockets"].append(pinfo)
		return
	# copie de surface (porte ouverte, fond plein) + copie cachee (porte pleine, fond ouvert)
	_build_sas(ctx, s0, dir, false, true, st_w)
	_build_sas(ctx, s1, dir, true, false, st_w)
	if le > 0.0:
		_sas_lights(ctx, s0, dir, lcol, le)
		_sas_lights(ctx, s1, dir, lcol, le)
	var info := {"type": typ, "dir": dir, "s0": s0, "s1": s1, "py": py, "id": str(pk["id"]),
		"n": int(pk.get("n", 0)), "count": 0, "inner": Vector3.ZERO, "depth": 0}
	var U := G.SAS_U + G.SAS_T   # 1.62 : face exterieure du mur gauche
	var passage := Rect2(-U - 0.25, G.SAS_OPEN.x, 0.25, G.SAS_OPEN.y - G.SAS_OPEN.x)
	var mats: BkrMaterials = ctx["mats"]
	match typ:
		"bigger", "exit21", "box370", "l333", "furtive":
			var L := float(pk.get("len", 10.0)); var W := float(pk.get("wid", 8.0)); var H := float(pk.get("h", 3.0))
			var vc := 1.1
			var room := Rect2(-U - 0.25 - L, vc - W * 0.5, L, W)
			var bbox := Rect2(room.position.x - 0.25, room.position.y - 0.25, L + 0.5, W + 0.5)
			bbox = bbox.merge(Rect2(-U - 0.25, bbox.position.y, 0.25, bbox.size.y))
			_raster_room(ctx, s1, dir, [room, passage], bbox, H, st_w)
			info["room"] = room
			# eclairage : grille de dalles tous les ~4 m (aucune lumiere derriere l'EXIT du L21)
			if typ != "exit21":
				var nx := maxi(1, int(L / 4.2)); var nz := maxi(1, int(W / 4.2))
				for i in nx:
					for j in nz:
						var u := room.position.x + (i + 0.5) * L / nx
						var v := room.position.y + (j + 0.5) * W / nz
						_sbox(ctx, ctx["lamp"], s1, dir, u - 0.3, u + 0.3, v - 0.3, v + 0.3, H - 0.02, 0.02, false)
						if (i + j) % 2 == 0 or nx * nz <= 4:
							_light(ctx, _spos(s1, dir, u, v, H - 0.35), lcol, 1.6, 7.5)
			# ameublement selon le type
			var rr := Rng.new(str(pk["id"]).hash())
			if typ == "box370":
				for k in int(L / 2.2):
					var u2 := room.position.x + 1.0 + k * 2.2
					_sbox(ctx, ctx["metal"], s1, dir, u2 - 0.5, u2 + 0.5, room.position.y + 0.1, room.position.y + 0.6, 0.0, rr.range_f(1.0, 2.4))
				_light(ctx, _spos(s1, dir, room.get_center().x, room.get_center().y, H - 0.4), Color(0.85, 0.95, 1.0), 1.3, 9.0)
			elif typ == "bigger" or typ == "furtive":
				for k in rr.range_i(2, 6):
					var u3 := rr.range_f(room.position.x + 1.5, room.end.x - 1.5)
					var v3 := rr.range_f(room.position.y + 1.5, room.end.y - 1.5)
					if rr.chance(0.5):
						_sbox(ctx, ctx["wood"], s1, dir, u3 - 0.8, u3 + 0.8, v3 - 0.4, v3 + 0.4, 0.72, 0.05)
						_sbox(ctx, ctx["metal"], s1, dir, u3 - 0.75, u3 - 0.7, v3 - 0.35, v3 + 0.35, 0.0, 0.72)
						_sbox(ctx, ctx["metal"], s1, dir, u3 + 0.7, u3 + 0.75, v3 - 0.35, v3 + 0.35, 0.0, 0.72)
					else:
						_sbox(ctx, st_w, s1, dir, u3 - 1.2, u3 + 1.2, v3 - 0.05, v3 + 0.05, 0.0, 1.6)   # cloisonnette
			elif typ == "exit21":
				var k2 := 0
				for kind in pk.get("loot", []):
					var lid := "%s_l%d" % [str(pk["id"]), k2]
					k2 += 1
					if (ctx["consumed"] as Dictionary).has(lid):
						continue
					var lp := _spos(s1, dir, rr.range_f(room.position.x + 1.0, room.end.x - 1.0), rr.range_f(room.position.y + 1.0, room.end.y - 1.0), 0.0)
					_loot(ctx, lp, str(kind), lid)
			elif typ == "l333":
				# la piece contient un placard identique : y entrer ramene a l'entree (recursion)
				var ic := Vector2(room.get_center().x - 1.0, room.get_center().y)
				var s2l := G.sas_to_local(Vector2(s1.x, s1.z), dir, ic.x, ic.y)
				var s2 := Vector3(s2l.x, py, s2l.y)
				_build_sas(ctx, s2, dir, false, true, st_w)
				_sas_lights(ctx, s2, dir, lcol, le)
				info["inner"] = s2
		"loop", "red":
			var seg := float(pk.get("seg", 7.0)); var step := float(pk.get("step", 3.2))
			var periods := int(pk.get("periods", 6))
			var hw := 0.75
			var o0 := Vector2(-U - 0.25, 0.95)
			var rects: Array = [passage]
			var mn := Vector2(INF, INF); var mx := Vector2(-INF, -INF)
			for k in periods:
				var ok := o0 + Vector2(-k * seg, k * step)
				var hrc := Rect2(ok.x - seg - hw, ok.y - hw, seg + hw, 2.0 * hw)
				var vrc := Rect2(ok.x - seg - hw, ok.y - hw, 2.0 * hw, step + 2.0 * hw)
				rects.append(hrc)
				if k < periods - 1:
					rects.append(vrc)
				if red:
					# alcove en cul-de-sac (les cinq espaces des Red Rooms)
					var mid := ok.x - seg * 0.5
					rects.append(Rect2(mid - 1.0, ok.y - hw - 2.0, 2.0, 2.0))
				for rc: Rect2 in [hrc, vrc]:
					mn = Vector2(minf(mn.x, rc.position.x), minf(mn.y, rc.position.y - 2.2))
					mx = Vector2(maxf(mx.x, rc.end.x), maxf(mx.y, rc.end.y))
				# dalle par segment (identique a chaque periode)
				var lu := ok.x - seg * 0.5; var lv := ok.y
				_sbox(ctx, ctx["lamp"], s1, dir, lu - 0.3, lu + 0.3, lv - 0.3, lv + 0.3, laws_h(ctx) - 0.02, 0.02, false)
				_light(ctx, _spos(s1, dir, lu, lv, laws_h(ctx) - 0.35), lcol, 1.3, 6.5)
			var bbox2 := Rect2(mn - Vector2(0.25, 0.25), mx - mn + Vector2(0.5, 0.5))
			bbox2 = Rect2(bbox2.position, Vector2(-U - bbox2.position.x, bbox2.size.y))
			_raster_room(ctx, s1, dir, rects, bbox2, laws_h(ctx), st_w)
			info["seg"] = seg; info["step"] = step; info["o0"] = o0; info["hw"] = hw
			# porte au bout du dernier segment : ne s'ouvre qu'apres N passages
			var oe := o0 + Vector2(-(periods - 1) * seg, (periods - 1) * step)
			var ue := oe.x - seg - hw
			_sbox(ctx, ctx["wood"], s1, dir, ue, ue + 0.05, oe.y - 0.55, oe.y + 0.55, 0.0, 2.1, false)
			_sbox(ctx, ctx["trim"], s1, dir, ue, ue + 0.07, oe.y - 0.62, oe.y - 0.55, 0.0, 2.16, false)
			_sbox(ctx, ctx["trim"], s1, dir, ue, ue + 0.07, oe.y + 0.55, oe.y + 0.62, 0.0, 2.16, false)
			(ctx["cv"] as ChunkView).interactables.append({"kind": "canon_loop_exit", "id": str(pk["id"]) + "_exit",
				"pos": _spos(s1, dir, ue + 0.6, oe.y, 1.0), "node": null, "col": null, "open": false, "pocket": info, "cv": ctx["cv"]})
		"homothetic":
			_build_homothetic(ctx, pk, s1, dir, st_w, lcol, info)
	ctx["out"]["pockets"].append(info)

# ------------------------------------------------------------------ portails (regles 10-11)
const PORTAL_TYPES := ["bigger", "box370", "l333"]
const DOOR_H: float = 2.12

# placard de surface : boite de 3,24 x 3,44 m, porte ouverte (l'ecran du portail la remplit)
static func _build_closet(ctx: Dictionary, o: Vector3, dir: int, st_w: SurfaceTool) -> void:
	var U := G.SAS_U; var V := G.SAS_V; var H := G.SAS_H; var T := G.SAS_T
	_sbox(ctx, ctx["floor"], o, dir, -U, U, -V, V, 0.0, 0.03, false)
	_sbox(ctx, ctx["ceil"], o, dir, -U - T, U + T, -V - T, V + T, H, 0.08)
	_door_wall(ctx, o, dir, st_w, -U - T, U + T, H)
	_sbox(ctx, st_w, o, dir, -U - T, U + T, V, V + T, 0.0, H)
	_sbox(ctx, st_w, o, dir, U, U + T, -V, V, 0.0, H)
	_sbox(ctx, st_w, o, dir, -U - T, -U, -V, V, 0.0, H)

# mur de porte (identique dans toutes les copies : la couture est invisible)
static func _door_wall(ctx: Dictionary, o: Vector3, dir: int, st_w: SurfaceTool, u0: float, u1: float, H: float) -> void:
	var V := G.SAS_V; var T := G.SAS_T
	_sbox(ctx, st_w, o, dir, u0, G.SAS_DOOR.x, -V - T, -V, 0.0, H)
	_sbox(ctx, st_w, o, dir, G.SAS_DOOR.y, u1, -V - T, -V, 0.0, H)
	_sbox(ctx, st_w, o, dir, G.SAS_DOOR.x, G.SAS_DOOR.y, -V - T, -V, DOOR_H, H - DOOR_H)
	_sbox(ctx, ctx["trim"], o, dir, G.SAS_DOOR.x - 0.06, G.SAS_DOOR.x, -V - T - 0.02, -V + 0.02, 0.0, DOOR_H, false)
	_sbox(ctx, ctx["trim"], o, dir, G.SAS_DOOR.y, G.SAS_DOOR.y + 0.06, -V - T - 0.02, -V + 0.02, 0.0, DOOR_H, false)
	_sbox(ctx, ctx["trim"], o, dir, G.SAS_DOOR.x - 0.06, G.SAS_DOOR.y + 0.06, -V - T - 0.02, -V + 0.02, DOOR_H, 0.06, false)

# descripteur de portail : plan exterieur de la porte de o, vers la destination (n), translation
static func _portal_desc(id: String, o: Vector3, dir: int, inward: bool, delta: Vector3, nxt: String, col: Color) -> Dictionary:
	var f := G._dir_vec(dir)
	var n := Vector3(f.x, 0.0, f.y) * (1.0 if inward else -1.0)
	return {"id": id, "lc": _spos(o, dir, 0.0, -G.SAS_V - G.SAS_T, DOOR_H * 0.5), "n": n, "r": n.cross(Vector3.UP),
		"w": G.SAS_DOOR.y - G.SAS_DOOR.x, "h": DOOR_H, "delta": delta, "next": nxt, "col": col}

static func _build_portal_pocket(ctx: Dictionary, pk: Dictionary, s0: Vector3, s1: Vector3, dir: int, st_w: SurfaceTool, lcol: Color, info: Dictionary) -> void:
	var typ := str(pk["type"])
	var U := G.SAS_U; var V := G.SAS_V; var T := G.SAS_T; var H := G.SAS_H
	var L := float(pk.get("len", 10.0)); var W := maxf(float(pk.get("wid", 8.0)), 2.0 * U)
	var Hr := maxf(float(pk.get("h", 3.0)), H)
	var id := str(pk["id"])
	# surface : un simple placard
	_build_closet(ctx, s0, dir, st_w)
	# cache : la meme porte, puis la salle (u in [-W/2, W/2], v in [-V, -V+L])
	var hw := W * 0.5
	var room := Rect2(-hw, -V, W, L)
	info["room"] = room
	_door_wall(ctx, s1, dir, st_w, -U - T, U + T, H)
	if hw + T > U + T:
		_sbox(ctx, st_w, s1, dir, -hw - T, -U - T, -V - T, -V, 0.0, Hr)
		_sbox(ctx, st_w, s1, dir, U + T, hw + T, -V - T, -V, 0.0, Hr)
	if Hr > H:
		_sbox(ctx, st_w, s1, dir, -U - T, U + T, -V - T, -V, H, Hr - H)
	_sbox(ctx, st_w, s1, dir, -hw - T, -hw, -V, -V + L, 0.0, Hr)
	_sbox(ctx, st_w, s1, dir, hw, hw + T, -V, -V + L, 0.0, Hr)
	_sbox(ctx, st_w, s1, dir, -hw - T, hw + T, -V + L, -V + L + T, 0.0, Hr)
	# sol (dessus a 0 comme le sol du niveau, + parvis sous la porte) et plafond
	_sbox(ctx, ctx["floor"], s1, dir, -hw, hw, -V - T - 0.6, -V + L, -0.25, 0.25)
	_sbox(ctx, ctx["ceil"], s1, dir, -hw - T, hw + T, -V - T, -V + L + T, Hr, 0.1)
	for seg in [[-hw, hw, -V + L - 0.02, -V + L], [-hw, -hw + 0.02, -V, -V + L], [hw - 0.02, hw, -V, -V + L]]:
		_sbox(ctx, ctx["trim"], s1, dir, seg[0], seg[1], seg[2], seg[3], 0.0, 0.08, false)
	# eclairage : grille de dalles tous les ~4 m
	var nx := maxi(1, int(W / 4.2)); var nz := maxi(1, int(L / 4.2))
	for i in nx:
		for j in nz:
			var u := room.position.x + (i + 0.5) * W / nx
			var v := room.position.y + (j + 0.5) * L / nz
			_sbox(ctx, ctx["lamp"], s1, dir, u - 0.3, u + 0.3, v - 0.3, v + 0.3, Hr - 0.02, 0.02, false)
			if (i + j) % 2 == 0 or nx * nz <= 4:
				_light(ctx, _spos(s1, dir, u, v, Hr - 0.35), lcol, 1.6, 7.5)
	var rr := Rng.new(id.hash())
	if typ == "box370":
		# Level 370 : box de 3 m qui s'enfonce sur 15 m, etageres metalliques
		for k in int(L / 2.2):
			var v2 := room.position.y + 1.0 + k * 2.2
			_sbox(ctx, ctx["metal"], s1, dir, room.position.x + 0.1, room.position.x + 0.6, v2 - 0.5, v2 + 0.5, 0.0, rr.range_f(1.0, 2.4))
		_light(ctx, _spos(s1, dir, 0.0, room.get_center().y, Hr - 0.4), Color(0.85, 0.95, 1.0), 1.3, 9.0)
	elif typ == "bigger":
		for k in rr.range_i(2, 6):
			var u3 := rr.range_f(room.position.x + 1.5, room.end.x - 1.5)
			var v3 := rr.range_f(room.position.y + 2.5, room.end.y - 1.5)
			if absf(u3) < 1.2 and v3 < room.position.y + 3.5:
				continue   # l'entree reste degagee
			if rr.chance(0.5):
				_sbox(ctx, ctx["wood"], s1, dir, u3 - 0.8, u3 + 0.8, v3 - 0.4, v3 + 0.4, 0.72, 0.05)
				_sbox(ctx, ctx["metal"], s1, dir, u3 - 0.75, u3 - 0.7, v3 - 0.35, v3 + 0.35, 0.0, 0.72)
				_sbox(ctx, ctx["metal"], s1, dir, u3 + 0.7, u3 + 0.75, v3 - 0.35, v3 + 0.35, 0.0, 0.72)
			else:
				_sbox(ctx, st_w, s1, dir, u3 - 1.2, u3 + 1.2, v3 - 0.05, v3 + 0.05, 0.0, 1.6)   # cloisonnette
	var idle := Color(lcol.r * 0.42, lcol.g * 0.40, lcol.b * 0.34)
	var inner_id := ""
	if typ == "l333":
		# Roomception : la salle contient le meme placard ; sa porte montre la salle depuis
		# l'entree, qui contient le placard... (recursion 3, puis coupure)
		var vc := room.position.y + L * 0.62
		var s2l := G.sas_to_local(Vector2(s1.x, s1.z), dir, 0.0, vc)
		var s2 := Vector3(s2l.x, s1.y, s2l.y)
		_build_closet(ctx, s2, dir, st_w)
		info["inner"] = s2
		inner_id = id + "_in"
		info["portals"].append(_portal_desc(inner_id, s2, dir, true, s1 - s2, inner_id, idle))
	info["portals"].append(_portal_desc(id + "_a", s0, dir, true, s1 - s0, inner_id, idle))
	info["portals"].append(_portal_desc(id + "_b", s1, dir, false, s0 - s1, "", Color(0.22, 0.20, 0.15)))

# Couloir homothetique (regle 17, style Kane Pixels) : N = 5-8 travees ; longueur, largeur et
# hauteur de chaque travee = 0,88 x celles de la precedente. Le couloir se resserre jusqu'a
# une porte minuscule, impossible a franchir : on fait demi-tour.
static func _build_homothetic(ctx: Dictionary, pk: Dictionary, s1: Vector3, dir: int, st_w: SurfaceTool, lcol: Color, info: Dictionary) -> void:
	var U := G.SAS_U + G.SAS_T
	var ratio := float(pk.get("ratio", 0.88))
	var ns := int(pk.get("spans", 6))
	var Ls := float(pk.get("l0", 3.6)); var Ws := float(pk.get("w0", 3.0)); var Hs := float(pk.get("h0", 3.0))
	var vc := 1.1
	var t := 0.12
	var u := -U - 0.25
	# mur d'entree autour de l'ouverture du sas
	var ve0 := vc - Ws * 0.5; var ve1 := vc + Ws * 0.5
	_sbox(ctx, st_w, s1, dir, u, -U, ve0 - t, G.SAS_OPEN.x, 0.0, Hs)
	_sbox(ctx, st_w, s1, dir, u, -U, G.SAS_OPEN.y, ve1 + t, 0.0, Hs)
	_sbox(ctx, st_w, s1, dir, u, -U, G.SAS_OPEN.x, G.SAS_OPEN.y, G.SAS_H, maxf(0.05, Hs - G.SAS_H))
	var spans: Array = []
	var pW := Ws; var pH := Hs
	for i in ns:
		var L := Ls * pow(ratio, i); var W := Ws * pow(ratio, i); var H := Hs * pow(ratio, i)
		var v0 := vc - W * 0.5; var v1 := vc + W * 0.5
		var ua := u - L
		# sol, plafond, murs lateraux
		_sbox(ctx, ctx["floor"], s1, dir, ua, u, v0 - t, v1 + t, -0.25, 0.25)
		_sbox(ctx, ctx["floor"], s1, dir, ua, u, v0, v1, 0.0, 0.03, false)
		_sbox(ctx, ctx["ceil"], s1, dir, ua, u, v0 - t, v1 + t, H, 0.1)
		_sbox(ctx, st_w, s1, dir, ua, u, v0 - t, v0, 0.0, H)
		_sbox(ctx, st_w, s1, dir, ua, u, v1, v1 + t, 0.0, H)
		if i > 0:
			# cadre de reduction entre la travee precedente et celle-ci
			var pv0 := vc - pW * 0.5; var pv1 := vc + pW * 0.5
			_sbox(ctx, st_w, s1, dir, u - t, u, pv0, v0, 0.0, pH)
			_sbox(ctx, st_w, s1, dir, u - t, u, v1, pv1, 0.0, pH)
			_sbox(ctx, st_w, s1, dir, u - t, u, v0, v1, H, pH - H)
		# une dalle lumineuse par travee, a l'echelle
		var lu := u - L * 0.5
		var lh := 0.3 * pow(ratio, i)
		_sbox(ctx, ctx["lamp"], s1, dir, lu - lh, lu + lh, vc - lh, vc + lh, H - 0.02, 0.02, false)
		if i % 2 == 0:
			_light(ctx, _spos(s1, dir, lu, vc, H - 0.3 * pow(ratio, i)), lcol, 1.3 * pow(ratio, i), 6.0 * pow(ratio, i))
		spans.append({"u0": ua, "u1": u, "w": W, "h": H, "l": L})
		u = ua
		pW = W; pH = H
	# mur du fond et porte minuscule a l'echelle de la derniere travee
	_sbox(ctx, st_w, s1, dir, u - t, u, vc - pW * 0.5 - t, vc + pW * 0.5 + t, 0.0, pH)
	var k := pow(ratio, ns - 1)
	_sbox(ctx, ctx["wood"], s1, dir, u, u + 0.04, vc - 0.45 * k, vc + 0.45 * k, 0.0, 2.05 * k, false)
	info["spans"] = spans
	info["ratio"] = ratio

static func laws_h(ctx: Dictionary) -> float:
	return clampf((ctx["laws"] as Laws).ceiling_height, 2.6, 3.4)

static func _loot(ctx: Dictionary, p: Vector3, kind: String, id: String) -> void:
	var cv: ChunkView = ctx["cv"]
	var root := Node3D.new()
	root.position = p
	cv.add_child(root)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = Vector3(0.22, 0.16, 0.16)
	mi.mesh = bm
	mi.material_override = _col_mat("loot_" + kind, Color(0.9, 0.55, 0.2) if kind == "firesalt" else Color(0.7, 0.75, 0.85), 0.6)
	mi.position = Vector3(0, 0.08, 0)
	root.add_child(mi)
	cv.interactables.append({"kind": kind, "id": id, "pos": p + Vector3(0, 0.25, 0), "node": root, "col": null, "open": false})

# ------------------------------------------------------------------ cloisons mobiles
static func _build_mutable(ctx: Dictionary, mu: Dictionary) -> Dictionary:
	var cv: ChunkView = ctx["cv"]
	var mats: BkrMaterials = ctx["mats"]
	var h := minf(cv._h_at(float(mu["x"]), float(mu["z"])), 4.0)
	var body := StaticBody3D.new()
	body.position = Vector3(float(mu["x"]), h * 0.5, float(mu["z"]))
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new(); bs.size = Vector3(float(mu["w"]), h, float(mu["d"]))
	cs.shape = bs
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = bs.size
	mi.mesh = bm
	mi.material_override = mats.wallpaper
	body.add_child(mi)
	cv.add_child(body)
	var on := bool(mu.get("on", true))
	body.visible = on
	cs.disabled = not on
	return {"body": body, "shape": cs, "on": on, "id": str(mu["id"])}

# ------------------------------------------------------------------ seuils
static func _build_threshold(ctx: Dictionary, th: Dictionary) -> void:
	var cv: ChunkView = ctx["cv"]
	var wox: float = ctx["wox"]; var woz: float = ctx["woz"]
	var kind := str(th["kind"])
	var p := Vector3(float(th["x"]), float(th.get("y", 0.0)), float(th["z"]))
	var yaw := float(th.get("yaw", 0.0))
	var w := float(th["w"]); var d := float(th["d"])
	var rot_x := absf(sin(yaw)) > 0.5
	var sz := Vector3(d, 0, w) if rot_x else Vector3(w, 0, d)
	var ipos := p + Vector3(0, 1.0, 0)
	var vis_node: Node3D = null
	match kind:
		"ambulance", "humvee", "hearse", "car_sit":
			var c0: Color = {"ambulance": Color(0.92, 0.92, 0.9), "humvee": Color(0.36, 0.38, 0.26), "hearse": Color(0.06, 0.06, 0.07), "car_sit": Color(0.42, 0.12, 0.10)}[kind]
			_vehicle(ctx, p, sz, c0, kind, yaw)
		"building", "gate", "elevator", "train", "brick_wall", "sewer_window", "window_back", "hub_door", "teak10", "alley10":
			# facade / portique avec porte, panneau et numero
			var fh := 3.4 if kind in ["building", "gate"] else (2.6 if kind != "train" else 3.2)
			var mat_st: SurfaceTool = ctx["metal"] if kind in ["elevator", "train", "gate"] else ctx["wall"]
			if kind == "brick_wall":
				mat_st = ctx["red"]
			cv._add_box_st(mat_st, Vector3(sz.x, fh, sz.z), p + Vector3(0, fh * 0.5, 0), 0.5, wox, woz)
			cv._add_col(Vector3(sz.x, fh, sz.z), p + Vector3(0, fh * 0.5, 0))
			var face := Vector3(0, 0, sz.z * 0.5 + 0.02) if not rot_x else Vector3(sz.x * 0.5 + 0.02, 0, 0)
			var dsz := Vector3(1.2, 2.1, 0.04) if not rot_x else Vector3(0.04, 2.1, 1.2)
			if kind in ["sewer_window", "window_back"]:
				dsz = Vector3(1.1, 0.9, 0.04) if not rot_x else Vector3(0.04, 0.9, 1.1)
				if kind == "window_back":
					# noeud separe : la fenetre d'arrivee du L188 doit pouvoir disparaitre
					var wmi := MeshInstance3D.new()
					var wbm := BoxMesh.new(); wbm.size = dsz
					wmi.mesh = wbm
					wmi.material_override = (ctx["mats"] as BkrMaterials).panel_on
					wmi.position = p + face + Vector3(0, 1.45, 0)
					cv.add_child(wmi)
					vis_node = wmi
				else:
					cv._add_box_st(ctx["lamp"], dsz, p + face + Vector3(0, 1.45, 0), 0.5, wox, woz)
				ipos = p + face * 2.0 + Vector3(0, 1.4, 0)
			elif kind == "train":
				# wagon a moitie encastre dans le mur (Level 54 -> L61)
				cv._add_box_st(ctx["dark"], dsz * Vector3(1.6, 0.6, 1.0), p + face + Vector3(0, 1.6, 0), 0.5, wox, woz)
				ipos = p + face * 2.0 + Vector3(0, 1.0, 0)
			elif kind == "hub_door":
				# noeud separe : la porte du Hub disparait apres la traversee (despawnOnExit)
				var hmi := MeshInstance3D.new()
				var hbm := BoxMesh.new(); hbm.size = dsz
				hmi.mesh = hbm
				hmi.material_override = _col_mat("hub_door", Color(0.34, 0.21, 0.12), 0.0, 0.6)
				hmi.position = p + face + Vector3(0, 1.05, 0)
				cv.add_child(hmi)
				vis_node = hmi
				ipos = p + face * 2.0 + Vector3(0, 1.0, 0)
			else:
				cv._add_box_st(ctx["wood"] if kind != "elevator" else ctx["dark"], dsz, p + face + Vector3(0, 1.05, 0), 0.5, wox, woz)
				ipos = p + face * 2.0 + Vector3(0, 1.0, 0)
			_label(cv, str(th["label"]), p + face * 1.05 + Vector3(0, fh - 0.45, 0), yaw if not rot_x else yaw, Color(0.9, 0.85, 0.7) if kind != "gate" else Color(1, 0.8, 0.2))
			if kind == "gate":
				_light(ctx, p + face * 2.0 + Vector3(0, 3.0, 0), Color(1.0, 0.85, 0.6), 1.2, 6.0)
		"grate":
			cv._add_box_st(ctx["metal"], Vector3(1.2, 0.03, 1.2), p + Vector3(0, 0.015, 0), 1.0, wox, woz)
			ipos = p + Vector3(0, 0.4, 0)
			_label(cv, str(th["label"]), p + Vector3(0, 0.05, 0.9), 0.0, Color(0.8, 0.8, 0.75))
		"ceiling_door":
			var ch := cv._h_at(p.x, p.z)
			cv._add_box_st(ctx["wood"], Vector3(1.0, 0.05, 2.0), p + Vector3(0, ch - 0.03, 0), 0.5, wox, woz)
			ipos = p + Vector3(0, 1.4, 0)
		"ladder":
			for k in 9:
				cv._add_box_st(ctx["metal"], Vector3(0.5, 0.03, 0.03), p + Vector3(0, 0.3 + k * 0.3, 0.0), 1.0, wox, woz)
			cv._add_box_st(ctx["metal"], Vector3(0.03, 3.0, 0.03), p + Vector3(-0.25, 1.5, 0), 1.0, wox, woz)
			cv._add_box_st(ctx["metal"], Vector3(0.03, 3.0, 0.03), p + Vector3(0.25, 1.5, 0), 1.0, wox, woz)
			ipos = p + Vector3(0, 1.2, 0.5)
		"voidstone":
			cv._add_box_st(ctx["dark"], Vector3(0.7, 1.2, 0.08), p + Vector3(0, 0.9, 0), 1.0, wox, woz)
			ipos = p + Vector3(0, 1.0, 0.4)
		"sleep":
			cv._add_box_st(ctx["wood"], Vector3(sz.x, 0.45, sz.z), p + Vector3(0, 0.22, 0), 0.5, wox, woz)
			cv._add_col(Vector3(sz.x, 0.45, sz.z), p + Vector3(0, 0.22, 0))
			ipos = p + Vector3(0, 0.8, 0)
		"poster":
			# affiche de recrutement militaire (no-clip stable L11 -> L49) sur un panneau
			cv._add_box_st(ctx["metal"], Vector3(0.06, 2.0, 0.06), p + Vector3(0, 1.0, 0), 1.0, wox, woz)
			var pmi := MeshInstance3D.new()
			var pm := BoxMesh.new(); pm.size = Vector3(0.75, 1.05, 0.02)
			pmi.mesh = pm
			pmi.material_override = _col_mat("poster", Color(0.62, 0.55, 0.38), 0.15, 0.8)
			pmi.position = p + Vector3(0, 1.55, 0.05)
			pmi.rotation.y = yaw
			cv.add_child(pmi)
			_label(cv, "I WANT YOU", p + Vector3(0, 1.9, 0.07), yaw, Color(0.7, 0.12, 0.1))
			ipos = p + Vector3(0, 1.4, 0.5)
		"ricefield":
			# L17-ID : grand tableau de riziere en terrasses (toucher -> Land of Earth)
			var fr := MeshInstance3D.new()
			var fbm := BoxMesh.new(); fbm.size = Vector3(1.5, 1.0, 0.06)
			fr.mesh = fbm; fr.material_override = _col_mat("rice_frame", Color(0.30, 0.18, 0.08), 0.0, 0.5)
			fr.position = p + Vector3(0, 1.55, 0); fr.rotation.y = yaw
			cv.add_child(fr)
			for band in 5:
				var bd := MeshInstance3D.new()
				var bbm := BoxMesh.new(); bbm.size = Vector3(1.36, 0.17, 0.02)
				bd.mesh = bbm
				bd.material_override = _col_mat("rice%d" % (band % 2), [Color(0.42, 0.66, 0.22), Color(0.58, 0.76, 0.28)][band % 2], 0.08, 0.8)
				bd.position = p + Vector3(0, 1.17 + band * 0.18, 0) + Vector3(0, 0, 0.035).rotated(Vector3.UP, yaw)
				bd.rotation.y = yaw
				cv.add_child(bd)
			ipos = p + Vector3(0, 1.4, 0) + Vector3(0, 0, 0.5).rotated(Vector3.UP, yaw)
		"well14":
			# vieux puits de pierre (-> 10-ID)
			var stone := _col_mat("well_stone", Color(0.42, 0.40, 0.36), 0.0, 0.95)
			for k in 10:
				var a := float(k) * TAU / 10.0
				var bk := MeshInstance3D.new()
				var bkm := BoxMesh.new(); bkm.size = Vector3(0.5, 0.75, 0.22)
				bk.mesh = bkm; bk.material_override = stone
				bk.position = p + Vector3(cos(a) * 0.72, 0.37, sin(a) * 0.72); bk.rotation.y = -a + PI * 0.5
				cv.add_child(bk)
			var hole := MeshInstance3D.new()
			var hcm := CylinderMesh.new(); hcm.top_radius = 0.6; hcm.bottom_radius = 0.6; hcm.height = 0.02
			hole.mesh = hcm; hole.material_override = _col_mat("well_dark", Color(0, 0, 0), 0.0, 1.0)
			hole.position = p + Vector3(0, 0.7, 0)
			cv.add_child(hole)
			for sx in [-0.85, 0.85]:
				cv._add_box_st(ctx["wood"], Vector3(0.1, 1.9, 0.1), p + Vector3(sx, 0.95, 0), 0.6, wox, woz)
			cv._add_box_st(ctx["wood"], Vector3(1.9, 0.1, 0.1), p + Vector3(0, 1.85, 0), 0.6, wox, woz)
			cv._add_col(Vector3(1.7, 0.75, 1.7), p + Vector3(0, 0.37, 0))
			ipos = p + Vector3(0, 1.0, 1.1)
		"banyan":
			# banian geant : tronc massif, racines aeriennes, couronne de feuillage
			var bark := _col_mat("banyan_bark", Color(0.33, 0.28, 0.22), 0.0, 0.95)
			var trunk := MeshInstance3D.new()
			var tcm := CylinderMesh.new(); tcm.top_radius = 0.9; tcm.bottom_radius = 1.4; tcm.height = 7.0
			trunk.mesh = tcm; trunk.material_override = bark; trunk.position = p + Vector3(0, 3.5, 0)
			cv.add_child(trunk)
			cv._add_col(Vector3(2.2, 7.0, 2.2), p + Vector3(0, 3.5, 0))
			var rng2 := RandomNumberGenerator.new(); rng2.seed = int(p.x * 91.0 + p.z * 37.0)
			for k in 14:
				var a := rng2.randf_range(0.0, TAU); var rr := rng2.randf_range(1.6, 4.2)
				var root := MeshInstance3D.new()
				var rcm := CylinderMesh.new(); rcm.top_radius = 0.05; rcm.bottom_radius = 0.09; rcm.height = rng2.randf_range(4.5, 6.5)
				root.mesh = rcm; root.material_override = bark
				root.position = p + Vector3(cos(a) * rr, rcm.height * 0.5, sin(a) * rr)
				cv.add_child(root)
			for k in 7:
				_add_bush(ctx, p + Vector3(rng2.randf_range(-3.5, 3.5), 6.2, rng2.randf_range(-3.5, 3.5)), Vector3(4.0, 2.6, 4.0), rng2.randi())
			ipos = p + Vector3(0, 1.2, 1.7)
		"tv15":
			# le poste qui montre un autre niveau : image nette, coloree, au milieu de la neige
			cv._add_box_st(ctx["wood"], Vector3(0.8, 0.6, 0.55), p + Vector3(0, 0.3, 0), 0.6, wox, woz)
			cv._add_col(Vector3(0.8, 0.6, 0.55), p + Vector3(0, 0.3, 0))
			var fwd3 := Vector3(0, 0, 1).rotated(Vector3.UP, yaw)
			var scr3 := MeshInstance3D.new()
			var sb3 := BoxMesh.new(); sb3.size = Vector3(0.6, 0.44, 0.01)
			scr3.mesh = sb3
			scr3.material_override = _col_mat("tv_portal", Color(0.95, 0.85, 0.35), 4.0)
			scr3.position = p + Vector3(0, 0.3, 0) + fwd3 * 0.285; scr3.rotation.y = yaw
			cv.add_child(scr3)
			_light(ctx, p + Vector3(0, 0.5, 0) + fwd3 * 0.7, Color(1.0, 0.88, 0.5), 0.9, 5.0)
			_label(cv, str(th["label"]), p + Vector3(0, 0.95, 0), yaw, Color(1, 0.9, 0.55), true)
			ipos = p + Vector3(0, 0.6, 0) + fwd3 * 0.7
		"computer", "tv17":
			# bureau + ecran allume (no-clip stable L350 -> L4 : l'errant et son appareil)
			cv._add_box_st(ctx["wood"], Vector3(1.2, 0.05, 0.7), p + Vector3(0, 0.74, 0), 0.5, wox, woz)
			for q in [Vector3(-0.55, 0.37, -0.3), Vector3(0.55, 0.37, -0.3), Vector3(-0.55, 0.37, 0.3), Vector3(0.55, 0.37, 0.3)]:
				cv._add_box_st(ctx["metal"], Vector3(0.04, 0.74, 0.04), p + q, 1.0, wox, woz)
			cv._add_col(Vector3(1.2, 0.78, 0.7), p + Vector3(0, 0.39, 0))
			cv._add_box_st(ctx["dark"], Vector3(0.5, 0.36, 0.06), p + Vector3(0, 1.0, -0.15), 1.0, wox, woz)
			var scr := MeshInstance3D.new()
			var sbm := BoxMesh.new(); sbm.size = Vector3(0.44, 0.3, 0.01)
			scr.mesh = sbm
			scr.material_override = _col_mat("crt_screen", Color(0.55, 0.85, 1.0), 2.2)
			scr.position = p + Vector3(0, 1.0, -0.115)
			cv.add_child(scr)
			_light(ctx, p + Vector3(0, 1.0, 0.2), Color(0.55, 0.8, 1.0), 0.5, 3.0)
			ipos = p + Vector3(0, 1.0, 0.6)
		"warp_tear":
			# dechirure warp : fente verticale lumineuse, sifflement aigu (emetteur dedie)
			var tmi := MeshInstance3D.new()
			var tq := QuadMesh.new(); tq.size = Vector2(0.09, 1.9)
			tmi.mesh = tq
			var tm := _col_mat("warp_tear", Color(0.85, 0.95, 1.0), 9.0, 0.0) as StandardMaterial3D
			tm.cull_mode = BaseMaterial3D.CULL_DISABLED
			tmi.material_override = tm
			tmi.position = p + Vector3(0, 1.15, 0)
			tmi.rotation.y = yaw
			cv.add_child(tmi)
			_light(ctx, p + Vector3(0, 1.2, 0), Color(0.75, 0.9, 1.0), 0.8, 3.5)
			vis_node = tmi
		"headspace":
			# bord de bassin calme (L37) : un simple rebord de ceramique ou s'asseoir
			cv._add_box_st(ctx["wall"], Vector3(1.4, 0.42, 0.45), p + Vector3(0, 0.21, 0), 1.0, wox, woz)
			cv._add_col(Vector3(1.4, 0.42, 0.45), p + Vector3(0, 0.21, 0))
			ipos = p + Vector3(0, 0.8, 0.5)
		"puddle_noclip":
			# flaque noire anormalement profonde (unstable no-clip -> L66)
			var fmi := MeshInstance3D.new()
			var cm := CylinderMesh.new(); cm.top_radius = 0.65; cm.bottom_radius = 0.65; cm.height = 0.004
			fmi.mesh = cm
			var fm := _col_mat("deep_puddle", Color(0.01, 0.012, 0.02), 0.0, 0.02) as StandardMaterial3D
			fm.metallic = 0.9
			fmi.material_override = fm
			fmi.position = p + Vector3(0, 0.006, 0)
			cv.add_child(fmi)
			ipos = p + Vector3(0, 0.3, 0)
		"marine_door":
			# porte a hublot (thematique marine) : faible chance vers le phare du Level 7.7
			cv._add_box_st(ctx["metal"], Vector3(sz.x, 2.2, sz.z), p + Vector3(0, 1.1, 0), 0.5, wox, woz)
			cv._add_col(Vector3(sz.x, 2.2, sz.z), p + Vector3(0, 1.1, 0))
			var face2 := Vector3(0, 0, sz.z * 0.5 + 0.02) if not rot_x else Vector3(sz.x * 0.5 + 0.02, 0, 0)
			var hub := MeshInstance3D.new()
			var hcm := CylinderMesh.new(); hcm.top_radius = 0.18; hcm.bottom_radius = 0.18; hcm.height = 0.03
			hub.mesh = hcm
			hub.material_override = _col_mat("porthole", Color(0.15, 0.3, 0.42), 0.6, 0.05)
			hub.position = p + face2 + Vector3(0, 1.55, 0)
			hub.rotation = Vector3(PI * 0.5, yaw if not rot_x else yaw + PI * 0.5, 0)
			cv.add_child(hub)
			ipos = p + face2 * 2.0 + Vector3(0, 1.0, 0)
		"verdant_steps":
			# pied des marches vertes : touffes de mousse et petites fougeres qui debordent du beton
			var moss := _col_mat("moss_tuft", Color(0.18, 0.34, 0.11), 0.15, 0.95)
			for k in 7:
				var tf := MeshInstance3D.new()
				var tsm := SphereMesh.new(); tsm.radius = 0.16 + 0.05 * (k % 3); tsm.height = tsm.radius * 0.9
				tf.mesh = tsm
				tf.material_override = moss
				tf.position = Vector3(float(th["fx0"]) + k * 0.85, 0.04 + k * 0.30, float(th["fz"]) + (0.62 if k % 2 == 0 else -0.62))
				cv.add_child(tf)
			_label(cv, "VERDANT STEPS", p + Vector3(0.0, 2.3, 0.0), -PI * 0.5, Color(0.55, 0.9, 0.5))
			ipos = p + Vector3(0, 0.9, 0)
		"bar_door":
			# barman Faceling (visage lisse, sans traits) derriere le comptoir + porte du fond, dans
			# le coin, percee dans le mur lateral de l'alcove (seuil place 0,9 m devant le bar)
			var skin := _col_mat("faceling_skin", Color(0.78, 0.66, 0.58), 0.0, 0.62)
			var shirt := _col_mat("faceling_shirt", Color(0.92, 0.91, 0.88), 0.0, 0.8)
			var vest := _col_mat("faceling_vest", Color(0.07, 0.07, 0.08), 0.0, 0.5)
			var bpos := p + Vector3(-0.6, 0.0, -1.55)
			for part in [["c", 0.17, 0.75, shirt, Vector3(0, 0.55, 0)],
					["c", 0.2, 0.62, vest, Vector3(0, 1.22, 0)],
					["c", 0.055, 0.2, skin, Vector3(0, 1.58, 0)],
					["s", 0.14, 0.32, skin, Vector3(0, 1.76, 0)],
					["c", 0.06, 0.55, shirt, Vector3(-0.26, 1.2, 0.04)],
					["c", 0.06, 0.55, shirt, Vector3(0.26, 1.2, 0.04)]]:
				var bm := MeshInstance3D.new()
				if str(part[0]) == "c":
					var cmh := CapsuleMesh.new(); cmh.radius = float(part[1]); cmh.height = float(part[2]); bm.mesh = cmh
				else:
					var smh := SphereMesh.new(); smh.radius = float(part[1]); smh.height = float(part[2]); bm.mesh = smh
				bm.material_override = part[3]
				bm.position = bpos + (part[4] as Vector3)
				cv.add_child(bm)
			# porte du fond : panneau sombre + poignee, encastre dans le mur lateral droit
			var door := MeshInstance3D.new()
			var dbm := BoxMesh.new(); dbm.size = Vector3(0.05, 2.0, 0.72)
			door.mesh = dbm
			door.material_override = _col_mat("bar_backdoor", Color(0.18, 0.1, 0.06), 0.0, 0.45)
			door.position = p + Vector3(2.27, 1.0, -1.65)
			cv.add_child(door)
			var knob := MeshInstance3D.new()
			var ksm := SphereMesh.new(); ksm.radius = 0.035; ksm.height = 0.07
			knob.mesh = ksm
			knob.material_override = _col_mat("brass", Color(0.8, 0.62, 0.3), 0.1, 0.25)
			knob.position = p + Vector3(2.23, 1.0, -1.38)
			cv.add_child(knob)
			ipos = p + Vector3(0, 1.1, -0.35)
		"hotel16":
			# L16-ID : hotel abandonne de 4 etages, facade de beton moussue, fenetres noires,
			# enseigne decolore ; la porte (cote chemin, -z) est la seule sortie du niveau
			var fw := 7.0; var fd := 6.0; var fh := 13.0
			var hc := p + Vector3(0, 0, fd * 0.5 - 0.6)
			# l'hotel plonge dans le ravin comme les autres structures (fondation de 40 m)
			cv._add_box_st(ctx["wall"], Vector3(fw, fh + 40.0, fd), hc + Vector3(0, (fh - 40.0) * 0.5, 0), 0.5, wox, woz)
			cv._add_col(Vector3(fw, fh + 40.0, fd), hc + Vector3(0, (fh - 40.0) * 0.5, 0))
			var front := hc.z - fd * 0.5 - 0.02
			for fl in 4:
				for wi in 4:
					if fl == 0 and (wi == 1 or wi == 2):
						continue
					cv._add_box_st(ctx["dark"], Vector3(0.9, 1.25, 0.04), Vector3(p.x - 2.4 + wi * 1.6, p.y + 1.5 + fl * 3.0, front), 1.0, wox, woz)
			cv._add_box_st(ctx["wood"], Vector3(1.5, 2.3, 0.06), Vector3(p.x, p.y + 1.15, front), 1.0, wox, woz)
			cv._add_box_st(ctx["trim"], Vector3(2.4, 0.18, 0.5), Vector3(p.x, p.y + 2.55, front - 0.22), 0.5, wox, woz)
			_label(cv, "HOTEL", Vector3(p.x, p.y + 3.25, front - 0.03), PI, Color(0.62, 0.58, 0.48))
			for k in 6:
				var ki := float(k)
				_add_bush(ctx, Vector3(p.x - fw * 0.5 + 0.3 + ki * 1.3, p.y + fh - 0.1, hc.z + sin(ki * 1.7) * 2.0), Vector3(1.6, 0.9, 1.4), 1601 + k)
			_add_bush(ctx, Vector3(p.x - 2.9, p.y, front - 0.4), Vector3(1.2, 1.3, 0.8), 1611)
			_add_bush(ctx, Vector3(p.x + 2.9, p.y, front - 0.4), Vector3(1.0, 1.1, 0.8), 1612)
			ipos = Vector3(p.x, p.y + 1.1, front - 0.6)
		"stair3up", "stair3dn":
			# L3-ID : volee d'escalier blanche, rampe noire ; le mur du fond porte le numero d'etage (graffiti)
			var white := _col_mat("stair3_white", Color(0.93, 0.93, 0.92), 0.0, 0.6)
			var rail := _col_mat("stair3_rail", Color(0.05, 0.05, 0.05), 0.0, 0.4)
			var up := kind == "stair3up"
			if up:
				for k in 7:
					var sm := MeshInstance3D.new()
					var sb := BoxMesh.new(); sb.size = Vector3(1.4, 0.17 * (k + 1), 0.28)
					sm.mesh = sb; sm.material_override = white
					sm.position = p + Vector3(0, 0.085 * (k + 1), 0.84 - k * 0.28)
					cv.add_child(sm)
				cv._add_col(Vector3(1.5, 1.2, 2.0), p + Vector3(0, 0.6, 0))
			else:
				# la cage plonge sous le sol : trou noir et marches sombres bordes d'une rambarde
				var pit := MeshInstance3D.new()
				var pb := BoxMesh.new(); pb.size = Vector3(1.4, 0.02, 1.9)
				pit.mesh = pb; pit.material_override = _col_mat("stair3_pit", Color(0.01, 0.01, 0.01), 0.0, 1.0)
				pit.position = p + Vector3(0, 0.012, 0)
				cv.add_child(pit)
				for k in 4:
					var st2 := MeshInstance3D.new()
					var sb2 := BoxMesh.new(); sb2.size = Vector3(1.3, 0.03, 0.26)
					st2.mesh = sb2; st2.material_override = _col_mat("stair3_step_dark%d" % k, Color(0.12 - k * 0.025, 0.12 - k * 0.025, 0.12 - k * 0.025), 0.0, 0.8)
					st2.position = p + Vector3(0, 0.03, 0.75 - k * 0.3)
					cv.add_child(st2)
				cv._add_col(Vector3(1.5, 1.0, 2.0), p + Vector3(0, 0.5, 0))
			for sx in [-0.75, 0.75]:
				var rp := MeshInstance3D.new()
				var rb := BoxMesh.new(); rb.size = Vector3(0.04, 0.04, 2.0)
				rp.mesh = rb; rp.material_override = rail
				rp.position = p + Vector3(sx, 1.1 if up else 0.95, 0)
				cv.add_child(rp)
				for pz in [-0.9, 0.0, 0.9]:
					var post := MeshInstance3D.new()
					var pbm := BoxMesh.new(); pbm.size = Vector3(0.03, 1.0, 0.03)
					post.mesh = pbm; post.material_override = rail
					post.position = p + Vector3(sx, 0.5, pz)
					cv.add_child(post)
			# mur du fond, blanc, ou le directeur peint l'etage courant
			var back := MeshInstance3D.new()
			var bkb := BoxMesh.new(); bkb.size = Vector3(1.6, 2.7, 0.12)
			back.mesh = bkb; back.material_override = white
			back.position = p + Vector3(0, 1.35, -1.05)
			cv.add_child(back)
			cv._add_col(Vector3(1.6, 2.7, 0.12), p + Vector3(0, 1.35, -1.05))
			_label(cv, "MONTER" if up else "DESCENDRE", p + Vector3(0, 2.45, -0.98), 0.0, Color(0.1, 0.1, 0.1))
			ipos = p + Vector3(0, 1.1, 1.2)
		"room10", "door25", "redacted3":
			# L3-ID : porte de chambre dans un pan de mur blanc
			var wallm := _col_mat("stair3_white", Color(0.93, 0.93, 0.92), 0.0, 0.6)
			var fwd4 := Vector3(0, 0, 1).rotated(Vector3.UP, yaw)
			var pan := MeshInstance3D.new()
			var pnb := BoxMesh.new(); pnb.size = Vector3(1.9, 2.7, 0.16)
			pan.mesh = pnb; pan.material_override = wallm
			pan.position = p + Vector3(0, 1.35, 0); pan.rotation.y = yaw
			cv.add_child(pan)
			cv._add_col(Vector3(sz.x + 0.1, 2.7, sz.z + 0.1), p + Vector3(0, 1.35, 0))
			var dr := MeshInstance3D.new()
			var drb := BoxMesh.new(); drb.size = Vector3(0.92, 2.08, 0.05)
			dr.mesh = drb
			dr.material_override = _col_mat("door3_wood" if kind != "redacted3" else "door3_black", Color(0.62, 0.48, 0.32) if kind != "redacted3" else Color(0.18, 0.16, 0.15), 0.0, 0.55)
			dr.position = p + Vector3(0, 1.04, 0) + fwd4 * 0.09; dr.rotation.y = yaw
			cv.add_child(dr)
			var kn := MeshInstance3D.new()
			var kns := SphereMesh.new(); kns.radius = 0.035; kns.height = 0.07
			kn.mesh = kns; kn.material_override = _col_mat("brass", Color(0.8, 0.62, 0.3), 0.1, 0.25)
			kn.position = p + Vector3(0, 1.0, 0) + fwd4 * 0.13 + Vector3(0.36, 0, 0).rotated(Vector3.UP, yaw)
			cv.add_child(kn)
			_label(cv, str(th["label"]), p + Vector3(0, 2.35, 0) + fwd4 * 0.1, yaw, Color(0.12, 0.12, 0.12) if kind != "redacted3" else Color(0.6, 0.05, 0.05))
			ipos = p + Vector3(0, 1.1, 0) + fwd4 * 0.7
		"bridge10":
			# L10-ID : pont de paves (paving block) a parapets bas
			var pave := _col_mat("paving10", Color(0.42, 0.41, 0.39), 0.0, 0.92)
			var deck := MeshInstance3D.new()
			var dkb := BoxMesh.new(); dkb.size = Vector3(sz.x, 0.25, sz.z)
			deck.mesh = dkb; deck.material_override = pave
			deck.position = p + Vector3(0, 0.12, 0)
			cv.add_child(deck)
			var along_z := sz.z >= sz.x
			var L := maxf(sz.x, sz.z); var W := minf(sz.x, sz.z)
			for s in [-1.0, 1.0]:
				var par := MeshInstance3D.new()
				var prb := BoxMesh.new()
				prb.size = Vector3(0.25, 0.7, L) if along_z else Vector3(L, 0.7, 0.25)
				par.mesh = prb; par.material_override = _col_mat("bridge10_conc", Color(0.6, 0.59, 0.56), 0.0, 0.9)
				par.position = p + (Vector3(s * W * 0.5, 0.6, 0) if along_z else Vector3(0, 0.6, s * W * 0.5))
				cv.add_child(par)
				cv._add_col(prb.size, par.position)
			for k in 2:
				_light(ctx, p + (Vector3(W * 0.5, 2.6, (k - 0.5) * L * 0.6) if along_z else Vector3((k - 0.5) * L * 0.6, 2.6, W * 0.5)), Color(1.0, 0.75, 0.42), 1.2, 8.0)
			_label(cv, str(th["label"]), p + Vector3(0, 2.2, 0), 0.0, Color(1.0, 0.85, 0.55), true)
			ipos = p + Vector3(0, 1.0, 0)
		"alley_warp":
			pass
	var entry := th.duplicate()
	entry["kind"] = "canon_threshold"
	entry["tkind"] = kind
	entry["pos"] = ipos
	entry["node"] = vis_node
	entry["col"] = null
	entry["open"] = false
	if kind != "alley_warp":
		cv.interactables.append(entry)
	ctx["out"]["thresholds"].append(entry)

# vehicule detaille (berline, ambulance, Humvee, corbillard) dans un repere local : x = largeur,
# z = longueur (avant en -z). Collision : 2 boites dans le repere du chunk.
static func _vehicle(ctx: Dictionary, p: Vector3, sz: Vector3, col: Color, style: String, yaw: float = 0.0) -> void:
	var cv: ChunkView = ctx["cv"]
	var along_z := sz.z >= sz.x
	var W := minf(sz.x, sz.z); var L := maxf(sz.x, sz.z)
	var root := Node3D.new()
	root.position = p
	root.rotation.y = (0.0 if along_z else PI * 0.5) + (PI if cos(yaw) < 0.0 else 0.0)
	cv.add_child(root)
	var body_m := _col_mat("veh_%s" % col.to_html(), col, 0.0, 0.32)
	(body_m as StandardMaterial3D).metallic = 0.55
	var glass := _col_mat("glass", Color(0.05, 0.07, 0.09), 0.0, 0.05)
	(glass as StandardMaterial3D).metallic = 0.8
	var trim := _col_mat("veh_trim", Color(0.08, 0.08, 0.085), 0.0, 0.6)
	var chrome := _col_mat("veh_chrome", Color(0.75, 0.75, 0.78), 0.0, 0.18)
	(chrome as StandardMaterial3D).metallic = 1.0
	var head := _col_mat("veh_head", Color(1.0, 0.97, 0.85), 0.8)
	var tail := _col_mat("veh_tail", Color(0.75, 0.04, 0.03), 0.9)
	var box := func(size: Vector3, pos: Vector3, m: Material, rx: float = 0.0) -> void:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new(); bm.size = size
		mi.mesh = bm; mi.material_override = m; mi.position = pos; mi.rotation.x = rx
		root.add_child(mi)
	var tall := style in ["ambulance", "humvee"]
	var sill := 0.34 if style != "humvee" else 0.48
	var bh := 0.62 if style != "humvee" else 0.85
	# caisse basse, capot et coffre
	box.call(Vector3(W, bh, L * 0.98), Vector3(0, sill + bh * 0.5, 0), body_m)
	box.call(Vector3(W * 1.01, 0.04, L * 0.99), Vector3(0, sill + bh * 0.62, 0), trim)   # ligne de caisse
	# habitacle
	var cab_len := L * (0.42 if style == "car" or style == "car_sit" else 0.36)
	var cab_z := L * 0.04
	var cab_h := 0.56
	if style == "ambulance":
		# cabine avant + cellule sanitaire carree a l'arriere
		box.call(Vector3(W * 0.94, 0.62, L * 0.22), Vector3(0, sill + bh + 0.31, -L * 0.22), body_m)
		box.call(Vector3(W * 0.95, 0.5, 0.05), Vector3(0, sill + bh + 0.33, -L * 0.33), glass, -0.35)
		box.call(Vector3(W * 1.02, 1.25, L * 0.56), Vector3(0, sill + bh + 0.62, L * 0.2), body_m)
		box.call(Vector3(W * 1.03, 0.22, L * 0.56), Vector3(0, sill + bh + 0.35, L * 0.2), _col_mat("amb_stripe", Color(0.85, 0.06, 0.05), 0.15))
		for s in [-1.0, 1.0]:
			box.call(Vector3(0.02, 0.5, 0.5), Vector3(s * (W * 0.515), sill + bh + 0.95, L * 0.2), _col_mat("amb_cross", Color(0.85, 0.06, 0.05), 0.3))
		box.call(Vector3(W * 0.7, 0.12, 0.25), Vector3(0, sill + bh + 1.31, L * -0.06), _col_mat("amb_bar", Color(0.2, 0.35, 1.0), 2.5))
	elif style == "hearse":
		# toit long, vitres arriere a rideaux, moulures chromees
		box.call(Vector3(W * 0.9, cab_h + 0.1, L * 0.64), Vector3(0, sill + bh + (cab_h + 0.1) * 0.5, L * 0.12), body_m)
		box.call(Vector3(W * 0.92, 0.36, L * 0.4), Vector3(0, sill + bh + 0.36, L * 0.2), _col_mat("curtain", Color(0.55, 0.5, 0.42), 0.0, 0.9))
		box.call(Vector3(W * 0.93, 0.42, L * 0.14), Vector3(0, sill + bh + 0.32, -L * 0.14), glass)
		for s in [-1.0, 1.0]:
			box.call(Vector3(0.03, 0.03, L * 0.62), Vector3(s * W * 0.465, sill + bh + 0.6, L * 0.12), chrome)
	else:
		box.call(Vector3(W * (0.9 if not tall else 0.96), cab_h, cab_len), Vector3(0, sill + bh + cab_h * 0.5, cab_z), body_m)
		box.call(Vector3(W * 0.86, cab_h * 0.86, 0.05), Vector3(0, sill + bh + cab_h * 0.48, cab_z - cab_len * 0.5 - 0.06), glass, -0.5 if not tall else -0.1)
		box.call(Vector3(W * 0.86, cab_h * 0.8, 0.05), Vector3(0, sill + bh + cab_h * 0.46, cab_z + cab_len * 0.5 + 0.05), glass, 0.45 if not tall else 0.1)
		for s in [-1.0, 1.0]:
			box.call(Vector3(0.03, cab_h * 0.72, cab_len * 0.86), Vector3(s * W * (0.452 if not tall else 0.482), sill + bh + cab_h * 0.48, cab_z), glass)
		if style == "humvee":
			box.call(Vector3(W * 0.98, 0.08, L * 0.3), Vector3(0, sill + bh + 0.02, -L * 0.33), trim)   # grille plate
	# pare-chocs, phares, feux, plaque
	box.call(Vector3(W * 1.02, 0.16, 0.12), Vector3(0, sill + 0.12, -L * 0.495), chrome if style == "hearse" or style == "car" else trim)
	box.call(Vector3(W * 1.02, 0.16, 0.12), Vector3(0, sill + 0.12, L * 0.495), chrome if style == "hearse" or style == "car" else trim)
	for s in [-1.0, 1.0]:
		box.call(Vector3(0.24, 0.12, 0.04), Vector3(s * W * 0.36, sill + bh * 0.72, -L * 0.492), head)
		box.call(Vector3(0.22, 0.1, 0.04), Vector3(s * W * 0.38, sill + bh * 0.72, L * 0.492), tail)
		box.call(Vector3(0.12, 0.08, 0.16), Vector3(s * (W * 0.5 + 0.06), sill + bh + 0.12, -L * 0.18), trim)   # retroviseurs
		# poignees + joints de portieres
		box.call(Vector3(0.012, bh * 0.85, 0.01), Vector3(s * (W * 0.501), sill + bh * 0.5, -L * 0.02), trim)
		box.call(Vector3(0.02, 0.03, 0.14), Vector3(s * (W * 0.505), sill + bh * 0.8, L * 0.05), chrome)
	box.call(Vector3(0.52, 0.12, 0.02), Vector3(0, sill + 0.3, L * 0.502), _col_mat("plate", Color(0.92, 0.9, 0.8), 0.05))
	# roues : pneus cylindriques + jantes, passages de roue sombres
	var tire := _col_mat("tire", Color(0.04, 0.04, 0.04), 0.0, 0.9)
	var rr := 0.33 if style != "humvee" else 0.45
	for sx in [-1.0, 1.0]:
		for zz in [-0.32, 0.32]:
			var wp := Vector3(sx * (W * 0.5 - 0.11), rr, zz * L)
			box.call(Vector3(0.25, rr * 1.7, rr * 2.3), wp + Vector3(sx * -0.02, 0.12, 0), trim)
			var t := MeshInstance3D.new()
			var cm := CylinderMesh.new(); cm.top_radius = rr; cm.bottom_radius = rr; cm.height = 0.22; cm.radial_segments = 20
			t.mesh = cm; t.material_override = tire; t.position = wp; t.rotation.z = PI * 0.5
			root.add_child(t)
			var hub := MeshInstance3D.new()
			var hm := CylinderMesh.new(); hm.top_radius = rr * 0.55; hm.bottom_radius = rr * 0.55; hm.height = 0.23; hm.radial_segments = 16
			hub.mesh = hm; hub.material_override = chrome; hub.position = wp + Vector3(sx * 0.005, 0, 0); hub.rotation.z = PI * 0.5
			root.add_child(hub)
	# collisions (repere du chunk, axes alignes)
	var foot := Vector3(sz.x, 0.0, sz.z)
	cv._add_col(Vector3(foot.x, sill + bh, foot.z), p + Vector3(0, (sill + bh) * 0.5, 0))
	var top_h := 1.25 if style == "ambulance" else cab_h
	cv._add_col(Vector3(foot.x * 0.9, top_h, foot.z * 0.6), p + Vector3(0, sill + bh + top_h * 0.5, 0))
static func _label(cv: ChunkView, text: String, pos: Vector3, yaw: float, col: Color, bb := false) -> void:
	var l3 := Label3D.new()
	if bb:
		# enseigne suspendue lisible de partout (jamais en miroir)
		l3.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	l3.text = text
	l3.font_size = 56
	l3.pixel_size = 0.004
	l3.modulate = col
	l3.outline_size = 6
	l3.outline_modulate = Color(0, 0, 0, 0.8)
	l3.position = pos
	l3.rotation.y = yaw
	l3.double_sided = true
	cv.add_child(l3)

# ------------------------------------------------------------------ avant-postes
static func _build_outpost(ctx: Dictionary, op: Dictionary) -> void:
	var cv: ChunkView = ctx["cv"]
	var wox: float = ctx["wox"]; var woz: float = ctx["woz"]
	var p := Vector3(float(op["x"]), 0.0, float(op["z"]))
	var lemon := _col_mat("meg_tent", Color(0.86, 0.80, 0.22), 0.0, 0.9)
	var tarp := _col_mat("bntg_tarp", Color(0.22, 0.30, 0.42), 0.0, 0.9)
	var tm: Material = lemon if str(op["org"]) == "M.E.G." else tarp
	# deux tentes, tables, caisses, lampes de chantier, barricade
	for k in 2:
		var tp := p + Vector3(-2.6 + k * 5.2, 0, -1.6)
		var mi := MeshInstance3D.new()
		var pm := PrismMesh.new(); pm.size = Vector3(3.0, 2.0, 3.4)
		mi.mesh = pm; mi.material_override = tm; mi.position = tp + Vector3(0, 1.0, 0)
		cv.add_child(mi)
		cv._add_col(Vector3(2.6, 1.6, 3.2), tp + Vector3(0, 0.8, 0))
	for k in 3:
		cv._add_box_st(ctx["wood"], Vector3(1.8, 0.05, 0.8), p + Vector3(-2.0 + k * 2.0, 0.76, 2.0), 0.8, wox, woz)
		cv._add_box_st(ctx["metal"], Vector3(1.7, 0.74, 0.04), p + Vector3(-2.0 + k * 2.0, 0.37, 2.0), 1.0, wox, woz)
		cv._add_col(Vector3(1.8, 0.8, 0.8), p + Vector3(-2.0 + k * 2.0, 0.4, 2.0))
	for k in 4:
		cv._add_box_st(ctx["wood"], Vector3(0.8, 0.7, 0.8), p + Vector3(3.8, 0.35 + (k % 2) * 0.7, -0.6 + (k / 2) * 0.9), 0.6, wox, woz)
	cv._add_col(Vector3(0.8, 1.4, 1.8), p + Vector3(3.8, 0.7, -0.15))
	_light(ctx, p + Vector3(0, 2.4, 1.0), Color(1.0, 0.9, 0.7), 2.6, 12.0)
	_light(ctx, p + Vector3(-3.0, 1.8, 2.0), Color(1.0, 0.82, 0.55), 1.4, 7.0)
	_label(cv, "%s  —  %s" % [str(op["name"]), str(op["org"])], p + Vector3(0, 2.6, 2.4), 0.0, Color(1, 0.95, 0.75))

# ------------------------------------------------------------------ accessoires (props)
static func _build_prop(ctx: Dictionary, pr: Dictionary) -> void:
	var cv: ChunkView = ctx["cv"]
	var wox: float = ctx["wox"]; var woz: float = ctx["woz"]
	var kind := str(pr["kind"])
	var p := Vector3(float(pr["x"]), float(pr.get("y0", 0.0)), float(pr["z"]))
	var size := Vector3(float(pr["w"]), float(pr["h"]), float(pr["d"]))
	var yaw := float(pr.get("yaw", 0.0))
	var tint: Color = TINTS[posmod(int(pr.get("tint", 0)), TINTS.size())]
	match kind:
		"bush":
			_add_bush(ctx, p, size, int(p.x * 131.0 + p.z * 977.0 + p.y * 17.0))
			return
		"fence3":
			# L3-ID : palissade de bois au bord du batiment ; au-dela, le vide
			var along_x := size.x >= size.z
			var L := maxf(size.x, size.z)
			var plank := _col_mat("fence3_wood", Color(0.46, 0.34, 0.22), 0.0, 0.85)
			for k in int(L / 2.0) + 1:
				var t := -L * 0.5 + k * 2.0
				var post := MeshInstance3D.new()
				var pbm := BoxMesh.new(); pbm.size = Vector3(0.12, 1.4, 0.12)
				post.mesh = pbm; post.material_override = plank
				post.position = p + (Vector3(t, 0.7, 0) if along_x else Vector3(0, 0.7, t))
				cv.add_child(post)
			for hy in [0.45, 1.05]:
				var railm := MeshInstance3D.new()
				var rbm := BoxMesh.new(); rbm.size = Vector3(L, 0.14, 0.05) if along_x else Vector3(0.05, 0.14, L)
				railm.mesh = rbm; railm.material_override = plank
				railm.position = p + Vector3(0, hy, 0)
				cv.add_child(railm)
			# barriere invisible plus haute : on ne saute pas dans le vide
			cv._add_col(Vector3(size.x, 3.0, size.z), p + Vector3(0, 1.5, 0))
			return
		"house10":
			_add_house10(ctx, pr)
			return
		"rack22":
			# L22-ID : portant chrome + vetements suspendus (couleurs de collection)
			var rk := Node3D.new()
			rk.position = p
			rk.rotation.y = yaw
			cv.add_child(rk)
			var chrome := _col_mat("rack22_chrome", Color(0.80, 0.81, 0.83), 0.0, 0.18)
			chrome.metallic = 1.0
			for sx in [-0.72, 0.72]:
				var leg := MeshInstance3D.new()
				var lgm := CylinderMesh.new(); lgm.top_radius = 0.018; lgm.bottom_radius = 0.018; lgm.height = 1.55
				leg.mesh = lgm; leg.material_override = chrome
				leg.position = Vector3(sx, 0.775, 0)
				rk.add_child(leg)
				var foot := MeshInstance3D.new()
				var ftm := BoxMesh.new(); ftm.size = Vector3(0.05, 0.03, 0.55)
				foot.mesh = ftm; foot.material_override = chrome
				foot.position = Vector3(sx, 0.015, 0)
				rk.add_child(foot)
			var bar := MeshInstance3D.new()
			var bcm := CylinderMesh.new(); bcm.top_radius = 0.014; bcm.bottom_radius = 0.014; bcm.height = 1.5
			bar.mesh = bcm; bar.material_override = chrome
			bar.rotation.z = PI * 0.5
			bar.position = Vector3(0, 1.55, 0)
			rk.add_child(bar)
			var pal := [Color(0.12, 0.13, 0.16), Color(0.78, 0.76, 0.72), Color(0.55, 0.12, 0.14), Color(0.20, 0.30, 0.48),
				Color(0.62, 0.55, 0.40), Color(0.30, 0.36, 0.26), Color(0.85, 0.84, 0.86), Color(0.70, 0.45, 0.52)]
			var seed_i := int(p.x * 131.0 + p.z * 977.0)
			var n := 11 + posmod(seed_i, 6)
			for k in n:
				var h := posmod(seed_i * 31 + k * 7919, 1000) / 1000.0
				var g := MeshInstance3D.new()
				var gm := BoxMesh.new()
				var long_g := h > 0.7
				gm.size = Vector3(0.045, 1.05 if long_g else 0.72, 0.46 + h * 0.08)
				g.mesh = gm
				var ci := (int(pr.get("tint", 0)) + int(h * 5.0)) % pal.size()
				g.material_override = _col_mat("rack22_cloth%d" % ci, pal[ci], 0.0, 0.92)
				var gx := -0.66 + 1.32 * (float(k) + 0.5) / float(n)
				g.position = Vector3(gx, 1.50 - gm.size.y * 0.5, 0)
				g.rotation.y = (h - 0.5) * 0.25
				rk.add_child(g)
				var hk := MeshInstance3D.new()
				var hkm := BoxMesh.new(); hkm.size = Vector3(0.01, 0.06, 0.40)
				hk.mesh = hkm; hk.material_override = chrome
				hk.position = Vector3(gx, 1.53, 0)
				rk.add_child(hk)
			cv._add_col(Vector3(size.x, size.y, size.z).rotated(Vector3.UP, 0.0) if absf(yaw) < 0.1 else Vector3(size.z, size.y, size.x), p + Vector3(0, size.y * 0.5, 0))
			return
		"lamp10":
			# lampadaire : mat de beton, lanterne au sodium
			var pole := MeshInstance3D.new()
			var plm := CylinderMesh.new(); plm.top_radius = 0.06; plm.bottom_radius = 0.1; plm.height = size.y
			pole.mesh = plm; pole.material_override = _col_mat("lamp10_pole", Color(0.5, 0.5, 0.48), 0.0, 0.8)
			pole.position = p + Vector3(0, size.y * 0.5, 0)
			cv.add_child(pole)
			cv._add_col(Vector3(0.2, size.y, 0.2), p + Vector3(0, size.y * 0.5, 0))
			var bulb := MeshInstance3D.new()
			var blm := BoxMesh.new(); blm.size = Vector3(0.3, 0.1, 0.5)
			bulb.mesh = blm; bulb.material_override = _col_mat("sodium10", Color(1.0, 0.62, 0.25), 8.0)
			bulb.position = p + Vector3(0, size.y - 0.35, 0)
			cv.add_child(bulb)
			return
		"tower10":
			# QG de l'avant-poste Abiprasada Cemani : tour de 115 m aux fenetres eclairees
			var core := MeshInstance3D.new()
			var cbm := BoxMesh.new(); cbm.size = size
			core.mesh = cbm; core.material_override = _col_mat("tower10_core", Color(0.10, 0.10, 0.11), 0.0, 0.7)
			core.position = p + Vector3(0, size.y * 0.5, 0)
			cv.add_child(core)
			cv._add_col(size, p + Vector3(0, size.y * 0.5, 0))
			var tmat := StandardMaterial3D.new()
			tmat.albedo_texture = _tower_tex()
			tmat.emission_enabled = true
			tmat.emission_texture = _tower_tex()
			tmat.emission_energy_multiplier = 1.6
			tmat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			tmat.roughness = 0.3
			for f in 4:
				var q := MeshInstance3D.new()
				var qm := QuadMesh.new()
				var fw := size.x if f % 2 == 0 else size.z
				qm.size = Vector2(fw, size.y)
				q.mesh = qm; q.material_override = tmat
				var a := float(f) * PI * 0.5
				var off := (size.z if f % 2 == 0 else size.x) * 0.5 + 0.02
				q.position = p + Vector3(sin(a) * off, size.y * 0.5, cos(a) * off)
				q.rotation.y = a
				cv.add_child(q)
			var beacon := OmniLight3D.new()
			beacon.light_color = Color(1.0, 0.1, 0.05); beacon.light_energy = 3.0; beacon.omni_range = 12.0
			beacon.position = p + Vector3(0, size.y + 1.0, 0)
			cv.add_child(beacon)
			var bm := MeshInstance3D.new()
			var bsm := SphereMesh.new(); bsm.radius = 0.4; bsm.height = 0.8
			bm.mesh = bsm; bm.material_override = _col_mat("beacon10", Color(1.0, 0.1, 0.05), 6.0)
			bm.position = p + Vector3(0, size.y + 0.5, 0)
			cv.add_child(bm)
			_label(cv, "ABIPRASADA CÊMANI", p + Vector3(0, 4.2, size.z * 0.5 + 0.1), 0.0, Color(1.0, 0.85, 0.5))
			return
		"warung10":
			# boutique / superette ouverte sur la rue : etageres, comptoir, neon blanc, enseigne
			var wallw := _col_mat("warung_wall", Color(0.82, 0.80, 0.72), 0.0, 0.9)
			var front_z := size.z * 0.5
			for part: Array in [[Vector3(size.x, size.y, 0.15), Vector3(0, size.y * 0.5, -front_z)],
					[Vector3(0.15, size.y, size.z), Vector3(-size.x * 0.5, size.y * 0.5, 0)], [Vector3(0.15, size.y, size.z), Vector3(size.x * 0.5, size.y * 0.5, 0)]]:
				var wm := MeshInstance3D.new()
				var wbm := BoxMesh.new(); wbm.size = part[0]
				wm.mesh = wbm; wm.material_override = wallw
				wm.position = p + part[1]
				cv.add_child(wm)
				cv._add_col(part[0], p + part[1])
			var roof := MeshInstance3D.new()
			var rfm := BoxMesh.new(); rfm.size = Vector3(size.x + 0.6, 0.1, size.z + 1.2)
			roof.mesh = rfm; roof.material_override = _col_mat("zinc10", Color(0.45, 0.48, 0.5), 0.0, 0.5)
			roof.position = p + Vector3(0, size.y + 0.05, 0.3)
			cv.add_child(roof)
			for k in 3:
				cv._add_box_st(ctx["wood"], Vector3(size.x - 0.6, 0.04, 0.4), p + Vector3(0, 0.6 + k * 0.6, -front_z + 0.3), 0.6, wox, woz)
				for b in 8:
					var bot := MeshInstance3D.new()
					var btm := BoxMesh.new(); btm.size = Vector3(0.12, 0.26, 0.12)
					bot.mesh = btm
					bot.material_override = _col_mat("snack%d" % ((b + k) % 4), [Color(0.9, 0.2, 0.15), Color(0.95, 0.8, 0.2), Color(0.2, 0.5, 0.85), Color(0.85, 0.82, 0.7)][(b + k) % 4], 0.05, 0.6)
					bot.position = p + Vector3(-size.x * 0.5 + 0.55 + b * 0.38, 0.75 + k * 0.6, -front_z + 0.3)
					cv.add_child(bot)
			cv._add_box_st(ctx["wood"], Vector3(size.x - 0.4, 0.95, 0.5), p + Vector3(0, 0.475, front_z - 0.35), 0.6, wox, woz)
			cv._add_col(Vector3(size.x - 0.4, 0.95, 0.5), p + Vector3(0, 0.475, front_z - 0.35))
			var tube := MeshInstance3D.new()
			var tbm := BoxMesh.new(); tbm.size = Vector3(1.2, 0.05, 0.08)
			tube.mesh = tbm; tube.material_override = _col_mat("neon_tube10", Color(0.92, 0.97, 1.0), 7.0)
			tube.position = p + Vector3(0, size.y - 0.1, 0)
			cv.add_child(tube)
			_label(cv, str(pr.get("name", "WARUNG")), p + Vector3(0, size.y + 0.45, front_z + 0.9), 0.0, Color(1.0, 0.92, 0.35))
			_label(cv, "Wi-Fi : %s  (mot de passe inconnu)" % str(pr.get("wifi", "AGUS")), p + Vector3(0, size.y - 0.45, front_z - 0.05), 0.0, Color(0.7, 0.85, 1.0))
			return
		"factory10":
			# usine : bardage de tole, sheds, cheminee, fenetres orangees
			var tole := _col_mat("factory_tole", Color(0.34, 0.38, 0.42), 0.0, 0.55)
			var body := MeshInstance3D.new()
			var bdm := BoxMesh.new(); bdm.size = size
			body.mesh = bdm; body.material_override = tole
			body.position = p + Vector3(0, size.y * 0.5, 0)
			cv.add_child(body)
			cv._add_col(size, p + Vector3(0, size.y * 0.5, 0))
			for k in 3:
				var shed := MeshInstance3D.new()
				var shm := PrismMesh.new(); shm.size = Vector3(size.x / 3.0, 1.4, size.z); shm.left_to_right = 0.0
				shed.mesh = shm; shed.material_override = tole
				shed.position = p + Vector3(-size.x * 0.5 + size.x / 6.0 + k * size.x / 3.0, size.y + 0.7, 0)
				cv.add_child(shed)
			var chim := MeshInstance3D.new()
			var chm := CylinderMesh.new(); chm.top_radius = 0.45; chm.bottom_radius = 0.7; chm.height = size.y + 13.0
			chim.mesh = chm; chim.material_override = _col_mat("chimney10", Color(0.45, 0.36, 0.3), 0.0, 0.9)
			chim.position = p + Vector3(size.x * 0.5 - 1.0, chm.height * 0.5, -size.z * 0.5 + 1.0)
			cv.add_child(chim)
			for k in 4:
				var win := MeshInstance3D.new()
				var wnm := BoxMesh.new(); wnm.size = Vector3(1.0, 0.6, 0.04)
				win.mesh = wnm; win.material_override = _col_mat("factory_win_on" if k % 2 == 0 else "factory_win_off", Color(1.0, 0.62, 0.25) if k % 2 == 0 else Color(0.12, 0.1, 0.08), 2.2 if k % 2 == 0 else 0.0)
				win.position = p + Vector3(-size.x * 0.5 + 1.2 + k * (size.x - 2.4) / 3.0, size.y * 0.62, size.z * 0.5 + 0.02)
				cv.add_child(win)
			_label(cv, "PABRIK", p + Vector3(0, size.y - 0.6, size.z * 0.5 + 0.06), 0.0, Color(0.9, 0.85, 0.7))
			return
		"pommini10":
			# Pom Mini : kiosque a essence de bord de route, hors service
			var red := _col_mat("pommini_red", Color(0.75, 0.08, 0.06), 0.0, 0.5)
			var cab := MeshInstance3D.new()
			var cbm2 := BoxMesh.new(); cbm2.size = Vector3(size.x, 1.0, size.z)
			cab.mesh = cbm2; cab.material_override = red
			cab.position = p + Vector3(0, 0.5, 0)
			cv.add_child(cab)
			var gl := MeshInstance3D.new()
			var glm := CylinderMesh.new(); glm.top_radius = 0.16; glm.bottom_radius = 0.16; glm.height = 0.65
			gl.mesh = glm; gl.material_override = _col_mat("fuel_glass", Color(0.95, 0.7, 0.2), 0.3, 0.1)
			gl.position = p + Vector3(0, 1.33, 0)
			cv.add_child(gl)
			cv._add_col(Vector3(size.x, size.y, size.z), p + Vector3(0, size.y * 0.5, 0))
			_label(cv, "POM MINI — TUTUP", p + Vector3(0, 1.85, 0), 0.0, Color(1.0, 0.9, 0.8), true)
			return
		"atm10":
			var grey := _col_mat("atm_grey", Color(0.55, 0.56, 0.58), 0.0, 0.45)
			var box := MeshInstance3D.new()
			var abm := BoxMesh.new(); abm.size = size
			box.mesh = abm; box.material_override = grey
			box.position = p + Vector3(0, size.y * 0.5, 0)
			cv.add_child(box)
			var scr := MeshInstance3D.new()
			var sbm := BoxMesh.new(); sbm.size = Vector3(0.4, 0.3, 0.02)
			scr.mesh = sbm; scr.material_override = _col_mat("atm_dead", Color(0.02, 0.03, 0.04), 0.0, 0.1)
			scr.position = p + Vector3(0, 1.3, size.z * 0.5 + 0.01)
			cv.add_child(scr)
			cv._add_col(size, p + Vector3(0, size.y * 0.5, 0))
			_label(cv, "ATM — RUSAK", p + Vector3(0, size.y + 0.15, 0), 0.0, Color(0.85, 0.9, 1.0), true)
			return
		"rice":
			_add_rice(ctx, pr)
			return
		"scarecrow14":
			# l'Epouvantail du 14-ID : croix de bambou, tete de toile de jute, chapeau conique (caping)
			var bamboo := _col_mat("bamboo", Color(0.52, 0.44, 0.24), 0.0, 0.7)
			var burlap := _col_mat("burlap", Color(0.48, 0.38, 0.24), 0.0, 0.95)
			var rag := _col_mat("rag14", Color(0.28, 0.22, 0.18), 0.0, 0.95)
			var fwd := Vector3(0, 0, 1).rotated(Vector3.UP, yaw)
			var side := Vector3(1, 0, 0).rotated(Vector3.UP, yaw)
			for part in [[Vector3(0.07, 2.5, 0.07), Vector3(0, 1.25, 0), bamboo], [Vector3(1.6, 0.06, 0.06), Vector3(0, 1.75, 0), bamboo],
					[Vector3(0.62, 0.8, 0.26), Vector3(0, 1.45, 0), rag], [Vector3(0.18, 0.5, 0.2), Vector3(-0.42, 1.55, 0), rag], [Vector3(0.18, 0.5, 0.2), Vector3(0.42, 1.55, 0), rag]]:
				var bi := MeshInstance3D.new()
				var bm := BoxMesh.new(); bm.size = part[0]
				bi.mesh = bm; bi.material_override = part[2]
				var o: Vector3 = part[1]
				bi.position = p + side * o.x + Vector3(0, o.y, 0) + fwd * o.z
				bi.rotation.y = yaw
				cv.add_child(bi)
			var head := MeshInstance3D.new()
			var hs := SphereMesh.new(); hs.radius = 0.2; hs.height = 0.44
			head.mesh = hs; head.material_override = burlap; head.position = p + Vector3(0, 2.08, 0)
			cv.add_child(head)
			for ex in [-0.07, 0.07]:
				var eye := MeshInstance3D.new()
				var es := SphereMesh.new(); es.radius = 0.03; es.height = 0.06
				eye.mesh = es; eye.material_override = _col_mat("scare_eye", Color(0.02, 0.02, 0.02), 0.0, 0.9)
				eye.position = p + side * ex + Vector3(0, 2.12, 0) + fwd * 0.18
				cv.add_child(eye)
			var hat := MeshInstance3D.new()
			var hc := CylinderMesh.new(); hc.top_radius = 0.0; hc.bottom_radius = 0.42; hc.height = 0.22
			hat.mesh = hc; hat.material_override = bamboo; hat.position = p + Vector3(0, 2.36, 0)
			cv.add_child(hat)
			cv._add_col(Vector3(0.4, 2.4, 0.4), p + Vector3(0, 1.2, 0))
			return
		"mautilus_camp":
			# camp abandonne du culte Mautilus : feu eteint, pieux, lambeaux de robes rouges
			var red := _col_mat("mautilus_robe", Color(0.48, 0.06, 0.05), 0.0, 0.9)
			cv._add_box_st(ctx["dark"], Vector3(1.0, 0.08, 1.0), p + Vector3(0, 0.04, 0), 1.0, wox, woz)
			for k in 5:
				var a := float(k) * TAU / 5.0
				cv._add_box_st(ctx["wood"], Vector3(0.08, 1.6, 0.08), p + Vector3(cos(a) * 1.3, 0.8, sin(a) * 1.3), 0.6, wox, woz)
				var cl := MeshInstance3D.new()
				var cm := BoxMesh.new(); cm.size = Vector3(0.35, 0.5, 0.02)
				cl.mesh = cm; cl.material_override = red
				cl.position = p + Vector3(cos(a) * 1.3, 1.25, sin(a) * 1.3); cl.rotation.y = -a
				cv.add_child(cl)
			return
		"counter15":
			# caisse de la boutique : comptoir, caisse enregistreuse, bibelots, vitrine blanche
			cv._add_box_st(ctx["wood"], Vector3(size.x, size.y, size.z), p + Vector3(0, size.y * 0.5, 0), 0.6, wox, woz)
			cv._add_col(Vector3(size.x, size.y, size.z), p + Vector3(0, size.y * 0.5, 0))
			cv._add_box_st(ctx["metal"], Vector3(0.45, 0.3, 0.4), p + Vector3(-0.8, size.y + 0.15, 0), 1.0, wox, woz)
			for k in 4:
				cv._add_box_st(ctx["dark"], Vector3(0.12, 0.2, 0.12), p + Vector3(0.2 + k * 0.28, size.y + 0.1, 0.1), 1.0, wox, woz)
			var win := MeshInstance3D.new()
			var wm := BoxMesh.new(); wm.size = Vector3(3.6, 1.8, 0.05)
			win.mesh = wm; win.material_override = _col_mat("white_window", Color(1, 1, 1), 5.0)
			win.position = p + Vector3(0, 1.6, -1.6)
			cv.add_child(win)
			_label(cv, "TOKO TELEVISI  —  BUKA", p + Vector3(0, 2.75, -1.55), 0.0, Color(0.9, 0.3, 0.2))
			return
		"tvstack":
			_add_tvstack(ctx, pr)
			return
		"tubehead":
			# Kepala Tabung : pilier de cables de television enroules, tete = enorme tube cathodique
			var cable := _col_mat("tv_cable", Color(0.05, 0.05, 0.05), 0.0, 0.6)
			for k in 9:
				var ring := MeshInstance3D.new()
				var tm := TorusMesh.new(); tm.inner_radius = 0.28; tm.outer_radius = 0.5
				ring.mesh = tm; ring.material_override = cable
				ring.position = p + Vector3(sin(k * 1.3) * 0.06, 0.2 + k * 0.28, cos(k * 1.3) * 0.06)
				ring.rotation = Vector3(0.08 * sin(k), k * 0.7, 0)
				cv.add_child(ring)
			var fwd2 := Vector3(0, 0, 1).rotated(Vector3.UP, yaw)
			var tube := MeshInstance3D.new()
			var tb := BoxMesh.new(); tb.size = Vector3(1.3, 1.0, 1.1)
			tube.mesh = tb; tube.material_override = _col_mat("crt_case", Color(0.22, 0.2, 0.17), 0.0, 0.5)
			tube.position = p + Vector3(0, 3.0, 0); tube.rotation.y = yaw
			cv.add_child(tube)
			var face := MeshInstance3D.new()
			var fb := BoxMesh.new(); fb.size = Vector3(1.05, 0.78, 0.02)
			face.mesh = fb; face.material_override = _col_mat("tube_face", Color(0.92, 0.95, 1.0), 9.0)
			face.position = p + Vector3(0, 3.0, 0) + fwd2 * 0.56; face.rotation.y = yaw
			cv.add_child(face)
			for k in 4:
				var sm := MeshInstance3D.new()
				var sb := BoxMesh.new(); sb.size = Vector3(0.4, 0.32, 0.35)
				sm.mesh = sb; sm.material_override = _col_mat("crt_case", Color(0.22, 0.2, 0.17), 0.0, 0.5)
				sm.position = p + Vector3(0, 3.0, 0) + Vector3(0.72 * cos(k * PI * 0.5 + yaw), 0.35 * (k % 2), 0.72 * sin(k * PI * 0.5 + yaw))
				cv.add_child(sm)
			# faisceau de projecteur blanc (vertige)
			var spot := SpotLight3D.new()
			spot.light_color = Color(0.95, 0.97, 1.0); spot.light_energy = 6.0
			spot.spot_range = 22.0; spot.spot_angle = 16.0
			spot.position = p + Vector3(0, 3.0, 0) + fwd2 * 0.6
			spot.look_at_from_position(spot.position, spot.position + fwd2 + Vector3(0, -0.15, 0), Vector3.UP)
			cv.add_child(spot)
			# collision limitee au pilier de cables : on peut toujours le contourner
			cv._add_col(Vector3(0.8, 2.6, 0.8), p + Vector3(0, 1.3, 0))
			return
		"statue17":
			# gardien de pierre balinais (dwarapala) sur socle ; certains sont gonfles, difformes
			var stone := _col_mat("andesite", Color(0.30, 0.31, 0.29), 0.0, 0.92)
			var sw := 1.35 if bool(pr.get("swollen", false)) else 1.0
			cv._add_box_st(ctx["dark"], Vector3(0.8, 0.45, 0.8), p + Vector3(0, 0.225, 0), 1.0, wox, woz)
			cv._add_col(Vector3(0.8, 1.9, 0.8), p + Vector3(0, 0.95, 0))
			var moss := _col_mat("andesite_moss", Color(0.24, 0.29, 0.21), 0.0, 0.95)
			var pale := _col_mat("andesite_pale", Color(0.58, 0.57, 0.52), 0.0, 0.8)
			var fwd := Vector3(0, 0, 1).rotated(Vector3.UP, yaw)
			var side := Vector3(1, 0, 0).rotated(Vector3.UP, yaw)
			# gardien accroupi : jambes flechies, ventre rond, buste, tete grimacante, couronne
			var parts := [
				[0.15 * sw, 0.34, Vector3(-0.17, 0.62, 0.06), moss], [0.15 * sw, 0.34, Vector3(0.17, 0.62, 0.06), moss],   # genoux
				[0.27 * sw, 0.56, Vector3(0, 0.86, 0), stone],                                                    # ventre
				[0.23 * sw * sw, 0.46, Vector3(0, 1.22, -0.02), stone],                                           # buste
				[0.09 * sw, 0.4, Vector3(-0.28 * sw, 1.12, 0.07), stone], [0.09 * sw, 0.4, Vector3(0.28 * sw, 1.12, 0.07), stone],  # bras
				[0.18 * sw, 0.34, Vector3(0, 1.56, 0.02), stone],                                                 # tete
				[0.05, 0.08, Vector3(-0.07, 1.6, 0.17 * sw), pale], [0.05, 0.08, Vector3(0.07, 1.6, 0.17 * sw), pale],  # yeux exorbites
				[0.06, 0.05, Vector3(0, 1.5, 0.18 * sw), moss],                                                   # gueule
			]
			for part in parts:
				var smi := MeshInstance3D.new()
				var ssm := SphereMesh.new(); ssm.radius = float(part[0]); ssm.height = float(part[1]) * sw
				ssm.radial_segments = 24; ssm.rings = 12
				smi.mesh = ssm; smi.material_override = part[3]
				var o: Vector3 = part[2]
				smi.position = p + side * o.x + Vector3(0, o.y, 0) + fwd * o.z
				cv.add_child(smi)
			# crocs
			for fx in [-0.05, 0.05]:
				var fg := MeshInstance3D.new()
				var fgm := CylinderMesh.new(); fgm.top_radius = 0.0; fgm.bottom_radius = 0.015; fgm.height = 0.07
				fg.mesh = fgm; fg.material_override = pale
				fg.position = p + side * fx + Vector3(0, 1.47, 0) + fwd * (0.19 * sw)
				fg.rotation = Vector3(PI, yaw, 0)
				cv.add_child(fg)
			# couronne en flamme (gelungan) et massue tenue a droite
			var crown := MeshInstance3D.new()
			var crm := CylinderMesh.new(); crm.top_radius = 0.02; crm.bottom_radius = 0.17 * sw; crm.height = 0.34
			crown.mesh = crm; crown.material_override = moss
			crown.position = p + Vector3(0, 1.84, 0)
			cv.add_child(crown)
			var club := MeshInstance3D.new()
			var clm := CylinderMesh.new(); clm.top_radius = 0.07; clm.bottom_radius = 0.03; clm.height = 0.85
			club.mesh = clm; club.material_override = stone
			club.position = p + side * (0.36 * sw) + Vector3(0, 1.0, 0) + fwd * 0.16
			club.rotation = Vector3(0.25, yaw, 0)
			cv.add_child(club)
			# sarong a carreaux noir et blanc (poleng), typique des statues de Bali
			var pol := MeshInstance3D.new()
			var pcm := CylinderMesh.new(); pcm.top_radius = 0.24 * sw; pcm.bottom_radius = 0.3 * sw; pcm.height = 0.4
			pol.mesh = pcm; pol.material_override = _poleng_mat()
			pol.position = p + Vector3(0, 0.72, 0)
			cv.add_child(pol)
			return
		"bath17":
			# bain de la maison de bains : bassin carrele, eau chaude laiteuse
			var tile := _col_mat("bath_tile", Color(0.78, 0.74, 0.62), 0.0, 0.3)
			for wd in [[Vector3(size.x, size.y, 0.15), Vector3(0, size.y * 0.5, -size.z * 0.5)], [Vector3(size.x, size.y, 0.15), Vector3(0, size.y * 0.5, size.z * 0.5)],
					[Vector3(0.15, size.y, size.z), Vector3(-size.x * 0.5, size.y * 0.5, 0)], [Vector3(0.15, size.y, size.z), Vector3(size.x * 0.5, size.y * 0.5, 0)]]:
				var bw := MeshInstance3D.new()
				var bwm := BoxMesh.new(); bwm.size = wd[0]
				bw.mesh = bwm; bw.material_override = tile; bw.position = p + (wd[1] as Vector3)
				cv.add_child(bw)
			var wat := MeshInstance3D.new()
			var wpm := PlaneMesh.new(); wpm.size = Vector2(size.x - 0.15, size.z - 0.15)
			wat.mesh = wpm
			var wm := _col_mat("bath_water", Color(0.55, 0.70, 0.72), 0.05, 0.05) as StandardMaterial3D
			wm.metallic = 0.3
			wat.material_override = wm
			wat.position = p + Vector3(0, size.y - 0.12, 0)
			cv.add_child(wat)
			_label(cv, "MAISON DE BAINS", p + Vector3(0, 1.4, -size.z * 0.5 - 0.1), PI, Color(0.85, 0.75, 0.5), true)
			return
		"barrier17":
			# zone deformee : poteaux, ruban d'avertissement et panneaux
			for k in 4:
				var a := Vector3(size.x * 0.5, 0, size.z * 0.5).rotated(Vector3.UP, k * PI * 0.5)
				var b := Vector3(size.x * 0.5, 0, size.z * 0.5).rotated(Vector3.UP, (k + 1) * PI * 0.5)
				cv._add_box_st(ctx["metal"], Vector3(0.06, 1.0, 0.06), p + a + Vector3(0, 0.5, 0), 1.0, wox, woz)
				var tape := MeshInstance3D.new()
				var tbm2 := BoxMesh.new(); tbm2.size = Vector3((b - a).length(), 0.08, 0.01)
				tape.mesh = tbm2; tape.material_override = _col_mat("warn_tape", Color(0.95, 0.75, 0.05), 0.4, 0.6)
				tape.position = p + (a + b) * 0.5 + Vector3(0, 0.92, 0)
				tape.rotation.y = -atan2((b - a).z, (b - a).x)
				cv.add_child(tape)
				_label(cv, "DANGER — ZONE DÉFORMÉE", p + (a + b) * 0.5 * 1.01 + Vector3(0, 1.2, 0), -atan2((b - a).z, (b - a).x) + PI, Color(1.0, 0.85, 0.2))
			return
		"car":
			var sz := Vector3(size.z, 0, size.x) if absf(sin(yaw)) > 0.5 else Vector3(size.x, 0, size.z)
			_vehicle(ctx, p, sz, tint.darkened(0.25), "car", yaw)
			return
		"landmark":
			# pilier peint + numero de secteur (Level 1, repere tous les ~25 m)
			cv._add_box_st(ctx["wall"], size, p + Vector3(0, size.y * 0.5, 0), 0.5, wox, woz)
			cv._add_col(size, p + Vector3(0, size.y * 0.5, 0))
			var band := MeshInstance3D.new()
			var bm := BoxMesh.new(); bm.size = Vector3(size.x + 0.02, 0.5, size.z + 0.02)
			band.mesh = bm; band.material_override = _col_mat("band%d" % int(pr.get("tint", 0)), tint, 0.25)
			band.position = p + Vector3(0, 1.5, 0)
			cv.add_child(band)
			for k in 4:
				_label(cv, str(pr.get("text", "")), p + Vector3(0, 1.5, 0) + Vector3(0, 0, size.z * 0.5 + 0.02).rotated(Vector3.UP, k * PI * 0.5), k * PI * 0.5, Color(0.05, 0.05, 0.05))
			return
		"crate_stack":
			var mi := MeshInstance3D.new()
			var bm2 := BoxMesh.new(); bm2.size = size
			mi.mesh = bm2; mi.material_override = _col_mat("crate%d" % int(pr.get("tint", 0)), tint.lerp(Color(0.55, 0.42, 0.25), 0.5))
			mi.position = p + Vector3(0, size.y * 0.5, 0); mi.rotation.y = yaw
			cv.add_child(mi)
			cv._add_col(size, p + Vector3(0, size.y * 0.5, 0), yaw)
			return
		"castle", "inv_tower":
			var mi2 := MeshInstance3D.new()
			var bm3 := BoxMesh.new(); bm3.size = size
			mi2.mesh = bm3; mi2.material_override = (ctx["mats"] as BkrMaterials).wallpaper
			mi2.position = p + Vector3(0, size.y * 0.5, 0)
			cv.add_child(mi2)
			if kind == "castle":
				for k in 4:
					var tw := MeshInstance3D.new()
					var cm := CylinderMesh.new(); cm.top_radius = 2.2; cm.bottom_radius = 2.6; cm.height = size.y + 8.0
					tw.mesh = cm; tw.material_override = mi2.material_override
					tw.position = p + Vector3((k % 2 - 0.5) * size.x, (size.y + 8.0) * 0.5, (k / 2 - 0.5) * size.z)
					cv.add_child(tw)
			return
		"blind_window":
			cv._add_box_st(ctx["metal"], size + Vector3(0.12, 0.12, 0.04), p + Vector3(0, size.y * 0.5, 0), 1.0, wox, woz)
			cv._add_box_st(ctx["dark"], size, p + Vector3(0, size.y * 0.5, 0), 1.0, wox, woz)
			cv._add_col(size + Vector3(0, 0.95, 0), Vector3(p.x, (p.y + size.y) * 0.5, p.z))
			return
		"generator":
			cv._add_box_st(ctx["metal"], size, p + Vector3(0, size.y * 0.5, 0), 1.0, wox, woz)
			cv._add_box_st(ctx["lamp"], Vector3(0.2, 0.1, 0.02), p + Vector3(0, size.y * 0.8, size.z * 0.5 + 0.01), 1.0, wox, woz)
			cv._add_col(size, p + Vector3(0, size.y * 0.5, 0))
			return
		"void_gap":
			# Void Gap : noir absolu vu d'en haut (face unique tournee vers le ciel), invisible
			# par-dessous ou l'on ne voit que la sous-face intacte de la marche
			var gmi := MeshInstance3D.new()
			var gpm := PlaneMesh.new(); gpm.size = Vector2(size.x, size.z)
			gmi.mesh = gpm
			var gm := StandardMaterial3D.new()
			gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			gm.albedo_color = Color(0.0, 0.0, 0.0)
			gm.cull_mode = BaseMaterial3D.CULL_DISABLED   # la marche opaque juste dessous le masque vu d'en bas
			gm.disable_receive_shadows = true
			gmi.material_override = gm
			gmi.position = p
			gmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cv.add_child(gmi)
			return
		"bar33":
			# The Bar : alcove taillee dans le beton brut, comptoir, etageres de bouteilles, tabourets
			var conc := (ctx["mats"] as BkrMaterials).wallpaper
			var hw := size.x * 0.5; var hd := size.z * 0.5
			for wd in [[Vector3(size.x + 0.6, size.y, 0.3), Vector3(0, size.y * 0.5, -hd - 0.15)],
					[Vector3(0.3, size.y, size.z), Vector3(-hw - 0.15, size.y * 0.5, 0)],
					[Vector3(0.3, size.y, size.z), Vector3(hw + 0.15, size.y * 0.5, 0)],
					[Vector3(size.x + 0.6, 0.35, size.z + 0.3), Vector3(0, size.y + 0.17, 0)]]:
				var wm := MeshInstance3D.new()
				var wb := BoxMesh.new(); wb.size = wd[0]
				wm.mesh = wb; wm.material_override = conc; wm.position = p + (wd[1] as Vector3)
				cv.add_child(wm)
				cv._add_col(wd[0], p + (wd[1] as Vector3))
			# comptoir en bois sombre, plateau verni
			cv._add_box_st(ctx["wood"], Vector3(size.x - 0.6, 1.05, 0.55), p + Vector3(0, 0.525, 0.15), 0.6, wox, woz)
			var top := MeshInstance3D.new()
			var tbm := BoxMesh.new(); tbm.size = Vector3(size.x - 0.5, 0.05, 0.7)
			top.mesh = tbm; top.material_override = _col_mat("bar_top", Color(0.22, 0.11, 0.06), 0.0, 0.18)
			top.position = p + Vector3(0, 1.08, 0.15)
			cv.add_child(top)
			cv._add_col(Vector3(size.x - 0.6, 1.1, 0.6), p + Vector3(0, 0.55, 0.15))
			# etageres + bouteilles ambrees / vertes faiblement lumineuses
			for sh in 3:
				cv._add_box_st(ctx["wood"], Vector3(size.x - 0.4, 0.04, 0.28), p + Vector3(0, 1.25 + sh * 0.42, -hd + 0.16), 0.6, wox, woz)
				for bi in 9:
					var bot := MeshInstance3D.new()
					var cmb := CylinderMesh.new(); cmb.top_radius = 0.025; cmb.bottom_radius = 0.04; cmb.height = 0.3
					bot.mesh = cmb
					bot.material_override = _col_mat("bottle%d" % ((bi + sh) % 3), [Color(0.55, 0.30, 0.08), Color(0.12, 0.32, 0.12), Color(0.75, 0.70, 0.55)][(bi + sh) % 3], 0.35, 0.08)
					bot.position = p + Vector3(-hw + 0.5 + bi * (size.x - 1.0) / 8.0, 1.42 + sh * 0.42, -hd + 0.16)
					cv.add_child(bot)
			# tabourets
			for s in 3:
				var sx := -1.2 + s * 1.2
				cv._add_box_st(ctx["metal"], Vector3(0.05, 0.72, 0.05), p + Vector3(sx, 0.36, 0.85), 1.0, wox, woz)
				var seat := MeshInstance3D.new()
				var scm := CylinderMesh.new(); scm.top_radius = 0.19; scm.bottom_radius = 0.19; scm.height = 0.07
				seat.mesh = scm; seat.material_override = _col_mat("bar_seat", Color(0.35, 0.06, 0.05), 0.0, 0.55)
				seat.position = p + Vector3(sx, 0.75, 0.85)
				cv.add_child(seat)
			_label(cv, "THE BAR", p + Vector3(0, 0.93, 0.15 + 0.285), 0.0, Color(1.0, 0.75, 0.4))
			return
		"lighthouse_lens":
			# lanterne du phare (Level 7.7) : socle de fonte, lentille de Fresnel lumineuse
			cv._add_box_st(ctx["metal"], Vector3(1.1, 0.9, 1.1), p + Vector3(0, 0.45, 0), 1.0, wox, woz)
			cv._add_col(Vector3(1.1, 0.9, 1.1), p + Vector3(0, 0.45, 0))
			var lens := MeshInstance3D.new()
			var lcm := CylinderMesh.new(); lcm.top_radius = 0.38; lcm.bottom_radius = 0.46; lcm.height = 1.0; lcm.radial_segments = 24
			lens.mesh = lcm
			var lm := _col_mat("fresnel_lens", Color(1.0, 0.92, 0.68), 3.5, 0.05)
			lens.material_override = lm
			lens.position = p + Vector3(0, 1.45, 0)
			cv.add_child(lens)
			cv._add_box_st(ctx["metal"], Vector3(1.05, 0.08, 1.05), p + Vector3(0, 2.0, 0), 1.0, wox, woz)
			_label(cv, "PHARE", p + Vector3(0, 2.25, 0.7), 0.0, Color(1.0, 0.9, 0.6))
			return
		"embedded":
			var mi3 := MeshInstance3D.new()
			var bm4 := BoxMesh.new(); bm4.size = size
			mi3.mesh = bm4; mi3.material_override = (ctx["mats"] as BkrMaterials).door_mat
			mi3.position = p + Vector3(0, size.y * 0.5, 0); mi3.rotation = Vector3(0.25, yaw, 0.18)
			cv.add_child(mi3)
			cv._add_col(size * 0.8, p + Vector3(0, size.y * 0.4, 0), yaw)
			return
	# defaut : mur isole (lone_wall) oriente
	var b := Vector3(size.x, size.y, size.z)
	var mi4 := MeshInstance3D.new()
	var bm5 := BoxMesh.new(); bm5.size = b
	mi4.mesh = bm5; mi4.material_override = (ctx["mats"] as BkrMaterials).wallpaper
	mi4.position = p + Vector3(0, b.y * 0.5, 0); mi4.rotation.y = yaw
	cv.add_child(mi4)
	if bool(pr.get("col", true)):
		cv._add_col(b, p + Vector3(0, b.y * 0.5, 0), yaw)

# ------------------------------------------------------------------ L10-ID : maisons qui changent
# Une maison = 4 variantes (couleur, toit, terrasse) dans le meme gabarit ; une seule est visible.
# Le directeur remplace la variante quand personne ne regarde (anomalie spatiale du wiki).
const HOUSE10_WALL := [Color(0.86, 0.82, 0.68), Color(0.66, 0.78, 0.66), Color(0.62, 0.74, 0.84), Color(0.88, 0.66, 0.58)]
const HOUSE10_ROOF := [Color(0.62, 0.28, 0.18), Color(0.25, 0.26, 0.28), Color(0.32, 0.45, 0.62), Color(0.42, 0.30, 0.20)]
static func _add_house10(ctx: Dictionary, pr: Dictionary) -> void:
	var cv: ChunkView = ctx["cv"]
	var p := Vector3(float(pr["x"]), 0.0, float(pr["z"]))
	var w := float(pr["w"]); var d := float(pr["d"]); var h := float(pr["h"])
	var root := Node3D.new()
	root.position = p
	root.rotation.y = float(pr.get("yaw", 0.0))
	root.set_meta("house10", str(pr.get("hid", "")))
	cv.add_child(root)
	var glass := _col_mat("house10_glass", Color(0.03, 0.04, 0.05), 0.0, 0.1)
	var wood := _col_mat("house10_door", Color(0.38, 0.24, 0.14), 0.0, 0.6)
	for v in 4:
		var vn := Node3D.new()
		vn.name = "v%d" % v
		vn.visible = v == int(pr.get("var", 0))
		root.add_child(vn)
		var wallm := _col_mat("house10_wall%d" % v, HOUSE10_WALL[v], 0.0, 0.92)
		var roofm := _col_mat("house10_roof%d" % v, HOUSE10_ROOF[v], 0.0, 0.7)
		var body := MeshInstance3D.new()
		var bm := BoxMesh.new(); bm.size = Vector3(w, h, d)
		body.mesh = bm; body.material_override = wallm; body.position = Vector3(0, h * 0.5, 0)
		vn.add_child(body)
		if v == 1:
			# toit plat a acrotere
			var slab := MeshInstance3D.new()
			var sm := BoxMesh.new(); sm.size = Vector3(w + 0.3, 0.35, d + 0.3)
			slab.mesh = sm; slab.material_override = roofm; slab.position = Vector3(0, h + 0.17, 0)
			vn.add_child(slab)
		else:
			# toit a deux pans en tuiles (ou tole bleue)
			var roof := MeshInstance3D.new()
			var rm := PrismMesh.new(); rm.size = Vector3(w + 0.7, 1.3 if v != 3 else 1.7, d + 0.8)
			roof.mesh = rm; roof.material_override = roofm; roof.position = Vector3(0, h + rm.size.y * 0.5, 0)
			vn.add_child(roof)
		if v == 2:
			# terrasse couverte sur deux poteaux
			for sx in [-w * 0.35, w * 0.35]:
				var post := MeshInstance3D.new()
				var pm := BoxMesh.new(); pm.size = Vector3(0.14, h - 0.4, 0.14)
				post.mesh = pm; post.material_override = wallm; post.position = Vector3(sx, (h - 0.4) * 0.5, d * 0.5 + 1.0)
				vn.add_child(post)
			var awn := MeshInstance3D.new()
			var am := BoxMesh.new(); am.size = Vector3(w * 0.85, 0.08, 1.3)
			awn.mesh = am; awn.material_override = roofm; awn.position = Vector3(0, h - 0.36, d * 0.5 + 0.62)
			vn.add_child(awn)
		# facade avant (+z local) : porte et deux fenetres noires
		var door := MeshInstance3D.new()
		var dm := BoxMesh.new(); dm.size = Vector3(0.9, 2.05, 0.05)
		door.mesh = dm; door.material_override = wood; door.position = Vector3(0.0 if v % 2 == 0 else -w * 0.25, 1.03, d * 0.5 + 0.03)
		vn.add_child(door)
		for wx in [-w * 0.3, w * 0.3]:
			if v % 2 == 1 and wx < 0.0:
				continue
			var win := MeshInstance3D.new()
			var wm := BoxMesh.new(); wm.size = Vector3(0.9, 0.85, 0.05)
			win.mesh = wm; win.material_override = glass; win.position = Vector3(wx, 1.55, d * 0.5 + 0.03)
			vn.add_child(win)
			var sill := MeshInstance3D.new()
			var slm := BoxMesh.new(); slm.size = Vector3(1.05, 0.06, 0.12)
			sill.mesh = slm; sill.material_override = wood; sill.position = Vector3(wx, 1.1, d * 0.5 + 0.06)
			vn.add_child(sill)
	cv._add_col(Vector3(w, h, d), p + Vector3(0, h * 0.5, 0))

# texture de facade de la tour Abiprasada : grille de fenetres, certaines allumees
static var _tower_tex_cache: ImageTexture = null
static func _tower_tex() -> ImageTexture:
	if _tower_tex_cache != null:
		return _tower_tex_cache
	var img := Image.create(24, 132, false, Image.FORMAT_RGB8)
	img.fill(Color(0.07, 0.07, 0.08))
	var rng := RandomNumberGenerator.new(); rng.seed = 10115
	for fy in 33:
		for fx in 6:
			var lit := rng.randf() < 0.42
			var col := Color(1.0, 0.82, 0.5) * rng.randf_range(0.7, 1.0) if lit else Color(0.12, 0.13, 0.15)
			for yy in 2:
				for xx in 2:
					img.set_pixel(fx * 4 + 1 + xx, fy * 4 + 1 + yy, col)
	_tower_tex_cache = ImageTexture.create_from_image(img)
	return _tower_tex_cache