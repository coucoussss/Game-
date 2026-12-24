const I: Record<string, string> = {
  credit: '<circle cx="12" cy="12" r="9"/><path d="M15 9.2a4 4 0 1 0 0 5.6"/>',
  video: '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="m10 9 5 3-5 3z" fill="currentColor"/>',
  gear: '<path d="M4 7h10M18 7h2M4 17h2M10 17h10"/><circle cx="16" cy="7" r="2"/><circle cx="8" cy="17" r="2"/>',
  gun: '<path d="M2 9h17l1-2h1v5h-6l-1 2h-3l-1 5H6l1.5-6H3z"/>',
  target: '<circle cx="12" cy="12" r="7"/><path d="M12 2v5M12 17v5M2 12h5M17 12h5"/>',
  list: '<path d="M9 6h11M9 12h11M9 18h11M4 6l1 1 2-2M4 12l1 1 2-2M4 18l1 1 2-2"/>',
  loop: '<path d="M12 12c-2-3-3.500-4-5.500-4a4 4 0 0 0 0 8c2 0 3.500-1 5.500-4s3.500-4 5.500-4a4 4 0 0 1 0 8c-2 0-3.500-1-5.500-4z"/>',
  back: '<path d="m14 6-6 6 6 6"/>', next: '<path d="m10 6 6 6-6 6"/>', lock: '<rect x="5" y="11" width="14" height="9" rx="1"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/>',
  health: '<path d="M9 3h6v6h6v6h-6v6H9v-6H3V9h6z"/>', 
  grenade: '<circle cx="11" cy="14" r="7"/><path d="M11 7V4h5l3 5"/>', crate: '<path d="M3 8l9-4 9 4v9l-9 4-9-4z"/><path d="M3 8l9 4 9-4M12 12v9"/>',
  damage: '<path d="M12 2 9 9h6zM9 11h6v10H9z"/>', rate: '<path d="M3 12h7M5 7h9M5 17h9"/><path d="m14 6 6 6-6 6"/>', mag: '<path d="M8 3h8l2 17-9 1z"/><path d="M9.500 9H16"/>', reload: '<path d="M20 12a8 8 0 1 1-2.500-5.800M20 3v5h-5"/>',
  head: '<circle cx="12" cy="9" r="5"/><path d="M12 1v5M12 12v4M4 9h5M15 9h5M5 22c1-4 13-4 14 0"/>', regen: '<path d="M2 12h5l2-6 4 13 3-9 1 2h5"/>', speed: '<path d="M6 4h6v9l8 3v4H6z"/><path d="M1 9h3M1 14h3"/>',
  pierce: '<path d="M2 12h20M17 7l5 5-5 5"/><path d="M8 5v14M13 5v14"/>', blast: '<path d="m12 2 2 6 6-3-3 6 6 2-6 2 2 6-6-3-3 5-1-6-6 1 4-5-5-4 6 0z"/>', vamp: '<rect x="4" y="7" width="15" height="10" rx="1"/><path d="M21 10v4M8 12h6M11 9v6"/>', scrap: '<path d="M12 2l8 5v10l-8 5-8-5V7z"/><circle cx="12" cy="12" r="3"/>', crit: '<path d="M12 3v18M3 12h18M6 6l12 12M18 6 6 18"/>', shock: '<path d="M13 2 5 14h6l-1 8 9-13h-7z"/>', armor: '<path d="M12 2l8 3v7c0 5-4 8-8 10-4-2-8-5-8-10V5z"/>',
  star: '<path d="m12 2.500 2.900 6.300 6.900.7-5.200 4.600 1.500 6.800L12 17.400l-6.100 3.500 1.500-6.800L2.200 9.500l6.900-.7z"/>', hostage: '<circle cx="12" cy="6" r="3.500"/><path d="M5 21v-5c0-3 3-4 7-4s7 1 7 4v5"/>', hand: '<path d="M7 12V5h3v6M10 11V3h3v8M13 11V5h3v8M16 13v-3h3v6l-3 5H9l-5-7 3-1z"/>', bomb: '<rect x="4" y="8" width="16" height="12"/><path d="M8 8V4h8v4M9 14h6M12 11v6"/>', data: '<rect x="3" y="4" width="18" height="12"/><path d="M8 20h8M12 16v4M8 10h5"/>', power: '<path d="M13 2 5 14h6l-1 8 9-13h-7z"/>', antenna: '<path d="M12 10v12M8 22h8M7 14a7 7 0 0 1 0-9M17 14a7 7 0 0 0 0-9"/><circle cx="12" cy="9" r="2"/>', flag: '<path d="M5 22V3M5 4h13l-3 4 3 4H5"/>', skull: '<path d="M5 13a7 8 0 1 1 14 0l-2 3v4H7v-4z"/><path d="M9 11h1M14 11h1M11 20v-3M13 20v-3"/>', melee: '<path d="M4 20 15 9M13 4l7 7-3 3-7-7zM4 16l4 4"/>', clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
  pause: '<path d="M8 5v14M16 5v14"/>', aim: '<circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="1.500"/>', jump: '<path d="m6 14 6-6 6 6M6 20l6-6 6 6"/>', slide: '<path d="M3 19h18M5 14l6-2 4 3 5-1M9 6l2 6"/>', swap: '<path d="M4 8h14l-3-3M20 16H6l3 3"/>', check: '<path d="m4 12 5 5L20 6"/>',
};
export const icon = (n: string): string => `<svg class="i" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="square" aria-hidden="true">${I[n] ?? I.target}</svg>`;
