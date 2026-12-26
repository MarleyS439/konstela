import os
import sys
import tempfile
import time
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from PySide6.QtCore import QUrl, qInstallMessageHandler
from PySide6.QtQml import QQmlApplicationEngine, QQmlComponent
from PySide6.QtWidgets import QApplication

import main


_APP = QApplication.instance() or QApplication(sys.argv)


def make_store():
    data_dir = Path(tempfile.mkdtemp(prefix="konstela-bookmarks-test-"))
    return main.Store(data_dir), data_dir


def test_folder_crud_and_persistence():
    store, data_dir = make_store()

    # Criar pasta e subpasta
    work = store.createBookmarkFolder("Trabalho", "")
    docs = store.createBookmarkFolder("Documentação", work)
    assert work and docs
    assert store.createBookmarkFolder("   ", "") == ""

    # Adicionar favoritos (raiz e pastas)
    store.addBookmarkToFolder("https://kde.org/", "KDE", "", "")
    store.addBookmarkToFolder("https://doc.qt.io/", "Qt Docs", "", docs)
    store.addBookmarkToFolder("https://python.org/", "Python", "", work)
    assert store.isBookmarked("https://kde.org/")
    assert store.bookmarkFolder("https://doc.qt.io/") == docs
    assert store.bookmarkTitle("https://python.org/") == "Python"

    # Visão da página inicial: raiz
    root_view = store.homeFolderView("")
    assert len(root_view["folders"]) == 1
    assert root_view["folders"][0]["id"] == work
    assert root_view["folders"][0]["subfolderCount"] == 1
    assert root_view["folders"][0]["bookmarkCount"] == 1
    assert [b["url"] for b in root_view["bookmarks"]] == ["https://kde.org/"]

    # Visão da página inicial: subpasta + breadcrumbs
    docs_view = store.homeFolderView(docs)
    assert [c["name"] for c in docs_view["breadcrumbs"]] == ["Favoritos", "Trabalho", "Documentação"]
    assert [b["url"] for b in docs_view["bookmarks"]] == ["https://doc.qt.io/"]

    # Renomear pasta e atualizar título
    assert store.renameBookmarkFolder(docs, "Docs Qt")
    store.updateBookmarkTitle("https://doc.qt.io/", "Documentação Oficial Qt")
    assert store.bookmarkTitle("https://doc.qt.io/") == "Documentação Oficial Qt"

    # Mover favorito entre pastas
    assert store.moveBookmarkToFolder("https://kde.org/", work)
    assert store.bookmarkFolder("https://kde.org/") == work

    # Reordenar dentro da pasta sem afetar outras pastas
    store.setBookmarkOrderInFolder(["https://kde.org/", "https://python.org/"], work)
    work_view = store.homeFolderView(work)
    assert [b["url"] for b in work_view["bookmarks"]] == ["https://kde.org/", "https://python.org/"]
    assert store.bookmarkFolder("https://doc.qt.io/") == docs

    # Excluir pasta mantendo conteúdo (move para o pai)
    store.deleteBookmarkFolder(docs, False)
    assert store.bookmarkFolder("https://doc.qt.io/") == work

    # Persistência ao recarregar do disco
    reloaded = main.Store(data_dir)
    assert reloaded.isBookmarked("https://doc.qt.io/")
    assert reloaded.bookmarkFolder("https://doc.qt.io/") == work
    assert len(reloaded.allFolders()) == 1


def test_sidebar_tree_collapse_and_filter():
    store, _ = make_store()
    dev = store.createBookmarkFolder("Dev", "")
    sub = store.createBookmarkFolder("Python", dev)
    store.addBookmarkToFolder("https://pypi.org/", "PyPI", "", sub)
    store.addBookmarkToFolder("https://news.ycombinator.com/", "Hacker News", "", "")

    # Expandida
    tree = store.sidebarBookmarkTree("", [])
    assert [x["name"] if x["isFolder"] else x["title"] for x in tree] == [
        "Dev", "Python", "PyPI", "Hacker News"
    ]
    assert tree[0]["count"] == 1
    assert tree[2]["depth"] == 2

    # Recolhida
    collapsed = store.sidebarBookmarkTree("", [dev])
    assert [x["name"] if x["isFolder"] else x["title"] for x in collapsed] == [
        "Dev", "Hacker News"
    ]

    # Filtro expande automaticamente ramos que combinam
    filtered = store.sidebarBookmarkTree("pypi", [dev])
    assert [x["name"] if x["isFolder"] else x["title"] for x in filtered] == [
        "Dev", "Python", "PyPI"
    ]


def test_cycle_guard_and_vault_sync_sanitization():
    cleaned = main.Store._clean_folders([
        {"id": "a", "name": "A", "parent": "b"},
        {"id": "b", "name": "B", "parent": "a"},
        {"id": "c", "name": "C", "parent": "missing"},
        {"id": "c", "name": "Dup", "parent": ""},
        {"id": "", "name": "EmptyId", "parent": ""},
    ])
    by_id = {f["id"]: f for f in cleaned}
    assert len(cleaned) == 3
    assert by_id["c"]["parent"] == ""
    assert not (by_id["a"]["parent"] == "b" and by_id["b"]["parent"] == "a")

    # _bookmark_ok mantém compatibilidade sem "folder" e aceita com "folder"
    plain = main.NextcloudSync._bookmark_ok({"url": "https://kde.org/", "title": "KDE", "icon": ""})
    assert plain == {"url": "https://kde.org/", "title": "KDE", "icon": ""}
    with_folder = main.NextcloudSync._bookmark_ok({"url": "https://kde.org/", "title": "KDE", "icon": "", "folder": "f_1"})
    assert with_folder == {"url": "https://kde.org/", "title": "KDE", "icon": "", "folder": "f_1"}
    assert main.NextcloudSync._bookmark_ok({"url": "javascript:alert(1)", "title": "x"}) is None

    f_ok = main.NextcloudSync._folder_ok({"id": "f_1", "name": " Trabalho ", "parent": "f_0"})
    assert f_ok == {"id": "f_1", "name": "Trabalho", "parent": "f_0"}
    assert main.NextcloudSync._folder_ok({"id": "", "name": "X"}) is None


def test_large_bookmark_performance():
    store, _ = make_store()
    f1 = store.createBookmarkFolder("Pasta 1", "")
    f2 = store.createBookmarkFolder("Pasta 2", f1)
    entries = []
    for i in range(1000):
        fid = f1 if i % 3 == 0 else (f2 if i % 3 == 1 else "")
        e = {"url": f"https://exemplo{i}.test/p", "title": f"Site {i}", "icon": ""}
        if fid:
            e["folder"] = fid
        entries.append(e)
    store._bookmarks = entries
    store._rebuild_bookmark_index()

    t0 = time.perf_counter()
    assert store.isBookmarked("https://exemplo999.test/p")
    view = store.homeFolderView("")
    tree = store.sidebarBookmarkTree("exemplo99", [])
    elapsed = time.perf_counter() - t0

    assert view["totalBookmarks"] == 1000
    assert len(tree) > 0
    assert elapsed < 0.2, f"Operação lenta demais: {elapsed:.3f}s"


def test_qml_startpage_and_sidebar_instantiation():
    warnings = []

    def handler(mode, ctx, msg):
        warnings.append(msg)

    old = qInstallMessageHandler(handler)
    try:
        store, _ = make_store()
        fid = store.createBookmarkFolder("Favoritos Web", "")
        store.addBookmarkToFolder("https://kde.org/", "KDE", "", fid)
        for i in range(45):
            store.addBookmarkToFolder(f"https://site{i}.example/", f"Site {i}", "", "")

        engine = QQmlApplicationEngine()

        start_comp = QQmlComponent(engine, QUrl.fromLocalFile(str(ROOT / "qml/StartPage.qml")))
        assert not start_comp.isError(), [e.toString() for e in start_comp.errors()]
        start_obj = start_comp.createWithInitialProperties({"store": store, "width": 1280, "height": 800})
        assert start_obj is not None
        assert start_obj.property("hiddenBookmarksCount") == 15
        start_obj.openFolder(fid)
        assert start_obj.property("inSubfolder") is True
        all_bms = start_obj.property("allFolderBookmarks")
        if hasattr(all_bms, "toVariant"):
            all_bms = all_bms.toVariant()
        assert len(all_bms) == 1
        start_obj.deleteLater()

        side_comp = QQmlComponent(engine, QUrl.fromLocalFile(str(ROOT / "qml/Sidebar.qml")))
        assert not side_comp.isError(), [e.toString() for e in side_comp.errors()]
        side_obj = side_comp.createWithInitialProperties({
            "store": store,
            "passwords": {"unlocked": False, "state": "locked", "entries": []},
            "shown": True,
            "width": 360,
            "height": 700,
        })
        assert side_obj is not None
        side_obj.toggleBookmarkFolder(fid)
        collapsed = side_obj.property("collapsedFolderIds")
        if hasattr(collapsed, "toVariant"):
            collapsed = collapsed.toVariant()
        assert len(collapsed) == 1
        side_obj.deleteLater()

        for qml_path in ("qml/Main.qml", "qml/TabFactory.qml", "qml/SettingsView.qml", "qml/UrlBar.qml", "qml/BrowserTab.qml"):
            c = QQmlComponent(engine, QUrl.fromLocalFile(str(ROOT / qml_path)))
            assert not c.isError(), [e.toString() for e in c.errors()]

        assert (ROOT / "icons/dev-profile.jpg").is_file()

        _APP.processEvents()
        bad = [w for w in warnings if "TypeError" in w or "ReferenceError" in w]
        assert not bad, f"Erros QML encontrados: {bad}"
    finally:
        qInstallMessageHandler(old)


def test_ranked_cache_and_invalidation():
    store, _ = make_store()
    store.addHistory("https://kde.org/", "KDE", "")
    assert store.complete("kd") == "kde.org"
    assert store._ranked_cache is not None
    store.addBookmarkToFolder("https://konstela.example/", "Konstela", "", "")
    assert store._ranked_cache is None
    suggestions = store.suggest("konst")
    assert len(suggestions) == 1 and suggestions[0]["bookmarked"] is True


if __name__ == "__main__":
    test_folder_crud_and_persistence()
    test_sidebar_tree_collapse_and_filter()
    test_cycle_guard_and_vault_sync_sanitization()
    test_large_bookmark_performance()
    test_qml_startpage_and_sidebar_instantiation()
    test_ranked_cache_and_invalidation()
    print("ok")
