"""Réglages conservés dans le dossier personnel."""
from __future__ import annotations

import json
import os
from pathlib import Path

HOME = Path.home() / ".eclaircie"


class Settings:
    def __init__(self, path: Path = HOME / "reglages.json") -> None:
        self._path = path
        self.model = ""
        self.kept: set[str] = set()
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
            self.model = str(data.get("model", ""))
            self.kept = {str(key) for key in data.get("kept", [])}
        except (OSError, ValueError, AttributeError, TypeError):
            pass  # Premier lancement, ou fichier abîmé : réglages par défaut.

    def save(self) -> None:
        self._path.parent.mkdir(parents=True, exist_ok=True)
        draft = self._path.with_suffix(".tmp")
        draft.write_text(json.dumps({"model": self.model, "kept": sorted(self.kept)}, ensure_ascii=False),
                         encoding="utf-8")
        os.replace(draft, self._path)
