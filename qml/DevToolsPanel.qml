// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtWebEngine
import org.kde.kirigami as Kirigami

// Ferramentas do desenvolvedor (DevTools do Chromium) acopladas à janela.
// Acompanham a aba atual. Usam o MESMO perfil da aba inspecionada: inspecionar uma aba
// anônima não grava nada no perfil normal.
ColumnLayout {
    id: panel

    property bool opened: false
    property string dock: "bottom"          // bottom | right
    property var tab: null                  // aba inspecionada (BrowserTab)
    property var devView: null
    readonly property var inspectedView: devView ? devView.inspectedView : null

    spacing: 0

    function open(target) {
        opened = true
        attach(target)
    }
    function close() {
        opened = false
        if (devView) {
            devView.inspectedView = null
            devView.destroy()
            devView = null
        }
        tab = null
    }
    function toggle(target) {
        if (opened) close()
        else open(target)
    }
    // Liga o painel a uma aba (recria a view se o perfil for outro: normal × anônimo)
    function attach(target) {
        if (!opened || !target) return
        tab = target
        if (devView && devView.profile !== target.profile) {
            devView.inspectedView = null
            devView.destroy()
            devView = null
        }
        if (!devView)
            devView = devComponent.createObject(holder, { profile: target.profile })
        devView.inspectedView = target.view
    }

    // Tema do Plasma: escuro se o fundo das janelas for escuro
    readonly property bool darkTheme: Kirigami.ColorUtils.brightnessForColor(Kirigami.Theme.backgroundColor) === Kirigami.ColorUtils.Dark
    onDarkThemeChanged: applyPreferences()

    // Tema e idioma do DevTools seguem o sistema.
    // • Idioma: preferência do próprio DevTools (recarrega uma vez se mudou).
    // • Tema: o ThemeSupport do DevTools empacotado no QtWebEngine não aplica o tema sozinho,
    //   então as classes de tema são postas aqui e mantidas por um MutationObserver.
    function applyPreferences() {
        if (!devView || devView.loading) return
        const dark = darkTheme
        devView.runJavaScript(`(function () {
            const root = document.documentElement;
            const apply = () => {
                if (!root.classList.contains("baseline-default") && !root.classList.contains("baseline-grayscale"))
                    root.classList.add("baseline-default");
                if (root.classList.contains("theme-with-dark-background") !== ${dark})
                    root.classList.toggle("theme-with-dark-background", ${dark});
            };
            window.__konstelaDark = ${dark};
            apply();
            if (!window.__konstelaThemeObserver) {
                window.__konstelaThemeObserver = new MutationObserver(apply);
                window.__konstelaThemeObserver.observe(root, { attributes: true, attributeFilter: ["class"] });
            } else {
                window.__konstelaThemeObserver.disconnect();
                window.__konstelaThemeObserver = new MutationObserver(apply);
                window.__konstelaThemeObserver.observe(root, { attributes: true, attributeFilter: ["class"] });
            }
            if (typeof InspectorFrontendHost === "undefined" || !InspectorFrontendHost.getPreferences) return;
            InspectorFrontendHost.getPreferences(function (p) {
                const want = { "ui-theme": JSON.stringify(${dark} ? "dark" : "default"),
                               language: JSON.stringify("browserLanguage") };
                let needReload = false;
                for (const k in want)
                    if (p[k] !== want[k]) {
                        InspectorFrontendHost.setPreference(k, want[k]);
                        if (k === "language") needReload = true;
                    }
                // Idioma só vale depois de recarregar (com trava contra laço)
                if (needReload && !sessionStorage.getItem("konstela-lang-reload")) {
                    sessionStorage.setItem("konstela-lang-reload", "1");
                    location.reload();
                }
            });
        })()`)
    }

    Component {
        id: devComponent
        WebEngineView {
            anchors.fill: parent
            // Fundo da cor do sistema enquanto o DevTools carrega (sem clarão branco)
            backgroundColor: Kirigami.Theme.backgroundColor
            onWindowCloseRequested: panel.close()     // o “X” de dentro do DevTools
            onLoadingChanged: info => { if (info.status === WebEngineLoadingInfo.LoadSucceededStatus) panel.applyPreferences() }
        }
    }

    // Cabeçalho
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: header.implicitHeight + Kirigami.Units.smallSpacing * 2
        Kirigami.Theme.colorSet: Kirigami.Theme.Header
        Kirigami.Theme.inherit: false
        color: Kirigami.Theme.backgroundColor
        Kirigami.Separator { anchors { left: parent.left; right: parent.right; top: parent.top } }

        RowLayout {
            id: header
            anchors.fill: parent
            anchors.leftMargin: Kirigami.Units.largeSpacing
            anchors.rightMargin: Kirigami.Units.smallSpacing
            Kirigami.Icon { source: "tools"; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
            QQC2.Label {
                textFormat: Text.PlainText
                Layout.fillWidth: true
                text: "Ferramentas do desenvolvedor" + (panel.tab && panel.tab.host ? " — " + panel.tab.host : "")
                      + (panel.tab && panel.tab.incognito ? " (anônima)" : "")
                elide: Text.ElideRight
                font: Kirigami.Theme.smallFont
            }
            QQC2.ToolButton {
                icon.name: panel.dock === "bottom" ? "view-split-left-right" : "view-split-top-bottom"
                onClicked: panel.dock = panel.dock === "bottom" ? "right" : "bottom"
                QQC2.ToolTip.text: panel.dock === "bottom" ? "Acoplar à direita" : "Acoplar embaixo"
                QQC2.ToolTip.visible: hovered
            }
            QQC2.ToolButton {
                icon.name: "window-close"
                onClicked: panel.close()
                QQC2.ToolTip.text: "Fechar (F12)"
                QQC2.ToolTip.visible: hovered
            }
        }
    }

    Item {
        id: holder
        Layout.fillWidth: true
        Layout.fillHeight: true
    }
}
