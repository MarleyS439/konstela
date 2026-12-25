// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Cabeçalho ("pasta") de um grupo de abas. Clique: abre/recolhe. Botão direito: menu do grupo.
Rectangle {
    id: header
    property var info: null                 // {name, color, collapsed, count}
    property alias textWidth: label.implicitWidth
    signal toggled()
    signal menuRequested()

    radius: Kirigami.Units.cornerRadius
    color: info ? Qt.alpha(info.color, hover.hovered ? 0.45 : 0.28) : "transparent"

    Row {
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.leftMargin: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing
        Kirigami.Icon {
            width: Kirigami.Units.iconSizes.small
            height: width
            source: header.info && header.info.collapsed ? "folder" : "folder-open"
        }
        QQC2.Label {
            id: label
            textFormat: Text.PlainText
            elide: Text.ElideRight
            width: Math.min(implicitWidth, Math.max(0, header.width - Kirigami.Units.iconSizes.small - Kirigami.Units.smallSpacing * 3))
            text: header.info ? header.info.name + (header.info.collapsed ? " (" + header.info.count + ")" : "") : ""
        }
    }
    HoverHandler { id: hover }
    TapHandler { onTapped: header.toggled() }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: header.menuRequested() }
}
