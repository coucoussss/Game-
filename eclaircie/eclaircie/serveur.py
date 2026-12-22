"""Petit serveur local entre l'interface et le système. Jamais exposé au réseau."""
from __future__ import annotations

import hmac
import json
import secrets
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

import psutil

from .conseil import RECOMMENDED_MODEL, Assistant, judge
from .processus import ProcessManager
from .reglages import Settings

WEB = Path(__file__).with_name("web")
FILES = {
    "/": ("index.html", "text/html"),
    "/style.css": ("style.css", "text/css"),
    "/app.js": ("app.js", "text/javascript"),
}


class BadRequest(Exception):
    pass


class Service:
    def __init__(self, manager: ProcessManager, assistant: Assistant, settings: Settings) -> None:
        self.manager, self.assistant, self.settings = manager, assistant, settings

    def state(self) -> dict:
        snapshot = self.manager.snapshot()
        memory = psutil.virtual_memory()
        ai = self.assistant
        apps = [
            {"key": a.key, "memory": a.memory, "cpu": round(a.cpu, 1), "count": len(a.procs), "window": a.window,
             **judge(a, ai.advice, self.settings.kept)}
            for a in snapshot.apps.values()
        ]
        return {
            "memory": {"total": memory.total, "used": memory.total - memory.available},
            "apps": sorted(apps, key=lambda a: -a["memory"]),
            "protected": snapshot.protected,
            "assistant": {
                "online": ai.online, "models": ai.models, "model": ai.choose(self.settings.model),
                "recommended": RECOMMENDED_MODEL, "running": ai.running,
                "goal": ai.goal, "error": ai.error, "pull": ai.pull, "advised": bool(ai.advice),
            },
        }

    def analyze(self, body: dict) -> dict:
        goal = " ".join(text(body, "goal").split())[:200]
        if not goal:
            raise BadRequest("Écris d'abord ce que tu vas faire.")
        model = self.assistant.choose(self.settings.model)
        if not model:
            raise BadRequest("Aucun modèle local n'est disponible.")
        apps = [a for a in self.manager.snapshot().apps.values() if a.key not in self.settings.kept]
        self.assistant.analyze(apps, model, goal)
        return {}

    def stop(self, body: dict) -> dict:
        keys = body.get("keys")
        if not isinstance(keys, list) or not keys or not all(isinstance(k, str) for k in keys):
            raise BadRequest("Aucune application à arrêter.")
        if any(k in self.settings.kept for k in keys):
            raise BadRequest("Une de ces applications est marquée « toujours garder ».")
        return {"results": self.manager.stop(list(dict.fromkeys(keys)), force=body.get("force") is True)}

    def keep(self, body: dict) -> dict:
        (self.settings.kept.add if body.get("keep") is True else self.settings.kept.discard)(text(body, "key"))
        self.settings.save()
        return {}

    def model(self, body: dict) -> dict:
        name = text(body, "name")
        if name not in self.assistant.models:
            raise BadRequest("Ce modèle n'est pas installé.")
        self.settings.model = name
        self.settings.save()
        return {}

    def setup(self, _: dict) -> dict:
        self.assistant.start_setup()
        return {}


def text(body: dict, name: str) -> str:
    value = body.get(name)
    if not isinstance(value, str):
        raise BadRequest(f"Champ « {name} » manquant.")
    return value


class Server(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, service: Service) -> None:
        super().__init__(("127.0.0.1", 0), Handler)
        self.service = service
        self.token = secrets.token_urlsafe(24)
        self.last_contact = time.monotonic()

    @property
    def url(self) -> str:
        return f"http://127.0.0.1:{self.server_port}/?t={self.token}"


class Handler(BaseHTTPRequestHandler):
    server: Server

    def log_message(self, *_) -> None:
        pass

    def _reply(self, status: int, content: bytes, kind: str = "application/json") -> None:
        self.send_response(status)
        self.send_header("Content-Type", f"{kind}; charset=utf-8")
        self.send_header("Content-Length", str(len(content)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "default-src 'self'; img-src 'self' data:; frame-ancestors 'none'")
        self.end_headers()
        self.wfile.write(content)

    def _json(self, status: int, data: dict) -> None:
        self._reply(status, json.dumps(data, ensure_ascii=False).encode())

    def _trusted(self, token: str) -> bool:
        """Écarte les sites web et les autres comptes qui tenteraient de joindre ce serveur."""
        host_ok = self.headers.get("Host") == f"127.0.0.1:{self.server.server_port}"
        return host_ok and hmac.compare_digest(token.encode(), self.server.token.encode())

    def do_GET(self) -> None:
        url = urlsplit(self.path)
        if url.path == "/api/state":
            if not self._trusted(self.headers.get("X-Token", "")):
                return self._json(403, {"error": "Accès refusé."})
            self.server.last_contact = time.monotonic()
            return self._json(200, self.server.service.state())
        if url.path not in FILES:
            return self._json(404, {"error": "Introuvable."})
        if url.path == "/" and not self._trusted(parse_qs(url.query).get("t", [""])[0]):
            return self._json(403, {"error": "Accès refusé."})
        name, kind = FILES[url.path]
        self._reply(200, (WEB / name).read_bytes(), kind)

    def do_POST(self) -> None:
        if not self._trusted(self.headers.get("X-Token", "")):
            return self._json(403, {"error": "Accès refusé."})
        service = self.server.service
        action = {
            "/api/analyze": service.analyze, "/api/stop": service.stop, "/api/keep": service.keep,
            "/api/model": service.model, "/api/setup": service.setup,
        }.get(self.path)
        if not action:
            return self._json(404, {"error": "Introuvable."})
        try:
            length = int(self.headers.get("Content-Length", 0))
            if not 0 <= length <= 100_000:
                raise BadRequest("Demande trop longue.")
            body = json.loads(self.rfile.read(length) or b"{}")
            if not isinstance(body, dict):
                raise BadRequest("Demande illisible.")
            self._json(200, action(body))
        except BadRequest as error:
            self._json(400, {"error": str(error)})
        except ValueError:
            self._json(400, {"error": "Demande illisible."})
        except OSError:
            self._json(500, {"error": "Le système a refusé l'opération."})
