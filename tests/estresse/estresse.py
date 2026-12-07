# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
"""Bateria de estresse: uso estranho, rápido e repetitivo, medindo travamentos e erros.

Roda o Konstela do código-fonte (sem a caixa de areia) numa sessão isolada; use rodar.sh.
Cada cenário manda teclas de verdade para a janela (QTest) ou chama funções da interface,
espaçadas por temporizadores (o laço de eventos continua girando entre um passo e outro).

Mede, por cenário:
  - o maior travamento da interface (intervalo entre "tiques" de um temporizador de 5 ms);
  - quantos travamentos passaram de 100 ms;
  - avisos e erros do QML/JavaScript (TypeError, ReferenceError, binding loop...);
  - se o estado continua coerente (abas >= 1, aba atual válida, janela respondendo).
Saída: relatório em texto no fim e relatorio.json na pasta de saída.
"""
import json
import os
import random
import sys
import time
import traceback

OUT = sys.argv[1]
ONLY = set(sys.argv[2].split(",")) if len(sys.argv) > 2 and sys.argv[2] else None
os.makedirs(OUT, exist_ok=True)
REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
SRV = os.environ.get("ESTRESSE_SRV", "http://127.0.0.1:8790")
sys.argv = ["konstela"]
sys.path.insert(0, REPO)
os.environ["KONSTELA_NO_SANDBOX"] = "1"
import main as m                                   # noqa: E402
from PySide6.QtCore import QTimer, Qt, QElapsedTimer, qInstallMessageHandler, QtMsgType  # noqa: E402
from PySide6.QtGui import QGuiApplication           # noqa: E402
from PySide6.QtQml import QQmlExpression, qmlContext  # noqa: E402
from PySide6.QtTest import QTest                    # noqa: E402

W = None
random.seed(20261206)


# ---------------------------------------------------------------- utilidades
def ev(expr):
    e = QQmlExpression(qmlContext(W), W, expr)
    v = e.evaluate()
    if e.hasError():
        raise RuntimeError("QML: " + e.error().toString())
    return v[0] if isinstance(v, tuple) else v


K = {"w": Qt.Key_W, "t": Qt.Key_T, "tab": Qt.Key_Tab, "b": Qt.Key_B, "f": Qt.Key_F, "l": Qt.Key_L,
     "esc": Qt.Key_Escape, "enter": Qt.Key_Return, "left": Qt.Key_Left, "right": Qt.Key_Right,
     "plus": Qt.Key_Plus, "minus": Qt.Key_Minus, "0": Qt.Key_0, "f11": Qt.Key_F11, "n": Qt.Key_N,
     "j": Qt.Key_J, "h": Qt.Key_H, "d": Qt.Key_D, "r": Qt.Key_R, "pgdown": Qt.Key_PageDown}
CTRL, SHIFT, ALT = Qt.ControlModifier, Qt.ShiftModifier, Qt.AltModifier


def key(name, mods=Qt.NoModifier):
    win = QGuiApplication.focusWindow() or W
    QTest.keyClick(win, K[name], mods)


def typ(text):
    """Digita texto na janela com foco (QTest.keyClicks só aceita QWidget no PySide6)."""
    from PySide6.QtGui import QKeyEvent
    from PySide6.QtCore import QEvent
    win = QGuiApplication.focusWindow() or W
    for ch in text:
        for kind in (QEvent.KeyPress, QEvent.KeyRelease):
            QGuiApplication.sendEvent(win, QKeyEvent(kind, 0, Qt.NoModifier, ch))


# ---------------------------------------------------------------- medição
class Monitor:
    def __init__(self):
        self.clock = QElapsedTimer()
        self.timer = QTimer(interval=5, timerType=Qt.PreciseTimer)
        self.timer.timeout.connect(self.tick)
        self.reset()

    def reset(self):
        self.last = None
        self.max_gap = 0
        self.long = 0
        self.gaps = []

    def start(self):
        self.reset()
        self.clock.start()
        self.last = 0
        self.timer.start()

    def tick(self):
        now = self.clock.elapsed()
        gap = now - self.last - 5
        self.last = now
        if gap > self.max_gap:
            self.max_gap = gap
        if gap > 100:
            self.long += 1
            self.gaps.append(gap)

    def stop(self):
        self.timer.stop()


MON = Monitor()
MESSAGES = []
IGNORE = ("Failed to connect to the bus", "kwallet", "KWallet", "portal", "Could not register app ID",
          "qt.qpa", "GL ", "Wayland", "libva", "vaapi", "dri", "QSocketNotifier", "dbus", "Fontconfig",
          "Release of profile requested but WebEnginePage still not deleted")


def handler(mode, ctx, msg):
    if (ctx.file or "").startswith(("http:", "https:")) or (ctx.category or "") == "js":
        return                                   # console dos sites: não é erro do Konstela
    if mode in (QtMsgType.QtWarningMsg, QtMsgType.QtCriticalMsg, QtMsgType.QtFatalMsg):
        if not any(i.lower() in msg.lower() for i in IGNORE):
            MESSAGES.append(msg.strip()[:300])


qInstallMessageHandler(handler)


# ---------------------------------------------------------------- cenários
# Cada cenário é um gerador: "yield ms" espera esse tempo (o laço de eventos roda).
SCENARIOS = []


def scenario(name, desc):
    def deco(fn):
        SCENARIOS.append((name, desc, fn))
        return fn
    return deco


def reset_tabs():
    """Volta para uma aba vazia só, sem medir (preparação)."""
    ev("(function(){ while (tabs.count > 1) root.closeTab(tabs.count - 1); root.currentIndex = 0;"
       " if (!root.currentTab.isBlank) { tabs.remove(0); root.newTab('') } })()")


def open_tabs(n, path="/p1"):
    for i in range(n):
        ev(f"root.newTab('{SRV}{path}?n={i}')")


@scenario("ctrlw_inicio", "Ctrl+W 30 vezes seguidas (60 ms) com só a página inicial aberta")
def s_ctrlw_home():
    reset_tabs(); yield 800
    MON.start()
    for _ in range(30):
        key("w", CTRL); yield 60
    yield 500


@scenario("ctrlw_paginas", "12 abas com sites; Ctrl+W 15 vezes a cada 60 ms (mais vezes que abas)")
def s_ctrlw_pages():
    reset_tabs(); open_tabs(12); yield 4000
    MON.start()
    for _ in range(15):
        key("w", CTRL); yield 60
    yield 800


@scenario("ctrlt_rajada", "Ctrl+T 25 vezes a cada 40 ms, depois Ctrl+W em todas")
def s_ctrlt():
    reset_tabs(); yield 500
    MON.start()
    for _ in range(25):
        key("t", CTRL); yield 40
    yield 600
    for _ in range(27):
        key("w", CTRL); yield 40
    yield 600


@scenario("ctrltab_giro", "8 abas; Ctrl+Tab 80 vezes a cada 15 ms")
def s_ctrltab():
    reset_tabs(); open_tabs(7); yield 3500
    MON.start()
    for _ in range(80):
        key("tab", CTRL); yield 15
    yield 500


@scenario("fecha_carregando", "Abre página que demora 3 s e fecha na hora, 12 vezes")
def s_close_loading():
    reset_tabs(); yield 500
    MON.start()
    for i in range(12):
        ev(f"root.newTab('{SRV}/lento?ms=3000&i={i}')"); yield 120
        key("w", CTRL); yield 120
    yield 1000


@scenario("reabrir_demais", "Fecha 5 abas e aperta Ctrl+Shift+T 15 vezes (mais que as fechadas)")
def s_reopen():
    reset_tabs(); open_tabs(5, "/p2"); yield 3000
    for _ in range(5):
        key("w", CTRL); yield 80
    yield 300
    MON.start()
    for _ in range(15):
        key("t", CTRL | SHIFT); yield 50
    yield 2500


@scenario("painel_lateral", "Ctrl+B, Ctrl+H e Ctrl+J alternados 45 vezes a cada 30 ms")
def s_sidebar():
    reset_tabs(); yield 300
    MON.start()
    for i in range(45):
        key(("b", "h", "j")[i % 3], CTRL); yield 30
    yield 500
    ev("root.sidebarVisible = false")


@scenario("voltar_avancar", "Navega 6 páginas e alterna Alt+← / Alt+→ 60 vezes a cada 20 ms")
def s_back_forward():
    reset_tabs(); yield 300
    for i in range(1, 7):
        ev(f"root.currentTab.load('{SRV}/p{i}')"); yield 450
    MON.start()
    for i in range(60):
        key("left" if i % 3 else "right", ALT); yield 20
    yield 1000


@scenario("zoom", "Ctrl++ 25 vezes, Ctrl+- 50 vezes, Ctrl+0, a cada 15 ms")
def s_zoom():
    reset_tabs(); ev(f"root.currentTab.load('{SRV}/pesada')"); yield 2500
    MON.start()
    for _ in range(25):
        key("plus", CTRL); yield 15
    for _ in range(50):
        key("minus", CTRL); yield 15
    key("0", CTRL); yield 500


@scenario("buscar_na_pagina", "Ctrl+F, digita, Esc, 15 vezes seguidas")
def s_find():
    reset_tabs(); ev(f"root.currentTab.load('{SRV}/pesada')"); yield 2500
    MON.start()
    for i in range(15):
        key("f", CTRL); yield 30
        typ("parágrafo %d" % i); yield 60
        key("esc"); yield 30
    yield 500


@scenario("barra_endereco", "Ctrl+L, digita o endereço (15 ms por tecla) e Enter, 15 vezes")
def s_urlbar():
    reset_tabs(); yield 300
    MON.start()
    for i in range(15):
        key("l", CTRL); yield 30
        for ch in f"127.0.0.1:{SRV.rsplit(':', 1)[1]}/p{i % 6 + 1}":
            typ(ch); yield 15                       # quem digita muito rápido: ~65 teclas por segundo
        key("enter"); yield 120
    yield 1000


@scenario("configuracoes", "Abre e fecha as configurações 12 vezes a cada 120 ms")
def s_settings():
    reset_tabs(); yield 300
    MON.start()
    for i in range(12):
        ev("settingsView.open('" + ("performance", "sync", "privacy", "general")[i % 4] + "')"); yield 120
        ev("settingsView.close()"); yield 120
    yield 500


@scenario("tela_cheia", "F11 12 vezes a cada 100 ms")
def s_fullscreen():
    reset_tabs(); yield 300
    MON.start()
    for _ in range(12):
        key("f11"); yield 100
    yield 800
    ev("root.showNormal()")


@scenario("aba_anonima", "Abre e fecha aba anônima 10 vezes (cria e destrói a sessão anônima)")
def s_incognito():
    reset_tabs(); yield 300
    MON.start()
    for _ in range(10):
        key("n", CTRL | SHIFT); yield 150
        key("w", CTRL); yield 150
    yield 1500


@scenario("fechar_aleatorio", "15 abas; troca e fecha abas aleatórias (do meio, do fim, a atual) a cada 50 ms")
def s_random_close():
    reset_tabs(); open_tabs(14, "/p3"); yield 4500
    MON.start()
    for _ in range(25):
        n = int(ev("tabs.count"))
        if random.random() < 0.5:
            ev(f"root.currentIndex = {random.randrange(n)}")
        else:
            ev(f"root.closeTab({random.randrange(n)})")
        yield 50
    yield 800


@scenario("download_cancela", "Começa um download e cancela na hora, 6 vezes")
def s_download():
    reset_tabs(); yield 300
    MON.start()
    for _ in range(6):
        ev(f"root.currentTab.load('{SRV}/arquivo.bin')"); yield 400
        ev("(function(){ for (const d of profiles.downloads) if (d.state === 1) d.cancel() })()"); yield 200
    yield 800


@scenario("redimensionar", "Muda o tamanho da janela 40 vezes a cada 25 ms")
def s_resize():
    reset_tabs(); open_tabs(3, "/pesada"); yield 3000
    MON.start()
    for _ in range(40):
        W.resize(random.randint(500, 1200), random.randint(400, 800)); yield 25
    W.resize(1200, 800); yield 600


@scenario("texto_digitado", "Digita num formulário e fecha a aba com Ctrl+W várias vezes")
def s_unsaved():
    reset_tabs(); yield 300
    MON.start()
    for i in range(5):
        ev(f"root.newTab('{SRV}/form?i={i}')"); yield 900
        typ("texto ainda não enviado"); yield 100
        key("w", CTRL); yield 300
    yield 800


@scenario("foco_aba_nova", "Ctrl+T e digita na hora: o texto tem que cair na busca da página inicial (5 vezes)")
def s_focus():
    reset_tabs(); yield 500
    MON.start()
    for i in range(5):
        key("t", CTRL); yield 5                     # digita quase junto com o Ctrl+T
        typ("busca%d" % i); yield 400
        got = ev("root.activeFocusItem && root.activeFocusItem.text !== undefined ? String(root.activeFocusItem.text) : '(sem campo com foco)'")
        if got != "busca%d" % i:
            MESSAGES.append(f"foco: digitei 'busca{i}', o campo com foco tem '{got}'")
    yield 300


def wheel(dy=-120):
    """Uma volta da roda do mouse no meio da janela."""
    from PySide6.QtGui import QWheelEvent
    from PySide6.QtCore import QPointF, QPoint
    pos = QPointF(W.width() / 2, W.height() * 0.6)
    QGuiApplication.sendEvent(W, QWheelEvent(pos, W.mapToGlobal(pos), QPoint(), QPoint(0, dy), Qt.NoButton,
                                             Qt.NoModifier, Qt.NoScrollPhase, False))


class PyCost:
    """Soma o tempo gasto (thread principal) em funções Python escolhidas, durante a medição."""
    def __init__(self, targets):
        self.cost, self.calls, self.orig = {}, {}, []
        for owner, name in targets:
            f = owner.__dict__.get(name)
            if f is None or isinstance(f, property):
                continue
            self.orig.append((owner, name, f))
            setattr(owner, name, self._wrap(f, f"{owner.__name__}.{name}"))

    def _wrap(self, f, label):
        def wrap(*a, **k):                      # sem argumentos com padrão: o PySide chama métodos virtuais pela assinatura
            t0 = time.perf_counter()
            try:
                return f(*a, **k)
            finally:
                self.cost[label] = self.cost.get(label, 0) + (time.perf_counter() - t0) * 1000
                self.calls[label] = self.calls.get(label, 0) + 1
        return wrap

    def report(self):
        for k, v in sorted(self.cost.items(), key=lambda x: -x[1]):
            print(f"     {k:<34} {self.calls[k]:>5}×  {v:>7.1f} ms", flush=True)

    def restore(self):
        for owner, name, f in self.orig:
            setattr(owner, name, f)


SITE = os.environ.get("ESTRESSE_SITE", "")       # ex.: https://g1.globo.com (precisa de internet)


@scenario("home_rolar_carregando", "Site pesado carregando em outra aba; rola a página inicial com a roda (16 ms) por 6 s")
def s_home_scroll_loading():
    reset_tabs(); yield 500
    store = ev("root.store")
    # histórico realista: 1500 visitas em 60 sites (a página inicial mostra os mais visitados)
    store._history = [{"url": f"https://site{i % 60}.example/p{i}", "title": f"Página {i}", "icon": "",
                       "time": 1700000000 + i, "visits": 1 + i % 7} for i in range(1500)]
    store.historyChanged.emit(); yield 600
    cost = PyCost([(m.Store, "addHistory"), (m.Store, "updateIcon"), (m.Store, "_save"),
                   (m.AdBlocker, "interceptRequest"), (m.Store, "cosmeticFor") if hasattr(m.Store, "cosmeticFor") else (m.AdBlocker, "cosmeticFor")])
    target = SITE or f"{SRV}/pesada"
    ev(f"root.newTab('{target}', true)"); yield 50     # em segundo plano: a página inicial continua na frente
    MON.start()
    for i in range(375):                               # 6 s
        wheel(-120 if (i // 40) % 2 == 0 else 120)
        yield 16
    MON.stop()
    cost.report()                                  # (fica embrulhado até o fim: restaurar no meio derruba o PySide)


@scenario("custo_historico", "Avisar que o histórico mudou (1500 visitas) custa pouco, com o painel fechado e aberto")
def s_history_cost():
    reset_tabs(); yield 500
    store = ev("root.store")
    store._history = [{"url": f"https://site{i % 60}.example/p{i}", "title": f"Página {i}", "icon": "",
                       "time": 1700000000 + i * 3000, "visits": 1 + i % 7} for i in range(1500)]
    clk = QElapsedTimer()

    def measure(label):
        best = []
        for _ in range(3):
            clk.start(); store.historyChanged.emit(); best.append(clk.elapsed())
        print(f"     {label:<32} {min(best):>5} ms", flush=True)
        if min(best) > 100:
            MESSAGES.append(f"{label}: {min(best)} ms")
    store.historyChanged.emit(); yield 300          # primeira vez compila os bindings
    measure("historyChanged (painel fechado)"); yield 300
    ev("root.openSidebar('history')"); yield 800
    measure("historyChanged (painel aberto)"); yield 300
    ev("root.openSidebar('downloads')"); yield 500
    ev("root.sidebarVisible = false"); yield 300
    MON.start(); yield 10


@scenario("perfil_endereco", "Separa o custo da barra de endereço: focar, digitar, Enter")
def s_profile_url():
    reset_tabs(); yield 500
    port = SRV.rsplit(':', 1)[1]
    parts = {"Ctrl+L": [], "digitar 1 letra": [], "Enter (navegar)": []}
    for i in range(6):
        MON.start(); key("l", CTRL); yield 250; MON.stop(); parts["Ctrl+L"].append(MON.max_gap)
        for ch in f"127.0.0.1:{port}/p{i + 1}":
            MON.start(); typ(ch); yield 60; MON.stop(); parts["digitar 1 letra"].append(MON.max_gap)
        MON.start(); key("enter"); yield 600; MON.stop(); parts["Enter (navegar)"].append(MON.max_gap)
    for k, v in parts.items():
        v = sorted(v)
        print(f"     {k:<18} mediana {v[len(v)//2]:>4} ms   máx {v[-1]:>4} ms", flush=True)
    MON.start(); yield 10


@scenario("perfil_abas", "Mede o custo de cada operação de aba (síncrono, em ms)")
def s_profile():
    reset_tabs(); yield 800
    clk = QElapsedTimer()
    rows = {"newTab vazia": [], "closeTab (várias abas)": [], "closeTab (última, vazia)": [], "newTab com site": []}
    for _ in range(8):
        clk.start(); ev("root.newTab('')"); rows["newTab vazia"].append(clk.elapsed()); yield 300
        clk.start(); ev("root.closeTab(root.currentIndex)"); rows["closeTab (várias abas)"].append(clk.elapsed()); yield 300
        clk.start(); ev("root.closeTab(0)"); rows["closeTab (última, vazia)"].append(clk.elapsed()); yield 300
        clk.start(); ev(f"root.newTab('{SRV}/p1')"); rows["newTab com site"].append(clk.elapsed()); yield 600
        ev("root.closeTab(root.currentIndex)"); yield 300
    MON.start(); yield 10
    for k, v in rows.items():
        v = sorted(v)
        print(f"     {k:<26} mediana {v[len(v)//2]:>4} ms   máx {v[-1]:>4} ms", flush=True)


@scenario("perfil_janela", "Mede quanto custa abrir uma janela nova (síncrono, em ms)")
def s_profile_window():
    reset_tabs(); yield 800
    clk = QElapsedTimer()
    times = []
    for _ in range(6):
        before = set(QGuiApplication.topLevelWindows())
        clk.start(); ev("windows.open([], false, -1, -1, 0, 0)"); times.append(clk.elapsed()); yield 1500
        for w in set(QGuiApplication.topLevelWindows()) - before:
            if w.isVisible() and w.transientParent() is None:
                w.close()
        yield 800
        W.requestActivate(); yield 300
    MON.start(); yield 10
    times.sort()
    print(f"     {'abrir janela':<26} mediana {times[len(times)//2]:>4} ms   máx {times[-1]:>4} ms", flush=True)


# ---------------------------------------------------------------- execução
RESULTS = []


def invariants():
    errs = []
    try:
        n = int(ev("tabs.count"))
        cur = int(ev("root.currentIndex"))
        if n < 1:
            errs.append(f"abas = {n}")
        if not (0 <= cur < n):
            errs.append(f"aba atual inválida ({cur} de {n})")
        if ev("root.currentTab === null"):
            errs.append("currentTab nulo")
        if int(ev("tabRepeater.count")) != n:
            errs.append("tabRepeater fora de sincronia com tabs")
    except Exception as e:                           # noqa: BLE001
        errs.append(str(e))
    return errs


def run_scenarios():
    todo = [s for s in SCENARIOS if not ONLY or s[0] in ONLY]

    def next_scenario(i):
        if i >= len(todo):
            return finish()
        name, desc, fn = todo[i]
        MESSAGES.clear()
        gen = fn()
        t0 = time.monotonic()

        def step():
            try:
                delay = next(gen)
            except StopIteration:
                MON.stop()
                inv = invariants()
                res = {"name": name, "desc": desc, "max_ms": MON.max_gap, "long": MON.long,
                       "worst": sorted(MON.gaps, reverse=True)[:5], "errors": list(dict.fromkeys(MESSAGES))[:10],
                       "invariants": inv, "seconds": round(time.monotonic() - t0, 1)}
                RESULTS.append(res)
                print(f"[{'OK ' if not inv and not res['errors'] and res['max_ms'] < 250 else 'VER'}] {name}: "
                      f"maior travamento {res['max_ms']} ms, {res['long']} acima de 100 ms"
                      + (f", {len(res['errors'])} aviso(s)" if res["errors"] else "")
                      + (f", ESTADO: {inv}" if inv else ""), flush=True)
                QTimer.singleShot(400, lambda: next_scenario(i + 1))
                return
            except Exception:                        # noqa: BLE001
                MON.stop()
                RESULTS.append({"name": name, "desc": desc, "crash": traceback.format_exc()[-800:]})
                print(f"[ERRO] {name}:\n{traceback.format_exc()[-800:]}", flush=True)
                QTimer.singleShot(400, lambda: next_scenario(i + 1))
                return
            QTimer.singleShot(int(delay), step)
        step()

    def finish():
        json.dump(RESULTS, open(os.path.join(OUT, "relatorio.json"), "w"), ensure_ascii=False, indent=1)
        print("\n==== Resumo ====", flush=True)
        for r in RESULTS:
            if "crash" in r:
                print(f"  {r['name']:<18} QUEBROU", flush=True)
                continue
            print(f"  {r['name']:<18} {r['max_ms']:>5} ms  {r['long']:>3}×>100ms  "
                  f"{len(r['errors'])} aviso(s)  {'estado ok' if not r['invariants'] else r['invariants']}", flush=True)
            for e in r["errors"][:4]:
                print("       ↳", e, flush=True)
        QGuiApplication.quit()

    W.requestActivate()
    QTimer.singleShot(2500, lambda: next_scenario(0))


_orig_open = m.Windows.open


def _open(self, *a, **k):
    global W
    win = _orig_open(self, *a, **k)
    if W is None and win is not None:
        W = win
        run_scenarios()
    return win


m.Windows.open = _open
m.main()
