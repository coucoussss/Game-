// Cherche les images anormalement longues d'une partie complète : node tools/hitch.mjs [monde]
import { createRequire } from "node:module";
const { chromium } = createRequire(import.meta.url)("playwright");
const b = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"] });
const p = await b.newPage({ viewport: { width: 320, height: 180 } });
await p.route(/crazygames/, (r) => r.abort());
await p.goto(`${process.env.BASE ?? "http://127.0.0.1:5199"}/index.html?debug&manual&auto=expert&hp=40&power=${process.argv[3] ?? 25}&time=405&stage=${process.argv[2] ?? "meadow"}`);
await p.waitForFunction(() => window.__gs, null, { timeout: 60000 });
console.log(await p.evaluate(() => {
  const g = window.__gs, out = [];
  g.view.setQuality(0, 0.2);
  let cur = {}; const first = g.view.renderer.info.programs.length;
  const gl = g.view.renderer.getContext(), px = new Uint8Array(4);
  // Vide la file du GPU, sinon un appel synchrone isolé paierait l'arriéré de toutes les images précédentes.
  const drain = () => gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, px);
  const wrap = (o, k, n) => { const f = o[k]; if (!f) return; o[k] = function (...a) { const s = performance.now(); const v = f.apply(this, a); cur[n] = (cur[n] ?? 0) + performance.now() - s; return v; }; };
  wrap(g.world, "step", "sim"); wrap(g.view, "frame", "vue"); wrap(g.view.post, "render", "gl"); wrap(g.hud, "update", "hud"); wrap(g.hud, "event", "hudEvt"); wrap(g.view, "handle", "vueEvt"); wrap(g.screens, "victory", "ecranVictoire"); wrap(g.audio, "event", "son"); wrap(g, "driveBot", "robot"); wrap(g, "autosave", "sauvegarde"); wrap(g, "finish", "fin");
  const T = performance.now();
  for (let k = 0; k < 9000 && performance.now() - T < 45000 && g.state !== "results"; k++) {
    if (g.state === "victory") g.screens.victoryDone?.();
    cur = {};
    drain(); const s = performance.now(); g.frame(1 / 30); drain(); const d = performance.now() - s;
    if (d > 60) out.push(`${d.toFixed(0)} ms t=${g.world.time.toFixed(1)} ${g.state} ${g.world.boss ? "boss" : ""} prog=${g.view.renderer.info.programs.length} ${JSON.stringify(Object.fromEntries(Object.entries(cur).map(([a, c]) => [a, Math.round(c)])))}`);
    if (g.state === "victory") break;
  }
  return out.join("\n") + `\nprogrammes ${first} → ${g.view.renderer.info.programs.length}, fin ${g.state} t=${g.world.time.toFixed(0)}`;
}));
await b.close();
