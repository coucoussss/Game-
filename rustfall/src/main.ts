import "@fontsource/barlow-condensed/latin-500.css";
import "@fontsource/barlow-condensed/latin-600.css";
import "@fontsource/barlow-condensed/latin-700.css";
import "./ui/style.css";
import { MAPS } from "./data/maps";
import type { MapId } from "./data/missions";
import { AudioBox } from "./audio/audio";
import { Game } from "./game";
import { Platform } from "./platform/sdk";
import { loadAssets } from "./render/assets";
import { Stage } from "./render/stage";
import { setLang, t } from "./ui/i18n";

async function boot(): Promise<void> {
  const sdk = new Platform();
  const text = document.getElementById("stext")!;
  setLang(navigator.language); text.textContent = t("loading");
  await sdk.init(); sdk.loadingStart();
  setLang(sdk.locale); text.textContent = t("loading");
  const audio = new AudioBox(); audio.preload();
  const bar = document.getElementById("bar")!;
  // En développement, `?map=bunker` démarre sur une autre carte.
  const first = ((import.meta.env.DEV && new URLSearchParams(location.search).get("map")) || "depot") as MapId;
  const [assets] = await Promise.all([loadAssets(first, (p) => { bar.style.width = `${Math.round(p * 94)}%`; }), document.fonts.load('600 20px "Barlow Condensed"').catch(() => undefined)]);
  const stage = new Stage(document.getElementById("view") as HTMLCanvasElement, assets);
  stage.mood(MAPS[first].mood);
  await stage.warm();
  bar.style.width = "100%";
  const game = new Game(stage, sdk, audio);
  sdk.loadingStop();
  const splash = document.getElementById("splash")!; splash.classList.add("gone"); setTimeout(() => splash.remove(), 500);
  // Outillage de test uniquement : absent de la version publiée.
  if (import.meta.env.DEV || import.meta.env.MODE === "test") Object.assign(window, { __game: game, __ready: true });
}
boot().catch((e: unknown) => {
  console.error(e);
  const s = document.getElementById("splash")!;
  s.innerHTML = `<b>Rustfall</b><span>${t("failed")}</span><button class="btn hot">${t("retry")}</button>`;
  s.querySelector("button")!.addEventListener("click", () => location.reload());
});
