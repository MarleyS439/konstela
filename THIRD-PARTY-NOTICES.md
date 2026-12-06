# Third-party notices

Konstela is proprietary software (see [LICENSE](LICENSE)). It uses the third-party components
below, which are **not** included in this repository or in Konstela's packages: they are installed
from your Linux distribution and remain under their own licenses. The Konstela license does not
change the rights those licenses grant for those components.

| Component | License | Source and license text |
| --- | --- | --- |
| Qt 6 (Core, Gui, Qml, Quick, QuickControls2, DBus, Network, WebChannel) | LGPL-3.0-only | <https://www.qt.io/licensing/open-source-lgpl-obligations> |
| Qt WebEngine (includes Chromium) | LGPL-3.0-only; Chromium: BSD-3-Clause and others | <https://doc.qt.io/qt-6/qtwebengine-licensing.html> |
| PySide6 (Qt for Python) | LGPL-3.0-only | <https://doc.qt.io/qtforpython-6/licenses.html> |
| Kirigami | LGPL-2.0-only OR LGPL-3.0-only | <https://invent.kde.org/frameworks/kirigami> |
| Kirigami Addons | LGPL-2.1-or-later (some files GPL-2.0-or-later) | <https://invent.kde.org/libraries/kirigami-addons> |
| qqc2-desktop-style | LGPL-2.0-only OR LGPL-3.0-only | <https://invent.kde.org/frameworks/qqc2-desktop-style> |
| Prison | MIT | <https://invent.kde.org/frameworks/prison> |
| PyGObject | LGPL-2.1-or-later | <https://gitlab.gnome.org/GNOME/pygobject> |
| cryptography (Python) | Apache-2.0 OR BSD-3-Clause | <https://github.com/pyca/cryptography> |
| dbus-python | MIT | <https://gitlab.freedesktop.org/dbus/dbus-python> |
| bubblewrap | LGPL-2.1-or-later | <https://github.com/containers/bubblewrap> |
| xdg-dbus-proxy | LGPL-2.1-or-later | <https://github.com/flatpak/xdg-dbus-proxy> |

**Your rights under the LGPL.** The components above under the GNU Lesser General Public License
are used unmodified, as installed by your distribution. You may replace them with other compatible
versions, including versions you have modified, and the Konstela license does not forbid the
reverse engineering needed to debug such modifications. The full license texts come with each
component in your distribution (usually under `/usr/share/licenses/`) and are also available at
<https://www.gnu.org/licenses/lgpl-3.0.html> and <https://www.gnu.org/licenses/old-licenses/lgpl-2.1.html>.

**Filter lists.** The ad and tracker blocker downloads these lists from their own projects while
you use it; they are not included with Konstela and remain under their own terms:
EasyList, EasyPrivacy and EasyList Portuguese (<https://easylist.to/>, GPL-3.0 or CC BY-SA 3.0),
Peter Lowe's list (<https://pgl.yoyo.org/adservers/>) and, if you turn them on, the AdGuard filters
(<https://github.com/AdguardTeam/AdguardFilters>, GPL-3.0).

**Online services you can choose.** AdGuard DNS (<https://adguard-dns.io/>) is used only if you
select it as the secure DNS server. Nextcloud sync talks only to the server you sign in to, using
Nextcloud's public APIs (Login Flow v2, OCS and WebDAV); the data is encrypted before it leaves your
computer. AdGuard is a trademark of AdGuard Software Ltd and Nextcloud is a trademark of Nextcloud
GmbH; Konstela is not affiliated with or endorsed by either.

**Trademarks.** On Google's sign-in page Konstela identifies itself as Firefox so that the login
works; Firefox is a trademark of the Mozilla Foundation, and Google is a trademark of Google LLC.
KDE and Plasma are trademarks of KDE e.V. Konstela is not affiliated with or endorsed by any of them.
