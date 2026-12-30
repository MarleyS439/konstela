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
    property var groupInfo: ({})
    signal groupToggled(string id)
    signal dragReleased(int from, int to, int steps)
    // Conta só as abas visíveis (as de grupos recolhidos não ocupam espaço)
    function visibleTarget(from, steps) {
        const shown = []
        for (let i = 0; i < tabItems.length; i++)
            if (i === from || (tabItems[i] && !tabItems[i].tabGroupCollapsed)) shown.push(i)
        return shown[Math.max(0, Math.min(shown.length - 1, shown.indexOf(from) + steps))]
    }
    signal groupMenuRequested(string id)
    property var selectedTabs: []              // abas marcadas (clique + Shift/Ctrl+clique)
    property int currentIndex: 0
    property color activeColor: Kirigami.Theme.backgroundColor
    property bool audioWaves: false            // onda de áudio na aba que está tocando
    property int audioWaveStyle: 0             // 0 = linhas, 1 = gauss
    readonly property color incognitoColor: "#8e44ad"
    readonly property bool hasMultiSelection: selectedTabs.length > 1
    readonly property bool anySelectedGrouped: selectedTabs.some(t => t && t.tabGroupId !== "")

    // Recolhido = só favicons. Abre/fecha só pelo botão no topo (sem auto-expandir por hover).
    property bool collapsed: false
    readonly property bool expanded: !collapsed
    readonly property real collapsedWidth: rowHeight + Kirigami.Units.smallSpacing * 2

    signal selected(int index)
    signal tabClicked(int index, int modifiers)
    signal contextRequested(int index)
    signal groupSelectionRequested()
    signal ungroupSelectionRequested()
    signal splitSelectionRequested()
    signal ungroupRequested(int index)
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
            text: strip.collapsed ? "Fixar painel" : "Recolher"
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
            spacing: 0
            cacheBuffer: 100000      // todas as abas montadas: tamanho do conteúdo exato
            model: strip.model
            boundsBehavior: Flickable.StopAtBounds
            onCountChanged: strip.ensureVisible()

            // Roda do mouse rola a lista quando as abas não cabem
            QQC2.ScrollBar.vertical: QQC2.ScrollBar { policy: QQC2.ScrollBar.AsNeeded }


            delegate: Item {
                id: tabItem
                readonly property bool folded: !!(page && page.tabGroupCollapsed)
                readonly property var headerInfo: grouped && (index === 0 || !strip.tabItems[index - 1]
                        || strip.tabItems[index - 1].tabGroupId !== page.tabGroupId) ? (strip.groupInfo[page.tabGroupId] || null) : null
                visible: !folded || headerInfo !== null
                property bool fromHeader: false
                required property int index
                readonly property var page: strip.tabItems.length, strip.tabItems[index]
                readonly property bool current: index === strip.currentIndex
                readonly property bool blank: !page || page.isBlank
                readonly property bool incognito: !!(page && page.incognito)
                readonly property bool loading: !!(page && page.view && page.view.loading)
                readonly property bool audible: !!(page && page.view && page.view.recentlyAudible)
                readonly property bool muted: !!(page && page.view && page.view.audioMuted)
                readonly property bool sleeping: page !== null && page !== undefined && page.sleeping === true
                readonly property bool discarded: page !== null && page !== undefined && page.discarded === true
                readonly property bool selected: strip.hasMultiSelection && page !== null && page !== undefined
                                                 && strip.selectedTabs.indexOf(page) >= 0
                readonly property bool grouped: page !== null && page !== undefined && page.tabGroupId !== ""
                readonly property color groupColor: grouped && page.tabGroupColor ? page.tabGroupColor : "transparent"
                readonly property string title: blank ? (incognito ? "Aba anônima" : "Nova aba")
                                                      : (page.pageTitle || T.displayUrl(page.pageUrl))

                width: list.width
                height: headerSize + (folded ? 0 : strip.rowHeight + 2)
                readonly property real headerSize: headerInfo ? strip.rowHeight + 2 : 0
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
                        if (active) tabItem.fromHeader = centroid.pressPosition.y < tabItem.headerSize
                        if (active) { strip.selected(tabItem.index); return }
                        const steps = Math.round(lastY / (strip.rowHeight + 2))
                        if (steps !== 0 && !tabItem.fromHeader)
                            strip.dragReleased(tabItem.index, strip.visibleTarget(tabItem.index, steps), steps)
                    }
                    property real lastY: 0
                    onActiveTranslationChanged: lastY = activeTranslation.y
                }

                GroupHeader {
                    info: tabItem.headerInfo
                    visible: info !== null
                    width: strip.expanded ? tabItem.width : strip.rowHeight
                    height: strip.rowHeight
                    onToggled: strip.groupToggled(tabItem.page.tabGroupId)
                    onMenuRequested: strip.groupMenuRequested(tabItem.page.tabGroupId)
                }
                Item {
                    id: body
                    y: tabItem.headerSize
                    width: parent.width
                    height: strip.rowHeight
                    visible: !tabItem.folded
                    Rectangle {
                        id: tabBackground
                        anchors.fill: parent
                        radius: Kirigami.Units.cornerRadius
                        color: tabItem.selected ? Qt.alpha(Kirigami.Theme.highlightColor, 0.26)
                             : tabItem.current ? (tabItem.incognito ? Qt.tint(strip.activeColor, Qt.alpha(strip.incognitoColor, 0.35)) : strip.activeColor)
                             : tabItem.grouped ? Qt.alpha(tabItem.groupColor, hover.hovered ? 0.30 : 0.17)
                             : tabItem.incognito ? Qt.alpha(strip.incognitoColor, hover.hovered ? 0.25 : 0.15)
                             : hover.hovered ? Qt.alpha(Kirigami.Theme.textColor, 0.08) : "transparent"
                        border.width: tabItem.selected || tabItem.grouped || tabItem.current ? 1 : 0
                        border.color: tabItem.selected ? Kirigami.Theme.highlightColor
                                    : tabItem.grouped ? Qt.alpha(tabItem.groupColor, 0.75)
                                    : tabItem.current ? (tabItem.incognito ? Qt.alpha(strip.incognitoColor, 0.6) : Qt.alpha(Kirigami.Theme.textColor, 0.12))
                                    : "transparent"
                        Behavior on color { enabled: !tabItem.selected && !tabItem.grouped; ColorAnimation { duration: Kirigami.Units.shortDuration } }
                    }
                    // Faixa colorida do grupo de abas (lado esquerdo na lista vertical)
                    Rectangle {
                        visible: tabItem.grouped
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.topMargin: 4
                        anchors.bottomMargin: 4
                        width: 4
                        radius: 2
                        color: tabItem.groupColor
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
                    MouseArea {
                        id: clickArea
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        onClicked: (mouse) => {
                            if (mouse.button === Qt.LeftButton) strip.tabClicked(tabItem.index, mouse.modifiers)
                            else if (mouse.button === Qt.MiddleButton) strip.closeRequested(tabItem.index)
                        }
                        onPressed: (mouse) => {
                            if (mouse.button === Qt.RightButton) {
                                strip.contextRequested(tabItem.index)
                                tabMenu.popup()
                            }
                        }
                    }

                    QQC2.Menu {
                        id: tabMenu
                        QQC2.MenuItem {
                            visible: tabItem.selected && strip.hasMultiSelection
                            text: "Agrupar " + strip.selectedTabs.length + " abas selecionadas"; icon.name: "folder-new"
                            onTriggered: strip.groupSelectionRequested()
                        }
                        QQC2.MenuItem {
                            visible: tabItem.selected && strip.hasMultiSelection
                            text: "Abrir selecionadas lado a lado"; icon.name: "view-split-left-right"
                            enabled: strip.selectedTabs.length === 2
                            onTriggered: strip.splitSelectionRequested()
                        }
                        QQC2.MenuItem {
                            visible: tabItem.selected && strip.hasMultiSelection && strip.anySelectedGrouped
                            text: "Desagrupar abas selecionadas"; icon.name: "list-remove"
                            onTriggered: strip.ungroupSelectionRequested()
                        }
                        QQC2.MenuSeparator { visible: tabItem.selected && strip.hasMultiSelection }
                        QQC2.MenuItem {
                            text: "Mover para nova janela"; icon.name: "window-new"
                            enabled: list.count > 1
                            onTriggered: strip.detachRequested(tabItem.index, -1, -1)
                        }
                        QQC2.MenuItem {
                            text: "Abrir lado a lado"; icon.name: "view-split-left-right"
                            visible: !(tabItem.selected && strip.hasMultiSelection)
                            onTriggered: strip.splitRequested(tabItem.index)
                        }
                        QQC2.MenuItem {
                            visible: tabItem.grouped
                            text: "Remover do grupo"; icon.name: "list-remove"
                            onTriggered: strip.ungroupRequested(tabItem.index)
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
                    QQC2.ToolTip.text: (tabItem.grouped && tabItem.page && tabItem.page.tabGroupName
                                          ? "[" + tabItem.page.tabGroupName + "] " : "")
                                       + T.plain(title) + (discarded ? "\nFora da memória para economizar recursos: recarrega ao abrir"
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

                        ColumnLayout {
                            Layout.fillWidth: true
                            visible: strip.expanded
                            spacing: 0
                            QQC2.Label {
                                textFormat: Text.PlainText
                                Layout.fillWidth: true
                                text: tabItem.title
                                elide: Text.ElideRight
                                font.bold: tabItem.current
                                opacity: tabItem.current || tabItem.selected ? 1 : tabItem.sleeping ? 0.45 : 0.78
                            }
                            QQC2.Label {
                                visible: tabItem.grouped
                                Layout.fillWidth: true
                                text: tabItem.grouped ? (tabItem.page.tabGroupName || "Grupo") : ""
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: tabItem.groupColor
                                font.pixelSize: Math.max(9, Math.round(Kirigami.Units.gridUnit * 0.58))
                                opacity: 0.85
                            }
                        }

                        SmallButton {
                            visible: strip.expanded && (tabItem.audible || tabItem.muted)
                            icon.name: tabItem.muted ? "audio-volume-muted" : "audio-volume-high"
                            text: tabItem.muted ? "Ativar som da aba" : "Silenciar aba"
                            onClicked: tabItem.page.view.audioMuted = !tabItem.muted
                            QQC2.ToolTip.text: text
                        }
                        SmallButton {
                            visible: strip.expanded
                            icon.name: "window-close"
                            text: "Fechar aba"
                            opacity: tabItem.current || tabItem.selected || hover.hovered ? 1 : 0.55
                            onClicked: strip.closeRequested(tabItem.index)
                            QQC2.ToolTip.text: "Fechar aba (Ctrl+W)"
                        }
                    }
                }
            }
        }

        QQC2.Button {
            Layout.fillWidth: true
            flat: true
            icon.name: "list-add"
            text: "Nova aba"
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
        display: QQC2.AbstractButton.IconOnly
        icon.width: Kirigami.Units.iconSizes.small * 0.875
        icon.height: Kirigami.Units.iconSizes.small * 0.875
        QQC2.ToolTip.visible: hovered && QQC2.ToolTip.text !== ""
        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
        Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
    }
}
