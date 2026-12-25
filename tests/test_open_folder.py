import os
import sys
import tempfile
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from PySide6.QtCore import QCoreApplication, QUrl
from PySide6.QtDBus import QDBusMessage

import main
import sandbox


_app = QCoreApplication.instance() or QCoreApplication([])


class _Reply:
    def __init__(self, kind):
        self._kind = kind

    def type(self):
        return self._kind


class _Bus:
    def __init__(self, reply):
        self.reply = reply
        self.calls = []

    def call(self, msg, mode, timeout):
        self.calls.append((msg, mode, timeout))
        return self.reply


def test_show_folders_opens_the_folder_itself():
    with tempfile.TemporaryDirectory(prefix="konstela-open-folder-") as td:
        bus = _Bus(_Reply(QDBusMessage.MessageType.ReplyMessage))
        assert main._show_folder_in_file_manager(td, _bus=bus) is True
        msg, _mode, _timeout = bus.calls[0]
        assert msg.service() == "org.freedesktop.FileManager1"
        assert msg.path() == "/org/freedesktop/FileManager1"
        assert msg.interface() == "org.freedesktop.FileManager1"
        assert msg.member() == "ShowFolders"
        uris, _startup_id = msg.arguments()
        assert uris == [QUrl.fromLocalFile(td).toString()]


def test_show_folders_reports_failure_for_portal_fallback():
    with tempfile.TemporaryDirectory(prefix="konstela-open-folder-") as td:
        bus = _Bus(_Reply(QDBusMessage.MessageType.ErrorMessage))
        assert main._show_folder_in_file_manager(td, _bus=bus) is False


def test_sandbox_allows_only_file_manager_show_folders():
    rule = ("--call=org.freedesktop.FileManager1="
            "org.freedesktop.FileManager1.ShowFolders@/org/freedesktop/FileManager1")
    assert rule in sandbox.DBUS_RULES
    assert not any("ShowItems" in r for r in sandbox.DBUS_RULES)


if __name__ == "__main__":
    test_show_folders_opens_the_folder_itself()
    test_show_folders_reports_failure_for_portal_fallback()
    test_sandbox_allows_only_file_manager_show_folders()
    print("ok")
