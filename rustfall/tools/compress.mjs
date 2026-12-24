/** Compresse un GLB : textures WebP redimensionnées, géométrie quantifiée et compressée (meshopt).
 *  node tools/compress.mjs entrée sortie taille [tailleSecondaire] [qualité] */
import { NodeIO } from "@gltf-transform/core";
import { ALL_EXTENSIONS } from "@gltf-transform/extensions";
import { dedup, prune, resample, textureCompress, reorder, quantize, weld, listTextureSlots, meshopt } from "@gltf-transform/functions";
import { MeshoptDecoder, MeshoptEncoder } from "meshoptimizer";
import sharp from "sharp";
const [, , inp, out, size = "1024", second = size, q = "80"] = process.argv;
await MeshoptEncoder.ready; await MeshoptDecoder.ready;
const io = new NodeIO().registerExtensions(ALL_EXTENSIONS).registerDependencies({ "meshopt.encoder": MeshoptEncoder, "meshopt.decoder": MeshoptDecoder });
const doc = await io.read(inp);
const big = +size, small = +second;
await doc.transform(dedup(), weld(), resample(), prune({ keepAttributes: true, keepLeaves: true }));
for (const t of doc.getRoot().listTextures()) {
  const slots = listTextureSlots(t).join(" ");
  const m = Math.min(slots.includes("baseColor") || slots.includes("normal") ? big : small, ...(t.getSize() ?? [big]));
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
