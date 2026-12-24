"""Bourgade abandonnée : place, marché, café, appartement, garage, école et terrain de sport."""
W, D = 34.0, 28.0
SUN = Vector((0.55, -0.66, 0.52)).normalized(); SUNLIGHT = (6.5, (1, .80, .58))
STREET = tiled("asphalt_street", "asphalt_02", 3.4)
PAVE = tiled("paving", "concrete_pavement", 2.4)
COBBLE = tiled("cobble", "cobblestone_pavement", 3.0)
CONCRETE = tiled("concrete", "concrete_wall_008", 3.0)
PLASTER = tiled("plaster", "damaged_plaster", 3.2)
GREY = tiled("grey_plaster", "grey_plaster_02", 3.4)
BLUE = tiled("blue_plaster", "blue_plaster_weathered", 3.0)
TILES = tiled("tiles", "floor_tiles_06", 2.0)
WOOD = tiled("planks", "brown_planks_03", 2.0)
OAK = tiled("darkwood", "dark_wood", 1.6)
FLOOR = tiled("floor", "concrete_floor_worn_001", 4.0)
SHUT = tiled("shutter", "painted_metal_shutter", 1.6)
STEEL = tiled("steel", "metal_plate_02", 2.2)
SHEET = tiled("sheet", "worn_corrugated_iron", 2.4)
TERRA = tiled("terracotta", "dirty_tiles", 2.2)
family("modular_urban_apartments_facade")
def floor_z(x, y): return .12 if curb(x, y) else 0.0
def curb(x, y): return any(a <= x <= c and b <= y <= d for a, b, c, d in WALKS)

# ───────────── Sols ─────────────
box((-W - 1, -D - 1, -1), (W + 1, D + 1, 0), STREET, .5, False, skip="x-x+y-y+z-")
WALKS = [(-28, 8, -12.4, 22), (4, 7.4, 22, 22), (-29, -23, -9.6, -7.2), (10, -22, 28, -7.4), (-W, 25.4, W, D), (-W, -D, W, -25.6), (-W, -25.6, -31.6, -7), (-W, 7, -31.6, 25.4), (31.6, -25.6, W, -7), (31.6, 7, W, 25.4)]
for a, b, c, d in WALKS:
    box((a, b, -.2), (c, d, .12), PAVE, .55, False, skip="z-")
    solid((a, b, -.2), (c, d, .12))
bm = bmesh.new(); uv = bm.loops.layers.uv.new("UVMap")  # place ronde pavée
C = (-2.6, .6); R = 8.4; ring = [[bm.verts.new((C[0] + math.cos(a * math.pi / 24) * R * k / 14, C[1] + math.sin(a * math.pi / 24) * R * k / 14, .03)) for a in range(48)] for k in range(15)]
for k in range(14):
    for a in range(48):
        q = [ring[k][a], ring[k + 1][a], ring[k + 1][(a + 1) % 48], ring[k][(a + 1) % 48]]; f = bm.faces.new(q[1:] if k == 0 else q) if k else bm.faces.new((q[0], q[1], q[2]))
        for lp in f.loops: lp[uv].uv = (lp.vert.co.x / 3, lp.vert.co.y / 3)
me = bpy.data.meshes.new("plaza"); bm.to_mesh(me); bm.free(); obj("plaza", me, COBBLE)

# ───────────── Ceinture d'immeubles ─────────────
OCRE, ROSE, CREME, GRIS = (.86, .60, .30), (.80, .46, .34), (.95, .84, .62), (.52, .62, .66)
row((-W, D), (-7, D), 4, 1, tint=OCRE); row((-7, D), (8, D), 3, 2, tint=GRIS); row((8, D), (W, D), 4, 3, tint=ROSE)
row((W, -D), (14, -D), 3, 4, tint=CREME); row((14, -D), (-10, -D), 4, 5, tint=OCRE); row((-10, -D), (-W, -D), 3, 6, tint=ROSE)
row((-W, -D), (-W, -7), 3, 7, tint=GRIS); row((-W, 7), (-W, D), 3, 8, tint=CREME)
row((W, D), (W, 7), 3, 9, tint=OCRE); row((W, -7), (W, -D), 4, 10, tint=GRIS)
for lo, hi in (((-W - 1, D, 0), (W + 1, D + 3, 14)), ((-W - 1, -D - 3, 0), (W + 1, -D, 14))): box(lo, hi, CONCRETE, 7, False, skip="z-y-" if lo[1] > 0 else "z-y+"); solid(lo, hi)
for s in (-1, 1):
    for y0, y1 in ((-D, -7), (7, D)): solid((min(s * W, s * (W + 3)), y0, 0), (max(s * W, s * (W + 3)), y1, 14)); box((min(s * (W + .4), s * (W + 5)), y0, 0), (max(s * (W + .4), s * (W + 5)), y1, 8.8), CONCRETE, 7, False, skip="z-")
    solid((s * W - .2, -7, 0), (s * W + .2, 7, 9))
    box((min(s * W, s * (W + 26)), -7.4, -.2), (max(s * W, s * (W + 26)), 7.4, -.02), STREET, 3, False, skip="z-")
    for i in range(5): prop("concrete_road_barrier", s * W, -5.4 + i * 2.7, 90, None, 700)
    row((s * W, 7.4), (s * (W + 24), 7.4), 3, 11 + s, tint=ROSE) if s > 0 else row((-W - 24, 7.4), (-W, 7.4), 3, 11, tint=OCRE)
    row((W + 24, -7.4), (W, -7.4), 3, 14, tint=CREME) if s > 0 else row((-W, -7.4), (-W - 24, -7.4), 3, 15, tint=GRIS)
    box((min(s * (W + 24), s * (W + 26)), -9, 0), (max(s * (W + 24), s * (W + 26)), 9, 9), CONCRETE, 4, False)

def upper(x0, y0, x1, y1, floors, seed, tint):
    P = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    for i in range(4): row(P[i], P[(i + 1) % 4], floors, seed + i, tint=tint, z0=1)
    box((x0 + .2, y0 + .2, floors * 3 - .4), (x1 - .2, y1 - .2, floors * 3 - .1), CONCRETE, 1.5, False, skip="z-")
WIN = lambda s, w=1.7: (s, w, 1.0, 2.35)
DOOR = lambda s, w=1.5: (s, w, 0, 2.4)

# ───────────── Café ─────────────
house(-26, 10, -14, 19, {"S": [(1.2, 2.6, .7, 2.4), DOOR(5.2, 1.7), (8, 2.8, .7, 2.4)], "E": [DOOR(5.6, 1.5), WIN(1.5)], "O": [WIN(3), DOOR(6.4, 1.4)]}, PLASTER, GREY, TILES, GREY, OAK)
upper(-26, 10, -14, 19, 3, 21, CREME)
box((-25.2, 15.6, .03), (-18.6, 16.3, 1.12), OAK, .6); box((-25.3, 15.5, 1.12), (-18.5, 16.4, 1.18), WOOD, .6, False)
box((-25.6, 18.4, .03), (-18, 18.85, 2.3), WOOD, .7)
for i in range(5): box((-25.4 + i * 1.5, 18.2, .5 + (i % 2) * .0), (-24.2 + i * 1.5, 18.4, .54), OAK, .6, False)
for x, y in ((-23.4, 12.2), (-19.6, 13.4), (-16.2, 12.0), (-16.4, 16.2)):
    prop("round_wooden_table_01", x, y, 0, None, 900, .03, .85)
    for a in (20, 140, 260): prop("plastic_monobloc_chair_01" if a != 140 else "GreenChair_01", x + math.cos(a / 57.3) * .95, y + math.sin(a / 57.3) * .95, a - 90, None, 700, .03, 1, False)
prop("vintage_radio_transceiver", -20, 15.95, 175, None, 2200, 1.18, 1, False); prop("television_02", -24.4, 15.95, 200, None, 900, 1.18, 1, False)
glow += [(-22.6, 14, 2.6, 60, (1, .75, .45)), (-17, 14, 2.6, 60, (1, .75, .45))]
for x in (-22.6, -17): prop("caged_hanging_light", x, 14, 0, None, 900, 2.1, .7, False)

# ───────────── Appartement (deux pièces et couloir) ─────────────
house(6, 9, 20, 20, {"S": [WIN(1.6), DOOR(6.2, 1.5), WIN(10)], "E": [WIN(2), WIN(6.5)], "N": [DOOR(3, 1.4), WIN(8)], "O": [WIN(1.6), DOOR(5.4, 1.4)]}, GREY, BLUE, WOOD, GREY, OAK)
upper(6, 9, 20, 20, 4, 31, ROSE)
wall((12.6, 9.1), (12.6, 14.4), 2.9, [DOOR(2.2, 1.4)], BLUE, BLUE, .18, trim=OAK); wall((12.6, 14.4), (19.9, 14.4), 2.9, [DOOR(3.4, 1.5)], BLUE, GREY, .18, trim=OAK)
prop("sofa_02", 16.5, 13.6, 180, None, 1100, .03); prop("WoodenTable_01", 16.4, 11.6, 0, None, 700, .03, .9); prop("Television_01", 18.9, 10.2, -140, None, 1500, .03, 1); prop("wooden_bookshelf_worn", 19.45, 12.4, -90, None, 1600, .03)
prop("old_bed_frame", 18.6, 18.4, 0, None, 2600, .03); prop("painted_wooden_cabinet", 13.6, 19.3, 0, None, 1500, .03); prop("drawer_cabinet", 16, 19.4, 0, None, 2200, .03, .9)
prop("electric_stove", 7, 17.6, 90, None, 1500, .03); prop("round_wooden_table_01", 9, 17, 0, None, 900, .03, .9); prop("GreenChair_01", 10, 17.4, 80, None, 900, .03)
for x, y in ((7.2, 10), (7.6, 10.5), (12, 19.4)): prop("cardboard_box_01", x, y, x * 50, None, 500, .03, 1.2)
glow += [(16.4, 12, 2.6, 55, (1, .72, .42)), (9, 12.5, 2.6, 45, (1, .8, .55)), (16.4, 17.2, 2.6, 45, (1, .72, .42))]

# ───────────── Garage ─────────────
house(13, -20, 27, -9.6, {"N": [DOOR(1.2, 1.2), (4, 4.2, 0, 2.7), (9.4, 3.6, 0, 2.7)], "O": [DOOR(3, 1.4), WIN(6.4)], "E": [WIN(3.4)], "S": [WIN(3), DOOR(9, 1.4)]}, PLASTER, CONCRETE, FLOOR, CONCRETE, STEEL)
upper(13, -20, 27, -9.6, 2, 41, GRIS)
box((19, -9.8, 2.45), (23.3, -9.4, 2.95), SHUT, .8, False); box((14, -9.8, 2.45), (17.7, -9.4, 2.95), SHUT, .8, False)
prop("covered_car", 21, -14.4, 88, None, 3000, .03)
prop("metal_tool_chest", 25.9, -17.8, -90, None, 2000, .83); box((25.4, -19.4, .03), (26.6, -15, .82), STEEL, .7)
prop("tool_cart", 24.6, -13, 30, None, 2200, .03); prop("worn_metal_rack", 17, -19.4, 0, None, 1500, .03, 1.1); shelf(14, -16, 90); prop("old_military_compressor", 23.6, -18.9, 0, None, 3000, .03)
for i in range(4): prop("old_tyre", 15.2, -11.4, i * 40, None, 600, .03 + i * .2, 1.1, i == 0, (math.pi / 2, 0, 0))
glow += [(17, -14.6, 2.6, 70, (.85, .93, 1)), (23.6, -15, 2.6, 70, (.85, .93, 1))]
terminal(15.6, -18.2, 0, .03) if False else None

# ───────────── École ─────────────
house(-28, -21.6, -11, -9, {"N": [WIN(2), WIN(5), DOOR(8.4, 1.8), WIN(13, 2.2)], "E": [DOOR(3.2, 1.6), WIN(8)], "S": [WIN(2, 2.4), WIN(6, 2.4), WIN(12, 2.4)], "O": [DOOR(2, 1.4), WIN(6, 2.4)]}, GREY, GREY, TERRA, GREY, OAK)
upper(-28, -21.6, -11, -9, 2, 51, OCRE)
wall((-27.9, -13), (-11.1, -13), 2.9, [DOOR(2.4, 1.4), DOOR(12.8, 1.4)], GREY, BLUE, .18, trim=OAK); wall((-19, -13), (-19, -21.5), 2.9, [DOOR(5.2, 1.4)], BLUE, BLUE, .18, trim=OAK)
for i in range(3):
    for k in range(2):
        x, y = -26 + i * 2.2, -15.4 - k * 2.4; box((x - .55, y - .28, .70), (x + .55, y + .28, .75), WOOD, 1); [box((x + a * .5 - .025, y + b * .22 - .025, .03), (x + a * .5 + .025, y + b * .22 + .025, .7), STEEL, 1, False) for a in (-1, 1) for b in (-1, 1)]; prop("SchoolChair_01", x, y - .62, 180, None, 800, .03, .9, False)
box((-27.5, -13.16, .95), (-22.8, -13.1, 2.2), OAK, .8, False)
for i in range(3): prop("wooden_bookshelf_worn", -17.6 + i * 1.5, -21.1, 180, None, 1400, .03)
prop("WoodenTable_01", -15, -17, 20, None, 700, .03, 1)
glow += [(-24, -16.8, 2.6, 60, (.9, .95, 1)), (-15, -17, 2.6, 60, (.9, .95, 1)), (-15.6, -11, 2.6, 40, (1, .85, .6))]

# ───────────── Terrain de sport grillagé ─────────────
box((-8, -23, -.1), (6, -9.4, .02), tiled("court", "blue_metal_plate", 5.0) if False else FLOOR, .6, False, skip="z-")
for i in range(7):
    if i != 3: prop("modular_chainlink_fence", -7 + i * 2, -9.3, 0, ["modular_chainlink_fence_double"], 900, .02, 1, False); solid((-8 + i * 2, -9.4, 0), (-6 + i * 2, -9.2, 2.1))
for i in range(7):
    if i != 2: prop("modular_chainlink_fence", 6.1, -22 + i * 2, 90, ["modular_chainlink_fence_double"], 900, .02, 1, False); solid((6, -23 + i * 2, 0), (6.2, -21 + i * 2, 2.1))
for y in (-22.2, -10.4):
    s = 1 if y < -16 else -1
    box((-1.08, y - .08, 0), (-.92, y + .08, 3.3), STEEL, .8, False); solid((-1.15, y - .15, 0), (-.85, y + .15, 3)); box((-1.9, y + s * .5 - .03, 2.7), (-.1, y + s * .5 + .03, 3.8), CONCRETE, .6, False); box((-1.04, y, 3.1), (-.96, y + s * .5, 3.2), STEEL, 1, False)
for x, y, r in ((-6.8, -14, 90), (4.8, -18.6, 90)): prop("wooden_picnic_table", x, y, r, None, 1400, 0, .9)

# ───────────── Place et marché ─────────────
tube(C[0], C[1], 1.9, .55, CONCRETE, 1.75, 28); tube(C[0], C[1], .8, 1.9, CONCRETE, .55, 20); tube(C[0], C[1], .28, 4.6, STEEL, .1, 12); solid((-1.6, -1.6, 0), (1.6, 1.6, .6), (*C, 0)); solid((-.7, -.7, 0), (.7, .7, 4), (*C, 0))
CLOTH = {k: tiled("awning_" + k, "denim_fabric_04", 1.6, c) for k, c in (("r", (.8, .16, .10)), ("g", (.16, .42, .22)), ("b", (.86, .74, .5)))}
for x, y, k in ((-25, 2.4, "r"), (-20.6, 2.6, "b"), (-16.2, 2.2, "g"), (-24.6, -2.8, "g"), (-20, -3, "r"), (-15.6, -2.8, "b")):
    box((x - 1.5, y - .5, .72), (x + 1.5, y + .5, .8), WOOD, .8, False); box((x - 1.4, y - .42, 0), (x + 1.4, y + .42, .72), WOOD, .8); 
    for a in (-1.45, 1.45):
        for b in (-.9, .9): box((x + a - .03, y + b - .03, 0), (x + a + .03, y + b + .03, 2.4 + b * .2), STEEL, 1, False)
    o = box((x - 1.7, y - 1.2, 2.36), (x + 1.7, y + 1.2, 2.39), CLOTH[k], .3, False)
    for v in o.data.vertices: v.co.z += (v.co.y - y) * .2 + math.sin(v.co.x * 5) * .03 - .07 * math.cos((v.co.x - x) * 1.1) * 1
    for i in range(3): prop("plastic_crate_01" if i % 2 else "cardboard_box_01", x - .9 + i * .9, y, i * 23, None, 420, .8, .95, False)
for x, y, r in ((-28.6, .2, 12), (12.4, 3.4, 172), (25.5, -3.6, 4), (4.4, -4.8, 95), (24, 22.9, 0), (-8.6, 15.4, 88)): prop("covered_car", x, y, r, None, 3000)
for x, y, r in ((8.6, -.2, 90), (8.4, 2.2, 82), (-9, -6, 15), (17.6, -.6, 95), (17.4, -2.6, 88), (-30, -4.8, 80), (3.4, 5.8, 10), (-11.6, 6.4, 0), (29, 3.6, 60), (0, 23.6, 5), (2.6, 23.2, -6), (1, -24.4, 0), (-7.4, 9.6, 30)): prop("concrete_road_barrier" if (x * 7 + y) % 3 < 1.6 else "concrete_road_barrier_02", x, y, r, None, 1000)
for x, y, r in ((-10.6, 20, 90), (23.4, 12.4, 90), (29.8, -13.6, 90), (-30.4, -15, 90)): prop("modular_street_seating", x, y, r, ["seat_*", "leg_*", "back_*"], 1600, .0, 1, False) if False else prop("wooden_picnic_table", x, y, r, None, 1200, floor_z(x, y), .85)
for x, y in ((-10.4, 8.8), (4.6, 24.6), (24.2, 7), (-10.2, -7.6), (9.2, -7.8), (28.8, -8.2), (-29.4, 7.4)):
    prop("street_lamp_01", x, y, 0, None, 3000, floor_z(x, y), 1.15, False); solid((-.12, -.12, 0), (.12, .12, 4), (x, y, 0)); glow.append((x, y, 4.0, 110, (1, .74, .42)))
for x, y in ((-12.8, 9), (22.6, 8), (-9.2, -8.4), (9.4, -21.6)): prop("metal_trash_can", x, y, x * 9, None, 800, floor_z(x, y), 1)
prop("korean_public_payphone_01", 3.6, 9.4, 90, None, 1800, 0, 1); prop("fire_hydrant", -10.8, 24.9, 0, None, 1000, 0, 1); prop("fire_hydrant", 9.4, -6.2, 0, None, 1000, 0, 1)
for x, y in ((-25.6, 9.2), (-14.8, 9.3), (6.6, 8.4), (19.4, 8.4), (-20, -8.3)): prop("potted_plant_02", x, y, x * 30, None, 1300, .12, 1.1)
for x, y in ((-31, 21), (-30.5, 20.5), (30.6, 20), (30.2, -21), (10.8, -23.4), (-12, 24.4), (28.6, 10)): prop("trashbag", x, y, x * 77, None, 600, floor_z(x, y), 1.15, False)
bags = [(-6.4, -5.2, 60), (6.6, 6.6, 30), (22, 3.4, 90), (-13.2, -.4, 90), (30, -4.6, 90), (-1, 9.6, 0), (-3.4, 21, 10)]
for x, y, r in bags:
    for k in range(3):
        for i in range(5 - (k == 2)):
            a = math.radians(r); d = (i - 2 + (k % 2) * .5) * .62
            prop("cement_bag", x + math.cos(a) * d, y + math.sin(a) * d, r + 90 + random.uniform(-7, 7), None, 200, .2 * k, 1.12, False)
    solid((-1.6, -.36, 0), (1.6, .36, .6), (x, y, 0), math.radians(r))
for x, y, r in ((-6, 17.6, 10), (26.6, 14, 80), (9.6, -11.4, 90), (-30.4, 11.4, 0), (3.4, 14.8, 90)): prop("wooden_crate_02", x, y, r, None, 700, floor_z(x, y)); prop("wooden_crate_02", x + .1, y, r + 14, None, 700, floor_z(x, y) + .51)
for p in [(-8.6, 4.8), (14.6, -4), (24.4, 6), (-28.8, 4.4), (7.2, 22.8), (17.8, -11), (-9.4, -20), (27.8, 21.4), (28.4, -11), (3.6, -3.2)]: redbarrel(*p)
for (x, y, r) in ((23, D - .5, 0), (-20, D - .5, 0)): prop("modular_fire_escape", x, y, 180, None, 6000, 3.2, 1, False)
g = random.Random(5)
for _ in range(110):
    s = g.random(); x, y = (g.uniform(-33, 33), 25.4 - g.uniform(0, .25)) if s < .35 else (g.uniform(-33, 33), -25.6 + g.uniform(0, .25)) if s < .7 else (g.uniform(-8, 6), g.choice((-22.8, -9.6)) + g.uniform(-.2, .2))
    prop("weed_plant_02", x, y, g.random() * 360, ["weed_plant_02_" + g.choice("abc") + "*"], 260, 0, g.uniform(.9, 2.0), False)

glow[:] = [(x, y, z, w * (2.6 if z < 3 else 1), c) for x, y, z, w, c in glow]
# ───────────── Repères ─────────────
spot("start", 3, -24.6, 10); spot("south", -4, -24.6, 0); spot("north", -4.5, 23.6, 180); spot("west", -30.6, -1.2, -90)
spot("plaza", 3.4, .6, 90, use=(-2.6, -1.6, 0), cache=(-6.6, 6.2)); spot("market", -18, -.4, 90, cache=(-13.6, 4.6, 0))
spot("cafe", -20.4, 13, 0, use=(-20, 15.3), cache=(-15, 18.2, -90)); spot("flat", 9.4, 13.6, -90, cache=(18.9, 17), hostage=(17.8, 15.4, 90)); 
spot("garage", 18.6, -12, 180, use=(24.9, -16.6, -90), cache=(14, -18.8, 180)); spot("court", -1, -16, 0, cache=(4.8, -22, 180)); spot("school", -17, -11, 90, use=(-17.4, -19.9, 180), cache=(-27, -20.6, 90), hostage=(-20.4, -20, 0))
spot("ammo1", -13.4, 8.6, 0); spot("ammo2", 27.8, -8.4, 0); spot("ammo3", 5, 21, 0); spot("ammo4", -8.8, -8.8, 0)
spots["boss1"] = (3.4, .6, 0)
VIEWS = [((3, -24, 1.7), (-6, 6, 2.6)), ((-29, -.6, 1.7), (0, 1, 2.4)), ((-15.4, 11, 1.7), (-24, 17, 1.4)), ((24, -11, 1.7), (15, -17, 1.3)), ((-12.4, -14, 1.7), (-26, -18, 1.2)), ((7, 10.4, 1.7), (18, 17, 1.5)), ((5, 12, 14), (-14, -8, 0)), ((0, 0, 85), (0, .1, 0))]
