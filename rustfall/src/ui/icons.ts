/** Icônes : de vrais objets rendus en 3D (tools/blender/icons.py), rangés dans une seule planche ; les simples signes d'interface restent des tracés. */
export const SHEET = "fire aim jump crouch reload grenade melee hand damage rate mag head health regen speed pierce blast vamp scrap crit shock armor vest plate pouch scanner credit crate star lock video bomb data power antenna flag hostage robot";
const COLS = 8;
const NAMES = SHEET.split(" "); const ROWS = Math.ceil(NAMES.length / COLS);
const LINES: Record<string, string> = {
  gear: '<path d="M4 7h10M18 7h2M4 17h2M10 17h10"/><circle cx="16" cy="7" r="2"/><circle cx="8" cy="17" r="2"/>',
  list: '<path d="M9 6h11M9 12h11M9 18h11M4 6l1 1 2-2M4 12l1 1 2-2M4 18l1 1 2-2"/>',
  back: '<path d="m14 6-6 6 6 6"/>',
  next: '<path d="m10 6 6 6-6 6"/>',
  check: '<path d="m4 12 5 5L20 6"/>',
  pause: '<path d="M8 5v14M16 5v14"/>',
  again: '<path d="M20 12a8 8 0 1 1-2.6-5.900"/><path d="M20 3v5h-5"/>',
};
export const hasIcon = (n: string): boolean => NAMES.includes(n) || n in LINES;
/** Un élément neutre plutôt qu'une image : rien ne clignote quand l'affichage de jeu se réécrit. */
export const icon = (n: string): string => {
  const k = NAMES.indexOf(n);
  if (k >= 0) return `<x-i class="i pic" style="background-position:${((k % COLS) / (COLS - 1)) * 100}% ${(Math.floor(k / COLS) / (ROWS - 1)) * 100}%"></x-i>`;
  return `<svg class="i" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="square">${LINES[n] ?? ""}</svg>`;
};
/** Photo de l'arme, prise dans le jeu. */
export const gunPic = (id: string): string => `<img class="gunpic" src="ui/w_${id}.webp" alt="" draggable="false">`;
