"""Atelier commun à toutes les cartes : matériaux répétés, boîtes dépliées, objets scannés, éclairage indirect, export.
Usage : python map.py <dossier d'assets> <sortie> <carte> [échantillons]   (voir maps/)"""
import bpy, bmesh, json, math, os, random, sys
import numpy as np
from mathutils import Matrix, Vector, Euler, noise

SRC, OUT, MAP = sys.argv[1:4]
SAMPLES = int(sys.argv[4]) if len(sys.argv) > 4 else 256
HERE = os.path.dirname(os.path.abspath(__file__))
random.seed(7)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
W, D = 32.0, 25.0  # demi-dimensions de la carte, redéfinies par chacune
colliders = []   # [cx, cy, cz, hx, hy, hz, lacet] en repère Blender
barrels = []; spots = {}; doors = []; lamps = []; glow = []; ROOF = 0
lib = {}
level = bpy.data.collections.new("level"); scene.collection.children.link(level)
SUN = Vector((0.80, -0.42, 0.40)).normalized(); SUNLIGHT = (7.0, (1, .74, .48)); SKY = ("freight_station", 1.0); CLIP = 6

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

# ───────────── Façades modulaires ─────────────
F = "modular_factory_facade"
slimmed = {}
def family(f):
    """Choisit la famille de façades et raccourcit les noms de ses modules."""
    global F
    F = f; load(F)
    if any(k.startswith(F + "_") for k in lib[F]): lib[F] = {k.replace(F + "_", ""): v for k, v in lib[F].items()}

def slim(name):
    """Version allégée d'un module : la façade n'est vue que de loin."""
    if F + name in slimmed: return slimmed[F + name]
    me = load(F)[name]; n = sum(len(p.vertices) - 2 for p in me.polygons); goal = {"wall": .2, "window": .38, "door": .4, "crown": .5, "dado": .5}.get(name.split("_")[0], .6)
    if "urban" in F: goal = {"wall": .07 if "standard" not in name else .012, "window": .19, "door": .3, "crown": .16}.get(name.split("_")[0], .6)
    if n > 60:
        o = bpy.data.objects.new("t", me); scene.collection.objects.link(o)
        o.modifiers.new("w", "WELD").merge_threshold = .0004; o.modifiers.new("d", "DECIMATE").ratio = goal
        me = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get())); bpy.data.objects.remove(o)
    slimmed[F + name] = me; return me

def piece(name, x, z, frame, mirror=False):
    me = slim(name).copy(); lo, hi = bounds(load(F)[name])
    ref = load(F).get("wall_" + name) if name.startswith(("door", "window")) else None
    if ref: lo = bounds(ref)[0]
    ox = math.floor(lo[0] + 0.75)
    base = {"dado": -1, "cornice01": 6, "cornice02": 5, "cornice03": 4, "crown": 7 if "factory" in F else 4, "cornice": 3.4, "base": -2}.get(name.split("_")[0])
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
CONT = {}
def containers():
    CONT.update({k: tiled("container_" + k, "container_" + k, 2.45) for k in ("green", "red", "blue", "sand")})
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
def barrel(x, y, kind="Barrel_01"):
    prop(kind, x, y, random.random() * 360, None, 900, floor_z(x, y))
def redbarrel(x, y): barrels.append([x, y, floor_z(x, y)])
def floor_z(x, y): return 0.0
def spot(name, x, y, look=0, use=None, cache=None, hostage=None):
    """Repère nommé. `look` : cap en degrés (0 = nord, vers +Y) ; les variantes précisent où poser terminal, cache et otage."""
    spots[name] = (x, y, look)
    for k, v in (("use", use), ("cache", cache), ("hostage", hostage)):
        if v: spots[f"{name}_{k}"] = (*v, 0) if len(v) < 3 else v
def wall(a, b, h, holes=(), out=None, inn=None, t=.24, z=0, step=.8, side=1, trim=None):
    """Mur droit de a à b, percé de trous (début, largeur, bas, haut). `side` : +1 si l'intérieur est à gauche du sens a→b."""
    a, b = Vector(a), Vector(b); L = (b - a).length; r = math.atan2(b.y - a.y, b.x - a.x); loc = (a.x, a.y, z); inn = inn or out
    def seg(x0, x1, z0, z1):
        if x1 - x0 < .01 or z1 - z0 < .01: return
        lo, hi = (0, t / 2) if side > 0 else (-t / 2, 0)
        box((x0, lo, z0), (x1, hi, z1), inn, step, False, loc, r); box((x0, -hi, z0), (x1, -lo, z1), out, step, False, loc, r); solid((x0, -t / 2, z0), (x1, t / 2, z1), loc, r)
    x = 0
    for s, w, z0, z1 in sorted(holes):
        seg(x, s, 0, h); seg(s, s + w, 0, z0); seg(s, s + w, z1, h); x = s + w
        if trim:
            e = t / 2 + .03
            for p, q in (((s - .06, -e, z0), (s + .03, e, z1 + .05)), ((s + w - .03, -e, z0), (s + w + .06, e, z1 + .05)), ((s - .06, -e, z1 - .03), (s + w + .06, e, z1 + .06))): box(p, q, trim, 1, False, loc, r)
            if z0 > .3: box((s - .09, -e - .05, z0 - .05), (s + w + .09, e + .05, z0 + .02), trim, 1, False, loc, r)
    seg(x, L, 0, h)
def door(id, x, y, w, h, rot, mat, frame, locked=False, axis=1):
    """Porte coulissante : panneau séparé, animé en jeu ; elle glisse dans le mur."""
    r = math.radians(rot); o = box((-w / 2, -.06, .03), (w / 2, .06, h), mat, .6, False, (x, y, 0), r); o.name = f"door_{id}"
    doors.append({"id": id, "o": o, "c": [x, y, h / 2, w / 2, .06, h / 2, r], "slide": (math.cos(r) * w * .96 * axis, math.sin(r) * w * .96 * axis, 0), "locked": locked})
    if frame:
        for p, q in (((-w / 2 - .14, -.2, 0), (-w / 2, .2, h + .14)), ((w / 2, -.2, 0), (w / 2 + .14, .2, h + .14)), ((-w / 2, -.2, h), (w / 2, .2, h + .14))): box(p, q, frame, .6, False, (x, y, 0), r)
        solid((-w / 2 - .14, -.2, 0), (-w / 2, .2, h), (x, y, 0), r); solid((w / 2, -.2, 0), (w / 2 + .14, .2, h), (x, y, 0), r)
def row(a, b, floors, seed, ground=None, tint=None, kinds=("large", "double", "small"), z0=0):
    """Rangée de façades urbaines de a à b (l'extérieur est à droite du sens de marche)."""
    r = random.Random(seed); a, b = Vector(a), Vector(b); n = round((b - a).length / 3); fr = Matrix.Translation((a.x, a.y, 0)) @ Matrix.Rotation(math.atan2(b.y - a.y, b.x - a.x), 4, "Z") @ Matrix.Diagonal(((b - a).length / n / 3, 1, 1, 1)); made = []
    pick = [r.choice(kinds) for _ in range(floors)]
    for f in range(z0, floors):
        for i in range(n):
            if f == 0:
                g = ground[i % len(ground)] if ground else r.choice(["standard", "door_centered_small_01", "standard", "window_centered_small_02", "door_centered_large_01"])
                if g == "standard": made.append(piece("wall_standard_standard_01", i * 3, 0, fr)); made.append(piece("dado_standard_standard_01", i * 3, 0, fr)); continue
            else: g = f"window_centered_{pick[f]}_0{1 + (f * 7 + seed) % 2 if f < floors - 1 or floors < 4 else 3}"
            made.append(piece("wall_" + g, i * 3, f * 3, fr)); made.append(piece(g, i * 3, f * 3, fr))
            if f == 0: made.append(piece("dado_standard_standard_01" if g.startswith("window") else "dado_" + g, i * 3, 0, fr))
    for i in range(n): made.append(piece("cornice_standard_standard_01", i * 3, floors * 3 - 3 if False else 2.85, fr)); made.append(piece("crown_standard_standard_01", i * 3, floors * 3, fr))
    if tint:
        for o in made:
            for k, m in enumerate(o.data.materials):
                if m.name.split(".")[0].endswith("_plaster"): o.data.materials[k] = tinted(m, tint)
    return made
tints = {}
def tinted(m, c):
    if (m.name, c) in tints: return tints[m.name, c]
    q = m.copy(); q.name = m.name.split(".")[0] + "_" + "".join("%02x" % int(v * 255) for v in c); n, l = q.node_tree.nodes, q.node_tree.links; b = n["Principled BSDF"].inputs["Base Color"]
    src = b.links[0].from_socket
    if "gris" not in tints:  # le crépi d'origine est ocre : on le grise une fois pour pouvoir le teinter
        g = src.node.image.copy(); a = np.array(g.pixels[:], "f").reshape(-1, 4); y = a[:, :3] @ np.array([.35, .5, .15], "f"); y *= .62 / y.mean(); a[:, :3] = np.clip(a[:, :3] * .0 + y[:, None], 0, 1); g.name = "plaster_grey"; g.pixels[:] = a.ravel(); g.pack(); tints["gris"] = g
    src.node.image = tints["gris"]; mix = n.new("ShaderNodeMix"); mix.data_type = "RGBA"; mix.blend_type = "MULTIPLY"; mix.inputs[0].default_value = 1; mix.inputs[7].default_value = (*c, 1); l.new(src, mix.inputs[6]); l.new(mix.outputs[2], b); tints[m.name, c] = q; return q
def house(x0, y0, x1, y1, holes, out, inn, floor, ceil, trim, h=3.0, t=.26):
    """Rez-de-chaussée visitable. `holes` : ouvertures par côté (S, E, N, O) dans le sens du tour ; l'étage est posé par `row`."""
    P = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    for i, k in enumerate("SENO"): wall(P[i], P[(i + 1) % 4], h, holes.get(k, ()), out, inn, t, trim=trim)
    box((x0, y0, -.3), (x1, y1, .03), floor, .5, False, skip="z-"); box((x0, y0, h - .1), (x1, y1, h + .1), ceil, .9, False); solid((x0, y0, h - .1), (x1, y1, h + 6))
def noisy(o, amp, freq, seed=0, keep=None):
    """Déforme un maillage : roches et parois."""
    me = o.data
    for v in me.vertices:
        if keep and keep(v.co): continue
        p = Vector(v.co) * freq + Vector((seed, seed * .7, 0)); v.co += Vector((noise.noise(p), noise.noise(p + Vector((9, 3, 5))), noise.noise(p + Vector((2, 8, 1))) * .6)) * amp + Vector((noise.noise(p * 3.1), noise.noise(p * 3.1 + Vector((4, 4, 4))), 0)) * amp * .35
    for p in me.polygons: p.use_smooth = True
def shelf(x, y, rot, z=.03): return prop("steel_frame_shelves_01", x, y, rot, None, 1600, z, .115)
def terminal(x, y, rot=0, z=0):
    """Bureau et ordinateur : point d'action « données »."""
    a = math.radians(rot); prop("metal_office_desk", x, y, rot, None, 2600, z); prop("classic_laptop", x, y, rot + 180, None, 1700, z + .79, .7, False)
def emissive(name, color, k):
    m = bpy.data.materials.new(name); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"]; b.inputs["Base Color"].default_value = (*color, 1); b.inputs["Emission Color"].default_value = (*color, 1); b.inputs["Emission Strength"].default_value = k; m["size"] = 1.0; return m

def finish():
    exec(compile(FINISH, "finish", "exec"), globals())
FINISH = r"""
doorobj = [d["o"] for d in doors]
for o in doorobj: level.objects.unlink(o); scene.collection.objects.link(o); o.hide_render = True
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
wd = bpy.data.worlds.new("w"); scene.world = wd; wd.use_nodes = True
nt = wd.node_tree; env = nt.nodes.new("ShaderNodeTexEnvironment"); env.image = bpy.data.images.load(f"{SRC}/ph/{SKY[0]}.hdr")
mp = nt.nodes.new("ShaderNodeMapping"); tc = nt.nodes.new("ShaderNodeTexCoord"); nt.links.new(tc.outputs["Generated"], mp.inputs[0]); nt.links.new(mp.outputs[0], env.inputs[0])
px = np.array(env.image.pixels[:]).reshape(env.image.size[1], env.image.size[0], 4)[:, :, :3]
iy, ix = np.unravel_index(px.sum(2).argmax(), px.shape[:2]); az_img = -((ix + .5) / px.shape[1] - .5) * 2 * math.pi  # Blender : u=0.5 ↔ -Y... corrigé ci-dessous
dirs = Vector((math.sin((ix + .5) / px.shape[1] * 2 * math.pi - math.pi) * -1, -math.cos((ix + .5) / px.shape[1] * 2 * math.pi - math.pi) * -1, 0))
if MAP == "depot": json.dump({"u": (ix + .5) / px.shape[1], "v": (iy + .5) / px.shape[0], "max": float(px.max())}, open(OUT + "/sky.json", "w"))
# équirectangulaire Blender : u = atan2(y,-x)/2π + 0.5
u = (ix + .5) / px.shape[1]; phi = (u - .5) * 2 * math.pi; img_dir = Vector((-math.cos(phi), math.sin(phi)))
want = math.atan2(SUN.y, SUN.x); have = math.atan2(img_dir.y, img_dir.x); mp.inputs["Rotation"].default_value = (0, 0, have - want)
rot_sky = want - have
clip = nt.nodes.new("ShaderNodeMix"); clip.data_type = "RGBA"; clip.blend_type = "DARKEN"; clip.inputs[0].default_value = 1; clip.inputs[7].default_value = (CLIP, CLIP, CLIP, 1)
nt.links.new(env.outputs[0], clip.inputs[6]); nt.links.new(clip.outputs[2], nt.nodes["Background"].inputs[0]); nt.nodes["Background"].inputs[1].default_value = SKY[1]
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN")); sun.data.energy = SUNLIGHT[0]; sun.data.color = SUNLIGHT[1]; sun.data.angle = .02; sun.rotation_euler = SUN.to_track_quat("Z", "Y").to_euler(); scene.collection.objects.link(sun)
for x, y, r in lamps:
    a = math.radians(r); l = bpy.data.objects.new("l", bpy.data.lights.new("l", "SPOT")); l.data.energy = 260; l.data.color = (1, .86, .64); l.data.spot_size = 2.2; l.data.spot_blend = 1; l.data.shadow_soft_size = .15
    l.location = (x, y, 2.15); d = Vector((math.sin(a), -math.cos(a), -.35)); l.rotation_euler = d.to_track_quat("-Z", "Y").to_euler(); scene.collection.objects.link(l); l.location += d * .35
for x, y, z, watt, color in glow:
    l = bpy.data.objects.new("l", bpy.data.lights.new("l", "POINT")); l.data.energy = watt; l.data.color = color; l.data.shadow_soft_size = .12; l.location = (x, y, z); scene.collection.objects.link(l)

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
    scene.cycles.samples = 6; only = os.environ["SHOTS"]; scene.cycles.use_denoising = True; scene.render.resolution_x = 640; scene.render.resolution_y = 360; scene.view_settings.view_transform = "AgX"
    cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); cam.data.lens = 22; scene.collection.objects.link(cam); scene.camera = cam
    for i, (p, t) in enumerate(VIEWS):
        if only != "all" and str(i) not in only: continue
        cam.location = p; cam.rotation_euler = (Vector(t) - Vector(p)).to_track_quat("-Z", "Y").to_euler(); scene.render.filepath = f"{OUT}/{MAP}_{i}.png"; bpy.ops.render.render(write_still=True)

# ───────────── Export ─────────────
allobj.name = "level"
bpy.ops.object.select_all(action="DESELECT"); allobj.select_set(True); [o.select_set(True) for o in doorobj]; bpy.context.view_layer.objects.active = allobj
if not os.environ.get("JSON"): bpy.ops.export_scene.gltf(filepath=f"{OUT}/{MAP}_raw.glb", use_selection=True, export_apply=False, export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_yup=True, export_image_format="AUTO", export_animations=False)
j = lambda v: [round(float(x), 3) for x in v]
json.dump({
    "half": [W, D],
    "boxes": [j((c[0], c[2], -c[1], c[3], c[5], c[4], c[6])) for c in colliders],
    "barrels": [j((b[0], b[2], -b[1])) for b in barrels],
    "sun": j((SUN.x, SUN.z, -SUN.y)), "skyRotation": round(float(rot_sky), 4),
    "spots": {k: j((v[0], -v[1], math.radians(v[2]))) for k, v in spots.items()},
    "doors": [{"id": d["id"], "box": j((d["c"][0], d["c"][2], -d["c"][1], d["c"][3], d["c"][5], d["c"][4], d["c"][6])), "slide": j((d["slide"][0], d["slide"][2], -d["slide"][1])), **({"locked": True} if d["locked"] else {})} for d in doors], "roof": ROOF,
    "lamps": [j((x, 2.1, -y, r)) for x, y, r in lamps],
}, open(f"{OUT}/{MAP}.json", "w"))
print("FINI")
"""
