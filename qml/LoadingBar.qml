// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import org.kde.kirigami as Kirigami

// Linha de carregamento com pulso, nas cores de destaque do esquema de cores do sistema.
// Enquanto o site não responde, dois feixes atravessam a linha; depois ela avança com o
// progresso, com uma ponta luminosa que pulsa e uma onda de luz correndo por dentro. Ao
// terminar, completa a linha e some devagar. Sem animações no Plasma, fica só a barra.
Item {
    id: bar

    property bool loading: false
    property real progress: 0          // 0 a 100

    implicitHeight: 3
    clip: true

    readonly property color accent: Kirigami.Theme.highlightColor
    readonly property color glow: Qt.lighter(accent, 1.45)
    readonly property bool animated: Kirigami.Units.longDuration > 0
    readonly property bool waiting: loading && progress < 12
    readonly property bool shown: content.opacity > 0

    property real frac: 0              // parte preenchida, de 0 a 1

    function target() { return Math.max(0.03, progress / 100) }

    onProgressChanged: if (loading) frac = Math.max(frac, target())
    onLoadingChanged: {
        if (loading) {
            finish.stop()
            smooth.enabled = false
            frac = target()
            smooth.enabled = true
            content.opacity = 1
        } else if (shown) {
            finish.restart()
        }
    }
    Component.onCompleted: if (loading) { frac = target(); content.opacity = 1 }

    Behavior on frac {
        id: smooth
        enabled: bar.animated
        NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
    }

    SequentialAnimation {
        id: finish
        NumberAnimation { target: bar; property: "frac"; to: 1; duration: bar.animated ? 220 : 0; easing.type: Easing.OutCubic }
        NumberAnimation { target: content; property: "opacity"; to: 0; duration: bar.animated ? 380 : 0; easing.type: Easing.InQuad }
        ScriptAction { script: { smooth.enabled = false; bar.frac = 0; smooth.enabled = true } }
    }

    Item {
        id: content
        anchors.fill: parent
        opacity: 0

        // Trilho
        Rectangle {
            anchors.fill: parent
            color: Qt.alpha(bar.accent, 0.16)
        }

        // Espera: dois feixes de velocidades diferentes, como um pulso varrendo a linha
        Repeater {
            model: [{ size: 0.35, time: 1500, delay: 0 }, { size: 0.18, time: 1500, delay: 650 }]
            delegate: Rectangle {
                required property var modelData
                width: bar.width * modelData.size
                height: bar.height
                radius: height / 2
                visible: bar.waiting && bar.animated
                x: -width
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Qt.alpha(bar.accent, 0) }
                    GradientStop { position: 0.6; color: bar.accent }
                    GradientStop { position: 1; color: bar.glow }
                }
                SequentialAnimation on x {
                    running: parent.visible && bar.shown
                    loops: Animation.Infinite
                    PauseAnimation { duration: modelData.delay }
                    NumberAnimation {
                        from: -bar.width * modelData.size
                        to: bar.width
                        duration: modelData.time
                        easing.type: Easing.InOutCubic
                    }
                    PauseAnimation { duration: 650 - modelData.delay }
                }
            }
        }

        // Progresso
        Rectangle {
            id: fill
            width: bar.width * bar.frac
            height: bar.height
            radius: height / 2
            visible: !bar.waiting || !bar.animated
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(bar.accent, 0.7) }
                GradientStop { position: 1; color: bar.accent }
            }

            // Onda de luz que corre do começo até a ponta
            Rectangle {
                id: wave
                width: Math.min(Kirigami.Units.gridUnit * 6, fill.width * 0.5)
                height: parent.height
                visible: bar.animated && fill.width > Kirigami.Units.gridUnit * 4
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Qt.alpha(bar.glow, 0) }
                    GradientStop { position: 0.5; color: Qt.alpha(bar.glow, 0.75) }
                    GradientStop { position: 1; color: Qt.alpha(bar.glow, 0) }
                }
                NumberAnimation on x {
                    running: wave.visible && bar.shown
                    loops: Animation.Infinite
                    from: -wave.width
                    to: fill.width
                    duration: 1400
                    easing.type: Easing.InOutSine
                }
            }

            // Ponta luminosa que pulsa
            Rectangle {
                id: head
                anchors.right: parent.right
                width: Math.min(Kirigami.Units.gridUnit * 3, fill.width)
                height: parent.height
                radius: height / 2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Qt.alpha(bar.glow, 0) }
                    GradientStop { position: 1; color: bar.glow }
                }
                SequentialAnimation on opacity {
                    running: bar.animated && bar.loading && bar.shown
                    loops: Animation.Infinite
                    NumberAnimation { from: 1; to: 0.35; duration: 650; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 0.35; to: 1; duration: 650; easing.type: Easing.InOutSine }
                }
            }
        }
    }
}
