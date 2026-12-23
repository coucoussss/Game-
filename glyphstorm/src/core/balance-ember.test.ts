import { describe, expect, it } from "vitest";
import { AVERAGE, EXPERT } from "./bot";
import { ALL, HIGH, MID, SEEDS, run, show, wins } from "./harness";

describe("équilibrage : braises", () => {
  it("un joueur moyen peine avec un grimoire à moitié rempli", () => {
    const r = SEEDS.map((s) => run("ember", AVERAGE, s, MID, ALL));
    show("ember moyen + mi", r);
    expect(wins(r)).toBeLessThan(4);
  });
  it("un joueur moyen a sa chance avec un grimoire bien rempli", () => {
    show("ember moyen + haut", SEEDS.map((s) => run("ember", AVERAGE, s, HIGH, ALL)));
  });
  it("un expert bien équipé gagne", () => {
    const r = SEEDS.map((s) => run("ember", EXPERT, s, HIGH, ALL));
    show("ember expert + haut", r);
    expect(wins(r)).toBeGreaterThanOrEqual(2);
  });
});
