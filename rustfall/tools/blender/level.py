"""Construit le dépôt (décor statique), calcule l'éclairage indirect par sommet dans Cycles, exporte GLB + collisions.
Usage : python level.py <dossier d'assets> <sortie> [échantillons]"""
import bpy, bmesh, json, math, os, random, sys
import numpy as np
from mathutils import Matrix, Vector, Euler

SRC, OUT = sys.argv[1:3]
SAMPLES = int(sys.argv[3]) if len(sys.argv) > 3 else 256
random.seed(7)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
W, D = 32.0, 25.0  # demi-dimensions de la cour
colliders = []   # [cx, cy, cz, hx, hy, hz, lacet] en repère Blender
barrels = []
lib = {}
level = bpy.data.collections.new("level"); scene.collection.children.link(level)

# ───────────── Matériaux à texture répétée ─────────────
def tiled(name, tex, size, color=(1, 1, 1), metal=None, rough=1.0):
    m = bpy.data.materials.new(name); m.use_nodes = True
    n, l = m.node_tree.nodes, m.node_tree.links
    b = n["Principled BSDF"]
    def img(f, cs):
        t = n.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(f"{SRC}/tx/{tex}/{f}.jpg", check_existing=True); t.image.colorspace_settings.name = cs; return t
    d = img("diff", "sRGB")
    if color != (1, 1, 1):
        mix = n.new("ShaderNodeMix"); mix.data_type = "RGBA"; mix.blend_type = "MULTIPLY"; mix.inputs[0].default_value = 1
        l.new(d.outputs[0], mix.inputs[6]); mix.inputs[7].default_value = (*color, 1); l.new(mix.outputs[2], b.inputs["Base Color"])
    else: l.new(d.outputs[0], b.inputs["Base Color"])
    a = img("arm", "Non-Color"); s = n.new("ShaderNodeSeparateColor"); l.new(a.outputs[0], s.inputs[0]); l.new(s.outputs[1], b.inputs["Roughness"]); l.new(s.outputs[2], b.inputs["Metallic"])
    nm = n.new("ShaderNodeNormalMap"); l.new(img("nor", "Non-Color").outputs[0], nm.inputs[1]); l.new(nm.outputs[0], b.inputs["Normal"])
    m["size"] = size
    return m

ASPHALT = tiled("asphalt", "asphalt_02", 3.4)
FLOOR = tiled("floor", "concrete_floor_worn_001", 4.0)
CONCRETE = tiled("concrete", "concrete_wall_008", 3.0)
SHEET = tiled("sheet", "worn_corrugated_iron", 2.4)
STEEL = tiled("steel", "metal_plate_02", 2.2)
PLATE = tiled("plate", "metal_plate", 1.2)
BRICK = tiled("brick", "factory_brick", 2.0)
CONT = {k: tiled("container_" + k, "container_" + k, 2.45) for k in ("green", "red", "blue", "sand")}

def obj(name, mesh, mat=None, loc=(0, 0, 0), rot=0.0):
    o = bpy.data.objects.new(name, mesh); level.objects.link(o)
    if mat: mesh.materials.append(mat)
    o.matrix_world = Matrix.Translation(loc) @ Matrix.Rotation(rot, 4, "Z")
    return o

def box(lo, hi, mat, step=0.8, collide=True, loc=(0, 0, 0), rot=0.0, uvrot=False, skip=""):
    """Boîte subdivisée (l'éclairage est stocké aux sommets), dépliée à l'échelle réelle."""
    bm = bmesh.new(); uv = bm.loops.layers.uv.new("UVMap"); s = mat["size"]
    lo, hi = Vector(lo), Vector(hi)
    for ax in range(3):
        for side in (0, 1):
            if "xyz"[ax] + "-+"[side] in skip: continue
            u, v = [(1, 2), (0, 2), (0, 1)][ax]
            nu = max(1, round((hi[u] - lo[u]) / step)); nv = max(1, round((hi[v] - lo[v]) / step))
            grid = []
            for i in range(nu + 1):
                row = []
                for j in range(nv + 1):
                    p = Vector((0, 0, 0)); p[ax] = (lo, hi)[side][ax]; p[u] = lo[u] + (hi[u] - lo[u]) * i / nu; p[v] = lo[v] + (hi[v] - lo[v]) * j / nv
                    row.append(bm.verts.new(p))
                grid.append(row)
            flip = (side == 1) == (ax == 1)
            for i in range(nu):
                for j in range(nv):
                    q = [grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1]]
                    if flip: q.reverse()
                    f = bm.faces.new(q)
                    for lp in f.loops:
                        a, b = lp.vert.co[u] / s, lp.vert.co[v] / s
                        if ax == 0 and not side or ax == 1 and side: a = -a
                        lp[uv].uv = (b, a) if uvrot else (a, b)
    me = bpy.data.meshes.new("box"); bm.to_mesh(me); bm.free()
    o = obj("box", me, mat, loc, rot)
    if collide: solid(lo, hi, loc, rot)
    return o

def solid(lo, hi, loc=(0, 0, 0), rot=0.0):
    c = Vector([(a + b) / 2 for a, b in zip(lo, hi)]); c = Matrix.Rotation(rot, 3, "Z") @ c + Vector(loc)
    colliders.append([round(v, 3) for v in (*c, *[(b - a) / 2 for a, b in zip(lo, hi)], rot)])

# ───────────── Bibliothèque de modèles scannés ─────────────
def load(asset):
    if asset in lib: return lib[asset]
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=f"{SRC}/ph/{asset}/{asset}.gltf")
    parts = {}
    for o in set(bpy.data.objects) - before:
        if o.type == "MESH":
            me = o.data.copy(); me.transform(o.matrix_world); parts[o.name.split(".")[0] if o.name.split(".")[0] not in parts else o.name] = me
    for o in set(bpy.data.objects) - before: bpy.data.objects.remove(o)
    lib[asset] = parts
    return parts

def bounds(me):
    co = np.empty(len(me.vertices) * 3, "f"); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3); return co.min(0), co.max(0)

cache = {}
def simple(asset, names, tris):
    """Fusionne les pièces voulues, recentre au sol et réduit le nombre de triangles."""
    key = (asset, tuple(names or ()), tris)
    if key in cache: return cache[key]
    parts = load(asset); bm = bmesh.new(); mats = []
    for n, me in parts.items():
        if names and not any(n == a or (a.endswith("*") and n.startswith(a[:-1])) for a in names): continue
        t = me.copy(); idx = []
        for m in t.materials:
            if m not in mats: mats.append(m)
            idx.append(mats.index(m))
        for p in t.polygons: p.material_index = idx[p.material_index] if idx else 0
        bm.from_mesh(t); bpy.data.meshes.remove(t)
    me = bpy.data.meshes.new(asset); bm.to_mesh(me); bm.free()
    for m in mats: me.materials.append(m)
    lo, hi = bounds(me); me.transform(Matrix.Translation((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -lo[2])))
    n = sum(len(p.vertices) - 2 for p in me.polygons)
    if tris and n > tris:
        o = bpy.data.objects.new("t", me); scene.collection.objects.link(o)
        w = o.modifiers.new("w", "WELD"); w.merge_threshold = 0.0004
        d = o.modifiers.new("d", "DECIMATE"); d.ratio = tris / n
        r = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get())); bpy.data.objects.remove(o); me = r
    cache[key] = me
    return me

def prop(asset, x, y, rot=0.0, names=None, tris=1500, z=0.0, scale=1.0, collide=True, tilt=None):
    me = simple(asset, names, tris).copy()
    if scale != 1: me.transform(Matrix.Scale(scale, 4))
    if tilt: me.transform(Euler(tilt).to_matrix().to_4x4()); lo, _ = bounds(me); me.transform(Matrix.Translation((0, 0, -lo[2])))
    o = obj(asset, me, None, (x, y, z), math.radians(rot))
    if collide:
        lo, hi = bounds(me); solid(lo, hi, (x, y, z), math.radians(rot))
    return o

# ───────────── Façades modulaires de briques ─────────────
F = "modular_factory_facade"
slimmed = {}
def slim(name):
    """Version allégée d'un module : la façade n'est vue que de loin."""
    if name in slimmed: return slimmed[name]
    me = load(F)[name]; n = sum(len(p.vertices) - 2 for p in me.polygons); goal = {"wall": .2, "window": .38, "door": .4, "crown": .5, "dado": .5}.get(name.split("_")[0], .6)
    if n > 60:
        o = bpy.data.objects.new("t", me); scene.collection.objects.link(o)
        o.modifiers.new("w", "WELD").merge_threshold = .0004; o.modifiers.new("d", "DECIMATE").ratio = goal
        me = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get())); bpy.data.objects.remove(o)
    slimmed[name] = me; return me

def piece(name, x, z, frame, mirror=False):
    me = slim(name).copy(); lo, hi = bounds(load(F)[name])
    ref = load(F).get("wall_" + name) if name.startswith(("door", "window")) else None
    if ref: lo = bounds(ref)[0]
    ox = math.floor(lo[0] + 0.75)
    base = {"dado": -1, "cornice01": 6, "cornice02": 5, "cornice03": 4, "crown": 7, "base": -2}.get(name.split("_")[0])
    if base is None: base = 4 * math.floor((lo[2] + 0.3) / 4)
    me.transform(Matrix.Translation((x - ox, 0, z - base)))
    o = obj("facade", me); o.matrix_world = frame
    return o

def facade(frame, n, floors, ground, tops, seed):
    """n modules de 3 m ; `ground` : liste (nom, largeur) ; `tops` : fenêtres par étage."""
    r = random.Random(seed); x = 0
    for name, w in ground:
        piece("wall_" + name, x, 0, frame); 
        dn = {"standard_standard_01": "standard_standard_01"}.get(name, name.replace("door_", "", 1) if name.startswith("door_garage_") else name)
        dn = {"garage_door_01": "garage_door_01"}.get(dn, dn)
        piece("dado_" + dn, x, 0, frame)
        if name.startswith("door"): piece(name, x, 0, frame)
        x += w
    for f in range(1, floors):
        opts = tops[(f - 1) % len(tops)]
        for i in range(n):
            piece(opts if i % 5 else "wall_standard_standard_01", i * 3, f * 3, frame)
            if i % 5 and opts[5:] in lib[F]: piece(opts[5:], i * 3, f * 3, frame)
    for i in range(n):
        piece("cornice01_standard_standard_01", i * 3, 2.93, frame); piece("crown_standard_standard_01", i * 3, floors * 3, frame)
        if i % 5 == 0 and i:
            for f in range(floors): piece("wall_pier_standard_01", i * 3 + 28, f * 3, frame)

def names(prefix): return sorted(k for k in load(F) if prefix in k)
load(F)
fix = {k.replace(F + "_", ""): v for k, v in lib[F].items()}; lib[F] = fix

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
def tube(x, y, r, h, mat, r2=None, seg=20):
    bm = bmesh.new(); uv = bm.loops.layers.uv.new("UVMap"); s = mat["size"]; k = max(1, round(h / 2)); rings = []
    for j in range(k + 1):
        q = r + ((r2 or r) - r) * j / k; rings.append([bm.verts.new((math.cos(a * 2 * math.pi / seg) * q, math.sin(a * 2 * math.pi / seg) * q, h * j / k)) for a in range(seg)])
    for j in range(k):
        for a in range(seg):
            f = bm.faces.new((rings[j][a], rings[j][(a + 1) % seg], rings[j + 1][(a + 1) % seg], rings[j + 1][a]))
            for lp, (c, e) in zip(f.loops, ((a, j), (a + 1, j), (a + 1, j + 1), (a, j + 1))): lp[uv].uv = (c * 2 * math.pi * r / seg / s, e * h / k / s)
            f.smooth = True
    f = bm.faces.new(rings[-1])
    me = bpy.data.meshes.new("tube"); bm.to_mesh(me); bm.free(); return obj("tube", me, mat, (x, y, 0))
tube(-6, D + 12, 1.7, 34, BRICK, 1.1); tube(52, -19, 5, 9, STEEL); tube(54, -5, 5, 9, STEEL); tube(47, 21, 1.1, 27, BRICK, .8)
box((W + 1, -60, -.2), (90, 60, -.02), ASPHALT, 6, False, skip="z-x-x+y-y+")

# ───────────── Conteneurs ─────────────
def container(x, y, rot, col, z=0.0, open_end=False):
    L, w, h = 6.06, 1.22, 2.59; m = CONT[col]; loc = (x, y, z); r = math.radians(rot)
    kw = dict(collide=False, loc=loc, rot=r, step=0.5)
    if open_end:
        t = .07
        box((-L / 2, -w, .12), (L / 2, -w + t, h - .1), m, **kw); box((-L / 2, w - t, .12), (L / 2, w, h - .1), m, **kw); box((-L / 2, -w, h - .12), (L / 2, w, h), m, **kw); box((-L / 2, -w, .05), (L / 2, w, .14), PLATE, **kw)
        solid((-L / 2, -w, 0), (L / 2, -w + .1, h), loc, r); solid((-L / 2, w - .1, 0), (L / 2, w, h), loc, r); solid((-L / 2, -w, h - .15), (L / 2, w, h), loc, r)
        for s in (-1, 1):  # portes rabattues sur les flancs
            box((L / 2, s * (w + .04) - .03, .12), (L / 2 + 1.2, s * (w + .04) + .03, h - .1), m, **kw); solid((L / 2, s * (w + .04) - .05, 0), (L / 2 + 1.2, s * (w + .04) + .05, h), loc, r)
    else:
        box((-L / 2 + .05, -w + .04, .1), (L / 2 - .05, w - .04, h - .06), m, **kw); solid((-L / 2, -w, 0), (L / 2, w, h), loc, r)
        for yy in (-.62, -.2, .2, .62): box((L / 2 - .05, yy - .02, .2), (L / 2 + .02, yy + .02, h - .2), STEEL, **kw)
    for sx in (-1, 1):
        for sy in (-1, 1): box((sx * (L / 2 - .08) - .08, sy * (w - .08) - .08, 0), (sx * (L / 2 - .08) + .08, sy * (w - .08) + .08, h), m, **kw)
        for zz in (0, h - .14): box((sx * (L / 2 - .07) - .07, -w, zz), (sx * (L / 2 - .07) + .07, w, zz + .14), m, **kw)
    for sy in (-1, 1):
        for zz in (0, h - .14): box((-L / 2, sy * (w - .06) - .06, zz), (L / 2, sy * (w - .06) + .06, zz + .14), m, **kw)
container(-3, 14.5, 0, "blue"); container(-2.6, 14.7, 1.5, "red", 2.6); container(4.6, 12.2, 90, "green")
container(-4.5, -13.5, 90, "sand"); container(1.6, -16.6, 4, "green", 0, True); container(-4.4, -13.2, 92, "blue", 2.6)
container(17.5, 9, 90, "red", 0, True); container(20.4, 9.3, 91, "sand"); container(20.2, 9, 88, "green", 2.6)
container(16, -9.5, 0, "blue"); container(15.6, -12.2, -2, "red"); container(16, -11, 3, "sand", 2.6)
container(5.5, -.5, 38, "green"); container(27.8, -19.2, 90, "blue", 0, True); container(-10.2, 20.5, 0, "sand")

# ───────────── Accessoires ─────────────
def barrel(x, y, kind="Barrel_01"):
    prop(kind, x, y, random.random() * 360, None, 900, 0.0 if x > -14 or abs(y) > 11 else .03)
def redbarrel(x, y): barrels.append([x, y, 0.0 if x > -14 or abs(y) > 11 else .03])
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
for x, y, r in [(-21.2, -9.8, 180), (-23, -9.8, 180), (-30.9, 1, 90)]: prop("steel_frame_shelves_01", x, y, r, None, 2200, .03, 1.15)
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
lamps = []
for x, y, r in [(-10.5, 7.2, 210), (13.8, -2.6, 60), (4.2, 20.6, 160), (-24.6, -4.6, 40)]:
    prop("flood_lights", x, y, r, ["flood_lights_standing_double_b_*"], 5200, 0 if x > -14 else .03, 1.25, False); solid((-.3, -.3, 0), (.3, .3, 1.8), (x, y, 0)); lamps.append((x, y, r))
for x in (-27.5, -18.5):
    for y in (-5.6, 5.6): prop("caged_hanging_light", x, y, 90, None, 1600, H - 1.25, 1, False)
g = random.Random(3)
for _ in range(150):  # herbes folles au pied des murs
    s = g.random()
    x, y = (g.uniform(-13, 31), D - g.uniform(.1, .5)) if s < .4 else (g.uniform(-13, 31), -D + g.uniform(.1, .5)) if s < .75 else (W - g.uniform(.1, .5), g.uniform(-24, 24))
    prop("weed_plant_02", x, y, g.random() * 360, ["weed_plant_02_" + g.choice("abc") + "*"], 380, 0, g.uniform(1.1, 2.4), False)

stat = {}
for o in level.objects: stat[o.name.split(".")[0]] = stat.get(o.name.split(".")[0], 0) + sum(len(p.vertices) - 2 for p in o.data.polygons)
print("TRIANGLES", sum(stat.values()), sorted(stat.items(), key=lambda k: -k[1])[:30])
print("PLACÉ", len(level.objects), "objets,", len(colliders), "collisions")

# ───────────── Fusion par matériau ─────────────
bpy.ops.object.select_all(action="DESELECT")
for m in bpy.data.materials:
    if m.name.startswith("modular_factory_facade_windows_glass"):
        b = m.node_tree.nodes["Principled BSDF"]
        for k in ("Base Color", "Alpha", "Transmission Weight", "Roughness", "Metallic"):
            for l in list(b.inputs[k].links): m.node_tree.links.remove(l)
        b.inputs["Base Color"].default_value = (.018, .02, .024, 1); b.inputs["Alpha"].default_value = 1; b.inputs["Transmission Weight"].default_value = 0; b.inputs["Roughness"].default_value = .12; b.inputs["Metallic"].default_value = 0
for o in level.objects:
    o.data = o.data.copy() if o.data.users > 1 else o.data
    for a in [a.name for a in o.data.color_attributes]: o.data.color_attributes.remove(o.data.color_attributes[a])
    if o.data.uv_layers: o.data.uv_layers[0].name = "UVMap"
    o.select_set(True)
bpy.context.view_layer.objects.active = level.objects[0]
bpy.ops.object.join()
allobj = bpy.context.view_layer.objects.active
me = allobj.data
print("SOMMETS", len(me.vertices), "FACES", len(me.polygons), "MATÉRIAUX", len(me.materials))
# Certains matériaux importés portent des noms dupliqués après chargement : on retire les vides.
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

# ───────────── Éclairage ─────────────
SUN = Vector((0.80, -0.42, 0.40)).normalized()  # direction vers le soleil
wd = bpy.data.worlds.new("w"); scene.world = wd; wd.use_nodes = True
nt = wd.node_tree; env = nt.nodes.new("ShaderNodeTexEnvironment"); env.image = bpy.data.images.load(f"{SRC}/ph/freight_station.hdr")
mp = nt.nodes.new("ShaderNodeMapping"); tc = nt.nodes.new("ShaderNodeTexCoord"); nt.links.new(tc.outputs["Generated"], mp.inputs[0]); nt.links.new(mp.outputs[0], env.inputs[0])
px = np.array(env.image.pixels[:]).reshape(env.image.size[1], env.image.size[0], 4)[:, :, :3]
iy, ix = np.unravel_index(px.sum(2).argmax(), px.shape[:2]); az_img = -((ix + .5) / px.shape[1] - .5) * 2 * math.pi  # Blender : u=0.5 ↔ -Y... corrigé ci-dessous
dirs = Vector((math.sin((ix + .5) / px.shape[1] * 2 * math.pi - math.pi) * -1, -math.cos((ix + .5) / px.shape[1] * 2 * math.pi - math.pi) * -1, 0))
json.dump({"u": (ix + .5) / px.shape[1], "v": (iy + .5) / px.shape[0], "max": float(px.max())}, open(OUT + "/sky.json", "w"))
# équirectangulaire Blender : u = atan2(y,-x)/2π + 0.5
u = (ix + .5) / px.shape[1]; phi = (u - .5) * 2 * math.pi; img_dir = Vector((-math.cos(phi), math.sin(phi)))
want = math.atan2(SUN.y, SUN.x); have = math.atan2(img_dir.y, img_dir.x); mp.inputs["Rotation"].default_value = (0, 0, have - want)
rot_sky = want - have
clip = nt.nodes.new("ShaderNodeMix"); clip.data_type = "RGBA"; clip.blend_type = "DARKEN"; clip.inputs[0].default_value = 1; clip.inputs[7].default_value = (6, 6, 6, 1)
nt.links.new(env.outputs[0], clip.inputs[6]); nt.links.new(clip.outputs[2], nt.nodes["Background"].inputs[0]); nt.nodes["Background"].inputs[1].default_value = 1.0
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN")); sun.data.energy = 7.0; sun.data.color = (1, .74, .48); sun.data.angle = .02; sun.rotation_euler = SUN.to_track_quat("Z", "Y").to_euler(); scene.collection.objects.link(sun)
for x, y, r in lamps:
    a = math.radians(r); l = bpy.data.objects.new("l", bpy.data.lights.new("l", "SPOT")); l.data.energy = 260; l.data.color = (1, .86, .64); l.data.spot_size = 2.2; l.data.spot_blend = 1; l.data.shadow_soft_size = .15
    l.location = (x, y, 2.15); d = Vector((math.sin(a), -math.cos(a), -.35)); l.rotation_euler = d.to_track_quat("-Z", "Y").to_euler(); scene.collection.objects.link(l); l.location += d * .35
for x in (-27.5, -18.5):
    for y in (-5.6, 5.6):
        l = bpy.data.objects.new("l", bpy.data.lights.new("l", "POINT")); l.data.energy = 130; l.data.color = (1, .8, .52); l.data.shadow_soft_size = .1; l.location = (x, y, H - 1.6); scene.collection.objects.link(l)

me.color_attributes.new("light", "FLOAT_COLOR", "POINT"); me.color_attributes.active_color_index = 0; me.color_attributes.render_color_index = 0
scene.render.engine = "CYCLES"; scene.cycles.samples = SAMPLES; scene.cycles.max_bounces = 5; scene.cycles.diffuse_bounces = 4
scene.cycles.use_adaptive_sampling = False
bk = scene.render.bake; bk.target = "VERTEX_COLORS"; bk.use_pass_color = False; bk.margin = 0
def bake(direct, indirect):
    bk.use_pass_direct = direct; bk.use_pass_indirect = indirect
    bpy.ops.object.bake(type="DIFFUSE", pass_filter={k for k, v in (("DIRECT", direct), ("INDIRECT", indirect)) if v}, use_clear=True, target="VERTEX_COLORS")
    a = np.empty(len(me.vertices) * 4, "f"); me.color_attributes["light"].data.foreach_get("color", a); return a.reshape(-1, 4)[:, :3].copy()
if SAMPLES > 0:
    ind = bake(False, True)
    sun.hide_render = True
    ind += bake(True, False)
    sun.hide_render = False
    # Léger lissage le long des arêtes pour retirer le bruit, puis racine carrée pour tenir sur 8 bits.
    e = np.empty(len(me.edges) * 2, "i"); me.edges.foreach_get("vertices", e); e = e.reshape(-1, 2)
    for _ in range(2):
        acc = ind * 2.0; w = np.full((len(ind), 1), 2.0)
        lit = (ind.sum(1) > 1e-4)
        for a, b in ((0, 1), (1, 0)):
            ok = lit[e[:, b]]; np.add.at(acc, e[ok, a], ind[e[ok, b]]); np.add.at(w, e[ok, a], 1)
        ind = acc / w
    print("LUMIÈRE moy", ind.mean(0), "p99", np.percentile(ind, 99, axis=0))
    enc = np.sqrt(np.clip(ind / 4.0, 0, 1)); out = np.ones((len(enc), 4), "f"); out[:, :3] = enc
    me.color_attributes["light"].data.foreach_set("color", out.ravel())

# Rendus de contrôle.
if os.environ.get("SHOTS"):
    scene.cycles.samples = 10; scene.cycles.use_denoising = True; scene.render.resolution_x = 800; scene.render.resolution_y = 450; scene.view_settings.view_transform = "AgX"
    cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); cam.data.lens = 22; scene.collection.objects.link(cam); scene.camera = cam
    for i, (p, t) in enumerate([((-11, -1, 1.7), (12, 3, 2)), ((-17, -9, 1.7), (-26, 6, 2.5)), ((29, 18, 1.7), (-5, -8, 2)), ((8, -22, 1.7), (-8, 20, 4)), ((0, 0, 75), (0, .1, 0))]):
        cam.location = p; cam.rotation_euler = (Vector(t) - Vector(p)).to_track_quat("-Z", "Y").to_euler(); scene.render.filepath = f"{OUT}/shot{i}.png"; bpy.ops.render.render(write_still=True)

# ───────────── Export ─────────────
allobj.name = "level"
bpy.ops.object.select_all(action="DESELECT"); allobj.select_set(True); bpy.context.view_layer.objects.active = allobj
if not os.environ.get("JSON"): bpy.ops.export_scene.gltf(filepath=OUT + "/level_raw.glb", use_selection=True, export_apply=False, export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_yup=True, export_image_format="AUTO", export_animations=False)
j = lambda v: [round(float(x), 3) for x in v]
json.dump({
    "half": [W, D],
    "boxes": [j((c[0], c[2], -c[1], c[3], c[5], c[4], c[6])) for c in colliders],
    "barrels": [j((b[0], b[2], -b[1])) for b in barrels],
    "sun": j((SUN.x, SUN.z, -SUN.y)), "skyRotation": round(float(rot_sky), 4),
    "lamps": [j((x, 2.1, -y, r)) for x, y, r in lamps],
}, open(OUT + "/level.json", "w"))
print("FINI")
