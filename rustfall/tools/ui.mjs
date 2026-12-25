/** Contrôle d'interface : débordements, textes trop petits, captures. node tools/ui.mjs dossier largeur hauteur [fr] [tactile] */
import { mkdirSync } from "node:fs";
import { chromium } from "/opt/node22/lib/node_modules/playwright/index.mjs";
const [, , dir, W, H, lang = "en", touch] = process.argv; mkdirSync(dir, { recursive: true });
const b = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"] });
const p = await (await b.newContext({ viewport: { width: +W, height: +H }, hasTouch: !!touch, isMobile: !!touch })).newPage(); p.on("pageerror", (e) => console.log("ERREUR", e.message));
await p.goto(process.env.URL ?? "http://localhost:5311/", { waitUntil: "domcontentloaded" }); await p.waitForFunction("window.__ready", null, { timeout: 90000 });
await p.evaluate(({ lang, touch }) => {
  const g = __game; g.profile.settings.lang = lang; g.controls.touch = !!touch; g.controls.sync(); g.profile.settings.quality = "medium"; g.applySettings(); g.profile.contract = 8; g.pick.index = 2; g.profile.stars = { contact: 7, streets: 5, hostages: 1 }; g.recenter = true; g.profile.credits = 12345; g.profile.weapons = { ak: 4, pistol: 2, shotgun: 1 }; const st = g.stage;
  const d = { draw: st.draw.bind(st), idle: st.idle.bind(st), showcase: st.showcase.bind(st) }; st.draw = st.idle = st.showcase = () => {}; window.__one = () => { if (g.world) d.draw(g.world, 0.02, g.controls.state); else if (g.screen === "arm") d.showcase(g.sel, 0.1); else d.idle(0.1, false); };
}, { lang, touch });
const steps = { home: "g.show('home')", arm: "g.show('arm')", missions: "g.show('missions')", survival: "g.pick.mode='endless';g.show('home')", brief: "g.pick.mode='mission';g.show('brief');document.getElementById('go').hidden=false", settings: "g.show('settings')", play: "g.pick.mode='mission';g.pick.index=0;g.start();g.controls.free=true;g.hud.lock(false);for(let i=0;i<60;i++)g.simulate(g.world,1/60)", pause: "g.pause()", perks: "g.show('play');g.world.waveKilled=0;g.world.phase='perks';g.world.roll();g.show('perks')", use: "g.show('play');g.world.phase='play';g.simulate=()=>{};g.world.mission.prompt={kind:'hostage',need:1.6,have:.8};for(const k of ['damage','rate','shock','armor','speed'])g.world.perks.set(k,1);g.controls.offerUse(true);g.controls.showState('pistol',2,'hostage',true);g.hud.update(g.world,.016,g.stage.camera,true)", downed: "g.world.phase='dead';g.show('downed')", end: "g.world.score=48250;g.world.mission.index=2;g.world.mission.found=1;g.finish(true)" };
// ONLY=home,arm,… : une partie des écrans ; SCALE : définition interne (le texte, lui, reste net).
const only = process.env.ONLY?.split(","); await p.evaluate((k) => { __game.stage.scale = k; __game.stage.resize(); }, +(process.env.SCALE ?? 1));
for (const [k, j] of Object.entries(steps)) {
  if (only && !only.includes(k)) continue;
  await p.evaluate(`{const g=__game;${j};__one();__one()}`); await p.waitForTimeout(500); await p.evaluate(() => document.getAnimations().forEach((a) => { try { a.finish(); } catch { } }));
  const bad = await p.evaluate(() => { const out = []; for (const e of document.querySelectorAll("#ui *, #hud *")) { const r = e.getBoundingClientRect(); if (!r.width || getComputedStyle(e).visibility === "hidden") continue; const own = [...e.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim()); if (!own || e.classList.contains("sr")) continue; const f = parseFloat(getComputedStyle(e).fontSize); if (f < 11) out.push(`petit ${f.toFixed(1)} « ${e.textContent.slice(0, 20)} »`); if (e.closest(".sr, .shelf, .jobs, .set, #marks, #nums, #feed")) continue; if (r.left < -1 || r.right > innerWidth + 1 || r.top < -1 || r.bottom > innerHeight + 1) out.push(`hors écran « ${e.textContent.slice(0, 24)} »`); if (e.scrollWidth > e.clientWidth + 2 && getComputedStyle(e).display !== "inline" && e.clientWidth) out.push(`déborde « ${e.textContent.slice(0, 24)} »`); } return out; });
  if (bad.length) console.log(`${W}x${H} ${lang} ${k}:`, bad.slice(0, 5).join(" ; "));
  await p.screenshot({ path: `${dir}/${k}.png` });
}
await b.close(); console.log(W, H, lang, "vérifié");
