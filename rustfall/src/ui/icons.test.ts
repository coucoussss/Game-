import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { PERKS } from "../data/perks";
import { hasIcon, icon } from "./icons";

describe("icônes", () => {
  it("chaque amélioration a son objet dans la planche", () => { for (const p of PERKS) expect(icon(p.id), p.id).toContain("pic"); });
  it("aucun écran ne demande une icône absente", () => {
    for (const f of ["menus", "hud", "input"]) for (const m of readFileSync(`src/ui/${f}.ts`, "utf8").matchAll(/icon\("(\w+)"\)/g)) expect(hasIcon(m[1]!), `${f} : ${m[1]}`).toBe(true);
    for (const n of ["bomb", "data", "power", "antenna", "robot", "hostage", "armor", "head", "flag", "hand", "crate", "rate", "vest", "plate", "pouch", "scanner", "fire", "aim", "jump", "crouch", "reload", "grenade", "melee"]) expect(hasIcon(n), n).toBe(true);
  });
});
