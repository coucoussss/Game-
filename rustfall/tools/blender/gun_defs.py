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
    grip((0, -.045, -.005), 14); under((0, .275, .005))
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
    grip((0, -.022, -.010), 14, SMALL, (.20, -.36, -.17), (28, 26, 20, 62)); support((-.020, .034, -.068), thumb=(24, 10, 8, 52))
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
    grip((0, -.018, -.008), 10, SMALL, (.20, -.36, -.17)); support((-.022, .040, -.058))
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
    grip((0, .012, .006), 30, [(14, 30, 16), (58, 74, 42), (62, 76, 44), (64, 78, 44)], (.17, -.38, -.15)); under((0, .345, -.018))
    empty("muzzle", (0, .688, .02)); empty("eject", (.02, .12, .015)); empty("sight", (0, .10, .046))
    return {"eye": (-.06, -.22, .15)}

def sniper():
    P = imported(f"{SRC}/ph/bolt_action_rifle_7_62/bolt_action_rifle_7_62.gltf"); g = lambda k: P["bolt_action_rifle_7_62" + k]
    xf = Matrix.Rotation(math.pi / 2, 4, "Z") @ Matrix.Translation((.345, 0, -.012))
    make("body", [g(""), g("_wrap"), g("_scope")], xf, 15000); make("bolt", [g("_bolt_a"), g("_bolt_b")], xf, 2400); make("trigger", [g("_trigger")], xf)
    grip((0, 0, .012), 30, [(14, 30, 16), (58, 74, 42), (62, 76, 44), (64, 78, 44)], (.17, -.38, -.15)); under((0, .30, .008))
    empty("muzzle", (0, .945, .02)); empty("eject", (.02, .13, .03)); empty("sight", (0, .06, .078))
    return {"eye": (-.07, -.20, .15)}

DEFS = {"ak": ak, "pistol": pistol, "deagle": deagle, "shotgun": shotgun, "sniper": sniper}
