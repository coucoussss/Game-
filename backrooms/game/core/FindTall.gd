extends SceneTree
# outil : histogramme des hauteurs + grands volumes / coursives pres de l'origine
func _init() -> void:
	var seed := 0xBACC_0000_1234
	var lvl := "0"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--level="): lvl = a.substr(8)
	var g := Level0Gen.new(seed, lvl)
	var hist := {}
	var free_n := 0
	var tot := 0
	var cats := {}
	for cx in range(-5, 6):
		for cy in range(-5, 6):
			var d := g.generate(cx, cy)
			tot += 1
			for z in d["zones"]:
				var c: String = BkrPlanGen.CATEGORY.get(str(z["style"]), "?")
				cats[c] = int(cats.get(c, 0)) + int(z["tiles"])
			var th: PackedFloat32Array = d.get("tile_h", PackedFloat32Array())
			if th.size() != 100: continue
			free_n += 1
			for j in 8:
				for i in 8:
					var b := int(th[(i + 1) + (j + 1) * 10])
					hist[b] = int(hist.get(b, 0)) + 1
			for st in d["stairs"]:
				if absf(float(st["rise"]) - Level0Gen.BALC_Y) < 0.01:
					print("STAIR chunk %d,%d monde x=%.1f z=%.1f dir=%d,%d" % [cx, cy, cx * 48 + float(st["x"]), cy * 48 + float(st["z"]), int(st["dx"]), int(st["dz"])])
			var best := 0.0
			var bi := Vector2i()
			for j in 8:
				for i in 8:
					if th[(i + 1) + (j + 1) * 10] > best:
						best = th[(i + 1) + (j + 1) * 10]; bi = Vector2i(i, j)
			if best >= 6.0:
				print("TALL chunk %d,%d h=%.1f tuile monde x=%.1f z=%.1f balc=%d" % [cx, cy, best, cx * 48 + bi.x * 6 + 3, cy * 48 + bi.y * 6 + 3, (d["balconies"] as Array).size()])
	print("FREEFORM ", free_n, "/", tot, " HIST ", hist, " CATS ", cats)
	quit()
