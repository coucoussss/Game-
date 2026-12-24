/**
 * Pont vers le SDK CrazyGames v3. Tout est facultatif : hors de CrazyGames (ou si le script est bloqué),
 * le jeu tourne à l'identique avec localStorage, et les boutons vidéo disparaissent.
 */
interface SdkGame { gameplayStart(): void; gameplayStop(): void; loadingStart(): void; loadingStop(): void; happytime(): void; readonly settings?: { muteAudio?: boolean }; addSettingsChangeListener?(f: (s: { muteAudio?: boolean }) => void): void }
interface AdCallbacks { adStarted(): void; adFinished(): void; adError(e: unknown): void }
interface Sdk {
  init(): Promise<void>;
  readonly environment: "crazygames" | "local" | "disabled" | "uninitialized";
  readonly game: SdkGame;
  readonly ad: { requestAd(type: "midgame" | "rewarded", cb: AdCallbacks): void; hasAdblock?(): Promise<boolean> };
  readonly user: { readonly systemInfo?: { locale?: string; device?: { type?: string } } };
  readonly data: { getItem(k: string): string | null; setItem(k: string, v: string): void };
}
declare global { interface Window { CrazyGames?: { SDK: Sdk } } }
const withTimeout = <T>(p: Promise<T>, ms: number): Promise<T | null> => Promise.race([p, new Promise<null>((r) => setTimeout(() => r(null), ms))]);

export class Platform {
  private sdk: Sdk | null = null;
  private playing = false;
  private busy = false;
  /** Faux quand la plateforme ne sert pas de publicité (Basic Launch, bloqueur, hors CrazyGames). */
  private ads = false;
  private quietUntil = 0;
  private lastAd = Date.now();
  muted = false;
  locale = navigator.language || "en";
  device: string | null = null;
  onMute: (muted: boolean) => void = () => undefined;

  async init(): Promise<void> {
    const sdk = window.CrazyGames?.SDK;
    if (!sdk) return;
    try {
      const done = await withTimeout(sdk.init().then(() => true), 4000);
      if (!done || (sdk.environment !== "crazygames" && sdk.environment !== "local")) return;
      this.sdk = sdk; this.ads = true;
    } catch { return; }
    this.safe((s) => { const i = s.user.systemInfo; if (i?.locale) this.locale = i.locale; this.device = i?.device?.type ?? null; });
    this.safe((s) => { this.muted = !!s.game.settings?.muteAudio; s.game.addSettingsChangeListener?.((v) => { this.muted = !!v.muteAudio; this.onMute(this.muted); }); });
    try { const b = await withTimeout(sdk.ad.hasAdblock?.() ?? Promise.resolve(false), 1500); if (b) this.ads = false; } catch { /* information facultative */ }
  }
  private safe(f: (s: Sdk) => void): void { if (!this.sdk) return; try { f(this.sdk); } catch { /* un module désactivé ne doit jamais interrompre la partie */ } }
  loadingStart(): void { this.safe((s) => s.game.loadingStart()); }
  loadingStop(): void { this.safe((s) => s.game.loadingStop()); }
  /** Le SDK refuse deux appels en moins d'une seconde : on n'envoie que le dernier état voulu, espacé. */
  gameplay(on: boolean): void {
    this.wanted = on;
    if (this.pending !== null || on === this.playing) return;
    const send = (): void => { this.pending = null; if (this.wanted === this.playing) return; this.playing = this.wanted; this.sentAt = Date.now(); this.safe((s) => (this.playing ? s.game.gameplayStart() : s.game.gameplayStop())); };
    const wait = 1100 - (Date.now() - this.sentAt);
    if (wait <= 0) send(); else this.pending = setTimeout(send, wait);
  }
  private wanted = false;
  private pending: ReturnType<typeof setTimeout> | null = null;
  private sentAt = 0;
  happy(): void { this.safe((s) => s.game.happytime()); }

  /** Peut-on proposer une vidéo récompensée maintenant ? Sinon le bouton n'apparaît pas. */
  get rewardedReady(): boolean { return this.ads && !this.busy && Date.now() > this.quietUntil; }

  private request(type: "midgame" | "rewarded", onStart: () => void): Promise<boolean> {
    return new Promise((resolve) => {
      if (!this.sdk || this.busy) return resolve(false);
      this.busy = true;
      let over = false; let started = false;
      const end = (ok: boolean): void => { if (over) return; over = true; this.busy = false; resolve(ok); };
      const fail = (e: unknown): void => {
        const code = String((e as { code?: string } | null)?.code ?? e ?? "");
        if (/disabled|adblock/i.test(code)) this.ads = false;
        else this.quietUntil = Date.now() + 60_000;
        end(false);
      };
      // Sans réponse du réseau publicitaire, on rend la main au joueur.
      setTimeout(() => !started && fail("timeout"), type === "rewarded" ? 12000 : 6000);
      try {
        this.sdk.ad.requestAd(type, { adStarted: () => { if (over) return; started = true; this.lastAd = Date.now(); onStart(); }, adFinished: () => end(true), adError: fail });
      } catch (e) { fail(e); }
    });
  }
  /** Vrai uniquement si la vidéo a été vue jusqu'au bout. */
  rewarded(onStart: () => void): Promise<boolean> { return this.request("rewarded", onStart); }
  /** Annonce entre deux parties, jamais à moins de trois minutes de la précédente. */
  async midgame(onStart: () => void): Promise<void> { if (this.ads && Date.now() - this.lastAd > 180_000) await this.request("midgame", onStart); }

  read(key: string): string | null {
    let v: string | null = null; let ok = false;
    this.safe((s) => { v = s.data.getItem(key); ok = true; });
    if (ok) return v;
    try { return localStorage.getItem(key); } catch { return null; }
  }
  write(key: string, value: string): void {
    let ok = false;
    this.safe((s) => { s.data.setItem(key, value); ok = true; });
    if (ok) return;
    try { localStorage.setItem(key, value); } catch { /* stockage interdit : la partie continue sans sauvegarde */ }
  }
}
