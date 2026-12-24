"""Mains gantées : pose calculée directement (squelette du modèle CC0 « fps arms »), sans dépendre des contraintes du fichier."""
import bpy, math
import numpy as np
from mathutils import Matrix, Vector

SCALE = 0.1
def frame(f, n):
    """Repère orthonormé : colonnes = (doigts, normale de paume, travers)."""
    f = Vector(f).normalized(); n = Vector(n); n = (n - f * n.dot(f)).normalized(); return Matrix((f, n, f.cross(n))).transposed()

class Hands:
    def __init__(self, path):
        with bpy.data.libraries.load(path) as (a, b): b.objects = ["caucasian_male_1", "caucasian_male_1:Body"]
        self.arm, self.body = b.objects
        self.me = self.body.data
        self.groups = [g.name for g in self.body.vertex_groups]
        co = np.empty(len(self.me.vertices) * 3, "f")
        basis = self.me.shape_keys.key_blocks[0].data if self.me.shape_keys else self.me.vertices
        basis.foreach_get("co", co)
        self.co = co.reshape(-1, 3).astype(float)
        # Le maillage et l'armature partagent-ils le même repère ? On recale par la matrice relative.
        rel = np.array(self.arm.matrix_world.inverted() @ self.body.matrix_basis) if self.body.parent is None else np.eye(4)
        self.co = self.co @ rel[:3, :3].T + rel[:3, 3]
        self.bones = {b.name: (Vector(b.head_local), Vector(b.tail_local)) for b in self.arm.data.bones}
        self.w = [{self.groups[g.group]: g.weight for g in v.groups if g.group < len(self.groups)} for v in self.me.vertices]

    def pose(self, side, wrist, fingers, palm, elbow, curls, thumb=(0, 0, 0), spread=0.0, name="hand", glove=None, sleeve=None):
        s = "." + side; B = self.bones; H, T = B["hand" + s]
        f0 = (B["f_middle.01" + s][0] - H).normalized(); across = (B["f_pinky.01" + s][0] - B["f_index.01" + s][0]).normalized()
        n0 = f0.cross(across) if side == "R" else across.cross(f0)      # normale sortant de la paume
        thumb_dir = B["thumb.02" + s][0] - H
        rest = frame(f0, n0); goal = frame(fingers, palm)
        R = (goal @ rest.inverted()).to_4x4()
        M = Matrix.Translation(Vector(wrist)) @ R @ Matrix.Scale(SCALE, 4) @ Matrix.Translation(-H)
        axis = (f0.cross(n0)).normalized()                                # tourner autour : replie les doigts vers la paume
        mats = {"hand" + s: M, "hand" + s + ".control": M}
        def rot(p, ax, deg): return Matrix.Translation(p) @ Matrix.Rotation(math.radians(deg), 4, ax) @ Matrix.Translation(-p)
        for i, fn in enumerate(("index", "middle", "ring", "pinky")):
            mats["palm_" + fn + s] = M; cur = M
            sp = rot(B[f"f_{fn}.01{s}"][0], n0, spread * (i - 1.5) * (1 if side == "R" else -1)); cur = cur @ sp
            for j in range(3):
                h = B[f"f_{fn}.0{j+1}{s}"][0]; cur = cur @ rot(h, axis, curls[i][j]); mats[f"f_{fn}.0{j+1}{s}"] = cur
        cur = M
        t1, t2 = B["thumb.01" + s]
        for j, bn in enumerate(("thumb.01", "thumb.02", "thumb.03")):
            h = B[bn + s][0]; ax = f0 if j == 0 else axis
            cur = cur @ rot(h, ax, thumb[j] * (1 if side == "R" else -1) if j == 0 else thumb[j]); mats[bn + s] = cur
            if j == 0 and len(thumb) > 3:  # rabat le pouce vers l'avant, le long de l'arme
                cur = cur @ rot(h, thumb_dir.cross(f0).normalized(), thumb[3]); mats[bn + s] = cur
        E, _ = B["forearm" + s]; d0 = (H - E).normalized(); d1 = (Vector(wrist) - Vector(elbow)).normalized()
        q = d0.rotation_difference(d1)
        # Torsion de l'avant-bras : on suit à moitié la rotation de la main.
        ref = q @ n0; tgt = Vector(palm); pr = lambda v: (v - d1 * v.dot(d1)).normalized(); ang = pr(ref).angle(pr(tgt)); sg = 1 if d1.dot(pr(ref).cross(pr(tgt))) > 0 else -1
        FA = Matrix.Translation(Vector(wrist)) @ (Matrix.Rotation(sg * ang * .55, 4, d1) @ q.to_matrix().to_4x4()) @ Matrix.Scale(SCALE, 4) @ Matrix.Translation(-H)
        mats["forearm" + s] = FA; mats["upper_arm" + s] = FA
        # On ne garde que l'avant-bras et la main du bon côté.
        keep = np.zeros(len(self.co), bool); out = np.zeros((len(self.co), 3)); part = np.zeros(len(self.co))
        L = (H - E).length
        for i, w in enumerate(self.w):
            tot = 0; p = Vector(self.co[i]); acc = Vector((0, 0, 0)); fw = 0
            for g, k in w.items():
                if g in mats: acc += (mats[g] @ p) * k; tot += k; fw += k if g.startswith(("forearm", "upper")) else 0
            if tot < .5: continue
            t = (p - E).dot(d0) / L
            if t < .12: continue
            keep[i] = True; out[i] = acc / tot; part[i] = t
        ids = -np.ones(len(self.co), int); ids[keep] = np.arange(keep.sum())
        faces = [[ids[v] for v in p.vertices] for p in self.me.polygons if all(keep[v] for v in p.vertices)]
        me = bpy.data.meshes.new(name); me.from_pydata(out[keep].tolist(), [], faces); me.update()
        # Dépliage à l'échelle réelle à partir de la pose de repos, manche et gant séparés.
        co = self.co[keep] * SCALE; t = part[keep]; uv = me.uv_layers.new(name="UVMap")
        fa = np.array(f0); nn = np.array(n0); ac = np.array(axis)
        me.materials.append(glove); me.materials.append(sleeve)
        for p in me.polygons:
            c = t[list(p.vertices)].mean(); p.material_index = 1 if c < .93 else 0; p.use_smooth = True
            nrm = np.cross(co[p.vertices[1]] - co[p.vertices[0]], co[p.vertices[2]] - co[p.vertices[0]])
            side_ = abs(nrm @ ac) > abs(nrm @ nn)
            for li, vi in zip(p.loop_indices, p.vertices):
                v = co[vi]; uv.data[li].uv = ((v @ fa) / .14, (v @ (nn if side_ else ac)) / .14)
        o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o)
        # Volume du tissu : la manche est plus ample et plissée, le gant légèrement épaissi.
        me.calc_loop_triangles(); nr = np.array([v.normal[:] for v in me.vertices]); pos = np.array([v.co[:] for v in me.vertices])
        sl = np.clip((.95 - t) / .03, 0, 1)
        fold = np.sin(t * 58 + 3 * np.sin(co @ ac * 40)) * .5 + np.sin(t * 101 + co @ nn * 60) * .3
        cuff = np.exp(-((t - .925) / .012) ** 2)
        pos += nr * (.0012 + sl * (.0075 + .0022 * fold) + cuff * .0025)[:, None]
        for v, p in zip(me.vertices, pos): v.co = p
        me.update()
        return o
