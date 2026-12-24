/** Images des menus, rendues par le jeu : armes sur fond transparent, lieux des missions (une carte à la fois : moods depot).  node tools/thumbs.mjs [guns|moods] [liste]  (serveur de dev lancé) */
import { execFileSync } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { chromium } from "/opt/node22/lib/node_modules/playwright/index.mjs";
const only = process.argv[2]; const ONLY = process.argv[3]?.split(","); const tmp = `${tmpdir()}/thumbs-${process.pid}`; mkdirSync(tmp, { recursive: true }); mkdirSync("public/ui", { recursive: true });
const b = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"] });
const p = await b.newPage({ viewport: { width: 960, height: 540 } }); p.setDefaultTimeout(0); p.on("pageerror", (e) => console.log("ERREUR", e.message));
await p.goto(`http://localhost:5311/${only === "moods" ? `?map=${ONLY?.[0] ?? "depot"}` : ""}`, { waitUntil: "domcontentloaded" }); await p.waitForFunction("window.__ready");
await p.evaluate(() => { const s = __game.stage; window.d = { idle: s.idle.bind(s), show: s.showcase.bind(s), draw: s.draw.bind(s) }; s.idle = s.showcase = s.draw = () => {}; __game.governor = () => {}; __game.profile.settings.quality = "high"; __game.applySettings(); });
if (only !== "moods") await p.evaluate(async () => { while (!__game.stage.view.has("m4")) await __game.spare(); });
const save = (n, url) => writeFileSync(`${tmp}/${n}.png`, Buffer.from(url.split(",")[1], "base64"));
if (only !== "moods") for (const id of ONLY ?? ["ak", "m4", "uzi", "pdw", "vss", "shotgun", "sniper", "pistol", "usp", "revolver", "deagle"]) {
  const r = await p.evaluate((id) => {
    const s = __game.stage; const R = s.renderer; s.mood("dusk"); s.post.render = () => {}; d.show(id, 0.001);
    const c = s.camera; c.aspect = 2.2; c.fov = 24; c.updateProjectionMatrix(); s.view.present(id, -0.3, 0, c); s.view.ambient(2.1);
    const m = s.view.cur.root; m.position.set(0, 0, -3); m.updateMatrixWorld(true); const V = m.position.constructor; const lo = new V(9, 9, 9), hi = new V(-9, -9, -9), v = new V(); const inv = s.view.group.matrixWorld.clone().invert();
    m.traverse((o) => { if (!o.isMesh) return; for (let q = o; q && q !== m; q = q.parent) if (!q.visible) return; const a = o.geometry.attributes.position; for (let i = 0; i < a.count; i += 3) { v.fromBufferAttribute(a, i).applyMatrix4(o.matrixWorld).applyMatrix4(inv); lo.min(v); hi.max(v); } });
    const w = hi.x - lo.x, h = hi.y - lo.y; const dist = Math.max(w / 2.2, h) / 2 / Math.tan(12 * Math.PI / 180) * 1.1 + 0.05; m.position.x -= (lo.x + hi.x) / 2; m.position.y -= (lo.y + hi.y) / 2; m.position.z = -dist - (lo.z + hi.z) / 2 - 3 + 3;
    m.position.z = -dist - ((lo.z + hi.z) / 2 + 3); m.updateMatrixWorld(true);
    const keep = new Set(); s.view.group.traverse((o) => keep.add(o)); for (let q = s.view.group; q; q = q.parent) keep.add(q); const hid = [];
    s.scene.traverse((o) => { if ((o.isMesh || o.isPoints || o.isSprite) && !keep.has(o) && o.visible) { hid.push(o); o.visible = false; } });
    // L'écran n'a pas de tampon de profondeur (la chaîne d'image s'en charge) : il en faut un ici.
    const X = 1408, Y = 640; const rt = new s.post.hdr.constructor(X, Y, { type: 1015, samples: 4, depthBuffer: true }); const cv = document.createElement("canvas"); cv.width = X; cv.height = Y; const cx = cv.getContext("2d"); const out = []; const old = s.scene.background;
    for (const col of ["#000", "#fff"]) { s.scene.background = new (s.scene.fog.color.constructor)(col); R.setRenderTarget(rt); R.render(s.scene, c); const f = new Float32Array(X * Y * 4); R.readRenderTargetPixels(rt, 0, 0, X, Y, f); R.setRenderTarget(null);
      const im = cx.createImageData(X, Y); for (let y = 0; y < Y; y++) for (let x = 0; x < X; x++) { const a = ((Y - 1 - y) * X + x) * 4, q = (y * X + x) * 4; for (let k = 0; k < 3; k++) { const l = Math.min(1, Math.max(0, f[a + k])); im.data[q + k] = 255 * (l < 0.0031 ? l * 12.92 : 1.055 * l ** (1 / 2.4) - 0.055); } im.data[q + 3] = 255; } cx.putImageData(im, 0, 0); out.push(cv.toDataURL()); }
    rt.dispose();
    s.scene.background = old; for (const o of hid) o.visible = true; return out;
  }, id); save(`${id}_b`, r[0]); save(`${id}_w`, r[1]); console.log(id);
}
// Une vue par carte et par ambiance utilisée dans la campagne ou en survie.
const VIEWS = {
  depot: [["dusk", 8, 10, 1.05], ["storm", 8, 10, 1.5], ["night", 12, -6, 2.2]],
  town: [["dawn", 0, 2, -0.5], ["night", -2, -5, 1.75], ["ember", -8, 1, 1.571]],
  quarry: [["noon", 2, 3, -0.9], ["ember", 2, 3, -0.9], ["night", 2, 3, -0.9]],
  bunker: [["under", 6, 0.4, 1.571], ["alert", -7, 0.3, -1.571]],
};
if (only !== "guns") for (const [mood, x, z, yaw] of VIEWS[ONLY?.[0] ?? "depot"]) { const cast = []; const n = `${ONLY?.[0] ?? "depot"}_${mood}`;
  await p.evaluate(([mood, x, z, yaw, cast]) => { const s = __game.stage; s.mood(mood); s.menu = { x, z, yaw, cast }; s.cast = null; delete s.post.render; const r = s.post.render; s.post.render = () => {}; for (let i = 0; i < 12; i++) d.idle(0.05, false); delete s.post.render; s.post.blur = 0.5; d.idle(0.02, false); }, [mood, x, z, yaw, cast]);
  save(`m_${n}`, await p.evaluate(() => { const s = __game.stage; s.paint?.(0.001); return s.renderer.domElement.toDataURL(); })); console.log(n);
}
await b.close();
execFileSync("python3", ["-c", `
import sys,glob,os,numpy as np
from PIL import Image
t=sys.argv[1]
for f in glob.glob(t+'/*_b.png'):
    n=os.path.basename(f)[:-6]; B=np.asarray(Image.open(f).convert('RGB'),float)/255; W=np.asarray(Image.open(t+'/'+n+'_w.png').convert('RGB'),float)/255
    a=np.clip(1-(W-B).mean(2),0,1); c=np.clip(B/np.maximum(a,1e-3)[...,None],0,1)**.82; im=Image.fromarray((np.dstack([c,a])*255).astype('u1'),'RGBA'); x0,y0,x1,y1=im.getchannel('A').point(lambda v:255*(v>40)).getbbox(); w=max(x1-x0,(y1-y0)*2.2)*1.04; cx,cy=(x0+x1)/2,(y0+y1)/2
    im.crop((int(cx-w/2),int(cy-w/4.4),int(cx+w/2),int(cy+w/4.4))).resize((528,240),Image.LANCZOS).save('public/ui/w_'+n+'.webp',quality=86)
for f in glob.glob(t+'/m_*.png'): Image.open(f).convert('RGB').resize((640,360),Image.LANCZOS).save('public/ui/'+os.path.basename(f)[:-4]+'.webp',quality=80)
`, tmp]);
