import { describe, expect, it } from "vitest";
import { Level } from "./collide";
import { Physics, type Body } from "./physics";

const level = new Level([[3, 1, 0, 1, 1, 3, 0.3]], 20, 20);
const center = (b: Body): { x: number; y: number; z: number } => { const o = { x: 0, y: 0, z: 0 }; for (const p of b.pts) { o.x += p.x / b.pts.length; o.y += p.y / b.pts.length; o.z += p.z / b.pts.length; } return o; };
const run = (w: Physics, s: number): void => { for (let i = 0; i < s * 60; i++) w.step(1 / 60); };

describe("physique", () => {
  it("une caisse lâchée se pose au sol, reste rigide et s'endort", () => {
    const w = new Physics(level); const b = w.add(Physics.box(-4, 2, 0, 0.3, 0.2, 0.4, 0.4)); run(w, 6);
    expect(b.asleep).toBe(true); const c = center(b); expect(c.y).toBeGreaterThan(0.15); expect(c.y).toBeLessThan(0.45);
    for (const r of b.rods) { const p = b.pts[r.a]!; const q = b.pts[r.b]!; expect(Math.abs(Math.hypot(p.x - q.x, p.y - q.y, p.z - q.z) - r.l)).toBeLessThan(0.02); }
  });
  it("un objet lancé ne traverse ni le mur ni le sol", () => {
    const w = new Physics(level); const b = w.add(Physics.box(0, 0.8, 0, 0.15, 0.15, 0.15, 0, [14, 2, 0]));
    for (let i = 0; i < 300; i++) { w.step(1 / 60); const c = center(b); expect(c.x).toBeLessThan(2.4); expect(c.y).toBeGreaterThan(0); }
  });
  it("une explosion réveille et éloigne les objets, une balle aussi", () => {
    const w = new Physics(level); const b = w.add(Physics.box(-4, 0.3, 0, 0.2, 0.2, 0.2, 0)); run(w, 4); expect(b.asleep).toBe(true);
    const x = center(b).x; w.blast(-3, 0.2, 0, 4, 9); expect(b.asleep).toBe(false); run(w, 4); expect(center(b).x).toBeLessThan(x - 0.5);
    const c = center(b); const z = c.z; expect(w.shoot(c.x, c.y, c.z - 5, 0, 0, 1, 30, 8)?.b).toBe(b); run(w, 3); expect(center(b).z).toBeGreaterThan(z + 0.1);
  });
});
