/** Portraits des mages et des monstres pour les menus : rendus une fois, hors écran, puis gardés en mémoire. */
import * as THREE from "three";
import { ENEMIES, type EnemyId } from "../data/enemies";
import { MAGES } from "../data/mages";
import type { MageId } from "../core/types";
import { EntityBatch } from "./entities";
import * as Models from "./models";
import { shared } from "./shaders";

const SIZE = 224;

export class Portraits {
  private readonly cache = new Map<string, HTMLCanvasElement>();

  constructor(private readonly renderer: THREE.WebGLRenderer) {}

  get(id: MageId | EnemyId, dark = false): HTMLCanvasElement {
    const key = `${id}${dark ? "-dark" : ""}`;
    let src = this.cache.get(key);
    if (!src) {
      src = this.render(id, dark);
      this.cache.set(key, src);
    }
    // Un même canevas ne peut figurer qu'à un endroit du document : on en donne une copie.
    const c = document.createElement("canvas");
    c.width = c.height = SIZE;
    c.getContext("2d")!.drawImage(src, 0, 0);
    return c;
  }

  private render(id: MageId | EnemyId, dark: boolean): HTMLCanvasElement {
    const mage = id in MAGES;
    const boss = !mage && ENEMIES[id as EnemyId].behaviour === "boss";
    const model = mage ? { geo: Models.mageModel(id as MageId), anim: Models.MAGE_ANIM, rim: 0xbfd0ff } : Models.enemyModel(id as EnemyId);
    const batch = new EntityBatch(model.geo, 1, model.anim, model.rim);
    batch.begin();
    batch.push(0, 0, 0, 0.45, 1, 0.3);
    batch.end();
    const scene = new THREE.Scene();
    scene.add(batch.mesh);
    // Cadrage serré sur les sommets réels du modèle.
    const pos = model.geo.getAttribute("position") as THREE.BufferAttribute;
    const box = new THREE.Box3().setFromBufferAttribute(pos);
    const c = box.getCenter(new THREE.Vector3());
    const r = Math.max(box.max.y - box.min.y, (box.max.x - box.min.x) * 0.95) * (boss ? 0.56 : 0.6);
    const cam = new THREE.OrthographicCamera(-r, r, r, -r, 0.1, 60);
    cam.position.set(0, c.y + 7, 18);
    cam.lookAt(0, c.y, 0);
    const keep = {
      focus: shared.uFocus.value.clone(), fog: shared.uFogRange.value.clone(), moon: shared.uMoon.value.clone(), sky: shared.uSky.value.clone(), bounce: shared.uBounce.value.clone(),
      lights: shared.uLightCol.value.map((v) => v.clone()),
    };
    shared.uFocus.value.set(0, 0, 0);
    shared.uFogRange.value.set(500, 900);
    shared.uMoon.value.set(0xffffff).multiplyScalar(1.25);
    shared.uSky.value.set(0x8f94c8);
    shared.uBounce.value.set(0x5a4a70);
    for (const l of shared.uLightCol.value) l.set(0, 0, 0);
    const rt = new THREE.WebGLRenderTarget(SIZE, SIZE, { samples: 4 });
    const old = this.renderer.getClearColor(new THREE.Color());
    const alpha = this.renderer.getClearAlpha();
    this.renderer.setClearColor(0, 0);
    this.renderer.setRenderTarget(rt);
    this.renderer.clear();
    this.renderer.render(scene, cam);
    const px = new Uint8Array(SIZE * SIZE * 4);
    this.renderer.readRenderTargetPixels(rt, 0, 0, SIZE, SIZE, px);
    this.renderer.setRenderTarget(null);
    this.renderer.setClearColor(old, alpha);
    shared.uFocus.value.copy(keep.focus);
    shared.uFogRange.value.copy(keep.fog);
    shared.uMoon.value.copy(keep.moon);
    shared.uSky.value.copy(keep.sky);
    shared.uBounce.value.copy(keep.bounce);
    shared.uLightCol.value.forEach((v, i) => v.copy(keep.lights[i]!));
    rt.dispose();
    batch.dispose();

    const out = document.createElement("canvas");
    out.width = out.height = SIZE;
    const g = out.getContext("2d")!;
    const img = g.createImageData(SIZE, SIZE);
    for (let y = 0; y < SIZE; y++)
      for (let x = 0; x < SIZE; x++) {
        const i = ((SIZE - 1 - y) * SIZE + x) * 4;
        const o = (y * SIZE + x) * 4;
        const a = px[i + 3]!;
        for (let k = 0; k < 3; k++) {
          // Couleurs prémultipliées par l'anticrénelage, en lumière linéaire.
          const v = a ? Math.min(1, px[i + k]! / a) : 0;
          img.data[o + k] = dark ? [30, 22, 58][k]! : 255 * v ** (1 / 2.2);
        }
        img.data[o + 3] = a;
      }
    g.putImageData(img, 0, 0);
    return out;
  }
}
