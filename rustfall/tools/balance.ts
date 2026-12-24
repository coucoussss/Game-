/** Mesure d'équilibrage : npx vite-node tools/balance.ts */
import { readFileSync } from "node:fs";
import { Level } from "../src/core/collide"; import { Nav } from "../src/core/nav"; import { Bot } from "../src/core/bot"; import { DT, World, type LevelData } from "../src/core/world";
const d = JSON.parse(readFileSync("public/assets/level.json", "utf8")) as LevelData; const level = new Level(d.boxes, ...d.half); const sh = { level, nav: new Nav(level) };
const [skill, contract, lv, hp, mode] = [Number(process.argv[2]), Number(process.argv[3]), Number(process.argv[4] ?? 1), Number(process.argv[5] ?? 0), process.argv[6] ?? "contract"];
for (const seed of [1, 2, 3, 4]) {
  const w = new World({ mode: mode as "contract", contract, seed, main: "ak", side: "pistol", levels: { ak: lv }, bonusHp: hp, bonusGrenades: 0, bonusArmor: 0 }, d, sh); const b = new Bot(w, skill);
  const marks: number[] = [];
  for (let t = 0; t < 540 && w.phase !== "dead" && w.phase !== "won"; t += DT) { const n = w.wave; b.update(); w.step(b.input); w.events.length = 0; if (w.wave !== n) marks.push(Math.round(w.time)); }
  console.log(skill, "C" + contract, w.phase, "vague", w.wave, "score", w.score, "scrap", w.scrap, "t", Math.round(w.time), "kills", w.kills, "précision", (w.landed / w.fired).toFixed(2), "vagues à", marks.join(","));
}
