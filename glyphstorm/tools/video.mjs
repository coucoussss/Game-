// Plan de vidéo de présentation, image par image : node tools/video.mjs <dossier> <plan> <largeur> <hauteur> [zoom] [images max]
// Vrai jeu, joué par le robot ; ses sorts sont tracés à l'écran comme le ferait une personne, avec le même ralenti.
import { createRequire } from "node:module";
import { mkdirSync } from "node:fs";
const { chromium } = createRequire(import.meta.url)("playwright");
const SHOTS = {
  a: { q: "stage=meadow&time=150&seed=5&hp=60", warm: 7, sec: 4.2, want: ["zigzag", "triangle", "line"] },
  b: { q: "stage=ember&time=235&seed=3&hp=60", warm: 5, sec: 4.4, want: ["triangle", "circle", "zigzag"] },
  c: { q: "stage=library&time=300&seed=7&hp=60", warm: 5, sec: 4.4, want: ["spiral", "star", "vee"] },
  d: { q: "stage=meadow&time=417&seed=2&hp=60", warm: 7, sec: 5, want: ["line", "triangle", "star"] },
};
const [dir, id, W, H, zoom = "1", cap = "9999"] = process.argv.slice(2);
const shot = SHOTS[id];
const FPS = 30;
mkdirSync(dir, { recursive: true });
const b = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"] });
const c = await b.newContext({ viewport: { width: Math.round(W / zoom), height: Math.round(H / zoom) }, deviceScaleFactor: +zoom, locale: "en-US" });
const p = await c.newPage();
p.on("pageerror", (e) => console.log("pageerror", e.stack.slice(0, 500)));
await p.route(/crazygames/, (r) => r.abort());
await p.goto(`http://127.0.0.1:5199/index.html?debug&manual&preserve&auto=average&${shot.q}`);
await p.waitForFunction(() => window.__gs, null, { timeout: 60000 });
await p.evaluate(async ({ warm, want }) => {
  const g = window.__gs;
  const { IDEAL, resample } = await import("/src/core/glyphs.ts");
  g.profile.data.settings.quality = "high";
  g.applySettings();
  g.tutorial.update = () => {};
  g.tutorial.root.style.display = "none";
  document.head.insertAdjacentHTML("beforeend", "<style>.pausebtn,.tip{display:none!important}</style>");
  const vf = g.view.frame;
  g.view.frame = () => {};
  for (let k = 0; k < warm * 30; k++) { if (k > (warm - 3) * 30) g.bot.wait = 99; g.frame(1 / 30); }
  g.view.frame = vf;
  for (let k = 0; k < 10; k++) g.frame(1 / 30);
  let turn = 0, gap = 0.25, draw = null, sid = 1000;
  const base = g.driveBot.bind(g);
  g.driveBot = () => {
    const bot = g.bot;
    bot.wait = 99;
    base(g.world);
  };
  const seen = new WeakMap();
  let now = 0;
  window.__next = (dt) => {
    now += dt;
    if (!draw && (gap -= dt) <= 0 && g.world.phase === "play") {
      // Cible : le monstre le mieux entouré à portée d'écran.
      const w = g.world, P = w.player;
      const near = w.enemies.filter((e) => Math.hypot(e.x - P.x, e.z - P.z) < 8.5);
      let best = null, bs = -1;
      for (const e of near) { const s = near.filter((o) => Math.hypot(o.x - e.x, o.z - e.z) < 2.6).length + (w.boss === e ? 20 : 0); if (s > bs) { bs = s; best = e; } }
      const glyph = want[turn++ % want.length];
      if (best) {
        const u = Math.min(innerWidth, innerHeight);
        const at = glyph === "circle" ? g.view.toScreen(P.x, 0.6, P.z) : g.view.toScreen(best.x, 0.4, best.z);
        const me = g.view.toScreen(P.x, 0.6, P.z);
        let pts;
        if (glyph === "line") {
          const l = Math.hypot(at.x - me.x, at.y - me.y) || 1, ux = (at.x - me.x) / l, uy = (at.y - me.y) / l;
          pts = [{ x: me.x + ux * u * 0.08, y: me.y + uy * u * 0.08 }, { x: me.x + ux * u * 0.5, y: me.y + uy * u * 0.5 }];
        } else {
          const I = IDEAL[glyph], xs = I.map((q) => q.x), ys = I.map((q) => q.y);
          const cx = (Math.min(...xs) + Math.max(...xs)) / 2, cy = (Math.min(...ys) + Math.max(...ys)) / 2, sc = (u * 0.3) / Math.max(Math.max(...xs) - Math.min(...xs), Math.max(...ys) - Math.min(...ys));
          const m = u * 0.2;
          const ox = Math.min(innerWidth - m, Math.max(m, at.x)), oy = Math.min(innerHeight * 0.76, Math.max(innerHeight * 0.27, at.y));
          pts = I.map((q) => ({ x: ox + (q.x - cx) * sc, y: oy + (q.y - cy) * sc }));
        }
        // Tremblement léger d'une main.
        pts = resample(pts, 72).map((q, i) => ({ x: q.x + Math.sin(i * 0.31 + turn) * u * 0.004, y: q.y + Math.cos(i * 0.23 + turn) * u * 0.004 }));
        draw = { glyph, pts, t: 0, dur: glyph === "line" ? 0.3 : 0.62, s: { id: sid++, touch: false, points: [pts[0]], start: performance.now(), length: 0 } };
        w.player.cooldowns && (w.player.cooldowns[glyph] = 0);
        g.input.stroke = draw.s;
      }
    }
    if (draw) {
      draw.t += dt;
      const k = Math.min(1, draw.t / draw.dur), e = k * k * (3 - 2 * k);
      const n = Math.max(1, Math.round(e * draw.pts.length));
      while (draw.s.points.length < n) { const a = draw.s.points.at(-1), q = draw.pts[draw.s.points.length]; draw.s.length += Math.hypot(q.x - a.x, q.y - a.y); draw.s.points.push(q); }
      if (k >= 1) { const s = draw.s; draw = null; gap = 0.55; g.input.stroke = null; g.view.strokes.setLive(null, null); g.hud.hint(null); g.releaseStroke(s); }
    }
    g.frame(dt);
    // Les animations CSS suivent le temps de la vidéo, pas celui du rendu.
    for (const a of document.getAnimations()) { if (!seen.has(a)) { seen.set(a, now); a.pause(); } const end = a.effect.getComputedTiming().endTime; const at = (now - seen.get(a)) * 1000; if (at >= end) a.finish(); else a.currentTime = at; }
  };
}, shot);
const n = Math.min(+cap, Math.round(shot.sec * FPS));
const t0 = Date.now();
for (let i = 0; i < n; i++) {
  await p.evaluate((dt) => window.__next(dt), 1 / FPS);
  await p.screenshot({ path: `${dir}/${id}${String(i).padStart(4, "0")}.jpg`, type: "jpeg", quality: 95 });
}
console.log(id, n, "images,", Math.round((Date.now() - t0) / n), "ms/image");
await b.close();
