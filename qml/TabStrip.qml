// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "Text.js" as T

// Faixa de abas compacta, com rolagem pela roda do mouse e setas quando não cabem.
Rectangle {
    id: strip

    property var model
    property var tabItems: []
    property var groupInfo: ({})
    readonly property int shownCount: tabItems.filter(t => t && !t.tabGroupCollapsed).length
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
    property alias listView: list
    property int currentIndex: 0
    property color activeColor: Kirigami.Theme.backgroundColor
    property bool audioWaves: false            // onda de áudio na aba que está tocando
    property int audioWaveStyle: 0             // 0 = linhas, 1 = gauss
    readonly property color incognitoColor: "#8e44ad"
    readonly property color incognitoTint: Qt.alpha(incognitoColor, 0.35)
    readonly property bool hasMultiSelection: selectedTabs.length > 1
    readonly property bool anySelectedGrouped: selectedTabs.some(t => t && t.tabGroupId !== "")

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
    // Arrastar entre janelas (arrastar-e-soltar do sistema: no Wayland é o único jeito de saber
    // em que janela a aba caiu). Main.qml registra o arrasto e decide o que fazer ao soltar.
    signal tabDragStarting(int index)
    signal tabDragFinished(int index, int action)
    property var tabDropHandler: null        // function(tabId, index) → Qt.MoveAction / CopyAction / IgnoreAction
    readonly property string tabMime: "application/x-konstela-tab"
    property int dropIndex: -1               // onde a aba arrastada vai entrar (marcador)

    function dropIndexAt(x) {
        const p = strip.mapToItem(list, x, 0)
        const at = p.x + list.contentX
        let index = 0
        for (let i = 0; i < list.count; i++) {
            const item = list.itemAtIndex(i)
            if (item && at > item.x + item.width / 2) index = i + 1
        }
        return index
    }
    DropArea {
        anchors.fill: parent
        keys: [strip.tabMime]
        onPositionChanged: (drag) => strip.dropIndex = strip.dropIndexAt(drag.x)
        onEntered: (drag) => strip.dropIndex = strip.dropIndexAt(drag.x)
        onExited: strip.dropIndex = -1
        onDropped: (drop) => {
            const index = strip.dropIndexAt(drop.x)
            strip.dropIndex = -1
            const action = strip.tabDropHandler ? strip.tabDropHandler(drop.getDataAsString(strip.tabMime), index) : Qt.IgnoreAction
            if (action === Qt.IgnoreAction) drop.accepted = false
            else drop.accept(action)
        }
    }

    readonly property int tabHeight: Math.round(Kirigami.Units.gridUnit * 1.55)
    property bool wheeling: false
    readonly property bool overflow: list.contentWidth > availableForTabs + 1   // sem contar as setas (evita ciclo)
    // Largura que sobra para as abas (sem as margens e o botão de nova aba)
    readonly property real availableForTabs: width - Kirigami.Units.smallSpacing * 2 - plusButton.width - 2

    implicitHeight: tabHeight + Kirigami.Units.smallSpacing
    Kirigami.Theme.colorSet: Kirigami.Theme.Header
    Kirigami.Theme.inherit: false
    color: Kirigami.Theme.backgroundColor

    // Roda do mouse / gesto no touchpad em qualquer ponto da faixa rola a lista de abas
    // Acumula a partir do destino da animação em curso (cliques rápidos da roda não se perdem)
    function scrollBy(dx, animate) {
        const maxX = Math.max(0, list.contentWidth - list.width)
        const base = scrollAnim.running ? scrollAnim.to : list.contentX
        const to = Math.max(0, Math.min(maxX, base + dx))
        scrollAnim.stop()
        if (animate) {
            scrollAnim.from = list.contentX
            scrollAnim.to = to
            scrollAnim.start()
        } else {
            list.contentX = to
        }
    }
    NumberAnimation {
        id: scrollAnim
        target: list
        property: "contentX"
        duration: Kirigami.Units.shortDuration
        easing.type: Easing.OutCubic
    }
    WheelHandler {
        target: null
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: (event) => {
            let d
            // touchpad já vem suave (sem animação extra); roda do mouse ganha animação curta
            strip.wheeling = event.pixelDelta.x !== 0 || event.pixelDelta.y !== 0
            if (strip.wheeling)                                            // touchpad: movimento suave
                d = Math.abs(event.pixelDelta.x) > Math.abs(event.pixelDelta.y) ? -event.pixelDelta.x : -event.pixelDelta.y
            else                                                           // roda: 120 por “clique”
                d = Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y) ? -event.angleDelta.x : -event.angleDelta.y
            strip.scrollBy(d, !strip.wheeling)
            event.accepted = true
        }
    }

    function ensureVisible() {
        Qt.callLater(() => list.positionViewAtIndex(strip.currentIndex, ListView.Contain))
    }
    onCurrentIndexChanged: ensureVisible()

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Kirigami.Units.smallSpacing
        anchors.topMargin: Kirigami.Units.smallSpacing
        spacing: 0

        SmallButton {
            visible: strip.overflow
            icon.name: "arrow-left"
            text: "Rolar abas para a esquerda"
            enabled: !list.atXBeginning
            onClicked: strip.scrollBy(-list.width * 0.6, true)
            QQC2.ToolTip.text: text
        }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.preferredWidth: contentWidth
            Layout.preferredHeight: strip.tabHeight
            Layout.maximumWidth: contentWidth
            orientation: ListView.Horizontal
            clip: true
            spacing: 0
            cacheBuffer: 100000      // todas as abas montadas: tamanho do conteúdo exato
            boundsBehavior: Flickable.StopAtBounds
            interactive: false          // arrastar move a aba; a rolagem é pela roda e pelas setas
            model: strip.model
            onCountChanged: strip.ensureVisible()

            // Marcador de onde a aba arrastada vai entrar (coordenadas do conteúdo da lista)
            Rectangle {
                z: 20
                visible: strip.dropIndex >= 0
                width: 3
                radius: 1
                height: list.height
                color: Kirigami.Theme.highlightColor
                x: {
                    const next = list.itemAtIndex(strip.dropIndex), last = list.itemAtIndex(list.count - 1)
                    return Math.max(0, (next ? next.x : last ? last.x + last.width : 0) - width / 2)
                }
            }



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
                readonly property string title: blank ? (incognito ? "Aba anônima" : "Nova aba") : (page.pageTitle || T.displayUrl(page.pageUrl))

                // Arrastar: na horizontal reordena; para fora da faixa vira arrasto do sistema, que
                // pode cair na faixa de outra janela (a aba muda de janela) ou fora (janela nova).
                readonly property bool dragging: drag.active && !systemDrag
                readonly property bool tearing: drag.active && !systemDrag && Math.abs(drag.activeTranslation.y) > strip.tabHeight * 1.5
                property bool systemDrag: false
                z: dragging ? 10 : 0
                transform: Translate {
                    x: tabItem.dragging ? drag.activeTranslation.x : 0
                    y: tabItem.dragging ? drag.activeTranslation.y : 0
                }
                opacity: tearing || systemDrag ? 0.5 : 1

                Drag.dragType: Drag.Automatic
                Drag.supportedActions: Qt.MoveAction | Qt.CopyAction
                Drag.mimeData: ({ "application/x-konstela-tab": tabItem.page ? tabItem.page.tabId : "" })
                Drag.onDragFinished: (action) => {
                    tabItem.systemDrag = false
                    drag.enabled = false                  // o soltar ficou com o arrasto do sistema:
                    drag.enabled = true                   // reinicia o DragHandler
                    strip.tabDragFinished(tabItem.index, action)
                }
                function startSystemDrag() {
                    systemDrag = true
                    strip.tabDragStarting(tabItem.index)
                    Drag.active = true
                }
                Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
                DragHandler {
                    id: drag
                    target: null
                    acceptedButtons: Qt.LeftButton
                    // Limiar maior: um clique com micro-movimento não vira mais arrasto (a aba
                    // clicada deixava de "pular"/piscar ao selecionar)
                    dragThreshold: Kirigami.Units.gridUnit * 1.3
                    onActiveChanged: {
                        if (active) tabItem.fromHeader = centroid.pressPosition.x < tabItem.headerSize
                        if (active) {
                            strip.selected(tabItem.index)
                            // miniatura da aba para acompanhar o cursor
                            tabItem.grabToImage(r => tabItem.Drag.imageSource = r.url)
                            return
                        }
                        if (tabItem.systemDrag) return       // quem decide é o Drag.onDragFinished
                        const t = activeTranslation   // última posição antes de soltar
                        if (tabItem.tearing || Math.abs(lastY) > strip.tabHeight * 1.5) {
                            const g = tabItem.mapToGlobal(lastPos.x, lastPos.y)
                            strip.detachRequested(tabItem.index, g.x, g.y)
                        } else {
                            const steps = Math.round(lastX / (tabItem.tabWidth + 2))
                            if (steps !== 0 && !tabItem.fromHeader)
                                strip.dragReleased(tabItem.index, strip.visibleTarget(tabItem.index, steps), steps)
                        }
                    }
                    property real lastX: 0
                    property real lastY: 0
                    property point lastPos
                    onActiveTranslationChanged: {
                        if (!tabItem.systemDrag && Math.abs(activeTranslation.y) > strip.tabHeight * 1.5) {
                            tabItem.startSystemDrag()
                            return
                        }
                        lastX = activeTranslation.x
                        lastY = activeTranslation.y
                        lastPos = centroid.position
                    }
                }
                // Dica visual ao arrastar para fora
                QQC2.ToolTip {
                    visible: tabItem.tearing
                    text: "Solte numa janela para mover a aba, ou fora para abrir numa janela nova"
                }

                readonly property real headerSize: headerInfo ? Math.min(Kirigami.Units.gridUnit * 10, header.textWidth + Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing * 3) + 2 : 0
                readonly property real tabWidth: Math.floor(Math.max(Kirigami.Units.gridUnit * 8,
                                Math.min(Kirigami.Units.gridUnit * 13,
                                         (strip.availableForTabs - Object.keys(strip.groupInfo).length * Kirigami.Units.gridUnit * 5 - strip.shownCount * 2) / Math.max(1, strip.shownCount))))
                width: headerSize + (folded ? 0 : tabWidth + 2)
                height: list.height

                GroupHeader {
                    id: header
                    info: tabItem.headerInfo
                    visible: info !== null
                    width: Math.max(0, tabItem.headerSize - 2)
                    height: parent.height
                    onToggled: strip.groupToggled(tabItem.page.tabGroupId)
                    onMenuRequested: strip.groupMenuRequested(tabItem.page.tabGroupId)
                }
                Item {
                    id: body
                    x: tabItem.headerSize
                    width: tabItem.tabWidth
                    height: parent.height
                    visible: !tabItem.folded
                    Rectangle {
                        id: tabBackground
                        anchors.fill: parent
                        anchors.bottomMargin: -radius          // cantos de baixo retos
                        radius: Kirigami.Units.cornerRadius
                        color: tabItem.selected ? Qt.alpha(Kirigami.Theme.highlightColor, 0.26)
                             : tabItem.current ? (tabItem.incognito ? Qt.tint(strip.activeColor, strip.incognitoTint) : strip.activeColor)
                             : tabItem.grouped ? Qt.alpha(tabItem.groupColor, hover.hovered ? 0.30 : 0.17)
                             : tabItem.incognito ? Qt.alpha(strip.incognitoColor, hover.hovered ? 0.25 : 0.15)
                             : hover.hovered ? Qt.alpha(Kirigami.Theme.textColor, 0.08) : "transparent"
                        border.width: tabItem.selected || tabItem.grouped || tabItem.current ? 1 : 0
                        border.color: tabItem.selected ? Kirigami.Theme.highlightColor
                                    : tabItem.grouped ? Qt.alpha(tabItem.groupColor, 0.75)
                                    : tabItem.current ? (tabItem.incognito ? Qt.alpha(strip.incognitoColor, 0.6) : Qt.alpha(Kirigami.Theme.textColor, 0.12))
                                    : "transparent"
                        // Realce instantâneo ao trocar de aba: o desbotar da aba anterior parecia um
                        // clique falso nela, e a troca fica mais responsiva sem a animação.
                        Behavior on color { enabled: hover.hovered && !tabItem.selected && !tabItem.grouped; ColorAnimation { duration: Kirigami.Units.shortDuration } }
                    }
                    // Faixa colorida do grupo de abas
                    Rectangle {
                        visible: tabItem.grouped
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 5
                        anchors.rightMargin: 5
                        height: 3
                        radius: 1.5
                        color: tabItem.groupColor
                    }

                    // Onda de áudio: aparece na aba que está tocando, atrás do ícone e do título.
                    AudioWave {
                        anchors.fill: parent
                        anchors.margins: 2
                        anchors.bottomMargin: 0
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
                            text: "Agrupar " + strip.selectedTabs.length + " abas selecionadas"
                            icon.name: "folder-new"
                            onTriggered: strip.groupSelectionRequested()
                        }
                        QQC2.MenuItem {
                            visible: tabItem.selected && strip.hasMultiSelection
                            text: "Abrir selecionadas lado a lado"
                            icon.name: "view-split-left-right"
                            enabled: strip.selectedTabs.length === 2
                            onTriggered: strip.splitSelectionRequested()
                        }
                        QQC2.MenuItem {
                            visible: tabItem.selected && strip.hasMultiSelection && strip.anySelectedGrouped
                            text: "Desagrupar abas selecionadas"
                            icon.name: "list-remove"
                            onTriggered: strip.ungroupSelectionRequested()
                        }
                        QQC2.MenuSeparator { visible: tabItem.selected && strip.hasMultiSelection }
                        QQC2.MenuItem {
                            text: "Mover para nova janela"
                            icon.name: "window-new"
                            enabled: list.count > 1
                            onTriggered: strip.detachRequested(tabItem.index, -1, -1)
                        }
                        QQC2.MenuItem {
                            text: "Abrir lado a lado"
                            icon.name: "view-split-left-right"
                            visible: !(tabItem.selected && strip.hasMultiSelection)
                            onTriggered: strip.splitRequested(tabItem.index)
                        }
                        QQC2.MenuItem {
                            visible: tabItem.grouped
                            text: "Remover do grupo"
                            icon.name: "list-remove"
                            onTriggered: strip.ungroupRequested(tabItem.index)
                        }
                        QQC2.MenuItem {
                            text: tabItem.muted ? "Ativar som da aba" : "Silenciar aba"
                            icon.name: tabItem.muted ? "audio-volume-high" : "audio-volume-muted"
                            // Só faz sentido com som tocando (ou já silenciada, para reativar)
                            visible: tabItem.audible || tabItem.muted
                            height: visible ? implicitHeight : 0
                            onTriggered: tabItem.page.view.audioMuted = !tabItem.muted
                        }
                        HintMenuItem {
                            hint: "F5"
                            text: "Recarregar"
                            icon.name: "view-refresh"
                            enabled: !tabItem.blank
                            onTriggered: tabItem.page.view.reload()
                        }
                        QQC2.MenuSeparator {}
                        HintMenuItem {
                            hint: "Ctrl+W"
                            text: "Fechar aba"
                            icon.name: "window-close"
                            onTriggered: strip.closeRequested(tabItem.index)
                        }
                    }

                    QQC2.ToolTip.visible: hover.hovered && !tabItem.dragging
                    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay * 2
                    QQC2.ToolTip.text: (tabItem.grouped && tabItem.page && tabItem.page.tabGroupName
                                          ? "[" + tabItem.page.tabGroupName + "] " : "")
                                       + T.plain(title) + (discarded ? "\nFora da memória para economizar recursos: recarrega ao abrir"
                                                         : sleeping ? "\nEm repouso: não usa processador até você voltar" : "")

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Kirigami.Units.mediumSpacing
                        anchors.rightMargin: Kirigami.Units.mediumSpacing
                        spacing: Kirigami.Units.smallSpacing

                        Item {
                            implicitWidth: Kirigami.Units.iconSizes.small
                            implicitHeight: implicitWidth
                            QQC2.BusyIndicator {
                                anchors.fill: parent
                                padding: 0
                                running: tabItem.loading
                                visible: running
                            }
                            FavIcon {
                                id: favicon
                                anchors.fill: parent
                                tab: tabItem.page && !tabItem.blank ? tabItem.page : null
                                visible: !tabItem.loading && ok
                            }
                            Kirigami.Icon {
                                anchors.fill: parent
                                visible: !tabItem.loading && !favicon.visible
                                source: tabItem.incognito && tabItem.blank ? "view-private" : tabItem.blank ? "tab-new" : "globe"
                            }
                            // Selo de aba anônima sobre o favicon
                            Kirigami.Icon {
                                visible: tabItem.incognito && !tabItem.blank
                                source: "view-private"
                                width: parent.width * 0.7
                                height: width
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                anchors.margins: -width * 0.3
                            }
                        }

                        Rectangle {
                            visible: tabItem.grouped
                            implicitWidth: 7
                            implicitHeight: 7
                            radius: width / 2
                            color: tabItem.groupColor
                            Layout.alignment: Qt.AlignVCenter
                        }

                        QQC2.Label {
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            text: tabItem.title
                            elide: Text.ElideRight
                            font.bold: tabItem.current
                            opacity: tabItem.current || tabItem.selected ? 1 : tabItem.sleeping ? 0.45 : 0.78
                        }

                        // Câmera/microfone/tela liberados para o site da aba: clique desliga na hora
                        TabButton {
                            visible: !!(tabItem.page && tabItem.page.capturing)
                            icon.name: tabItem.page && tabItem.page.usingCamera ? "camera-web"
                                     : tabItem.page && tabItem.page.usingMic ? "audio-input-microphone" : "video-display"
                            icon.color: Kirigami.Theme.negativeTextColor
                            text: "Desligar captura de mídia"
                            onClicked: tabItem.page.stopCapture()
                            QQC2.ToolTip.text: "Esta aba tem acesso a "
                                + [tabItem.page && tabItem.page.usingCamera ? "câmera" : "",
                                   tabItem.page && tabItem.page.usingMic ? "microfone" : "",
                                   tabItem.page && tabItem.page.usingScreen ? "tela" : ""].filter(x => x).join(", ")
                                + " — clique para desligar"
                        }
                        TabButton {
                            visible: tabItem.audible || tabItem.muted
                            icon.name: tabItem.muted ? "audio-volume-muted" : "audio-volume-high"
                            text: tabItem.muted ? "Ativar som da aba" : "Silenciar aba"
                            onClicked: tabItem.page.view.audioMuted = !tabItem.muted
                            QQC2.ToolTip.text: text
                        }
                        TabButton {
                            icon.name: "window-close"
                            text: "Fechar aba"
                            opacity: tabItem.current || tabItem.selected || hover.hovered ? 1 : 0.6
                            onClicked: strip.closeRequested(tabItem.index)
                            QQC2.ToolTip.text: "Fechar aba (Ctrl+W)"
                        }
                    }
                }
            }
        }

        SmallButton {
            visible: strip.overflow
            icon.name: "arrow-right"
            text: "Rolar abas para a direita"
            enabled: !list.atXEnd
            onClicked: strip.scrollBy(list.width * 0.6, true)
            QQC2.ToolTip.text: text
        }

        SmallButton {
            id: plusButton
            icon.name: "list-add"
            text: "Nova aba"
            Layout.leftMargin: StyleTokens.itemSpacing
            onClicked: strip.newTabRequested()
            QQC2.ToolTip.text: "Nova aba (Ctrl+T)"
        }

        // Espaço livre à direita, sem disputar largura com a lista de abas
        Item { Layout.fillWidth: true; Layout.horizontalStretchFactor: 0; Layout.preferredWidth: 0 }
    }

    component SmallButton: QQC2.ToolButton {
        implicitWidth: Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing * 3
        implicitHeight: implicitWidth
        padding: 0
        flat: true
        display: QQC2.AbstractButton.IconOnly
        icon.width: Kirigami.Units.iconSizes.small
        icon.height: Kirigami.Units.iconSizes.small
        QQC2.ToolTip.visible: hovered && QQC2.ToolTip.text !== ""
        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
    }

    // Botões dentro da aba (fechar, som): menores que a aba, para o realce do mouse
    // não encostar nas bordas dela
    component TabButton: SmallButton {
        implicitWidth: strip.tabHeight - Kirigami.Units.smallSpacing * 2
        icon.width: Kirigami.Units.iconSizes.small * 0.875
        icon.height: Kirigami.Units.iconSizes.small * 0.875
    }
}
