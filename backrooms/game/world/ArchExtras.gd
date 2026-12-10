# ArchExtras.gd — constructeur geometrique haute performance (SurfaceTool fusionne)
# pour l'architecture multi-etages et liminale inspiree des videos Backrooms & du Wiki :
# escaliers 3D montants/descendants, mezzanines a garde-corps, puits abyssaux (Pitfalls),
# tunnels cylindriques ronds praticables, toboggans tubulaires glissants, mobilier reel
# (bureaux + moniteurs CRT, canapes, etageres, classeurs) et anomalies non-euclidiennes.
class_name BkrArchExtras
extends RefCounted

# Ajoute un escalier 3D praticable (14 marches visuelles + rampe de collision lisse sans accroc)
static func build_staircase(
	chunk: ChunkView, st_main: SurfaceTool, st_trim: SurfaceTool,
	start_pos: Vector3, dir_vec: Vector3, width: float, rise_h: float, run_len: float,
	uv_s: float, wox: float, woz: float, with_railing: bool = true
) -> void:
	# marches normees (EN 15288 / rapport Poolrooms regle 25) : ~0,17 m de hauteur chacune
	var n_steps := clampi(roundi(absf(rise_h) / 0.17), 1, 80)
	var step_h := rise_h / float(n_steps)
	var step_d := run_len / float(n_steps)
	var along_z := absf(dir_vec.z) > 0.5
	var sign_d := signf(dir_vec.z if along_z else dir_vec.x)

	for i in n_steps:
		var prog := (float(i) + 0.5) * step_d * sign_d
		var cy := start_pos.y + (float(i) + 0.5) * step_h
		var bsize := Vector3(width, step_h, step_d + 0.03) if along_z else Vector3(step_d + 0.03, step_h, width)
		var bpos := start_pos + (Vector3(0, 0, prog) if along_z else Vector3(prog, 0, 0))
		bpos.y = cy
		chunk._add_box_st(st_main, bsize, bpos, uv_s, wox, woz)
		# Nez de marche sombre antiderapant
		var nsize := Vector3(width + 0.02, 0.03, 0.05) if along_z else Vector3(0.05, 0.03, width + 0.02)
		var npos := bpos + Vector3(0, step_h * 0.5, -step_d * 0.45 * sign_d if along_z else 0.0)
		if not along_z:
			npos.x -= step_d * 0.45 * sign_d
		chunk._add_box_st(st_trim, nsize, npos, 0.5, 0, 0)

	# Garde-corps lateraux d'escalier
	if with_railing and absf(rise_h) > 0.6:
		for side in [-1.0, 1.0]:
			for u: float in [0.0, 0.5, 1.0]:
				var ppos := start_pos + dir_vec * (u * run_len)
				ppos.y = start_pos.y + u * rise_h + 0.52
				if along_z: ppos.x += side * (width * 0.48)
				else: ppos.z += side * (width * 0.48)
				chunk._add_box_st(st_trim, Vector3(0.06, 0.95, 0.06), ppos, 0.5, 0, 0)

	# Rampe de collision inclinee unique ultra-fluide pour CharacterBody3D !
	var hyp := sqrt(run_len * run_len + rise_h * rise_h)
	var pitch := atan2(rise_h, run_len)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(width, 0.18, hyp) if along_z else Vector3(hyp, 0.18, width)
	col.shape = sh
	var mid := start_pos + dir_vec * (run_len * 0.5)
	mid.y = start_pos.y + rise_h * 0.5 - 0.06
	col.position = mid
	if along_z:
		col.rotation.x = -pitch * sign_d
	else:
		col.rotation.z = pitch * sign_d
	chunk.add_child(col)

# Ajoute un tunnel cylindrique rond praticable ("passage etroit avec un truc rond" !)
static func build_round_tunnel(
	chunk: ChunkView, st_wall: SurfaceTool, st_trim: SurfaceTool,
	center: Vector3, radius: float, length: float, along_x: bool,
	uv_s: float, wox: float, woz: float
) -> void:
	var segs := 16
	var hlen := length * 0.5
	var thick := 0.22
	var off := Vector3(wox, 0.0, woz)

	for k in segs:
		# Laisse un léger plat praticable tout en bas (segments 11..12) ou cylindre complet
		var a0 := float(k) * TAU / float(segs)
		var a1 := float(k + 1) * TAU / float(segs)
		var c0 := cos(a0); var s0 := sin(a0)
		var c1 := cos(a1); var s1 := sin(a1)
		var r_in := radius
		var r_out := radius + thick

		# Paroi interne visible (normale pointant vers l'interieur du tunnel !)
		var n_in := -Vector3(0, s0 + s1, c0 + c1).normalized() if along_x else -Vector3(c0 + c1, s0 + s1, 0).normalized()
		var pa := center + (Vector3(-hlen, s0 * r_in, c0 * r_in) if along_x else Vector3(c0 * r_in, s0 * r_in, -hlen))
		var pb := center + (Vector3(-hlen, s1 * r_in, c1 * r_in) if along_x else Vector3(c1 * r_in, s1 * r_in, -hlen))
		var pc := center + (Vector3( hlen, s1 * r_in, c1 * r_in) if along_x else Vector3(c1 * r_in, s1 * r_in,  hlen))
		var pd := center + (Vector3( hlen, s0 * r_in, c0 * r_in) if along_x else Vector3(c0 * r_in, s0 * r_in,  hlen))
		var tg := Plane(1, 0, 0, 1) if along_x else Plane(0, 0, 1, 1)
		# Ordre inverse pour face interne + externe
		chunk._quad_uv(st_wall, pd, pc, pb, pa, n_in, tg, uv_s, off, 0 if along_x else 2)
		var pa2 := center + (Vector3(-hlen, s0 * r_out, c0 * r_out) if along_x else Vector3(c0 * r_out, s0 * r_out, -hlen))
		var pb2 := center + (Vector3(-hlen, s1 * r_out, c1 * r_out) if along_x else Vector3(c1 * r_out, s1 * r_out, -hlen))
		var pc2 := center + (Vector3( hlen, s1 * r_out, c1 * r_out) if along_x else Vector3(c1 * r_out, s1 * r_out,  hlen))
		var pd2 := center + (Vector3( hlen, s0 * r_out, c0 * r_out) if along_x else Vector3(c0 * r_out, s0 * r_out,  hlen))
		chunk._quad_uv(st_wall, pa2, pb2, pc2, pd2, -n_in, tg, uv_s, off, 0 if along_x else 2)

		# Collisions octogonales autour du cylindre pour marcher dedans sans pouvoir traverser les bords
		if k % 2 == 0:
			var ang_m := (a0 + a1) * 0.5
			var cm := cos(ang_m); var sm := sin(ang_m)
			var col := CollisionShape3D.new()
			var sh := BoxShape3D.new()
			var chord := radius * 0.85
			sh.size = Vector3(length, thick, chord) if along_x else Vector3(chord, thick, length)
			col.shape = sh
			col.position = center + (Vector3(0, sm * (radius + 0.08), cm * (radius + 0.08)) if along_x else Vector3(cm * (radius + 0.08), sm * (radius + 0.08), 0))
			if along_x: col.rotation.x = -ang_m + PI * 0.5
			else: col.rotation.z = ang_m - PI * 0.5
			chunk.add_child(col)

	# Anneaux de renfort circulaires tous les 3 m a l'interieur du tunnel
	for r_off in [-hlen + 0.6, 0.0, hlen - 0.6]:
		for k in segs:
			var a := float(k) * TAU / float(segs)
			var bpos := center + (Vector3(r_off, sin(a) * (radius - 0.03), cos(a) * (radius - 0.03)) if along_x else Vector3(cos(a) * (radius - 0.03), sin(a) * (radius - 0.03), r_off))
			chunk._add_box_st(st_trim, Vector3(0.10, 0.14, 0.14), bpos, 0.5, 0, 0)

# Ajoute un toboggan tubulaire / gouttiere coloree brillante ("toboggans" Poolrooms / Playrooms !)
static func build_tubular_slide(
	chunk: ChunkView, top_pos: Vector3, dir_vec: Vector3, drop_h: float, run_len: float, color_idx: int
) -> Dictionary:
	var colors := [
		Color(0.78, 0.14, 0.14), # Rouge fibre de verre
		Color(0.12, 0.44, 0.78), # Bleu piscine
		Color(0.84, 0.66, 0.12), # Jaune liminal
		Color(0.14, 0.68, 0.64), # Turquoise
	]
	var col_mat := StandardMaterial3D.new()
	col_mat.albedo_color = colors[posmod(color_idx, colors.size())]
	col_mat.roughness = 0.12
	col_mat.metallic = 0.05
	col_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n_segs := 14
	var rad := 0.62
	var arc_pts := 11 # gouttiere 240 degres (demi-tube haut ouvert pour glisser dedans !)
	var right := Vector3(-dir_vec.z, 0.0, dir_vec.x).normalized()

	for i in n_segs:
		var u0 := float(i) / float(n_segs)
		var u1 := float(i + 1) / float(n_segs)
		# Courbe en S douce de toboggan (pente raide au milieu, atterrissage horizontal en bas !)
		var y0 := top_pos.y - drop_h * (u0 * u0 * (3.0 - 2.0 * u0))
		var y1 := top_pos.y - drop_h * (u1 * u1 * (3.0 - 2.0 * u1))
		var sway0 := sin(u0 * PI) * 0.65
		var sway1 := sin(u1 * PI) * 0.65
		var c0 := Vector3(top_pos.x, y0 + rad, top_pos.z) + dir_vec * (u0 * run_len) + right * sway0
		var c1 := Vector3(top_pos.x, y1 + rad, top_pos.z) + dir_vec * (u1 * run_len) + right * sway1

		for a_i in (arc_pts - 1):
			var ang0 := -PI * 1.15 + (float(a_i) / float(arc_pts - 1)) * (PI * 1.30)
			var ang1 := -PI * 1.15 + (float(a_i + 1) / float(arc_pts - 1)) * (PI * 1.30)
			var off00 := right * (sin(ang0) * rad) + Vector3(0, cos(ang0) * rad, 0)
			var off01 := right * (sin(ang1) * rad) + Vector3(0, cos(ang1) * rad, 0)
			var p00 := c0 + off00; var p01 := c0 + off01
			var p11 := c1 + off01; var p10 := c1 + off10_fix(off00)
			var nrm := (-off00 - off01).normalized()
			st.set_normal(nrm); st.add_vertex(p00)
			st.set_normal(nrm); st.add_vertex(p01)
			st.set_normal(nrm); st.add_vertex(p11)
			st.set_normal(nrm); st.add_vertex(p00)
			st.set_normal(nrm); st.add_vertex(p11)
			st.set_normal(nrm); st.add_vertex(p10)

	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = col_mat
	chunk.add_child(mi)

	# Rampe physique glissante sous le toboggan
	var hyp := sqrt(run_len * run_len + drop_h * drop_h)
	var col := CollisionShape3D.new()
	var bsh := BoxShape3D.new()
	bsh.size = Vector3(1.1, 0.12, hyp) if absf(dir_vec.z) > 0.5 else Vector3(hyp, 0.12, 1.1)
	col.shape = bsh
	var mid := top_pos + dir_vec * (run_len * 0.5)
	mid.y = top_pos.y - drop_h * 0.5
	col.position = mid
	var pitch := atan2(drop_h, run_len)
	if absf(dir_vec.z) > 0.5:
		col.rotation.x = pitch * signf(dir_vec.z)
	else:
		col.rotation.z = -pitch * signf(dir_vec.x)
	chunk.add_child(col)

	return {
		"start": top_pos,
		"end": top_pos + dir_vec * run_len - Vector3(0, drop_h, 0),
		"dir": (dir_vec * run_len + Vector3(0, -drop_h, 0)).normalized(),
	}

static func off10_fix(v: Vector3) -> Vector3:
	return v

static var _gltf_cache: Dictionary = {}
# le prechargement des Poolrooms remplit ce cache depuis un thread de travail
static var _cache_mx := Mutex.new()

static func _cache_put(k: String, m: ArrayMesh) -> void:
	_cache_mx.lock()
	_gltf_cache[k] = m
	_cache_mx.unlock()

static func _mip_tex(t: Texture2D) -> Texture2D:
	if t is ImageTexture:
		var img := (t as ImageTexture).get_image()
		if img != null and not img.is_empty() and not img.has_mipmaps():
			img.generate_mipmaps()
			return ImageTexture.create_from_image(img)
	return t

static func _prepare_gltf_mat(mat: Material) -> Material:
	if mat is BaseMaterial3D:
		var bm := (mat as BaseMaterial3D).duplicate() as BaseMaterial3D
		if bm.albedo_texture != null: bm.albedo_texture = _mip_tex(bm.albedo_texture)
		if bm.normal_texture != null: bm.normal_texture = _mip_tex(bm.normal_texture)
		if bm.orm_texture != null: bm.orm_texture = _mip_tex(bm.orm_texture)
		if bm.roughness_texture != null: bm.roughness_texture = _mip_tex(bm.roughness_texture)
		if bm.metallic_texture != null: bm.metallic_texture = _mip_tex(bm.metallic_texture)
		if bm.ao_texture != null: bm.ao_texture = _mip_tex(bm.ao_texture)
		return bm
	return mat

# Charge et fusionne un modele glTF CC0 Poly Haven depuis le disque (sans dependre de .godot/imported)
static func _load_gltf_mesh(rel_path: String) -> ArrayMesh:
	_cache_mx.lock()
	var hit := _gltf_cache.has(rel_path)
	var cached: ArrayMesh = _gltf_cache.get(rel_path)
	_cache_mx.unlock()
	if hit:
		return cached
	# « chemin.gltf#motif » : ne garde que les noeuds dont le nom commence par le motif, et
	# « !motif » les exclut (fichiers Poly Haven qui rangent plusieurs variantes cote a cote)
	var keep := ""
	var drop := ""
	var file_p := rel_path
	if rel_path.contains("#"):
		file_p = rel_path.get_slice("#", 0)
		var flt := rel_path.get_slice("#", 1)
		keep = flt.get_slice("!", 0)
		if flt.contains("!"):
			drop = flt.get_slice("!", 1)
	var abs_p := ("res://" + file_p)
	if not FileAccess.file_exists(abs_p):
		_cache_put(rel_path, null)
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(abs_p, state)
	if err != OK:
		_cache_put(rel_path, null)
		return null
	var root := doc.generate_scene(state) as Node3D
	if root == null:
		_cache_put(rel_path, null)
		return null

	var by_mat: Dictionary = {}
	var mat_list: Array = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var m: Mesh = null
		if n is MeshInstance3D:
			m = (n as MeshInstance3D).mesh
		elif n is ImporterMeshInstance3D and (n as ImporterMeshInstance3D).mesh != null:
			m = (n as ImporterMeshInstance3D).mesh.get_mesh()
		if m != null and keep != "" and not str(n.name).begins_with(keep):
			m = null
		if m != null and drop != "" and str(n.name).contains(drop):
			m = null
		if m != null:
			var xf := Transform3D.IDENTITY
			var cur: Node = n
			while cur != null and cur != root:
				if cur is Node3D:
					xf = (cur as Node3D).transform * xf
				cur = cur.get_parent()
			for si in m.get_surface_count():
				var orig_mat := m.surface_get_material(si)
				if not by_mat.has(orig_mat):
					var st := SurfaceTool.new()
					st.begin(Mesh.PRIMITIVE_TRIANGLES)
					var prep_mat := _prepare_gltf_mat(orig_mat)
					by_mat[orig_mat] = {"st": st, "mat": prep_mat}
					mat_list.append(orig_mat)
				(by_mat[orig_mat]["st"] as SurfaceTool).append_from(m, si, xf)
		for c in n.get_children():
			stack.append(c)
	root.free()

	var merged := ArrayMesh.new()
	for key_m in mat_list:
		var entry: Dictionary = by_mat[key_m]
		var st_m: SurfaceTool = entry["st"]
		st_m.commit(merged)
		var s_idx := merged.get_surface_count() - 1
		if s_idx >= 0 and entry["mat"] != null:
			merged.surface_set_material(s_idx, entry["mat"])
	_cache_put(rel_path, merged)
	return merged

# GLB mis a l'echelle reelle : la plus grande dimension horizontale vaut 'size' metres
static func _spawn_sized(chunk: ChunkView, rel_path: String, pos: Vector3, yaw: float, size: float, deform_tf: Transform3D) -> void:
	var mesh := _load_gltf_mesh(rel_path)
	if mesh == null:
		return
	var ab := mesh.get_aabb()
	var k := size / maxf(0.001, maxf(ab.size.x, ab.size.z))
	var b := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * k)
	var center := ab.get_center()
	var p := pos - b * Vector3(center.x, ab.position.y + ab.size.y * 0.5, center.z)
	_spawn_gltf(chunk, rel_path, Transform3D(b, p), deform_tf)

# Modele Poly Haven a l'echelle reelle, pose par le bas (anchor 0), pendu par le haut (anchor 1) ;
# height > 0 force une hauteur (canard geant). Rend false si le modele n'est pas installe.
static func spawn_native(chunk: Node3D, rel_path: String, pos: Vector3, yaw: float, anchor: int = 0,
		height: float = 0.0, deform_tf: Transform3D = Transform3D.IDENTITY, shadows: bool = true) -> bool:
	var mesh := _load_gltf_mesh(rel_path)
	if mesh == null or mesh.get_surface_count() == 0:
		return false
	var ab := mesh.get_aabb()
	var k := height / maxf(0.001, ab.size.y) if height > 0.0 else 1.0
	var b := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * k)
	var c := ab.get_center()
	var ref_y := ab.position.y if anchor == 0 else ab.position.y + ab.size.y
	var p := pos - b * Vector3(c.x, ref_y, c.z)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = deform_tf * Transform3D(b, p)
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.visibility_range_end = 45.0
	mi.visibility_range_end_margin = 6.0
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chunk.add_child(mi)
	return true

# Precharge tout ce qu'un chunk des Poolrooms peut demander, sur un thread de travail lance a l'entree
# du niveau (warm_pool_assets_async) : sans cela, le premier chunk qui contient un modele ou une
# matiere coutait jusqu'a 700 ms d'un coup sur le thread principal.
static func warm_pool_assets_async(mats: BkrMaterials) -> int:
	return WorkerThreadPool.add_task(func(): warm_pool_assets(mats), false, "prechargement Poolrooms")

static func warm_pool_assets(mats: BkrMaterials) -> void:
	for id in ["WetFloorSign_01", "rubber_duck_toy", "marble_bust_01", "gothic_statue", "lifebuoy",
			"industrial_wall_sconce", "caged_hanging_light", "plastic_monobloc_chair_01",
			"modular_industrial_pipes_01", "painted_wooden_bench", "steel_frame_shelves_01", "power_box_01"]:
		_load_gltf_mesh(ph(id))
	_load_gltf_mesh(ph("metal_trash_can") + "#metal_trash_can!rust")
	_load_gltf_mesh(ph("flood_lights") + "#flood_lights_wall_")
	for glb in ["swim-starting-block.glb", "diving-board.glb", "life-buoy-ring.glb", "lifebuoy-ring.glb",
			"weathered-red-lifebuoy.glb", "foam-pool-noodle.glb", "swim-kickboard.glb", "pool-lane-rope.glb"]:
		_load_gltf_mesh("assets/poolrooms/props/" + glb)
	if mats != null:
		for k in ["black", "chess_b", "pool_hex", "green", "stained", "pool_subway", "mosaic", "red",
				"chess_w", "inox", "concrete", "rust", "tank", "sauna", "wood_dark", "hotel_wall",
				"red_paint", "locker", "statue", "duck", "glass", "porthole", "emit_blue", "emit_red"]:
			mats.pool_kind(k)

const PH := "assets/furniture/%s/%s_1k.gltf"
static func ph(id: String) -> String:
	return PH % [id, id]

static var _ring_mat: StandardMaterial3D = null
static var _ball_mat: StandardMaterial3D = null

# bouee gonflable rayee (aucun modele CC0 fiable : tore genere, quartiers blanc / rouge)
static func _build_swim_ring(chunk: ChunkView, pos: Vector3, yaw: float) -> void:
	if _ring_mat == null:
		var img := Image.create(64, 8, false, Image.FORMAT_RGB8)
		for x in 64:
			var red := (x / 8) % 2 == 0
			for y in 8:
				img.set_pixel(x, y, Color(0.92, 0.18, 0.16) if red else Color(0.96, 0.95, 0.92))
		_ring_mat = StandardMaterial3D.new()
		_ring_mat.albedo_texture = ImageTexture.create_from_image(img)
		_ring_mat.roughness = 0.28
		_ring_mat.clearcoat_enabled = true
	var tm := TorusMesh.new()
	tm.inner_radius = 0.2
	tm.outer_radius = 0.45
	var mi := MeshInstance3D.new()
	mi.mesh = tm
	mi.material_override = _ring_mat
	mi.position = pos
	mi.rotation = Vector3(0.06, yaw, 0.04)
	chunk.add_child(mi)

static var _statue_mat: StandardMaterial3D = null
static var _duck_mat: StandardMaterial3D = null
static var _beak_mat: StandardMaterial3D = null

# statue blanche de galerie (POOLS ch. 2/5) : socle, corps et tete en marbre lisse
static func _build_statue(chunk: ChunkView, pos: Vector3, yaw: float) -> void:
	if _statue_mat == null:
		_statue_mat = StandardMaterial3D.new()
		_statue_mat.albedo_color = Color(0.93, 0.93, 0.91)
		_statue_mat.roughness = 0.32
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	chunk.add_child(root)
	var parts := [[BoxMesh.new(), Vector3(0.9, 0.9, 0.9), Vector3(0, 0.45, 0)],
		[CapsuleMesh.new(), Vector3(0.32, 1.25, 0), Vector3(0, 1.55, 0)],
		[SphereMesh.new(), Vector3(0.2, 0.4, 0), Vector3(0, 2.38, 0)]]
	for pp in parts:
		var mi := MeshInstance3D.new()
		var mesh: PrimitiveMesh = pp[0]
		var sz: Vector3 = pp[1]
		if mesh is BoxMesh: (mesh as BoxMesh).size = sz
		elif mesh is CapsuleMesh:
			(mesh as CapsuleMesh).radius = sz.x; (mesh as CapsuleMesh).height = sz.y
		elif mesh is SphereMesh:
			(mesh as SphereMesh).radius = sz.x; (mesh as SphereMesh).height = sz.y
		mi.mesh = mesh
		mi.material_override = _statue_mat
		mi.position = pp[2]
		root.add_child(mi)
	chunk._add_col(Vector3(0.9, 2.6, 0.9), pos + Vector3(0, 1.3, 0))

# canard en caoutchouc geant (Dreamcore, POOLS) : corps, tete, bec orange
static func _build_duck(chunk: ChunkView, pos: Vector3, yaw: float, s: float) -> void:
	if _duck_mat == null:
		_duck_mat = StandardMaterial3D.new(); _duck_mat.albedo_color = Color(1.0, 0.82, 0.08); _duck_mat.roughness = 0.28
		_beak_mat = StandardMaterial3D.new(); _beak_mat.albedo_color = Color(1.0, 0.45, 0.05); _beak_mat.roughness = 0.3
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	chunk.add_child(root)
	var body := MeshInstance3D.new()
	var bm := SphereMesh.new(); bm.radius = 0.5 * s; bm.height = 0.7 * s
	body.mesh = bm; body.material_override = _duck_mat; body.position = Vector3(0, 0.3 * s, 0)
	body.scale = Vector3(1.3, 1.0, 1.0)
	root.add_child(body)
	var head := MeshInstance3D.new()
	var hm := SphereMesh.new(); hm.radius = 0.28 * s; hm.height = 0.56 * s
	head.mesh = hm; head.material_override = _duck_mat; head.position = Vector3(0.35 * s, 0.78 * s, 0)
	root.add_child(head)
	var beak := MeshInstance3D.new()
	var km := BoxMesh.new(); km.size = Vector3(0.22, 0.07, 0.2) * s
	beak.mesh = km; beak.material_override = _beak_mat; beak.position = Vector3(0.62 * s, 0.74 * s, 0)
	root.add_child(beak)
	chunk._add_col(Vector3(1.3, 1.0, 1.0) * s, pos + Vector3(0, 0.5 * s, 0))

# ballon de plage a six quartiers
static func _build_beach_ball(chunk: ChunkView, pos: Vector3) -> void:
	if _ball_mat == null:
		var img := Image.create(96, 8, false, Image.FORMAT_RGB8)
		var cols := [Color(0.95, 0.2, 0.18), Color(0.97, 0.96, 0.93), Color(0.2, 0.45, 0.9), Color(0.97, 0.96, 0.93), Color(0.98, 0.78, 0.15), Color(0.97, 0.96, 0.93)]
		for x in 96:
			for y in 8:
				img.set_pixel(x, y, cols[x / 16])
		_ball_mat = StandardMaterial3D.new()
		_ball_mat.albedo_texture = ImageTexture.create_from_image(img)
		_ball_mat.roughness = 0.3
	var sm := SphereMesh.new()
	sm.radius = 0.25
	sm.height = 0.5
	var mi := MeshInstance3D.new()
	mi.mesh = sm
	mi.material_override = _ball_mat
	mi.position = pos
	chunk.add_child(mi)

# echelle de bassin en inox 316 brosse : deux main-courantes cintrees + 3 marches
static func _build_pool_ladder(chunk: ChunkView, st_metal: SurfaceTool, pos: Vector3, yaw_q: int) -> void:
	var along_x := yaw_q % 2 == 1
	var p := Vector3(pos.x, 0.0, pos.z)
	for side: float in [-0.25, 0.25]:
		var o := Vector3(0, 0, side) if along_x else Vector3(side, 0, 0)
		chunk._add_box_st(st_metal, Vector3(0.045, 1.9, 0.045), p + o + Vector3(0, -0.15, 0), 1.0, 0, 0)
		chunk._add_box_st(st_metal, Vector3(0.045, 0.045, 0.35) if not along_x else Vector3(0.35, 0.045, 0.045),
			p + o + Vector3(0, 0.8, 0) + (Vector3(-0.17, 0, 0) if along_x else Vector3(0, 0, -0.17)), 1.0, 0, 0)
	for k in 3:
		chunk._add_box_st(st_metal, Vector3(0.08, 0.03, 0.5) if along_x else Vector3(0.5, 0.03, 0.08), p + Vector3(0, -0.2 - k * 0.3, 0), 1.0, 0, 0)

static func _spawn_gltf(
	chunk: ChunkView, rel_path: String, local_tf: Transform3D,
	deform_tf: Transform3D = Transform3D.IDENTITY, vis_end: float = 24.0
) -> bool:
	var mesh := _load_gltf_mesh(rel_path)
	if mesh == null or mesh.get_surface_count() == 0:
		return false
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = deform_tf * local_tf
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.visibility_range_end = vis_end
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	if rel_path.find("fluorescent") >= 0:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chunk.add_child(mi)
	return true

# Mobilier reel statique CC0 glTF (Poly Haven) & anomalies bizarres !
static func build_furniture(
	chunk: ChunkView, st_wood: SurfaceTool, st_metal: SurfaceTool, st_dark: SurfaceTool,
	kind: String, pos: Vector3, yaw_q: int, ceiling_h: float,
	deform_tf: Transform3D = Transform3D.IDENTITY
) -> void:
	var rot_x := (yaw_q % 2 == 1)
	var yaw_rad := float(posmod(yaw_q, 4)) * (PI * 0.5)
	var basis_y := Basis(Vector3.UP, yaw_rad)
	match kind:
		"desk_crt":
			var dw := 1.72 if not rot_x else 0.82
			var dd := 0.82 if not rot_x else 1.72
			var ok_desk := _spawn_gltf(
				chunk, "assets/furniture/metal_office_desk/metal_office_desk_1k.gltf",
				Transform3D(basis_y.scaled(Vector3.ONE * 0.86), pos), deform_tf
			)
			if ok_desk:
				_spawn_gltf(
					chunk, "assets/furniture/Television_01/Television_01_1k.gltf",
					Transform3D((basis_y * Basis(Vector3.UP, 0.14)).scaled(Vector3.ONE * 0.82), pos + basis_y * Vector3(-0.22, 0.677, -0.04)),
					deform_tf
				)
				_spawn_gltf(
					chunk, "assets/furniture/ArmChair_01/ArmChair_01_1k.gltf",
					Transform3D((basis_y * Basis(Vector3.UP, PI + 0.24)).scaled(Vector3.ONE * 0.80), pos + basis_y * Vector3(0.12, 0.0, 0.74)),
					deform_tf
				)
			else:
				chunk._add_box_st(st_wood, Vector3(dw, 0.05, dd), pos + Vector3(0, 0.74, 0), 0.8, 0, 0)
				chunk._add_box_st(st_metal, Vector3(0.40, 0.36, 0.38), pos + Vector3(-0.12, 0.96, 0), 1.0, 0, 0)
			chunk._add_col(Vector3(dw, 1.05, dd), pos + Vector3(0, 0.52, 0))
		"sofa_lamp":
			var sw := 2.15 if not rot_x else 0.82
			var sd := 0.82 if not rot_x else 2.15
			var ok_sofa := _spawn_gltf(
				chunk, "assets/furniture/sofa_03/sofa_03_1k.gltf",
				Transform3D(basis_y.scaled(Vector3.ONE * 0.80), pos), deform_tf
			)
			if not ok_sofa:
				chunk._add_box_st(st_wood, Vector3(sw, 0.38, sd), pos + Vector3(0, 0.22, 0), 0.7, 0, 0)
				chunk._add_box_st(st_wood, Vector3(sw, 0.52, 0.22) if not rot_x else Vector3(0.22, 0.52, sd), pos + (Vector3(0, 0.62, -0.31) if not rot_x else Vector3(-0.31, 0.62, 0)), 0.7, 0, 0)
			# Lampadaire haut a cote du canape
			var lpos := pos + basis_y * Vector3(1.30, 0.0, 0.0)
			chunk._add_box_st(st_metal, Vector3(0.30, 0.025, 0.30), lpos + Vector3(0, 0.012, 0), 1.0, 0, 0)
			chunk._add_box_st(st_metal, Vector3(0.03, 1.58, 0.03), lpos + Vector3(0, 0.80, 0), 1.0, 0, 0)
			chunk._add_box_st(st_wood, Vector3(0.36, 0.28, 0.36), lpos + Vector3(0, 1.62, 0), 1.0, 0, 0)
			chunk._add_col(Vector3(sw, 0.88, sd), pos + Vector3(0, 0.44, 0))
		"shelf_rack":
			var rw := 1.95 if not rot_x else 0.96
			var rd := 0.96 if not rot_x else 1.95
			var ok_cart := _spawn_gltf(
				chunk, "assets/furniture/CoffeeCart_01/CoffeeCart_01_1k.gltf",
				Transform3D(basis_y.scaled(Vector3.ONE * 0.92), pos), deform_tf
			)
			_spawn_gltf(
				chunk, "assets/furniture/korean_fire_extinguisher_01/korean_fire_extinguisher_01_1k.gltf",
				Transform3D(basis_y * Basis(Vector3.UP, 0.35), pos + basis_y * Vector3(1.16, 0.0, 0.12)),
				deform_tf
			)
			if not ok_cart:
				for sy in [0.15, 0.78, 1.42, 2.05]:
					chunk._add_box_st(st_metal, Vector3(rw, 0.04, rd), pos + Vector3(0, sy, 0), 1.0, 0, 0)
			chunk._add_col(Vector3(rw, 1.62, rd), pos + Vector3(0, 0.81, 0))
		# Poolrooms (accessoires CC0, recherche/poolrooms_assets.md) : < 1 % des salles, flottants
		"pool_buoy":
			_spawn_sized(chunk, "assets/poolrooms/props/lifebuoy-ring.glb", pos + Vector3(0, -0.04, 0), yaw_rad, 0.76, deform_tf)
		"pool_noodle":
			_spawn_sized(chunk, "assets/poolrooms/props/foam-pool-noodle.glb", pos + Vector3(0, -0.02, 0), yaw_rad, 1.6, deform_tf)
		"pool_kickboard":
			_spawn_sized(chunk, "assets/poolrooms/props/swim-kickboard.glb", pos + Vector3(0, -0.01, 0), yaw_rad, 0.48, deform_tf)
		"pool_ring":
			_build_swim_ring(chunk, pos + Vector3(0, 0.02, 0), yaw_rad)
		"beach_ball":
			_build_beach_ball(chunk, pos + Vector3(0, 0.12, 0))
		"pool_ladder":
			_build_pool_ladder(chunk, st_metal, pos, yaw_q)
		# rapport 2 : plots de depart (R20), plongeoir (R26), diorama surrealiste (R47)
		"pool_start":
			_spawn_sized(chunk, "assets/poolrooms/props/swim-starting-block.glb", pos, yaw_rad, 0.75, deform_tf)
			chunk._add_col(Vector3(0.5, 0.75, 0.5), pos + Vector3(0, 0.37, 0))
		"diving_board":
			_spawn_sized(chunk, "assets/poolrooms/props/diving-board.glb", pos, yaw_rad, 3.2, deform_tf)
		# modeles Poly Haven CC0 (tools_polyhaven.py), repli sur les versions generees en code
		"statue":
			# statue gothique en pied, ou buste de marbre sur socle (selon la position)
			var bust := posmod(int(pos.x * 3.0 + pos.z * 7.0), 3) == 0
			if bust:
				chunk._add_box_st(st_dark, Vector3(0.5, 1.1, 0.5), pos + Vector3(0, 0.55, 0), 1.0, 0, 0)
				chunk._add_col(Vector3(0.5, 1.1, 0.5), pos + Vector3(0, 0.55, 0))
				if not spawn_native(chunk, ph("marble_bust_01"), pos + Vector3(0, 1.1, 0), yaw_rad, 0, 0.62, deform_tf):
					_build_statue(chunk, pos, yaw_rad)
			elif not spawn_native(chunk, ph("gothic_statue"), pos, yaw_rad, 0, 1.9, deform_tf):
				_build_statue(chunk, pos, yaw_rad)
			else:
				chunk._add_col(Vector3(0.6, 1.9, 0.6), pos + Vector3(0, 0.95, 0))
		"duck":
			if spawn_native(chunk, ph("rubber_duck_toy"), pos, yaw_rad, 0, 1.2, deform_tf):
				chunk._add_col(Vector3(1.0, 1.1, 1.2), pos + Vector3(0, 0.55, 0))
			else:
				_build_duck(chunk, pos, yaw_rad, 1.2)
		"wet_sign":
			spawn_native(chunk, ph("WetFloorSign_01"), pos, yaw_rad, 0, 0.0, deform_tf)
		"pool_chair":
			spawn_native(chunk, ph("plastic_monobloc_chair_01"), pos, yaw_rad, 0, 0.0, deform_tf)
		"trash_can":
			if spawn_native(chunk, ph("metal_trash_can") + "#metal_trash_can!rust", pos, yaw_rad, 0, 0.0, deform_tf):
				chunk._add_col(Vector3(0.45, 0.8, 0.45), pos + Vector3(0, 0.4, 0))
		"bench":
			if spawn_native(chunk, ph("painted_wooden_bench"), pos, yaw_rad, 0, 0.0, deform_tf):
				chunk._add_col(Vector3(1.6, 0.45, 0.45) if not rot_x else Vector3(0.45, 0.45, 1.6), pos + Vector3(0, 0.22, 0))
		"shelves":
			if spawn_native(chunk, ph("steel_frame_shelves_01"), pos, yaw_rad, 0, 2.0, deform_tf):
				chunk._add_col(Vector3(1.0, 1.9, 0.5) if not rot_x else Vector3(0.5, 1.9, 1.0), pos + Vector3(0, 0.95, 0))
		"power_box":
			spawn_native(chunk, ph("power_box_01"), pos + Vector3(0, 1.1, 0), yaw_rad, 0, 0.0, deform_tf)
		"pipes":
			spawn_native(chunk, ph("modular_industrial_pipes_01"), pos, yaw_rad, 0, 0.0, deform_tf)
		"lifebuoy":
			spawn_native(chunk, ph("lifebuoy"), pos + Vector3(0, 1.2, 0), yaw_rad, 0, 0.0, deform_tf)
		"fire_extinguisher":
			var ok_ext := _spawn_gltf(
				chunk, "assets/furniture/korean_fire_extinguisher_01/korean_fire_extinguisher_01_1k.gltf",
				Transform3D(basis_y, pos), deform_tf
			)
			if not ok_ext:
				chunk._add_box_st(st_metal, Vector3(0.22, 0.62, 0.22), pos + Vector3(0, 0.31, 0), 1.0, 0, 0)
		"fluorescent_tube":
			_spawn_gltf(
				chunk, "assets/furniture/mounted_fluorescent_lights/mounted_fluorescent_lights_1k.gltf",
				Transform3D(basis_y.scaled(Vector3(1.24, 1.0, 0.74)), pos), deform_tf
			)
		"anomaly_ceiling_desk":
			# Anomalie Backrooms pure : vrai bureau glTF + TV CRT + fauteuil colles A L'ENVERS au plafond !
			var c_y := ceiling_h
			var inv_b := basis_y * Basis(Vector3.FORWARD, PI)
			var ceil_pos := Vector3(pos.x, c_y, pos.z)
			var ok_inv := _spawn_gltf(
				chunk, "assets/furniture/metal_office_desk/metal_office_desk_1k.gltf",
				Transform3D(inv_b.scaled(Vector3.ONE * 0.86), ceil_pos), deform_tf
			)
			if ok_inv:
				_spawn_gltf(
					chunk, "assets/furniture/Television_01/Television_01_1k.gltf",
					Transform3D((inv_b * Basis(Vector3.UP, 0.14)).scaled(Vector3.ONE * 0.82), ceil_pos + inv_b * Vector3(-0.22, 0.677, -0.04)),
					deform_tf
				)
				_spawn_gltf(
					chunk, "assets/furniture/ArmChair_01/ArmChair_01_1k.gltf",
					Transform3D((inv_b * Basis(Vector3.UP, PI + 0.20)).scaled(Vector3.ONE * 0.80), ceil_pos + inv_b * Vector3(0.12, 0.0, 0.72)),
					deform_tf
				)
			else:
				chunk._add_box_st(st_wood, Vector3(1.35, 0.05, 0.70), Vector3(pos.x, c_y - 0.72, pos.z), 0.8, 0, 0)
		"anomaly_stairs_nowhere":
			# Escalier absurde qui monte tout droit... dans un plafond plein !
			build_staircase(chunk, st_wood, st_dark, pos, Vector3(0, 0, 1) if not rot_x else Vector3(1, 0, 0), 1.35, ceiling_h - 0.1, 3.8, 0.6, 0, 0, true)
