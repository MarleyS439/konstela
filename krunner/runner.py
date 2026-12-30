#!/usr/bin/env python3
# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
"""
Plugin do KRunner (e da busca do menu do Plasma) para o Konstela.

Processo leve e separado do navegador: o KRunner o inicia pelo D-Bus quando precisa e ele
sai sozinho depois de alguns minutos parado. Só LÊ favoritos e histórico (a aba anônima
nunca grava histórico, então nada dela aparece aqui).

O que aparece:
  • endereço digitado (kde.org, https://…)       → "Abrir no Konstela"
  • favoritos e histórico que combinam com o texto
  • "ks: termo" ou "ks: yt termo"                  → pesquisa no Konstela (buscador padrão ou atalho)
  • abas abertas que combinam com o texto           → mostra a aba (nunca as anônimas)

Usa o Gio (e não o QtDBus) porque o PySide6 não monta a lista de estruturas que o KRunner espera.
"""

import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

SERVICE = "org.kde.konstela.krunner"
PATH = "/runner"
BASE_DIR = Path(__file__).resolve().parent.parent      # pasta do Konstela
DATA = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local" / "share") / "konstela"
IDLE_EXIT_S = 300

INTERFACE = """
<node><interface name="org.kde.krunner1">
  <method name="Actions"><arg type="a(sss)" direction="out"/></method>
  <method name="Match"><arg type="s" direction="in"/><arg type="a(sssida{sv})" direction="out"/></method>
  <method name="Run"><arg type="s" direction="in"/><arg type="s" direction="in"/></method>
  <method name="SetActivationToken"><arg type="s" direction="in"/></method>
  <method name="Teardown"/>
</interface></node>
"""
# Tipos de resultado do KRunner
EXACT, POSSIBLE = 100, 30
URL_RE = re.compile(r"^(https?://\S+|www\.\S+|[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}(:\d+)?(/\S*)?|localhost(:\d+)?(/\S*)?)$", re.I)
PREFIX_RE = re.compile(r"^\s*(ks|konstela)\s*:\s*", re.I)


TAB_ID_RE = re.compile(r"^[0-9a-f]{32}$")


def open_tabs():
    """Abas normais abertas agora (o Konstela mantém a lista em $XDG_RUNTIME_DIR/konstela)."""
    runtime = os.environ.get("XDG_RUNTIME_DIR")
    if not runtime:
        return []
    f = Path(runtime) / "konstela" / f"tabs-{hashlib.sha1(str(DATA).encode(), usedforsecurity=False).hexdigest()[:12]}.json"
    try:
        if f.stat().st_uid != os.getuid():
            return []
        tabs = json.loads(f.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return []
    return [t for t in tabs if isinstance(t, dict) and TAB_ID_RE.match(str(t.get("id", "")))
            and re.match(r"^https?://", str(t.get("url", "")), re.I)][:200] if isinstance(tabs, list) else []


def load(name, default):
    try:
        return json.loads((DATA / name).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return default


def engines():
    s = load("settings.json", {})
    return s.get("engines", []), s.get("defaultEngine", "ddg")


def search_url(text, engine_id=None):
    items, default = engines()
    e = next((x for x in items if x.get("id") == (engine_id or default)), None) or (items[0] if items else None)
    if not e:
        return "https://duckduckgo.com/?q=" + GLib.uri_escape_string(text, None, False)
    return e["url"].replace("%s", GLib.uri_escape_string(text, None, False))


SNEAKY = re.compile("[<>&\x00-\x1f\x7f-\x9f\u061c\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff]")


def clean(text):
    """Textos vindos de páginas/arquivos: sem marcação (o KRunner pode interpretar HTML), sem
    caracteres que invertem o texto e curtos."""
    return SNEAKY.sub("", str(text or ""))[:200]


def strip(url):
    return clean(re.sub(r"^https?://(www\.)?", "", url).rstrip("/"))


def find_matches(query):
    q = query.strip()
    if len(q) < 2:
        return []
    rows = []
    # ---- "ks: …" pesquisa no Konstela
    m = PREFIX_RE.match(q)
    if m:
        term = q[m.end():].strip()
        if not term:
            return [("hint", "Pesquisar no Konstela", "konstela", EXACT, 1.0,
                     {"subtext": "Ex.: ks: receita de pão   ·   ks: yt lofi", "actions": []})]
        items, _ = engines()
        head, _, rest = term.partition(" ")
        e = next((x for x in items if x.get("keyword") and x["keyword"] == head), None)
        if e and rest.strip():
            return [("url:" + search_url(rest.strip(), e["id"]), f"Pesquisar “{rest.strip()}”", "konstela", EXACT, 1.0,
                     {"subtext": f"no {clean(e['name'])} · Konstela"})]
        return [("url:" + search_url(term), f"Pesquisar “{term}”", "konstela", EXACT, 1.0,
                 {"subtext": "no buscador padrão · Konstela"})]

    # ---- endereço digitado
    if " " not in q and URL_RE.match(q):
        url = q if "://" in q else "https://" + q
        rows.append(("url:" + url, f"Abrir {strip(url)}", "konstela", EXACT, 1.0, {"subtext": "no Konstela"}))

    # ---- favoritos e histórico
    words = [w for w in q.lower().split() if w]
    seen = set()

    def hit(item):
        if not re.match(r"^https?://", str(item.get("url", "")), re.I):
            return False
        hay = (item.get("title", "") + " " + item.get("url", "")).lower()
        return all(w in hay for w in words)

    for t in open_tabs():
        if len(rows) >= 4:
            break
        if hit(t):
            seen.add(t["url"])
            rows.append(("tab:" + t["id"], clean(t.get("title")) or strip(t["url"]), "tab-duplicate", POSSIBLE, 0.95,
                         {"subtext": "Aba aberta · " + strip(t["url"]), "actions": []}))

    for b in load("bookmarks.json", []):
        if hit(b) and b["url"] not in seen:
            seen.add(b["url"])
            rows.append(("url:" + b["url"], clean(b.get("title")) or strip(b["url"]), "bookmarks", POSSIBLE, 0.85,
                         {"subtext": "Favorito · " + strip(b["url"])}))
    hist = sorted(load("history.json", []), key=lambda h: (h.get("visits", 1), h.get("time", 0)), reverse=True)
    for h in hist:
        if len(rows) >= 8:
            break
        if hit(h) and h["url"] not in seen:
            seen.add(h["url"])
            rows.append(("url:" + h["url"], clean(h.get("title")) or strip(h["url"]), "view-history", POSSIBLE,
                         0.6 + min(h.get("visits", 1), 20) / 100, {"subtext": "Histórico · " + strip(h["url"])}))
    return rows


def run(match, action, token):
    kind, _, value = match.partition(":")
    cmd = [sys.executable, "-I", str(BASE_DIR / "sandbox.py")]      # sempre pelo lançador isolado
    if kind == "tab":                          # mostrar aba aberta (só um identificador hexadecimal)
        if not TAB_ID_RE.match(value):
            return
        cmd += ["--aba", value]
        value = None
    # Só endereços web: o D-Bus aceitaria qualquer texto vindo de outro programa
    elif kind != "url" or not re.match(r"^https?://", value, re.I) or len(value) > 8192:
        return
    if action == "private":
        cmd.append("-p")
    elif action == "window":
        cmd.append("-n")
    env = dict(os.environ)
    if token:                                  # Wayland: deixa a janela do navegador vir para a frente
        env["XDG_ACTIVATION_TOKEN"] = token
    subprocess.Popen(cmd + (["--", value] if value else []), env=env, start_new_session=True,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    loop = GLib.MainLoop()
    state = {"token": "", "idle": 0}

    def touch():
        if state["idle"]:
            GLib.source_remove(state["idle"])
        state["idle"] = GLib.timeout_add_seconds(IDLE_EXIT_S, lambda: (loop.quit(), False)[1])

    def variant(v):
        return GLib.Variant("as", v) if isinstance(v, list) else GLib.Variant("s", v)

    def called(_conn, _sender, _path, _iface, method, args, reply):
        touch()
        values = args.unpack()
        if method == "Match":
            rows = [(*r[:5], {k: variant(v) for k, v in r[5].items()}) for r in find_matches(values[0])]
            reply.return_value(GLib.Variant("(a(sssida{sv}))", (rows,)))
        elif method == "Actions":
            reply.return_value(GLib.Variant("(a(sss))", ([
                ("private", "Abrir em aba anônima", "view-private"),
                ("window", "Abrir numa janela nova", "window-new"),
            ],)))
        else:
            reply.return_value(None)
            if method == "SetActivationToken":
                state["token"] = values[0]
            elif method == "Run":
                run(values[0], values[1], state["token"])
                state["token"] = ""

    def acquired(conn, _name):
        iface = Gio.DBusNodeInfo.new_for_xml(INTERFACE).interfaces[0]
        conn.register_object(PATH, iface, called, None, None)

    Gio.bus_own_name(Gio.BusType.SESSION, SERVICE, Gio.BusNameOwnerFlags.NONE, acquired, None,
                     lambda *_: loop.quit())
    touch()
    loop.run()


if __name__ == "__main__":
    main()
