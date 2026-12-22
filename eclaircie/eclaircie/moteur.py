"""Ollama embarqué : téléchargé une fois depuis ollama.com, lancé et arrêté avec Éclaircie."""
from __future__ import annotations

import io
import os
import platform
import shutil
import socket
import subprocess
import sys
import tarfile
import urllib.request
import zipfile
from pathlib import Path
from typing import Callable

import psutil

BASE = "https://ollama.com/download/"
# Bibliothèques énormes réservées à certaines cartes ; Vulkan et Metal suffisent ici.
SKIPPED = ("cuda", "rocm", "mlx")
Progress = Callable[[int], None]


def archive_name() -> str | None:
    arm = platform.machine().lower() in ("arm64", "aarch64")
    if sys.platform == "win32":
        return f"ollama-windows-{'arm64' if arm else 'amd64'}.zip"
    if sys.platform == "darwin":
        return "ollama-darwin.tgz"
    if sys.platform.startswith("linux"):
        return f"ollama-linux-{'arm64' if arm else 'amd64'}.tar.zst"
    return None


def wanted(name: str) -> bool:
    return not any(word in name.lower() for word in SKIPPED)


class RemoteFile(io.RawIOBase):
    """Fichier distant lu par morceaux, pour n'extraire d'un zip que l'utile."""

    def __init__(self, url: str) -> None:
        with self._get(url, "bytes=0-0") as response:
            if response.status != 206:
                raise OSError("lecture partielle refusée")
            self._url = response.url
            self._size = int(response.headers["Content-Range"].rsplit("/", 1)[1])
        self._position = 0

    @staticmethod
    def _get(url: str, span: str):
        return urllib.request.urlopen(urllib.request.Request(url, headers={"Range": span}), timeout=60)

    def readable(self) -> bool:
        return True

    def seekable(self) -> bool:
        return True

    def tell(self) -> int:
        return self._position

    def seek(self, offset: int, whence: int = 0) -> int:
        self._position = offset + (0, self._position, self._size)[whence]
        return self._position

    def readinto(self, buffer) -> int:
        end = min(self._size, self._position + len(buffer))
        if end <= self._position:
            return 0
        with self._get(self._url, f"bytes={self._position}-{end - 1}") as response:
            data = response.read()
        if len(data) != end - self._position:
            raise OSError("téléchargement incomplet")
        buffer[:len(data)] = data
        self._position = end
        return len(data)


class Counter(io.RawIOBase):
    """Suit l'avancement d'un flux."""

    def __init__(self, stream, total: int, progress: Progress) -> None:
        self._stream, self._total, self._progress, self._read = stream, total, progress, 0

    def readable(self) -> bool:
        return True

    def readinto(self, buffer) -> int:
        data = self._stream.read(len(buffer))
        buffer[:len(data)] = data
        self._read += len(data)
        self._progress(min(100, 100 * self._read // max(1, self._total)))
        return len(data)


class Engine:
    def __init__(self, home: Path) -> None:
        self._dir = home / "ollama"
        self._models = home / "modeles"
        self._process: subprocess.Popen | None = None

    def binary(self) -> Path | None:
        """Le dossier n'apparaît qu'une fois l'installation complète."""
        for relative in ("ollama.exe", "bin/ollama", "ollama"):
            if (self._dir / relative).is_file():
                return self._dir / relative
        return None

    def install(self, progress: Progress) -> None:
        name = archive_name()
        if not name:
            raise OSError("système non pris en charge")
        draft = self._dir.with_name("ollama.partiel")
        shutil.rmtree(draft, ignore_errors=True)
        draft.mkdir(parents=True)
        if name.endswith(".zip"):
            self._unzip(name, draft, progress)
        else:
            self._untar(name, draft, progress)
        shutil.rmtree(self._dir, ignore_errors=True)
        os.replace(draft, self._dir)

    @staticmethod
    def _unzip(name: str, target: Path, progress: Progress) -> None:
        source = io.BufferedReader(RemoteFile(BASE + name), 4 * 2**20)
        with zipfile.ZipFile(source) as archive:  # vérifie aussi la somme de contrôle de chaque fichier
            members = [m for m in archive.infolist() if wanted(m.filename)]
            total = sum(m.compress_size for m in members) or 1
            done = 0
            for member in members:
                archive.extract(member, target)
                done += member.compress_size
                progress(100 * done // total)

    @staticmethod
    def _untar(name: str, target: Path, progress: Progress) -> None:
        with urllib.request.urlopen(BASE + name, timeout=60) as response:
            stream = io.BufferedReader(Counter(response, int(response.headers.get("Content-Length", 0)), progress))
            if name.endswith(".zst"):
                import zstandard

                stream, mode = zstandard.ZstdDecompressor().stream_reader(stream), "r|"
            else:
                mode = "r|gz"
            safe = {"filter": "data"} if hasattr(tarfile, "data_filter") else {}
            with tarfile.open(fileobj=stream, mode=mode) as archive:
                for member in archive:
                    if wanted(member.name):
                        archive.extract(member, target, **safe)

    def start(self) -> str:
        """Lance le moteur sur un port libre de cette machine et renvoie son adresse."""
        binary = self.binary()
        if not binary:
            raise OSError("moteur absent")
        with socket.socket() as probe:
            probe.bind(("127.0.0.1", 0))
            address = f"127.0.0.1:{probe.getsockname()[1]}"
        env = {**os.environ, "OLLAMA_HOST": address, "OLLAMA_MODELS": str(self._models), "OLLAMA_NO_CLOUD": "1"}
        # Même console que nous : fermer la fenêtre noire de Windows ferme aussi le moteur.
        self._process = subprocess.Popen([str(binary), "serve"], env=env, stdin=subprocess.DEVNULL,
                                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return f"http://{address}"

    def running(self) -> bool:
        return self._process is not None and self._process.poll() is None

    def stop(self) -> None:
        if not self.running():
            return
        try:
            main = psutil.Process(self._process.pid)
            family = [*main.children(recursive=True), main]
        except psutil.Error:
            return
        for proc in family:
            try:
                proc.terminate()
            except psutil.Error:
                pass
        for proc in psutil.wait_procs(family, timeout=3)[1]:
            try:
                proc.kill()
            except psutil.Error:
                pass
