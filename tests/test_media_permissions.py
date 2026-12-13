import os
import sys
import tempfile
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import main


class FakeProfile:
    class PersistentPermissionsPolicy:
        StoreInMemory = 1

    def __init__(self):
        self.permissions = []

    def listAllPermissions(self):
        return list(self.permissions)

    def setPersistentPermissionsPolicy(self, policy):
        return None

    def queryPermission(self, url, permission_type):
        class Query:
            def isValid(self):
                return True

            def grant(self):
                return None

            def deny(self):
                return None

            def reset(self):
                return None

        return Query()


def make_permissions():
    data_dir = Path(tempfile.mkdtemp(prefix="konstela-permissions-test-"))
    return main.Permissions(FakeProfile(), data_dir)


def test_navigation_drops_once_capture_owned_by_tab():
    permissions = make_permissions()
    origin = "https://example.com"
    ptype = main.QWebEnginePermission.PermissionType.MediaVideoCapture

    permissions.granted(origin, int(ptype.value), False, "once", "tab-1")

    before = permissions.liveFor(origin, False)
    assert before["camera"] is True

    permissions.navigated("tab-1")
    after = permissions.liveFor(origin, False)
    assert after == {}


def test_release_drops_capture_owned_by_closed_tab():
    permissions = make_permissions()
    origin = "https://example.com"
    ptype = main.QWebEnginePermission.PermissionType.MediaAudioCapture

    permissions.hold("tab-1", origin, False)
    permissions.granted(origin, int(ptype.value), False, "once", "tab-1")

    assert permissions.liveFor(origin, False)["mic"] is True
    permissions.release("tab-1")
    assert permissions.liveFor(origin, False) == {}


def test_system_capture_sync_removes_ended_camera_and_microphone():
    permissions = make_permissions()
    origin = "https://example.com"
    camera = main.QWebEnginePermission.PermissionType.MediaVideoCapture
    mic = main.QWebEnginePermission.PermissionType.MediaAudioCapture

    permissions.granted(origin, int(camera.value), False, "always", "tab-1")
    permissions.granted(origin, int(mic.value), False, "always", "tab-2")

    permissions.syncSystemCapture(False, False)
    assert permissions.liveFor(origin, False) == {}


if __name__ == "__main__":
    test_navigation_drops_once_capture_owned_by_tab()
    test_release_drops_capture_owned_by_closed_tab()
    test_system_capture_sync_removes_ended_camera_and_microphone()
    print("ok")
