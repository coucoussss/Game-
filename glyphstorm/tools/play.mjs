// Lance le jeu et capture plusieurs instants : node tools/play.mjs <paramètres d'URL> <préfixe> <secondes,séparées> [largeur] [hauteur] [touch]
import { createRequire } from "node:module";
const { chromium } = createRequire(import.meta.url)("playwright");
const [query, out, times, w = 1280, h = 720, touch] = process.argv.slice(2);
const b = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"] });
const c = await b.newContext({ viewport: { width: +w, height: +h }, hasTouch: !!touch, isMobile: !!touch, locale: process.env.LOC ?? "en-US" });
const p = await c.newPage();
await p.route(/crazygames/, (r) => r.abort());
p.on("console", (m) => ["error", "warning"].includes(m.type()) && !/ERR_FAILED/.test(m.text()) && console.log(m.type(), m.text().slice(0, 900)));
p.on("pageerror", (e) => console.log("pageerror", e.stack.slice(0, 600)));
const t0 = Date.now();
await p.goto(`${process.env.BASE ?? "http://127.0.0.1:5199"}/index.html?debug&manual&preserve&${query}`);
await p.waitForFunction(() => window.__gs, null, { timeout: 60000 });
console.log("chargé en", Date.now() - t0, "ms");
await p.evaluate(() => { window.__gs.profile.data.settings.quality = 'high'; window.__gs.applySettings(); });
let now = 0;
for (const [i, s] of times.split(",").map(Number).entries()) {
  // Avance simulée : pas fixe de 1/30 s, peu d'images rendues, puis une rafale normale avant la photo.
  const r = await p.evaluate(({ adv }) => {
    const g = window.__gs;
    const f = g.view.frame;
    const t = performance.now();
    g.view.frame = () => {};
    for (let k = 0; k < Math.max(0, adv - 0.7) * 30; k++) g.frame(1 / 30);
    g.view.frame = f;
    for (let k = 0; k < 18; k++) g.frame(0.035);
    const w = g.world;
    return { state: g.state, phase: w.phase, t: +w.time.toFixed(1), n: w.enemies.length, hp: Math.round(w.player.hp), lvl: w.player.level, ms: Math.round(performance.now() - t), calls: g.view.renderer.info.render.calls };
  }, { adv: s - now });
  now = s;
  console.log(JSON.stringify(r));
  await p.waitForTimeout(150);
  await p.screenshot({ path: `${out}${i}.png` });
}
await b.close();
