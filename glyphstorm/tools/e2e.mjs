// Vrai navigateur, vraies entrées, temps réel : node tools/e2e.mjs mouse|touch|save|run-win|run-lose
import { createRequire } from "node:module";
const { chromium } = createRequire(import.meta.url)("playwright");
const mode = process.argv[2];
const out = process.argv[3] ?? "/tmp/e2e";
const base = process.env.BASE ?? "http://127.0.0.1:5199";
const b = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--autoplay-policy=no-user-gesture-required"] });
const touch = mode === "touch";
const c = await b.newContext({ viewport: touch ? { width: 740, height: 360 } : { width: 800, height: 450 }, hasTouch: touch, isMobile: touch, locale: mode === "save" ? "fr-FR" : "en-US" });
const p = await c.newPage();
let errors = 0;
let failed = 0;
p.on("console", (m) => { if (m.type() === "error" && !/ERR_FAILED/.test(m.text())) { errors++; console.log("ERREUR", m.text().slice(0, 500)); } });
p.on("pageerror", (e) => { errors++; console.log("EXCEPTION", e.stack.slice(0, 500)); });
await p.route(/crazygames/, (r) => r.abort());
const ok = (cond, label) => { console.log(cond ? "  ok " : "  ÉCHEC", label); if (!cond) failed++; };
const G = (f, a) => p.evaluate(f, a);
const open = async (q = "") => { await p.goto(`${base}/index.html?debug${q}`); await p.waitForFunction(() => window.__gs, null, { timeout: 60000 }); await G(() => { window.__gs.profile.data.settings.quality = "low"; window.__gs.applySettings(); window.__gs.view.setQuality(0, 0.35); }); };
const shapes = {
  line: [[-1, 0.1], [1, -0.1]], zigzag: [[-0.7, -1], [0.7, -0.4], [-0.7, 0.3], [0.7, 0.9]], triangle: [[0, -1], [0.9, 0.7], [-0.9, 0.7], [0, -1]],
  circle: Array.from({ length: 25 }, (_, i) => [Math.sin(i / 24 * 6.28), -Math.cos(i / 24 * 6.28)]),
};
const path = (g, cx, cy, r) => { const s = shapes[g]; const o = []; for (let i = 1; i < s.length; i++) for (let k = 0; k < (g === 'circle' ? 1 : 5); k++) o.push([cx + r * (s[i - 1][0] + (s[i][0] - s[i - 1][0]) * k / (g === 'circle' ? 1 : 5)), cy + r * (s[i - 1][1] + (s[i][1] - s[i - 1][1]) * k / (g === 'circle' ? 1 : 5))]); o.push([cx + r * s.at(-1)[0], cy + r * s.at(-1)[1]]); return o; };
const cdp = touch ? await c.newCDPSession(p) : null;
const tp = (type, pts) => cdp.send("Input.dispatchTouchEvent", { type, touchPoints: pts.map(([x, y, id]) => ({ x, y, id })) });
const draw = async (g, cx = 520, cy = 220, r = 70) => {
  const pts = path(g, cx, cy, r);
  if (touch) { await tp("touchStart", [[...pts[0], 2]]); for (const q of pts) await tp("touchMove", [[...q, 2]]); await tp("touchEnd", []); }
  else { await p.mouse.move(...pts[0]); await p.mouse.down(); for (const q of pts) await p.mouse.move(...q); await p.mouse.up(); }
};
const casts = () => G(() => ({ ...window.__gs.world.stats.castsBy }));
const skipCards = async () => { for (let i = 0; i < 5; i++) if (await G(() => window.__gs.screens.cardsOpen)) { await p.waitForTimeout(400); await p.locator(".card").first()[touch ? "tap" : "click"](); await p.waitForTimeout(100); } };
if (mode === "mouse" || touch) {
  await open();
  ok(await G(() => window.__gs.state === "run" && window.__gs.tutorial.step === 0), "premier lancement : partie directe avec tutoriel");
  const x0 = await G(() => window.__gs.world.player.x);
  if (touch) { await tp("touchStart", [[120, 260, 1]]); await tp("touchMove", [[180, 262, 1]]); await p.waitForTimeout(1100); await tp("touchEnd", []); }
  else { await p.keyboard.down("KeyD"); await p.waitForTimeout(1000); await p.keyboard.up("KeyD"); }
  ok((await G(() => window.__gs.world.player.x)) > x0 + 1.5, "déplacement");
  await p.waitForFunction(() => window.__gs.tutorial.step >= 1, null, { timeout: 5000 }).catch(() => ok(false, "tutoriel : étape suivante"));
  await p.screenshot({ path: `${out}-${mode}-line.png` });
  for (const g of ["line", "circle", "zigzag", "triangle"]) {
    await skipCards();
    await draw(g);
    await p.waitForTimeout(150);
    ok((await casts())[g] >= 1, `sort lancé : ${g} ${await G(() => { const g = window.__gs; return JSON.stringify([g.state, g.paused, g.world.phase, g.world.time.toFixed(1), Math.round(g.world.player.hp)]); })}`);
    await p.waitForTimeout(1300);
  }
  await skipCards();
  await p.waitForTimeout(300);
  ok(await G(() => window.__gs.tutorial.step >= 5 || window.__gs.tutorial.done), `tutoriel suivi jusqu'au bout (étape ${await G(() => window.__gs.tutorial.step)})`);
  const cd = await G(() => window.__gs.world.player.dashCd);
  if (touch) { await tp("touchStart", [[560, 200, 3]]); await tp("touchEnd", []); } else await p.keyboard.press("Space");
  await p.waitForTimeout(100);
  ok(cd === 0 && (await G(() => window.__gs.world.player.dashCd)) > 0, "ruée");
  if (touch) {
    // Deux pouces à la fois. Une montée de niveau relâcherait les doigts, ce qui est voulu : on l'empêche ici.
    await skipCards(); await G(() => { window.__gs.world.player.need = 1e9; window.__gs.world.pendingLevels = 0; }); await skipCards();
    await tp("touchStart", [[120, 260, 1]]); await tp("touchMove", [[60, 260, 1]]);
    await tp("touchStart", [[60, 260, 1], [480, 150, 2]]);
    for (let i = 0; i < 12; i++) await tp("touchMove", [[60, 260, 1], [480 + i * 12, 150 + i * 3, 2]]);
    ok(await G(() => window.__gs.input.joy !== null && window.__gs.input.stroke !== null && window.__gs.input.joy.x < -0.8), "joystick et tracé simultanés");
    await tp("touchEnd", [[60, 260, 1]]); await tp("touchEnd", []);
  }
  // Une carte ouverte à cet instant masquerait le bouton : on vide l'expérience en attente.
  await skipCards(); await G(() => { window.__gs.world.player.need = 1e9; window.__gs.world.pendingLevels = 0; }); await skipCards();
  await p.locator(".pausebtn")[touch ? "tap" : "click"]();
  ok(await G(() => window.__gs.paused), "pause");
  const t1 = await G(() => window.__gs.world.time); await p.waitForTimeout(400);
  ok((await G(() => window.__gs.world.time)) === t1, "le temps est arrêté en pause");
  await p.locator(".btn.play")[touch ? "tap" : "click"](); await p.waitForTimeout(400);
  ok((await G(() => window.__gs.world.time)) > t1, "reprise");
  const fps = await G(() => new Promise((r) => { let n = 0; const t = performance.now(); const f = () => { n++; performance.now() - t > 1500 ? r(n / 1.5) : requestAnimationFrame(f); }; f(); }));
  console.log("  images/s (rendu logiciel, qualité basse) :", fps.toFixed(0));
}
if (mode === "save") {
  await open();
  ok(await G(() => document.documentElement.lang === "fr"), "langue française détectée");
  await G(() => { const g = window.__gs; g.world.time = 130; g.world.stats.kills = 700; g.world.stats.ink = 300; });
  await p.locator(".pausebtn").click();
  await p.getByText("Retour au menu").click(); await p.waitForTimeout(1200);
  const ink = await G(() => window.__gs.profile.data.ink);
  ok(ink > 300, `encre créditée (${ink})`);
  await p.locator(".glow").click(); await p.waitForTimeout(300);
  await p.locator(".buy").first().click(); await p.waitForTimeout(200);
  const after = await G(() => window.__gs.profile.data.ink);
  ok(after < ink, "page du grimoire achetée");
  await open();
  ok(await G((a) => window.__gs.profile.data.ink === a && window.__gs.profile.data.pages.power === 1 && window.__gs.state === "menu", after), "progression retrouvée après rechargement, sur le menu");
  await p.locator(".round").first().click(); await p.getByText("English").click(); await p.waitForTimeout(100);
  ok(await G(() => document.querySelector(".panel h2").textContent === "Settings"), "passage à l'anglais");
  await p.locator(".panel .round").click();
  await p.getByText("Daily Storm").click(); await p.getByText("Enter the storm").click(); await p.waitForTimeout(500);
  ok(await G(() => window.__gs.daily && window.__gs.state === "run"), "défi du jour lancé");
  await G(() => { const w = window.__gs.world; w.time = 100; w.player.hp = 1; w.revives = 0; w.player.invuln = 0; w.hurt?.(500, 0, 0); if (w.phase !== "dead") w.phase = "dead"; });
  await p.waitForTimeout(3200);
  ok(await G(() => window.__gs.state === "results" && window.__gs.profile.data.daily.streak === 1), "défaite : résultats et série du jour");
  await p.getByText("Play again").click(); await p.waitForTimeout(500);
  ok(await G(() => window.__gs.state === "run"), "rejouer");
  // Fermeture brutale en pleine partie.
  await G(() => { window.__gs.world.time = 60; window.__gs.world.stats.ink = 50; });
  const before = await G(() => window.__gs.profile.data.ink);
  await p.reload(); await p.waitForFunction(() => window.__gs);
  ok((await G(() => window.__gs.profile.data.ink)) >= before + 50, "partie interrompue par la fermeture : encre conservée");
  await G(() => localStorage.setItem("glyphstorm.save", "{cassé"));
  await G(() => (window.__gs.autosave = () => {}));
  await p.goto("about:blank"); await p.goto(`${base}/index.html?debug`); await p.waitForFunction(() => window.__gs);
  ok(await G(() => window.__gs.state === "run"), "sauvegarde illisible : nouvelle partie, pas de plantage");
}
if (mode.startsWith("run")) {
  const lose = mode === "run-lose";
  const stage = process.argv[4] ?? "meadow";
  await open(`&manual&auto=${lose ? "novice" : "expert"}&stage=${stage}&seed=${process.argv[5] ?? 3}&hp=${lose ? 0 : 12}&power=${lose ? 0 : 14}`);
  const r = await G(() => {
    const g = window.__gs;
    const full = g.view.frame.bind(g.view);
    let k = 0;
    g.view.frame = (...a) => { if (k++ % 90 === 0) full(...a); };
    const seen = new Set();
    let worst = 0;
    const T = performance.now();
    while (g.state !== "results" && g.state !== "victory" && k < 40000 && performance.now() - T < 75000) { const t = performance.now(); g.frame(1 / 30); if (k % 90 !== 1) worst = Math.max(worst, performance.now() - t); seen.add(g.state); if (g.world.boss) seen.add("boss"); }
    if (g.state === "victory") { seen.add("victory"); g.finish(); }
    return { seen: [...seen], state: g.state, won: g.world.bossDefeated, time: Math.round(g.world.time), kills: g.world.stats.kills, level: g.world.player.level, fusions: [...g.world.player.fusions], errors: g.errors, worst: Math.round(worst) };
  });
  console.log("  ", JSON.stringify(r));
  ok(r.state === "results" && r.errors === 0, "partie complète jusqu'aux résultats");
  ok(lose ? !r.won : r.won && r.seen.includes("boss"), lose ? "défaite" : "victoire contre le boss");
  await p.waitForTimeout(1100); await p.screenshot({ path: `${out}-${mode}-${stage}.png` });
}
ok(errors === 0, "aucune erreur dans la console");
await b.close();
process.exit(failed ? 1 : 0);
