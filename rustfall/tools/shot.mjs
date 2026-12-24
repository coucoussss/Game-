/** Captures de contrôle. node tools/shot.mjs dossier larg haut "script JS (dans la page, async)" … */
import { chromium } from "/opt/node22/lib/node_modules/playwright/index.mjs";
const [, , dir, w, h, ...jobs] = process.argv;
const b = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"] });
const p = await b.newPage({ viewport: { width: +w, height: +h } });
p.on("console", (m) => { if (["error", "warning"].includes(m.type()) && !/GPU stall|ReadPixels/.test(m.text())) console.log(m.type(), m.text().slice(0, 600)); });
p.on("pageerror", (e) => console.log("ERREUR", e.message));
await p.goto(process.env.URL ?? "http://localhost:5311/", { waitUntil: "domcontentloaded" });
await p.waitForFunction("window.__ready", null, { timeout: +(process.env.TO ?? 60000) });
for (const [i, j] of jobs.entries()) { const r = await p.evaluate(`(async()=>{${j}})()`); if (r !== undefined) console.log(i, JSON.stringify(r)); await p.screenshot({ path: `${dir}/s${i}.png` }); }
await b.close();
