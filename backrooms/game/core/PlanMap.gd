# PlanMap.gd — outil : dessine le plan vu de dessus d'une zone (murs, piliers, portes,
# dalles lumineuses) dans un PNG, pour juger l'irregularite d'un coup d'oeil.
# godot --headless --path game --script core/PlanMap.gd -- --level=0 --out=C:/x.png [--n=5] [--ox=0 --oy=0]
extends SceneTree

func _init() -> void:
	var level := "0"
	var out := "user://plan.png"
	var n := 5
	var ox := 0
	var oy := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--level="): level = a.substr(8)
		elif a.begins_with("--out="): out = a.substr(6)
		elif a.begins_with("--n="): n = int(a.substr(4))
		elif a.begins_with("--ox="): ox = int(a.substr(5))
		elif a.begins_with("--oy="): oy = int(a.substr(5))
	var px := 4  # pixels par metre
	var span := Level0Gen.CELLS * Level0Gen.CELL
	var size := int(span * n * px)
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	img.fill(Color(0.93, 0.88, 0.62))
	var g := Level0Gen.new(0xBACC00001234, level)
	for ci in n:
		for cj in n:
			var t0 := Time.get_ticks_msec()
			var d := g.generate(ox + ci, oy + cj)
			var zs: Array = []
			for z in d["zones"]: zs.append(str(z["style"]))
			print("chunk %d,%d : %d ms, %d blocs (avant connexite %d) %s %s" % [ox + ci, oy + cj, Time.get_ticks_msec() - t0, d["blocks"].size(), int(d.get("dbg_before", 0)), d["layout"], str(zs)])
			var bx := ci * span
			var bz := cj * span
			# murs de grille historiques
			var cs: float = d["cell_size"]
			for w in d["walls"]:
				var r: Rect2
				if int(w["dir"]) == 0:
					r = Rect2(bx + int(w["cx"]) * cs, bz + int(w["cz"]) * cs - 0.12, cs, 0.24)
				else:
					r = Rect2(bx + int(w["cx"]) * cs - 0.12, bz + int(w["cz"]) * cs, 0.24, cs)
				_fill(img, r, px, Color(0.35, 0.3, 0.15))
			for p in d["pillars"]:
				_fill(img, Rect2(bx + int(p[0]) * cs + cs * 0.5 - 0.5, bz + int(p[1]) * cs + cs * 0.5 - 0.5, 1.0, 1.0), px, Color(0.35, 0.3, 0.15))
			# plan libre
			for b in d["blocks"]:
				_block(img, b, bx, bz, px, Color(0.25, 0.2, 0.1) if str(b["kind"]) == "wall" else Color(0.45, 0.25, 0.1))
			for hz in d.get("holes", []):
				_fill(img, Rect2(bx + float(hz["x"]), bz + float(hz["z"]), float(hz["w"]), float(hz["d"])), px, Color(0.05, 0.05, 0.08))
			for hm in d.get("hole_mats", []):
				print("FOSSES chunk %d,%d monde x=%.1f z=%.1f (%dx%d)" % [ox + ci, oy + cj, (ox + ci) * span + float(hm["x"]), (oy + cj) * span + float(hm["z"]), int(hm["n"]), int(hm["m"])])
			for dm in d["doors_m"]:
				var c := Color(0.8, 0.1, 0.1) if int(dm["door"]) == 2 else Color(0.2, 0.4, 0.9)
				_fill(img, Rect2(bx + float(dm["x"]) - 0.5, bz + float(dm["z"]) - 0.5, 1.0, 1.0), px, c)
			for l in d["lights_m"]:
				if int(l[2]) == 2:
					_fill(img, Rect2(bx + float(l[0]) - 0.3, bz + float(l[1]) - 0.3, 0.6, 0.6), px, Color(1, 1, 1))
			# bord de chunk (fin, pour reperer les coutures)
			_fill(img, Rect2(bx, bz, span, 0.1), px, Color(0.75, 0.7, 0.5))
			_fill(img, Rect2(bx, bz, 0.1, span), px, Color(0.75, 0.7, 0.5))
	img.save_png(out)
	print("PLAN ecrit : ", out)
	quit()

func _fill(img: Image, r: Rect2, px: int, c: Color) -> void:
	var x0 := clampi(int(r.position.x * px), 0, img.get_width() - 1)
	var y0 := clampi(int(r.position.y * px), 0, img.get_height() - 1)
	var x1 := clampi(int(ceil(r.end.x * px)), 0, img.get_width())
	var y1 := clampi(int(ceil(r.end.y * px)), 0, img.get_height())
	if x1 > x0 and y1 > y0:
		img.fill_rect(Rect2i(x0, y0, x1 - x0, y1 - y0), c)

func _block(img: Image, b: Dictionary, bx: float, bz: float, px: int, c: Color) -> void:
	var rot := float(b.get("rot", 0.0))
	var w := float(b["w"]); var d := float(b["d"])
	var cx := bx + float(b["x"]); var cz := bz + float(b["z"])
	if absf(rot) < 0.001:
		_fill(img, Rect2(cx - w * 0.5, cz - d * 0.5, w, d), px, c)
		return
	var R := maxf(w, d)
	var co := cos(-rot); var si := sin(-rot)
	for i in range(int((cx - R) * px), int((cx + R) * px)):
		for j in range(int((cz - R) * px), int((cz + R) * px)):
			if i < 0 or j < 0 or i >= img.get_width() or j >= img.get_height():
				continue
			var dx := (i + 0.5) / px - cx
			var dz := (j + 0.5) / px - cz
			var lx := dx * co - dz * si
			var lz := dx * si + dz * co
			if absf(lx) <= w * 0.5 and absf(lz) <= d * 0.5:
				img.set_pixel(i, j, c)
