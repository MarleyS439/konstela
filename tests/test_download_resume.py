import json
import os
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from PySide6.QtCore import QCoreApplication, QObject, QUrl

import main


DATA = bytes(range(256)) * (1024 * 1024 // 256)     # 1 MiB
EID = "0123456789abcdef"


class _Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        srv = self.server
        rng = self.headers.get("Range")
        srv.ranges.append(rng)
        start = 0
        status = 200
        if rng and not srv.ignore_range and rng.startswith("bytes="):
            start = int(rng.split("=", 1)[1].split("-", 1)[0])
            if start >= len(srv.data):
                self.send_response(416)
                self.send_header("Content-Range", f"bytes */{len(srv.data)}")
                self.end_headers()
                return
            status = 206
        body = srv.data[start:]
        self.send_response(status)
        if status == 206:
            self.send_header("Content-Range", f"bytes {start}-{len(srv.data) - 1}/{len(srv.data)}")
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        for i in range(0, len(body), srv.chunk):
            try:
                self.wfile.write(body[i:i + srv.chunk])
                self.wfile.flush()
            except (BrokenPipeError, ConnectionResetError):
                return
            if srv.delay:
                time.sleep(srv.delay)


class _Server:
    def __init__(self, data=DATA, delay=0.0, chunk=32768, ignore_range=False):
        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), _Handler)
        self.httpd.daemon_threads = True
        self.httpd.data = data
        self.httpd.delay = delay
        self.httpd.chunk = chunk
        self.httpd.ignore_range = ignore_range
        self.httpd.ranges = []
        self.thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)
        self.thread.start()

    @property
    def ranges(self):
        return self.httpd.ranges

    def url(self, path="/file.bin"):
        return f"http://127.0.0.1:{self.httpd.server_address[1]}{path}"

    def close(self):
        self.httpd.shutdown()
        self.httpd.server_close()


_app = QCoreApplication.instance() or QCoreApplication([])


def _wait(condition, timeout=10.0):
    limit = time.monotonic() + timeout
    while time.monotonic() < limit:
        _app.processEvents()
        if condition():
            return True
        time.sleep(0.005)
    return False


def _seed_pending(data_dir, downloads, url, *, name="file.bin", total=len(DATA),
                  prefix=DATA[:500000], eid=EID, directory=None):
    pdir = data_dir / "pending-downloads"
    pdir.mkdir(parents=True, exist_ok=True)
    (pdir / f"{eid}.part").write_bytes(prefix)
    (data_dir / "pending-downloads.json").write_text(json.dumps([{
        "id": eid, "url": url, "dir": str(directory or downloads),
        "name": name, "total": total, "started": int(time.time()) - 10,
    }]), encoding="utf-8")


def _make_env(tmp):
    data_dir = tmp / "data"
    downloads = tmp / "Downloads"
    data_dir.mkdir()
    downloads.mkdir()
    return main.Store(data_dir), data_dir, downloads


def test_resume_from_partial_uses_range_and_completes():
    server = _Server()
    try:
        with tempfile.TemporaryDirectory(prefix="konstela-resume-") as td:
            tmp = Path(td)
            store, data_dir, downloads = _make_env(tmp)
            _seed_pending(data_dir, downloads, server.url())
            manager = main.DownloadResume(data_dir, store, download_root=downloads)
            assert manager.downloads[0]["state"] == "paused"
            assert manager.downloads[0]["received"] == 500000
            manager.start(EID)
            assert _wait(lambda: not manager.downloads)
            out = downloads / "file.bin"
            assert out.read_bytes() == DATA
            assert server.ranges == ["bytes=500000-"]
            recs = store.downloadHistoryList()
            assert len(recs) == 1 and recs[0]["path"] == str(out) and recs[0]["size"] == len(DATA)
            assert not (data_dir / "pending-downloads" / f"{EID}.part").exists()
            assert json.loads((data_dir / "pending-downloads.json").read_text()) == []
    finally:
        server.close()


def test_pause_during_resume_keeps_partial_and_continues():
    server = _Server(delay=0.01, chunk=8192)
    try:
        with tempfile.TemporaryDirectory(prefix="konstela-resume-") as td:
            tmp = Path(td)
            store, data_dir, downloads = _make_env(tmp)
            _seed_pending(data_dir, downloads, server.url(), prefix=b"")
            manager = main.DownloadResume(data_dir, store, download_root=downloads)
            manager.start(EID)
            assert _wait(lambda: manager.downloads and manager.downloads[0]["received"] >= 100000, 5)
            manager.pause(EID)
            paused = manager.downloads[0]
            assert paused["state"] == "paused"
            part_size = paused["received"]
            assert 0 < part_size < len(DATA)
            manager.start(EID)
            assert _wait(lambda: not manager.downloads, 15)
            out = downloads / "file.bin"
            assert out.read_bytes() == DATA
            assert server.ranges[0] is None
            assert f"bytes={part_size}-" in server.ranges
            assert len(store.downloadHistoryList()) == 1
    finally:
        server.close()


def test_server_ignores_range_restarts_from_zero():
    server = _Server(ignore_range=True)
    try:
        with tempfile.TemporaryDirectory(prefix="konstela-resume-") as td:
            tmp = Path(td)
            store, data_dir, downloads = _make_env(tmp)
            _seed_pending(data_dir, downloads, server.url())
            manager = main.DownloadResume(data_dir, store, download_root=downloads)
            manager.start(EID)
            assert _wait(lambda: not manager.downloads)
            assert (downloads / "file.bin").read_bytes() == DATA
            assert server.ranges == ["bytes=500000-"]
            assert len(store.downloadHistoryList()) == 1
    finally:
        server.close()


def test_rejects_pending_target_outside_downloads_and_discards_part():
    with tempfile.TemporaryDirectory(prefix="konstela-resume-") as td:
        tmp = Path(td)
        store, data_dir, downloads = _make_env(tmp)
        outside = tmp / "outside"
        outside.mkdir()
        _seed_pending(data_dir, downloads, "https://example.com/file", directory=outside)
        manager = main.DownloadResume(data_dir, store, download_root=downloads)
        assert manager.downloads == []
        assert not (data_dir / "pending-downloads" / f"{EID}.part").exists()


def test_preserve_survives_partial_removal_and_reloads_paused():
    with tempfile.TemporaryDirectory(prefix="konstela-resume-") as td:
        tmp = Path(td)
        store, data_dir, downloads = _make_env(tmp)
        src = downloads / "file.bin.download"
        src.write_bytes(DATA[:321000])
        download = QObject()
        download.setProperty("state", 1)
        download.setProperty("url", QUrl("https://example.com/file.bin"))
        download.setProperty("downloadDirectory", str(downloads))
        download.setProperty("downloadFileName", "file.bin")
        download.setProperty("totalBytes", len(DATA))
        download.setProperty("receivedBytes", 321000)
        manager = main.DownloadResume(data_dir, store, download_root=downloads)
        assert manager.preserve(download) is True
        src.unlink()                    # o que o QtWebEngine faz ao destruir o perfil no fechamento
        reloaded = main.DownloadResume(data_dir, store, download_root=downloads)
        assert len(reloaded.downloads) == 1
        entry = reloaded.downloads[0]
        assert entry["state"] == "paused"
        assert entry["received"] == 321000
        assert entry["total"] == len(DATA)
        part = data_dir / "pending-downloads" / f"{entry['id']}.part"
        assert part.read_bytes() == DATA[:321000]


def test_shutdown_pauses_active_download_and_resumes_after_reload():
    server = _Server(delay=0.01, chunk=16384)
    try:
        with tempfile.TemporaryDirectory(prefix="konstela-resume-") as td:
            tmp = Path(td)
            store, data_dir, downloads = _make_env(tmp)
            _seed_pending(data_dir, downloads, server.url(), prefix=b"")
            manager = main.DownloadResume(data_dir, store, download_root=downloads)
            manager.start(EID)
            assert _wait(lambda: manager.downloads[0]["received"] >= 100000, 5)
            manager.shutdown()
            stopped = manager.downloads[0]
            assert stopped["state"] == "paused"
            assert 100000 <= stopped["received"] < len(DATA)
            saved = stopped["received"]
            reloaded = main.DownloadResume(data_dir, store, download_root=downloads)
            assert reloaded.downloads[0]["state"] == "paused"
            assert reloaded.downloads[0]["received"] == saved
            reloaded.start(EID)
            assert _wait(lambda: not reloaded.downloads, 15)
            assert (downloads / "file.bin").read_bytes() == DATA
            assert len(store.downloadHistoryList()) == 1
    finally:
        server.close()


def test_cancel_removes_pending_entry_and_partial():
    with tempfile.TemporaryDirectory(prefix="konstela-resume-") as td:
        tmp = Path(td)
        store, data_dir, downloads = _make_env(tmp)
        _seed_pending(data_dir, downloads, "https://example.com/file.bin")
        manager = main.DownloadResume(data_dir, store, download_root=downloads)
        manager.cancel(EID)
        assert manager.downloads == []
        assert not (data_dir / "pending-downloads" / f"{EID}.part").exists()
        assert json.loads((data_dir / "pending-downloads.json").read_text()) == []


def test_complete_partial_finalizes_and_avoids_overwriting():
    with tempfile.TemporaryDirectory(prefix="konstela-resume-") as td:
        tmp = Path(td)
        store, data_dir, downloads = _make_env(tmp)
        (downloads / "file.bin").write_bytes(b"existing")
        _seed_pending(data_dir, downloads, "https://example.com/file.bin", prefix=DATA)
        manager = main.DownloadResume(data_dir, store, download_root=downloads)
        manager.start(EID)
        assert manager.downloads == []
        assert (downloads / "file.bin").read_bytes() == b"existing"
        assert (downloads / "file (1).bin").read_bytes() == DATA
        assert len(store.downloadHistoryList()) == 1


if __name__ == "__main__":
    test_resume_from_partial_uses_range_and_completes()
    test_pause_during_resume_keeps_partial_and_continues()
    test_server_ignores_range_restarts_from_zero()
    test_rejects_pending_target_outside_downloads_and_discards_part()
    test_preserve_survives_partial_removal_and_reloads_paused()
    test_shutdown_pauses_active_download_and_resumes_after_reload()
    test_cancel_removes_pending_entry_and_partial()
    test_complete_partial_finalizes_and_avoids_overwriting()
    print("ok")
