# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
"""Compatibilidade do formato do cofre e dos backups (FORMATO-DO-COFRE.md).
Os arquivos em tests/fixtures são congelados: se este teste falhar, a mudança quebrou backups
de quem já usa o Konstela. Corrija o código, nunca o arquivo."""
import json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
import main as m


def fixture(name):
    return open(os.path.join(HERE, "fixtures", name), "rb").read()


def check(cond, msg):
    if not cond:
        sys.exit("FALHOU: " + msg)
    print("ok:", msg)


# 1. Formato 1, congelado
doc = m.vault_parse(fixture("vault-v1.kvault"))
check(doc["format"] == "konstela-vault" and doc["version"] == 1, "formato 1 é reconhecido")
sk, pk = m.vault_unlock(doc["header"], "konstela-formato-1")
data = m.vault_decrypt(doc, sk)
check(data["seq"] == 7, "seq lido")
urls = sorted(v["c"]["url"] for v in data["b"].values() if not v.get("del"))
check(urls == ["https://kde.org/"], "favoritos lidos")
check(sum(1 for v in data["b"].values() if v.get("del")) == 1, "lápide lida")
(pid, item), = data["p"].items()
cred = json.loads(m.Passwords._open(pk, item["s"], pid))
check(cred == {"o": "https://exemplo.test", "u": "ana", "p": "senha-da-ana"}, "senha decifrada")
try:
    m.vault_unlock(doc["header"], "senha-errada")
    check(False, "senha errada recusada")
except m.VaultError:
    check(True, "senha errada recusada")

# 2. Formato antigo (1.0.2–1.0.7), sem número de formato
old = m.vault_parse(fixture("vault-legacy-1.0.7.json"))
check(old["version"] == 0, "formato antigo reconhecido como versão 0")
osk, _ = m.vault_unlock(old["header"], "cofre-secreto-123")
check(m.vault_decrypt(old, osk)["seq"] == 3, "formato antigo decifrado")

# 3. Campos desconhecidos sobrevivem a ler e regravar
doc2 = dict(doc, futuro={"x": 1})
data2 = dict(data, h={"historico": True})
again = m.vault_parse(m.vault_encode(doc2, data2, sk))
check(again.get("futuro") == {"x": 1}, "campo desconhecido do envelope preservado")
check(m.vault_decrypt(again, sk).get("h") == {"historico": True}, "coleção desconhecida preservada")

# 4. Versão mais nova: recusada (só leitura), nunca mal interpretada
newer = json.loads(fixture("vault-v1.kvault")); newer["version"] = m.VAULT_VERSION + 1
try:
    m.vault_parse(json.dumps(newer).encode())
    check(False, "versão futura recusada")
except m.VaultTooNew:
    check(True, "versão futura recusada")
print("Formato do cofre: tudo compatível")
