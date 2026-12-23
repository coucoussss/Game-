import { describe, expect, it } from "vitest";
import { AVERAGE, EXPERT, NOVICE } from "./bot";
import { MID, SEEDS, meanTime, run, show, wins } from "./harness";

describe("équilibrage : prairie", () => {
  it("un débutant survit plusieurs minutes mais ne gagne pas facilement", () => {
    const r = SEEDS.map((s) => run("meadow", NOVICE, s));
    show("prairie novice", r);
    expect(meanTime(r)).toBeGreaterThan(170);
    expect(wins(r)).toBeLessThan(3);
  });
  it("un joueur moyen atteint le boss", () => {
    const r = SEEDS.map((s) => run("meadow", AVERAGE, s));
    show("prairie moyen", r);
    expect(meanTime(r)).toBeGreaterThan(330);
  });
  it("un expert gagne sans aucun bonus permanent", () => {
    const r = SEEDS.map((s) => run("meadow", EXPERT, s));
    show("prairie expert", r);
    expect(wins(r)).toBeGreaterThanOrEqual(2);
  });
  it("le grimoire aide vraiment", () => {
    const r = SEEDS.map((s) => run("meadow", AVERAGE, s, MID));
    show("prairie moyen + grimoire", r);
    expect(wins(r)).toBeGreaterThanOrEqual(2);
  });
});
