"""Complexe souterrain : couloir central, réserve, énergie, serveurs, laboratoire, cellules et réacteur."""
W, D = 34.0, 20.0
ROOF = 1; SUN = Vector((0.2, -0.3, 0.93)).normalized(); SUNLIGHT = (0.0, (1, 1, 1)); SKY = ("freight_station", 0.0)
FLOOR = tiled("floor", "concrete_floor_worn_001", 4.0)
CONCRETE = tiled("concrete", "concrete_layers_02", 3.0)
STAIN = tiled("stain", "concrete_wall_006", 3.0)
WHITE = tiled("white_plaster", "grey_plaster_02", 3.4, (.95, .97, .95))
TILES = tiled("tiles", "floor_tiles_06", 2.4)
STEEL = tiled("steel", "metal_plate_02", 2.2)
PLATE = tiled("plate", "metal_plate", 1.2)
GREEN = tiled("green", "green_metal_rust", 2.4)
NAVY = tiled("navy", "blue_metal_plate", 2.4)
TUBE = emissive("lamp_white", (.92, .97, 1), 7); AMBER = emissive("lamp_amber", (1, .5, .12), 6); REDL = emissive("lamp_red", (1, .08, .04), 5); CYAN = emissive("lamp_cyan", (.15, .75, 1), 6)
H = 3.4; HC = 7.2
# ───────────── Sols et plafonds ─────────────
def room(x0, y0, x1, y1, floor, h=H, ceil=None):
    box((x0, y0, -.2), (x1, y1, 0), floor, .55, False, skip="z-x-x+y-y+"); box((x0, y0, h), (x1, y1, h + .2), ceil or CONCRETE, .8, False, skip="z+x-x+y-y+")
room(-33, -5, -23, 5, FLOOR, 4.6); room(-23, -3.2, 16, 3.2, FLOOR); room(-23, 3.2, -9, 16, FLOOR); room(-9, 3.2, 5, 19, PLATE, 4.6); room(5, 3.2, 20, 16, NAVY if False else PLATE)
room(-23, -17, -6, -3.2, TILES); room(-6, -17, 16, -3.2, FLOOR); room(16, -17, 33, 3.2, PLATE, HC)
# ───────────── Murs ─────────────
G = (lambda s, w=1.7: (s, w, 0, 2.5)); w = dict(t=.34, trim=STEEL)
wall((-23, 3.2), (16, 3.2), H, [G(5.5), G(20.2), G(32.4)], CONCRETE, STAIN, **w)
wall((-23, -3.2), (16, -3.2), H, [G(7), G(24.4)], WHITE, CONCRETE, **w)
wall((-23, 5), (-23, 16), H, [], STAIN, STAIN, **w); wall((-23, -5), (-23, 5), 4.6, [G(3.7, 2.6)], CONCRETE, CONCRETE, **w); wall((-23, -17), (-23, -5), H, [], WHITE, WHITE, **w)
wall((-33, -5), (-23, -5), 4.6, [], CONCRETE, CONCRETE, **w); wall((-23, 5), (-33, 5), 4.6, [], CONCRETE, CONCRETE, **w); wall((-33, 5), (-33, -5), 4.6, [], CONCRETE, CONCRETE, **w)
wall((-9, 3.2), (-9, 19), 4.6, [G(6)], GREEN if False else STAIN, STAIN, **w); wall((5, 3.2), (5, 19), 4.6, [G(7.4)], WHITE, STAIN, **w); wall((20, 3.2), (20, 16), H, [], WHITE, WHITE, **w)
wall((-9, 16), (-23, 16), H, [], STAIN, STAIN, **w); wall((5, 19), (-9, 19), 4.6, [], STAIN, STAIN, **w); wall((20, 16), (5, 16), H, [], WHITE, WHITE, **w)
wall((-23, -17), (-6, -17), H, [], WHITE, WHITE, **w); wall((-6, -17), (16, -17), H, [], CONCRETE, CONCRETE, **w); wall((-6, -17), (-6, -3.2), H, [G(5.4)], CONCRETE, WHITE, **w)
wall((16, -17), (16, 3.2), HC, [(9.2, 2.6, 0, 2.9), (15.7, 3, 0, 2.9)], STAIN, CONCRETE, side=1, **w)
wall((16, -17), (33, -17), HC, [], STAIN, STAIN, **w); wall((33, -17), (33, 3.2), HC, [], STAIN, STAIN, **w); wall((33, 3.2), (16, 3.2), HC, [], STAIN, STAIN, **w)
# Terre autour des salles : rien n'est praticable hors des murs
for lo, hi in (((-34, 5.1, 0), (-23.1, 20, 8)), ((-34, -20, 0), (-23.1, -5.1, 8)), ((-34, -5, 0), (-33.1, 5, 8)), ((-24, 16.1, 0), (-9.1, 20, 8)), ((-9, 19.1, 0), (5, 20, 8)), ((5.1, 16.1, 0), (34, 20, 8)), ((20.1, 3.3, 0), (34, 17, 8)), ((-24, -20, 0), (34, -17.1, 8)), ((33.1, -18, 0), (34, 4, 8))): solid(lo, hi)
# Cellules : une aile fermée (cellA) et trois alcôves à barreaux
wall((8, -17), (8, -9), H, [], CONCRETE, CONCRETE, **w); wall((8, -9), (16, -9), H, [G(2.4)], CONCRETE, CONCRETE, **w)
for x in (-1.4, 3.3): wall((x, -17), (x, -12.6), H, [], CONCRETE, CONCRETE, t=.24)
def bars(x0, x1, y):
    for i in range(int((x1 - x0) / .16)): box((x0 + i * .16 - .014, y - .014, .1), (x0 + i * .16 + .014, y + .014, 2.5), STEEL, 1.3, False, skip="z-z+")
    for z in (.1, 1.2, 2.5): box((x0, y - .03, z - .03), (x1, y + .03, z + .03), STEEL, 1, False)
    box((x0, y - .1, 2.5), (x1, y + .1, H), CONCRETE, .8, False); solid((x0, y - .06, 0), (x1, y + .06, H))
for x in (-5.8, -1.3, 3.4): bars(x, x + 2.6, -12.6); box((x + 2.6, -12.7, 2.5), (x + 4.6, -12.5, H), CONCRETE, .8, False)
for x in (-4.8, .2, 4.8): prop("old_bed_frame", x, -15.6, 0, None, 2000, 0, .95)
prop("old_bed_frame", 14.8, -13, 0, None, 2000, 0, .95); prop("old_bed_frame", 10, -15.8, 90, None, 2000, 0, .95)
# ───────────── Portes ─────────────
for i, x, y, r in (("d_store", -16.65, 3.2, 0), ("d_power", -1.95, 3.2, 0), ("d_serv", 10.25, 3.2, 0), ("d_lab", -15.15, -3.2, 0), ("d_cells", 2.25, -3.2, 0), ("d_sp", -9, 10.05, 90), ("d_ps", 5, 11.45, 90), ("d_lc", -6, -10.75, 90)): door(i, x, y, 1.7, 2.5, r, GREEN, STEEL)
door("d_lift", -23, 0, 2.6, 2.5, 90, NAVY, STEEL); door("cellA", 11.25, -9, 1.7, 2.5, 0, STEEL, STEEL, True); door("blast", 16, .2, 3, 2.9, 90, NAVY, STEEL, True, -1); door("blast2", 16, -6.5, 2.6, 2.9, 90, NAVY, STEEL, True, -1)
# ───────────── Éclairage : tubes au plafond et voyants ─────────────
def strip(x, y, rot=0, h=H, watt=75, color=(.92, .97, 1), mat=TUBE, L=1.5):
    a = math.radians(rot); box((-L / 2 - .08, -.16, h - .09), (L / 2 + .08, .16, h - .01), STEEL, 1, False, (x, y, 0), a); box((-L / 2, -.055, h - .14), (L / 2, .055, h - .09), mat, .8, False, (x, y, 0), a)
    n = 2 if L > 1 else 1
    for i in range(n): d = (i - (n - 1) / 2) * L * .55; glow.append((x + math.cos(a) * d, y + math.sin(a) * d, h - .32, watt / n * 1.9, color))
for x in (-19, -11.4, -4, 5.6, 13): strip(x, 0, 0, H, 85)
for x, y in ((-19, 12), (-13, 7), (-13, 13)): strip(x, y, 90, H, 70, (1, .88, .68))
for x, y in ((-5.6, 7), (-2, 14.6), (2, 8)): strip(x, y, 0, 4.6, 110, (1, .82, .55), AMBER)
for x, y in ((9, 7), (9, 12.8), (16, 7), (16, 12.8)): strip(x, y, 90, H, 55, (.55, .82, 1), CYAN)
for x, y in ((-19.4, -7), (-19.4, -13), (-10.6, -7), (-10.6, -13)): strip(x, y, 0, H, 95)
for x, y in ((-2, -7.6), (5, -7.6), (12, -6)): strip(x, y, 0, H, 60, (1, .92, .75))
for x in (-3.6, 1, 5.6): strip(x, -14.8, 0, H, 14, (1, .3, .16), REDL, .5)
strip(12, -13, 0, H, 40, (1, .92, .75))
for x, y in ((-28, -2.6), (-28, 2.6)): strip(x, y, 0, 4.6, 80)
for x, y in ((19, -14.4), (30, -14.4), (19, .6), (30, .6)): strip(x, y, 0, HC, 190, (1, .8, .55), AMBER)
for x, y, r in ((-22.7, 1.9, 0), (15.7, 2.3, 0), (15.7, -5.2, 0)): box((x - .06, y - .09, 2.75), (x + .06, y + .09, 2.93), REDL, 1, False)
# ───────────── Conduites et gaines ─────────────
for i in range(21): prop("modular_airduct_rectangular_01", -22 + i * 1.8, 2.3, 90, ["modular_airduct_rectangular_01_tripple_01"], 260, 2.72, .8, False)
def pipe(a, b, r, mat, seg=10):
    a, b = Vector(a), Vector(b); L = (b - a).length; o = tube(0, 0, r, L, mat, None, seg); o.matrix_world = Matrix.Translation(a) @ (b - a).to_track_quat("Z", "Y").to_matrix().to_4x4()
for y, r, m in ((-2.8, .09, STEEL), (-2.55, .06, GREEN), (-2.36, .06, STEEL)): pipe((-22.8, y, 3.05), (15.8, y, 3.05), r, m)
for y, z, r in ((18.6, 3.6, .16), (18.55, 3.2, .1), (18.55, .5, .12)): pipe((-8.8, y, z), (4.8, y, z), r, STEEL if z > 3.4 else GREEN)
for x in (17, 32): pipe((x, 2.7, .2), (x, 2.7, HC), .2, GREEN, 14); pipe((x, -16.5, .2), (x, -16.5, HC), .2, GREEN, 14)
STRIPE = tiled("stripe", "metal_plate", 1.2, (.95, .55, .08)); STRIPE2 = tiled("stripe_blue", "metal_plate", 1.2, (.12, .35, .6))
def band(x0, x1, y, mat, z=1.05): box((x0, y - .012, z), (x1, y + .012, z + .14), mat, .8, False)
for a, b in ((-22.8, -17.7), (-15.6, -3), (-.9, 9.2), (11.3, 15.8)): band(a, b, 3.02, STRIPE)
for a, b in ((-22.8, -16.2), (-14.1, 1.2), (3.3, 15.8)): band(a, b, -3.02, STRIPE)
for a, b in ((-22.8, -16.2), (-14.1, -6.2)): band(a, b, -3.38, STRIPE2)
band(-22.8, -12, -16.82, STRIPE2, 1.5)
# ───────────── Hall de l'ascenseur ─────────────
box((-32.8, -1.9, 0), (-32.6, 1.9, 3.1), STEEL, .7); box((-32.6, -2.3, 0), (-32.2, -1.9, 3.3), PLATE, .7); box((-32.6, 1.9, 0), (-32.2, 2.3, 3.3), PLATE, .7); box((-32.6, -2.3, 3.1), (-32.2, 2.3, 3.6), PLATE, .7, False); box((-32.62, -.02, 0), (-32.55, .02, 3.1), CONCRETE, 1, False)
prop("metal_office_desk", -25, 3.6, 180, None, 2000); prop("GreenChair_01", -25, 4.4, 180, None, 900, 0, 1, False); prop("korean_fire_extinguisher_01", -23.6, -4.4, 0, None, 1000)
# ───────────── Réserve ─────────────
for x in (-21.6, -18.6): shelf(x, 9.6, 90, 0); shelf(x, 11, 90, 0); shelf(x, 6.6, 90, 0)
for x, y, r in ((-12.6, 14.4, 4), (-14, 14.5, -5), (-11, 8, 0), (-15, 9.8, 30)): prop("wooden_crate_02", x, y, r, None, 700); prop("wooden_crate_02", x, y, r + 12, None, 700, .51)
prop("industrial_storage_cart", -11, 5.4, 20, None, 2000); prop("old_military_crate", -16, 14.6, 10, ["old_military_crate_" + n + "_a" for n in ("cloth", "latch", "lid", "loop")] + ["old_military_crate_a"], 1300)
for x, y in ((-21.8, 14.8), (-21, 15)): prop("cardboard_box_01", x, y, x * 40, None, 500, 0, 1.3)
# ───────────── Énergie ─────────────
for x, y in ((-6, 14.6), (2, 15.4)):
    box((x - 1.5, y - 1, 0), (x + 1.5, y + 1, .3), CONCRETE, .6); box((x - 1.3, y - .8, .3), (x + 1.3, y + .8, 1.9), GREEN, .5); tube(x - .5, y, .42, 2.9, STEEL, .42, 16); tube(x + .6, y, .3, 4.5, STEEL, .3, 14)
prop("portable_generator", -6.8, 6.4, 90, None, 3500); prop("old_military_compressor", 3.2, 6, 0, None, 3000)
for i in range(5): box((-2.9 + i * .82, 18.1, 0), (-2.12 + i * .82, 18.7, 2.1), NAVY, .6, i in (0, 2, 4)); box((-2.6 + i * .82, 18.07, 1.6), (-2.42 + i * .82, 18.1, 1.68), (AMBER, REDL, CYAN)[i % 3], 1, False)
solid((-2.9, 18.1, 0), (1.2, 18.7, 2.1))
# ───────────── Serveurs ─────────────
for y in (6, 8.6, 13.6):
    for x0 in (7.6, 14.2):
        solid((x0, y - .45, 0), (x0 + 3.6, y + .45, 2.2))
        for i in range(5):
            x = x0 + i * .72; box((x + .01, y - .45, 0), (x + .71, y + .45, 2.2), STEEL, .55, False)
            for k in range(6): box((x + .1 + (k * 37 % 5) * .1, y - .47, .5 + k * .27), (x + .16 + (k * 37 % 5) * .1, y - .45, .53 + k * .27), CYAN if (i + k) % 4 else AMBER, 1, False)
            for k in range(3): box((x + .07, y - .465, .36 + k * .55), (x + .65, y - .45, .40 + k * .55), PLATE, 1, False)
terminal(18.4, 11.2, 90)
# ───────────── Laboratoire ─────────────
for x, y in ((-18.6, -10), (-12, -10)):
    box((x - 1.6, y - .5, .86), (x + 1.6, y + .5, .92), STEEL, .6, False); box((x - 1.5, y - .42, .05), (x + 1.5, y + .42, .86), WHITE, .6); prop("classic_laptop", x - .7, y, 190, None, 1500, .92, .7, False); prop("medical_box", x + .7, y, 20, None, 1200, .92, 1, False)
box((-22.6, -16.6, 0), (-12, -15.9, .9), WHITE, .6); box((-22.6, -16.65, .9), (-12, -15.85, .96), STEEL, .7, False)
for x in (-21, -17.6): tube(x, -16.2, .28, 1.9, CYAN if False else STEEL, .28, 14)
for i, x in enumerate((-9.6, -8, )): box((x - .55, -16.6, 0), (x + .55, -15.6, .35), STEEL, .6); tube(x, -16.1, .46, 2.5, CYAN, .46, 20); box((x - .55, -16.6, 2.5), (x + .55, -15.6, 2.8), STEEL, .6, False); solid((x - .5, -16.6, 0), (x + .5, -15.6, 2.8)); glow.append((x, -15.2, 1.4, 22, (.2, .75, 1)))
prop("drawer_cabinet", -22.3, -6, 90, None, 2000, 0, .95); prop("painted_wooden_cabinet", -7, -5, -90, None, 1300)
# ───────────── Réacteur ─────────────
C = (24.6, -7)
tube(*C, 3.4, .5, CONCRETE, 3.3, 32); tube(*C, 1.7, HC, STEEL, 1.7, 28)
for z in (1.3, 2.5, 3.7, 4.9): o = tube(*C, 1.82, .3, AMBER, 1.82, 28); o.matrix_world = Matrix.Translation((*C, z))
for a in range(8):
    x, y = C[0] + math.cos(a * math.pi / 4 + .39) * 2.35, C[1] + math.sin(a * math.pi / 4 + .39) * 2.35; tube(x, y, .16, HC, GREEN, .16, 10)
    glow.append((C[0] + math.cos(a * math.pi / 4) * 2.5, C[1] + math.sin(a * math.pi / 4) * 2.5, 2.6 + (a % 2) * 1.6, 34, (1, .5, .16)))
for r in (0, 45): solid((-3, -1.3, 0), (3, 1.3, .5), (*C, 0), math.radians(r)); solid((-1.3, -3, 0), (1.3, 3, .5), (*C, 0), math.radians(r)); solid((-2.3, -1, 0), (2.3, 1, HC), (*C, 0), math.radians(r)); solid((-1, -2.3, 0), (1, 2.3, HC), (*C, 0), math.radians(r))
for x0, y0, x1, y1 in ((16.2, -16.8, 18, 3), (31.2, -16.8, 32.8, 3), (18, 1.4, 31.2, 3), (18, -16.8, 31.2, -15.2)): box((x0, y0, 4), (x1, y1, 4.12), PLATE, .8, False)
for a, b in (((18, -15.2), (18, 1.4)), ((31.2, -15.2), (31.2, 1.4)), ((18, 1.4), (31.2, 1.4)), ((18, -15.2), (31.2, -15.2))): pipe((*a, 5.1), (*b, 5.1), .035, STEEL, 6); pipe((*a, 4.6), (*b, 4.6), .025, STEEL, 6)
for x, y in ((18, -15.2), (31.2, -15.2), (18, 1.4), (31.2, 1.4)): box((x - .16, y - .16, 0), (x + .16, y + .16, HC), STEEL, .8)
for x, y, r in ((20.4, -12.6, 45), (29, -1.6, 45), (20.2, -1.4, -45), (29, -12.8, -45)): prop("concrete_road_barrier", x, y, r, None, 1000)
box((27, 1.9, 0), (30.8, 2.8, .95), NAVY, .6); box((27.2, 1.86, .95), (30.6, 2.5, 1.02), STEEL, .8, False); [box((27.4 + i * .8, 2.55, 1.05), (28 + i * .8, 2.6, 1.45), CYAN if i % 2 else AMBER, 1, False) for i in range(4)]
# ───────────── Abris et décor ─────────────
for x, y, r in ((-18, 1.6, 0), (-7.6, -1.5, 90), (1, 1.5, 0), (8, -1.6, 90)): prop("old_military_crate", x, y, r, ["old_military_crate_" + n + "_a" for n in ("cloth", "latch", "lid", "loop")] + ["old_military_crate_a"], 1300); 
for x, y, r in ((-11, 1.9, 0), (12.6, -1.8, 0), (-3, -6, 90), (6.4, -10.4, 0)): prop("wooden_crate_02", x, y, r, None, 700); prop("wooden_crate_02", x, y, r + 9, None, 700, .51)
for x, y, r in ((-26, -3, 0), (4.6, -5.4, 90)): prop("concrete_road_barrier_02", x, y, r, None, 900)
for x, y, r in ((-10, 13.6, -90), (-4.8, -16.4, 0)): prop("utility_box_01", x, y, r, None, 1100) if False else None
for p in [(-20.4, -1.9), (4.2, 14), (-7.8, 9.6), (17.4, -10.4), (31.8, -7.2), (-9.8, 11.8), (13.4, -4.2)]: redbarrel(*p)
# ───────────── Repères ─────────────
spot("start", -26, 0, -90); spot("lift", -30.4, 0, -90); spot("hall", -4.4, 0, 90); spot("store", -14.4, 11.6, 180, cache=(-22.2, 13.2, 90)); spot("power", -2, 11, 180, use=(-.9, 17.4, 0), cache=(4.2, 17.8, -90))
spot("lab", -14.8, -7.4, 0, use=(-15.2, -15.2, 180), cache=(-22, -12.6, 90), hostage=(-7.4, -13.4, 90)); spot("servers", 12.6, 11, 90, use=(17.4, 11.2, -90), cache=(19.2, 4.4, -90))
spot("cells", 1, -8.4, 0, cache=(6.8, -14.4, -90), hostage=(-2.2, -14.6, 0)); spot("cells2", 11.6, -11.6, 0, hostage=(12.6, -15.4, 0)); spot("core", 27.6, -3, 140, use=(29, 1.2, 0)); spots["boss1"] = (28.6, -11, 0)
spot("ammo1", -22, 4.4, 0); spot("ammo2", 14.6, -8, 0); spot("ammo3", 3.8, 4.4, 0); spot("ammo4", 31.6, -13.6, 0)
VIEWS = [((-22, -.6, 1.7), (8, .3, 1.6)), ((18, .4, 1.7), (27, -10, 3)), ((-21.6, -4.6, 1.7), (-10, -14, 1)), ((6.2, 4.2, 1.7), (17, 14, 1.2)), ((-7.6, 4.6, 1.7), (1, 17, 1.6)), ((5.6, -4.6, 1.7), (-3, -14, 1.3)), ((-10, 4.4, 1.7), (-20, 14, 1.2))]
