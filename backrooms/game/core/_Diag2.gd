extends SceneTree
func _init() -> void:
	for lvl in ["2"]:
		var g := Level0Gen.new(4242, lvl)
		for cx in range(-2, 3):
			for cy in range(-2, 3):
				var d := g.generate(cx, cy)
				if d["blocks"].is_empty(): continue
				var pg := BkrPlanGen.new()
				var wb: Array = []
				for bb in d["blocks"]:
					var y0 := float(bb.get("y0", 0.0))
					if y0 > 0.3 or str(bb.get("kind", "wall")) == "frame": continue
					if bb.has("h") and y0 + float(bb["h"]) < 0.3: continue
					wb.append(bb)
				pg.blocks = wb
				var occ := pg.occupancy()
				var comp := pg._components(occ)
				var border := {}
				var G := BkrPlanGen.G
				for i in G:
					for k in [i, i + (G - 1) * G, i * G, i * G + G - 1]:
						if comp[k] >= 0: border[comp[k]] = true
				var cells := {}
				for k2 in comp.size():
					if comp[k2] >= 0 and not border.has(comp[k2]):
						cells[comp[k2]] = cells.get(comp[k2], []) + [Vector2i(k2 % G, k2 / G)]
				for c in cells:
					var a: Array = cells[c]
					print("L", lvl, " chunk ", cx, ",", cy, " poche de ", a.size(), " cellules, ex ", a[0], " style? ", d.get("styles", ""))
	quit()
