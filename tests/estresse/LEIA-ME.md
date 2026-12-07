# Bateria de estresse

Uso estranho, rápido e repetitivo, para achar travamentos e erros antes de quem usa o Konstela.

```sh
tests/estresse/rodar.sh                    # todos os cenários (uns 10 minutos)
tests/estresse/rodar.sh ctrlw_inicio,zoom  # só alguns
ESTRESSE_SITE=https://g1.globo.com tests/estresse/rodar.sh home_rolar_carregando
                                           # com um site pesado de verdade (precisa de internet)
```

Roda o Konstela do código-fonte numa sessão isolada (KWin virtual, pastas temporárias): não
toca no seu perfil nem no KWallet, e usa no máximo 1,5 GB de RAM. Feche outros programas
pesados antes: a disputa por memória deixa os números piores do que são.

Para cada cenário, o relatório mostra:

- o **maior travamento** da interface, em ms (acima de 100 ms já se sente);
- quantas vezes ela travou **mais de 100 ms**;
- **avisos e erros** do QML/JavaScript durante o cenário;
- se o **estado** continuou coerente (pelo menos uma aba, aba atual válida).

Os cenários ficam em `estresse.py`: cada um é uma função com `@scenario(nome, descrição)`
que usa `key()` (atalho de verdade), `typ()` (digitar), `ev()` (chamar a interface) e
`yield ms` (esperar sem travar). Para um cenário novo, basta acrescentar uma função.
