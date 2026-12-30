# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
"""Testes de regressão da auditoria de segurança, memória e estabilidade do Konstela."""

import os
import stat
import sys
import tempfile
import unittest
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from PySide6.QtCore import QCoreApplication, QObject, QUrl

import main
from konstela.security.secret_store import SecretStore


_app = QCoreApplication.instance() or QCoreApplication([])


class TestSecurityAndStability(unittest.TestCase):
    def test_download_preserve_rejects_symlink(self):
        with tempfile.TemporaryDirectory(prefix="konstela-sec-dl-") as td:
            tdp = Path(td)
            data_dir = tdp / "data"
            downloads = tdp / "Downloads"
            secret = tdp / "secret.txt"
            data_dir.mkdir()
            downloads.mkdir()
            secret.write_text("top-secret", encoding="utf-8")

            link = downloads / "evil.bin.download"
            os.symlink(secret, link)

            store = main.Store(data_dir)
            mgr = main.DownloadResume(data_dir, store, download_root=downloads)
            dl = QObject()
            dl.setProperty("state", 1)
            dl.setProperty("url", QUrl("https://example.com/evil.bin"))
            dl.setProperty("downloadDirectory", str(downloads))
            dl.setProperty("downloadFileName", "evil.bin")
            dl.setProperty("totalBytes", 10)
            dl.setProperty("receivedBytes", 10)

            self.assertFalse(mgr.preserve(dl))
            self.assertEqual(mgr.downloads, [])

    def test_vet_download_blocks_traversal_and_absolute_paths(self):
        with tempfile.TemporaryDirectory(prefix="konstela-sec-vet-") as td:
            downloads = Path(td) / "Downloads"
            downloads.mkdir()
            sec = main.Security()
            self.assertFalse(sec.vetDownload(str(downloads), "../.bashrc", str(downloads))["ok"])
            self.assertFalse(sec.vetDownload(str(downloads), "/etc/passwd", str(downloads))["ok"])
            self.assertTrue(sec.vetDownload(str(downloads), "relatorio.pdf", str(downloads))["ok"])

    def test_security_cert_cache_is_bounded(self):
        sec = main.Security()
        for i in range(sec.MAX_CACHE + 50):
            sec._finish(f"host{i}.example:443", {"ok": True})
        self.assertLessEqual(len(sec._cache), sec.MAX_CACHE)

    def test_security_log_uses_private_atomic_write_and_refuses_tmp_symlink(self):
        with tempfile.TemporaryDirectory(prefix="konstela-sec-log-") as td:
            tdp = Path(td)
            log = main.SecurityLog(tdp)
            log.report({
                "kind": "userinfo-url",
                "severity": "alta",
                "title": "Teste",
                "host": "exemplo.test",
                "url": "https://exemplo.test",
                "summary": "s",
                "details": "",
            }, False)
            log_file = tdp / "security-log.json"
            self.assertTrue(log_file.is_file())
            self.assertEqual(stat.S_IMODE(log_file.stat().st_mode), 0o600)

            # Symlink plantado em .tmp deve ser recusado por O_NOFOLLOW
            victim = tdp / "victim.txt"
            victim.write_text("intact", encoding="utf-8")
            tmp_link = tdp / "security-log.json.tmp"
            os.symlink(victim, tmp_link)
            with self.assertRaises(OSError):
                log._save()
            self.assertEqual(victim.read_text(encoding="utf-8"), "intact")

    def test_secret_store_atomic_0600_and_fresh_nonces(self):
        with tempfile.TemporaryDirectory(prefix="konstela-sec-store-") as td:
            path = Path(td) / "secrets.kdb"
            key = os.urandom(32)
            st = SecretStore(path, key)
            st.writePassword(0, "Konstela", "k1", "v1", "konstela")
            raw1 = path.read_bytes()
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
            st.writePassword(0, "Konstela", "k1", "v1", "konstela")
            raw2 = path.read_bytes()
            # Mesmo conteúdo deve gerar nonce diferente a cada gravação
            self.assertNotEqual(raw1, raw2)
            reloaded = SecretStore(path, key)
            self.assertEqual(reloaded.readPassword(0, "Konstela", "k1", "konstela"), "v1")

    def test_kepler_client_drops_oversized_buffer(self):
        with tempfile.TemporaryDirectory(prefix="konstela-sec-buf-") as td:
            store = main.Store(Path(td))
            client = main.KeplerClient(store)
            client._buffer = b"x" * (client.MAX_LINE_BYTES - 10)
            class _FakeSock:
                def readAll(self):
                    return b"y" * 100
            client._socket = _FakeSock()
            client._on_ready_read()
            self.assertEqual(client._buffer, b"")


if __name__ == "__main__":
    unittest.main()
