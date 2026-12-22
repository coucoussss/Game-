import json
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from unittest import mock

from eclaircie import processus
from eclaircie.conseil import KNOWLEDGE, VERDICTS, Assistant, judge, mentioned, parse_answer, rule_for
from eclaircie.moteur import Engine, wanted
from eclaircie.processus import App, ProcessManager, is_system, normalize
from eclaircie.reglages import Settings
from eclaircie.serveur import Server, Service


class FakeOllama(BaseHTTPRequestHandler):
    requests = []

    def log_message(self, *_):
        pass

    def _send(self, data):
        body = json.dumps(data).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        self._send({"models": [{"name": "petit:1b"}, {"name": "gros:cloud"},
                               {"name": "loin:1b", "remote_host": "https://ollama.com"}]})

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path == "/api/pull":
            return self._send({"status": "success"})
        self.requests.append(body)
        self._send({"message": {"content": json.dumps({"needed": [{"id": 1, "why": "Pour jouer."}]})}})


def wait(condition, limit=5):
    end = time.monotonic() + limit
    while not condition():
        if time.monotonic() > end:
            raise AssertionError("délai dépassé")
        time.sleep(0.02)


class OllamaCase(unittest.TestCase):
    def setUp(self):
        FakeOllama.requests = []
        self.ollama = HTTPServer(("127.0.0.1", 0), FakeOllama)
        threading.Thread(target=self.ollama.serve_forever, daemon=True).start()
        self.addCleanup(self.ollama.server_close)
        self.addCleanup(self.ollama.shutdown)
        self.assistant = Assistant(f"http://127.0.0.1:{self.ollama.server_port}")


class ConseilTest(OllamaCase):
    def test_base_valide(self):
        for key, entry in KNOWLEDGE.items():
            self.assertEqual(key, normalize(key))
            self.assertEqual(len(entry), 4, key)
            self.assertIn(entry[2], VERDICTS, key)
            self.assertNotIn(key, processus.PROTECTED_NAMES)

    def test_fenetre_ouverte_rend_prudent(self):
        self.assertEqual(rule_for(App("discord", "Discord"))["verdict"], "stop")
        self.assertEqual(rule_for(App("discord", "Discord", window=True))["verdict"], "choice")

    def test_priorites(self):
        no = {k: {"useful": False, "why": "x"} for k in ("slack", "winword", "inconnue", "onedrive", "steam")}
        verdict = lambda key, advice=no, kept=(), **more: judge(App(key, key, **more), advice, set(kept))["verdict"]
        self.assertEqual(verdict("slack"), "stop")
        self.assertEqual(verdict("slack", window=True), "choice")
        self.assertEqual(verdict("winword"), "choice")  # risque de perdre un document
        self.assertEqual(verdict("inconnue"), "choice")
        self.assertEqual(verdict("onedrive"), "keep")
        self.assertEqual(verdict("steam", {"steam": {"useful": True, "why": "x"}}), "keep")
        self.assertEqual(verdict("steam", kept=["steam"]), "keep")

    def test_appli_citee(self):
        self.assertTrue(mentioned(App("winword", "WINWORD"), "écrire sur Word"))
        self.assertTrue(mentioned(App(normalize("steamwebhelper.exe"), "x"), "jeu Steam"))
        self.assertFalse(mentioned(App("code", "Code"), "décoder un message"))

    def test_reponse_malformee(self):
        self.assertIsNone(parse_answer("bla", 3))
        self.assertIsNone(parse_answer('{"needed": 4}', 3))
        self.assertEqual(parse_answer('{"needed": []}', 3), {})
        bad = {"needed": [3, {"id": 9, "why": "x"}, {"id": True, "why": "x"}, {"id": 1}, {"id": 2, "why": "ok"}]}
        self.assertEqual(parse_answer(json.dumps(bad), 3), {2: "ok"})

    def test_modeles_distants_ecartes(self):
        self.assistant.refresh()
        self.assertEqual(self.assistant.models, ["petit:1b"])

    def test_analyse(self):
        apps = [App(k, k, m) for k, m in
                (("steam", 9), ("slack", 8), ("discord", 7), ("onedrive", 6), ("ccxprocess", 5))]
        self.assistant.analyze(apps, "petit:1b", "jouer sur Discord")
        wait(lambda: not self.assistant.running)
        self.assertEqual(self.assistant.error, "")
        useful = {key: value["useful"] for key, value in self.assistant.advice.items()}
        self.assertEqual(useful, {"steam": True, "slack": False, "discord": True})
        self.assertEqual(len(FakeOllama.requests), 1)

    def test_ollama_absent(self):
        assistant = Assistant("http://127.0.0.1:1")
        assistant.refresh()
        self.assertFalse(assistant.online)
        assistant.analyze([App("a", "a")], "m", "")
        wait(lambda: not assistant.running)
        self.assertIn("Ollama", assistant.error)


class MoteurTest(unittest.TestCase):
    def test_tri_des_fichiers(self):
        self.assertTrue(wanted("lib/ollama/vulkan/ggml-vulkan.dll"))
        self.assertFalse(wanted("lib/ollama/cuda_v13/ggml-cuda.dll"))

    def test_echec_sans_trace(self):
        with tempfile.TemporaryDirectory() as folder:
            engine = Engine(Path(folder))
            with mock.patch("eclaircie.moteur.urllib.request.urlopen", side_effect=OSError):
                assistant = Assistant("http://127.0.0.1:1", engine)
                assistant.start_setup()
                wait(lambda: not assistant.pull["active"])
            self.assertTrue(assistant.pull["error"])
            self.assertIsNone(engine.binary())


class ProtectionTest(unittest.TestCase):
    def test_systeme(self):
        with mock.patch.multiple(processus, WINDOWS=True, MACOS=False), \
                mock.patch.dict("os.environ", {"SystemRoot": r"C:\Windows"}):
            self.assertTrue(is_system("inconnu", r"C:\Windows\System32\inconnu.exe", "moi", "moi"))
            self.assertTrue(is_system("explorer", r"C:\Windows\explorer.exe", "moi", "moi"))
            self.assertTrue(is_system("appli", None, "moi", "moi"))
            self.assertTrue(is_system("appli", r"C:\appli.exe", None, "moi"))
            self.assertTrue(is_system("appli", r"C:\appli.exe", "SYSTEM", "moi"))
            self.assertFalse(is_system("notepad", r"C:\Windows\notepad.exe", "moi", "moi"))
            self.assertFalse(is_system("discord", r"C:\Users\moi\Discord.exe", "moi", "moi"))

    def test_fermeture_douce_windows(self):
        proc = mock.Mock(pid=42)
        proc.is_running.return_value = True
        with mock.patch.object(processus, "WINDOWS", True), mock.patch.object(processus.subprocess, "run") as run:
            ProcessManager._ask_to_close([proc], force=False)
            self.assertEqual(run.call_args[0][0][1:], ["/PID", "42"])
            proc.kill.assert_not_called()
            ProcessManager._ask_to_close([proc], force=True)
            proc.kill.assert_called_once()


@unittest.skipIf(sys.platform == "win32", "s'appuie sur les signaux POSIX")
class ServeurTest(OllamaCase):
    """Bout en bout, avec de vrais programmes factices, lancés hors de notre famille de processus."""

    def setUp(self):
        super().setUp()
        self.dir = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.dir, ignore_errors=True)
        self.service = Service(ProcessManager(), self.assistant, Settings(self.dir / "r.json"))
        self.server = Server(self.service)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)

    def spawn(self, name, script="sleep 60"):
        target = self.dir / name
        shutil.copy(shutil.which("bash"), target)
        # Le lanceur se termine : le programme est adopté par init et n'est plus notre descendant.
        out = subprocess.run(["sh", "-c", '"$0" -c "$1" >/dev/null 2>&1 & echo $!', str(target), script + "; :"],
                             capture_output=True, text=True, check=True)
        pid = int(out.stdout)
        self.addCleanup(subprocess.run, ["pkill", "-KILL", "-f", str(target)], check=False)
        time.sleep(0.3)
        return pid

    def call(self, path, body=None, token=None, host=None):
        headers = {"X-Token": self.server.token if token is None else token}
        if host:
            headers["Host"] = host
        request = urllib.request.Request(f"http://127.0.0.1:{self.server.server_port}{path}",
                                         None if body is None else json.dumps(body).encode(), headers)
        try:
            with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(request) as response:
                return response.status, response.read()
        except urllib.error.HTTPError as error:
            with error:
                return error.code, error.read()

    def keys(self):
        self.service.manager._last = None
        return {a["key"] for a in json.loads(self.call("/api/state")[1])["apps"]}

    def test_acces_refuse(self):
        self.assertEqual(self.call("/api/state", token="faux")[0], 403)
        self.assertEqual(self.call("/api/state", host="evil.example")[0], 403)
        self.assertEqual(self.call("/api/stop", {"keys": ["x"]}, token="é".encode().decode("latin-1"))[0], 403)
        self.assertEqual(self.call("/")[0], 403)
        self.assertEqual(self.call(f"/?t={self.server.token}")[0], 200)
        self.assertEqual(self.call("/../reglages.py")[0], 404)

    def test_demandes_invalides(self):
        for body in ([], {}, {"keys": []}, {"keys": [3]}):
            self.assertEqual(self.call("/api/stop", body)[0], 400, body)

    def test_arret(self):
        self.spawn("appli-douce")
        self.assertIn("appli-douce", self.keys())
        _, answer = self.call("/api/stop", {"keys": ["appli-douce", "systemd", "absente"]})
        self.assertEqual(json.loads(answer)["results"],
                         {"appli-douce": "stopped", "systemd": "missing", "absente": "missing"})
        self.assertNotIn("appli-douce", self.keys())

    def test_appli_tetue_puis_forcee(self):
        self.spawn("appli-tetue", "trap '' TERM; while :; do sleep 1; done")
        manager = self.service.manager
        self.assertEqual(manager.stop(["appli-tetue"], timeout=0.5), {"appli-tetue": "running"})
        self.assertEqual(manager.stop(["appli-tetue"], force=True), {"appli-tetue": "stopped"})

    def test_toujours_garder(self):
        self.spawn("appli-gardee")
        self.call("/api/keep", {"key": "appli-gardee", "keep": True})
        self.assertEqual(self.call("/api/stop", {"keys": ["appli-gardee"]})[0], 400)
        self.assertIn("appli-gardee", self.keys())
        self.assertEqual(Settings(self.dir / "r.json").kept, {"appli-gardee"})

    def test_ne_se_propose_pas_lui_meme(self):
        own = self.service.manager._own_tree()
        procs = [p.pid for a in self.service.manager.snapshot(0).apps.values() for p in a.procs]
        self.assertFalse(own & set(procs))


if __name__ == "__main__":
    unittest.main()
