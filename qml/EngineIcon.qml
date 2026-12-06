// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Ícone de um buscador: favicon do site (em cache) ou a inicial do nome.
Item {
    id: icon
    property var store
    property string engineId
    readonly property var engine: store.engines, store.engine(engineId)
    readonly property string source: store.engineIconRevision, store.engines, store.engine(engineId).id ? store.engineIcon(engineId) : ""

    implicitWidth: Kirigami.Units.iconSizes.small
    implicitHeight: implicitWidth

    Image {
        id: img
        anchors.fill: parent
        source: icon.source
        sourceSize: Qt.size(width * 2, height * 2)
        smooth: true
        visible: status === Image.Ready
    }
    Rectangle {
        anchors.fill: parent
        visible: !img.visible
        radius: width / 4
        color: Qt.alpha(Kirigami.Theme.highlightColor, 0.3)
        QQC2.Label {
            anchors.centerIn: parent
            text: (icon.engine.name || "?").charAt(0).toUpperCase()
            font.bold: true
            font.pixelSize: parent.height * 0.65
        }
    }
}
