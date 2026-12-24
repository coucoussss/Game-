import { describe, expect, it } from "vitest";
import { GEAR, buyGear, buyWeapon, canBuy, claimLogin, claimMission, equip, fresh, parse, refresh, settle, type Summary } from "./profile";

const run = (o: Partial<Summary> = {}): Summary => ({ won: true, endless: false, contract: 1, wave: 4, score: 9000, scrap: 400, kills: 50, heads: 12, streak: 9, bosses: 1, ...o });

describe("sauvegarde", () => {
  it("survit aux données absentes, illisibles ou trafiquées", () => {
    for (const raw of [null, "", "{", "null", "[]", '{"v":2}', '{"v":1,"credits":"x","rank":-4,"weapons":{"ak":99,"zz":3},"main":"zz","gear":null,"missions":[null,{"kind":"?"}],"settings":{"sens":1e9}}']) {
      const p = parse(raw);
      expect(p.credits).toBe(0); expect(p.rank).toBe(1); expect(p.main).toBe("ak"); expect(p.weapons.ak).toBeLessThanOrEqual(8); expect(p.settings.sens).toBeLessThanOrEqual(4);
    }
  });
  it("se relit à l'identique", () => {
    const p = fresh(); refresh(p, 20000); settle(p, run()); buyWeapon(p, "ak");
    expect(parse(JSON.stringify(p))).toEqual(p);
  });
});
describe("économie", () => {
  it("un contrat gagné débloque le suivant, verse crédits et rang", () => {
    const p = fresh(); refresh(p, 1);
    const g = settle(p, run());
    expect(p.contract).toBe(2); expect(g.credits).toBeGreaterThan(400); expect(p.rank).toBeGreaterThan(1);
    settle(p, run()); expect(p.contract).toBe(2);
  });
  it("on n'achète jamais à crédit", () => {
    const p = fresh();
    expect(buyWeapon(p, "shotgun")).toBe(false); expect(canBuy(p)).toBe(false); expect(equip(p, "sniper")).toBe(false);
    p.credits = 5000;
    expect(buyWeapon(p, "shotgun")).toBe(true); expect(p.main).toBe("shotgun"); expect(p.credits).toBe(4100);
    for (const g of GEAR) { p.credits = 1e6; let n = 0; while (buyGear(p, g.id)) n++; expect(n).toBe(g.max); }
    let n = 0; while (buyWeapon(p, "ak")) n++; expect(n).toBe(7);
  });
  it("missions et prime quotidienne ne se touchent qu'une fois", () => {
    const p = fresh(); expect(refresh(p, 5)).toBe(true); expect(refresh(p, 5)).toBe(false);
    expect(new Set(p.missions.map((m) => m.kind)).size).toBe(3);
    expect(claimMission(p, 0)).toBe(0);
    p.missions[0]!.have = p.missions[0]!.goal;
    expect(claimMission(p, 0)).toBeGreaterThan(0); expect(claimMission(p, 0)).toBe(0);
    expect(claimLogin(p, 5)).toBe(60); expect(claimLogin(p, 5)).toBe(0); expect(claimLogin(p, 6)).toBe(90);
  });
});
