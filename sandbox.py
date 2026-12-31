#!/usr/bin/python3 -I
# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
"""Konstela — lançador isolado (bubblewrap + D-Bus filtrado).

Defesa em profundidade: mesmo que uma falha ainda desconhecida (no motor web, no Qt ou no
próprio Konstela) dê a um site controle do processo do navegador, ele fica preso aqui:

  • Sistema de arquivos: só o código do Konstela (somente leitura), os dados e o cache dele,
    a pasta de Downloads e as pastas de documentos/imagens/vídeos/música/área de trabalho
    (escrita, para enviar arquivos e para o "Salvar como"). O resto da sua pasta pessoal — ~/.ssh,
    ~/.gnupg, senhas de outros programas, código-fonte, configurações — simplesmente não existe.
  • D-Bus: só o que o navegador precisa (notificações, portais do Plasma, controles de mídia,
    impedir descanso de tela). Nada de kwalletd, systemd, kded, KWin, executar programas…
  • Processos, IPC e hostname próprios; variáveis de ambiente filtradas (sem SSH_AUTH_SOCK,
    sem desligar a sandbox do Chromium por variável de ambiente).
  • A sandbox do próprio Chromium (namespaces + seccomp) continua ativa por dentro.

Senhas sem kwalletd no sandbox: o motor isolado NÃO fala com o kwalletd (não está no DBUS_RULES),
então um motor comprometido não alcança mais os segredos de OUTROS programas pelo barramento. O
Konstela guarda os próprios segredos num arquivo local cifrado (secrets.kdb); a chave desse arquivo
fica no KWallet e é lida AQUI, fora do bwrap (ensure_store_key no secret_store.py), e passada ao
processo de dentro por um fd. Ver secret_store.py.

Sem bwrap ou xdg-dbus-proxy instalados, o Konstela se recusa a abrir sem isolamento, a menos
que KONSTELA_NO_SANDBOX=1 seja definido de propósito.
"""
import hashlib
import json
import os
import re
import secrets
import shutil
import socket
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))   # -I tira o dir do script do sys.path; o app precisa dele
from konstela.ai.kepler_bridge import find_antigravity_dir, find_kepler_dir, run_supervisor
from konstela.security.secret_store import ensure_store_key

APP_DIR = Path(__file__).resolve().parent
APP_ID = "konstela"
HOME = Path.home()
UID = os.getuid()


def xdg(name, default):
    v = os.environ.get(name)
    return Path(v) if v and os.path.isabs(v) else HOME / default


DATA_HOME = xdg("XDG_DATA_HOME", ".local/share")
CACHE_HOME = xdg("XDG_CACHE_HOME", ".cache")
CONFIG_HOME = xdg("XDG_CONFIG_HOME", ".config")
RUNTIME = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{UID}")
DATA_DIR = DATA_HOME / APP_ID
CACHE_DIR = CACHE_HOME / APP_ID
SOCKET_DIR = RUNTIME / APP_ID


def user_dir(key, fallback):
    """Lê ~/.config/user-dirs.dirs (XDG_DOWNLOAD_DIR="$HOME/Downloads")."""
    try:
        for line in (CONFIG_HOME / "user-dirs.dirs").read_text().splitlines():
            m = re.match(rf'^XDG_{key}_DIR="(.*)"\s*$', line)
            if m:
                p = Path(m.group(1).replace("$HOME", str(HOME)))
                if p.is_absolute() and p != HOME:
                    return p
    except OSError:
        pass
    return HOME / fallback if fallback else None


def socket_path():
    key = hashlib.sha1(str(DATA_DIR).encode(), usedforsecurity=False).hexdigest()[:12]
    return SOCKET_DIR / f"konstela-{key}.sock"


def instance_alive():
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(0.5)
            s.connect(str(socket_path()))
        return True
    except OSError:
        return False


# ------------------------------------------------ abas em repouso comprimidas no zram
# O Konstela roda num escopo do systemd com cgroup delegado (sem root). Cada processo de
# página (renderer) ganha um cgroup próprio; quando todas as abas dele estão congeladas, o
# navegador pede, por um pipe, que a memória dele vá para a swap comprimida (zram, zstd) com
# memory.reclaim. A aba continua viva: as páginas voltam sozinhas, sem recarregar, quando ela
# é usada. Quem faz isso é um processo pequeno FORA da caixa de areia (dentro, /sys é só
# leitura); ele só aceita PIDs de renderers desta mesma sessão e só sabe comprimir.
SCOPE_PREFIX = "konstela-"


def swap_available():
    try:
        with open("/proc/swaps") as f:
            return len(f.read().strip().splitlines()) > 1
    except OSError:
        return False


def enter_scope():
    """Move este processo para um escopo novo do systemd com cgroup delegado (como o
    systemd-run --scope faz). Falhou? O Konstela abre do mesmo jeito, só sem comprimir abas."""
    if os.environ.get("KONSTELA_NO_COMPACT") == "1" or not swap_available():
        return
    try:
        import dbus
    except ImportError:
        return
    import time
    unit = f"{SCOPE_PREFIX}{secrets.token_hex(4)}.scope"
    props = [("PIDs", dbus.Array([dbus.UInt32(os.getpid())], signature="u")),
             ("Delegate", dbus.Boolean(True)),
             ("CollectMode", dbus.String("inactive-or-failed"))]

    def start(conn):
        mgr = dbus.Interface(conn.get_object("org.freedesktop.systemd1", "/org/freedesktop/systemd1", introspect=False),
                             "org.freedesktop.systemd1.Manager")
        mgr.StartTransientUnit(unit, "fail", props, dbus.Array([], signature="(sa(sv))"),
                               signature="ssa(sv)a(sa(sv))", timeout=3)

    private = RUNTIME / "systemd" / "private"
    for connect in ((lambda: dbus.connection.Connection(f"unix:path={private}")) if private.exists() else None,
                    dbus.SessionBus):
        if connect is None:
            continue
        try:
            conn = connect()
            start(conn)
            conn.close()
            break
        except Exception:                             # noqa: BLE001
            continue
    else:
        return
    for _ in range(40):                               # o systemd move o processo logo depois
        try:
            if Path("/proc/self/cgroup").read_text().strip().endswith("/" + unit):
                return
        except OSError:
            return
        time.sleep(0.025)


def own_cgroup():
    """Cgroup delegado deste escopo, já com o subgrupo "main" e o controle de memória ligado."""
    try:
        with open("/proc/self/cgroup") as f:
            rel = next(l[3:].strip() for l in f if l.startswith("0::"))
        cg = Path("/sys/fs/cgroup" + rel)
        if not cg.name.startswith(SCOPE_PREFIX) or not os.access(cg / "cgroup.procs", os.W_OK):
            return None
        (cg / "main").mkdir(exist_ok=True)
        # Todos para "main" (o filtro de D-Bus já foi criado): o kernel só liga o controle de
        # memória dos subgrupos se a raiz do escopo ficar sem processos
        for pid in [os.getpid()] + _procs(cg):
            try:
                (cg / "main" / "cgroup.procs").write_text(str(pid))
            except OSError:
                pass
        (cg / "cgroup.subtree_control").write_text("+memory")
        return cg
    except (OSError, StopIteration):
        return None


def _nspid(pid):
    try:
        with open(f"/proc/{pid}/status") as f:
            line = next(l for l in f if l.startswith("NSpid:"))
        return [int(x) for x in line.split()[1:]]
    except (OSError, StopIteration, ValueError):
        return []


def _cmdline(pid):
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            return f.read()
    except OSError:
        return b""


def _procs(d):
    try:
        return [int(x) for x in (d / "cgroup.procs").read_text().split()]
    except (OSError, ValueError):
        return []


def compactor(read_fd, cg):
    """Processo auxiliar: renderers em cgroups próprios; "C <pid>" comprime um deles no zram."""
    import select
    import time
    last = {}                                         # cgroup → hora da última compressão
    buf = b""
    depth = 0                                         # nível de PID do navegador (dentro da caixa)

    def scan():
        nonlocal depth
        for pid in _procs(cg / "main"):
            cmd = _cmdline(pid)
            argv = cmd.split(b"\0")
            # O navegador: python rodando main.py (o bwrap também cita main.py nos argumentos)
            if not depth and b"python" in argv[0] and any(a.endswith(b"/main.py") for a in argv[1:3]):
                depth = len(_nspid(pid))
            if b"QtWebEngineProcess" in cmd and b"--type=renderer" in cmd:
                d = cg / f"r{pid}"
                try:
                    d.mkdir(exist_ok=True)
                    (d / "cgroup.procs").write_text(str(pid))
                except OSError:
                    pass
        for d in cg.glob("r[0-9]*"):                  # renderers que já fecharam
            if not _procs(d):
                try:
                    d.rmdir()
                    last.pop(d.name, None)
                except OSError:
                    pass

    def compress(inner):
        if not depth:
            return
        for d in cg.glob("r[0-9]*"):
            procs = _procs(d)
            ns = _nspid(procs[0]) if procs else []
            if len(ns) < depth or ns[depth - 1] != inner:
                continue
            if time.monotonic() - last.get(d.name, -1e9) < 60:
                return
            last[d.name] = time.monotonic()
            try:
                amount = int((d / "memory.current").read_text())
                with open("/proc/meminfo", encoding="utf-8") as mf:
                    free = next(int(line.split()[1]) * 1024 for line in mf if line.startswith("SwapFree:"))
                amount = min(amount, free // 2)       # nunca enche a swap
                if amount < 4 * 2**20:
                    return
                try:
                    (d / "memory.reclaim").write_text(f"{amount} swappiness=200")
                except OSError as e:
                    if e.errno == 22:                 # kernel sem "swappiness=" no reclaim
                        (d / "memory.reclaim").write_text(str(amount))
            except (OSError, ValueError, StopIteration):
                pass                                  # EAGAIN: comprimiu o que deu
            return

    while True:
        ready, _, _ = select.select([read_fd], [], [], 1.0)
        if ready:
            data = os.read(read_fd, 4096)
            if not data:
                break                                 # navegador fechou
            buf = (buf + data)[-8192:]
            *lines, buf = buf.split(b"\n")
            scan()
            for line in lines[-64:]:
                parts = line.split()
                if len(parts) == 2 and parts[0] == b"C" and parts[1].isdigit() and len(parts[1]) < 9:
                    compress(int(parts[1]))
        else:
            scan()
    for d in cg.glob("r[0-9]*"):
        try:
            d.rmdir()
        except OSError:
            pass


def start_compactor(keep_fds):
    """Inicia o auxiliar e devolve o fd de escrita para o navegador (ou None)."""
    cg = own_cgroup()
    if cg is None:
        return None
    r, w = os.pipe()
    pid = os.fork()
    if pid == 0:
        try:
            os.close(w)
            for fd in keep_fds:
                try:
                    os.close(fd)
                except OSError:
                    pass
            try:
                os.setsid()
            except OSError:
                pass
            compactor(r, cg)
        except BaseException:                         # noqa: BLE001
            import traceback
            traceback.print_exc()
        finally:
            os._exit(0)
    os.close(r)
    os.set_inheritable(w, True)
    return w


def start_kepler_supervisor(sock_path, keep_fds):
    """Inicia o supervisor ocioso do Kepler fora da sandbox; devolve o fd de vida para o navegador."""
    r, w = os.pipe()
    pid = os.fork()
    if pid == 0:
        try:
            os.close(w)
            for fd in keep_fds:
                try:
                    os.close(fd)
                except OSError:
                    pass
            try:
                os.setsid()
            except OSError:
                pass
            run_supervisor(sock_path, r)
        except BaseException:                         # noqa: BLE001
            import traceback
            traceback.print_exc()
        finally:
            os._exit(0)
    os.close(r)
    os.set_inheritable(w, True)
    return w


def run_direct(extra_env=None):
    env = dict(os.environ, **(extra_env or {}))
    os.execve(sys.executable, [sys.executable, "-I", str(APP_DIR / "main.py")] + sys.argv[1:], env)


def sandbox_pref_enabled():
    """Preferência de isolamento, lida direto do settings.json (como gpu_acceleration_enabled no
    main.py, sem precisar do Qt). Padrão: ligado. É o que o interruptor de Segurança grava; ao
    trocá-lo, o navegador sai com código 97 e o lançador o reabre, relendo esta preferência."""
    try:
        data = json.loads((DATA_DIR / "settings.json").read_text(encoding="utf-8"))
        return data.get("sandbox", True) is not False
    except Exception:                          # noqa: BLE001  (sem arquivo/ilegível: padrão ligado)
        return True


# Variáveis que passam para dentro (o resto é descartado)
ENV_KEEP = re.compile(r"^(HOME|USER|LOGNAME|LANG|LANGUAGE|LC_[A-Z_]+|TZ|PATH|TERM|"
                      r"XDG_(CURRENT_DESKTOP|SESSION_TYPE|SESSION_DESKTOP|SESSION_CLASS|ACTIVATION_TOKEN|"
                      r"DATA_HOME|CONFIG_HOME|CACHE_HOME|RUNTIME_DIR|DATA_DIRS|CONFIG_DIRS)|"
                      r"DESKTOP_SESSION|DESKTOP_STARTUP_ID|KDE_FULL_SESSION|KDE_SESSION_VERSION|KDE_SESSION_UID|"
                      r"WAYLAND_DISPLAY|DISPLAY|XAUTHORITY|XCURSOR_THEME|XCURSOR_SIZE|"
                      r"QT_QPA_PLATFORM|QT_QPA_PLATFORMTHEME|QT_STYLE_OVERRIDE|QT_QUICK_CONTROLS_STYLE|"
                      r"QT_SCALE_FACTOR|QT_SCREEN_SCALE_FACTORS|QT_AUTO_SCREEN_SCALE_FACTOR|QT_ENABLE_HIGHDPI_SCALING|"
                      r"QT_WAYLAND_[A-Z_]+|QT_IM_MODULE|QT_FORCE_STDERR_LOGGING|QT_LOGGING_RULES|"
                      r"QTWEBENGINE_CHROMIUM_FLAGS|XMODIFIERS|GTK_IM_MODULE|SDL_IM_MODULE|"
                      r"PYTHONUNBUFFERED|KONSTELA_[A-Z_]+)$")

# D-Bus permitido (o resto da sessão fica invisível).
# ATENÇÃO: --talk vale para o PROCESSO dono do nome (pelo endereço único dele, ":1.x"), não só
# para o nome. --talk só para serviços que moram num processo próprio (KWallet, portal). Nomes
# que moram em processos grandes (notificações e painel de tarefas → plasmashell; protetor de
# tela → KWin; energia → powerdevil) recebem --call: só os métodos e caminhos usados.
DBUS_RULES = [
    # (kwalletd NÃO entra: o motor isolado não fala com ele — a chave do armazém é lida fora do bwrap)
    "--talk=org.freedesktop.portal.Desktop",                       # compartilhar tela, abrir links, tema
    "--talk=org.freedesktop.portal.Documents",
    # abrir uma pasta pelo FileManager1 (o OpenDirectory do portal abre a pasta-mãe, --select)
    "--call=org.freedesktop.FileManager1=org.freedesktop.FileManager1.ShowFolders@/org/freedesktop/FileManager1",
    # notificações dos sites (plasmashell)
    "--call=org.freedesktop.Notifications=org.freedesktop.Notifications.*@/org/freedesktop/Notifications",
    "--broadcast=org.freedesktop.Notifications=org.freedesktop.Notifications.*@/org/freedesktop/Notifications",
    # não apagar a tela durante vídeo (KWin e powerdevil)
    "--call=org.freedesktop.ScreenSaver=org.freedesktop.ScreenSaver.Inhibit@/org/freedesktop/ScreenSaver",
    "--call=org.freedesktop.ScreenSaver=org.freedesktop.ScreenSaver.UnInhibit@/org/freedesktop/ScreenSaver",
    "--call=org.freedesktop.ScreenSaver=org.freedesktop.ScreenSaver.Inhibit@/ScreenSaver",
    "--call=org.freedesktop.ScreenSaver=org.freedesktop.ScreenSaver.UnInhibit@/ScreenSaver",
    "--call=org.freedesktop.PowerManagement.Inhibit=org.freedesktop.PowerManagement.Inhibit.*"
    "@/org/freedesktop/PowerManagement/Inhibit",
    # downloads no painel do Plasma (plasmashell). O Plasma atual cria o job em
    # /org/kde/notificationmanager/jobs/JobView_N; o kuiserver antigo usava /JobViewServer/JobView_N.
    # Liberamos os dois caminhos (sem o novo, update/terminate/cancelar eram bloqueados no Plasma atual).
    "--call=org.kde.JobViewServer=org.kde.JobViewServerV2.requestView@/JobViewServer",
    "--call=org.kde.JobViewServer=org.kde.JobViewV3.*@/JobViewServer/*",
    "--broadcast=org.kde.JobViewServer=org.kde.JobViewV3.*@/JobViewServer/*",
    "--call=org.kde.JobViewServer=org.kde.JobViewV3.*@/org/kde/notificationmanager/jobs/*",
    "--broadcast=org.kde.JobViewServer=org.kde.JobViewV3.*@/org/kde/notificationmanager/jobs/*",
    # KDE Connect: listar aparelhos e enviar um link (nada de SMS, comandos, arquivos…)
    "--call=org.kde.kdeconnect=org.kde.kdeconnect.daemon.devices@/modules/kdeconnect",
    "--call=org.kde.kdeconnect=org.freedesktop.DBus.Properties.Get@/modules/kdeconnect/devices/*",
    "--call=org.kde.kdeconnect=org.kde.kdeconnect.device.share.shareUrl@/modules/kdeconnect/devices/*",
    # atividades do Plasma e arquivos recentes
    "--call=org.kde.ActivityManager=org.kde.ActivityManager.Activities.CurrentActivity@/ActivityManager/Activities",
    "--call=org.kde.ActivityManager=org.kde.ActivityManager.Resources.RegisterResourceEvent@/ActivityManager/Resources",
    "--broadcast=org.kde.ActivityManager=org.kde.ActivityManager.Activities.CurrentActivityChanged"
    "@/ActivityManager/Activities",
    "--own=org.mpris.MediaPlayer2.chromium.*",                     # controles de mídia do Plasma
    "--own=org.mpris.MediaPlayer2.konstela.*",
    "--broadcast=org.freedesktop.portal.*=@/org/freedesktop/portal/*",
]


def start_dbus_proxy(proxy_sock):
    """xdg-dbus-proxy filtrando o barramento da sessão. Sai sozinho quando o Konstela fechar
    (o lado de leitura do cano é herdado pelo bwrap; ao fechar, o proxy percebe e termina)."""
    bus = os.environ.get("DBUS_SESSION_BUS_ADDRESS") or f"unix:path={RUNTIME}/bus"
    r, w = os.pipe()
    pid = os.fork()
    if pid == 0:
        try:
            os.close(r)
            os.setsid()
            os.set_inheritable(w, True)          # os.pipe() cria com close-on-exec
            null = os.open(os.devnull, os.O_RDWR)
            for fd in (0, 1, 2):
                os.dup2(null, fd)
            os.execvp("xdg-dbus-proxy", ["xdg-dbus-proxy", f"--fd={w}", bus, str(proxy_sock), "--filter"] + DBUS_RULES)
        finally:
            os._exit(127)
    os.close(w)
    ready = os.read(r, 1)               # o proxy escreve 1 byte quando está pronto
    if not ready:
        sys.exit("Konstela: o filtro de D-Bus (xdg-dbus-proxy) não iniciou.")
    return r


def bwrap_args(proxy_sock, sync_fd, extra_env=None):
    a = ["bwrap", "--unshare-all", "--share-net", "--die-with-parent", "--new-session",
         "--hostname", "konstela", "--clearenv"]

    def ro(path, dest=None):
        if Path(path).exists():
            a.extend(["--ro-bind", str(path), str(dest or path)])

    def rw(path, dest=None):
        if Path(path).exists():
            a.extend(["--bind", str(path), str(dest or path)])

    # Sistema (somente leitura)
    a += ["--ro-bind", "/usr", "/usr", "--ro-bind", "/etc", "/etc"]
    for link, target in (("/bin", "usr/bin"), ("/sbin", "usr/bin"), ("/lib", "usr/lib"), ("/lib64", "usr/lib")):
        if os.path.islink(link):
            a += ["--symlink", os.readlink(link), link]
        elif os.path.isdir(link):
            a += ["--ro-bind", link, link]
    a += ["--proc", "/proc", "--dev", "/dev", "--tmpfs", "/dev/shm", "--ro-bind", "/sys", "/sys",
          "--tmpfs", "/tmp", "--tmpfs", "/run", "--tmpfs", "/var", "--dir", "/var/tmp"]
    ro("/run/systemd/resolve")                        # DNS do systemd-resolved
    # GPU e câmeras (a permissão de câmera é decidida pelo Konstela, site a site)
    for dev in ["/dev/dri"] + [f"/dev/video{i}" for i in range(16)] + [f"/dev/media{i}" for i in range(8)]:
        if os.path.exists(dev):
            a += ["--dev-bind", dev, dev]

    # Pasta pessoal: vazia, só com o necessário
    a += ["--tmpfs", "/home", "--dir", str(HOME)]
    if not str(HOME).startswith("/home/"):
        a += ["--tmpfs", str(HOME)]
    ro(APP_DIR)
    for d in (DATA_DIR, CACHE_DIR):
        d.mkdir(parents=True, exist_ok=True)
        os.chmod(d, 0o700)
        rw(d)
    download = user_dir("DOWNLOAD", "Downloads")
    if download:
        download.mkdir(parents=True, exist_ok=True)
        rw(download)
    for key, fb in (
        ("DOCUMENTS", "Documents"),
        ("PICTURES", "Pictures"),
        ("VIDEOS", "Videos"),
        ("MUSIC", "Music"),
        ("DESKTOP", "Desktop"),
    ):
        d = user_dir(key, fb)
        if d and d.is_dir():
            rw(d)   # escrita: "Salvar como" grava aqui; downloads automáticos seguem presos ao Downloads
    for key in ("PUBLICSHARE", "TEMPLATES"):
        d = user_dir(key, None)
        if d and d.is_dir():
            ro(d)
    # Pastas mascaradas (ex.: o código-fonte do Konstela dentro de Downloads): somem lá dentro
    try:
        for line in (APP_DIR / "sandbox-mask").read_text().splitlines():
            p = Path(line.strip())
            if p.is_absolute() and p.is_dir():
                a += ["--tmpfs", str(p)]
    except OSError:
        pass
    # Aparência do Plasma, fontes e ícones (somente leitura)
    for name in ("kdeglobals", "kdedefaults", "plasmarc", "breezerc", "kcminputrc", "fontconfig", "QtProject.conf",
                 "user-dirs.dirs", "user-dirs.locale", "plasma-localerc", "mimeapps.list", "gtk-3.0", "Trolltech.conf",
                 # estilos de terceiros (o tema de cada um mora na pasta de configuração)
                 "Kvantum", "klassy", "klassyrc", "darklyrc", "lightlyrc", "oxygenrc", "qt5ct", "qt6ct"):
        ro(CONFIG_HOME / name)
    for p in (DATA_HOME / "fonts", HOME / ".fonts", HOME / ".icons", DATA_HOME / "icons", DATA_HOME / "color-schemes",
              DATA_HOME / "Kvantum", HOME / ".themes", DATA_HOME / "themes",
              DATA_HOME / "mime", CACHE_HOME / "fontconfig", HOME / ".XCompose"):
        ro(p)
    ro("/var/cache/fontconfig")
    # DRM (Widevine CDM): monta somente-leitura apenas a pasta do módulo Widevine (nunca perfis/cookies
    # de outros navegadores) para que serviços protegidos (Amazon Music, Spotify, Netflix, Prime) funcionem
    # também dentro do isolamento.
    for cdm_dir in (
        CONFIG_HOME / "chromium" / "WidevineCdm",
        CONFIG_HOME / "google-chrome" / "WidevineCdm",
        CONFIG_HOME / "BraveSoftware" / "Brave-Browser" / "WidevineCdm",
        CONFIG_HOME / "vivaldi" / "WidevineCdm",
        CONFIG_HOME / "yandex-browser" / "WidevineCdm",
        Path("/opt/google/chrome/WidevineCdm"),
        Path("/opt/brave.com/brave/WidevineCdm"),
        Path("/opt/vivaldi/WidevineCdm"),
        Path("/usr/lib/chromium/WidevineCdm"),
        Path("/usr/lib/qt6/plugins/ppapi"),
    ):
        ro(cdm_dir)

    # Sessão: Wayland/X11, som, D-Bus filtrado, socket da instância única
    a += ["--dir", str(RUNTIME), "--chmod", "0700", str(RUNTIME)]
    wl = os.environ.get("WAYLAND_DISPLAY")
    if wl:
        wl_path = Path(wl) if os.path.isabs(wl) else RUNTIME / wl
        ro(wl_path, RUNTIME / wl_path.name)
    elif os.environ.get("DISPLAY"):
        ro("/tmp/.X11-unix")
        if os.environ.get("XAUTHORITY"):
            ro(os.environ["XAUTHORITY"])
    for sock in ("pipewire-0", "pulse/native"):
        ro(RUNTIME / sock)
    # Portal de documentos (xdg-document-portal): permite ler arquivos entregues via
    # org.freedesktop.portal.FileTransfer (drag-and-drop de apps Flatpak ou portal) sem abrir o host.
    doc_portal = RUNTIME / "doc"
    if doc_portal.is_dir():
        ro(doc_portal)
    ro(CONFIG_HOME / "pulse" / "cookie")
    a += ["--ro-bind", str(proxy_sock), str(RUNTIME / "bus")]
    rw(SOCKET_DIR)

    # Ambiente
    env = {k: v for k, v in os.environ.items() if ENV_KEEP.match(k)}
    env["DBUS_SESSION_BUS_ADDRESS"] = f"unix:path={RUNTIME}/bus"
    env["XDG_RUNTIME_DIR"] = str(RUNTIME)
    # Temp do motor num caminho compartilhado com o host: a capa da mídia (mpris:artUrl) escrita pelo
    # Chromium passa a ser legível pelo Plasma, que então mostra a capa na barra de tarefas.
    env["TMPDIR"] = str(SOCKET_DIR / "tmp")
    # Tema claro/escuro ao vivo: dentro da sandbox o kdeglobals fica congelado (bind de arquivo, inode
    # preso), então o plasma-integration não vê a troca de tema. O tema de plataforma do portal segue
    # o color-scheme do sistema pelo org.freedesktop.portal.Settings (já liberado). O estilo visual
    # continua sendo org.kde.desktop (Breeze); o main.py fixa o tema de ícones para não se perder.
    # Fora da sandbox isto não é definido: o plasma-integration nativo já acompanha o tema.
    env["QT_QPA_PLATFORMTHEME"] = "xdgdesktopportal"
    env["KONSTELA_SANDBOXED"] = "1"
    env["NO_AT_BRIDGE"] = "1"
    env.update(extra_env or {})
    env["PATH"] = "/usr/local/bin:/usr/bin"
    for k, v in sorted(env.items()):
        a += ["--setenv", k, v]
    a += ["--sync-fd", str(sync_fd), "--chdir", str(HOME), "--",
          sys.executable, "-I", str(APP_DIR / "main.py")] + sys.argv[1:]
    return a


def nextcloud_hint():
    """Servidor e usuário do cliente Nextcloud deste computador (nunca senhas ou tokens), para o
    Konstela preencher o login da sincronização: lá dentro o arquivo de configuração não é visível."""
    try:
        text = (xdg("XDG_CONFIG_HOME", ".config") / "Nextcloud" / "nextcloud.cfg").read_text(encoding="utf-8", errors="replace")
    except OSError:
        return {}
    url = re.search(r"^0\\url=(https://[A-Za-z0-9.:/~_-]+)\s*$", text, re.M)
    user = re.search(r"^0\\(?:dav_user|webflow_user)=([^\n\r]{1,200})$", text, re.M)
    if not url:
        return {}
    return {"KONSTELA_NEXTCLOUD_HINT": url.group(1) + "\n" + (user.group(1).strip() if user else "")}


def make_default():
    """Fora do isolamento: torna o Konstela o navegador padrão (xdg-settings, xdg-mime, KDE)."""
    import subprocess
    desktop = "konstela.desktop"
    cmds = [["xdg-settings", "set", "default-web-browser", desktop],
            ["xdg-mime", "default", desktop, "x-scheme-handler/http", "x-scheme-handler/https", "text/html",
             "application/xhtml+xml"],
            ["kwriteconfig6", "--file", "kdeglobals", "--group", "General", "--key", "BrowserApplication", desktop]]
    ok = True
    for c in cmds:
        try:
            r = subprocess.run(c, capture_output=True, text=True, timeout=10)
            if r.returncode != 0:
                ok = False
                print(f"{c[0]}: {r.stderr.strip() or r.returncode}", file=sys.stderr)
        except (OSError, subprocess.SubprocessError) as exc:
            ok = False
            print(f"{c[0]}: {exc}", file=sys.stderr)
    print("O Konstela agora é o navegador padrão." if ok else "Não foi possível concluir (veja acima).")
    sys.exit(0 if ok else 1)


def landlock_scope():
    """Landlock com escopo (Linux 6.12+, ABI 6): nada dentro da caixa conecta a sockets Unix
    ABSTRATOS de fora (com --share-net eles continuam visíveis: X11, ICE, daemons como o do
    yandex-disk…) nem manda sinais a processos de fora. Vale para o bwrap e tudo que ele criar; o
    proxy do D-Bus, já iniciado, fica de fora. Kernel sem suporte: segue sem (devolve False)."""
    import ctypes
    import platform
    nr = {"x86_64": (444, 446), "aarch64": (444, 446)}.get(platform.machine())
    if not nr:
        return False
    libc = ctypes.CDLL(None, use_errno=True)
    libc.syscall.restype = ctypes.c_long
    abi = libc.syscall(nr[0], None, ctypes.c_size_t(0), ctypes.c_uint32(1))   # ..._CREATE_RULESET_VERSION
    if abi < 6:
        return False

    class Attr(ctypes.Structure):
        _fields_ = [("handled_access_fs", ctypes.c_uint64), ("handled_access_net", ctypes.c_uint64),
                    ("scoped", ctypes.c_uint64)]
    attr = Attr(0, 0, 0x1 | 0x2)          # SCOPE_ABSTRACT_UNIX_SOCKET | SCOPE_SIGNAL
    fd = libc.syscall(nr[0], ctypes.byref(attr), ctypes.c_size_t(ctypes.sizeof(attr)), ctypes.c_uint32(0))
    if fd < 0:
        return False
    try:
        if libc.prctl(38, 1, 0, 0, 0) != 0:                 # PR_SET_NO_NEW_PRIVS
            return False
        return libc.syscall(nr[1], ctypes.c_int(fd), ctypes.c_uint32(0)) == 0
    finally:
        os.close(fd)


def main():
    if os.environ.get("KONSTELA_SANDBOXED"):           # já está dentro (ex.: reinício)
        run_direct()
    if sys.argv[1:] == ["--tornar-padrao"]:
        make_default()
    # Já existe um Konstela aberto: só entregar o pedido (nada de conteúdo web neste processo)
    if instance_alive() or "-h" in sys.argv[1:] or "--help" in sys.argv[1:]:
        run_direct({"KONSTELA_FORWARD_ONLY": "1"})
    if os.environ.get("KONSTELA_NO_SANDBOX") == "1":
        print("Konstela: rodando SEM isolamento (KONSTELA_NO_SANDBOX=1).", file=sys.stderr)
        run_direct()
    if not sandbox_pref_enabled():
        print("Konstela: rodando SEM isolamento (desligado nas configurações de Segurança).", file=sys.stderr)
        # KONSTELA_NO_SANDBOX=1 no ambiente para o main.py rodar direto; sem isso, o guarda do
        # __main__ do main.py (que olha essa variável, não a preferência) o faria re-executar o
        # lançador, que releria a preferência e cairia aqui de novo — um laço infinito de exec.
        run_direct({"KONSTELA_NO_SANDBOX": "1"})
    missing = [p for p in ("bwrap", "xdg-dbus-proxy") if not shutil.which(p)]
    if not missing:
        enter_scope()
    if missing:
        sys.exit("Konstela: para rodar isolado, instale " + " e ".join(missing)
                 + " (pacman -S bubblewrap xdg-dbus-proxy). Para abrir sem isolamento, por sua conta: "
                 "KONSTELA_NO_SANDBOX=1 konstela")
    SOCKET_DIR.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(SOCKET_DIR, 0o700)
    # Diretório temporário do motor, compartilhado com o host no MESMO caminho (SOCKET_DIR já entra
    # na sandbox por um bind rw). O Chromium grava aqui a capa da mídia (mpris:artUrl); assim o
    # Plasma, no host, lê o arquivo e mostra a capa no controle de mídia da barra de tarefas.
    (SOCKET_DIR / "tmp").mkdir(mode=0o700, exist_ok=True)
    for old in SOCKET_DIR.glob("bus-*"):              # restos de execuções anteriores
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                s.settimeout(0.2)
                s.connect(str(old))
        except OSError:
            old.unlink(missing_ok=True)
    proxy_sock = SOCKET_DIR / f"bus-{secrets.token_hex(6)}"
    sync_fd = start_dbus_proxy(proxy_sock)
    compact_fd = start_compactor([sync_fd])
    kepler_sock = SOCKET_DIR / f"kepler-{secrets.token_hex(6)}.sock"
    keep = [sync_fd] + ([compact_fd] if compact_fd is not None else [])
    kepler_alive_fd = start_kepler_supervisor(kepler_sock, keep)
    locked = landlock_scope()
    if not locked:
        print("Konstela: kernel sem Landlock com escopo; sockets abstratos do sistema ficam alcançáveis.",
              file=sys.stderr)
    extra = dict({"KONSTELA_LANDLOCK": "1"} if locked else {}, **nextcloud_hint())
    if compact_fd is not None:
        extra["KONSTELA_COMPACT_FD"] = str(compact_fd)
    extra["KONSTELA_KEPLER_SOCK"] = str(kepler_sock)
    extra["KONSTELA_KEPLER_ALIVE_FD"] = str(kepler_alive_fd)
    if find_kepler_dir() is not None or find_antigravity_dir() is not None:
        extra["KONSTELA_KEPLER_AVAILABLE"] = "1"
    # Chave do armazém de senhas lida/criada AQUI, FORA do bwrap (onde o KWallet é acessível com a
    # identidade do próprio Konstela) e migração das entradas antigas; a chave vai por um fd herdado.
    # Assim o motor isolado NUNCA fala com o kwalletd — por isso o --talk=kwalletd saiu do DBUS_RULES.
    # 32 bytes cabem no buffer do pipe, então dá para escrever e fechar a ponta de escrita sem leitor.
    secret = ensure_store_key(DATA_DIR)
    if secret:
        sr, sw = os.pipe()
        os.write(sw, secret)
        os.close(sw)
        os.set_inheritable(sr, True)
        extra["KONSTELA_SECRET_FD"] = str(sr)
    args = bwrap_args(proxy_sock, sync_fd, extra)
    os.set_inheritable(sync_fd, True)
    try:
        os.execvp("bwrap", args)
    finally:
        try:
            proxy_sock.unlink()
        except OSError:
            pass


if __name__ == "__main__":
    main()
