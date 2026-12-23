// Captures de l'interface : node tools/ui.mjs <préfixe> <largeur> <hauteur> [touch] [locale]
import { createRequire } from "node:module";
const { chromium } = createRequire(import.meta.url)("playwright");
const [out, w = 800, h = 450, touch = "", loc = "en-US"] = process.argv.slice(2);
const b = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"] });
const c = await b.newContext({ viewport: { width: +w, height: +h }, hasTouch: !!touch, isMobile: !!touch, locale: loc });
const p = await c.newPage();
await p.route(/crazygames/, (r) => r.abort());
p.on("console", (m) => m.type() === "error" && !/ERR_FAILED/.test(m.text()) && console.log(m.type(), m.text().slice(0, 900)));
p.on("pageerror", (e) => console.log("pageerror", e.stack.slice(0, 600)));
await p.goto(`${process.env.BASE ?? "http://127.0.0.1:5199"}/index.html?debug&manual&preserve`);
await p.waitForFunction(() => window.__gs, null, { timeout: 60000 });
const tick = (n, dt = 0.03) => p.evaluate(({ n, dt }) => { for (let i = 0; i < n; i++) window.__gs.frame(dt); }, { n, dt });
const snap = async (name) => {
  await p.waitForTimeout(450);
  // Texte qui déborde ou trop petit (moins de 11 px).
  const bad = await p.evaluate(() => [...document.querySelectorAll("#ui *")].filter((e) => {
    if (!e.checkVisibility() || ![...e.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim())) return false;
    const r = e.getBoundingClientRect();
    const scroll = e.closest(".body");
    return parseFloat(getComputedStyle(e).fontSize) < 11 || e.scrollWidth > e.clientWidth + 2 && getComputedStyle(e).display !== "inline" || (!scroll && !e.closest(".pops,.mark") && (r.left < -1 || r.right > innerWidth + 1 || r.top < -1 || r.bottom > innerHeight + 1));
  }).map((e) => `${e.className || e.tagName}:${e.textContent.slice(0, 30)}`));
  if (bad.length) console.log(name, "débordements :", bad.slice(0, 8));
  await p.screenshot({ path: `${out}-${name}.png` });
};
await p.evaluate(() => { window.__gs.profile.data.settings.quality = "high"; window.__gs.applySettings(); });
await tick(50); await snap("tuto1");
await p.evaluate(() => { const g = window.__gs; g.tutorial.walked = 9; });
await tick(40); await snap("tuto2");
await p.evaluate(() => { const g = window.__gs; g.tutorial.stop(); g.world.phase = "play"; g.world.pendingLevels = 1; });
await tick(3); await snap("cards");
await p.evaluate(() => { const g = window.__gs; g.world.cards = [{ kind: "fusion", fusion: "thunderlance" }, { kind: "learn", glyph: "spiral" }, { kind: "passive", passive: "focus", level: 2 }]; g.screens.cards(g.world); });
await snap("cards2");
await p.evaluate(() => { const g = window.__gs; g.screens.cardsAt = -999; g.choose(0); g.pause(); }); await snap("pause");
await p.evaluate(() => { const g = window.__gs; g.world.time = 440; g.world.bossDefeated = true; g.world.stats.kills = 1834; g.world.stats.sealsBroken = 12; g.world.stats.perfects = 40; g.world.stats.casts = 99; g.finish(); });
await p.waitForTimeout(900); await snap("results");
await p.evaluate(() => { const g = window.__gs; g.profile.data.ink = 1234; g.toMenu(); }); await tick(60); await snap("menu");
for (const t of ["pages", "spells", "bestiary", "feats"]) { await p.evaluate((t) => window.__gs.screens.book(t), t); await snap(`book-${t}`); }
await p.evaluate(() => window.__gs.screens.dailyScreen()); await snap("daily");
await p.evaluate(() => window.__gs.screens.mages()); await snap("mages");
await p.evaluate(() => window.__gs.screens.settings(() => {})); await snap("settings");
await p.evaluate(() => { const g = window.__gs; g.world.phase = "won"; g.screens.victory(); }); await snap("victory");
await b.close();
