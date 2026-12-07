# Formato do cofre e dos backups do Konstela

Esta especificação vale a partir do Konstela 1.0.8. O cofre de sincronização e os backups usam o
mesmo arquivo, chamado aqui de **formato 1**. O objetivo é que um backup feito hoje continue sendo
restaurável pelas próximas versões, e que versões diferentes do Konstela em computadores
diferentes convivam sem estragar os dados umas das outras.

## Onde ficam

Na conta do Nextcloud, pasta `Konstela/`:

| Arquivo | O que é |
|---|---|
| `vault.kvault` | O cofre sincronizado (`"kind": "vault"`). |
| `backups/backup-AAAA-MM-DD.kvault` | Um backup por dia (`"kind": "backup"`). Os 7 mais recentes ficam guardados. |

Os nomes e a extensão `.kvault` são permanentes.

## Envelope (texto JSON em UTF-8)

```json
{
 "format": "konstela-vault",
 "version": 1,
 "kind": "backup",
 "app": "Konstela 1.0.8",
 "written": "2026-12-06T21:09:00Z",
 "header": {
  "kdf": "scrypt", "n": 131072, "r": 8, "p": 1,
  "salt": "<16+ bytes em Base64>",
  "keys": "<chaves seladas em Base64>"
 },
 "data": "<conteúdo selado em Base64>"
}
```

- `format` é sempre `"konstela-vault"`. `version` é um inteiro.
- `kind`, `app` e `written` servem só de informação e não mudam a leitura.
- **Selado** quer dizer AES-256-GCM, gravado em Base64 como `nonce de 12 bytes || texto cifrado || tag`.
- `header.keys`: o texto `{"sk": "<Base64>", "pk": "<Base64>"}` selado com
  `scrypt(senha do cofre, salt, n, r, p, 32 bytes)`, com AAD `"konstela-vault-keys"`.
  O formato 1 aceita n de 2^15 a 2^18 (potência de 2), r = 8 e p de 1 a 4.
- `data`: o conteúdo (ver abaixo) selado com a chave **SK**, com AAD `"konstela-vault"`.

## Conteúdo (o JSON dentro de `data`)

```json
{
 "seq": 12,
 "b": { "<id>": { "c": { "url": "…", "title": "…", "icon": "…" }, "m": 1796600000 } },
 "p": { "<id>": { "s": "<senha selada>", "m": 1796600000 } }
}
```

- `seq` sobe a cada gravação. Um computador recusa um cofre com `seq` menor que o último que viu
  (proteção contra reversão).
- `b` são os favoritos e `p` as senhas. `m` é o horário da última mudança (epoch, em segundos).
  Um item apagado vira lápide, `{"del": 1, "m": …}`, e é guardado por 90 dias.
- Os ids são `HMAC-SHA256(SK, partes)`, truncado em 32 caracteres hexadecimais. Para favoritos, as
  partes são `"b" \0 url`; para senhas, `"p" \0 origem \0 usuário`.
- `s` é `{"o": origem, "u": usuário, "p": senha}` selado com a chave **PK**, usando o próprio id
  como AAD.

## Regras de compatibilidade

1. **Acrescentar não muda a versão.** Campos novos no envelope, no conteúdo ou nos itens, e
   coleções novas ao lado de `b` e `p` (por exemplo, `"h"` para histórico), continuam no formato 1.
2. **Quem lê ignora o que não conhece e preserva ao regravar.** Um campo desconhecido nunca é
   apagado. Um item que não mudou é regravado exatamente como veio. Um item alterado mantém os
   campos desconhecidos que já tinha.
3. **`version` só sobe numa mudança incompatível**, como outro algoritmo de cifra, outro KDF ou
   outra forma de calcular os ids.
4. **Versão maior que a conhecida: só leitura.** Nada é gravado e o usuário é avisado para
   atualizar o Konstela.
5. **Versão menor: migrada.** É lida e regravada na versão atual. A versão 0 é o formato sem
   `format` (`vault.json`, Konstela 1.0.2 a 1.0.7). Ela é convertida na primeira sincronização, e
   `vault.json` e os backups `vault-*.json` são apagados.
6. **Os arquivos de referência são congelados.** `tests/fixtures/vault-v1.kvault` (senha
   `konstela-formato-1`) e `tests/fixtures/vault-legacy-1.0.7.json` (senha `cofre-secreto-123`)
   nunca mudam. O CI roda `tests/test_vault_format.py`, e toda versão futura precisa abri-los.

## Restaurar

Configurações → Conta e sincronização → Backups → Restaurar. Favoritos e senhas voltam a ser os
do backup, neste computador e no cofre; os outros computadores recebem na próxima sincronização.
Antes de restaurar, o estado atual é gravado como o backup de hoje. Só um backup do mesmo cofre
(mesma SK) pode ser restaurado.
