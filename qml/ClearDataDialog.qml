// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Apagar dados de navegação: agora (com período) ou sempre ao fechar o Konstela.
Kirigami.Dialog {
    id: dialog

    property var store
    property var cleaner
    property bool needsRestart: false

    title: "Apagar dados de navegação"
    padding: Kirigami.Units.largeSpacing
    preferredWidth: Kirigami.Units.gridUnit * 26
    standardButtons: Kirigami.Dialog.NoButton

    onOpened: {
        needsRestart = false
        const c = store.clearOnExit
        onExit.checked = c.enabled
    }

    customFooterActions: [
        Kirigami.Action {
            text: "Apagar agora"
            icon.name: "edit-delete"
            enabled: history.checked || cookies.checked || cache.checked || siteData.checked || perms.checked || pw.checked
            onTriggered: {
                const restart = dialog.cleaner.clear({
                    hours: [1, 24, 24 * 7, 24 * 28, 0][range.currentIndex],
                    history: history.checked, cookies: cookies.checked, cache: cache.checked,
                    siteData: siteData.checked, permissions: perms.checked, passwords: pw.checked,
                })
                if (restart) dialog.needsRestart = true
                else dialog.close()
            }
        },
        Kirigami.Action {
            text: dialog.needsRestart ? "Reiniciar agora" : "Fechar"
            icon.name: dialog.needsRestart ? "view-refresh" : "dialog-close"
            onTriggered: dialog.needsRestart ? dialog.cleaner.restart() : dialog.close()
        }
    ]

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            QQC2.Label { text: "Período:" }
            QQC2.ComboBox {
                id: range
                Layout.fillWidth: true
                model: ["Última hora", "Últimas 24 horas", "Últimos 7 dias", "Últimas 4 semanas", "Todo o período"]
                currentIndex: 4
            }
        }

        QQC2.CheckBox { id: history; checked: true; text: "Histórico de navegação" }
        QQC2.CheckBox { id: cookies; checked: true; text: "Cookies (sai das contas dos sites)" }
        QQC2.CheckBox { id: cache; checked: true; text: "Imagens e arquivos em cache" }
        QQC2.CheckBox { id: siteData; checked: false; text: "Dados dos sites (armazenamento local, service workers)" }
        QQC2.CheckBox { id: perms; checked: false; text: "Permissões dos sites (câmera, microfone…)" }
        QQC2.CheckBox { id: pw; checked: false; text: "Todas as senhas salvas" }

        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            Layout.preferredWidth: Kirigami.Units.gridUnit * 22
            opacity: 0.7
            font: Kirigami.Theme.smallFont
            text: "O período vale para o histórico. Cookies, cache, dados dos sites, permissões e senhas são apagados por inteiro. "
                + "Favoritos, buscadores e arquivos baixados não são tocados."
        }
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: pw.checked
            type: Kirigami.MessageType.Warning
            text: "As senhas apagadas não podem ser recuperadas."
        }
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: dialog.needsRestart
            type: Kirigami.MessageType.Information
            text: "O motor web mantém abertos o histórico interno e os dados dos sites: eles serão apagados por completo quando o Konstela reiniciar."
        }

        Kirigami.Separator { Layout.fillWidth: true }

        // Modo automático
        QQC2.Switch {
            id: onExit
            text: "Apagar sempre ao fechar o Konstela"
            // Ligar pede confirmação: desligado por padrão, e um clique acidental apagaria logins e histórico
            onToggled: {
                if (checked) {
                    checked = false
                    confirmOnExit.open()
                } else {
                    dialog.store.setClearOnExit(Object.assign({}, dialog.store.clearOnExit, { enabled: false }))
                }
            }
        }
        ConfirmDialog {
            id: confirmOnExit
            title: "Apagar sempre ao fechar?"
            subtitle: "Toda vez que você fechar o Konstela, o que estiver marcado abaixo será apagado. Com “Cookies” marcado, "
                      + "você sai de todas as contas (Google, Discord…) e precisa fazer login de novo a cada vez. "
                      + "Favoritos, senhas salvas e configurações continuam."
            standardButtons: Kirigami.Dialog.NoButton
            customFooterActions: [
                Kirigami.Action {
                    text: "Ativar"
                    icon.name: "edit-delete"
                    onTriggered: {
                        dialog.store.setClearOnExit(Object.assign({}, dialog.store.clearOnExit, { enabled: true }))
                        onExit.checked = true
                        confirmOnExit.close()
                    }
                },
                Kirigami.Action { text: "Cancelar"; icon.name: "dialog-cancel"; onTriggered: confirmOnExit.close() }
            ]
        }
        ColumnLayout {
            Layout.leftMargin: Kirigami.Units.gridUnit * 2
            enabled: onExit.checked
            spacing: 0
            Repeater {
                model: [["history", "Histórico"], ["cookies", "Cookies"], ["cache", "Cache"], ["siteData", "Dados dos sites"]]
                delegate: QQC2.CheckBox {
                    required property var modelData
                    text: modelData[1]
                    checked: dialog.store.clearOnExit[modelData[0]]
                    onToggled: {
                        const o = Object.assign({}, dialog.store.clearOnExit)
                        o[modelData[0]] = checked
                        dialog.store.setClearOnExit(o)
                    }
                }
            }
        }
        QQC2.Label {
            Layout.fillWidth: true
            visible: onExit.checked
            wrapMode: Text.WordWrap
            Layout.preferredWidth: Kirigami.Units.gridUnit * 22
            opacity: 0.7
            font: Kirigami.Theme.smallFont
            text: "Funciona como uma sessão anônima no perfil normal, mas mantendo favoritos, senhas e configurações."
        }
    }
}
