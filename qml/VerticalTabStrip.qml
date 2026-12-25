// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "Text.js" as T

// Lista de abas na lateral (modo de abas verticais). Reaproveita os mesmos sinais da faixa
// horizontal (TabStrip) para o Main.qml não precisar saber qual das duas está em uso.
// Reordenar é por arrasto vertical; tirar a aba para uma janela nova é pelo menu do botão direito.
Rectangle {
    id: strip

    property var model
    property var tabItems: []
    property int currentIndex: 0
    property color activeColor: Kirigami.Theme.backgroundColor
    property bool audioWaves: false            // onda de áudio na aba que está tocando
    property int audioWaveStyle: 0             // 0 = linhas, 1 = gauss
    readonly property color incognitoColor: "#8e44ad"

    // Recolhido = só favicons. Abre/fecha só pelo botão no topo (sem auto-expandir por hover).
    property bool collapsed: false
    readonly property bool expanded: !collapsed
    readonly property real collapsedWidth: rowHeight + Kirigami.Units.smallSpacing * 2

    signal selected(int index)
    signal closeRequested(int index)
    signal newTabRequested()
    signal detachRequested(int index, real globalX, real globalY)
    signal splitRequested(int index)
    signal moveRequested(int from, int to)
    signal collapseToggled()

    Kirigami.Theme.colorSet: Kirigami.Theme.Header
    Kirigami.Theme.inherit: false
    color: Kirigami.Theme.backgroundColor

    readonly property int rowHeight: Math.round(Kirigami.Units.gridUnit * 2.1)

    function ensureVisible() {
        Qt.callLater(() => list.positionViewAtIndex(strip.currentIndex, ListView.Contain))
    }
    onCurrentIndexChanged: ensureVisible()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing

        // Recolher / fixar o painel (só favicones ↔ completo)
        QQC2.ToolButton {
            Layout.fillWidth: true
            flat: true
            icon.name: strip.collapsed ? "arrow-right-double" : "arrow-left-double"
            text: strip.expanded ? (strip.collapsed ? "Fixar painel" : "Recolher") : ""
            display: strip.expanded ? QQC2.AbstractButton.TextBesideIcon : QQC2.AbstractButton.IconOnly
            onClicked: strip.collapseToggled()
            QQC2.ToolTip.text: strip.collapsed ? "Fixar o painel aberto" : "Recolher para só os favicones"
            QQC2.ToolTip.visible: hovered; QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
        }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 2
            reuseItems: true
            model: strip.model
            boundsBehavior: Flickable.StopAtBounds
            onCountChanged: strip.ensureVisible()

            // Roda do mouse rola a lista quando as abas não cabem
            QQC2.ScrollBar.vertical: QQC2.ScrollBar { policy: QQC2.ScrollBar.AsNeeded }

            displaced: Transition {
                NumberAnimation { properties: "y"; duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic }
            }

            delegate: Item {
                id: tabItem
                required property int index
                readonly property var page: strip.tabItems.length, strip.tabItems[index]
                readonly property bool current: index === strip.currentIndex
                readonly property bool blank: !page || page.isBlank
                readonly property bool incognito: page && page.incognito
                readonly property bool loading: page && page.view.loading
                readonly property bool audible: page && page.view.recentlyAudible
                readonly property bool muted: page && page.view.audioMuted
                readonly property bool sleeping: page !== null && page !== undefined && page.sleeping === true
                readonly property bool discarded: page !== null && page !== undefined && page.discarded === true
                readonly property string title: blank ? (incognito ? "Aba anônima" : "Nova aba")
                                                      : (page.pageTitle || T.displayUrl(page.pageUrl))

                width: list.width
                height: strip.rowHeight
                z: dragging ? 10 : 0

                // Arrastar na vertical reordena
                readonly property bool dragging: drag.active
                transform: Translate { y: tabItem.dragging ? drag.activeTranslation.y : 0 }
                opacity: dragging ? 0.85 : 1

                DragHandler {
                    id: drag
                    target: null
                    acceptedButtons: Qt.LeftButton
                    dragThreshold: Kirigami.Units.gridUnit * 0.6
                    yAxis.enabled: true
                    xAxis.enabled: false
                    onActiveChanged: {
                        if (active) { strip.selected(tabItem.index); return }
                        const step = tabItem.height + list.spacing
                        const to = Math.max(0, Math.min(list.count - 1, tabItem.index + Math.round(lastY / step)))
                        if (to !== tabItem.index) strip.moveRequested(tabItem.index, to)
                    }
                    property real lastY: 0
                    onActiveTranslationChanged: lastY = activeTranslation.y
                }

                Rectangle {
                    anchors.fill: parent
                    radius: Kirigami.Units.cornerRadius
                    color: tabItem.current ? (tabItem.incognito ? Qt.tint(strip.activeColor, Qt.alpha(strip.incognitoColor, 0.35)) : strip.activeColor)
                         : tabItem.incognito ? Qt.alpha(strip.incognitoColor, hover.hovered ? 0.25 : 0.15)
                         : hover.hovered ? Qt.alpha(Kirigami.Theme.textColor, 0.08) : "transparent"
                    border.color: tabItem.current ? (tabItem.incognito ? Qt.alpha(strip.incognitoColor, 0.6) : Qt.alpha(Kirigami.Theme.textColor, 0.12)) : "transparent"
                    Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
                }

                // Onda de áudio: aparece na aba que está tocando, atrás do ícone e do título.
                AudioWave {
                    anchors.fill: parent
                    anchors.margins: 2
                    visible: strip.audioWaves && tabItem.audible && !tabItem.muted && tabItem.page
                    level: tabItem.page ? tabItem.page.audioLevel : 0
                    tone: tabItem.page ? tabItem.page.audioTone : 0
                    style: strip.audioWaveStyle
                    opacity: tabItem.current ? 0.95 : 0.7
                }

                HoverHandler { id: hover }
                TapHandler { acceptedButtons: Qt.LeftButton; onTapped: strip.selected(tabItem.index) }
                TapHandler { acceptedButtons: Qt.MiddleButton; onTapped: strip.closeRequested(tabItem.index) }
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: tabMenu.popup() }

                QQC2.Menu {
                    id: tabMenu
                    QQC2.MenuItem {
                        text: "Mover para nova janela"; icon.name: "window-new"
                        enabled: list.count > 1
                        onTriggered: strip.detachRequested(tabItem.index, -1, -1)
                    }
                    QQC2.MenuItem {
                        text: "Abrir lado a lado"; icon.name: "view-split-left-right"
                        onTriggered: strip.splitRequested(tabItem.index)
                    }
                    QQC2.MenuItem {
                        text: tabItem.muted ? "Ativar som da aba" : "Silenciar aba"
                        icon.name: tabItem.muted ? "audio-volume-high" : "audio-volume-muted"
                        visible: tabItem.audible || tabItem.muted
                        height: visible ? implicitHeight : 0
                        onTriggered: tabItem.page.view.audioMuted = !tabItem.muted
                    }
                    QQC2.MenuItem {
                        text: "Recarregar"; icon.name: "view-refresh"
                        enabled: !tabItem.blank
                        onTriggered: tabItem.page.view.reload()
                    }
                    QQC2.MenuSeparator {}
                    QQC2.MenuItem { text: "Fechar aba"; icon.name: "window-close"; onTriggered: strip.closeRequested(tabItem.index) }
                }

                QQC2.ToolTip.visible: hover.hovered && !tabItem.dragging
                QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay * 2
                QQC2.ToolTip.text: T.plain(title) + (discarded ? "\nFora da memória para economizar recursos: recarrega ao abrir"
                                                     : sleeping ? "\nEm repouso: não usa processador até você voltar" : "")

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: strip.expanded ? Kirigami.Units.smallSpacing + Kirigami.Units.smallSpacing : 0
                    anchors.rightMargin: Kirigami.Units.smallSpacing
                    spacing: Kirigami.Units.smallSpacing

                    Item {
                        implicitWidth: Kirigami.Units.iconSizes.small
                        implicitHeight: implicitWidth
                        // Recolhido: o ícone fica centralizado na faixa estreita (só favicones).
                        Layout.fillWidth: !strip.expanded
                        Layout.alignment: Qt.AlignVCenter
                        QQC2.BusyIndicator {
                            anchors.centerIn: parent
                            width: Kirigami.Units.iconSizes.small; height: width
                            padding: 0; running: tabItem.loading; visible: running
                        }
                        FavIcon {
                            id: favicon
                            anchors.centerIn: parent
                            width: Kirigami.Units.iconSizes.small; height: width
                            tab: tabItem.page && !tabItem.blank ? tabItem.page : null
                            visible: !tabItem.loading && ok
                        }
                        Kirigami.Icon {
                            anchors.centerIn: parent
                            width: Kirigami.Units.iconSizes.small; height: width
                            visible: !tabItem.loading && !favicon.visible
                            source: tabItem.incognito && tabItem.blank ? "view-private" : tabItem.blank ? "tab-new" : "globe"
                        }
                        Kirigami.Icon {
                            visible: tabItem.incognito && !tabItem.blank
                            source: "view-private"
                            width: favicon.width * 0.7; height: width
                            anchors.right: favicon.right; anchors.bottom: favicon.bottom; anchors.margins: -width * 0.3
                        }
                    }

                    QQC2.Label {
                        textFormat: Text.PlainText
                        Layout.fillWidth: true
                        visible: strip.expanded
                        text: tabItem.title
                        elide: Text.ElideRight
                        opacity: tabItem.current ? 1 : tabItem.sleeping ? 0.45 : 0.75
                    }

                    SmallButton {
                        visible: strip.expanded && (tabItem.audible || tabItem.muted)
                        icon.name: tabItem.muted ? "audio-volume-muted" : "audio-volume-high"
                        onClicked: tabItem.page.view.audioMuted = !tabItem.muted
                        QQC2.ToolTip.text: tabItem.muted ? "Ativar som da aba" : "Silenciar aba"
                    }
                    SmallButton {
                        visible: strip.expanded
                        icon.name: "window-close"
                        opacity: tabItem.current || hover.hovered ? 1 : 0
                        onClicked: strip.closeRequested(tabItem.index)
                        QQC2.ToolTip.text: "Fechar aba (Ctrl+W)"
                    }
                }
            }
        }

        QQC2.Button {
            Layout.fillWidth: true
            flat: true
            icon.name: "list-add"
            text: strip.expanded ? "Nova aba" : ""
            display: strip.expanded ? QQC2.AbstractButton.TextBesideIcon : QQC2.AbstractButton.IconOnly
            onClicked: strip.newTabRequested()
            QQC2.ToolTip.text: "Nova aba (Ctrl+T)"; QQC2.ToolTip.visible: hovered; QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
        }
    }

    component SmallButton: QQC2.ToolButton {
        implicitWidth: strip.rowHeight - Kirigami.Units.smallSpacing * 2
        implicitHeight: implicitWidth
        padding: 0
        flat: true
        icon.width: Kirigami.Units.iconSizes.small * 0.875
        icon.height: Kirigami.Units.iconSizes.small * 0.875
        QQC2.ToolTip.visible: hovered && QQC2.ToolTip.text !== ""
        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
        Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
    }
}
