ASPHALT = tiled("asphalt", "asphalt_02", 3.4)
FLOOR = tiled("floor", "concrete_floor_worn_001", 4.0)
CONCRETE = tiled("concrete", "concrete_wall_008", 3.0)
SHEET = tiled("sheet", "worn_corrugated_iron", 2.4)
STEEL = tiled("steel", "metal_plate_02", 2.2)
PLATE = tiled("plate", "metal_plate", 1.2)
BRICK = tiled("brick", "factory_brick", 2.0)
containers()
def floor_z(x, y): return 0.0 if x > -14 or abs(y) > 11 else .03

family("modular_factory_facade")
N = Matrix.Translation((-33, D, 0))
S = Matrix.Translation((33, -D, 0)) @ Matrix.Rotation(math.pi, 4, "Z")
std = ("standard_standard_01", 3)
facade(N, 22, 5, [std, ("door_garage_centered_01", 6), std, ("door_centered_large_01", 3), std, ("door_garage_double_01", 9), std, ("door_recessed_large_01", 3), std, std, ("door_garage_door_01", 6), std, ("door_centered_small_01", 3), std, ("door_garage_centered_01", 6), std, std][:17], ["wall_window_tall_large_01", "wall_window_tall_large_02", "wall_window_tall_large_02", "wall_window_tall_large_04"], 1)
facade(S, 22, 3, [std, ("door_centered_small_01", 3), ("door_garage_double_01", 9), std, std, ("door_garage_centered_01", 6), std, ("door_recessed_small_01", 3), std, ("door_garage_door_01", 6), std, ("door_centered_large_01", 3), std, std, ("door_garage_centered_01", 6), std, std][:17], ["wall_window_centered_double_01", "wall_window_centered_medium_03"], 2)
box((-34, D + .32, 0), (34, D + 6, 15), CONCRETE, 6, False, skip="z-"); box((-34, -D - 6, 0), (34, -D - .32, 9), CONCRETE, 6, False, skip="z-")
solid((-34, D - .12, 0), (34, D + 2, 15)); solid((-34, -D - 2, 0), (34, -D + .12, 9))

# ───────────── Sols ─────────────
box((-W - 2, -D - 1, -1), (W + 14, D + 1, 0), ASPHALT, 0.42, False, skip="x-x+y-y+z-")
box((-W, -11, -.5), (-14, 11, .03), FLOOR, 0.42, False, skip="z-")

# ───────────── Entrepôt métallique (côté ouest) ─────────────
H = 6.4
def wall_x(x, y0, y1, z0=0.0, z1=H): box((x - .06, y0, z0), (x + .06, y1, z1), SHEET, 1.0, z0 < 2.5)
def wall_y(y, x0, x1, z0=0.0, z1=H): box((x0, y - .06, z0), (x1, y + .06, z1), SHEET, 1.0, z0 < 2.5)
wall_x(-14, -11, -8.5); wall_x(-14, -2.6, 2.6); wall_x(-14, 8.5, 11); wall_x(-14, -8.5, -2.6, 4.3); wall_x(-14, 2.6, 8.5, 4.3)
wall_y(11, -W, -24); wall_y(11, -20.5, -14); wall_y(11, -24, -20.5, 3.4); wall_y(-11, -W, -27); wall_y(-11, -23.5, -14); wall_y(-11, -27, -23.5, 3.4)
box((-W - .4, -D, 0), (-W, D, 9), SHEET, 0.8)
box((-W, -11.1, 0), (-W + .1, 11.1, 1.1), CONCRETE, 0.6)
for i in range(9):  # toit à redents, avec des bandes ouvertes qui laissent entrer le soleil
    y = -11 + i * 22 / 9
    box((-W, y, H), (-13.9, y + 22 / 9 - (0.62 if i in (2, 4, 6) else 0), H + .08), SHEET, 1.0, False, uvrot=True)
for y in (-10.9, -5.6, 0, 5.6, 10.9):
    for x in (-31.7, -23, -14.25):
        box((x - .13, y - .02, 0), (x + .13, y + .02, H), STEEL, 0.8, False); box((x - .13, y - .15, 0), (x - .1, y + .15, H), STEEL, 0.8, False); box((x + .1, y - .15, 0), (x + .13, y + .15, H), STEEL, 0.8, False)
        solid((x - .16, y - .16, 0), (x + .16, y + .16, H))
    box((-W, y - .12, H - .42), (-14, y + .12, H - .39), STEEL, 0.9, False); box((-W, y - .015, H - .4), (-14, y + .015, H - .02), STEEL, 0.9, False)
prop("overhead_crane", -23, 2.9, 0, ["overhead_crane", "overhead_crane_winch"], 9000, 2.05, 1.0, False)
box((-29.3, -11, 4.78), (-29.05, 11, 5.02), STEEL, 0.9, False); box((-17, -11, 4.78), (-16.75, 11, 5.02), STEEL, 0.9, False)

# ───────────── Mur est, grillage et lointains ─────────────
box((W, -D, 0), (W + .3, -5, 2.6), CONCRETE, 0.6); box((W, 5, 0), (W + .3, D, 2.6), CONCRETE, 0.6)
for i in range(5):
    prop("modular_chainlink_fence", W + .15, -4 + i * 2, 90, ["modular_chainlink_fence_double"], 1400, 0.02, 1, False)
    prop("modular_chainlink_fence", W + .15, -5 + i * 2, 90, ["modular_chainlink_fence_post"], 500, 0, 1, False)
solid((W, -5, 0), (W + .4, 5, 6)); solid((W, -D, 0), (W + .5, D, 6))
tube(-6, D + 12, 1.7, 34, BRICK, 1.1); tube(52, -19, 5, 9, STEEL); tube(54, -5, 5, 9, STEEL); tube(47, 21, 1.1, 27, BRICK, .8)
box((W + 1, -60, -.2), (90, 60, -.02), ASPHALT, 6, False, skip="z-x-x+y-y+")

# ───────────── Conteneurs ─────────────
container(-3, 14.5, 0, "blue"); container(-2.6, 14.7, 1.5, "red", 2.6); container(4.6, 12.2, 90, "green")
container(-4.5, -13.5, 90, "sand"); container(1.6, -16.6, 4, "green", 0, True); container(-4.4, -13.2, 92, "blue", 2.6)
container(17.5, 9, 90, "red", 0, True); container(20.4, 9.3, 91, "sand"); container(20.2, 9, 88, "green", 2.6)
container(16, -9.5, 0, "blue"); container(15.6, -12.2, -2, "red"); container(16, -11, 3, "sand", 2.6)
container(5.5, -.5, 38, "green"); container(27.8, -19.2, 90, "blue", 0, True); container(-10.2, 20.5, 0, "sand")

# ───────────── Accessoires ─────────────
for p in [(0, 10.4), (.7, 10.1), (12.4, 5.1), (12.6, 4.4), (-9.6, -6.2), (24.6, 1.4), (9, -20.6), (9.7, -20.9), (-20.4, 8.7), (-26.2, -6.6), (23.8, -15), (-10.8, 16.2), (13.4, 20.3), (1.7, -8.4)]: redbarrel(*p)
for p in [(-28.9, 9.4), (-28.3, 9.7), (-28.7, 8.8), (11.6, 20.9), (12.3, 21.4), (-12.8, -12.4), (-12.4, -13), (29.8, 13), (30.3, 12.4), (24.9, -22.8)]: barrel(*p, "barrel_03")
for x, y, r in [(9.5, 6.2, 8), (11.2, 6.5, 12), (-8.2, 4.2, 92), (-8.4, 2.6, 86), (-8.1, -2.6, 88), (24, -4.2, 65), (23.3, -2.8, 70), (10.8, -5.6, 2), (12.4, -5.7, -3), (-1, 5.6, 15), (28.4, 5.5, 90), (28.4, 7.1, 93), (-9.2, -19, 40), (20.5, -18, 10), (22.1, -17.8, 5)]:
    prop("concrete_road_barrier" if (x * 7 + y) % 3 < 1.6 else "concrete_road_barrier_02", x, y, r, None, 1300)
prop("covered_car", 25.8, 16.8, 18, None, 3500); prop("covered_car", 9.7, -13.6, -72, None, 3500); prop("covered_car", -11.5, 11, 5, None, 3500)
for x, y, r, z in [(-18, -7.6, 0, .03), (-18.1, -7.5, 8, .54), (-19.4, -7.7, 3, .03), (-26.5, 4.4, 90, .03), (-26.6, 3.1, 88, .03), (-26.5, 3.8, 95, .54), (5.2, 8.2, 20, 0), (22.7, 3.8, 90, 0), (-22.6, -2, 40, .03), (12.7, 14.4, 5, 0), (12.6, 14.4, -4, .51)]: prop("wooden_crate_02", x, y, r, None, 700, z, 1.0)
for x, y, r in [(-20.6, 2.9, 12), (3.1, 5.2, -30), (18.9, -5.5, 80), (-29, -3, 90), (25, 10.8, 0), (-13, -20.5, 25)]: prop("old_military_crate", x, y, r, ["old_military_crate_" + n + "_a" for n in ("cloth", "latch", "lid", "loop")] + ["old_military_crate_a"], 1500, 0 if x > -14 else .03, 1.0)
for x, y, r in [(-17, 7.6, 0), (-2.2, 8.9, 70), (29.4, -8, 95), (6.9, -21.6, 5)]: prop("wooden_military_crate", x, y, r, None, 1600, 0 if x > -14 else .03, 1.15)
for x, y, r in [(14.6, 23.9, 0), (15.4, 23.9, 0), (-15.8, -23.9, 180), (31.5, 21, 90), (-13.6, 5.2 - 5.2, 90)]: prop("utility_box_01", x, y, r, None, 1200)
prop("utility_box_02", -17.5, 23.9, 0, None, 1400); prop("utility_box_02", 12.6, -23.9, 180, None, 1400)
prop("portable_generator", -15.2, -4.1 + 1.0, 100, None, 4500, .03); prop("portable_generator", 21.8, 15.2, 200, None, 4500)
for x, y, r in [(-21.2, -9.8, 180), (-23, -9.8, 180), (-30.9, 1, 90)]: shelf(x, y, r)
for x, y, r in [(-30.9, 5.4, 90), (-19, 10.3, 0)]: prop("worn_metal_rack", x, y, r, None, 1800, .03, 1.1)
prop("tool_cart", -24.2, 7.6, 30, None, 3000, .03); prop("hand_truck", -17.6, 5.3, 70, None, 1500, .03)
bags = [(6.3, 3.2, 128), (-13, -3.6, 90), (19.6, 1.4, 90), (2.2, -4.3, 15), (-19.6, 13.6, 0), (12, 10, 95)]
for x, y, r in bags:  # murets de sacs de ciment
    for k in range(3):
        for i in range(5 - (k == 2)):
            a = math.radians(r); d = (i - 2 + (k % 2) * .5) * .62
            prop("cement_bag", x + math.cos(a) * d + random.uniform(-.04, .04), y + math.sin(a) * d + random.uniform(-.04, .04), r + 90 + random.uniform(-7, 7), None, 260, .2 * k, 1.12, False)
    solid((-1.6, -.36, 0), (1.6, .36, .6), (x, y, 0), math.radians(r))
for x, y in [(-7.4, 23.2), (-6.8, 23.4), (-7.1, 22.7), (30.8, -14), (31, -13.3), (-12.9, -23.2), (17.8, 23.3)]: prop("trashbag", x, y, random.random() * 360, None, 700, 0, 1.15, False)
for x, y, t in [(10.9, 22.6, 0), (10.9, 22.6, .2), (10.95, 22.55, .4), (-30.4, -9.8, .03), (-30.4, -9.8, .23), (29.2, -23.2, 0), (6.2, -11.6, 0)]: prop("old_tyre", x, y, random.random() * 360, None, 800, t, 1.1, t < .1, (math.pi / 2, 0, 0))
for x, y in [(-25.2, 9.9), (-24.8, 10.1), (22.6, 15.9)]: prop("small_lpg_tank", x, y, random.random() * 360, None, 1300, .03)
for x, y in [(-16.2, -6.7), (22.7, 14.5)]: prop("metal_jerrycan_green", x, y, 40, None, 1300, .03, 1, False)
for i, (x, z) in enumerate([(-20.5, 6.6), (-8.5, 9.6), (3.5, 6.6), (18.5, 6.6)]): prop("exterior_aircon_unit", x, D - .32, 0, None, 2200, z, 1, False)
FE = "modular_fire_escape_"
prop("modular_fire_escape", 9, D - .75, 180, None, 9000, 3.0, 1.0, False)
for x, y, r in [(-6.5, D - .25, 0), (28, D - .25, 0)]: prop("modular_industrial_pipes_01", x, y, r, None, 5000, .1, 1.9, False)
for i in range(9): prop("modular_airduct_rectangular_01", -30.2 + i * 1.8, -10.4, 90, ["modular_airduct_rectangular_01_tripple_01"], 500, 4.6, 1, False)
for x, y, r in [(-10.5, 7.2, 210), (13.8, -2.6, 60), (4.2, 20.6, 160), (-24.6, -4.6, 40)]:
    prop("flood_lights", x, y, r, ["flood_lights_standing_double_b_*"], 5200, 0 if x > -14 else .03, 1.25, False); solid((-.3, -.3, 0), (.3, .3, 1.8), (x, y, 0)); lamps.append((x, y, r))
for x in (-27.5, -18.5):
    for y in (-5.6, 5.6): prop("caged_hanging_light", x, y, 90, None, 1600, H - 1.25, 1, False)
g = random.Random(3)
for _ in range(150):  # herbes folles au pied des murs
    s = g.random()
    x, y = (g.uniform(-13, 31), D - g.uniform(.1, .5)) if s < .4 else (g.uniform(-13, 31), -D + g.uniform(.1, .5)) if s < .75 else (W - g.uniform(.1, .5), g.uniform(-24, 24))
    prop("weed_plant_02", x, y, g.random() * 360, ["weed_plant_02_" + g.choice("abc") + "*"], 380, 0, g.uniform(1.1, 2.4), False)


glow += [(x, y, H - 1.6, 130, (1, .8, .52)) for x in (-27.5, -18.5) for y in (-5.6, 5.6)]
VIEWS = [((-11, -1, 1.7), (12, 3, 2)), ((-17, -9, 1.7), (-26, 6, 2.5)), ((29, 18, 1.7), (-5, -8, 2)), ((8, -22, 1.7), (-8, 20, 4)), ((0, 0, 75), (0, .1, 0))]

# ───────────── Bureau de chantier (angle nord-est) et repères ─────────────
terminal(28.6, 22.6, 180); prop("drawer_cabinet", 30.9, 19.4, -90, None, 2200, 0, .9)
spot("start", 10, -12, 0); spot("gate", 28.4, .4, 90); spot("back", 9.6, -22, 0); spot("yard", 8.6, 3.4, 90, use=(7.4, 1.5, 0)); spot("alley", -7.4, 17.4, 180, cache=(-1, 22.6, 0))
spot("hangar", -23.2, -2.6 - 2, 0, use=(-22.4, 1.4 - 1.8, 0), cache=(-30.6, 7.6, 90)); spot("loft", -20.4, 6.6, 180, cache=(-31, -7.4, 90)); spot("office", 27.4, 20.4, 0, use=(28.6, 21.7, 0), cache=(23.2, 23.4, 0))
spots["back_cache"] = (4, -22.8, 180); spots["gate_cache"] = (30.6, -4.4, -90)
spot("ammo1", 14.4, 16.6, 0); spot("ammo2", -15.4, -13.2, 0); spot("ammo3", 21, -20.6, 0); spot("ammo4", -18.2, 1, 0); spots["boss1"] = (8.6, 3.4, 0)
