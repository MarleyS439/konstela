// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Indicador de câmera / microfone / tela na barra de ferramentas (à direita da barra de
// endereços): aparece enquanto o site da aba atual tem acesso; clique para controlar.
QQC2.AbstractButton {
    id: indicator

    property var tab
    property var permissions
    property var capture                 // CaptureMonitor: uso real de câmera/microfone no sistema
    signal sitePermissionsRequested(string origin)

    readonly property bool camOn: indicator.tab !== null && indicator.tab.usingCamera
    readonly property bool micOn: indicator.tab !== null && indicator.tab.usingMic
    readonly property bool screenOn: indicator.tab !== null && indicator.tab.usingScreen
    // Em uso de verdade agora (conferido no sistema, não pela página)
    readonly property bool hot: indicator.capture !== null && indicator.capture !== undefined
                                && ((camOn && indicator.capture.cameraActive) || (micOn && indicator.capture.micActive))
    visible: indicator.tab !== null && indicator.tab.capturing
    implicitHeight: Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing * 3
    implicitWidth: captureRow.implicitWidth + Kirigami.Units.largeSpacing * 2
    onClicked: capturePopup.visible ? capturePopup.close() : capturePopup.open()
    QQC2.ToolTip.text: (camOn ? "Câmera" : "") + (camOn && micOn ? " e " : "") + (micOn ? "microfone" : "")
                       + (screenOn ? ((camOn || micOn) ? " e tela" : "Tela") : "")
                       + (hot ? " em uso agora" : " liberados para este site") + " — clique para controlar"
    QQC2.ToolTip.visible: hovered && !capturePopup.visible
    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
    Accessible.name: QQC2.ToolTip.text

    background: Rectangle {
        radius: height / 2
        color: Kirigami.Theme.negativeBackgroundColor
        border.width: 1
        border.color: Kirigami.Theme.negativeTextColor
        opacity: indicator.hovered ? 1 : 0.9
    }
    contentItem: Item {
        RowLayout {
            id: captureRow
            anchors.centerIn: parent
            spacing: Kirigami.Units.smallSpacing / 2
            Rectangle {          // ponto "gravando"
                implicitWidth: Kirigami.Units.smallSpacing * 1.5
                implicitHeight: implicitWidth
                radius: width / 2
                color: Kirigami.Theme.negativeTextColor
                SequentialAnimation on opacity {
                    running: indicator.hot && indicator.visible
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.25; duration: 700; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
                    onRunningChanged: if (!running) parent.opacity = 1
                }
            }
            Kirigami.Icon {
                visible: indicator.camOn
                source: "camera-web"
                color: Kirigami.Theme.negativeTextColor
                isMask: true
                implicitWidth: Kirigami.Units.iconSizes.small
                implicitHeight: implicitWidth
            }
            Kirigami.Icon {
                visible: indicator.micOn
                source: "audio-input-microphone"
                color: Kirigami.Theme.negativeTextColor
                isMask: true
                implicitWidth: Kirigami.Units.iconSizes.small
                implicitHeight: implicitWidth
            }
            Kirigami.Icon {
                visible: indicator.screenOn
                source: "video-display"
                color: Kirigami.Theme.negativeTextColor
                isMask: true
                implicitWidth: Kirigami.Units.iconSizes.small
                implicitHeight: implicitWidth
            }
        }
    }

    QQC2.Popup {
        id: capturePopup
        y: indicator.height + Kirigami.Units.smallSpacing
        x: indicator.width - width
        width: Kirigami.Units.gridUnit * 21
        padding: Kirigami.Units.largeSpacing
        closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutsideParent
        background: PopupFrame {}

        contentItem: ColumnLayout {
            spacing: Kirigami.Units.largeSpacing
            Kirigami.Heading {
                level: 4
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: indicator.tab ? indicator.tab.host : ""
                elide: Text.ElideMiddle
            }
            Repeater {
                model: [
                    { on: indicator.camOn, icon: "camera-web", name: "Câmera",
                      hot: indicator.capture && indicator.capture.cameraActive },
                    { on: indicator.micOn, icon: "audio-input-microphone", name: "Microfone",
                      hot: indicator.capture && indicator.capture.micActive },
                    { on: indicator.screenOn, icon: "video-display", name: "Compartilhamento de tela", hot: true },
                ]
                delegate: RowLayout {
                    required property var modelData
                    visible: modelData.on
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.largeSpacing
                    Kirigami.Icon { source: modelData.icon; implicitWidth: Kirigami.Units.iconSizes.smallMedium; implicitHeight: implicitWidth }
                    QQC2.Label {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: modelData.name
                    }
                    QQC2.Label {
                        textFormat: Text.PlainText
                        text: modelData.hot ? "em uso agora" : "liberado, sem uso"
                        color: modelData.hot ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.disabledTextColor
                        font.weight: modelData.hot ? Font.DemiBold : Font.Normal
                    }
                }
            }
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                font: Kirigami.Theme.smallFont
                opacity: 0.7
                text: indicator.tab && indicator.tab.captureState.always
                      ? "Este site está em “Sempre permitir”. O acesso acaba quando você fechar as abas dele."
                      : "Permitido só desta vez: acaba quando a página recarregar, mudar de site ou a aba fechar."
            }
            QQC2.Button {
                Layout.fillWidth: true
                text: "Desligar agora"
                icon.name: "media-playback-stop"
                highlighted: true
                onClicked: { indicator.tab.stopCapture(); capturePopup.close() }
            }
            QQC2.Button {
                Layout.fillWidth: true
                text: "Desligar e bloquear este site"
                icon.name: "dialog-cancel"
                onClicked: {
                    const origin = indicator.tab.origin, priv = indicator.tab.incognito
                    indicator.tab.stopCapture()
                    indicator.permissions.blockMedia(origin, priv)
                    capturePopup.close()
                }
            }
            QQC2.Button {
                Layout.fillWidth: true
                flat: true
                text: "Gerenciar permissões…"
                icon.name: "configure"
                onClicked: { capturePopup.close(); indicator.sitePermissionsRequested(indicator.tab.origin) }
            }
        }
    }
}
