#!/usr/bin/python3 -I
# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
"""Supervisor leve fora da sandbox para conectar o painel do Konstela aos serviços de IA.

Quando o isolamento (bubblewrap) está ativo, o backend de IA (Kepler instalado ou agente
Antigravity SDK / Ollama) roda fora da caixa para acessar o Ollama local, APIs externas e
dispositivos de áudio. Este módulo:
  • lê configuração externa opcional em ~/.config/konstela/ai.json e variáveis de ambiente;
  • descobre apenas instalações padrão do Kepler (sem acoplamento a diretórios de projeto);
  • escuta num socket Unix privado dentro de SOCKET_DIR (sob demanda, sem iniciar até ser usado);
  • degrada de forma graciosa quando nenhum backend de IA está instalado/ativo.
"""

from __future__ import annotations

import importlib.util
import json
import os
import re
import select
import shutil
import socket
import subprocess
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional

APP_DIR = Path(__file__).resolve().parents[2]
_AI_DIR = Path(__file__).resolve().parent


def _data_home() -> Path:
    val = os.environ.get("XDG_DATA_HOME")
    return Path(val) if val and os.path.isabs(val) else Path.home() / ".local" / "share"


def _config_home() -> Path:
    val = os.environ.get("XDG_CONFIG_HOME")
    return Path(val) if val and os.path.isabs(val) else Path.home() / ".config"


def ai_config_path() -> Path:
    """Caminho do arquivo opcional de configuração externa de IA (~/.config/konstela/ai.json)."""
    override = os.environ.get("KONSTELA_AI_CONFIG", "").strip()
    if override:
        return Path(override).expanduser()
    return _config_home() / "konstela" / "ai.json"


def load_ai_config() -> Dict[str, Any]:
    """Carrega ~/.config/konstela/ai.json se existir; retorna {} caso contrário."""
    try:
        raw = ai_config_path().read_text(encoding="utf-8")
        data = json.loads(raw)
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError, TypeError):
        return {}


def _candidate_kepler_dirs() -> List[Path]:
    """Diretórios padrão de instalação do Kepler (nunca diretórios pessoais de código-fonte)."""
    dirs: List[Path] = []
    env_dir = os.environ.get("KONSTELA_KEPLER_DIR", "").strip()
    if env_dir:
        dirs.append(Path(env_dir).expanduser())

    cfg_dir = str(load_ai_config().get("kepler_dir") or "").strip()
    if cfg_dir:
        dirs.append(Path(cfg_dir).expanduser())

    dirs.append(_data_home() / "kepler")
    dirs.append(Path("/usr/local/share/kepler"))
    dirs.append(Path("/usr/share/kepler"))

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


def find_antigravity_python(repo_dir: Optional[Path] = None) -> Optional[Path]:
    """Localiza o interpretador Python com o Antigravity SDK instalado."""
    candidates: List[Path] = []
    env_py = os.environ.get("KONSTELA_ANTIGRAVITY_PYTHON", "").strip()
    if env_py:
        candidates.append(Path(env_py).expanduser())

    cfg_py = str(load_ai_config().get("antigravity_python") or "").strip()
    if cfg_py:
        candidates.append(Path(cfg_py).expanduser())

    candidates.append(_data_home() / "konstela" / "antigravity-venv" / "bin" / "python")
    base = repo_dir or APP_DIR
    candidates.append(base / ".venv-antigravity" / "bin" / "python")

    for py in candidates:
        if py.is_file() and os.access(py, os.X_OK):
            return py

    if importlib.util.find_spec("google.antigravity") is not None:
        return Path(sys.executable)
    return None


def find_antigravity_dir() -> Optional[Path]:
    """Encontra a raiz do Konstela quando o agente Antigravity SDK está disponível."""
    agent = _AI_DIR / "antigravity_agent.py"
    if agent.is_file() and find_antigravity_python(APP_DIR) is not None:
        return APP_DIR
    return None


def antigravity_command(repo_dir: Optional[Path] = None) -> List[str]:
    """Comando para iniciar o agente Antigravity SDK no protocolo JSON do Konstela."""
    base = repo_dir or APP_DIR
    agent = base / "konstela" / "ai" / "antigravity_agent.py"
    if not agent.is_file():
        agent = _AI_DIR / "antigravity_agent.py"
    py = find_antigravity_python(base) or (base / ".venv-antigravity" / "bin" / "python")
    return [str(py), str(agent)]


def find_kepler_install_dir() -> Optional[Path]:
    """Encontra uma instalação padrão do Kepler (ignora o seletor de motor Antigravity)."""
    seen = set()
    for d in _candidate_kepler_dirs():
        try:
            key = str(d.resolve())
        except OSError:
            key = str(d)
        if key in seen:
            continue
        seen.add(key)
        if (d / "main.py").is_file() and (
            (d / ".venv" / "bin" / "python").is_file() or (d / "run.sh").is_file()
        ):
            return d
    return None


def _configured_kepler_command() -> Optional[List[str]]:
    raw = load_ai_config().get("kepler_command")
    if isinstance(raw, list) and raw and all(isinstance(x, str) and x.strip() for x in raw):
        return [str(x) for x in raw]
    return None


def find_kepler_dir() -> Optional[Path]:
    """Encontra o diretório de execução do backend de IA ativo (Antigravity ou fallback para Kepler)."""
    if antigravity_enabled():
        ag_dir = find_antigravity_dir()
        if ag_dir is not None:
            return ag_dir
    installed = find_kepler_install_dir()
    if installed is not None:
        return installed
    if _configured_kepler_command() is not None:
        return APP_DIR
    exe = shutil.which("kepler")
    if exe:
        return Path(exe).resolve().parent
    return None


def kepler_command(kepler_dir: Path) -> List[str]:
    """Comando para iniciar o motor JSON do Kepler (ou Antigravity SDK quando disponível)."""
    if antigravity_enabled():
        ag_dir = find_antigravity_dir()
        if ag_dir is not None and kepler_dir == ag_dir:
            return antigravity_command(kepler_dir)
    custom = _configured_kepler_command()
    if custom is not None:
        return custom
    run_sh = kepler_dir / "run.sh"
    if run_sh.is_file():
        return ["/bin/bash", str(run_sh), "--bridge", "--konstela"]
    main_py = kepler_dir / "main.py"
    if main_py.is_file():
        venv_py = kepler_dir / ".venv" / "bin" / "python"
        py = str(venv_py) if venv_py.is_file() else sys.executable
        return [py, str(main_py), "--bridge", "--konstela"]
    exe = shutil.which("kepler")
    if exe:
        return [exe, "--bridge", "--konstela"]
    return [sys.executable, str(main_py), "--bridge", "--konstela"]


def _proxy_session(conn: socket.socket, alive_fd: int, kepler_dir: Path) -> None:
    cmd = kepler_command(kepler_dir)
    try:
        proc = subprocess.Popen(
            cmd,
            cwd=str(kepler_dir),
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=sys.stderr,
            bufsize=0,
            start_new_session=True,
        )
    except OSError as exc:
        msg = json.dumps({
            "type": "error",
            "message": f"Não foi possível iniciar o serviço de IA: {exc}",
        }, ensure_ascii=False) + "\n"
        try:
            conn.sendall(msg.encode("utf-8"))
        except OSError:
            pass
        return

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
    """Escuta por conexões do Konstela e inicia o backend de IA sob demanda até alive_fd fechar."""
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
                            "message": (
                                "Nenhum assistente de IA disponível. Instale o Kepler em "
                                "~/.local/share/kepler ou configure ~/.config/konstela/ai.json."
                            ),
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
