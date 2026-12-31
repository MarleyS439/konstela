#!/usr/bin/env python3
# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
"""Konstela — navegador web para o KDE Plasma (PySide6 + QtWebEngine + Kirigami)."""

import html
import json
import hashlib
import base64
import ctypes
import os
import queue
import re
import secrets
import stat
import shutil
import socket
import ssl
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))   # -I tira o dir do script do sys.path; o app precisa dele
from konstela.ai.kepler_bridge import find_antigravity_dir, find_kepler_dir, kepler_command
from konstela.security.secret_store import SecretStore, read_secret_fd, ensure_store_key

from PySide6.QtCore import (
    Property, QAbstractListModel, QByteArray, QMetaObject, QModelIndex, QObject, QProcess, QSize, QStandardPaths, Qt, QTimer, QUrl, Signal, Slot,
)
from PySide6.QtCore import Q_ARG, Q_RETURN_ARG, SLOT, QFile, QIODevice, QLibraryInfo, QLocale, QMimeData, QMimeDatabase, QTranslator
import PySide6.QtWebChannel  # noqa: F401  (registra o qwebchannel.js nos recursos)
from PySide6.QtNetwork import QLocalServer, QLocalSocket
from PySide6.QtDBus import QDBusMessage
from PySide6.QtGui import QGuiApplication, QIcon, QImage
from PySide6.QtNetwork import QSsl, QSslCertificate
from PySide6.QtQml import QQmlApplicationEngine, QQmlComponent, QQmlNetworkAccessManagerFactory
from PySide6.QtNetwork import QNetworkAccessManager, QNetworkCookieJar, QNetworkReply, QNetworkRequest
from PySide6.QtQuickControls2 import QQuickStyle
from PySide6.QtWebEngineCore import (
    QWebEngineGlobalSettings, QWebEnginePermission, QWebEngineUrlRequestInfo, QWebEngineUrlRequestInterceptor, qWebEngineChromiumVersion,
)
from PySide6.QtWebEngineQuick import QtWebEngineQuick
from PySide6.QtWidgets import QApplication, QFileDialog

APP_VERSION = "1.0.46"
APP_ID = "konstela"                 # também é o nome do .desktop e do ícone
APP_NAME = "Konstela"
HISTORY_LIMIT = 2000
BASE_DIR = Path(__file__).resolve().parent

# Listas do bloqueador: (id, nome, endereço, ligada por padrão, descrição)
_ADGUARD = "https://filters.adtidy.org/extension/chromium/filters/{}.txt"
ADBLOCK_CATALOG = [
    ("easylist", "EasyList", "https://easylist.to/easylist/easylist.txt", True, "Anúncios"),
    ("easyprivacy", "EasyPrivacy", "https://easylist.to/easylist/easyprivacy.txt", True, "Rastreadores"),
    ("easylist-pt", "EasyList Português", "https://easylist-downloads.adblockplus.org/easylistportuguese.txt", True,
     "Anúncios de sites em português"),
    ("peterlowe", "Peter Lowe", "https://pgl.yoyo.org/adservers/serverlist.php?hostformat=adblock&showintro=0&mimetype=plaintext",
     True, "Servidores de anúncio e rastreio"),
    ("adguard-base", "AdGuard Base", _ADGUARD.format(2), False, "Anúncios (lista principal do AdGuard)"),
    ("adguard-tracking", "AdGuard Proteção contra rastreamento", _ADGUARD.format(3), False, "Rastreadores e análise de uso"),
    ("adguard-ptes", "AdGuard Português e Espanhol", _ADGUARD.format(9), False, "Anúncios de sites em português e espanhol"),
    ("adguard-cookies", "AdGuard Avisos de cookies", _ADGUARD.format(18), False, "Esconde os avisos de cookies"),
    ("adguard-popups", "AdGuard Pop-ups", _ADGUARD.format(19), False, "Janelas de assinatura, “desative o bloqueador” e afins"),
    ("adguard-social", "AdGuard Redes sociais", _ADGUARD.format(4), False, "Botões de curtir e compartilhar que rastreiam"),
]
ADBLOCK_LISTS = {i: (name, url) for i, name, url, _, _ in ADBLOCK_CATALOG}

# DNS seguro (DNS-over-HTTPS) do motor web. O AdGuard DNS responde 0.0.0.0 para domínios de
# anúncio e rastreio, então eles são barrados antes mesmo da conexão.
SECURE_DNS = {
    "off": ("DNS do sistema", ""),
    "adguard": ("AdGuard DNS (bloqueia anúncios e rastreadores)", "https://dns.adguard-dns.com/dns-query"),
    "adguard-family": ("AdGuard DNS Família (também conteúdo adulto)", "https://family.adguard-dns.com/dns-query"),
    "adguard-unfiltered": ("AdGuard DNS sem filtro (só privacidade)", "https://unfiltered.adguard-dns.com/dns-query"),
}


def apply_secure_dns(mode):
    """Liga o DNS-over-HTTPS escolhido. Só DoH (sem voltar ao DNS do sistema), para o filtro
    e a privacidade não sumirem em silêncio quando o servidor não responder."""
    url = SECURE_DNS.get(mode, SECURE_DNS["off"])[1]
    d = QWebEngineGlobalSettings.DnsMode()
    if url:
        d.secureMode = QWebEngineGlobalSettings.SecureDnsMode.SecureOnly
        d.serverTemplates = [url]
    else:
        d.secureMode = QWebEngineGlobalSettings.SecureDnsMode.SystemOnly
    return QWebEngineGlobalSettings.setDnsMode(d)
ADBLOCK_FORMAT = 2              # muda quando o cache ganha campos novos (força baixar de novo)
# Seletores “procedurais” do uBlock/ABP que o CSS não entende
COSMETIC_UNSUPPORTED = (":-abp-", ":has-text", ":contains", ":xpath", ":matches-", ":upward",
                        ":remove", ":style(", ":watch-attr", ":min-text", ":others", "+js(", "^")
ADBLOCK_MAX_AGE = 7 * 86400

# ---- Login do Google: ele recusa navegadores embutidos (QtWebEngine/CEF/Electron), mesmo com
# identidade de Chrome, detectando pelo JavaScript. Só em accounts.google.com, o Konstela se
# apresenta como Firefox (o mesmo truque do qutebrowser): cabeçalho, JavaScript e sem client hints.
def firefox_major():
    """Versão de Firefox a imitar. Versão velha faz o Google responder "navegador não seguro":
    usa a do Firefox instalado e, sem ele, estima pelo calendário (uma versão a cada 4 semanas)."""
    for ini in ("/usr/lib/firefox/application.ini", "/usr/lib64/firefox/application.ini",
                "/opt/firefox/application.ini", "/usr/lib/firefox-esr/application.ini"):
        try:
            with open(ini, encoding="utf-8") as f:
                for line in f:
                    if line.startswith("Version="):
                        major = int(line.split("=", 1)[1].split(".")[0])
                        if 100 <= major < 1000:
                            return major
        except (OSError, ValueError):
            continue
    import datetime
    days = (datetime.date.today() - datetime.date(2026, 12, 1)).days     # 161 já saiu em 01/12/2026
    return 161 + max(0, days // 28)


FIREFOX_MAJOR = firefox_major()
FIREFOX_UA = f"Mozilla/5.0 (X11; Linux x86_64; rv:{FIREFOX_MAJOR}.0) Gecko/20100101 Firefox/{FIREFOX_MAJOR}.0"
FIREFOX_ACCEPT = b"text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
# Os client hints detalhados vêm desligados no perfil; estes três o Chromium manda sempre, e o Qt
# não permite remover cabeçalho, só esvaziar.
BASIC_CLIENT_HINTS = (b"sec-ch-ua", b"sec-ch-ua-mobile", b"sec-ch-ua-platform")
UA_QUIRK_HOSTS = {"accounts.google.com"}


def ua_quirk_script():
    """Roda antes dos scripts da página, só nos domínios de UA_QUIRK_HOSTS (cabeçalho @include)."""
    includes = "\n".join(f"// @include https://{h}/*" for h in sorted(UA_QUIRK_HOSTS))
    return f"""// ==UserScript==
{includes}
// @run-at document-start
// ==/UserScript==
(function () {{
    const ua = {json.dumps(FIREFOX_UA)};
    const def = (obj, key, value) => {{
        try {{ Object.defineProperty(obj, key, {{ get: () => value, configurable: true }}); }} catch (e) {{}}
    }};
    const N = Navigator.prototype;
    def(N, "userAgent", ua);
    def(N, "appVersion", "5.0 (X11)");
    def(N, "platform", "Linux x86_64");
    def(N, "oscpu", "Linux x86_64");
    def(N, "vendor", "");
    def(N, "productSub", "20100101");
    def(N, "userAgentData", undefined);
    try {{ delete window.chrome; }} catch (e) {{}}
    def(window, "chrome", undefined);
    // APIs que só o Chromium tem: o Firefox não expõe nada disto
    for (const k of ["connection", "deviceMemory", "getBattery", "userActivation", "scheduling"]) def(N, k, undefined);
    // O WebGL do Chromium se anuncia no texto da versão; o Firefox responde sem esse sufixo
    const fixGL = (proto, ver, sl) => {{
        if (!proto) return;
        const orig = proto.getParameter;
        Object.defineProperty(proto, "getParameter", {{ configurable: true, writable: true, value: function (p) {{
            if (p === 0x1F02) return ver;            // VERSION
            if (p === 0x8B8C) return sl;             // SHADING_LANGUAGE_VERSION
            return orig.call(this, p);
        }} }});
    }};
    fixGL(window.WebGLRenderingContext && WebGLRenderingContext.prototype, "WebGL 1.0", "WebGL GLSL ES 1.0");
    fixGL(window.WebGL2RenderingContext && WebGL2RenderingContext.prototype, "WebGL 2.0", "WebGL GLSL ES 3.00");
}})();
"""
# Seletor cosmético tem que ser só seletor: chaves, ";" ou "@" viram CSS arbitrário injetado em
# todo site (ex.: input[value^="a"]{background:url(…)} vaza o que se digita). "url(" e "\\"
# barram truques de escape; "<" não tem lugar num seletor.
COSMETIC_FORBIDDEN = ("{", "}", ";", "@", "\\", "url(", "/*", "*/", "<", "expression(")


# Monta e insere a folha do filtro cosmético no nascimento do documento (ver AdBlocker)
COSMETIC_SCRIPT = r"""(function () {
    "use strict";
    if (window.__konstelaCosmetic) return;
    window.__konstelaCosmetic = true;
    const host = location.hostname.toLowerCase();
    if (!host) return;
    const D = JSON.parse(@DATA@), SITES = @SITES@, USERSITES = @USERSITES@;
    const parts = host.split(".");
    for (let i = 0; i < parts.length; i++) if (D.allow.includes(parts.slice(i).join("."))) return;
    const sufs = [];
    for (let i = 0; i < parts.length - 1; i++) sufs.push(parts.slice(i).join("."));
    if (parts.length === 1) sufs.push(host);
    const out = new Set();
    for (const s of sufs) for (const t of [D.x, D.ux]) for (const x of (t[s] || [])) out.add(x);
    const sels = [];
    const ge = Object.keys(D.ge).length ? D.ge : null;
    if (out.size === 0 && !ge) sels.push(...D.g);
    else for (const x of D.g) if (!out.has(x) && !(ge && ge[x] && sufs.some(s => ge[x].includes(s)))) sels.push(x);
    function site(blob) {
        for (const s of sufs) {
            const i = blob.indexOf("\u0001" + s + "\u0002");
            if (i < 0) continue;
            const start = i + s.length + 2, end = blob.indexOf("\u0001", start);
            for (const x of blob.slice(start, end).split("\u0003")) if (!out.has(x)) sels.push(x);
        }
    }
    site(SITES);
    for (const x of D.ug) if (!out.has(x)) sels.push(x);
    site(USERSITES);
    if (!sels.length) return;
    // Blocos pequenos: um seletor inválido só anula o próprio bloco, não a folha toda
    let css = "";
    for (let i = 0; i < sels.length; i += 50) css += sels.slice(i, i + 50).join(",") + "{display:none!important}\n";
    const style = document.createElement("style");
    style.className = "konstela-ab";
    style.textContent = css;
    const put = () => document.documentElement.appendChild(style);
    if (document.documentElement) put();
    else new MutationObserver((_, o) => { if (document.documentElement) { o.disconnect(); put(); } })
        .observe(document, { childList: true });
})();
"""


def cosmetic_selector_ok(sel):
    s = sel.lower()
    return len(sel) <= 512 and not any(x in s for x in COSMETIC_FORBIDDEN)

DEFAULT_ENGINES = [
    {"id": "ddg", "name": "DuckDuckGo", "keyword": "d", "url": "https://duckduckgo.com/?q=%s"},
    {"id": "google", "name": "Google", "keyword": "g", "url": "https://www.google.com/search?q=%s"},
    {"id": "bing", "name": "Bing", "keyword": "b", "url": "https://www.bing.com/search?q=%s"},
    {"id": "brave", "name": "Brave Search", "keyword": "br", "url": "https://search.brave.com/search?q=%s"},
    {"id": "youtube", "name": "YouTube", "keyword": "yt", "url": "https://www.youtube.com/results?search_query=%s"},
    {"id": "wikipedia", "name": "Wikipédia", "keyword": "w", "url": "https://pt.wikipedia.org/w/index.php?search=%s"},
    {"id": "github", "name": "GitHub", "keyword": "gh", "url": "https://github.com/search?q=%s"},
    {"id": "archwiki", "name": "ArchWiki", "keyword": "aw", "url": "https://wiki.archlinux.org/index.php?search=%s"},
    {"id": "aur", "name": "AUR", "keyword": "aur", "url": "https://aur.archlinux.org/packages?K=%s"},
]


def accept_language():
    """Idiomas dos sites = os do Plasma (Configurações → Região e idioma), na mesma ordem, cada
    um seguido do idioma base (pt-BR → pt) e inglês no fim: "pt-BR,pt;q=0.9,en;q=0.8"."""
    langs = []
    for tag in QLocale.system().uiLanguages():
        # sem o código de escrita (pt-Latn-BR → pt-BR): os sites esperam idioma-região
        parts = tag.replace("_", "-").split("-")
        tag = "-".join([parts[0]] + [x for x in parts[1:] if not re.fullmatch(r"[A-Za-z]{4}", x)])
        if not re.fullmatch(r"[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*", tag) or tag.lower() == "c":
            continue
        for t in (tag, tag.split("-")[0]):
            if t.lower() not in (x.lower() for x in langs):
                langs.append(t)
    if not any(x.lower() == "en" for x in langs):
        langs.append("en")
    langs = langs[:6] or ["en"]
    return ",".join(t if i == 0 else f"{t};q={max(0.1, 1 - i / 10):.1f}" for i, t in enumerate(langs))


def runtime_folder():
    """$XDG_RUNTIME_DIR/konstela (0700): a única parte da pasta de execução que o isolamento
    compartilha. Socket da instância única e lista de abas para o KRunner."""
    runtime = os.environ.get("XDG_RUNTIME_DIR") or QStandardPaths.writableLocation(QStandardPaths.RuntimeLocation)
    folder = Path(runtime) / APP_ID
    try:
        folder.mkdir(mode=0o700, parents=True, exist_ok=True)
        os.chmod(folder, 0o700)
    except OSError:
        pass
    return folder


def instance_key(data_dir):
    return hashlib.sha1(str(data_dir).encode(), usedforsecurity=False).hexdigest()[:12]


def app_info():
    """Versões e proteções ativas: páginas "Sobre" e "Segurança" das configurações."""
    from PySide6.QtWebEngineCore import qWebEngineVersion
    try:
        from PySide6.QtWebEngineCore import qWebEngineChromiumSecurityPatchVersion as patch
        patch = patch()
    except ImportError:
        patch = ""
    return {"version": APP_VERSION, "qtWebEngine": qWebEngineVersion(), "chromium": qWebEngineChromiumVersion(),
            "securityPatch": patch, "firefox": FIREFOX_MAJOR,
            "sandboxed": os.environ.get("KONSTELA_SANDBOXED") == "1",
            "landlock": os.environ.get("KONSTELA_LANDLOCK") == "1",
            # X11: o sandbox liga o socket do X (/tmp/.X11-unix) só quando NÃO há Wayland. Nesse caso
            # o X server fica alcançável (o X11 não isola apps entre si) mesmo com Landlock, que só
            # barra sockets abstratos — por isso o isolamento é mais fraco em sessão X11.
            "x11": not os.environ.get("WAYLAND_DISPLAY") and bool(os.environ.get("DISPLAY"))}


def write_private(path, text):
    """Grava só para o dono (0600), de forma atômica (com fsync) e sem seguir link simbólico."""
    path = Path(path)
    tmp = path.with_name(path.name + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    os.chmod(tmp, 0o600)
    tmp.replace(path)


def strip_scheme(url: str) -> str:
    for p in ("https://", "http://"):
        if url.startswith(p):
            return url[len(p):]
    return url


# ---------------------------------------------------------------- dados
# Sugestões de pesquisa: endpoints públicos no formato OpenSearch (["termo", ["sugestão", …]]).
# O Bing desativou o dele (responde vazio) e o GitHub não tem um.
SUGGEST_URLS = {
    "duckduckgo.com": "https://duckduckgo.com/ac/?type=list&q=%s",
    "google.": "https://suggestqueries.google.com/complete/search?client=firefox&ie=utf-8&oe=utf-8&q=%s",
    "search.brave.com": "https://search.brave.com/api/suggest?q=%s",
    "youtube.com": "https://suggestqueries.google.com/complete/search?client=firefox&ds=yt&ie=utf-8&oe=utf-8&q=%s",
    "wikipedia.org": "https://{host}/w/api.php?action=opensearch&format=json&limit=6&search=%s",
    "wiki.archlinux.org": "https://wiki.archlinux.org/api.php?action=opensearch&format=json&limit=6&search=%s",
    "aur.archlinux.org": "https://aur.archlinux.org/rpc/v5/suggest/%s",
}


class NoCookieJar(QNetworkCookieJar):
    """Pedidos de sugestão vão sem cookies e não guardam nenhum: o buscador não liga a pesquisa a você."""

    def cookiesForUrl(self, url):
        return []

    def setCookiesFromUrl(self, cookies, url):
        return False


class Store(QObject):
    """Favoritos, histórico, buscadores e preferências (JSON em ~/.local/share/konstela)."""

    bookmarksChanged = Signal()
    foldersChanged = Signal()
    historyChanged = Signal()
    topSitesChanged = Signal()                 # só quando a lista de mais visitados muda de fato
    downloadHistoryChanged = Signal()
    enginesChanged = Signal()
    prefsChanged = Signal()
    suggestionsReady = Signal(str, str, "QStringList")   # buscador, termo, sugestões

    @staticmethod
    def durable_icon(icon):
        """Só guardamos ícones duráveis. URLs do provedor image://favicon do QtWebEngine são
        transitórias e, pior, ao serem renderizadas tocam o WebContents vivo da aba daquele
        endereço — se a aba fecha com o pedido pendente, o motor cai (SIGSEGV em
        WebContentsAdapter::icon). Então nunca persistimos image:// (nem qrc:)."""
        return icon if isinstance(icon, str) and icon and not icon.startswith(("image:", "qrc:")) else ""

    def _clean_icons(self, items):
        for it in items:
            if isinstance(it, dict) and it.get("icon", "") != self.durable_icon(it.get("icon", "")):
                it["icon"] = self.durable_icon(it.get("icon", ""))
        return items

    def __init__(self, data_dir: Path):
        super().__init__()
        self._dir = data_dir
        self._dir.mkdir(parents=True, exist_ok=True)
        os.chmod(self._dir, 0o700)                  # histórico e favoritos só para o seu usuário
        # Limpa ícones transitórios (image://favicon) que versões anteriores possam ter gravado
        self._bookmarks = self._clean_icons(self._load("bookmarks.json", []))
        self._history = self._clean_icons(self._load("history.json", []))
        dl = self._load("downloads.json", [])
        self._downloads = [d for d in dl if isinstance(d, dict) and isinstance(d.get("path"), str)] if isinstance(dl, list) else []
        self._settings = self._load("settings.json", {})
        self._settings["bookmarkFolders"] = self._clean_folders(self._settings.get("bookmarkFolders", []))
        self._bookmark_rev = 0
        self._folder_rev = 0
        self._engine_rev = 0
        self._bookmark_urls = set()
        self._folder_map = {}
        self._ranked_cache = None
        self._rebuild_bookmark_index()
        self._settings.setdefault("engines", [dict(e) for e in DEFAULT_ENGINES])
        self._settings.setdefault("defaultEngine", "ddg")
        self._settings.setdefault("neverSave", [])
        self._settings.setdefault("adblockEnabled", True)
        self._settings.setdefault("adblockAllow", [])
        self._settings.setdefault("forceDark", False)
        self._settings.setdefault("keplerEnabled", False)
        self._settings.setdefault("keplerHideDuringResearch", True)
        self._settings.setdefault("keplerEngine", "kepler")
        self._settings.setdefault("keplerInteractiveResearch", False)
        self._settings.setdefault("keplerWakeWord", False)
        self._settings.setdefault("hiddenTopSites", [])
        self._settings.setdefault("clearOnExit", {"enabled": False, "history": True, "cookies": True,
                                                  "cache": True, "siteData": True})
        self._settings.setdefault("searchSuggestions", True)
        lists = self._settings.setdefault("adblockLists", {})
        for i, _, _, on, _ in ADBLOCK_CATALOG:
            lists.setdefault(i, on)
        self._settings.setdefault("userRules", [])      # regras próprias (sintaxe AdBlock/AdGuard)
        if self._settings.get("secureDns") not in SECURE_DNS:
            self._settings["secureDns"] = "off"
        self._nam = None              # criado no primeiro pedido de sugestões
        self._suggest_reply = None
        self._suggest_cache = {}      # (buscador, termo) → sugestões; os mais antigos saem primeiro
        # Gravação adiada: carregar uma página muda o histórico várias vezes seguidas (visita,
        # título, favicon); o arquivo inteiro vai para o disco uma vez, logo depois.
        self._pending_saves = set()
        self._save_timer = QTimer(self, singleShot=True, interval=1500)
        self._save_timer.timeout.connect(self.flush)
        self._top = None
        self._top_timer = QTimer(self, singleShot=True, interval=350)
        self._top_timer.timeout.connect(self._do_refresh_top)
        self.historyChanged.connect(self._invalidate_ranked)
        self.bookmarksChanged.connect(self._invalidate_ranked)
        self.historyChanged.connect(self._refresh_top)
        self.bookmarksChanged.connect(self._refresh_top)

    def _load(self, name, default):
        try:
            return json.loads((self._dir / name).read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return default

    def _save(self, name, data):
        # 0600 como permissions.json: histórico, favoritos e sessão só para o próprio usuário
        # history.json usa JSON compacto para reduzir tempo de serialização e leitura em listas grandes
        if name == "history.json":
            text = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
        else:
            text = json.dumps(data, ensure_ascii=False, indent=1)
        write_private(self._dir / name, text)

    def _save_later(self, name):
        # Favoritos: 1,5 s. Histórico (o arquivo inteiro a cada página visitada): junta as visitas
        # de 10 s numa gravação só, poupando o disco. Ao sair, tudo é gravado na hora (flush).
        self._pending_saves.add(name)
        interval = 10000 if self._pending_saves == {"history.json"} else 1500
        if not self._save_timer.isActive() or interval < self._save_timer.remainingTime():
            self._save_timer.start(interval)

    @Slot()
    def flush(self):
        """Grava o que estava adiado (também ao sair do Konstela)."""
        self._save_timer.stop()
        files = {"history.json": lambda: self._history, "bookmarks.json": lambda: self._bookmarks}
        for name in sorted(self._pending_saves):
            self._save(name, files[name]())
        self._pending_saves.clear()

    def _save_settings(self):
        self._save("settings.json", self._settings)

    # ---- favoritos e pastas
    @staticmethod
    def _clean_folders(raw):
        if not isinstance(raw, list):
            return []
        out, seen = [], set()
        for f in raw:
            if not isinstance(f, dict):
                continue
            fid = str(f.get("id") or "").strip()[:120]
            name = str(f.get("name") or "").strip()[:120]
            parent = str(f.get("parent") or "").strip()[:120]
            if not fid or not name or fid in seen:
                continue
            seen.add(fid)
            out.append({"id": fid, "name": name, "parent": parent if parent != fid else ""})
        by_id = {f["id"]: f for f in out}
        # Quebra ciclos ou referências a pais inexistentes
        for f in out:
            if f["parent"] not in by_id:
                f["parent"] = ""
                continue
            cur, trail = f["parent"], {f["id"]}
            while cur:
                if cur in trail:
                    f["parent"] = ""
                    break
                trail.add(cur)
                cur = by_id[cur]["parent"] if cur in by_id else ""
        return out

    def _rebuild_bookmark_index(self):
        self._bookmark_urls = {b["url"] for b in self._bookmarks if isinstance(b, dict) and b.get("url")}
        self._folder_map = {f["id"]: f for f in self._settings.get("bookmarkFolders", [])}

    def _valid_folder_id(self, fid):
        return fid if isinstance(fid, str) and fid in self._folder_map else ""

    @Property("QVariantList", notify=bookmarksChanged)
    def bookmarks(self):
        return self._bookmarks

    @Property(int, notify=bookmarksChanged)
    def bookmarkRevision(self):
        return self._bookmark_rev

    @Property(int, notify=foldersChanged)
    def folderRevision(self):
        return self._folder_rev

    @Property(int, notify=bookmarksChanged)
    def bookmarkCount(self):
        return len(self._bookmarks)

    @Slot(str, result=bool)
    def isBookmarked(self, url):
        return url in self._bookmark_urls

    @Slot(str, result=str)
    def bookmarkFolder(self, url):
        for b in self._bookmarks:
            if b["url"] == url:
                return self._valid_folder_id(b.get("folder", ""))
        return ""

    @Slot(str, result=str)
    def bookmarkTitle(self, url):
        for b in self._bookmarks:
            if b["url"] == url:
                return b.get("title", "")
        return ""

    def _emit_bookmarks(self, emit_history=False):
        self._rebuild_bookmark_index()
        self._bookmark_rev += 1
        self._save("bookmarks.json", self._bookmarks)
        self.bookmarksChanged.emit()
        if emit_history:
            self.historyChanged.emit()

    @Slot(str, str, str, str)
    def addBookmarkToFolder(self, url, title, icon, folder_id):
        if not url or url == "about:blank":
            return
        if QUrl(url).scheme().lower() in ("javascript", "vbscript", "data"):
            return
        fid = self._valid_folder_id(folder_id)
        for i, b in enumerate(self._bookmarks):
            if b["url"] == url:
                nb = dict(b)
                if title:
                    nb["title"] = title
                if icon:
                    di = self.durable_icon(icon)
                    if di:
                        nb["icon"] = di
                if fid:
                    nb["folder"] = fid
                else:
                    nb.pop("folder", None)
                self._bookmarks = self._bookmarks[:i] + [nb] + self._bookmarks[i + 1:]
                self._emit_bookmarks()
                return
        entry = {"url": url, "title": title or url, "icon": self.durable_icon(icon)}
        if fid:
            entry["folder"] = fid
        self._bookmarks = self._bookmarks + [entry]
        self._emit_bookmarks(emit_history=True)

    @Slot(str, str)
    def updateBookmarkTitle(self, url, title):
        clean = (title or "").strip()[:1000]
        if not clean:
            return
        for i, b in enumerate(self._bookmarks):
            if b["url"] == url:
                if b.get("title") == clean:
                    return
                nb = dict(b, title=clean)
                self._bookmarks = self._bookmarks[:i] + [nb] + self._bookmarks[i + 1:]
                self._emit_bookmarks()
                return

    @Slot(str, str, result=bool)
    def moveBookmarkToFolder(self, url, folder_id):
        fid = self._valid_folder_id(folder_id)
        for i, b in enumerate(self._bookmarks):
            if b["url"] == url:
                cur = self._valid_folder_id(b.get("folder", ""))
                if cur == fid:
                    return True
                nb = dict(b)
                if fid:
                    nb["folder"] = fid
                else:
                    nb.pop("folder", None)
                self._bookmarks = self._bookmarks[:i] + [nb] + self._bookmarks[i + 1:]
                self._emit_bookmarks()
                return True
        return False

    @Slot(str)
    def removeBookmark(self, url):
        if url not in self._bookmark_urls:
            return
        self._bookmarks = [b for b in self._bookmarks if b["url"] != url]
        self._emit_bookmarks(emit_history=True)

    @Slot("QStringList", str)
    def setBookmarkOrderInFolder(self, urls, folder_id):
        """Reordena apenas os favoritos dentro de `folder_id`, mantendo os de outras pastas."""
        fid = self._valid_folder_id(folder_id)
        pos = {u: i for i, u in enumerate(urls)}
        slots = [i for i, b in enumerate(self._bookmarks) if self._valid_folder_id(b.get("folder", "")) == fid]
        if len(slots) < 2:
            return
        items = [self._bookmarks[i] for i in slots]
        ordered = sorted(items, key=lambda b: (pos.get(b["url"], len(pos)), 0))
        if [b["url"] for b in ordered] == [b["url"] for b in items]:
            return
        new = list(self._bookmarks)
        for slot, item in zip(slots, ordered):
            new[slot] = item
        self._bookmarks = new
        self._emit_bookmarks()

    @Slot(str, str, result=str)
    def createBookmarkFolder(self, name, parent_id=""):
        clean = (name or "").strip()[:120]
        if not clean:
            return ""
        pid = self._valid_folder_id(parent_id)
        fid = f"f_{int(time.time() * 1000)}_{secrets.token_hex(3)}"
        self._settings["bookmarkFolders"] = self._settings["bookmarkFolders"] + [{"id": fid, "name": clean, "parent": pid}]
        self._rebuild_bookmark_index()
        self._folder_rev += 1
        self._save_settings()
        self.foldersChanged.emit()
        return fid

    @Slot(str, str, result=bool)
    def renameBookmarkFolder(self, folder_id, new_name):
        clean = (new_name or "").strip()[:120]
        if not clean or folder_id not in self._folder_map:
            return False
        folders = self._settings["bookmarkFolders"]
        for i, f in enumerate(folders):
            if f["id"] == folder_id:
                if f["name"] == clean:
                    return True
                self._settings["bookmarkFolders"] = folders[:i] + [dict(f, name=clean)] + folders[i + 1:]
                self._rebuild_bookmark_index()
                self._folder_rev += 1
                self._save_settings()
                self.foldersChanged.emit()
                return True
        return False

    @Slot(str, bool)
    def deleteBookmarkFolder(self, folder_id, delete_contents=False):
        if folder_id not in self._folder_map:
            return
        folders = self._settings["bookmarkFolders"]
        target_parent = self._folder_map[folder_id].get("parent", "")
        if delete_contents:
            children = {}
            for f in folders:
                children.setdefault(f.get("parent", ""), []).append(f["id"])
            remove_ids, stack = set(), [folder_id]
            while stack:
                cur = stack.pop()
                if cur in remove_ids:
                    continue
                remove_ids.add(cur)
                stack.extend(children.get(cur, []))
            self._settings["bookmarkFolders"] = [f for f in folders if f["id"] not in remove_ids]
            new_bm = [b for b in self._bookmarks if self._valid_folder_id(b.get("folder", "")) not in remove_ids]
            bm_changed = len(new_bm) != len(self._bookmarks)
            self._bookmarks = new_bm
        else:
            new_folders = []
            for f in folders:
                if f["id"] == folder_id:
                    continue
                if f.get("parent", "") == folder_id:
                    new_folders.append(dict(f, parent=target_parent))
                else:
                    new_folders.append(f)
            self._settings["bookmarkFolders"] = new_folders
            bm_changed = False
            new_bm = []
            for b in self._bookmarks:
                if b.get("folder") == folder_id:
                    nb = dict(b)
                    if target_parent:
                        nb["folder"] = target_parent
                    else:
                        nb.pop("folder", None)
                    new_bm.append(nb)
                    bm_changed = True
                else:
                    new_bm.append(b)
            self._bookmarks = new_bm
        self._rebuild_bookmark_index()
        self._folder_rev += 1
        self._save_settings()
        if bm_changed:
            self._bookmark_rev += 1
            self._save("bookmarks.json", self._bookmarks)
            self.bookmarksChanged.emit()
            if delete_contents:
                self.historyChanged.emit()
        self.foldersChanged.emit()

    @Slot(result="QVariantList")
    def allFolders(self):
        """Todas as pastas em ordem hierárquica, com profundidade (depth) para menus e seletores."""
        by_parent = {}
        for f in self._settings.get("bookmarkFolders", []):
            pid = self._valid_folder_id(f.get("parent", ""))
            by_parent.setdefault(pid, []).append(f)
        out = []

        def walk(pid, depth):
            for f in by_parent.get(pid, []):
                out.append({"id": f["id"], "name": f["name"], "parent": pid, "depth": depth})
                walk(f["id"], depth + 1)

        walk("", 0)
        return out

    @Slot(str, result="QVariantMap")
    def homeFolderView(self, folder_id):
        """Visão de uma pasta para a página inicial (cálculo único em Python para alta performance)."""
        fid = self._valid_folder_id(folder_id)
        crumbs, cur, seen = [], fid, set()
        while cur and cur not in seen and cur in self._folder_map:
            seen.add(cur)
            f = self._folder_map[cur]
            crumbs.append({"id": f["id"], "name": f["name"]})
            cur = self._valid_folder_id(f.get("parent", ""))
        crumbs.reverse()
        breadcrumbs = [{"id": "", "name": "Favoritos"}] + crumbs

        bm_counts, sub_counts = {}, {}
        for f in self._settings.get("bookmarkFolders", []):
            p = self._valid_folder_id(f.get("parent", ""))
            sub_counts[p] = sub_counts.get(p, 0) + 1
        view_bms = []
        for b in self._bookmarks:
            bf = self._valid_folder_id(b.get("folder", ""))
            bm_counts[bf] = bm_counts.get(bf, 0) + 1
            if bf == fid:
                host = strip_scheme(b["url"]).split("/")[0]
                view_bms.append({
                    "url": b["url"],
                    "title": b.get("title") or host,
                    "icon": b.get("icon", ""),
                    "folder": bf,
                    "host": host[4:] if host.startswith("www.") else host,
                })

        view_folders = []
        for f in self._settings.get("bookmarkFolders", []):
            if self._valid_folder_id(f.get("parent", "")) == fid:
                bc = bm_counts.get(f["id"], 0)
                sc = sub_counts.get(f["id"], 0)
                view_folders.append({
                    "id": f["id"],
                    "name": f["name"],
                    "parent": fid,
                    "bookmarkCount": bc,
                    "subfolderCount": sc,
                    "totalCount": bc + sc,
                })

        return {
            "folderId": fid,
            "breadcrumbs": breadcrumbs,
            "folders": view_folders,
            "bookmarks": view_bms,
            "totalBookmarks": len(self._bookmarks),
            "totalFolders": len(self._settings.get("bookmarkFolders", [])),
        }

    @Slot(str, "QStringList", result="QVariantList")
    def sidebarBookmarkTree(self, query, collapsed_ids):
        """Árvore achatada de pastas e favoritos para o ListView virtualizado do painel lateral."""
        q = (query or "").strip().lower()
        collapsed = set(collapsed_ids or [])
        folders = self._settings.get("bookmarkFolders", [])
        sub_map = {}
        for f in folders:
            pid = self._valid_folder_id(f.get("parent", ""))
            sub_map.setdefault(pid, []).append(f)
        bm_map = {}
        for b in self._bookmarks:
            fid = self._valid_folder_id(b.get("folder", ""))
            bm_map.setdefault(fid, []).append(b)

        # Contagem recursiva de favoritos por pasta (memoizada)
        count_cache = {}

        def total_in(fid):
            if fid in count_cache:
                return count_cache[fid]
            n = len(bm_map.get(fid, []))
            for sf in sub_map.get(fid, []):
                n += total_in(sf["id"])
            count_cache[fid] = n
            return n

        if q:
            match_cache = {}

            def matches_folder(fid):
                if fid in match_cache:
                    return match_cache[fid]
                f = self._folder_map.get(fid)
                hit = bool(f and q in f["name"].lower())
                if not hit:
                    for b in bm_map.get(fid, []):
                        if q in b["url"].lower() or q in str(b.get("title") or "").lower():
                            hit = True
                            break
                if not hit:
                    for sf in sub_map.get(fid, []):
                        if matches_folder(sf["id"]):
                            hit = True
                            break
                match_cache[fid] = hit
                return hit

        out = []

        def walk(pid, depth):
            for f in sub_map.get(pid, []):
                if q and not matches_folder(f["id"]):
                    continue
                fname_hit = bool(q and q in f["name"].lower())
                expanded = True if q else (f["id"] not in collapsed)
                out.append({
                    "isFolder": True,
                    "id": f["id"],
                    "name": f["name"],
                    "parent": pid,
                    "depth": depth,
                    "count": total_in(f["id"]),
                    "expanded": expanded,
                })
                if expanded:
                    walk(f["id"], depth + 1)
                    for b in bm_map.get(f["id"], []):
                        if not q or fname_hit or q in b["url"].lower() or q in str(b.get("title") or "").lower():
                            out.append({
                                "isFolder": False,
                                "url": b["url"],
                                "title": b.get("title") or b["url"],
                                "icon": b.get("icon", ""),
                                "folder": f["id"],
                                "depth": depth + 1,
                            })

        walk("", 0)
        for b in bm_map.get("", []):
            if not q or q in b["url"].lower() or q in str(b.get("title") or "").lower():
                out.append({
                    "isFolder": False,
                    "url": b["url"],
                    "title": b.get("title") or b["url"],
                    "icon": b.get("icon", ""),
                    "folder": "",
                    "depth": 0,
                })
        return out

    # ---- histórico
    @Property("QVariantList", notify=historyChanged)
    def history(self):
        return self._history

    @Slot(str, str, str)
    def addHistory(self, url, title, icon):
        if not url.startswith(("http://", "https://")):
            return
        old = next((h for h in self._history if h["url"] == url), None)
        rest = [h for h in self._history if h["url"] != url]
        entry = {
            "url": url,
            "title": title or url,
            "icon": self.durable_icon(icon) or (old or {}).get("icon", ""),
            "time": int(time.time()),
            "visits": (old or {}).get("visits", 0) + 1,
        }
        self._history = ([entry] + rest)[:HISTORY_LIMIT]
        self._save_later("history.json")
        self.historyChanged.emit()

    @Slot(str, str)
    def updateIcon(self, url, icon):
        """O favicon chega depois do carregamento; atualiza histórico e favoritos."""
        icon = self.durable_icon(icon)
        if not icon:
            return
        changed = False
        for lst, name, sig in ((self._history, "history.json", self.historyChanged),
                               (self._bookmarks, "bookmarks.json", self.bookmarksChanged)):
            hit = False
            for item in lst:
                if item["url"] == url and item.get("icon") != icon:
                    item["icon"] = icon
                    hit = True
            if hit:
                self._save_later(name)
                sig.emit()
                changed = True
        return changed

    @Slot(str, result=str)
    def iconFor(self, url):
        """Ícone durável guardado para um endereço (histórico ou favoritos), ou "". Usado pela aba
        descartada no lugar do provedor image://favicon do QtWebEngine, que pode derrubar o app."""
        for lst in (self._history, self._bookmarks):
            for item in lst:
                if item.get("url") == url and item.get("icon"):
                    return item["icon"]
        return ""

    @Property("QVariantList", constant=True)
    def uploadRoots(self):
        """Pastas onde o seletor de upload pode buscar arquivos. Calculado em tempo de execução: no
        modo isolado, as pastas não montadas nem existem aqui, então a lista reflete exatamente o que
        o renderizador consegue ler (as mesmas pastas que o sandbox expõe)."""
        dirs = (("Downloads", QStandardPaths.DownloadLocation, "folder-download"),
                ("Documentos", QStandardPaths.DocumentsLocation, "folder-documents"),
                ("Imagens", QStandardPaths.PicturesLocation, "folder-pictures"),
                ("Vídeos", QStandardPaths.MoviesLocation, "folder-videos"),
                ("Música", QStandardPaths.MusicLocation, "folder-music"),
                ("Área de trabalho", QStandardPaths.DesktopLocation, "user-desktop"))
        out = []
        for name, loc, icon in dirs:
            p = QStandardPaths.writableLocation(loc)
            if p and os.path.isdir(p):
                out.append({"name": name, "path": p, "url": QUrl.fromLocalFile(p).toString(), "icon": icon})
        return out

    @Slot(str, result=str)
    def fileUrl(self, path):
        return QUrl.fromLocalFile(path).toString()

    @Slot(str, result=str)
    def localPath(self, url):
        return QUrl(url).toLocalFile()

    @Slot(str, result=bool)
    def isReadableFile(self, url_or_path):
        """Indica se um caminho ou URL file:// existe e pode ser lido neste ambiente (útil no modo isolado)."""
        raw = str(url_or_path or "").strip()
        if not raw:
            return False
        p = QUrl(raw).toLocalFile() if raw.startswith("file:") else raw
        return bool(p) and os.path.isfile(p) and os.access(p, os.R_OK)

    @Property(int, notify=historyChanged)
    def historyCount(self):
        return len(self._history)

    @Slot(str, int, result="QVariantList")
    def historyView(self, query, limit):
        """Histórico filtrado (endereço ou título contém o termo), os `limit` mais recentes.
        Cópia para o QML (ver downloadHistoryList)."""
        q = (query or "").lower()
        out = []
        for h in self._history:
            if not q or q in h["url"].lower() or q in str(h.get("title") or "").lower():
                out.append(h)
                if len(out) >= limit:
                    break
        return out

    @Property("QVariantList", notify=topSitesChanged)
    def topSites(self):
        if self._top is None:
            self._top = self._compute_top()
        return self._top

    def _invalidate_ranked(self):
        self._ranked_cache = None

    def _refresh_top(self):
        # Avisa a página inicial só quando a lista muda: agrupa rajadas (visita + título + ícone)
        if self._top is None:
            return                              # ninguém leu ainda
        self._top_timer.start()

    def _do_refresh_top(self):
        if self._top is None:
            return
        new = self._compute_top()
        if new != self._top:
            self._top = new
            self.topSitesChanged.emit()

    def _compute_top(self):
        """Sites mais visitados (um por domínio), sem os fixados e sem os escondidos."""
        hidden = set(self._settings["hiddenTopSites"])
        pinned = {strip_scheme(b["url"]).split("/")[0] for b in self._bookmarks}
        seen, out = set(), []
        for h in sorted(self._history, key=lambda h: (h.get("visits", 1), h.get("time", 0)), reverse=True):
            host = strip_scheme(h["url"]).split("/")[0]
            if host in seen or host in pinned or host in hidden:
                continue
            seen.add(host)
            out.append({**h, "host": host[4:] if host.startswith("www.") else host})
            if len(out) >= 12:
                break
        return out

    @Slot(str)
    def hideTopSite(self, url):
        host = strip_scheme(url).split("/")[0]
        if host not in self._settings["hiddenTopSites"]:
            self._settings["hiddenTopSites"].append(host)
            self._save_settings()
            self.historyChanged.emit()

    @Slot(str)
    def removeHistory(self, url):
        self._history = [h for h in self._history if h["url"] != url]
        self._save("history.json", self._history)
        self.historyChanged.emit()

    @Slot()
    def clearHistory(self):
        self._history = []
        self._save("history.json", self._history)
        self.historyChanged.emit()
        self.clearDownloadHistory(0)

    @Slot(float)
    def clearHistorySince(self, since):
        """Apaga o histórico visitado a partir de `since` (segundos epoch; 0 = tudo)."""
        self._history = [h for h in self._history if since > 0 and h.get("time", 0) < since]
        self._save("history.json", self._history)
        self.historyChanged.emit()
        self.clearDownloadHistory(since)

    # ---- histórico de downloads (só os concluídos fora da aba anônima; os arquivos ficam)
    # No QML, cada item lido de uma lista-propriedade relê a propriedade inteira (referência do
    # Qt 6): percorrer N itens custaria N leituras. Laços usam os slots abaixo, que entregam cópia.
    @Property("QVariantList", notify=downloadHistoryChanged)
    def downloadHistory(self):
        return self.downloadHistoryList()

    @Property(int, notify=downloadHistoryChanged)
    def downloadHistoryCount(self):
        return len(self._downloads)

    @Slot(result="QVariantList")
    def downloadHistoryList(self):
        out = []
        for d in self._downloads:
            e = dict(d)
            e["exists"] = os.path.isfile(d["path"])
            e["icon"] = _MIME_DB.mimeTypeForFile(d["path"], QMimeDatabase.MatchMode.MatchExtension).iconName()
            out.append(e)
        return out

    @Slot("QVariantMap")
    def addDownloadRecord(self, rec):
        path = str(rec.get("path") or "")
        if not path or not os.path.isabs(path):
            return
        url = str(rec.get("url") or "")
        if not url.startswith(("http://", "https://", "ftp://")):
            url = ""                              # data:/blob: podem ser enormes ou ter conteúdo
        entry = {
            "id": "%x%04x" % (int(time.time() * 1000), secrets.randbelow(0x10000)),
            "name": os.path.basename(path),
            "path": path,
            "url": url[:2048],
            "size": max(0, int(rec.get("size") or 0)),
            "started": int(rec.get("started") or 0) or int(time.time()),
            "time": int(time.time()),
        }
        self._downloads = ([entry] + [d for d in self._downloads if d["path"] != path])[:500]
        self._save("downloads.json", self._downloads)
        self.downloadHistoryChanged.emit()

    @Slot(str)
    def removeDownloadRecord(self, rid):
        self._downloads = [d for d in self._downloads if d.get("id") != rid]
        self._save("downloads.json", self._downloads)
        self.downloadHistoryChanged.emit()

    @Slot(float)
    def clearDownloadHistory(self, since=0):
        """Esquece os downloads concluídos a partir de `since` (0 = todos). Não apaga os arquivos."""
        self._downloads = [d for d in self._downloads if since > 0 and d.get("time", 0) < since]
        self._save("downloads.json", self._downloads)
        self.downloadHistoryChanged.emit()

    @Slot(str)
    def openDownloadedFile(self, path):
        """Abre o arquivo baixado no aplicativo padrão (nunca executa: programas e .desktop só pela pasta)."""
        p = os.path.realpath(path)
        if not any(p == d["path"] or p == os.path.realpath(d["path"]) for d in self._downloads):
            return
        if not os.path.isfile(p) or os.access(p, os.X_OK) or p.lower().endswith((".desktop", ".appimage", ".sh", ".run", ".exe", ".msi", ".bat")):
            self.openFolder(os.path.dirname(p))
            return
        open_externally(QUrl.fromLocalFile(p).toString())

    @Property("QVariantMap", notify=prefsChanged)
    def clearOnExit(self):
        return self._settings["clearOnExit"]

    @Slot("QVariantMap")
    def setClearOnExit(self, opts):
        self._settings["clearOnExit"] = {k: bool(opts.get(k, False))
                                         for k in ("enabled", "history", "cookies", "cache", "siteData")}
        self._save_settings()
        self.prefsChanged.emit()

    def _ranked(self):
        """Favoritos primeiro, depois histórico por número de visitas e recência (com cache)."""
        if self._ranked_cache is None:
            hist = sorted(self._history, key=lambda h: (h.get("visits", 1), h.get("time", 0)), reverse=True)
            self._ranked_cache = self._bookmarks + hist
        return self._ranked_cache

    @Slot(str, result=str)
    def complete(self, typed):
        """Autocompletar em linha: devolve o texto completo (ex.: 'wha' → 'whatsapp.com')."""
        if not typed or any(ch.isspace() for ch in typed) or "://" in typed:
            return ""
        p = typed
        pl = p.lower()
        for item in self._ranked():
            rest = strip_scheme(item["url"])
            forms = [rest[4:], rest] if rest.startswith("www.") else [rest]
            for form in forms:
                if form.lower().startswith(pl):
                    host = form.split("/")[0]
                    if len(pl) < len(host):
                        return p + host[len(p):]
                    full = form.rstrip("/")
                    if len(pl) < len(full):
                        return p + full[len(p):]
        return ""

    @Slot(str, result="QVariantList")
    def suggest(self, text):
        t = text.strip().lower()
        if not t:
            return []
        seen, out = set(), []
        for item in self._ranked():
            if item["url"] in seen:
                continue
            if t in item["url"].lower() or t in item.get("title", "").lower():
                seen.add(item["url"])
                out.append({**item, "bookmarked": self.isBookmarked(item["url"])})
            if len(out) >= 7:
                break
        return out

    # ---- ícones dos buscadores (favicon do site, baixado uma vez e guardado no cache)
    engineIconsChanged = Signal()
    _iconFetched = Signal()

    @Property(int, notify=engineIconsChanged)
    def engineIconRevision(self):
        return getattr(self, "_icon_rev", 0)

    @Slot(str, result=str)
    def engineIcon(self, engine_id):
        e = self._engine(engine_id)
        if not e:
            return ""
        host = (QUrl(e["url"].replace("%s", "x")).host() or "").lower()
        if not host:
            return ""
        folder = Path(QStandardPaths.writableLocation(QStandardPaths.CacheLocation)) / "engine-icons"
        path = folder / f"{host}.png"
        if path.exists():
            return QUrl.fromLocalFile(str(path)).toString()
        if not hasattr(self, "_icon_tried"):
            self._icon_tried = set()
            self._iconFetched.connect(self._bump_icons, Qt.QueuedConnection)
        if host in self._icon_tried:
            return ""
        self._icon_tried.add(host)

        def fetch():
            for url in (f"https://{host}/favicon.ico", f"https://{host}/favicon.png"):
                try:
                    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
                    with urllib.request.urlopen(req, timeout=8) as r:
                        data = r.read(512 * 1024)
                    img = QImage()
                    if img.loadFromData(data) and not img.isNull():
                        folder.mkdir(parents=True, exist_ok=True)
                        img.scaled(64, 64, Qt.KeepAspectRatio, Qt.SmoothTransformation).save(str(path), "PNG")
                        self._iconFetched.emit()
                        return
                except Exception:          # noqa: BLE001 — sem ícone: fica a letra
                    continue

        threading.Thread(target=fetch, daemon=True).start()
        return ""

    @Slot()
    def _bump_icons(self):
        self._icon_rev = getattr(self, "_icon_rev", 0) + 1
        self.engineIconsChanged.emit()

    # ---- buscadores
    @Property(int, notify=enginesChanged)
    def engineRevision(self):
        return self._engine_rev

    @Property("QVariantList", notify=enginesChanged)
    def engines(self):
        return self._settings["engines"]

    @Property(str, notify=enginesChanged)
    def defaultEngine(self):
        ids = [e["id"] for e in self._settings["engines"]]
        d = self._settings["defaultEngine"]
        return d if d in ids else (ids[0] if ids else "")

    def _engine(self, engine_id):
        for e in self._settings["engines"]:
            if e["id"] == engine_id:
                return e
        return next((e for e in self._settings["engines"] if e["id"] == self.defaultEngine), None)

    @Slot(str, result="QVariantMap")
    def engine(self, engine_id):
        return self._engine(engine_id) or {}

    def _emit_engines(self):
        self._engine_rev += 1
        self._save_settings()
        self.enginesChanged.emit()

    @Slot(str)
    def setDefaultEngine(self, engine_id):
        self._settings["defaultEngine"] = engine_id
        self._emit_engines()

    def _validate(self, name, keyword, url, ignore_id=""):
        if not name.strip():
            return "Dê um nome ao buscador."
        if "%s" not in url or not url.startswith(("http://", "https://")):
            return "A URL precisa começar com http(s):// e conter %s no lugar do termo."
        kw = keyword.strip()
        if " " in kw:
            return "A palavra-chave não pode ter espaços."
        if kw and any(e["keyword"] == kw and e["id"] != ignore_id for e in self._settings["engines"]):
            return f"A palavra-chave “{kw}” já está em uso."
        return ""

    @Slot(str, str, str, result=str)
    def addEngine(self, name, keyword, url):
        err = self._validate(name, keyword, url)
        if err:
            return err
        self._settings["engines"].append({
            "id": uuid.uuid4().hex[:8], "name": name.strip(),
            "keyword": keyword.strip(), "url": url.strip()})
        self._emit_engines()
        return ""

    @Slot(str, str, str, str, result=str)
    def updateEngine(self, engine_id, name, keyword, url):
        err = self._validate(name, keyword, url, engine_id)
        if err:
            return err
        for e in self._settings["engines"]:
            if e["id"] == engine_id:
                e.update(name=name.strip(), keyword=keyword.strip(), url=url.strip())
        self._emit_engines()
        return ""

    @Slot(str)
    def removeEngine(self, engine_id):
        if len(self._settings["engines"]) <= 1:
            return
        self._settings["engines"] = [e for e in self._settings["engines"] if e["id"] != engine_id]
        self._emit_engines()

    @Slot()
    def resetEngines(self):
        self._settings["engines"] = [dict(e) for e in DEFAULT_ENGINES]
        self._settings["defaultEngine"] = "ddg"
        self._emit_engines()

    @Slot(str, str, result=str)
    def searchUrl(self, text, engine_id):
        e = self._engine(engine_id)
        q = QUrl.toPercentEncoding(text.strip()).data().decode()
        return e["url"].replace("%s", q) if e else "about:blank"

    @Slot(str, str, result=str)
    def resolveSearchUrl(self, query, engine_hint=""):
        q = (query or "").strip()
        if not q:
            return "about:blank"
        hint = (engine_hint or "").strip().lower()
        chosen = ""
        if hint:
            for e in self._settings["engines"]:
                eid = str(e.get("id") or "").lower()
                kw = str(e.get("keyword") or "").lower()
                name = str(e.get("name") or "").lower()
                if hint in (eid, kw, name) or (len(hint) >= 3 and hint in name):
                    chosen = e["id"]
                    break
            if not chosen:
                aliases = {"duckduckgo": "ddg", "duck": "ddg", "wikipedia": "wikipedia", "wiki": "wikipedia"}
                alt = aliases.get(hint)
                if alt and any(e.get("id") == alt for e in self._settings["engines"]):
                    chosen = alt
        return self.searchUrl(q, chosen or self.defaultEngine)

    @Slot(str, result="QVariantMap")
    def keywordEngine(self, text):
        """'yt gatos' → buscador do YouTube e termo 'gatos'."""
        head, _, rest = text.strip().partition(" ")
        for e in self._settings["engines"]:
            if e["keyword"] and e["keyword"] == head and rest.strip():
                return {"engine": e["id"], "name": e["name"], "query": rest.strip()}
        return {}

    # ---- sugestões de pesquisa do buscador em uso
    @Property(bool, notify=prefsChanged)
    def searchSuggestions(self):
        return self._settings["searchSuggestions"] is True

    @Slot(bool)
    def setSearchSuggestions(self, on):
        self._settings["searchSuggestions"] = bool(on)
        self._save_settings()
        self.prefsChanged.emit()

    def _suggest_template(self, engine):
        host = QUrl(engine.get("url", "").replace("%s", "x")).host().lower()
        for key, url in SUGGEST_URLS.items():
            if host == key or host.endswith("." + key) or (key.endswith(".") and (host.startswith(key) or ("." + key) in host)):
                return url.replace("{host}", host)
        return ""

    @Slot(str, result=bool)
    def hasSuggestions(self, engine_id):
        e = self._engine(engine_id)
        return bool(e and self._suggest_template(e))

    @Slot(str, str)
    def requestSuggestions(self, engine_id, text):
        """Pede sugestões ao buscador; a resposta chega por suggestionsReady. Um pedido novo
        cancela o anterior, e respostas recentes vêm do cache, sem ir à rede."""
        q = text.strip()
        if not self.searchSuggestions or not q or len(q) > 100 or self.looksLikeUrl(q):
            return
        e = self._engine(engine_id)
        template = self._suggest_template(e) if e else ""
        if not template:
            return
        key = (e["id"], q.lower())
        if key in self._suggest_cache:
            self.suggestionsReady.emit(engine_id, text, self._suggest_cache[key])
            return
        if self._suggest_reply is not None:
            self._suggest_reply.abort()
        if self._nam is None:
            self._nam = QNetworkAccessManager(self)
            self._nam.setCookieJar(NoCookieJar(self._nam))
        req = QNetworkRequest(QUrl(template.replace("%s", QUrl.toPercentEncoding(q).data().decode())))
        req.setHeader(QNetworkRequest.KnownHeaders.UserAgentHeader, "Mozilla/5.0")
        req.setRawHeader(b"Accept", b"application/json")
        req.setAttribute(QNetworkRequest.Attribute.RedirectPolicyAttribute,
                         QNetworkRequest.RedirectPolicy.NoLessSafeRedirectPolicy)
        req.setTransferTimeout(2500)
        reply = self._nam.get(req)
        self._suggest_reply = reply

        def done():
            if self._suggest_reply is reply:
                self._suggest_reply = None
            reply.deleteLater()
            if reply.error() != QNetworkReply.NetworkError.NoError:
                return
            try:
                data = json.loads(bytes(reply.read(65536)).decode("utf-8", "replace"))
            except ValueError:
                return
            items = data[1] if isinstance(data, list) and len(data) > 1 and isinstance(data[1], list) else data
            out = []
            for s in items if isinstance(items, list) else []:
                if isinstance(s, str) and 0 < len(s.strip()) <= 200 and s.strip().lower() not in (x.lower() for x in out):
                    out.append(s.strip())
                if len(out) == 6:
                    break
            if len(self._suggest_cache) >= 200:
                self._suggest_cache.pop(next(iter(self._suggest_cache)))
            self._suggest_cache[key] = out
            self.suggestionsReady.emit(engine_id, text, out)
        reply.finished.connect(done)

    @Slot(str, result=bool)
    def isKeyword(self, word):
        return any(e["keyword"] and e["keyword"] == word for e in self._settings["engines"])

    @Slot(str, result=bool)
    def looksLikeUrl(self, text):
        t = text.strip()
        if not t or " " in t:
            return False
        return ("://" in t or t.startswith(("about:", "file:", "view-source:", "localhost"))
                or ("." in t and not t.endswith(".")))

    @Slot(str, result=str)
    def fixUrl(self, text):
        """Texto digitado → URL (endereço, palavra-chave de buscador ou busca padrão)."""
        t = text.strip()
        if not t:
            return "about:blank"
        # Caminho de arquivo local (digitado ou vindo de outro programa): /…, ~/… → file://
        if t.startswith(("/", "~/")) and not t.startswith("//"):
            return QUrl.fromLocalFile(os.path.expanduser(t)).toString()
        # Esquemas perigosos digitados na barra (javascript:, inclusive "javascript://…" com comentário,
        # vbscript:, data:): nunca navegar — vira busca. Evita self-XSS do tipo "cole isto na barra".
        if QUrl(t).scheme().lower() in ("javascript", "vbscript", "data"):
            return self.searchUrl(t, self.defaultEngine)
        kw = self.keywordEngine(t)
        if kw:
            return self.searchUrl(kw["query"], kw["engine"])
        if self.looksLikeUrl(t):
            return t if ("://" in t or t.startswith(("about:", "file:", "view-source:"))) else "https://" + t
        return self.searchUrl(t, self.defaultEngine)

    # ---- senhas: sites onde nunca salvar
    @Slot(str, result=bool)
    def isNeverSave(self, host):
        return host in self._settings["neverSave"]

    @Slot(str)
    def addNeverSave(self, host):
        if host and host not in self._settings["neverSave"]:
            self._settings["neverSave"].append(host)
            self._save_settings()

    # ---- preferências: bloqueador e modo escuro
    @Property(bool, notify=prefsChanged)
    def adblockEnabled(self):
        return self._settings["adblockEnabled"]

    @Slot(bool)
    def setAdblockEnabled(self, on):
        self._settings["adblockEnabled"] = bool(on)
        self._save_settings()
        self.prefsChanged.emit()

    @Property("QVariantList", notify=prefsChanged)
    def adblockAllow(self):
        return self._settings["adblockAllow"]

    # ---- listas do bloqueador e regras próprias
    adblockListsChanged = Signal()
    userRulesChanged = Signal()

    @Property("QVariantList", notify=adblockListsChanged)
    def adblockCatalog(self):
        return [{"id": i, "name": n, "description": d, "enabled": self._settings["adblockLists"].get(i, on)}
                for i, n, _, on, d in ADBLOCK_CATALOG]

    def enabled_lists(self):
        return [i for i, _, _, on, _ in ADBLOCK_CATALOG if self._settings["adblockLists"].get(i, on)]

    @Slot(str, bool)
    def setAdblockList(self, list_id, on):
        if list_id not in ADBLOCK_LISTS:
            return
        self._settings["adblockLists"][list_id] = bool(on)
        self._save_settings()
        self.adblockListsChanged.emit()

    @Property("QVariantList", constant=True)
    def secureDnsOptions(self):
        return [{"id": k, "name": v[0]} for k, v in SECURE_DNS.items()]

    @Property(str, notify=prefsChanged)
    def secureDns(self):
        return self._settings["secureDns"]

    @Slot(str, result=bool)
    def setSecureDns(self, mode):
        if mode not in SECURE_DNS:
            return False
        self._settings["secureDns"] = mode
        self._save_settings()
        self.prefsChanged.emit()
        return apply_secure_dns(mode)

    @Property("QVariantList", notify=userRulesChanged)
    def userRules(self):
        return list(self._settings["userRules"])

    @Slot(str, result=bool)
    def addUserRule(self, rule):
        rule = rule.strip()
        if not rule or len(rule) > 1024 or "\n" in rule or rule in self._settings["userRules"]:
            return False
        self._settings["userRules"].append(rule)
        self._save_settings()
        self.userRulesChanged.emit()
        return True

    @Slot(str, str, result=str)
    def addCosmeticRule(self, host, selector):
        """"Bloquear elemento": esconde o seletor sempre neste site. Devolve a regra criada ou ""."""
        host = (host or "").lower().strip(".")
        if not re.fullmatch(r"[a-z0-9.-]{1,253}", host) or not cosmetic_selector_ok(selector) \
                or any(x in selector for x in COSMETIC_UNSUPPORTED) or "\n" in selector or not selector.strip():
            return ""
        rule = f"{host}##{selector.strip()}"
        return rule if self.addUserRule(rule) or rule in self._settings["userRules"] else ""

    @Slot(str)
    def removeUserRule(self, rule):
        self._settings["userRules"] = [r for r in self._settings["userRules"] if r != rule]
        self._save_settings()
        self.userRulesChanged.emit()

    @Slot(str)
    def setUserRules(self, text):
        rules = []
        for r in text.splitlines():
            r = r.strip()
            if r and len(r) <= 1024 and r not in rules:
                rules.append(r)
        self._settings["userRules"] = rules[:5000]
        self._save_settings()
        self.userRulesChanged.emit()

    @Slot(str, result=bool)
    def isAdblockAllowed(self, host):
        allow = self._settings["adblockAllow"]
        parts = host.split(".")
        return any(".".join(parts[i:]) in allow for i in range(len(parts)))

    @Slot(str, bool)
    def setAdblockAllowed(self, host, allowed):
        allow = [h for h in self._settings["adblockAllow"] if h != host]
        if allowed:
            allow.append(host)
        self._settings["adblockAllow"] = allow
        self._save_settings()
        self.prefsChanged.emit()

    @Property(bool, notify=prefsChanged)
    def forceDark(self):
        return self._settings["forceDark"]

    @Slot(bool)
    def setForceDark(self, on):
        self._settings["forceDark"] = bool(on)
        self._save_settings()
        self.prefsChanged.emit()

    @Property(bool, notify=prefsChanged)
    def keplerEnabled(self):
        return self._settings.get("keplerEnabled", False) is True

    @Slot(bool)
    def setKeplerEnabled(self, on):
        self._settings["keplerEnabled"] = bool(on)
        self._save_settings()
        self.prefsChanged.emit()

    @Property(bool, notify=prefsChanged)
    def keplerHideDuringResearch(self):
        return self._settings.get("keplerHideDuringResearch", True) is True

    @Slot(bool)
    def setKeplerHideDuringResearch(self, on):
        self._settings["keplerHideDuringResearch"] = bool(on)
        self._save_settings()
        self.prefsChanged.emit()

    @Property(str, notify=prefsChanged)
    def keplerEngine(self):
        val = str(self._settings.get("keplerEngine") or "kepler").strip().lower()
        return val if val in ("kepler", "antigravity") else "kepler"

    @Slot(str)
    def setKeplerEngine(self, engine):
        val = str(engine or "kepler").strip().lower()
        if val not in ("kepler", "antigravity"):
            val = "kepler"
        if self._settings.get("keplerEngine") == val:
            return
        self._settings["keplerEngine"] = val
        self._save_settings()
        self.prefsChanged.emit()

    @Property(bool, notify=prefsChanged)
    def keplerInteractiveResearch(self):
        return self._settings.get("keplerInteractiveResearch", False) is True

    @Slot(bool)
    def setKeplerInteractiveResearch(self, on):
        val = bool(on)
        if self._settings.get("keplerInteractiveResearch", False) is val:
            return
        self._settings["keplerInteractiveResearch"] = val
        self._save_settings()
        self.prefsChanged.emit()

    @Property(bool, notify=prefsChanged)
    def keplerWakeWord(self):
        return self._settings.get("keplerWakeWord", False) is True

    @Slot(bool)
    def setKeplerWakeWord(self, on):
        val = bool(on)
        if self._settings.get("keplerWakeWord", False) is val:
            return
        self._settings["keplerWakeWord"] = val
        self._save_settings()
        self.prefsChanged.emit()

    # ---- isolamento (bubblewrap): lido pelo lançador (sandbox.py) no arranque. Trocar reinicia.
    @Property(bool, notify=prefsChanged)
    def sandbox(self):
        return self._settings.get("sandbox", True) is not False

    @Slot(bool)
    def setSandbox(self, on):
        self._settings["sandbox"] = bool(on)
        self._save_settings()
        self.prefsChanged.emit()

    # ---- confirmar antes de fechar uma janela com várias abas
    @Property(bool, notify=prefsChanged)
    def confirmCloseTabs(self):
        return self._settings.get("confirmCloseTabs", True) is not False

    @Slot(bool)
    def setConfirmCloseTabs(self, on):
        self._settings["confirmCloseTabs"] = bool(on)
        self._save_settings()
        self.prefsChanged.emit()

    # ---- abas verticais (lista de abas na lateral, no lugar da faixa de cima)
    @Property(bool, notify=prefsChanged)
    def verticalTabs(self):
        return self._settings.get("verticalTabs", False) is True

    @Slot(bool)
    def setVerticalTabs(self, on):
        self._settings["verticalTabs"] = bool(on)
        self._save_settings()
        self.prefsChanged.emit()

    # Painel lateral recolhido (só favicons); passar o mouse por cima expande temporariamente.
    @Property(bool, notify=prefsChanged)
    def verticalTabsCollapsed(self):
        return self._settings.get("verticalTabsCollapsed", False) is True

    @Slot(bool)
    def setVerticalTabsCollapsed(self, on):
        self._settings["verticalTabsCollapsed"] = bool(on)
        self._save_settings()
        self.prefsChanged.emit()

    # ---- onda de áudio atrás da barra de endereço (reage ao nível da saída de áudio da página)
    @Property(bool, notify=prefsChanged)
    def audioWaves(self):
        return self._settings.get("audioWaves", False) is True

    @Slot(bool)
    def setAudioWaves(self, on):
        self._settings["audioWaves"] = bool(on)
        self._save_settings()
        self.prefsChanged.emit()

    # Estilo da onda: 0 = linhas, 1 = gauss, 2 = partículas. Padrão gauss.
    @Property(int, notify=prefsChanged)
    def audioWaveStyle(self):
        v = int(self._settings.get("audioWaveStyle", 1))
        return v if 0 <= v <= 2 else 1

    @Slot(int)
    def setAudioWaveStyle(self, style):
        v = int(style)
        self._settings["audioWaveStyle"] = v if 0 <= v <= 2 else 1
        self._save_settings()
        self.prefsChanged.emit()

    # ---- desempenho: abas paradas em repouso
    # discardMinutes 0 = só tira abas da memória quando ela aperta de verdade (pressão/PSI), nunca por
    # relógio. Congelar (freezeMinutes) continua: pausa a CPU sem recarregar. Assim o navegador cuida
    # da memória sozinho sem derrubar a máquina e sem ficar recarregando abas à toa.
    RESOURCE_DEFAULTS = {"enabled": True, "freezeMinutes": 5, "discardMinutes": 0, "avoidAv1": True,
                         "compress": True, "gpuAcceleration": True, "hwVideoDecode": False}

    @Property("QVariantMap", notify=prefsChanged)
    def resourcePrefs(self):
        saved = self._settings.get("resources") if isinstance(self._settings.get("resources"), dict) else {}
        out = dict(self.RESOURCE_DEFAULTS)
        for k in ("enabled", "avoidAv1", "compress", "gpuAcceleration", "hwVideoDecode"):
            if isinstance(saved.get(k), bool):
                out[k] = saved[k]
        for k in ("freezeMinutes", "discardMinutes"):
            v = saved.get(k)
            if isinstance(v, (int, float)) and not isinstance(v, bool) and 0 <= v <= 24 * 60:
                out[k] = v
        return out

    @Slot(str, "QVariant")
    def setResourcePref(self, key, value):
        if key not in self.RESOURCE_DEFAULTS:
            return
        prefs = self.resourcePrefs
        prefs[key] = bool(value) if key in ("enabled", "avoidAv1", "compress", "gpuAcceleration", "hwVideoDecode") else max(0.0, min(24 * 60.0, float(value)))
        self._settings["resources"] = prefs
        self._save_settings()
        self.prefsChanged.emit()

    # ---- integração com o Plasma (todas ligadas por padrão)
    PLASMA_DEFAULTS = {"panelDownloads": True, "taskbarProgress": True, "recentDownloads": True,
                       "downloadOrigin": True, "activities": True, "krunnerTabs": True}

    @Property("QVariantMap", notify=prefsChanged)
    def plasmaPrefs(self):
        saved = self._settings.get("plasma") if isinstance(self._settings.get("plasma"), dict) else {}
        return {k: bool(saved.get(k, v)) for k, v in self.PLASMA_DEFAULTS.items()}

    def plasmaPref(self, key):
        return self.plasmaPrefs.get(key, False)

    @Slot(str, bool)
    def setPlasmaPref(self, key, on):
        if key not in self.PLASMA_DEFAULTS:
            return
        prefs = self.plasmaPrefs
        prefs[key] = bool(on)
        self._settings["plasma"] = prefs
        self._save_settings()
        self.prefsChanged.emit()

    # ---- utilidades
    @Slot(str)
    def openFolder(self, path):
        open_externally(QUrl.fromLocalFile(path).toString())

    @Slot(str, str, result=str)
    def pickSaveLocation(self, suggestedName, startDir):
        """Diálogo nativo "Salvar como": devolve o caminho absoluto escolhido, ou "" se cancelado.
        Modal e síncrono — pode ser chamado de dentro do onDownloadRequested para escolher o
        destino antes de aceitar o download."""
        base = startDir or QStandardPaths.writableLocation(QStandardPaths.DownloadLocation)
        start = os.path.join(base, suggestedName) if suggestedName else base
        path, _ = QFileDialog.getSaveFileName(None, "Salvar como", start)
        return path or ""

    @Slot(str)
    def openExternally(self, url):
        """Abre um link de protocolo externo (mailto:, ssh:…) no aplicativo padrão do sistema."""
        if QUrl(url).scheme().lower() in ("javascript", "data", "file", "qrc", "about", "chrome", "devtools", "view-source"):
            return
        open_externally(url)

    @Slot(str)
    def copyText(self, text):
        QGuiApplication.clipboard().setText(text)

    @Slot(result=str)
    def generatePassword(self):
        """Senha forte aleatória (20 caracteres, ao menos uma de cada classe), para cadastros."""
        import string
        classes = (string.ascii_lowercase, string.ascii_uppercase, string.digits, "!@#$%&*?-_=+")
        alphabet = "".join(classes)
        while True:
            pw = "".join(secrets.choice(alphabet) for _ in range(20))
            if all(any(c in cls for c in pw) for cls in classes):
                return pw

    @Slot(str)
    def copySecret(self, text):
        """Copia uma senha: o Klipper não guarda no histórico e a área de transferência é limpa em 30 s."""
        mime = QMimeData()
        mime.setText(text)
        mime.setData("x-kde-passwordManagerHint", b"secret")
        clipboard = QGuiApplication.clipboard()
        clipboard.setMimeData(mime)
        self._secret = text

        def clear():
            if self._secret is not None and clipboard.text() == self._secret:
                clipboard.clear()
            self._secret = None
        QTimer.singleShot(30_000, clear)
        if not getattr(self, "_quit_hooked", False):
            # Ao fechar o navegador, não deixa senha para trás (e evita que o Qt
            # tente liberar na saída um QMimeData criado pelo Python).
            QGuiApplication.instance().aboutToQuit.connect(clear)
            self._quit_hooked = True

    @Slot(result=str)
    def downloadDir(self):
        return QStandardPaths.writableLocation(QStandardPaths.DownloadLocation)


# --------------------------------------------------------------- senhas
class Passwords(QObject):
    """Senhas guardadas no KWallet (carteira de rede, pasta “Konstela”), cifradas pelo Konstela.

    Cada login (origem, usuário e senha) vira um JSON cifrado com AES-256-GCM, numa entrada
    de nome aleatório. A chave vem da senha mestra (scrypt) e só existe na memória enquanto
    as senhas estão desbloqueadas. Quem ler a carteira — outro programa, um backup, o
    KWalletManager — vê só dados embaralhados, sem nem saber de quais sites são.

    As chamadas D-Bus e o scrypt (lento de propósito) rodam numa thread própria.
    """

    FOLDER = "Konstela"
    META = "konstela-master"
    NEXT = "konstela-master-next"            # troca de senha mestra em andamento (recuperação)
    PREFIX = "k1-"
    AUTO_LOCK_MS = 15 * 60 * 1000           # bloqueia após 15 min sem uso
    SCRYPT = {"n": 2 ** 17, "r": 8, "p": 1}  # ~128 MiB, ~0,4 s por tentativa

    entriesChanged = Signal()
    stateChanged = Signal()
    credentialsReady = Signal(int, str, "QVariantList")   # id do pedido, host, [{user, password}]
    insecureFillBlocked = Signal(str)                     # host: senha salva p/ HTTPS, não preenchida em HTTP
    revealed = Signal(str, str, str, str)                 # host, user, senha, quem pediu
    saved = Signal(str, str)                              # host, user
    failed = Signal(str)
    unlockRequested = Signal()                            # o QML deve pedir a senha mestra
    unlockFailed = Signal(str)
    _post = Signal(object)

    def __init__(self, data_dir=None, secret=None):
        super().__init__()
        # Onde fica o armazém local cifrado (secrets.kdb).
        self._data_dir = Path(data_dir) if data_dir else None
        # Chave do armazém (guardada no KWallet). No modo isolado ela chega já lida por main(), que
        # drena e FECHA o fd herdado como PRIMEIRA ação do processo — antes de o motor criar qualquer
        # processo auxiliar que pudesse herdar o fd (com a chave no pipe) ou a env KONSTELA_SECRET_FD.
        # Sem isolamento, a leitura do KWallet fica para a thread de trabalho (ensure_store_key), para
        # não travar a interface no arranque.
        self._secret = secret
        self._secret_pending = False
        if secret is None:
            # Defesa: se por algum caminho main() não pré-leu o segredo, drena e fecha aqui.
            fd = os.environ.pop("KONSTELA_SECRET_FD", None)   # pop: não vaza para processos filhos
            if fd is not None:
                try:
                    self._secret = read_secret_fd(int(fd))
                except (ValueError, OSError):
                    self._secret = None
            elif os.environ.get("KONSTELA_SANDBOXED") != "1":
                self._secret_pending = True
        self._entries = []          # [{host, user, id}] — sem as senhas
        self._loaded = False
        self._state = "checking"    # checking | setup | locked | unlocked | error
        self._busy = False
        self._legacy = 0            # entradas antigas, em texto puro
        self._meta = None
        self._key = None            # chave AES (só na memória)
        self._pending = []          # operações à espera do desbloqueio
        self._q = queue.Queue()
        self._post.connect(self._run_on_main, Qt.QueuedConnection)
        self._idle = QTimer(self, singleShot=True, interval=self.AUTO_LOCK_MS)
        self._idle.timeout.connect(self.lock)
        threading.Thread(target=self._worker, daemon=True, name="kwallet").start()
        self._check()

    @Slot(object)
    def _run_on_main(self, fn):
        fn()

    def _make_backend(self):
        """Armazém local cifrado (secrets.kdb) com a chave guardada no KWallet. No modo sem isolamento
        a chave é obtida AQUI (ensure_store_key também migra o que havia no KWallet); no isolado ela
        veio por fd (sandbox.py já fez a migração fora do bwrap, onde o kwalletd é acessível)."""
        if self._secret is None and self._secret_pending:
            self._secret = ensure_store_key(self._data_dir)
            self._secret_pending = False
        if self._secret is None or self._data_dir is None:
            raise RuntimeError("não foi possível obter a chave do armazém de senhas (KWallet)")
        return SecretStore(self._data_dir / "secrets.kdb", self._secret)

    def _worker(self):
        backend = None
        while True:
            op, done = self._q.get()
            result, error = None, None
            try:
                if backend is None:
                    backend = self._make_backend()        # só atribui se der certo; senão tenta de novo
                handle = int(backend.open(backend.networkWallet(), 0, APP_ID, timeout=300))
                if handle < 0:
                    raise RuntimeError("A carteira não foi aberta.")
                if not backend.hasFolder(handle, self.FOLDER, APP_ID):
                    backend.createFolder(handle, self.FOLDER, APP_ID)
                result = op(backend, handle)
            except Exception as exc:          # noqa: BLE001 — qualquer erro vira mensagem
                error = str(exc) or exc.__class__.__name__
            # done entra como argumento padrão: a variável do laço muda com o próximo pedido
            self._post.emit(lambda r=result, e=error, d=done: d(r, e))

    def _submit(self, op, done):
        self._q.put((op, done))

    # ---- criptografia
    @staticmethod
    def _params_ok(m):
        """Parâmetros do scrypt vindos do KWallet: um meta adulterado não pode deixar a chave
        fraca (n pequeno) nem travar o navegador (n enorme)."""
        # Também vale para o cabeçalho do cofre do Nextcloud, que o servidor pode adulterar:
        # qualquer tipo estranho (lista, texto, bool…) é só "inválido", nunca uma exceção.
        # Teto 2**18 (256 MiB): acima disso o maxmem do _derive recusaria de qualquer jeito.
        try:
            n, r, p = (m[k] for k in ("n", "r", "p"))
            if not all(type(x) is int for x in (n, r, p)) or not isinstance(m.get("salt"), str):
                return False
            return 2 ** 15 <= n <= 2 ** 18 and n & (n - 1) == 0 and r == 8 and 1 <= p <= 4 \
                and len(base64.b64decode(m["salt"], validate=True)) >= 16
        except Exception:                  # noqa: BLE001
            return False

    @classmethod
    def _derive(cls, password, salt, params):
        if not cls._params_ok(dict(params, salt=base64.b64encode(salt).decode())):
            raise RuntimeError("Os dados da senha mestra no KWallet são inválidos.")
        return hashlib.scrypt(password.encode("utf-8"), salt=salt, n=params["n"], r=params["r"],
                              p=params["p"], maxmem=512 * 1024 * 1024, dklen=32)

    @staticmethod
    def _seal(key, data: bytes, aad: str) -> str:
        from cryptography.hazmat.primitives.ciphers.aead import AESGCM
        nonce = secrets.token_bytes(12)
        return base64.b64encode(nonce + AESGCM(key).encrypt(nonce, data, aad.encode())).decode()

    @staticmethod
    def _open(key, blob: str, aad: str) -> bytes:
        from cryptography.hazmat.primitives.ciphers.aead import AESGCM
        raw = base64.b64decode(blob)
        return AESGCM(key).decrypt(raw[:12], raw[12:], aad.encode())

    def _read_all(self, kw, h, key):
        """Decifra todas as entradas: [{id, host, user, password}]."""
        out = []
        for k in kw.entryList(h, self.FOLDER, APP_ID):
            k = str(k)
            if not k.startswith(self.PREFIX):
                continue
            try:
                d = json.loads(self._open(key, str(kw.readPassword(h, self.FOLDER, k, APP_ID)), k))
                out.append({"id": k, "host": d["o"], "user": d["u"], "password": d["p"]})
            except Exception:              # noqa: BLE001 — entrada corrompida: ignora
                continue
        return out

    def _write(self, kw, h, key, entry_id, host, user, password):
        blob = self._seal(key, json.dumps({"o": host, "u": user, "p": password}).encode(), entry_id)
        if int(kw.writePassword(h, self.FOLDER, entry_id, blob, APP_ID)) != 0:
            raise RuntimeError("O KWallet recusou a gravação.")

    # ---- estado
    def _set_state(self, state):
        self._state = state
        self.stateChanged.emit()

    def _touch(self):
        if self._key is not None:
            self._idle.start()

    def _check(self):
        """Descobre se já existe senha mestra e se há senhas antigas sem criptografia."""
        def op(kw, h):
            keys = [str(k) for k in kw.entryList(h, self.FOLDER, APP_ID)]
            meta = None
            if self.META in keys:
                meta = json.loads(str(kw.readPassword(h, self.FOLDER, self.META, APP_ID)))
            return meta, sum(1 for k in keys if "\t" in k)

        def done(res, err):
            if err:
                self._set_state("error")
                self.failed.emit(err)
                return
            self._meta, self._legacy = res
            self._set_state("locked" if self._meta else "setup")

        self._submit(op, done)

    def _require(self, fn):
        """Roda fn já desbloqueado; senão guarda e pede a senha mestra."""
        if self._key is not None:
            self._touch()
            fn()
            return
        self._pending.append(fn)
        if self._state in ("locked", "setup"):
            self.unlockRequested.emit()
        elif self._state == "error":
            self._check()

    def _run_pending(self):
        pending, self._pending = self._pending, []
        for fn in pending:
            fn()

    @Property(str, notify=stateChanged)
    def state(self):
        return self._state

    @Property(bool, notify=stateChanged)
    def unlocked(self):
        return self._key is not None

    @Property(bool, notify=stateChanged)
    def busy(self):
        return self._busy

    @Property(int, notify=stateChanged)
    def legacyCount(self):
        return self._legacy

    def _unlocked_with(self, key):
        self._key = key
        self._busy = False
        self._set_state("unlocked")
        self._touch()
        self.refresh()
        self._run_pending()

    @Slot(str)
    def createMaster(self, password):
        """Cria a senha mestra e cifra as senhas antigas (texto puro) que existirem."""
        if self._state != "setup" or len(password) < 8:
            self.unlockFailed.emit("A senha mestra precisa de pelo menos 8 caracteres.")
            return
        self._busy = True
        self.stateChanged.emit()

        def op(kw, h):
            salt = secrets.token_bytes(16)
            key = self._derive(password, salt, self.SCRYPT)
            meta = dict(self.SCRYPT, v=1, kdf="scrypt", salt=base64.b64encode(salt).decode(),
                        check=self._seal(key, b"konstela-ok", "check"))
            if int(kw.writePassword(h, self.FOLDER, self.META, json.dumps(meta), APP_ID)) != 0:
                raise RuntimeError("O KWallet recusou a gravação.")
            for k in [str(k) for k in kw.entryList(h, self.FOLDER, APP_ID)]:
                if "\t" in k:                       # formato antigo: "origem\tusuário" → senha
                    host, _, user = k.partition("\t")
                    pw = str(kw.readPassword(h, self.FOLDER, k, APP_ID))
                    self._write(kw, h, key, self.PREFIX + secrets.token_hex(12), host, user, pw)
                    kw.removeEntry(h, self.FOLDER, k, APP_ID)
            return meta, key

        def done(res, err):
            if err:
                self._busy = False
                self.stateChanged.emit()
                self.unlockFailed.emit(err)
                return
            self._meta, key = res
            self._legacy = 0
            self._unlocked_with(key)

        self._submit(op, done)

    @Slot(str)
    def unlock(self, password):
        if self._state != "locked" or not self._meta:
            return
        self._busy = True
        self.stateChanged.emit()
        meta = self._meta

        def op(kw, h):
            key = self._derive(password, base64.b64decode(meta["salt"]), meta)
            try:
                ok = self._open(key, meta["check"], "check") == b"konstela-ok"
            except Exception:              # noqa: BLE001 — tag inválida = senha errada
                ok = False
            if ok:
                self._recover_change(kw, h, meta)
            return key if ok else None

        def done(key, err):
            if err or key is None:
                self._busy = False
                self.stateChanged.emit()
                self.unlockFailed.emit(err or "Senha mestra incorreta.")
                return
            self._unlocked_with(key)

        self._submit(op, done)

    @Slot()
    def lock(self):
        self._idle.stop()
        self._key = None
        self._pending = []
        self._entries = []
        self._loaded = False
        if self._state == "unlocked":
            self._set_state("locked")
        self.entriesChanged.emit()

    @Slot()
    def cancelUnlock(self):
        self._pending = []

    def _recover_change(self, kw, h, meta):
        """Uma troca de senha mestra foi interrompida: termina (se o meta já é o novo) ou desfaz."""
        keys = [str(k) for k in kw.entryList(h, self.FOLDER, APP_ID)]
        if self.NEXT not in keys:
            return
        try:
            nxt = json.loads(str(kw.readPassword(h, self.FOLDER, self.NEXT, APP_ID)))
        except ValueError:
            nxt = {}
        done = nxt.get("salt") and nxt.get("salt") == meta.get("salt")
        for k in (nxt.get("old_ids", []) if done else nxt.get("new_ids", [])):
            if isinstance(k, str) and k.startswith(self.PREFIX) and k in keys:
                kw.removeEntry(h, self.FOLDER, k, APP_ID)
        kw.removeEntry(h, self.FOLDER, self.NEXT, APP_ID)

    @Slot(str, str)
    def changeMaster(self, old, new):
        if self._key is None or len(new) < 8:
            self.unlockFailed.emit("A nova senha precisa de pelo menos 8 caracteres.")
            return
        meta = self._meta
        self._busy = True
        self.stateChanged.emit()

        def op(kw, h):
            cur = self._derive(old, base64.b64decode(meta["salt"]), meta)
            if cur != self._key:
                raise RuntimeError("Senha mestra atual incorreta.")
            entries = self._read_all(kw, h, cur)
            salt = secrets.token_bytes(16)
            key = self._derive(new, salt, self.SCRYPT)
            m = dict(self.SCRYPT, v=1, kdf="scrypt", salt=base64.b64encode(salt).decode(),
                     check=self._seal(key, b"konstela-ok", "check"))
            # Em duas fases: as entradas novas ficam AO LADO das antigas até o meta trocar.
            # Se algo cair no meio, o próximo desbloqueio termina ou desfaz (_recover_change).
            new_ids = [self.PREFIX + secrets.token_hex(12) for _ in entries]
            plan = {"salt": m["salt"], "old_ids": [e["id"] for e in entries], "new_ids": new_ids}
            if int(kw.writePassword(h, self.FOLDER, self.NEXT, json.dumps(plan), APP_ID)) != 0:
                raise RuntimeError("O KWallet recusou a gravação.")
            try:
                for e, nid in zip(entries, new_ids):
                    self._write(kw, h, key, nid, e["host"], e["user"], e["password"])
                if int(kw.writePassword(h, self.FOLDER, self.META, json.dumps(m), APP_ID)) != 0:
                    raise RuntimeError("O KWallet recusou a gravação da nova senha mestra.")
            except Exception:
                for nid in new_ids:                       # desfaz: a senha antiga continua valendo
                    try:
                        kw.removeEntry(h, self.FOLDER, nid, APP_ID)
                    except Exception:                     # noqa: BLE001
                        pass
                kw.removeEntry(h, self.FOLDER, self.NEXT, APP_ID)
                raise
            for e in entries:
                kw.removeEntry(h, self.FOLDER, e["id"], APP_ID)
            kw.removeEntry(h, self.FOLDER, self.NEXT, APP_ID)
            # Sincronização: a chave das senhas do cofre (PK) passa a ser cifrada pela nova senha
            if NextcloudSync.PK_ENTRY in [str(k) for k in kw.entryList(h, self.FOLDER, APP_ID)]:
                try:
                    pk = self._open(cur, str(kw.readPassword(h, self.FOLDER, NextcloudSync.PK_ENTRY, APP_ID)), "sync-pk")
                    kw.writePassword(h, self.FOLDER, NextcloudSync.PK_ENTRY, self._seal(key, pk, "sync-pk"), APP_ID)
                except Exception:                         # noqa: BLE001 — sem ela, o cofre pede a senha de novo
                    pass
            return m, key

        def done(res, err):
            self._busy = False
            if err:
                self.stateChanged.emit()
                self.unlockFailed.emit(err)
                return
            self._meta, self._key = res
            self.stateChanged.emit()
            self.saved.emit("", "")

        self._submit(op, done)

    @Slot()
    def resetAll(self):
        """Esqueceu a senha mestra: apaga tudo da pasta e recomeça."""
        def op(kw, h):
            for k in kw.entryList(h, self.FOLDER, APP_ID):
                kw.removeEntry(h, self.FOLDER, str(k), APP_ID)

        def done(_, err):
            if err:
                self.failed.emit(err)
            self.lock()
            self._meta, self._legacy, self._busy = None, 0, False
            self._set_state("setup")

        self._submit(op, done)

    # ---- script injetado nas páginas
    @Slot(str, result=str)
    def scrollbarScript(self, highlight):
        source = (BASE_DIR / "js" / "scrollbars.js").read_text(encoding="utf-8")
        return source.replace("HIGHLIGHT", highlight if highlight.startswith("#") else "#3daee9")

    @Slot(result=str)
    def viewSourceScript(self):
        return (BASE_DIR / "js" / "view-source.js").read_text(encoding="utf-8")

    @Slot(result=str)
    def uaQuirkScript(self):
        return ua_quirk_script()

    @Slot(result=str)
    def noAv1Script(self):
        return (BASE_DIR / "js" / "no-av1.js").read_text(encoding="utf-8")

    @Slot(result=str)
    def dropGuardScript(self):
        if os.environ.get("KONSTELA_SANDBOXED") != "1":
            return ""
        return (BASE_DIR / "js" / "drop-guard.js").read_text(encoding="utf-8")

    @Slot(result=str)
    def bridgeScript(self):
        """qwebchannel.js + conexão com o objeto "konstela" da aba (mundo isolado, quadro principal)."""
        f = QFile(":/qtwebchannel/qwebchannel.js")
        f.open(QIODevice.ReadOnly)
        lib = bytes(f.readAll()).decode("utf-8")
        return lib + """
;(function () {
    if (window.__konstelaBridge) return;
    window.__konstelaBridge = new Promise(function (resolve) {
        try { new QWebChannel(qt.webChannelTransport, function (ch) { resolve(ch.objects.konstela || null); }); }
        catch (e) { resolve(null); }
    });
})();
"""

    @Slot(result=str)
    def script(self):
        return (BASE_DIR / "js" / "passwords.js").read_text(encoding="utf-8")

    # ---- estado para o QML
    @Property(int, notify=entriesChanged)
    def entryCount(self):
        return len(self._entries)

    @Property("QVariantList", notify=entriesChanged)
    def entries(self):
        return [{"host": e["host"], "user": e["user"]} for e in self._entries]

    @Property(bool, notify=entriesChanged)
    def loaded(self):
        return self._loaded

    @staticmethod
    def _hostkey(s):
        """Chave de casamento tolerante: ignora esquema, 'www.' e caixa. Assim um login guardado como
        origem (https://site) casa com o mesmo site guardado só pelo host (site), e http/https/www do
        mesmo site valem como um só. Não mexe em subdomínios (sub.site continua != site)."""
        s = (s or "").strip().lower()
        if "://" in s:
            s = s.split("://", 1)[1]
        s = s.split("/", 1)[0]
        if s.startswith("www."):
            s = s[4:]
        return s

    @staticmethod
    def _scheme(s):
        """Esquema de uma origem ('https', 'http' ou '' se não vier esquema)."""
        s = (s or "").strip().lower()
        return s.split("://", 1)[0] if "://" in s else ""

    @Slot(str, result=bool)
    def hasFor(self, host):
        k = self._hostkey(host)
        return any(self._hostkey(e["host"]) == k for e in self._entries)

    @Slot(str, result="QVariantList")
    def usersFor(self, host):
        k = self._hostkey(host)
        return [e["user"] for e in self._entries if self._hostkey(e["host"]) == k]

    def _id_for(self, host, user):
        k = self._hostkey(host)
        return next((e["id"] for e in self._entries if self._hostkey(e["host"]) == k and e["user"] == user), None)

    # ---- operações
    @Slot()
    def refresh(self):
        """Lista os logins. Bloqueado, não pede nada (as páginas chamam isto sozinhas)."""
        if self._key is None:
            return
        key = self._key

        def op(kw, h):
            return [{"id": e["id"], "host": e["host"], "user": e["user"]} for e in self._read_all(kw, h, key)]

        def done(entries, err):
            if err:
                self.failed.emit(err)
                return
            self._entries = sorted(entries or [], key=lambda e: (e["host"], e["user"]))
            self._loaded = True
            self.entriesChanged.emit()

        self._submit(op, done)

    @Slot(int, str)
    def request(self, request_id, host):
        self.requestFor(request_id, host, True)

    @Slot(int, str, bool)
    def requestFor(self, request_id, host, by_user):
        """Lê as credenciais de um site; responde por credentialsReady. Só um pedido feito pela
        pessoa renova o bloqueio automático (páginas abrindo sozinhas não mantêm desbloqueado)."""
        k = self._hostkey(host)
        if self._key is None:
            # Cofre trancado: se foi a PESSOA que pediu, desbloqueia e refaz o pedido (que então
            # preenche). Pedidos automáticos da página não forçam o prompt de senha mestra.
            if by_user and self._state == "locked":
                self._require(lambda: self.requestFor(request_id, host, True))
            else:
                self.credentialsReady.emit(request_id, host, [])
            return
        if by_user:
            self._touch()
        key = self._key

        # Página sem HTTPS: NÃO preenche uma credencial salva para https (evita mandar a senha em
        # texto puro numa página http/MITM). Credenciais salvas para o mesmo esquema (ou sem esquema)
        # seguem valendo. Credenciais só são barradas no downgrade https→http.
        page_http = self._scheme(host) == "http"

        def op(kw, h):
            # Filtra por host DENTRO da op (lê o cofre fresco): não depende de self._entries, que
            # logo após o desbloqueio ainda está sendo recarregado pelo refresh() em paralelo.
            matched = [e for e in self._read_all(kw, h, key) if self._hostkey(e["host"]) == k]
            creds = [{"user": e["user"], "password": e["password"]} for e in matched
                     if not (page_http and self._scheme(e["host"]) == "https")]
            # Avisa só quando o downgrade foi o único motivo de não haver nada a preencher.
            withheld = page_http and not creds and any(self._scheme(e["host"]) == "https" for e in matched)
            return {"creds": creds, "withheld": withheld}

        def done(res, err):
            if err:
                self.failed.emit(err)
            res = res or {"creds": [], "withheld": False}
            if by_user and res.get("withheld"):
                self.insecureFillBlocked.emit(host)
            self.credentialsReady.emit(request_id, host, res.get("creds") or [])

        self._submit(op, done)

    @Slot(str, str, str)
    def save(self, host, user, password):
        def go():
            key = self._key

            def op(kw, h):
                # Procura na carteira (não na lista em memória, que pode ainda não ter chegado)
                same = [e["id"] for e in self._read_all(kw, h, key) if e["host"] == host and e["user"] == user]
                self._write(kw, h, key, same[0] if same else self.PREFIX + secrets.token_hex(12), host, user, password)

            def done(_, err):
                if err:
                    self.failed.emit(err)
                    return
                self.saved.emit(host, user)
                self.refresh()

            self._submit(op, done)

        self._require(go)

    @Slot(str, str, str, str, str)
    def update(self, old_host, old_user, new_host, new_user, new_password):
        """Edita um login (muda site, usuário e/ou senha) ou adiciona um manualmente.

        Para adicionar, old_host e old_user vêm vazios. Ao editar, o id da entrada é preservado,
        então a credencial não "pula" de lugar. Se o novo par (site, usuário) coincidir com OUTRA
        entrada já salva, ela é removida para não ficarem duplicatas. Exige o cofre desbloqueado.
        """
        new_host = (new_host or "").strip()
        new_user = (new_user or "").strip()
        if not new_host or not new_password:
            self.failed.emit("Informe o site e a senha.")
            return

        def go():
            key = self._key

            def op(kw, h):
                # Lê a carteira fresca (não a lista em memória, que pode estar recarregando)
                all_e = self._read_all(kw, h, key)
                entry_id = next((e["id"] for e in all_e if e["host"] == old_host and e["user"] == old_user), None) \
                    or self.PREFIX + secrets.token_hex(12)
                for e in all_e:
                    if e["id"] != entry_id and e["host"] == new_host and e["user"] == new_user:
                        kw.removeEntry(h, self.FOLDER, e["id"], APP_ID)
                self._write(kw, h, key, entry_id, new_host, new_user, new_password)

            def done(_, err):
                if err:
                    self.failed.emit(err)
                    return
                self.saved.emit(new_host, new_user)
                self.refresh()

            self._submit(op, done)

        self._require(go)

    @Slot(str, str)
    def remove(self, host, user):
        entry_id = self._id_for(host, user)
        if not entry_id:
            return

        def op(kw, h):
            return int(kw.removeEntry(h, self.FOLDER, entry_id, APP_ID))

        self._submit(op, lambda rc, err: self.failed.emit(err) if err else self.refresh())

    @Slot(str, str, str)
    def reveal(self, host, user, requester):
        entry_id = self._id_for(host, user)
        if not entry_id or self._key is None:
            return
        self._touch()
        key = self._key

        def op(kw, h):
            d = json.loads(self._open(key, str(kw.readPassword(h, self.FOLDER, entry_id, APP_ID)), entry_id))
            return d["p"]

        # Só o painel que pediu mostra a senha (as outras janelas recebem o sinal e ignoram)
        self._submit(op, lambda pw, err: self.failed.emit(err) if err else self.revealed.emit(host, user, pw, requester))

    @Slot()
    def requestUnlock(self):
        if self._key is None:
            self.unlockRequested.emit()


# ------------------------------------------------------ sincronização com o Nextcloud
def nextcloud_hint():
    """Servidor e usuário do cliente Nextcloud do computador, para preencher o login (nunca senhas).
    No isolamento o arquivo não é visível: o sandbox.py lê fora e passa por variável de ambiente."""
    raw = os.environ.get("KONSTELA_NEXTCLOUD_HINT", "")
    if raw:
        server, _, user = raw.partition("\n")
    else:
        server = user = ""
        try:
            text = (Path.home() / ".config" / "Nextcloud" / "nextcloud.cfg").read_text(encoding="utf-8", errors="replace")
        except OSError:
            text = ""
        m = re.search(r"^0\\url=(.+)$", text, re.M)
        u = re.search(r"^0\\(?:dav_user|webflow_user)=(.+)$", text, re.M)
        server, user = (m.group(1).strip() if m else ""), (u.group(1).strip() if u else "")
    if not re.fullmatch(r"https://[A-Za-z0-9.-]+(:\d+)?(/[\w./~-]*)?", server):
        return {}
    return {"server": server.rstrip("/"), "user": user[:200]}


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    """Redirecionamento levaria a senha de aplicativo (Authorization) para outro endereço."""
    def redirect_request(self, *a, **k):
        return None


# ------------------------------------------------------ formato do cofre e dos backups
# Regras do formato 1 que mantêm as atualizações compatíveis:
#   - "version" só sobe numa mudança INCOMPATÍVEL. Acrescentar campos ou coleções não muda nada.
#   - Quem lê ignora o que não conhece e PRESERVA ao regravar (envelope, conteúdo e itens).
#   - Versão maior do que a conhecida: só leitura, nada é gravado (pede para atualizar o Konstela).
#   - Versão menor: migrada na leitura e gravada na versão atual.
VAULT_FORMAT = "konstela-vault"
VAULT_VERSION = 1
VAULT_FILE = "vault.kvault"                       # Konstela/vault.kvault no Nextcloud
VAULT_BACKUP_DIR = "backups"                      # Konstela/backups/backup-AAAA-MM-DD.kvault
VAULT_BACKUP_RE = re.compile(r"^backup-(\d{4}-\d{2}-\d{2})\.kvault$")
VAULT_LEGACY_FILE = "vault.json"                  # 1.0.2–1.0.7, sem número de formato
VAULT_LEGACY_BACKUP_RE = re.compile(r"^vault-\d{4}-\d{2}-\d{2}\.json$")
_VAULT_AAD_DATA = "konstela-vault"
_VAULT_AAD_KEYS = "konstela-vault-keys"


class VaultError(RuntimeError):
    pass


class VaultTooNew(VaultError):
    pass


def vault_parse(body):
    """Bytes do arquivo → envelope (dict). Aceita o formato atual e o antigo (sem "format")."""
    try:
        doc = json.loads(body)
    except (ValueError, TypeError):
        raise VaultError("O arquivo não é um cofre do Konstela (não é JSON).") from None
    if not isinstance(doc, dict) or not isinstance(doc.get("header"), dict) or not isinstance(doc.get("data"), str):
        raise VaultError("O arquivo não é um cofre do Konstela ou está corrompido.")
    if "format" not in doc:
        doc = dict(doc, format=VAULT_FORMAT, version=0)              # 1.0.2–1.0.7
    if doc.get("format") != VAULT_FORMAT:
        raise VaultError("O arquivo não é um cofre do Konstela.")
    v = doc.get("version")
    if type(v) is not int or v < 0:
        raise VaultError("O número de versão do cofre é inválido.")
    if v > VAULT_VERSION:
        raise VaultTooNew("Este cofre foi gravado por uma versão mais nova do Konstela (formato %d). "
                          "Atualize o Konstela para usá-lo; nada foi alterado." % v)
    h = doc["header"]
    if h.get("kdf", "scrypt") != "scrypt" or not Passwords._params_ok(h) or not isinstance(h.get("keys"), str):
        raise VaultError("O cabeçalho do cofre é inválido.")
    return doc


def vault_new_header(passphrase):
    """Cofre novo: chaves aleatórias SK (cofre) e PK (senhas), seladas com scrypt(senha do cofre)."""
    sk, pk, salt = secrets.token_bytes(32), secrets.token_bytes(32), secrets.token_bytes(16)
    kek = Passwords._derive(passphrase, salt, Passwords.SCRYPT)
    keys = json.dumps({"sk": base64.b64encode(sk).decode(), "pk": base64.b64encode(pk).decode()}).encode()
    header = dict(Passwords.SCRYPT, kdf="scrypt", salt=base64.b64encode(salt).decode(),
                  keys=Passwords._seal(kek, keys, _VAULT_AAD_KEYS))
    return header, sk, pk


def vault_unlock(header, passphrase):
    """Senha do cofre → (SK, PK). Senha errada: VaultError."""
    kek = Passwords._derive(passphrase, base64.b64decode(header["salt"]), header)
    try:
        keys = json.loads(Passwords._open(kek, header["keys"], _VAULT_AAD_KEYS))
        return base64.b64decode(keys["sk"]), base64.b64decode(keys["pk"])
    except Exception:                                 # noqa: BLE001
        raise VaultError("Senha do cofre incorreta.") from None


def vault_decrypt(doc, sk):
    """Envelope + SK → conteúdo (dict com "seq", "b", "p" e o que mais houver, preservado)."""
    try:
        data = json.loads(Passwords._open(sk, doc["data"], _VAULT_AAD_DATA))
    except Exception:                                 # noqa: BLE001
        raise VaultError("Este cofre foi criado com outra chave (recriado em outro computador?).") from None
    if not isinstance(data, dict):
        raise VaultError("O conteúdo do cofre está corrompido.")
    seq = data.get("seq", 0)
    data["seq"] = seq if type(seq) is int and seq >= 0 else 0
    for k in ("b", "p"):
        if not isinstance(data.get(k), dict):
            data[k] = {}
    return data


def vault_encode(doc, data, sk, kind="vault"):
    """Conteúdo → bytes do arquivo, na versão atual. Campos desconhecidos do envelope ficam."""
    out = {k: v for k, v in doc.items() if k not in ("format", "version", "kind", "app", "written", "header", "data")}
    out = {"format": VAULT_FORMAT, "version": VAULT_VERSION, "kind": kind,
           "app": "Konstela " + APP_VERSION, "written": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
           "header": doc["header"], **out,
           "data": Passwords._seal(sk, json.dumps(data, ensure_ascii=False).encode(), _VAULT_AAD_DATA)}
    return json.dumps(out, ensure_ascii=False, indent=1).encode()


class NextcloudSync(QObject):
    """Favoritos e senhas sincronizados pelo Nextcloud, cifrados de ponta a ponta.

    Conexão: Login Flow v2 (a pessoa entra na página do próprio Nextcloud, numa aba, e autoriza;
    o Konstela recebe uma senha de aplicativo, que fica no KWallet e pode ser revogada no
    Nextcloud em Configurações → Segurança).

    Cofre: um arquivo Konstela/vault.kvault na conta (formato 1, versionado). O servidor só vê dados cifrados (AES-256-GCM):
      - SK (aleatória) cifra o cofre inteiro; PK (aleatória) cifra cada senha, uma a uma.
      - SK e PK vão no cabeçalho do arquivo, cifradas com scrypt(senha do cofre). Num computador
        novo, basta essa senha uma vez.
      - Neste computador, SK fica no KWallet (os favoritos sincronizam mesmo com as senhas
        bloqueadas) e PK fica cifrada com a senha mestra (as senhas só sincronizam desbloqueadas).
    Mescla: base = último estado sincronizado; muda quem mudou desde então (conflito: este
    computador vence). Apagados viram lápides por 90 dias. Grava com If-Match (ETag): se outro
    computador gravou no meio, lê de novo e refaz. Backup diário cifrado em Konstela/backups (7),
    que podem ser restaurados ou excluídos nas configurações.
    """

    ACCOUNT = "konstela-sync-account"
    SK_ENTRY = "konstela-sync-sk"
    PK_ENTRY = "konstela-sync-pk"
    FOLDER = "Konstela"
    MAX_BODY = 32 * 1024 * 1024
    TOMBSTONE_DAYS = 90
    KEEP_BACKUPS = 7

    stateChanged = Signal()
    openUrl = Signal(str)            # abrir a página de login do Nextcloud numa aba
    message = Signal(str, bool)      # texto, é erro
    _post = Signal(object)

    def __init__(self, store, passwords, data_dir: Path, cache_dir: Path):
        super().__init__()
        self._store, self._pw = store, passwords
        self._file = data_dir / "sync.json"
        self._avatar_file = cache_dir / "nextcloud-avatar.png"
        try:
            self._st = json.loads(self._file.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            self._st = {}
        self._st.setdefault("base", {"b": {}, "p": {}})
        self._st.setdefault("bookmarks", True)
        self._st.setdefault("passwords", True)
        self._acct = None            # {server, user, appPassword}
        self._sk = None
        self._state = "checking"     # checking | off | login | needPass | ready | error
        self._mode = ""              # needPass: create | open
        self._remote_header = None
        self._busy = False
        self._again = False
        self._cancel = threading.Event()
        self._error = ""
        self._post.connect(lambda fn: fn(), Qt.QueuedConnection)
        self._soon = QTimer(self, singleShot=True, interval=5000)      # 5 s depois de uma mudança
        self._soon.timeout.connect(self.syncNow)
        self._every = QTimer(self, interval=10 * 60 * 1000)
        self._every.timeout.connect(self.syncNow)
        store.bookmarksChanged.connect(self._changed)
        store.foldersChanged.connect(self._changed)
        passwords.entriesChanged.connect(self._changed)
        passwords.stateChanged.connect(self._pw_state)
        self._was_unlocked = False
        self._load_account()

    # ---- utilidades
    def _save_state(self):
        write_private(self._file, json.dumps(self._st, ensure_ascii=False))

    def _set(self, state, error=None):
        self._state = state
        if error is not None:
            self._error = error
        self.stateChanged.emit()

    def _kw(self, op):
        """Roda op(kw, handle) na thread do KWallet e espera (só de dentro da thread da sincronização)."""
        done, box = threading.Event(), {}

        def fin(r, e):
            box["r"], box["e"] = r, e
            done.set()
        self._pw._submit(op, fin)
        if not done.wait(330):
            raise RuntimeError("O KWallet não respondeu.")
        if box["e"]:
            raise RuntimeError(box["e"])
        return box["r"]

    def _thread(self, fn, name):
        threading.Thread(target=fn, daemon=True, name=name).start()

    @staticmethod
    def _norm_server(server):
        s = (server or "").strip().rstrip("/")
        if s and "://" not in s:
            s = "https://" + s
        s = re.sub(r"/(index\.php|apps|login|remote\.php).*$", "", s)
        u = QUrl(s)
        local = u.host() in ("127.0.0.1", "localhost", "::1")
        if not u.isValid() or not u.host() or u.scheme() not in ("https", "http") or (u.scheme() == "http" and not local) \
                or u.userName() or u.hasQuery() or u.hasFragment():
            return ""
        return s

    def _http(self, method, url, data=None, headers=None, auth=True, timeout=30, acct=None):
        h = {"User-Agent": f"Konstela/{APP_VERSION}", "OCS-APIRequest": "true", **(headers or {})}
        acct = acct or self._acct
        if auth and acct:
            tok = base64.b64encode(f"{acct['user']}:{acct['appPassword']}".encode()).decode()
            h["Authorization"] = "Basic " + tok
        req = urllib.request.Request(url, data=data, method=method, headers=h)
        opener = urllib.request.build_opener(_NoRedirect(), urllib.request.HTTPSHandler(context=ssl.create_default_context()))
        try:
            with opener.open(req, timeout=timeout) as r:
                return r.status, r.headers, r.read(self.MAX_BODY)
        except urllib.error.HTTPError as e:
            try:
                body = e.read(65536)
            except Exception:                     # noqa: BLE001
                body = b""
            return e.code, e.headers, body

    def _dav(self, path=""):
        user = urllib.parse.quote(self._acct["user"], safe="")
        return f"{self._acct['server']}/remote.php/dav/files/{user}/{self.FOLDER}" + path

    @staticmethod
    def _seal(key, data: bytes, aad: str) -> str:
        return Passwords._seal(key, data, aad)

    @staticmethod
    def _open(key, blob: str, aad: str) -> bytes:
        return Passwords._open(key, blob, aad)

    def _mac(self, *parts):
        import hmac
        return hmac.new(self._sk, "\0".join(parts).encode("utf-8"), hashlib.sha256).hexdigest()[:32]

    # ---- conta
    def _load_account(self):
        def op(kw, h):
            keys = {str(k) for k in kw.entryList(h, Passwords.FOLDER, APP_ID)}
            acct = json.loads(str(kw.readPassword(h, Passwords.FOLDER, self.ACCOUNT, APP_ID))) if self.ACCOUNT in keys else None
            sk = base64.b64decode(str(kw.readPassword(h, Passwords.FOLDER, self.SK_ENTRY, APP_ID))) if self.SK_ENTRY in keys else None
            return acct, sk

        def done(res, err):
            if err:
                self._set("error", err)
                return
            self._acct, self._sk = res
            if not self._acct:
                self._set("off")
            elif not self._sk:
                self._mode = "open"
                self._set("needPass")
                self._thread(self._probe_remote, "nextcloud-probe")
            else:
                self._set("ready")
                self._every.start()
                # Sincroniza assim que o navegador abre (só um respiro para não disputar com a
                # primeira pintura da janela), deixando tudo atualizado desde o início.
                QTimer.singleShot(1500, self.syncNow)
        self._pw._submit(op, done)

    @Slot(str)
    def connectServer(self, server):
        server = self._norm_server(server)
        if not server:
            self.message.emit("Endereço inválido. Use o endereço do seu Nextcloud, com https://", True)
            return
        if self._state in ("login",) or self._busy:
            return
        self._cancel.clear()
        self._set("login", "")

        def work():
            try:
                code, _, body = self._http("POST", server + "/index.php/login/v2", b"", auth=False)
                if code != 200:
                    raise RuntimeError(f"O servidor não aceitou o login (HTTP {code}). É um Nextcloud?")
                d = json.loads(body)
                login, poll, token = d["login"], d["poll"]["endpoint"], d["poll"]["token"]
                if not all(isinstance(x, str) for x in (login, poll, token)):
                    raise RuntimeError("Resposta inválida do servidor.")
                # Mesmo site, mesmo esquema e mesma porta: a página de login abre numa aba (um
                # "file://servidor/…" ou "javascript:" passaria só pela checagem do host)
                su = QUrl(server)
                if any(QUrl(x).host() != su.host() or QUrl(x).scheme() != su.scheme() or QUrl(x).port() != su.port()
                       for x in (login, poll)):
                    raise RuntimeError("O servidor respondeu com um endereço de outro site.")
                host = su.host()
                self._post.emit(lambda: self.openUrl.emit(login))
                deadline = time.time() + 20 * 60
                while time.time() < deadline:
                    if self._cancel.wait(2):
                        self._post.emit(lambda: self._set("off", ""))
                        return
                    code, _, body = self._http("POST", poll, urllib.parse.urlencode({"token": token}).encode(),
                                               {"Content-Type": "application/x-www-form-urlencoded"}, auth=False)
                    if code == 200:
                        r = json.loads(body)
                        if not isinstance(r, dict) or not isinstance(r.get("server"), str) \
                                or QUrl(r["server"]).host() != host:
                            raise RuntimeError("O servidor respondeu com um endereço de outro site.")
                        user, app_pw = r.get("loginName"), r.get("appPassword")
                        if not isinstance(user, str) or not isinstance(app_pw, str) or not user or not app_pw \
                                or len(user) > 256 or len(app_pw) > 1024 or ":" in user \
                                or any(ord(ch) < 32 for ch in user + app_pw):
                            raise RuntimeError("Resposta inválida do servidor.")
                        if self._cancel.is_set():         # desconectou/cancelou no meio: não grava nada
                            self._post.emit(lambda: self._set("off", ""))
                            return
                        acct = {"server": server, "user": user, "appPassword": app_pw}
                        self._kw(lambda kw, h, acct=acct: kw.writePassword(h, Passwords.FOLDER, self.ACCOUNT, json.dumps(acct), APP_ID))
                        self._acct = acct
                        self._fetch_profile()
                        self._probe_remote()
                        return
                    if code != 404:
                        raise RuntimeError(f"Falha no login (HTTP {code}).")
                raise RuntimeError("O login expirou. Tente de novo.")
            except Exception as exc:                  # noqa: BLE001
                msg = str(exc) or exc.__class__.__name__
                self._post.emit(lambda: (self._set("off", msg), self.message.emit(msg, True)))
        self._thread(work, "nextcloud-login")

    @Slot()
    def cancelLogin(self):
        self._cancel.set()

    def _probe_remote(self):
        """Depois do login: o cofre já existe na conta (abrir) ou não (criar)?"""
        try:
            doc, _, _ = self._read_vault()
            if doc is not None:
                self._remote_header, mode = doc["header"], "open"
            else:
                self._remote_header, mode = None, "create"
            self._post.emit(lambda: (setattr(self, "_mode", mode), self._set("needPass", "")))
        except Exception as exc:                      # noqa: BLE001
            msg = str(exc) or exc.__class__.__name__
            self._post.emit(lambda: (setattr(self, "_mode", "open"), self._set("needPass", msg)))

    def _fetch_profile(self):
        try:
            code, _, body = self._http("GET", self._acct["server"] + "/ocs/v1.php/cloud/user?format=json")
            if code == 200:
                d = json.loads(body)["ocs"]["data"]
                prof = {"name": str(d.get("displayname") or d.get("display-name") or d.get("id") or "")[:200],
                        "email": str(d.get("email") or "")[:200], "user": str(d.get("id") or self._acct["user"])[:200],
                        "server": QUrl(self._acct["server"]).host(), "time": int(time.time())}
                user = urllib.parse.quote(prof["user"], safe="")
                code, _, img = self._http("GET", f"{self._acct['server']}/index.php/avatar/{user}/128")
                if code == 200 and (img[:8] == b"\x89PNG\r\n\x1a\n" or img[:3] == b"\xff\xd8\xff") \
                        and self._save_avatar(img):
                    prof["avatar"] = int(time.time())
                self._post.emit(lambda: (self._st.__setitem__("profile", prof), self._save_state(), self.stateChanged.emit()))
        except Exception:                             # noqa: BLE001 — perfil é só enfeite
            pass

    def _save_avatar(self, img: bytes) -> bool:
        """A foto vem do servidor (bytes quaisquer): só aceita imagem pequena, de tamanho sensato,
        e grava uma cópia nossa em PNG 128×128. O QML nunca decodifica o arquivo original
        (um PNG de 8000×8000 comeria centenas de MiB a cada vez que a foto aparece)."""
        from PySide6.QtCore import QBuffer, QByteArray
        from PySide6.QtGui import QImageReader
        if len(img) > 2 * 1024 * 1024:
            return False
        buf = QBuffer()
        buf.setData(QByteArray(img))
        buf.open(QIODevice.ReadOnly)
        reader = QImageReader(buf)
        size = reader.size()
        if not size.isValid() or not (0 < size.width() <= 2048 and 0 < size.height() <= 2048):
            return False
        im = reader.read()
        if im.isNull():
            return False
        im = im.scaled(128, 128, Qt.KeepAspectRatioByExpanding, Qt.SmoothTransformation)
        self._avatar_file.parent.mkdir(parents=True, exist_ok=True)
        tmp = self._avatar_file.with_name(self._avatar_file.name + ".tmp")
        tmp.unlink(missing_ok=True)                   # nada de seguir link simbólico antigo
        if not im.save(str(tmp), "PNG"):
            tmp.unlink(missing_ok=True)
            return False
        os.chmod(tmp, 0o600)
        tmp.replace(self._avatar_file)
        return True

    @Slot(str)
    def setPassphrase(self, passphrase):
        """Cria o cofre (primeiro computador) ou abre o que já existe (computador novo)."""
        if self._state != "needPass" or self._busy:
            return
        if len(passphrase) < 8:
            self.message.emit("A senha do cofre precisa de pelo menos 8 caracteres.", True)
            return

        def go():
            mkey = self._pw._key
            mode, header = self._mode, self._remote_header
            self._busy = True
            self.stateChanged.emit()

            def work():
                try:
                    if mode == "create":
                        header_new, sk, pk = vault_new_header(passphrase)
                        self._sk = sk
                        body = vault_encode({"header": header_new}, {"seq": 0, "b": {}, "p": {}}, sk)
                        self._http("MKCOL", self._dav())
                        code, _, _ = self._http("PUT", self._dav("/" + VAULT_FILE), body,
                                                {"If-None-Match": "*", "Content-Type": "application/octet-stream"})
                        if code == 412:
                            raise RuntimeError("Outro computador criou o cofre agora há pouco. Tente de novo com a senha dele.")
                        if code not in (200, 201, 204):
                            raise RuntimeError(f"Não foi possível gravar no Nextcloud (HTTP {code}).")
                    else:
                        if not header:
                            raise RuntimeError("O cofre não foi encontrado no Nextcloud.")
                        sk, pk = vault_unlock(header, passphrase)
                        self._sk = sk

                    def save(kw, h):
                        kw.writePassword(h, Passwords.FOLDER, self.SK_ENTRY, base64.b64encode(sk).decode(), APP_ID)
                        kw.writePassword(h, Passwords.FOLDER, self.PK_ENTRY, self._seal(mkey, pk, "sync-pk"), APP_ID)
                    self._kw(save)
                    self._post.emit(self._ready)
                except Exception as exc:              # noqa: BLE001
                    msg = str(exc) or exc.__class__.__name__
                    self._post.emit(lambda: (setattr(self, "_busy", False), self._set("needPass", msg), self.message.emit(msg, True)))
            self._thread(work, "nextcloud-vault")
        self._pw._require(go)          # PK fica cifrada com a senha mestra: precisa estar desbloqueado

    def _ready(self):
        self._busy = False
        if not self._acct:                         # desconectou enquanto o cofre era aberto
            self._set("off", "")
            return
        self._st["base"] = {"b": {}, "p": {}}      # primeira mescla neste computador: une os dois lados
        self._st["seq"] = 0
        self._save_state()
        self._set("ready", "")
        self._every.start()
        self.message.emit("Sincronização ligada", False)
        self.syncNow()

    @Slot()
    def disconnect(self):
        acct, self._acct = self._acct, None
        self._cancel.set()
        self._every.stop()
        self._soon.stop()
        self._sk = None

        def op(kw, h):
            for k in (self.ACCOUNT, self.SK_ENTRY, self.PK_ENTRY):
                kw.removeEntry(h, Passwords.FOLDER, k, APP_ID)
        self._pw._submit(op, lambda r, e: None)

        if acct:                                 # revoga a senha de aplicativo no servidor
            def revoke():
                try:
                    self._http("DELETE", acct["server"] + "/ocs/v2.php/core/apppassword", timeout=10, acct=acct)
                except Exception:                 # noqa: BLE001
                    pass
            self._thread(revoke, "nextcloud-revoke")
        self._st = {"base": {"b": {}, "p": {}}, "bookmarks": self._st["bookmarks"], "passwords": self._st["passwords"]}
        self._save_state()
        self._avatar_file.unlink(missing_ok=True)
        self._set("off", "")

    # ---- quando sincronizar
    def _changed(self):
        if self._state == "ready" and not self._applying:
            self._soon.start()

    _applying = False

    def _pw_state(self):
        now = self._pw._key is not None
        if now and not self._was_unlocked and self._state == "ready" and self._st["passwords"]:
            self._soon.start()                   # desbloqueou: hora de levar as senhas
        self._was_unlocked = now

    @Slot()
    def syncByUser(self):
        """"Sincronizar agora": só aqui um erro vira aviso na janela (as automáticas, a cada 10 min,
        ficariam repetindo o aviso sem internet; o erro aparece no menu e nas configurações)."""
        self._manual = True
        self.syncNow()

    _manual = False

    @Slot()
    def syncNow(self):
        if self._state != "ready":
            return
        if self._busy:
            self._again = True
            return
        self._busy = True
        self._again = False
        self.stateChanged.emit()
        snap = [dict(b) for b in self._store._bookmarks]
        folder_snap = [dict(f) for f in self._store._settings.get("bookmarkFolders", [])]
        mkey = self._pw._key if self._st["passwords"] else None
        opts = (self._st["bookmarks"], self._st["passwords"], int(self._st.get("seq", 0)))
        base = json.loads(json.dumps(self._st["base"]))
        self._thread(lambda: self._sync_run(snap, mkey, opts, base, folder_snap=folder_snap), "nextcloud-sync")

    # ---- a sincronização em si (thread própria)
    def _merge(self, local, remote, base, now):
        """local: {id: conteúdo}; remote: {id: {"c": conteúdo|None, "m": t, ...}}; base: {id: hash}.
        Devolve (novo local, novo remoto, nova base, mudou o remoto)."""
        def h(c):
            return self._mac(json.dumps(c, sort_keys=True, ensure_ascii=False)) if c is not None else None
        out_l, out_r, out_b, changed = {}, {}, {}, False
        limit = now - self.TOMBSTONE_DAYS * 86400
        for i in set(local) | set(remote) | set(base):
            lc = local.get(i)
            r = remote.get(i)
            rc = r.get("c") if r else None
            lh, rh, bh = h(lc), h(rc), base.get(i)
            lchg, rchg = lh != bh, rh != bh
            if lchg and lh != rh:                      # mudou aqui (num conflito, este computador vence)
                win, m = lc, now
            elif rchg:
                win, m = rc, (r or {}).get("m", now)
            else:
                win, m = lc, (r or {}).get("m", now)
            if win is None:
                if r is not None or bh is not None:
                    tm = m if (r and rc is None) else now
                    if tm >= limit:
                        out_r[i] = {"c": None, "m": tm}
                    changed |= not (r and rc is None)
                continue
            out_l[i] = win
            out_b[i] = h(win)
            out_r[i] = {"c": win, "m": m, "_same": h(win) == rh}
            changed |= h(win) != rh
        return out_l, out_r, out_b, changed

    @staticmethod
    def _mtime(v):
        m = v.get("m", 0)
        return m if type(m) is int and 0 <= m < 2 ** 40 else 0

    @staticmethod
    def _bookmark_ok(c):
        """Favorito vindo do cofre: só texto, e nada de "javascript:"/"data:" (um clique rodaria
        código no site aberto / numa origem opaca)."""
        url = c.get("url") if isinstance(c, dict) else None
        # Espaço/controle no endereço: o motor os descarta ("java\tscript:" vira javascript:),
        # mas o QUrl não; os endereços que o próprio navegador grava nunca os têm
        if not isinstance(url, str) or not url or len(url) > 8192 or any(ord(ch) <= 32 or ord(ch) == 127 for ch in url) \
                or QUrl(url).scheme().lower() in ("javascript", "vbscript", "data"):
            return None
        title, icon, folder = c.get("title", ""), c.get("icon", ""), c.get("folder", "")
        out = {"url": url, "title": title[:1000] if isinstance(title, str) else "",
               "icon": icon if isinstance(icon, str) and len(icon) <= 8192
                              and not icon.startswith(("image:", "qrc:")) else ""}
        if isinstance(folder, str) and folder and len(folder) <= 120:
            out["folder"] = folder
        return out

    @staticmethod
    def _folder_ok(c):
        """Pasta de favoritos vinda do cofre."""
        if not isinstance(c, dict):
            return None
        fid, name = c.get("id"), c.get("name")
        if not isinstance(fid, str) or not fid or len(fid) > 120:
            return None
        if not isinstance(name, str) or not name.strip():
            return None
        parent = c.get("parent", "")
        return {"id": fid, "name": name.strip()[:120],
                "parent": parent[:120] if isinstance(parent, str) and parent != fid else ""}

    def _hash(self, c):
        return self._mac(json.dumps(c, sort_keys=True, ensure_ascii=False)) if c is not None else None

    def _read_vault(self):
        """Lê o cofre da conta: (envelope, etag, é do formato antigo). 404 → (None, None, False)."""
        code, hdrs, body = self._http("GET", self._dav("/" + VAULT_FILE))
        legacy = False
        if code == 404:
            code, hdrs, body = self._http("GET", self._dav("/" + VAULT_LEGACY_FILE))
            legacy = True
        if code == 404:
            return None, None, False
        if code != 200:
            raise RuntimeError(f"Não foi possível ler o cofre (HTTP {code}).")
        return vault_parse(body), (None if legacy else hdrs.get("ETag")), legacy

    def _sync_run(self, snap, mkey, opts, base, attempt=0, restore=None, folder_snap=None):
        try:
            sync_b, sync_p, seen = opts
            if self._sk is None:
                raise RuntimeError("Chave do cofre ausente neste computador.")
            pk = None
            if (sync_p or restore) and mkey is not None:
                sealed = self._kw(lambda kw, h: str(kw.readPassword(h, Passwords.FOLDER, self.PK_ENTRY, APP_ID)))
                try:
                    pk = self._open(mkey, sealed, "sync-pk")
                except Exception:                     # noqa: BLE001
                    pk = None                         # senha mestra trocada noutro lugar: só favoritos
            if restore and pk is None:
                raise RuntimeError("Desbloqueie as senhas para restaurar um backup.")
            self._http("MKCOL", self._dav())
            doc, etag, legacy = self._read_vault()
            if doc is None:
                raise RuntimeError("O cofre sumiu do Nextcloud. Desconecte e conecte de novo para recriá-lo.")
            data = vault_decrypt(doc, self._sk)
            # Contra reversão: o servidor não decifra o cofre, mas pode devolver uma versão antiga
            # (cifrada de verdade). Mesclada, ela apagaria aqui as senhas e favoritos mais novos.
            # Cada gravação sobe "seq"; uma versão abaixo da última vista aqui é recusada.
            seq = data["seq"]
            if seq < seen:
                raise RuntimeError("O Nextcloud entregou uma versão mais antiga do cofre do que a já sincronizada "
                                   "aqui (restauração ou adulteração). Nada foi alterado neste computador.")
            if restore:
                # Restaurar: o conteúdo do backup passa a valer, e a base vira o estado atual deste
                # computador, para a mescla trocar aqui tudo pelo que está no backup.
                code, _, bbody = self._http("GET", self._dav(f"/{VAULT_BACKUP_DIR}/{restore}"))
                if code != 200:
                    raise RuntimeError(f"Não foi possível ler o backup (HTTP {code}).")
                bdata = vault_decrypt(vault_parse(bbody), self._sk)
                # Rede de segurança: o estado de agora vira o backup de hoje (salvo se é ele o restaurado)
                if restore != f"backup-{time.strftime('%Y-%m-%d')}.kvault":
                    self._backup(doc, data, force=True)
                data = dict(bdata, seq=seq)
            now = int(time.time())
            # Tudo o que esta versão não conhece segue adiante intacto
            new_data = dict(data)
            new_base = {"b": base.get("b", {}), "p": base.get("p", {})}
            changed = bool(legacy or restore or doc.get("version") != VAULT_VERSION)
            result = {}

            if sync_b or restore:
                local = {}
                for b in snap:
                    if b.get("url"):
                        item = {"url": b["url"], "title": b.get("title", ""), "icon": b.get("icon", "")}
                        if b.get("folder"):
                            item["folder"] = b["folder"]
                        local[self._mac("b", b["url"])] = item
                remote, raw = {}, {}
                for i, v in data["b"].items():
                    if not isinstance(v, dict):
                        continue
                    c = None if v.get("del") else self._bookmark_ok(v.get("c"))
                    if c is None and not v.get("del"):
                        continue                      # item malformado: ignora
                    remote[i] = {"c": c, "m": self._mtime(v)}
                    raw[i] = v
                b_base = {i: self._hash(c) for i, c in local.items()} if restore else base.get("b", {})
                out_l, out_r, out_b, ch = self._merge(local, remote, b_base, now)
                nb = {}
                for i, v in out_r.items():
                    old = raw.get(i, {})
                    if v["c"] is None:
                        nb[i] = {"del": 1, "m": v["m"]}
                    elif v.get("_same") and old:
                        nb[i] = old                   # inalterado: campos desconhecidos ficam como estão
                    else:
                        extra_c = {k: x for k, x in (old.get("c") or {}).items() if k not in v["c"] and k != "folder"} if isinstance(old.get("c"), dict) else {}
                        nb[i] = {**{k: x for k, x in old.items() if k not in ("c", "m", "del")},
                                 "c": {**extra_c, **v["c"]}, "m": v["m"]}
                new_data["b"] = nb
                new_base["b"] = out_b
                changed |= ch
                # Ordem: a deste computador, depois os que chegaram (mais antigos primeiro)
                order = [self._mac("b", b["url"]) for b in snap if b.get("url")]
                keep = [out_l[i] for i in order if i in out_l]
                seen_ids = set(order)
                extra = sorted((i for i in out_l if i not in seen_ids), key=lambda i: out_r[i]["m"])
                result["bookmarks"] = keep + [out_l[i] for i in extra]
                result["snap"] = snap

                # Pastas de favoritos (coleção "bf" no cofre)
                f_snap = folder_snap if folder_snap is not None else []
                local_f = {self._mac("bf", f["id"]): {"id": f["id"], "name": f["name"], "parent": f.get("parent", "")}
                           for f in f_snap if f.get("id") and f.get("name")}
                remote_f, raw_f = {}, {}
                raw_bf = data.get("bf") if isinstance(data.get("bf"), dict) else {}
                for i, v in raw_bf.items():
                    if not isinstance(v, dict):
                        continue
                    c = None if v.get("del") else self._folder_ok(v.get("c"))
                    if c is None and not v.get("del"):
                        continue
                    remote_f[i] = {"c": c, "m": self._mtime(v)}
                    raw_f[i] = v
                bf_base = {i: self._hash(c) for i, c in local_f.items()} if restore else base.get("bf", {})
                out_fl, out_fr, out_fb, ch_f = self._merge(local_f, remote_f, bf_base, now)
                nbf = {}
                for i, v in out_fr.items():
                    old = raw_f.get(i, {})
                    if v["c"] is None:
                        nbf[i] = {"del": 1, "m": v["m"]}
                    elif v.get("_same") and old:
                        nbf[i] = old
                    else:
                        extra_c = {k: x for k, x in (old.get("c") or {}).items() if k not in v["c"]} if isinstance(old.get("c"), dict) else {}
                        nbf[i] = {**{k: x for k, x in old.items() if k not in ("c", "m", "del")},
                                  "c": {**extra_c, **v["c"]}, "m": v["m"]}
                if nbf or "bf" in data:
                    new_data["bf"] = nbf
                new_base["bf"] = out_fb
                changed |= ch_f
                f_order = [self._mac("bf", f["id"]) for f in f_snap if f.get("id")]
                f_keep = [out_fl[i] for i in f_order if i in out_fl]
                f_seen = set(f_order)
                f_extra = sorted((i for i in out_fl if i not in f_seen), key=lambda i: out_fr[i]["m"])
                result["folders"] = Store._clean_folders(f_keep + [out_fl[i] for i in f_extra])
                result["folder_snap"] = f_snap

            if pk is not None:
                entries = self._kw(lambda kw, h: self._pw._read_all(kw, h, mkey))
                local, kwid = {}, {}
                for e in entries:
                    i = self._mac("p", e["host"], e["user"])
                    local[i] = {"o": e["host"], "u": e["user"], "p": e["password"]}
                    kwid[i] = e["id"]
                remote, blobs, raw, extras = {}, {}, {}, {}
                for i, v in data["p"].items():
                    if not isinstance(v, dict):
                        continue
                    if v.get("del"):
                        remote[i] = {"c": None, "m": self._mtime(v)}
                        raw[i] = v
                        continue
                    try:
                        c = json.loads(self._open(pk, v["s"], i))
                        if not all(isinstance(c[k], str) for k in ("o", "u", "p")):
                            continue
                        remote[i] = {"c": {"o": c["o"], "u": c["u"], "p": c["p"]}, "m": self._mtime(v)}
                        blobs[i], raw[i] = v["s"], v
                        extras[i] = {k: x for k, x in c.items() if k not in ("o", "u", "p")}
                    except Exception:                 # noqa: BLE001 — item corrompido/adulterado: ignora
                        continue
                p_base = {i: self._hash(c) for i, c in local.items()} if restore else base.get("p", {})
                out_l, out_r, out_b, ch = self._merge(local, remote, p_base, now)
                new_p = {}
                for i, v in out_r.items():
                    old = raw.get(i, {})
                    keep_keys = {k: x for k, x in old.items() if k not in ("s", "m", "del")}
                    if v["c"] is None:
                        new_p[i] = {"del": 1, "m": v["m"]}
                    elif v.get("_same") and i in blobs:
                        new_p[i] = old
                    else:
                        s = self._seal(pk, json.dumps({**extras.get(i, {}), **v["c"]}).encode(), i)
                        new_p[i] = {**keep_keys, "s": s, "m": v["m"]}
                new_data["p"] = new_p
                new_base["p"] = out_b
                changed |= ch

                writes = [(kwid.get(i), c) for i, c in out_l.items() if local.get(i) != c]
                deletes = [kwid[i] for i in local if i not in out_l]
                if writes or deletes:
                    def apply(kw, h):
                        for eid, c in writes:
                            self._pw._write(kw, h, mkey, eid or Passwords.PREFIX + secrets.token_hex(12), c["o"], c["u"], c["p"])
                        for eid in deletes:
                            kw.removeEntry(h, Passwords.FOLDER, eid, APP_ID)
                    self._kw(apply)
                    result["passwordsChanged"] = True

            if changed:
                new_data["seq"] = seq + 1
                body_new = vault_encode(doc, new_data, self._sk)
                cond = {"If-Match": etag} if etag else {"If-None-Match": "*"} if legacy else {}
                code, hdrs, _ = self._http("PUT", self._dav("/" + VAULT_FILE), body_new,
                                           {"Content-Type": "application/octet-stream", **cond})
                if code == 412 and attempt < 3:       # outro computador gravou no meio: refaz
                    return self._sync_run(snap, mkey, opts, base, attempt + 1, restore)
                if code not in (200, 201, 204):
                    raise RuntimeError(f"Não foi possível gravar o cofre (HTTP {code}).")
            if not restore:
                self._backup(doc, new_data)
            if legacy:
                self._drop_legacy()
            if time.time() - self._st.get("profile", {}).get("time", 0) > 6 * 3600:
                self._fetch_profile()
            result["base"] = new_base
            result["seq"] = new_data["seq"]
            if restore:
                result["restored"] = restore
            self._post.emit(lambda: self._sync_done(result, None))
        except Exception as exc:                      # noqa: BLE001
            msg = str(exc) or exc.__class__.__name__
            self._post.emit(lambda: self._sync_done(None, msg))

    def _list_entries(self, sub):
        """Arquivos de uma pasta do Konstela no Nextcloud: [{name, size, modified (epoch)}]."""
        code, _, listing = self._http("PROPFIND", self._dav(f"/{sub}/" if sub else "/"), b"", {"Depth": "1"})
        if code not in (207, 200):
            return []
        from email.utils import parsedate_to_datetime
        out = []
        for resp in re.findall(rb"<[^>]*:?response\b.*?</[^>]*:?response>", listing, re.S):
            href = re.search(rb"<[^>]*href>([^<]+)</[^>]*href>", resp)
            if not href:
                continue
            name = urllib.parse.unquote(href.group(1).decode("utf-8", "replace")).rstrip("/").rsplit("/", 1)[-1]
            size = re.search(rb"<[^>]*getcontentlength>(\d+)</", resp)
            mod = re.search(rb"<[^>]*getlastmodified>([^<]+)</", resp)
            try:
                mtime = int(parsedate_to_datetime(mod.group(1).decode()).timestamp()) if mod else 0
            except (TypeError, ValueError):
                mtime = 0
            out.append({"name": name, "size": int(size.group(1)) if size else 0, "modified": mtime})
        return out

    def _list_dir(self, sub):
        return [e["name"] for e in self._list_entries(sub)]

    def _drop_legacy(self):
        """Formato antigo (1.0.2–1.0.7) já convertido: apaga vault.json e os backups vault-*.json."""
        try:
            self._http("DELETE", self._dav("/" + VAULT_LEGACY_FILE))
            for n in self._list_dir(VAULT_BACKUP_DIR):
                if VAULT_LEGACY_BACKUP_RE.match(n):
                    self._http("DELETE", self._dav(f"/{VAULT_BACKUP_DIR}/{n}"))
        except Exception:                             # noqa: BLE001
            pass

    def _backup(self, doc, data, force=False):
        """Uma cópia cifrada por dia em Konstela/backups (formato do cofre, kind "backup"); 7 mais novas."""
        today = time.strftime("%Y-%m-%d")
        if self._st.get("backup") == today and not force:
            return
        try:
            self._http("MKCOL", self._dav("/" + VAULT_BACKUP_DIR))
            name = f"backup-{today}.kvault"
            code, _, _ = self._http("PUT", self._dav(f"/{VAULT_BACKUP_DIR}/{name}"), vault_encode(doc, data, self._sk, "backup"),
                                    {"Content-Type": "application/octet-stream"})
            if code not in (200, 201, 204):
                return
            dates = sorted({m.group(1) for n in self._list_dir(VAULT_BACKUP_DIR) if (m := VAULT_BACKUP_RE.match(n))})
            for d in dates[:-self.KEEP_BACKUPS]:
                self._http("DELETE", self._dav(f"/{VAULT_BACKUP_DIR}/backup-{d}.kvault"))
            self._post.emit(lambda: (self._st.__setitem__("backup", today), self._save_state(), self.refreshBackups()))
        except Exception:                             # noqa: BLE001 — backup não pode derrubar a sincronização
            pass

    # ---- backups: listar e restaurar
    backupsChanged = Signal()
    _backups = []

    @Property("QVariantList", notify=backupsChanged)
    def backups(self):
        return self._backups

    @Slot()
    def refreshBackups(self):
        if self._state != "ready":
            return

        self._backups_loading = True
        self.backupsChanged.emit()

        def work():
            try:
                out = []
                for e in self._list_entries(VAULT_BACKUP_DIR):
                    m = VAULT_BACKUP_RE.match(e["name"])
                    if m:
                        out.append(dict(e, date=m.group(1)))
                out.sort(key=lambda e: e["date"], reverse=True)
            except Exception:                         # noqa: BLE001
                out = []
            self._post.emit(lambda: (setattr(self, "_backups", out), setattr(self, "_backups_loading", False),
                                     setattr(self, "_backups_loaded", True), self.backupsChanged.emit()))
        self._thread(work, "nextcloud-backups")

    _backups_loading = False
    _backups_loaded = False

    @Property(bool, notify=backupsChanged)
    def backupsLoading(self):
        return self._backups_loading

    @Slot(str)
    def deleteBackup(self, name):
        if self._state != "ready" or not VAULT_BACKUP_RE.match(name or ""):
            return

        def work():
            try:
                code, _, _ = self._http("DELETE", self._dav(f"/{VAULT_BACKUP_DIR}/{name}"))
                ok = code in (200, 204, 404)
            except Exception:                         # noqa: BLE001
                ok = False
            if ok and name == f"backup-{time.strftime('%Y-%m-%d')}.kvault":
                self._post.emit(lambda: (self._st.pop("backup", None), self._save_state()))
            self._post.emit(lambda: self.message.emit("Backup excluído" if ok else "Não foi possível excluir o backup.", not ok))
            self._post.emit(self.refreshBackups)
        self._thread(work, "nextcloud-backup-delete")

    @Slot()
    def backupNow(self):
        """Grava (ou atualiza) o backup de hoje com o estado sincronizado agora."""
        if self._state != "ready" or self._busy:
            return
        self._st.pop("backup", None)
        self._manual = True
        self._after_sync = self.refreshBackups
        self.syncNow()

    _after_sync = None

    @Slot(str)
    def restoreBackup(self, name):
        """Troca favoritos e senhas (aqui e no Nextcloud) pelo conteúdo do backup."""
        if self._state != "ready" or self._busy or not VAULT_BACKUP_RE.match(name or ""):
            return

        def go():
            self._busy = True
            self._manual = True
            self._after_sync = self.refreshBackups
            self.stateChanged.emit()
            snap = [dict(b) for b in self._store._bookmarks]
            folder_snap = [dict(f) for f in self._store._settings.get("bookmarkFolders", [])]
            opts = (self._st["bookmarks"], self._st["passwords"], int(self._st.get("seq", 0)))
            base = json.loads(json.dumps(self._st["base"]))
            mkey = self._pw._key
            self._thread(lambda: self._sync_run(snap, mkey, opts, base, restore=name, folder_snap=folder_snap), "nextcloud-restore")
        self._pw._require(go)

    def _sync_done(self, result, error):
        self._busy = False
        manual, self._manual = self._manual, False
        after, self._after_sync = self._after_sync, None
        if error:
            self._error = error
            self.stateChanged.emit()
            if manual:
                self.message.emit("Sincronização: " + error, True)
        else:
            self._error = ""
            if "bookmarks" in result:
                cur = self._store._bookmarks
                if [dict(b) for b in cur] == result["snap"]:
                    if result["bookmarks"] != cur:
                        self._applying = True
                        try:
                            self._store._bookmarks = result["bookmarks"]
                            self._store._emit_bookmarks(emit_history=True)
                        finally:
                            self._applying = False
                else:                                 # mudou durante a sincronização: refaz logo
                    self._again = True
                    result["base"]["b"] = self._st["base"].get("b", {})
            if "folders" in result:
                cur_f = self._store._settings.get("bookmarkFolders", [])
                if [dict(f) for f in cur_f] == result["folder_snap"]:
                    if result["folders"] != cur_f:
                        self._applying = True
                        try:
                            self._store._settings["bookmarkFolders"] = result["folders"]
                            self._store._rebuild_bookmark_index()
                            self._store._folder_rev += 1
                            self._store._save_settings()
                            self._store.foldersChanged.emit()
                        finally:
                            self._applying = False
                else:
                    self._again = True
                    result["base"]["bf"] = self._st["base"].get("bf", {})
            self._st["base"] = result["base"]
            self._st["seq"] = max(int(self._st.get("seq", 0)), result.get("seq", 0))
            self._st["last"] = int(time.time())
            self._save_state()
            if result.get("passwordsChanged"):
                self._applying = True
                try:
                    self._pw.refresh()
                finally:
                    self._applying = False
            self.stateChanged.emit()
            if result.get("restored"):
                d = VAULT_BACKUP_RE.match(result["restored"]).group(1)
                self.message.emit("Backup de %s/%s/%s restaurado" % (d[8:10], d[5:7], d[:4]), False)
            elif after is not None:
                self.message.emit("Backup de hoje gravado no Nextcloud", False)
        if after is not None:
            after()
        elif not error and not self._backups_loaded:
            self.refreshBackups()
        if self._again and self._state == "ready":
            self._soon.start()

    # ---- estado para o QML
    @Property(str, notify=stateChanged)
    def state(self):
        return self._state

    @Property(str, notify=stateChanged)
    def mode(self):
        return self._mode

    @Property(bool, notify=stateChanged)
    def busy(self):
        return self._busy

    @Property(str, notify=stateChanged)
    def error(self):
        return self._error

    @Property("QVariantMap", notify=stateChanged)
    def profile(self):
        p = dict(self._st.get("profile", {}))
        if p.get("avatar") and self._avatar_file.exists():
            p["avatarUrl"] = QUrl.fromLocalFile(str(self._avatar_file)).toString() + f"?v={p['avatar']}"
        if self._acct:
            p.setdefault("user", self._acct["user"])
            p.setdefault("server", QUrl(self._acct["server"]).host())
        # Linhas para a interface, sem repetição: no Nextcloud o nome e o e-mail às vezes são o
        # mesmo texto (ex.: conta criada com o e-mail). O nome de usuário vai à parte (abaixo).
        lines, seen = [], set()
        for v in (p.get("name"), p.get("email")):
            v = str(v or "").strip()
            if v and v.casefold() not in seen:
                seen.add(v.casefold())
                lines.append(v)
        user = str(p.get("user") or "").strip()
        p["title"] = lines[0] if lines else (user or "Conta do Nextcloud")
        p["details"] = lines[1:]
        p["user"] = user
        # Mostrar o nome de usuário à parte só quando acrescenta algo (não repete título nem linhas)
        p["showUser"] = bool(user) and user.casefold() not in seen and user.casefold() != p["title"].casefold()
        return p

    @Property(int, notify=stateChanged)
    def lastSync(self):
        return int(self._st.get("last", 0))

    @Property("QVariantMap", constant=True)
    def hint(self):
        return nextcloud_hint()

    @Property(bool, notify=stateChanged)
    def syncBookmarks(self):
        return bool(self._st["bookmarks"])

    @Slot(bool)
    def setSyncBookmarks(self, on):
        self._st["bookmarks"] = bool(on)
        self._save_state()
        self.stateChanged.emit()
        self._changed()

    @Property(bool, notify=stateChanged)
    def syncPasswords(self):
        return bool(self._st["passwords"])

    @Slot(bool)
    def setSyncPasswords(self, on):
        self._st["passwords"] = bool(on)
        self._save_state()
        self.stateChanged.emit()
        self._changed()


# ------------------------------------------------------ bloqueador
class AdBlocker(QWebEngineUrlRequestInterceptor):
    """Bloqueador de anúncios e rastreadores (EasyList, EasyPrivacy, EasyList Português, Peter Lowe).

    - Rede: bloqueia servidores de anúncio/rastreio de terceiros (regras “||dominio^”) e
      caminhos de anúncio, inclusive no próprio site (regras “||dominio/caminho”).
    - Cosmético: esconde as caixas de anúncio que sobram na página (regras “##seletor”),
      genéricas e por site, respeitando as exceções (“#@#”) das listas.
    """

    statsChanged = Signal()
    cosmeticScriptChanged = Signal()
    _listsReady = Signal(object, str)

    def __init__(self, store: Store, cache_dir: Path):
        super().__init__()
        self._store = store
        self._file = cache_dir / "adblock.json"
        self._block, self._allow = set(), set()
        self._paths, self._paths3p, self._path_re = {}, {}, {}
        self._generic, self._generic_except = [], {}
        self._cosmetic, self._cosmetic_except = {}, {}
        self._counts, self._total, self._updated = {}, 0, 0
        self._status = "Carregando listas…"
        self._updating = False
        self._emit = QTimer(self)
        self._emit.setSingleShot(True)
        self._emit.setInterval(300)
        self._emit.timeout.connect(self.statsChanged)
        self._listsReady.connect(self._apply, Qt.QueuedConnection)
        self._user = self.parse("")
        self._has_user_rules = False
        self._script = None
        self._script_key = (store.adblockEnabled, tuple(store.adblockAllow))
        self._load_user()
        store.userRulesChanged.connect(self._load_user)
        store.prefsChanged.connect(self._prefs_changed)
        store.adblockListsChanged.connect(self._lists_changed)
        self._cache_lists = None
        fresh = self._load_cache()
        if not self._block or not fresh or time.time() - self._updated > ADBLOCK_MAX_AGE \
                or (self._cache_lists is not None and self._cache_lists != sorted(store.enabled_lists())):
            self.update()

    def _load_user(self):
        """Regras próprias (as de "Bloquear elemento" e as que você escrever): valem na hora."""
        self._user = self.parse("\n".join(self._store.userRules))
        self._has_user_rules = bool(self._user["block"] or self._user["allow"]
                                    or self._user["paths"] or self._user["paths3p"])
        self._user_re = {}
        self._script_stale()
        self.statsChanged.emit()

    def _lists_changed(self):
        QTimer.singleShot(800, self.update)       # junta vários cliques num download só

    # ---- listas
    def _set_data(self, d):
        self._block, self._allow = set(d["block"]), set(d["allow"])
        self._paths = d.get("paths", {})
        self._paths3p = d.get("paths3p", {})
        self._path_re = {}
        self._generic = d.get("generic", [])
        self._generic_except = {k: set(v) for k, v in d.get("genericExcept", {}).items()}
        self._cosmetic = d.get("cosmetic", {})
        self._cosmetic_except = d.get("cosmeticExcept", {})
        self._script_stale()

    def _load_cache(self):
        try:
            data = json.loads(self._file.read_text(encoding="utf-8"))
            self._set_data(data)
            self._updated = data["updated"]
            self._cache_lists = data.get("lists")
            self._status = self._describe()
            return data.get("format") == ADBLOCK_FORMAT
        except (OSError, ValueError, KeyError):
            return False

    def _describe(self):
        when = time.strftime("%d/%m/%Y", time.localtime(self._updated)) if self._updated else "nunca"
        n_paths = sum(len(v) for v in self._paths.values()) + sum(len(v) for v in self._paths3p.values())
        n_cos = len(self._generic) + sum(len(v) for v in self._cosmetic.values())
        return (f"{len(self._block):,} domínios · {n_paths:,} caminhos · {n_cos:,} regras visuais"
                f" · listas de {when}").replace(",", ".")

    @staticmethod
    def parse(text):
        skip_opts = ("domain=", "~third-party", "first-party", "1p", "badfilter", "redirect",
                     "removeparam", "csp", "header", "permissions", "denyallow", "to=", "from=",
                     "document", "popup", "match-case", "replace", "urltransform", "elemhide",
                     "generichide", "specifichide", "rewrite",
                     # AdGuard: limpam cookies/cabeçalhos/JSON ou mudam o modo furtivo, não bloqueiam
                     "~3p", "stealth", "cookie", "removeheader", "jsonprune", "xmlprune", "hls", "app=", "network",
                     "extension", "content", "jsinject", "urlblock", "empty", "mp4", "referrerpolicy", "path=",
                     "method=", "now", "permissions")
        d = {"block": set(), "allow": set(), "paths": {}, "paths3p": {}, "generic": set(), "genericExcept": {},
             "cosmetic": {}, "cosmeticExcept": {}}
        for line in text.splitlines():
            line = line.strip()
            if not line or line[0] in "![":
                continue
            # ---- cosméticas: "dominios##seletor" e exceções "dominios#@#seletor"
            if "##" in line or "#@#" in line:
                exc = "#@#" in line
                doms, _, sel = line.partition("#@#" if exc else "##")
                sel = sel.strip()
                if not sel or any(x in sel for x in COSMETIC_UNSUPPORTED) or "#?#" in line or "#$#" in line \
                        or not cosmetic_selector_ok(sel):
                    continue
                inc = [x.lower() for x in doms.split(",") if x and not x.startswith("~")]
                excl = [x[1:].lower() for x in doms.split(",") if x.startswith("~")]
                if exc:
                    for dm in inc:
                        d["cosmeticExcept"].setdefault(dm, set()).add(sel)
                elif inc:
                    for dm in inc:
                        d["cosmetic"].setdefault(dm, set()).add(sel)
                else:
                    d["generic"].add(sel)
                    if excl:
                        d["genericExcept"].setdefault(sel, set()).update(excl)
                continue
            if "#" in line:
                continue
            exception = line.startswith("@@")
            if exception:
                line = line[2:]
            if not line.startswith("||"):
                continue
            rule, _, opts = line[2:].partition("$")
            if opts and any(o.strip().startswith(skip_opts) for o in opts.split(",")):
                continue
            # ---- caminho: "||dominio/caminho" (só bloqueio; exceções de caminho são ignoradas)
            host, sep, path = rule.partition("/")
            if sep and not exception:
                host = host.lower().rstrip("^")
                if host and "." in host and not any(c in host for c in "*^|:?=&~"):
                    third = any(o.strip() in ("third-party", "3p") for o in opts.split(","))
                    d["paths3p" if third else "paths"].setdefault(host, set()).add("/" + path.rstrip("|"))
                continue
            if rule.endswith("^|"):
                rule = rule[:-2]
            elif rule.endswith("^"):
                rule = rule[:-1]
            if not rule or "." not in rule or any(c in rule for c in "/*^|:?=&~"):
                continue
            d["allow" if exception else "block"].add(rule.lower())
        return d

    @Slot()
    def update(self):
        if self._updating:
            return
        self._updating = True
        self._status = "Atualizando listas…"
        self.statsChanged.emit()

        def work():
            total, errors = None, []
            for list_id in self._store.enabled_lists():
                name, url = ADBLOCK_LISTS[list_id]
                try:
                    req = urllib.request.Request(url, headers={"User-Agent": "Konstela"})
                    with urllib.request.urlopen(req, timeout=30) as r:
                        d = self.parse(r.read().decode("utf-8", "replace"))
                except Exception as exc:          # noqa: BLE001
                    errors.append(f"{name}: {exc}")
                    continue
                if total is None:
                    total = d
                    continue
                for k in ("block", "allow", "generic"):
                    total[k] |= d[k]
                for k in ("paths", "paths3p", "genericExcept", "cosmetic", "cosmeticExcept"):
                    for key, val in d[k].items():
                        total[k].setdefault(key, set()).update(val)
            if total:
                total = {k: (sorted(v) if isinstance(v, set) else {a: sorted(b) for a, b in v.items()})
                         for k, v in total.items()}
            self._listsReady.emit(total, "; ".join(errors))

        threading.Thread(target=work, daemon=True, name="adblock-update").start()

    @Slot(object, str)
    def _apply(self, data, error):
        self._updating = False
        if data and data["block"]:
            self._set_data(data)
            self._updated = int(time.time())
            self._file.parent.mkdir(parents=True, exist_ok=True)
            self._cache_lists = sorted(self._store.enabled_lists())
            write_private(self._file, json.dumps(dict(data, updated=self._updated, format=ADBLOCK_FORMAT,
                                                      lists=self._cache_lists)))
        self._status = self._describe() + (f" · erro: {error}" if error else "")
        self.statsChanged.emit()

    # ---- bloqueio
    @staticmethod
    def _suffixes(host):
        parts = host.split(".")
        return [".".join(parts[i:]) for i in range(len(parts) - 1)]

    # Casamento de curinga SEM backtracking: cada pedaço entre "*" vira uma regex sem
    # quantificadores, procurada da esquerda para a direita (custo linear no tamanho do caminho).
    # Uma regex única com ".*" alternados explodia com caminhos longos (ReDoS: qualquer página
    # travava o navegador pedindo uma URL feita para isso).
    PATH_MAX = 2048
    _SEP = r"(?:[/?&=:]|$)"

    def _path_patterns(self, host, table, cache=None):
        cache = self._path_re if cache is None else cache
        key = (id(table), host)
        pats = cache.get(key)
        if pats is None:
            pats = []
            for pat in table.get(host, ()):
                parts = [re.compile(re.escape(seg).replace(r"\^", self._SEP)) if seg else None
                         for seg in pat.split("*")]
                pats.append(parts)
            cache[key] = pats
        return pats

    @staticmethod
    def _wild_match(parts, path):
        """parts[0] ancorado no início; os demais em sequência, cada um na 1ª ocorrência."""
        first = parts[0]
        if first is None:
            pos = 0
        else:
            m = first.match(path)
            if not m:
                return False
            pos = m.end()
        for rx in parts[1:]:
            if rx is None:
                continue
            m = rx.search(path, pos)
            if not m:
                return False
            pos = m.end()
        return True

    def _path_hit_suffixes(self, suffixes, path, third_party):
        path = path[:self.PATH_MAX]
        for table in ((self._paths, self._paths3p) if third_party else (self._paths,)):
            for h in suffixes:
                if h in table:
                    for parts in self._path_patterns(h, table):
                        if self._wild_match(parts, path):
                            return True
        return False

    def _user_path_hit_suffixes(self, suffixes, path, third_party):
        u = self._user
        if not u["paths"] and not u["paths3p"]:
            return False
        path = path[:self.PATH_MAX]
        for table in ((u["paths"], u["paths3p"]) if third_party else (u["paths"],)):
            for h in suffixes:
                if h in table and any(self._wild_match(p, path) for p in self._path_patterns(h, table, self._user_re)):
                    return True
        return False

    def interceptRequest(self, info):
        url = info.requestUrl()
        host = url.host().lower()
        if host in UA_QUIRK_HOSTS:                  # login do Google: identidade de Firefox
            info.setHttpHeader(b"User-Agent", FIREFOX_UA.encode())
            for h in BASIC_CLIENT_HINTS:
                info.setHttpHeader(h, b"")
            if info.resourceType() in (QWebEngineUrlRequestInfo.ResourceTypeMainFrame,
                                       QWebEngineUrlRequestInfo.ResourceTypeSubFrame):
                info.setHttpHeader(b"Accept", FIREFOX_ACCEPT)
        if not self._store.adblockEnabled or not (self._block or self._has_user_rules):
            return
        if info.resourceType() == QWebEngineUrlRequestInfo.ResourceTypeMainFrame:
            self._counts[host] = 0                   # nova página: zera o contador do site
            self._emit.start()
            return
        site = info.firstPartyUrl().host().lower()
        if site and self._store.isAdblockAllowed(site):
            return
        suffixes = self._suffixes(host)
        allow = self._allow
        for h in suffixes:
            if h in allow:
                return
        if self._has_user_rules:
            u_allow = self._user["allow"]
            if u_allow and any(h in u_allow for h in suffixes):
                return
        third_party = host != site
        if third_party:
            block = self._block
            if any(h in block for h in suffixes):
                info.block(True)
                self._counts[site] = self._counts.get(site, 0) + 1
                self._total += 1
                self._emit.start()
                return
            if self._has_user_rules:
                u_block = self._user["block"]
                if u_block and any(h in u_block for h in suffixes):
                    info.block(True)
                    self._counts[site] = self._counts.get(site, 0) + 1
                    self._total += 1
                    self._emit.start()
                    return
        has_path = any(h in self._paths for h in suffixes) or (third_party and any(h in self._paths3p for h in suffixes))
        has_u_path = self._has_user_rules and (any(h in self._user["paths"] for h in suffixes)
                                               or (third_party and any(h in self._user["paths3p"] for h in suffixes)))
        if not has_path and not has_u_path:
            return
        path = url.path(QUrl.FullyEncoded) + ("?" + url.query(QUrl.FullyEncoded) if url.hasQuery() else "")
        if (has_path and self._path_hit_suffixes(suffixes, path, third_party)) \
                or (has_u_path and self._user_path_hit_suffixes(suffixes, path, third_party)):
            info.block(True)
            self._counts[site] = self._counts.get(site, 0) + 1
            self._total += 1
            self._emit.start()

    def forget_private(self):
        """Fim da sessão anônima: os contadores por site guardam quais sites foram abertos."""
        self._counts.clear()
        self._emit.start()

    @Slot(result=str)
    def pickerScript(self):
        if not hasattr(self, "_picker"):
            self._picker = (BASE_DIR / "js" / "picker.js").read_text(encoding="utf-8")
        return self._picker

    # ---- cosmético: CSS que esconde as caixas de anúncio que sobram nas páginas
    # Inserir uma folha de estilo obriga o navegador a refazer o estilo e o layout da página
    # inteira, e o custo cresce com o tamanho dela (centenas de ms numa página grande, mesmo com
    # uma regra só). Por isso o CSS entra uma vez, no instante em que o documento nasce, ainda
    # vazio: um script do perfil traz as regras e monta a folha do site ali mesmo, sem ida e volta
    # ao navegador. As regras genéricas vão como lista; as de cada site, numa string só, onde o
    # script procura o domínio atual sem interpretar o resto.
    def _prefs_changed(self):
        key = (self._store.adblockEnabled, tuple(self._store.adblockAllow))
        if key != self._script_key:
            self._script_key = key
            self._script_stale()

    def _script_stale(self):
        if self._script is not None:
            self._script = None
            self.cosmeticScriptChanged.emit()

    @Slot(result=str)
    def cosmeticScript(self):
        if self._script is None:
            self._script = self._build_script()
        return self._script

    def _build_script(self):
        if not self._store.adblockEnabled:
            return "/* Konstela: bloqueador desligado */"
        ok = cosmetic_selector_ok
        sep = ("\u0001", "\u0002", "\u0003")

        def blob(table):
            # "\1dominio\2seletor\3seletor\1dominio…": achar um domínio é um indexOf
            parts = [""]
            for host, sels in table.items():
                good = [x for x in sels if ok(x) and not any(c in x for c in sep)]
                if good and not any(c in host for c in sep):
                    parts.append(host + "\u0002" + "\u0003".join(good))
            return "\u0001".join(parts) + "\u0001"

        u = self._user
        data = {
            "g": [x for x in self._generic if ok(x)],
            "ge": {k: sorted(v) for k, v in self._generic_except.items()},
            "x": {k: list(v) for k, v in self._cosmetic_except.items()},
            "ug": [x for x in u["generic"] if ok(x)],
            "ux": {k: list(v) for k, v in u["cosmeticExcept"].items()},
            "allow": list(self._store.adblockAllow),
        }
        # JSON.parse de uma string é bem mais rápido que um literal JavaScript do mesmo tamanho
        return COSMETIC_SCRIPT.replace("@DATA@", json.dumps(json.dumps(data, ensure_ascii=False))) \
            .replace("@SITES@", json.dumps(blob(self._cosmetic), ensure_ascii=False)) \
            .replace("@USERSITES@", json.dumps(blob(u["cosmetic"]), ensure_ascii=False))

    # ---- estado para o QML
    @Property(str, notify=statsChanged)
    def status(self):
        return self._status

    @Property(bool, notify=statsChanged)
    def updating(self):
        return self._updating

    @Property(int, notify=statsChanged)
    def totalBlocked(self):
        return self._total

    @Slot(str, result=int)
    def blockedFor(self, host):
        return self._counts.get(host, 0)

    @Slot(str, result=bool)
    def isHostBlocked(self, host_or_url):
        if not self._store.adblockEnabled or not (self._block or self._has_user_rules):
            return False
        raw = (host_or_url or "").strip()
        host = QUrl(raw).host().lower() if "://" in raw else raw.lower()
        if not host or self._store.isAdblockAllowed(host):
            return False
        suffixes = self._suffixes(host)
        if any(h in self._allow for h in suffixes):
            return False
        if self._has_user_rules and any(h in self._user["allow"] for h in suffixes):
            return False
        if any(h in self._block for h in suffixes):
            return True
        if self._has_user_rules and any(h in self._user["block"] for h in suffixes):
            return True
        return False


# ------------------------------------------------------- extensões
class Extensions(QObject):
    """Suporte experimental do QtWebEngine (6.10+) a extensões do Chrome (Manifest V3)."""

    changed = Signal()
    message = Signal(str)

    def __init__(self, profile):
        super().__init__()
        self._m = profile.extensionManager() if hasattr(profile, "extensionManager") else None
        if self._m is not None:
            self._m.installFinished.connect(lambda info: self._done(info, "instalada"))
            self._m.loadFinished.connect(lambda info: self._done(info, "carregada"))
            self._m.uninstallFinished.connect(lambda info: self._done(info, "removida"))
            self._m.unloadFinished.connect(lambda info: self._done(info, "descarregada"))
            # Garante que as extensões instaladas estejam ativas ao abrir o navegador.
            for info in self._m.extensions():
                if info.isInstalled() and not info.isLoaded():
                    self._m.loadExtension(info.path())

    def _done(self, info, what):
        err = info.error()
        self.message.emit(f"Erro na extensão: {err}" if err else f"Extensão “{info.name()}” {what}")
        self.changed.emit()

    def _find(self, ext_id):
        if self._m is None:
            return None
        return next((i for i in self._m.extensions() if i.id() == ext_id), None)

    @Property(bool, constant=True)
    def available(self):
        return self._m is not None

    @Property(str, constant=True)
    def installPath(self):
        return self._m.installPath() if self._m is not None else ""

    @Property("QVariantList", notify=changed)
    def items(self):
        if self._m is None:
            return []
        return [{
            "id": i.id(), "name": i.name(), "description": i.description(),
            "enabled": i.isEnabled(), "loaded": i.isLoaded(), "installed": i.isInstalled(),
            "error": i.error(), "popupUrl": i.actionPopupUrl().toString(), "path": i.path(),
        } for i in self._m.extensions()]

    @staticmethod
    def _local(path_or_url):
        return QUrl(path_or_url).toLocalFile() if path_or_url.startswith("file:") else path_or_url

    @Slot(str)
    def install(self, path_or_url):
        """Instala de uma pasta descompactada ou de um arquivo .zip/.crx."""
        if self._m is not None:
            self._m.installExtension(self._local(path_or_url))

    @Slot(str, bool)
    def setEnabled(self, ext_id, on):
        info = self._find(ext_id)
        if info is not None:
            self._m.setExtensionEnabled(info, on)
            self.changed.emit()

    @Slot(str)
    def remove(self, ext_id):
        info = self._find(ext_id)
        if info is None:
            return
        if info.isInstalled():
            self._m.uninstallExtension(info)
        else:
            self._m.unloadExtension(info)


# --------------------------------------------------- aba anônima
class Privacy(QObject):
    """Sessões anônimas descartáveis.

    Cada sessão anônima usa um perfil em memória novo. Quando a última aba anônima
    fecha, o QML destrói esse perfil (levando cookies, localStorage, IndexedDB,
    cache, service workers e permissões da sessão) e cria outro limpo; aqui só
    configuramos o perfil novo e apagamos o que o próprio Konstela gravou.
    """

    def __init__(self, adblock, notifier):
        super().__init__()
        self._adblock = adblock
        self._notifier = notifier
        self.permissions = None
        self.security_log = None

    @Slot(QObject)
    def setupProfile(self, profile):
        # Garantia: o perfil anônimo tem de ser descartável (só memória). Se não for, é melhor
        # fechar do que gravar uma sessão anônima no disco.
        if not profile.isOffTheRecord():
            print("Konstela: o perfil anônimo não é off-the-record; encerrando por segurança.", file=sys.stderr)
            QGuiApplication.exit(3)
            return
        configure_profile(profile)
        profile.setUrlRequestInterceptor(self._adblock)
        profile.presentNotification.connect(self._notifier.present_private)
        if self.permissions is not None:
            self.permissions.setIncognitoProfile(profile)

    @Slot(QObject)
    def endSession(self, profile):
        if profile is not None:
            profile.cookieStore().deleteAllCookies()
            profile.clearHttpCache()
        self._notifier.forget_private()
        self._adblock.forget_private()
        if self.security_log is not None:
            self.security_log.forget_private()


# ------------------------------------------------------ programas externos
class PortalPrinter(QObject):
    """Imprime pelo portal do Plasma (org.freedesktop.portal.Print): o diálogo de impressão é o do
    sistema e roda FORA do isolamento, que não acessa impressoras. O QML gera o PDF da página
    (WebEngineView.printToPdf) num arquivo temporário; daqui ele vai para o portal."""

    finished = Signal(bool, str)        # deu certo, mensagem

    def __init__(self, cache_dir: Path):
        super().__init__()
        self._dir = cache_dir / "print"
        self._jobs = {}                  # caminho do Request → (arquivo, título)

    @Slot(result=str)
    def tempPath(self):
        self._dir.mkdir(parents=True, exist_ok=True)
        os.chmod(self._dir, 0o700)
        for old in self._dir.glob("*.pdf"):          # sobras de impressões anteriores
            if time.time() - old.stat().st_mtime > 3600:
                old.unlink(missing_ok=True)
        return str(self._dir / f"pagina-{secrets.token_hex(6)}.pdf")

    def _bus(self):
        from PySide6.QtDBus import QDBusConnection
        return QDBusConnection.sessionBus()

    def _request_path(self, token):
        sender = self._bus().baseService().lstrip(":").replace(".", "_")
        return f"/org/freedesktop/portal/desktop/request/{sender}/{token}"

    def _call(self, method, args):
        from PySide6.QtDBus import QDBus
        msg = QDBusMessage.createMethodCall("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
                                            "org.freedesktop.portal.Print", method)
        msg.setArguments(args)
        return self._bus().call(msg, QDBus.CallMode.Block, 30000)

    @Slot(str, str)
    def printPdf(self, path, title):
        p = Path(path)
        if p.parent != self._dir or not p.is_file():
            self.finished.emit(False, "O arquivo da impressão não foi gerado.")
            return
        token = "konstela" + secrets.token_hex(6)
        req = self._request_path(token)
        # Assina a resposta ANTES de pedir (o portal pode responder muito rápido)
        self._bus().connect("org.freedesktop.portal.Desktop", req, "org.freedesktop.portal.Request",
                            "Response", self, SLOT("_prepared(uint,QVariantMap)"))
        self._jobs[req] = (p, title or "Página")
        reply = self._call("PreparePrint", ["", title or "Página", {}, {}, {"handle_token": token, "modal": True}])
        if reply.type() == QDBusMessage.MessageType.ErrorMessage:
            self._jobs.pop(req, None)
            p.unlink(missing_ok=True)
            self.finished.emit(False, "O portal de impressão não respondeu: " + reply.errorMessage())

    @Slot("uint", "QVariantMap")
    def _prepared(self, response, results):
        # O Qt não informa de qual Request veio a resposta: usa o pedido pendente (um por vez)
        if not self._jobs:
            return
        req, (path, title) = next(iter(self._jobs.items()))
        self._jobs.pop(req)
        self._bus().disconnect("org.freedesktop.portal.Desktop", req, "org.freedesktop.portal.Request",
                               "Response", self, SLOT("_prepared(uint,QVariantMap)"))
        try:
            if response != 0:
                self.finished.emit(False, "")              # cancelado no diálogo
                return
            from PySide6.QtDBus import QDBusUnixFileDescriptor
            fd = os.open(path, os.O_RDONLY)
            try:
                token = "konstela" + secrets.token_hex(6)
                reply = self._call("Print", ["", title, QDBusUnixFileDescriptor(fd),
                                             {"token": results.get("token", 0), "handle_token": token}])
            finally:
                os.close(fd)
            ok = reply.type() != QDBusMessage.MessageType.ErrorMessage
            self.finished.emit(ok, "Enviado para impressão" if ok else "Falha ao imprimir: " + reply.errorMessage())
        finally:
            path.unlink(missing_ok=True)


def _show_folder_in_file_manager(path, _bus=None):
    """Abre uma pasta direto no gerenciador de arquivos padrão (org.freedesktop.FileManager1).
    No xdg-desktop-portal-kde, o portal OpenURI.OpenDirectory chama o Dolphin com --select,
    o que abre a pasta-mãe com a pasta selecionada (a Home, para Downloads) em vez de entrar
    nela. ShowFolders abre a própria pasta, como o xdg-open faz fora do isolamento."""
    from PySide6.QtDBus import QDBus, QDBusConnection, QDBusMessage
    try:
        msg = QDBusMessage.createMethodCall("org.freedesktop.FileManager1", "/org/freedesktop/FileManager1",
                                            "org.freedesktop.FileManager1", "ShowFolders")
        msg.setArguments([[QUrl.fromLocalFile(path).toString()],
                          os.environ.get("XDG_ACTIVATION_TOKEN") or os.environ.get("DESKTOP_STARTUP_ID") or ""])
        bus = _bus if _bus is not None else QDBusConnection.sessionBus()
        reply = bus.call(msg, QDBus.CallMode.Block, 3000)
        return reply.type() == QDBusMessage.MessageType.ReplyMessage
    except Exception as exc:                          # noqa: BLE001  (sem barramento: usa o portal)
        print(f"Konstela: falha ao abrir a pasta {path!r} pelo FileManager1: {exc}", file=sys.stderr)
        return False


def _open_portal_fd(method, path):
    """Abre arquivo ou pasta local pelo portal OpenURI (OpenFile/OpenDirectory) via fd."""
    from PySide6.QtDBus import QDBus, QDBusConnection, QDBusMessage, QDBusUnixFileDescriptor
    try:
        fd = os.open(path, os.O_RDONLY | os.O_CLOEXEC)
    except OSError as exc:
        print(f"Konstela: falha ao abrir {path!r} via {method}: {exc}", file=sys.stderr)
        return
    try:
        msg = QDBusMessage.createMethodCall("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
                                            "org.freedesktop.portal.OpenURI", method)
        msg.setArguments(["", QDBusUnixFileDescriptor(fd), {}])
        QDBusConnection.sessionBus().call(msg, QDBus.CallMode.NoBlock)
    finally:
        os.close(fd)


def open_externally(uri):
    """Fora do isolamento: xdg-open. Dentro: portal OpenURI do Plasma (o aplicativo abre FORA
    da caixa de areia do navegador, como deve ser). Para caminhos locais, o portal exige
    OpenFile/OpenDirectory com file descriptor em vez de file:// no OpenURI."""
    if not os.environ.get("KONSTELA_SANDBOXED"):
        QProcess.startDetached("xdg-open", [uri])
        return
    qurl = QUrl(uri)
    if qurl.isLocalFile():
        path = qurl.toLocalFile()
        if os.path.isdir(path):
            if _show_folder_in_file_manager(path):
                return
            _open_portal_fd("OpenDirectory", path)
            return
        _open_portal_fd("OpenFile", path)
        return
    from PySide6.QtDBus import QDBus, QDBusConnection, QDBusMessage
    msg = QDBusMessage.createMethodCall("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
                                        "org.freedesktop.portal.OpenURI", "OpenURI")
    msg.setArguments(["", uri, {}])
    QDBusConnection.sessionBus().call(msg, QDBus.CallMode.NoBlock)


# ------------------------------------------------------ downloads
_MIME_DB = QMimeDatabase()
_NAME_SNEAKY = re.compile("[\x00-\x1f\x7f-\x9f\u061c\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff]")


def safe_download_name(name):
    raw = str(name or "")
    parts = [p for p in re.split(r"[/\\]", raw) if p not in ("", ".")]
    traversal = ".." in parts or raw.startswith(("/", "\\", "~")) or len(parts) > 1
    base = parts[-1] if parts else ""
    if base == "..":
        base = ""
    base = _NAME_SNEAKY.sub("", base).strip().lstrip(".").strip()   # sem arquivo oculto nem disfarce
    base = base[:200] or "download"
    return {"name": base, "traversal": traversal, "changed": base != raw}


# ------------------------------------------------------ certificados
class Security(QObject):
    """Busca os dados do certificado de um site (emissor, validade) para o painel do cadeado.

    A verificação de verdade é feita pelo Chromium ao carregar a página; aqui é só uma
    consulta separada para mostrar os detalhes, já que o QtWebEngine não expõe o
    certificado da página carregada.
    """

    certificateReady = Signal(str, "QVariantMap")     # "host:porta", dados
    overriddenChanged = Signal()
    _done = Signal(str, object)

    def __init__(self):
        super().__init__()
        self._cache = {}
        self._overridden = set()          # só na memória: some ao fechar o navegador
        self._done.connect(self._finish, Qt.QueuedConnection)

    @Property("QVariantList", notify=overriddenChanged)
    def overridden(self):
        return sorted(self._overridden)

    @Slot(str, result=bool)
    def isOverridden(self, host):
        return host in self._overridden

    @Slot(str, str, str, result="QVariantMap")
    def vetDownload(self, directory, name, expected):
        """Confere o destino final de um download. O motor separa "../x" em pasta (Downloads/..)
        e nome (x), então é preciso olhar o caminho inteiro, não só o nome.
        Devolve {ok, name, raw}: ok=False → o destino sai da pasta de Downloads."""
        safe = safe_download_name(name)
        raw = os.path.join(directory or "", name or "")
        try:
            base = os.path.realpath(expected)
            target = os.path.realpath(raw)
            inside = os.path.commonpath([base, target]) == base and os.path.dirname(target) == base
        except (ValueError, OSError):
            inside = False
        return {"ok": inside and not safe["traversal"], "name": safe["name"], "raw": raw}

    @Slot(str)
    def markOverridden(self, host):
        self._overridden.add(host)
        self.overriddenChanged.emit()

    @Slot()
    def forgetPrivate(self):
        """Fim da sessão anônima: esquece as exceções de certificado aceitas nela e os
        certificados consultados (o cache mistura sites das duas sessões)."""
        self._overridden = {h for h in self._overridden if not h.startswith("private:")}
        self._cache.clear()
        self.overriddenChanged.emit()

    MAX_CACHE = 256

    @Slot(str, object)
    def _finish(self, key, info):
        if len(self._cache) >= self.MAX_CACHE and key not in self._cache:
            self._cache.pop(next(iter(self._cache)))
        self._cache[key] = info
        self.certificateReady.emit(key, info)

    @staticmethod
    def _fetch(host, port, verify):
        ctx = ssl.create_default_context()
        if not verify:
            ctx.check_hostname = False
            ctx.verify_mode = ssl.CERT_NONE
        with socket.create_connection((host, port), timeout=8) as sock, \
                ctx.wrap_socket(sock, server_hostname=host) as tls:
            return tls.getpeercert(binary_form=True), tls.version() or ""

    @staticmethod
    def _describe(cert, protocol="", verified=False, error=""):
        first = lambda vals: vals[0] if vals else ""
        return {
            "ok": True,
            "subject": first(cert.subjectInfo(QSslCertificate.SubjectInfo.CommonName)),
            "issuer": first(cert.issuerInfo(QSslCertificate.SubjectInfo.Organization))
                      or first(cert.issuerInfo(QSslCertificate.SubjectInfo.CommonName)),
            "validFrom": cert.effectiveDate().toString("dd/MM/yyyy"),
            "validTo": cert.expiryDate().toString("dd/MM/yyyy"),
            "protocol": protocol,
            "verified": verified,
            "error": error,
        }

    @Slot("QVariant", result="QVariantMap")
    def certFromError(self, error):
        """Dados do certificado que o PRÓPRIO motor recebeu (cadeia do erro). Uma consulta
        separada poderia ver outro certificado: um atacante no meio do caminho mostra o
        verdadeiro a ela e o falso ao navegador, e a tela de aviso pareceria alarme falso."""
        try:
            chain = error.certificateChain()
            if chain:
                return self._describe(chain[0], error=error.description())
        except Exception:                 # noqa: BLE001 — sem cadeia: a tela mostra só o erro
            pass
        return {}

    @Slot(str, int)
    def inspect(self, host, port):
        # Só nomes de host de verdade (nada de "usuário@host", barras ou espaços)
        if not re.fullmatch(r"[A-Za-z0-9.\-]{1,253}|\[[0-9A-Fa-f:.]{2,45}\]", host or "") or not 0 < int(port) < 65536:
            return
        key = f"{host}:{port}"
        if key in self._cache:
            self.certificateReady.emit(key, self._cache[key])
            return

        def work():
            try:
                verified, error = True, ""
                try:
                    der, protocol = self._fetch(host, port, verify=True)
                except ssl.SSLCertVerificationError as exc:
                    # Sem verificação só para conseguir ler e mostrar o certificado recusado.
                    verified, error = False, exc.verify_message or str(exc)
                    der, protocol = self._fetch(host, port, verify=False)
                cert = QSslCertificate(der, QSsl.EncodingFormat.Der)
                first = lambda vals: vals[0] if vals else ""
                info = {
                    "ok": True,
                    "subject": first(cert.subjectInfo(QSslCertificate.SubjectInfo.CommonName)),
                    "issuer": first(cert.issuerInfo(QSslCertificate.SubjectInfo.Organization))
                              or first(cert.issuerInfo(QSslCertificate.SubjectInfo.CommonName)),
                    "validFrom": cert.effectiveDate().toString("dd/MM/yyyy"),
                    "validTo": cert.expiryDate().toString("dd/MM/yyyy"),
                    "protocol": protocol,
                    "verified": verified,
                    "error": error,
                }
            except Exception as exc:              # noqa: BLE001
                info = {"ok": False, "error": str(exc)}
            self._done.emit(key, info)

        threading.Thread(target=work, daemon=True, name="cert-inspect").start()


# ------------------------------------------------------ permissões
PERMISSION_LABELS = {
    QWebEnginePermission.PermissionType.MediaAudioCapture: ("Microfone", "audio-input-microphone"),
    QWebEnginePermission.PermissionType.MediaVideoCapture: ("Câmera", "camera-web"),
    QWebEnginePermission.PermissionType.MediaAudioVideoCapture: ("Câmera e microfone", "camera-web"),
    QWebEnginePermission.PermissionType.DesktopVideoCapture: ("Compartilhar tela", "video-display"),
    QWebEnginePermission.PermissionType.DesktopAudioVideoCapture: ("Compartilhar tela e áudio", "video-display"),
    QWebEnginePermission.PermissionType.Notifications: ("Notificações", "preferences-desktop-notification"),
    QWebEnginePermission.PermissionType.Geolocation: ("Localização", "mark-location"),
    QWebEnginePermission.PermissionType.ClipboardReadWrite: ("Área de transferência", "edit-paste"),
    QWebEnginePermission.PermissionType.MouseLock: ("Capturar o mouse", "input-mouse"),
    QWebEnginePermission.PermissionType.LocalFontsAccess: ("Fontes instaladas", "preferences-desktop-font"),
}
MEDIA_TYPES = {
    QWebEnginePermission.PermissionType.MediaAudioCapture,
    QWebEnginePermission.PermissionType.MediaVideoCapture,
    QWebEnginePermission.PermissionType.MediaAudioVideoCapture,
    QWebEnginePermission.PermissionType.DesktopVideoCapture,
    QWebEnginePermission.PermissionType.DesktopAudioVideoCapture,
}


PERMISSION_KEYS = {t: t.name for t in PERMISSION_LABELS}
CAMERA_TYPES = {QWebEnginePermission.PermissionType.MediaVideoCapture,
                QWebEnginePermission.PermissionType.MediaAudioVideoCapture}
MIC_TYPES = {QWebEnginePermission.PermissionType.MediaAudioCapture,
             QWebEnginePermission.PermissionType.MediaAudioVideoCapture}
SCREEN_TYPES = {QWebEnginePermission.PermissionType.DesktopVideoCapture,
                QWebEnginePermission.PermissionType.DesktopAudioVideoCapture}


def _ptype(value):
    try:
        return QWebEnginePermission.PermissionType(int(value))
    except (ValueError, TypeError):
        return None


class Permissions(QObject):
    """Permissões dos sites, com as decisões guardadas pelo PRÓPRIO Konstela (não pelo motor).

    • Decisões: "sempre permitir" e "bloquear" ficam em permissions.json (perfil normal) ou só na
      memória (sessão anônima). "Desta vez" vale até a aba recarregar, sair do site ou fechar.
    • O motor guarda as concessões só na memória e só enquanto há uma aba do site aberta. Câmera,
      microfone e tela NUNCA são liberados de antemão: todo uso passa por um pedido que o
      Konstela vê — é isso que mantém o indicador de captura sempre correto.
    • Revogar (indicador → "Desligar") encerra a captura na hora: o motor derruba as faixas ativas.
    """

    changed = Signal()
    liveChanged = Signal()
    # Câmera/microfone/tela são permissões "transitórias" no QtWebEngine: o perfil não as
    # enxerga (queryPermission devolve inválida). Só o objeto do pedido, guardado pela aba,
    # consegue revogá-las — então as janelas recebem este sinal e revogam nas abas delas.
    dropRequested = Signal(bool, str, "QVariantList")      # anônima, origem, [tipos]

    def __init__(self, profile, data_dir: Path):
        super().__init__()
        self._profile = profile
        self._incognito = None
        self._file = data_dir / "permissions.json"
        self._rules = self._load()               # {origem: {TipoPermissao: "grant"|"deny"}}
        self._private_rules = {}
        self._tabs = {}                          # id da aba → (anônima, origem)
        self._live = {}                          # (anônima, origem) → {TipoPermissao: "once"|"always"}
        self._live_owner = {}                    # (anônima, origem, tipo) → id da aba que recebeu a concessão
        self._once_tab = {}                      # (anônima, origem, tipo) → id da aba que pediu "desta vez"
        self._migrate_and_switch()

    # ---- arquivo
    def _load(self):
        try:
            data = json.loads(self._file.read_text())
        except (OSError, ValueError):
            return {}
        out = {}
        if isinstance(data, dict):
            for origin, rules in data.items():
                if isinstance(origin, str) and isinstance(rules, dict):
                    ok = {k: v for k, v in rules.items()
                          if k in PERMISSION_KEYS.values() and v in ("grant", "deny")}
                    if ok:
                        out[origin] = ok
        return out

    def _save(self):
        # write_private: atômico, 0600 e O_NOFOLLOW (não segue symlink plantado no diretório de dados)
        write_private(self._file, json.dumps(self._rules, indent=1, sort_keys=True))

    def _migrate_and_switch(self):
        """Traz as respostas que o motor tinha gravado no disco e passa o motor a guardar só na
        memória. Concessões antigas de câmera/microfone/tela NÃO são trazidas: voltam a perguntar."""
        changed = False
        try:
            for p in self._profile.listAllPermissions():
                if not p.isValid():
                    continue
                t, origin = p.permissionType(), p.origin().toString().rstrip("/")
                key = PERMISSION_KEYS.get(t)
                if key and p.state() == QWebEnginePermission.State.Denied:
                    self._rules.setdefault(origin, {})[key] = "deny"
                    changed = True
                elif key and p.state() == QWebEnginePermission.State.Granted and t not in MEDIA_TYPES:
                    self._rules.setdefault(origin, {})[key] = "grant"
                    changed = True
                p.reset()
        except Exception as exc:         # migração é melhor-esforço
            print("Konstela: migração de permissões:", exc, file=sys.stderr)
        if changed:
            self._save()
        self._profile.setPersistentPermissionsPolicy(type(self._profile).PersistentPermissionsPolicy.StoreInMemory)
        # Respostas guardadas que podem valer de antemão: bloqueios e notificações/etc. (nunca captura)
        for origin, rules in self._rules.items():
            for key, decision in rules.items():
                t = getattr(QWebEnginePermission.PermissionType, key, None)
                if t is None or (decision == "grant" and t in MEDIA_TYPES):
                    continue
                q = self._profile.queryPermission(QUrl(origin), t)
                if q.isValid():
                    q.grant() if decision == "grant" else q.deny()

    def setIncognitoProfile(self, profile):
        self._incognito = profile
        self._private_rules = {}
        self._live = {k: v for k, v in self._live.items() if not k[0]}
        self._live_owner = {k: v for k, v in self._live_owner.items() if not k[0]}
        self._tabs = {k: v for k, v in self._tabs.items() if not v[0]}
        self._once_tab = {k: v for k, v in self._once_tab.items() if not k[0]}
        self.liveChanged.emit()
        self.changed.emit()

    def _rules_for(self, private):
        return self._private_rules if private else self._rules

    # ---- decisões
    @Slot(str, int, bool, result=str)
    def decision(self, origin, ptype, private):
        t = _ptype(ptype)
        key = PERMISSION_KEYS.get(t)
        return self._rules_for(private).get(origin.rstrip("/"), {}).get(key, "") if key else ""

    @Slot(str, int, bool, str, str)
    def granted(self, origin, ptype, private, mode, tab_id):
        """A interface concedeu um pedido. mode: "once" ou "always"."""
        t = _ptype(ptype)
        key = PERMISSION_KEYS.get(t)
        if not key:
            return
        origin = origin.rstrip("/")
        if mode == "always":
            self._rules_for(private).setdefault(origin, {})[key] = "grant"
            if not private:
                self._save()
            self.changed.emit()
        else:
            self._once_tab[(private, origin, t)] = tab_id
        self._live.setdefault((private, origin), {})[t] = mode
        self._live_owner[(private, origin, t)] = tab_id
        self.liveChanged.emit()

    @Slot(str, int, bool)
    def denied(self, origin, ptype, private):
        key = PERMISSION_KEYS.get(_ptype(ptype))
        if not key:
            return
        self._rules_for(private).setdefault(origin.rstrip("/"), {})[key] = "deny"
        if not private:
            self._save()
        self.changed.emit()

    # ---- concessões vivas no motor
    def _reset(self, private, origin, t):
        profile = self._incognito if private else self._profile
        if profile is not None:
            q = profile.queryPermission(QUrl(origin), t)
            if q.isValid():
                q.reset()

    def _drop_live(self, private, origin, types=None):
        live = self._live.get((private, origin), {})
        dropped = []
        for t in list(live):
            if types is None or t in types:
                if t not in MEDIA_TYPES:
                    self._reset(private, origin, t)
                dropped.append(int(t.value))
                live.pop(t, None)
                self._once_tab.pop((private, origin, t), None)
                self._live_owner.pop((private, origin, t), None)
        if not live:
            self._live.pop((private, origin), None)
        # As abas revogam pelos objetos de pedido que guardaram (inclusive tipos ainda não
        # registrados aqui, por garantia): é isso que encerra câmera e microfone na hora.
        want = [int(t.value) for t in (types if types is not None else MEDIA_TYPES)]
        self.dropRequested.emit(private, origin, sorted(set(dropped + want)))
        self.liveChanged.emit()

    @Slot(str, str, bool)
    def hold(self, tab_id, origin, private):
        """A aba passou a mostrar este site (origem vazia = página em branco/interna)."""
        old = self._tabs.get(tab_id)
        self._tabs[tab_id] = (private, origin.rstrip("/"))
        if old and old != self._tabs[tab_id]:
            self._release_origin(tab_id, *old)

    @Slot(str)
    def navigated(self, tab_id):
        """A aba começou a carregar uma página (inclusive recarregar): toda captura desta aba acaba."""
        for (private, origin, t), owner in list(self._once_tab.items()):
            if owner == tab_id:
                self._drop_live(private, origin, {t})

        # A navegação também limpa uma concessão viva registrada para esta aba,
        # mesmo que a página tenha sido concedida com "sempre" ou o Qt não tenha
        # emitido outro sinal. Permissões de mídia são transitórias por projeto.
        for (private, origin, t), owner in list(self._live_owner.items()):
            if owner == tab_id:
                self._drop_live(private, origin, {t})

    @Slot(str)
    def release(self, tab_id):
        old = self._tabs.pop(tab_id, None)
        if old:
            self._release_origin(tab_id, *old)

    def _release_origin(self, tab_id, private, origin):
        for (p, o, t), owner in list(self._once_tab.items()):
            if owner == tab_id:
                self._drop_live(p, o, {t})

        for (p, o, t), owner in list(self._live_owner.items()):
            if owner == tab_id and p == private and o == origin:
                self._drop_live(p, o, {t})

        # Nenhuma aba do site aberta: o motor esquece tudo o que tinha concedido a ele
        if not any(v == (private, origin) for v in self._tabs.values()) and (private, origin) in self._live:
            self._drop_live(private, origin)

    def syncSystemCapture(self, camera, mic):
        """Remove do indicador permissões cuja captura real já terminou no sistema."""
        for (private, origin), types in list(self._live.items()):
            camera_types = {t for t in types if t in CAMERA_TYPES}
            mic_types = {t for t in types if t in MIC_TYPES}
            if not camera and camera_types:
                self._drop_live(private, origin, camera_types)
            if not mic:
                mic_types = {t for t in list(self._live.get((private, origin), {})) if t in MIC_TYPES}
                if mic_types:
                    self._drop_live(private, origin, mic_types)

    @Slot(str, bool)
    def blockMedia(self, origin, private):
        """Bloqueia câmera, microfone e tela para o site (regra salva)."""
        origin = origin.rstrip("/")
        rules = self._rules_for(private).setdefault(origin, {})
        for t in MEDIA_TYPES:
            rules[PERMISSION_KEYS[t]] = "deny"
            profile = self._incognito if private else self._profile
            if profile is not None:
                q = profile.queryPermission(QUrl(origin), t)
                if q.isValid():
                    q.deny()
        if not private:
            self._save()
        self.changed.emit()

    @Slot(str, int, bool)
    def resetEngine(self, origin, ptype, private):
        """Esquece no motor uma resposta "só agora" (o site pode voltar a perguntar)."""
        t = _ptype(ptype)
        if t is not None:
            self._reset(private, origin.rstrip("/"), t)

    @Slot(str, bool)
    def stop(self, origin, private):
        """Indicador → "Desligar": encerra câmera, microfone e tela do site agora."""
        self._drop_live(private, origin.rstrip("/"), MEDIA_TYPES)

    @Property("QVariantList", notify=liveChanged)
    def live(self):
        out = []
        for (private, origin), types in self._live.items():
            out.append({"origin": origin, "private": private,
                        "camera": any(t in CAMERA_TYPES for t in types),
                        "mic": any(t in MIC_TYPES for t in types),
                        "screen": any(t in SCREEN_TYPES for t in types),
                        "always": any(m == "always" for m in types.values())})
        return out

    @Slot(str, bool, result="QVariantMap")
    def liveFor(self, origin, private):
        for item in self.live:
            if item["origin"] == origin.rstrip("/") and item["private"] == private:
                return item
        return {}

    # ---- lista para a interface (painel do cadeado e barra lateral)
    @Property("QVariantList", notify=changed)
    def items(self):
        out = []
        for private, rules in ((False, self._rules), (True, self._private_rules)):
            for origin, kinds in rules.items():
                for key, decision in kinds.items():
                    t = getattr(QWebEnginePermission.PermissionType, key, None)
                    if t is None:
                        continue
                    label, icon = PERMISSION_LABELS.get(t, ("Outro recurso", "dialog-question"))
                    out.append({"origin": origin, "type": int(t.value), "label": label, "icon": icon,
                                "granted": decision == "grant", "media": t in MEDIA_TYPES, "private": private})
        return sorted(out, key=lambda x: (x["origin"], x["label"]))

    @Slot()
    def refresh(self):
        self.changed.emit()

    @Slot(str, int, str)
    def set(self, origin, ptype, action):
        """action: "grant", "deny" ou "reset" (esquecer: o site volta a perguntar)."""
        t = _ptype(ptype)
        key = PERMISSION_KEYS.get(t)
        if not key:
            return
        origin = origin.rstrip("/")
        for private in (False, True):
            rules = self._rules_for(private)
            if origin not in rules or key not in rules[origin]:
                continue
            if action == "reset":
                rules[origin].pop(key)
                if not rules[origin]:
                    rules.pop(origin)
            elif action in ("grant", "deny"):
                rules[origin][key] = action
            # Qualquer mudança derruba a concessão viva (deixar de permitir corta a câmera na hora)
            if action != "grant":
                self._drop_live(private, origin, {t})
            profile = self._incognito if private else self._profile
            if profile is not None and not (action == "grant" and t in MEDIA_TYPES):
                q = profile.queryPermission(QUrl(origin), t)
                if q.isValid():
                    {"grant": q.grant, "deny": q.deny, "reset": q.reset}[action]()
        self._save()
        self.changed.emit()

    def forgetAll(self):
        """Apagar dados → permissões: esquece todas as respostas (e corta o que estiver ligado)."""
        for (private, origin) in list(self._live):
            self._drop_live(private, origin)
        for private in (False, True):
            for origin, kinds in self._rules_for(private).items():
                for key in kinds:
                    t = getattr(QWebEnginePermission.PermissionType, key, None)
                    profile = self._incognito if private else self._profile
                    if t is not None and profile is not None:
                        q = profile.queryPermission(QUrl(origin), t)
                        if q.isValid():
                            q.reset()
        self._rules, self._private_rules = {}, {}
        self._save()
        self.changed.emit()

    @Slot()
    def revokeAllMedia(self):
        """Esquece câmera, microfone e captura de tela de todos os sites (e corta o que estiver ligado)."""
        for private in (False, True):
            rules = self._rules_for(private)
            for origin in list(rules):
                for key in list(rules[origin]):
                    t = getattr(QWebEnginePermission.PermissionType, key, None)
                    if t in MEDIA_TYPES:
                        rules[origin].pop(key)
                if not rules[origin]:
                    rules.pop(origin)
        for (private, origin) in list(self._live):
            self._drop_live(private, origin, MEDIA_TYPES)
        self._save()
        self.changed.emit()


class CaptureMonitor(QObject):
    """Confere no SISTEMA (não na página) se câmera e microfone estão de fato em uso pelos
    processos do motor web: /dev/video* abertos e fluxos de captura no PipeWire/PulseAudio.
    Só roda enquanto algum site tem captura liberada."""

    changed = Signal()

    def __init__(self, permissions):
        super().__init__()
        self._permissions = permissions
        self._camera = False
        self._mic = False
        self._timer = QTimer(self)
        self._timer.setInterval(1500)
        self._timer.timeout.connect(self._poll)
        permissions.liveChanged.connect(self._update_running)

    def _update_running(self):
        want = any(i["camera"] or i["mic"] for i in self._permissions.live)
        if want and not self._timer.isActive():
            self._timer.start()
            QTimer.singleShot(400, self._poll)
        elif not want and self._timer.isActive():
            self._timer.stop()
            self._set(False, False)

    @staticmethod
    def _descendants():
        pids, todo = set(), [os.getpid()]
        while todo:
            pid = todo.pop()
            pids.add(pid)
            try:
                for task in os.listdir(f"/proc/{pid}/task"):
                    with open(f"/proc/{pid}/task/{task}/children") as f:
                        todo.extend(int(c) for c in f.read().split() if int(c) not in pids)
            except OSError:
                pass
        return pids

    def _poll(self):
        pids = self._descendants()
        camera = False
        for pid in pids:
            try:
                for fd in os.listdir(f"/proc/{pid}/fd"):
                    if os.readlink(f"/proc/{pid}/fd/{fd}").startswith("/dev/video"):
                        camera = True
                        break
            except OSError:
                continue
            if camera:
                break
        mic = False
        try:
            out = subprocess.run(["pactl", "-f", "json", "list", "source-outputs"], capture_output=True,
                                 text=True, timeout=1).stdout
            for so in json.loads(out or "[]"):
                props = so.get("properties", {})
                try:
                    pid = int(props.get("application.process.id", "0"))
                except ValueError:
                    pid = 0
                if pid in pids:
                    mic = True
                    break
        except (OSError, ValueError, subprocess.SubprocessError):
            pass
        self._set(camera, mic)

    def _set(self, camera, mic):
        if (camera, mic) != (self._camera, self._mic):
            self._camera, self._mic = camera, mic
            self.changed.emit()
        self._permissions.syncSystemCapture(camera, mic)

    @Property(bool, notify=changed)
    def cameraActive(self):
        return self._camera

    @Property(bool, notify=changed)
    def micActive(self):
        return self._mic


# ------------------------------------------------------ registro de segurança
class SecurityLog(QObject):
    """Eventos de segurança detectados (campo de senha escondido, download para fora da pasta…).
    Os da sessão anônima ficam só na memória e somem quando ela termina."""

    changed = Signal()
    MAX = 300

    def __init__(self, data_dir: Path):
        super().__init__()
        self._file = data_dir / "security-log.json"
        self._private = []
        try:
            data = json.loads(self._file.read_text())
            self._events = [e for e in data if isinstance(e, dict)][-self.MAX:] if isinstance(data, list) else []
        except (OSError, ValueError):
            self._events = []

    def _save(self):
        write_private(self._file, json.dumps(self._events[-self.MAX:], ensure_ascii=False, indent=1))

    @Slot("QVariantMap", bool, result=str)
    def report(self, event, private):
        """event: {kind, severity, title, host, url, summary, details}. Devolve o horário."""
        stamp = time.strftime("%d/%m/%Y %H:%M:%S")
        clean = {k: str(event.get(k, ""))[:2000] for k in ("kind", "severity", "title", "host", "url", "summary", "details")}
        clean["time"] = stamp
        clean["private"] = bool(private)
        if private:
            self._private.append(clean)
            self._private = self._private[-self.MAX:]
        else:
            self._events.append(clean)
            self._events = self._events[-self.MAX:]
            self._save()
        self.changed.emit()
        print(f"Konstela [segurança] {clean['severity']} {clean['kind']} {clean['host']}: {clean['title']}", file=sys.stderr)
        return stamp

    @Property("QVariantList", notify=changed)
    def events(self):
        return list(reversed(self._events + self._private))

    @Slot()
    def clear(self):
        self._events = []
        self._private = []
        self._save()
        self.changed.emit()

    def forget_private(self):
        self._private = []
        self.changed.emit()


# ------------------------------------------------------- notificações
class Notifier(QObject):
    """Notificações dos sites (ex.: WhatsApp) no Plasma, por D-Bus direto
    (org.freedesktop.Notifications): o envio vai pela conexão Gio (tipada: o `Notify` tem um
    `u`/replaces_id e `a{sv}`/hints que o QtDBus do PySide6 não manda bem), e a recepção dos sinais
    `ActionInvoked`/`NotificationClosed` vem pelo QtDBus (que integra com o laço do Qt; o Gio
    assíncrono não dispara callbacks sem um laço GLib). Antes era um `notify-send --wait` por
    notificação: cada notificação aberta segurava um processo vivo e, com o limite de slots, as
    novas eram descartadas em silêncio — por isso paravam de chegar."""

    activated = Signal(str)     # origem do site, para focar a aba certa

    FD_SERVICE = "org.freedesktop.Notifications"
    FD_PATH = "/org/freedesktop/Notifications"
    FD_IFACE = "org.freedesktop.Notifications"
    MAX_LIVE = 20              # notificações abertas ao mesmo tempo (todas)
    MAX_PER_SITE = 5           # por site: um site não inunda a tela

    def __init__(self, cache_dir: Path):
        super().__init__()
        from PySide6.QtDBus import QDBusConnection
        self._cache = cache_dir
        self._cache.mkdir(parents=True, exist_ok=True)
        self._live = {}            # id do servidor → QWebEngineNotification
        self._origins = {}         # id do servidor → origem do site
        self._reapers = {}         # id do servidor → QTimer de segurança
        self._gio = None
        self._private_dir = None
        self._private_files = set()
        self._bus = QDBusConnection.sessionBus()
        if self._bus.isConnected():
            self._bus.connect(self.FD_SERVICE, self.FD_PATH, self.FD_IFACE,
                              "ActionInvoked", self, SLOT("_on_action(QDBusMessage)"))
            self._bus.connect(self.FD_SERVICE, self.FD_PATH, self.FD_IFACE,
                              "NotificationClosed", self, SLOT("_on_closed(QDBusMessage)"))

    def _private_folder(self):
        """Pasta só nossa em tmpfs (XDG_RUNTIME_DIR). Sem ela, uma pasta temporária criada com
        nome aleatório e permissão 0700: nunca um caminho fixo em /tmp que outro usuário crie antes."""
        if self._private_dir is not None:
            return self._private_dir
        runtime = os.environ.get("XDG_RUNTIME_DIR")
        folder = None
        if runtime and Path(runtime).is_dir():
            folder = Path(runtime) / "konstela-private"
            try:
                folder.mkdir(mode=0o700, exist_ok=True)
                st = folder.stat()
                if st.st_uid != os.getuid() or (st.st_mode & 0o077):
                    folder = None
            except OSError:
                folder = None
        if folder is None:
            import tempfile
            folder = Path(tempfile.mkdtemp(prefix="konstela-private-"))
        self._private_dir = folder
        return folder

    def present_private(self, notification):
        """Notificação de aba anônima: ícone só na memória (tmpfs) e fora do histórico do Plasma."""
        self.present(notification, private=True)

    def forget_private(self):
        for path in list(self._private_files):
            try:
                path.unlink()
            except OSError:
                pass
        self._private_files.clear()

    def present(self, notification, private=False):
        origin = notification.origin().toString()
        same = sum(1 for o in self._origins.values() if o == origin)
        if len(self._live) >= self.MAX_LIVE or same >= self.MAX_PER_SITE:
            notification.close()                  # excesso: descarta em silêncio
            return
        icon_arg = APP_ID
        img = notification.icon()
        if not img.isNull():
            if private:
                folder = self._private_folder()
                path = folder / f"notif-{secrets.token_hex(8)}.png"
            else:
                # Um ícone por site (nome estável): não se acumula a cada execução
                folder = self._cache
                digest = hashlib.sha1(notification.origin().host().encode(), usedforsecurity=False).hexdigest()[:16]
                path = folder / f"notif-{digest}.png"
            folder.mkdir(parents=True, exist_ok=True, mode=0o700)
            if img.save(str(path)):
                icon_arg = str(path)
                if private:
                    self._private_files.add(path)

        title = html.escape(notification.title() or notification.origin().host(), quote=False)
        body = html.escape(notification.message(), quote=False)
        nid = self._notify(title, body, icon_arg, private)
        if not nid:
            notification.close()      # sem servidor de notificações: não deixa a notificação pendurada
            return
        self._live[nid] = notification
        self._origins[nid] = origin
        notification.show()
        # Rede de segurança: se o NotificationClosed não voltar (servidor que não emite, ou o sinal
        # perdido no proxy de D-Bus), libera o slot depois de um tempo para nunca travar as próximas.
        reaper = QTimer(self, singleShot=True, interval=120000)
        reaper.timeout.connect(lambda i=nid: self._drop(i))
        self._reapers[nid] = reaper
        reaper.start()

    def _notify(self, summary, body, icon, private):
        """Envia org.freedesktop.Notifications.Notify pela conexão Gio (tipada) e devolve o id do
        servidor, ou 0 se não houver servidor de notificações."""
        try:
            import gi
            gi.require_version("Gio", "2.0")
            from gi.repository import Gio, GLib
            if self._gio is None:
                self._gio = Gio.bus_get_sync(Gio.BusType.SESSION, None)
            hints = {"desktop-entry": GLib.Variant("s", APP_ID)}
            if private:
                hints["transient"] = GLib.Variant("b", True)   # anônima: não fica no histórico
            params = GLib.Variant("(susssasa{sv}i)",
                                  (APP_NAME, 0, icon or APP_ID, summary, body,
                                   ["default", "Abrir"], hints, -1))
            reply = self._gio.call_sync(self.FD_SERVICE, self.FD_PATH, self.FD_IFACE, "Notify",
                                        params, GLib.VariantType.new("(u)"),
                                        Gio.DBusCallFlags.NONE, 3000, None)
            return int(reply.unpack()[0])
        except Exception:                      # noqa: BLE001  (sem painel é degradação aceitável)
            return 0

    @Slot(QDBusMessage)
    def _on_action(self, msg):
        args = msg.arguments()
        if len(args) < 2:
            return
        try:
            nid = int(args[0])
        except (TypeError, ValueError):
            return
        if str(args[1]) != "default":
            return
        notif = self._live.get(nid)
        if notif is not None:
            try:
                notif.click()
            except RuntimeError:
                pass
            self.activated.emit(self._origins.get(nid, ""))

    @Slot(QDBusMessage)
    def _on_closed(self, msg):
        args = msg.arguments()
        try:
            self._drop(int(args[0]))
        except (IndexError, TypeError, ValueError):
            pass

    def _drop(self, nid):
        notif = self._live.pop(nid, None)
        self._origins.pop(nid, None)
        reaper = self._reapers.pop(nid, None)
        if reaper is not None:
            reaper.stop()
            reaper.deleteLater()
        if notif is not None:
            try:
                notif.close()
            except RuntimeError:
                pass


# --------------------------------------------------------------- perfil
def configure_profile(profile):
    """Ajustes que o QML não cobre: identidade de Chrome, idioma, downloads."""
    # Sem client hints (Sec-CH-UA…): menos dados para rastreamento em todo site e nenhum cabeçalho
    # de Chromium no login do Google, onde o Konstela se apresenta como Firefox.
    try:
        profile.clientHints().setAllClientHintsEnabled(False)
    except AttributeError:
        pass
    chromium = qWebEngineChromiumVersion()          # ex.: "140.0.7339.264"
    major = chromium.split(".")[0]
    # O WhatsApp Web e outros sites bloqueiam navegadores que se identificam como QtWebEngine.
    profile.setHttpUserAgent(
        f"Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
        f"(KHTML, like Gecko) Chrome/{major}.0.0.0 Safari/537.36")
    hints = profile.clientHints()
    hints.setFullVersionList({"Google Chrome": chromium, "Chromium": chromium, "Not=A?Brand": "24.0.0.0"})
    hints.setFullVersion(chromium)
    profile.setHttpAcceptLanguage(accept_language())
    profile.setDownloadPath(QStandardPaths.writableLocation(QStandardPaths.DownloadLocation))


def migrate_old_data(data_dir: Path):
    """Traz favoritos, histórico e o perfil (logins) da versão “navegador-kde”."""
    generic = Path(QStandardPaths.writableLocation(QStandardPaths.GenericDataLocation))
    old = generic / "navegador-kde" / "navegador-kde"
    if data_dir.exists() or not old.exists():
        return
    data_dir.parent.mkdir(parents=True, exist_ok=True)
    shutil.move(str(old), str(data_dir))
    old_profile = data_dir / "QtWebEngine" / "navegador-kde"
    if old_profile.exists():
        old_profile.rename(data_dir / "QtWebEngine" / APP_ID)
    shutil.rmtree(old.parent, ignore_errors=True)
    cache = Path(QStandardPaths.writableLocation(QStandardPaths.GenericCacheLocation))
    shutil.rmtree(cache / "navegador-kde", ignore_errors=True)


# ------------------------------------------------------ apagar dados
# Pastas do perfil do Chromium com dados dos sites (localStorage, IndexedDB, service workers…)
SITE_DATA_DIRS = ("Local Storage", "Session Storage", "IndexedDB", "Service Worker", "databases",
                  "File System", "blob_storage", "WebStorage", "shared_proto_db", "Shared Dictionary",
                  "SharedStorage", "Storage", "GPUCache", "DawnWebGPUCache", "DawnGraphiteCache")
COOKIE_FILES = ("Cookies", "Cookies-journal", "Trust Tokens", "Trust Tokens-journal",
                "Network Persistent State", "TransportSecurity", "Reporting and NEL",
                "Reporting and NEL-journal")
# Histórico interno do Chromium (o do Konstela é o history.json): sem apagar estes, as URLs
# visitadas continuariam no disco depois de "apagar histórico".
HISTORY_FILES = ("History", "History-journal", "Favicons", "Favicons-journal", "Visited Links",
                 "Top Sites", "Top Sites-journal", "Shortcuts", "Shortcuts-journal",
                 "Network Action Predictor", "Network Action Predictor-journal")


def wipe_profile_files(storage: Path, cache: Path, cookies=False, site_data=False, http_cache=False,
                       history=False):
    """Apaga arquivos do perfil com o motor parado (na saída ou antes de ele iniciar)."""
    if history:
        for name in HISTORY_FILES:
            try:
                (storage / name).unlink()
            except OSError:
                pass
    if site_data:
        for name in SITE_DATA_DIRS:
            shutil.rmtree(storage / name, ignore_errors=True)
    if cookies:
        for name in COOKIE_FILES:
            try:
                (storage / name).unlink()
            except OSError:
                pass
    if http_cache:
        shutil.rmtree(cache, ignore_errors=True)


class DataCleaner(QObject):
    """Apagar dados de navegação: agora (com período) ou sempre ao fechar o navegador."""

    done = Signal(str)

    def __init__(self, store, profile, passwords, permissions, data_dir: Path):
        super().__init__()
        self._store, self._profile = store, profile
        self._passwords, self._permissions = passwords, permissions
        self._pending = data_dir / "wipe-pending.json"

    def storage(self):
        return Path(self._profile.persistentStoragePath())

    def cache(self):
        return Path(self._profile.cachePath())

    @Slot("QVariantMap", result=bool)
    def clear(self, o):
        """o = {hours (0 = tudo), history, cookies, cache, siteData, permissions, passwords}."""
        hours = float(o.get("hours", 0) or 0)
        since = time.time() - hours * 3600 if hours > 0 else 0
        done = []
        if o.get("history"):
            self._store.clearHistorySince(since)
            done.append("histórico")
        if o.get("cookies"):
            self._profile.cookieStore().deleteAllCookies()
            done.append("cookies")
        if o.get("cache"):
            self._profile.clearHttpCache()
            done.append("cache")
        if o.get("permissions"):
            self._permissions.forgetAll()
            done.append("permissões")
        if o.get("passwords"):
            self._passwords.resetAll()
            done.append("senhas")
        restart = False
        if o.get("history"):
            # O histórico interno do Chromium fica aberto pelo motor: some ao reiniciar
            self._mark_pending({"history": True})
            restart = True
        if o.get("siteData"):
            # O Chromium mantém esses arquivos abertos: apaga ao reiniciar o navegador.
            self._mark_pending({"siteData": True, "cookies": bool(o.get("cookies"))})
            restart = True
            done.append("dados dos sites (ao reiniciar)")
        self.done.emit(("Apagado: " + ", ".join(done)) if done else "Nada selecionado")
        return restart

    def _mark_pending(self, opts):
        cur = {}
        try:
            cur = json.loads(self._pending.read_text())
        except (OSError, ValueError):
            pass
        cur.update({k: v or cur.get(k, False) for k, v in opts.items()})
        write_private(self._pending, json.dumps(cur))

    restart_requested = False
    switch_mode = False

    @Slot()
    def restart(self):
        # Reinicia no MESMO processo (os.execv no fim do main): dentro do isolamento, um processo
        # filho morreria junto com este.
        DataCleaner.restart_requested = True
        QGuiApplication.quit()

    @Slot()
    def restartForMode(self):
        # Trocar isolamento liga/desliga o bwrap, o que não dá para fazer no mesmo processo (de
        # dentro da sandbox não há como sair dela). Então saímos com código 97: o lançador
        # (launch.sh / sandbox.py) reabre o Konstela relendo a preferência e aplica o novo modo.
        DataCleaner.restart_requested = True
        DataCleaner.switch_mode = True
        QGuiApplication.quit()

    # ---- ao fechar
    def on_quit(self):
        """Chamado no aboutToQuit: histórico agora; arquivos depois que o motor parar."""
        c = self._store.clearOnExit
        if not c.get("enabled"):
            return
        if c.get("history"):
            self._store.clearHistorySince(0)
        if c.get("cookies"):
            self._profile.cookieStore().deleteAllCookies()
        self._mark_pending({"cookies": c.get("cookies"), "siteData": c.get("siteData"), "cache": c.get("cache"),
                            "history": c.get("history")})

    @staticmethod
    def wipe_pending(data_dir: Path, keep=False):
        """Antes de o motor iniciar (e logo após ele parar): apaga o que ficou marcado."""
        f = data_dir / "wipe-pending.json"
        try:
            opts = json.loads(f.read_text())
        except (OSError, ValueError):
            return
        storage = data_dir / "QtWebEngine" / APP_ID
        cache = Path(QStandardPaths.writableLocation(QStandardPaths.CacheLocation)) / "QtWebEngine" / APP_ID
        wipe_profile_files(storage, cache, cookies=opts.get("cookies", False),
                           site_data=opts.get("siteData", False), http_cache=opts.get("cache", False),
                           history=opts.get("history", False))
        if opts.get("history"):            # ícones das notificações também revelam os sites
            for icon in Path(QStandardPaths.writableLocation(QStandardPaths.CacheLocation)).glob("notif-*.png"):
                icon.unlink(missing_ok=True)
        if not keep:
            f.unlink(missing_ok=True)


# ----------------------------------------------------------------- janelas
# ------------------------------------------------------ memória
class ResourceMonitor(QObject):
    """Mede a memória e diz quando ela está apertada. Considera o sistema (MemAvailable) e,
    se o Konstela roda num cgroup com limite (ex.: systemd-run -p MemoryMax=…), o limite dele.
    pressure: 0 = folgada; 1 = apertada (descarta uma aba parada por vez); 2 = crítica (todas)."""

    changed = Signal()
    freeRequested = Signal()

    LOW, CRITICAL, MARGIN = 0.20, 0.10, 0.05        # fração livre; MARGIN evita liga/desliga
    # PSI (pressure stall information): % do tempo em que programas ficaram parados esperando
    # memória nos últimos 10 s. Acusa o aperto de verdade (o sistema já sofrendo para achar
    # memória), cedo e sem confundir com cache de disco.
    PSI_SOME, PSI_FULL, PSI_FULL_CRITICAL = 10.0, 2.0, 10.0

    def __init__(self):
        super().__init__()
        self._pressure = 0
        self._ratio = 1.0
        self._avail = self._total = self._mine = 0
        self._ticks = 0
        self._timer = QTimer(self, interval=5000)
        self._timer.timeout.connect(self._poll)
        self._timer.start()
        self._poll()
        # O alocador do sistema guarda memória já liberada (abas fechadas, páginas que saíram);
        # malloc_trim devolve essa sobra ao sistema. Leva ~1 ms.
        try:
            self._trim = ctypes.CDLL("libc.so.6", use_errno=True).malloc_trim
        except (OSError, AttributeError):
            self._trim = None
        self._trim_timer = QTimer(self, interval=60000)
        self._trim_timer.timeout.connect(self.trim)
        self._trim_timer.start()

    @Slot()
    def trim(self):
        if self._trim:
            self._trim(0)

    @staticmethod
    def _meminfo():
        info = {}
        try:
            with open("/proc/meminfo") as f:
                for line in f:
                    k, _, v = line.partition(":")
                    info[k] = int(v.split()[0]) * 1024
        except (OSError, ValueError, IndexError):
            pass
        return info.get("MemTotal", 0), info.get("MemAvailable", 0)

    @staticmethod
    def _cgroup():
        """(limite, uso) do cgroup do Konstela, se houver limite."""
        try:
            with open("/proc/self/cgroup") as f:
                path = next((l.split("::", 1)[1].strip() for l in f if l.startswith("0::")), None)
            if path is None:
                return None
            base = Path("/sys/fs/cgroup") / path.lstrip("/")
            limit = (base / "memory.max").read_text().strip()
            if limit == "max":
                return None
            return int(limit), int((base / "memory.current").read_text().strip())
        except (OSError, ValueError):
            return None

    @staticmethod
    def _psi(path):
        """(some avg10, full avg10) de um arquivo de pressão, ou None."""
        try:
            out = {}
            with open(path) as f:
                for line in f:
                    kind, *fields = line.split()
                    out[kind] = float(dict(x.split("=") for x in fields)["avg10"])
            return out.get("some", 0.0), out.get("full", 0.0)
        except (OSError, ValueError, KeyError):
            return None

    def _cgroup_dir(self):
        try:
            with open("/proc/self/cgroup") as f:
                path = next((l.split("::", 1)[1].strip() for l in f if l.startswith("0::")), None)
            return Path("/sys/fs/cgroup") / path.lstrip("/") if path else None
        except OSError:
            return None

    def _poll(self):
        total, avail = self._meminfo()
        ratio = avail / total if total else 1.0
        cg = self._cgroup()
        if cg:
            limit, used = cg
            ratio = min(ratio, max(0, limit - used) / limit)
            avail, total = min(avail, max(0, limit - used)), min(total, limit) if total else limit
        level = 2 if ratio < self.CRITICAL else 1 if ratio < self.LOW else 0
        # Pressão medida pelo kernel: do sistema e, com limite próprio, do cgroup do Konstela
        psi = [self._psi("/proc/pressure/memory")]
        if cg and (d := self._cgroup_dir()):
            psi.append(self._psi(d / "memory.pressure"))
        some = max((p[0] for p in psi if p), default=0.0)
        full = max((p[1] for p in psi if p), default=0.0)
        self._psi_some = some
        if ratio < 0.5:                     # com metade da memória livre, espera é de outra coisa
            if full >= self.PSI_FULL_CRITICAL:
                level = 2
            elif some >= self.PSI_SOME or full >= self.PSI_FULL:
                level = max(level, 1)
        if level < self._pressure:          # só alivia com folga
            if ratio < (self.CRITICAL if self._pressure == 2 else self.LOW) + self.MARGIN:
                level = self._pressure
        self._ticks += 1
        # Uso do próprio Konstela (lê o mapa de memória de todos os processos): a cada 15 s, e só
        # enquanto alguém mostra o número (Configurações → Desempenho pede com refresh())
        if self._ticks % 3 == 1 and time.monotonic() < getattr(self, "_watch_until", 0):
            self._mine = self._konstela_rss()
        # Memória começando a apertar: confere a cada 2 s (com folga, a cada 5 s)
        self._timer.setInterval(2000 if ratio < self.LOW + self.MARGIN or some > 1 else 5000)
        if (level, avail // 2**20, total // 2**20) != (self._pressure, self._avail // 2**20, self._total // 2**20):
            self._pressure, self._avail, self._total, self._ratio = level, avail, total, ratio
            self.changed.emit()

    @staticmethod
    def _konstela_rss():
        """Memória do Konstela e de todos os processos do motor. PSS (o compartilhado é dividido
        entre os processos, como no Monitor do Sistema); sem acesso a ele, a residente (RSS)."""
        page = os.sysconf("SC_PAGE_SIZE")
        total = 0
        for pid in CaptureMonitor._descendants():
            try:
                with open(f"/proc/{pid}/smaps_rollup") as f:
                    total += next(int(l.split()[1]) * 1024 for l in f if l.startswith("Pss:"))
                continue
            except (OSError, ValueError, IndexError, StopIteration):
                pass
            try:
                with open(f"/proc/{pid}/statm") as f:
                    total += int(f.read().split()[1]) * page
            except (OSError, ValueError, IndexError):
                pass
        return total

    @Property(int, notify=changed)
    def pressure(self):
        return self._pressure

    @Property(int, notify=changed)
    def availableMB(self):
        return self._avail // 2**20

    @Property(int, notify=changed)
    def totalMB(self):
        return self._total // 2**20

    @Property(int, notify=changed)
    def konstelaMB(self):
        return self._mine // 2**20

    @Slot()
    def refresh(self):
        self._watch_until = time.monotonic() + 40
        self._mine = self._konstela_rss()
        self._ticks = 1
        self.changed.emit()

    @Slot()
    def freeNow(self):
        self.freeRequested.emit()
        QTimer.singleShot(1500, self.trim)     # depois que as abas saírem da memória

    # ---- gerenciador de tarefas
    @staticmethod
    def _proc_mem(pid):
        try:
            with open(f"/proc/{pid}/smaps_rollup") as f:
                return next(int(l.split()[1]) * 1024 for l in f if l.startswith("Pss:"))
        except (OSError, ValueError, IndexError, StopIteration):
            pass
        try:
            with open(f"/proc/{pid}/statm") as f:
                return int(f.read().split()[1]) * os.sysconf("SC_PAGE_SIZE")
        except (OSError, ValueError, IndexError):
            return 0

    @staticmethod
    def _proc_swap(pid):
        """Quanto do processo está na swap (no zram, comprimido)."""
        try:
            with open(f"/proc/{pid}/status") as f:
                return next(int(l.split()[1]) * 1024 for l in f if l.startswith("VmSwap:"))
        except (OSError, ValueError, IndexError, StopIteration):
            return 0

    @staticmethod
    def _proc_ticks(pid):
        try:
            with open(f"/proc/{pid}/stat") as f:
                fields = f.read().rsplit(")", 1)[1].split()
            return int(fields[11]) + int(fields[12])           # utime + stime
        except (OSError, ValueError, IndexError):
            return None

    # ---- escolha de abas (Main.qml, manageTabs)
    @Slot(result=float)
    def cpuPressure(self):
        """% do tempo, nos últimos 10 s, em que programas esperaram por processador (PSI do kernel).
        Acima de ~10% o computador está disputando CPU: abas de fundo gulosas congelam mais cedo."""
        found = self._psi("/proc/pressure/cpu")
        return found[0] if found else 0.0

    def _wanted(self, pids):
        mine = CaptureMonitor._descendants()
        return {int(p) for p in pids if isinstance(p, (int, float)) and int(p) in mine}

    @Slot("QVariantList", result="QVariantMap")
    def cpuOf(self, pids):
        """Processador (% de um núcleo desde a última consulta) dos processos de aba pedidos. Só lê
        /proc/<pid>/stat, que é barato; o gerenciador de tarefas tem a própria contagem."""
        now, hz = time.monotonic(), os.sysconf("SC_CLK_TCK")
        prev = getattr(self, "_tab_cpu_prev", {})
        cur, out = {}, {}
        for pid in self._wanted(pids):
            ticks = self._proc_ticks(pid)
            if ticks is None:
                continue
            cur[pid] = (ticks, now)
            if pid in prev and now > prev[pid][1]:
                out[str(pid)] = round(max(0.0, (ticks - prev[pid][0]) / hz / (now - prev[pid][1]) * 100), 1)
        self._tab_cpu_prev = cur
        return out

    @Slot("QVariantList", result="QVariantMap")
    def memOf(self, pids):
        """Memória (MB, PSS) dos processos de aba pedidos, para descarregar primeiro o que mais libera."""
        return {str(pid): self._proc_mem(pid) // 2**20 for pid in self._wanted(pids)}

    @Slot("QVariantList", result="QVariantMap")
    def processStats(self, pids):
        """Memória (MB) e processador (% de um núcleo desde a última consulta) de cada processo
        de aba pedido, mais o resto do Konstela (interface, GPU, rede...). Só processos do
        próprio Konstela."""
        mine = CaptureMonitor._descendants()
        wanted = {int(p) for p in pids if isinstance(p, (int, float)) and int(p) in mine}
        now = time.monotonic()
        hz = os.sysconf("SC_CLK_TCK")
        prev = getattr(self, "_cpu_prev", {})
        cur, procs, other = {}, {}, {"mb": 0, "cpu": 0.0}
        for pid in mine:
            ticks = self._proc_ticks(pid)
            if ticks is None:
                continue
            cur[pid] = (ticks, now)
            cpu = 0.0
            if pid in prev and now > prev[pid][1]:
                cpu = max(0.0, (ticks - prev[pid][0]) / hz / (now - prev[pid][1]) * 100)
            mb = self._proc_mem(pid) // 2**20
            if pid in wanted:
                procs[str(pid)] = {"mb": mb, "cpu": round(cpu, 1), "zram": self._proc_swap(pid) // 2**20}
            else:
                other["mb"] += mb
                other["cpu"] += cpu
        self._cpu_prev = cur
        other["cpu"] = round(other["cpu"], 1)
        return {"procs": procs, "other": other}


# ------------------------------------------------------ abas em repouso comprimidas no zram
class TabCompactor(QObject):
    """Pede ao lançador (fora da caixa de areia, ver sandbox.py) que comprima no zram a memória
    dos processos de página cujas abas estão TODAS congeladas. A aba não recarrega: as páginas
    voltam da swap comprimida quando ela é usada. Só existe com o lançador isolado e swap."""

    changed = Signal()

    def __init__(self, store):
        super().__init__()
        self._store, self._windows, self._fd = store, None, None
        self._sent = {}                               # pid → (pedidos neste repouso, hora do último)
        fd = os.environ.pop("KONSTELA_COMPACT_FD", "")   # num reinício o número já não vale
        if fd.isdigit():
            try:
                if not stat.S_ISFIFO(os.fstat(int(fd)).st_mode):
                    raise OSError("não é o pipe do lançador")
                os.set_inheritable(int(fd), False)    # os processos do motor não herdam o pipe
                os.set_blocking(int(fd), False)
                self._fd = int(fd)
            except OSError:
                pass
        self._timer = QTimer(self, interval=10000, timeout=self._check)
        if self._fd is not None:
            self._timer.start()

    def attach(self, windows):
        self._windows = windows

    @Property(bool, notify=changed)
    def available(self):
        return self._fd is not None

    def _check(self):
        if self._windows is None or not self._store.resourcePrefs.get("compress", True):
            return
        active, frozen = set(), set()
        for tab in self._windows.allTabs():
            pid = int(tab.get("pid") or 0)
            if pid <= 0:
                continue
            if tab.get("state") == "frozen" and not tab.get("current"):
                frozen.add(pid)
            else:
                active.add(pid)                       # basta uma aba viva no processo
        frozen -= active
        now = time.monotonic()
        for pid in sorted(frozen):
            count, last = self._sent.get(pid, (0, 0.0))
            # Logo depois de congelar, o motor ainda faz uma limpeza de memória que traz as
            # páginas de volta: confere de novo depois e pede outra vez (no máximo 3 por repouso)
            if count and (count >= 3 or now - last < 45 or self._resident(pid) < 48 * 2**20):
                continue
            try:
                os.write(self._fd, b"C %d\n" % pid)
            except BlockingIOError:
                break
            except OSError:                            # o auxiliar saiu
                self._fd = None
                self._timer.stop()
                self.changed.emit()
                return
            self._sent[pid] = (count + 1, now)
        for pid in list(self._sent):                  # acordou ou fechou: começa do zero no próximo repouso
            if pid not in frozen:
                del self._sent[pid]

    @staticmethod
    def _resident(pid):
        """Memória do processo ainda na RAM (anônima, a que vai para o zram)."""
        try:
            with open(f"/proc/{pid}/status") as f:
                return next(int(l.split()[1]) * 1024 for l in f if l.startswith("RssAnon:"))
        except (OSError, ValueError, IndexError, StopIteration):
            return 0


# ------------------------------------------------------ integração com o Plasma
class Plasma(QObject):
    """Onde o Konstela aparece no Plasma, só por D-Bus (o isolamento libera apenas estes métodos):
    • downloads no painel do Plasma (JobViewServer), com pausar/cancelar e "Abrir"/"Mostrar na pasta";
    • progresso e contador no ícone da barra de tarefas (sinal Unity LauncherEntry);
    • downloads concluídos em "Recentes" (ActivityManager) e com "Baixado de" no Dolphin (xattr);
    • KDE Connect: enviar a página a um aparelho;
    • atividade atual do Plasma (para a sessão lembrar a atividade de cada janela).
    Download anônimo: aparece no painel sem nome nem endereço e sem ficar no histórico do Plasma;
    não vai para "Recentes" nem ganha "Baixado de"."""

    devicesChanged = Signal()
    activityChanged = Signal(str)
    panelChanged = Signal()

    APP_URI = f"application://{APP_ID}.desktop"
    LAUNCHER_PATH = f"/com/canonical/unity/launcherentry/{APP_ID}"
    JOB_SERVICE = "org.kde.JobViewServer"
    KDECONNECT = "org.kde.kdeconnect"
    AM = "org.kde.ActivityManager"
    DEVICE_ID = re.compile(r"^[A-Za-z0-9_\-]{1,64}$")
    # Estados do QWebEngineDownloadRequest
    REQUESTED, IN_PROGRESS, COMPLETED, CANCELLED, INTERRUPTED = range(5)

    def __init__(self, store):
        super().__init__()
        from PySide6.QtDBus import QDBusConnection
        self._store = store
        self._bus = QDBusConnection.sessionBus()
        self._jobs = {}                  # id(download) → dados do job
        self._by_path = {}               # caminho D-Bus do job → id(download)
        self._panel_ok = False           # o Plasma respondeu ao primeiro pedido de job
        self._devices = []
        self._launcher_last = None
        self._poll = QTimer(self, interval=500)
        self._poll.timeout.connect(self._tick)
        self._activity = ""
        if self._bus.isConnected():
            self._bus.connect(self.AM, "/ActivityManager/Activities", "org.kde.ActivityManager.Activities",
                              "CurrentActivityChanged", self, SLOT("_activity_changed(QString)"))
            reply = self._call(self.AM, "/ActivityManager/Activities", "org.kde.ActivityManager.Activities",
                               "CurrentActivity", [], timeout=500)
            if reply and isinstance(reply[0], str):
                self._activity = reply[0]

    # ---- D-Bus
    def _message(self, service, path, iface, method, args):
        from PySide6.QtDBus import QDBusMessage
        msg = QDBusMessage.createMethodCall(service, path, iface, method)
        msg.setArguments(list(args))
        return msg

    def _call(self, service, path, iface, method, args, timeout=1500):
        """Chamada com espera curta. Devolve os argumentos da resposta, ou None se falhou."""
        from PySide6.QtDBus import QDBus, QDBusMessage
        if not self._bus.isConnected():
            return None
        reply = self._bus.call(self._message(service, path, iface, method, args), QDBus.CallMode.Block, timeout)
        return reply.arguments() if reply.type() == QDBusMessage.MessageType.ReplyMessage else None

    def _send_typed(self, service, path, iface, method, signature, args):
        """Como _send, com tipos D-Bus explícitos (o QtDBus do PySide6 não sabe mandar inteiro sem
        sinal, "u", que terminate e RegisterResourceEvent exigem)."""
        try:
            import gi
            gi.require_version("Gio", "2.0")
            from gi.repository import Gio, GLib
            if getattr(self, "_gio", None) is None:
                self._gio = Gio.bus_get_sync(Gio.BusType.SESSION, None)
            # dicionário a{sv}: valores dados como (tipo, valor)
            args = [{k: GLib.Variant(*v) for k, v in a.items()} if isinstance(a, dict) else a for a in args]
            # Síncrono (não assíncrono): o GDBus tem thread própria, mas sem um laço GLib a `call`
            # assíncrona (fire-and-forget) não esvaziava a fila de forma confiável num app Qt — o
            # JobView do Plasma ficava sem progresso e sem terminar ("Baixando" para sempre). O
            # `call_sync` garante o envio; é curto e NO_AUTO_START falha rápido se o painel não existe.
            self._gio.call_sync(service, path, iface, method, GLib.Variant(signature, tuple(args)), None,
                                Gio.DBusCallFlags.NO_AUTO_START, 1000, None)
        except Exception:
            pass

    def _send(self, service, path, iface, method, args):
        """Sem esperar resposta (o Konstela nunca trava por causa do Plasma)."""
        from PySide6.QtDBus import QDBus
        if self._bus.isConnected():
            self._bus.call(self._message(service, path, iface, method, args), QDBus.CallMode.NoBlock)

    # ---- atividades
    @Slot(str)
    def _activity_changed(self, activity):
        if activity != self._activity:
            self._activity = activity
            self.activityChanged.emit(activity)

    @property
    def activity(self):
        return self._activity if self._store.plasmaPref("activities") else ""

    # ---- downloads
    @Property(bool, notify=panelChanged)
    def panelDownloads(self):
        """O Plasma está mostrando os downloads (então o Konstela não repete os avisos na janela)."""
        if not self._store.plasmaPref("panelDownloads"):
            return False
        if not self._panel_ok and self._bus.isConnected():
            # Antes do primeiro download: o painel de tarefas do Plasma está no ar?
            try:
                self._panel_ok = bool(self._bus.interface().isServiceRegistered(self.JOB_SERVICE).value())
            except Exception:                 # noqa: BLE001
                pass
        return self._panel_ok

    @Slot(QObject, bool)
    def track(self, download, private):
        key = id(download)
        if key in self._jobs or download is None:
            return
        url = QUrl(str(download.property("url").toString() if hasattr(download.property("url"), "toString")
                       else download.property("url")))
        job = {"download": download, "private": bool(private), "path": None, "host": url.host(),
               "url": url, "last": None, "bytes": 0, "time": time.monotonic(), "speed": 0.0,
               "paused": False, "done": False}
        self._jobs[key] = job
        download.destroyed.connect(lambda *_a, k=key: self._forget(k))
        if self._store.plasmaPref("panelDownloads"):
            self._job_created(key)
        self._poll.start()
        self._tick()

    def _request_view(self, private):
        """Pede o JobView pela MESMA conexão (Gio) que envia update/terminate. Antes o requestView ia
        pela QtDBus e o terminate pela Gio: remetente diferente, e o Plasma não casava o terminate ao
        job — a notificação ficava 'Baixando' para sempre. Síncrono e curto: o GDBus manda pela thread
        dele (não precisa de laço GLib, que um app Qt não roda); se o Plasma não responde, falha rápido.
        Devolve o caminho D-Bus do job, ou None."""
        try:
            import gi
            gi.require_version("Gio", "2.0")
            from gi.repository import Gio, GLib
            if getattr(self, "_gio", None) is None:
                self._gio = Gio.bus_get_sync(Gio.BusType.SESSION, None)
            hints = {"transient": GLib.Variant("b", True)} if private else {}
            reply = self._gio.call_sync(self.JOB_SERVICE, "/JobViewServer", "org.kde.JobViewServerV2",
                                        "requestView", GLib.Variant("(sia{sv})", (APP_ID, 3, hints)),      # 3 = cancelar + pausar
                                        GLib.VariantType.new("(o)"), Gio.DBusCallFlags.NO_AUTO_START, 1500, None)
            path = reply.unpack()[0]
            # O Plasma atual devolve /org/kde/notificationmanager/jobs/JobView_N; o kuiserver antigo
            # devolvia /JobViewServer/JobView_N. Aceitar só o antigo fazia o job ser criado no Plasma
            # mas o caminho ser descartado — sem nome/progresso, sem terminar e sem cancelar.
            return path if isinstance(path, str) and path.startswith("/") and "JobView" in path else None
        except Exception:                      # noqa: BLE001  (sem painel é degradação aceitável)
            return None

    def _job_created(self, key):
        job = self._jobs.get(key)
        if job is None:                        # o download sumiu antes de pedirmos o job
            return
        path = self._request_view(bool(job["private"]))
        if not path:
            return
        if not self._panel_ok:
            self._panel_ok = True
            self.panelChanged.emit()
        job["path"] = path
        self._by_path[path] = key
        for sig in ("cancelRequested", "suspendRequested", "resumeRequested"):
            self._bus.connect(self.JOB_SERVICE, path, "org.kde.JobViewV3", sig, self, SLOT(f"_on_{sig}(QDBusMessage)"))
        job["last"] = None                    # força o envio do estado completo
        if job["done"]:
            # Terminou antes de criarmos o job (ex.: "Salvar página", downloads rápidos): sem isto a
            # notificação ficava "Baixando" para sempre
            self._finish(job, job["state"], job.get("file", ""), panel_only=True)
            return
        self._tick()

    def _job_for(self, msg):
        job = self._jobs.get(self._by_path.get(msg.path()))
        return job["download"] if job and not job["done"] else None

    @Slot(QDBusMessage)
    def _on_cancelRequested(self, msg):
        d = self._job_for(msg)
        if d is not None:
            QMetaObject.invokeMethod(d, "cancel")

    @Slot(QDBusMessage)
    def _on_suspendRequested(self, msg):
        d = self._job_for(msg)
        if d is not None:
            QMetaObject.invokeMethod(d, "pause")

    @Slot(QDBusMessage)
    def _on_resumeRequested(self, msg):
        d = self._job_for(msg)
        if d is not None:
            QMetaObject.invokeMethod(d, "resume")

    @Slot(QObject)
    def preserveDownload(self, download):
        """Ao fechar o Konstela, pausa o job do Plasma sem tratá-lo como falha/cancelamento:
        o download foi guardado e volta na lista de downloads na próxima abertura."""
        key = id(download)
        job = self._jobs.pop(key, None)
        if job is None:
            return
        if job.get("path"):
            self._by_path.pop(job["path"], None)
            if not job.get("done"):
                job["done"] = True
                self._send_typed(self.JOB_SERVICE, job["path"], "org.kde.JobViewV3", "update", "(a{sv})",
                                 [{"infoMessage": ("s", "Pausado para continuar no Konstela"),
                                   "suspended": ("b", True), "speed": ("t", 0)}])
                self._send_typed(self.JOB_SERVICE, job["path"], "org.kde.JobViewV3", "terminate",
                                 "(usa{sv})", [0, "", {}])
        if not any(not j["done"] for j in self._jobs.values()):
            self._poll.stop()
            self._update_launcher()

    @Slot(str, str)
    def resumedCompleted(self, path, url):
        """Download retomado pelo DownloadResume terminou: mesmos efeitos de um concluído normal."""
        if not path or not os.path.isfile(path):
            return
        self._mark_origin(path, QUrl(url))
        if self._store.plasmaPref("recentDownloads"):
            self._send_typed(self.AM, "/ActivityManager/Resources", "org.kde.ActivityManager.Resources",
                             "RegisterResourceEvent", "(susu)",
                             [APP_ID, 0, QUrl.fromLocalFile(path).toString(), 0])

    def _forget(self, key):
        job = self._jobs.pop(key, None)
        if job and job["path"]:
            self._by_path.pop(job["path"], None)
            if not job["done"]:
                self._send_typed(self.JOB_SERVICE, job["path"], "org.kde.JobViewV3", "terminate", "(usa{sv})", [1, "", {}])

    def _tick(self):
        now = time.monotonic()
        for key, job in list(self._jobs.items()):
            if job["done"]:
                continue
            d = job["download"]
            try:
                st = d.property("state")
                state = int(st.value if hasattr(st, "value") else st)       # enum do PySide6 não aceita int()
                received = int(d.property("receivedBytes") or 0)
                total = int(d.property("totalBytes") or 0)
                paused = bool(d.property("isPaused"))
                name = str(d.property("downloadFileName") or "")
                folder = str(d.property("downloadDirectory") or "")
            except (RuntimeError, TypeError, ValueError):
                self._forget(key)
                continue
            dt = now - job["time"]
            if dt >= 0.4:
                inst = max(0, received - job["bytes"]) / dt
                job["speed"] = inst if job["speed"] == 0 else job["speed"] * 0.7 + inst * 0.3
                job["bytes"], job["time"] = received, now
            job.update(received=received, total=total, paused=paused, state=state)
            if state in (self.COMPLETED, self.CANCELLED, self.INTERRUPTED):
                job["done"] = True
                job["file"] = os.path.join(folder, name) if name else ""
                self._finish(job, state, job["file"])
                continue
            if job["path"]:
                # Tipos D-Bus explícitos (mesma via tipada do terminate): sem isto o percent ia como
                # inteiro com sinal e o Plasma ignorava — notificação sem detalhes e sem progresso.
                data = {"title": ("s", "Download anônimo" if job["private"] else "Baixando"),
                        "infoMessage": ("s", "Pausado" if paused else "Baixando"),
                        "processedBytes": ("t", received), "suspended": ("b", paused),
                        "speed": ("t", 0 if paused else int(job["speed"]))}
                if not job["private"]:
                    data.update(descriptionLabel1=("s", "Arquivo"), descriptionValue1=("s", T_plain(name)),
                                descriptionLabel2=("s", "De"), descriptionValue2=("s", job["host"] or "—"))
                pct = None
                if total > 0:
                    pct = min(100, int(received * 100 / total))
                    data.update(totalBytes=("t", total), percent=("u", pct))
                sig = (pct, paused, received // (256 * 1024), name)
                if sig != job["last"]:
                    job["last"] = sig
                    self._send_typed(self.JOB_SERVICE, job["path"], "org.kde.JobViewV3", "update", "(a{sv})", [data])
        self._update_launcher()
        if not any(not j["done"] for j in self._jobs.values()):
            self._poll.stop()

    def _finish(self, job, state, path, panel_only=False):
        if job["path"]:
            if state == self.COMPLETED:
                # mesma conexão do terminate: o Plasma recebe o "Abrir" antes do fim
                data = {"processedBytes": ("t", job["received"]), "percent": ("u", 100), "speed": ("t", 0)}
                if job["total"] > 0:
                    data["totalBytes"] = ("t", job["total"])
                if not job["private"] and path:
                    data["destUrl"] = ("s", QUrl.fromLocalFile(path).toString())   # "Abrir" e "Mostrar na pasta"
                self._send_typed(self.JOB_SERVICE, job["path"], "org.kde.JobViewV3", "update", "(a{sv})", [data])
                self._send_typed(self.JOB_SERVICE, job["path"], "org.kde.JobViewV3", "terminate", "(usa{sv})", [0, "", {}])
            elif state == self.CANCELLED:
                self._send_typed(self.JOB_SERVICE, job["path"], "org.kde.JobViewV3", "terminate", "(usa{sv})", [1, "", {}])  # 1 = cancelado
            else:
                self._send_typed(self.JOB_SERVICE, job["path"], "org.kde.JobViewV3", "terminate", "(usa{sv})", [100, "O download foi interrompido.", {}])
        if panel_only:
            return
        if state == self.COMPLETED and not job["private"] and path and os.path.isfile(path):
            self._mark_origin(path, job["url"])
            if self._store.plasmaPref("recentDownloads"):
                # Aparece em "Recentes" do Plasma e no clique direito do ícone na barra de tarefas
                self._send_typed(self.AM, "/ActivityManager/Resources", "org.kde.ActivityManager.Resources",
                                 "RegisterResourceEvent", "(susu)", [APP_ID, 0, QUrl.fromLocalFile(path).toString(), 0])

    def _mark_origin(self, path, url):
        """"Baixado de" no painel de informações do Dolphin (mesmo atributo que Chrome e Firefox usam)."""
        if not self._store.plasmaPref("downloadOrigin") or url.scheme().lower() not in ("http", "https"):
            return
        # nunca grava usuário/senha que viessem no endereço
        clean = QUrl(url)
        clean.setUserInfo(None)               # None remove de vez ("" deixaria um "@" sobrando)
        text = clean.toString(QUrl.ComponentFormattingOption.FullyEncoded)
        if len(text) > 2048:
            return
        try:
            os.setxattr(path, "user.xdg.origin.url", text.encode(), follow_symlinks=False)
        except (OSError, AttributeError):
            pass

    def _update_launcher(self):
        active = [j for j in self._jobs.values() if not j["done"]]
        known = [j for j in active if j.get("total", 0) > 0]
        progress = (sum(j["received"] for j in known) / sum(j["total"] for j in known)) if known else 0.0
        on = bool(active) and self._store.plasmaPref("taskbarProgress")
        props = {"count": len(active), "count-visible": on and len(active) > 0,
                 "progress": round(min(1.0, progress), 2), "progress-visible": on and bool(known)}
        if props != self._launcher_last:
            self._launcher_last = props
            self._emit_launcher(props)

    def _emit_launcher(self, props):
        from PySide6.QtDBus import QDBusMessage
        if self._bus.isConnected():
            msg = QDBusMessage.createSignal(self.LAUNCHER_PATH, "com.canonical.Unity.LauncherEntry", "Update")
            msg.setArguments([self.APP_URI, props])
            self._bus.send(msg)

    def clear_launcher(self):
        self._emit_launcher({"count": 0, "count-visible": False, "progress": 0.0, "progress-visible": False})

    # ---- KDE Connect
    @Property("QVariantList", notify=devicesChanged)
    def devices(self):
        return self._devices

    @Slot()
    def refreshDevices(self):
        """Aparelhos pareados e alcançáveis agora: [{id, name, type}]."""
        found = []
        ids = self._call(self.KDECONNECT, "/modules/kdeconnect", "org.kde.kdeconnect.daemon", "devices",
                         [True, True], timeout=800)
        for dev in (ids[0] if ids and isinstance(ids[0], list) else [])[:10]:
            if not isinstance(dev, str) or not self.DEVICE_ID.match(dev):
                continue
            info = {"id": dev, "name": "", "type": ""}
            for prop in ("name", "type"):
                r = self._call(self.KDECONNECT, f"/modules/kdeconnect/devices/{dev}",
                               "org.freedesktop.DBus.Properties", "Get", ["org.kde.kdeconnect.device", prop], timeout=800)
                v = r[0].variant() if r and hasattr(r[0], "variant") else (r[0] if r else "")
                info[prop] = T_plain(str(v))[:80] if v else ""
            found.append(info)
        if found != self._devices:
            self._devices = found
            self.devicesChanged.emit()

    @Slot(str, str, result=bool)
    def shareToDevice(self, device, url):
        if not self.DEVICE_ID.match(device or "") or QUrl(url).scheme().lower() not in ("http", "https") \
                or len(url) > 8192:
            return False
        r = self._call(self.KDECONNECT, f"/modules/kdeconnect/devices/{device}/share",
                       "org.kde.kdeconnect.device.share", "shareUrl", [url], timeout=3000)
        return r is not None


def T_plain(text):
    """Texto para mostrar fora do navegador: sem caracteres de controle nem de disfarce."""
    return _NAME_SNEAKY.sub("", str(text or "")).strip()


class DownloadResume(QObject):
    """Downloads pausados/em andamento preservados entre execuções.

    O QtWebEngine cancela o pedido e apaga o `.download` parcial quando o perfil termina no
    fechamento. Aqui o parcial é guardado em ~/.local/share/konstela/pending-downloads e, na
    próxima abertura, aparece no painel lateral; "Continuar" retoma do ponto salvo com um
    pedido HTTP Range próprio (QNetworkAccessManager) e, ao concluir, entrega o arquivo na
    pasta original e registra no histórico normal."""

    changed = Signal()
    finished = Signal(str, str)             # nome final, caminho final

    _ID = re.compile(r"^[0-9a-f]{16}$")
    _CONTENT_RANGE = re.compile(r"^bytes (\d+)-(\d+)/(\d+|\*)$")

    def __init__(self, data_dir, store, profile=None, plasma=None, profiles=None, download_root=None):
        super().__init__()
        self._store = store
        self._profile = profile
        self._plasma = plasma
        self._profiles = profiles
        self._root = Path(download_root) if download_root else \
            Path(QStandardPaths.writableLocation(QStandardPaths.DownloadLocation))
        self._dir = Path(data_dir) / "pending-downloads"
        self._file = Path(data_dir) / "pending-downloads.json"
        self._entries = []
        self._active = {}                    # id → {reply, file, offset, speed, …}
        self._jar = QNetworkCookieJar()
        self._nam = QNetworkAccessManager(self)
        self._nam.setCookieJar(self._jar)
        if profile is not None:
            try:
                cs = profile.cookieStore()
                cs.cookieAdded.connect(self._cookie_added)
                cs.cookieRemoved.connect(self._cookie_removed)
                cs.loadAllCookies()
            except Exception:                # noqa: BLE001  (sem perfil: só usa sem cookies)
                pass
        self._notify = QTimer(self, singleShot=True, interval=150)
        self._notify.timeout.connect(self._emit_progress)
        self._load()

    # ---- cookies do perfil normal, para retomar sessões autenticadas
    def _cookie_added(self, cookie):
        try:
            self._jar.insertCookie(cookie)
        except Exception:                    # noqa: BLE001
            pass

    def _cookie_removed(self, cookie):
        try:
            self._jar.deleteCookie(cookie)
        except Exception:                    # noqa: BLE001
            pass

    # ---- estado visível ao QML
    @Property("QVariantList", notify=changed)
    def downloads(self):
        out = []
        for e in self._entries:
            part = self._part(e["id"])
            try:
                size = part.stat().st_size
            except OSError:
                size = 0
            a = self._active.get(e["id"])
            out.append({
                "id": e["id"], "url": e["url"], "dir": e["dir"], "name": e["name"],
                "total": int(e["total"]), "received": int(size), "started": int(e["started"]),
                "state": e["state"], "error": e.get("error", ""),
                "speed": float(a.get("speed", 0.0)) if a else 0.0,
            })
        return out

    @Property(int, notify=changed)
    def activeCount(self):
        return sum(1 for e in self._entries if e["state"] == "downloading")

    @Property(float, notify=changed)
    def activeReceived(self):
        total = 0
        for e in self._entries:
            if e["state"] == "downloading":
                try:
                    total += self._part(e["id"]).stat().st_size
                except OSError:
                    pass
        return float(total)

    @Property(float, notify=changed)
    def activeTotal(self):
        ents = [e for e in self._entries if e["state"] == "downloading"]
        if not ents or any(e["total"] <= 0 for e in ents):
            return 0.0
        return float(sum(e["total"] for e in ents))

    @Property(float, notify=changed)
    def totalSpeed(self):
        return float(sum(a.get("speed", 0.0) for a in self._active.values()))

    # ---- armazenamento dos parciais
    def _part(self, eid):
        return self._dir / (eid + ".part")

    def _find(self, eid):
        for e in self._entries:
            if e["id"] == eid:
                return e
        return None

    def _clean_target(self, folder, name):
        if not isinstance(folder, str) or not isinstance(name, str) or not folder or not name:
            return None, None
        safe = safe_download_name(name)
        if safe["traversal"] or safe["changed"] or not safe["name"]:
            return None, None
        if "/" in name or "\\" in name or "\x00" in name:
            return None, None
        base = os.path.realpath(str(self._root))
        try:
            d = os.path.realpath(folder)
            if os.path.commonpath([base, d]) != base or not os.path.isdir(d):
                return None, None
        except (ValueError, OSError):
            return None, None
        return d, safe["name"]

    def _load(self):
        try:
            data = json.loads(self._file.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            data = []
        entries = []
        seen = set()
        for raw in data if isinstance(data, list) else []:
            if not isinstance(raw, dict):
                continue
            eid = str(raw.get("id") or "")
            if not self._ID.match(eid) or eid in seen:
                continue
            url = str(raw.get("url") or "")
            if not url.startswith(("http://", "https://")) or len(url) > 4096:
                continue
            folder, name = self._clean_target(raw.get("dir"), raw.get("name"))
            if not folder:
                continue
            part = self._part(eid)
            if not part.is_file():
                continue
            try:
                total = max(0, int(raw.get("total") or 0))
                started = int(raw.get("started") or time.time())
            except (TypeError, ValueError):
                continue
            seen.add(eid)
            entries.append({"id": eid, "url": url, "dir": folder, "name": name,
                            "total": total, "started": started, "state": "paused", "error": ""})
        self._entries = entries
        # Parciais órfãos (entrada apagada/ inválida) não ficam ocupando disco.
        try:
            for p in self._dir.iterdir():
                if p.is_file() and p.name.endswith(".part") and p.name[:-5] not in seen:
                    p.unlink()
        except OSError:
            pass

    def _save(self):
        try:
            self._dir.mkdir(parents=True, exist_ok=True)
            os.chmod(self._dir, 0o700)
            data = [{"id": e["id"], "url": e["url"], "dir": e["dir"], "name": e["name"],
                     "total": int(e["total"]), "started": int(e["started"])} for e in self._entries]
            write_private(self._file, json.dumps(data, ensure_ascii=False, indent=1))
        except OSError:
            pass

    def _touch(self, immediate=False):
        if immediate:
            self._notify.stop()
            self.changed.emit()
        elif not self._notify.isActive():
            self._notify.start()

    def _emit_progress(self):
        self.changed.emit()

    # ---- entrada/saída do aplicativo
    @Slot(QObject, result=bool)
    def preserve(self, download):
        """Guarda o parcial e os dados de um QWebEngineDownloadRequest ainda não concluído."""
        if download is None:
            return False
        try:
            st = download.property("state")
            st = int(st.value if hasattr(st, "value") else st)
            if st not in (0, 1):             # Requested / InProgress
                return False
            u = download.property("url")
            url = u.toString() if hasattr(u, "toString") else str(u)
            if not url.startswith(("http://", "https://")) or len(url) > 4096:
                return False
            folder = str(download.property("downloadDirectory") or "")
            raw_name = str(download.property("downloadFileName") or "")
            total = max(0, int(download.property("totalBytes") or 0))
            received = max(0, int(download.property("receivedBytes") or 0))
        except (RuntimeError, TypeError, ValueError):
            return False
        folder, name = self._clean_target(folder, raw_name)
        if not folder:
            return False
        src = os.path.join(folder, name + ".download")
        if os.path.islink(src):
            return False
        if not os.path.isfile(src) and received > 0:
            return False
        eid = secrets.token_hex(8)
        while self._find(eid):
            eid = secrets.token_hex(8)
        try:
            self._dir.mkdir(parents=True, exist_ok=True)
            os.chmod(self._dir, 0o700)
        except OSError:
            return False
        dst = self._part(eid)
        try:
            if os.path.isfile(src):
                try:
                    os.link(src, dst)        # instantâneo e sobrevive ao unlink do Qt no fechamento
                except OSError:
                    fd = os.open(dst, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
                    with open(src, "rb") as rf, os.fdopen(fd, "wb") as wf:
                        shutil.copyfileobj(rf, wf)
                    os.chmod(dst, 0o600)
            else:
                fd = os.open(dst, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
                os.close(fd)
                os.chmod(dst, 0o600)
        except OSError:
            try:
                dst.unlink()
            except OSError:
                pass
            return False
        self._entries.append({"id": eid, "url": url, "dir": folder, "name": name,
                              "total": total, "started": int(time.time()),
                              "state": "paused", "error": ""})
        self._save()
        self._touch(immediate=True)
        if self._plasma is not None:
            try:
                self._plasma.preserveDownload(download)
            except Exception:                # noqa: BLE001
                pass
        return True

    @Slot()
    def shutdown(self):
        """aboutToQuit: guarda os downloads WebEngine e pausa os retomados pelo QNAM."""
        if self._profiles is not None:
            try:
                QMetaObject.invokeMethod(self._profiles, "preserveActiveForExit")
            except Exception:                # noqa: BLE001
                pass
        changed = False
        for eid in list(self._active.keys()):
            e = self._find(eid)
            a = self._close_active(eid)
            if e is not None and a is not None and a.get("stop") != "cancel":
                e["state"] = "paused"
                e["error"] = ""
                changed = True
        if changed or self._entries:
            self._save()
        self._notify.stop()

    # ---- retomar / pausar / cancelar
    def _disconnect_reply(self, reply):
        # Solta os callbacks Python (que apontam para este objeto) antes de destruir a resposta:
        # sem isto o PySide pode destruir o QNetworkAccessManager (pai da reply) no meio do
        # destrutor da própria reply, derrubando o processo.
        for sig in (reply.readyRead, reply.finished):
            try:
                sig.disconnect()
            except (RuntimeError, TypeError):
                pass

    def _discard_reply(self, reply):
        if reply is None:
            return
        self._disconnect_reply(reply)
        try:
            reply.deleteLater()
        except RuntimeError:
            pass

    def _close_active(self, eid):
        a = self._active.pop(eid, None)
        if not a:
            return None
        f = a.get("file")
        if f is not None:
            try:
                f.close()
            except OSError:
                pass
            a["file"] = None
        reply = a.get("reply")
        if reply is not None:
            self._disconnect_reply(reply)
            try:
                reply.abort()
            except RuntimeError:
                pass
            try:
                reply.deleteLater()
            except RuntimeError:
                pass
        return a

    @Slot(str)
    def start(self, eid):
        e = self._find(eid)
        if not e or eid in self._active:
            return
        part = self._part(eid)
        try:
            size = part.stat().st_size
        except OSError:
            size = 0
            try:
                self._dir.mkdir(parents=True, exist_ok=True)
                os.chmod(self._dir, 0o700)
                with open(part, "wb"):
                    pass
                os.chmod(part, 0o600)
            except OSError:
                e["state"] = "interrupted"
                e["error"] = "Não foi possível preparar o arquivo"
                self._save()
                self._touch(immediate=True)
                return
        if e["total"] > 0 and size >= e["total"]:
            self._finalize(e, part)
            return
        req = QNetworkRequest(QUrl(e["url"]))
        if self._profile is not None:
            try:
                ua = str(self._profile.httpUserAgent() or "")
            except Exception:                # noqa: BLE001
                ua = ""
            if ua:
                req.setHeader(QNetworkRequest.KnownHeaders.UserAgentHeader, ua)
        req.setRawHeader(b"Accept", b"*/*")
        req.setRawHeader(b"Accept-Encoding", b"identity")
        req.setAttribute(QNetworkRequest.Attribute.RedirectPolicyAttribute,
                         QNetworkRequest.RedirectPolicy.NoLessSafeRedirectPolicy)
        if size > 0:
            req.setRawHeader(b"Range", f"bytes={size}-".encode("ascii"))
        reply = self._nam.get(req)
        a = {"reply": reply, "file": None, "prepared": False, "offset": size, "stop": None,
             "error": "", "speed": 0.0, "last_t": time.monotonic(), "last_bytes": size}
        self._active[eid] = a
        e["state"] = "downloading"
        e["error"] = ""
        reply.readyRead.connect(lambda eid=eid, reply=reply: self._on_ready(eid, reply))
        reply.finished.connect(lambda eid=eid, reply=reply: self._on_finished(eid, reply))
        self._touch(immediate=True)

    @Slot(str)
    def pause(self, eid):
        e = self._find(eid)
        if not e:
            return
        self._close_active(eid)
        if e["state"] == "downloading":
            e["state"] = "paused"
            e["error"] = ""
            self._save()
            self._touch(immediate=True)

    @Slot(str)
    def cancel(self, eid):
        e = self._find(eid)
        if not e:
            return
        self._close_active(eid)
        self._entries = [x for x in self._entries if x["id"] != eid]
        try:
            self._part(eid).unlink()
        except OSError:
            pass
        self._save()
        self._touch(immediate=True)

    # ---- resposta HTTP / progresso
    def _prepare(self, eid, e, a, reply):
        status = reply.attribute(QNetworkRequest.Attribute.HttpStatusCodeAttribute)
        try:
            status = int(status) if status is not None else 0
        except (TypeError, ValueError):
            status = 0
        if status == 416:
            if e["total"] > 0 and a["offset"] >= e["total"]:
                a["stop"] = "finish"
            else:
                a["stop"] = "fail"
                a["error"] = "O servidor recusou a retomada"
            reply.abort()
            return False
        if status not in (200, 206):
            a["stop"] = "fail"
            a["error"] = f"Servidor respondeu HTTP {status}" if status else "Sem resposta do servidor"
            reply.abort()
            return False
        offset = a["offset"]
        if status == 206:
            raw = bytes(reply.rawHeader("Content-Range") or b"").decode("latin1").strip()
            m = self._CONTENT_RANGE.match(raw)
            if not m or int(m.group(1)) != offset:
                a["stop"] = "fail"
                a["error"] = "Resposta inválida ao retomar o download"
                reply.abort()
                return False
            if m.group(3) != "*":
                try:
                    e["total"] = int(m.group(3))
                except ValueError:
                    pass
        else:
            if offset > 0:
                offset = 0                   # servidor ignorou Range: recomeça do zero
            try:
                clen = int(reply.header(QNetworkRequest.KnownHeaders.ContentLengthHeader) or 0)
            except (TypeError, ValueError):
                clen = 0
            if clen > 0:
                e["total"] = clen
        part = self._part(eid)
        f = None
        try:
            self._dir.mkdir(parents=True, exist_ok=True)
            os.chmod(self._dir, 0o700)
            if part.exists():
                f = open(part, "r+b", buffering=0)
            else:
                f = open(part, "w+b", buffering=0)
                os.chmod(part, 0o600)
            f.seek(0, os.SEEK_END)
            cur = f.tell()
            if offset == 0 and cur > 0:
                f.seek(0)
                f.truncate(0)
            f.seek(offset)
        except OSError:
            if f is not None:
                try:
                    f.close()
                except OSError:
                    pass
            a["stop"] = "fail"
            a["error"] = "Não foi possível abrir o arquivo parcial"
            reply.abort()
            return False
        a["file"] = f
        a["offset"] = offset
        a["prepared"] = True
        a["last_bytes"] = offset
        a["last_t"] = time.monotonic()
        return True

    def _on_ready(self, eid, reply):
        a = self._active.get(eid)
        e = self._find(eid)
        if not a or a.get("reply") is not reply or not e or a.get("stop"):
            return
        try:
            data = reply.readAll()
        except RuntimeError:
            return
        if not a["prepared"]:
            if not self._prepare(eid, e, a, reply):
                return
        if data.isEmpty():
            return
        try:
            a["file"].write(bytes(data))
            size = a["file"].tell()
        except (OSError, RuntimeError, ValueError):
            a["stop"] = "fail"
            a["error"] = "Não foi possível gravar o arquivo"
            try:
                reply.abort()
            except RuntimeError:
                pass
            return
        now = time.monotonic()
        dt = now - a["last_t"]
        if dt >= 0.25:
            inst = max(0, size - a["last_bytes"]) / dt
            a["speed"] = inst if a["speed"] == 0 else a["speed"] * 0.6 + inst * 0.4
            a["last_t"] = now
            a["last_bytes"] = size
        self._touch()

    def _on_finished(self, eid, reply):
        a = self._active.get(eid)
        if not a or a.get("reply") is not reply or a.get("finishing"):
            return
        a["finishing"] = True
        e = self._find(eid)
        if e is None:
            self._close_active(eid)
            return
        if a["stop"] is None and not a["prepared"]:
            self._prepare(eid, e, a, reply)
        f = a.get("file")
        if f is not None:
            try:
                f.close()
            except OSError:
                pass
            a["file"] = None
        self._active.pop(eid, None)
        stop = a["stop"]
        if stop == "cancel":
            self._discard_reply(reply)
            return
        if stop == "pause":
            e["state"] = "paused"
            e["error"] = ""
            self._discard_reply(reply)
            self._save()
            self._touch(immediate=True)
            return
        if stop == "finish":
            self._discard_reply(reply)
            self._finalize(e, self._part(eid))
            return
        if stop == "fail":
            e["state"] = "interrupted"
            e["error"] = a.get("error") or "Falha no download"
            self._discard_reply(reply)
            self._save()
            self._touch(immediate=True)
            return
        err = reply.error()
        self._discard_reply(reply)
        if err != QNetworkReply.NetworkError.NoError:
            e["state"] = "interrupted"
            e["error"] = "Falha de rede"
            self._save()
            self._touch(immediate=True)
            return
        part = self._part(eid)
        try:
            size = part.stat().st_size
        except OSError:
            size = 0
        if e["total"] > 0 and size < e["total"]:
            e["state"] = "interrupted"
            e["error"] = "A conexão terminou antes do fim"
            self._save()
            self._touch(immediate=True)
            return
        self._finalize(e, part)

    def _unique_path(self, folder, name):
        stem, ext = os.path.splitext(name)
        for i in range(1, 10000):
            cand = os.path.join(folder, f"{stem} ({i}){ext}")
            if not os.path.exists(cand):
                return cand
        return os.path.join(folder, f"{stem} ({secrets.token_hex(3)}){ext}")

    def _finalize(self, e, part):
        eid = e["id"]
        self._close_active(eid)
        try:
            folder, name = self._clean_target(e["dir"], e["name"])
            if not folder:
                raise OSError("destino inválido")
            if not part.exists():
                self._dir.mkdir(parents=True, exist_ok=True)
                os.chmod(self._dir, 0o700)
                with open(part, "wb"):
                    pass
            target = os.path.join(folder, name)
            if os.path.exists(target):
                target = self._unique_path(folder, name)
            try:
                os.replace(part, target)
            except OSError:
                shutil.copyfile(part, target)
                os.unlink(part)
            try:
                mask = os.umask(0)
                os.umask(mask)
                os.chmod(target, 0o666 & ~mask)
            except OSError:
                pass
            size = os.path.getsize(target)
        except OSError:
            e["state"] = "interrupted"
            e["error"] = "Não foi possível salvar o arquivo"
            self._save()
            self._touch(immediate=True)
            return
        self._entries = [x for x in self._entries if x["id"] != eid]
        self._save()
        if self._store is not None:
            try:
                self._store.addDownloadRecord({"path": target, "url": e["url"], "size": size,
                                               "started": e["started"]})
            except Exception:                # noqa: BLE001
                pass
        if self._plasma is not None:
            try:
                self._plasma.resumedCompleted(target, e["url"])
            except Exception:                # noqa: BLE001
                pass
        self._touch(immediate=True)
        self.finished.emit(os.path.basename(target), target)


class KeplerMessagesModel(QAbstractListModel):
    """Modelo incremental para o chat do Kepler no QML (evita reconstruir todos os itens no streaming)."""

    KIND, TEXT, DETAIL, OK, ITEMS = range(Qt.ItemDataRole.UserRole + 1, Qt.ItemDataRole.UserRole + 6)
    _KEYS = {KIND: "msgKind", TEXT: "msgText", DETAIL: "msgDetail", OK: "msgOk", ITEMS: "msgItems"}
    countChanged = Signal()

    def __init__(self, max_rows: int = 80, parent=None):
        super().__init__(parent)
        self._max_rows = max_rows
        self._rows = []

    def roleNames(self):
        return {role: QByteArray(name.encode()) for role, name in self._KEYS.items()}

    def rowCount(self, parent=QModelIndex()):
        return 0 if parent.isValid() else len(self._rows)

    def data(self, index, role=Qt.ItemDataRole.DisplayRole):
        if not index.isValid() or not (0 <= index.row() < len(self._rows)):
            return None
        row = self._rows[index.row()]
        if role == self.KIND:
            return row.get("kind", "")
        if role == self.TEXT:
            return row.get("text", "")
        if role == self.DETAIL:
            return row.get("detail", "")
        if role == self.OK:
            return bool(row.get("ok", True))
        if role == self.ITEMS:
            return row.get("items", [])
        return None

    @Property(int, notify=countChanged)
    def count(self):
        return len(self._rows)

    def append_item(self, item: dict) -> int:
        if len(self._rows) >= self._max_rows:
            cut = len(self._rows) - self._max_rows + 1
            self.beginRemoveRows(QModelIndex(), 0, cut - 1)
            del self._rows[:cut]
            self.endRemoveRows()
        pos = len(self._rows)
        self.beginInsertRows(QModelIndex(), pos, pos)
        self._rows.append(item)
        self.endInsertRows()
        self.countChanged.emit()
        return pos

    def update_text(self, row_idx: int, new_text: str) -> None:
        if not (0 <= row_idx < len(self._rows)):
            return
        self._rows[row_idx]["text"] = new_text
        idx = self.index(row_idx, 0)
        self.dataChanged.emit(idx, idx, [self.TEXT])

    def update_item(self, row_idx: int, item: dict) -> None:
        if not (0 <= row_idx < len(self._rows)):
            return
        self._rows[row_idx] = item
        idx = self.index(row_idx, 0)
        self.dataChanged.emit(idx, idx, list(self._KEYS.keys()))

    def remove_at(self, row_idx: int) -> bool:
        if not (0 <= row_idx < len(self._rows)):
            return False
        self.beginRemoveRows(QModelIndex(), row_idx, row_idx)
        del self._rows[row_idx]
        self.endRemoveRows()
        self.countChanged.emit()
        return True

    def clear(self) -> None:
        if not self._rows:
            return
        self.beginResetModel()
        self._rows.clear()
        self.endResetModel()
        self.countChanged.emit()


class KeplerClient(QObject):
    """Cliente sob demanda do painel lateral do Kepler (socket fora da sandbox ou QProcess local)."""

    stateChanged = Signal()
    detailsChanged = Signal()
    messagesChanged = Signal()
    statusChanged = Signal()
    progressChanged = Signal()
    availabilityChanged = Signal()
    wakeDetected = Signal()
    askChanged = Signal()
    browserActionRequested = Signal("QVariantMap")
    browserRequestReceived = Signal(int, str, "QVariantMap")
    linkPreview = Signal(str, str, str, str)
    scrollToEnd = Signal()

    MAX_MESSAGES = 80
    MAX_LINE_BYTES = 4 * 1024 * 1024
    FLUSH_MS = 65

    def __init__(self, store: Store, parent=None):
        super().__init__(parent)
        self._store = store
        self._sock_path = os.environ.get("KONSTELA_KEPLER_SOCK", "").strip()
        self._available = bool(
            os.environ.get("KONSTELA_KEPLER_AVAILABLE") == "1"
            or find_kepler_dir() is not None
            or find_antigravity_dir() is not None
        )
        self._active_engine = self._store.keplerEngine
        self._active_interactive = self._store.keplerInteractiveResearch
        self._active_wake = self._store.keplerWakeWord
        self._socket = None
        self._process = None
        self._buffer = b""
        self._pending_writes = []
        self._running = False
        self._busy = False
        self._listening = False
        self._status_speaking = False
        self._speaking_reply = False
        self._mode = "texto"
        self._model = ""
        self._brain = "local"
        self._models = []
        self._brains = []
        self._voices = []
        self._voice_name = ""
        self._voice_speed = 1.0
        self._whisper_models = []
        self._whisper_model = "base"
        self._status_activity = ""
        self._status_label = ""
        self._levels = []
        self._progress_steps = []
        self._progress_has_action = False
        self._cancelled_by_user = False
        self._error = ""
        self._msg_model = KeplerMessagesModel(max_rows=self.MAX_MESSAGES, parent=self)
        self._reply_idx = -1
        self._pending_delta = []
        self._pending_ask = {}
        self._preview_cache = {}
        self._inhibit_cookies = []
        self._flush_timer = QTimer(self, singleShot=True, interval=self.FLUSH_MS)
        self._flush_timer.timeout.connect(self._flush_messages)
        self._store.prefsChanged.connect(self._on_prefs_changed)
        self._store.enginesChanged.connect(self._sync_engines)

    def _hello_payload(self):
        return {
            "type": "konstela_hello",
            "engines": [
                {"id": e.get("id", ""), "name": e.get("name", ""), "keyword": e.get("keyword", ""), "url": e.get("url", "")}
                for e in (self._store.engines or [])
            ],
            "default_engine": self._store.defaultEngine,
        }

    def _sync_engines(self):
        if self._running:
            self._send_json(self._hello_payload())

    def _on_prefs_changed(self):
        if not self._store.keplerEnabled and self._running:
            self.stop()
            self._msg_model.clear()
            self._reply_idx = -1
            self._pending_delta.clear()
            self._pending_ask = {}
            self.messagesChanged.emit()
            self.askChanged.emit()
            self._active_engine = self._store.keplerEngine
            return
        new_engine = self._store.keplerEngine
        if new_engine != self._active_engine:
            self._active_engine = new_engine
            if self._running:
                self.stop()
                self._models = []
                self._brains = []
                self._error = ""
                self.detailsChanged.emit()
                self._append_msg({
                    "kind": "notice",
                    "text": f"Motor alterado para {'Antigravity SDK' if new_engine == 'antigravity' else 'Kepler padrão'}. Reiniciando…",
                    "detail": "info",
                    "ok": True,
                    "items": [],
                })
                if self._store.keplerEnabled:
                    # Pequena folga para o supervisor (kepler_bridge.py) encerrar o processo anterior
                    # antes de abrir a nova conexão no mesmo socket Unix.
                    def _restart():
                        if self._store.keplerEnabled and not self._running and self._active_engine == new_engine:
                            self.ensureStarted()
                    QTimer.singleShot(200, _restart)

        new_interactive = self._store.keplerInteractiveResearch
        if new_interactive != self._active_interactive:
            self._active_interactive = new_interactive
            if self._running:
                self._send_json({"type": "research_mode", "interactive": new_interactive})
        new_wake = self._store.keplerWakeWord
        if new_wake != self._active_wake:
            self._active_wake = new_wake
            if not new_wake:
                self._remove_wake_notices()
            if self._running:
                self._send_json({"type": "wakeword", "enabled": new_wake})
            elif new_wake and self._store.keplerEnabled:
                self.ensureStarted()

    def _remove_wake_notices(self):
        rows = self._msg_model._rows
        kept = [r for r in rows if not (r.get("kind") == "notice" and str(r.get("text") or "").startswith("Escuta ativa"))]
        if len(kept) != len(rows):
            self._msg_model.beginResetModel()
            self._msg_model._rows = kept
            self._msg_model.endResetModel()
            self._msg_model.countChanged.emit()
            self.messagesChanged.emit()

    @Property(bool, notify=availabilityChanged)
    def keplerInstalled(self):
        return self._available

    @Property(str, constant=True)
    def installCommand(self):
        return "curl -fsSL https://raw.githubusercontent.com/MarleyS439/kepler/master/install.sh | bash"

    @Slot()
    def refreshAvailability(self):
        self._available = bool(
            os.environ.get("KONSTELA_KEPLER_AVAILABLE") == "1"
            or find_kepler_dir() is not None
            or find_antigravity_dir() is not None
        )
        self.availabilityChanged.emit()
        self.stateChanged.emit()

    @Property(bool, notify=availabilityChanged)
    def antigravityAvailable(self):
        return find_antigravity_dir() is not None

    @Property(bool, constant=True)
    def available(self):
        return self._available

    @Property(bool, notify=stateChanged)
    def running(self):
        return self._running

    @Property(bool, notify=stateChanged)
    def busy(self):
        return self._busy

    @Property(bool, notify=statusChanged)
    def listening(self):
        return self._listening

    @Property(bool, notify=statusChanged)
    def statusSpeaking(self):
        return self._status_speaking

    @Property(bool, notify=statusChanged)
    def speakingReply(self):
        return self._speaking_reply

    @Property(str, notify=stateChanged)
    def mode(self):
        return self._mode

    @Property(str, notify=stateChanged)
    def modelName(self):
        return self._model

    @Property(str, notify=detailsChanged)
    def brain(self):
        return self._brain

    @Property("QVariantList", notify=detailsChanged)
    def models(self):
        return self._models

    @Property("QVariantList", notify=detailsChanged)
    def brains(self):
        return self._brains

    @Property("QVariantList", notify=detailsChanged)
    def voices(self):
        return self._voices

    @Property(str, notify=stateChanged)
    def voice(self):
        return self._voice_name

    @Property(str, notify=messagesChanged)
    def lastAssistantSummary(self):
        for row in reversed(self._msg_model._rows):
            if row.get("kind") == "assistant" and (row.get("text") or "").strip():
                txt = re.sub(r"\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)", r"\1", row.get("text") or "")
                txt = re.sub(r"[*_`#>-]+", " ", txt)
                txt = " ".join(txt.split())
                return txt[:160] + ("…" if len(txt) > 160 else "")
        return ""

    @Slot(str, str)
    def notifyCompletion(self, title: str, body: str = ""):
        """Dispara notificação nativa no Plasma via D-Bus (org.freedesktop.Notifications) ao concluir tarefa autônoma."""
        try:
            from gi.repository import Gio, GLib
            bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
            bus.call_sync(
                "org.freedesktop.Notifications",
                "/org/freedesktop/Notifications",
                "org.freedesktop.Notifications",
                "Notify",
                GLib.Variant(
                    "(susssasa{sv}i)",
                    (
                        "Konstela · Kepler",
                        0,
                        "konstela",
                        str(title or "Kepler concluiu a tarefa"),
                        str(body or ""),
                        [],
                        {},
                        5000,
                    ),
                ),
                None,
                Gio.DBusCallFlags.NONE,
                1500,
                None,
            )
        except Exception:
            pass

    @Property(float, notify=stateChanged)
    def voiceSpeed(self):
        return self._voice_speed

    @Property("QVariantList", notify=detailsChanged)
    def whisperModels(self):
        return self._whisper_models

    @Property(str, notify=detailsChanged)
    def whisperModel(self):
        return self._whisper_model

    @Property(str, notify=statusChanged)
    def statusActivity(self):
        return self._status_activity

    @Property(str, notify=statusChanged)
    def statusLabel(self):
        return self._status_label

    @Property("QVariantList", notify=statusChanged)
    def levels(self):
        return self._levels

    @Property("QVariantList", notify=statusChanged)
    def audioLevels(self):
        return list(self._levels)

    @Property("QVariantList", notify=progressChanged)
    def progressSteps(self):
        return list(self._progress_steps)

    @Property(bool, notify=progressChanged)
    def progressHasAction(self):
        return bool(self._progress_has_action)

    @Property(bool, notify=progressChanged)
    def progressCancelled(self):
        return bool(self._cancelled_by_user)

    @Slot()
    def dismissProgress(self):
        if self._progress_steps or self._progress_has_action or self._cancelled_by_user:
            self._progress_steps = []
            self._progress_has_action = False
            self._cancelled_by_user = False
            self.progressChanged.emit()

    def _reset_progress(self):
        if self._progress_steps or self._progress_has_action or self._cancelled_by_user:
            self._progress_steps = []
            self._progress_has_action = False
            self._cancelled_by_user = False
            self.progressChanged.emit()

    def _set_active_step(self, label: str, detail: str = ""):
        clean = (label or "").strip()
        if not clean:
            return
        steps = list(self._progress_steps)
        if steps and steps[-1].get("state") == "active":
            if steps[-1].get("label") == clean and steps[-1].get("detail") == detail:
                return
            steps[-1] = {"label": clean, "detail": detail, "state": "active"}
        else:
            steps.append({"label": clean, "detail": detail, "state": "active"})
        # Mantém enxuto para não poluir o painel em fluxos longos
        self._progress_steps = steps[-12:]
        self.progressChanged.emit()

    def _finish_active_step(self, ok: bool = True, label: str = "", detail: str = ""):
        steps = list(self._progress_steps)
        state = "done" if ok else "error"
        clean_label = (label or "").strip()
        clean_detail = (detail or "").strip()
        if steps and steps[-1].get("state") == "active":
            prev_label = steps[-1].get("label") or ""
            steps[-1] = {
                "label": clean_label or prev_label,
                "detail": clean_detail or steps[-1].get("detail") or "",
                "state": state,
            }
        elif clean_label:
            steps.append({"label": clean_label, "detail": clean_detail, "state": state})
        else:
            return
        self._progress_steps = steps[-12:]
        self.progressChanged.emit()

    def _finalize_progress(self):
        if not self._progress_steps:
            return
        changed = False
        steps = []
        for s in self._progress_steps:
            if s.get("state") == "active":
                if self._cancelled_by_user:
                    steps.append({**s, "label": "Interrompido por você", "state": "error"})
                else:
                    steps.append({**s, "state": "done"})
                changed = True
            else:
                steps.append(s)
        if changed:
            self._progress_steps = steps
            self.progressChanged.emit()
        elif self._cancelled_by_user:
            self.progressChanged.emit()

    @Property(str, notify=stateChanged)
    def errorText(self):
        return self._error

    @Slot()
    def clearError(self):
        if self._error:
            self._error = ""
            self.stateChanged.emit()

    @Slot(int)
    def dismissMessage(self, index: int):
        """Remove uma notificação/mensagem específica do histórico visível do chat."""
        if self._msg_model.remove_at(int(index)):
            if self._reply_idx == index:
                self._reply_idx = -1
            elif self._reply_idx > index:
                self._reply_idx -= 1
            self.messagesChanged.emit()

    @Property(QObject, constant=True)
    def messagesModel(self):
        return self._msg_model

    @Property("QVariantList", notify=messagesChanged)
    def messages(self):
        return self._msg_model._rows

    @Property("QVariantMap", notify=askChanged)
    def pendingAsk(self):
        return self._pending_ask

    @Slot(result=str)
    def makeScreenCapturePath(self):
        """Arquivo temporário privado (0700) visível também fora da sandbox (SOCKET_DIR/tmp)."""
        base = Path(tempfile.gettempdir())
        cap_dir = base / "konstela-kepler-cap"
        cap_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
        try:
            os.chmod(cap_dir, 0o700)
        except OSError:
            pass
        return str(cap_dir / f"cap-{secrets.token_hex(8)}.png")

    @Slot()
    def ensureStarted(self):
        if not self._store.keplerEnabled or self._running:
            return
        self._error = ""
        self._buffer = b""
        if self._sock_path:
            sock = QLocalSocket(self)
            sock.connected.connect(self._on_connected)
            sock.readyRead.connect(self._on_ready_read)
            sock.disconnected.connect(self._on_disconnected)
            sock.errorOccurred.connect(self._on_socket_error)
            self._socket = sock
            self._running = True
            self.stateChanged.emit()
            sock.connectToServer(self._sock_path)
            self._send_json(self._hello_payload())
            self._send_json({"type": "research_mode", "interactive": self._store.keplerInteractiveResearch})
            if self._store.keplerWakeWord:
                self._send_json({"type": "wakeword", "enabled": True})
            self._send_json({"type": "details"})
            return

        kdir = find_kepler_dir()
        if not kdir:
            self._error = "Kepler não encontrado neste computador."
            self.stateChanged.emit()
            return
        proc = QProcess(self)
        proc.setWorkingDirectory(str(kdir))
        proc.setProcessChannelMode(QProcess.ProcessChannelMode.ForwardedErrorChannel)
        proc.readyReadStandardOutput.connect(self._on_ready_read)
        proc.finished.connect(self._on_disconnected)
        proc.errorOccurred.connect(self._on_proc_error)
        cmd = kepler_command(kdir)
        self._process = proc
        self._running = True
        self.stateChanged.emit()
        proc.start(cmd[0], cmd[1:])
        self._send_json(self._hello_payload())
        self._send_json({"type": "research_mode", "interactive": self._store.keplerInteractiveResearch})
        if self._store.keplerWakeWord:
            self._send_json({"type": "wakeword", "enabled": True})
        self._send_json({"type": "details"})

    def _on_connected(self):
        self._flush_pending_writes()

    def _on_socket_error(self, _err):
        if self._socket and not self._socket.isOpen():
            self._error = self._socket.errorString() or "Falha ao conectar ao Kepler."
            self._on_disconnected()

    def _on_proc_error(self, err):
        if err == QProcess.ProcessError.FailedToStart:
            self._error = "Não foi possível iniciar o Kepler."
            self._on_disconnected()

    def _on_disconnected(self):
        self._running = False
        self._busy = False
        self._listening = False
        self._status_speaking = False
        self._speaking_reply = False
        self._status_activity = ""
        self._status_label = ""
        self._levels = []
        self._pending_writes.clear()
        if self._socket is not None:
            self._socket.deleteLater()
            self._socket = None
        if self._process is not None:
            self._process.deleteLater()
            self._process = None
        self.stateChanged.emit()
        self.statusChanged.emit()

    def _send_json(self, payload: dict):
        raw = (json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8")
        if self._socket is not None:
            if self._socket.state() == QLocalSocket.LocalSocketState.ConnectedState:
                self._socket.write(raw)
                self._socket.flush()
            else:
                self._pending_writes.append(raw)
        elif self._process is not None:
            if self._process.state() != QProcess.ProcessState.NotRunning:
                self._process.write(raw)
            else:
                self._pending_writes.append(raw)

    def _flush_pending_writes(self):
        if not self._pending_writes:
            return
        pending = list(self._pending_writes)
        self._pending_writes.clear()
        for raw in pending:
            if self._socket is not None and self._socket.state() == QLocalSocket.LocalSocketState.ConnectedState:
                self._socket.write(raw)
            elif self._process is not None and self._process.state() == QProcess.ProcessState.Running:
                self._process.write(raw)
        if self._socket is not None:
            self._socket.flush()

    def _on_ready_read(self):
        self._flush_pending_writes()
        data = b""
        if self._socket is not None:
            data = bytes(self._socket.readAll())
        elif self._process is not None:
            data = bytes(self._process.readAllStandardOutput())
        if not data:
            return
        if len(self._buffer) + len(data) > self.MAX_LINE_BYTES:
            self._buffer = b""
            return
        *lines, self._buffer = (self._buffer + data).split(b"\n")
        for line in lines:
            if not line.strip():
                continue
            try:
                msg = json.loads(line.decode("utf-8", errors="replace"))
            except ValueError:
                continue
            if isinstance(msg, dict):
                self._handle_event(msg)

    def _append_msg(self, item: dict) -> int:
        self._flush_messages()
        idx = self._msg_model.append_item(item)
        self.messagesChanged.emit()
        self.scrollToEnd.emit()
        return idx

    def _flush_messages(self):
        if not self._pending_delta:
            return
        chunk = "".join(self._pending_delta)
        self._pending_delta.clear()
        if self._reply_idx < 0 or self._reply_idx >= len(self._msg_model._rows):
            self._reply_idx = self._msg_model.append_item({"kind": "assistant", "text": chunk, "detail": "", "ok": True, "items": []})
            self.messagesChanged.emit()
            self.scrollToEnd.emit()
        else:
            current = self._msg_model._rows[self._reply_idx].get("text", "")
            self._msg_model.update_text(self._reply_idx, current + chunk)
            self.messagesChanged.emit()

    def _handle_event(self, msg: dict):
        kind = msg.get("type", "")
        if kind == "error":
            self._error = str(msg.get("message") or "Erro no Kepler.")
            self.stateChanged.emit()
        elif kind == "state":
            self._model = str(msg.get("brain") or msg.get("model") or "")
            self._mode = str(msg.get("mode") or "texto")
            new_brain = str(msg.get("brain_name") or "local")
            brain_changed = new_brain != self._brain
            self._brain = new_brain
            self._voice_name = str(msg.get("voice") or self._voice_name)
            if msg.get("voice_speed") is not None:
                try:
                    self._voice_speed = float(msg.get("voice_speed"))
                except (TypeError, ValueError):
                    pass
            self.stateChanged.emit()
            if brain_changed:
                self.detailsChanged.emit()
        elif kind == "details":
            self._models = list(msg.get("models") or [])
            self._brains = list(msg.get("brains") or [])
            self._brain = str(msg.get("brain") or "local")
            self._voices = list(msg.get("voices") or [])
            self._voice_name = str(msg.get("voice") or self._voice_name)
            if msg.get("voice_speed") is not None:
                try:
                    self._voice_speed = float(msg.get("voice_speed"))
                except (TypeError, ValueError):
                    pass
            self._whisper_models = list(msg.get("whisper_models") or [])
            self._whisper_model = str(msg.get("whisper") or self._whisper_model)
            self.detailsChanged.emit()
            self.stateChanged.emit()
        elif kind == "busy":
            was_busy = self._busy
            self._busy = bool(msg.get("value"))
            if self._busy and not was_busy:
                self._cancelled_by_user = False
            if not self._busy:
                self._flush_messages()
                self._reply_idx = -1
                self._finalize_progress()
            self.stateChanged.emit()
        elif kind == "status":
            act = str(msg.get("activity") or "")
            # Evita que um status "working" atrasado de uma ferramenta reative o spinner após cancelamento
            if act == "working" and self._cancelled_by_user and not self._busy:
                return
            self._status_activity = act
            self._listening = act in ("listening", "listen")
            self._speaking_reply = act == "speaking"
            self._status_speaking = bool(msg.get("speaking")) or self._speaking_reply
            label = str(msg.get("label") or "")
            if not label:
                if self._listening:
                    label = "Ouvindo…" if self._status_speaking else "Pode falar…"
                elif self._speaking_reply:
                    label = "Falando…"
                elif self._active_wake and not self._busy:
                    label = "Escuta ativa · 'Kepler'"
            self._status_label = label
            lv = msg.get("levels")
            self._levels = list(lv) if (isinstance(lv, list) and act) else []
            if act == "working" and label:
                self._set_active_step(label)
            self.statusChanged.emit()
        elif kind == "user":
            self._reply_idx = -1
            self._reset_progress()
            self._append_msg({"kind": "user", "text": str(msg.get("text") or ""), "detail": "", "ok": True, "items": []})
        elif kind == "reply":
            self._finish_active_step(ok=True)
            self._set_active_step("Escrevendo resposta…")
            self._reply_idx = self._append_msg({"kind": "assistant", "text": "", "detail": str(msg.get("note") or ""), "ok": True, "items": []})
        elif kind == "text":
            delta = str(msg.get("delta") or "")
            if delta:
                self._pending_delta.append(delta)
                if not self._flush_timer.isActive():
                    self._flush_timer.start()
        elif kind == "tool":
            self._reply_idx = -1
            title = str(msg.get("title") or msg.get("name") or "")
            detail = str(msg.get("detail") or "")
            if msg.get("error"):
                detail = (detail + " — " if detail else "") + str(msg["error"])
            ok_tool = bool(msg.get("ok", True))
            self._progress_has_action = True
            self._finish_active_step(ok=ok_tool, label=title or "Ação do navegador", detail=detail)
            img = str(msg.get("image") or "")
            items = [{"image": img}] if img else []
            self._append_msg({"kind": "tool", "text": title, "detail": detail, "ok": ok_tool, "items": items})
        elif kind == "wake_state":
            active = bool(msg.get("active"))
            word = str(msg.get("word") or "Kepler")
            self._remove_wake_notices()
            if active:
                self._status_label = f"Escuta ativa · '{word}'" if not self._busy and not self._listening and not self._speaking_reply else self._status_label
            elif self._status_label.startswith("Escuta ativa"):
                self._status_label = ""
            self.statusChanged.emit()
        elif kind == "wake_detected":
            self.wakeDetected.emit()
        elif kind == "search_results":
            results = msg.get("results") or []
            if results:
                self._append_msg({
                    "kind": "search",
                    "text": str(msg.get("query") or ""),
                    "detail": str(msg.get("engine") or ""),
                    "ok": True,
                    "items": results,
                })
        elif kind == "notice":
            if not msg.get("quiet"):
                self._reply_idx = -1
                self._append_msg({"kind": "notice", "text": str(msg.get("text") or ""), "detail": str(msg.get("style") or ""), "ok": True, "items": []})
        elif kind == "api_fallback":
            prov = str(msg.get("provider") or "")
            failed_m = str(msg.get("failed_model") or "")
            label = str(msg.get("label") or prov)
            local_m = str(msg.get("local_model") or "")
            raw_opts = msg.get("options") if isinstance(msg.get("options"), list) else []
            items = []
            if raw_opts:
                for opt in raw_opts:
                    if not isinstance(opt, dict) or not opt.get("provider"):
                        continue
                    items.append({
                        "provider": str(opt.get("provider") or ""),
                        "model": str(opt.get("model") or ""),
                        "label": str(opt.get("label") or opt.get("model") or ""),
                        "badge": str(opt.get("badge") or ""),
                        "reason": str(opt.get("reason") or ""),
                        "is_default": bool(opt.get("is_default")),
                        "recommended": bool(opt.get("recommended")),
                    })
            else:
                if local_m:
                    items.append({
                        "provider": "local",
                        "model": local_m,
                        "label": f"Ollama local · {local_m}",
                        "badge": "Fallback padrão",
                        "reason": "LLM local sem limite de cota · Padrão automático",
                        "is_default": True,
                        "recommended": not (msg.get("alternatives") or []),
                    })
                for idx_alt, alt in enumerate(msg.get("alternatives") or []):
                    if not alt:
                        continue
                    items.append({
                        "provider": prov,
                        "model": str(alt),
                        "label": f"{label} · {alt}" if label else str(alt),
                        "badge": "Melhor alternativa" if idx_alt == 0 else "Alternativa",
                        "reason": "Clique para interromper e reiniciar neste modelo",
                        "is_default": False,
                        "recommended": idx_alt == 0,
                    })
            if items:
                head = f"Cota ou limite atingido em {label}" + (f" ({failed_m})" if failed_m else "")
                card = {
                    "kind": "notice",
                    "text": f"{head}. Escolha para interromper o processamento atual e reiniciar:",
                    "detail": "warn",
                    "ok": False,
                    "items": items,
                }
                rows = self._msg_model._rows
                if rows and rows[-1].get("kind") == "notice" and not rows[-1].get("items") and "modelo local" in (rows[-1].get("text") or ""):
                    self._flush_messages()
                    self._msg_model.update_item(len(rows) - 1, card)
                    self.messagesChanged.emit()
                    self.scrollToEnd.emit()
                else:
                    self._append_msg(card)
        elif kind == "block":
            self._reply_idx = -1
            self._append_msg({"kind": "assistant", "text": str(msg.get("text") or ""), "detail": "", "ok": True, "items": []})
        elif kind == "ask":
            self._pending_ask = {
                "id": int(msg.get("id") or 0),
                "label": str(msg.get("label") or "Autorização"),
                "detail": str(msg.get("detail") or ""),
            }
            self.askChanged.emit()
        elif kind == "ask_end":
            if self._pending_ask:
                self._pending_ask = {}
                self.askChanged.emit()
        elif kind == "preview":
            url = str(msg.get("url") or "")
            if url:
                title = str(msg.get("title") or "")
                desc = str(msg.get("description") or "")
                fav = str(msg.get("favicon") or "")
                if len(self._preview_cache) >= 64:
                    self._preview_cache.pop(next(iter(self._preview_cache)))
                self._preview_cache[url] = (title, desc, fav)
                self.linkPreview.emit(url, title, desc, fav)
        elif kind == "clear":
            self._pending_delta.clear()
            self._msg_model.clear()
            self._reply_idx = -1
            self._reset_progress()
            self.messagesChanged.emit()
        elif kind == "browser_action":
            self.browserActionRequested.emit(msg)
        elif kind == "browser_request":
            req_id = int(msg.get("id") or 0)
            req_kind = str(msg.get("kind") or "")
            self.browserRequestReceived.emit(req_id, req_kind, msg)
        elif kind == "exit":
            self._on_disconnected()

    @Slot(str, "QVariantMap")
    def sendMessage(self, text: str, page_context=None):
        clean = (text or "").strip()
        if not clean or not self._store.keplerEnabled:
            return
        if clean.startswith("/"):
            self._append_msg({
                "kind": "notice",
                "text": "Comandos com '/' não ficam disponíveis no Konstela. Use o seletor de modelos e os controles do painel.",
                "detail": "info",
                "ok": True,
                "items": [],
            })
            return
        self.ensureStarted()
        payload = {"type": "message", "text": clean, "quiet": False}
        if isinstance(page_context, dict) and page_context:
            payload["page_context"] = page_context
        else:
            payload["page_context"] = {"clear": True}
        self._send_json(payload)

    @Slot("QVariantMap")
    def toggleListen(self, page_context=None):
        if not self._store.keplerEnabled:
            return
        self.ensureStarted()
        if self._listening or self._speaking_reply:
            self._send_json({"type": "skip"})
            if not self._busy:
                self._listening = False
                self._speaking_reply = False
                self._status_speaking = False
                self._status_activity = ""
                self._status_label = ""
                self._levels = []
                self.statusChanged.emit()
        else:
            if self._busy:
                self._send_json({"type": "cancel"})
            self._status_activity = "working"
            self._status_label = "Abrindo microfone…"
            self._listening = False
            self._status_speaking = False
            self.statusChanged.emit()
            payload = {"type": "listen"}
            if isinstance(page_context, dict) and page_context:
                payload["page_context"] = page_context
            self._send_json(payload)

    @Slot()
    def stopSpeaking(self):
        if self._running:
            self._send_json({"type": "skip"})

    @Slot(str, float, str)
    def setVoiceSettings(self, voice="", speed=-1.0, whisper=""):
        if not self._store.keplerEnabled:
            return
        self.ensureStarted()
        payload = {"type": "voice_settings"}
        if voice:
            payload["voice"] = str(voice)
        if speed is not None and float(speed) > 0:
            payload["speed"] = float(speed)
        if whisper:
            payload["whisper"] = str(whisper)
        self._send_json(payload)

    @Slot(str)
    def setMode(self, mode: str):
        cmd_map = {"texto": "/text", "hibrido": "/hybrid", "voz": "/voice"}
        cmd = cmd_map.get(mode)
        if not cmd or not self._store.keplerEnabled:
            return
        self.ensureStarted()
        self._mode = mode
        self.stateChanged.emit()
        if self._store.keplerEngine == "antigravity":
            self._send_json({"type": "set_mode", "mode": mode})
        else:
            self._send_json({"type": "message", "text": cmd, "quiet": True})

    @Slot()
    def requestDetails(self):
        if not self._store.keplerEnabled:
            return
        self.ensureStarted()
        self._send_json({"type": "details"})

    @Slot(str)
    def setModel(self, model_name: str):
        clean = (model_name or "").strip()
        if not clean or not self._store.keplerEnabled:
            return
        self.ensureStarted()
        self._brain = "local"
        self._model = clean
        self.stateChanged.emit()
        self._send_json({"type": "switch_brain", "provider": "local", "model": clean})

    @Slot(str, str)
    def setBrainModel(self, provider: str, model_name: str = ""):
        prov = (provider or "").strip().lower()
        if not prov or not self._store.keplerEnabled:
            return
        self.ensureStarted()
        mod = (model_name or "").strip()
        self._brain = prov
        if mod:
            self._model = mod
        self.stateChanged.emit()
        self._send_json({"type": "switch_brain", "provider": prov, "model": mod})

    @Slot(str, str)
    def switchFallbackModel(self, provider: str, model_name: str = ""):
        prov = (provider or "").strip()
        if not prov or not self._store.keplerEnabled:
            return
        self.ensureStarted()
        mod = (model_name or "").strip()
        self._pending_delta.clear()
        self._reply_idx = -1
        target_name = mod or ("Ollama local" if prov == "local" else prov)
        self._status_activity = "working"
        self._status_label = f"Trocando para {target_name} e reiniciando…"
        self.statusChanged.emit()
        self._send_json({
            "type": "fallback_switch",
            "provider": prov,
            "model": mod,
            "retry": True,
        })

    def _stop_active_interaction(self, notice_text: str = ""):
        self._cancelled_by_user = True
        self._busy = False
        self._listening = False
        self._status_speaking = False
        self._speaking_reply = False
        self._status_activity = ""
        self._status_label = ""
        self._levels = []
        self._finalize_progress()
        if notice_text:
            self._append_msg({
                "kind": "notice",
                "text": notice_text,
                "detail": "info",
                "ok": True,
                "items": [],
            })
        if self._running:
            self._send_json({"type": "cancel"})
        self.stateChanged.emit()
        self.statusChanged.emit()

    @Slot()
    def cancel(self):
        self._stop_active_interaction("")

    @Slot(str)
    def autoPauseByUser(self, reason: str = ""):
        """Interrompe silenciosamente o Kepler quando o usuário interage manualmente no modo skydive."""
        if not (self._busy or self._status_activity == "working"):
            return
        if self._cancelled_by_user:
            return
        self._stop_active_interaction("")

    @Slot(int, bool)
    def answerConfirm(self, ask_id: int, allow: bool):
        if self._pending_ask.get("id") == ask_id:
            self._pending_ask = {}
            self.askChanged.emit()
        if self._running:
            self._send_json({"type": "answer", "id": ask_id, "allow": bool(allow)})

    @Slot(int, "QVariantMap")
    def replyBrowserRequest(self, req_id: int, data: dict):
        if self._running:
            self._send_json({"type": "browser_response", "id": req_id, "data": data or {}})

    @Slot(str)
    def requestLinkPreview(self, url: str):
        clean = (url or "").strip()
        if not clean.startswith("https://") or any(c in clean for c in ("\r", "\n", "\x00")):
            return
        parsed = urllib.parse.urlparse(clean)
        host = (parsed.hostname or "").lower()
        if not host or parsed.username or parsed.password or host in ("localhost", "localhost.localdomain") or host.endswith(".local"):
            return
        if any(lbl.startswith("xn--") for lbl in host.split(".")):
            return
        cached = self._preview_cache.get(clean)
        if cached is not None:
            self.linkPreview.emit(clean, cached[0], cached[1], cached[2])
            return
        if self._running:
            self._send_json({"type": "preview", "url": clean})

    @Slot()
    def clearConversation(self):
        self._pending_delta.clear()
        self._msg_model.clear()
        self._reply_idx = -1
        self.messagesChanged.emit()
        if self._running:
            self._send_json({"type": "message", "text": "/clear", "quiet": True})

    @Slot()
    def unloadModel(self):
        if self._running:
            self._send_json({"type": "unload"})

    @Slot()
    @Slot(bool)
    def setKeepScreenAwake(self, active: bool):
        """Impede (ou libera) o desligamento da tela enquanto o Kepler executa o modo Skydive."""
        from PySide6.QtDBus import QDBus, QDBusConnection, QDBusMessage

        bus = QDBusConnection.sessionBus()
        if not bus.isConnected():
            return
        if not active:
            cookies, self._inhibit_cookies = self._inhibit_cookies, []
            for service, path, iface, method, cookie in cookies:
                try:
                    msg = QDBusMessage.createMethodCall(service, path, iface, method)
                    msg.setArguments([cookie])
                    bus.call(msg, QDBus.CallMode.NoBlock)
                except Exception:
                    pass
            return
        if self._inhibit_cookies:
            return
        targets = (
            ("org.freedesktop.ScreenSaver", "/org/freedesktop/ScreenSaver", "org.freedesktop.ScreenSaver", "Inhibit", "UnInhibit"),
            ("org.freedesktop.ScreenSaver", "/ScreenSaver", "org.freedesktop.ScreenSaver", "Inhibit", "UnInhibit"),
            ("org.freedesktop.PowerManagement.Inhibit", "/org/freedesktop/PowerManagement/Inhibit",
             "org.freedesktop.PowerManagement.Inhibit", "Inhibit", "UnInhibit"),
        )
        for service, path, iface, inhibit_m, uninhibit_m in targets:
            try:
                msg = QDBusMessage.createMethodCall(service, path, iface, inhibit_m)
                msg.setArguments(["Konstela", "Kepler em modo Skydive"])
                reply = bus.call(msg, QDBus.CallMode.Block, 800)
                if reply.type() == QDBusMessage.MessageType.ReplyMessage and reply.arguments():
                    cookie = int(reply.arguments()[0])
                    if cookie:
                        self._inhibit_cookies.append((service, path, iface, uninhibit_m, cookie))
            except Exception:
                pass

    def stop(self):
        self.setKeepScreenAwake(False)
        sock = self._socket
        self._socket = None
        if sock is not None:
            try:
                sock.disconnected.disconnect(self._on_disconnected)
            except (RuntimeError, TypeError):
                pass
            try:
                sock.readyRead.disconnect(self._on_ready_read)
            except (RuntimeError, TypeError):
                pass
            try:
                sock.errorOccurred.disconnect(self._on_socket_error)
            except (RuntimeError, TypeError):
                pass
            sock.disconnectFromServer()
            sock.close()
        proc = self._process
        self._process = None
        if proc is not None:
            try:
                proc.finished.disconnect(self._on_disconnected)
            except (RuntimeError, TypeError):
                pass
            if proc.state() != QProcess.ProcessState.NotRunning:
                proc.closeWriteChannel()
                if not proc.waitForFinished(1500):
                    proc.terminate()
        self._on_disconnected()


class Windows(QObject):
    """Cria e guarda as janelas do navegador. Todas compartilham os perfis (Profiles.qml)."""

    restoreChanged = Signal()
    brandIconChanged = Signal()

    def __init__(self, engine, shared: dict, extra: dict, data_dir: Path = None, plasma=None):
        super().__init__()
        self._engine = engine
        self._plasma = plasma
        # ---- sessão: abas abertas (só as normais) para oferecer restaurar na próxima vez.
        # Cada janela lembra a atividade do Plasma em que nasceu: só as da atividade atual são
        # oferecidas; as outras ficam guardadas e reabrem quando você for para a atividade delas.
        self._session_file = (data_dir or Path(".")) / "session.json"
        self._snap = {}                  # janela → {"urls": [...], "current": n, "activity": "…"}
        self._activity_of = {}           # janela → atividade
        try:
            data = json.loads(self._session_file.read_text(encoding="utf-8"))
            saved = [w for w in data.get("windows", []) if isinstance(w, dict) and w.get("urls")]
        except (OSError, ValueError):
            saved = []
        here = self._current_activity()
        self._restore = [w for w in saved if not here or w.get("activity", "") in ("", here)]
        self._other = [w for w in saved if w not in self._restore]       # de outras atividades
        if plasma is not None:
            plasma.activityChanged.connect(self._activity_changed)
        self._save_timer = QTimer(self, singleShot=True, interval=1000)
        self._save_timer.timeout.connect(self._save_session)
        # ---- abas abertas para o KRunner (arquivo só do usuário, na pasta de execução, sem anônimas)
        self._tabs = {}
        self._tabs_file = runtime_folder() / f"tabs-{instance_key(data_dir)}.json"
        self._tabs_written = None
        self._tabs_timer = QTimer(self, singleShot=True, interval=800)
        self._tabs_timer.timeout.connect(self._write_tabs)
        self._shared = shared           # propriedades iniciais comuns
        self._extra = extra             # definidas depois de criar (extensões, privacidade…)
        self._url = QUrl.fromLocalFile(str(BASE_DIR / "qml" / "Main.qml"))
        self._windows = []
        self._defer_start = False
        self._screen_share_dialog_owner = ""
        self._tab_factory_component = QQmlComponent(
            engine, QUrl.fromLocalFile(str(BASE_DIR / "qml" / "TabFactory.qml"))
        )
        self._tab_factory = self._tab_factory_component.create(engine.rootContext())
        if self._tab_factory is None:
            errors = "; ".join(error.toString() for error in self._tab_factory_component.errors())
            raise RuntimeError(f"Não foi possível preparar o gerenciador de abas: {errors}")
        self._tab_factory.setParent(self)
        self._brand_icon_path = themed_icon_file()
        self._brand_icon_url = QUrl.fromLocalFile(str(self._brand_icon_path)).toString()
        self._startup_kde_icon = kde_setting("kdeglobals", "Icons", "Theme")
        self._kde_icon_changed = False

    @Property(QObject, constant=True)
    def tabFactory(self):
        """Componente de criação de abas com contexto que sobrevive à janela de origem."""
        return self._tab_factory

    @Property(str, notify=brandIconChanged)
    def brandIcon(self):
        """URL local do ícone da tela inicial conforme o tema do sistema."""
        return self._brand_icon_url

    @Slot()
    def refreshThemeIcon(self):
        """Reavalia o tema e atualiza a tela inicial e o ícone da janela se houver mudança."""
        kde_icon = kde_setting("kdeglobals", "Icons", "Theme")
        if kde_icon != self._startup_kde_icon:
            self._kde_icon_changed = True
        icon_override = (kde_icon or None) if self._kde_icon_changed else None
        path = themed_icon_file(icon_theme=icon_override)
        if path == self._brand_icon_path:
            return
        self._brand_icon_path = path
        self._brand_icon_url = QUrl.fromLocalFile(str(path)).toString()
        app = QApplication.instance()
        if app is not None:
            app.setWindowIcon(_build_window_icon(path))
        self.brandIconChanged.emit()

    @Slot("QVariantList", bool, float, float, float, float)
    def open(self, urls, incognito, x=-1, y=-1, width=0, height=0):
        props = dict(self._shared, windows=self, startUrls=list(urls), startIncognito=bool(incognito),
                     startDeferred=self._defer_start)
        # engine.load (e não QQmlComponent): com ele o QtWebEngine renderiza a janela corretamente
        before = set(self._engine.rootObjects())
        self._engine.setInitialProperties(props)
        self._engine.load(self._url)
        new = [o for o in self._engine.rootObjects() if o not in before]
        if not new:
            return None
        win = new[0]
        for k, v in self._extra.items():
            win.setProperty(k, v)
        if width > 0 and height > 0:
            win.setProperty("width", int(width))
            win.setProperty("height", int(height))
        if x >= 0 and y >= 0:            # janela nasce onde a aba foi solta
            win.setProperty("x", int(x - 80))
            win.setProperty("y", int(y - 20))
        if not self._windows and self._restore:
            win.setProperty("offerRestore", True)
        self._activity_of[win] = self._current_activity()
        self._windows.append(win)
        win.setProperty("visible", True)
        QMetaObject.invokeMethod(win, "start")
        return win

    @Slot(bool, float, float, float, float, result=QObject)
    def openForTransfer(self, incognito, x=-1, y=-1, width=0, height=0):
        """Cria uma janela vazia sem aba provisória, pronta para receber uma BrowserTab viva."""
        self._defer_start = True
        try:
            return self.open([], incognito, x, y, width, height)
        finally:
            self._defer_start = False

    @Slot(QObject)
    def keepTab(self, tab):
        """Mantém a BrowserTab sob o gerenciador para sobreviver à janela de origem."""
        if tab is not None:
            tab.setParent(self)

    @Slot(str, result=bool)
    def claimScreenShareDialog(self, tab_id):
        """Permite somente um seletor de tela aberto em todo o aplicativo."""
        if not tab_id:
            return False
        if self._screen_share_dialog_owner:
            return False
        self._screen_share_dialog_owner = tab_id
        return True

    @Slot(str)
    def releaseScreenShareDialog(self, tab_id):
        if self._screen_share_dialog_owner == tab_id:
            self._screen_share_dialog_owner = ""

    @Slot(QObject)
    def closed(self, win):
        if win in self._windows:
            # Fechar uma janela entre várias: ela sai da sessão. A última fica (é o que restaurar).
            if len(self._windows) > 1:
                self._snap.pop(win, None)
            self._save_session()
            self._snap.pop(win, None)
            self._activity_of.pop(win, None)
            self._tabs.pop(win, None)
            self._tabs_timer.start()
            self._windows.remove(win)
            win.deleteLater()

    def first(self):
        return self._windows[0] if self._windows else None

    # Fim da sessão do Plasma (sair, desligar): as janelas fecham sem perguntar nada,
    # senão a confirmação de "fechar abas" seguraria o logout
    ending = False

    @Slot()
    def sessionEnding(self):
        Windows.ending = True

    @Slot(result=bool)
    def isEnding(self):
        return Windows.ending

    @Slot(result=QObject)
    def dialogOwner(self):
        """A janela do Konstela que mostra um diálogo do aplicativo inteiro (senha mestra): a que
        tem o foco, ou a dona da janela com foco (configurações); sem foco, a primeira. Assim só
        uma janela abre a caixa, na frente de quem está usando."""
        w = QGuiApplication.focusWindow()
        while w is not None and w not in self._windows:
            w = w.transientParent()
        return w or self.first()

    # ---- sessão
    @Slot(QObject, "QVariantList", int, "QVariantList", "QVariantList")
    def update(self, win, urls, current, titles, groups):
        titles = list(titles) + [""] * len(urls)
        groups = list(groups) + [None] * len(urls)
        rows = [(u, t if isinstance(t, str) else "", g if isinstance(g, dict) else None)
                for u, t, g in zip(urls, titles, groups) if u]
        snap = {"urls": [u for u, _, _ in rows], "titles": [t[:300] for _, t, _ in rows],
                "groups": [g for _, _, g in rows],
                "current": current, "activity": self._activity_of.get(win, "")}
        # A janela manda o estado a cada 3 s; só grava quando algo mudou (num HD, cada gravação
        # é um acesso ao disco; parado, o arquivo não era tocado de verdade 28 mil vezes por dia)
        if self._snap.get(win) == snap:
            return
        self._snap[win] = snap
        self._save_timer.start()

    def _open_restored(self, w, win=None):
        """Abre uma janela guardada sem carregar as abas: só a visível carrega; as outras
        esperam você clicar (restaurar 30 abas não carrega 30 sites de uma vez)."""
        win = win or self.open([], False)
        if win is None:
            return
        titles = w.get("titles") if isinstance(w.get("titles"), list) else []
        groups = w.get("groups") if isinstance(w.get("groups"), list) else []
        QMetaObject.invokeMethod(win, "restoreTabs", Q_ARG("QVariant", w["urls"]),
                                 Q_ARG("QVariant", w.get("current", 0)),
                                 Q_ARG("QVariant", [t if isinstance(t, str) else "" for t in titles]),
                                 Q_ARG("QVariant", [g if isinstance(g, dict) else None for g in groups]))

    def _current_activity(self):
        return self._plasma.activity if self._plasma is not None else ""

    def _activity_changed(self, activity):
        """Voltou para uma atividade que tinha janelas guardadas: reabre-as lá."""
        if not self._current_activity():
            return
        here = [w for w in self._other if w.get("activity") == activity]
        if not here:
            return
        self._other = [w for w in self._other if w not in here]
        for w in here:
            self._open_restored(w)
        self._save_timer.start()

    def _save_session(self):
        store = self._shared["store"]
        c = store.clearOnExit
        windows = [] if (c.get("enabled") and c.get("history")) else \
            [v for v in self._snap.values() if v["urls"]] + self._other
        text = json.dumps({"windows": windows})
        if text == getattr(self, "_session_written", None):
            return
        try:
            write_private(self._session_file, text)
            self._session_written = text
        except OSError:
            pass

    @Property(int, notify=restoreChanged)
    def restoreCount(self):
        return sum(len(w["urls"]) for w in self._restore)

    @Property(int, notify=restoreChanged)
    def restoreWindows(self):
        return len(self._restore)

    @Slot(QObject)
    def restore(self, win):
        """Reabre as abas da última sessão: a 1ª janela na atual, as outras em janelas novas."""
        sessions, self._restore = self._restore, []
        self.restoreChanged.emit()
        for i, w in enumerate(sessions):
            self._open_restored(w, win if i == 0 else None)

    @Slot()
    def dismissRestore(self):
        self._restore = []
        self.restoreChanged.emit()

    # ---- arrastar abas entre janelas
    # A janela de origem registra a própria BrowserTab ao começar o arrasto. A janela de destino
    # recebe esse objeto, não um endereço que teria de carregar de novo.
    @Slot(QObject, str, bool, QObject)
    def startTabDrag(self, win, tab_id, incognito, tab):
        self._drag = {"win": win, "tab": tab_id,
                      "incognito": bool(incognito), "item": tab}

    @Slot()
    def endTabDrag(self):
        self._drag = None

    @Slot(QObject, str, int, result=str)
    def dropTab(self, target, tab_id, index):
        d = getattr(self, "_drag", None)
        if not d or d["tab"] != tab_id or d["win"] not in self._windows or target not in self._windows:
            return ""
        if target is d["win"]:
            QMetaObject.invokeMethod(target, "moveTabTo", Q_ARG("QVariant", tab_id), Q_ARG("QVariant", int(index)))
            return "self"
        # Aba normal não entra em janela anônima (nem leva o site para o perfil anônimo por engano);
        # aba anônima continua anônima em qualquer janela.
        if not d["incognito"] and target.property("incognitoWindow"):
            return ""
        if not d.get("item"):
            return ""
        moved = QMetaObject.invokeMethod(
            target, "insertTransferredTab", Q_ARG("QVariant", d["item"]),
            Q_ARG("QVariant", int(index)),
        )
        if moved:
            self._drag = None
            return "moved"
        return ""

    # ---- abas abertas (KRunner)
    TAB_ID = re.compile(r"^[0-9a-f]{32}$")

    @Slot(QObject, "QVariantList")
    def updateTabs(self, win, tabs):
        clean = []
        for t in tabs[:200]:
            if not isinstance(t, dict) or not self.TAB_ID.match(str(t.get("id", ""))):
                continue
            url = str(t.get("url", ""))
            if QUrl(url).scheme().lower() not in ("http", "https") or len(url) > 4096:
                continue
            clean.append({"id": t["id"], "title": T_plain(t.get("title", ""))[:200], "url": url})
        if self._tabs.get(win) != clean:
            self._tabs[win] = clean
            self._tabs_timer.start()

    def _write_tabs(self):
        store = self._shared["store"]
        tabs = [t for w in self._windows for t in self._tabs.get(w, [])]
        if not store.plasmaPref("krunnerTabs") or not tabs:
            self.remove_tabs_file()
            return
        if tabs == self._tabs_written:
            return
        try:
            write_private(self._tabs_file, json.dumps(tabs, ensure_ascii=False))
            self._tabs_written = tabs
        except OSError:
            pass

    def remove_tabs_file(self):
        self._tabs_written = None
        try:
            self._tabs_file.unlink()
        except OSError:
            pass

    def activate_tab(self, tab_id):
        if not self.TAB_ID.match(tab_id or ""):
            return False
        for win in self._windows:
            if QMetaObject.invokeMethod(win, "activateTab", Q_RETURN_ARG("QVariant"), Q_ARG("QVariant", tab_id)):
                return True
        return False

    # ---- gerenciador de tarefas: abas de todas as janelas
    @Slot(result="QVariantList")
    def allTabs(self):
        out = []
        for n, win in enumerate(self._windows):
            tabs = QMetaObject.invokeMethod(win, "tabsInfo", Q_RETURN_ARG("QVariant"))
            if hasattr(tabs, "toVariant"):           # função QML devolve QJSValue
                tabs = tabs.toVariant()
            for t in tabs or []:
                if isinstance(t, dict):
                    t["window"] = n + 1
                    out.append(t)
        return out

    @Slot(str, str, result=bool)
    def tabCommand(self, tab_id, action):
        if not self.TAB_ID.match(tab_id or "") or action not in ("show", "discard", "close", "toggleLock"):
            return False
        for win in self._windows:
            if QMetaObject.invokeMethod(win, "tabCommand", Q_RETURN_ARG("QVariant"),
                                        Q_ARG("QVariant", tab_id), Q_ARG("QVariant", action)):
                return True
        return False

    # ---- instância única: links vindos de outros programas abrem aqui
    def open_external(self, urls, private=False, new_window=False):
        """Pedido de outro programa (terminal, KRunner, link). Arquivos locais não abrem direto:
        a janela pergunta antes, mostrando o caminho (um programa qualquer poderia pedir)."""
        files = [u for u in urls if QUrl(u).scheme().lower() == "file"]
        urls = [u for u in urls if u not in files]
        win = next((w for w in reversed(self._windows) if w.property("active")), None) or \
              (self._windows[-1] if self._windows else None)
        if win is None or new_window or (not urls and not files):
            win = self.open(urls, private) or win
            if win is not None and files:
                QMetaObject.invokeMethod(win, "askOpenFiles", Q_ARG("QVariant", files), Q_ARG("QVariant", private))
            return
        if files:
            QMetaObject.invokeMethod(win, "askOpenFiles", Q_ARG("QVariant", files), Q_ARG("QVariant", private))
        for u in urls:
            QMetaObject.invokeMethod(win, "openExternal", Q_ARG("QVariant", u), Q_ARG("QVariant", private))
        QMetaObject.invokeMethod(win, "raiseWindow")


class SingleInstance(QObject):
    """Garante um só processo por perfil: uma segunda chamada (ex.: clicar num link em
    outro programa) entrega os endereços ao navegador aberto e sai."""

    received = Signal("QVariantMap")

    def __init__(self, data_dir: Path):
        super().__init__()
        self.name = str(runtime_folder() / f"konstela-{instance_key(data_dir)}.sock")
        self._server = None

    def send(self, request):
        """True se havia outra instância (e ela recebeu o pedido). Socket Unix puro: não precisa do Qt."""
        import socket as pysocket
        try:
            with pysocket.socket(pysocket.AF_UNIX, pysocket.SOCK_STREAM) as s:
                s.settimeout(2)
                s.connect(self.name)
                s.sendall(json.dumps(request).encode() + b"\n")
            return True
        except OSError:
            return False

    def alive(self):
        """Há um Konstela respondendo neste socket?"""
        import socket as pysocket
        try:
            with pysocket.socket(pysocket.AF_UNIX, pysocket.SOCK_STREAM) as s:
                s.settimeout(0.5)
                s.connect(self.name)
            return True
        except OSError:
            return False

    def close(self):
        if self._server is not None:
            self._server.close()
            self._server = None

    def listen(self):
        # Só remove o socket se ninguém responder nele (resto de um processo que caiu); apagar
        # um socket vivo deixaria dois processos usando o mesmo perfil.
        if self.alive():
            return False
        QLocalServer.removeServer(self.name)
        self._server = QLocalServer(self)
        self._server.setSocketOptions(QLocalServer.UserAccessOption)
        self._server.newConnection.connect(self._accept)
        return self._server.listen(self.name)

    def _accept(self):
        while self._server.hasPendingConnections():
            sock = self._server.nextPendingConnection()
            sock.readyRead.connect(lambda s=sock: self._read(s))

    MAX_REQUEST = 256 * 1024

    def _read(self, sock):
        sock._buf = getattr(sock, "_buf", b"") + bytes(sock.readAll())
        if len(sock._buf) > self.MAX_REQUEST:              # pedido grande demais: corta a conexão
            sock._buf = b""
            sock.abort()
            return
        if not sock._buf.endswith(b"\n"):
            return
        data, sock._buf = sock._buf, b""
        sock.disconnectFromServer()
        try:
            req = json.loads(data.decode("utf-8", "replace").strip())
        except ValueError:
            return
        if not isinstance(req, dict):
            return
        if isinstance(req.get("urls"), list) and "targets" not in req:     # formato antigo
            req = {"targets": [{"kind": "url", "text": u} for u in req["urls"] if isinstance(u, str)]}
        targets = req.get("targets")
        clean = []
        for t in (targets if isinstance(targets, list) else [])[:50]:
            if isinstance(t, dict) and t.get("kind") in ("url", "search", "keyword", "tab") \
                    and all(isinstance(t.get(k, ""), str) and len(t.get(k, "")) <= 8192 for k in ("text", "engine", "keyword")):
                clean.append({k: t[k] for k in ("kind", "text", "engine", "keyword") if k in t})
        self.received.emit({"targets": clean, "private": req.get("private") is True,
                            "newWindow": req.get("newWindow") is True})


# ------------------------------------------------------ navegador padrão
class DefaultBrowser(QObject):
    """Torna o Konstela o navegador padrão (xdg-settings + configuração do KDE)."""

    changed = Signal()
    DESKTOP = f"{APP_ID}.desktop"

    def __init__(self):
        super().__init__()
        self._is = self._check()

    @staticmethod
    def _default_in(path, mime):
        """Primeiro app de "mime" em [Default Applications] de um mimeapps.list, ou None."""
        try:
            lines = Path(path).read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            return None
        section = ""
        for line in lines:
            line = line.strip()
            if line.startswith("["):
                section = line
            elif section == "[Default Applications]" and line.partition("=")[0].strip() == mime:
                apps = [a.strip() for a in line.partition("=")[2].split(";") if a.strip()]
                return apps[0] if apps else None
        return None

    def _check(self):
        # Lê o mimeapps.list em vez de perguntar ao xdg-settings: dentro do isolamento o atalho
        # ~/.local/share/applications/konstela.desktop não aparece, e o xdg-settings responderia
        # com o navegador padrão do sistema mesmo quando o Konstela já é o escolhido.
        cfg = Path(QStandardPaths.writableLocation(QStandardPaths.GenericConfigLocation))
        desktops = [d.lower() for d in os.environ.get("XDG_CURRENT_DESKTOP", "").split(":") if d]
        for f in [cfg / f"{d}-mimeapps.list" for d in desktops] + [cfg / "mimeapps.list"]:
            app = self._default_in(f, "x-scheme-handler/http")
            if app is not None:
                return app == self.DESKTOP
        return False

    @Property(bool, notify=changed)
    def isDefault(self):
        return self._is

    @Slot()
    def refresh(self):
        """Confere de novo (o padrão pode ter mudado nas Configurações do Sistema)."""
        now = self._check()
        if now != self._is:
            self._is = now
            self.changed.emit()

    @Slot(result=str)
    def makeDefault(self):
        if os.environ.get("KONSTELA_SANDBOXED"):
            # Isolado, o navegador não altera configurações do sistema (de propósito)
            return "o Konstela roda isolado e não altera configurações do sistema. No terminal, rode: konstela --tornar-padrao"
        apps = Path(QStandardPaths.writableLocation(QStandardPaths.ApplicationsLocation))
        desktop = apps / self.DESKTOP
        # Instalado pelo pacote (/usr/share/applications) ou pelo install.sh: o atalho já existe
        if not desktop.exists() and not QStandardPaths.locate(QStandardPaths.ApplicationsLocation, self.DESKTOP):
            apps.mkdir(parents=True, exist_ok=True)
            text = (BASE_DIR / "konstela.desktop").read_text(encoding="utf-8").replace("@DIR@", str(BASE_DIR))
            desktop.write_text(text, encoding="utf-8")
        cmds = [["xdg-settings", "set", "default-web-browser", self.DESKTOP],
                ["xdg-mime", "default", self.DESKTOP, "x-scheme-handler/http", "x-scheme-handler/https", "text/html",
                 "application/xhtml+xml"],
                ["kwriteconfig6", "--file", "kdeglobals", "--group", "General", "--key", "BrowserApplication",
                 self.DESKTOP]]
        errors = []
        for c in cmds:
            try:
                r = subprocess.run(c, capture_output=True, text=True, timeout=10)
                if r.returncode != 0:
                    errors.append(f"{c[0]}: {r.stderr.strip() or r.returncode}")
            except (OSError, subprocess.SubprocessError) as exc:
                errors.append(f"{c[0]}: {exc}")
        self._is = self._check()
        self.changed.emit()
        return "; ".join(errors)


# ----------------------------------------------------------------- QML sem rede
class LocalOnlyNAM(QNetworkAccessManager):
    """A interface (QML) não precisa de rede. Sem isto, uma <img> num texto ou a capa de mídia
    informada pela página sairiam pela rede FORA do perfil do motor web: sem bloqueador, sem
    proxy e com cookies compartilhados entre abas normais e anônimas."""
    ALLOWED = {"file", "qrc", "data"}

    def createRequest(self, op, request, data=None):
        if request.url().scheme().lower() not in self.ALLOWED:
            request = QNetworkRequest(QUrl("qrc:/konstela/bloqueado"))
        return super().createRequest(op, request, data)


class LocalOnlyNAMFactory(QQmlNetworkAccessManagerFactory):
    def create(self, parent):
        nam = LocalOnlyNAM(parent)
        return nam


# ----------------------------------------------------------------- linha de comando
CLI_EXAMPLES = """exemplos:
  konstela kde.org                    abre o site (numa aba nova do Konstela já aberto)
  konstela -d receita de pão          pesquisa no DuckDuckGo
  konstela -g clima amanhã            pesquisa no Google
  konstela -b yt lofi                 usa um atalho de buscador (yt, w, gh, aw, aur…)
  konstela "w Plasma"                 o mesmo atalho, direto como endereço
  konstela -p banco.com.br            abre numa aba anônima
  konstela -n kde.org planet.kde.org  abre numa janela nova
  konstela --tornar-padrao            torna o Konstela o navegador padrão do sistema"""


def parse_cli(argv):
    """Argumentos → pedido {targets, private, newWindow}. Opções desconhecidas (do Qt) são ignoradas."""
    import argparse

    class Formatter(argparse.RawDescriptionHelpFormatter):
        def add_usage(self, usage, actions, groups, prefix=None):
            super().add_usage(usage, actions, groups, prefix="uso: ")

    ap = argparse.ArgumentParser(prog="konstela", description="Konstela: navegador web para o KDE Plasma.",
                                 formatter_class=Formatter, epilog=CLI_EXAMPLES, add_help=False)
    ap._positionals.title = "argumentos"
    ap._optionals.title = "opções"
    ap.add_argument("-h", "--help", action="help", help="mostra esta ajuda e sai")
    ap.add_argument("alvos", nargs="*", metavar="ENDEREÇO", help="endereços ou termos (com atalho de buscador)")
    ap.add_argument("-d", "--ddg", nargs="+", metavar="TERMO", help="pesquisar no DuckDuckGo")
    ap.add_argument("-g", "--google", nargs="+", metavar="TERMO", help="pesquisar no Google")
    ap.add_argument("-b", "--busca", nargs="+", metavar=("ATALHO", "TERMO"), help="pesquisar com o buscador deste atalho")
    ap.add_argument("-p", "--anonimo", action="store_true", help="abrir em aba anônima")
    ap.add_argument("-n", "--nova-janela", dest="nova", action="store_true", help="abrir numa janela nova")
    ap.add_argument("--aba", metavar="ID", help=argparse.SUPPRESS)           # KRunner: mostrar aba aberta
    args, _unknown = ap.parse_known_args(argv)
    targets = [{"kind": "url", "text": a} for a in args.alvos if a.strip()]
    if args.aba and re.fullmatch(r"[0-9a-f]{32}", args.aba):
        targets.append({"kind": "tab", "text": args.aba})
    if args.ddg:
        targets.append({"kind": "search", "engine": "ddg", "text": " ".join(args.ddg)})
    if args.google:
        targets.append({"kind": "search", "engine": "google", "text": " ".join(args.google)})
    if args.busca:
        kw, rest = args.busca[0], " ".join(args.busca[1:])
        targets.append({"kind": "keyword", "keyword": kw, "text": rest})
    return {"targets": targets, "private": args.anonimo, "newWindow": args.nova}


def resolve_targets(store, request):
    """Pedido da linha de comando → lista de URLs (usa os buscadores configurados)."""
    urls = []
    for t in request.get("targets", []):
        text = str(t.get("text", "")).strip()
        kind = t.get("kind")
        if kind == "tab":                      # mostrar aba aberta: não vira endereço
            continue
        if kind == "search" and text:
            urls.append(store.searchUrl(text, t.get("engine", "")))
        elif kind == "keyword":
            kw = str(t.get("keyword", ""))
            if store.isKeyword(kw) and text:
                urls.append(store.fixUrl(f"{kw} {text}"))
            elif text or kw:                       # atalho desconhecido: busca no buscador padrão
                urls.append(store.searchUrl(f"{kw} {text}".strip(), store.defaultEngine))
        elif text:
            urls.append(store.fixUrl(text))
    # Vindo de fora (terminal, KRunner, outros programas): só endereços web e arquivos locais.
    # javascript:, data:, chrome://, devtools://, qrc:… ficam de fora.
    return [u for u in urls if u and QUrl(u).scheme().lower() in ("http", "https", "file")][:50]


# Opções do Chromium que desligam proteções: nunca valem, venham de onde vierem
DANGEROUS_FLAGS = ("--no-sandbox", "--disable-seccomp-filter-sandbox", "--disable-setuid-sandbox",
                   "--disable-namespace-sandbox", "--single-process", "--in-process-gpu", "--no-zygote",
                   "--remote-debugging", "--disable-web-security", "--allow-running-insecure-content",
                   "--disable-site-isolation-trials", "--disable-features=IsolateOrigins", "--user-data-dir",
                   "--allow-file-access-from-files", "--disable-gpu-sandbox", "--renderer-cmd-prefix",
                   "--utility-cmd-prefix", "--gpu-launcher", "--browser-subprocess-path", "--load-extension",
                   "--unsafely-treat-insecure-origin-as-secure", "--ignore-certificate-errors",
                   "--host-resolver-rules", "--proxy-server", "--proxy-pac-url", "--js-flags")

# Tokens de --disable-features que desligariam o isolamento de sites: tirados de qualquer valor
# vindo do ambiente (o isolamento é forçado logo abaixo, mas um --disable-features o anularia).
DANGEROUS_DISABLE_FEATURES = {"SitePerProcess", "IsolateOrigins", "RendererCodeIntegrity"}


def harden_engine_environment():
    """Antes de iniciar o motor: tira variáveis que desligam a sandbox do Chromium ou abrem
    portas de depuração, filtra opções perigosas e liga o isolamento estrito de sites."""
    for var in ("QTWEBENGINE_DISABLE_SANDBOX", "QTWEBENGINE_REMOTE_DEBUGGING", "QTWEBENGINE_PROCESS_PATH",
                "QTWEBENGINE_RESOURCES_PATH", "QTWEBENGINE_LOCALES_PATH", "QTWEBENGINE_DICTIONARIES_PATH"):
        os.environ.pop(var, None)
    kept = [f for f in os.environ.get("QTWEBENGINE_CHROMIUM_FLAGS", "").split()
            if not any(f == d or f.startswith(d + "=") or f.startswith(d) for d in DANGEROUS_FLAGS)]
    # Saneia --disable-features do ambiente: tira tokens que desligariam o isolamento de sites.
    cleaned = []
    for f in kept:
        if f.startswith("--disable-features="):
            toks = [t for t in f.split("=", 1)[1].split(",") if t and t not in DANGEROUS_DISABLE_FEATURES]
            if not toks:
                continue
            f = "--disable-features=" + ",".join(toks)
        cleaned.append(f)
    kept = cleaned
    # --process-per-site: abas do mesmo site dividem um processo (10 abas do YouTube = 1 processo,
    # não 10). Sites diferentes continuam separados (--site-per-process).
    base_flags = ["--site-per-process", "--process-per-site", "--enable-smooth-scrolling",
                  # Ao trocar para outro app, a janela fica ocluída; sem isto o Chromium "esfria" o
                  # renderizador ocluído e para de compor, e ao voltar a página aparece PRETA até um
                  # repaint (comum no Wayland/Plasma). Manter o renderizador ativo evita a tela preta.
                  "--disable-backgrounding-occluded-windows"]
    # Aceleração por GPU (ligável em Configurações → Desempenho; vale ao reabrir o navegador):
    #   ligada  → --enable-gpu-rasterization (rasteriza o conteúdo na GPU: rolagem e páginas pesadas
    #             fluidas), --enable-zero-copy (texturas sem cópia extra pela CPU) e
    #             --ignore-gpu-blocklist (necessária para a rasterização por GPU de fato engatar no
    #             Linux/Intel, onde fica barrada por precaução);
    #   desligada → --disable-gpu, tudo em software (resgate para hardware/driver com falhas de imagem).
    if gpu_acceleration_enabled():
        base_flags += ["--enable-gpu-rasterization", "--enable-zero-copy", "--ignore-gpu-blocklist"]
    else:
        base_flags.append("--disable-gpu")
    for f in base_flags:
        if f not in kept:
            kept.append(f)
    # Sem o processo de reserva que o Chromium deixa aberto para o próximo site (~13 MB parados);
    # o site seguinte demora alguns milissegundos a mais para começar.
    off = "SpareRendererForSitePerProcess"
    feats = [i for i, f in enumerate(kept) if f.startswith("--disable-features=")]
    if feats:
        if off not in kept[feats[0]].split("=", 1)[1].split(","):
            kept[feats[0]] += "," + off
    else:
        kept.append("--disable-features=" + off)
    def enable_features(names):
        """Acrescenta features a --enable-features, mantendo uma só ocorrência da flag."""
        en = [i for i, f in enumerate(kept) if f.startswith("--enable-features=")]
        if en:
            cur = kept[en[0]].split("=", 1)[1].split(",")
            kept[en[0]] = "--enable-features=" + ",".join([c for c in cur + [n for n in names if n not in cur] if c])
        else:
            kept.append("--enable-features=" + ",".join(names))

    # Controles de mídia do sistema (MPRIS): deixa o Plasma pausar/avançar e ver a faixa ao passar o
    # mouse no ícone da barra de tarefas (e as teclas de mídia funcionarem). O QtWebEngine traz o
    # código do Chromium, mas só registra o serviço org.mpris.MediaPlayer2.* com estas features
    # ligadas; o sandbox já permite possuir esse nome no barramento (ver DBUS_RULES, --own=...mpris).
    enable_features(["HardwareMediaKeyHandling", "MediaSessionService"])

    # VA-API: decodificar vídeo na GPU (opção em Configurações → Desempenho; só faz sentido com a
    # aceleração por GPU ligada). Reduz processador, calor e bateria em vídeo. VaapiVideoDecodeLinuxGL
    # é o que faz a VA-API engatar no backend GL (ANGLE) que o Chromium usa aqui.
    if gpu_acceleration_enabled() and hw_video_decode_enabled():
        enable_features(["VaapiVideoDecoder", "VaapiVideoDecodeLinuxGL"])

    # DRM (Widevine CDM): se houver libwidevinecdm.so disponível (ex.: Chromium/Chrome/Brave/Vivaldi/Yandex
    # montado somente-leitura na sandbox), informa explicitamente ao QtWebEngine para suportar áudio/vídeo DRM.
    if not any(f.startswith("--widevine-path=") for f in kept):
        cdm = find_widevine_cdm()
        if cdm and " " not in cdm:
            kept.append(f"--widevine-path={cdm}")
    os.environ["QTWEBENGINE_CHROMIUM_FLAGS"] = " ".join(kept)


def find_widevine_cdm(search_roots=None):
    """Localiza o binário libwidevinecdm.so mais recente disponível para reprodução DRM (EME)."""
    if search_roots is None:
        cfg = Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config"))
        search_roots = (
            cfg / "chromium" / "WidevineCdm",
            cfg / "google-chrome" / "WidevineCdm",
            cfg / "BraveSoftware" / "Brave-Browser" / "WidevineCdm",
            cfg / "vivaldi" / "WidevineCdm",
            cfg / "yandex-browser" / "WidevineCdm",
            Path("/opt/google/chrome/WidevineCdm"),
            Path("/opt/brave.com/brave/WidevineCdm"),
            Path("/opt/vivaldi/WidevineCdm"),
            Path("/usr/lib/chromium/WidevineCdm"),
            Path("/usr/lib/qt6/plugins/ppapi"),
        )
    sub = Path("_platform_specific") / "linux_x64" / "libwidevinecdm.so"
    for root in search_roots:
        root = Path(root)
        if not root.is_dir():
            continue
        direct = root / "libwidevinecdm.so"
        if direct.is_file():
            return str(direct)
        direct_sub = root / sub
        if direct_sub.is_file():
            return str(direct_sub)
        hint = root / "latest-component-updated-widevine-cdm"
        if hint.is_file():
            try:
                data = json.loads(hint.read_text(encoding="utf-8"))
                p = Path(str(data.get("Path") or ""))
                for cand in (p / sub, p / "libwidevinecdm.so"):
                    if cand.is_file():
                        return str(cand)
            except Exception:                      # noqa: BLE001
                pass
        versions = sorted(
            (d for d in root.iterdir() if d.is_dir() and d.name[0:1].isdigit()),
            key=lambda d: [int(x) if x.isdigit() else 0 for x in d.name.split(".")],
            reverse=True,
        )
        for ver in versions:
            for cand in (ver / sub, ver / "libwidevinecdm.so"):
                if cand.is_file():
                    return str(cand)
    return ""


def data_dir_path():
    """Mesmo caminho do QStandardPaths.AppDataLocation, mas sem precisar do QApplication."""
    base = os.environ.get("XDG_DATA_HOME") or str(Path.home() / ".local" / "share")
    return Path(base) / APP_ID


def gpu_acceleration_enabled():
    """Lê a preferência de aceleração por GPU direto do settings.json. O harden_engine_environment
    roda antes do motor e do QApplication, então não dá para usar o Store aqui. Padrão: ligada."""
    try:
        data = json.loads((data_dir_path() / "settings.json").read_text(encoding="utf-8"))
        res = data.get("resources")
        if isinstance(res, dict) and isinstance(res.get("gpuAcceleration"), bool):
            return res["gpuAcceleration"]
    except Exception:                          # noqa: BLE001  (sem arquivo/ilegível: padrão ligado)
        pass
    return True


def hw_video_decode_enabled():
    """Decodificação de vídeo por hardware (VA-API), lida do settings.json no arranque. Padrão:
    desligada (no QtWebEngine pode dar vídeo preto/verde em alguns drivers; é opção testável)."""
    try:
        data = json.loads((data_dir_path() / "settings.json").read_text(encoding="utf-8"))
        res = data.get("resources")
        if isinstance(res, dict) and isinstance(res.get("hwVideoDecode"), bool):
            return res["hwVideoDecode"]
    except Exception:                          # noqa: BLE001
        pass
    return False


# ----------------------------------------------------------------- main
def kde_setting(filename, group, key):
    """Lê uma chave dos arquivos de configuração do KDE (o do usuário vence o kdedefaults)."""
    base = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    for path in (base / filename, base / "kdedefaults" / filename):
        try:
            lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            continue
        current = ""
        for line in lines:
            line = line.strip()
            if line.startswith("["):
                current = line
            elif current == f"[{group}]":
                name, sep, value = line.partition("=")
                if sep and name.strip() == key:
                    return value.strip()
    return ""


def _first_existing(*paths):
    for p in paths:
        if p.is_file():
            return p
    return paths[-1]


def themed_icon_file(icon_theme=None, plasma_theme=None, icons_dir=None):
    """Arte do ícone conforme o tema do sistema (air / oxygen / breeze).

    Oxygen é tema de ícones (e estilo do Plasma); Air é tema do Plasma (não existe como tema de
    ícones padrão), por isso as duas configurações são consultadas. Qualquer outro tema usa o
    SVG dinâmico, que acompanha a cor de destaque do sistema."""
    icons = Path(icons_dir) if icons_dir is not None else BASE_DIR / "icons"
    fallback = icons / "konstela.svg"
    if icon_theme is None:
        icon_theme = QIcon.themeName()
        if not icon_theme or icon_theme.lower() == "hicolor":
            icon_theme = kde_setting("kdeglobals", "Icons", "Theme")
    if plasma_theme is None:
        plasma_theme = kde_setting("plasmarc", "Theme", "name")
    icon_theme = icon_theme.strip().lower()
    plasma_theme = plasma_theme.strip().lower()

    if icon_theme.startswith("oxygen"):
        return _first_existing(icons / "oxygen" / "konstela.png", icons / "oxygen" / "konstela.svg", fallback)
    if icon_theme.startswith("air"):
        return _first_existing(icons / "air" / "konstela.png", icons / "air" / "konstela.svg", fallback)
    if plasma_theme.startswith("oxygen"):
        return _first_existing(icons / "oxygen" / "konstela.png", icons / "oxygen" / "konstela.svg", fallback)
    if plasma_theme.startswith("air"):
        return _first_existing(icons / "air" / "konstela.png", icons / "air" / "konstela.svg", fallback)
    if icon_theme.startswith("breeze") or plasma_theme.startswith("breeze"):
        return _first_existing(icons / "breeze" / "konstela.svg", fallback)
    return fallback


def _build_window_icon(icon_file):
    """Constrói o QIcon multi-tamanho (nitidez no Wayland/HiDPI)."""
    win_icon = QIcon()
    path = str(icon_file)
    for sz in (16, 22, 24, 32, 48, 64, 96, 128, 256, 512):
        win_icon.addFile(path, QSize(sz, sz))
    if win_icon.isNull():
        win_icon = QIcon.fromTheme(APP_ID)
    return win_icon


def main():
    # PRIMEIRA ação: no modo isolado, drena e FECHA o fd herdado com a chave do cofre e remove a env
    # KONSTELA_SECRET_FD — antes de o motor web iniciar qualquer processo auxiliar que pudesse herdar
    # o fd (com a chave ainda no pipe) ou a env. A chave fica só na memória deste processo.
    secret_bytes = None
    _fd = os.environ.pop("KONSTELA_SECRET_FD", None)
    if _fd is not None:
        try:
            secret_bytes = read_secret_fd(int(_fd))
        except (ValueError, OSError):
            secret_bytes = None
    # Domínios internacionalizados sempre em punycode (xn--…) na interface: impede que um
    # domínio falso em cirílico/grego (ex.: "аррӏе.com") apareça idêntico ao verdadeiro.
    QUrl.setIdnWhitelist([])
    # Antes de carregar o motor web: --help e repasse a um Konstela já aberto ficam instantâneos
    request = parse_cli(sys.argv[1:])
    single = SingleInstance(data_dir_path())
    if single.send(request):
        sys.exit(0)
    if os.environ.pop("KONSTELA_FORWARD_ONLY", None):     # o lançador achou outro aberto, mas ele fechou
        os.execv(sys.executable, [sys.executable, "-I", str(BASE_DIR / "sandbox.py")] + sys.argv[1:])

    harden_engine_environment()
    QtWebEngineQuick.initialize()                   # precisa vir antes do QApplication
    if not os.environ.get("QT_QUICK_CONTROLS_STYLE"):
        QQuickStyle.setStyle("org.kde.desktop")     # visual Breeze / tema do Plasma

    # O Qt não recebe os endereços: opções como -platformpluginpath viriam de um link malicioso
    app = QApplication(sys.argv[:1])
    # Com o tema de plataforma do portal (modo sandbox, para seguir claro/escuro ao vivo), o tema de
    # ícones pode não vir definido; sem isto a interface ficaria sem ícones. Fora da sandbox o
    # plasma-integration já define o tema, então só completamos quando está vazio.
    if not QIcon.themeName():
        QIcon.setThemeName(kde_setting("kdeglobals", "Icons", "Theme") or "breeze")
    QIcon.setFallbackThemeName("breeze")
    # Menus do motor web (botão direito nas páginas) e diálogos do Qt no idioma do sistema
    translations = QLibraryInfo.path(QLibraryInfo.TranslationsPath)
    app._translators = []
    for name in ("qtwebengine", "qtbase", "qtdeclarative"):
        tr = QTranslator(app)
        if tr.load(QLocale(), name, "_", translations):
            app.installTranslator(tr)
            app._translators.append(tr)
    app.setApplicationName(APP_ID)
    app.setOrganizationName("")
    app.setApplicationDisplayName(APP_NAME)
    app.setDesktopFileName(APP_ID)
    app.setApplicationVersion(APP_VERSION)
    # Ícone da janela: no Wayland (Plasma 6, protocolo xdg-toplevel-icon) o Qt manda um raster ao
    # compositor. Um QIcon feito só de SVG tem availableSizes() vazio e acaba indo num tamanho único
    # pequeno, que o Plasma amplia → pixela na barra de tarefas. Então renderizamos o SVG em vários
    # tamanhos, dando buffers nítidos até painéis grandes/HiDPI. (O ícone do lançador no .desktop
    # continua sendo recolorido para o acento pelo KIconLoader; aqui o importante é a nitidez.)
    app.setWindowIcon(_build_window_icon(themed_icon_file()))

    data_dir = Path(QStandardPaths.writableLocation(QStandardPaths.AppDataLocation))
    cache_dir = Path(QStandardPaths.writableLocation(QStandardPaths.CacheLocation))
    migrate_old_data(data_dir)
    cache_dir.mkdir(parents=True, exist_ok=True)
    os.chmod(cache_dir, 0o700)

    if not single.listen() and single.send(request):   # outro abriu nesse meio-tempo
        sys.exit(0)

    DataCleaner.wipe_pending(data_dir)             # limpeza agendada (motor ainda parado)
    store = Store(data_dir)
    apply_secure_dns(store.secureDns)              # antes de o motor fazer a primeira consulta
    start_urls = resolve_targets(store, request)
    passwords = Passwords(data_dir, secret=secret_bytes)
    notifier = Notifier(cache_dir)
    adblock = AdBlocker(store, cache_dir)

    engine = QQmlApplicationEngine()
    engine._nam_factory = LocalOnlyNAMFactory()          # referência viva enquanto o motor existir
    engine.setNetworkAccessManagerFactory(engine._nam_factory)
    # Perfis compartilhados por todas as janelas (normal em disco, anônimo em memória)
    pcomp = QQmlComponent(engine, QUrl.fromLocalFile(str(BASE_DIR / "qml" / "Profiles.qml")))
    profiles = pcomp.createWithInitialProperties({"passwords": passwords, "store": store, "adblock": adblock})
    if profiles is None:
        for e in pcomp.errors():
            print(e.toString(), file=sys.stderr)
        sys.exit(1)

    profile = profiles.property("browserProfile")
    incognito = profiles.property("incognitoProfile")
    configure_profile(profile)
    profile.setUrlRequestInterceptor(adblock)
    profile.presentNotification.connect(notifier.present)

    extensions = Extensions(profile)
    privacy = Privacy(adblock, notifier)
    permissions = Permissions(profile, data_dir)
    capture = CaptureMonitor(permissions)
    security_log = SecurityLog(data_dir)
    privacy.permissions = permissions
    privacy.security_log = security_log
    security = Security()
    cleaner = DataCleaner(store, profile, passwords, permissions, data_dir)
    app.aboutToQuit.connect(store.flush)            # gravações adiadas do histórico
    app.aboutToQuit.connect(passwords.lock)         # limpa chave e entradas da memória ao sair
    app.aboutToQuit.connect(cleaner.on_quit)
    privacy.setupProfile(incognito)
    plasma = Plasma(store)
    resources = ResourceMonitor()
    compactor = TabCompactor(store)
    kepler = KeplerClient(store)
    profiles.setProperty("privacy", privacy)
    profiles.setProperty("security", security)
    profiles.setProperty("plasma", plasma)
    download_resume = DownloadResume(data_dir, store, profile, plasma, profiles)
    profiles.setProperty("downloadResume", download_resume)
    app.aboutToQuit.connect(download_resume.shutdown)

    windows = Windows(engine,
                      {"store": store, "passwords": passwords, "notifier": notifier,
                       "adblock": adblock, "profiles": profiles},
                      {"extensions": extensions, "privacy": privacy,
                       "permissions": permissions, "security": security, "cleaner": cleaner,
                       "capture": capture, "securityLog": security_log, "plasma": plasma,
                       "resources": resources, "compactor": compactor,
                       "appInfo": app_info(),
                       "defaultBrowser": DefaultBrowser(), "printer": PortalPrinter(cache_dir),
                       "sync": NextcloudSync(store, passwords, data_dir, cache_dir),
                       "kepler": kepler},
                      data_dir, plasma)

    compactor.attach(windows)
    app.commitDataRequest.connect(lambda _manager, w=windows: w.sessionEnding())

    def received(req, w=windows):
        tabs = [t["text"] for t in req.get("targets", []) if t.get("kind") == "tab"]
        for tab_id in tabs[:1]:
            w.activate_tab(tab_id)
        if tabs and len(tabs) == len(req.get("targets", [])):
            return                                    # só pediu para mostrar uma aba
        w.open_external(resolve_targets(store, req), bool(req.get("private")), bool(req.get("newWindow")))
    single.received.connect(received)
    app.aboutToQuit.connect(notifier.forget_private)
    app.aboutToQuit.connect(windows.remove_tabs_file)
    app.aboutToQuit.connect(plasma.clear_launcher)
    app.aboutToQuit.connect(kepler.stop)
    if windows.open(start_urls, bool(request.get("private"))) is None:
        sys.exit(1)

    code = app.exec()
    # Motor parado: apaga agora os arquivos marcados (e de novo na próxima abertura, por garantia)
    del windows, profiles
    if store.clearOnExit.get("enabled") or DataCleaner.restart_requested:
        DataCleaner.wipe_pending(data_dir, keep=True)
    if DataCleaner.restart_requested:
        single.close()
        if DataCleaner.switch_mode:
            # Troca de modo de isolamento: o lançador (launch.sh) reabre ao ver o código 97. Usamos
            # os._exit, não sys.exit: a finalização completa do interpretador roda os destrutores
            # estáticos do QtWebEngine/Chromium, que podem cair no encerramento e mascarar o código
            # de saída (o supervisor não reabriria). O os._exit sai na hora com o 97 exato; o que
            # precisava gravar já foi no aboutToQuit (flush do histórico) e no wipe_pending acima.
            os._exit(97)
        os.execv(sys.executable, [sys.executable, "-I", str(BASE_DIR / "main.py")])
    sys.exit(code)


if __name__ == "__main__":
    # Aberto direto (python3 main.py): passa pelo lançador isolado, a menos que já esteja dentro
    # dele, que seja só um repasse a um Konstela aberto, ou que o isolamento tenha sido desligado.
    if not os.environ.get("KONSTELA_SANDBOXED") and not os.environ.get("KONSTELA_FORWARD_ONLY") \
            and os.environ.get("KONSTELA_NO_SANDBOX") != "1":
        os.execv(sys.executable, [sys.executable, "-I", str(BASE_DIR / "sandbox.py")] + sys.argv[1:])
    main()
