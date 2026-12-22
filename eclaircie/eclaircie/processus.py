"""Inventaire des applications ouvertes, protection du système et arrêt."""
from __future__ import annotations

import os
import re
import subprocess
import sys
import threading
import time
from dataclasses import dataclass, field

import psutil

WINDOWS = sys.platform == "win32"
MACOS = sys.platform == "darwin"

# Processus lancés au nom de l'utilisateur, mais dont l'arrêt casse la session.
PROTECTED_NAMES = frozenset(
    # Windows
    "system registry smss csrss wininit winlogon services lsass lsaiso svchost dwm explorer sihost "
    "fontdrvhost taskhostw ctfmon runtimebroker shellexperiencehost startmenuexperiencehost searchhost "
    "searchapp textinputhost applicationframehost audiodg spoolsv conhost openconsole dllhost "
    "securityhealthsystray securityhealthservice msmpeng lockapp logonui userinit taskmgr "
    # macOS
    "launchd kernel_task windowserver loginwindow finder dock systemuiserver controlcenter "
    "notificationcenter coreaudiod cfprefsd "
    # Linux
    "init systemd (sd-pam) dbus-daemon dbus-broker dbus-broker-launch xorg xwayland gnome-shell "
    "gnome-session-binary gnome-session-service gnome-keyring-daemon gdm-wayland-session gdm-x-session gsd-xsettings "
    "plasmashell kwin_wayland kwin_x11 kded5 kded6 ksmserver startplasma-wayland startplasma-x11 "
    "cinnamon cinnamon-session mate-session mate-panel marco xfce4-session xfce4-panel xfwm4 xfdesktop "
    "lxqt-session sway hyprland i3 openbox mutter pipewire pipewire-pulse wireplumber pulseaudio "
    "xdg-desktop-portal xdg-document-portal xdg-permission-store polkitd ssh-agent gpg-agent sshd "
    "networkmanager nm-applet ibus-daemon fcitx5 gvfsd at-spi-bus-launcher at-spi2-registryd "
    "bash zsh fish sh dash tmux screen".split()
)
# Vraies applications rangées dans le dossier de Windows.
WINDOWS_APPS = frozenset({"notepad", "mspaint", "calc", "wordpad", "write", "snippingtool"})
# Morceaux d'une même application : les juger à part casserait celle qu'on garde.
PARTS = {"steamwebhelper": "steam", "epicwebhelper": "epicgameslauncher", "eabackgroundservice": "eadesktop"}
MAC_SYSTEM_DIRS = ("/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/")


def normalize(name: str) -> str:
    """« Discord.exe » -> « discord », « Google Chrome Helper (GPU) » -> « google chrome »."""
    name = re.sub(r"\.exe$", "", name.strip().lower())
    if MACOS:
        name = re.sub(r" helper.*$", "", name)
    return PARTS.get(name, name)


def is_system(name: str, exe: str | None, owner: str | None, me: str) -> bool:
    """Vrai si l'on ne doit pas y toucher. Dans le doute, on protège."""
    if not owner or owner != me or name in PROTECTED_NAMES:
        return True
    if name.startswith(("gsd-", "gvfsd-", "xdg-desktop-portal-")):
        return True
    if WINDOWS:
        if not exe:
            return True
        root = os.environ.get("SystemRoot", r"C:\Windows").lower().rstrip("\\") + "\\"
        return exe.lower().startswith(root) and name not in WINDOWS_APPS
    if MACOS:
        return not exe or (exe.startswith(MAC_SYSTEM_DIRS) and "/Applications/" not in exe)
    return not exe  # Linux : fil du noyau


@dataclass
class App:
    key: str
    name: str
    memory: int = 0
    cpu: float = 0.0
    window: bool | None = None  # None : information indisponible sur ce système
    procs: list[psutil.Process] = field(default_factory=list)


@dataclass
class Snapshot:
    apps: dict[str, App]
    protected: int
    taken: float


def windows_with_window() -> set[int] | None:
    """PID des programmes qui ont une fenêtre visible et titrée (Windows seulement)."""
    if not WINDOWS:
        return None
    try:
        import ctypes
        from ctypes import wintypes

        user32 = ctypes.WinDLL("user32")
        callback_type = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
        user32.EnumWindows.argtypes = [callback_type, wintypes.LPARAM]
        user32.IsWindowVisible.argtypes = [wintypes.HWND]
        user32.GetWindowTextLengthW.argtypes = [wintypes.HWND]
        user32.GetWindowThreadProcessId.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.DWORD)]
        pids: set[int] = set()

        def visit(hwnd, _):
            if user32.IsWindowVisible(hwnd) and user32.GetWindowTextLengthW(hwnd):
                pid = wintypes.DWORD()
                user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
                pids.add(pid.value)
            return True

        user32.EnumWindows(callback_type(visit), 0)
        return pids
    except (OSError, AttributeError):
        return None


class ProcessManager:
    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._static: dict[tuple[int, float], tuple[str, bool]] = {}
        self._last: Snapshot | None = None
        self._me = psutil.Process().username()
        self._cores = psutil.cpu_count() or 1

    def _own_tree(self) -> set[int]:
        """Éclaircie, sa fenêtre, et le terminal qui l'a lancé."""
        me = psutil.Process()
        try:
            family = me.parents() + me.children(recursive=True)
        except psutil.Error:
            family = []
        return {me.pid, *(p.pid for p in family)}

    def _describe(self, proc: psutil.Process) -> tuple[str, bool]:
        ident = (proc.pid, proc.create_time())
        if ident not in self._static:
            def ask(getter):
                try:
                    return getter()
                except (psutil.Error, OSError):
                    return None

            raw = ask(proc.name) or ""
            system = is_system(normalize(raw), ask(proc.exe), ask(proc.username), self._me)
            self._static[ident] = (raw, system)
        return self._static[ident]

    def snapshot(self, max_age: float = 1.0) -> Snapshot:
        with self._lock:
            if self._last and time.monotonic() - self._last.taken < max_age:
                return self._last
            own = self._own_tree()
            windows = windows_with_window()
            apps: dict[str, App] = {}
            protected = 0
            alive = set()
            for proc in psutil.process_iter():
                try:
                    raw, system = self._describe(proc)
                    alive.add((proc.pid, proc.create_time()))
                    if system or not raw or proc.pid in own or proc.pid <= 4:
                        protected += 1
                        continue
                    if proc.status() == psutil.STATUS_ZOMBIE:
                        continue
                    info = proc.memory_info()
                    cpu = proc.cpu_percent(None) / self._cores
                except (psutil.Error, OSError):
                    continue
                key = normalize(raw)
                app = apps.setdefault(key, App(key, re.sub(r"\.exe$", "", raw, flags=re.I)))
                # La mémoire partagée serait sinon comptée une fois par processus.
                app.memory += max(0, info.rss - getattr(info, "shared", 0))
                app.cpu += cpu
                app.procs.append(proc)
                if windows is not None:
                    app.window = bool(app.window) or proc.pid in windows
            self._static = {k: v for k, v in self._static.items() if k in alive}
            self._last = Snapshot(apps, protected, time.monotonic())
            return self._last

    def stop(self, keys: list[str], force: bool = False, timeout: float = 4.0) -> dict[str, str]:
        """Arrête des applications, désignées par leur clé et jamais par un PID.

        L'inventaire est refait ici : un programme protégé n'y figure pas et ne peut donc pas être visé.
        Résultat par clé : stopped, running (n'a pas voulu se fermer), denied, missing.
        """
        apps = self.snapshot(max_age=0).apps
        targets = {key: apps[key].procs for key in keys if key in apps}
        denied: set[str] = set()
        for key, procs in targets.items():
            try:
                self._ask_to_close(procs, force)
            except psutil.AccessDenied:
                denied.add(key)
        everyone = [p for procs in targets.values() for p in procs]
        _, alive = psutil.wait_procs(everyone, timeout=timeout)
        remaining = {p.pid for p in alive if not _is_zombie(p)}
        result = {}
        for key in keys:
            if key not in targets:
                result[key] = "missing"
            elif not any(p.pid in remaining for p in targets[key]):
                result[key] = "stopped"
            else:
                result[key] = "denied" if key in denied else "running"
        with self._lock:
            self._last = None
        return result

    @staticmethod
    def _ask_to_close(procs: list[psutil.Process], force: bool) -> None:
        if WINDOWS and not force:
            # Équivaut à cliquer sur la croix : l'appli peut proposer d'enregistrer.
            # (terminate() y serait un arrêt brutal.)
            args = [arg for p in procs if p.is_running() for arg in ("/PID", str(p.pid))]
            if args:
                tool = os.path.join(os.environ.get("SystemRoot", r"C:\Windows"), "System32", "taskkill.exe")
                subprocess.run([tool, *args], capture_output=True, timeout=15,
                               creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
            return
        refused = None
        for proc in procs:
            try:
                proc.kill() if force else proc.terminate()
            except psutil.NoSuchProcess:
                pass
            except psutil.AccessDenied as error:
                refused = error
        if refused:
            raise refused


def _is_zombie(proc: psutil.Process) -> bool:
    try:
        return proc.status() == psutil.STATUS_ZOMBIE
    except psutil.NoSuchProcess:
        return True
    except psutil.Error:
        return False
