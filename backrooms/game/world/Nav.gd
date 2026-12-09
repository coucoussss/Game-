# Nav.gd — navigation des entites : grille d'occupation 0,5 m construite DIRECTEMENT
# depuis les collisions reelles des chunks charges (murs, piliers, portes fermees,
# mobilier, batiments...), puis A* natif (AStarGrid2D, C++) + lissage par ligne de vue.
# Les entites contournent donc les murs, passent par les portes et ne traversent plus rien.
class_name BkrNav
extends RefCounted

const RES: float = 0.5
var astar := AStarGrid2D.new()
var origin := Vector2.ZERO
var ready := false
var signature := ""

func rebuild(chunks: Array, span: float, center_chunk: Vector2i, radius: int) -> void:
	var n := int(round(span * float(2 * radius + 1) / RES))
	origin = Vector2(float(center_chunk.x - radius) * span, float(center_chunk.y - radius) * span)
	astar.region = Rect2i(0, 0, n, n)
	astar.cell_size = Vector2(RES, RES)
	astar.offset = origin + Vector2(RES * 0.5, RES * 0.5)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()
	for cv in chunks:
		if is_instance_valid(cv):
			_raster_node(cv, (cv as Node3D).transform)
	ready = true

# transformations composees a la main : fonctionne aussi hors arbre (tests headless)
func _raster_node(n: Node, xf_parent: Transform3D) -> void:
	for c in n.get_children():
		var xf := xf_parent
		if c is Node3D:
			xf = xf_parent * (c as Node3D).transform
		if c is CollisionShape3D:
			var cs := c as CollisionShape3D
			if not cs.disabled and cs.shape is BoxShape3D:
				_raster_box(cs, xf)
		if c.get_child_count() > 0:
			_raster_node(c, xf)

func _raster_box(c: CollisionShape3D, xf: Transform3D) -> void:
	var hs: Vector3 = (c.shape as BoxShape3D).size * 0.5
	var mn := Vector3(INF, INF, INF)
	var mx := Vector3(-INF, -INF, -INF)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var p := xf * Vector3(hs.x * sx, hs.y * sy, hs.z * sz)
				mn = mn.min(p)
				mx = mx.max(p)
	# obstacle = volume haut (>= 1 m) qui coupe la hauteur d'un corps ; sols, marches,
	# plafonds et dalles ne bloquent pas.
	if mx.y - mn.y < 1.0 or mx.y < 0.7 or mn.y > 2.4:
		return
	var i0 := int(floor((mn.x - origin.x) / RES))
	var i1 := int(floor((mx.x - origin.x) / RES - 0.0001))
	var j0 := int(floor((mn.z - origin.y) / RES))
	var j1 := int(floor((mx.z - origin.y) / RES - 0.0001))
	var reg := astar.region
	i0 = maxi(i0, reg.position.x); j0 = maxi(j0, reg.position.y)
	i1 = mini(i1, reg.end.x - 1); j1 = mini(j1, reg.end.y - 1)
	if i1 < i0 or j1 < j0:
		return
	var bx := xf.basis.x.normalized()
	var aligned := absf(bx.dot(Vector3.RIGHT)) > 0.999 or absf(bx.dot(Vector3.BACK)) > 0.999
	if aligned:
		astar.fill_solid_region(Rect2i(i0, j0, i1 - i0 + 1, j1 - j0 + 1), true)
		return
	# boite tournee (cloison en biais) : test cellule par cellule dans le repere local
	var inv := xf.affine_inverse()
	var pad := RES * 0.5
	for i in range(i0, i1 + 1):
		for j in range(j0, j1 + 1):
			var w := Vector3(origin.x + (i + 0.5) * RES, (mn.y + mx.y) * 0.5, origin.y + (j + 0.5) * RES)
			var l := inv * w
			if absf(l.x) <= hs.x + pad and absf(l.z) <= hs.z + pad:
				astar.set_point_solid(Vector2i(i, j), true)

func to_cell(p: Vector2) -> Vector2i:
	return Vector2i(int(floor((p.x - origin.x) / RES)), int(floor((p.y - origin.y) / RES)))

func cell_center(c: Vector2i) -> Vector2:
	return origin + Vector2((c.x + 0.5) * RES, (c.y + 0.5) * RES)

func is_free(p: Vector2) -> bool:
	if not ready:
		return true
	var c := to_cell(p)
	return astar.is_in_boundsv(c) and not astar.is_point_solid(c)

func nearest_free(p: Vector2, max_r: int = 10) -> Vector2:
	if not ready:
		return p
	var c := to_cell(p)
	if astar.is_in_boundsv(c) and not astar.is_point_solid(c):
		return p
	for r in range(1, max_r + 1):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var k := c + Vector2i(dx, dy)
				if astar.is_in_boundsv(k) and not astar.is_point_solid(k):
					return cell_center(k)
	return p

# ligne droite praticable (corps de ~0,5 m : on sonde l'axe et deux bords)
func line_free(a: Vector2, b: Vector2) -> bool:
	if not ready:
		return true
	var d := b - a
	var L := d.length()
	if L < 0.01:
		return is_free(a)
	var dir := d / L
	var side := Vector2(-dir.y, dir.x) * 0.22
	var steps := int(ceil(L / (RES * 0.5)))
	for s in range(steps + 1):
		var p := a + dir * (L * float(s) / float(steps))
		for o in [Vector2.ZERO, side, -side]:
			var c := to_cell(p + o)
			if not astar.is_in_boundsv(c) or astar.is_point_solid(c):
				return false
	return true

# prochain point de passage vers "to" : A* puis on vise le point le plus lointain
# du chemin encore en ligne de vue (lissage "string pulling").
func next_waypoint(from: Vector2, to: Vector2) -> Vector2:
	if not ready:
		return to
	var a := to_cell(nearest_free(from, 4))
	var b := to_cell(nearest_free(to, 6))
	if not astar.is_in_boundsv(a) or not astar.is_in_boundsv(b):
		return to
	if line_free(from, to):
		return to
	var path := astar.get_point_path(a, b, true)
	if path.size() < 2:
		return from
	var lim := mini(path.size() - 1, 40)
	for k in range(lim, 0, -1):
		if line_free(from, path[k]):
			return path[k]
	return path[1]
