/** Captures de contrôle, image par image (le rendu logiciel est trop lent pour tourner en continu).
 *  node tools/shot.mjs dossier larg haut "script JS (dans la page, async)" … — `one(n)` dessine n images, `play(type)` lance une partie figée,
 *  `put(type, avant, côté)` pose un robot devant le joueur, `g` est le jeu. Q=low|medium|high, SCALE=résolution interne. */
import { mkdirSync } from "node:fs";
import { chromium } from "/opt/node22/lib/node_modules/playwright/index.mjs";
const [, , dir, w, h, ...jobs] = process.argv; mkdirSync(dir, { recursive: true });
const b = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"] });
const p = await b.newPage({ viewport: { width: +w, height: +h } }); p.setDefaultTimeout(0);
p.on("console", (m) => { if (["error", "warning"].includes(m.type()) && !/GPU stall|ReadPixels|parallel_shader/.test(m.text())) console.log(m.type(), m.text().slice(0, 900)); });
p.on("pageerror", (e) => console.log("ERREUR", e.message));
await p.goto(process.env.URL ?? "http://localhost:5311/", { waitUntil: "domcontentloaded" });
await p.waitForFunction("window.__ready", null, { timeout: +(process.env.TO ?? 90000) });
await p.evaluate(([q, k, lang]) => {
  const g = (window.g = __game); const st = g.stage; const d = { draw: st.draw.bind(st), idle: st.idle.bind(st), showcase: st.showcase.bind(st) }; st.draw = st.idle = st.showcase = () => {};
  g.governor = () => {}; g.profile.settings.quality = q; g.profile.settings.lang = lang; g.applySettings(); st.scale = k; st.resize();
  window.one = (n = 1, dt = 0.016) => { for (let i = 0; i < n; i++) { if (g.world && !["arm", "home", "missions"].includes(g.screen)) d.draw(g.world, dt, g.controls.state); else if (g.screen === "arm") d.showcase(g.sel, dt); else d.idle(dt, g.screen !== "home"); } };
  const sim = g.simulate.bind(g);
  window.play = () => { g.controls.touch = false; g.start(); g.controls.free = true; g.hud.lock(false); g.simulate = () => {}; g.world.breakT = 99; window.sim = (n) => { for (let i = 0; i < n; i++) sim(g.world, 1 / 60); }; sim(g.world, 1 / 60); return g.world; };
  /** Avance de n images sans les dessiner (rapide), puis dessine la dernière. */
  window.roll = (n, ticks = 2) => { const c = st.post.render; st.post.render = () => {}; for (let i = 0; i < n; i++) { sim2(ticks); one(1, ticks / 60); } st.post.render = c; one(1, 0.001); };
  const sim2 = (n) => { if (window.sim) window.sim(n); };
  window.kill = (push = 3) => { const w = g.world; const a = g.controls.state.yaw; for (const e of w.enemies) if (e.state !== "dead") w.damage(e, 9999, false, e.x, e.y + 1.2 * e.def.height / 1.8, e.z, false, -Math.sin(a), -Math.cos(a), push); };
  window.put = (t, f, s, o = {}) => { const w = g.world; const a = g.controls.state.yaw; const e = w.spawn(t, w.p.x - Math.sin(a) * f + Math.cos(a) * s, w.p.z - Math.cos(a) * f - Math.sin(a) * s); if (t === "drone") e.y = e.alt; e.state = "move"; e.stun = 99; return Object.assign(e, o); };
}, [process.env.Q ?? "high", +(process.env.SCALE ?? 1), process.env.LANG2 ?? "en"]);
for (const [i, j] of jobs.entries()) { const t = Date.now(); const r = await p.evaluate(`(async()=>{${j}})()`); if (r !== undefined) console.log(i, JSON.stringify(r)); await p.waitForTimeout(120); await p.evaluate(() => document.getAnimations().forEach((a) => { try { a.finish(); } catch { } })); await p.screenshot({ path: `${dir}/s${i}.png` }); console.log(i, Date.now() - t, "ms"); }
await b.close();
