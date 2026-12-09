#!/usr/bin/python3 -I
# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
"""Armazém de segredos local do Konstela, cifrado com uma chave específica do aplicativo vinda do
portal org.freedesktop.portal.Secret. Substitui o KWallet como LUGAR onde ficam guardados:

  • os blobs de senha (já cifrados pela senha mestra — aqui ganham só uma camada a mais de repouso),
  • a senha de aplicativo do Nextcloud e a SK do cofre (que precisam estar disponíveis sem a senha
    mestra, então antes ficavam em claro no KWallet).

Por que isto existe: o acesso ao kwalletd é por D-Bus (--talk) e o KWallet não isola por app, então
um motor comprometido alcançaria segredos de OUTROS programas pelo barramento. Guardando os nossos
segredos num arquivo cifrado com a chave do portal (que NÃO exige falar com o kwalletd), podemos
remover o --talk=kwalletd do sandbox.

Apresenta DE PROPÓSITO a mesma interface que o código usava sobre o objeto do KWallet
(networkWallet/open/hasFolder/createFolder/entryList/readPassword/writePassword/removeEntry), para
que o resto do código não mude — só troca o objeto de backend. Todas as chamadas rodam na mesma
thread única (a do "kwallet" em Passwords), então não há concorrência sobre o arquivo.
"""
import hashlib
import json
import os
import select
from pathlib import Path

PORTAL_NAME = "org.freedesktop.portal.Desktop"
PORTAL_PATH = "/org/freedesktop/portal/desktop"
_STORE_AAD = b"konstela-secretstore"
_MAGIC = b"KSEC1\n"


def retrieve_portal_secret(timeout=20.0):
    """Chave específica do app via org.freedesktop.portal.Secret.RetrieveSecret: o portal escreve o
    segredo num pipe e fecha a ponta de escrita. Devolve bytes, ou None se indisponível/erro.

    Feito para rodar FORA do sandbox (no sandbox.py, antes do bwrap): ali o portal vê o próprio
    Konstela como chamador. Dentro do sandbox o D-Bus passa pelo xdg-dbus-proxy, que confundiria a
    identidade; por isso o segredo é recuperado aqui e passado ao processo de dentro por um fd.
    """
    try:
        import dbus
    except ImportError:
        return None
    r = w = None
    try:
        bus = dbus.SessionBus()
        portal = dbus.Interface(bus.get_object(PORTAL_NAME, PORTAL_PATH), "org.freedesktop.portal.Secret")
        r, w = os.pipe()
        portal.RetrieveSecret(dbus.types.UnixFd(w), {"handle_token": dbus.String("konstela")})
        os.close(w)                      # nossa cópia da ponta de escrita: o read vê EOF ao terminar
        w = None
        data = b""
        while True:
            ready, _, _ = select.select([r], [], [], timeout)
            if not ready:
                break                    # portal não respondeu a tempo
            chunk = os.read(r, 4096)
            if not chunk:
                break                    # EOF: terminou
            data += chunk
        return data or None
    except Exception:                    # noqa: BLE001 — qualquer falha vira "indisponível" (fallback)
        return None
    finally:
        for fd in (w, r):
            if fd is not None:
                try:
                    os.close(fd)
                except OSError:
                    pass


def read_secret_fd(fd):
    """Lê o segredo de um fd herdado (passado pelo sandbox.py). Devolve bytes ou None."""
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
        # Chave AES de 32 bytes derivada do segredo do portal (já de alta entropia): SHA-256 com
        # rótulo de domínio. HKDF seria equivalente aqui; mantém sem dependência extra.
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
