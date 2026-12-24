/** Le casque du robot d'élite sort de Blender couché (axe Z vers le haut) : on le redresse sur le cou.  node tools/fixhead.mjs entrée.glb sortie.glb */
import { NodeIO } from "@gltf-transform/core"; import { ALL_EXTENSIONS } from "@gltf-transform/extensions";
const io = new NodeIO().registerExtensions(ALL_EXTENSIONS); const d = await io.read(process.argv[2]);
const m = d.getRoot().listNodes().find((n) => n.getName() === "Head2").getMesh();
for (const pr of m.listPrimitives()) for (const k of ["POSITION", "NORMAL", "TANGENT"]) { const a = pr.getAttribute(k); if (!a) continue; if (k === "POSITION" && a.getMax([])[1] > 1) { console.log("déjà droit"); process.exit(1); } for (let i = 0; i < a.getCount(); i++) { const v = a.getElement(i, []); [v[1], v[2]] = [-v[2], v[1]]; a.setElement(i, v); } }
await io.write(process.argv[3], d);
