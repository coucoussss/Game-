/**
 * Pont vers le SDK CrazyGames v3. Tout est facultatif : hors de CrazyGames (ou si le script est bloqué),
 * le jeu tourne à l'identique avec localStorage.
 */
interface SdkGame {
  gameplayStart(): void;
  gameplayStop(): void;
  loadingStart(): void;
  loadingStop(): void;
  happytime(): void;
  readonly settings?: { muteAudio?: boolean };
  addSettingsChangeListener?(f: (s: { muteAudio?: boolean }) => void): void;
}
interface Sdk {
  init(): Promise<void>;
  readonly environment: "crazygames" | "local" | "disabled" | "uninitialized";
  readonly game: SdkGame;
  readonly ad: { requestAd(type: "midgame" | "rewarded", cb: { adStarted(): void; adFinished(): void; adError(e: unknown): void }): void };
  readonly user: { readonly systemInfo?: { locale?: string; device?: { type?: string } } };
  readonly data: { getItem(k: string): string | null; setItem(k: string, v: string): void };
}

declare global {
  interface Window {
    CrazyGames?: { SDK: Sdk };
  }
}

const withTimeout = <T>(p: Promise<T>, ms: number): Promise<T | null> =>
  Promise.race([p, new Promise<null>((r) => setTimeout(() => r(null), ms))]);

export class Platform {
  private sdk: Sdk | null = null;
  private playing = false;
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
      this.sdk = sdk;
    } catch {
      return;
    }
    this.safe((s) => {
      const info = s.user.systemInfo;
      if (info?.locale) this.locale = info.locale;
      this.device = info?.device?.type ?? null;
    });
    this.safe((s) => {
      this.muted = !!s.game.settings?.muteAudio;
      s.game.addSettingsChangeListener?.((v) => {
        this.muted = !!v.muteAudio;
        this.onMute(this.muted);
      });
    });
  }

  private safe(f: (s: Sdk) => void): void {
    if (!this.sdk) return;
    try {
      f(this.sdk);
    } catch {
      // Un module désactivé par la plateforme ne doit jamais interrompre la partie.
    }
  }

  loadingStart(): void {
    this.safe((s) => s.game.loadingStart());
  }
  loadingStop(): void {
    this.safe((s) => s.game.loadingStop());
  }
  gameplay(on: boolean): void {
    if (on === this.playing) return;
    this.playing = on;
    this.safe((s) => (on ? s.game.gameplayStart() : s.game.gameplayStop()));
  }
  happy(): void {
    this.safe((s) => s.game.happytime());
  }

  /** Publicité entre deux parties. Se termine toujours, même sans annonce disponible (Basic Launch). */
  midgameAd(onStart: () => void): Promise<void> {
    return new Promise((resolve) => {
      if (!this.sdk) return resolve();
      let over = false;
      let started = false;
      const end = (): void => {
        if (over) return;
        over = true;
        resolve();
      };
      // Sans réponse du réseau publicitaire, on n'attend pas plus de six secondes.
      setTimeout(() => !started && end(), 6000);
      try {
        this.sdk.ad.requestAd("midgame", {
          adStarted: () => {
            if (over) return;
            started = true;
            onStart();
          },
          adFinished: end,
          adError: end,
        });
      } catch {
        end();
      }
    });
  }

  read(key: string): string | null {
    let v: string | null = null;
    let ok = false;
    this.safe((s) => {
      v = s.data.getItem(key);
      ok = true;
    });
    if (ok) return v;
    try {
      return localStorage.getItem(key);
    } catch {
      return null;
    }
  }

  write(key: string, value: string): void {
    let ok = false;
    this.safe((s) => {
      s.data.setItem(key, value);
      ok = true;
    });
    if (ok) return;
    try {
      localStorage.setItem(key, value);
    } catch {
      // Stockage plein ou interdit (navigation privée) : la partie continue sans sauvegarde.
    }
  }
}
