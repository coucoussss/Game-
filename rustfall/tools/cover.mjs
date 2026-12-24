/** Couvertures : vraie image du jeu, mise en scène. node tools/cover.mjs dossier largeur hauteur */
import { chromium } from "/opt/node22/lib/node_modules/playwright/index.mjs";
const [, , dir, W, H] = process.argv;
const b = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"] });
const p = await b.newPage({ viewport: { width: +W, height: +H } });
p.setDefaultTimeout(0); p.on("pageerror", (e) => console.log("ERREUR", e.message));
await p.route("**/crazygames-sdk-v3.js", (r) => r.abort());
await p.goto("http://localhost:5311/?map=town", { waitUntil: "domcontentloaded" }); await p.waitForFunction("window.__ready", null, { timeout: 90000 });
await p.evaluate(async ([W, H]) => {
  const off = __game.stage; const paint = off.post.render.bind(off.post); off.post.render = () => {}; off.idle = () => {};
  const g = __game; const tall = H > W; const sq = H === W; const st = g.stage;
  g.profile.taught = true; g.profile.main = "m4"; g.pick = { mode: "mission", index: 2, arena: 0, hard: false }; while (!st.view.has("m4")) await g.spare();
  const { loadExtra } = await import("/src/render/assets.ts"); await st.addPeople((await loadExtra({ guns: false, people: true }, () => {})).people); g.start(); g.controls.free = true; g.simulate = () => {};
  const w = g.world; const s = g.controls.state; w.enemies.length = 0; w.p.x = 0; w.p.z = 2; s.yaw = w.p.yaw = -0.5; s.pitch = tall ? 0.03 : 0.02; w.p.pitch = s.pitch;
  const at = (id, f, r, y = 0, state = "fire", turn = 0) => { const e = w.spawn(id, w.p.x - Math.sin(s.yaw) * f + Math.cos(s.yaw) * r, w.p.z - Math.cos(s.yaw) * f - Math.sin(s.yaw) * r); e.state = state; e.t = 1; e.yaw = s.yaw + turn; if (y) e.y = y; return e; };
  // Un otage libéré court à côté du joueur.
  const h = w.mission.hostages[0]; h.state = "follow"; h.x = w.p.x - Math.sin(s.yaw) * 3.3 - Math.cos(s.yaw) * (tall ? 0.8 : 1.7); h.z = w.p.z - Math.cos(s.yaw) * 3.3 + Math.sin(s.yaw) * (tall ? 0.8 : 1.7); h.yaw = s.yaw; w.mission.hostages.length = 1;
  const k = tall ? 0.36 : sq ? 0.6 : 1;
  at("trooper", tall ? 3.9 : 3.1, -0.62 * k, 0, "fire", 0.12); at("elite", 5.4, 2.2 * k, 0, "fire", -0.2); at("trooper", 6.4, -2.9 * k, 0, "fire", 0.3); at("heavy", 9.5, 1.5 * k, 0, "fire"); at("runner", 7.2, -5 * k, 0, "move", 0.4); at("drone", 7.4, 3.5 * k, 3.1, "move"); at("drone", 9, -4 * k, 3.6, "move");
  st.fov = tall ? 72 : sq ? 66 : 58; st.shakeScale = 0; const real = st.draw; st.draw = () => {}; const step = (dt) => real.call(st, w, dt, s);
  for (let i = 0; i < 8; i++) step(0.05);
  const fx = (f, r) => [w.p.x - Math.sin(s.yaw) * f + Math.cos(s.yaw) * r, w.p.z - Math.cos(s.yaw) * f - Math.sin(s.yaw) * r];
  const [bx, bz] = fx(12, -6 * k); st.fx.boom(bx, 1.1, bz, 6); const [cx, cz] = fx(17, 7 * k); st.fx.boom(cx, 1, cz, 6); st.shake = 0;
  for (let i = 0; i < 5; i++) step(0.05);
  w.events.length = 0; st.event(w, { k: "shot", weapon: "m4", last: false, hits: [] });
  st.punch = 0; st.shake = 0; step(0.004);
  st.post.render = paint; step(0.0005); st.draw = () => {};
  document.getElementById("hud").hidden = true; document.getElementById("ui").innerHTML = "";
  const t = document.createElement("div"); const u = tall ? W * 0.23 : sq ? W * 0.215 : H * 0.25;
  t.innerHTML = "Rustfall"; t.style.cssText = `position:fixed;left:0;right:0;top:${tall ? 5 : 3.5}%;text-align:center;font:700 ${u}px/1 "Barlow Condensed";letter-spacing:-.02em;color:#fff;text-shadow:0 .02em .02em #ff8c32,0 .05em .22em rgba(0,0,0,.75)`;
  const v = document.createElement("div"); v.style.cssText = "position:fixed;inset:0;background:linear-gradient(180deg,rgba(8,10,12,.62),rgba(8,10,12,0) 34%),radial-gradient(ellipse at center,transparent 58%,rgba(0,0,0,.42))"; document.body.append(v, t);
  await new Promise((r) => setTimeout(r, 300));
}, [+W, +H]);
await p.screenshot({ path: `${dir}/cover-${W}x${H}.png` }); await b.close();
