import { describe, expect, it } from "vitest";
import { Bot, AVERAGE } from "./bot";
import { Profile, dayOf, freshProfile, previousDay } from "./profile";
import { DT, World } from "./world";

const play = (p: Profile, seconds: number): World => {
  const w = new World({ ...p.runConfig(5), tutorial: false });
  const bot = new Bot(w, AVERAGE, 2);
  while (w.time < seconds && w.phase !== "dead") {
    const c = bot.update(DT);
    if (c) w.cast(c.glyph, c.accuracy, c.aim);
    w.step();
    w.events.length = 0;
  }
  return w;
};

describe("profil", () => {
  it("survit à une sauvegarde absente, corrompue ou falsifiée", () => {
    for (const raw of [null, "", "{", "null", "[]", '{"version":99}', '{"version":1,"ink":-5,"pages":{"hp":999},"mages":["x"],"stage":"library","settings":7,"quests":{"ids":[99,-1,1.5]}}']) {
      const p = new Profile(raw);
      expect(p.data.ink).toBe(0);
      expect(p.data.stage).toBe("meadow");
      expect(p.data.mages).toEqual(["quill"]);
      expect(p.pageLevel("hp")).toBeLessThanOrEqual(8);
      p.refreshDay("2026-12-24");
      expect(p.questList()).toHaveLength(3);
    }
  });

  it("se relit à l'identique", () => {
    const p = new Profile(null);
    p.refreshDay("2026-12-24");
    p.data.ink = 500;
    p.buyPage("hp");
    p.data.stages.meadow = { bestTime: 440, bestKills: 900, wins: 1, tier: 0 };
    p.data.stage = "ember";
    const q = new Profile(p.serialize());
    expect(q.data.ink).toBe(p.data.ink);
    expect(q.pageLevel("hp")).toBe(1);
    expect(q.data.stage).toBe("ember");
    expect(q.data.quests).toEqual(p.data.quests);
  });

  it("achète des pages sans jamais dépasser le solde ni le maximum", () => {
    const p = new Profile(null);
    expect(p.buyPage("power")).toBe(false);
    p.data.ink = 1e6;
    for (let i = 0; i < 30; i++) p.buyPage("power");
    expect(p.pageLevel("power")).toBe(10);
    expect(p.nextCost("power")).toBeNull();
    expect(p.data.ink).toBeGreaterThan(0);
    expect(p.bonuses().power).toBe(10);
  });

  it("propose le même défi à tous le même jour, et un autre le lendemain", () => {
    const b = freshProfile() && new Profile(null).bonuses();
    const a = Profile.dailyConfig("2026-12-24", b);
    expect(Profile.dailyConfig("2026-12-24", b)).toEqual(a);
    expect(Profile.dailyConfig("2026-12-25", b).seed).not.toBe(a.seed);
    expect(new Set(a.modifiers).size).toBe(2);
  });

  it("compte la série de jours et la perd après un jour manqué", () => {
    const p = new Profile(null);
    for (const day of ["2026-12-31", "2027-01-01", "2027-01-02"]) {
      p.refreshDay(day);
      p.finishRun(play(p, 5), true, day);
    }
    expect(p.data.daily.streak).toBe(3);
    p.refreshDay("2027-01-04");
    expect(p.data.daily.streak).toBe(0);
    expect(previousDay("2027-01-01")).toBe("2026-12-31");
    expect(dayOf(new Date(2026, 0, 5))).toBe("2026-01-05");
  });

  it("crédite l'encre, les totaux et les quêtes en fin de partie", () => {
    const p = new Profile(null);
    p.refreshDay("2026-12-24");
    const w = play(p, 200);
    const r = p.finishRun(w, false, "2026-12-24");
    expect(r.ink).toBeGreaterThan(40);
    expect(p.data.ink).toBe(r.ink);
    expect(p.total("kills")).toBe(w.stats.kills);
    expect(p.data.quests.progress.some((v) => v > 0)).toBe(true);
    expect(p.data.tutorial).toBe(true);
    // Une première défaite doit déjà permettre un achat.
    expect(p.affordable).toBeGreaterThan(0);
  });

  it("ouvre le monde suivant et le palier suivant après une victoire", () => {
    const p = new Profile(null);
    const w = play(p, 3);
    w.bossDefeated = true;
    const r = p.finishRun(w, false, "2026-12-24");
    expect(r.unlocked.some((u) => u.kind === "stage" && u.id === "ember")).toBe(true);
    expect(r.unlocked.some((u) => u.kind === "glyph" && u.id === "star")).toBe(true);
    expect(p.stageOpen("ember")).toBe(true);
    expect(p.stageOpen("library")).toBe(false);
    expect(p.maxTier("meadow")).toBe(1);
  });
});
