// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Botão de download na barra: aparece enquanto há downloads em andamento, com um pulso sutil no
// ícone (como o botão de mídia) e anéis que se expandem na cor de destaque do KDE, como ondas de
// rádio. Mostra o número de downloads num selo e, ao clicar, abre o painel de downloads.
QQC2.ToolButton {
    id: button

    property int count: 0            // downloads em andamento
    property real progress: 0        // 0..1, progresso total (quando o tamanho é conhecido)
    property string tip: ""
    signal openRequested()

    visible: count > 0
    icon.name: "folder-download-symbolic"
    display: QQC2.AbstractButton.IconOnly
    onClicked: button.openRequested()
    QQC2.ToolTip.text: tip
    QQC2.ToolTip.visible: hovered && tip !== ""
    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay

    // Pulso sutil do ícone (mesmo tempo/curva do botão de mídia); para ao passar o mouse
    SequentialAnimation on opacity {
        running: button.visible && !button.hovered
        loops: Animation.Infinite
        NumberAnimation { to: 0.6; duration: 900; easing.type: Easing.InOutSine }
        NumberAnimation { to: 1;   duration: 900; easing.type: Easing.InOutSine }
        onRunningChanged: if (!running) button.opacity = 1
    }

    // Anéis que partem do centro, na cor de destaque: discretos (finos, pouca opacidade) e defasados
    Item {
        anchors.centerIn: parent
        width: button.height
        height: width
        z: -1                        // atrás do ícone, não o encobre
        visible: button.visible
        Repeater {
            model: 2
            delegate: Rectangle {
                id: ring
                required property int index
                anchors.centerIn: parent
                width: parent.width
                height: width
                radius: width / 2
                color: "transparent"
                border.width: 1
                border.color: Kirigami.Theme.highlightColor
                opacity: 0
                SequentialAnimation {
                    running: button.visible
                    loops: Animation.Infinite
                    PauseAnimation { duration: ring.index * 800 }
                    ParallelAnimation {
                        NumberAnimation { target: ring; property: "scale"; from: 0.7; to: 1.6; duration: 1600; easing.type: Easing.OutCubic }
                        NumberAnimation { target: ring; property: "opacity"; from: 0.35; to: 0; duration: 1600; easing.type: Easing.OutCubic }
                    }
                }
            }
        }
    }

    // Arco de progresso fino na base (quando o tamanho total é conhecido)
    Rectangle {
        visible: button.count > 0 && button.progress > 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 3
        height: 3
        radius: 1.5
        color: Qt.alpha(Kirigami.Theme.textColor, 0.2)
        Rectangle {
            height: parent.height
            radius: parent.radius
            color: Kirigami.Theme.highlightColor
            width: parent.width * Math.min(1, button.progress)
            Behavior on width { NumberAnimation { duration: 400 } }
        }
    }

    // Selo com o número de downloads em andamento
    Rectangle {
        visible: button.count > 0
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 2
        width: Math.max(height, badge.implicitWidth + 6)
        height: badge.implicitHeight + 2
        radius: height / 2
        color: Kirigami.Theme.highlightColor
        QQC2.Label {
            id: badge
            anchors.centerIn: parent
            text: button.count
            color: Kirigami.Theme.highlightedTextColor
            font.pointSize: Kirigami.Theme.smallFont.pointSize * 0.85
            font.bold: true
        }
    }
}
