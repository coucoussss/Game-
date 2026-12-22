"""Point d'entrée : python -m eclaircie"""
from __future__ import annotations

import argparse
import os
import shutil
import signal
import subprocess
import sys
import threading
import time
import webbrowser

from .conseil import Assistant
from .moteur import Engine
from .processus import ProcessManager
from .reglages import HOME, Settings
from .serveur import Server, Service

IDLE_LIMIT = 300  # secondes sans nouvelles de l'interface avant de quitter


def find_browser() -> str | None:
    """Un navigateur capable d'ouvrir une fenêtre d'application, sans barre d'adresse."""
    if sys.platform == "win32":
        folders = [os.environ.get(v, "") for v in ("ProgramFiles(x86)", "ProgramFiles", "LocalAppData")]
        tails = [r"Microsoft\Edge\Application\msedge.exe", r"Google\Chrome\Application\chrome.exe"]
        candidates = [os.path.join(f, t) for t in tails for f in folders if f]
    elif sys.platform == "darwin":
        candidates = [f"/Applications/{n}.app/Contents/MacOS/{n}" for n in ("Google Chrome", "Microsoft Edge")]
    else:
        names = ("google-chrome", "chromium", "chromium-browser", "microsoft-edge", "brave-browser")
        candidates = [path for path in map(shutil.which, names) if path]
    return next((c for c in candidates if os.path.exists(c)), None)


def show(url: str) -> bool:
    """Ouvre l'interface. Vrai si une fenêtre dédiée a été ouverte puis refermée."""
    browser = find_browser()
    if browser:
        started = time.monotonic()
        try:
            # Profil séparé : la fenêtre est à nous, arrêter le navigateur habituel ne la ferme pas.
            code = subprocess.call(
                [browser, f"--app={url}", f"--user-data-dir={HOME / 'fenetre'}", "--window-size=1040,860",
                 "--no-first-run", "--no-default-browser-check"],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            code = 1
        if time.monotonic() - started > 5:
            return True
        if code == 0:
            return False  # Une fenêtre d'Éclaircie déjà ouverte a pris le relais.
    webbrowser.open(url)
    return False


def main() -> None:
    parser = argparse.ArgumentParser(prog="eclaircie", description="Arrête les applications dont tu n'as pas besoin.")
    parser.add_argument("--sans-fenetre", action="store_true", help="affiche l'adresse sans rien ouvrir")
    options = parser.parse_args()
    if hasattr(os, "geteuid") and os.geteuid() == 0:
        print("Attention : lancé en administrateur, Éclaircie voit aussi des programmes du système.")

    # Un arrêt demandé par le système doit aussi fermer le moteur.
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    engine = Engine(HOME)
    assistant = Assistant(engine=engine)
    server = Server(Service(ProcessManager(), assistant, Settings()))
    threading.Thread(target=assistant.watch, daemon=True).start()
    threading.Thread(target=server.serve_forever, daemon=True).start()
    print(f"Éclaircie est ouvert : {server.url}\nCtrl+C pour quitter.", flush=True)
    try:
        if options.sans_fenetre or not show(server.url):
            server.last_contact = time.monotonic()
            while time.monotonic() - server.last_contact < IDLE_LIMIT:
                time.sleep(2)
    except KeyboardInterrupt:
        pass
    finally:
        engine.stop()
    server.shutdown()


if __name__ == "__main__":
    main()
