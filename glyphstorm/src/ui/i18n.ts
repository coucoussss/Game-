/** Textes du jeu, en anglais (langue de référence) et en français. */
const en = {
  play: "PLAY", continue: "Continue", tapStart: "Click to play", loading: "Loading…",
  grimoire: "Grimoire", daily: "Daily Storm", mage: "Mage", settings: "Settings", quests: "Daily quests", feats: "Feats", bestiary: "Bestiary", spells: "Spells", pages: "Pages",
  tagline: "Draw your spells. Survive the storm.",
  best: "Best", notYet: "Not played yet", wins: "Wins", locked: "Locked", tier: "Tier", normal: "Normal", unlockStage: "Defeat {0} to unlock",
  ink: "Ink", kills: "Kills", level: "Level", time: "Time", close: "Close", back: "Back", max: "MAX", buy: "Buy", select: "Select", selected: "Selected",
  pause: "Paused", resume: "Resume", restart: "Restart", quit: "Quit to menu", quitHint: "You keep the ink you earned.",
  music: "Music", sfx: "Effects", shake: "Screen shake", numbers: "Damage numbers", quality: "Graphics", language: "Language", auto: "Auto", low: "Low", medium: "Medium", high: "High", on: "On", off: "Off",
  replayTutorial: "Replay tutorial", reset: "Erase progress", resetSure: "Erase everything? Click again", english: "English", french: "Français",
  levelUp: "Level up!", chestTitle: "Lost page!", choose: "Choose one", reroll: "Reroll ({0})", new: "NEW GLYPH", fusion: "FUSION", lvl: "Lv {0}", passive: "Talent",
  victory: "Victory!", defeat: "The ink took you", newRecord: "New record!", keepGoing: "Endless mode", keepGoingHint: "Bank the win and keep fighting", finish: "Finish", again: "Play again", menu: "Menu", earned: "Ink earned", spend: "You can afford a new page in the Grimoire!",
  perfect: "PERFECT!", great: "Great!", good: "Good", sloppy: "Sloppy…", unknown: "?", recharging: "Recharging", sealBroken: "SEAL BROKEN!", flow: "FLOW",
  bossIncoming: "BOSS", staggered: "GUARD BROKEN — ATTACK!", breakSeal: "Draw the glyphs to break the seal!", swarm: "SWARM!", elite: "A sealed elite appears", endless: "ENDLESS",
  tMove: "Move", tMoveTouch: "Drag here to move", tLine: "Hold the mouse button and draw a LINE through the monsters", tLineTouch: "Draw a LINE with your other thumb",
  tCircle: "Draw a CIRCLE for a shield", tZigzag: "Draw a ZIGZAG for lightning", tTriangle: "Draw a TRIANGLE to set the ground on fire", tDone: "The straighter your strokes, the stronger the spell!",
  tSeal: "A sealed elite! Draw the glyph above its head", tDash: "Press SPACE to dash through danger", tDashTouch: "Quick tap with your drawing thumb to dash", tSkip: "Skip tutorial",
  dailyDesc: "Same storm for everyone, today only. All glyphs available.", dailyFirst: "First run today: +{0} ink", dailyDone: "Reward claimed. Come back tomorrow!", streak: "Day streak: {0}", dailyBest: "Today's best: {0}", startDaily: "Enter the storm",
  questKills: "Defeat {0} monsters", questCasts: "Cast {0} spells", questPerfects: "Draw {0} perfect glyphs", questSeals: "Break {0} seals", questElites: "Defeat {0} elites", questMinutes: "Survive {0} minutes in total", questGlyph: "Cast {1} {0} times", claim: "Claim",
  unlockGlyph: "New glyph unlocked: {0}", unlockStageMsg: "New world: {0}", unlockTier: "Tier {0} unlocked", unlockFeat: "Feat: {0}", unlockDaily: "Daily Storm · streak {0}",
  controls: "Controls", cMove: "Move", cDraw: "Hold and draw", cDash: "Dash", cPause: "Pause", favourite: "Favourite glyph", health: "Health", speed: "Speed",
  damage: "Damage", recharge: "Recharge", discovered: "Defeated: {0}", unknownFoe: "???", requires: "Needs {0} + {1} at level {2}", lances: "{0} lances", fusions: "Fusions", goalKills: "Defeat {0} monsters", goalSeals: "Break {0} seals", goalBosses: "Defeat a boss", start: "Known from the start", world: "World", skip: "Skip", today: "Today", rewards: "Rewards", progress: "{0} / {1}",
  webgl: "Glyphstorm needs WebGL 2. Please update your browser or enable hardware acceleration.", crash: "The storm hit a snag. Your progress is safe.", reload: "Reload",
};
export type TextKey = keyof typeof en;

const fr: Record<TextKey, string> = {
  play: "JOUER", continue: "Continuer", tapStart: "Clique pour jouer", loading: "Chargement…",
  grimoire: "Grimoire", daily: "Tempête du jour", mage: "Mage", settings: "Réglages", quests: "Quêtes du jour", feats: "Exploits", bestiary: "Bestiaire", spells: "Sorts", pages: "Pages",
  tagline: "Dessine tes sorts. Survis à la tempête.",
  best: "Record", notYet: "Jamais joué", wins: "Victoires", locked: "Verrouillé", tier: "Palier", normal: "Normal", unlockStage: "Bats {0} pour l'ouvrir",
  ink: "Encre", kills: "Monstres", level: "Niveau", time: "Temps", close: "Fermer", back: "Retour", max: "MAX", buy: "Acheter", select: "Choisir", selected: "Choisi",
  pause: "Pause", resume: "Reprendre", restart: "Recommencer", quit: "Retour au menu", quitHint: "Tu gardes l'encre gagnée.",
  music: "Musique", sfx: "Effets", shake: "Secousses", numbers: "Chiffres de dégâts", quality: "Graphismes", language: "Langue", auto: "Auto", low: "Bas", medium: "Moyen", high: "Élevé", on: "Oui", off: "Non",
  replayTutorial: "Revoir le tutoriel", reset: "Effacer la progression", resetSure: "Tout effacer ? Clique encore", english: "English", french: "Français",
  levelUp: "Niveau supérieur !", chestTitle: "Page perdue !", choose: "Choisis une carte", reroll: "Relancer ({0})", new: "NOUVEAU GLYPHE", fusion: "FUSION", lvl: "Niv. {0}", passive: "Talent",
  victory: "Victoire !", defeat: "L'encre t'a englouti", newRecord: "Nouveau record !", keepGoing: "Mode infini", keepGoingHint: "La victoire est acquise, continue le combat", finish: "Terminer", again: "Rejouer", menu: "Menu", earned: "Encre gagnée", spend: "Tu peux t'offrir une page du Grimoire !",
  perfect: "PARFAIT !", great: "Superbe !", good: "Bien", sloppy: "Brouillon…", unknown: "?", recharging: "En recharge", sealBroken: "SCEAU BRISÉ !", flow: "FLUX",
  bossIncoming: "BOSS", staggered: "GARDE BRISÉE — ATTAQUE !", breakSeal: "Dessine les glyphes pour briser le sceau !", swarm: "NUÉE !", elite: "Une élite scellée approche", endless: "INFINI",
  tMove: "Déplace-toi", tMoveTouch: "Glisse ici pour bouger", tLine: "Maintiens le clic et trace un TRAIT à travers les monstres", tLineTouch: "Trace un TRAIT avec l'autre pouce",
  tCircle: "Trace un CERCLE : bouclier", tZigzag: "Trace un ZIGZAG : foudre", tTriangle: "Trace un TRIANGLE : le sol s'embrase", tDone: "Plus le tracé est net, plus le sort est puissant !",
  tSeal: "Une élite scellée ! Dessine le glyphe au-dessus de sa tête", tDash: "ESPACE : ruée à travers le danger", tDashTouch: "Appui bref du pouce qui dessine : ruée", tSkip: "Passer le tutoriel",
  dailyDesc: "La même tempête pour tous, aujourd'hui seulement. Tous les glyphes sont disponibles.", dailyFirst: "Première partie du jour : +{0} encre", dailyDone: "Récompense reçue. Reviens demain !", streak: "Jours d'affilée : {0}", dailyBest: "Record du jour : {0}", startDaily: "Entrer dans la tempête",
  questKills: "Bats {0} monstres", questCasts: "Lance {0} sorts", questPerfects: "Trace {0} glyphes parfaits", questSeals: "Brise {0} sceaux", questElites: "Bats {0} élites", questMinutes: "Survis {0} minutes au total", questGlyph: "Lance {1} {0} fois", claim: "Récupérer",
  unlockGlyph: "Nouveau glyphe : {0}", unlockStageMsg: "Nouveau monde : {0}", unlockTier: "Palier {0} ouvert", unlockFeat: "Exploit : {0}", unlockDaily: "Tempête du jour · {0} j. d'affilée",
  controls: "Commandes", cMove: "Bouger", cDraw: "Maintenir et tracer", cDash: "Ruée", cPause: "Pause", favourite: "Glyphe favori", health: "Vie", speed: "Vitesse",
  damage: "Dégâts", recharge: "Recharge", discovered: "Vaincus : {0}", unknownFoe: "???", requires: "Demande {0} + {1} au niveau {2}", lances: "{0} lances", fusions: "Fusions", goalKills: "Bats {0} monstres", goalSeals: "Brise {0} sceaux", goalBosses: "Bats un boss", start: "Connu dès le départ", world: "Monde", skip: "Passer", today: "Aujourd'hui", rewards: "Récompenses", progress: "{0} / {1}",
  webgl: "Glyphstorm a besoin de WebGL 2. Mets ton navigateur à jour ou active l'accélération matérielle.", crash: "La tempête a eu un accroc. Ta progression est sauvegardée.", reload: "Recharger",
};

type Named = Record<string, readonly [enName: string, enDesc: string, frName: string, frDesc: string]>;
export const NAMES: Named = {
  // Sorts
  line: ["Light Lance", "Pierces every monster in its path.", "Lance de lumière", "Transperce tous les monstres sur sa route."],
  circle: ["Aegis", "Shields you from hits and pushes monsters back.", "Égide", "Bloque les coups et repousse les monstres."],
  zigzag: ["Chain Lightning", "Jumps from monster to monster.", "Foudre en chaîne", "Bondit de monstre en monstre."],
  triangle: ["Pyre", "Burns the ground where you draw.", "Brasier", "Embrase le sol là où tu dessines."],
  vee: ["Frost Fan", "Freezes everything where the V points.", "Éventail de givre", "Gèle tout là où pointe le V."],
  spiral: ["Void Vortex", "Sucks monsters in, then implodes.", "Vortex du néant", "Aspire les monstres, puis implose."],
  heart: ["Heartsong", "Heals you and stuns nearby monsters.", "Chant du cœur", "Te soigne et étourdit les monstres proches."],
  star: ["Starfall", "Rains stars all over the screen.", "Pluie d'étoiles", "Fait pleuvoir des étoiles sur tout l'écran."],
  // Talents
  power: ["Might", "+12% damage", "Puissance", "+12 % de dégâts"],
  haste: ["Swift Hand", "−8% recharge time", "Main leste", "−8 % de recharge"],
  boots: ["Feather Boots", "+9% move speed", "Bottes de plume", "+9 % de vitesse"],
  magnet: ["Lodestone", "+40% pickup range", "Aimant", "+40 % de portée de ramassage"],
  vitality: ["Vitality", "+20 max health, heals 30", "Vitalité", "+20 vie max, soigne 30"],
  regen: ["Second Breath", "+0.4 health per second", "Second souffle", "+0,4 vie par seconde"],
  multibolt: ["Split Bolt", "+1 magic bolt", "Trait multiple", "+1 trait magique"],
  rapid: ["Rapid Bolt", "Bolts fire 16% faster", "Trait rapide", "Traits 16 % plus fréquents"],
  focus: ["Deep Focus", "Time slows more, and longer, while drawing", "Concentration", "Le temps ralentit plus et plus longtemps"],
  echo: ["Echo", "+12% chance to cast twice", "Écho", "+12 % de chances de lancer deux fois"],
  crit: ["Keen Eye", "+8% critical chance", "Œil vif", "+8 % de coups critiques"],
  armor: ["Ink Skin", "−8% damage taken", "Peau d'encre", "−8 % de dégâts subis"],
  // Fusions
  thunderlance: ["Thunder Lance", "Lances throw lightning at nearby monsters.", "Lance-tonnerre", "Les lances foudroient les monstres voisins."],
  infernoring: ["Inferno Ring", "Your Aegis sets the ground ablaze.", "Anneau infernal", "Ton Égide embrase le sol."],
  firestorm: ["Firestorm", "The Vortex burns and ends in a huge blast.", "Tempête de feu", "Le Vortex brûle et finit en déflagration."],
  absolutezero: ["Absolute Zero", "Lightning shatters frozen monsters.", "Zéro absolu", "La foudre fait éclater les monstres gelés."],
  cometspear: ["Comet Spear", "Lances freeze and burst into shards.", "Lance-comète", "Les lances gèlent et éclatent."],
  supernova: ["Supernova", "Stars hit harder over a wider area.", "Supernova", "Des étoiles plus fortes et plus larges."],
  guardianheart: ["Guardian Heart", "Heartsong shields you; Aegis heals you.", "Cœur gardien", "Le Chant protège, l'Égide soigne."],
  meteorrain: ["Meteor Rain", "Every star leaves flames behind.", "Pluie de météores", "Chaque étoile laisse des flammes."],
  heal: ["Potion", "Restore 30% health", "Potion", "Rend 30 % de la vie"],
  inkcard: ["Ink Flask", "A generous splash of ink", "Fiole d'encre", "Une belle rasade d'encre"],
  // Pages du grimoire
  "page-hp": ["Endurance", "+10 max health", "Endurance", "+10 vie max"],
  "page-power": ["Sorcery", "+5% damage", "Sorcellerie", "+5 % de dégâts"],
  "page-speed": ["Agility", "+2.5% move speed", "Agilité", "+2,5 % de vitesse"],
  "page-haste": ["Dexterity", "−2% recharge time", "Dextérité", "−2 % de recharge"],
  "page-magnet": ["Attraction", "+12% pickup range", "Attraction", "+12 % de portée de ramassage"],
  "page-greed": ["Calligraphy", "+8% ink earned", "Calligraphie", "+8 % d'encre gagnée"],
  "page-armor": ["Binding", "−2% damage taken", "Reliure", "−2 % de dégâts subis"],
  "page-regen": ["Recovery", "+0.12 health per second", "Récupération", "+0,12 vie par seconde"],
  "page-wisdom": ["Wisdom", "+4% experience", "Sagesse", "+4 % d'expérience"],
  "page-rerolls": ["Rewriting", "+1 card reroll per run", "Réécriture", "+1 relance de cartes par partie"],
  "page-revives": ["Epilogue", "Come back to life once per run", "Épilogue", "Ressuscite une fois par partie"],
  // Mondes
  meadow: ["Moonlit Meadow", "Where the ink first spilled.", "Prairie de lune", "Là où l'encre a coulé en premier."],
  ember: ["Ember Hollow", "The ground remembers the fire.", "Vallon de braise", "La terre se souvient du feu."],
  library: ["The Last Library", "Every book here is hungry.", "La Dernière Bibliothèque", "Ici, tous les livres ont faim."],
  // Mages
  quill: ["Quill", "Apprentice with a giant feather. Balanced.", "Quill", "Apprenti à la plume géante. Équilibré."],
  "mage-ember": ["Cinnabar", "Tough and slow. Loves fire.", "Cinabre", "Solide et lent. Adore le feu."],
  volt: ["Volt", "Fragile and very fast. Loves lightning.", "Volt", "Fragile et très rapide. Adore la foudre."],
  luna: ["Selene", "Calm under pressure. Loves shields.", "Séléné", "Calme sous la pression. Adore les boucliers."],
  // Monstres
  blot: ["Blot", "A drop of ink that learned to hop.", "Pâté", "Une goutte d'encre qui a appris à sauter."],
  skitter: ["Skitter", "Small, fast, never alone.", "Grouille", "Petite, rapide, jamais seule."],
  wisp: ["Wisp", "Drifts around your bolts.", "Feu follet", "Ondule entre tes traits."],
  spitter: ["Spitcap", "Keeps its distance and spits.", "Crachecap", "Garde ses distances et crache."],
  brute: ["Brute", "Slow. Heavy. Patient.", "Brute", "Lente. Lourde. Patiente."],
  bomber: ["Fuseling", "Explodes. Its friends hate that.", "Mèchelin", "Explose. Ses amis détestent ça."],
  shell: ["Inkshell", "Shrugs off magic bolts. Use spells.", "Carapace", "Ignore les traits magiques. Utilise des sorts."],
  splitter: ["Triplet", "Kill one, get three.", "Triplet", "Un de battu, trois de retrouvés."],
  mite: ["Mite", "One third of a problem.", "Mitelle", "Un tiers de problème."],
  lancer: ["Hornback", "Lowers its horn, then charges.", "Cornedos", "Baisse la corne, puis charge."],
  inkking: ["The Ink King", "Ruler of everything that drips.", "Le Roi d'Encre", "Souverain de tout ce qui goutte."],
  cinder: ["Mother Cinder", "Her wings lit the hollow.", "Mère Cendre", "Ses ailes ont embrasé le vallon."],
  tome: ["The Unread", "The last book. It reads you.", "Le Non-Lu", "Le dernier livre. C'est lui qui te lit."],
  // Variantes du défi
  swarm: ["Swarm", "50% more monsters", "Nuée", "50 % de monstres en plus"],
  glass: ["Glass Mage", "+70% damage, −40% health", "Mage de verre", "+70 % de dégâts, −40 % de vie"],
  swift: ["Haste", "Everyone moves faster", "Hâte", "Tout le monde va plus vite"],
  giants: ["Giants", "Bigger, tougher, slower monsters", "Géants", "Monstres plus gros, plus forts, plus lents"],
  drought: ["Dry Ink", "Spells recharge 35% slower", "Encre sèche", "Recharge 35 % plus lente"],
  sealed: ["Sealed", "Many more sealed elites", "Scellés", "Beaucoup plus d'élites scellées"],
  bounty: ["Bounty", "+50% ink", "Prime", "+50 % d'encre"],
  // Exploits
  kills1: ["Eraser", "Defeat 500 monsters", "Gomme", "Bats 500 monstres"],
  kills2: ["Blotting Paper", "Defeat 5,000 monsters", "Papier buvard", "Bats 5 000 monstres"],
  kills3: ["Clean Slate", "Defeat 50,000 monsters", "Page blanche", "Bats 50 000 monstres"],
  perfects1: ["Steady Hand", "Draw 10 perfect glyphs", "Main sûre", "Trace 10 glyphes parfaits"],
  perfects2: ["Calligrapher", "Draw 150 perfect glyphs", "Calligraphe", "Trace 150 glyphes parfaits"],
  perfects3: ["Living Compass", "Draw 1,000 perfect glyphs", "Compas vivant", "Trace 1 000 glyphes parfaits"],
  seals1: ["Locksmith", "Break 5 seals", "Serrurier", "Brise 5 sceaux"],
  seals2: ["Master Key", "Break 60 seals", "Passe-partout", "Brise 60 sceaux"],
  bosses1: ["Giant Slayer", "Defeat a boss", "Tueur de géants", "Bats un boss"],
  bosses2: ["Legend", "Defeat 10 bosses", "Légende", "Bats 10 boss"],
  time1: ["Still Standing", "Survive 3 minutes", "Encore debout", "Survis 3 minutes"],
  time2: ["Face to Face", "Reach a boss", "Face à face", "Atteins un boss"],
  time3: ["Unstoppable", "Survive 12 minutes", "Inarrêtable", "Survis 12 minutes"],
  flow1: ["In the Zone", "Reach maximum Flow", "En transe", "Atteins le Flux maximal"],
  fusion1: ["Alchemist", "Create a fusion", "Alchimiste", "Crée une fusion"],
  fusion2: ["Grand Alchemist", "Create 15 fusions", "Grand alchimiste", "Crée 15 fusions"],
  daily1: ["Storm Chaser", "Play a Daily Storm", "Chasseur d'orages", "Joue une Tempête du jour"],
  daily2: ["Regular", "Play 7 Daily Storms", "Habitué", "Joue 7 Tempêtes du jour"],
  level1: ["Well Read", "Reach level 20", "Érudit", "Atteins le niveau 20"],
  tier1: ["Nightmare Reader", "Win at tier 3", "Lecteur de cauchemars", "Gagne au palier 3"],
};

let lang: "en" | "fr" = "en";
export function setLang(choice: "auto" | "en" | "fr", locale: string): void {
  lang = choice === "auto" ? (locale.toLowerCase().startsWith("fr") ? "fr" : "en") : choice;
  if (typeof document !== "undefined") document.documentElement.lang = lang;
}
export const currentLang = (): "en" | "fr" => lang;

const fill = (s: string, args: readonly (string | number)[]): string => s.replace(/\{(\d)\}/g, (_, i) => String(args[Number(i)] ?? ""));
export const t = (k: TextKey, ...args: (string | number)[]): string => fill((lang === "fr" ? fr : en)[k], args);
export const nameOf = (id: string): string => NAMES[id]?.[lang === "fr" ? 2 : 0] ?? id;
export const descOf = (id: string): string => NAMES[id]?.[lang === "fr" ? 3 : 1] ?? "";
export const mageKey = (id: string): string => (id === "ember" ? "mage-ember" : id);
export const formatNumber = (n: number): string => Math.round(n).toLocaleString(lang === "fr" ? "fr-FR" : "en-US");
export const formatTime = (s: number): string => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, "0")}`;
export const TABLES = { en, fr };
