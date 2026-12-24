/** Fusionne plusieurs GLB en un seul (un nœud racine par fichier) pour partager les textures communes. node tools/merge.mjs sortie nom=fichier… */
import { NodeIO, Document } from "@gltf-transform/core";
import { ALL_EXTENSIONS } from "@gltf-transform/extensions";
import { mergeDocuments, unpartition, dedup, prune } from "@gltf-transform/functions";
const io = new NodeIO().registerExtensions(ALL_EXTENSIONS);
const [, , out, ...files] = process.argv;
const doc = new Document(); const scene = doc.createScene("s"); doc.getRoot().setDefaultScene(scene);
for (const f of files) {
  const [name, path] = f.split("=");
  const src = await io.read(path);
  const before = new Set(doc.getRoot().listScenes());
  mergeDocuments(doc, src);
  const root = doc.createNode(name); scene.addChild(root);
  for (const s of doc.getRoot().listScenes()) if (!before.has(s)) { for (const n of s.listChildren()) root.addChild(n); s.dispose(); }
}
await doc.transform(unpartition(), dedup(), prune({ keepLeaves: true, keepAttributes: true }));
await io.write(out, doc);
