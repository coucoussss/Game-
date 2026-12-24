/** Bout en bout, dans un vrai navigateur, avec un faux SDK. node tools/e2e.mjs scénario [dossier de captures] */
import { chromium, devices } from "/opt/node22/lib/node_modules/playwright/index.mjs";
const [, , only, dir] = process.argv;
let ko = 0;
const ok = (c, m) => { console.log(c ? "  ok" : "  ÉCHEC", m); if (!c) ko++; };
const b = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"] });
const sdkMock = (mode) => `window.__log=[];window.__ad=${JSON.stringify(mode)};window.__mem=JSON.parse(sessionStorage.__mem||"{}");
window.CrazyGames={SDK:{init:async()=>{__log.push("init")},environment:"crazygames",game:new Proxy({settings:{muteAudio:false}},{get:(o,k)=>k==="settings"?o.settings:k==="addSettingsChangeListener"?(f=>{window.__mute=f}):()=>__log.push(k)}),
user:{systemInfo:{locale:"en-US",device:{type:"desktop"}}},data:{getItem:k=>__mem[k]??null,setItem:(k,v)=>{__mem[k]=v;sessionStorage.__mem=JSON.stringify(__mem)}},
ad:{hasAdblock:async()=>__ad==="adblock",requestAd:(t,c)=>{__log.push("ad:"+t);if(__ad==="ok"){c.adStarted();__log.push("started");setTimeout(()=>{__log.push("finished");c.adFinished()},150)}else setTimeout(()=>c.adError({code:__ad}),50)}}}};`;
async function open(ad, opts = {}) {
  const ctx = await b.newContext(opts.device ? { ...devices[opts.device], ...opts.extra } : { viewport: { width: opts.w ?? 640, height: opts.h ?? 360 } });
  const p = await ctx.newPage(); p.errs = [];
  p.on("pageerror", (e) => p.errs.push(e.message)); p.on("console", (m) => m.type() === "error" && !/ERR_|Failed to load/.test(m.text()) && p.errs.push(m.text()));
  await p.route("**/crazygames-sdk-v3.js", (r) => ad === null ? r.abort() : r.fulfill({ contentType: "text/javascript", body: sdkMock(ad) }));
  await p.goto(process.env.URL ?? "http://localhost:5311/", { waitUntil: "domcontentloaded" });
  await p.waitForFunction("window.__ready", null, { timeout: 60000 });
  // Rendu logiciel : on coupe le dessin pour tester la logique ; les captures le rétablissent.
  await p.evaluate(() => { const g = __game; g.profile.settings.quality = "low"; g.stage.setQuality("low"); g.stage.scale = 0.2; g.stage.resize(); const st = g.stage; window.__d = { draw: st.draw, idle: st.idle, showcase: st.showcase }; window.__off = () => { st.draw = st.idle = st.showcase = () => {}; }; window.__on = () => Object.assign(st, __d); __off(); }); await p.waitForTimeout(200);
  return p;
}
const G = (p, f, a) => p.evaluate(f, a);
const shot = async (p, n) => { if (!dir) return; await p.evaluate(() => { __on(); __game.stage.scale = 1; __game.stage.resize(); }); await p.waitForTimeout(900); await p.screenshot({ path: `${dir}/${n}.png` }); await p.evaluate(() => { __game.stage.scale = 0.2; __game.stage.resize(); __off(); }); };
const click = async (p, act) => { await p.locator(`[data-act="${act}"]`).first().click(); await p.waitForTimeout(150); };
/** Avance la simulation sans attendre l'affichage, avec le robot-joueur. */
const play = (p, secs, skill, god) => p.evaluate(async ([secs, skill, god]) => {
  const g = __game; const { Bot } = await import("/src/core/bot.ts"); const w = g.world; g.controls.free = true;
  if (!g.__bot || g.__botW !== w) { g.__bot = new Bot(w, skill); g.__botW = w; g.controls.sample = () => { g.__bot.update(); Object.assign(g.controls.state, g.__bot.input); return g.__bot.input; }; }
  const t0 = w.time; let n = 0;
  while (w.time - t0 < secs && g.screen === "play" && w.phase === "play" && n++ < 60000) { if (god) w.p.hp = w.p.max; g.simulate(w, 1 / 60); }
  return { screen: g.screen, phase: w.phase, wave: w.wave, kills: w.kills, score: w.score };
}, [secs, skill, god]);
const S = {
  async victoire() {
    const p = await open("ok");
    ok(await p.locator('[data-act="supply"]').count() === 1, "caisse vidéo proposée"); await click(p, "login");
    ok((await G(p, () => __game.profile.credits)) === 60, "prime du jour versée"); ok(await p.locator('[data-act="login"]').count() === 0, "prime retirée après usage");
    await click(p, "supply"); await p.waitForTimeout(500);
    const c = await G(p, () => __game.profile.credits); ok(c === 60 + 195, `caisse versée après la vidéo (${c})`); ok(await p.locator('[data-act="supply"]').count() === 0, "caisse en attente");
    await click(p, "play");
    let r; let picks = 0;
    for (let i = 0; i < 40; i++) { r = await play(p, 200, 0.8, true); if (r.screen === "perks") { picks++; if (picks === 1) await shot(p, "perks"); await p.keyboard.press(String(1 + (i % 3))); await p.waitForTimeout(60); } else if (r.phase === "won") break; }
    ok(r.phase === "won" && picks === 3, `contrat gagné, ${picks} améliorations choisies ${JSON.stringify(r)}`);
    await p.waitForFunction(() => __game.screen === "end", null, { timeout: 12000 });
    const e = await G(p, () => ({ c: __game.profile.credits, pay: __game.info.pay.credits, contract: __game.profile.contract, saved: JSON.parse(__mem.rustfall).credits }));
    ok(e.contract === 2, "contrat 2 débloqué"); ok(e.saved === e.c, "progression enregistrée");
    await shot(p, "end");
    await click(p, "double"); await p.waitForTimeout(400);
    ok((await G(p, () => __game.profile.credits)) === e.c + e.pay, "gains doublés après la vidéo"); ok(await p.locator('[data-act="double"]').count() === 0, "doublement unique");
    await click(p, "again"); await p.waitForTimeout(400);
    ok((await G(p, () => __game.world?.config.contract)) === 2, "enchaîne sur le contrat 2");
    ok(!(await G(p, () => __log)).includes("ad:midgame"), "pas d'annonce juste après une vidéo choisie");
    const log = await G(p, () => __log); ok(log.filter((x) => x === "gameplayStart").length >= 2 && log.includes("gameplayStop") && log.includes("happytime") && log.indexOf("loadingStart") < log.indexOf("loadingStop"), "gameplayStart/Stop, happytime, loading");
    await p.reload(); await p.waitForFunction("window.__ready"); ok((await G(p, () => __game.profile.contract)) === 2, "progression relue après rechargement");
    return p;
  },
  async reprise() {
    const p = await open("ok"); await click(p, "play");
    await G(p, () => { const w = __game.world; w.wave = 2; w.breakT = 60; w.p.hp = 1; w.hurt(50, 0, 0); });
    await play(p, 1, 0.5); await p.waitForFunction(() => __game.screen === "downed", null, { timeout: 12000 });
    await shot(p, "downed");
    await click(p, "reviveAd"); await p.waitForTimeout(500);
    ok(await G(p, () => __game.screen === "play" && __game.world.p.hp === __game.world.p.max), "relevé après la vidéo " + await G(p, () => __game.screen + " " + __game.world.phase + " " + __game.world.p.hp));
    await G(p, () => { const w = __game.world; __game.controls.free = true; w.p.hp = 1; w.hurt(50, 0, 0); });
    await p.waitForFunction(() => __game.screen === "end", null, { timeout: 12000 }); ok(true, "une seule reprise par partie");
    ok(await p.locator('[data-act="double"]').count() === 0, "pas deux vidéos coup sur coup");
    return p;
  },
  async sanspub() {
    for (const m of ["adsDisabled", "unfilled", "adblock"]) {
      const p = await open(m);
      if (m === "adblock") ok(await p.locator('[data-act="supply"]').count() === 0, "bloqueur : aucun bouton vidéo");
      else { const c = await G(p, () => __game.profile.credits); await click(p, "supply"); await p.waitForTimeout(400); ok((await G(p, () => __game.profile.credits)) === c, `${m} : aucune récompense`); ok(await p.locator('[data-act="supply"]').count() === 0, `${m} : le bouton disparaît`); }
      ok(p.errs.length === 0, `aucune erreur (${p.errs[0] ?? ""})`); await p.context().close();
    }
    const p = await open(null); ok(await p.locator('[data-act="supply"]').count() === 0, "sans SDK : jouable, sans bouton vidéo"); await click(p, "login"); await p.reload(); await p.waitForFunction("window.__ready"); ok((await G(p, () => __game.profile.credits)) === 60, "sauvegarde locale"); return p;
  },
  async menus() {
    const p = await open("ok");
    for (const a of ["arm", "home", "missions", "home", "settings"]) await click(p, a);
    await p.locator('[data-arg="lang:fr"]').click(); ok((await p.locator("h1").textContent()) === "Réglages", "français immédiat"); await click(p, "home");
    await G(p, () => { __game.profile.credits = 1200; }); await click(p, "arm"); await p.locator('[data-arg="shotgun"]').first().click(); await click(p, "buy");
    ok(await G(p, () => __game.profile.main === "shotgun" && __game.profile.credits === 300), "achat et équipement du fusil"); await p.locator('[data-act="gear"][data-arg="vest"]').click(); ok(await G(p, () => __game.profile.gear.vest === 1), "gilet acheté"); await click(p, "buy");
    ok(await G(p, () => __game.profile.credits === 140), "achat refusé sans crédits"); await click(p, "home"); await click(p, "play"); await p.waitForTimeout(500);
    ok(await G(p, () => __game.world.gun.def.id === "shotgun" && __game.world.p.max === 112), "équipement appliqué en partie");
    const st = await G(p, () => ({ l: __game.controls.locked, f: __game.controls.free })); console.log("   souris", JSON.stringify(st));
    const x0 = await G(p, () => { __game.controls.free = true; return __game.world.p.x + __game.world.p.z; }); await p.keyboard.down("KeyW"); await p.waitForTimeout(900); await p.keyboard.up("KeyW"); ok(Math.abs((await G(p, () => __game.world.p.x + __game.world.p.z)) - x0) > 0.3, "avance au clavier");
    const y0 = await G(p, () => __game.controls.state.yaw); await G(p, () => dispatchEvent(new MouseEvent('mousemove', { movementX: 60, movementY: 0 }))); ok((await G(p, () => __game.controls.state.yaw)) < y0, "la souris tourne la vue");
    await p.mouse.down(); await p.waitForTimeout(700); await p.mouse.up(); ok((await G(p, () => __game.world.fired)) > 0, "le clic tire");
    await p.keyboard.press("KeyP"); await p.waitForTimeout(100); ok(await G(p, () => __game.screen === "pause"), "pause"); await click(p, "settings"); await click(p, "home"); ok(await G(p, () => __game.screen === "pause"), "réglages puis retour à la pause"); await click(p, "resume"); ok(await G(p, () => __game.screen === "play"), "reprise");
    await p.keyboard.press("KeyP"); await click(p, "quit"); await p.waitForTimeout(200); ok(await G(p, () => __game.screen === "end"), "abandon vers les résultats");
    return p;
  },
  async tactile() {
    const p = await open("ok", { device: "iPhone 13 landscape" }); await p.locator('[data-act="play"]').tap(); await p.waitForTimeout(700);
    ok(await p.locator("#touch").isVisible(), "commandes tactiles affichées"); const box = await p.locator("#stick").boundingBox(); const cx = box.x + box.width / 2; const cy = box.y + box.height / 2;
    const cdp = await p.context().newCDPSession(p); const T = (type, pts) => cdp.send("Input.dispatchTouchEvent", { type, touchPoints: pts });
    const a = await G(p, () => ({ x: __game.world.p.x, z: __game.world.p.z, y: __game.controls.state.yaw }));
    await T("touchStart", [{ x: cx, y: cy, id: 1 }]); await T("touchMove", [{ x: cx, y: cy - 50, id: 1 }]); await T("touchStart", [{ x: cx, y: cy - 50, id: 1 }, { x: 480, y: 150, id: 2 }]); await T("touchMove", [{ x: cx, y: cy - 50, id: 1 }, { x: 540, y: 150, id: 2 }]); await p.waitForTimeout(1200);
    const z = await G(p, () => ({ x: __game.world.p.x, z: __game.world.p.z, y: __game.controls.state.yaw })); await T("touchEnd", []);
    ok(Math.hypot(z.x - a.x, z.z - a.z) > 0.3, "le stick déplace"); ok(z.y < a.y, "le glissé tourne la vue, en même temps");
    const fired = await G(p, () => { const g = __game; const w = g.world; w.breakT = 0; w.toSpawn = []; const s = g.controls.state; const e = w.spawn("trooper", w.p.x - Math.sin(s.yaw) * 5, w.p.z - Math.cos(s.yaw) * 5); e.state = "move"; s.pitch = -0.1; for (let i = 0; i < 90; i++) g.simulate(w, 1 / 60); return w.fired; }); ok(fired > 0, `tir automatique (${fired})`);
    await shot(p, "touch");
    return p;
  },
};
for (const [k, f] of Object.entries(S)) { if (only && only !== "tout" && k !== only) continue; console.log(k); try { const p = await f(); ok(p.errs.length === 0, `aucune erreur de page ${p.errs.slice(0, 2).join(" | ")}`); await p.context().close(); } catch (e) { ok(false, `${k} : ${String(e.message).slice(0, 400)}`); } }
await b.close(); console.log(ko ? `${ko} échec(s)` : "Tout passe"); process.exit(ko ? 1 : 0);
