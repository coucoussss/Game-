"""Robots : squelettes d'origine (CC0) animés avec la bibliothèque Quaternius (CC0), par transfert de rotations.
Usage : python robots.py <assets> <sortie> shock|soldier|drone|man1|man2|woman [aperçu]"""
import bpy, math, os, sys
import numpy as np
from mathutils import Matrix, Vector, Quaternion
SRC, OUT, WHICH = sys.argv[1:4]; PREVIEW = len(sys.argv) > 4
FPS = 20
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene; scene.render.fps = 30; col = scene.collection

def material(name, folder, files, color=(1, 1, 1), emit=1.0):
    m = bpy.data.materials.new(name); m.use_nodes = True; n, l = m.node_tree.nodes, m.node_tree.links; b = n["Principled BSDF"]
    def img(f, cs):
        t = n.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(f"{SRC}/{folder}/{f}", check_existing=True); t.image.colorspace_settings.name = cs; return t.outputs[0]
    l.new(img(files["diff"], "sRGB"), b.inputs["Base Color"])
    if "orm" in files: s = n.new("ShaderNodeSeparateColor"); l.new(img(files["orm"], "Non-Color"), s.inputs[0]); l.new(s.outputs[1], b.inputs["Roughness"]); l.new(s.outputs[2], b.inputs["Metallic"])
    if "nor" in files: k = n.new("ShaderNodeNormalMap"); l.new(img(files["nor"], "Non-Color"), k.inputs[1]); l.new(k.outputs[0], b.inputs["Normal"])
    if "emit" in files: l.new(img(files["emit"], "sRGB"), b.inputs["Emission Color"]); b.inputs["Emission Strength"].default_value = emit
    return m

def append(path, names):
    with bpy.data.libraries.load(path) as (a, b): b.objects = [n for n in names]
    out = {}
    for o in b.objects: col.objects.link(o); out[o.name.split("|")[0]] = o
    return out

MAP = {"hips": "DEF-hips", "spine": "DEF-spine.001", "chest": "DEF-spine.003", "neck": "DEF-neck", "head": "DEF-head"}
for s in "LR":
    MAP |= {f"shoulder.{s}": f"DEF-shoulder.{s}", f"upper_arm.{s}": f"DEF-upper_arm.{s}", f"forearm.{s}": f"DEF-forearm.{s}", f"hand.{s}": f"DEF-hand.{s}", f"thigh.{s}": f"DEF-thigh.{s}", f"shin.{s}": f"DEF-shin.{s}", f"foot.{s}": f"DEF-foot.{s}"}
SHOCK = {"Hips": "hips", "Spine": "spine", "Chest": "chest", "Neck": "neck", "Head": "head"}
for a, s in (("Left", "L"), ("Right", "R")): SHOCK |= {f"{a} shoulder": f"shoulder.{s}", f"{a} arm": f"upper_arm.{s}", f"{a} elbow": f"forearm.{s}", f"{a} wrist": f"hand.{s}", f"{a} leg": f"thigh.{s}", f"{a} knee": f"shin.{s}", f"{a} ankle": f"foot.{s}"}
UPPER = {"spine", "chest", "neck", "head"} | {f"{b}.{s}" for b in ("shoulder", "upper_arm", "forearm", "hand") for s in "LR"}

def sources():
    """Lit les animations : rotation monde de chaque os utile, à chaque instant."""
    data = {}
    for path in ("raw/ual1/Animation Library[Standard]/Godot/AnimationLibrary_Godot_Standard.glb", "raw/ual2/Universal Animation Library 2 [Standard]/Unreal-Godot/UAL2_Standard.glb"):
        before = set(bpy.data.objects), set(bpy.data.actions); bpy.ops.import_scene.gltf(filepath=f"{SRC}/{path}")
        rig = next(o for o in set(bpy.data.objects) - before[0] if o.type == "ARMATURE"); names = {b.name for b in rig.data.bones}
        pre = "" if "DEF-hips" in names else None
        conv = {k: v for k, v in MAP.items()} if pre == "" else None
        if conv is None:
            low = {n.lower(): n for n in names}; g = lambda *c: next((low[x] for x in c if x in low), None)
            conv = {"hips": g("pelvis", "hips"), "spine": g("spine_01"), "chest": g("spine_03"), "neck": g("neck_01"), "head": g("head")}
            for s, q in (("L", "l"), ("R", "r")): conv |= {f"shoulder.{s}": g(f"clavicle_{q}"), f"upper_arm.{s}": g(f"upperarm_{q}"), f"forearm.{s}": g(f"lowerarm_{q}"), f"hand.{s}": g(f"hand_{q}"), f"thigh.{s}": g(f"thigh_{q}"), f"shin.{s}": g(f"calf_{q}"), f"foot.{s}": g(f"foot_{q}")}
        for o in set(bpy.data.objects) - before[0]:
            if o.type == "MESH": bpy.data.objects.remove(o)
        W = rig.matrix_world
        child = {"hips": "spine", "spine": "chest", "chest": "neck", "neck": "head"} | {f"{a}.{s}": f"{b}.{s}" for s in "LR" for a, b in (("shoulder", "upper_arm"), ("upper_arm", "forearm"), ("forearm", "hand"), ("thigh", "shin"), ("shin", "foot"))}
        head = {k: W @ rig.data.bones[v].head_local for k, v in conv.items() if v}
        rest = {k: (W @ rig.data.bones[v].matrix_local).to_quaternion() for k, v in conv.items() if v}
        dirs = {k: ((head[child[k]] if k in child else W @ rig.data.bones[conv[k]].tail_local) - head[k]).normalized() for k in head}
        hip0 = head["hips"].z
        for act in set(bpy.data.actions) - before[1]:
            nm = act.name.split("|")[-1]
            if nm not in WANT: continue
            rig.animation_data_create(); rig.animation_data.action = act
            if hasattr(rig.animation_data, "action_slot") and act.slots: rig.animation_data.action_slot = act.slots[0]
            a, b = act.frame_range; N = max(2, round((b - a) / 30 * FPS)); fr = []
            for i in range(N + 1):
                f = a + (b - a) * i / N; scene.frame_set(int(f), subframe=f - int(f)); bpy.context.view_layer.update()
                fr.append(({k: (W @ rig.pose.bones[v].matrix).to_quaternion() @ rest[k].inverted() for k, v in conv.items() if v}, (W @ rig.pose.bones[conv["hips"]].matrix).translation / hip0))
            data[nm] = (fr, dirs)
            print("SOURCE", nm, N)
        bpy.data.objects.remove(rig)
    return data

WANT = {"Pistol_Idle_Loop", "Pistol_Aim_Neutral", "Walk_Loop", "Jog_Fwd_Loop", "Sprint_Loop", "Sword_Attack", "Punch_Cross", "Hit_Chest", "Death01", "Hit_Knockback", "Zombie_Scratch", "Idle_Loop", "Crouch_Idle_Loop", "Crouch_Fwd_Loop", "Pistol_Reload", "Fixing_Kneeling", "Idle_Talking_Loop"}
CLIPS = {  # nom : (jambes, buste, garder le déplacement du bassin)
    "idle": ("Pistol_Idle_Loop", "Pistol_Aim_Neutral"), "walk": ("Walk_Loop", "Pistol_Aim_Neutral"), "jog": ("Jog_Fwd_Loop", "Pistol_Aim_Neutral"),
    "run": ("Sprint_Loop", None), "melee": ("Punch_Cross", None), "hit": ("Hit_Chest", None), "death": ("Death01", None), "death2": ("Hit_Knockback", None),
    "calm": ("Idle_Loop", None), "patrol": ("Walk_Loop", None), "crouch": ("Crouch_Idle_Loop", "Pistol_Aim_Neutral"), "reload": ("Pistol_Idle_Loop", "Pistol_Reload", True)}
HUMAN = {"idle": ("Idle_Loop", None), "talk": ("Idle_Talking_Loop", None), "walk": ("Walk_Loop", None), "jog": ("Jog_Fwd_Loop", None), "run": ("Sprint_Loop", None), "bound": ("Fixing_Kneeling", "Idle_Loop"), "fear": ("Crouch_Idle_Loop", None), "sneak": ("Crouch_Fwd_Loop", None)}

def retarget(arm, names, data, clips=None):
    """names : os de la cible -> nom canonique."""
    inv = {v: k for k, v in names.items()}; W = arm.matrix_world; bones = arm.data.bones
    kids = {"hips": "spine", "spine": "chest", "chest": "neck", "neck": "head"} | {f"{a}.{s}": f"{b}.{s}" for s in "LR" for a, b in (("shoulder", "upper_arm"), ("upper_arm", "forearm"), ("forearm", "hand"), ("thigh", "shin"), ("shin", "foot"))}
    head = {c: W @ bones[b].head_local for c, b in inv.items()}
    rest = {c: (W @ bones[b].matrix_local).to_quaternion() for c, b in inv.items()}
    dirs = {c: ((head[kids[c]] if c in kids else W @ bones[b].tail_local) - head[c]).normalized() for c, b in inv.items()}
    hip = head["hips"].z; order = [b.name for b in bones if b.name in names]
    order.sort(key=lambda n: len(bones[n].parent_recursive))
    acts = []
    arm.animation_data_create()
    for clip, (legs, up, *live) in (clips or CLIPS).items():
        if legs not in data: print("MANQUE", legs); continue
        fr, sd = data[legs]; act = bpy.data.actions.new(clip); arm.animation_data.action = act; acts.append(act); act.use_fake_user = True
        ufr, ud = data[up] if up else (fr, sd)
        if live: fr = [fr[i % (len(fr) - 1)] for i in range(len(ufr))]
        for i, (pose, hp) in enumerate(fr):
            up_pose = ufr[min(i, len(ufr) - 1) if live or not up else 0][0]
            for n in order:
                c = names[n]; use_up = up and c in UPPER; P = (up_pose if use_up else pose); S = (ud if use_up else sd)
                if c not in P: continue
                # Les mains et les pieds suivent simplement leur parent si la source n'a pas la même convention.
                align = dirs[c].rotation_difference(S[c]) if not c.startswith("foot") and c not in ("hips", "head", "neck", "chest", "spine") else Quaternion()
                q = P[c] @ align @ rest[c]
                pb = arm.pose.bones[n]; loc = head["hips"].copy() if c == "hips" else None
                M = q.to_matrix().to_4x4()
                if c == "hips": M.translation = Vector((hp.x * hip, hp.y * hip + head["hips"].y, hp.z * hip))
                else: bpy.context.view_layer.update(); M.translation = (W @ pb.matrix).translation
                pb.matrix = W.inverted() @ M; pb.rotation_mode = "QUATERNION"; bpy.context.view_layer.update()
                pb.keyframe_insert("rotation_quaternion", frame=i * 30 / FPS)
                if c == "hips": pb.keyframe_insert("location", frame=i * 30 / FPS)
        print("CLIP", clip, len(fr))
    return acts

def finish(name, arm, acts, frames):
    for t in list(arm.animation_data.nla_tracks): arm.animation_data.nla_tracks.remove(t)
    if PREVIEW:
        w = bpy.data.worlds.new("w"); scene.world = w; w.use_nodes = True; e = w.node_tree.nodes.new("ShaderNodeTexEnvironment"); e.image = bpy.data.images.load(f"{SRC}/ph/freight_station.hdr"); w.node_tree.links.new(e.outputs[0], w.node_tree.nodes["Background"].inputs[0])
        scene.render.engine = "CYCLES"; scene.cycles.samples = 10; scene.cycles.use_denoising = True; scene.render.resolution_x = 340; scene.render.resolution_y = 460; scene.view_settings.view_transform = "AgX"
        cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); col.objects.link(cam); scene.camera = cam; cam.data.lens = 50; p = Vector((1.9, -3.6, 1.35)); cam.location = p; cam.rotation_euler = (Vector((0, 0, .95)) - p).to_track_quat("-Z", "Y").to_euler()
        for i, (clip, f) in enumerate(frames):
            a = bpy.data.actions[clip]; arm.animation_data.action = a; arm.animation_data.action_slot = a.slots[0]; scene.frame_set(int(f * a.frame_range[1])); scene.render.filepath = f"{OUT}/{name}_{i}.png"; bpy.ops.render.render(write_still=True)
    else:
        for a in acts:
            t = arm.animation_data.nla_tracks.new(); t.name = a.name; s = t.strips.new(a.name, 0, a); s.name = a.name
            if a.slots: s.action_slot = a.slots[0]
        arm.animation_data.action = None
        bpy.ops.export_scene.gltf(filepath=f"{OUT}/{name}_raw.glb", export_yup=True, export_animations=True, export_animation_mode="NLA_TRACKS", export_force_sampling=True, export_frame_step=2, export_apply=False, export_vertex_color="NONE", export_def_bones=False, export_optimize_animation_size=True)

def futgun(name, scale):
    o = append(f"{SRC}/raw/futguns/futuristicmarineweapons.blend", [name])[name]
    bpy.context.view_layer.update(); me = o.data; me.transform(Matrix.Diagonal((*o.matrix_world.to_scale(), 1)))
    o.parent = None; o.matrix_world = Matrix(); return o

if WHICH == "shock":
    data = sources()
    A = append(f"{SRC}/raw/shock/Shock Bot/Shock Bot.blend", ["Armature", "Body", "gun back", "gun hand"]); arm = A["Armature"]
    T = "raw/shock/Shock Bot/Textures"
    body = material("shock", T, {"diff": "shockbot albedo.png", "nor": "shockbot normals.png", "orm": "../../../shock_orm.png", "emit": "shockbot emit.png"}, emit=1)
    gun = material("cannon", T, {"diff": "cool gun albedo weathered.png", "nor": "cool gun weathered normal.png", "orm": "../../../gun_orm.png", "emit": "cool gun emit.png"}, emit=1)
    for k, o in A.items():
        if o.type != "MESH": continue
        for m in [m for m in o.modifiers if m.type != "ARMATURE"]: o.modifiers.remove(m)
        o.data.materials.clear(); o.data.materials.append(body if k == "Body" else gun); [setattr(p, "material_index", 0) for p in o.data.polygons]
        bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o; bpy.ops.object.shade_smooth_by_angle(angle=.7)
        for m in [m for m in o.modifiers if m.type != "ARMATURE"]: o.modifiers.remove(m)
    # Le canon lourd vise dans l'axe du bras.
    g = A["gun hand"]; bpy.context.view_layer.update(); piv = Vector((-.97, -.01, 1.15)); g.matrix_world = Matrix.Translation(piv) @ Matrix.Rotation(-math.pi / 2, 4, "Z") @ Matrix.Translation(-piv) @ g.matrix_world
    A["gun hand"].name = "gunHand"; A["gun back"].name = "gunBack"
    # Arme légère des soldats, fixée au poignet droit.
    smg = futgun("SMG1", 1); lo = np.array([v.co[:] for v in smg.data.vertices]); print("SMG", lo.min(0), lo.max(0))
    smg.data.transform(Matrix.Scale(.42, 4)); smg.data.materials.clear(); smg.data.materials.append(material("smg", "raw/shock/Shock Bot/Textures", {"diff": "cool gun albedo.png"}))
    smg.name = "smg"
    pb = arm.data.bones["Right wrist"]; smg.parent = arm; smg.parent_type = "BONE"; smg.parent_bone = "Right wrist"
    # Repère du poignet au repos : bras tendu vers -X, paume vers le bas ; l'arme pointe dans l'axe du bras.
    aim = Matrix.Translation((-1.10, -.02, 1.215)) @ Matrix.Rotation(math.pi / 2 if lo[:, 1].max() > -lo[:, 1].min() else -math.pi / 2, 4, "Z") @ Matrix.Rotation(math.pi / 2, 4, "Y")
    bpy.context.view_layer.update(); smg.matrix_world = arm.matrix_world @ aim
    acts = retarget(arm, SHOCK, data)
    finish("shock", arm, acts, [("idle", 0), ("walk", .3), ("jog", .55), ("run", .3), ("melee", .45), ("death", .5), ("death2", .6), ("calm", .2), ("patrol", .3), ("crouch", .3), ("reload", .5)])
elif WHICH == "soldier":
    data = sources()
    A = append(f"{SRC}/raw/scifi/Sci-fi Soldiers 2/Mesh.blend", ["metarig", "Body", "Cannon", "Head2"]); arm = A["metarig"]
    m = material("elite", "raw/scifi/Sci-fi Soldiers 2", {"diff": "EvilSkin_Albedo.tga", "nor": "EvilSkin_NormalMap.png", "orm": "../../elite_orm.png", "emit": "EvilSkin_Emission.png"}, emit=1)
    meshes = [o for o in A.values() if o.type == "MESH"]
    for o in meshes: o.data.materials.clear(); o.data.materials.append(m); [setattr(p, "material_index", 0) for p in o.data.polygons]; [setattr(p, "use_smooth", True) for p in o.data.polygons]
    bpy.ops.object.select_all(action="DESELECT"); [o.select_set(True) for o in meshes]; bpy.context.view_layer.objects.active = A["Body"]; bpy.ops.object.join()
    names = {k: k for k in list(MAP)}
    acts = retarget(arm, names, data)
    finish("soldier", arm, acts, [("idle", 0), ("walk", .3), ("jog", .55), ("run", .3), ("melee", .45), ("death", .5), ("death2", .6), ("calm", .2), ("patrol", .3), ("crouch", .3), ("reload", .5)])
elif WHICH in ("man1", "man2", "woman"):
    # Civils à délivrer : corps, vêtements et cheveux MakeHuman (CC0), squelette « game engine ».
    import addon_utils, shutil, glob
    os.environ["MPFB"] = "1"; addon_utils.enable("bl_ext.user_default.mpfb", default_set=True)
    from bl_ext.user_default.mpfb.services.humanservice import HumanService
    from bl_ext.user_default.mpfb.services.targetservice import TargetService
    MH = f"{SRC}/raw/mh/sys"
    find = lambda pat: sorted(glob.glob(f"{MH}/**/{pat}", recursive=True))[0]
    WHO = {"man1": dict(gender=1, age=.62, muscle=.55, weight=.55, race=(0, 0, 1), skin="middleage_caucasian_male*.mhmat", wear=["male_worksuit01.mhclo", "shoes02.mhclo"], hair="short02.mhclo"),
           "man2": dict(gender=1, age=.5, muscle=.5, weight=.45, race=(0, 1, 0), skin="young_african_male*.mhmat", wear=["male_casualsuit05.mhclo", "shoes04.mhclo"], hair="short04.mhclo"),
           "woman": dict(gender=0, age=.52, muscle=.45, weight=.45, race=(1, 0, 0), skin="young_asian_female*.mhmat", wear=["female_casualsuit01.mhclo", "shoes05.mhclo"], hair="ponytail01.mhclo")}[WHICH]
    macro = TargetService.get_default_macro_info_dict(); macro.update(gender=WHO["gender"], age=WHO["age"], muscle=WHO["muscle"], weight=WHO["weight"]); macro["race"] = dict(zip(("asian", "african", "caucasian"), WHO["race"]))
    body = HumanService.create_human(macro_detail_dict=macro, feet_on_ground=True, scale=.1)
    HumanService.set_character_skin(find(WHO["skin"]), body, skin_type="GAMEENGINE")
    arm = HumanService.add_builtin_rig(body, "game_engine")
    for f in WHO["wear"]: HumanService.add_mhclo_asset(find(f), body, asset_type="Clothes", subdiv_levels=0, material_type="GAMEENGINE")
    HumanService.add_mhclo_asset(find(WHO["hair"]), body, asset_type="Hair", subdiv_levels=0, material_type="GAMEENGINE")
    for f, t in (("low-poly.mhclo", "Eyes"), ("eyebrow001.mhclo", "Eyebrows"), ("eyelashes01.mhclo", "Eyelashes")): HumanService.add_mhclo_asset(find(f), body, asset_type=t, subdiv_levels=0, material_type="GAMEENGINE")
    # On fige la morphologie et on retire la géométrie d'aide, en gardant les poids d'articulation.
    import bmesh
    from bl_ext.user_default.mpfb.services.objectservice import ObjectService
    meshes = [o for o in bpy.data.objects if o.type == "MESH" and o.find_armature() == arm or o is body]; keep = {arm, *meshes}
    g = body.vertex_groups["body"].index
    for o in meshes:
        for m in o.modifiers:
            if m.type in ("ARMATURE", "SUBSURF"): m.show_viewport = False
    bpy.context.view_layer.update(); dg = bpy.context.evaluated_depsgraph_get(); fresh = {o: bpy.data.meshes.new_from_object(o.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg) for o in meshes}
    for o, me in fresh.items():
        if o.data.shape_keys: o.shape_key_clear()
        o.data = me
        for m in list(o.modifiers):
            if m.type != "ARMATURE": o.modifiers.remove(m)
            else: m.show_viewport = True
        if o is body:
            bm = bmesh.new(); bm.from_mesh(me); dl = bm.verts.layers.deform.active; bmesh.ops.delete(bm, geom=[v for v in bm.verts if g not in v[dl]], context="VERTS"); bm.to_mesh(me); bm.free()
        bones = {b.name for b in arm.data.bones}
        for v in [v for v in o.vertex_groups if v.name not in bones]: o.vertex_groups.remove(v)
        [setattr(q, "use_smooth", True) for q in me.polygons]
    for o in list(bpy.data.objects):
        if o not in keep: bpy.data.objects.remove(o)
    print("PIÈCES", [(o.name, len(o.data.polygons), [m.name for m in o.data.materials]) for o in meshes])
    data = sources()
    names = {"pelvis": "hips", "spine_01": "spine", "spine_03": "chest", "neck_01": "neck", "head": "head"}
    for s, q in (("L", "l"), ("R", "r")): names |= {f"clavicle_{q}": f"shoulder.{s}", f"upperarm_{q}": f"upper_arm.{s}", f"lowerarm_{q}": f"forearm.{s}", f"hand_{q}": f"hand.{s}", f"thigh_{q}": f"thigh.{s}", f"calf_{q}": f"shin.{s}", f"foot_{q}": f"foot.{s}"}
    bpy.context.view_layer.objects.active = arm; bpy.ops.object.mode_set(mode="POSE"); bpy.ops.object.mode_set(mode="OBJECT")
    for o in meshes:
        for m in o.data.materials:
            b = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
            if b: b.inputs["Metallic"].default_value = 0
    acts = retarget(arm, names, data, HUMAN)
    finish(WHICH, arm, acts, [("idle", 0), ("walk", .3), ("jog", .5), ("bound", .3), ("fear", .3), ("sneak", .3)])
elif WHICH == "drone":
    # Tête de la tourelle Sentry-2, détachée de son trépied et montée en drone.
    o = append(f"{SRC}/raw/sentry/Quandtum_SENTRY-2_v1_0.blend", ["Sentry-2"])["Sentry-2"]; me = o.data
    import bmesh
    bpy.context.view_layer.update(); me.transform(o.matrix_world); o.parent = None; o.matrix_world = Matrix(); o.vertex_groups.clear(); [o.modifiers.remove(m) for m in list(o.modifiers)]
    if me.shape_keys: o.shape_key_clear()
    bm = bmesh.new(); bm.from_mesh(me); seen = set(); isl = []
    for v in bm.verts:
        if v in seen: continue
        st = [v]; seen.add(v); c = []
        while st:
            a = st.pop(); c.append(a)
            for e in a.link_edges:
                w = e.other_vert(a)
                if w not in seen: seen.add(w); st.append(w)
        isl.append(c)
    for c in isl:
        z = [v.co.z for v in c]; y = [v.co.y for v in c]; x = [v.co.x for v in c]; print("ILOT", len(c), [round(q, 2) for q in (min(x), max(x), min(y), max(y), min(z), max(z))])
    bmesh.ops.delete(bm, geom=[v for c in isl if max(v.co.z for v in c) < 0 for v in c], context="VERTS"); bm.to_mesh(me); bm.free()
    m = material("drone", "raw/sentry/tex", {"diff": "Diffuse.jpg", "nor": "Normal.jpg", "emit": "Emission.jpg"}); b = m.node_tree.nodes["Principled BSDF"]; b.inputs["Roughness"].default_value = .5; b.inputs["Metallic"].default_value = .55
    me.materials.clear(); me.materials.append(m); [setattr(p, "material_index", 0) for p in me.polygons]
    co = np.array([v.co[:] for v in me.vertices]); print("DRONE", co.min(0), co.max(0), len(me.polygons)); me.transform(Matrix.Translation(-(Vector(co.min(0)) + Vector(co.max(0))) / 2)); me.transform(Matrix.Scale(1.0 / (co.max(0) - co.min(0)).max(), 4)); o.name = "drone"
    if PREVIEW:
        arm = o; o.location.z = .95; w = bpy.data.worlds.new("w"); scene.world = w; w.use_nodes = True; e = w.node_tree.nodes.new("ShaderNodeTexEnvironment"); e.image = bpy.data.images.load(f"{SRC}/ph/freight_station.hdr"); w.node_tree.links.new(e.outputs[0], w.node_tree.nodes["Background"].inputs[0])
        scene.render.engine = "CYCLES"; scene.cycles.samples = 12; scene.cycles.use_denoising = True; scene.render.resolution_x = 460; scene.render.resolution_y = 400
        for i, p in enumerate(((1, -2, 1.4), (-2, 0, 1.0), (0, 2, 1.2), (.3, -2, .3))):
            cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); col.objects.link(cam); scene.camera = cam; p = Vector(p); cam.location = p; cam.rotation_euler = (Vector((0, 0, .95)) - p).to_track_quat("-Z", "Y").to_euler(); scene.render.filepath = f"{OUT}/drone_{i}.png"; bpy.ops.render.render(write_still=True)
    else: bpy.ops.export_scene.gltf(filepath=f"{OUT}/drone_raw.glb", export_yup=True, export_animations=False)
print("OK", WHICH)
