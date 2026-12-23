// Intégration CrazyGames avec un SDK factice : node tools/sdk-test.mjs
import { createRequire } from "node:module";
const { chromium } = createRequire(import.meta.url)("playwright");
const base = process.env.BASE ?? "http://127.0.0.1:5198";
const b = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"] });
let failed = 0;
const ok = (c, l) => { console.log(c ? "  ok " : "  ÉCHEC", l); if (!c) failed++; };
const mock = (o) => `(() => { const calls = window.__calls = []; const store = window.__store = ${JSON.stringify(o.store ?? {})}; const L = []; window.__setMute = (m) => L.forEach((f) => f({ muteAudio: m }));
const game = {}; for (const k of ["gameplayStart","gameplayStop","loadingStart","loadingStop","happytime"]) game[k] = () => calls.push(k);
game.settings = { muteAudio: ${!!o.mute} }; game.addSettingsChangeListener = (f) => L.push(f);
window.CrazyGames = { SDK: { init: () => ${o.hang ? "new Promise(() => {})" : "Promise.resolve()"}, environment: "${o.env ?? "crazygames"}", get game() { ${o.env === "disabled" ? "throw new Error('sdkDisabled')" : "return game"} },
ad: { requestAd: (t, c) => { calls.push("ad:" + t); setTimeout(() => c.adError({ code: "unfilled" }), 50); } }, user: { systemInfo: { locale: "${o.locale ?? "fr-FR"}", device: { type: "${o.device ?? "desktop"}" } } },
data: { getItem: (k) => store[k] ?? null, setItem: (k, v) => { calls.push("save"); store[k] = v; } } } }; })();`;
const start = async (o, script) => {
  const c = await b.newContext({ viewport: { width: 400, height: 225 }, locale: "en-US" });
  const p = await c.newPage();
  const errs = [];
  p.on("pageerror", (e) => errs.push(e.message));
  p.on("console", (m) => m.type() === "error" && errs.push(m.text()));
  await p.route(/sdk\.crazygames/, (r) => r.fulfill({ contentType: "text/javascript", body: script ?? mock(o) }));
  const t = Date.now();
  await p.goto(`${base}/index.html?debug`);
  await p.waitForFunction(() => window.__gs, null, { timeout: 30000 });
  await p.evaluate(() => window.__gs.view.setQuality(0, 0.4));
  return { p, errs, ms: Date.now() - t };
};
await Promise.all([
  (async () => {
    const { p, errs } = await start({ mute: true });
    const G = (f) => p.evaluate(f);
    let calls = await G(() => window.__calls);
    ok(calls.indexOf("loadingStart") >= 0 && calls.indexOf("loadingStop") > calls.indexOf("loadingStart") && calls.indexOf("gameplayStart") > calls.indexOf("loadingStop"), `ordre des appels : ${calls.join(" ")}`);
    ok(await G(() => document.documentElement.lang === "fr"), "langue prise dans systemInfo.locale");
    ok(await G(() => window.__gs.audio.muted === true), "muteAudio respecté au démarrage");
    await G(() => window.__setMute(false)); ok(await G(() => window.__gs.audio.muted === false), "changement de muteAudio suivi");
    await G(() => window.__gs.pause()); ok((await G(() => window.__calls.at(-1))) === "gameplayStop", "pause → gameplayStop");
    await G(() => window.__gs.resume()); ok((await G(() => window.__calls.at(-1))) === "gameplayStart", "reprise → gameplayStart");
    await G(() => { window.__gs.world.time = 100; window.__gs.finish(); });
    ok(await G(() => JSON.parse(window.__store["glyphstorm.save"]).ink > 0 && localStorage.length === 0), "sauvegarde dans le module data");
    await G(() => window.__gs.again()); await p.waitForTimeout(400);
    calls = await G(() => window.__calls);
    ok(calls.filter((c) => c === "ad:midgame").length === 1 && await G(() => window.__gs.state === "run"), "publicité absente : la partie repart quand même");
    ok(!calls.includes("ad:rewarded"), "aucune publicité récompensée");
    ok(errs.length === 0, `aucune erreur ${errs}`);
  })(),
  (async () => { const { errs, p } = await start({ env: "disabled" }); await p.evaluate(() => { window.__gs.finish(); }); ok(errs.length === 0 && await p.evaluate(() => localStorage.length === 1), `SDK désactivé : repli sur localStorage ${errs}`); })(),
  (async () => { const { errs, ms } = await start({ hang: true }); ok(errs.length === 0 && ms < 12000, `SDK muet : démarrage quand même (${ms} ms)`); })(),
  (async () => { const { errs, p } = await start({ device: "mobile", locale: "de-DE" }); ok(await p.evaluate(() => window.__gs.input.touch && document.documentElement.lang === "en"), `mobile + langue inconnue : tactile, anglais ${errs}`); })(),
]);
await b.close();
process.exit(failed ? 1 : 0);
