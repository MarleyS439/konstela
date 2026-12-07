#!/bin/sh
# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
# Bateria de estresse do Konstela, numa sessão isolada (não toca no seu perfil nem no KWallet).
#   tests/estresse/rodar.sh                 todos os cenários
#   tests/estresse/rodar.sh ctrlw_inicio,zoom   só alguns
# Precisa de kwin_wayland (KWin) e dbus-run-session. Usa no máximo 1,5 GB de RAM.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/konstela-estresse.XXXXXX")
PORT=8790
mkdir -p "$TMP/data" "$TMP/config" "$TMP/cache" "$TMP/dl" "$TMP/out"
echo "XDG_DOWNLOAD_DIR=\"$TMP/dl\"" > "$TMP/config/user-dirs.dirs"

python3 -I "$HERE/servidor.py" $PORT &
SRV=$!
sleep 1

LIMIT=""
command -v systemd-run >/dev/null && LIMIT="systemd-run --user --scope -q -p MemoryMax=1500M"
env XDG_DATA_HOME="$TMP/data" XDG_CONFIG_HOME="$TMP/config" XDG_CACHE_HOME="$TMP/cache" \
    ESTRESSE_SRV="http://127.0.0.1:$PORT" QT_FORCE_STDERR_LOGGING=1 \
    timeout 900 $LIMIT dbus-run-session -- kwin_wayland --virtual --width 1200 --height 800 --exit-with-session \
    "python3 -I $HERE/estresse.py $TMP/out ${1:-}" >"$TMP/out/saida.txt" 2>"$TMP/stderr.log" </dev/null
# (sem pipe: serviços que a sessão abre herdariam a saída e prenderiam o "tee")
cat "$TMP/out/saida.txt"

# Sobras desta sessão (identificadas pelo diretório temporário, nunca pelo nome)
for p in /proc/[0-9]*; do
    grep -qz "XDG_DATA_HOME=$TMP/data" "$p/environ" 2>/dev/null && kill "${p#/proc/}" 2>/dev/null
done
kill $SRV 2>/dev/null
echo "Relatório: $TMP/out/relatorio.json"
