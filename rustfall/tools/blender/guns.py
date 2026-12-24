"""Prépare les armes à la première personne : échelle réelle, canon vers +Y, pièces mobiles séparées, mains posées sur la prise.
Usage : python guns.py <assets> <sortie> <arme> [aperçu]"""
import bpy, math, os, sys, json
import numpy as np
from mathutils import Matrix, Vector
SRC, OUT, GUN = sys.argv[1:4]; PREVIEW = len(sys.argv) > 4
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from hands import Hands
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene; col = scene.collection
X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))

def tex_mat(name, tex, color=(1, 1, 1), rough=None, folder="tx", metal=None):
    m = bpy.data.materials.new(name); m.use_nodes = True; n, l = m.node_tree.nodes, m.node_tree.links; b = n["Principled BSDF"]
    def img(f, cs):
        t = n.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(f"{SRC}/{folder}/{tex}/{f}.jpg", check_existing=True); t.image.colorspace_settings.name = cs; return t
    mix = n.new("ShaderNodeMix"); mix.data_type = "RGBA"; mix.blend_type = "MULTIPLY"; mix.inputs[0].default_value = 1
    if os.path.exists(f"{SRC}/{folder}/{tex}/diff.jpg"): l.new(img("diff", "sRGB").outputs[0], mix.inputs[6])
    mix.inputs[7].default_value = (*color, 1); l.new(mix.outputs[2], b.inputs["Base Color"])
    nm = n.new("ShaderNodeNormalMap"); l.new(img("nor", "Non-Color").outputs[0], nm.inputs[1]); l.new(nm.outputs[0], b.inputs["Normal"]); nm.inputs[0].default_value = 1
    b.inputs["Roughness"].default_value = rough or .85
    return m
GLOVE = tex_mat("glove", "gleather", (.20, .19, .17), .6); SLEEVE = tex_mat("sleeve", "cloth", (.42, .40, .29), .92)

def imported(path):
    before = set(bpy.data.objects); (bpy.ops.import_scene.fbx if path.endswith("fbx") else bpy.ops.import_scene.gltf)(filepath=path); new = set(bpy.data.objects) - before
    out = {}
    for o in new:
        if o.type == "MESH":
            dg = bpy.context.evaluated_depsgraph_get(); me = o.data.copy(); me.transform(o.matrix_world); out[o.name] = me
    for o in new: bpy.data.objects.remove(o)
    return out

def make(name, meshes, xf, tris=None):
    """Fusionne des maillages en une pièce nommée."""
    objs = []
    for me in meshes:
        me = me.copy(); me.transform(xf); o = bpy.data.objects.new(name, me); col.objects.link(o); objs.append(o)
        while len(me.uv_layers) > 1: me.uv_layers.remove(me.uv_layers[-1])
        if me.uv_layers: me.uv_layers[0].name = "UVMap"
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1: bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active; o.name = name
    n = sum(len(p.vertices) - 2 for p in o.data.polygons)
    if tris and n > tris:
        o.modifiers.new("w", "WELD").merge_threshold = 1e-5; o.modifiers.new("d", "DECIMATE").ratio = tris / n
        me = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get())); o.modifiers.clear(); o.data = me
    return o

def bake_procedural(objs, size, wood_tex, tag):
    """Acier usé et bois verni calculés par Cycles puis cuits dans un atlas."""
    imgs = {}
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=.004); bpy.ops.object.mode_set(mode="OBJECT")
    def build(kind):
        m = bpy.data.materials.new(kind); m.use_nodes = True; n, l = m.node_tree.nodes, m.node_tree.links; b = n["Principled BSDF"]
        tc = n.new("ShaderNodeTexCoord"); geo = n.new("ShaderNodeNewGeometry"); bev = n.new("ShaderNodeBevel"); bev.inputs[0].default_value = .0011; bev.samples = 6
        dot = n.new("ShaderNodeVectorMath"); dot.operation = "DOT_PRODUCT"; l.new(bev.outputs[0], dot.inputs[0]); l.new(geo.outputs["Normal"], dot.inputs[1])
        edge = n.new("ShaderNodeMapRange"); l.new(dot.outputs["Value"], edge.inputs[0]); edge.inputs[1].default_value = .985; edge.inputs[2].default_value = .80
        def noise(scale, detail=6, stretch=(1, 1, 1), rough=.6):
            mp = n.new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = stretch; l.new(tc.outputs["Object"], mp.inputs[0]); t = n.new("ShaderNodeTexNoise"); t.inputs["Scale"].default_value = scale; t.inputs["Detail"].default_value = detail; t.inputs["Roughness"].default_value = rough; l.new(mp.outputs[0], t.inputs[0]); return t.outputs[0]
        def rng(s, a, c, lo=0, hi=1):
            r = n.new("ShaderNodeMapRange"); l.new(s, r.inputs[0]); r.inputs[1].default_value = a; r.inputs[2].default_value = c; r.inputs[3].default_value = lo; r.inputs[4].default_value = hi; return r.outputs[0]
        def mul(a, c, op="MULTIPLY"):
            r = n.new("ShaderNodeMath"); r.operation = op; r.use_clamp = True; l.new(a, r.inputs[0]); (l.new(c, r.inputs[1]) if hasattr(c, "links") else setattr(r.inputs[1], "default_value", c)); return r.outputs[0]
        def mixc(f, a, c):
            r = n.new("ShaderNodeMix"); r.data_type = "RGBA"; l.new(f, r.inputs[0])
            for s, v in ((r.inputs[6], a), (r.inputs[7], c)): (l.new(v, s) if hasattr(v, "links") else setattr(s, "default_value", (*v, 1)))
            return r.outputs[2]
        ao = n.new("ShaderNodeAmbientOcclusion"); ao.inputs["Distance"].default_value = .012; ao.samples = 12
        dirt = rng(ao.outputs["AO"], .75, .25)
        wear = mul(edge.outputs[0], rng(noise(90), .36, .62)); scr = mul(rng(noise(60, 3, (14, 1, 5)), .655, .69), .55)
        if kind in ("poly", "white", "orange"):
            base = {"poly": ((.018, .019, .021), (.034, .035, .037)), "white": ((.50, .50, .485), (.62, .615, .59)), "orange": ((.62, .16, .02), (.75, .22, .03))}[kind]
            c = mixc(rng(noise(30), .3, .7), *base); c = mixc(mul(wear, .8 if kind != "poly" else .45), c, (.20, .20, .20) if kind != "poly" else (.10, .10, .105)); c = mixc(mul(dirt, .8), c, (.05, .042, .034) if kind == "white" else (.02, .016, .012))
            if kind == "white": c = mixc(mul(rng(noise(9, 9), .52, .72), .35), c, (.20, .17, .13))
            r = mul(rng(noise(150), .25, .75, .46, .68) if kind == "poly" else rng(noise(80), .3, .7, .38, .55), mul(dirt, .2), "ADD"); met = mul(dirt, 0.0)
        elif kind == "metal":
            blue = mixc(rng(noise(35), .3, .7), (.028, .030, .034), (.055, .056, .060)); c = mixc(mul(wear, scr, "ADD"), blue, (.36, .345, .33)); c = mixc(mul(dirt, .75), c, (.022, .017, .012))
            rust = mul(rng(noise(48, 8), .60, .72), mul(dirt, .5, "ADD")); c = mixc(mul(rust, .55), c, (.12, .045, .018))
            r = mul(rng(noise(120), .25, .75, .30, .50), mul(rust, .3), "ADD"); r2 = n.new("ShaderNodeMath"); r2.operation = "SUBTRACT"; r2.use_clamp = True; l.new(r, r2.inputs[0]); l.new(mul(wear, .12), r2.inputs[1]); r = r2.outputs[0]
            met = n.new("ShaderNodeMath"); met.operation = "SUBTRACT"; met.inputs[0].default_value = 1; l.new(mul(rust, .8), met.inputs[1]); met = met.outputs[0]
        else:
            t = n.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(f"{SRC}/tx/{wood_tex}/diff.jpg"); t.projection = "BOX"; t.projection_blend = .2; mp = n.new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (3.4, 3.4, 3.4); mp.inputs["Rotation"].default_value = (0, 0, math.pi / 2); l.new(tc.outputs["Object"], mp.inputs[0]); l.new(mp.outputs[0], t.inputs[0])
            tint = n.new("ShaderNodeMix"); tint.data_type = "RGBA"; tint.blend_type = "MULTIPLY"; tint.inputs[0].default_value = 1; l.new(t.outputs[0], tint.inputs[6]); tint.inputs[7].default_value = (1.5, .62, .26, 1) if wood_tex != "black_walnut_veneer_01" else (.62, .33, .19, 1)
            c = mixc(mul(wear, .7), tint.outputs[2], (.42, .23, .11)); c = mixc(mul(dirt, .8), c, (.02, .011, .006)); c = mixc(mul(rng(noise(22, 8), .5, .8), .45), c, (.05, .02, .01))
            r = mul(rng(noise(70), .3, .7, .30, .46), mul(wear, .3), "ADD"); met = mul(dirt, 0.0)
        l.new(c, b.inputs["Base Color"]); l.new(r, b.inputs["Roughness"]); l.new(met, b.inputs["Metallic"])
        bump = n.new("ShaderNodeBump"); bump.inputs["Strength"].default_value = .22; bump.inputs["Distance"].default_value = .0004; l.new(noise(260, 4), bump.inputs["Height"]); l.new(bev.outputs[0], bump.inputs["Normal"]); l.new(bump.outputs[0], b.inputs["Normal"])
        return m, c, r, met
    used = {m.name for o in objs for m in o.data.materials if m}; built = {k: build(k) for k in ("metal", "wood", "poly", "white", "orange") if k in used or k == "metal"}
    for o in objs:
        for i, m in enumerate(o.data.materials): o.data.materials[i] = built[m.name if m.name in built else "metal"][0] if m else built["metal"][0]
    scene.render.engine = "CYCLES"; scene.cycles.samples = 10; scene.render.bake.margin = 6
    for ch, cs in (("diff", "sRGB"), ("arm", "Non-Color"), ("nor", "Non-Color")):
        im = bpy.data.images.new(f"{tag}_{ch}", size, size); im.colorspace_settings.name = cs; imgs[ch] = im
        for m, c, r, met in built.values():
            n, l = m.node_tree.nodes, m.node_tree.links; t = n.new("ShaderNodeTexImage"); t.image = im; n.active = t
            out = next(x for x in n if x.type == "OUTPUT_MATERIAL"); b = n["Principled BSDF"]
            if ch == "nor": l.new(b.outputs[0], out.inputs[0])
            else:
                e = n.new("ShaderNodeEmission"); l.new(e.outputs[0], out.inputs[0])
                if ch == "diff": l.new(c, e.inputs[0])
                else:
                    cb = n.new("ShaderNodeCombineColor"); cb.inputs[0].default_value = 1; l.new(r, cb.inputs[1]); l.new(met, cb.inputs[2]); l.new(cb.outputs[0], e.inputs[0])
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs: o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        bpy.ops.object.bake(type="NORMAL" if ch == "nor" else "EMIT", use_clear=True)
        im.filepath_raw = f"{OUT}/{tag}_{ch}.png"; im.file_format = "PNG"; im.save()
    f = bpy.data.materials.new(tag); f.use_nodes = True; n, l = f.node_tree.nodes, f.node_tree.links; b = n["Principled BSDF"]
    ts = {}
    for ch, im in imgs.items(): ts[ch] = n.new("ShaderNodeTexImage"); ts[ch].image = im
    l.new(ts["diff"].outputs[0], b.inputs["Base Color"]); s = n.new("ShaderNodeSeparateColor"); l.new(ts["arm"].outputs[0], s.inputs[0]); l.new(s.outputs[1], b.inputs["Roughness"]); l.new(s.outputs[2], b.inputs["Metallic"]); nm = n.new("ShaderNodeNormalMap"); l.new(ts["nor"].outputs[0], nm.inputs[1]); l.new(nm.outputs[0], b.inputs["Normal"])
    for o in objs: o.data.materials.clear(); o.data.materials.append(f); [setattr(p, "material_index", 0) for p in o.data.polygons]

def bake_existing(objs, size, tag, black=1.0):
    """Regroupe plusieurs jeux de textures dans un seul atlas (moins de matériaux, moins de mémoire)."""
    mats = []
    for o in objs:
        me = o.data; me.uv_layers[0].name = "UVMap"; me.uv_layers[0].active_render = True; me.uv_layers.new(name="atlas"); me.uv_layers.active = me.uv_layers["atlas"]
        for m in me.materials:
            if m not in mats: mats.append(m)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=.004); bpy.ops.object.mode_set(mode="OBJECT")
    scene.render.engine = "CYCLES"; scene.cycles.samples = 6; scene.render.bake.margin = 6; imgs = {}
    for ch, cs in (("diff", "sRGB"), ("arm", "Non-Color"), ("nor", "Non-Color")):
        im = bpy.data.images.new(f"{tag}_{ch}", size, size); im.colorspace_settings.name = cs; imgs[ch] = im
        for m in mats:
            n, l = m.node_tree.nodes, m.node_tree.links; b = next(x for x in n if x.type == "BSDF_PRINCIPLED"); out = next(x for x in n if x.type == "OUTPUT_MATERIAL"); t = n.new("ShaderNodeTexImage"); t.image = im; n.active = t
            src = lambda k: b.inputs[k].links[0].from_socket if b.inputs[k].links else None
            if ch == "nor": l.new(b.outputs[0], out.inputs[0]); continue
            e = n.new("ShaderNodeEmission"); l.new(e.outputs[0], out.inputs[0])
            if ch == "diff":
                if src("Base Color"): l.new(src("Base Color"), e.inputs[0])
                else: e.inputs[0].default_value = b.inputs["Base Color"].default_value
            else:
                cb = n.new("ShaderNodeCombineColor"); cb.inputs[0].default_value = 1
                for i, k in ((1, "Roughness"), (2, "Metallic")):
                    if src(k): l.new(src(k), cb.inputs[i])
                    else: cb.inputs[i].default_value = b.inputs[k].default_value
                l.new(cb.outputs[0], e.inputs[0])
        bpy.ops.object.bake(type="NORMAL" if ch == "nor" else "EMIT", use_clear=True)
        im.filepath_raw = f"{OUT}/{tag}_{ch}.png"; im.file_format = "PNG"; im.save()
    f = bpy.data.materials.new(tag); f.use_nodes = True; n, l = f.node_tree.nodes, f.node_tree.links; b = n["Principled BSDF"]; ts = {}
    for ch, im in imgs.items(): ts[ch] = n.new("ShaderNodeTexImage"); ts[ch].image = im
    l.new(ts["diff"].outputs[0], b.inputs["Base Color"]); s = n.new("ShaderNodeSeparateColor"); l.new(ts["arm"].outputs[0], s.inputs[0]); l.new(s.outputs[1], b.inputs["Roughness"]); l.new(s.outputs[2], b.inputs["Metallic"]); nm = n.new("ShaderNodeNormalMap"); l.new(ts["nor"].outputs[0], nm.inputs[1]); l.new(nm.outputs[0], b.inputs["Normal"])
    for o in objs:
        o.data.uv_layers.remove(o.data.uv_layers["UVMap"]); o.data.uv_layers[0].name = "UVMap"; o.data.materials.clear(); o.data.materials.append(f); [setattr(p, "material_index", 0) for p in o.data.polygons]

def empty(name, p):
    e = bpy.data.objects.new(name, None); e.location = p; e.empty_display_size = .01; col.objects.link(e); return e

hands = Hands(f"{SRC}/raw/fpsarms/FPS ARMS RIG 1.blend")
FIST = [(12, 28, 14), (62, 78, 42), (66, 80, 44), (68, 80, 44)]     # index sur la détente, autres doigts refermés
def grip(top, tilt=18, curls=FIST, elbow=(.17, -.38, -.20), thumb=(28, 26, 20, 38)):
    """Main droite sur une poignée pistolet. `top` : creux de la main, en haut à l'arrière de la poignée."""
    a = math.radians(tilt); down = Vector((0, -math.sin(a), -math.cos(a))); fwd = Vector((0, math.cos(a), -math.sin(a)))
    wrist = Vector(top) + fwd * -.052 + down * .030 + X * .020
    return hands.pose("R", wrist, fwd + X * .10, -X + fwd * .12, wrist + Vector(elbow), curls, thumb, 1, "handR", GLOVE, SLEEVE)
def under(p, elbow=(-.20, -.33, -.24), curls=[(38, 46, 26), (40, 48, 28), (42, 48, 28), (44, 48, 28)], yaw=.45, h=.03, thumb=(-20, 14, 14, 40)):
    """Main gauche sous le garde-main : paume vers le haut, doigts qui remontent à droite."""
    f = Vector((.86, yaw, .22)).normalized(); wrist = Vector(p) - f * .078 - Z * h
    return hands.pose("L", wrist, f, Vector((.0, -.05, 1)), wrist + Vector(elbow), curls, thumb, 2, "handL", GLOVE, SLEEVE)

def magrip(p, tilt=0, name="handM"):
    """Main gauche refermée sur un chargeur : doigts devant, pouce derrière."""
    f = Vector((.42, .90, .12 + tilt)).normalized(); wrist = Vector(p) - f * .078 - X * .026
    return hands.pose("L", wrist, f, Vector((.90, -.42, 0)), wrist + Vector((-.17, -.30, -.22)), [(44, 58, 34), (46, 60, 34), (48, 60, 36), (50, 60, 36)], (10, 18, 14, 30), 0, name, GLOVE, SLEEVE)
def magbase(p):
    """Main gauche sous la semelle d'un chargeur de poing, ou tenant une cartouche."""
    f = Vector((.55, .80, .22)).normalized(); wrist = Vector(p) - f * .080 - Z * .034
    return hands.pose("L", wrist, f, Vector((.10, -.10, 1)), wrist + Vector((-.17, -.30, -.22)), [(40, 46, 24), (44, 50, 28), (48, 54, 30), (50, 56, 30)], (-10, 16, 14, 34), 1, "handM", GLOVE, SLEEVE)
def shells(name, spots, r, l, axis="Y", color=None):
    """Cartouches : culot de laiton et corps."""
    objs = []
    for p in spots:
        for rr, a, b, m in ((r, 0, .28, "brass"), (r * .97, .28, 1, color or "brass")) + (() if color else ((r * .8, 1, 1.35, "lead"),)):
            bpy.ops.mesh.primitive_cone_add(vertices=14, radius1=l * (b - a) and rr, radius2=rr if not (not color and b > 1) else rr * .3, depth=l * (b - a), location=(0, 0, l * ((a + b) / 2 - .5))); o = bpy.context.object
            k = bpy.data.materials.get(m)
            if not k:
                k = bpy.data.materials.new(m); k.use_nodes = True; bs = k.node_tree.nodes["Principled BSDF"]; col_ = {"brass": (.62, .42, .16), "lead": (.45, .24, .14), "red": (.42, .03, .02)}[m]; bs.inputs["Base Color"].default_value = (*col_, 1); bs.inputs["Metallic"].default_value = 0 if m == "red" else 1; bs.inputs["Roughness"].default_value = .32
            o.data.materials.append(k); o.data.transform(Matrix.Translation(Vector(p)) @ Matrix.Rotation(-math.pi / 2, 4, "X") @ o.matrix_world); o.matrix_world = Matrix(); objs.append(o)
    bpy.ops.object.select_all(action="DESELECT"); [o.select_set(True) for o in objs]; bpy.context.view_layer.objects.active = objs[0]; bpy.ops.object.join(); o = bpy.context.object; o.name = name; bpy.ops.object.shade_smooth_by_angle(angle=.7); return o

exec(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "gun_defs.py")).read())
info = DEFS[GUN]()

if PREVIEW:
    scene.render.engine = "CYCLES"; scene.cycles.samples = 20; scene.cycles.use_denoising = True; scene.render.resolution_x = 760; scene.render.resolution_y = 480; scene.view_settings.view_transform = "AgX"
    w = bpy.data.worlds.new("w"); scene.world = w; w.use_nodes = True; e = w.node_tree.nodes.new("ShaderNodeTexEnvironment"); e.image = bpy.data.images.load(f"{SRC}/ph/freight_station.hdr"); w.node_tree.links.new(e.outputs[0], w.node_tree.nodes["Background"].inputs[0]); w.node_tree.nodes["Background"].inputs[1].default_value = 1.3
    cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); cam.data.clip_start = .01; col.objects.link(cam); scene.camera = cam
    eye = Vector(info["eye"])
    views = [(eye, eye + Vector((0, 1, 0)), 18), (Vector((-.75, .12, .12)), Vector((0, .12, -.02)), 38), (Vector((.6, .1, .15)), Vector((0, .1, -.03)), 38), (Vector((-.32, .62, .02)), Vector((0, .05, -.03)), 34)]
    for i, (p, t, lens) in enumerate(views):
        cam.data.lens = lens; cam.location = p; cam.rotation_euler = (t - p).to_track_quat("-Z", "Y").to_euler(); scene.render.filepath = f"{OUT}/{GUN}_{i}.png"; bpy.ops.render.render(write_still=True)
else:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=f"{OUT}/{GUN}_raw.glb", use_selection=True, export_yup=True, export_animations=False, export_apply=True, export_vertex_color="NONE", export_extras=False)
print("OK", GUN, sum(len(o.data.polygons) for o in bpy.data.objects if o.type == "MESH"))
