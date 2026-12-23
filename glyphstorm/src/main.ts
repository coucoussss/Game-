import "@fontsource/lilita-one/latin-400.css";
import "@fontsource/grenze-gotisch/latin-800.css";
import "@fontsource/nunito/latin-700.css";
import "@fontsource/nunito/latin-800.css";
import "./ui/style.css";
import { App, devStart } from "./app";
import { Platform } from "./platform/sdk";
import { setLang, t } from "./ui/i18n";

async function boot(): Promise<void> {
  const platform = new Platform();
  const fonts = Promise.all(["400 32px 'Lilita One'", "800 32px 'Grenze Gotisch'", "700 16px Nunito", "800 16px Nunito"].map((f) => document.fonts.load(f, "Aé1")));
  await Promise.all([platform.init(), Promise.race([fonts, new Promise((r) => setTimeout(r, 3000))])]);
  platform.loadingStart();
  setLang("auto", platform.locale);
  const get = (id: string): HTMLElement => document.getElementById(id)!;
  const splash = get("splash");
  // Les paramètres de développement n'agissent qu'avec ?debug : la page d'accueil peut ajouter les siens.
  const query = new URLSearchParams(location.search);
  const q = query.has("debug") ? query : new URLSearchParams();
  const probe = document.createElement("canvas").getContext("webgl2");
  if (!probe) {
    splash.textContent = t("webgl");
    splash.className = "error";
    return;
  }
  probe.getExtension("WEBGL_lose_context")?.loseContext();
  const app = new App(get("view") as HTMLCanvasElement, get("surface"), get("ui"), platform, q.has("preserve"));
  if (q.has("debug")) (window as unknown as { __gs: App }).__gs = app;
  get("view").addEventListener("webglcontextlost", (e) => {
    e.preventDefault();
    app.screens.fatal(t("crash"));
  });
  app.frame(1 / 60);
  platform.loadingStop();
  if (!devStart(app, q)) {
    // Premier lancement : droit dans l'action, sans passer par le menu.
    if (app.profile.data.tutorial || q.has("menu")) app.toMenu();
    else app.play();
  }
  if (!q.has("manual")) app.run();
  splash.classList.add("gone");
  setTimeout(() => splash.remove(), 600);
}

void boot().catch((e) => {
  console.error(e);
  const s = document.getElementById("splash");
  if (s) {
    s.textContent = t("crash");
    s.className = "error";
  }
});
