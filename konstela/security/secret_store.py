#!/usr/bin/python3 -I
# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
"""Armazém de segredos local do Konstela, cifrado com uma chave de 32 bytes guardada no KWallet.

Por que isto existe: o acesso ao kwalletd é por D-Bus (--talk) e o KWallet NÃO isola por aplicativo,
então um motor web comprometido alcançaria segredos de OUTROS programas pelo barramento. A solução:

  • Uma chave aleatória (konstela-store-key) fica no KWallet — é o ÚNICO segredo que resta lá.
  • Ela é lida/criada FORA do sandbox (no sandbox.py, antes do bwrap, ou no modo sem isolamento) e
    passada ao processo de dentro por um fd herdado. O motor isolado NUNCA fala com o kwalletd.
  • Com essa chave, o Konstela guarda tudo (blobs de senha, senha de app do Nextcloud, SK, PK) num
    arquivo local cifrado (secrets.kdb, AES-256-GCM). Assim o --talk=kwalletd pode sair do sandbox.

Optou-se pelo KWallet (e não pelo portal org.freedesktop.portal.Secret) porque, para um app NÃO
flatpak, a chave do portal varia com o contexto de lançamento (escopo systemd/app-id): abrir pelo
menu, pelo terminal ou pelo KRunner daria chaves diferentes e o arquivo não decifraria. A entrada do
KWallet é estável.

SecretStore apresenta DE PROPÓSITO a mesma interface que o código usava sobre o objeto do KWallet
(networkWallet/open/hasFolder/createFolder/entryList/readPassword/writePassword/removeEntry), então o
resto do código não muda — só troca o objeto de backend. Tudo roda na mesma thread única (a do
"kwallet" em Passwords), então não há concorrência sobre o arquivo.
"""
import base64
import hashlib
import json
import os
from pathlib import Path

_KW_NAME = "org.kde.kwalletd6"
_KW_PATH = "/modules/kwalletd6"
_KW_IFACE = "org.kde.KWallet"
APP = "konstela"
FOLDER = "Konstela"
KEY_ENTRY = "konstela-store-key"
_STORE_AAD = b"konstela-secretstore"
_MAGIC = b"KSEC1\n"


def _kwallet():
    """(interface do KWallet, handle) já com a pasta criada, ou (None, None). Só FORA do sandbox."""
    import dbus
    bus = dbus.SessionBus()
    kw = dbus.Interface(bus.get_object(_KW_NAME, _KW_PATH), _KW_IFACE)
    h = int(kw.open(kw.networkWallet(), dbus.Int64(0), APP, timeout=300))
    if h < 0:
        return None, None
    if not kw.hasFolder(h, FOLDER, APP):
        kw.createFolder(h, FOLDER, APP)
    return kw, h


def ensure_store_key(data_dir):
    """Lê (ou cria) a chave de 32 bytes do armazém, guardada no KWallet, e migra as entradas antigas
    do KWallet para o secrets.kdb (uma vez). Roda FORA do sandbox (sandbox.py, antes do bwrap) ou no
    modo sem isolamento. Devolve a chave (bytes) ou None (ex.: KWallet indisponível/recusado)."""
    try:
        import dbus  # noqa: F401
    except ImportError:
        return None
    try:
        kw, h = _kwallet()
    except Exception:                          # noqa: BLE001 — KWallet travado/recusado: sem chave
        return None
    if kw is None:
        return None
    key = None
    try:
        cur = str(kw.readPassword(h, FOLDER, KEY_ENTRY, APP) or "")
        if cur:
            raw = base64.b64decode(cur)
            if len(raw) == 32:
                key = raw
        if key is None:
            key = os.urandom(32)
            kw.writePassword(h, FOLDER, KEY_ENTRY, base64.b64encode(key).decode(), APP)
    except Exception:                          # noqa: BLE001
        return None
    # Migração/consistência: abre o armazém com a chave; se não decifrar (arquivo de uma chave antiga,
    # ex.: do portal) recomeça. Se ficar vazio e o KWallet tiver entradas, copia-as (uma vez).
    try:
        path = Path(data_dir) / "secrets.kdb"
        try:
            store = SecretStore(path, key)
        except Exception:                      # noqa: BLE001 — chave incompatível/arquivo corrompido
            try:
                path.unlink()
            except OSError:
                pass
            store = SecretStore(path, key)
        if store.is_empty():
            _migrate_kwallet_into(kw, h, store)
    except Exception:                          # noqa: BLE001 — migração best-effort; a chave já serve
        pass
    return key


def _migrate_kwallet_into(kw, h, store):
    """Copia a pasta do KWallet (menos a própria chave do armazém) para o secrets.kdb, tudo-ou-nada."""
    entries = [str(k) for k in kw.entryList(h, FOLDER, APP) if str(k) != KEY_ENTRY]
    if not entries:
        return
    pairs = [(k, str(kw.readPassword(h, FOLDER, k, APP) or "")) for k in entries]  # lê tudo antes
    for k, v in pairs:
        store.writePassword(0, FOLDER, k, v, APP)


def read_secret_fd(fd):
    """Lê a chave de um fd herdado (passado pelo sandbox.py). Devolve bytes ou None."""
    try:
        data = b""
        while True:
            chunk = os.read(fd, 4096)
            if not chunk:
                break
            data += chunk
        return data or None
    except OSError:
        return None
    finally:
        try:
            os.close(fd)
        except OSError:
            pass


class SecretStore:
    """Backend local cifrado com a MESMA interface do KWallet usada pelo Konstela."""

    def __init__(self, path, secret):
        self._path = Path(path)
        # Chave AES de 32 bytes derivada da chave do armazém (já de alta entropia): SHA-256 com rótulo.
        self._key = hashlib.sha256(b"konstela-secretstore-v1\x00" + bytes(secret)).digest()
        self._data = {}                  # {pasta: {entrada: valor}}
        self._load()

    # ---- arquivo cifrado
    def _load(self):
        try:
            raw = self._path.read_bytes()
        except OSError:
            self._data = {}
            return
        if not raw.startswith(_MAGIC):
            raise ValueError("arquivo de segredos irreconhecível")
        from cryptography.hazmat.primitives.ciphers.aead import AESGCM
        body = raw[len(_MAGIC):]
        plain = AESGCM(self._key).decrypt(body[:12], body[12:], _STORE_AAD)
        self._data = json.loads(plain.decode("utf-8"))

    def _flush(self):
        from cryptography.hazmat.primitives.ciphers.aead import AESGCM
        nonce = os.urandom(12)
        ct = AESGCM(self._key).encrypt(nonce, json.dumps(self._data).encode("utf-8"), _STORE_AAD)
        tmp = self._path.with_name(self._path.name + ".tmp")
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o600)
        with os.fdopen(fd, "wb") as f:
            f.write(_MAGIC + nonce + ct)
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp, 0o600)
        os.replace(tmp, self._path)

    def is_empty(self):
        return not any(self._data.values())

    # ---- interface "KWallet" (handle e appid são ignorados; valores iguais aos do kwalletd)
    def networkWallet(self):
        return "konstela-portal"

    def open(self, wallet, winid, appid, timeout=0):
        return 0

    def hasFolder(self, h, folder, appid):
        return folder in self._data

    def createFolder(self, h, folder, appid):
        if folder not in self._data:
            self._data[folder] = {}
            self._flush()
        return True

    def entryList(self, h, folder, appid):
        return list(self._data.get(folder, {}).keys())

    def readPassword(self, h, folder, key, appid):
        return self._data.get(folder, {}).get(key, "")

    def writePassword(self, h, folder, key, value, appid):
        self._data.setdefault(folder, {})[key] = value
        self._flush()
        return 0

    def removeEntry(self, h, folder, key, appid):
        if self._data.get(folder, {}).pop(key, None) is not None:
            self._flush()
        return 0
