import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

import main as konstela_main  # noqa: E402


class WidevineDrmTests(unittest.TestCase):
    def test_find_widevine_cdm_via_hint_and_version_fallback(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp) / "WidevineCdm"
            v_old = base / "4.10.2710.0" / "_platform_specific" / "linux_x64"
            v_new = base / "4.10.3112.0" / "_platform_specific" / "linux_x64"
            v_old.mkdir(parents=True)
            v_new.mkdir(parents=True)
            (v_old / "libwidevinecdm.so").write_bytes(b"old")
            (v_new / "libwidevinecdm.so").write_bytes(b"new")

            # Sem arquivo hint, escolhe a versão mais recente
            found = konstela_main.find_widevine_cdm([base])
            self.assertEqual(found, str(v_new / "libwidevinecdm.so"))

            # Com arquivo hint, respeita o caminho indicado
            hint = base / "latest-component-updated-widevine-cdm"
            hint.write_text(json.dumps({"Path": str(base / "4.10.2710.0")}), encoding="utf-8")
            self.assertEqual(konstela_main.find_widevine_cdm([base]), str(v_old / "libwidevinecdm.so"))

    def test_find_widevine_cdm_returns_empty_when_absent(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertEqual(konstela_main.find_widevine_cdm([Path(tmp) / "missing"]), "")


if __name__ == "__main__":
    unittest.main()
