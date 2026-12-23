// Coût processeur d'une image en pleine mêlée (hors carte graphique) : node tools/perf.mjs [monde]
import { createRequire } from "node:module";
const { chromium } = createRequire(import.meta.url)("playwright");
const b = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"] });
const p = await b.newPage({ viewport: { width: 320, height: 180 } });
await p.route(/crazygames/, (r) => r.abort());
await p.goto(`${process.env.BASE ?? "http://127.0.0.1:5199"}/index.html?debug&manual&auto=expert&hp=300&power=0&time=385&stage=${process.argv[2] ?? "meadow"}`);
await p.waitForFunction(() => window.__gs, null, { timeout: 60000 });
console.log(await p.evaluate(async () => {
  const g = window.__gs;
  g.view.setQuality(0, 0.2);
  const w = g.world;
  for (let i = 0; i < 190; i++) w.spawn(["blot", "skitter", "brute", "wisp"][i % 4], w.player.x + Math.cos(i) * (6 + i % 9), w.player.z + Math.sin(i) * (6 + i % 7));
  const time = (o, k) => { const f = o[k]; const r = { t: 0 }; o[k] = function (...a) { const s = performance.now(); const v = f.apply(this, a); r.t += performance.now() - s; return v; }; return r; };
  const step = time(w, "step"), draw = time(g.view, "frame"), hud = time(g.hud, "update"), bot = time(g, "driveBot"), gl = time(g.view.post, "render"), snd = time(g.audio, "event");
  let max = 0, n = 0, en = 0; const t0 = performance.now();
  for (; n < 420; n++) { const s = performance.now(); g.frame(1 / 60); max = Math.max(max, performance.now() - s); en += w.enemies.length; if (n % 30 === 0) await new Promise((r) => setTimeout(r, 5)); }
  const a = (r) => +(r.t / n).toFixed(2);
  return JSON.stringify({ total: +((performance.now() - t0) / n).toFixed(2), simulation: a(step), vue: a(draw), dontGL: a(gl), hud: a(hud), robot: a(bot), son: a(snd), max: +max.toFixed(1), monstres: Math.round(en / n), appels: g.view.renderer.info.render.calls, tas: Math.round(performance.memory.usedJSHeapSize / 1e6) });
}));
await b.close();
