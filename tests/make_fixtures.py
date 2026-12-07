# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
"""Gera tests/fixtures/vault-v1.kvault UMA VEZ. Não rode de novo: o arquivo fica congelado para
sempre, e toda versão futura do Konstela precisa continuar lendo-o (ver FORMATO-DO-COFRE.md)."""
import json, os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import main as m

PASS = "konstela-formato-1"
header, sk, pk = m.vault_new_header(PASS)
import hmac, hashlib
mac = lambda *p: hmac.new(sk, "\0".join(p).encode(), hashlib.sha256).hexdigest()[:32]
pid = mac("p", "https://exemplo.test", "ana")
data = {"seq": 7,
        "b": {mac("b", "https://kde.org/"): {"c": {"url": "https://kde.org/", "title": "KDE", "icon": ""}, "m": 1796600000},
              mac("b", "https://apagado.test/"): {"del": 1, "m": 1796600100}},
        "p": {pid: {"s": m.Passwords._seal(pk, json.dumps({"o": "https://exemplo.test", "u": "ana", "p": "senha-da-ana"}).encode(), pid),
                    "m": 1796600200}}}
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "vault-v1.kvault")
if os.path.exists(out):
    sys.exit("já existe: o arquivo é congelado")
open(out, "wb").write(m.vault_encode({"header": header}, data, sk, "backup"))
print("ok", out)
