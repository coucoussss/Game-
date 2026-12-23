// Illustrations de présentation : node tools/cover.mjs <dossier>. Scène 3D mise en scène + glyphe et titre dessinés par-dessus.
import { createRequire } from "node:module";
const { chromium } = createRequire(import.meta.url)("playwright");
const dir = process.argv[2] ?? "release";
const only = process.argv[3];
const b = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"] });
const formats = {
  "cover-1920x1080": { w: 1920, h: 1080, cam: { x: 0.2, y: 2.9, z: 10.4, tx: 0.2, ty: 2.5, tz: 0, fov: 40 }, mage: [-2.75, 4.2], king: [3.9, -1.6], bolt: [[740, 545], [965, 610], [745, 715], [975, 800]], width: 40, title: { x: 960, y: 205, size: 330, one: true }, moon: [0.24, 0.42] },
  "cover-800x1200": { w: 800, h: 1200, cam: { x: 0, y: 4.0, z: 11.4, tx: 0, ty: 3.0, tz: 0, fov: 50 }, mage: [-1.3, 5.2], king: [1.5, -1.9], bolt: [[235, 640], [395, 690], [240, 770], [400, 835]], width: 28, title: { x: 400, y: 180, size: 245 }, moon: [0.2, 0.42] },
  "cover-800x800": { w: 800, h: 800, cam: { x: 0, y: 3.2, z: 10.2, tx: 0.1, ty: 2.9, tz: 0, fov: 46 }, mage: [-1.75, 4.7], king: [2.3, -1.7], bolt: [[245, 385], [390, 430], [255, 500], [400, 560]], width: 25, title: { x: 400, y: 130, size: 215 }, moon: [0.2, 0.42] },
};
await Promise.all(Object.entries(formats).filter(([n]) => !only || n.includes(only)).map(async ([name, f]) => {
  const p = await b.newPage({ viewport: { width: f.w, height: f.h } });
  p.on("pageerror", (e) => console.log(e.stack));
  await p.route(/crazygames/, (r) => r.abort());
  await p.goto(`http://127.0.0.1:5199/index.html?debug&manual&preserve&stage=meadow&seed=11`);
  await p.waitForFunction(() => window.__gs, null, { timeout: 60000 });
  await p.evaluate(async (f) => {
    const g = window.__gs, w = g.world, v = g.view;
    document.getElementById("ui").style.display = "none"; document.getElementById("splash")?.remove();
    v.setQuality(2); v.showNumbers = false;
    w.step = () => {};
    const P = w.player;
    w.obstacles.clearing = { x: 0, z: 0, r: 7.5 };
    P.x = P.px = f.mage[0]; P.z = P.pz = f.mage[1]; P.invuln = 0;
    // Le mage nous montre son profil, tourné vers le roi.
    P.yaw = Math.atan2(f.king[0] - P.x, f.king[1] - P.z) * 0.62 - 0.05; P.castTime = 1;
    const face = (e, k = 0.4) => { e.px = e.x; e.pz = e.z; e.yaw = Math.atan2(P.x - e.x, P.z + 4 - e.z) * k; e.age = 9; e.flash = 0; };
    const boss = w.spawn("inkking", f.king[0], f.king[1]); face(boss, 0.8); boss.scale = 1;
    const crowd = [["blot", f.king[0] - 3.4, f.king[1] + 1.2], ["skitter", f.king[0] + 1.6, f.king[1] + 4.2], ["blot", f.king[0] + 2.8, f.king[1] + 2.6], ["wisp", f.king[0] - 2.4, f.king[1] - 1.6], ["bomber", f.king[0] + 0.4, f.king[1] + 3.7], ["brute", f.king[0] + 4.6, f.king[1] - 1], ["blot", f.king[0] - 4.6, f.king[1] - 1.4], ["spitter", f.king[0] - 6.2, f.king[1] - 2.2], ["skitter", f.king[0] - 1.6, f.king[1] + 3.4]];
    for (const [t, x, z] of crowd) face(w.spawn(t, x, z), 0.9);
    w.events = [];
    v.cinematic = f.cam;
    v.setStage("meadow"); v.clearEffects();
    v.ground.mesh.material.uniforms.uFog.value.set(0x3a2280);
    // Ciel d'orage : dégradé violet, lune et nuages.
    const sky = document.createElement("canvas"); sky.width = 1024; sky.height = 576; const q = sky.getContext("2d");
    const gr = q.createLinearGradient(0, 0, 0, 576); gr.addColorStop(0, "#1c0f4a"); gr.addColorStop(0.3, "#43269a"); gr.addColorStop(0.5, "#6a3cb4"); gr.addColorStop(0.58, "#3a2280"); gr.addColorStop(1, "#3a2280"); q.fillStyle = gr; q.fillRect(0, 0, 1024, 576);
    const mx = f.moon[0] * 1024, my = f.moon[1] * 576; const mg = q.createRadialGradient(mx, my, 10, mx, my, 260); mg.addColorStop(0, "rgba(255,214,190,.85)"); mg.addColorStop(0.25, "rgba(230,140,220,.4)"); mg.addColorStop(1, "rgba(140,80,220,0)"); q.fillStyle = mg; q.fillRect(0, 0, 1024, 320);
    let z = 9; const rn = () => (z = (z * 16807) % 2147483647) / 2147483647;
    for (let i = 0; i < 70; i++) { const cx = rn() * 1024, cy = 40 + rn() * 190, r = 30 + rn() * 70; const cg = q.createRadialGradient(cx, cy + r * 0.3, 0, cx, cy, r); cg.addColorStop(0, "rgba(38,18,96,.5)"); cg.addColorStop(1, "rgba(38,18,96,0)"); q.fillStyle = cg; q.save(); q.translate(0, cy); q.scale(1, 0.45); q.translate(0, -cy); q.fillRect(cx - r, cy - r, 2 * r, 2 * r); q.restore(); }
    const T3 = await import("/node_modules/.vite/deps/three.js"); const tx = new T3.CanvasTexture(sky); tx.colorSpace = T3.SRGBColorSpace; v.scene.background = tx;
    w.zones.push({ alive: true, kind: "fire", x: f.king[0] - 0.2, z: f.king[1] + 0.4, r: 3.1, t: 1, duration: 99, tick: 0, damage: 0, dx: 0, dz: 0, len: 0, spin: 0, owner: null, fused: false });
    for (let i = 0; i < 26; i++) v.frame(w, 1, 0.03, 0.03, 0);
    v.burst(P.x + 0.6, 1.6, P.z, 40, 0xffe27a, 5, { shape: 1, size: 0.13, life: 1.2, gravity: -2 });
    for (let i = 0; i < 4; i++) v.frame(w, 1, 0.03, 0.03, 0);
    // Glyphe et titre.
    const c = document.createElement("canvas"); c.width = f.w; c.height = f.h; c.style.cssText = "position:fixed;inset:0;z-index:99"; document.body.append(c);
    const x = c.getContext("2d");
    const g1 = x.createLinearGradient(0, 0, 0, f.h); g1.addColorStop(0, "rgba(13,8,40,.5)"); g1.addColorStop(0.36, "rgba(13,8,40,.12)"); g1.addColorStop(0.5, "rgba(13,8,40,0)"); g1.addColorStop(0.85, "rgba(13,8,40,0)"); g1.addColorStop(1, "rgba(13,8,40,.5)");
    x.fillStyle = g1; x.fillRect(0, 0, f.w, f.h);
    x.lineJoin = x.lineCap = "round";
    const pts = f.bolt;
    const trace = (jit) => { x.beginPath(); pts.forEach(([a, b2], i) => { const q = [a + jit * Math.sin(i * 7), b2 + jit * Math.cos(i * 5)]; i ? x.lineTo(...q) : x.moveTo(...q); }); };
    x.globalCompositeOperation = "lighter";
    for (const [k, col, bl] of [[2.6, "rgba(140,90,255,.35)", 60], [1.7, "rgba(170,120,255,.55)", 30]]) { x.shadowColor = "#8a5aff"; x.shadowBlur = bl; x.strokeStyle = col; x.lineWidth = f.width * k; trace(0); x.stroke(); }
    x.globalCompositeOperation = "source-over"; x.shadowBlur = 0;
    x.strokeStyle = "#7a4be8"; x.lineWidth = f.width * 1.35; trace(0); x.stroke();
    x.strokeStyle = "#cdb6ff"; x.lineWidth = f.width; trace(0); x.stroke();
    x.strokeStyle = "#ffffff"; x.lineWidth = f.width * 0.46; trace(0); x.stroke();
    // Étincelles le long du tracé.
    let s = 5; const rnd = () => (s = (s * 16807) % 2147483647) / 2147483647;
    for (let i = 0; i < 90; i++) { const k = Math.floor(rnd() * (pts.length - 1)), u = rnd(); const px = pts[k][0] + (pts[k + 1][0] - pts[k][0]) * u + (rnd() - 0.5) * f.width * 5, py = pts[k][1] + (pts[k + 1][1] - pts[k][1]) * u + (rnd() - 0.5) * f.width * 5; const r = f.width * (0.05 + rnd() * 0.16); x.fillStyle = ["#fff", "#ffe27a", "#cdb6ff"][i % 3]; x.beginPath(); x.moveTo(px, py - r * 2); x.lineTo(px + r * 0.6, py); x.lineTo(px, py + r * 2); x.lineTo(px - r * 0.6, py); x.fill(); }
    const T = f.title;
    await document.fonts.load(`800 ${T.size}px "Grenze Gotisch"`);
    x.textAlign = "center"; x.textBaseline = "alphabetic";
    const word = (txt, px, py, size, fill, edge) => {
      x.font = `800 ${size}px "Grenze Gotisch"`;
      x.shadowColor = "rgba(6,3,20,.8)"; x.shadowBlur = size * 0.16; x.shadowOffsetY = size * 0.05;
      x.lineWidth = size * 0.13; x.strokeStyle = "#1b1040"; x.strokeText(txt, px, py); x.shadowBlur = 0; x.shadowOffsetY = 0;
      for (let i = Math.round(size * 0.055); i > 0; i--) { x.fillStyle = edge; x.fillText(txt, px, py + i); }
      x.fillStyle = fill; x.fillText(txt, px, py);
    };
    if (T.one) {
      x.font = `800 ${T.size}px "Grenze Gotisch"`;
      const a = x.measureText("Glyph").width, z = x.measureText("storm").width, x0 = T.x - (a + z) / 2;
      word("storm", x0 + a + z / 2, T.y + T.size * 0.2, T.size, "#ffc94a", "#b0521a"); word("Glyph", x0 + a / 2, T.y + T.size * 0.2, T.size, "#fff3d6", "#6a4be0");
    } else { word("storm", T.x + T.size * 0.28, T.y + T.size * 0.84, T.size, "#ffc94a", "#b0521a"); word("Glyph", T.x - T.size * 0.3, T.y + T.size * 0.12, T.size, "#fff3d6", "#6a4be0"); }
  }, f);
  await p.waitForTimeout(300);
  await p.screenshot({ path: `${dir}/${name}.png` });
}));
await b.close();
