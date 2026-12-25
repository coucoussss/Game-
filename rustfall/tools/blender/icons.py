"""Icônes du jeu : petits objets photographiés en studio, sur fond transparent.
Usage : python icons.py <assets> <sortie> [icônes,…]"""
import bpy, bmesh, math, os, random, sys
from mathutils import Matrix, Vector
SRC, OUT = sys.argv[1:3]; ONLY = sys.argv[3].split(",") if len(sys.argv) > 3 else None
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene; X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1)); T = Matrix.Translation; rad = math.radians
def R(a, ax): return Matrix.Rotation(rad(a), 4, ax)
def fresh():
    for o in list(bpy.data.objects): bpy.data.objects.remove(o)
    for a in list(bpy.data.actions): bpy.data.actions.remove(a)

# ───────────── Matières ─────────────
def mat(name, color, rough=.4, metal=0., glow=0., bump=0., trans=0., alpha=1., scale=40):
    m = bpy.data.materials.get(name)
    if m: return m
    m = bpy.data.materials.new(name); m.use_nodes = True; n, l = m.node_tree.nodes, m.node_tree.links; b = n["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1); b.inputs["Roughness"].default_value = rough; b.inputs["Metallic"].default_value = metal; b.inputs["Transmission Weight"].default_value = trans; b.inputs["Alpha"].default_value = alpha
    if glow: b.inputs["Emission Color"].default_value = (*color, 1); b.inputs["Emission Strength"].default_value = glow
    if bump:  # Usure : le grain agit sur le relief, la rugosité et un peu la couleur.
        c = n.new("ShaderNodeTexCoord"); t = n.new("ShaderNodeTexNoise"); t.inputs["Scale"].default_value = scale; t.inputs["Detail"].default_value = 6; l.new(c.outputs["Object"], t.inputs["Vector"])
        k = n.new("ShaderNodeBump"); k.inputs["Strength"].default_value = bump; k.inputs["Distance"].default_value = .01; l.new(t.outputs[0], k.inputs["Height"]); l.new(k.outputs[0], b.inputs["Normal"])
        r = n.new("ShaderNodeMapRange"); r.inputs[1].default_value = .35; r.inputs[2].default_value = .7; r.inputs[3].default_value = max(.05, rough - .18); r.inputs[4].default_value = min(1, rough + .2); l.new(t.outputs[0], r.inputs[0]); l.new(r.outputs[0], b.inputs["Roughness"])
        x = n.new("ShaderNodeMix"); x.data_type = "RGBA"; x.inputs[6].default_value = (*[v * .72 for v in color], 1); x.inputs[7].default_value = (*[min(1, v * 1.12) for v in color], 1); l.new(r.outputs[0], x.inputs[0]); l.new(x.outputs[2], b.inputs["Base Color"])
    return m
BRASS = lambda: mat("brass", (.80, .52, .17), .24, 1, bump=.05); COPPER = lambda: mat("copper", (.78, .33, .16), .26, 1, bump=.05); LEAD = lambda: mat("lead", (.22, .22, .24), .45, 1)
STEEL = lambda: mat("steel", (.50, .53, .56), .34, 1, bump=.25, scale=14); DARK = lambda: mat("dark", (.035, .038, .042), .42, .5, bump=.12); BLACK = lambda: mat("black", (.012, .012, .014), .55)
ORANGE = lambda: mat("orange", (1, .27, .03), .35, glow=.55); RED = lambda: mat("red", (.95, .05, .02), .4, glow=1.1); GREEN = lambda: mat("green", (.10, .62, .16), .4, glow=.35); WHITE = lambda: mat("white", (.86, .86, .84), .45); ARC = lambda: mat("arc", (.06, .42, 1), .4, glow=2.4)
OLIVE = lambda: mat("olive", (.17, .19, .09), .8, bump=.5, scale=60); TAN = lambda: mat("tan", (.52, .40, .24), .85, bump=.5, scale=60)

# ───────────── Formes ─────────────
def mesh(name, verts, faces, m, smooth=None):
    me = bpy.data.meshes.new(name); me.from_pydata(verts, [], faces); o = bpy.data.objects.new(name, me); scene.collection.objects.link(o); me.materials.append(m); me.update()
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(me); bm.free()
    if smooth: me.shade_smooth(); s = o.modifiers.new("e", "EDGE_SPLIT"); s.split_angle = rad(smooth)
    return o
def put(o, *ms):
    for q in ms: o.matrix_world = q @ o.matrix_world
    return o
def group(objs, m): [put(o, m) for o in objs]; return objs
def lathe(prof, m, seg=64, smooth=35, name="l"):
    """Révolution autour de Z d'un profil (rayon, hauteur)."""
    v = [(r * math.cos(2 * math.pi * i / seg), r * math.sin(2 * math.pi * i / seg), z) for r, z in prof for i in range(seg)]; f = [(k * seg + i, k * seg + (i + 1) % seg, (k + 1) * seg + (i + 1) % seg, (k + 1) * seg + i) for k in range(len(prof) - 1) for i in range(seg)]
    loop = prof[0] == prof[-1]  # profil fermé : un anneau, sans fond
    if prof[0][0] > 1e-6 and not loop: f.append(tuple(range(seg))[::-1])
    if prof[-1][0] > 1e-6 and not loop: f.append(tuple((len(prof) - 1) * seg + i for i in range(seg)))
    return mesh(name, v, f, m, smooth)
def bevel(o, w, n=3): b = o.modifiers.new("b", "BEVEL"); b.width = w; b.segments = n; b.limit_method = "ANGLE"; o.data.shade_smooth(); s = o.modifiers.new("n", "WEIGHTED_NORMAL"); s.keep_sharp = True; return o
def cube(size, at, m, w=.01, n=3):
    a, b, c = (s / 2 for s in size); v = [(x * a, y * b, z * c) for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]
    o = mesh("c", v, [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)], m); o.matrix_world = T(at); return bevel(o, w, n) if w else o
def plate(pts, h, m, w=.02, holes=(), n=3):
    """Contour 2D (plan XZ) extrudé selon Y, bords arrondis. `holes` : contours percés."""
    c = bpy.data.curves.new("p", "CURVE"); c.dimensions = "2D"; c.fill_mode = "BOTH"; c.extrude = h / 2 - w; c.bevel_depth = w; c.bevel_resolution = n
    for q in (pts, *holes):
        s = c.splines.new("POLY"); s.points.add(len(q) - 1); s.use_cyclic_u = True
        for a, b in zip(s.points, q): a.co = (*b, 0, 1)
    o = bpy.data.objects.new("p", c); scene.collection.objects.link(o); c.materials.append(m); o.matrix_world = R(90, "X"); return o
def tube(pts, r, m, cyclic=False, smooth=True):
    c = bpy.data.curves.new("t", "CURVE"); c.dimensions = "3D"; c.bevel_depth = r; c.bevel_resolution = 5; c.use_fill_caps = True
    s = c.splines.new("NURBS" if smooth else "POLY"); s.points.add(len(pts) - 1); s.use_cyclic_u = cyclic
    for a, b in zip(s.points, pts): a.co = (*b, 1)
    if smooth: s.use_endpoint_u = True; s.order_u = 3
    o = bpy.data.objects.new("t", c); scene.collection.objects.link(o); c.materials.append(m); return o
def ring(r, w, m, a0=0, a1=360, n=72): return tube([(r * math.cos(rad(a0 + (a1 - a0) * i / n)), 0, r * math.sin(rad(a0 + (a1 - a0) * i / n))) for i in range(n + (a1 - a0 < 360))], w, m, a1 - a0 >= 360, False)
def circ(r, n=40, x=0, z=0): return [(x + r * math.cos(2 * math.pi * i / n), z + r * math.sin(2 * math.pi * i / n)) for i in range(n)]
def text(s, size, m, h=.03, at=(0, 0, 0)):
    c = bpy.data.curves.new("x", "FONT"); c.body = s; c.size = size; c.extrude = h; c.bevel_depth = h * .3; c.align_x = "CENTER"; c.align_y = "CENTER"; c.offset = size * .012; o = bpy.data.objects.new("x", c); scene.collection.objects.link(o); c.materials.append(m); o.matrix_world = T(at) @ R(90, "X"); return o
def cross(s, m, h=.08, at=(0, 0, 0), k=.34):
    a, b = s / 2, s * k / 2; return put(plate([(-b, -a), (b, -a), (b, -b), (a, -b), (a, b), (b, b), (b, a), (-b, a), (-b, b), (-a, b), (-a, -b), (-b, -b)], h, m, min(.02, h * .3)), T(at))
def load(path, keep=None):
    old = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=path); new = [o for o in bpy.data.objects if o not in old]
    for o in new:
        if o.name.startswith("Icosphere") or o.type == "MESH" and keep and not keep(o.name): o.hide_render = True
    return new
def scan(n, keep=None): return load(f"{SRC}/ph/{n}/{n}.gltf", keep)
def card(tex, cell, size, at, glow=6.):
    """Flamme : une image de l'atlas des effets, collée face à l'appareil."""
    x, y, n = cell; m = bpy.data.materials.new("fx"); m.use_nodes = True; nd, l = m.node_tree.nodes, m.node_tree.links; nd.clear(); i = nd.new("ShaderNodeTexImage"); i.image = bpy.data.images.load(tex, check_existing=True); e = nd.new("ShaderNodeEmission"); e.inputs[1].default_value = glow; t = nd.new("ShaderNodeBsdfTransparent"); q = nd.new("ShaderNodeMixShader"); o_ = nd.new("ShaderNodeOutputMaterial")
    l.new(i.outputs[0], e.inputs[0]); l.new(i.outputs[1], q.inputs[0]); l.new(t.outputs[0], q.inputs[1]); l.new(e.outputs[0], q.inputs[2]); l.new(q.outputs[0], o_.inputs[0])
    s = size / 2; o = mesh("fx", [(-s, 0, -s), (s, 0, -s), (s, 0, s), (-s, 0, s)], [(0, 1, 2, 3)], m); u = o.data.uv_layers.new(); 
    for lp in o.data.loops: v = o.data.vertices[lp.vertex_index].co; u.data[lp.index].uv = ((x + v.x / size + .5) / n, 1 - (y + .5 - v.z / size) / n)
    o.matrix_world = T(at); return o
# ───────────── Objets ─────────────
def round_(tip="ball", s=1.):
    """Cartouche debout, haute d'environ 2,6."""
    case = lathe([(.0, 0), (.40, 0), (.43, .03), (.43, .12), (.35, .15), (.35, .20), (.42, .25), (.42, 1.45), (.31, 1.62), (.31, 1.86), (.29, 1.87)], BRASS())
    ball = {"ball": [(.29, 1.85), (.29, 2.02), (.25, 2.28), (.17, 2.50), (.07, 2.65), (0, 2.68)], "hollow": [(.29, 1.85), (.30, 2.05), (.285, 2.25), (.235, 2.42), (.195, 2.47), (.15, 2.46), (.10, 2.2), (0, 2.15)]}[tip if tip in ("ball", "hollow") else "ball"]
    b = lathe(ball, {"red": mat("redtip", (.85, .05, .03), .3)}.get(tip) or (DARK() if tip == "ap" else COPPER())); out = [case, b, lathe([(0, -.005), (.13, -.005), (.13, .01), (0, .01)], COPPER())]
    if tip == "hollow": out.append(lathe([(.0, 2.2), (.13, 2.32), (.155, 2.455)], BLACK()))
    return group(out, Matrix.Scale(s, 4))
def magazine():
    """Vrai chargeur de l'AK du jeu, avec deux cartouches engagées."""
    o = [q for q in load(f"{SRC}/guns/ak_raw.glb", lambda n: n.split(".")[0] == "mag") if q.type == "MESH" and not q.hide_render]
    group([q for q in o if not q.parent], Matrix.Scale(10, 4)); return o
def arrow_ring(r, w, m, a0, a1):
    e = rad(a1); d = Vector((-math.sin(e), 0, math.cos(e))); p = Vector((r * math.cos(e), 0, r * math.sin(e))); s = w * 3.1; n = Vector((math.cos(e), 0, math.sin(e)))
    q = [p + n * s, p - n * s, p + d * s * 1.5]; return [ring(r, w, m, a0, a1), plate([(v.x, v.z) for v in q], w * 2, m, w * .3)]
def arrow(m, h=1.6, w=.16, up=True):
    k = 1 if up else -1; a = plate([(-w, -h / 2 * k), (w, -h / 2 * k), (w, 0), (w * 2.7, 0), (0, h / 2 * k), (-w * 2.7, 0), (-w, 0)], .2, m, .04); return a
def glow_card(name, size, at, glow): return card(f"{OUT}/fx.png", {"boom": (1, 3, 4), "flash": (1, 1, 4)}[name], size, at, glow)
def pose(new, clip, t):
    """Fige un personnage sur une image de l'une de ses animations."""
    arm = next(o for o in new if o.type == "ARMATURE"); act = next(a for a in bpy.data.actions if a.name.split("_")[0].split(".")[0].lower() == clip); ad = arm.animation_data or arm.animation_data_create()
    for tr in list(ad.nla_tracks): ad.nla_tracks.remove(tr)
    ad.action = act
    if hasattr(ad, "action_slot") and act.slots: ad.action_slot = act.slots[0]
    f0, f1 = act.frame_range; scene.frame_set(round(f0 + (f1 - f0) * t))
    return arm
def man(clip, t, turn=0, cloth=(.17, .19, .10)):
    """Silhouette humaine du jeu en tenue de terrain, figée dans une pose."""
    new = load(f"{SRC}/rob/man2_raw.glb"); arm = pose(new, clip, t)
    for o in new:
        if o.type == "MESH" and ("suit" in o.name or "shoes" in o.name): o.data.materials.clear(); o.data.materials.append(OLIVE() if "suit" in o.name else DARK())
    arm.matrix_world = R(turn, "Z") @ arm.matrix_world; bpy.context.view_layer.update(); return new
HANDS = []
def hand(curls, thumb, wrist=(0, 0, 0), fingers=(0, 0, 1), palm=(0, -1, 0), elbow=(0, .05, -.4), spread=4):
    from hands import Hands
    if not HANDS: HANDS.append(Hands(BLEND))
    return HANDS[0].pose("R", wrist, Vector(fingers), Vector(palm), Vector(elbow), curls, thumb, spread, "hand", mat("glove", (.16, .15, .13), .6, bump=.6, scale=220), mat("sleeve", (.30, .31, .19), .9, bump=.5, scale=300))
BLEND = f"{SRC}/raw/fpsarms/FPS ARMS RIG 1.blend"

VIEW = {}   # icône → (direction de l'appareil, exposition)
def view(name, d, ev=0.): VIEW[name] = (d, ev)
def i_damage(): group(round_("hollow"), R(-28, "Y")); view("damage", (.15, -1, .42))
def i_rate():
    for k in range(4): group(round_(), T((k * .98 - 1.5, k * .05, 0)))
    for z in (.62, 1.12): 
        for k in range(4): put(cube((.96, .95, .3), (0, 0, 0), DARK(), .1), T((k * .98 - 1.5, k * .05, z)))
    group([o for o in bpy.data.objects], R(-32, "Y")); view("rate", (-.2, -1, .35))
def i_mag(): magazine(); view("mag", (1, -.55, .3), 1.7)
def i_reload():
    o = magazine(); bpy.context.view_layer.update(); view("reload", (1, -.25, .12), 1.3); ps = [q.matrix_world @ Vector(c) for q in o for c in q.bound_box]; lo = Vector(min(p[i] for p in ps) for i in range(3)); hi = Vector(max(p[i] for p in ps) for i in range(3)); c = (lo + hi) / 2; s = (hi - lo).length * .50
    group(arrow_ring(s, s * .085, ORANGE(), 110, -190), T(c) @ R(76, "Z"))
def robot_head():
    new = load(f"{SRC}/rob/shock_raw.glb", lambda n: "Body" in n); arm = next(o for o in new if o.type == "ARMATURE"); arm.data.pose_position = "REST"; bpy.context.view_layer.update(); b = next(b for b in arm.data.bones if b.name.lower().split(":")[-1] == "head"); h = arm.matrix_world @ b.head_local
    return h, new
def i_robot(): h, _ = robot_head(); view("robot", (-.45, -1, .1), 2.1); VIEW["robot"] += ((h - Z * .06, .37),)
def i_head():
    h, _ = robot_head(); c = h + Z * .06; view("head", (-.3, -1, .06), 2.); VIEW["head"] += ((c - Z * .03, .33),); d = Vector((-.3, -1, .06)).normalized(); q = d.to_track_quat("-Y", "Z").to_matrix().to_4x4()
    o = [ring(.19, .013, RED())] + [tube([(math.cos(a) * .15, 0, math.sin(a) * .15), (math.cos(a) * .245, 0, math.sin(a) * .245)], .011, RED(), smooth=False) for a in (0, math.pi / 2, math.pi, -math.pi / 2)]; group(o, T(c + d * .6) @ q)
def i_health(): [put(o, R(180, "Z")) for o in scan("medical_box") if not o.parent]; view("health", (-.25, -.75, 1.25), .9)
def i_regen():
    g = mat("serum", (.10, .95, .30), .15, glow=.8); G = mat("glass", (.85, .95, 1), .06, trans=.0, alpha=.28)
    o = [lathe([(0, 0), (.30, 0), (.30, 1.25), (0, 1.25)], g), lathe([(.36, -.12), (.36, 2.1), (.30, 2.1)], G), lathe([(0, 1.25), (.31, 1.25), (.31, 1.42), (0, 1.42)], BLACK()), lathe([(0, 1.42), (.09, 1.42), (.09, 2.65), (.34, 2.66), (.34, 2.76), (0, 2.76)], WHITE()), lathe([(.36, 2.02), (.60, 2.03), (.60, 2.13), (.34, 2.13)], WHITE()), lathe([(.36, -.1), (.36, -.2), (.13, -.32), (.13, -.55), (.03, -.58)], WHITE()), lathe([(.03, -.55), (.028, -1.5), (0, -1.6)], STEEL())]
    o += [put(cube((.24, .02, .035), (0, 0, 0), BLACK(), 0), T((.08, -.352, .15 + k * .3))) for k in range(5)]; group(o, R(-42, "Y")); view("regen", (0, -1, .25))
def i_speed():
    """Rangers lancées en pleine foulée : cuir modelé, semelle crantée, lacets, traînées de vitesse."""
    mb = bpy.data.metaballs.new("boot"); mb.resolution = mb.render_resolution = .045; o = bpy.data.objects.new("boot", mb); scene.collection.objects.link(o); mb.materials.append(mat("leather", (.13, .075, .04), .42, bump=.35, scale=9)); mb.threshold = .1
    for x, z, r, sx, sy, sz in ((-1.25, .30, .62, 1.0, .82, .62), (-.85, .38, .66, 1, .86, .72), (-.4, .50, .66, 1, .82, .85), (.05, .62, .68, 1, .80, 1), (.35, .45, .66, 1, .80, .9), (.25, 1.05, .66, .92, .80, 1), (.28, 1.5, .66, .92, .82, 1), (.30, 1.95, .68, .94, .84, 1), (.32, 2.3, .68, .96, .86, .8)):
        e = mb.elements.new(type="ELLIPSOID"); e.co = (x, 0, z); e.radius = r * 1.25; e.size_x, e.size_y, e.size_z = sx, sy, sz
    n = 40; out = []
    for k in range(n): t = 2 * math.pi * k / n; x = math.cos(t); out.append((x * 1.36 - .55, math.sin(t) * (.56 if x < 0 else .47) * (1 - .12 * math.exp(-((x - .1) / .3) ** 2))))
    sole = plate(out, .24, BLACK(), .05); sole.matrix_world = T((0, 0, -.14))
    for k in range(7): cube((.17, .98 if 0 < k < 6 else .62, .14), (-1.72 + k * .39, 0, -.29), BLACK(), .03)
    cube((.80, .92, .2), (.42, 0, -.27), BLACK(), .04); put(lathe([(.36, 0), (.62, 0), (.66, .07), (.62, .15), (.5, .15), (.44, 0)], mat("collar", (.05, .035, .025), .7)), T((.33, 0, 2.62)))
    for k in range(6): z = 1.0 + k * .28; x = -.42 - .03 * k + (.0 if k else -.05); tube([(x + .16, -.42, z), (x - .06, -.2, z + .04), (x - .08, .2, z + .1), (x + .16, .42, z + .1)], .042, TAN())
    group([q for q in bpy.data.objects], R(20, "Y"))
    for z, l in ((.35, 1.5), (1.05, 1.9), (1.75, 1.3)): tube([(1.35, 0, z), (1.35 + l, 0, z)], .07, ORANGE(), smooth=False)
    view("speed", (-.35, -1, .22), .9)
def i_pierce():
    """Coupe nette : la balle sort d'une plaque d'acier dont les bords s'ouvrent."""
    n = 18; hole = [(.50 * (1 + .1 * math.sin(k * 2.4)) * math.cos(2 * math.pi * k / n), .50 * (1 + .1 * math.sin(k * 2.4)) * math.sin(2 * math.pi * k / n)) for k in range(n)]
    plate([(-1.5, -1.5), (1.5, -1.5), (1.5, 1.5), (-1.5, 1.5)], .3, STEEL(), .05, [hole]); br = mat("bright", (.75, .77, .8), .25, 1)
    for k in range(8): a = 2 * math.pi * k / 8; b = a + .74; r = .50; q = (a + b) / 2; put(mesh("e", [(r * math.cos(a), 0, r * math.sin(a)), (r * math.cos(b), 0, r * math.sin(b)), (r * 1.62 * math.cos(q), -.30, r * 1.62 * math.sin(q))], [(0, 1, 2)], br), T((0, -.12, 0))).modifiers.new("s", "SOLIDIFY").thickness = .06
    put(lathe([(0, 0), (.38, 0), (.40, .1), (.40, 1.5), (.35, 1.9), (.24, 2.25), (.10, 2.48), (0, 2.52)], COPPER()), T((0, .2, 0)) @ R(90, "X")); put(lathe([(0, .1), (.012, .1), (.40, -1.9), (0, -1.9)], ORANGE()), T((0, .2, 0)) @ R(90, "X"))
    for sx in (-1, 1):
        for sz in (-1, 1): put(lathe([(0, .1), (.1, .08), (.14, 0), (.14, -.02)], br), T((sx * 1.22, -.15, sz * 1.22)) @ R(90, "X"))
    view("pierce", (-1.5, -1, .4), .4)
def i_blast(): group(round_("red"), T((-.1, 0, -.6)) @ R(24, "Y")); glow_card("boom", 3.6, (.9, 1.6, 1.5), 1.6); view("blast", (0, -1, .1))
def i_vamp():
    o = [lathe([(0, 0), (.86, 0), (.92, .06), (.92, .34), (.90, .36)], STEEL()), lathe([(.90, .36), (.90, 2.3)], mat("cell", (.05, .30, .10), .35, .2)), lathe([(.90, 2.3), (.92, 2.32), (.92, 2.55), (.84, 2.62), (.36, 2.63), (.36, 2.9), (.30, 2.94), (0, 2.94)], STEEL())]; view("vamp", (0, -1, .38)); cross(1.0, mat("cellx", (.55, 1, .60), .4, glow=2.2), .16, (0, -.91, 1.33))
def i_grenade(): scan("stick_grenade"); view("grenade", (-.4, -1, .3), 1.4); [put(o, R(38, "Y")) for o in bpy.data.objects if not o.parent]
def gear(r, n, m, h=.42):
    p = []
    for k in range(n):
        for a, q in ((-.30, .82), (-.17, 1), (.17, 1), (.30, .82)): t = 2 * math.pi * (k + a) / n; p.append((r * q * math.cos(t), r * q * math.sin(t)))
    return plate(p, h, m, .04, [circ(r * .30)])
def i_scrap():
    gear(1.25, 11, STEEL()); put(gear(.8, 8, mat("rusty", (.40, .19, .09), .65, .8, bump=.6, scale=9)), T((1.5, -.25, -1.0)) @ R(16, "Y")); nut = plate(circ(.52, 6), .42, BRASS(), .05, [circ(.24)]); put(nut, T((-1.05, -.5, -1.25)) @ R(12, "Z")); view("scrap", (-.35, -1, .35), .2)
def i_crit():
    for k, (r, m) in enumerate(((1.5, WHITE()), (1.17, mat("tred", (.80, .05, .03), .5)), (.84, WHITE()), (.50, mat("tred", (.8, .05, .03), .5)))): put(lathe([(0, 0), (r, 0), (r, .10), (r - .02, .12), (0, .12)], m), T((0, -k * .035, 0)) @ R(90, "X"))
    group(round_("ball", .75), T((0, -.1, 0)) @ R(24, "Z") @ R(18, "X") @ T((0, -2.02, 0)) @ R(-90, "X")); view("crit", (-.55, -1, .32))
def i_shock():
    group(round_("ball"), R(-24, "Y")); rnd = random.Random(8); tip = R(-24, "Y") @ Vector((0, 0, 2.3))
    for a0, n, w in ((-20, 7, .06), (28, 7, .055), (75, 5, .05), (-62, 6, .05), (150, 4, .045)):
        p = [tip.copy()]
        for q in range(n): a = rad(a0 + (48 if q % 2 else -44) + rnd.uniform(-14, 14)); p.append(p[-1] + Vector((math.cos(a), -.06, math.sin(a))) * rnd.uniform(.34, .5))
        tube(p, w, ARC(), smooth=False)
    view("shock", (0, -1, .2))
def shield(m, k=1., h=.3): 
    p = [(0, 1.45), (.55, 1.28), (1.15, 1.18), (1.18, .4), (1.02, -.4), (.62, -1.05), (0, -1.55)]; return plate([(x * k, z * k) for x, z in p] + [(-x * k, z * k) for x, z in p[-2:0:-1]], h, m, .06)
def i_armor():
    shield(DARK()); put(shield(STEEL(), .84, .3), T((0, -.12, 0)))
    for x, z in ((0, .98), (.72, .78), (-.72, .78), (.68, -.12), (-.68, -.12), (0, -1.02)): put(lathe([(0, .09), (.07, .07), (.11, 0), (.11, -.02)], BRASS()), T((x, -.27, z)) @ R(90, "X"))
    view("armor", (-.38, -1, .16), .4)
def i_plate():
    p = [(-1.05, -1.4), (1.05, -1.4), (1.1, .75), (.62, 1.4), (-.62, 1.4), (-1.1, .75)]; put(plate(p, .22, OLIVE(), .08), T((.42, .42, .22))); put(plate(p, .22, STEEL(), .08), T((0, 0, 0)))
    for x, z in ((.35, .4), (-.4, -.1), (.2, -.62)): put(lathe([(.20, .02), (.15, .045), (.1, -.02), (0, -.05)], LEAD()), T((x, -.13, z)) @ R(90, "X"))
    view("plate", (-.5, -1, .28), .4)
def i_vest():
    c = OLIVE(); d = mat("olive2", (.11, .125, .06), .85, bump=.5, scale=60); H = [(-1.05, -1.3), (1.05, -1.3), (1.12, .15), (.80, .55), (.84, 1.5), (.42, 1.5), (.36, .98), (0, .84)]; H = H + [(-x, z) for x, z in H[-2:3:-1]] + [(-.80, .55), (-1.12, .15)]
    seen = []; [seen.append(q) for q in H if q not in seen]; put(plate(seen, .5, c, .16, n=5), T((0, 0, 0)))
    for x in (-.66, 0, .66): put(cube((.56, .3, .78), (0, 0, 0), d, .08), T((x, -.36, -.78))); put(cube((.60, .36, .26), (0, 0, 0), c, .06), T((x, -.37, -.36))); put(cube((.12, .05, .14), (0, 0, 0), BLACK(), .02), T((x, -.57, -.44)))
    for z in (.02, .30): cube((1.7, .06, .12), (0, -.27, z), d, .02)
    for x in (-.63, .63): cube((.30, .08, .16), (x, -.27, 1.05), BLACK(), .03)
    view("vest", (-.4, -1, .18), 1.)
def i_pouch():
    c = OLIVE(); d = mat("olive2", (.11, .125, .06), .85, bump=.5, scale=60); cube((1.9, .9, 1.7), (0, 0, 0), c, .16, 5); cube((1.98, .3, .75), (0, -.42, .62), d, .1, 4); cube((.34, .12, .95), (0, -.60, .30), BLACK(), .04); cube((.44, .16, .26), (0, -.64, .02), DARK(), .05)
    g = scan("stick_grenade"); bpy.context.view_layer.update(); ms = [o for o in g if o.type == "MESH"]; h = max((o.matrix_world @ Vector(c)).length for o in ms for c in o.bound_box); s = 3.2 / h
    [put(o, T((-.42, .18, .5)) @ R(-8, "Y") @ Matrix.Scale(s, 4)) for o in g if not o.parent]
    g = scan("stick_grenade"); [put(o, T((.42, .18, .35)) @ R(9, "Y") @ Matrix.Scale(s, 4)) for o in g if not o.parent]; view("pouch", (-.45, -1, .3), .8)
def i_scanner():
    y = mat("yellow", (.85, .50, .03), .4); put(ring(.95, .13, DARK()), T((1.0, 0, -1.55)) @ R(72, "X")); put(ring(.52, .06, y), T((1.0, 0, -1.55)) @ R(72, "X")); cube((1.8, .14, .12), (1.0, 0, -1.52), DARK(), .03)
    tube([(1.0, 0, -1.5), (.55, 0, -.3), (-.9, 0, 1.9)], .085, STEEL(), smooth=False); tube([(-.62, 0, 1.45), (-.25, 0, 1.75), (-.1, 0, 1.95)], .1, BLACK()); cube((.62, .46, .9), (-.55, -.12, 1.25), y, .08); cube((.44, .06, .34), (-.55, -.37, 1.42), mat("lcd", (.20, .95, .45), .3, glow=1.6), .02); put(lathe([(0, .1), (.1, .1), (.12, 0)], BLACK()), T((-.55, -.35, 1.06)) @ R(90, "X")); group([o for o in bpy.data.objects], R(-6, "Y")); view("scanner", (-.35, -1, .42), .2)
def i_credit():
    g = mat("gold", (1, .55, .13), .2, 1, bump=.06); put(lathe([(0, .06), (1.05, .06), (1.10, .13), (1.30, .14), (1.36, .09), (1.36, -.09), (1.30, -.14), (0, -.14)], g, 96), R(90, "X"))
    ring(.62, .14, mat("gold2", (1, .72, .28), .18, 1), 48, 312); [o for o in bpy.data.objects][-1].location.y = -.08; view("credit", (-.32, -1, .12), .5)
def i_crate(): [bpy.data.objects.remove(o) for o in scan("old_military_crate") if o.name.endswith("_a")]; view("crate", (-.7, -1, .5), 1.4)
def i_star():
    p = [((1.5 if k % 2 == 0 else .64) * math.sin(math.pi * k / 5), (1.5 if k % 2 == 0 else .64) * math.cos(math.pi * k / 5)) for k in range(10)]; v = [(x, 0, z) for x, z in p] + [(0, -.55, 0), (0, .3, 0)]; g = mat("gold", (1, .55, .13), .2, 1, bump=.06)
    bevel(mesh("s", v, [(k, (k + 1) % 10, 10) for k in range(10)] + [((k + 1) % 10, k, 11) for k in range(10)], g), .035, 3); view("star", (0, -1, 0), .9)
def i_lock():
    b = cube((2, .85, 1.6), (0, 0, 0), BRASS(), .14, 4); put(ring(.62, .17, STEEL(), 0, 180), T((0, 0, 1.25))); [tube([(x, 0, .6), (x, 0, 1.27)], .17, STEEL(), smooth=False) for x in (-.62, .62)]; put(lathe([(0, .03), (.24, .03), (.26, 0)], BLACK()), T((0, -.43, .1)) @ R(90, "X")); cube((.2, .06, .55), (0, -.43, -.18), BLACK(), .03); view("lock", (-.35, -1, .2), .4)
def i_video():
    cube((3.0, .28, 1.95), (0, 0, 0), DARK(), .1, 4); cube((2.72, .04, 1.67), (0, -.14, 0), mat("screen", (.035, .19, .34), .2, glow=1.2), .02); plate([(-.40, -.56), (.62, 0), (-.40, .56)], .14, mat("play", (1, 1, 1), .4, glow=1.2), .03).location.y = -.2; view("video", (-.28, -1, .12), .3)
def i_hand(): hand([(6, 8, 5), (66, 84, 50), (72, 88, 52), (76, 90, 52)], (30, 34, 40, 10), fingers=(-.15, -.1, 1), palm=(.25, -1, 0), elbow=(.10, .06, -.32), spread=0); view("hand", (.35, -1, .1), .7)
def i_melee():
    hand([(80, 92, 58), (82, 94, 58), (84, 95, 58), (86, 96, 58)], (30, 36, 44, 30), fingers=(-1, -.25, .15), palm=(0, .1, -1), elbow=(.4, .06, -.12), spread=0)
    p = [((.15 if k % 2 else (.075 if k % 4 else .062)) * math.cos(math.pi * k / 9), (.15 if k % 2 else .07) * math.sin(math.pi * k / 9)) for k in range(18)]; put(plate(p, .008, ORANGE(), .002), T((-.105, .09, .02))); put(plate([(x * .62, z * .62) for x, z in p], .008, mat("hot", (1, .85, .45), .4, glow=1.2), .002), T((-.105, .07, .02)))
    view("melee", (-.6, -1, .35), .5); VIEW["melee"] += ((Vector((-.055, 0, .02)), .19),)
def i_bomb():
    c = mat("clay", (.62, .52, .34), .7, bump=.3, scale=8); [cube((.86, .72, 2.3), (x, 0, 0), c, .08) for x in (-.9, 0, .9)]; [cube((2.78, .8, .24), (0, 0, z), BLACK(), .03) for z in (-.72, .72)]; cube((1.5, .34, .82), (0, -.5, 0), DARK(), .07); cube((1.22, .05, .48), (0, -.67, .05), BLACK(), .02); text("0:30", .52, RED(), .02, (0, -.71, .05))
    for x, m in ((-.5, RED()), (.1, mat("wblue", (.03, .12, .7), .4)), (.5, mat("wyel", (.9, .6, .03), .4))): tube([(x, -.45, .4), (x * 1.3, -.7, 1.05), (x * 1.5, -.3, 1.5), (x * 1.2 + .1, 0, 1.1)], .05, m)
    view("bomb", (-.42, -1, .3), .3)
def i_data(): scan("classic_laptop"); view("data", (-.45, -1, .45), .9)
def i_power():
    scan("power_box_01"); bpy.context.view_layer.update(); ps = [o.matrix_world @ Vector(c) for o in bpy.data.objects if o.type == "MESH" for c in o.bound_box]; lo = Vector(min(p[i] for p in ps) for i in range(3)); hi = Vector(max(p[i] for p in ps) for i in range(3)); s = (hi.z - lo.z) * .24
    b = plate([(x * s, z * s) for x, z in ((.25, 1.5), (-.85, -.2), (-.1, -.2), (-.35, -1.5), (.85, .35), (.08, .35))], s * .3, mat("bolt", (1, .62, .04), .4, glow=1.4), s * .05); put(b, T(((lo.x + hi.x) / 2, lo.y - s * .3, (lo.z + hi.z) / 2))); view("power", (-.4, -1, .15), .9)
def i_antenna(): scan("vintage_radio_transceiver"); view("antenna", (-.5, -1, .4), .9)
def i_flag():
    g = mat("fgreen", (.06, .55, .13), .7, glow=.06); n = 24; v = []; f = []
    for i in range(n + 1):
        for j in range(9): u = i / n; v.append((u * 2.3, -.34 * math.sin(u * 8.5) * u ** .5, .1 + 1.5 * j / 8 - .12 * u + .05 * math.sin(u * 7)))
    for i in range(n): f += [(i * 9 + j, (i + 1) * 9 + j, (i + 1) * 9 + j + 1, i * 9 + j + 1) for j in range(8)]
    mesh("f", v, f, g, 80); tube([(0, 0, -1.9), (0, 0, 1.75)], .075, STEEL(), smooth=False); put(lathe([(0, .13), (.1, .08), (.13, 0), (.1, -.08), (0, -.13)], BRASS()), T((0, 0, 1.82))); view("flag", (-.3, -1, .25), .8)
def i_hostage():
    """Une civile du jeu, dans ses vêtements."""
    new = load(f"{SRC}/rob/woman_raw.glb"); arm = pose(new, "idle", .4); put(arm, R(-22, "Z")); bpy.context.view_layer.update(); h = arm.matrix_world @ arm.pose.bones["head"].head
    view("hostage", (0, -1, .08), .8); VIEW["hostage"] += ((h - Z * .10, .33),)
def feet(up, name, clip, t, turn):
    new = man(clip, t, turn); up and [put(o, R(16, "Y")) for o in new if not o.parent]; bpy.context.view_layer.update(); dg = bpy.context.evaluated_depsgraph_get(); ps = []
    for o in scene.objects:
        if o.type == "MESH" and not o.hide_render: e = o.evaluated_get(dg); me = e.to_mesh(); ps += [e.matrix_world @ v.co for v in me.vertices]; e.to_mesh_clear()
    x = max(p.x for p in ps); z = (min(p.z for p in ps) + max(p.z for p in ps)) / 2; put(arrow(ORANGE(), 1.7, .22, up), Matrix.Scale(.62, 4), T((x + (.02 if up else .16), .9, z + (.12 if up else 0)))); view(name, (0, -1, .06), .5)
def i_jump(): feet(True, "jump", "run", .42, -62)
def i_crouch(): feet(False, "crouch", "sneak", .3, -62)
def i_aim():
    """Ce que l'on voit en visant : l'oculaire, la mire et un robot au loin."""
    b = mat("tubeb", (.05, .052, .056), .3, .8, bump=.08); lathe([(1.12, -.25), (1.36, -.25), (1.42, -.15), (1.42, .35), (1.3, .5), (1.12, .5), (1.12, -.25)], b, 90).matrix_world = R(90, "X")
    lathe([(0, .1), (1.13, .1)], mat("lens", (.42, .60, .72), .5, glow=.35), 90).matrix_world = R(90, "X")
    for w, l, at in ((.05, .78, (-.72, 0)), (.05, .78, (.72, 0)), (.78, .05, (0, -.72)), (.78, .05, (0, .72))): cube((l if at[0] else .05, .03, w if at[0] else .78), (at[0], -.14, at[1]), BLACK(), 0)
    put(lathe([(0, 0), (.10, 0), (.10, .04), (0, .04)], RED()), T((0, -.13, 0)) @ R(90, "X")); ring(.40, .028, BLACK()).location.y = -.14
    view("aim", (-.16, -1, .1), .9)
def i_fire():
    group(round_("ball"), T((.35, 0, .35)) @ R(45, "Y")); glow_card("flash", 3.4, (-.1, 1.2, -.1), 2.6); view("fire", (0, -1, .08), .5)
def i_run(): man("run", 0, -62); view("run", (0, -1, .06), .5)

# ───────────── Studio ─────────────
scene.render.engine = "CYCLES"; scene.cycles.samples = 72; scene.cycles.use_denoising = True; scene.render.film_transparent = True; scene.render.resolution_x = scene.render.resolution_y = 256; scene.view_settings.view_transform = "Standard"; scene.render.image_settings.color_mode = "RGBA"
w = bpy.data.worlds.new("w"); scene.world = w; w.use_nodes = True; e = w.node_tree.nodes.new("ShaderNodeTexEnvironment"); e.image = bpy.data.images.load(f"{SRC}/ph/freight_station.hdr"); w.node_tree.links.new(e.outputs[0], w.node_tree.nodes["Background"].inputs[0]); w.node_tree.nodes["Background"].inputs[1].default_value = .55
names = [k[2:] for k in list(globals()) if k.startswith("i_")]
for name in names:
    if ONLY and name not in ONLY: continue
    fresh(); globals()["i_" + name](); bpy.context.view_layer.update()
    d, ev, *focus = VIEW[name]; d = Vector(d).normalized(); cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); scene.collection.objects.link(cam); scene.camera = cam; cam.data.type = "ORTHO"; q = (-d).to_track_quat("-Z", "Y"); cam.rotation_mode = "QUATERNION"; cam.rotation_quaternion = q; dg = bpy.context.evaluated_depsgraph_get(); inv = q.to_matrix().inverted(); ps = []
    for o in scene.objects:
        if o.type in ("MESH", "CURVE", "FONT") and not o.hide_render and not o.get("free"):
            ev_o = o.evaluated_get(dg); me = ev_o.to_mesh(); ps += [inv @ (ev_o.matrix_world @ v.co) for v in me.vertices]; ev_o.to_mesh_clear()
    lo = [min(p[i] for p in ps) for i in range(3)]; hi = [max(p[i] for p in ps) for i in range(3)]; size = max(hi[0] - lo[0], hi[1] - lo[1]) * 1.06; c = Vector([(a + b) / 2 for a, b in zip(lo, hi)]); depth = hi[2] - lo[2]
    if focus: p, size = focus[0]; c = inv @ p; size *= 1.9
    if name in ("blast", "fire"): size *= .92
    c.z = hi[2] + size * 3; cam.location = q.to_matrix() @ c; cam.data.ortho_scale = size; cam.data.clip_start = size * .01; cam.data.clip_end = size * 50 + depth * 3
    mid = q.to_matrix() @ Vector((c.x, c.y, (lo[2] + hi[2]) / 2)); M = q.to_matrix()
    for at, power, s in (((-1.3, 1.5, 1.6), 95, 1.0), ((1.6, .9, -1.2), 150, .7), ((1.4, -.4, 1.5), 22, 1.6)):
        l = bpy.data.lights.new("l", "AREA"); l.energy = power * size * size * .5; l.size = s * size; o = bpy.data.objects.new("l", l); scene.collection.objects.link(o); o.location = mid + M @ (Vector(at) * size); o.rotation_mode = "QUATERNION"; o.rotation_quaternion = (mid - o.location).to_track_quat("-Z", "Y")
    scene.view_settings.exposure = ev - .9; scene.render.filepath = f"{OUT}/{name}.png"; bpy.ops.render.render(write_still=True); print("OK", name, flush=True)
