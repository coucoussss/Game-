import { describe, expect, it } from "vitest";
import { AVERAGE, EXPERT } from "./bot";
import { ALL, HIGH, MID, SEEDS, run, show, wins } from "./harness";

describe("équilibrage : bibliothèque", () => {
  it("un joueur moyen peine avec un grimoire à moitié rempli", () => {
    const r = SEEDS.map((s) => run("library", AVERAGE, s, MID, ALL));
    show("library moyen + mi", r);
    expect(wins(r)).toBeLessThan(4);
  });
  it("un joueur moyen a sa chance avec un grimoire bien rempli", () => {
    show("library moyen + haut", SEEDS.map((s) => run("library", AVERAGE, s, HIGH, ALL)));
  });
  it("un expert bien équipé gagne", () => {
    const r = SEEDS.map((s) => run("library", EXPERT, s, HIGH, ALL));
    show("library expert + haut", r);
    expect(wins(r)).toBeGreaterThanOrEqual(2);
  });
});
