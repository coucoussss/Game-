/** Compresse un GLB : textures WebP redimensionnées, géométrie quantifiée et compressée (meshopt).
 *  node tools/compress.mjs entrée sortie taille [tailleSecondaire] [qualité] [matériaux agrandis, regex:taille]
 *  Les grandes surfaces (sol, murs) gardent ainsi une texture deux fois plus fine que les accessoires. */
import { NodeIO } from "@gltf-transform/core";
import { ALL_EXTENSIONS } from "@gltf-transform/extensions";
import { dedup, prune, resample, textureCompress, reorder, quantize, weld, simplify, listTextureSlots, meshopt } from "@gltf-transform/functions";
import { MeshoptDecoder, MeshoptEncoder, MeshoptSimplifier } from "meshoptimizer";
import sharp from "sharp";
const [, , inp, out, size = "1024", second = size, q = "80", wide = ""] = process.argv;
const [wideRe, wideSize] = wide ? [new RegExp(wide.split(":")[0]), +wide.split(":")[1]] : [null, 0];
await MeshoptEncoder.ready; await MeshoptDecoder.ready;
const io = new NodeIO().registerExtensions(ALL_EXTENSIONS).registerDependencies({ "meshopt.encoder": MeshoptEncoder, "meshopt.decoder": MeshoptDecoder });
const doc = await io.read(inp);
const big = +size, small = +second;
await doc.transform(dedup(), weld(), resample(), prune({ keepAttributes: true, keepLeaves: true }));
// SIMPLIFY=0.3 : garde environ 30 % des triangles, sans toucher aux silhouettes.
if (process.env.SIMPLIFY) { await MeshoptSimplifier.ready; await doc.transform(simplify({ simplifier: MeshoptSimplifier, ratio: +process.env.SIMPLIFY, error: 0.004 })); }
for (const t of doc.getRoot().listTextures()) {
  const slots = listTextureSlots(t).join(" ");
  const large = wideRe && t.listParents().some((o) => o.propertyType === "Material" && wideRe.test(o.getName()));
  const main = slots.includes("baseColor") || slots.includes("normal");
  const m = Math.min(main ? (large ? wideSize : big) : large ? wideSize / 2 : small, ...(t.getSize() ?? [big]));
  const img = await sharp(Buffer.from(t.getImage())).resize(m, m, { fit: "inside" }).webp({ quality: slots.includes("normal") ? +q + 4 : +q, effort: 5 }).toBuffer();
  t.setImage(new Uint8Array(img)).setMimeType("image/webp");
}
// Coordonnées de texture : arrondies au 1/1024 pour bien se compresser.
for (const a of doc.getRoot().listAccessors()) if (a.getType() === "VEC2" && a.getArray() instanceof Float32Array) { const v = a.getArray(); for (let i = 0; i < v.length; i++) v[i] = Math.round(v[i] * 1024) / 1024; }
const { EXTTextureWebP } = await import("@gltf-transform/extensions");
doc.createExtension(EXTTextureWebP).setRequired(true);
await doc.transform(reorder({ encoder: MeshoptEncoder }), quantize({ quantizePosition: 14, quantizeTexcoord: 13, quantizeNormal: 8, quantizeColor: 8, quantizeWeight: 8 }), meshopt({ encoder: MeshoptEncoder, level: "high", quantizePosition: 14, quantizeTexcoord: 13, quantizeNormal: 8, quantizeColor: 8 }));
await io.write(out, doc);
const r = doc.getRoot();
console.log(out, "matériaux", r.listMaterials().length, "textures", r.listTextures().length, "clips", r.listAnimations().map((a) => a.getName()).join(","), "nœuds", r.listNodes().map((n) => n.getName()).filter((n) => !/finger|thumb|\d/i.test(n)).slice(0, 16).join(","));
