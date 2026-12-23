/** Tous les modèles du jeu, construits par code. Chacun regarde vers +z et repose sur y = 0. */
import * as THREE from "three";
import type { EnemyId } from "../data/enemies";
import { MAGES } from "../data/mages";
import type { StageId } from "../data/stages";
import type { MageId } from "../core/types";
import { Bone, MeshBuilder } from "./mesh";
import type { AnimSpec } from "./entities";

type Geo = THREE.InstancedBufferGeometry;
const mix = (a: number, b: number, t: number): number => new THREE.Color(a).lerp(new THREE.Color(b), t).getHex();

export function mageModel(id: MageId): Geo {
  const d = MAGES[id];
  const m = new MeshBuilder();
  const dark = mix(d.robe, 0x120a2a, 0.5);
  const skin = 0xffd0ae;
  // Robe évasée, avec un liseré clair.
  m.lathe([[0.02, 0.1], [0.44, 0.1], [0.41, 0.24], [0.3, 0.62], [0.2, 0.9], [0.02, 0.96]], { color: dark, top: d.robe });
  m.torus(0.425, 0.035, { color: d.trim, at: [0, 0.14, 0], rot: [Math.PI / 2, 0, 0], glow: 0.25 });
  m.torus(0.235, 0.04, { color: d.trim, at: [0, 0.6, 0], rot: [Math.PI / 2, 0, 0], glow: 0.15 });
  m.gem(0.065, { color: d.trim, at: [0, 0.6, 0.27], glow: 0.9 });
  // Bottes.
  m.pair((s) => m.ball(0.12, { color: 0x3b2440, at: [s * 0.14, 0.09, 0.06], scale: [1, 0.75, 1.5], bone: s > 0 ? Bone.legA : Bone.legB, pivot: [s * 0.14, 0.45, 0] }));
  // Cape.
  m.lathe([[0.24, 0.98], [0.3, 0.7], [0.4, 0.34], [0.5, 0.12]], { color: dark, top: mix(d.hat, 0x120a2a, 0.2), at: [0, 0, -0.07], scale: [1, 1, 1], bone: Bone.cloth, pivot: [0, 0.95, -0.07] });
  // Tête, cheveux et visage.
  const head = { bone: Bone.head, pivot: [0, 0.95, 0] as const };
  m.ball(0.27, { color: skin, at: [0, 1.15, 0.02], scale: [1, 0.95, 0.95], ...head }, 16);
  m.ball(0.285, { color: d.hair, at: [0, 1.19, -0.05], scale: [1.03, 0.98, 0.95], ...head }, 14);
  m.pair((s) => {
    m.ball(0.1, { color: d.hair, at: [s * 0.24, 1.08, 0.06], scale: [0.7, 1.5, 0.9], ...head }, 8);
    m.ball(0.043, { color: 0x1a1030, at: [s * 0.095, 1.15, 0.262], scale: [1, 1.5, 0.5], ...head }, 8);
    m.ball(0.015, { color: 0xffffff, at: [s * 0.095 + 0.012, 1.175, 0.285], glow: 1, ...head }, 5);
    m.ball(0.04, { color: 0xff9a8a, at: [s * 0.165, 1.085, 0.225], scale: [1, 0.6, 0.4], ...head }, 6);
  });
  // Grand chapeau à pointe cassée.
  m.lathe([[0.02, 0], [0.5, -0.05], [0.56, -0.02], [0.52, 0.02], [0.3, 0.05]], { color: mix(d.hat, 0x120a2a, 0.25), top: d.hat, at: [0, 1.31, -0.02], rot: [-0.1, 0, 0.04], ...head }, 20);
  m.torus(0.285, 0.05, { color: d.trim, at: [0, 1.36, -0.025], rot: [Math.PI / 2 - 0.1, 0, 0], glow: 0.35, ...head });
  m.bend([[0, 1.3, -0.02], [0.01, 1.58, -0.05], [-0.04, 1.82, -0.12], [-0.17, 1.96, -0.2], [-0.32, 1.93, -0.24]], 0.29, 0.03, { color: mix(d.hat, 0x120a2a, 0.1), top: mix(d.hat, 0xffffff, 0.12), ...head }, 14);
  m.gem(0.07, { color: d.trim, at: [-0.34, 1.88, -0.24], glow: 1.2, ...head });
  // Écharpe.
  m.torus(0.19, 0.07, { color: d.trim, at: [0, 0.94, 0], rot: [Math.PI / 2, 0, 0], scale: [1, 1, 0.8] });
  // Bras gauche.
  m.capsule(0.07, 0.22, { color: d.robe, at: [-0.3, 0.72, 0.03], rot: [0.2, 0, -0.55], bone: Bone.legA, pivot: [-0.22, 0.86, 0] });
  m.ball(0.075, { color: skin, at: [-0.4, 0.57, 0.08], bone: Bone.legA, pivot: [-0.22, 0.86, 0] }, 8);
  // Bras droit tenant la plume géante.
  const arm = { bone: Bone.cast, pivot: [0.22, 0.86, 0] as const };
  m.capsule(0.07, 0.24, { color: d.robe, at: [0.32, 0.74, 0.1], rot: [-0.7, 0, 0.5], ...arm });
  m.ball(0.08, { color: skin, at: [0.4, 0.66, 0.23], ...arm }, 8);
  m.tube(0.022, 0.03, 1.25, { color: 0xfff6dd, top: 0xffffff, at: [0.41, 0.82, 0.24], rot: [0.12, 0, -0.06], ...arm }, 7);
  m.cone(0.05, 0.2, { color: 0x2a1a55, at: [0.375, 0.13, 0.16], rot: [Math.PI + 0.12, 0, -0.06], ...arm }, 7);
  for (let i = 0; i < 7; i++) {
    const y = 0.95 + i * 0.1;
    const w = 0.2 * Math.sin(((i + 1.2) / 8) * Math.PI) + 0.04;
    m.pair((s) =>
      m.ball(1, {
        color: mix(d.trim, 0xffffff, 0.35), top: 0xffffff, glow: 0.35,
        at: [0.415 + s * w * 0.62 + i * 0.006, y + 0.05, 0.25 + i * 0.012], rot: [0.12, 0, s * -0.75], scale: [0.055, w * 0.85, 0.022], ...arm,
      }, 7));
  }
  m.ball(0.06, { color: d.trim, at: [0.46, 1.68, 0.35], glow: 1.4, scale: [0.7, 1.7, 0.7], ...arm }, 8);
  return m.build();
}

export const MAGE_ANIM: AnimSpec = { speed: 11, stride: 0.75, hop: 0.07, squash: 0.05, rim: 1.1, gloss: 0.12 };

export interface EnemyModel {
  readonly geo: Geo;
  readonly anim: AnimSpec;
  readonly rim: number;
}

function blot(): EnemyModel {
  const m = new MeshBuilder();
  m.lathe([[0.02, 0], [0.4, 0.02], [0.5, 0.16], [0.47, 0.36], [0.34, 0.55], [0.17, 0.7], [0.07, 0.83], [0.01, 0.93]], { color: 0x07443f, top: 0x4ff0b0 }, 16);
  m.bend([[0, 0.82, 0], [0.02, 0.95, -0.03], [0.1, 1.02, -0.06], [0.18, 0.98, -0.06]], 0.07, 0.02, { color: 0x4ff0b0, top: 0xaaffdc }, 6);
  m.eye(-0.16, 0.36, 0.38, 0.13).eye(0.17, 0.38, 0.37, 0.155);
  m.ball(0.08, { color: 0x06201f, at: [0.02, 0.18, 0.46], scale: [1.4, 0.7, 0.5] }, 8);
  m.ball(0.09, { color: 0x0b5a50, at: [0.42, 0.05, 0.12], scale: [1.4, 0.5, 1.2] }, 8);
  m.ball(0.07, { color: 0x0b5a50, at: [-0.44, 0.04, -0.1], scale: [1.4, 0.5, 1.2] }, 8);
  return { geo: m.build(), anim: { speed: 5.5, stride: 0, hop: 0.32, squash: 0.42, gloss: 0.7 }, rim: 0x5dffcf };
}

function skitter(): EnemyModel {
  const m = new MeshBuilder();
  m.ball(0.3, { color: 0x5a0a2c, top: 0xff5470, at: [0, 0.32, -0.12], scale: [1, 0.85, 1.25] }, 14);
  m.ball(0.2, { color: 0x7a1236, top: 0xff7a86, at: [0, 0.32, 0.25] }, 12);
  m.pair((s) => {
    m.ball(0.07, { color: 0xfff2a8, at: [s * 0.09, 0.38, 0.4], glow: 1.3 }, 8);
    m.cone(0.045, 0.2, { color: 0xffe0c8, at: [s * 0.09, 0.22, 0.46], rot: [1.9, 0, s * -0.3] }, 6);
    for (let i = 0; i < 3; i++) {
      const z = 0.18 - i * 0.2;
      const b = (i + (s > 0 ? 0 : 1)) % 2 ? Bone.legA : Bone.legB;
      const pv = [s * 0.2, 0.36, z] as const;
      m.bend([[s * 0.2, 0.34, z], [s * 0.42, 0.52, z + 0.02], [s * 0.56, 0.24, z + 0.05], [s * 0.6, 0, z + 0.08]], 0.05, 0.02, { color: 0x8a1540, top: 0xff6a80, bone: b, pivot: pv }, 6);
    }
    m.cone(0.05, 0.22, { color: 0xffc2b0, at: [s * 0.13, 0.62, -0.15], rot: [-0.5, 0, s * -0.4] }, 6);
  });
  m.cone(0.055, 0.26, { color: 0xffc2b0, at: [0, 0.68, -0.26], rot: [-0.6, 0, 0] }, 6);
  return { geo: m.build(), anim: { speed: 17, stride: 0.6, hop: 0.05, squash: 0.05, gloss: 0.4 }, rim: 0xff8a9a };
}

function wisp(): EnemyModel {
  const m = new MeshBuilder();
  m.lathe([[0.02, 1.2], [0.2, 1.14], [0.33, 0.95], [0.36, 0.72], [0.28, 0.48], [0.2, 0.28], [0.08, 0.1], [0.01, -0.02]], { color: 0x1d2a7a, top: 0xa9c4ff }, 14);
  m.lathe([[0.34, 0.74], [0.42, 0.56], [0.38, 0.5]], { color: 0x3a4fb8, top: 0x8fb0ff }, 12);
  m.ball(0.24, { color: 0x0a0d33, at: [0, 0.86, 0.17], scale: [0.95, 1, 0.75] }, 12);
  m.pair((s) => {
    m.ball(0.06, { color: 0x9ff6ff, at: [s * 0.1, 0.9, 0.34], glow: 2.2, scale: [1, 1.35, 0.6] }, 8);
    m.bend([[s * 0.3, 0.7, 0.02], [s * 0.5, 0.62, 0.16], [s * 0.52, 0.5, 0.34]], 0.09, 0.03, { color: 0x4a62d0, top: 0x9ab6ff, bone: Bone.sway, pivot: [s * 0.3, 0.7, 0] }, 6);
  });
  m.bend([[0, 1.16, 0], [0, 1.32, -0.06], [0.06, 1.42, -0.18]], 0.1, 0.02, { color: 0x8fb0ff, top: 0xd6e4ff }, 6);
  m.ball(0.09, { color: 0x9ff6ff, at: [0.52, 0.36, 0.36], glow: 1.8, bone: Bone.sway, pivot: [0.3, 0.7, 0] }, 8);
  return { geo: m.build(), anim: { speed: 3.4, stride: 0, hop: 0.16, squash: 0.07 }, rim: 0x9fc0ff };
}

function spitter(): EnemyModel {
  const m = new MeshBuilder();
  m.lathe([[0.02, 0], [0.3, 0.02], [0.27, 0.2], [0.21, 0.5], [0.25, 0.68]], { color: 0x8a6a9a, top: 0xf2dcff }, 12);
  m.lathe([[0.2, -0.04], [0.55, 0], [0.6, 0.08], [0.5, 0.28], [0.28, 0.44], [0.02, 0.5]], { color: 0x4a1080, top: 0xd46bff, at: [0, 0.68, 0], rot: [0.12, 0, 0], bone: Bone.head, pivot: [0, 0.6, 0] }, 16);
  for (const [a, h, r] of [[0.5, 0.94, 0.1], [2.1, 0.98, 0.08], [3.7, 0.95, 0.11], [5.2, 1, 0.075], [1.2, 1.1, 0.06]] as const)
    m.ball(r, { color: 0xffe6ff, at: [Math.sin(a) * (1.28 - h) * 1.25, h, Math.cos(a) * (1.28 - h) * 1.25], glow: 0.6, scale: [1, 0.55, 1], bone: Bone.head, pivot: [0, 0.6, 0] }, 8);
  m.eye(-0.12, 0.44, 0.25, 0.1).eye(0.12, 0.44, 0.25, 0.1);
  m.torus(0.085, 0.04, { color: 0x6a1aa0, at: [0, 0.23, 0.31] });
  m.ball(0.075, { color: 0xf08bff, at: [0, 0.23, 0.29], glow: 1.4 }, 8);
  m.pair((s) => m.ball(0.12, { color: 0x6a4a80, at: [s * 0.15, 0.05, 0.08], scale: [1, 0.6, 1.3], bone: s > 0 ? Bone.legA : Bone.legB, pivot: [s * 0.15, 0.2, 0] }, 8));
  return { geo: m.build(), anim: { speed: 7, stride: 0.6, hop: 0.06, squash: 0.12, gloss: 0.3 }, rim: 0xe49bff };
}

function brute(): EnemyModel {
  const m = new MeshBuilder();
  m.ball(0.72, { color: 0x1a2260, top: 0x6f8dff, at: [0, 0.92, -0.05], scale: [1.08, 0.95, 0.9] }, 16);
  m.ball(0.46, { color: 0x9fb0ff, top: 0xd4dcff, at: [0, 0.78, 0.28], scale: [1, 1, 0.75] }, 12);
  m.ball(0.34, { color: 0x2a3890, top: 0x7f9bff, at: [0, 1.42, 0.3], scale: [1.1, 0.9, 1] }, 14);
  m.box(0.36, 0.13, 0.2, { color: 0x10133a, at: [0, 1.29, 0.56] });
  m.pair((s) => {
    m.ball(0.07, { color: 0xffe36a, at: [s * 0.14, 1.48, 0.6], glow: 1.5, scale: [1.2, 0.8, 0.6] }, 8);
    m.box(0.2, 0.05, 0.1, { color: 0x1a2260, at: [s * 0.14, 1.57, 0.6], rot: [0, 0, s * 0.35] });
    m.cone(0.05, 0.13, { color: 0xfff4dc, at: [s * 0.11, 1.38, 0.64] }, 6);
    m.bend([[s * 0.25, 1.62, 0.2], [s * 0.5, 1.76, 0.2], [s * 0.6, 2, 0.32]], 0.12, 0.02, { color: 0xb9a58c, top: 0xfff1d8 }, 8);
    const pv = [s * 0.68, 1.25, 0] as const;
    const b = s > 0 ? Bone.legA : Bone.legB;
    m.bend([[s * 0.66, 1.25, 0], [s * 0.98, 1, 0.08], [s * 1, 0.62, 0.22]], 0.23, 0.2, { color: 0x263488, top: 0x7f9bff, bone: b, pivot: pv }, 8);
    m.ball(0.28, { color: 0x3346b0, top: 0x9db2ff, at: [s * 1, 0.45, 0.28], bone: b, pivot: pv }, 12);
    m.tube(0.2, 0.24, 0.4, { color: 0x141a4a, top: 0x3346a8, at: [s * 0.32, 0.2, 0], bone: s > 0 ? Bone.legB : Bone.legA, pivot: [s * 0.32, 0.5, 0] });
    m.rock(0.2, { color: 0x4a5a9a, top: 0xc0ccff, at: [s * 0.45, 1.5, -0.3] }, 3 + s);
  });
  return { geo: m.build(), anim: { speed: 5.5, stride: 0.4, hop: 0.06, squash: 0.06, gloss: 0.15 }, rim: 0x9db4ff };
}

function bomber(): EnemyModel {
  const m = new MeshBuilder();
  m.ball(0.46, { color: 0x6a1a06, top: 0xff9a3a, at: [0, 0.5, 0] }, 18);
  for (let i = 0; i < 9; i++) {
    const a = (i / 9) * Math.PI * 2 + 0.35;
    const y = i % 2 ? 0.72 : 0.36;
    const r = i % 2 ? 0.4 : 0.44;
    m.cone(0.075, 0.2, { color: 0xffd08a, at: [Math.sin(a) * r, y, Math.cos(a) * r], rot: [Math.PI / 2, 0, -a, ].map((v, k) => (k === 0 ? v - (y - 0.5) : v)) as [number, number, number] }, 5);
  }
  m.eye(-0.15, 0.58, 0.38, 0.13, 0xffffff, 0x2a0a00).eye(0.15, 0.58, 0.38, 0.13, 0xffffff, 0x2a0a00);
  m.ball(0.12, { color: 0x2a0800, at: [0, 0.36, 0.43], scale: [1.4, 0.7, 0.4] }, 8);
  m.bend([[0, 0.94, 0], [0.04, 1.1, 0], [0.14, 1.18, 0]], 0.045, 0.03, { color: 0x4a3a30 }, 6);
  m.gem(0.1, { color: 0xffe27a, at: [0.17, 1.22, 0], glow: 2.4, bone: Bone.spin, pivot: [0.17, 1.22, 0] });
  m.pair((s) => m.ball(0.12, { color: 0x7a2a10, at: [s * 0.2, 0.07, 0.05], scale: [1, 0.7, 1.5], bone: s > 0 ? Bone.legA : Bone.legB, pivot: [s * 0.2, 0.3, 0] }, 8));
  return { geo: m.build(), anim: { speed: 12, stride: 0.8, hop: 0.09, squash: 0.1, gloss: 0.5 }, rim: 0xffb36a };
}

function shell(): EnemyModel {
  const m = new MeshBuilder();
  m.lathe([[0.62, 0], [0.66, 0.08], [0.6, 0.26], [0.42, 0.46], [0.2, 0.56], [0.01, 0.58]], { color: 0x0a4a66, top: 0x5af0f0, at: [0, 0.2, -0.05], scale: [1, 1, 1.12] }, 10);
  m.torus(0.62, 0.06, { color: 0xd8fff4, at: [0, 0.24, -0.05], rot: [Math.PI / 2, 0, 0], scale: [1, 1.12, 1] });
  for (const [x, y, z, r] of [[0, 0.74, 0, 0.15], [0.3, 0.6, 0.15, 0.11], [-0.3, 0.6, 0.15, 0.11], [0.22, 0.6, -0.32, 0.11], [-0.22, 0.6, -0.32, 0.11]] as const)
    m.gem(r, { color: 0x9afff0, at: [x, y, z], glow: 0.7, scale: [1, 0.8, 1] });
  m.ball(0.24, { color: 0x14506a, top: 0x4ad0e0, at: [0, 0.28, 0.6] }, 12);
  m.eye(-0.1, 0.36, 0.76, 0.08).eye(0.1, 0.36, 0.76, 0.08);
  m.pair((s) => {
    m.bend([[s * 0.45, 0.2, 0.45], [s * 0.68, 0.24, 0.66], [s * 0.5, 0.26, 0.92]], 0.09, 0.12, { color: 0x14607a, top: 0x6af0f0, bone: Bone.sway, pivot: [s * 0.45, 0.2, 0.45] }, 6);
    m.ball(0.15, { color: 0x1a7a94, top: 0x8affff, at: [s * 0.5, 0.26, 0.93], scale: [0.9, 0.8, 1.3], bone: Bone.sway, pivot: [s * 0.45, 0.2, 0.45] }, 8);
    for (let i = 0; i < 3; i++) {
      const z = 0.32 - i * 0.34;
      m.capsule(0.07, 0.16, { color: 0x0e3e54, at: [s * 0.58, 0.12, z], rot: [0, 0, s * 0.5], bone: (i + (s > 0 ? 0 : 1)) % 2 ? Bone.legA : Bone.legB, pivot: [s * 0.5, 0.25, z] });
    }
  });
  return { geo: m.build(), anim: { speed: 10, stride: 0.6, hop: 0.03, squash: 0.03, gloss: 0.9 }, rim: 0x7afff0 };
}

function splitter(): EnemyModel {
  const m = new MeshBuilder();
  m.ball(0.5, { color: 0x3a6a08, top: 0xc8f24a, at: [0, 0.42, 0.12], scale: [1, 0.9, 1] }, 14);
  m.ball(0.42, { color: 0x3a6a08, top: 0xb4e040, at: [-0.34, 0.36, -0.22], scale: [1, 0.9, 1] }, 12);
  m.ball(0.42, { color: 0x3a6a08, top: 0xb4e040, at: [0.34, 0.36, -0.22], scale: [1, 0.9, 1] }, 12);
  m.eye(0, 0.56, 0.5, 0.17, 0xffffe0, 0x142a00).eye(-0.42, 0.52, 0.08, 0.12, 0xffffe0, 0x142a00).eye(0.42, 0.52, 0.08, 0.12, 0xffffe0, 0x142a00);
  m.ball(0.13, { color: 0x1a3404, at: [0, 0.28, 0.58], scale: [1.7, 0.5, 0.4] }, 8);
  for (const [x, z] of [[-0.12, 0.62], [0.12, 0.62]] as const) m.cone(0.035, 0.09, { color: 0xffffff, at: [x, 0.3, z], rot: [Math.PI, 0, 0] }, 5);
  return { geo: m.build(), anim: { speed: 5, stride: 0, hop: 0.22, squash: 0.34, gloss: 0.8 }, rim: 0xe0ff7a };
}

function mite(): EnemyModel {
  const m = new MeshBuilder();
  m.ball(0.34, { color: 0x3a6a08, top: 0xc8f24a, at: [0, 0.32, 0] }, 12);
  m.eye(0, 0.4, 0.25, 0.17, 0xffffe0, 0x142a00);
  m.pair((s) => m.cone(0.06, 0.2, { color: 0xe6ff9a, at: [s * 0.18, 0.66, 0], rot: [0, 0, s * -0.4] }, 5));
  return { geo: m.build(), anim: { speed: 8, stride: 0, hop: 0.3, squash: 0.4, gloss: 0.8 }, rim: 0xe0ff7a };
}

function lancer(): EnemyModel {
  const m = new MeshBuilder();
  m.ball(0.44, { color: 0x6a4208, top: 0xffcf5a, at: [0, 0.66, -0.12], scale: [0.95, 0.9, 1.35] }, 14);
  m.ball(0.3, { color: 0x7a4e10, top: 0xffdc7a, at: [0, 0.78, 0.5], scale: [0.95, 0.95, 1.15] }, 12);
  m.cone(0.11, 0.85, { color: 0xfff2d0, top: 0xffffff, at: [0, 0.98, 1.05], rot: [1.25, 0, 0], glow: 0.5 }, 8);
  m.box(0.62, 0.2, 0.7, { color: 0x4a2a80, top: 0x9a6bff, at: [0, 0.98, -0.12] });
  m.pair((s) => {
    m.ball(0.055, { color: 0xff5a4a, at: [s * 0.17, 0.86, 0.74], glow: 1.5 }, 8);
    m.cone(0.07, 0.22, { color: 0xd89a3a, at: [s * 0.2, 1.06, 0.4], rot: [-0.3, 0, s * -0.5] }, 6);
    for (const z of [0.25, -0.45]) m.tube(0.1, 0.12, 0.42, { color: 0x4a2c08, top: 0xc08a30, at: [s * 0.26, 0.21, z], bone: (z > 0) === s > 0 ? Bone.legA : Bone.legB, pivot: [s * 0.26, 0.5, z] }, 8);
  });
  m.bend([[0, 0.8, -0.66], [0, 0.95, -0.9], [0, 0.8, -1.08]], 0.07, 0.03, { color: 0x9a6bff, bone: Bone.sway, pivot: [0, 0.8, -0.66] }, 6);
  return { geo: m.build(), anim: { speed: 10, stride: 0.65, hop: 0.08, squash: 0.04, gloss: 0.25 }, rim: 0xffe08a };
}

function inkking(): EnemyModel {
  const m = new MeshBuilder();
  // Montagne d'encre couronnée : tout le modèle est à l'échelle 1 = rayon de collision 1,9.
  m.lathe([[0.05, 0], [1.9, 0.02], [2.15, 0.25], [2, 0.8], [1.72, 1.5], [1.35, 2.15], [0.9, 2.65], [0.4, 2.92], [0.02, 3]], { color: 0x0d0c3c, top: 0x7c8cff }, 26);
  for (let i = 0; i < 9; i++) {
    const a = (i / 9) * Math.PI * 2 + 0.2;
    m.ball(0.42 + 0.14 * Math.sin(i * 2.7), { color: 0x100f48, top: 0x2f38a8, at: [Math.sin(a) * 1.98, 0.14, Math.cos(a) * 1.98], scale: [1.2, 0.6, 1.2] }, 10);
  }
  m.eye(-0.62, 1.78, 1.24, 0.4, 0xffffff, 0x1a0a4a, 0.7).eye(0.66, 1.84, 1.2, 0.48, 0xffffff, 0x1a0a4a, 0.7);
  // Gueule.
  m.ball(0.78, { color: 0x070522, at: [0, 0.98, 1.58], scale: [1.15, 0.52, 0.42] }, 16);
  m.ball(0.5, { color: 0xff5a8a, at: [0, 0.82, 1.7], scale: [1.05, 0.36, 0.42], glow: 0.25, bone: Bone.jaw, pivot: [0, 1, 1.2] }, 10);
  for (let i = -3; i <= 3; i++) {
    m.cone(0.11, 0.3, { color: 0xffffff, at: [i * 0.23, 1.25 - Math.abs(i) * 0.05, 1.88 - Math.abs(i) * 0.05], rot: [Math.PI, 0, 0], glow: 0.2 }, 6);
    if (i % 2) m.cone(0.1, 0.24, { color: 0xffffff, at: [i * 0.23, 0.7 + Math.abs(i) * 0.05, 1.9 - Math.abs(i) * 0.06], glow: 0.2 }, 6);
  }
  // Couronne.
  m.tube(0.82, 0.7, 0.34, { color: 0xb87408, top: 0xffd75a, at: [0, 2.94, -0.05], rot: [-0.08, 0, 0.1], glow: 0.35 }, 18);
  for (let i = 0; i < 7; i++) {
    const a = (i / 7) * Math.PI * 2;
    const x = Math.sin(a) * 0.76;
    const z = Math.cos(a) * 0.76 - 0.05;
    m.cone(0.17, 0.52, { color: 0xffc23a, top: 0xfff0a0, at: [x, 3.32 + x * 0.1, z], glow: 0.4 }, 5);
    m.gem(0.11, { color: i % 2 ? 0x6affff : 0xff6aa8, at: [Math.sin(a + 0.45) * 0.82, 2.96, Math.cos(a + 0.45) * 0.82 - 0.05], glow: 1.4 });
  }
  m.pair((s) => {
    m.bend([[s * 1.6, 1.35, 0.4], [s * 2.5, 1.5, 0.7], [s * 2.75, 0.85, 1.35]], 0.34, 0.24, { color: 0x1b1c6c, top: 0x7082f8, bone: Bone.sway, pivot: [s * 1.6, 1.35, 0.4] }, 10);
    m.ball(0.42, { color: 0x2a2f96, top: 0x8c9cff, at: [s * 2.78, 0.75, 1.45], bone: Bone.sway, pivot: [s * 1.6, 1.35, 0.4] }, 12);
  });
  return { geo: m.build(), anim: { speed: 2.6, stride: 0, hop: 0.12, squash: 0.12, gloss: 1, rim: 1.3 }, rim: 0x9fb0ff };
}

function cinder(): EnemyModel {
  const m = new MeshBuilder();
  // Papillon de braise : corselet d'obsidienne, masque cornu, quatre ailes incandescentes.
  const y = 1.7;
  m.lathe([[0.02, -1.15], [0.22, -0.9], [0.5, -0.3], [0.62, 0.15], [0.5, 0.55], [0.24, 0.78], [0.02, 0.82]], { color: 0x2a0a10, top: 0x8a2418, at: [0, y, 0] }, 14);
  for (let i = 0; i < 4; i++) m.torus(0.52 - i * 0.1, 0.05, { color: 0xffa63a, at: [0, y - 0.1 - i * 0.26, 0], rot: [Math.PI / 2, 0, 0], glow: 1.5 });
  m.gem(0.26, { color: 0xffd23a, at: [0, y + 0.2, 0.55], glow: 1.9 });
  m.ball(0.46, { color: 0x3a0c10, top: 0xd8452a, at: [0, y + 1.1, 0.12], scale: [1, 1.05, 0.95] }, 14);
  m.box(0.62, 0.6, 0.2, { color: 0xffe2b8, top: 0xfff6e6, at: [0, y + 1.08, 0.5], glow: 0.2 });
  m.pair((s) => {
    m.ball(0.13, { color: 0xff5a1a, at: [s * 0.16, y + 1.13, 0.6], glow: 2.4, scale: [1.2, 0.75, 0.5] }, 8);
    m.box(0.3, 0.07, 0.1, { color: 0x5a1410, at: [s * 0.17, y + 1.27, 0.62], rot: [0, 0, s * 0.4] });
    m.bend([[s * 0.28, y + 1.42, 0.1], [s * 0.62, y + 1.8, 0], [s * 0.5, y + 2.3, 0.15]], 0.15, 0.02, { color: 0x4a1210, top: 0xffb04a, glow: 0.3 }, 8);
    const pv = [s * 0.4, y + 0.3, -0.25] as const;
    const b = s > 0 ? Bone.wingL : Bone.wingR;
    const wing = (cx: number, cy: number, w: number, h: number, r: number, c0: number, c1: number, glow: number, z: number): void => {
      m.ball(1, { color: c0, top: c1, glow, at: [s * cx, y + cy, z], rot: [0, 0, s * r], scale: [w, h, 0.06], bone: b, pivot: pv }, 14);
    };
    wing(1.6, 1.05, 1.3, 0.8, 0.45, 0xa8200e, 0xff8a2a, 0.55, -0.3);
    wing(1.75, 1.1, 0.85, 0.48, 0.45, 0xff9a2a, 0xffe27a, 1.3, -0.24);
    wing(1.25, -0.5, 0.92, 0.58, -0.5, 0x8a160e, 0xff6a20, 0.5, -0.32);
    wing(1.35, -0.52, 0.56, 0.32, -0.5, 0xffa63a, 0xfff0a0, 1.2, -0.26);
    m.ball(0.22, { color: 0x2a0508, at: [s * 1.85, y + 1.18, -0.18], scale: [1, 1, 0.25], bone: b, pivot: pv }, 10);
    m.bend([[s * 0.5, y + 0.35, 0.2], [s * 0.9, y - 0.1, 0.55], [s * 0.75, y - 0.35, 0.95]], 0.13, 0.07, { color: 0x4a1210, top: 0xc03a20, bone: Bone.sway, pivot: [s * 0.5, y + 0.35, 0.2] }, 8);
    m.gem(0.2, { color: 0xffb03a, at: [s * 0.74, y - 0.38, 1.02], glow: 1.8, bone: Bone.sway, pivot: [s * 0.5, y + 0.35, 0.2] });
  });
  return { geo: m.build(), anim: { speed: 1.6, stride: 0, hop: 0.18, squash: 0.02, flap: 0.42, flapSpeed: 5, gloss: 0.5, rim: 1.2 }, rim: 0xff9a4a };
}

function tome(): EnemyModel {
  const m = new MeshBuilder();
  // Grimoire vivant : deux battants de couverture, un éventail de pages et un œil unique.
  const y = 1.9;
  const hinge = [0, y, -0.5] as const;
  m.tube(0.28, 0.28, 3, { color: 0x2a1040, top: 0x6a2a9a, at: [0, y, -0.55] }, 10);
  m.pair((s) => {
    const b = s > 0 ? Bone.wingL : Bone.wingR;
    const wing = (geo: (o: { at: [number, number, number]; rot: [number, number, number]; bone: typeof b; pivot: readonly [number, number, number] }) => void, x: number, z: number, r: number): void =>
      geo({ at: [s * x, y, z], rot: [0, -s * r, 0], bone: b, pivot: hinge });
    wing((o) => m.box(2.05, 3, 0.16, { color: 0x3a1460, top: 0x8a3ac8, ...o }), 1.05, -0.12, 0.38);
    wing((o) => m.box(1.85, 2.7, 0.22, { color: 0xd8b88a, top: 0xfff2d2, glow: 0.12, ...o }), 0.98, 0.05, 0.42);
    wing((o) => m.box(1.6, 2.5, 0.1, { color: 0xe8cfa0, top: 0xfffae6, glow: 0.18, ...o }), 0.84, 0.22, 0.6);
    for (let i = 0; i < 5; i++) wing((o) => m.box(1.1 - (i % 2) * 0.3, 0.07, 0.04, { color: 0x7a3ab0, glow: 0.9, ...o, at: [o.at[0], y + 0.85 - i * 0.42, o.at[2]] }), 1.05, 0.36, 0.6);
    for (const k of [1, -1]) {
      wing((o) => m.box(0.42, 0.42, 0.3, { color: 0xc8922a, top: 0xffe08a, glow: 0.3, ...o, at: [s * 1.86, y + k * 1.32, 0.3] }), 1.86, 0.3, 0.38);
    }
    m.bend([[s * 0.5, y - 1.4, -0.2], [s * 0.9, y - 1.9, 0.2], [s * 0.6, y - 2.1, 0.8]], 0.12, 0.05, { color: 0xb0204a, top: 0xff5a8a, bone: Bone.sway, pivot: [s * 0.5, y - 1.4, -0.2] }, 8);
  });
  m.ball(0.72, { color: 0xfff6e8, at: [0, y + 0.1, 0.32], glow: 0.15 }, 20);
  m.ball(0.44, { color: 0x7a10e0, top: 0xc05aff, at: [0, y + 0.1, 0.8], scale: [1, 1, 0.55], glow: 0.7 }, 14);
  m.ball(0.21, { color: 0x120020, at: [0, y + 0.1, 0.98], scale: [0.65, 1.35, 0.5] }, 10);
  m.ball(0.08, { color: 0xffffff, at: [0.16, y + 0.32, 1.02], glow: 1.5 }, 6);
  m.torus(0.8, 0.11, { color: 0x4a1a70, top: 0x9a4ae0, at: [0, y + 0.1, 0.36], glow: 0.2 });
  for (let i = 0; i < 6; i++) {
    const a = (i / 6) * Math.PI * 2;
    m.box(0.36, 0.48, 0.03, { color: 0xfff2d2, glow: 0.45, at: [Math.sin(a) * 2.7, y + Math.sin(i * 2.4) * 1.1, Math.cos(a) * 2.7], rot: [0.3, a, 0.4 * Math.sin(i)], bone: Bone.spin, pivot: [0, y, 0] });
  }
  return { geo: m.build(), anim: { speed: 1.5, stride: 0, hop: 0.2, squash: 0.02, flap: 0.12, flapSpeed: 2.4, gloss: 0.2, rim: 1.1 }, rim: 0xd9a0ff };
}

export function enemyModel(id: EnemyId): EnemyModel {
  const make: Record<EnemyId, () => EnemyModel> = {
    blot, skitter, wisp, spitter, brute, bomber, shell, splitter, mite, lancer, inkking, cinder, tome,
  };
  return make[id]();
}

// ───────────────────────────── Objets ─────────────────────────────

export function gemModel(): Geo {
  return new MeshBuilder().gem(0.2, { color: 0xffffff, at: [0, 0.32, 0], scale: [0.8, 1.35, 0.8], glow: 0.9, bone: Bone.spin, pivot: [0, 0.32, 0] }).build();
}
export function heartModel(): Geo {
  const m = new MeshBuilder();
  const o = { bone: Bone.spin, pivot: [0, 0.5, 0] as const, glow: 0.7 };
  m.pair((s) => m.ball(0.17, { color: 0xff4a7a, top: 0xffa0b8, at: [s * 0.12, 0.6, 0], rot: [0, 0, s * 0.5], scale: [1, 1.25, 0.8], ...o }, 12));
  m.cone(0.24, 0.36, { color: 0xff7a9a, top: 0xff3a6a, at: [0, 0.36, 0], rot: [Math.PI, 0, 0], scale: [1, 1, 0.6], ...o }, 12);
  return m.build();
}
export function magnetModel(): Geo {
  const m = new MeshBuilder();
  const o = { bone: Bone.spin, pivot: [0, 0.5, 0] as const };
  m.torus(0.2, 0.085, { color: 0xff3a4a, at: [0, 0.45, 0], rot: [0, 0, Math.PI], glow: 0.5, ...o }, Math.PI);
  m.pair((s) => {
    m.tube(0.085, 0.085, 0.16, { color: 0xff3a4a, at: [s * 0.2, 0.53, 0], glow: 0.5, ...o });
    m.tube(0.088, 0.088, 0.12, { color: 0xffffff, at: [s * 0.2, 0.67, 0], glow: 0.8, ...o });
  });
  return m.build();
}
export function bombModel(): Geo {
  const m = new MeshBuilder();
  m.ball(0.27, { color: 0x1a1a40, top: 0x5a62c8, at: [0, 0.34, 0] }, 14);
  m.tube(0.09, 0.09, 0.1, { color: 0xffd76a, at: [0, 0.62, 0], glow: 0.4 });
  m.gem(0.12, { color: 0xffffff, at: [0, 0.78, 0], glow: 2.2, bone: Bone.spin, pivot: [0, 0.78, 0] });
  m.torus(0.275, 0.025, { color: 0x9fd8ff, at: [0, 0.34, 0], rot: [Math.PI / 2, 0, 0], glow: 1.4 });
  return m.build();
}
export function inkModel(): Geo {
  const m = new MeshBuilder();
  const o = { bone: Bone.spin, pivot: [0, 0.3, 0] as const };
  m.lathe([[0.02, 0.08], [0.17, 0.08], [0.2, 0.18], [0.17, 0.3], [0.08, 0.36], [0.08, 0.42], [0.12, 0.44]], { color: 0x4a2ac8, top: 0xb08aff, glow: 0.8, ...o }, 12);
  m.tube(0.07, 0.07, 0.08, { color: 0xffd76a, at: [0, 0.48, 0], glow: 0.7, ...o }, 8);
  return m.build();
}
export function chestModel(): Geo {
  const m = new MeshBuilder();
  // Grimoire fermé qui lévite.
  const o = { bone: Bone.float, pivot: [0, 0.6, 0] as const };
  m.box(0.9, 0.26, 0.7, { color: 0x6a2ad0, top: 0xa86aff, at: [0, 0.6, 0], glow: 0.2, ...o });
  m.box(0.84, 0.17, 0.66, { color: 0xffe9c0, at: [0.05, 0.6, 0.03], glow: 0.4, ...o });
  m.box(0.14, 0.3, 0.74, { color: 0xffc83a, at: [-0.4, 0.6, 0], glow: 0.5, ...o });
  m.gem(0.17, { color: 0xffe27a, at: [0.04, 0.76, 0], scale: [1, 0.5, 1], glow: 1.6, ...o });
  return m.build();
}

// ───────────────────────────── Décor ─────────────────────────────

const PROP_ANIM: AnimSpec = { speed: 0, stride: 0, hop: 0, squash: 0, rim: 0.35 };

export interface PropModel {
  readonly geo: Geo;
  readonly anim: AnimSpec;
  readonly rim: number;
  /** Lumière portée par ce décor (couleur), le cas échéant. */
  readonly light?: number;
  readonly lightY?: number;
}

function leafBlob(m: MeshBuilder, x: number, y: number, z: number, r: number, c: number, t: number, seed: number): void {
  m.rock(r, { color: c, top: t, at: [x, y, z], bone: Bone.sway, pivot: [x * 0.2, 0.5, z * 0.2] }, seed);
}

export function propModels(stage: StageId): PropModel[] {
  const list: { m: MeshBuilder; rim: number; light?: number; lightY?: number }[] = [];
  const add = (rim: number, make: (m: MeshBuilder) => void, light?: number, lightY?: number): void => {
    const m = new MeshBuilder();
    make(m);
    list.push({ m, rim, ...(light !== undefined ? { light, lightY: lightY ?? 1 } : {}) });
  };
  if (stage === "meadow") {
    add(0x7affd0, (m) => {
      m.bend([[0, 0, 0], [0.08, 0.6, 0], [-0.04, 1.2, 0.05], [0.05, 1.7, 0]], 0.32, 0.15, { color: 0x2e2140, top: 0x6b4d6a });
      m.pair((s) => m.bend([[0, 0.12, 0], [s * 0.35, 0.05, 0.2], [s * 0.55, -0.05, 0.3]], 0.14, 0.04, { color: 0x2e2140 }, 5));
      leafBlob(m, 0, 2.1, 0, 1, 0x0d4a4c, 0x2fb08a, 1);
      leafBlob(m, 0.6, 1.75, 0.3, 0.66, 0x0d4550, 0x2a9c86, 2);
      leafBlob(m, -0.62, 1.85, 0.15, 0.62, 0x0b3f4c, 0x2a9c86, 3);
      leafBlob(m, 0.05, 2.75, -0.05, 0.66, 0x15605a, 0x58d49a, 4);
      for (const [x, y, z] of [[0.7, 2.1, 0.75], [-0.5, 2.3, 0.8], [0.1, 2.9, 0.6], [-0.9, 1.9, 0.45]] as const) m.ball(0.07, { color: 0xffe9a0, at: [x, y, z], glow: 1.8 }, 6);
    });
    add(0x9fc8ff, (m) => {
      m.rock(0.8, { color: 0x232a4c, top: 0x6f82b0, at: [-0.15, 0.4, 0], scale: [1.1, 0.95, 0.95] }, 5);
      m.rock(0.5, { color: 0x232a4c, top: 0x7c90bc, at: [0.7, 0.25, 0.3] }, 7);
      m.rock(0.34, { color: 0x232a4c, top: 0x6f82b0, at: [-0.75, 0.15, 0.5] }, 9);
      m.rock(0.62, { color: 0x1a5a50, top: 0x46b888, at: [-0.2, 0.78, -0.05], scale: [1, 0.45, 0.9] }, 6);
    });
    add(0x8fe8ff, (m) => {
      // Pilier de ruine gravé d'une rune.
      m.box(1.1, 0.3, 1.1, { color: 0x2f3560, top: 0x6a76a8, at: [0, 0.12, 0] });
      m.tube(0.4, 0.46, 1.5, { color: 0x3a4070, top: 0x8c98cc, at: [0, 0.95, 0] }, 9);
      m.box(1, 0.26, 0.95, { color: 0x4a5288, top: 0x9aa6d8, at: [0.05, 1.76, 0], rot: [0.05, 0.2, 0.09] });
      m.rock(0.34, { color: 0x3a4070, top: 0x8c98cc, at: [0.85, 0.16, 0.5] }, 4);
      m.torus(0.19, 0.035, { color: 0x6af0ff, at: [0, 1.05, 0.43], glow: 2 });
      m.box(0.04, 0.5, 0.05, { color: 0x6af0ff, at: [0, 1.05, 0.44], glow: 2 });
    }, 0x3aa8c8, 1.2);
    add(0xc0a0ff, (m) => {
      const shroom = (x: number, z: number, h: number, r: number): void => {
        m.bend([[x, 0, z], [x + 0.05, h * 0.5, z], [x, h, z]], r * 0.28, r * 0.2, { color: 0x6a5a9a, top: 0xe6dcff }, 6);
        m.lathe([[r * 0.25, -0.06], [r, 0], [r * 1.02, r * 0.16], [r * 0.7, r * 0.5], [r * 0.3, r * 0.68], [0.01, r * 0.72]], { color: 0x3a2aa8, top: 0x9a8aff, at: [x, h, z], glow: 0.45 }, 14);
        m.lathe([[0.01, -0.05], [r * 0.9, 0.01]], { color: 0x9af0ff, at: [x, h - 0.02, z], glow: 1.5 }, 12);
        for (let i = 0; i < 5; i++) m.ball(r * 0.11, { color: 0xc8f8ff, at: [x + Math.sin(i * 1.3) * r * 0.62, h + r * 0.5, z + Math.cos(i * 1.3) * r * 0.62], glow: 1.3 }, 6);
      };
      shroom(0, 0, 1.25, 0.8);
      shroom(0.62, 0.4, 0.6, 0.4);
      shroom(-0.55, 0.42, 0.45, 0.32);
    }, 0x5a6aff, 0.9);
  } else if (stage === "ember") {
    add(0xff9a6a, (m) => {
      m.bend([[0, 0, 0], [0.12, 0.8, 0], [-0.1, 1.6, 0.05], [0.15, 2.3, 0]], 0.34, 0.1, { color: 0x1c0f18, top: 0x5a3038 });
      m.bend([[0, 1.25, 0], [0.6, 1.8, 0.2], [0.8, 2.4, 0.1]], 0.14, 0.03, { color: 0x24121c, top: 0x6a3a40 }, 7);
      m.bend([[-0.05, 1.5, 0], [-0.6, 1.95, 0.1], [-0.95, 2.05, 0.4]], 0.12, 0.03, { color: 0x24121c, top: 0x6a3a40 }, 7);
      m.bend([[0.1, 2, 0], [0.35, 2.7, -0.1], [0.2, 3.1, 0]], 0.09, 0.02, { color: 0x24121c, top: 0x6a3a40 }, 7);
      for (let i = 0; i < 5; i++) m.gem(0.09, { color: 0xff8a2a, at: [Math.sin(i * 2.1) * 0.24, 0.35 + i * 0.32, 0.24 * Math.cos(i)], glow: 1.8 });
    });
    add(0xff8a5a, (m) => {
      for (const [x, z, h, r] of [[0, 0, 1.5, 0.45], [0.65, 0.2, 0.95, 0.38], [-0.6, 0.15, 1.1, 0.4], [0.2, 0.65, 0.6, 0.34], [-0.25, -0.55, 1.8, 0.4]] as const) {
        m.tube(r, r * 1.05, h, { color: 0x1a1220, top: 0x54405a, at: [x, h / 2, z] }, 6);
        m.tube(r * 0.98, r, 0.03, { color: 0x7a5a70, at: [x, h + 0.01, z] }, 6);
      }
      m.box(0.9, 0.05, 0.08, { color: 0xff6a1a, at: [0, 0.18, 0.62], rot: [0, 0.5, 0.2], glow: 1.8 });
    });
    add(0xffb06a, (m) => {
      for (const [x, z, h, r, t] of [[0, 0, 1.6, 0.34, 0.05], [0.42, 0.2, 1, 0.24, -0.4], [-0.4, 0.15, 1.1, 0.25, 0.4], [0.05, 0.42, 0.7, 0.2, 0]] as const)
        m.gem(1, { color: 0xb0200a, top: 0xffb84a, at: [x, h * 0.5, z], rot: [z * 0.6, 0, t], scale: [r, h * 0.62, r], glow: 1.1 });
      m.rock(0.5, { color: 0x24121c, top: 0x54303a, at: [0, 0.08, 0], scale: [1.4, 0.5, 1.2] }, 2);
    }, 0xff6a1a, 1);
    add(0xffc08a, (m) => {
      // Brasero.
      m.tube(0.16, 0.3, 0.9, { color: 0x2a1a26, top: 0x6a4a56, at: [0, 0.45, 0] }, 8);
      m.lathe([[0.1, 0], [0.42, 0.16], [0.54, 0.38], [0.48, 0.38], [0.02, 0.24]], { color: 0x3a2430, top: 0x9a6a6a, at: [0, 0.85, 0] }, 12);
      m.ball(0.36, { color: 0xff5a10, top: 0xffe27a, at: [0, 1.25, 0], scale: [1, 1.1, 1], glow: 1.8, bone: Bone.sway, pivot: [0, 1.1, 0] }, 10);
      m.cone(0.24, 0.7, { color: 0xff8a20, top: 0xfff0a0, at: [0.04, 1.65, 0], glow: 2, bone: Bone.sway, pivot: [0, 1.1, 0] }, 7);
    }, 0xff8a2a, 1.7);
  } else {
    add(0xd0a0ff, (m) => {
      // Pile de livres géants.
      const cols = [0x8a2a4a, 0x2a4a9a, 0x5a2a8a, 0x1f6a6a, 0x9a5a1a];
      let y = 0;
      for (let i = 0; i < 5; i++) {
        const h = 0.3 + (i % 3) * 0.07;
        const r = Math.sin(i * 2.7) * 0.5;
        m.box(1.25 - i * 0.07, h, 0.95 - i * 0.04, { color: mix(cols[i]!, 0x0a0618, 0.45), top: cols[i]!, at: [Math.sin(i * 4) * 0.08, y + h / 2, 0], rot: [0, r, 0] });
        m.box(1.2 - i * 0.07, h * 0.62, 0.96 - i * 0.04, { color: 0xc8aa80, top: 0xf2dcb0, at: [Math.sin(i * 4) * 0.08 + 0.05, y + h / 2, 0.02], rot: [0, r, 0] });
        y += h;
      }
    });
    add(0xb090ff, (m) => {
      // Étagère brisée.
      m.box(2, 2.1, 0.6, { color: 0x24142e, top: 0x553466, at: [0, 1.02, -0.12] });
      for (let s = 0; s < 3; s++) {
        m.box(1.8, 0.08, 0.7, { color: 0x6a4478, at: [0, 0.22 + s * 0.66, 0.02] });
        for (let i = 0; i < 7; i++) {
          if ((i * 7 + s * 5) % 6 === 0) continue;
          const c = [0xb03a5a, 0x3a62c8, 0x7a3ab8, 0x2a9a8a, 0xc8882a][(i + s * 2) % 5]!;
          m.box(0.18, 0.4 + ((i * 3 + s) % 4) * 0.04, 0.4, { color: mix(c, 0x0a0618, 0.4), top: c, at: [-0.75 + i * 0.25, 0.5 + s * 0.66, 0.1], rot: [0, 0, (i % 3) * 0.06], glow: i % 5 === 0 ? 0.5 : 0 });
        }
      }
    });
    add(0xffd9a0, (m) => {
      for (const [x, z, h, r] of [[0, 0, 1.4, 0.3], [0.5, 0.25, 0.85, 0.24], [-0.42, 0.32, 0.6, 0.22]] as const) {
        m.tube(r * 0.92, r, h, { color: 0xb09ac0, top: 0xfff2dc, at: [x, h / 2, z], glow: 0.1 }, 10);
        m.ball(r * 1.1, { color: 0xe6d6e6, at: [x, h * 0.96, z], scale: [1, 0.4, 1] }, 10);
        m.ball(0.12, { color: 0xffa83a, top: 0xfff6c0, at: [x, h + 0.24, z], scale: [0.8, 1.9, 0.8], glow: 2.4, bone: Bone.sway, pivot: [x, h, z] }, 8);
      }
      m.lathe([[0.02, 0], [0.95, 0.01], [0.9, 0.1], [0.2, 0.12]], { color: 0x8a6a2a, top: 0xffd76a }, 14);
    }, 0xffa04a, 1.8);
    add(0xb0a0ff, (m) => {
      // Encrier géant et sa plume.
      m.lathe([[0.02, 0], [0.62, 0.02], [0.72, 0.25], [0.6, 0.62], [0.32, 0.82], [0.3, 0.95], [0.4, 1], [0.38, 1.06], [0.24, 1.04]], { color: 0x1a1450, top: 0x6a5ae0 }, 16);
      m.tube(0.25, 0.25, 0.03, { color: 0x8a5aff, at: [0, 1.02, 0], glow: 1.4 }, 12);
      m.bend([[0, 0.9, 0], [0.18, 1.7, 0], [0.5, 2.5, -0.05]], 0.04, 0.03, { color: 0xffffff });
      for (let i = 0; i < 6; i++) m.ball(1, { color: 0xb8a8ff, top: 0xffffff, at: [0.2 + i * 0.065, 1.65 + i * 0.17, 0], rot: [0, 0, -0.45], scale: [0.2 - Math.abs(i - 2.5) * 0.03, 0.17, 0.04], glow: 0.3 }, 8);
    }, 0x7a4aff, 1.1);
  }
  return list.map((e) => ({
    geo: e.m.build(), anim: PROP_ANIM, rim: e.rim,
    ...(e.light !== undefined ? { light: e.light, lightY: e.lightY ?? 1 } : {}),
  }));
}

/** Petits éléments de sol sans collision : touffes, fleurs, cailloux, feuilles volantes. */
export function detailModels(stage: StageId): PropModel[] {
  const out: PropModel[] = [];
  const push = (rim: number, make: (m: MeshBuilder) => void): void => {
    const m = new MeshBuilder();
    make(m);
    out.push({ geo: m.build(), anim: PROP_ANIM, rim });
  };
  const tuft = (m: MeshBuilder, n: number, h: number, c: number, t: number, spread = 0.2): void => {
    for (let i = 0; i < n; i++) {
      const a = (i / n) * Math.PI * 2 + i;
      const r = spread * (0.3 + 0.7 * ((i * 0.618) % 1));
      const l = h * (0.65 + 0.5 * ((i * 0.377) % 1));
      m.cone(0.035, l, { color: c, top: t, at: [Math.sin(a) * r, l / 2 - 0.02, Math.cos(a) * r], rot: [Math.cos(a) * 0.4, 0, -Math.sin(a) * 0.4], bone: Bone.sway, pivot: [Math.sin(a) * r, 0, Math.cos(a) * r] }, 3);
    }
  };
  if (stage === "meadow") {
    push(0x5affc0, (m) => tuft(m, 9, 0.5, 0x0c3c44, 0x3fc495, 0.28));
    push(0xffc0f0, (m) => {
      tuft(m, 4, 0.3, 0x0c3c44, 0x36a886, 0.16);
      for (const [x, z, h, c] of [[0.05, 0.05, 0.42, 0xff9ae0], [-0.16, 0.08, 0.32, 0xfff0a0], [0.12, -0.14, 0.36, 0x9ad0ff]] as const) {
        m.tube(0.012, 0.015, h, { color: 0x2a8a6a, at: [x, h / 2, z] }, 4);
        m.ball(0.07, { color: c, at: [x, h, z], glow: 0.7, scale: [1, 0.7, 1] }, 6);
      }
    });
    push(0x9fc8ff, (m) => {
      m.rock(0.14, { color: 0x232a4c, top: 0x7c90bc, at: [0, 0.05, 0] }, 2);
      m.rock(0.09, { color: 0x232a4c, top: 0x7c90bc, at: [0.2, 0.03, 0.1] }, 5);
    });
  } else if (stage === "ember") {
    push(0xff7a4a, (m) => tuft(m, 7, 0.42, 0x1c0a14, 0x8a3030, 0.24));
    push(0xffb06a, (m) => {
      m.gem(0.12, { color: 0xff5a10, top: 0xffc04a, at: [0, 0.1, 0], scale: [0.7, 1.4, 0.7], glow: 1.5 });
      m.gem(0.08, { color: 0xff5a10, top: 0xffc04a, at: [0.16, 0.06, 0.06], rot: [0, 0, -0.5], scale: [0.7, 1.4, 0.7], glow: 1.5 });
    });
    push(0xc08a8a, (m) => {
      m.rock(0.17, { color: 0x1c1018, top: 0x5e3e48, at: [0, 0.05, 0] }, 2);
      m.rock(0.1, { color: 0x1c1018, top: 0x5e3e48, at: [-0.22, 0.03, 0.12] }, 5);
    });
  } else {
    push(0xffe9c0, (m) => {
      m.box(0.4, 0.015, 0.52, { color: 0xe8d0a4, top: 0xfff0d0, at: [0, 0.025, 0], rot: [0.04, 0.3, 0.03] });
      for (let i = 0; i < 4; i++) m.box(0.26, 0.012, 0.025, { color: 0x5a3a7a, at: [Math.sin(0.3) * (i * 0.1 - 0.15), 0.04, i * 0.1 - 0.15], rot: [0.04, 0.3, 0.03] });
    });
    push(0xffd08a, (m) => {
      m.tube(0.06, 0.07, 0.22, { color: 0xb09ac0, top: 0xfff2dc, at: [0, 0.11, 0] }, 8);
      m.ball(0.045, { color: 0xffc04a, at: [0, 0.29, 0], scale: [0.8, 1.8, 0.8], glow: 2.4 }, 6);
    });
    push(0xb0a0ff, (m) => {
      m.box(0.44, 0.12, 0.34, { color: 0x3a1a5a, top: 0x8a4ac0, at: [0, 0.06, 0], rot: [0, 0.6, 0] });
      m.box(0.42, 0.075, 0.345, { color: 0xf2dcb0, at: [0.02, 0.06, 0.01], rot: [0, 0.6, 0] });
    });
  }
  return out;
}
