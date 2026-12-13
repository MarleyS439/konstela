// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "Text.js" as T

// O site pediu para compartilhar a tela (getDisplayMedia). Sem este diálogo o QtWebEngine
// escolheria a tela principal sozinho; aqui a pessoa escolhe a tela ou a janela — ou recusa.
Kirigami.Dialog {
    id: dialog

    property var request: null
    property var ownerTab: null
    property string host: ""
    property bool answered: false
    property bool selected: false
    signal requestFinished(var ownerTab, bool selected)

    function ask(req, siteHost, sourceTab) {
        if (request) {
            if (request !== req) req.cancel()
            return false
        }
        request = req
        ownerTab = sourceTab
        host = siteHost || ""
        answered = false
        selected = false
        open()
        return true
    }
    function choose(kind, row) {
        if (!request || answered) return
        answered = true
        selected = true
        if (kind === "screen") request.selectScreen(request.screensModel.index(row, 0))
        else request.selectWindow(request.windowsModel.index(row, 0))
        close()
    }

    title: "Compartilhar a tela"
    padding: Kirigami.Units.largeSpacing
    preferredWidth: Kirigami.Units.gridUnit * 26
    standardButtons: Kirigami.Dialog.Cancel
    onClosed: {
        const finishedTab = ownerTab
        const wasSelected = selected
        if (request && !answered) request.cancel()
        answered = true
        request = null
        ownerTab = null
        selected = false
        requestFinished(finishedTab, wasSelected)
    }
    Connections {
        target: dialog.ownerTab
        function onPageUrlChanged() { dialog.close() }
        function onDestroyed() { dialog.close() }
    }

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing
        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            textFormat: Text.StyledText
            text: "<b>" + T.escapeHtml(dialog.host) + "</b> quer ver o que está na sua tela. Escolha o que compartilhar:"
        }
        Kirigami.ListSectionHeader { text: "Telas"; visible: screens.count > 0; Layout.fillWidth: true }
        Repeater {
            id: screens
            model: dialog.request ? dialog.request.screensModel : null
            delegate: QQC2.ItemDelegate {
                required property int index
                required property var model
                Layout.fillWidth: true
                icon.name: "video-display"
                text: T.plain(model.display || ("Tela " + (index + 1)))
                onClicked: dialog.choose("screen", index)
            }
        }
        Kirigami.ListSectionHeader { text: "Janelas"; visible: windows.count > 0; Layout.fillWidth: true }
        Repeater {
            id: windows
            model: dialog.request ? dialog.request.windowsModel : null
            delegate: QQC2.ItemDelegate {
                required property int index
                required property var model
                Layout.fillWidth: true
                icon.name: "window"
                text: T.plain(model.display || ("Janela " + (index + 1)))
                onClicked: dialog.choose("window", index)
            }
        }
    }
}
