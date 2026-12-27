import os
import sys
import tempfile
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from PySide6.QtWidgets import QApplication
import main

_APP = QApplication.instance() or QApplication([])


def make_store():
    tmp = tempfile.TemporaryDirectory()
    return main.Store(Path(tmp.name)), tmp


def test_complete_does_not_force_domain_with_space():
    store, tmp = make_store()
    try:
        store.addHistory("https://www.amazon.com.br/", "Amazon.com.br", "")
        assert store.complete("amazon") == "amazon.com.br"
        assert store.complete("amazon ") == ""
        assert store.complete("amazon kindle") == ""
        assert store.complete(" amazon") == ""
        assert store.complete("amazon\t") == ""
        assert store.complete("https://amazon") == ""
        assert store.fixUrl("amazon ") == store.searchUrl("amazon", store.defaultEngine)
        assert store.looksLikeUrl("amazon ") is False
        assert store.looksLikeUrl("amazon") is False
        assert store.looksLikeUrl("amazon.com.br") is True
    finally:
        tmp.cleanup()


def test_suggest_returns_matching_sites_for_term_with_trailing_space():
    store, tmp = make_store()
    try:
        store.addHistory("https://www.amazon.com.br/", "Amazon.com.br", "")
        results = store.suggest("amazon ")
        assert any("amazon.com.br" in r["url"] for r in results)
    finally:
        tmp.cleanup()


if __name__ == "__main__":
    test_complete_does_not_force_domain_with_space()
    test_suggest_returns_matching_sites_for_term_with_trailing_space()
    print("OK")
