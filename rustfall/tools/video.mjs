/** Vidéo image par image, vrai jeu joué par le robot. node tools/video.mjs dossier plan largeur hauteur [images max] */
import { existsSync, mkdirSync } from "node:fs";
import { chromium } from "/opt/node22/lib/node_modules/playwright/index.mjs";
const SHOTS = {
  a: { c: 1, main: "ak", sec: 4.5, seed: 4 }, b: { c: 3, main: "shotgun", sec: 4, seed: 9 },
  c: { c: 2, main: "ak", sec: 4, seed: 2 }, d: { c: 1, main: "ak", sec: 4.5, seed: 6, boss: true },
};
const [, , dir, id, W, H, cap = "9999"] = process.argv; const q = SHOTS[id]; mkdirSync(dir, { recursive: true });
const b = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"] });
const p = await b.newPage({ viewport: { width: +W, height: +H }, locale: "en-US" }); p.on("console", (m) => m.text().startsWith("plan") && console.log(id, m.text())); p.on("pageerror", (e) => console.log("ERREUR", e.message));
await p.route("**/crazygames-sdk-v3.js", (r) => r.abort());
await p.goto("http://localhost:5311/", { waitUntil: "domcontentloaded" }); await p.waitForFunction("window.__ready", null, { timeout: 90000 });
await p.evaluate(async (q) => {
  const { Bot } = await import("/src/core/bot.ts"); const g = __game; const st = g.stage; g.profile.settings.quality = q.q ?? "medium"; g.applySettings(); const draw = st.draw.bind(st);
  Object.assign(g.profile, { taught: true, contract: q.c, main: q.main, weapons: { ak: 5, pistol: 3, shotgun: 5 } }); g.contract = q.c;
  g.governor = () => {}; g.frame = () => {}; const c = g.controls.state; let w; st.draw = () => {}; const event = st.event; g.audio.play = () => {};
  const begin = () => {
    const rnd = Math.random; Math.random = () => q.seed / 100; g.start(); Math.random = rnd; g.controls.free = true; w = g.world; const bot = new Bot(w, 0.6);
    // La vue suit le robot avec l'inertie d'une main.
    g.controls.sample = () => { bot.update(); const i = bot.input; const dy = Math.atan2(Math.sin(i.yaw - c.yaw), Math.cos(i.yaw - c.yaw)); Object.assign(c, i, { yaw: c.yaw + Math.max(-0.075, Math.min(0.075, dy * 0.2)), pitch: c.pitch + Math.max(-0.05, Math.min(0.05, (i.pitch - c.pitch) * 0.2)) }); return c; };
    if (q.boss) { w.wave = w.waves - 1; w.breakT = 0.1; w.perks.set("blast", 2); w.perks.set("rate", 2); }
  };
  const adv = () => { w.p.hp = Math.max(w.p.hp, w.p.max * 0.55); g.acc = 1 / 60; g.simulate(w, 1e-9); if (g.screen === "perks") { w.choose(0); g.show("play"); } };
  // Premier passage sans image : note chaque instant, pour ne filmer que le plus intense.
  begin(); st.idle = () => {}; const sc = []; const T = 85 * 60; let acc = 0; st.event = (_, e) => { if (e.k === "kill") acc += 60; if (e.k === "boom") acc += 45; };
  for (let i = 0; i < T && (w.phase === "play" || w.phase === "perks"); i++) {
    adv(); let v = acc; acc = 0; const fx = -Math.sin(c.yaw), fz = -Math.cos(c.yaw);
    for (const e of w.enemies) { if (e.state === "dead") continue; const dx = e.x - w.p.x, dz = e.z - w.p.z, d = Math.hypot(dx, dz); if ((dx * fx + dz * fz) / d > 0.86 && w.level.clear(w.p.x, w.eyeY, w.p.z, e.x, e.y + 1, e.z)) v += (e.def.id === "boss" ? 6 : 1) / (0.35 + d / 9); }
    for (const o of [-0.62, -0.36, -0.12, 0.12, 0.36, 0.62]) { const h = w.level.ray(w.p.x, w.eyeY, w.p.z, -Math.sin(c.yaw + o), 0, -Math.cos(c.yaw + o), 60); if (h && h.t < 5) v -= 1.2; } if (w.gun.reload > 0) v -= 0.8; sc.push(v);
  }
  const L = Math.round(q.sec * 60); let sum = 0, best = -1e9, start = 0; for (let i = 0; i < sc.length; i++) { sum += sc[i]; if (i >= L) sum -= sc[i - L]; if (i >= L && sum > best) { best = sum; start = i - L; } }
  st.event = event; begin(); for (let i = 0; i < start; i++) adv(); console.log("plan", start / 60, best);
  // Ombres figées et pastilles sous les robots : quatre fois moins de travail pour le rendu logiciel.
  st.renderer.shadowMap.autoUpdate = false; st.renderer.shadowMap.needsUpdate = true; st.robots.shadows = false;
  st.fx.clear(); Object.assign(st, { punch: 0, shake: 0, roll: 0 }); Object.assign(st.view, { back: 0, backV: 0, rise: 0, riseV: 0, rollK: 0 }); g.hud.reset(); g.hud.lock(false);
  const paint = st.post.render.bind(st.post); window.__skip = (b) => { st.post.render = b ? () => {} : paint; }; __skip(true); for (let i = 0; i < 5; i++) draw(w, 0.03, c); __skip(false);
  const seen = new WeakMap(); let now = 0;
  window.__next = () => { adv(); adv(); now += 1 / 30; draw(w, 1 / 30, c); g.hud.update(w, 1 / 30, st.camera, true); for (const a of document.getAnimations()) { if (!seen.has(a)) { seen.set(a, now); a.pause(); } const at = (now - seen.get(a)) * 1000; if (at >= a.effect.getComputedTiming().endTime) a.finish(); else a.currentTime = at; } };
}, q);
const n = Math.min(+cap, Math.round(q.sec * 30)); const t0 = Date.now();
p.setDefaultTimeout(0);
for (let i = 0; i < n; i++) {
  const file = `${dir}/${id}${String(i).padStart(4, "0")}.jpg`; const done = existsSync(file);
  // Reprise : les images déjà faites sont rejouées sans être dessinées, juste pour retrouver l'état.
  await p.evaluate((k) => { __skip(k); __next(); }, done); if (done) continue;
  await p.screenshot({ path: file, type: "jpeg", quality: 94 }); }
console.log(id, n, Math.round((Date.now() - t0) / n), "ms/image"); await b.close();
