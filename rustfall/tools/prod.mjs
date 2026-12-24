/** Version publiée, dans une iframe et un sous-dossier, avec le vrai SDK si le réseau le permet. node tools/prod.mjs dossier */
import http from "node:http"; import { readFile } from "node:fs/promises"; import { extname } from "node:path";
import { chromium } from "/opt/node22/lib/node_modules/playwright/index.mjs";
const T = { ".html": "text/html", ".js": "text/javascript", ".css": "text/css", ".json": "application/json", ".webp": "image/webp", ".mp3": "audio/mpeg", ".woff2": "font/woff2" }; const miss = [];
const s = http.createServer(async (q, r) => { const u = q.url.split("?")[0]; if (u === "/") { r.setHeader("content-type", "text/html"); return r.end('<body style="margin:0"><iframe src="/a/b/index.html" allow="autoplay; fullscreen" style="border:0;width:100vw;height:100vh"></iframe>'); } try { const b = await readFile((process.env.DIST ?? "dist") + u.replace("/a/b", "")); r.setHeader("content-type", T[extname(u)] ?? "application/octet-stream");  if (process.env.CSP) r.setHeader("content-security-policy", process.env.CSP); r.end(b); } catch { miss.push(u); r.statusCode = 404; r.end(); } }).listen(+(process.env.PORT ?? 5335));
const b = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"] });
const p = await b.newPage({ viewport: { width: 480, height: 270 } }); const err = []; p.on("pageerror", (e) => err.push(e.message)); p.on("console", (m) => m.type() === "error" && err.push(m.text().slice(0, 200)));
await p.goto(`http://localhost:${process.env.PORT ?? 5335}/`); const f = p.frameLocator("iframe"); const t0 = Date.now();
await f.locator('[data-act="play"]').waitFor({ timeout: 100000 }); console.log("menu en", Date.now() - t0, "ms");
await f.locator('[data-act="play"]').dispatchEvent("click", {}, { timeout: 40000 }); await f.locator("#hud:not([hidden])").waitFor({ timeout: 60000 }); await p.waitForTimeout(1500);
console.log("en jeu :", (await f.locator("#info").innerText()).replace(/\n/g, " "), "| vie", await f.locator("#life .n b").innerText());
const fr = p.frames()[1]; console.log("outillage de test absent :", await fr.evaluate(() => !("__game" in window))); console.log("fichiers manquants", miss, "erreurs", err);
await b.close(); s.close(); process.exit(err.length || miss.length ? 1 : 0);
