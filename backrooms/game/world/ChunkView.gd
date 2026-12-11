# ChunkView.gd — construit l'architecture 3D complete d'un chunk :
# UVs metriques + tangentes exactes (pour Normal Maps 1K + Deep Parallax),
# linteaux et encadrements de portes, portes interactives & sorties inter-niveaux,
# tuyauteries 3D + vapeur, plateformes & eau animee (Poolrooms), objets canoniques,
# et sources audio 3D 360Â° soumises a l'occlusion murale temps reel.
class_name ChunkView
extends StaticBody3D

const DOOR_H: float = 2.22
const DOOR_W: float = 1.18

var H: float = 3.0
var tile_h: PackedFloat32Array = PackedFloat32Array()  # 10x10 hauteurs sous plafond (tuiles -1..8 de 6 m)

# hauteur sous plafond locale (verticalite Gemini) ; H si le chunk est plat
func _h_at(x: float, z: float) -> float:
	if tile_h.size() != 100:
		return H
	var i := clampi(int(floor(x / 6.0)), -1, 8)
	var j := clampi(int(floor(z / 6.0)), -1, 8)
	return tile_h[(i + 1) + (j + 1) * 10]

# hauteur max sous une emprise (un mur doit toucher le plafond le plus haut qu'il borde)
func _h_box(cx: float, cz: float, w: float, d: float) -> float:
	if tile_h.size() != 100:
		return H
	var i0 := clampi(int(floor((cx - w * 0.5 - 0.05) / 6.0)), -1, 8)
	var i1 := clampi(int(floor((cx + w * 0.5 + 0.05) / 6.0)), -1, 8)
	var j0 := clampi(int(floor((cz - d * 0.5 - 0.05) / 6.0)), -1, 8)
	var j1 := clampi(int(floor((cz + d * 0.5 + 0.05) / 6.0)), -1, 8)
	var m := 0.0
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			m = maxf(m, tile_h[(i + 1) + (j + 1) * 10])
	return m
var damp_zones: Array = []       # Array de Vector3(local_x, local_z, radius)
var slide_zones: Array = []      # Array de {start:Vector3, end:Vector3, dir:Vector3}
var portals: Array = []          # Array de {x,z,y,r,kind} (local) : passages vers un niveau improbable
var interactables: Array = []    # Array de Dictionary {kind, id, pos:Vector3, node:Node3D, col:CollisionShape3D, open:bool}
var st_pdark: SurfaceTool = null
var st_kinds: Dictionary = {}    # matiere libre des archetypes Poolrooms (rapport 2) -> SurfaceTool
var climb_zones: Array = []      # echelles praticables {x, z, y0, y1, nx, nz} (local)
var current_zones: Array = []    # courant de la riviere lente {x, z, w, d, vx, vz} (local)
var pool_cells: Array = []       # salles Poolrooms du chunk (archetype, RT60, bus de reverberation)
var st_pblue: SurfaceTool = null
var steady_lights: Array = []    # Array de { "light": Light3D, "bounce": OmniLight3D, "base_e": float }
var _flickers: Array = []
var _anim_doors: Array = []      # Portes animees en souplesse sur leurs gonds
var _blackout_mult: float = 1.0
const FLOATERS := ["duck", "beach_ball", "pool_ring", "pool_noodle", "pool_kickboard"]
var _floaters: Array = []        # objets flottants des Poolrooms : { node, y, rz, ph }

func set_blackout_factor(mult: float) -> void:
	_blackout_mult = mult
	for sl in steady_lights:
		(sl["light"] as Light3D).light_energy = float(sl["base_e"]) * mult
		if sl.get("bounce") != null:
			(sl["bounce"] as OmniLight3D).light_energy = float(sl["base_e"]) * 0.18 * mult
		for ch in (sl["light"] as Light3D).get_children():
			if ch is Light3D and ch.has_meta("base_e"):
				(ch as Light3D).light_energy = float(ch.get_meta("base_e")) * mult

static var _decal_tex: Dictionary = {}

static func _dtex(name: String) -> Texture2D:
	if _decal_tex.has(name):
		return _decal_tex[name]
	var path := "res://assets/textures/decals/%s.png" % name
	var abs_p := (path)
	if FileAccess.file_exists(abs_p):
		var img := Image.load_from_file(abs_p)
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			var t := ImageTexture.create_from_image(img)
			_decal_tex[name] = t
			return t
	if ResourceLoader.exists(path):
		var lt := load(path) as Texture2D
		_decal_tex[name] = lt
		return lt
	_decal_tex[name] = null
	return null

func _decal(tex_name: String, size: Vector3, pos: Vector3, basis: Basis, alpha: float) -> void:
	var tex := _dtex(tex_name)
	if tex == null:
		return
	var dc := Decal.new()
	dc.texture_albedo = tex
	dc.size = size
	dc.modulate = Color(1, 1, 1, alpha)
	# Laisse transpirer le micro-relief 4K des fibres de moquette, dalles acoustiques et vinyle gaufré !
	dc.albedo_mix = 0.76
	dc.normal_fade = 0.45
	dc.upper_fade = 0.15
	dc.lower_fade = 0.15
	dc.distance_fade_enabled = true
	dc.distance_fade_begin = 26.0
	dc.distance_fade_length = 8.0
	dc.transform = Transform3D(basis, pos)
	add_child(dc)

func _add_grime(data: Dictionary, span: float, laws: Laws, arch: String, cxi: int, cyi: int) -> void:
	# Poolrooms (canon : « without blemish or defect ») : aucune tache, moisissure ni coulure
	if arch == "poolrooms":
		return
	var r := Rng.new(Seeds.mix(Seeds.mix(0x6121E, cxi * 92821), cyi * 68917))
	var wear := clampf(0.8 + laws.danger * 0.3, 0.8, 1.0)
	# moquette / sol
	if laws.water_height <= 0.05:
		for k in r.range_i(7, 13):
			var s := r.range_f(0.7, 3.0)
			var p := Vector3(r.range_f(1.0, span - 1.0), 0.0, r.range_f(1.0, span - 1.0))
			_decal("stain_carpet_%d" % r.range_i(0, 2), Vector3(s, 0.5, s * r.range_f(0.7, 1.3)), p,
				Basis(Vector3.UP, r.range_f(0.0, TAU)), r.range_f(0.75, 1.0) * wear)
	# plafond : aureoles d'eau
	if arch != "poolrooms":
		for k in r.range_i(4, 8):
			var s2 := r.range_f(0.5, 1.6)
			var x := r.range_f(1.0, span - 1.0)
			var z := r.range_f(1.0, span - 1.0)
			var bflip := Basis(Vector3.RIGHT, PI) * Basis(Vector3.UP, r.range_f(0.0, TAU))
			_decal("stain_water_%d" % r.range_i(0, 2), Vector3(s2, 0.4, s2), Vector3(x, _h_at(x, z), z), bflip, r.range_f(0.55, 1.0))
	# murs : moisissure en pied, coulures en tete
	var cands: Array = []
	for b in data.get("blocks", []):
		if absf(float(b.get("rot", 0.0))) < 0.001 and maxf(float(b["w"]), float(b["d"])) >= 1.6:
			cands.append(b)
	if cands.is_empty():
		return
	for k in r.range_i(6, 12):
		var b: Dictionary = cands[r.range_i(0, cands.size() - 1)]
		var bw := float(b["w"]); var bd := float(b["d"])
		var along_x := bw >= bd
		var sgn := 1.0 if r.chance(0.5) else -1.0
		var n := Vector3(0, 0, sgn) if along_x else Vector3(sgn, 0, 0)
		var L := bw if along_x else bd
		var th := (bd if along_x else bw) * 0.5
		var u := r.range_f(-L * 0.5 + 0.6, L * 0.5 - 0.6)
		var fc := Vector3(float(b["x"]), 0.0, float(b["z"])) + n * th + (Vector3(u, 0, 0) if along_x else Vector3(0, 0, u))
		var xa := Vector3.UP.cross(n)
		var basis := Basis(xa, n, xa.cross(n))
		var wh := _h_at(fc.x - n.x * 0.3, fc.z - n.z * 0.3)
		if r.chance(0.55):
			var mh := r.range_f(0.5, 1.3)
			_decal("stain_mold_%d" % r.range_i(0, 2), Vector3(r.range_f(0.9, 2.6), 0.14, mh), fc + Vector3(0, mh * 0.5 - 0.02, 0), basis, r.range_f(0.7, 1.0) * wear)
		else:
			var dh := r.range_f(0.9, minf(2.4, wh - 0.3))
			_decal("stain_drip_%d" % r.range_i(0, 2), Vector3(r.range_f(0.6, 1.8), 0.14, dh), fc + Vector3(0, wh - dh * 0.5, 0), basis, r.range_f(0.55, 1.0))

# rendu Compatibility (version web, OpenGL) : ni FogVolume, ni sondes capturees au chargement
static func compat_renderer() -> bool:
	return RenderingServer.get_current_rendering_method() == "gl_compatibility"

func build(data: Dictionary, mats: BkrMaterials, laws: Laws, with_audio: bool = true, consumed_ids: Dictionary = {}) -> void:
	var mezz: Dictionary = data.get("mezzanine", {})
	H = float(mezz.get("ceil_h", laws.ceiling_height)) if not mezz.is_empty() else laws.ceiling_height
	var arch: String = str(data.get("archetype", laws.archetype))
	var cells: int = data["cells"]
	var cs: float = data["cell_size"]
	var span: float = cells * cs
	var cx_idx: int = data.get("cx", 0)
	var cy_idx: int = data.get("cy", 0)
	var world_ox: float = position.x
	var world_oz: float = position.z
	var pit_cells: Dictionary = data.get("pit_cells", {})
	# couche canon (core/CanonGen.gd) : construite et animee par world/CanonDirector.gd
	set_meta("canon", data.get("canon", {}))
	tile_h = PackedFloat32Array(data.get("tile_h", []))
	if absf(span - 48.0) > 0.01:
		tile_h = PackedFloat32Array()

	var st_floor := _begin_st()
	var st_ceil := _begin_st()
	var st_wall := _begin_st()
	var st_trim := _begin_st()
	var st_frame := _begin_st()
	var st_on := _begin_st()
	var st_dead := _begin_st()
	var st_pipe := _begin_st()
	var st_outlet := _begin_st()
	var st_wood := _begin_st()

	# Sol par cellule : permet de creuser de VRAIS puits, fosses souterraines et Pitfalls !
	var holes: Array = data.get("holes", [])
	var st_pit := _begin_st()
	st_pdark = _begin_st()
	st_pblue = _begin_st()
	if pit_cells.is_empty():
		# sol generique : rectangle du chunk MOINS les fosses des matrices (rapport Gemini :
		# fosses 1,8-2,5 m separees par des margelles de 0,45-0,70 m, sans collision dedans)
		var rects: Array = [Rect2(0, 0, span, span)]
		for hz in holes:
			rects = _rect_sub(rects, Rect2(float(hz["x"]), float(hz["z"]), float(hz["w"]), float(hz["d"])))
		for bz0 in data.get("basins", []):
			rects = _rect_sub(rects, Rect2(float(bz0["x"]), float(bz0["z"]), float(bz0["w"]), float(bz0["d"])))
			var btile := str(bz0.get("tile", ""))
			var bst: SurfaceTool = st_pdark if btile == "dark" else (st_pblue if btile == "blue" else (null if btile == "" else _kind_st(btile)))
			_build_basin(bst if bst != null else st_floor, bst if bst != null else st_wall, st_trim, bz0, mats, world_ox, world_oz)
		for rc: Rect2 in rects:
			var fsz := Vector3(rc.size.x, 0.24, rc.size.y)
			var fc := Vector3(rc.get_center().x, -0.12, rc.get_center().y)
			_add_box_st(st_floor, fsz, fc, mats.floor_uv_scale, world_ox, world_oz)
			_add_col(fsz, fc)
		# vide a ciel ouvert (ravin du L16-ID) : ni puits ni fond, la brume engloutit la profondeur
		for hz in ([] if bool(data.get("open_void", false)) else holes):
			_build_hole_shaft(st_pit, float(hz["x"]), float(hz["z"]), float(hz["w"]), float(hz["d"]), world_ox, world_oz)
		# le brouillard volumetrique eclaire remplirait les puits : on le soustrait dedans
		for hm in data.get("hole_mats", []):
			var fv := FogVolume.new()
			fv.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
			fv.size = Vector3(float(hm["w"]), 12.0, float(hm["d"]))
			fv.position = Vector3(float(hm["x"]) + float(hm["w"]) * 0.5, -6.05, float(hm["z"]) + float(hm["d"]) * 0.5)
			var fm := FogMaterial.new()
			fm.density = -2.0
			fm.albedo = Color(0, 0, 0)
			fv.material = fm
			add_child(fv)
	else:
		for ix in cells:
			for iz in cells:
				var pk := "%d,%d" % [ix, iz]
				var cell_c := Vector3(ix * cs + cs * 0.5, -0.12, iz * cs + cs * 0.5)
				if not pit_cells.has(pk):
					_add_box_st(st_floor, Vector3(cs, 0.24, cs), cell_c, mats.floor_uv_scale, world_ox, world_oz)
					_add_col(Vector3(cs, 0.24, cs), cell_c)
				else:
					var pmode := str(pit_cells[pk])
					var shaft_d := 2.8 if pmode == "sunken" else 9.5
					# Parois verticales du puits / de la fosse souterraine
					for dir4 in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
						var nk := "%d,%d" % [ix + dir4.x, iz + dir4.y]
						if not pit_cells.has(nk):
							var w_sz := Vector3(0.24, shaft_d, cs) if dir4.x != 0 else Vector3(cs, shaft_d, 0.24)
							var w_p := Vector3(ix * cs + (cs if dir4.x > 0 else 0.0), -shaft_d * 0.5, iz * cs + cs * 0.5) if dir4.x != 0 \
								else Vector3(ix * cs + cs * 0.5, -shaft_d * 0.5, iz * cs + (cs if dir4.y > 0 else 0.0))
							_add_box_st(st_wall, w_sz, w_p, mats.wall_uv_scale, world_ox, world_oz)
							_add_col(w_sz, w_p)
					if pmode == "open":
						# fond d'abime : noir absolu, sans collision (on tombe a travers)
						var abyss := MeshInstance3D.new()
						var am := BoxMesh.new(); am.size = Vector3(cs, 0.05, cs)
						abyss.mesh = am
						var amat := StandardMaterial3D.new()
						amat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
						amat.albedo_color = Color(0, 0, 0)
						abyss.material_override = amat
						abyss.position = Vector3(cell_c.x, -3.2, cell_c.z)
						add_child(abyss)
					if pmode == "beam":
						# Poutres d'equilibre etroites (38 cm) au-dessus du gouffre style Kane Pixels Pitfalls !
						_add_box_st(st_floor, Vector3(cs, 0.22, 0.38), Vector3(cell_c.x, -0.11, cell_c.z), mats.floor_uv_scale, world_ox, world_oz)
						_add_box_st(st_floor, Vector3(0.38, 0.22, cs), Vector3(cell_c.x, -0.11, cell_c.z), mats.floor_uv_scale, world_ox, world_oz)
						_add_col(Vector3(cs, 0.22, 0.38), Vector3(cell_c.x, -0.11, cell_c.z))
						_add_col(Vector3(0.38, 0.22, cs), Vector3(cell_c.x, -0.11, cell_c.z))
					elif pmode == "sunken":
						# Sol praticable de la salle souterraine a -2.8 m
						_add_box_st(st_floor, Vector3(cs, 0.24, cs), Vector3(cell_c.x, -2.92, cell_c.z), mats.floor_uv_scale, world_ox, world_oz)
						_add_col(Vector3(cs, 0.24, cs), Vector3(cell_c.x, -2.92, cell_c.z))

	# Etage Mezzanine praticable + Garde-corps (2e niveau en hauteur !)
	if not mezz.is_empty():
		var mx0 := float(mezz["x0"]); var mz0 := float(mezz["z0"])
		var mx1 := float(mezz["x1"]); var mz1 := float(mezz["z1"])
		var my := float(mezz["y"])
		var mw := mx1 - mx0; var md := mz1 - mz0
		var mc := Vector3(mx0 + mw * 0.5, my - 0.14, mz0 + md * 0.5)
		_add_box_st(st_floor, Vector3(mw, 0.28, md), mc, mats.floor_uv_scale, world_ox, world_oz)
		_add_box_st(st_ceil, Vector3(mw, 0.06, md), mc - Vector3(0, 0.15, 0), mats.ceil_uv_scale, world_ox, world_oz)
		_add_col(Vector3(mw, 0.28, md), mc)
		# Garde-corps le long du vide, ouvert la ou arrivent l'escalier et le toboggan
		# (positions aleatoires fournies par le generateur dans mezz["gaps"]).
		var gaps: Array = mezz.get("gaps", [])
		var cuts: Array = [mx0]
		for gp in gaps:
			cuts.append(float(gp[0])); cuts.append(float(gp[1]))
		cuts.append(mx1)
		cuts.sort()
		var ci := 0
		while ci + 1 < cuts.size():
			var a0: float = cuts[ci]
			var a1: float = cuts[ci + 1]
			var in_gap := false
			for gp2 in gaps:
				if a0 >= float(gp2[0]) - 0.01 and a1 <= float(gp2[1]) + 0.01:
					in_gap = true
			if not in_gap and a1 - a0 > 0.05:
				var seg_sz := Vector3(a1 - a0, 1.05, 0.20)
				var seg_p := Vector3((a0 + a1) * 0.5, my + 0.52, mz0 + 0.1)
				_add_box_st(st_wall, seg_sz, seg_p, mats.wall_uv_scale, world_ox, world_oz)
				_add_col(seg_sz, seg_p)
			ci += 1

	# Escaliers 3D (montants vers mezzanine ou descendants vers sous-sol)
	for st_d in data.get("stairs", []):
		# L33-ID : volee de verre (Glass Ascent) ou moussue (Verdant Steps) -> surface dediee
		var special := "glass" if bool(st_d.get("glass", false)) else ("verdant" if bool(st_d.get("verdant", false)) else "")
		var st_sp: SurfaceTool = _begin_st() if special != "" else (_kind_st("inox") if bool(st_d.get("metal", false)) else st_floor)
		BkrArchExtras.build_staircase(
			self, st_sp, st_trim,
			Vector3(float(st_d["x"]), float(st_d["y"]), float(st_d["z"])),
			Vector3(float(st_d["dx"]), 0.0, float(st_d["dz"])),
			float(st_d["w"]), float(st_d["rise"]), float(st_d["run"]),
			mats.floor_uv_scale, world_ox, world_oz
		)
		if special != "":
			var nb := get_child_count()
			_commit_st(st_sp, _special_stair_mat(special))
			if special == "glass" and get_child_count() > nb:
				# le verre ne projette pas d'ombre opaque sur la cage
				(get_child(get_child_count() - 1) as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Tunnels cylindriques ronds praticables & Passages etroits (squeeze corridors)
	for tn in data.get("tunnels", []):
		BkrArchExtras.build_round_tunnel(
			self, st_wall, st_trim,
			Vector3(float(tn["x"]), float(tn["y"]), float(tn["z"])),
			float(tn["r"]), float(tn["len"]), bool(tn["along_x"]),
			mats.wall_uv_scale, world_ox, world_oz
		)
	for sq in data.get("squeezes", []):
		# Deux hauts murs separes de seulement 0.82 m (passage etroit oppressant !)
		var sx_p := float(sq["x"]); var sz_p := float(sq["z"]); var slen := float(sq["len"])
		var al_x := bool(sq["along_x"])
		var SH := _h_box(sx_p, sz_p, slen if al_x else 1.2, 1.2 if al_x else slen)
		for side in [-0.55, 0.55]:
			var sp_pos := Vector3(sx_p, SH * 0.5, sz_p + side) if al_x else Vector3(sx_p + side, SH * 0.5, sz_p)
			var sp_sz := Vector3(slen, SH, 0.26) if al_x else Vector3(0.26, SH, slen)
			_add_box_st(st_wall, sp_sz, sp_pos, mats.wall_uv_scale, world_ox, world_oz)
			_add_col(sp_sz, sp_pos)

	# Toboggans tubulaires colores praticables !
	slide_zones.clear()
	portals = data.get("portals", [])
	for sld in data.get("slides", []):
		var sz_info := BkrArchExtras.build_tubular_slide(
			self,
			Vector3(float(sld["x"]), float(sld["y"]), float(sld["z"])),
			Vector3(float(sld["dx"]), 0.0, float(sld["dz"])),
			float(sld["drop"]), float(sld["run"]), int(sld["color"])
		)
		slide_zones.append(sz_info)

	# Mobilier reel statique & Anomalies Backrooms
	for fn in data.get("furniture", []):
		var fpos := Vector3(float(fn["x"]), float(fn["y"]), float(fn["z"]))
		if fn.has("sy") or fn.has("sink"):
			# meuble deforme : construit a part puis transforme (etire / enfonce)
			var sy := float(fn.get("sy", 1.0))
			var b := Basis.from_scale(Vector3(1.0, sy, 1.0))
			var tf := Transform3D(b, fpos - b * fpos - Vector3(0, float(fn.get("sink", 0.0)) * 1.1, 0))
			var sw := _begin_st(); var sm := _begin_st(); var sd := _begin_st()
			BkrArchExtras.build_furniture(self, sw, sm, sd, str(fn["kind"]), fpos, int(fn["yaw"]), _h_at(fpos.x, fpos.z), tf)
			for pair in [[sw, mats.door_mat], [sm, mats.fixture_frame], [sd, mats.panel_dead]]:
				var mesh := (pair[0] as SurfaceTool).commit()
				if mesh != null and mesh.get_surface_count() > 0:
					var fmi := MeshInstance3D.new()
					fmi.mesh = mesh; fmi.material_override = pair[1]; fmi.transform = tf
					add_child(fmi)
		elif bool(fn.get("ceil", false)):
			# gravite renversee (diorama R47) : l'objet pend du plafond, retourne
			var nb0 := get_child_count()
			BkrArchExtras.build_furniture(self, st_wood, st_frame, st_dead, str(fn["kind"]), Vector3(fpos.x, 0.0, fpos.z), int(fn["yaw"]), _h_at(fpos.x, fpos.z))
			for ci in range(nb0, get_child_count()):
				var nd := get_child(ci)
				if nd is Node3D and not (nd is CollisionShape3D):
					var n3 := nd as Node3D
					n3.position.y = fpos.y - n3.position.y
					n3.rotation.z += PI
				elif nd is CollisionShape3D:
					(nd as CollisionShape3D).position.y = fpos.y - (nd as CollisionShape3D).position.y
		else:
			var nb1 := get_child_count()
			BkrArchExtras.build_furniture(self, st_wood, st_frame, st_dead, str(fn["kind"]), fpos, int(fn["yaw"]), _h_at(fpos.x, fpos.z))
			# Poolrooms : ce qui flotte (canards, ballons, bouees, frites) tangue doucement sur l'eau
			if arch == "poolrooms" and str(fn["kind"]) in FLOATERS and fpos.y <= laws.water_height + 0.15:
				for ci in range(nb1, get_child_count()):
					var fl := get_child(ci)
					if fl is Node3D and not (fl is CollisionShape3D):
						_floaters.append({"node": fl, "y": (fl as Node3D).position.y, "rz": (fl as Node3D).rotation.z,
							"ph": fpos.x * 1.7 + fpos.z * 0.9})

	# Plafond (sauf niveau urbain a ciel ouvert embrume)
	if arch != "urban" and tile_h.size() == 100:
		# plafond a hauteurs multiples : une dalle par suite de tuiles de meme hauteur
		for tj in 8:
			var ti := 0
			while ti < 8:
				var h0 := tile_h[(ti + 1) + (tj + 1) * 10]
				var ti1 := ti + 1
				while ti1 < 8 and absf(tile_h[(ti1 + 1) + (tj + 1) * 10] - h0) < 0.001:
					ti1 += 1
				var cw := (ti1 - ti) * 6.0
				if h0 >= 60.0:
					ti = ti1
					continue
				# puits de lumiere zenithaux (Poolrooms) : la dalle est percee a leur emplacement
				var slab_rects: Array = [Rect2(ti * 6.0, tj * 6.0, cw, 6.0)]
				for skl in data.get("skylights", []):
					slab_rects = _rect_sub(slab_rects, Rect2(float(skl["x"]), float(skl["z"]), float(skl["w"]), float(skl["d"])))
				# rapport 2 (2.5) : dalles de 0,45 m en Poolrooms contre les fuites de lumiere du SDFGI
				var slab_t := 0.45 if arch == "poolrooms" else 0.24
				for srr: Rect2 in slab_rects:
					_add_box_st(st_ceil, Vector3(srr.size.x, slab_t, srr.size.y), Vector3(srr.get_center().x, h0 + slab_t * 0.5 - 0.005, srr.get_center().y), mats.ceil_uv_scale, world_ox, world_oz)
				ti = ti1
		for skl2 in data.get("skylights", []):
			_build_skylight(st_ceil, skl2, mats, world_ox, world_oz, arch == "poolrooms")
		for uwl in data.get("uw_lights", []):
			_build_uw_light(uwl)
		# grilles de machinerie immergees : bourdonnement de pompe 50-120 Hz tres discret (regle 27)
		if with_audio:
			for gr in data.get("grates", []):
				var gap := AudioStreamPlayer3D.new()
				BkrAudioEngine.configure_3d_loop(gap, BkrAudioSynth.get_hum(), Vector3(float(gr["x"]), float(gr["y"]), float(gr["z"])), -30.0, 10.0)
				gap.pitch_scale = 0.85
				add_child(gap)
		# retombees (soffites) : la tuile haute ferme le vide jusqu'au plafond bas voisin,
		# avec une corniche alu au bas de la retombee (les petits decrochements < 65 cm sont en platre de plafond)
		for tj in 8:
			for ti in 8:
				var th0 := tile_h[(ti + 1) + (tj + 1) * 10]
				for dd: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var nh := tile_h[(ti + 1 + dd.x) + (tj + 1 + dd.y) * 10]
					if nh >= th0 - 0.01 or th0 >= 60.0:
						continue
					var drop_dh := th0 - nh
					var hh := drop_dh + 0.23
					var t := 0.12
					var ssz: Vector3
					var spos: Vector3
					if dd.x != 0:
						ssz = Vector3(t, hh, 6.0)
						spos = Vector3((ti + (1 if dd.x > 0 else 0)) * 6.0 - dd.x * t * 0.5, nh + hh * 0.5, tj * 6.0 + 3.0)
					else:
						ssz = Vector3(6.0, hh, t)
						spos = Vector3(ti * 6.0 + 3.0, nh + hh * 0.5, (tj + (1 if dd.y > 0 else 0)) * 6.0 - dd.y * t * 0.5)
					var sof_st := st_ceil if (drop_dh < 0.68 and arch in ["yellow_office", "empty_office"]) else st_wall
					var sof_uv := mats.ceil_uv_scale if sof_st == st_ceil else mats.wall_uv_scale
					_add_box_st(sof_st, ssz, spos, sof_uv, world_ox, world_oz)
					var csz := ssz + Vector3(0.026 if dd.x != 0 else 0.0, 0.0, 0.026 if dd.y != 0 else 0.0)
					csz.y = 0.024
					_add_box_st(st_frame, csz, Vector3(spos.x, nh + 0.012, spos.z), 0.5, world_ox, world_oz)
		if arch == "concrete_warehouse":
			for bi in range(2, cells, 4):
				for ti in 8:
					var bh := _h_at(ti * 6.0 + 3.0, bi * cs + cs * 0.5)
					_add_box_st(st_wall, Vector3(6.0, 0.36, 0.45), Vector3(ti * 6.0 + 3.0, bh - 0.18, bi * cs + cs * 0.5), mats.wall_uv_scale, world_ox, world_oz)
	elif arch != "urban":
		_add_box_st(st_ceil, Vector3(span, 0.24, span), Vector3(span * 0.5, H + 0.115, span * 0.5), mats.ceil_uv_scale, world_ox, world_oz)
		# Poutres de beton au plafond pour l'entrepot Level 1
		if arch == "concrete_warehouse":
			for bi in range(2, cells, 4):
				_add_box_st(st_wall, Vector3(span, 0.36, 0.45), Vector3(span * 0.5, H - 0.18, bi * cs + cs * 0.5), mats.wall_uv_scale, world_ox, world_oz)

	# Coursives en balcon dans les grands volumes (dalle + garde-corps + collision)
	for bc0 in data.get("balconies", []):
		var bx := float(bc0["x"]); var bz := float(bc0["z"])
		var bw := float(bc0["w"]); var bd := float(bc0["d"]); var by := float(bc0["y"])
		var slab_c := Vector3(bx + bw * 0.5, by - 0.15, bz + bd * 0.5)
		_add_box_st(st_floor, Vector3(bw, 0.30, bd), slab_c, mats.floor_uv_scale, world_ox, world_oz)
		_add_col(Vector3(bw, 0.30, bd), slab_c)
		# sous-face + rive en beton
		_add_box_st(st_wall, Vector3(bw + 0.02, 0.06, bd + 0.02), slab_c - Vector3(0, 0.17, 0), mats.wall_uv_scale, world_ox, world_oz)
		var nx := int(bc0["nx"]); var nz := int(bc0["nz"])
		var gap := float(bc0.get("gap", -1.0))
		# garde-corps sur le bord interieur (cote du vide), avec ouverture d'escalier
		var rails: Array = []   # [a0, a1] le long du bord
		var L := bd if nx != 0 else bw
		if gap >= 0.0:
			rails = [[0.0, gap - 0.75], [gap + 0.75, L]]
		else:
			rails = [[0.0, L]]
		for rr0 in rails:
			var a0: float = rr0[0]; var a1: float = rr0[1]
			if a1 - a0 < 0.1:
				continue
			var rsz: Vector3
			var rpos: Vector3
			if nx != 0:
				var ex := bx + (0.0 if nx > 0 else bw)
				rsz = Vector3(0.06, 1.05, a1 - a0)
				rpos = Vector3(ex + nx * 0.03, by + 0.52, bz + (a0 + a1) * 0.5)
			else:
				var ez := bz + (0.0 if nz > 0 else bd)
				rsz = Vector3(a1 - a0, 1.05, 0.06)
				rpos = Vector3(bx + (a0 + a1) * 0.5, by + 0.52, ez + nz * 0.03)
			# main courante + lisse basse + barreaudage (metal)
			var top_sz := Vector3(rsz.x if nx == 0 else 0.07, 0.05, rsz.z if nx != 0 else 0.07)
			_add_box_st(st_frame, top_sz, Vector3(rpos.x, by + 1.05, rpos.z), 1.0, 0, 0)
			_add_box_st(st_frame, top_sz * Vector3(1, 0.6, 1), Vector3(rpos.x, by + 0.12, rpos.z), 1.0, 0, 0)
			var n_bal := int((a1 - a0) / 0.14)
			for k in n_bal:
				var u := a0 + (float(k) + 0.5) * (a1 - a0) / float(maxi(1, n_bal))
				var bp := Vector3(rpos.x, by + 0.58, bz + u) if nx != 0 else Vector3(bx + u, by + 0.58, rpos.z)
				_add_box_st(st_frame, Vector3(0.018, 0.92, 0.018), bp, 1.0, 0, 0)
			_add_col(rsz, rpos)
		# garde-corps d'extremite quand la coursive s'arrete
		for side in [["end_lo", 0.0], ["end_hi", 1.0]]:
			if not bool(bc0.get(side[0], false)):
				continue
			var esz: Vector3
			var epos: Vector3
			if nx != 0:
				esz = Vector3(bw, 1.05, 0.06)
				epos = Vector3(bx + bw * 0.5, by + 0.52, bz + float(side[1]) * bd)
			else:
				esz = Vector3(0.06, 1.05, bd)
				epos = Vector3(bx + float(side[1]) * bw, by + 0.52, bz + bd * 0.5)
			_add_box_st(st_frame, Vector3(esz.x if nx != 0 else 0.07, 0.05, esz.z if nx == 0 else 0.07), Vector3(epos.x, by + 1.05, epos.z), 1.0, 0, 0)
			_add_col(esz, epos)

	# Cloisons pleines + plinthes + corniches + boiseries (Hotel) + prises
	var wall_t := 0.24 if arch not in ["concrete_warehouse", "urban"] else 0.38
	var trim_h := 0.95 if arch == "vintage_hotel" else 0.12
	var wall_idx := 0
	for w in data["walls"]:
		var i: int = w["cx"]
		var j: int = w["cz"]
		var wx: float = i * cs + cs * 0.5
		var wz: float = j * cs + cs * 0.5
		if w["dir"] == 0:
			var pos := Vector3(wx, H * 0.5, j * cs)
			_add_box_st(st_wall, Vector3(cs, H, wall_t), pos, mats.wall_uv_scale, world_ox, world_oz)
			_add_box_st(st_trim, Vector3(cs + 0.02, trim_h, wall_t + 0.025), Vector3(wx, trim_h * 0.5, j * cs), 0.5, world_ox, world_oz)
			if arch != "urban":
				var c_st := st_trim if arch == "vintage_hotel" else st_frame
				var c_h := 0.07 if arch == "vintage_hotel" else 0.026
				_add_box_st(c_st, Vector3(cs + 0.015, c_h, wall_t + 0.018), Vector3(wx, H - c_h * 0.5, j * cs), 0.5, world_ox, world_oz)
			_add_col(Vector3(cs, H, wall_t), pos)
			if arch in ["yellow_office", "empty_office"] and ((i * 73 + j * 31 + cx_idx * 17 + wall_idx) % 6) == 0:
				_add_box_st(st_outlet, Vector3(0.08, 0.12, 0.02), Vector3(wx + 0.5, 0.34, j * cs + wall_t * 0.5 + 0.01), 1.0, 0, 0)
		else:
			var pos2 := Vector3(i * cs, H * 0.5, wz)
			_add_box_st(st_wall, Vector3(wall_t, H, cs), pos2, mats.wall_uv_scale, world_ox, world_oz)
			_add_box_st(st_trim, Vector3(wall_t + 0.025, trim_h, cs + 0.02), Vector3(i * cs, trim_h * 0.5, wz), 0.5, world_ox, world_oz)
			if arch != "urban":
				var c_st2 := st_trim if arch == "vintage_hotel" else st_frame
				var c_h2 := 0.07 if arch == "vintage_hotel" else 0.026
				_add_box_st(c_st2, Vector3(wall_t + 0.018, c_h2, cs + 0.015), Vector3(i * cs, H - c_h2 * 0.5, wz), 0.5, world_ox, world_oz)
			_add_col(Vector3(wall_t, H, cs), pos2)
			if arch in ["yellow_office", "empty_office"] and ((i * 37 + j * 89 + cy_idx * 19 + wall_idx) % 6) == 0:
				_add_box_st(st_outlet, Vector3(0.02, 0.12, 0.08), Vector3(i * cs + wall_t * 0.5 + 0.01, 0.34, wz - 0.4), 1.0, 0, 0)
		wall_idx += 1

	# Passages architectures : impostes/linteaux + montants de portes + portes 3D
	if data.has("headers") and arch != "urban":
		var h_idx := 0
		for hd in data["headers"]:
			var hi: int = hd["cx"]
			var hj: int = hd["cz"]
			var hdir: int = hd["dir"]
			var dtype: int = hd["door"]
			var hx: float = hi * cs + cs * 0.5
			var hz: float = hj * cs + cs * 0.5
			var lintel_h := maxf(0.25, H - DOOR_H)
			var side_w := maxf(0.25, (cs - DOOR_W) * 0.5)

			if hdir == 0:
				var cpos := Vector3(hx, 0.0, hj * cs)
				# Linteau haut + deux pans lateraux encadrant l'ouverture de 1.18m
				_add_box_st(st_wall, Vector3(cs, lintel_h, wall_t), cpos + Vector3(0, DOOR_H + lintel_h * 0.5, 0), mats.wall_uv_scale, world_ox, world_oz)
				_add_box_st(st_wall, Vector3(side_w, DOOR_H, wall_t), cpos + Vector3(-(DOOR_W + side_w) * 0.5, DOOR_H * 0.5, 0), mats.wall_uv_scale, world_ox, world_oz)
				_add_box_st(st_wall, Vector3(side_w, DOOR_H, wall_t), cpos + Vector3( (DOOR_W + side_w) * 0.5, DOOR_H * 0.5, 0), mats.wall_uv_scale, world_ox, world_oz)
				_add_col(Vector3(side_w, DOOR_H, wall_t), cpos + Vector3(-(DOOR_W + side_w) * 0.5, DOOR_H * 0.5, 0))
				_add_col(Vector3(side_w, DOOR_H, wall_t), cpos + Vector3( (DOOR_W + side_w) * 0.5, DOOR_H * 0.5, 0))
				# Chambranle metallique 3D (montants + feuillure + 3 paumelles + gache + interrupteur mural)
				_add_door_frame_st(st_trim, st_frame, st_outlet, cpos, true, wall_t + 0.045, arch in ["yellow_office", "empty_office"] and (h_idx % 2 == 0))
				if dtype > 0:
					_spawn_door(cpos, true, dtype == 2, mats, "%d_%d_d%d" % [cx_idx, cy_idx, h_idx])
			else:
				var cpos2 := Vector3(hi * cs, 0.0, hz)
				_add_box_st(st_wall, Vector3(wall_t, lintel_h, cs), cpos2 + Vector3(0, DOOR_H + lintel_h * 0.5, 0), mats.wall_uv_scale, world_ox, world_oz)
				_add_box_st(st_wall, Vector3(wall_t, DOOR_H, side_w), cpos2 + Vector3(0, DOOR_H * 0.5, -(DOOR_W + side_w) * 0.5), mats.wall_uv_scale, world_ox, world_oz)
				_add_box_st(st_wall, Vector3(wall_t, DOOR_H, side_w), cpos2 + Vector3(0, DOOR_H * 0.5,  (DOOR_W + side_w) * 0.5), mats.wall_uv_scale, world_ox, world_oz)
				_add_col(Vector3(wall_t, DOOR_H, side_w), cpos2 + Vector3(0, DOOR_H * 0.5, -(DOOR_W + side_w) * 0.5))
				_add_col(Vector3(wall_t, DOOR_H, side_w), cpos2 + Vector3(0, DOOR_H * 0.5,  (DOOR_W + side_w) * 0.5))
				_add_door_frame_st(st_trim, st_frame, st_outlet, cpos2, false, wall_t + 0.045, arch in ["yellow_office", "empty_office"] and (h_idx % 2 == 1))
				if dtype > 0:
					_spawn_door(cpos2, false, dtype == 2, mats, "%d_%d_d%d" % [cx_idx, cy_idx, h_idx])
			h_idx += 1

	# Colonnes structurelles
	# Level 0 / bureaux : gros piliers carres (~1,1 m) comme dans la reference Kane Pixels
	var pil_w := 0.84 if arch == "concrete_warehouse" else (0.72 if arch == "poolrooms" else (1.08 if arch in ["yellow_office", "empty_office"] else 0.62))
	for p in data["pillars"]:
		var px: float = p[0] * cs + cs * 0.5
		var pz: float = p[1] * cs + cs * 0.5
		var PH := _h_box(px, pz, pil_w, pil_w) if arch != "urban" else H
		var ppos := Vector3(px, PH * 0.5, pz)
		_add_box_st(st_wall, Vector3(pil_w, PH, pil_w), ppos, mats.wall_uv_scale, world_ox, world_oz)
		_add_box_st(st_trim, Vector3(pil_w + 0.036, trim_h, pil_w + 0.036), Vector3(px, trim_h * 0.5, pz), 0.5, 0, 0)
		if arch != "urban":
			var pc_st := st_trim if arch == "vintage_hotel" else st_frame
			var pc_h := 0.07 if arch == "vintage_hotel" else 0.024
			var crown_p := minf(PH, _h_at(px, pz))
			_add_box_st(pc_st, Vector3(pil_w + 0.022, pc_h, pil_w + 0.022), Vector3(px, crown_p - pc_h * 0.5, pz), 0.5, 0, 0)
		_add_col(Vector3(pil_w, PH, pil_w), ppos)
		if arch in ["yellow_office", "empty_office", "concrete_warehouse", "electrical_brick"] and posmod(int(p[0]) * 47 + int(p[1]) * 89 + cx_idx * 13 + cy_idx * 29, 9) == 0:
			var ext_side := posmod(int(p[0]) + int(p[1]), 4)
			var ext_off := Vector3(0, 0, pil_w * 0.5 + 0.16)
			if ext_side == 1: ext_off = Vector3(pil_w * 0.5 + 0.16, 0, 0)
			elif ext_side == 2: ext_off = Vector3(0, 0, -(pil_w * 0.5 + 0.16))
			elif ext_side == 3: ext_off = Vector3(-(pil_w * 0.5 + 0.16), 0, 0)
			BkrArchExtras.build_furniture(self, st_wood, st_frame, st_dead, "fire_extinguisher", Vector3(px, maxf(0.0, laws.water_height), pz) + ext_off, ext_side, H)

	# PLAN LIBRE : masses de murs de tailles quelconques, parfois en biais
	var st_arch := _begin_st()
	var st_manila := _begin_st()
	var st_dkind := _begin_st()
	# Poolrooms : bandeaux de mosaique sombre et baies laiteuses sur le « vide blanc »
	var st_pband := _begin_st()
	var st_void := _begin_st()
	for b in data.get("blocks", []):
		var brot := float(b.get("rot", 0.0))
		var bext := maxf(float(b["w"]), float(b["d"])) if absf(brot) > 0.001 else 0.0
		var BH := _h_box(float(b["x"]), float(b["z"]), maxf(float(b["w"]), bext), maxf(float(b["d"]), bext))
		# grammaires (core/GrammarGen.gd) : bloc a hauteur / base explicites (allèges, facades,
		# marches de bassin, appuis de fenetre) et matiere ("trim", "frame", "dark", "wood")
		if b.has("h"):
			var by0 := float(b.get("y0", 0.0))
			var bh := float(b["h"])
			var bsz2 := Vector3(float(b["w"]), bh, float(b["d"]))
			var bc2 := Vector3(float(b["x"]), by0 + bh * 0.5, float(b["z"]))
			var bk2 := str(b.get("kind", "wall"))
			var st_k: SurfaceTool = st_wall
			match bk2:
				"trim": st_k = st_trim
				"frame": st_k = st_frame
				"dark": st_k = st_dkind
				"wood": st_k = st_wood
				"floor": st_k = st_floor
				"ceil": st_k = st_ceil
				"arch_wall": st_k = st_arch
				"lit": st_k = st_on
				"pool_band": st_k = st_pband
				"void_white": st_k = st_void
				"wall": st_k = st_wall
				_: st_k = _kind_st(bk2)
			if absf(brot) < 0.001:
				_add_box_st(st_k, bsz2, bc2, mats.floor_uv_scale if bk2 == "floor" else mats.wall_uv_scale, world_ox, world_oz)
				if by0 < 0.01 and bk2 in ["wall", "arch_wall"] and bh > 1.0:
					_add_box_st(st_trim, Vector3(bsz2.x + 0.03, trim_h, bsz2.z + 0.03), Vector3(bc2.x, trim_h * 0.5, bc2.z), 0.5, world_ox, world_oz)
			else:
				_add_box_rot_st(st_k, bsz2, bc2, brot, mats.wall_uv_scale, world_ox, world_oz)
			if not bool(b.get("nocol", false)):
				_add_col(bsz2, bc2, brot)
			continue
		var bsz := Vector3(float(b["w"]), BH, float(b["d"]))
		var bc := Vector3(float(b["x"]), BH * 0.5, float(b["z"]))
		var tsz := Vector3(bsz.x + 0.03, trim_h, bsz.z + 0.03)
		var tc := Vector3(bc.x, trim_h * 0.5, bc.z)
		if absf(brot) < 0.001:
			# "Arch variation" : murs plus pales, lisses (rapport Gemini 2.1)
			var bk := str(b["kind"])
			var st_b: SurfaceTool = st_arch if bk == "arch_wall" else (st_manila if bk == "manila_wall" else (st_wall if bk == "wall" else _kind_st(bk)))
			_add_box_st(st_b, bsz, bc, mats.wall_uv_scale, world_ox, world_oz)
			_add_box_st(st_trim, tsz, tc, 0.5, world_ox, world_oz)
			if arch != "urban":
				# Corniche : profilé L alu/blanc fin de faux-plafond (2,6 cm), ou boiserie en hotel
				var crown := minf(BH, _h_at(bc.x, bc.z))
				var bc_st := st_trim if arch == "vintage_hotel" else st_frame
				var bc_h := 0.07 if arch == "vintage_hotel" else 0.026
				_add_box_st(bc_st, Vector3(bsz.x + 0.018, bc_h, bsz.z + 0.018), Vector3(bc.x, crown - bc_h * 0.5, bc.z), 0.5, world_ox, world_oz)
			if arch in ["yellow_office", "empty_office"]:
				_wall_fixtures(st_outlet, st_frame, st_dkind, bsz, bc, minf(BH, _h_at(bc.x, bc.z)), world_ox, world_oz)
			_add_col(bsz, bc)
		else:
			_add_box_rot_st(st_wall, bsz, bc, brot, mats.wall_uv_scale, world_ox, world_oz)
			_add_box_rot_st(st_trim, tsz, tc, brot, 0.5, world_ox, world_oz)
			_add_col(bsz, bc, brot)
	# impostes au-dessus des portes du plan libre
	for lt in data.get("lintels", []):
		var lh := maxf(0.25, _h_box(float(lt["x"]), float(lt["z"]), float(lt["w"]), float(lt["d"])) - DOOR_H)
		_add_box_st(st_wall, Vector3(float(lt["w"]), lh, float(lt["d"])), Vector3(float(lt["x"]), DOOR_H + lh * 0.5, float(lt["z"])), mats.wall_uv_scale, world_ox, world_oz)
	# portes du plan libre (chambranle + battant ; certaines sont des portes de seuil)
	var dm_idx := 0
	for dm in data.get("doors_m", []):
		var dc := Vector3(float(dm["x"]), 0.0, float(dm["z"]))
		var dax: bool = dm["along_x"]
		var dth := float(dm.get("thick", 0.24)) + 0.045
		_add_door_frame_st(st_trim, st_frame, st_outlet, dc, dax, dth, arch in ["yellow_office", "empty_office"] and (dm_idx % 2 == 0))
		if str(dm.get("state", "")) == "locked":
			# porte verrouillee (quotas Gemini) : battant fixe ferme, infranchissable
			var dsz := Vector3(DOOR_W - 0.02, DOOR_H - 0.02, 0.05) if dax else Vector3(0.05, DOOR_H - 0.02, DOOR_W - 0.02)
			_add_box_st(st_wood, dsz, dc + Vector3(0, DOOR_H * 0.5, 0), 0.5, 0, 0)
			_add_col(dsz, dc + Vector3(0, DOOR_H * 0.5, 0))
		elif int(dm["door"]) > 0:
			_spawn_door(dc, dax, int(dm["door"]) == 2, mats, "%d_%d_m%d" % [cx_idx, cy_idx, dm_idx])
		dm_idx += 1
	# tuyauteries le long des grands murs du plan libre
	for pm in data.get("pipes_m", []):
		var pax: bool = pm["along_x"]
		var plen := float(pm["len"])
		for py2 in [2.36, 1.92]:
			var rad2 := 0.055 if py2 > 2.0 else 0.042
			var pc := Vector3(float(pm["x"]), py2, float(pm["z"]) + float(pm["off"])) if pax else Vector3(float(pm["x"]) + float(pm["off"]), py2, float(pm["z"]))
			_add_tube_st(st_pipe, rad2, plen, pc, pax, world_ox, world_oz)
		if pm.get("steam", false) and with_audio:
			_spawn_steam(Vector3(float(pm["x"]), 2.05, float(pm["z"]) + float(pm["off"]) + 0.08) if pax else Vector3(float(pm["x"]) + float(pm["off"]) + 0.08, 2.05, float(pm["z"])))

	# Tuyauteries industrielles cylindriques 3D fusionnees (SurfaceTool -> 1 seul draw call !)
	if data.has("pipes"):
		for pp in data["pipes"]:
			var px2: float = pp["cx"] * cs + cs * 0.5
			var pz2: float = pp["cz"] * cs + cs * 0.5
			var off := wall_t * 0.5 + 0.10
			var along_x: bool = (pp["dir"] == 0)
			for py in [2.36, 1.92]:
				var rad := 0.055 if py > 2.0 else 0.042
				var pcenter := Vector3(px2, py, pp["cz"] * cs + off) if along_x else Vector3(pp["cx"] * cs + off, py, pz2)
				_add_tube_st(st_pipe, rad, cs, pcenter, along_x, world_ox, world_oz)
			if pp.get("steam", false) and with_audio:
				var spos := Vector3(px2, 2.05, pp["cz"] * cs + off + 0.08) if along_x else Vector3(pp["cx"] * cs + off + 0.08, 2.05, pz2)
				_spawn_steam(spos)

	# Bouches de soufflage HVAC a 4 cones + sprinklers/detecteurs cales sur la trame exacte 61 cm !
	if arch in ["yellow_office", "empty_office"]:
		var g_ceil := 0.61
		if mats.ceiling != null and mats.ceiling.has_meta("uv_scale"):
			g_ceil = 1.0 / (float(mats.ceiling.get_meta("uv_scale")) * 6.0)
		for vx in range(2, cells, 5):
			for vz in range(2, cells, 5):
				var gx: float = (floorf((world_ox + float(vx) * cs + 0.9) / g_ceil) + 0.5) * g_ceil - world_ox
				var gz: float = (floorf((world_oz + float(vz) * cs + 0.9) / g_ceil) + 0.5) * g_ceil - world_oz
				var vh := _h_at(gx, gz)
				if vh >= 58.0: continue
				_add_box_st(st_frame, Vector3(g_ceil - 0.015, 0.018, g_ceil - 0.015), Vector3(gx, vh - 0.008, gz), 1.0, 0, 0)
				_add_box_st(st_dkind, Vector3(g_ceil - 0.08, 0.024, g_ceil - 0.08), Vector3(gx, vh - 0.011, gz), 1.0, 0, 0)
				for cone_s in [0.40, 0.26, 0.13]:
					_add_box_st(st_frame, Vector3(cone_s, 0.028, cone_s), Vector3(gx, vh - 0.014, gz), 1.0, 0, 0)
				# Detecteur de fumee / tete de sprinkler sur une dalle voisine
				var sx_sp: float = gx + g_ceil * 2.0
				if sx_sp < span - 1.0:
					var sh_sp := _h_at(sx_sp, gz)
					_add_box_st(st_outlet, Vector3(0.11, 0.026, 0.11), Vector3(sx_sp, sh_sp - 0.013, gz), 1.0, 0, 0)
					_add_box_st(st_frame, Vector3(0.028, 0.040, 0.028), Vector3(sx_sp, sh_sp - 0.020, gz), 1.0, 0, 0)

	# Salete : taches de moquette, aureoles d'infiltration au plafond, moisissure en pied
	# de mur, coulures sous les fuites (decals deterministes par chunk)
	if arch not in ["urban", "cavern"]:
		_add_grime(data, span, laws, arch, cx_idx, cy_idx)

	# Plateformes / marches hors d'eau (Poolrooms Level 37 & salles inondees)
	if data.has("platforms"):
		for pl in data["platforms"]:
			var pw: float = pl["w"]
			var pd: float = pl["d"]
			var ph: float = pl["h"]
			var pcenter := Vector3(pl["x"], ph * 0.5, pl["z"])
			_add_box_st(st_floor, Vector3(pw, ph, pd), pcenter, mats.floor_uv_scale, world_ox, world_oz)
			_add_col(Vector3(pw, ph, pd), pcenter)

	# Surface d'eau translucide animee (Poolrooms / Flooded)
	if laws.water_height > 0.02 and mats.water_mat != null:
		var wmi := MeshInstance3D.new()
		var wpm := PlaneMesh.new()
		wpm.size = Vector2(span, span)
		wpm.subdivide_width = 28
		wpm.subdivide_depth = 28
		wmi.mesh = wpm
		wmi.material_override = mats.water_mat
		wmi.position = Vector3(span * 0.5, laws.water_height, span * 0.5)
		add_child(wmi)

	# Luminaires photometriques 3D (caisson encastre + réflecteurs + 2 vrais tubes T8 cylindriques + SpotLight3D descendant !)
	var l_idx := 0
	# toutes les dalles en metres : grille historique (cellules) + plan libre (deja en metres)
	var lights_all: Array = []
	for lp0 in data["lights"]:
		lights_all.append([float(lp0[0]) * cs + cs * 0.5, float(lp0[1]) * cs + cs * 0.5, int(lp0[2])])
	for lp1 in data.get("lights_m", []):
		lights_all.append([float(lp1[0]), float(lp1[1]), int(lp1[2])])
	for lp in lights_all:
		var lx: float = lp[0]
		var lz: float = lp[1]
		var st: int = lp[2]
		var ly := H - 0.015 if arch != "urban" else 5.8

		# Dalles diffusantes carrees (canon Kane Pixels : Level 0 / bureaux, Poolrooms) ;
		# caissons a tubes T8 pour les niveaux industriels.
		var flat_panel := arch in ["poolrooms", "yellow_office", "empty_office"]
		var fix_w := 1.80 if arch == "poolrooms" else (1.18 if flat_panel else 1.28)
		var fix_d := 1.80 if arch == "poolrooms" else (1.18 if flat_panel else 0.52)
		# faux plafond reel (dalles de 61 cm) : le luminaire REMPLACE des dalles, cale sur la grille
		if mats.ceiling != null and mats.ceiling.has_meta("uv_scale") and arch != "poolrooms":
			var g := 1.0 / (float(mats.ceiling.get_meta("uv_scale")) * 6.0)
			fix_w = 2.0 * g - 0.02
			fix_d = (2.0 * g - 0.02) if flat_panel else (g - 0.02)
			lx = round((world_ox + lx) / g) * g - world_ox
			lz = (round((world_oz + lz) / g) * g if flat_panel else (floor((world_oz + lz) / g) + 0.5) * g) - world_oz
		var lh_loc := _h_at(lx, lz)
		if arch != "urban":
			ly = lh_loc - 0.015
		# un grand volume (9-14 m) recoit moins de lumiere au sol : portee + energie compensees
		var tall_k := clampf(pow(lh_loc / maxf(2.4, laws.ceiling_height), 0.85), 1.0, 3.6)
		# Cadre alu peripherique biseaute + gorge encastree + meneau central de caisson 2x4 jumelé
		_add_box_st(st_frame, Vector3(fix_w + 0.045, 0.028, 0.032), Vector3(lx, ly + 0.002, lz - fix_d * 0.5), 1.0, 0, 0)
		_add_box_st(st_frame, Vector3(fix_w + 0.045, 0.028, 0.032), Vector3(lx, ly + 0.002, lz + fix_d * 0.5), 1.0, 0, 0)
		_add_box_st(st_frame, Vector3(0.032, 0.028, fix_d), Vector3(lx - fix_w * 0.5, ly + 0.002, lz), 1.0, 0, 0)
		_add_box_st(st_frame, Vector3(0.032, 0.028, fix_d), Vector3(lx + fix_w * 0.5, ly + 0.002, lz), 1.0, 0, 0)
		if flat_panel and arch != "poolrooms":
			# Traverse centrale T-bar separant deux diffuseurs 61x122 cm dans le caisson carre 122x122 cm !
			_add_box_st(st_frame, Vector3(fix_w - 0.02, 0.024, 0.022), Vector3(lx, ly - 0.001, lz), 1.0, 0, 0)
		if not flat_panel:
			for lv_i in [-0.32, 0.0, 0.32]:
				_add_box_st(st_frame, Vector3(0.02, 0.045, fix_d - 0.04), Vector3(lx + lv_i, ly - 0.01, lz), 1.0, 0, 0)
			# Douilles metalliques aux extremites des 2 tubes T8
			for tz_off in [-0.13, 0.13]:
				_add_box_st(st_dead, Vector3(0.05, 0.04, 0.06), Vector3(lx - fix_w * 0.46, ly - 0.01, lz + tz_off), 1.0, 0, 0)
				_add_box_st(st_dead, Vector3(0.05, 0.04, 0.06), Vector3(lx + fix_w * 0.46, ly - 0.01, lz + tz_off), 1.0, 0, 0)

		var h_hash := posmod(int(lx * 10.0) * 131 + int(lz * 10.0) * 257 + cx_idx * 41 + cy_idx * 83, 100)
		var temp_shift := (float(h_hash) / 100.0 - 0.5) * 0.115
		var base_col := _light_color_for_arch(arch, temp_shift)
		var base_e := _light_energy_for_arch(arch) * (0.85 + float(h_hash % 28) * 0.011)

		if st == 2:
			if flat_panel:
				_add_box_st(st_on, Vector3(fix_w - 0.055, 0.022, fix_d - 0.055), Vector3(lx, ly + 0.006, lz), 1.0, 0, 0)
			else:
				# Deux vrais tubes fluorescents T8 cylindriques + reglette glTF Poly Haven !
				BkrArchExtras.build_furniture(self, st_wood, st_frame, st_dead, "fluorescent_tube", Vector3(lx, ly + 0.008, lz), 0, lh_loc)
				_add_tube_st(st_on, 0.022, fix_w - 0.12, Vector3(lx, ly - 0.018, lz - 0.13), true, 0, 0)
				_add_tube_st(st_on, 0.022, fix_w - 0.12, Vector3(lx, ly - 0.018, lz + 0.13), true, 0, 0)

			# Faisceau photometrique descendant a penombre PCSS de dalle surfacique (light_size = 0.48) !
			var is_giant_hall := lh_loc > 5.8
			var sp := SpotLight3D.new()
			sp.position = Vector3(lx, ly - 0.11, lz)
			sp.rotation.x = -PI * 0.5
			sp.light_color = base_col
			sp.light_energy = base_e * (2.05 if is_giant_hall else 2.45) * tall_k
			sp.light_size = 0.22
			sp.light_volumetric_fog_energy = 0.0
			sp.spot_range = maxf(16.0 if lh_loc > 4.5 or arch in ["poolrooms", "concrete_warehouse", "urban"] else 13.0, lh_loc * 1.55 + 5.5)
			sp.spot_angle = 55.0 if lh_loc > 8.0 else (63.0 if is_giant_hall else 74.0)
			sp.spot_angle_attenuation = 1.55 if is_giant_hall else 1.48
			sp.spot_attenuation = 0.94
			sp.shadow_enabled = false
			sp.shadow_bias = 0.024
			sp.shadow_normal_bias = 1.2
			sp.shadow_blur = 1.95
			sp.visible = false
			add_child(sp)

			steady_lights.append({"light": sp, "base_e": sp.light_energy})

			# Si une mezzanine passe a cet endroit, ajoute un tube T8 sous la dalle a y = 2.90m !
			if not mezz.is_empty() and lz > float(mezz["z0"]) + 2.0 and (l_idx % 2 == 0):
				var uly := float(mezz["y"]) - 0.18
				_add_tube_st(st_on, 0.022, fix_w - 0.12, Vector3(lx, uly, lz - 0.12), true, 0, 0)
				_add_tube_st(st_on, 0.022, fix_w - 0.12, Vector3(lx, uly, lz + 0.12), true, 0, 0)
				var usp := SpotLight3D.new()
				usp.position = Vector3(lx, uly - 0.05, lz)
				usp.rotation.x = -PI * 0.5
				usp.light_color = base_col
				usp.light_energy = base_e * 1.65
				usp.light_volumetric_fog_energy = 0.0
				usp.spot_range = 9.5
				usp.spot_angle = 84.0
				usp.spot_attenuation = 0.95
				usp.visible = false
				add_child(usp)
				steady_lights.append({"light": usp, "base_e": base_e * 1.65})

			if with_audio and arch not in ["poolrooms", "urban", "cavern"] and (l_idx % 5 == 0):
				var ap := AudioStreamPlayer3D.new()
				var stream := BkrAudioSynth.get_transformer() if arch == "electrical_brick" else BkrAudioSynth.get_hum()
				BkrAudioEngine.configure_3d_loop(ap, stream, Vector3(lx, ly - 0.15, lz), -19.5, 14.0)
				add_child(ap)
				if arch != "electrical_brick":
					# bourdonnement module lentement (-6 / +12 dB) par CanonDirector._step_hum_mod
					ap.set_meta("hum_base_db", -19.5)
					ap.add_to_group("neon_hum")
					var real_hum := BkrAudioSynth.get_real_hum()
					if real_hum != null:
						var ap2 := AudioStreamPlayer3D.new()
						BkrAudioEngine.configure_3d_loop(ap2, real_hum, Vector3(lx, ly - 0.15, lz), -25.0, 12.0)
						ap2.set_meta("hum_base_db", -25.0)
						ap2.add_to_group("neon_hum")
						add_child(ap2)
		elif st == 1:
			var fmat := mats.panel_flicker.duplicate() as StandardMaterial3D
			var pmi := MeshInstance3D.new()
			var pbm := BoxMesh.new()
			pbm.size = Vector3(fix_w - 0.14, 0.035, fix_d * 0.55)
			pmi.mesh = pbm
			pmi.material_override = fmat
			pmi.position = Vector3(lx, ly - 0.015, lz)
			add_child(pmi)

			var sp2 := SpotLight3D.new()
			sp2.position = Vector3(lx, ly - 0.06, lz)
			sp2.rotation.x = -PI * 0.5
			sp2.light_color = base_col.darkened(0.06)
			sp2.light_energy = base_e * 1.1
			sp2.spot_range = 9.5
			sp2.spot_angle = 80.0
			sp2.spot_angle_attenuation = 1.6
			sp2.spot_attenuation = 1.05
			sp2.light_volumetric_fog_energy = 0.0
			sp2.shadow_enabled = false
			sp2.visible = false
			add_child(sp2)

			_flickers.append({
				"light": sp2,
				"mat": fmat,
				"phase": float(h_hash) * 0.37,
				"base_e": base_e * 1.1,
			})
			if with_audio:
				var ap2 := AudioStreamPlayer3D.new()
				BkrAudioEngine.configure_3d_loop(ap2, BkrAudioSynth.get_buzz(), Vector3(lx, ly - 0.15, lz), -15.0, 15.0)
				add_child(ap2)
		else:
			if flat_panel:
				_add_box_st(st_dead, Vector3(fix_w - 0.055, 0.022, fix_d - 0.055), Vector3(lx, ly + 0.006, lz), 1.0, 0, 0)
			else:
				_add_tube_st(st_dead, 0.022, fix_w - 0.12, Vector3(lx, ly - 0.012, lz - 0.13), true, 0, 0)
				_add_tube_st(st_dead, 0.022, fix_w - 0.12, Vector3(lx, ly - 0.012, lz + 0.13), true, 0, 0)
		l_idx += 1

	_commit_st(st_floor, mats.carpet)
	_commit_st(st_ceil, mats.ceiling)
	_commit_st(st_wall, mats.wallpaper)
	_commit_st(st_arch, _pale_wall(mats.wallpaper))
	_commit_st(st_manila, _tinted_wall(mats.wallpaper, Color(0.86, 0.78, 0.62), 0.85, "manila"))
	_commit_st(st_pit, _pit_material())
	_commit_st(st_trim, mats.baseboard)
	_commit_st(st_frame, mats.fixture_frame)
	_commit_st(st_on, mats.panel_on)
	_commit_st(st_dead, mats.panel_dead)
	_commit_st(st_pipe, mats.pipe_mat)
	_commit_st(st_outlet, mats.outlet)
	_commit_st(st_wood, mats.door_mat)
	_commit_st(st_dkind, _pit_material())
	_commit_st(st_pband, mats.pool_band if mats.pool_band != null else mats.baseboard)
	_commit_st(st_void, _void_white_mat(mats))
	_commit_st(st_pdark, mats.pool_dark if mats.pool_dark != null else mats.wallpaper)
	_commit_st(st_pblue, mats.pool_blue if mats.pool_blue != null else mats.wallpaper)
	for kk in st_kinds:
		var km: Material = mats.pool_kind(str(kk)) if mats.has_method("pool_kind") else mats.wallpaper
		var nb_k := get_child_count()
		_commit_st(st_kinds[kk], km)
		if str(kk) == "glass" and get_child_count() > nb_k:
			(get_child(get_child_count() - 1) as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	st_kinds.clear()
	_build_pool_extras(data, mats, laws, with_audio, world_ox, world_oz)

	# numeros peints (portes du Level 21, chambres d'hotel)
	for lb in data.get("labels", []):
		var l3 := Label3D.new()
		l3.text = str(lb["text"])
		l3.font_size = 48
		l3.pixel_size = 0.0022
		l3.modulate = Color(0.16, 0.12, 0.07)
		if lb.has("color"):
			var lc: Array = lb["color"]
			l3.modulate = Color(float(lc[0]), float(lc[1]), float(lc[2]))
			l3.font_size = 96
			l3.shaded = not bool(lb.get("emissive", false))
		l3.outline_size = 0
		l3.shaded = true
		l3.double_sided = false
		l3.position = Vector3(float(lb["x"]), float(lb["y"]), float(lb["z"]))
		l3.rotation.y = float(lb.get("yaw", 0.0))
		add_child(l3)

	# Taches d'humidite / flaques organiques
	damp_zones.clear()
	for d in data["damp"]:
		var mi := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(d[2] * 2.2, d[2] * 2.2)
		mi.mesh = pm
		mi.material_override = mats.damp
		mi.position = Vector3(d[0], 0.008, d[1])
		mi.rotation.y = fmod(d[0] * 1.7 + d[1] * 2.3, TAU)
		add_child(mi)
		damp_zones.append(Vector3(d[0], d[1], d[2]))

	# Objets canoniques (Eau d'Amande, caisses M.E.G., piles)
	if data.has("items"):
		for it in data["items"]:
			var iid: String = str(it["id"])
			if consumed_ids.has(iid):
				continue
			_spawn_item(it, mats, laws.water_height)

func _light_color_for_arch(arch: String, shift: float) -> Color:
	match arch:
		"poolrooms": return Color(0.95, 0.99, 1.0)
		"concrete_warehouse": return Color(0.92, 0.96 + shift * 0.5, 1.0)
		"pipe_corridors": return Color(1.0, 0.76 + shift, 0.44)
		"electrical_brick": return Color(0.90, 0.98, 0.84 - shift)
		"vintage_hotel": return Color(1.0, 0.82 + shift, 0.52)
		"urban": return Color(1.0, 0.72, 0.35)
		"flooded_ruins", "cavern": return Color(0.70, 0.88, 1.0)
		_:
			# Spectre tri-phosphore fluorescent un peu verdatre/jaune (style Kane Pixels / bureaux 1990)
			return Color(0.94 + shift * 0.5, 0.98 + shift * 0.25, 0.73 - shift * 0.6)

func _light_energy_for_arch(arch: String) -> float:
	match arch:
		"poolrooms": return 2.45
		"urban": return 2.8
		"concrete_warehouse": return 2.15
		"pipe_corridors": return 2.15
		"electrical_brick": return 2.30
		"vintage_hotel": return 2.10
		"cavern", "flooded_ruins": return 1.85
		_: return 1.90

func _spawn_door(cpos: Vector3, along_x: bool, is_exit: bool, mats: BkrMaterials, id: String) -> void:
	var pivot := Node3D.new()
	var dsize := Vector3(DOOR_W - 0.06, DOOR_H - 0.04, 0.06) if along_x else Vector3(0.06, DOOR_H - 0.04, DOOR_W - 0.06)
	var hinge_off := Vector3(-DOOR_W * 0.47, 0, 0) if along_x else Vector3(0, 0, -DOOR_W * 0.47)
	pivot.position = cpos + hinge_off
	add_child(pivot)

	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = dsize
	mi.mesh = bm
	mi.material_override = mats.exit_door_mat if is_exit else mats.door_mat
	mi.position = -hinge_off + Vector3(0, DOOR_H * 0.5, 0)
	pivot.add_child(mi)

	# Plaque de proprete + bequille coudee double face + ferme-porte hydraulique en haut du battant !
	var plate := MeshInstance3D.new()
	var pbm2 := BoxMesh.new()
	pbm2.size = Vector3(0.045, 0.18, 0.072) if along_x else Vector3(0.072, 0.18, 0.045)
	plate.mesh = pbm2
	plate.material_override = mats.fixture_frame
	plate.position = (-hinge_off * 1.80) + Vector3(0, 1.02, 0)
	pivot.add_child(plate)

	var hmi := MeshInstance3D.new()
	var hbm := BoxMesh.new()
	hbm.size = Vector3(0.13, 0.024, 0.14) if along_x else Vector3(0.14, 0.024, 0.13)
	hmi.mesh = hbm
	hmi.material_override = mats.fixture_frame
	hmi.position = (-hinge_off * 1.74) + Vector3(0, 1.03, 0)
	pivot.add_child(hmi)

	var closer := MeshInstance3D.new()
	var cbm := BoxMesh.new()
	cbm.size = Vector3(0.24, 0.065, 0.11) if along_x else Vector3(0.11, 0.065, 0.24)
	closer.mesh = cbm
	closer.material_override = mats.fixture_frame
	closer.position = (-hinge_off * 0.45) + Vector3(0, DOOR_H - 0.11, 0)
	pivot.add_child(closer)

	# Porte de seuil inter-niveau naturelle (acier lourd ou bois anomalique — zero panneau arcade !)
	if is_exit:
		mi.material_override = mats.pipe_mat if mats.pipe_mat != null else mats.exit_door_mat

	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = dsize
	col.shape = sh
	col.position = cpos + Vector3(0, DOOR_H * 0.5, 0)
	add_child(col)

	var entry := {
		"kind": "exit_door" if is_exit else "door",
		"id": id,
		"pos": cpos + Vector3(0, 1.2, 0),
		"node": pivot,
		"col": col,
		"open": false,
		"target_yaw": 0.0,
		"ang_vel": 0.0,
	}
	interactables.append(entry)
	_anim_doors.append(entry)

func _spawn_item(it: Dictionary, mats: BkrMaterials, water_h: float) -> void:
	var kind: String = str(it["kind"])
	var root := Node3D.new()
	var base_y := maxf(0.0, water_h)
	root.position = Vector3(float(it["x"]), base_y, float(it["z"]))
	add_child(root)

	var mi := MeshInstance3D.new()
	if kind == "crate":
		var bm := BoxMesh.new()
		bm.size = Vector3(0.82, 0.72, 0.82)
		mi.mesh = bm
		mi.material_override = mats.crate_mat
		mi.position = Vector3(0, 0.36, 0)
	elif kind == "battery":
		var cm := CylinderMesh.new()
		cm.top_radius = 0.045; cm.bottom_radius = 0.045; cm.height = 0.14
		mi.mesh = cm
		mi.material_override = mats.fixture_frame
		mi.position = Vector3(0, 0.07, 0)
	else:
		# Object 1 — Bouteille d'Eau d'Amande (Almond Water)
		var cm2 := CylinderMesh.new()
		cm2.top_radius = 0.042; cm2.bottom_radius = 0.055; cm2.height = 0.24
		mi.mesh = cm2
		mi.material_override = mats.almond_mat
		mi.position = Vector3(0, 0.12, 0)
	root.add_child(mi)

	interactables.append({
		"kind": kind,
		"id": str(it["id"]),
		"pos": root.position + Vector3(0, 0.25, 0),
		"node": root,
		"col": null,
		"open": false,
	})

func _spawn_steam(pos: Vector3) -> void:
	var ap := AudioStreamPlayer3D.new()
	BkrAudioEngine.configure_3d_loop(ap, BkrAudioSynth.get_steam(), pos, -16.0, 12.0)
	add_child(ap)

	var gp := GPUParticles3D.new()
	gp.position = pos
	gp.amount = 24
	gp.lifetime = 1.6
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, -0.4, 0.8).normalized()
	pm.spread = 22.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.4
	pm.gravity = Vector3(0, 0.35, 0)
	pm.scale_min = 0.15
	pm.scale_max = 0.45
	pm.color = Color(0.9, 0.9, 0.9, 0.16)
	gp.process_material = pm
	var qm := QuadMesh.new()
	qm.size = Vector2(0.28, 0.28)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_color = Color(0.88, 0.88, 0.86, 0.14)
	qm.material = sm
	gp.draw_pass_1 = qm
	add_child(gp)

func _process(dt: float) -> void:
	# Animation physique souple des portes sur leurs gonds (inertie + amortissement)
	for d in _anim_doors:
		var piv := d["node"] as Node3D
		if piv == null: continue
		var target_a: float = float(d["target_yaw"])
		var diff := target_a - piv.rotation.y
		if absf(diff) > 0.001 or absf(float(d["ang_vel"])) > 0.001:
			var vel: float = (float(d["ang_vel"]) + diff * 42.0 * dt) * exp(-9.5 * dt)
			piv.rotation.y += vel * dt
			d["ang_vel"] = vel

	if not _floaters.is_empty():
		var tf := Time.get_ticks_msec() * 0.001
		for fo in _floaters:
			var fnode := fo["node"] as Node3D
			if fnode == null or not is_instance_valid(fnode): continue
			var ph := float(fo["ph"])
			fnode.position.y = float(fo["y"]) + sin(tf * 1.1 + ph) * 0.018 + sin(tf * 2.3 + ph * 1.7) * 0.007
			fnode.rotation.z = float(fo["rz"]) + sin(tf * 0.9 + ph * 0.5) * 0.04
	if _flickers.is_empty():
		return
	var t := Time.get_ticks_msec() * 0.001
	for f in _flickers:
		var p: float = t * 7.5 + float(f["phase"])
		var burst := sin(p * 1.7) * sin(p * 4.3)
		var mult := 1.0
		if burst > 0.40:
			mult = 0.05 if fmod(p * 9.0, 1.0) > 0.35 else 0.62
		elif burst < -0.55:
			mult = 0.30
		(f["light"] as Light3D).light_energy = float(f["base_e"]) * mult * _blackout_mult
		(f["mat"] as StandardMaterial3D).emission_energy_multiplier = 2.6 * mult * _blackout_mult

# Prises doubles (30 cm du sol) et grilles de reprise d'air (sous la corniche) sur les deux faces
# longues d'un mur du plan libre ; positions tirees du monde, donc stables d'un chargement a l'autre.
func _wall_fixtures(st_o: SurfaceTool, st_f: SurfaceTool, st_d: SurfaceTool, bsz: Vector3, bc: Vector3, crown: float, wox: float, woz: float) -> void:
	var along_x := bsz.x >= bsz.z
	var L := bsz.x if along_x else bsz.z
	var th := (bsz.z if along_x else bsz.x) * 0.5
	if L < 1.8 or th < 0.05:
		return
	for sgn: float in [-1.0, 1.0]:
		var n := Vector3(0, 0, sgn) if along_x else Vector3(sgn, 0, 0)
		var u_ax := Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)
		var k := 0
		var u := -L * 0.5 + 0.7
		while u < L * 0.5 - 0.7:
			var wp := bc + u_ax * u + Vector3(wox, 0, woz)
			var hh := absf(sin(wp.x * 12.9898 + wp.z * 78.233 + sgn * 37.719 + k * 4.1) * 43758.5453)
			hh -= floor(hh)
			var fc := bc + u_ax * u + n * (th + 0.006)
			if hh < 0.55:
				# plaque de prise double 7 x 11,5 cm, epaisseur 1 cm
				var osz := Vector3(0.07, 0.115, 0.012) if along_x else Vector3(0.012, 0.115, 0.07)
				_add_box_st(st_o, osz, fc + Vector3(0, 0.30, 0), 1.0, 0, 0)
			elif hh > 0.93 and crown > 2.3:
				# grille de reprise d'air 45 x 25 cm : cadre clair + fond sombre en retrait
				var gsz := Vector3(0.45, 0.25, 0.014) if along_x else Vector3(0.014, 0.25, 0.45)
				var gy := crown - 0.30
				_add_box_st(st_f, gsz, fc + Vector3(0, gy, 0), 1.0, 0, 0)
				var isz := Vector3(0.39, 0.19, 0.016) if along_x else Vector3(0.016, 0.19, 0.39)
				_add_box_st(st_d, isz, fc + n * 0.002 + Vector3(0, gy, 0), 1.0, 0, 0)
				for s in 5:
					var ly := gy - 0.08 + s * 0.04
					var lsz := Vector3(0.39, 0.012, 0.02) if along_x else Vector3(0.02, 0.012, 0.39)
					_add_box_st(st_f, lsz, fc + n * 0.004 + Vector3(0, ly, 0), 1.0, 0, 0)
			u += 1.8 + hh * 2.6
			k += 1

# Puits de lumiere zenithal (rapport Poolrooms, regles 2, 8, 16) : cheminee carrelee de 2 a 6 m
# qui cache le ciel, fermee en haut par un plan laiteux #F5FAFF (HDR) ; un projecteur large au
# sommet eclaire la salle en oblique (25 a 55 deg de la verticale) a 5 400-6 200 K.
func _build_skylight(st_c: SurfaceTool, sk: Dictionary, mats: BkrMaterials, wox: float, woz: float, motes: bool = false) -> void:
	var x := float(sk["x"]); var z := float(sk["z"]); var w := float(sk["w"]); var d := float(sk["d"])
	var cx0 := x + w * 0.5; var cz0 := z + d * 0.5
	var h0 := _h_at(cx0, cz0)
	var dep := float(sk.get("depth", 3.0))
	var t := 0.2
	var top := h0 + dep
	for side in [[Vector3(w + 2.0 * t, dep, t), Vector3(cx0, h0 + dep * 0.5, z - t * 0.5)],
			[Vector3(w + 2.0 * t, dep, t), Vector3(cx0, h0 + dep * 0.5, z + d + t * 0.5)],
			[Vector3(t, dep, d), Vector3(x - t * 0.5, h0 + dep * 0.5, cz0)],
			[Vector3(t, dep, d), Vector3(x + w + t * 0.5, h0 + dep * 0.5, cz0)]]:
		_add_box_st(st_c, side[0], side[1], mats.wall_uv_scale, wox, woz)
	_void_white_mat(mats)
	var pm := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w, 0.05, d)
	pm.mesh = bm
	pm.material_override = mats.skylight
	pm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pm.position = Vector3(cx0, top + 0.02, cz0)
	add_child(pm)
	# Kelvin -> couleur : 5 400 K (0,97 / 0,96 / 0,93) a 6 200 K (0,94 / 0,96 / 1,0)
	var col := kelvin_color(float(sk.get("kelvin", 5800.0)))
	var sp := SpotLight3D.new()
	sp.position = Vector3(cx0, top - 0.1, cz0)
	# incidence oblique : rotation autour d'un axe horizontal tire par le generateur
	var tilt := deg_to_rad(float(sk.get("tilt", 35.0)))
	var yaw := float(sk.get("yaw", 0.0))
	sp.rotation = Vector3(-PI * 0.5 + tilt, yaw, 0.0)
	sp.light_color = col
	sp.light_energy = 1.8 * clampf(w * d / 9.0, 0.6, 1.8)
	if sk.has("lux"):
		# eclairement vise au sol (rapport 2, colonne eclairage) : 350 lx = reference
		sp.light_energy *= clampf(float(sk["lux"]) / 350.0, 0.15, 3.0)
	if bool(sk.get("aqua", false)):
		# bassin-verriere acrylique : la lumiere traverse une lame d'eau (caustiques transmises)
		var aq := MeshInstance3D.new()
		var apm := PlaneMesh.new(); apm.size = Vector2(w, d); apm.subdivide_width = 6; apm.subdivide_depth = 6
		aq.mesh = apm
		aq.material_override = mats.water_mat
		aq.position = Vector3(cx0, h0 + 0.6, cz0)
		add_child(aq)
	sp.light_size = minf(w, d) * 0.5
	# le reflet du puits sur le carrelage vient deja du panneau emissif (SSR, sonde) : le reflet
	# speculaire de la lampe elle-meme faisait un disque blanc sature et crenele ; meme a 0,25,
	# sur l'eau tres lisse, la tache depassait l'eclat du puits lui-meme (captures R06, R07, R09)
	sp.light_specular = 0.0
	sp.spot_range = top + 14.0
	sp.spot_angle = 68.0
	sp.spot_angle_attenuation = 0.9
	sp.spot_attenuation = 0.75
	sp.shadow_enabled = false
	sp.shadow_blur = 2.4
	sp.light_volumetric_fog_energy = 0.0
	sp.visible = false
	add_child(sp)
	# rebond sur la ceramique blanche : le cone du puits ne touchait qu'un disque au sol et la salle
	# restait noire autour ; une omni douce sans ombre ni reflet, enfant du spot (meme budget LOD),
	# posee le long du faisceau sous la dalle, rend aux murs voisins leur blanc
	var bo := OmniLight3D.new()
	bo.position = Vector3(0.0, 0.0, -(dep + 1.4))
	bo.light_color = col.lerp(Color(0.86, 0.95, 0.97), 0.25)
	bo.light_energy = sp.light_energy * 0.18
	bo.light_specular = 0.0
	bo.omni_range = 12.0
	bo.omni_attenuation = 1.1
	bo.shadow_enabled = false
	bo.light_volumetric_fog_energy = 0.0
	sp.add_child(bo)
	# le jour qui tombe dans le fut eclaire ses parois carrelees : sans elle, le fut paraissait un
	# trou noir des que le reflet speculaire du spot a ete coupe (capture R07)
	var wl := OmniLight3D.new()
	wl.position = Vector3(0.0, 0.0, -0.35)
	wl.light_color = col
	wl.light_energy = clampf(sp.light_energy * 0.35, 0.3, 1.6)
	wl.set_meta("base_e", wl.light_energy)   # suivi par set_blackout_factor
	wl.light_specular = 0.0
	wl.omni_range = dep + 0.6
	wl.omni_attenuation = 0.8
	wl.shadow_enabled = false
	wl.light_volumetric_fog_energy = 0.0
	sp.add_child(wl)
	steady_lights.append({"light": sp, "bounce": bo, "base_e": sp.light_energy})
	if motes:
		_skylight_motes(Vector3(cx0, h0, cz0), w, d, h0, col)

# poussieres en suspension dans le faisceau d'un puits : quelques points clairs qui derivent tres
# lentement (vie discrete d'un niveau sans entite) ; non eclaires, alpha faible, sans collision
func _skylight_motes(base: Vector3, w: float, d: float, h: float, col: Color) -> void:
	var gp := GPUParticles3D.new()
	gp.position = Vector3(base.x, h * 0.5, base.z)
	gp.amount = int(clampf(w * d * 1.6, 10.0, 40.0))
	gp.lifetime = 9.0
	gp.preprocess = 9.0
	gp.randomness = 0.6
	gp.visibility_aabb = AABB(Vector3(-w, -h * 0.5 - 1.0, -d), Vector3(w * 2.0, h + 2.0, d * 2.0))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(w * 0.45, maxf(0.5, h * 0.45), d * 0.45)
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.01
	pm.initial_velocity_max = 0.05
	pm.gravity = Vector3(0, -0.004, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	pm.turbulence_noise_scale = 3.0
	pm.turbulence_noise_speed_random = 0.1
	pm.turbulence_influence_min = 0.02
	pm.turbulence_influence_max = 0.06
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0)); fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.2, Color(1, 1, 1, 1)); fade.add_point(0.8, Color(1, 1, 1, 1))
	var gt := GradientTexture1D.new(); gt.gradient = fade
	pm.color_ramp = gt
	pm.scale_min = 0.6
	pm.scale_max = 1.4
	gp.process_material = pm
	var qm := QuadMesh.new()
	qm.size = Vector2(0.018, 0.018)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	sm.vertex_color_use_as_albedo = true
	sm.albedo_color = Color(col.r, col.g, col.b, 0.55)
	qm.material = sm
	gp.draw_pass_1 = qm
	gp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(gp)

func _void_white_mat(mats: BkrMaterials) -> Material:
	if mats.skylight == null:
		var em := StandardMaterial3D.new()
		em.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		em.albedo_color = Color(0.961, 0.98, 1.0)
		em.emission_enabled = true
		em.emission = Color(0.961, 0.98, 1.0)
		# 4,5 saturait le reflet des puits sur le carrelage brillant en larges taches crenelees
		em.emission_energy_multiplier = 2.6
		mats.skylight = em
	return mats.skylight

# projecteur immerge au fond d'une fosse (7 000-8 500 K) : revele les parois et la grille
func _build_uw_light(u: Dictionary) -> void:
	var k := clampf(float(u.get("kelvin", 7500.0)), 6500.0, 9000.0)
	var v := (k - 6500.0) / 2500.0
	var ol := OmniLight3D.new()
	ol.position = Vector3(float(u["x"]), float(u["y"]), float(u["z"]))
	ol.light_color = Color(lerpf(0.86, 0.78, v), lerpf(0.93, 0.90, v), 1.0)
	ol.light_energy = 2.2
	ol.omni_range = 9.0
	ol.omni_attenuation = 1.4
	ol.shadow_enabled = false
	ol.visible = false
	add_child(ol)
	steady_lights.append({"light": ol, "base_e": ol.light_energy})

func _add_col(size: Vector3, pos: Vector3, rot_y: float = 0.0) -> void:
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	col.shape = sh
	col.position = pos
	if absf(rot_y) > 0.0001:
		col.rotation.y = rot_y
	add_child(col)

func _add_door_frame_st(st_t: SurfaceTool, st_f: SurfaceTool, st_o: SurfaceTool, dc: Vector3, along_x: bool, dth: float, with_switch: bool) -> void:
	if along_x:
		# Montants + traverse + feuillure centrale (door-stop rebate)
		_add_box_st(st_t, Vector3(0.075, DOOR_H, dth), dc + Vector3(-DOOR_W * 0.5, DOOR_H * 0.5, 0), 0.5, 0, 0)
		_add_box_st(st_t, Vector3(0.075, DOOR_H, dth), dc + Vector3( DOOR_W * 0.5, DOOR_H * 0.5, 0), 0.5, 0, 0)
		_add_box_st(st_t, Vector3(DOOR_W + 0.13, 0.075, dth), dc + Vector3(0, DOOR_H, 0), 0.5, 0, 0)
		_add_box_st(st_t, Vector3(0.022, DOOR_H - 0.02, 0.036), dc + Vector3(-DOOR_W * 0.5 + 0.042, DOOR_H * 0.5, 0), 0.5, 0, 0)
		_add_box_st(st_t, Vector3(0.022, DOOR_H - 0.02, 0.036), dc + Vector3( DOOR_W * 0.5 - 0.042, DOOR_H * 0.5, 0), 0.5, 0, 0)
		# 3 paumelles en acier brosse + gache metallique opposee
		for hy in [0.34, 1.12, 1.88]:
			_add_box_st(st_f, Vector3(0.018, 0.10, 0.024), dc + Vector3(-DOOR_W * 0.5 + 0.042, hy, 0.03), 1.0, 0, 0)
		_add_box_st(st_f, Vector3(0.012, 0.12, 0.038), dc + Vector3(DOOR_W * 0.5 - 0.036, 1.02, 0.0), 1.0, 0, 0)
		if with_switch:
			_add_box_st(st_o, Vector3(0.075, 0.115, 0.016), dc + Vector3(DOOR_W * 0.5 + 0.22, 1.20, dth * 0.46), 1.0, 0, 0)
			_add_box_st(st_f, Vector3(0.024, 0.046, 0.022), dc + Vector3(DOOR_W * 0.5 + 0.22, 1.20, dth * 0.46 + 0.004), 1.0, 0, 0)
	else:
		_add_box_st(st_t, Vector3(dth, DOOR_H, 0.075), dc + Vector3(0, DOOR_H * 0.5, -DOOR_W * 0.5), 0.5, 0, 0)
		_add_box_st(st_t, Vector3(dth, DOOR_H, 0.075), dc + Vector3(0, DOOR_H * 0.5,  DOOR_W * 0.5), 0.5, 0, 0)
		_add_box_st(st_t, Vector3(dth, 0.075, DOOR_W + 0.13), dc + Vector3(0, DOOR_H, 0), 0.5, 0, 0)
		_add_box_st(st_t, Vector3(0.036, DOOR_H - 0.02, 0.022), dc + Vector3(0, DOOR_H * 0.5, -DOOR_W * 0.5 + 0.042), 0.5, 0, 0)
		_add_box_st(st_t, Vector3(0.036, DOOR_H - 0.02, 0.022), dc + Vector3(0, DOOR_H * 0.5,  DOOR_W * 0.5 - 0.042), 0.5, 0, 0)
		for hy2 in [0.34, 1.12, 1.88]:
			_add_box_st(st_f, Vector3(0.024, 0.10, 0.018), dc + Vector3(0.03, hy2, -DOOR_W * 0.5 + 0.042), 1.0, 0, 0)
		_add_box_st(st_f, Vector3(0.038, 0.12, 0.012), dc + Vector3(0.0, 1.02, DOOR_W * 0.5 - 0.036), 1.0, 0, 0)
		if with_switch:
			_add_box_st(st_o, Vector3(0.016, 0.115, 0.075), dc + Vector3(dth * 0.46, 1.20, DOOR_W * 0.5 + 0.22), 1.0, 0, 0)
			_add_box_st(st_f, Vector3(0.022, 0.046, 0.024), dc + Vector3(dth * 0.46 + 0.004, 1.20, DOOR_W * 0.5 + 0.22), 1.0, 0, 0)

# boite tournee autour de Y (murs en biais) : UV metriques + chanfreins verticaux lisses 8 mm !
func _add_box_rot_st(st: SurfaceTool, size: Vector3, center: Vector3, rot_y: float, uv_s: float, wox: float, woz: float) -> void:
	var bas := Basis(Vector3.UP, rot_y)
	var h := size * 0.5
	var off := Vector3(wox, 0.0, woz)
	var bev := 0.008 if (size.y >= 0.35 and size.x >= 0.12 and size.z >= 0.12) else 0.0
	var hx := h.x - bev
	var hz := h.z - bev
	var nz_p := bas * Vector3(0, 0, 1)
	var nz_n := bas * Vector3(0, 0, -1)
	var nx_p := bas * Vector3(1, 0, 0)
	var nx_n := bas * Vector3(-1, 0, 0)
	var sides := [
		[Vector3(-hx, -h.y, h.z), Vector3(-hx, h.y, h.z), Vector3(hx, h.y, h.z), Vector3(hx, -h.y, h.z), nz_p, nx_p],
		[Vector3(hx, -h.y, -h.z), Vector3(hx, h.y, -h.z), Vector3(-hx, h.y, -h.z), Vector3(-hx, -h.y, -h.z), nz_n, nx_n],
		[Vector3(h.x, -h.y, hz), Vector3(h.x, h.y, hz), Vector3(h.x, h.y, -hz), Vector3(h.x, -h.y, -hz), nx_p, nz_n],
		[Vector3(-h.x, -h.y, -hz), Vector3(-h.x, h.y, -hz), Vector3(-h.x, h.y, hz), Vector3(-h.x, -h.y, hz), nx_n, nz_p],
	]
	for f in sides:
		var n: Vector3 = f[4]; var t: Vector3 = f[5]
		var tg := Plane(t.x, t.y, t.z, 1.0)
		var pts := [center + bas * f[0], center + bas * f[1], center + bas * f[2], center + bas * f[3]]
		for tri in [[0, 1, 2], [0, 2, 3]]:
			for k2 in tri:
				var wp: Vector3 = pts[k2] + off
				st.set_normal(n); st.set_tangent(tg); st.set_uv(Vector2(wp.dot(t) * uv_s, -wp.y * uv_s)); st.add_vertex(pts[k2])
	if bev > 0.0:
		var corners := [
			[Vector3(hx, -h.y, h.z), Vector3(hx, h.y, h.z), Vector3(h.x, h.y, hz), Vector3(h.x, -h.y, hz), nz_p, nx_p],
			[Vector3(h.x, -h.y, -hz), Vector3(h.x, h.y, -hz), Vector3(hx, h.y, -h.z), Vector3(hx, -h.y, -h.z), nx_p, nz_n],
			[Vector3(-hx, -h.y, -h.z), Vector3(-hx, h.y, -h.z), Vector3(-h.x, h.y, -hz), Vector3(-h.x, -h.y, -hz), nz_n, nx_n],
			[Vector3(-h.x, -h.y, hz), Vector3(-h.x, h.y, hz), Vector3(-hx, h.y, h.z), Vector3(-hx, -h.y, h.z), nx_n, nz_p],
		]
		for cb in corners:
			var na: Vector3 = cb[4]; var nd: Vector3 = cb[5]
			var tvec := Vector3.UP.cross((na + nd).normalized()).normalized()
			var tg_b := Plane(tvec.x, tvec.y, tvec.z, 1.0)
			var p0: Vector3 = center + bas * (cb[0] as Vector3); var p1: Vector3 = center + bas * (cb[1] as Vector3)
			var p2: Vector3 = center + bas * (cb[2] as Vector3); var p3: Vector3 = center + bas * (cb[3] as Vector3)
			var norms: Array[Vector3] = [na, na, nd, nd]; var cpts: Array[Vector3] = [p0, p1, p2, p3]
			for tri2 in [[0, 1, 2], [0, 2, 3]]:
				for k3 in tri2:
					var wp2: Vector3 = cpts[k3] + off
					st.set_normal(norms[k3]); st.set_tangent(tg_b); st.set_uv(Vector2(wp2.dot(tvec) * uv_s, -wp2.y * uv_s)); st.add_vertex(cpts[k3])
	for cap in [[Vector3(-h.x, h.y, h.z), Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z), Vector3.UP],
			[Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, -h.y, -h.z), Vector3.DOWN]]:
		var nc: Vector3 = cap[4]
		var tgc := Plane(1, 0, 0, 1)
		for tri3 in [[0, 1, 2], [0, 2, 3]]:
			for k4 in tri3:
				var pc: Vector3 = center + bas * (cap[k4] as Vector3)
				var wpc: Vector3 = pc + off
				st.set_normal(nc); st.set_tangent(tgc); st.set_uv(Vector2(wpc.x * uv_s, wpc.z * uv_s)); st.add_vertex(pc)

func _add_tube_st(st: SurfaceTool, rad: float, length: float, center: Vector3, along_x: bool, wox: float, woz: float) -> void:
	var segs := 8
	var hlen := length * 0.5
	var off := Vector3(wox, 0.0, woz)
	for k in segs:
		var a0 := float(k) * TAU / float(segs)
		var a1 := float(k + 1) * TAU / float(segs)
		var c0 := cos(a0); var s0 := sin(a0)
		var c1 := cos(a1); var s1 := sin(a1)
		var n0 := Vector3(0, c0, s0) if along_x else Vector3(c0, s0, 0)
		var n1 := Vector3(0, c1, s1) if along_x else Vector3(c1, s1, 0)
		var n_mid := (n0 + n1).normalized()
		var p_a := center + (Vector3(-hlen, c0 * rad, s0 * rad) if along_x else Vector3(c0 * rad, s0 * rad, -hlen))
		var p_b := center + (Vector3(-hlen, c1 * rad, s1 * rad) if along_x else Vector3(c1 * rad, s1 * rad, -hlen))
		var p_c := center + (Vector3( hlen, c1 * rad, s1 * rad) if along_x else Vector3(c1 * rad, s1 * rad,  hlen))
		var p_d := center + (Vector3( hlen, c0 * rad, s0 * rad) if along_x else Vector3(c0 * rad, s0 * rad,  hlen))
		var tg := Plane(1, 0, 0, 1) if along_x else Plane(0, 0, 1, 1)
		_quad_uv(st, p_a, p_b, p_c, p_d, n_mid, tg, 0.8, off, 0 if along_x else 2)

# ---------------------------------------------------------------- fosses (matrices Gemini)
static var _pale_cache: Dictionary = {}
static var _pit_mat: Material = null
static var _abyss_mat: Material = null

# soustraction d'un rectangle a une liste de rectangles (decoupe en 4 bandes max)
func _rect_sub(rects: Array, h: Rect2) -> Array:
	var out: Array = []
	for r: Rect2 in rects:
		if not r.intersects(h):
			out.append(r); continue
		var i := r.intersection(h)
		if i.position.y > r.position.y:
			out.append(Rect2(r.position.x, r.position.y, r.size.x, i.position.y - r.position.y))
		if i.end.y < r.end.y:
			out.append(Rect2(r.position.x, i.end.y, r.size.x, r.end.y - i.end.y))
		if i.position.x > r.position.x:
			out.append(Rect2(r.position.x, i.position.y, i.position.x - r.position.x, i.size.y))
		if i.end.x < r.end.x:
			out.append(Rect2(i.end.x, i.position.y, r.end.x - i.end.x, i.size.y))
	return out

# puits carre : parois (moquette -> beton sombre), fond noir a -12 m sans collision.
# Rapport : attenuation exponentielle de la lumiere des -3 m, profondeur 6-15 m.
func _build_hole_shaft(st: SurfaceTool, x: float, z: float, w: float, d: float, wox: float, woz: float) -> void:
	var depth := 12.0
	var t := 0.12
	var cy := -depth * 0.5
	_add_box_st(st, Vector3(w, depth, t), Vector3(x + w * 0.5, cy, z - t * 0.5), 0.5, wox, woz)
	_add_box_st(st, Vector3(w, depth, t), Vector3(x + w * 0.5, cy, z + d + t * 0.5), 0.5, wox, woz)
	_add_box_st(st, Vector3(t, depth, d), Vector3(x - t * 0.5, cy, z + d * 0.5), 0.5, wox, woz)
	_add_box_st(st, Vector3(t, depth, d), Vector3(x + w + t * 0.5, cy, z + d * 0.5), 0.5, wox, woz)
	_add_col(Vector3(w, depth, t), Vector3(x + w * 0.5, cy, z - t * 0.5))
	_add_col(Vector3(w, depth, t), Vector3(x + w * 0.5, cy, z + d + t * 0.5))
	_add_col(Vector3(t, depth, d), Vector3(x - t * 0.5, cy, z + d * 0.5))
	_add_col(Vector3(t, depth, d), Vector3(x + w + t * 0.5, cy, z + d * 0.5))
	if _abyss_mat == null:
		var am := StandardMaterial3D.new()
		am.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		am.albedo_color = Color(0, 0, 0)
		am.disable_fog = true
		_abyss_mat = am
	var ab := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = Vector3(w, 0.05, d)
	ab.mesh = bm
	ab.material_override = _abyss_mat
	ab.position = Vector3(x + w * 0.5, -depth + 0.1, z + d * 0.5)
	add_child(ab)

# parois de puits : degrade sombre en profondeur (vertex-free : distance shader)
# Bassin de piscine (Poolrooms, rapport Gemini 6.2) : parois carrelees jusqu'au fond,
# fond praticable, margelle ; l'eau globale du niveau remplit le creux.
func _build_basin(st_f: SurfaceTool, st_w: SurfaceTool, st_t: SurfaceTool, bz: Dictionary, mats: BkrMaterials, wox: float, woz: float) -> void:
	var x := float(bz["x"]); var z := float(bz["z"]); var w := float(bz["w"]); var d := float(bz["d"])
	var dep := float(bz["depth"])
	var fc := Vector3(x + w * 0.5, -dep - 0.12, z + d * 0.5)
	_add_box_st(st_f, Vector3(w, 0.24, d), fc, mats.floor_uv_scale, wox, woz)
	_add_col(Vector3(w, 0.24, d), fc)
	var t := 0.2
	# cotes ouverts (chenaux et conduits qui continuent dans la salle voisine) : 0 nord, 1 sud, 2 ouest, 3 est
	var open_s: Array = bz.get("open", [])
	var si := 0
	for side in [[Vector3(w + 2.0 * t, dep, t), Vector3(x + w * 0.5, -dep * 0.5, z - t * 0.5)],
			[Vector3(w + 2.0 * t, dep, t), Vector3(x + w * 0.5, -dep * 0.5, z + d + t * 0.5)],
			[Vector3(t, dep, d), Vector3(x - t * 0.5, -dep * 0.5, z + d * 0.5)],
			[Vector3(t, dep, d), Vector3(x + w + t * 0.5, -dep * 0.5, z + d * 0.5)]]:
		if not (si in open_s or float(si) in open_s):
			_add_box_st(st_w, side[0], side[1], mats.wall_uv_scale, wox, woz)
			_add_col(side[0], side[1])
		si += 1
	# margelle arrondie (liseré de carreaux plus clair)
	si = 0
	for e in [[Vector3(w + 0.3, 0.05, 0.16), Vector3(x + w * 0.5, 0.0, z + 0.06)],
			[Vector3(w + 0.3, 0.05, 0.16), Vector3(x + w * 0.5, 0.0, z + d - 0.06)],
			[Vector3(0.16, 0.05, d), Vector3(x + 0.06, 0.0, z + d * 0.5)],
			[Vector3(0.16, 0.05, d), Vector3(x + w - 0.06, 0.0, z + d * 0.5)]]:
		if not (si in open_s or float(si) in open_s):
			_add_box_st(st_t, e[0], e[1], 0.5, wox, woz)
		si += 1

func _pit_material() -> Material:
	if _pit_mat == null:
		var sh := Shader.new()
		sh.code = """shader_type spatial;
render_mode fog_disabled;
varying float wy;
void vertex() { wy = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y; }
void fragment() {
	// attenuation exponentielle : carton/beton sale en haut, noir total des ~3 m
	float k = exp(min(wy + 0.25, 0.0) / 0.55);
	ALBEDO = vec3(0.13, 0.135, 0.14) * k * k;
	ROUGHNESS = 0.97;
	SPECULAR = 0.1;
	AO = k;
}"""
		var m := ShaderMaterial.new(); m.shader = sh
		_pit_mat = m
	return _pit_mat

# variante pale/lisse du papier peint pour les sas en arches
func _pale_wall(base: Material) -> Material:
	return _tinted_wall(base, Color(1.0, 0.97, 0.86), 0.55, "pale")

func _tinted_wall(base: Material, target: Color, amt: float, tag: String) -> Material:
	var key := "%d_%s" % [base.get_instance_id(), tag]
	if _pale_cache.has(key):
		return _pale_cache[key]
	var m := base.duplicate() as Material
	if m is ShaderMaterial:
		var sm := m as ShaderMaterial
		var tc = sm.get_shader_parameter("tint_color")
		var c: Color = tc if tc is Color else Color(1, 1, 1)
		sm.set_shader_parameter("tint_color", c.lerp(target, amt))
	elif m is StandardMaterial3D:
		var s3 := m as StandardMaterial3D
		s3.albedo_color = s3.albedo_color.lerp(target, amt)
	_pale_cache[key] = m
	return m

# L33-ID : verre epais legerement teinte (Glass Ascent) / beton couvert de mousse (Verdant Steps)
static var _sp_stair_mats: Dictionary = {}
func _special_stair_mat(kind: String) -> Material:
	if _sp_stair_mats.has(kind):
		return _sp_stair_mats[kind]
	var m := StandardMaterial3D.new()
	if kind == "glass":
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.70, 0.86, 0.88, 0.16)
		m.metallic = 0.1
		m.roughness = 0.04
		m.metallic_specular = 0.9
		m.rim_enabled = true
		m.rim = 0.35
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	else:
		m.albedo_color = Color(0.15, 0.27, 0.09)
		m.roughness = 0.96
		m.emission_enabled = true
		m.emission = Color(0.12, 0.30, 0.08)
		m.emission_energy_multiplier = 0.10
		var nz := NoiseTexture2D.new()
		var fn := FastNoiseLite.new(); fn.frequency = 0.08; fn.seed = 33
		nz.noise = fn; nz.width = 256; nz.height = 256; nz.seamless = true; nz.as_normal_map = true; nz.bump_strength = 3.0
		m.normal_enabled = true
		m.normal_texture = nz
		m.uv1_scale = Vector3(2.0, 2.0, 2.0)
	_sp_stair_mats[kind] = m
	return m

func _begin_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

func _commit_st(st: SurfaceTool, mat: Material) -> void:
	var mesh := st.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	add_child(mi)

# Boite 3D avec UVs planaires monde exacts + chanfrein vertical physique de 8 mm a normales lissees
# sur tous les murs, piliers et huisseries (supprime les aretes geometriques a 90° trop nettes !)
func _add_box_st(st: SurfaceTool, size: Vector3, center: Vector3, uv_s: float, wox: float, woz: float) -> void:
	var h := size * 0.5
	var off := Vector3(wox, 0.0, woz)
	var bev := 0.008 if (size.y >= 0.35 and size.x >= 0.12 and size.z >= 0.12) else 0.0

	if bev <= 0.0:
		var p000 := center + Vector3(-h.x, -h.y, -h.z)
		var p100 := center + Vector3( h.x, -h.y, -h.z)
		var p110 := center + Vector3( h.x,  h.y, -h.z)
		var p010 := center + Vector3(-h.x,  h.y, -h.z)
		var p001 := center + Vector3(-h.x, -h.y,  h.z)
		var p101 := center + Vector3( h.x, -h.y,  h.z)
		var p111 := center + Vector3( h.x,  h.y,  h.z)
		var p011 := center + Vector3(-h.x,  h.y,  h.z)
		_quad_uv(st, p001, p011, p111, p101, Vector3(0, 0, 1), Plane(1, 0, 0, 1), uv_s, off, 0)
		_quad_uv(st, p100, p110, p010, p000, Vector3(0, 0, -1), Plane(-1, 0, 0, 1), uv_s, off, 1)
		_quad_uv(st, p101, p111, p110, p100, Vector3(1, 0, 0), Plane(0, 0, -1, 1), uv_s, off, 2)
		_quad_uv(st, p000, p010, p011, p001, Vector3(-1, 0, 0), Plane(0, 0, 1, 1), uv_s, off, 3)
		_quad_uv(st, p011, p010, p110, p111, Vector3(0, 1, 0), Plane(1, 0, 0, 1), uv_s, off, 4)
		_quad_uv(st, p000, p001, p101, p100, Vector3(0, -1, 0), Plane(1, 0, 0, 1), uv_s, off, 5)
		return

	var hx := h.x - bev
	var hz := h.z - bev
	var y0 := center.y - h.y
	var y1 := center.y + h.y

	# 4 faces principales en retrait de 8 mm aux angles
	_quad_uv(st, Vector3(center.x - hx, y0, center.z + h.z), Vector3(center.x - hx, y1, center.z + h.z), Vector3(center.x + hx, y1, center.z + h.z), Vector3(center.x + hx, y0, center.z + h.z), Vector3(0, 0, 1), Plane(1, 0, 0, 1), uv_s, off, 0)
	_quad_uv(st, Vector3(center.x + hx, y0, center.z - h.z), Vector3(center.x + hx, y1, center.z - h.z), Vector3(center.x - hx, y1, center.z - h.z), Vector3(center.x - hx, y0, center.z - h.z), Vector3(0, 0, -1), Plane(-1, 0, 0, 1), uv_s, off, 1)
	_quad_uv(st, Vector3(center.x + h.x, y0, center.z + hz), Vector3(center.x + h.x, y1, center.z + hz), Vector3(center.x + h.x, y1, center.z - hz), Vector3(center.x + h.x, y0, center.z - hz), Vector3(1, 0, 0), Plane(0, 0, -1, 1), uv_s, off, 2)
	_quad_uv(st, Vector3(center.x - h.x, y0, center.z - hz), Vector3(center.x - h.x, y1, center.z - hz), Vector3(center.x - h.x, y1, center.z + hz), Vector3(center.x - h.x, y0, center.z + hz), Vector3(-1, 0, 0), Plane(0, 0, 1, 1), uv_s, off, 3)

	# 4 chanfreins d'angle verticaux a normales lissees (accrochent un reflet speculaire realiste !)
	_bevel_quad_st(st, Vector3(center.x + hx, y0, center.z + h.z), Vector3(center.x + hx, y1, center.z + h.z), Vector3(center.x + h.x, y1, center.z + hz), Vector3(center.x + h.x, y0, center.z + hz), Vector3(0, 0, 1), Vector3(1, 0, 0), uv_s, off, 0)
	_bevel_quad_st(st, Vector3(center.x + h.x, y0, center.z - hz), Vector3(center.x + h.x, y1, center.z - hz), Vector3(center.x + hx, y1, center.z - h.z), Vector3(center.x + hx, y0, center.z - h.z), Vector3(1, 0, 0), Vector3(0, 0, -1), uv_s, off, 2)
	_bevel_quad_st(st, Vector3(center.x - hx, y0, center.z - h.z), Vector3(center.x - hx, y1, center.z - h.z), Vector3(center.x - h.x, y1, center.z - hz), Vector3(center.x - h.x, y0, center.z - hz), Vector3(0, 0, -1), Vector3(-1, 0, 0), uv_s, off, 1)
	_bevel_quad_st(st, Vector3(center.x - h.x, y0, center.z + hz), Vector3(center.x - h.x, y1, center.z + hz), Vector3(center.x - hx, y1, center.z + h.z), Vector3(center.x - hx, y0, center.z + h.z), Vector3(-1, 0, 0), Vector3(0, 0, 1), uv_s, off, 3)

	# Dessus & dessous
	_quad_uv(st, Vector3(center.x - h.x, y1, center.z + h.z), Vector3(center.x - h.x, y1, center.z - h.z), Vector3(center.x + h.x, y1, center.z - h.z), Vector3(center.x + h.x, y1, center.z + h.z), Vector3(0, 1, 0), Plane(1, 0, 0, 1), uv_s, off, 4)
	_quad_uv(st, Vector3(center.x - h.x, y0, center.z - h.z), Vector3(center.x - h.x, y0, center.z + h.z), Vector3(center.x + h.x, y0, center.z + h.z), Vector3(center.x + h.x, y0, center.z - h.z), Vector3(0, -1, 0), Plane(1, 0, 0, 1), uv_s, off, 5)

func _bevel_quad_st(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, na: Vector3, nd: Vector3, s: float, off: Vector3, face: int) -> void:
	var n_mid := (na + nd).normalized()
	var tvec := Vector3.UP.cross(n_mid).normalized()
	var tg := Plane(tvec.x, tvec.y, tvec.z, 1.0)
	var ua := _uv_for_pt(a + off, face, s)
	var ub := _uv_for_pt(b + off, face, s)
	var uc := _uv_for_pt(c + off, face, s)
	var ud := _uv_for_pt(d + off, face, s)
	st.set_normal(na); st.set_tangent(tg); st.set_uv(ua); st.add_vertex(a)
	st.set_normal(na); st.set_tangent(tg); st.set_uv(ub); st.add_vertex(b)
	st.set_normal(nd); st.set_tangent(tg); st.set_uv(uc); st.add_vertex(c)
	st.set_normal(na); st.set_tangent(tg); st.set_uv(ua); st.add_vertex(a)
	st.set_normal(nd); st.set_tangent(tg); st.set_uv(uc); st.add_vertex(c)
	st.set_normal(nd); st.set_tangent(tg); st.set_uv(ud); st.add_vertex(d)

func _uv_for_pt(v: Vector3, face: int, s: float) -> Vector2:
	match face:
		0: return Vector2(v.x * s, -v.y * s)
		1: return Vector2(-v.x * s, -v.y * s)
		2: return Vector2(-v.z * s, -v.y * s)
		3: return Vector2(v.z * s, -v.y * s)
		4: return Vector2(v.x * s, v.z * s)
		_: return Vector2(v.x * s, -v.z * s)

func _quad_uv(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, tg: Plane, s: float, off: Vector3, face: int) -> void:
	var ua := _uv_for_pt(a + off, face, s)
	var ub := _uv_for_pt(b + off, face, s)
	var uc := _uv_for_pt(c + off, face, s)
	var ud := _uv_for_pt(d + off, face, s)

	st.set_normal(n); st.set_tangent(tg); st.set_uv(ua); st.add_vertex(a)
	st.set_normal(n); st.set_tangent(tg); st.set_uv(ub); st.add_vertex(b)
	st.set_normal(n); st.set_tangent(tg); st.set_uv(uc); st.add_vertex(c)

	st.set_normal(n); st.set_tangent(tg); st.set_uv(ua); st.add_vertex(a)
	st.set_normal(n); st.set_tangent(tg); st.set_uv(uc); st.add_vertex(c)
	st.set_normal(n); st.set_tangent(tg); st.set_uv(ud); st.add_vertex(d)

# ================================================================== Poolrooms, rapport Gemini n°2
func _kind_st(kind: String) -> SurfaceTool:
	if not st_kinds.has(kind):
		st_kinds[kind] = _begin_st()
	return st_kinds[kind]

# temperature de couleur -> RGB (approximation de Tanner Helland, 1 000-12 000 K)
static func kelvin_color(k: float) -> Color:
	var t := clampf(k, 1000.0, 12000.0) / 100.0
	var r: float; var g: float; var b: float
	if t <= 66.0:
		r = 255.0
		g = 99.4708025861 * log(t) - 161.1195681661
		b = 0.0 if t <= 19.0 else 138.5177312231 * log(t - 10.0) - 305.0447927307
	else:
		r = 329.698727446 * pow(t - 60.0, -0.1332047592)
		g = 288.1221695283 * pow(t - 60.0, -0.0755148492)
		b = 255.0
	return Color(clampf(r, 0.0, 255.0) / 255.0, clampf(g, 0.0, 255.0) / 255.0, clampf(b, 0.0, 255.0) / 255.0)

static var _emit_cache: Dictionary = {}
static func _emit_mat(col: Color, energy: float) -> StandardMaterial3D:
	var key := "%.2f,%.2f,%.2f,%.1f" % [col.r, col.g, col.b, energy]
	if _emit_cache.has(key):
		return _emit_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.roughness = 0.4
	_emit_cache[key] = m
	return m

func _emissive_box(size: Vector3, pos: Vector3, col: Color, energy: float, rot_y: float = 0.0) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = size
	mi.mesh = bm
	mi.material_override = _emit_mat(col, energy)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.rotation.y = rot_y
	add_child(mi)

# energie Godot d'un luminaire a partir de l'eclairement vise (lux) ; reperes calibres a l'oeil
const _FIX_BASE := {"ceil": 2.3, "slot": 1.5, "tube": 1.8, "cage": 1.3, "sconce": 0.9, "flood": 3.6,
	"strip": 0.55, "glow": 0.9, "sign": 0.6, "sun": 7.0}

var _fix_blocks: Array = []
# mur le plus proche d'une applique (blocs droits a sa hauteur, a moins de 1,5 m) : lacet tourne vers
# la piece et position de sa platine sur la face du mur ; {} si aucun mur
func _sconce_wall(p: Vector3) -> Dictionary:
	var best := 1.5
	var out := {}
	for b in _fix_blocks:
		if absf(float(b.get("rot", 0.0))) > 0.001 or bool(b.get("nocol", false)):
			continue
		var w := float(b["w"]); var d := float(b["d"])
		var y0 := float(b.get("y0", 0.0))
		var h := float(b["h"]) if b.has("h") else _h_box(float(b["x"]), float(b["z"]), w, d)
		if p.y < y0 or p.y > y0 + h or h < 1.5:
			continue
		var x0 := float(b["x"]) - w * 0.5; var x1 := x0 + w
		var z0 := float(b["z"]) - d * 0.5; var z1 := z0 + d
		if p.x > x0 and p.x < x1 and p.z > z0 and p.z < z1:
			continue
		# distance a chaque face, la projection du point devant tomber sur la face (marge 0,15 m)
		var cand := []
		if p.z > z0 + 0.15 and p.z < z1 - 0.15:
			cand.append([p.x - x1, Vector3(1, 0, 0), Vector3(x1, p.y, p.z)])
			cand.append([x0 - p.x, Vector3(-1, 0, 0), Vector3(x0, p.y, p.z)])
		if p.x > x0 + 0.15 and p.x < x1 - 0.15:
			cand.append([p.z - z1, Vector3(0, 0, 1), Vector3(p.x, p.y, z1)])
			cand.append([z0 - p.z, Vector3(0, 0, -1), Vector3(p.x, p.y, z0)])
		for cd in cand:
			var dist := float(cd[0])
			if dist >= -0.05 and dist < best:
				best = dist
				var n: Vector3 = cd[1]
				out = {"yaw": atan2(n.x, n.z), "pos": (cd[2] as Vector3) + n * 0.13}
	return out

func _build_fixture(f: Dictionary, mats: BkrMaterials) -> void:
	var t := str(f["t"])
	var p := Vector3(float(f["x"]), float(f["y"]), float(f["z"]))
	var lux := float(f.get("lux", 150.0))
	var col := kelvin_color(float(f.get("k", 5000.0))) if float(f.get("k", 0.0)) > 0.0 else Color(1, 1, 1)
	if f.has("col"):
		var cc: Array = f["col"]
		col = Color(float(cc[0]), float(cc[1]), float(cc[2]))
	var hl := _h_at(p.x, p.z)
	var e := float(_FIX_BASE.get(t, 1.0)) * lux / 300.0
	var light: Light3D = null
	match t:
		"ceil", "slot", "tube":
			var w := float(f.get("w", 0.15 if t == "slot" else 0.6))
			var d := float(f.get("d", 1.6 if t == "slot" else 0.6))
			if t == "tube":
				w = 0.08; d = float(f.get("len", 1.2))
			var ax := bool(f.get("along_x", false))
			var sz := Vector3(d, 0.03, w) if ax else Vector3(w, 0.03, d)
			var y := minf(p.y, hl) - 0.02
			_emissive_box(sz, Vector3(p.x, y, p.z), col, 3.2)
			var sp := SpotLight3D.new()
			sp.position = Vector3(p.x, y - 0.06, p.z)
			sp.rotation.x = -PI * 0.5
			sp.spot_angle = 72.0 if t != "slot" else 80.0
			sp.spot_range = maxf(8.0, y * 2.2 + 4.0)
			sp.spot_attenuation = 0.9
			e *= clampf(y / 3.5, 1.0, 3.0)
			light = sp
			# rebond du sol carrele vers le plafond : sans lui, le cone n'eclairait que le sol et
			# les plafonds restaient noirs (captures R27, R28, R31) ; omni douce sans reflet, enfant
			# du spot (meme budget LOD), a 0,9 m du sol le long de l'axe du cone
			var fb := OmniLight3D.new()
			fb.position = Vector3(0.0, 0.0, -maxf(0.5, y - 0.9))
			fb.light_color = col
			fb.light_energy = e * 0.18   # meme facteur que set_blackout_factor
			fb.light_specular = 0.0
			fb.omni_range = 7.0
			fb.omni_attenuation = 1.0
			fb.shadow_enabled = false
			fb.light_volumetric_fog_energy = 0.0
			sp.add_child(fb)
			if t == "tube" and bool(f.get("buzz", false)):
				var ap := AudioStreamPlayer3D.new()
				BkrAudioEngine.configure_3d_loop(ap, BkrAudioSynth.get_buzz(), Vector3(p.x, y - 0.1, p.z), -24.0, 8.0)
				add_child(ap)
		"cage":
			var y2 := minf(p.y, hl) - 0.35
			# suspension grillagee Poly Haven (CC0), pendue au plafond ; ampoule emissive dedans
			var hung := BkrArchExtras.spawn_native(self, BkrArchExtras.ph("caged_hanging_light"), Vector3(p.x, minf(p.y, hl), p.z), 0.0, 1, 0.0, Transform3D.IDENTITY, false)
			if hung:
				y2 = minf(p.y, hl) - 0.55
			_emissive_box(Vector3(0.1, 0.13, 0.1), Vector3(p.x, y2, p.z), col, 4.0)
			var ol := OmniLight3D.new()
			ol.position = Vector3(p.x, y2 - 0.1, p.z); ol.omni_range = 7.0; ol.omni_attenuation = 1.2
			light = ol
		"sconce", "sign", "glow":
			if t == "sconce":
				# applique industrielle en cage (Poly Haven, CC0) ; repli : boite emissive.
				# Le modele sort du mur vers +z (platine en z = 0) : sans lacet donne, on le pose sur
				# le mur le plus proche, tourne vers la piece (les appliques sortaient de cote, le long
				# du mur, capture m30)
				var syaw := float(f.get("yaw", 0.0))
				if not f.has("yaw"):
					var sn := _sconce_wall(p)
					if not sn.is_empty():
						syaw = float(sn["yaw"])
						p = sn["pos"]
				if not BkrArchExtras.spawn_native(self, BkrArchExtras.ph("industrial_wall_sconce"), p - Vector3(0, 0.17, 0), syaw, 0, 0.0, Transform3D.IDENTITY, false):
					_emissive_box(Vector3(0.22, 0.28, 0.22), p, col, 2.6, float(f.get("yaw", 0.0)))
				else:
					_emissive_box(Vector3(0.08, 0.1, 0.08), p, col, 3.0)
			elif t == "sign":
				_emissive_box(Vector3(0.5, 0.16, 0.05), p, col, 4.0)
			var ol2 := OmniLight3D.new()
			ol2.position = p
			ol2.omni_range = float(f.get("range", 6.0 if t == "sconce" else 4.0))
			ol2.omni_attenuation = 1.3
			light = ol2
		"strip":
			var L := float(f.get("len", 2.0))
			var ax2 := bool(f.get("along_x", true))
			_emissive_box(Vector3(L, 0.04, 0.05) if ax2 else Vector3(0.05, 0.04, L), p, col, 3.0)
			var ol3 := OmniLight3D.new()
			ol3.position = p; ol3.omni_range = maxf(3.5, L * 1.2); ol3.omni_attenuation = 1.1
			light = ol3
		"flood", "sun":
			if t == "flood":
				if not BkrArchExtras.spawn_native(self, BkrArchExtras.ph("flood_lights") + "#flood_lights_wall_", p - Vector3(0, 0.3, 0), float(f.get("yaw", 0.0)), 0, 0.0, Transform3D.IDENTITY, false):
					_emissive_box(Vector3(0.36, 0.26, 0.08), p, col, 5.0, float(f.get("yaw", 0.0)))
			var sp2 := SpotLight3D.new()
			sp2.position = p
			sp2.rotation = Vector3(deg_to_rad(float(f.get("pitch", -40.0))), float(f.get("yaw", 0.0)), 0.0)
			sp2.spot_angle = float(f.get("angle", 38.0 if t == "flood" else 62.0))
			sp2.spot_range = 40.0 if t == "sun" else 28.0
			sp2.spot_attenuation = 0.7
			light = sp2
	if light == null:
		return
	light.light_color = col
	light.light_energy = e
	light.light_volumetric_fog_energy = 0.0
	light.shadow_enabled = false
	light.visible = false
	add_child(light)
	var bounce: OmniLight3D = null
	if light.get_child_count() > 0 and light.get_child(0) is OmniLight3D:
		bounce = light.get_child(0) as OmniLight3D
	steady_lights.append({"light": light, "bounce": bounce, "base_e": e})

func _build_pool_extras(data: Dictionary, mats: BkrMaterials, laws: Laws, with_audio: bool, wox: float, woz: float) -> void:
	pool_cells = data.get("pool_cells", [])
	climb_zones = data.get("climbs", [])
	current_zones = data.get("currents", [])
	_fix_blocks = data.get("blocks", [])
	for f in data.get("fixtures", []):
		_build_fixture(f, mats)
	# cylindres (filtres a sable, pilier central, noyau du colimacon)
	for cy in data.get("cyls", []):
		var r := float(cy["r"]); var h := float(cy["h"]); var y0 := float(cy.get("y0", 0.0))
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new(); cm.top_radius = r; cm.bottom_radius = r; cm.height = h; cm.radial_segments = 24
		mi.mesh = cm
		var kind := str(cy.get("kind", "wall"))
		mi.material_override = mats.wallpaper if kind == "wall" else mats.pool_kind(kind)
		mi.position = Vector3(float(cy["x"]), y0 + h * 0.5, float(cy["z"]))
		add_child(mi)
		var col := CollisionShape3D.new()
		var cs := CylinderShape3D.new(); cs.radius = r; cs.height = h
		col.shape = cs; col.position = mi.position
		add_child(col)
	_ceiling_ripples(data)
	# brumes locales : vapeur des saunas et grottes, absorption des salles noires (anti-fuite SDFGI)
	for fg in ([] if compat_renderer() else data.get("fogs", [])):
		var fv := FogVolume.new()
		fv.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
		fv.size = Vector3(float(fg["w"]), float(fg["h"]), float(fg["d"]))
		fv.position = Vector3(float(fg["x"]), float(fg["y"]), float(fg["z"]))
		var fm := FogMaterial.new()
		fm.density = float(fg.get("density", 0.3))
		var al: Array = fg.get("albedo", [1.0, 1.0, 1.0])
		fm.albedo = Color(float(al[0]), float(al[1]), float(al[2]))
		fm.edge_fade = 0.3
		fv.material = fm
		add_child(fv)
	# sondes de reflexion en projection de boite dans les grands halls (comblent les angles morts du SSR).
	# Pas en rendu Compatibility (version web) : capturees une fois, salle encore noire, elles faisaient
	# refleter du noir au carrelage brillant (piliers noirs, murs pointilles de R14, capture c1)
	for pr in ([] if compat_renderer() else data.get("probes", [])):
		var rp := ReflectionProbe.new()
		rp.size = Vector3(float(pr["w"]), float(pr["h"]) + 0.4, float(pr["d"]))
		rp.position = Vector3(float(pr["x"]), float(pr["h"]) * 0.5, float(pr["z"]))
		rp.box_projection = true
		rp.interior = true
		rp.update_mode = ReflectionProbe.UPDATE_ONCE
		rp.max_distance = 40.0
		add_child(rp)
	for pt in data.get("paints", []):
		match str(pt["t"]):
			"sunset":
				# faux ciel fige du Level -37 : degrade or / orange / rose / violet, autoeclaire
				var grad := Gradient.new()
				grad.offsets = PackedFloat32Array([0.0, 0.35, 0.7, 1.0])
				grad.colors = PackedColorArray([Color(1.0, 0.78, 0.38), Color(1.0, 0.52, 0.28), Color(0.92, 0.42, 0.55), Color(0.42, 0.30, 0.62)])
				var gt := GradientTexture2D.new(); gt.gradient = grad; gt.width = 8; gt.height = 256
				gt.fill_from = Vector2(0, 1); gt.fill_to = Vector2(0, 0)
				var sm := StandardMaterial3D.new()
				sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				sm.albedo_texture = gt
				sm.emission_enabled = true; sm.emission_texture = gt; sm.emission_energy_multiplier = 1.6
				var sky := MeshInstance3D.new()
				var pm := PlaneMesh.new(); pm.size = Vector2(float(pt["w"]), float(pt["d"])); pm.flip_faces = true
				sky.mesh = pm; sky.material_override = sm
				sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sky.position = Vector3(float(pt["x"]) + float(pt["w"]) * 0.5, float(pt["y"]) - 0.05, float(pt["z"]) + float(pt["d"]) * 0.5)
				add_child(sky)
			"waves":
				set_meta("wave_rect", Vector4(wox + float(pt["x"]), woz + float(pt["z"]), wox + float(pt["x"]) + float(pt["w"]), woz + float(pt["z"]) + float(pt["d"])))
				set_meta("wave_amp", float(pt["amp"]))
	if has_meta("wave_rect"):
		for ch in get_children():
			if ch is MeshInstance3D and (ch as MeshInstance3D).material_override == mats.water_mat:
				(ch as MeshInstance3D).set_instance_shader_parameter("wave_rect", get_meta("wave_rect"))
				(ch as MeshInstance3D).set_instance_shader_parameter("wave_rect_amp", get_meta("wave_amp"))
	# occlusion (rapport 2.5) : les murs pleins des salles masquent ce qu'il y a derriere
	if laws.archetype == "poolrooms":
		_build_occluders(data)
		_apply_visibility_ranges(self, 0)
		if with_audio:
			_build_reverb_areas()

# VisibilityRange (rapport 2, 4.3) : les petits objets (luminaires, mobilier, accessoires) ne sont plus
# dessines au-dela de 45 m, avec un fondu ; murs, sols et eau restent toujours visibles.
func _apply_visibility_ranges(n: Node, depth: int) -> void:
	if depth > 6:
		return
	for ch in n.get_children():
		if ch is GeometryInstance3D:
			var gi := ch as GeometryInstance3D
			var ab := gi.get_aabb()
			if ab.size.length() < 3.5 and gi.visibility_range_end == 0.0:
				gi.visibility_range_end = 45.0
				gi.visibility_range_end_margin = 6.0
				gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		_apply_visibility_ranges(ch, depth + 1)

# OccluderInstance3D : boites des grands murs opaques (l'eau transparente n'occulte rien)
func _build_occluders(data: Dictionary) -> void:
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	for b in data.get("blocks", []):
		if absf(float(b.get("rot", 0.0))) > 0.001 or bool(b.get("nocol", false)):
			continue
		if str(b.get("kind", "wall")) in ["glass", "void_white", "frame", "floor"]:
			continue
		var w := float(b["w"]); var d := float(b["d"])
		var y0 := float(b.get("y0", 0.0))
		var h := float(b["h"]) if b.has("h") else _h_box(float(b["x"]), float(b["z"]), w, d)
		if h < 2.0 or maxf(w, d) < 2.0 or y0 > 0.5:
			continue
		var mn := Vector3(float(b["x"]) - w * 0.5, maxf(y0, 0.0), float(b["z"]) - d * 0.5)
		var mx := Vector3(float(b["x"]) + w * 0.5, y0 + h, float(b["z"]) + d * 0.5)
		var base := verts.size()
		for k in 8:
			verts.append(Vector3(mx.x if (k & 1) else mn.x, mx.y if (k & 2) else mn.y, mx.z if (k & 4) else mn.z))
		for q in [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]:
			idx.append_array(PackedInt32Array([base + q[0], base + q[1], base + q[2], base + q[0], base + q[2], base + q[3]]))
	if verts.is_empty():
		return
	var occ := ArrayOccluder3D.new()
	occ.set_arrays(verts, idx)
	var oi := OccluderInstance3D.new()
	oi.occluder = occ
	add_child(oi)

# reflets de l'eau au plafond (vie d'une piscine sans entite) : au-dessus des bassins des salles
# eclairees seulement, sous les plafonds de moins de 7 m, jamais devant un puits de jour
var _ripple_shader: Shader = null
func _ceiling_ripples(data: Dictionary) -> void:
	if _ripple_shader == null:
		_ripple_shader = load("res://world/PoolCeilRipple.gdshader") as Shader
	var skys: Array = data.get("skylights", [])
	for bz in data.get("basins", []):
		if float(bz.get("depth", 0.0)) < 0.3:
			continue
		var br := Rect2(float(bz["x"]), float(bz["z"]), float(bz["w"]), float(bz["d"]))
		var ctr := br.get_center()
		var cell_r := Rect2()
		var lit := false
		for pc in pool_cells:
			var cr := Rect2(float(pc["x0"]), float(pc["z0"]), 24.0, 24.0)
			if cr.has_point(ctr):
				cell_r = cr
				lit = bool(pc.get("lit", false)) and not bool(pc.get("dark", false))
		if not lit:
			continue
		var ch := _h_at(ctr.x, ctr.y)
		if ch > 7.0:
			continue
		var area := br.grow(0.6).intersection(cell_r.grow(-0.15))
		var parts: Array = [area]
		for sk in skys:
			parts = _rect_sub(parts, Rect2(float(sk["x"]) - 0.2, float(sk["z"]) - 0.2, float(sk["w"]) + 0.4, float(sk["d"]) + 0.4))
		var strength := 0.25 * clampf(1.4 - ch / 8.0, 0.35, 1.0)
		for pr: Rect2 in parts:
			if pr.size.x < 0.4 or pr.size.y < 0.4:
				continue
			var mi := MeshInstance3D.new()
			var pm := PlaneMesh.new()
			pm.size = pr.size
			pm.flip_faces = true
			mi.mesh = pm
			var sm := ShaderMaterial.new()
			sm.shader = _ripple_shader
			sm.set_shader_parameter("ctr_off", pr.get_center() - ctr)
			sm.set_shader_parameter("half_size", br.size * 0.5 + Vector2(0.6, 0.6))
			sm.set_shader_parameter("strength", strength)
			mi.material_override = sm
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.position = Vector3(pr.get_center().x, ch - 0.012, pr.get_center().y)
			add_child(mi)

# une Area3D par salle : la reverberation des sources 3D suit l'archetype (rapport 3.4)
func _build_reverb_areas() -> void:
	for pc in pool_cells:
		var bus := str(pc.get("bus", "Reverb_Pool"))
		var has_bus := AudioServer.get_bus_index(bus) >= 0
		if not has_bus and not BkrAudioEngine.web_light():
			continue
		var ar := Area3D.new()
		ar.monitoring = false
		# detectable par requete de point (couche 20) : le moteur audio y lit l'archetype courant
		# (version web : sans bus de salle, la zone ne sert plus qu'a regler Room3D)
		ar.monitorable = true
		ar.reverb_bus_enabled = has_bus
		ar.reverb_bus_name = bus
		ar.reverb_bus_amount = 0.85
		ar.reverb_bus_uniformity = 0.6
		ar.collision_layer = 1 << 19
		ar.collision_mask = 0
		ar.set_meta("pool_id", str(pc.get("id", "R01")))
		ar.add_to_group("bkr_pool_reverb")
		var sh := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = Vector3(24.0, float(pc.get("h", 5.0)) + 2.0, 24.0)
		sh.shape = bx
		ar.position = Vector3(float(pc["x0"]) + 12.0, float(pc.get("h", 5.0)) * 0.5, float(pc["z0"]) + 12.0)
		ar.add_child(sh)
		add_child(ar)
