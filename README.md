<div align="center">
  <img src="icons/konstela.svg" width="96" height="96" alt="Konstela icon" />
  <h1>Konstela</h1>
  <p><strong>A private, sandboxed web browser made for KDE Plasma</strong></p>
  <p>
    <a href="https://github.com/MarleyS439/konstela/actions/workflows/ci.yml"><img src="https://github.com/MarleyS439/konstela/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
    <a href="https://github.com/MarleyS439/konstela/releases/latest"><img src="https://img.shields.io/github/v/release/MarleyS439/konstela" alt="Latest release" /></a>
    <img src="https://img.shields.io/badge/Desktop-KDE%20Plasma%206-1D99F3.svg" alt="KDE Plasma 6" />
    <img src="https://img.shields.io/badge/Engine-Qt%20WebEngine-41CD52.svg" alt="Qt WebEngine" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-Proprietary%2C%20free%20to%20use-lightgrey.svg" alt="License: proprietary, free to use" /></a>
  </p>
  <p>
    <a href="https://marleys439.github.io/konstela/"><strong>Website</strong></a> ·
    <a href="https://github.com/MarleyS439/konstela/releases/latest"><strong>Download</strong></a> ·
    <a href="https://marleys439.github.io/">More apps</a> ·
    <a href="README.pt-BR.md">Português (Brasil)</a>
  </p>
</div>

---

**Konstela** is a web browser for **KDE Plasma 6**, built with **Qt WebEngine (Chromium), PySide6 and Kirigami**. It runs inside a sandbox, blocks ads and trackers, keeps your passwords encrypted and puts idle tabs to sleep, while fitting into Plasma: downloads in the panel, open tabs in KRunner, sharing with KDE Connect.

The interface is in **Brazilian Portuguese**; sites receive your system language.

## Screenshots

<p align="center">
  <img src="docs/screenshots/start.png" width="49%" alt="Start page with search and pinned sites" />
  <img src="docs/screenshots/browse-dark.png" width="49%" alt="Browsing kde.org in Breeze Dark" />
  <img src="docs/screenshots/tasks.png" width="49%" alt="Task manager with memory and CPU per tab" />
  <img src="docs/screenshots/performance-dark.png" width="49%" alt="Performance settings in Breeze Dark" />
</p>

Light and dark versions of every screen are in [`docs/screenshots/`](docs/screenshots/). The pages shown are from kde.org (CC BY-SA 4.0).

## Features

1. **Sandboxed**
   * The whole browser runs in **bubblewrap**, on top of Chromium's own sandbox: an empty home folder with only Downloads (read-write), your personal folders (read-only) and Konstela's own data.
   * A **Landlock** rule (Linux 6.12+) blocks hidden abstract sockets and signals to other programs.
   * D-Bus goes through **xdg-dbus-proxy**, which only allows the calls Konstela needs (notifications, KWallet, portals, downloads panel, KDE Connect, Activities, media keys).
   * Dangerous Chromium switches (`--no-sandbox`, remote debugging and similar) are ignored, wherever they come from.
2. **Privacy**
   * Built-in **ad and tracker blocker** with EasyList, EasyPrivacy, EasyList Portuguese and Peter Lowe's list, updated automatically, plus optional **AdGuard filters** (base, tracking, Portuguese/Spanish, cookie notices, pop-ups, social).
   * **Block element** from the right-click menu, and your own rules in AdBlock/AdGuard syntax.
   * Optional **AdGuard DNS** over HTTPS: ad and tracker domains are never even resolved.
   * **Client hints off**; the `Accept-Language` sent to sites follows your system language.
   * **Private windows**: cookies, logins, cache and history live only until the last private tab closes.
   * **Clear data on exit** is available, with a confirmation, and never on by default.
3. **Security**
   * **Per-site permissions** for camera, microphone, screen sharing, location and notifications, with a live indicator and one-click revoke.
   * Warnings for deceptive addresses (`https://bank.com:x@attacker.com/`), certificate errors and external app links.
   * A **security log** of what was blocked, and a page listing the active protections.
4. **Passwords**
   * Saved logins are encrypted with **AES-256-GCM**; the key comes from your **master password** (scrypt) and stays in memory only while unlocked.
   * Stored in **KWallet** as opaque entries with random names: anyone reading the wallet sees neither the passwords nor the sites.
   * **Nextcloud sync** for bookmarks and passwords, **end-to-end encrypted**: you sign in on your own Nextcloud page, the server only stores scrambled data and keeps a daily encrypted backup (last 7) that you can restore or delete in Settings. The backup format is versioned so it keeps working in future versions. Your account photo, name and email appear in the menu.
5. **Light on memory**
   * Idle tabs **freeze** (no CPU) after 5 minutes and **leave memory** after 1 hour; both times can be changed. Frozen tabs are **compressed into the system's zram**: their memory drops to almost nothing and the tab comes back instantly, without reloading.
   * When memory gets tight (free memory or the kernel's PSI pressure), the tab that is most worth unloading leaves first: the one that frees the most memory, has been idle longest and is used least (usage counts each visit and halves every 30 minutes, so tabs you keep coming back to stay). Tabs that are locked in the task manager, playing audio or video, using the camera, microphone or screen, loading or with unsent text are never put to sleep.
   * When the computer is short on CPU (the kernel's PSI pressure), a background tab that keeps burning the processor freezes early, so the tab you are using gets the CPU. Nothing is throttled with fixed limits.
   * **Light pages**: the ad blocker's hiding rules are applied the moment a page starts, before it has content, so the browser never has to restyle a finished page; spotting login forms only looks at what was just added to the page, never forcing a layout; the session file and history are only written when they change.
   * **Session restore without loading everything**: only the visible tab loads; the others load when you open them.
   * **One process per site**: tabs of the same site share a renderer process (sites stay isolated from each other).
   * **Task manager** (Shift+Esc): memory and CPU of every tab, in all windows, with Go to, Lock (keeps a tab from suspending; locking many tabs uses more memory and CPU), Unload and Close.
   * Hardware video decoding (VA-API) through Qt WebEngine, and an option for **lighter YouTube video**: no AV1 and, when the GPU does not decode VP9 (the engine says so), H.264, the cheapest format for the processor.
6. **Tabs and windows**
   * Drag tabs between windows, or out of the window to open a new one.
   * **Split view** side by side or stacked (Ctrl+Shift+D or the tab's right-click menu), with a draggable divider, swap/orientation/close controls and double-click to reset; **Ctrl+1..9** switches tabs and **Ctrl+N** opens a new window.
   * Reopen closed tabs, pinned sites and most visited sites on the start page, search engines with shortcuts.
   * Dark mode for sites, page QR code, browser extensions and developer tools.
   * **Right-click menu** for links, images, text and pages (share, QR code, save as MHTML, print through Plasma, page source, inspect), with keyboard shortcuts shown in every menu.
   * **Search suggestions** from the engine in use.
7. **Plasma integration** (each one can be turned off)
   * Downloads in the **Plasma panel** with cancel, and progress on the **taskbar** icon.
   * Completed downloads in **Recent files**, and the source address saved with the file (shown by Dolphin).
   * **KRunner**: bookmarks, history, open tabs and `ks: term` to search.
   * **KDE Connect**: send the current page to your phone.
   * **Activities**: each window reopens in the Activity where it was.
   * **Kirigami settings** window (Ctrl+Shift+,), Breeze look and the system color scheme.
8. **Downloads**
   * Paused or in-progress downloads **survive closing and reopening Konstela**: the partial file stays in a private data folder, appears under Downloads, and continues from where it stopped (HTTP Range), including through the downloads panel.
   * Downloads history, completion notice and Recent files integration; private-window downloads stay only until the private session ends and are never saved.

## Install

### Arch Linux and derivatives (CachyOS, EndeavourOS, Manjaro)

Download the package and `SHA256SUMS` from the [latest release](https://github.com/MarleyS439/konstela/releases/latest), check them and install:

```bash
curl -LO https://github.com/MarleyS439/konstela/releases/download/v1.0.35/konstela-1.0.35-1-any.pkg.tar.zst
curl -LO https://github.com/MarleyS439/konstela/releases/download/v1.0.35/SHA256SUMS
sha256sum -c SHA256SUMS --ignore-missing
sudo pacman -U konstela-1.0.35-1-any.pkg.tar.zst
```

The package is built by GitHub Actions from the tagged source with [`packaging/PKGBUILD`](packaging/PKGBUILD); its dependencies come from the official repositories.

### Any distribution (current user only)

```bash
curl -fsSL https://raw.githubusercontent.com/MarleyS439/konstela/main/install.sh | bash
```

The installer downloads the latest release, **verifies its SHA-256**, and installs Konstela in `~/.local/share/konstela-app` with a menu entry, the `konstela` command (`~/.local/bin`) and the KRunner plugin. It never runs `sudo`: if a dependency is missing, it says which one and stops. Run it again to update; add `-s -- --uninstall` after `bash` to remove it (your data in `~/.local/share/konstela` is kept).

It needs **PySide6 with Qt WebEngine**, Kirigami, Kirigami Addons, qqc2-desktop-style, Prison, PyGObject, python-cryptography, dbus-python, **bubblewrap** and **xdg-dbus-proxy**. On Arch:

```bash
sudo pacman -S --needed pyside6 qt6-webengine kirigami kirigami-addons qqc2-desktop-style prison \
  python-gobject python-cryptography python-dbus bubblewrap xdg-dbus-proxy breeze-icons
```

### From a local copy

```bash
git clone https://github.com/MarleyS439/konstela.git
cd konstela
./install.sh
```

The app always runs from its own copy in `~/.local/share/konstela-app`, never from the folder you cloned, and that folder is hidden inside the sandbox.

## Usage

* `konstela [address…]` opens addresses; `-n` opens them in a new window and `-p` in a private tab (`-n -p`: a private window).
* `KONSTELA_NO_SANDBOX=1 konstela` runs without the outer sandbox (not recommended; Chromium's own sandbox stays on).
* Your data lives in `~/.local/share/konstela` (bookmarks, history, settings, site data) and `~/.cache/konstela`. Passwords are in KWallet, encrypted.
* Security fixes for the engine arrive with your distribution's `qt6-webengine` updates; **Settings → Security** shows the Chromium version and security patch level in use.

## Project layout

| Path | What it is |
| --- | --- |
| `main.py` | The browser: profiles, windows, blocker, passwords, permissions, Plasma integration, memory management |
| `sandbox.py` | Starts Konstela inside bubblewrap, xdg-dbus-proxy and Landlock |
| `konstela/` | Internal Python package (`security/` for encrypted secret store, `ai/` for decoupled AI/Kepler bridge) |
| `qml/` | Interface (Kirigami / Qt Quick) |
| `js/` | Scripts injected into pages (password filling, scroll bars, YouTube codec preference) |
| `krunner/` | KRunner plugin (D-Bus) |
| `packaging/PKGBUILD` | Arch package |
| `install.sh` | Per-user installer |
| `docs/` | Website (GitHub Pages) |

## License

© 2026 MarleyS439. All rights reserved.

Konstela is **proprietary software, free to use**: you may download it from the official releases, install and use it on any number of computers, at home or at work. Redistribution, modification, resale and reuse of the code are not allowed. See [LICENSE](LICENSE) (English and Portuguese) and [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) for the open-source components it uses.

Konstela is an independent project, not affiliated with or endorsed by KDE, Google or Mozilla. KDE® and Plasma® are trademarks of KDE e.V.
