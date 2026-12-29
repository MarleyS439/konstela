#!/usr/bin/python3 -I
# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
"""Supervisor leve fora da sandbox para conectar o painel do Konstela ao Kepler.

Quando o isolamento (bubblewrap) está ativo, o Kepler não pode rodar dentro da caixa porque
precisa de acesso ao Ollama, às configurações próprias e às ferramentas locais. Este módulo:
  • descobre a instalação local do Kepler sem caminhos pessoais fixos;
  • escuta num socket Unix privado dentro de SOCKET_DIR (sem iniciar o Kepler até ser usado);
  • quando o usuário ativa e abre o painel, inicia `main.py --bridge --konstela` e repassa
    mensagens JSON linha a linha;
  • encerra o processo do Kepler quando o painel desconecta ou o navegador fecha.
"""

import json
import os
import re
import select
import shutil
import socket
import subprocess
import sys
from pathlib import Path
from typing import List, Optional, Tuple


def _data_home() -> Path:
    val = os.environ.get("XDG_DATA_HOME")
    return Path(val) if val and os.path.isabs(val) else Path.home() / ".local" / "share"


def _candidate_dirs() -> List[Path]:
    dirs: List[Path] = []
    env_dir = os.environ.get("KONSTELA_KEPLER_DIR")
    if env_dir:
        dirs.append(Path(env_dir))
    dirs.append(_data_home() / "kepler")

    exe = shutil.which("kepler") or shutil.which("kp")
    if exe:
        p = Path(exe)
        try:
            resolved = p.resolve()
            if resolved.name == "run.sh":
                dirs.append(resolved.parent)
            elif p.is_file() and p.stat().st_size < 4096:
                text = p.read_text(encoding="utf-8", errors="ignore")
                m = re.search(r"exec\s+([^\s\"']+/run\.sh)", text)
                if m:
                    target = m.group(1).replace("$HOME", str(Path.home()))
                    dirs.append(Path(target).parent)
        except OSError:
            pass

    dirs.append(Path.home() / "Projetos" / "kepler")
    return dirs


def _read_configured_engine() -> str:
    """Lê o motor escolhido em settings.json do Konstela ('kepler' ou 'antigravity')."""
    settings_path = _data_home() / "konstela" / "settings.json"
    try:
        data = json.loads(settings_path.read_text(encoding="utf-8"))
        val = str(data.get("keplerEngine") or "").strip().lower()
        if val in ("kepler", "antigravity"):
            return val
    except (OSError, ValueError, TypeError):
        pass
    return "kepler"


def antigravity_enabled() -> bool:
    """Indica se o motor Antigravity SDK está ativo (via env ou settings.json)."""
    raw = os.environ.get("KONSTELA_ANTIGRAVITY", "").strip().lower()
    if raw in ("1", "true", "yes", "on"):
        return True
    if raw in ("0", "false", "no", "off"):
        return False
    return _read_configured_engine() == "antigravity"


def find_antigravity_dir() -> Optional[Path]:
    """Encontra o diretório do agente Antigravity SDK local ao repositório do Konstela."""
    here = Path(__file__).resolve().parent
    agent = here / "antigravity_agent.py"
    venv_py = here / ".venv-antigravity" / "bin" / "python"
    if agent.is_file() and venv_py.is_file():
        return here
    return None


def antigravity_command(repo_dir: Path) -> List[str]:
    """Comando para iniciar o agente Antigravity SDK no protocolo JSON do Konstela."""
    py = repo_dir / ".venv-antigravity" / "bin" / "python"
    return [str(py), str(repo_dir / "antigravity_agent.py")]


def find_kepler_dir() -> Optional[Path]:
    """Encontra o diretório de instalação do Kepler (ou do agente Antigravity em modo de teste)."""
    if antigravity_enabled():
        return find_antigravity_dir()
    seen = set()
    for d in _candidate_dirs():
        try:
            key = str(d.resolve())
        except OSError:
            key = str(d)
        if key in seen:
            continue
        seen.add(key)
        if (d / "main.py").is_file() and ((d / ".venv" / "bin" / "python").is_file() or (d / "run.sh").is_file()):
            return d
    return None


def kepler_command(kepler_dir: Path) -> List[str]:
    """Comando para iniciar o motor JSON do Kepler (ou Antigravity SDK em modo de teste)."""
    if antigravity_enabled():
        return antigravity_command(kepler_dir)
    run_sh = kepler_dir / "run.sh"
    if run_sh.is_file():
        return ["/bin/bash", str(run_sh), "--bridge", "--konstela"]
    venv_py = kepler_dir / ".venv" / "bin" / "python"
    py = str(venv_py) if venv_py.is_file() else sys.executable
    return [py, str(kepler_dir / "main.py"), "--bridge", "--konstela"]


def _proxy_session(conn: socket.socket, alive_fd: int, kepler_dir: Path) -> None:
    cmd = kepler_command(kepler_dir)
    proc = subprocess.Popen(
        cmd,
        cwd=str(kepler_dir),
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=sys.stderr,
        bufsize=0,
        start_new_session=True,
    )
    assert proc.stdin is not None and proc.stdout is not None
    c_fd = conn.fileno()
    p_in = proc.stdin.fileno()
    p_out = proc.stdout.fileno()
    os.set_blocking(c_fd, False)
    os.set_blocking(p_in, False)
    os.set_blocking(p_out, False)

    to_proc = bytearray()
    to_sock = bytearray()
    sock_eof = False
    proc_eof = False

    try:
        while True:
            rlist = [alive_fd]
            if not sock_eof:
                rlist.append(c_fd)
            if not proc_eof:
                rlist.append(p_out)
            wlist = []
            if to_proc and not sock_eof:
                wlist.append(proc.stdin.fileno())
            if to_sock and not proc_eof:
                wlist.append(c_fd)

            if len(rlist) <= 1 and not wlist:
                break

            readable, writable, _ = select.select(rlist, wlist, [], 0.5)
            if alive_fd in readable:
                if not os.read(alive_fd, 64):
                    break

            if c_fd in readable:
                try:
                    chunk = os.read(c_fd, 65536)
                except BlockingIOError:
                    chunk = b""
                except OSError:
                    chunk = b""
                    sock_eof = True
                if not chunk and c_fd in readable:
                    sock_eof = True
                elif chunk:
                    to_proc.extend(chunk)

            if p_out in readable:
                try:
                    chunk = os.read(p_out, 65536)
                except BlockingIOError:
                    chunk = b""
                except OSError:
                    chunk = b""
                    proc_eof = True
                if not chunk and p_out in readable:
                    proc_eof = True
                elif chunk:
                    to_sock.extend(chunk)

            if p_in in writable and to_proc:
                try:
                    written = os.write(p_in, to_proc)
                    del to_proc[:written]
                except BlockingIOError:
                    pass
                except OSError:
                    break

            if c_fd in writable and to_sock:
                try:
                    written = os.write(c_fd, to_sock)
                    del to_sock[:written]
                except BlockingIOError:
                    pass
                except OSError:
                    break

            if sock_eof and not to_proc:
                break
            if proc_eof and not to_sock:
                break
            if proc.poll() is not None and proc_eof and not to_sock:
                break
    finally:
        try:
            proc.stdin.close()
        except OSError:
            pass
        try:
            proc.stdout.close()
        except OSError:
            pass
        if proc.poll() is None:
            try:
                proc.wait(timeout=2.5)
            except subprocess.TimeoutExpired:
                proc.terminate()
                try:
                    proc.wait(timeout=1.5)
                except subprocess.TimeoutExpired:
                    proc.kill()


def run_supervisor(sock_path: Path, alive_fd: int) -> None:
    """Escuta por conexões do Konstela e inicia o Kepler sob demanda até alive_fd fechar."""
    sock_path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    sock_path.unlink(missing_ok=True)
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        srv.bind(str(sock_path))
        os.chmod(sock_path, 0o600)
        srv.listen(2)
        while True:
            readable, _, _ = select.select([srv, alive_fd], [], [], 2.0)
            if alive_fd in readable:
                if not os.read(alive_fd, 64):
                    break
            if srv in readable:
                conn, _ = srv.accept()
                try:
                    kepler_dir = find_kepler_dir()
                    if not kepler_dir:
                        msg = json.dumps({
                            "type": "error",
                            "message": "Kepler não encontrado neste computador. Instale o Kepler primeiro.",
                        }, ensure_ascii=False) + "\n"
                        conn.sendall(msg.encode("utf-8"))
                        continue
                    _proxy_session(conn, alive_fd, kepler_dir)
                finally:
                    try:
                        conn.close()
                    except OSError:
                        pass
    finally:
        try:
            srv.close()
        except OSError:
            pass
        sock_path.unlink(missing_ok=True)
