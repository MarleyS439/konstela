#!/usr/bin/env bash
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
#
# Konstela installer: installs the browser for the current user only (no sudo):
#   • app in ~/.local/share/konstela-app (a copy, so the code never runs from Downloads)
#   • menu entry and icon (Kickoff and KRunner find it), "konstela" command in ~/.local/bin
#   • KRunner plugin: bookmarks, history, open tabs, addresses and "ks: term"
#
#   From the repository (installs the latest release):
#     curl -fsSL https://raw.githubusercontent.com/MarleyS439/konstela/main/install.sh | bash
#   From a local copy of the source code:
#     ./install.sh
#
# Options:
#   --ref REF      release tag or branch to install when downloading (default: latest release)
#   --uninstall    remove the app installed by this script (your bookmarks, history,
#                  passwords and settings in ~/.local/share/konstela are kept)
#   --help, -h     show this help
# On Arch Linux and derivatives, the package from the releases page is the recommended way.
set -euo pipefail

REPO="MarleyS439/konstela"
REF=""
ACTION="install"

if [ -t 2 ]; then
  C_BLUE=$'\033[1;34m' C_YELLOW=$'\033[1;33m' C_RED=$'\033[1;31m' C_OFF=$'\033[0m'
else
  C_BLUE="" C_YELLOW="" C_RED="" C_OFF=""
fi
say() { printf '%s==>%s %s\n' "$C_BLUE" "$C_OFF" "$*"; }
warn() { printf '%swarning:%s %s\n' "$C_YELLOW" "$C_OFF" "$*" >&2; }
die() {
  printf '%serror:%s %s\n' "$C_RED" "$C_OFF" "$*" >&2
  exit 1
}

while [ $# -gt 0 ]; do
  case "$1" in
  --ref)
    [ $# -ge 2 ] || die "--ref needs a value"
    REF="$2"
    shift 2
    ;;
  --uninstall)
    ACTION="uninstall"
    shift
    ;;
  --help | -h)
    sed -n '3,20p' "$0" 2>/dev/null | sed 's/^# \{0,1\}//'
    exit 0
    ;;
  *) die "unknown option: $1 (see --help)" ;;
  esac
done

DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
DIR="$DATA/konstela-app"
APPS="$DATA/applications"
ICONS_ROOT="$DATA/icons"
ICON_HICOLOR="$ICONS_ROOT/hicolor/scalable/apps"
ICON_BREEZE="$ICONS_ROOT/breeze/apps/48"
ICON_BREEZE_DARK="$ICONS_ROOT/breeze-dark/apps/48"
ICON_OXYGEN="$ICONS_ROOT/oxygen/256x256/apps"
ICON_AIR="$ICONS_ROOT/air/scalable/apps"
BIN="$HOME/.local/bin"
RUNNERS="$DATA/krunner/dbusplugins"
SERVICES="$DATA/dbus-1/services"

install_icon() {
  local src="$1" dst="$2"
  if [ -f "$src" ]; then
    install -Dm644 "$src" "$dst"
  fi
}

refresh_caches() {
  command -v update-desktop-database >/dev/null && update-desktop-database "$APPS" 2>/dev/null || true
  # Icon theme cache: without this the launcher may keep showing a previously cached icon
  # even after the SVG/PNG changed (-t: no index.theme needed; -f: force; touch bumps the mtime
  # so KDE/GTK notice the change).
  for theme_dir in hicolor breeze breeze-dark oxygen; do
    if [ -d "$ICONS_ROOT/$theme_dir" ]; then
      touch "$ICONS_ROOT/$theme_dir" 2>/dev/null || true
      # cache só no hicolor: nas pastas parciais dos outros temas ele poderia ficar desatualizado
      [ "$theme_dir" = hicolor ] && command -v gtk-update-icon-cache >/dev/null && gtk-update-icon-cache -q -f -t "$ICONS_ROOT/$theme_dir" 2>/dev/null || true
    fi
  done
  command -v kbuildsycoca6 >/dev/null && kbuildsycoca6 >/dev/null 2>&1 || true
  # KRunner reads its plugins when it starts: restart it so it sees the change
  command -v kquitapp6 >/dev/null && kquitapp6 krunner >/dev/null 2>&1 || true
}

if [ "$ACTION" = "uninstall" ]; then
  say "Removing Konstela from $DIR"
  rm -rf "$DIR" "$DIR.novo"
  rm -f "$APPS/konstela.desktop" "$APPS/konstela-no-sandbox.desktop" \
    "$ICON_HICOLOR/konstela.svg" \
    "$ICON_BREEZE/konstela.svg" \
    "$ICON_BREEZE_DARK/konstela.svg" \
    "$ICON_OXYGEN/konstela.png" "$ICON_OXYGEN/konstela.svg" \
    "$ICON_AIR/konstela.svg" "$ICON_AIR/konstela.png" \
    "$RUNNERS/konstela.desktop" \
    "$SERVICES/org.kde.konstela.krunner.service"
  if [ -f "$BIN/konstela" ] && grep -q "Konstela" "$BIN/konstela"; then rm -f "$BIN/konstela"; fi
  refresh_caches
  say "Done. Your data (bookmarks, history, passwords, settings) is still in $DATA/konstela."
  exit 0
fi

# ---------------------------------------------------------------- dependencies
check_deps() {
  local missing=()
  command -v python3 >/dev/null || missing+=("python3")
  python3 -c 'import PySide6.QtWebEngineQuick, PySide6.QtWebChannel, PySide6.QtDBus' 2>/dev/null || missing+=("PySide6 with Qt WebEngine")
  python3 -c 'import gi; gi.require_version("Gio", "2.0"); from gi.repository import Gio' 2>/dev/null || missing+=("PyGObject")
  python3 -c 'import cryptography' 2>/dev/null || missing+=("python cryptography")
  python3 -c 'import dbus' 2>/dev/null || missing+=("dbus-python")
  for tool in bwrap xdg-dbus-proxy; do command -v "$tool" >/dev/null || missing+=("$tool"); done
  [ ${#missing[@]} -eq 0 ] && return 0
  warn "missing: ${missing[*]}"
  if command -v pacman >/dev/null; then
    echo "  Install them with:" >&2
    echo "    sudo pacman -S --needed pyside6 qt6-webengine kirigami kirigami-addons qqc2-desktop-style prison python-gobject python-cryptography python-dbus bubblewrap xdg-dbus-proxy breeze-icons" >&2
  else
    echo "  Install PySide6 (6.6 or newer, with Qt WebEngine), Kirigami, Kirigami Addons, qqc2-desktop-style," >&2
    echo "  Prison, PyGObject, python-cryptography, dbus-python, bubblewrap and xdg-dbus-proxy from your distribution." >&2
  fi
  die "Konstela needs these to run."
}

# ---------------------------------------------------------------- source code
SRC="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || true)"
work=""
cleanup() { [ -n "$work" ] && rm -rf "$work"; }
trap cleanup EXIT

if [ -z "$SRC" ] || [ ! -f "$SRC/main.py" ] || [ ! -f "$SRC/sandbox.py" ]; then
  # Run through "curl | bash": download the release
  command -v curl >/dev/null || die "curl is required"
  command -v tar >/dev/null || die "tar is required"
  if [ -z "$REF" ]; then
    # The releases/latest page redirects to the latest tag; unlike the API, it has no rate limit
    latest="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest" || true)"
    case "$latest" in */releases/tag/*) REF="${latest##*/releases/tag/}" ;; esac
    if [ -z "$REF" ]; then
      REF="$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -n1 || true)"
    fi
    [ -n "$REF" ] || die "could not find the latest release (use --ref)"
  fi
  case "$REF" in *[!A-Za-z0-9._/-]*) die "invalid --ref: $REF" ;; esac
  work="$(mktemp -d)"
  say "Downloading Konstela $REF"
  asset="konstela-${REF#v}-source.tar.gz"
  base="https://github.com/$REPO/releases/download/$REF"
  if curl -fsSL -o "$work/src.tar.gz" "$base/$asset" 2>/dev/null; then
    # A release: the source archive and its SHA-256 are published together
    curl -fsSL -o "$work/SHA256SUMS" "$base/SHA256SUMS" || die "could not download SHA256SUMS"
    expected="$(grep -E "^[0-9a-f]{64}  $asset\$" "$work/SHA256SUMS" | cut -d' ' -f1 || true)"
    [ -n "$expected" ] || die "SHA256SUMS has no entry for $asset"
    echo "$expected  $work/src.tar.gz" | sha256sum -c --quiet - || die "checksum mismatch: download corrupted or tampered with"
    say "Checksum verified"
  else
    # A branch (no release files): GitHub's archive, without a published checksum
    warn "$REF is not a release; installing the current code of that branch"
    curl -fsSL -o "$work/src.tar.gz" "https://github.com/$REPO/archive/$REF.tar.gz"
  fi
  tar -xzf "$work/src.tar.gz" -C "$work"
  SRC="$(find "$work" -mindepth 1 -maxdepth 1 -type d | head -n1)"
  [ -f "$SRC/main.py" ] || die "unexpected archive layout"
  LOCAL_SOURCE=0
else
  LOCAL_SOURCE=1
fi

check_deps

# ---------------------------------------------------------------- install
mkdir -p "$APPS" "$BIN" "$RUNNERS" "$SERVICES"
if [ "$SRC" != "$DIR" ]; then
  rm -rf "$DIR.novo"
  mkdir -p "$DIR.novo"
  for item in main.py sandbox.py kepler_bridge.py antigravity_agent.py antigravity_voice.py secret_store.py qml js icons krunner konstela.desktop install.sh LICENSE THIRD-PARTY-NOTICES.md; do
    [ -e "$SRC/$item" ] && cp -a "$SRC/$item" "$DIR.novo/"
  done
  find "$DIR.novo" -name __pycache__ -type d -prune -exec rm -rf {} +
  # A local source folder (e.g. in Downloads) is hidden inside the sandbox: a site that took
  # over the browser could not change the code used by the next installation
  if [ "$LOCAL_SOURCE" -eq 1 ]; then printf '%s\n' "$SRC" >"$DIR.novo/sandbox-mask"; fi
  chmod -R go-w "$DIR.novo"
  rm -rf "$DIR"
  mv "$DIR.novo" "$DIR"
fi

# Supervisor de lançamento: roda o navegador (isolado ou não, conforme a preferência decidida
# pelo sandbox.py). Se ele sair pedindo troca de modo de isolamento (código 97), reabre — é o
# "fecha e abre de novo" ao ligar/desligar o isolamento nas configurações de Segurança.
cat >"$DIR/launch.sh" <<SCRIPT
#!/bin/sh
# Konstela launcher/supervisor (created by install.sh)
/usr/bin/python3 -I "$DIR/sandbox.py" "\$@"
code=\$?
while [ "\$code" -eq 97 ]; do
  /usr/bin/python3 -I "$DIR/sandbox.py"
  code=\$?
done
exit "\$code"
SCRIPT
chmod +x "$DIR/launch.sh"

# Ícone único: o lançador decide o modo pela preferência; o .desktop chama o supervisor
sed "s|@DIR@|$DIR|g" "$DIR/konstela.desktop" >"$APPS/konstela.desktop"

# 1. Fallback universal (hicolor)
if [ -f "$DIR/icons/hicolor/konstela.svg" ]; then
  install_icon "$DIR/icons/hicolor/konstela.svg" "$ICON_HICOLOR/konstela.svg"
else
  install_icon "$DIR/icons/konstela.svg" "$ICON_HICOLOR/konstela.svg"
fi

# 2. Breeze e Breeze Dark
install_icon "$DIR/icons/breeze/konstela.svg" "$ICON_BREEZE/konstela.svg"
install_icon "$DIR/icons/breeze/konstela.svg" "$ICON_BREEZE_DARK/konstela.svg"

# 3. Oxygen (.png ou .svg)
install_icon "$DIR/icons/oxygen/konstela.png" "$ICON_OXYGEN/konstela.png"
install_icon "$DIR/icons/oxygen/konstela.svg" "$ICON_OXYGEN/konstela.svg"

# Air é tema do Plasma, não de ícones: nada a instalar (o main.py escolhe a arte na janela).
# Remove o que versões anteriores deste script possam ter deixado.
rm -f "$ICON_AIR/konstela.svg" "$ICON_AIR/konstela.png"

rm -f "$APPS/navegador-kde.desktop" "$APPS/konstela-no-sandbox.desktop" # tira o ícone antigo "sem isolamento"

cat >"$BIN/konstela" <<SCRIPT
#!/bin/sh
# Konstela (created by install.sh)
# runs sandboxed (bubblewrap) by default; toggle it in Settings → Security,
# or set KONSTELA_NO_SANDBOX=1 to force it off for one launch, at your own risk
exec "$DIR/launch.sh" "\$@"
SCRIPT
chmod +x "$BIN/konstela"

# KRunner plugin (small process started by D-Bus when KRunner needs it)
sed "s|@DIR@|$DIR|g" "$DIR/krunner/konstela-krunner.desktop" >"$RUNNERS/konstela.desktop"
sed "s|@DIR@|$DIR|g" "$DIR/krunner/org.kde.konstela.krunner.service" >"$SERVICES/org.kde.konstela.krunner.service"

refresh_caches

case ":$PATH:" in *":$BIN:"*) ;; *) warn "$BIN is not in PATH; add it to use the konstela command." ;; esac
echo "Konstela instalado: menu de aplicativos, comando 'konstela' e plugin do KRunner."
