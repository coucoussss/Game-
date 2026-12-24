# Définition de chaque arme. Repère : canon vers +Y, haut +Z, origine au creux de la main droite.
def smooth(o, deg=38):
    bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o; bpy.ops.object.shade_smooth_by_angle(angle=math.radians(deg))

def ak():
    with bpy.data.libraries.load(f"{SRC}/raw/ak47/highpoly_ak47.blend") as (a, b): b.objects = [n for n in a.objects]
    WOOD = {"Plane.010", "Plane.003", "Circle.010", "Circle.004", "Circle.007"}; MAG = {"clip", "clip.001", "clip.002", "Cube.006"}; BOLT = {"Cube.016"}; TRIG = {"Plane"}
    M = {k: bpy.data.materials.new(k) for k in ("metal", "wood")}; groups = {"body": [], "mag": [], "bolt": [], "trigger": []}
    xf = Matrix.Scale(.1, 4) @ Matrix.Translation((-2.445, 1.30, -.30))
    for o in b.objects:
        if o.type != "MESH": continue
        col.objects.link(o)
        for m in o.modifiers:
            if m.type == "SUBSURF": m.levels = 1
    bpy.context.view_layer.update(); dg = bpy.context.evaluated_depsgraph_get()
    for o in b.objects:
        if o.type != "MESH": continue
        me = bpy.data.meshes.new_from_object(o.evaluated_get(dg)); me.transform(o.matrix_world); me.materials.clear(); me.materials.append(M["wood" if o.name in WOOD else "metal"])
        for p in me.polygons: p.material_index = 0
        groups["mag" if o.name in MAG else "bolt" if o.name in BOLT else "trigger" if o.name in TRIG else "body"].append(me)
    for o in list(b.objects): bpy.data.objects.remove(o)
    objs = [make(k, v, xf, {"body": 17000, "mag": 2200, "bolt": 700, "trigger": 260}[k]) for k, v in groups.items()]
    for o in objs: smooth(o)
    bake_procedural(objs, 64 if PREVIEW and os.environ.get("QUICK") else 1024, "oak_veneer_01", "ak")
    grip((0, -.045, -.005), 14); under((0, .275, .005)); magrip((0, .118, -.115))
    empty("muzzle", (0, .60, .042)); empty("eject", (.022, .125, .058)); empty("sight", (0, .06, .1075))
    return {"eye": (-.06, -.24, .16)}

SMALL = [(14, 26, 12), (64, 80, 44), (68, 82, 46), (70, 82, 46)]
SIZE = 64 if PREVIEW and os.environ.get("QUICK") else 1024
def support(p, elbow=(-.24, -.30, -.18), thumb=(20, 6, 6, 34)):
    """Main gauche refermée autour de la main droite (tenue à deux mains d'une arme de poing)."""
    f = Vector((.62, .78, -.05)).normalized(); wrist = Vector(p) - f * .072
    return hands.pose("L", wrist, f, Vector((.80, -.60, .12)), wrist + Vector(elbow), [(52, 46, 24), (54, 48, 26), (56, 50, 26), (58, 50, 28)], thumb, 0, "handL", GLOVE, SLEEVE)

def pistol():
    P = imported(f"{SRC}/ph/service_pistol/service_pistol.gltf"); g = lambda k: P["service_pistol_" + k]
    xf = Matrix.Rotation(math.pi / 2, 4, "Z") @ Matrix.Translation((.030, 0, -.045)); mg = Matrix.Rotation(math.pi / 2, 4, "Z") @ Matrix.Translation((.030 + .083, 0, -.045))
    make("body", [g("pistol_a"), g("hammer_a")], xf, 7000); make("bolt", [g("slide_a")], xf, 3000); make("trigger", [g("trigger_a")], xf); make("mag", [g("magazine_loaded")], mg, 1500)
    grip((0, -.022, -.010), 14, SMALL, (.20, -.36, -.17), (28, 26, 20, 62)); support((-.020, .034, -.068), thumb=(24, 10, 8, 52)); magbase((0, -.012, -.118))
    empty("muzzle", (0, .205, .015)); empty("eject", (.014, .05, .025)); empty("sight", (0, -.01, .0385))
    return {"eye": (-.05, -.33, .13)}

def deagle():
    P = imported(f"{SRC}/raw/deagle/Export/Desert Eagle.fbx"); T = f"{SRC}/raw/deagle/Export/Textures/Desert Eagle 6_"
    for me in P.values():
        for m in me.materials:
            if m.get("done"): continue
            m["done"] = 1; m.use_nodes = True; n, l = m.node_tree.nodes, m.node_tree.links; b = next(x for x in n if x.type == "BSDF_PRINCIPLED"); nm = m.name.split(".")[0]
            def img(f, cs):
                p = f"{T}{nm}_{f}.png"
                if not os.path.exists(p): return None
                t = n.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(p, check_existing=True); t.image.colorspace_settings.name = cs; return t.outputs[0]
            for k in ("Base Color", "Roughness", "Metallic", "Normal"):
                for lk in list(b.inputs[k].links): l.remove(lk)
            for k, f, cs in (("Base Color", "BaseColor", "sRGB"), ("Roughness", "Roughness", "Non-Color"), ("Metallic", "Metallic", "Non-Color")):
                t = img(f, cs)
                if t: l.new(t, b.inputs[k])
            t = img("Height", "Non-Color"); bv = n.new("ShaderNodeBevel"); bv.inputs[0].default_value = .0006; bv.samples = 6; bp = n.new("ShaderNodeBump"); bp.inputs["Distance"].default_value = .0006; bp.inputs["Strength"].default_value = .7; l.new(bv.outputs[0], bp.inputs["Normal"])
            if t: l.new(t, bp.inputs["Height"])
            l.new(bp.outputs[0], b.inputs["Normal"])
    g = lambda *k: [P[x] for x in k]; xf = Matrix.Scale(.0587, 4) @ Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Translation((0, -2.02, .42))
    objs = [make("body", g("Frame", "FrameScews", "Grip", "Grip.Screws", "Slide Stop", "Hammer", "Barrel"), xf), make("bolt", g("Slide", "Bolt", "Ironsights Back", "Ironsights Front", "Safety", "Safety Screw"), xf), make("trigger", g("Trigger"), xf), make("mag", g("Magazine", "Bullets"), xf, 2600)]
    for o in objs: smooth(o, 32)
    bake_existing(objs, SIZE, "deagle")
    grip((0, -.018, -.008), 10, SMALL, (.20, -.36, -.17)); support((-.022, .040, -.058)); magbase((0, -.010, -.120))
    empty("muzzle", (0, .245, .028)); empty("eject", (.016, .075, .036)); empty("sight", (0, .02, .055))
    return {"eye": (-.05, -.33, .14)}

def shotgun():
    bpy.ops.wm.open_mainfile if False else None
    with bpy.data.libraries.load(f"{SRC}/raw/benelli/Benelli_M1.blend") as (a, b): b.objects = list(a.objects)
    M = {k: bpy.data.materials.new(k) for k in ("metal", "wood")}; groups = {"body": [], "pump": [], "trigger": []}
    for o in b.objects:
        if o.type == "MESH":
            col.objects.link(o)
            if o.name in ("Plane", "Plane.002"):
                for m in [m for m in o.modifiers if m.type == "EDGE_SPLIT"]: o.modifiers.remove(m)
                s = o.modifiers.new("s", "SUBSURF"); s.levels = 2
    bpy.context.view_layer.update(); dg = bpy.context.evaluated_depsgraph_get()
    for o in b.objects:
        if o.type != "MESH": continue
        me = bpy.data.meshes.new_from_object(o.evaluated_get(dg)); me.transform(o.matrix_world); me.materials.clear(); me.materials.append(M["wood" if o.name in ("Plane", "Plane.002") else "metal"])
        for p in me.polygons: p.material_index = 0
        while me.uv_layers: me.uv_layers.remove(me.uv_layers[0])
        me.uv_layers.new(name="UVMap")
        groups["pump" if o.name == "Plane" else "body"].append(me)
    for o in list(b.objects): bpy.data.objects.remove(o)
    xf = Matrix.Scale(.205, 4) @ Matrix.Rotation(-math.pi / 2, 4, "Z") @ Matrix.Translation((-.98, 0, -.12))
    objs = [make(k, v, xf, {"body": 7000, "pump": 2600}[k]) for k, v in groups.items() if v]
    for o in objs: smooth(o, 40)
    bake_procedural(objs, SIZE, "black_walnut_veneer_01", "shotgun")
    grip((0, .012, .006), 30, [(14, 30, 16), (58, 74, 42), (62, 76, 44), (64, 78, 44)], (.17, -.38, -.15)); under((0, .345, -.018)); shells("mag", [(0, .075, -.030)], .0098, .064, color="red"); magbase((0, .075, -.036))
    empty("muzzle", (0, .688, .02)); empty("eject", (.02, .12, .015)); empty("sight", (0, .10, .046))
    return {"eye": (-.06, -.22, .15)}

def sniper():
    P = imported(f"{SRC}/ph/bolt_action_rifle_7_62/bolt_action_rifle_7_62.gltf"); g = lambda k: P["bolt_action_rifle_7_62" + k]
    xf = Matrix.Rotation(math.pi / 2, 4, "Z") @ Matrix.Translation((.345, 0, -.012))
    make("body", [g(""), g("_wrap"), g("_scope")], xf, 15000); make("bolt", [g("_bolt_a"), g("_bolt_b")], xf, 2400); make("trigger", [g("_trigger")], xf)
    grip((0, 0, .012), 30, [(14, 30, 16), (58, 74, 42), (62, 76, 44), (64, 78, 44)], (.17, -.38, -.15)); under((0, .30, .008)); shells("mag", [(-.004, .10, .050)], .0058, .052); magbase((-.004, .10, .046))
    empty("muzzle", (0, .945, .02)); empty("eject", (.02, .13, .03)); empty("sight", (0, .06, .078))
    return {"eye": (-.07, -.20, .15)}

# Boîtes englobantes d'origine (min, max), relevées une fois.
UZ, VS, US, RV = ((-0.31104, -1.97274, -2.44833), (0.30023, 6.29482, 2.56806)), ((-0.75293, -11.02948, -3.23832), (1.02364, 17.64493, 3.99122)), ((-0.79272, -5.01097, -3.57905), (0.62253, 4.92507, 3.63985)), ((-0.01945, -0.097, -0.0664), (0.01944, 0.0905, 0.06232))
OG = f"{SRC}/raw/og/"
def loose(me):
    """Découpe un maillage en îlots : (maillage, min, max)."""
    import bmesh
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5); bm.verts.ensure_lookup_table(); seen = set(); isl = []
    for v in bm.verts:
        if v.index in seen: continue
        st = [v]; seen.add(v.index); c = []
        while st:
            a = st.pop(); c.append(a.index)
            for e in a.link_edges:
                w = e.other_vert(a)
                if w.index not in seen: seen.add(w.index); st.append(w)
        isl.append(set(c))
    out = []
    for c in isl:
        b2 = bm.copy(); b2.verts.ensure_lookup_table(); bmesh.ops.delete(b2, geom=[v for v in b2.verts if v.index not in c], context="VERTS"); m = bpy.data.meshes.new("i"); [m.materials.append(k) for k in me.materials]; b2.to_mesh(m); b2.free()
        if not m.polygons: continue
        q = np.array([v.co[:] for v in m.vertices]); out.append((m, q.min(0), q.max(0)))
    bm.free(); return out
def source(path, rot, k, lo, hi, dx=0, light=False):
    """Maillages du fichier, remis canon vers +Y, arrière à y=0, sommet à z=0, à l'échelle réelle."""
    if path.endswith("blend"):
        with bpy.data.libraries.load(path) as (a, b): b.objects = list(a.objects)
        new = [o for o in b.objects if o]; [col.objects.link(o) for o in new]
    else: before = set(bpy.data.objects); bpy.ops.import_scene.fbx(filepath=path); new = list(set(bpy.data.objects) - before)
    if light:
        # Modèle très dense : on coupe les subdivisions, puis on fond les facettes coplanaires pièce par pièce.
        for o in new:
            if o.type != "MESH": continue
            for m in o.modifiers:
                if m.type == "SUBSURF": m.show_viewport = False
                if m.type == "BEVEL": m.segments = 1
            m = o.modifiers.new("pl", "DECIMATE"); m.decimate_type = "DISSOLVE"; m.angle_limit = .09
    bpy.context.view_layer.update(); dg = bpy.context.evaluated_depsgraph_get(); out = {}
    T = Matrix.Scale(k, 4) @ Matrix.Translation((-(lo[0] + hi[0]) / 2 + dx / k, -lo[1], -hi[2])) @ Matrix.Rotation(math.radians(rot), 4, "Z")
    for o in new:
        if o.type != "MESH": continue
        me = bpy.data.meshes.new_from_object(o.evaluated_get(dg)); me.transform(T @ o.matrix_world); out[o.name] = me
    for o in new: bpy.data.objects.remove(o)
    return out
def paint(me, pick):
    """Matière par face : `pick(centre)` ou un nom unique."""
    names = ["metal", "wood", "poly", "white", "orange"]; me.materials.clear()
    for n in names: me.materials.append(bpy.data.materials.get(n) or bpy.data.materials.new(n))
    for p in me.polygons: p.material_index = names.index(pick if isinstance(pick, str) else pick(p.center))
    while me.uv_layers: me.uv_layers.remove(me.uv_layers[0])
    me.uv_layers.new(name="UVMap"); return me
def build(groups, xf, tris, tag, deg=38, wood="oak_veneer_01"):
    objs = [make(k, v, xf, tris.get(k)) for k, v in groups.items() if v]
    for o in objs: smooth(o, deg)
    bake_procedural(objs, SIZE, wood, tag); return objs
FULL = [(14, 28, 14), (62, 78, 42), (66, 80, 44), (68, 80, 44)]

def m4():
    P = source(OG + "m4a1-assault-rifle/M4A1/M4A1.fbx", 0, 1.00135, (-.0316, -.32298, 0), (.03196, 0, .08804)); xf = Matrix.Translation((0, -.255, .115))
    poly = {"Stock"}; g = {"body": [], "mag": [], "bolt": [], "trigger": []}
    for n, me in P.items():
        k = "mag" if n == "Magazine" else "bolt" if n.startswith("Charging") else "trigger" if n == "Trigger" else "body"
        g[k].append(paint(me, "poly" if n in poly else (lambda c: "poly" if c.z < -.125 and c.y < .30 else "metal") if n == "Base" else (lambda c: "poly" if .44 < c.y < .64 else "metal") if n == "Barrel" else "metal"))
    build(g, xf, {"body": 9000}, "m4")
    grip((0, -.026, .004), 20); under((0, .275, .016)); magrip((0, .135, -.090))
    empty("muzzle", (0, .61, .053)); empty("eject", (.022, .115, .045)); empty("sight", (0, 0, .097)); return {"eye": (-.06, -.24, .16)}

def uzi():
    P = source(OG + "micro-uzi-untextured/uzi.blend", -90, .60 / 8.27, UZ[0], UZ[1]); xf = Matrix.Translation((0, -.135, .125))
    g = {"body": [], "mag": []}
    for n, me in P.items(): g["mag" if n == "Mag" else "body"].append(paint(me, "poly" if n == "Mag" else (lambda c: "poly" if c.z < -.118 and c.y < .175 else "metal") if n == "Body" else "metal"))
    build(g, xf, {"body": 7000}, "uzi")
    grip((0, -.028, -.004), 4); under((0, .175, .030), h=.02); magbase((0, .006, -.215))
    empty("muzzle", (0, .47, .057)); empty("eject", (.020, .075, .075)); empty("sight", (0, 0, .113)); return {"eye": (-.06, -.26, .17)}

def pdw():
    P = source(OG + "smg/smg.blend", 180, .0966787, (-.73588, -3.17094, 0), (.09517, 0, -.17913), -.0100, True); xf = Matrix.Translation((0, -.325, .18))
    MAG = {f"Plane.{i:03d}" for i in (63, 64, 65, 66, 67, 69)}; g = {"body": [], "mag": [], "trigger": []}
    for n, me in P.items():
        q = np.array([v.co[:] for v in me.vertices]); mt = me.materials[0].name if me.materials and me.materials[0] else ""
        kind = {"Material.001": "poly", "Material.002": "poly", "Material.003": "metal", "Material.004": "metal", "Material.005": "orange"}.get(mt.split("_")[0], "white")
        k = "mag" if n in MAG and q[:, 1].max() < .262 and q[:, 2].min() < -.29 else "trigger" if n == "Plane.015" else "body"
        g[k].append(paint(me, "metal" if k == "mag" else PDW.get(n, kind)))
    build(g, xf, {}, "pdw", 34)
    grip((0, -.020, .000), 22, FULL); foregrip((-.004, .212, -.030)); magrip((0, -.105, -.150), -.2)
    empty("muzzle", (0, .30, .067)); empty("eject", (.026, -.13, .09)); empty("sight", (0, 0, .168)); return {"eye": (-.06, -.26, .2)}
PDW = {}

def foregrip(p):
    """Main gauche autour d'une poignée verticale avant."""
    f = Vector((.55, .82, .12)).normalized(); wrist = Vector(p) - f * .074 - X * .020
    return hands.pose("L", wrist, f, Vector((.84, -.54, .05)), wrist + Vector((-.20, -.32, -.20)), [(56, 62, 34), (60, 66, 36), (62, 68, 38), (64, 68, 38)], (20, 14, 12, 40), 0, "handL", GLOVE, SLEEVE)

def vss():
    P = source(OG + "soviet-special-sniper-rifle-3d/Soviet_Special_Sniper_Rifle.blend", 180, .894 / 28.67, VS[0], VS[1]); xf = Matrix.Translation((0, -.305, .135))
    g = {"body": [], "mag": [], "trigger": []}
    for me in P.values():
        for m, lo, hi in loose(me):
            c = (lo + hi) / 2; k = "mag" if .40 < c[1] < .50 and hi[2] < -.118 and hi[1] - lo[1] < .09 else "trigger" if .34 < c[1] < .37 and hi[1] - lo[1] < .03 and c[2] < -.12 else "body"
            print("ILOT", k, len(m.polygons), lo.round(3), hi.round(3)); g[k].append(paint(m, lambda q: "wood" if q.y < .322 and q.z < -.098 else "poly" if .47 < q.y < .555 and q.z > -.17 and q.z < -.06 else "metal"))
    build(g, xf, {}, "vss", wood="black_walnut_veneer_01")
    grip((0, -.014, .002), 24, FULL); under((0, .225, .008)); magrip((0, .140, -.055))
    empty("muzzle", (0, .592, .035)); empty("eject", (.020, .10, .045)); empty("sight", (0, 0, .108)); return {"eye": (-.07, -.20, .17)}

def usp():
    P = source(OG + "usp-45/usp45.blend", -90, .194 / 9.94, US[0], US[1]); xf = Matrix.Translation((0, -.032, .045)); g = {"body": [], "bolt": [], "mag": [], "trigger": []}
    for n, me in P.items(): g["bolt" if n == "Slider" else "mag" if n == "Loader" else "trigger" if n == "Trigger" else "body"].append(paint(me, "poly" if n == "Frame" else "metal"))
    build(g, xf, {}, "usp")
    grip((0, -.022, -.004), 12, SMALL, (.20, -.36, -.17), (28, 26, 20, 58)); support((-.020, .032, -.062), thumb=(24, 10, 8, 50)); magbase((0, -.018, -.106))
    empty("muzzle", (0, .158, .027)); empty("eject", (.014, .055, .034)); empty("sight", (0, 0, .046)); return {"eye": (-.05, -.33, .13)}

def revolver():
    P = source(OG + "detective-special-revolver/detectivespecial46.blend", 0, 1.0, RV[0], RV[1]); xf = Matrix.Translation((0, -.045, .045)); g = {"body": [], "bolt": []}
    for me in P.values():
        for m, lo, hi in loose(me):
            c = (lo + hi) / 2; k = "bolt" if .080 < lo[1] and hi[1] < .142 and lo[2] > -.050 and hi[2] < -.002 else "body"
            print("ILOT", k, len(m.polygons), lo.round(3), hi.round(3)); g[k].append(m)
    objs = [make(k, v, xf) for k, v in g.items() if v]; [smooth(o, 40) for o in objs]; bake_existing(objs, SIZE, "revolver")
    grip((0, -.020, -.012), 22, SMALL, (.20, -.36, -.17), (28, 26, 20, 58)); support((-.020, .030, -.066))
    c = (0, .030, .019); shells("mag", [(c[0] + .0115 * math.cos(a * math.pi / 3), c[1], c[2] + .0115 * math.sin(a * math.pi / 3)) for a in range(6)], .0046, .026); magbase((0, .012, .004))
    empty("muzzle", (0, .147, .032)); empty("eject", (.014, .04, .02)); empty("sight", (0, 0, .046)); return {"eye": (-.05, -.33, .13)}
DEFS = {"ak": ak, "pistol": pistol, "deagle": deagle, "shotgun": shotgun, "sniper": sniper, "m4": m4, "uzi": uzi, "pdw": pdw, "vss": vss, "usp": usp, "revolver": revolver}
