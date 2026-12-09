// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Botão de mídia na barra: aparece quando alguma aba tem áudio/vídeo e abre um painel
// com tocar/pausar, ±10 s, silenciar e ir para a aba — sem precisar caçar a aba certa.
QQC2.ToolButton {
    id: button

    property var tabRepeater
    property int tabCount: 0
    signal activateTab(int index)

    readonly property var mediaTabs: {
        const out = []
        tabCount
        for (let i = 0; i < tabRepeater.count; i++) {
            const t = tabRepeater.itemAt(i)
            if (t && t.hasMedia) out.push(i)              // só mídia real (não "apenas audível", ex.: chamadas)
        }
        return out
    }
    readonly property bool anyPlaying: mediaTabs.some(i => {
        const t = tabRepeater.itemAt(i)
        return t && t.media.playing
    })

    // Toca/pausa a aba de mídia mais recente (teclas de mídia, clique do meio)
    function toggleLatest() {
        if (mediaTabs.length === 0) return
        const playing = mediaTabs.filter(i => tabRepeater.itemAt(i).media.playing)
        if (playing.length > 0) playing.forEach(i => tabRepeater.itemAt(i).mediaPause())
        else tabRepeater.itemAt(mediaTabs[mediaTabs.length - 1]).mediaToggle()
    }

    visible: mediaTabs.length > 0
    onVisibleChanged: if (!visible) panel.close()
    // Esc fecha o painel mesmo com o foco na página
    Shortcut { sequence: "Escape"; enabled: panel.visible; onActivated: panel.close() }
    icon.name: anyPlaying ? "media-playback-playing" : "media-playback-paused"
    checkable: false
    down: panel.visible || pressed
    onClicked: panel.visible ? panel.close() : panel.open()
    QQC2.ToolTip.text: "Mídia tocando (clique do meio: tocar/pausar)"
    QQC2.ToolTip.visible: hovered && !panel.visible
    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
    TapHandler { acceptedButtons: Qt.MiddleButton; onTapped: button.toggleLatest() }

    // Animação discreta enquanto toca
    SequentialAnimation on opacity {
        running: button.anyPlaying && !panel.visible
        loops: Animation.Infinite
        NumberAnimation { to: 0.6; duration: 900; easing.type: Easing.InOutSine }
        NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
        onRunningChanged: if (!running) button.opacity = 1
    }

    function fmt(sec) {
        sec = Math.max(0, Math.floor(sec || 0))
        const h = Math.floor(sec / 3600), m = Math.floor(sec / 60) % 60, s = sec % 60
        return (h ? h + ":" + String(m).padStart(2, "0") : m) + ":" + String(s).padStart(2, "0")
    }

    QQC2.Popup {
        id: panel
        y: button.height + Kirigami.Units.smallSpacing
        x: button.width - width
        width: Kirigami.Units.gridUnit * 22
        padding: Kirigami.Units.largeSpacing
        modal: false
        dim: false
        focus: true
        closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutsideParent
        onOpened: refresh.restart()
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Kirigami.Units.shortDuration } }
        exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Kirigami.Units.shortDuration } }

        // Atualiza título e tempo enquanto o painel está aberto
        Timer {
            id: refresh
            interval: 1000
            repeat: true
            triggeredOnStart: true
            running: panel.visible
            onTriggered: { for (const i of button.mediaTabs) button.tabRepeater.itemAt(i).refreshMedia() }
        }

        background: Kirigami.ShadowedRectangle {
            Kirigami.Theme.colorSet: Kirigami.Theme.View
            Kirigami.Theme.inherit: false
            color: Kirigami.Theme.backgroundColor
            radius: Kirigami.Units.cornerRadius
            border.width: 1
            border.color: Qt.alpha(Kirigami.Theme.textColor, 0.15)
            shadow.size: Kirigami.Units.gridUnit
            shadow.yOffset: 2
            shadow.color: Qt.rgba(0, 0, 0, 0.3)
        }

        contentItem: ColumnLayout {
            spacing: Kirigami.Units.largeSpacing

            Repeater {
                model: button.mediaTabs
                delegate: ColumnLayout {
                    id: row
                    required property int modelData
                    readonly property var tab: button.tabRepeater.itemAt(modelData)
                    readonly property var m: tab ? tab.media : ({})
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    RowLayout {
                        spacing: Kirigami.Units.largeSpacing
                        // Capa (artwork) ou favicon
                        Rectangle {
                            implicitWidth: Kirigami.Units.iconSizes.large
                            implicitHeight: implicitWidth
                            radius: Kirigami.Units.cornerRadius
                            color: Qt.alpha(Kirigami.Theme.highlightColor, 0.15)
                            clip: true
                            Image {
                                id: art
                                anchors.fill: parent
                                // Só imagem embutida: arquivo local ou rede nunca (ver BrowserTab.refreshMedia)
                                source: row.m.art && /^data:image\//i.test(row.m.art) ? row.m.art : ""
                                fillMode: Image.PreserveAspectCrop
                                visible: status === Image.Ready
                            }
                            FavIcon {
                                anchors.centerIn: parent
                                width: Kirigami.Units.iconSizes.smallMedium
                                height: width
                                visible: !art.visible
                                tab: row.tab
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            QQC2.Label {
                                Layout.fillWidth: true
                                text: row.m.title || (row.tab ? row.tab.view.title : "")
                                elide: Text.ElideRight
                                font.weight: Font.DemiBold
                                textFormat: Text.PlainText
                            }
                            QQC2.Label {
                                Layout.fillWidth: true
                                text: [row.m.artist || "", row.m.album || "", row.tab ? row.tab.host : ""].filter(x => x).join(" · ")
                                elide: Text.ElideRight
                                opacity: 0.6
                                font: Kirigami.Theme.smallFont
                                textFormat: Text.PlainText
                            }
                        }
                    }

                    // Progresso
                    RowLayout {
                        visible: (row.m.duration || 0) > 0
                        Layout.fillWidth: true
                        QQC2.Label { text: button.fmt(row.m.time); font: Kirigami.Theme.smallFont; opacity: 0.7 }
                        QQC2.Slider {
                            Layout.fillWidth: true
                            from: 0
                            to: row.m.duration || 1
                            value: pressed ? value : (row.m.time || 0)
                            onMoved: row.tab.mediaSeekTo(value)
                        }
                        QQC2.Label { text: button.fmt(row.m.duration); font: Kirigami.Theme.smallFont; opacity: 0.7 }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        QQC2.ToolButton {
                            icon.name: "media-seek-backward"
                            onClicked: row.tab.mediaSeek(-10)
                            QQC2.ToolTip.text: "Voltar 10 s"; QQC2.ToolTip.visible: hovered
                        }
                        QQC2.ToolButton {
                            icon.name: row.m.playing ? "media-playback-pause" : "media-playback-start"
                            icon.width: Kirigami.Units.iconSizes.medium
                            icon.height: Kirigami.Units.iconSizes.medium
                            enabled: (row.m.count || 0) > 0
                            onClicked: row.tab.mediaToggle()
                            QQC2.ToolTip.text: row.m.playing ? "Pausar" : "Tocar"; QQC2.ToolTip.visible: hovered
                        }
                        QQC2.ToolButton {
                            icon.name: "media-seek-forward"
                            onClicked: row.tab.mediaSeek(10)
                            QQC2.ToolTip.text: "Avançar 10 s"; QQC2.ToolTip.visible: hovered
                        }
                        QQC2.ToolButton {
                            // Repetir: destaca quando ligado
                            icon.name: "media-playlist-repeat"
                            checkable: true
                            checked: row.m.loop === true
                            onToggled: row.tab.mediaSetLoop(checked)
                            QQC2.ToolTip.text: checked ? "Repetir ligado" : "Repetir"; QQC2.ToolTip.visible: hovered
                        }
                        QQC2.ToolButton {
                            icon.name: row.tab && row.tab.view.audioMuted ? "audio-volume-muted" : "audio-volume-high"
                            onClicked: row.tab.view.audioMuted = !row.tab.view.audioMuted
                            QQC2.ToolTip.text: row.tab && row.tab.view.audioMuted ? "Ativar som" : "Silenciar"; QQC2.ToolTip.visible: hovered
                        }
                        QQC2.ToolButton {
                            icon.name: "go-jump"
                            onClicked: { button.activateTab(row.modelData); panel.close() }
                            QQC2.ToolTip.text: "Ir para a aba"; QQC2.ToolTip.visible: hovered
                        }
                    }
                    Kirigami.Separator { Layout.fillWidth: true; visible: row.modelData !== button.mediaTabs[button.mediaTabs.length - 1] }
                }
            }
            QQC2.Button {
                Layout.alignment: Qt.AlignRight
                visible: button.mediaTabs.length > 1
                flat: true
                text: "Pausar tudo"
                icon.name: "media-playback-pause"
                onClicked: { for (const i of button.mediaTabs) button.tabRepeater.itemAt(i).mediaPause() }
            }
        }
    }
}
