/** Difficulté de la campagne vue par un joueur automatique : npx vite-node tools/balance.ts habileté(0-1) [missions, ex. 0,1,2] [graines] */
import { readFileSync } from "node:fs";
import { Bot } from "../src/core/bot"; import { Level } from "../src/core/collide"; import { Nav } from "../src/core/nav"; import { DT, World, type LevelData } from "../src/core/world"; import { MISSIONS, tierOf } from "../src/data/missions";
const skill = Number(process.argv[2] ?? 0.5); const list = (process.argv[3] ?? MISSIONS.map((_, i) => i).join()).split(",").map(Number); const seeds = Number(process.argv[4] ?? 6);
for (const n of list) {
  const m = MISSIONS[n]!; const d = JSON.parse(readFileSync(`public/assets/${m.map}.json`, "utf8")) as LevelData; let won = 0; const t: number[] = []; const at: string[] = [];
  for (let seed = 1; seed <= seeds; seed++) {
    const level = new Level(d.boxes, d.half[0], d.half[1], d.doors);
    // Équipement plausible à ce stade : un niveau d'arme et un peu de gilet toutes les deux missions.
    const w = new World({ mode: "mission", mission: m, tier: tierOf(n, false), seed, main: "ak", side: "pistol", levels: { ak: Math.min(8, 1 + Math.floor(n * 0.7)) }, bonusHp: Math.min(10, Math.floor(n * 0.8)) * 12, bonusGrenades: 0, bonusArmor: Math.min(0.4, n * 0.03) }, d, { level, nav: new Nav(level) });
    const b = new Bot(w, skill); let revived = false;
    for (let s = 0; s < 900 && w.phase !== "won"; s += DT) { if (w.phase === "dead") { if (revived) break; w.revive(); revived = true; } b.update(); w.step(b.input); w.events.length = 0; }
    if (w.phase === "won") { won++; t.push(Math.round(w.time)); } else at.push(`${w.mission!.index}`);
  }
  console.log(m.id.padEnd(9), `gagnée ${won}/${seeds}`, "durées", t.join(" "), at.length ? `échecs à l'objectif ${at.join(" ")}` : "");
}
