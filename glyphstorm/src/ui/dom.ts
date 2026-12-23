/** Petits outils DOM et icônes vectorielles. */
import { IDEAL, type GlyphId } from "../core/glyphs";
import type { FusionId, PassiveId } from "../data/upgrades";
import { FUSIONS } from "../data/upgrades";
import type { PageId } from "../data/meta";
import { SPELLS } from "../data/spells";

type Child = Node | string | null | false | undefined;
export function h<K extends keyof HTMLElementTagNameMap>(tag: K, cls = "", ...kids: Child[]): HTMLElementTagNameMap[K] {
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  for (const k of kids) if (k) e.append(k);
  return e;
}
export function svg(markup: string, cls = "icon"): HTMLElement {
  const s = document.createElement("span");
  s.className = cls;
  s.setAttribute("aria-hidden", "true");
  s.innerHTML = markup;
  return s;
}
export const hex = (c: number): string => `#${c.toString(16).padStart(6, "0")}`;

const P = (d: string): string => `<svg viewBox="0 0 24 24" fill="currentColor"><path d="${d}"/></svg>`;
export const ICONS = {
  ink: P("M12 1.8c3.6 5 6.6 8.3 6.6 12.3A6.6 6.6 0 0 1 12 20.9a6.6 6.6 0 0 1-6.6-6.8c0-4 3-7.3 6.6-12.3Zm-3.3 12.6c.1 2 1.3 3.2 3 3.5.9.1.9-1.1.1-1.4-1-.4-1.5-1.100-1.700-2.200-.2-1-1.500-.9-1.400.1Z"),
  skull: P("M12 2c5 0 8.500 3.400 8.500 8.200 0 2.700-1.200 4.700-3 6V19c0 1-.7 1.700-1.700 1.700h-.7v-2h-1.700v2h-2.800v-2H8.900v2h-.7c-1 0-1.700-.7-1.700-1.700v-2.800c-1.800-1.300-3-3.300-3-6C3.500 5.400 7 2 12 2ZM8.500 9.200a2.200 2.200 0 1 0 0 4.400 2.200 2.200 0 0 0 0-4.400Zm7 0a2.200 2.200 0 1 0 0 4.400 2.200 2.200 0 0 0 0-4.400ZM12 13.500l-1.200 2.300h2.400L12 13.500Z"),
  pause: P("M6 4.500h4v15H6zM14 4.500h4v15h-4z"),
  gear: P("m10.300 2-.5 2.500-1.500.7-2.200-1.300-2.400 2.400 1.300 2.200-.6 1.500L2 10.500v3.300l2.400.5.6 1.500-1.300 2.200 2.400 2.400 2.200-1.300 1.500.6.5 2.400h3.400l.5-2.400 1.500-.6 2.200 1.300 2.400-2.400-1.300-2.200.6-1.500 2.400-.5v-3.300l-2.400-.5-.6-1.500 1.300-2.200-2.400-2.400-2.200 1.300-1.500-.7L13.700 2h-3.400ZM12 8.500a3.500 3.500 0 1 1 0 7 3.500 3.500 0 0 1 0-7Z"),
  book: P("M3 4.500C6 3.300 9 3.500 11.300 5v15C9 18.600 6 18.400 3 19.500v-15Zm18 0C18 3.300 15 3.500 12.700 5v15c2.300-1.400 5.300-1.600 8.300-.5v-15Z"),
  storm: P("M7 14.500a4.500 4.500 0 0 1-.4-9A6 6 0 0 1 18 6.700a4 4 0 0 1-.5 7.800h-1.800l1.600-3.500h-5L10 16h3l-1.300 6 6-8.300"),
  hat: P("M13.500 2c-3.500 1.600-5.400 6-6.700 12.400C4 15 2 16.200 2 17.600 2 19.900 6.500 21 12 21s10-1.100 10-3.400c0-1.400-2-2.600-4.800-3.200-.6-2.700-1.300-5-2.400-6.700l3-1.700C16.700 3.600 15.200 2.500 13.500 2Z"),
  heart: P("M12 21C5.500 16.300 2 12.600 2 8.500A5.300 5.300 0 0 1 7.300 3c2 0 3.700 1 4.700 2.600C13 4 14.700 3 16.700 3A5.300 5.300 0 0 1 22 8.500c0 4.100-3.500 7.800-10 12.500Z"),
  boots: P("M7 3h7v8.500l5 2.600c1.700.9 2 2 2 3.900H7V3ZM5.500 5 1.500 4c.4 2 1.700 3 4 3V5Zm0 3.500-4-.5c.6 1.900 1.900 2.700 4 2.500v-2ZM7 19h14v2H7z"),
  magnet: P("M3 4h5.500v8a3.500 3.500 0 0 0 7 0V4H21v8a9 9 0 0 1-18 0V4Zm0 3h5.500V4H3v3Zm12.500 0H21V4h-5.500v3Z"),
  clock: P("M12 2a10 10 0 1 1 0 20 10 10 0 0 1 0-20Zm-1.200 4.500V13l4.700 2.800 1.200-2-3.500-2.100V6.500h-2.400Z"),
  shield: P("M12 2 3.500 5v6.500c0 5 3.500 8.700 8.500 10.500 5-1.800 8.500-5.500 8.500-10.500V5L12 2Z"),
  leaf: P("M20.500 3C10 3 4 7 4 13.500c0 1.600.4 3 1.200 4.200L3 21l1.500 1 2.300-3.200c1.200.7 2.600 1.200 4.200 1.200C17.500 20 21 14 20.500 3Zm-12 13C10 12 13 9 17 7c-3 3-5.500 6-7 9.500L8.500 16Z"),
  star: P("m12 2 3 6.600 7.200.8-5.400 4.800 1.500 7.100L12 17.700l-6.300 3.600 1.500-7.100L1.800 9.400 9 8.600 12 2Z"),
  fist: P("M13 1.500 4.500 13H11l-1.500 9.500L19.500 10H13V1.500Z"),
  bolts: P("M3 12 9 4v4h12v2.500H9v3L3 12Zm6 6 0-3h12v2.500H9V21l-3-3.500L9 14z"),
  fan: P("M12 21 3 6l3.500-1L12 21Zm0 0L9.500 3.500h5L12 21Zm0 0L21 6l-3.500-1L12 21Z"),
  eye: P("M12 5c5 0 8.700 3.500 10.500 7-1.800 3.500-5.500 7-10.500 7S3.300 15.500 1.500 12C3.300 8.500 7 5 12 5Zm0 3a4 4 0 1 0 0 8 4 4 0 0 0 0-8Zm0 2.200a1.800 1.800 0 1 1 0 3.600 1.800 1.800 0 0 1 0-3.600Z"),
  echo: P("M4 9.500h3.500L12 5v14l-4.500-4.500H4v-5Zm10.500-1.700 1.700-1.700a8.300 8.300 0 0 1 0 11.800l-1.700-1.700a5.900 5.900 0 0 0 0-8.400Zm3.400-3.300 1.700-1.700a13 13 0 0 1 0 18.400l-1.700-1.700a10.600 10.600 0 0 0 0-15Z"),
  dice: P("M12 1.500 21 6.500v11l-9 5-9-5v-11l9-5Zm0 4.200a1.600 1.600 0 1 0 0 3.200 1.600 1.600 0 0 0 0-3.200ZM7 12a1.500 1.500 0 1 0 0 3 1.500 1.500 0 0 0 0-3Zm9.500-.5a1.500 1.500 0 1 0 0 3 1.500 1.500 0 0 0 0-3Zm-2 4a1.500 1.500 0 1 0 0 3 1.500 1.500 0 0 0 0-3Z"),
  lock: P("M7 10V7a5 5 0 0 1 10 0v3h1.500c.8 0 1.500.7 1.500 1.500v8c0 .8-.7 1.500-1.500 1.500h-13c-.8 0-1.500-.7-1.500-1.500v-8c0-.8.7-1.500 1.500-1.500H7Zm2.500 0h5V7a2.500 2.500 0 0 0-5 0v3Z"),
  left: P("M15.500 3.500 18 6l-6 6 6 6-2.500 2.500L7 12z"),
  right: P("M8.500 3.500 6 6l6 6-6 6 2.500 2.500L17 12z"),
  close: P("M5.500 3 12 9.500 18.500 3 21 5.500 14.500 12l6.500 6.500-2.500 2.500-6.500-6.500L5.500 21 3 18.500 9.500 12 3 5.500z"),
  check: P("m9.500 19.500-7-7L5 10l4.500 4.500L19 4.500 21.500 7z"),
  crown: P("M3 7.500 7.500 11 12 4l4.500 7L21 7.500 19.500 18h-15L3 7.500ZM4.700 19.500h14.600V22H4.700z"),
  dash: P("M13 4.500 21.500 12 13 19.500v-4.600H8.500V9.100H13V4.500ZM2 9.500h4.500v2H2v-2Zm1.500 3.500h3v2h-3v-2Z"),
  hand: P("M9.500 2.500c1 0 1.700.8 1.700 1.700v6l1.100-.2c.9-.1 1.700.3 2 1 .9-.4 2-.1 2.400.8 1.300-.3 2.600.5 2.800 1.900.5 3.900-.8 7.800-3.900 8.800-3.200 1-6.300-.2-8-2.800L4 14.300c-.6-.9-.3-1.900.5-2.400.8-.5 1.800-.3 2.500.5l.8 1V4.200c0-1 .8-1.700 1.700-1.700Z"),
};
export type IconId = keyof typeof ICONS;

export const PASSIVE_ICONS: Record<PassiveId, IconId> = {
  power: "fist", haste: "clock", boots: "boots", magnet: "magnet", vitality: "heart", regen: "leaf", multibolt: "fan", rapid: "bolts", focus: "eye", echo: "echo", crit: "star", armor: "shield",
};
export const PAGE_ICONS: Record<PageId, IconId> = {
  hp: "heart", power: "fist", speed: "boots", haste: "clock", magnet: "magnet", greed: "ink", armor: "shield", regen: "leaf", wisdom: "book", rerolls: "dice", revives: "crown",
};

export function glyphPath(g: GlyphId, size = 40, pad = 7): string {
  const k = size / 2 - pad;
  return IDEAL[g].map((p, i) => `${i ? "L" : "M"}${(size / 2 + p.x * k).toFixed(1)} ${(size / 2 + p.y * k).toFixed(1)}`).join("");
}
/** Glyphe dessiné à la plume : un trait large et un reflet plus fin. */
export function glyphSvg(g: GlyphId, color: string, shine = "#fff", width = 5): string {
  const d = glyphPath(g);
  const a = `fill="none" stroke-linecap="round" stroke-linejoin="round" d="${d}"`;
  return `<svg viewBox="0 0 40 40"><path ${a} stroke="${color}" stroke-width="${width}"/><path ${a} stroke="${shine}" stroke-width="${width * 0.3}" opacity=".75"/></svg>`;
}
export const glyphIcon = (g: GlyphId, ink = false): HTMLElement => svg(glyphSvg(g, ink ? "#2a1c4a" : hex(SPELLS[g].color), ink ? hex(SPELLS[g].color) : "#fff"), "glyph");
export function fusionIcon(f: FusionId): HTMLElement {
  const [a, b] = FUSIONS[f];
  return h("span", "fuse", svg(glyphSvg(a, hex(SPELLS[a].color)), "glyph"), svg(glyphSvg(b, hex(SPELLS[b].color)), "glyph"));
}
export const icon = (id: IconId): HTMLElement => svg(ICONS[id]);

export function button(cls: string, label: Child | Child[], onClick: () => void): HTMLButtonElement {
  const b = h("button", `btn ${cls}`, ...(Array.isArray(label) ? label : [label]));
  b.type = "button";
  b.addEventListener("click", () => {
    b.blur();
    onClick();
  });
  return b;
}
export function text(cls: string, s: string): HTMLElement {
  return h("span", cls, s);
}
