"""Carrière à ciel ouvert : parois de grès, éperon rocheux percé d'une grotte, concasseur, cuves et campement."""
W, D = 40.0, 30.0
SUN = Vector((-0.50, -0.46, 0.73)).normalized(); SUNLIGHT = (7.5, (1, .88, .70))
SAND = tiled("asphalt_sand", "dry_ground_rocks", 3.6)
ROAD = tiled("gravel", "gravel_road", 4.0)
ROCK = tiled("rock", "sandstone_cracks", 5.0, (.74, .70, .66))
FLOOR = tiled("floor", "concrete_floor_worn_001", 4.0)
CONCRETE = tiled("concrete", "concrete_layers_02", 3.0)
SHEET = tiled("sheet", "corrugated_iron_03", 2.4)
RUST = tiled("rust", "worn_corrugated_iron", 2.4)
STEEL = tiled("steel", "metal_plate_02", 2.2)
GREEN = tiled("green", "green_metal_rust", 2.4)
WOOD = tiled("planks", "brown_planks_03", 2.0)
PLATE = tiled("plate", "metal_plate", 1.2)
containers()

# ───────────── Sol : plan pour les pas, modelé hors de l'aire de jeu ─────────────
box((-W - 4, -D - 4, -1), (W + 4, D + 4, 0), SAND, .62, False, skip="x-x+y-y+z-")
box((-34, -24.5, -.1), (30, -19, .015), ROAD, .7, False, skip="z-x-x+y-y+"); box((-2, -19, -.1), (3.6, 26, .015), ROAD, .7, False, skip="z-x-x+y-y+")

# ───────────── Parois : gradins déformés tout autour ─────────────
def cliff(pts, h, terr, seed):
    """Ruban vertical suivant `pts`, en gradins ; l'intérieur de la carrière est à gauche."""
    bm = bmesh.new(); uv = bm.loops.layers.uv.new("UVMap"); P = [Vector((*p, 0)) for p in pts]; run = [0]
    for a, b in zip(P, P[1:]): run.append(run[-1] + (b - a).length)
    n = round(run[-1] / .95); prof = []; z = 0; off = 0
    for k in range(terr):
        for j in range(5): prof.append((off + j * .1, z + h / terr * j / 4))
        z += h / terr; off += 1.9 + k * .6
    prof.append((off + 9, z + 1.5)); cols = []
    for i in range(n + 1):
        s = run[-1] * i / n; k = max(q for q in range(len(P) - 1) if run[q] <= s + 1e-6); d = (P[k + 1] - P[k]).normalized(); q = P[k] + d * (s - run[k]); out = Vector((d.y, -d.x, 0)); col = []
        lump = noise.noise(Vector((s * .09, seed, 0))) * 1.5
        for o, z in prof:
            p = q + out * (o + (lump if z > 1 else 0)); r = Vector((p.x * .22, p.y * .22, z * .3 + seed)); amp = min(1, .25 + z * .4)
            p += out * (noise.noise(r) * 1.3 + noise.noise(r * 2.7) * .55 + noise.noise(r * 6) * .22) * amp; p.z = z + (noise.noise(r * 1.3 + Vector((7, 7, 7))) * .7 if z > 0 else -.15)
            col.append(bm.verts.new(p))
        cols.append(col)
    for i in range(n):
        for j in range(len(prof) - 1):
            f = bm.faces.new((cols[i][j], cols[i][j + 1], cols[i + 1][j + 1], cols[i + 1][j])); f.smooth = True
            for lp, (a, b) in zip(f.loops, ((i, j), (i, j + 1), (i + 1, j + 1), (i + 1, j))): lp[uv].uv = (a * .95 / 5, sum(math.dist(prof[q], prof[q + 1]) for q in range(b)) / 5)
    if pts[0] == pts[-1]:  # Boucle : les deux bouts n'ont pas la même normale, on coud le coin qui bâille.
        for j in range(len(prof) - 1):
            quad = (cols[n][j], cols[n][j + 1], cols[0][j + 1], cols[0][j]); f = bm.faces.new(quad); f.smooth = True; v0, v1 = (sum(math.dist(prof[q], prof[q + 1]) for q in range(b)) / 5 for b in (j, j + 1)); u0 = n * .95 / 5
            for lp, q in zip(f.loops, ((u0, v0), (u0, v1), (u0 + (quad[1].co - quad[2].co).length / 5, v1), (u0 + (quad[0].co - quad[3].co).length / 5, v0))): lp[uv].uv = q
    me = bpy.data.meshes.new("cliff"); bm.normal_update(); bm.to_mesh(me); bm.free(); obj("cliff", me, ROCK)
cliff([(W, -D + 3), (W + .5, D - 3), (W - 3, D), (-W + 3, D), (-W, D - 3), (-W, -D + 3), (-W + 3, -D), (W - 3, -D), (W, -D + 3)], 13, 3, 3.7)
for lo, hi in (((W - .6, -D, 0), (W + 3, D, 14)), ((-W - 3, -D, 0), (-W + .6, D, 14)), ((-W, D - .6, 0), (W, D + 3, 14)), ((-W, -D - 3, 0), (W, -D + .6, 14))): solid(lo, hi)
for sx in (-1, 1):
    for sy in (-1, 1): solid((-3.4, -3.4, 0), (3.4, 3.4, 14), (sx * (W - .4), sy * (D - .4), 0), math.radians(45))

def rock(lo, hi, seed, amp=.75, step=.75, skip="z-", col=True):
    """Bloc de roche : boîte arrondie puis déformée. La collision reste la boîte."""
    lo, hi = Vector(lo), Vector(hi); o = box(lo, hi, ROCK, step, False, skip=skip); c = (lo + hi) / 2; h = (hi - lo) / 2; bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=.01); bm.to_mesh(o.data); bm.free()
    for v in o.data.vertices:  # coins rabotés
        q = [abs(v.co[i] - c[i]) / h[i] for i in range(3)]; e = sorted(q)
        k = max(0, e[1] - .72) * .9
        if v.co.z > lo.z + .4:
            for i in range(3): v.co[i] -= (v.co[i] - c[i]) / h[i] * k * min(h[i], 2.2) * (q[i] > .7)
    noisy(o, amp, .33, seed, (lambda p: False))
    if col: solid(lo, hi)
# Éperon central et sa grotte (passage est-ouest, puis un coude vers le sud)
rock((-24, 9, -.3), (-7, 15, 6.5), 1); rock((-24, 2, -.3), (-17, 5.6, 6), 2); rock((-13.4, 2, -.3), (-7, 5.6, 5.8), 3)
rock((-24.6, 1.6, 3.1), (-6.4, 15.6, 7.6), 4, .8, .8, "")
glow += [(-21, 7.3, 2.6, 45, (1, .62, .3)), (-12, 7.3, 2.6, 45, (1, .62, .3)), (-15.2, 3.4, 2.6, 30, (1, .62, .3))]
for x, y in ((-21, 7.3), (-12, 7.3)): prop("caged_hanging_light", x, y, 0, None, 900, 2.35, .8, False)
for y0, y1, x in ((5.75, 8.85, -23.2), (5.75, 8.85, -17.8), (5.75, 8.85, -10), (5.75, 8.85, -7.4)):  # étais de mine
    for y in (y0, y1): box((x - .11, y - .11, 0), (x + .11, y + .11, 2.75), WOOD, .8); 
    box((x - .13, y0 - .3, 2.75), (x + .13, y1 + .3, 3.0), WOOD, .8, False)
rock((8, 8, -.3), (13.6, 13, 4.6), 5); rock((14, -6, -.3), (19, -2.4, 3.4), 6); rock((-32, -9.5, -.3), (-26.5, -4.5, 3.8), 7); rock((-9, -15, -.3), (-4.4, -11.6, 2.6), 8); rock((30, 13, -.3), (35.6, 18.6, 5), 9); rock((-36, 17, -.3), (-31, 22, 4), 10)

# Passerelle métallique au-dessus de la piste
for x in (-3.2, 4.8):
    for y in (-14.6, -11.6): box((x - .14, y - .14, 0), (x + .14, y + .14, 5.2), STEEL, .8)
    box((x - .06, -14.6, 2.4), (x + .06, -11.6, 2.5), STEEL, 1, False)
box((-9, -14.8, 5.2), (13, -11.4, 5.34), PLATE, .8, False); solid((-9, -14.8, 5.2), (13, -11.4, 5.34))
for y in (-14.8, -11.4):
    box((-9, y - .03, 6.25), (13, y + .03, 6.31), STEEL, 1, False); box((-9, y - .03, 5.75), (13, y + .03, 5.79), STEEL, 1, False)
    for i in range(12): box((-9 + i * 2 - .03, y - .03, 5.3), (-9 + i * 2 + .03, y + .03, 6.3), STEEL, 1, False)
box((12.4, -15, 0), (13.2, -11.2, 5.2), CONCRETE, .8); 

# ───────────── Concasseur ─────────────
box((14.4, 4.6, 0), (22.6, 12.6, .5), CONCRETE, .7)
for x in (15, 22):
    for y in (5.2, 12): box((x - .2, y - .2, .5), (x + .2, y + .2, 6.8), STEEL, .8)
    box((x - .1, 5.2, 3.3), (x + .1, 12, 3.6), STEEL, .8, False)
box((14.8, 5, 6.8), (22.2, 12.2, 7), PLATE, .8, False); box((15.6, 6, 3.4), (21.4, 11.2, 6.8), GREEN, .7); box((16.8, 7, .5), (20.2, 10.2, 3.4), GREEN, .7)
for i in range(9): box((15.55 + i * .7, 5.94, 3.4), (15.65 + i * .7, 6.0, 6.8), STEEL, 1.2, False)
conv = box((-.8, 0, -.12), (.8, 15, .12), RUST, .8, False, (18.4, 11.4, 6.2)); conv.matrix_world = Matrix.Translation((18.4, 11.4, 6.4)) @ Matrix.Rotation(math.radians(-19), 4, "X")
for y, z in ((15.4, 4.4), (20.2, 2.7)):
    for x in (17.7, 19.1): box((x - .08, y - .08, 0), (x + .08, y + .08, z), STEEL, .8)
def heap(x, y, r, h, seed):
    bm = bmesh.new(); uv = bm.loops.layers.uv.new("UVMap"); rows = []
    for k in range(9): rows.append([bm.verts.new((x + math.cos(a * math.pi / 14) * r * (1 - k / 8.6), y + math.sin(a * math.pi / 14) * r * (1 - k / 8.6), h * (k / 8) ** .9 - .05)) for a in range(28)])
    for k in range(8):
        for a in range(28):
            f = bm.faces.new((rows[k][a], rows[k][(a + 1) % 28], rows[k + 1][(a + 1) % 28], rows[k + 1][a]))
            for lp in f.loops: lp[uv].uv = (lp.vert.co.x / 3.6, lp.vert.co.y / 3.6)
    me = bpy.data.meshes.new("heap"); bm.to_mesh(me); bm.free(); o = obj("heap", me, SAND); noisy(o, .3, .8, seed, lambda p: p.z < 0)
    for q, z in ((.8, .33), (.55, .6), (.3, .9)): solid((-r * q * .85, -r * q * .85, 0), (r * q * .85, r * q * .85, h * z), (x, y, 0))
heap(18.4, 25.2, 3.6, 2.4, 1); heap(27.6, 6.5, 3.2, 2.2, 2); heap(-6, -27, 3, 1.6, 3)

# ───────────── Cuves ─────────────
for x, y in ((25, -11), (25, -17.4), (32, -14.2)):
    tube(x, y, 2.35, 5.4, GREEN if y != -17.4 else STEEL, 2.35, 28); tube(x, y, 2.6, .35, CONCRETE, None, 28)
    for r in (0, 45): solid((-2.18, -.95, 0), (2.18, .95, 5.4), (x, y, 0), math.radians(r)); solid((-.95, -2.18, 0), (.95, 2.18, 5.4), (x, y, 0), math.radians(r))
for y in (-14.4, -14.0): box((20, y - .07, .5), (33, y + .07, .64), RUST, .8, False)
for x in (22, 28.6): box((x - .1, -14.6, 0), (x + .1, -13.8, .5), STEEL, 1, False)
solid((20, -14.5, 0), (29.8, -13.9, .66))
prop("propane_tank", 34.8, -21.6, 90, None, 1600, 0, 1)

# ───────────── Campement ─────────────
def office(x, y, rot, col):
    container(x, y, rot, col, 0, True)
office(-29, -15.2, 90, "sand"); container(-24.4, -13.6, 0, "green"); container(-34.6, -1.2, 90, "blue"); container(33.4, 3.2, 90, "red"); container(33.6, 3.0, 87, "sand", 2.6); container(10.6, -21.8, 8, "blue"); container(-20.6, 21.6, 0, "red", 0, True); container(7.4, 18.6, 96, "green")
prop("wooden_picnic_table", -21.4, -18.2, 12, None, 1500); prop("portable_generator", -17.6, -14, 40, None, 3500); prop("wooden_picnic_table", -24, -23.4, 88, None, 1500)
glow += [(-29, -15.4, 2.3, 28, (1, .8, .55)), (-20.8, 21.6, 2.3, 28, (1, .8, .55))]
for x, y in ((-18, -20.6),):
    for a in range(9): prop("namaqualand_boulder_05", x + math.cos(a * .7) * .8, y + math.sin(a * .7) * .8, a * 50, None, 90, 0, .3, False)
    glow.append((x, y, .6, 45, (1, .45, .14)))
# ───────────── Hangar de tôle ─────────────
house(-37, 5, -28, 14, {"E": [(1.2, 1.4, 0, 2.4), (4.4, 3.4, 0, 2.7)], "S": [(3.4, 1.5, 0, 2.4)], "N": [(2, 1.6, 1, 2.2)]}, RUST, SHEET, FLOOR, SHEET, STEEL, 3.2, .14)
box((-37.4, 4.6, 3.3), (-27.4, 14.4, 3.42), RUST, 1, False)
shelf(-36.4, 11, 90); prop("worn_metal_rack", -33, 13.4, 0, None, 1500, .03, 1.1); prop("tool_cart", -30, 12.8, 20, None, 2000, .03); prop("metal_tool_chest", -35.8, 6.4, 0, None, 1700, .03, 1.2)
glow += [(-32.6, 9.4, 2.8, 70, (1, .85, .6))]; prop("caged_hanging_light", -32.6, 9.4, 0, None, 900, 2.5, .7, False)

# ───────────── Rochers, végétation, abris ─────────────
g = random.Random(8)
for x, y, s in ((-14, -5, 1.3), (6.6, 2.4, 1.5), (-6.4, 19.8, 1.3), (24, -4, 1.4), (29.6, -26.4, 1.6), (-12.6, 25, 1.7), (12, 25.4, 1.2), (35, -7, 1.7), (-33, 26, 1.6), (4.6, -5.8, 1.2), (24.4, 18.4, 1.5), (-20, -2.4, 1.1), (-36, -22, 1.5), (17, -27, 1.2)): prop("namaqualand_boulder_02", x, y, g.random() * 360, None, 900, -.1, s)
for _ in range(60):
    x, y = g.uniform(-37, 37), g.uniform(-27, 27)
    if min(abs(x - .8) / 4, abs(y + 21.7) / 3.4) < 1: continue
    prop("namaqualand_boulders_01", x, y, g.random() * 360, [f"namaqualand_rocks_01_{g.choice('ab')}"], 120, -.03, g.uniform(.5, 1.3), False)
for x, y in ((-37, -11), (36.6, 9), (10, 28), (-26, 27.4), (37, -25.4), (22.4, -27.4), (-8.6, 27.6)): prop("quiver_tree_01", x, y, x * 13, None, 5000, -.05, 1.25, False); solid((-.25, -.25, 0), (.25, .25, 2.4), (x, y, 0))
for _ in range(90):
    x, y = g.choice(((g.uniform(-38, 38), g.choice((-28.6, 28.6)) + g.uniform(-.7, .7)), (g.choice((-38.6, 38.6)) + g.uniform(-.6, .6), g.uniform(-26, 26)), (g.uniform(-25, -6), g.choice((1.2, 15.8)))))
    prop("weed_plant_02", x, y, g.random() * 360, ["weed_plant_02_" + g.choice("abc") + "*"], 260, 0, g.uniform(1.4, 3.0), False)
for x, y, r in ((-11, -20.2, 60), (-13, -18.4, 20), (6.4, -17, 95), (2.2, -4.6, 0), (22.6, 1.2, 15), (20.4, -22.6, 80), (28.4, -5.6, 90), (-2.6, 11.4, 90), (5.4, 13.6, 88), (-27, -20.8, 85), (12.6, 1, 60), (-25.6, 18.4, 0)): prop("concrete_road_barrier" if (x * 7 + y) % 3 < 1.6 else "concrete_road_barrier_02", x, y, r, None, 1000)
bags = [(-5.4, -4.4, 90), (9.6, 4.6, 20), (-14, 18.4, 0), (18.6, -10.4, 90), (-27.6, 1, 0), (4.6, 22.4, 60), (28.6, 21.4, 120)]
for x, y, r in bags:
    for k in range(3):
        for i in range(5 - (k == 2)):
            a = math.radians(r); d = (i - 2 + (k % 2) * .5) * .62
            prop("cement_bag", x + math.cos(a) * d, y + math.sin(a) * d, r + 90 + random.uniform(-7, 7), None, 200, .2 * k, 1.12, False)
    solid((-1.6, -.36, 0), (1.6, .36, .6), (x, y, 0), math.radians(r))
for x, y, r in ((-20, -12, 10), (24, 9.4, 40), (-30, -7 + 14, 0), (13, -8, 5), (-3.6, -17.2, 30), (30.6, -9.4, 70), (0, 17, 45), (-16.4, 24.4, 0)): prop("wooden_crate_02", x, y, r, None, 700); prop("wooden_crate_02", x, y + .06, r + 16, None, 700, .51)
prop("covered_car", 14.6, -17.6, 12, None, 3000); prop("covered_car", 27.4, 24.6, 100, None, 3000)
for x, y, r in ((-24.2, -8.4, 200), (12.2, -3.2, 60), (23.6, 14.6, 130), (-10.6, 1, 0)): prop("flood_lights", x, y, r, ["flood_lights_standing_double_b_*"], 3600, 0, 1.25, False); solid((-.3, -.3, 0), (.3, .3, 1.8), (x, y, 0)); lamps.append((x, y, r))
for p in [(21.6, -8.6), (28.8, -18.2), (28.4, -10.2), (-22, -20.4), (12.8, 6), (23.6, 4.8), (-5.4, 7.2), (-26.8, 10.8), (6, -10.4), (-32, -20), (15.4, 18.4), (34.4, -3)]: redbarrel(*p)
for p in ((21, -9.2), (24.2, 12.8), (-15, -12.4)): barrel(*p, "barrel_03")

# ───────────── Repères ─────────────
spot("start", -2, -2, 0); spot("road", -34, -21.8, -90); spot("bridge", .8, -9.2, 0, use=(3.8, -13.2, -90)); spot("tanks", 28.4, -14.2 + 5.6, 180, use=(28.4, -11.4, 180), cache=(36.2, -17.6, -90))
spot("crusher", 24.6, 8.6 - 6, 90, use=(18.5, 3.7, 0), cache=(20.4, 13.6, 180)); spot("camp", -21.4, -16.2, 0, use=(-18.6, -13, -90), cache=(-29, -17.4, 180)); spot("cave", -19.4, 7.3, -90, cache=(-15.2, 2.6, 180), hostage=(-20.6, 8.4, 180))
spot("ridge", -10, 20.6, 90, cache=(-22.8, 21.6, 90)); spot("shed", -30.4, 9.4, 90, cache=(-36, 13, 90), hostage=(-34.4, 8.6, -90))
spot("ammo1", -16.2, -16.4, 0); spot("ammo2", 22.6, -6.6, 0); spot("ammo3", -26.8, 16, 0); spot("ammo4", 12, 15.4, 0); spots["boss1"] = (6, 5.6, 0)
VIEWS = [((-34, -21.8, 1.7), (0, -10, 3)), ((1, -8, 1.7), (18, 10, 3)), ((-5, 7.4, 1.7), (-22, 7.2, 1.7)), ((20, -5, 1.7), (30, -20, 2.6)), ((-29, 8, 1.7), (-36, 11, 1.4)), ((30, 24, 9), (-10, -4, 0)), ((0, 0, 95), (0, .1, 0))]
