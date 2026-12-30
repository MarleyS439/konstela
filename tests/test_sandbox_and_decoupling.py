# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
"""Testes de desacoplamento do Kepler e drag-and-drop em isolamento (bubblewrap)."""

import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from PySide6.QtCore import QCoreApplication

from konstela.ai import antigravity_agent as ag_mod
from konstela.ai import kepler_bridge
import main
import sandbox


_app = QCoreApplication.instance() or QCoreApplication([])


class TestKeplerDecoupling(unittest.TestCase):
    def test_no_hardcoded_local_projects_dir(self):
        with mock.patch.dict(os.environ, {"KONSTELA_KEPLER_DIR": "", "KONSTELA_AI_CONFIG": "/nonexistent/ai.json"}):
            candidates = kepler_bridge._candidate_kepler_dirs()
        for c in candidates:
            self.assertNotIn("Projetos/kepler", str(c).replace("\\", "/"))

    def test_ai_config_file_discovery(self):
        with tempfile.TemporaryDirectory(prefix="konstela-aiconf-") as td:
            tdp = Path(td)
            kdir = tdp / "kepler-installed"
            kdir.mkdir()
            (kdir / "main.py").write_text("# stub\n", encoding="utf-8")
            (kdir / "run.sh").write_text("#!/bin/sh\n", encoding="utf-8")
            cfg = tdp / "ai.json"
            cfg.write_text(json.dumps({
                "kepler_dir": str(kdir),
                "ollama_host": "http://127.0.0.1:11435",
            }), encoding="utf-8")
            with mock.patch.dict(os.environ, {
                "KONSTELA_AI_CONFIG": str(cfg),
                "KONSTELA_KEPLER_DIR": "",
                "KONSTELA_ANTIGRAVITY": "0",
            }):
                self.assertEqual(kepler_bridge.find_kepler_install_dir(), kdir)
                self.assertEqual(kepler_bridge.find_kepler_dir(), kdir)
                loaded = kepler_bridge.load_ai_config()
                self.assertEqual(loaded["ollama_host"], "http://127.0.0.1:11435")

    def test_graceful_fallback_without_kepler(self):
        with tempfile.TemporaryDirectory(prefix="konstela-nokepler-") as td:
            tdp = Path(td)
            with mock.patch.dict(os.environ, {
                "XDG_DATA_HOME": str(tdp / "share"),
                "XDG_CONFIG_HOME": str(tdp / "config"),
                "KONSTELA_KEPLER_DIR": "",
                "KONSTELA_KEPLER_AVAILABLE": "",
                "KONSTELA_ANTIGRAVITY": "0",
                "KONSTELA_AI_CONFIG": str(tdp / "config" / "konstela" / "ai.json"),
                "GEMINI_API_KEY": "test-gemini-key",
            }), mock.patch("shutil.which", return_value=None), \
                mock.patch.object(ag_mod, "list_ollama_models_info", return_value=[]), \
                mock.patch.object(ag_mod.AntigravityKonstelaServer, "_read_kwallet_api_key", return_value=""):
                # Sem Kepler instalado em caminhos padrão
                self.assertIsNone(kepler_bridge.find_kepler_install_dir())
                # Konstela abre Store e KeplerClient sem erros
                store = main.Store(tdp / "data")
                client = main.KeplerClient(store)
                self.assertFalse(client.running)
                # Agente Antigravity descobre provedores cloud nativamente via env sem precisar do Kepler
                srv = ag_mod.AntigravityKonstelaServer()
                self.assertIsNone(srv._kepler_dir)
                gemini = next(b for b in srv.cloud_brains if b["name"] == "gemini")
                self.assertTrue(gemini["configured"])
                key, model, _ = srv._fetch_brain_credentials("gemini")
                self.assertEqual(key, "test-gemini-key")
                self.assertTrue(model)

    def test_antigravity_falls_back_to_installed_kepler_when_venv_missing(self):
        with tempfile.TemporaryDirectory(prefix="konstela-agfb-") as td:
            tdp = Path(td)
            kdir = tdp / "share" / "kepler"
            kdir.mkdir(parents=True)
            (kdir / "main.py").write_text("# stub\n", encoding="utf-8")
            (kdir / "run.sh").write_text("#!/bin/sh\n", encoding="utf-8")
            with mock.patch.dict(os.environ, {
                "XDG_DATA_HOME": str(tdp / "share"),
                "XDG_CONFIG_HOME": str(tdp / "config"),
                "KONSTELA_ANTIGRAVITY": "1",
                "KONSTELA_KEPLER_DIR": "",
                "KONSTELA_AI_CONFIG": str(tdp / "config" / "konstela" / "ai.json"),
            }), mock.patch.object(kepler_bridge, "find_antigravity_dir", return_value=None):
                found = kepler_bridge.find_kepler_dir()
                self.assertEqual(found, kdir)
                cmd = kepler_bridge.kepler_command(found)
                self.assertIn(str(kdir / "run.sh"), cmd)


class TestSandboxDragDropSupport(unittest.TestCase):
    def test_bwrap_mounts_doc_portal_and_xdg_fallbacks(self):
        with tempfile.TemporaryDirectory(prefix="konstela-bwrap-") as td:
            tdp = Path(td)
            fake_home = tdp / "home"
            fake_runtime = tdp / "run"
            fake_config = fake_home / ".config"
            fake_data = fake_home / ".local" / "share"
            fake_cache = fake_home / ".cache"
            for d in (
                fake_home / "Downloads",
                fake_home / "Documents",
                fake_home / "Pictures",
                fake_runtime / "doc",
                fake_runtime / "konstela",
                fake_config,
            ):
                d.mkdir(parents=True, exist_ok=True)
            proxy_sock = fake_runtime / "konstela" / "bus-test"
            proxy_sock.write_text("", encoding="utf-8")

            with mock.patch.object(sandbox, "HOME", fake_home), \
                 mock.patch.object(sandbox, "CONFIG_HOME", fake_config), \
                 mock.patch.object(sandbox, "DATA_HOME", fake_data), \
                 mock.patch.object(sandbox, "CACHE_HOME", fake_cache), \
                 mock.patch.object(sandbox, "DATA_DIR", fake_data / "konstela"), \
                 mock.patch.object(sandbox, "CACHE_DIR", fake_cache / "konstela"), \
                 mock.patch.object(sandbox, "RUNTIME", fake_runtime), \
                 mock.patch.object(sandbox, "SOCKET_DIR", fake_runtime / "konstela"):
                args = sandbox.bwrap_args(proxy_sock, 3)

            pairs = list(zip(args, args[1:], args[2:]))
            # Document portal montado somente leitura para org.freedesktop.portal.FileTransfer
            self.assertIn(("--ro-bind", str(fake_runtime / "doc"), str(fake_runtime / "doc")), pairs)
            # Fallbacks XDG padrão montados mesmo sem ~/.config/user-dirs.dirs
            self.assertIn(("--bind", str(fake_home / "Documents"), str(fake_home / "Documents")), pairs)
            self.assertIn(("--bind", str(fake_home / "Pictures"), str(fake_home / "Pictures")), pairs)
            # Pasta pessoal continua isolada em tmpfs (nunca exposta por inteiro)
            self.assertNotIn(("--bind", str(fake_home), str(fake_home)), pairs)
            self.assertNotIn(("--ro-bind", str(fake_home), str(fake_home)), pairs)

    def test_drop_guard_script_only_injected_when_sandboxed(self):
        with tempfile.TemporaryDirectory(prefix="konstela-dg-") as td:
            pw = main.Passwords(Path(td))
            with mock.patch.dict(os.environ, {"KONSTELA_SANDBOXED": "0"}):
                self.assertEqual(pw.dropGuardScript(), "")
            with mock.patch.dict(os.environ, {"KONSTELA_SANDBOXED": "1"}):
                js = pw.dropGuardScript()
                self.assertIn("sandboxDropBlocked", js)
                self.assertIn("dataTransfer.files", js)


if __name__ == "__main__":
    unittest.main()
