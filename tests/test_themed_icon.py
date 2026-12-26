import os
import sys
import tempfile
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from PySide6.QtCore import QCoreApplication

import main


_app = QCoreApplication.instance() or QCoreApplication([])


def test_themed_icon_resolution():
    with tempfile.TemporaryDirectory(prefix="konstela-icons-") as td:
        root = Path(td)
        for rel in (
            "konstela.svg",
            "breeze/konstela.svg",
            "air/konstela.png",
            "oxygen/konstela.png",
        ):
            p = root / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_bytes(b"x")

        assert main.themed_icon_file("oxygen", "breeze", root) == root / "oxygen/konstela.png"
        assert main.themed_icon_file("air", "breeze", root) == root / "air/konstela.png"
        assert main.themed_icon_file("breeze", "oxygen", root) == root / "oxygen/konstela.png"
        assert main.themed_icon_file("breeze", "air", root) == root / "air/konstela.png"
        assert main.themed_icon_file("breeze-dark", "default", root) == root / "breeze/konstela.svg"
        assert main.themed_icon_file("hicolor", "breeze", root) == root / "breeze/konstela.svg"
        assert main.themed_icon_file("hicolor", "air", root) == root / "air/konstela.png"
        assert main.themed_icon_file("papirus", "default", root) == root / "konstela.svg"

        # Reserva .svg quando .png não existe
        (root / "oxygen/konstela.png").unlink()
        (root / "oxygen/konstela.svg").write_bytes(b"<svg/>")
        assert main.themed_icon_file("oxygen", "default", root) == root / "oxygen/konstela.svg"

        # Reserva global quando a pasta do tema não tem nenhum arquivo
        (root / "oxygen/konstela.svg").unlink()
        assert main.themed_icon_file("oxygen", "default", root) == root / "konstela.svg"


if __name__ == "__main__":
    test_themed_icon_resolution()
    print("ok")
