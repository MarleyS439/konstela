// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Página de nova aba: busca com o buscador padrão (e menu para trocá-lo) e cartões,
// de tamanho fixo, dos sites fixados e dos mais visitados.
Rectangle {
    id: page

    property var store
    property bool incognito: false
    signal openRequested(url target)
    signal openInNewTabRequested(url target)

    readonly property var pinned: store.bookmarks
    readonly property var topList: incognito ? [] : store.topSites      // já exclui os fixados
    readonly property bool empty: pinned.length === 0 && topList.length === 0

    // Cartões com tamanho fixo
    readonly property real cardWidth: Kirigami.Units.gridUnit * 14
    readonly property real cardHeight: Kirigami.Units.gridUnit * 3.6
    readonly property real cardSpacing: Kirigami.Units.largeSpacing
    readonly property int columns: Math.max(1, Math.min(5, Math.floor((width - Kirigami.Units.gridUnit * 4 + cardSpacing) / (cardWidth + cardSpacing))))
    readonly property real gridWidth: columns * cardWidth + (columns - 1) * cardSpacing

    function focusSearch() {
        search.forceActiveFocus()
    }
    // A mesma página serve todas as abas vazias da janela: ao trocar de aba, volta ao começo
    function reset() {
        page.closeCardMenu()
        search.text = ""
        keywordEngine = ""
        remote = []
        scroller.contentItem.contentY = 0
        poke()
    }
    onVisibleChanged: { if (!visible) closeCardMenu(); poke() }

    // ---- parada: depois de alguns segundos sem mexer, a busca pulsa devagar;
    // qualquer movimento a esconde na hora. Só com a página visível, a janela ativa, as
    // animações do Plasma ligadas e a opção ligada nas configurações.
    readonly property bool ambientAllowed: page.visible && Window.active && Kirigami.Units.longDuration > 0
                                           && page.store.idleSky
    property bool idle: false
    function poke() {
        idle = false
        if (ambientAllowed) idleTimer.restart(); else idleTimer.stop()
    }
    onAmbientAllowedChanged: poke()
    Timer { id: idleTimer; interval: 5000; onTriggered: page.idle = page.ambientAllowed }
    // Posição na janela (não na página): um aviso ou uma barra que empurra a página não conta
    // como movimento; tremidas de até 3 px também não
    HoverHandler {
        id: idleHover
        readonly property point pos: point.scenePosition
        property point last: Qt.point(-100, -100)
        onPosChanged: {
            if (Math.abs(pos.x - last.x) + Math.abs(pos.y - last.y) <= 3) return
            last = pos
            page.poke()
        }
    }
    // Buscador escolhido por atalho ("yt" + espaço): vale só para esta pesquisa
    property string keywordEngine: ""
    readonly property var keywordInfo: page.store.engines, (keywordEngine ? page.store.engine(keywordEngine) : ({}))

    // Sugestões do buscador em uso para o que está sendo digitado (nunca em abas anônimas)
    property var remote: []
    property int sel: -1            // sugestão escolhida com as setas (-1 = nenhuma)
    property string remoteEngine: ""
    property string remoteQuery: ""
    readonly property string suggestEngine: keywordEngine || store.defaultEngine
    function updateRemote() {
        const q = search.text.trim()
        remoteQuery = q
        remoteEngine = suggestEngine
        page.sel = -1
        if (q && !incognito && store.searchSuggestions && (keywordEngine || !store.looksLikeUrl(q))
                && store.hasSuggestions(suggestEngine)) {
            const lq = q.toLowerCase()
            remote = remote.filter(s => s.toLowerCase().startsWith(lq) && s.toLowerCase() !== lq)
            remoteTimer.restart()
        } else {
            remote = []
            remoteTimer.stop()
        }
    }
    Timer {
        id: remoteTimer
        interval: 150
        onTriggered: page.store.requestSuggestions(page.remoteEngine, page.remoteQuery)
    }
    Connections {
        target: page.store
        function onSuggestionsReady(engine, query, items) {
            if (engine !== page.remoteEngine || query !== page.remoteQuery || !search.activeFocus) return
            if (page.sel >= 0) return
            page.remote = items.filter(s => s.toLowerCase() !== query.toLowerCase()).slice(0, 6)
        }
    }

    function submit() {
        if (page.sel >= 0 && page.sel < remote.length) {
            const s = remote[page.sel]
            const engine = suggestEngine
            search.text = ""
            keywordEngine = ""
            remote = []
            page.openRequested(page.store.searchUrl(s, engine))
            return
        }
        const t = search.text.trim()
        if (!t) return
        const url = keywordEngine ? page.store.searchUrl(t, keywordEngine) : page.store.fixUrl(t)
        search.text = ""
        keywordEngine = ""
        remote = []
        page.openRequested(url)
    }

    color: Kirigami.Theme.backgroundColor

    // Estado do pulso da busca: aparece devagar quando a página fica parada, some na hora
    Item {
        id: ambient
        opacity: page.idle ? 1 : 0
        visible: opacity > 0
        readonly property bool running: visible
        // No tema escuro a cor de destaque é clareada (um roxo ou azul médio quase some no fundo escuro)
        readonly property color accent: Kirigami.Theme.backgroundColor.hslLightness < 0.5
                                        ? Qt.lighter(Kirigami.Theme.highlightColor, 1.6) : Kirigami.Theme.highlightColor
        Behavior on opacity { NumberAnimation { duration: page.idle ? 1800 : 150; easing.type: Easing.InOutSine } }
    }

    QQC2.ScrollView {
        id: scroller
        anchors.fill: parent
        contentWidth: availableWidth

        ColumnLayout {
            id: content
            width: scroller.availableWidth
            spacing: 0

            // Sem cartões, o conteúdo fica mais perto do meio da tela
            Item {
                Layout.preferredHeight: page.empty ? Math.max(Kirigami.Units.gridUnit * 3, page.height * 0.22)
                                                   : Kirigami.Units.gridUnit * 3
                Behavior on Layout.preferredHeight { NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic } }
            }

            // ---- marca
            Kirigami.Icon {
                Layout.alignment: Qt.AlignHCenter
                source: page.incognito ? "view-private" : Qt.resolvedUrl("../icons/konstela.svg")
                implicitWidth: Kirigami.Units.iconSizes.enormous * 0.75
                implicitHeight: implicitWidth
            }
            Kirigami.Heading {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: Kirigami.Units.largeSpacing
                text: page.incognito ? "Aba anônima" : "Konstela"
                level: 1
                font.weight: Font.Light
            }

            // ---- busca
            Rectangle {
                id: searchBox
                z: 2

                QQC2.Popup {
                    id: sugPopup
                    y: searchBox.height + Kirigami.Units.smallSpacing
                    width: searchBox.width
                    padding: Kirigami.Units.smallSpacing
                    visible: page.remote.length > 0 && search.activeFocus
                    closePolicy: QQC2.Popup.NoAutoClose
                    focus: false
                    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Kirigami.Units.shortDuration } }
                    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Kirigami.Units.shortDuration } }
                    background: Kirigami.ShadowedRectangle {
                        Kirigami.Theme.colorSet: Kirigami.Theme.View
                        Kirigami.Theme.inherit: false
                        color: Kirigami.Theme.backgroundColor
                        radius: Kirigami.Units.cornerRadius * 2
                        border.width: 1
                        border.color: Qt.alpha(Kirigami.Theme.textColor, 0.15)
                        shadow.size: Kirigami.Units.gridUnit
                        shadow.yOffset: 2
                        shadow.color: Qt.rgba(0, 0, 0, 0.25)
                    }
                    contentItem: ListView {
                        id: sugList
                        implicitHeight: contentHeight
                        model: page.remote
                        interactive: false
                        delegate: QQC2.ItemDelegate {
                            required property string modelData
                            required property int index
                            width: ListView.view.width
                            highlighted: index === page.sel
                            onClicked: { page.sel = index; page.submit() }
                            contentItem: RowLayout {
                                spacing: Kirigami.Units.largeSpacing
                                Kirigami.Icon {
                                    source: "search"
                                    implicitWidth: Kirigami.Units.iconSizes.small
                                    implicitHeight: implicitWidth
                                    opacity: 0.6
                                }
                                QQC2.Label {
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: modelData
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: Kirigami.Units.gridUnit * 1.5
                Layout.preferredWidth: Math.min(page.width - Kirigami.Units.gridUnit * 4, Kirigami.Units.gridUnit * 38)
                Layout.preferredHeight: Kirigami.Units.gridUnit * 2.6
                radius: height / 2
                Kirigami.Theme.colorSet: Kirigami.Theme.View
                Kirigami.Theme.inherit: false
                color: Kirigami.Theme.backgroundColor
                border.width: search.activeFocus ? 2 : 1
                border.color: search.activeFocus ? Kirigami.Theme.focusColor : Qt.alpha(Kirigami.Theme.textColor, 0.2)
                Behavior on border.color { ColorAnimation { duration: Kirigami.Units.shortDuration } }

                // Halo que respira quando a página fica parada: brilho difuso e um anel na cor de destaque,
                // que crescem e acendem juntos (atrás da caixa, só quando a página está parada)
                Item {
                    id: halo
                    z: -1
                    anchors.fill: parent
                    opacity: ambient.opacity * 0.25         // um quarto da força: presente, sem chamar atenção
                    visible: ambient.visible
                    property real breath: 0          // 0 a 1
                    // Econômico: animação contínua faz o Qt redesenhar a janela 60 vezes por segundo
                    // (≈10% de CPU na interface parada). Aqui são 15 quadros por segundo (num ciclo
                    // lento de 4 s não se nota) e só no primeiro minuto parado; depois o brilho fica
                    // fixo e nada mais é redesenhado.
                    property real phase: 0
                    property int frames: 0
                    readonly property int maxFrames: 60 * 15
                    Timer {
                        interval: 66
                        repeat: true
                        running: ambient.running && halo.frames < halo.maxFrames
                        onTriggered: {
                            halo.frames++
                            halo.phase += 66 / 4000 * 2 * Math.PI
                            // no último quadro, para no meio do ciclo (brilho médio fixo)
                            halo.breath = halo.frames >= halo.maxFrames ? 0.5 : (1 - Math.cos(halo.phase)) / 2
                        }
                    }
                    // Mexeu: na próxima parada o pulso recomeça do zero
                    Connections {
                        target: ambient
                        function onRunningChanged() { if (!ambient.running) { halo.frames = 0; halo.phase = 0; halo.breath = 0 } }
                    }
                    Kirigami.ShadowedRectangle {
                        anchors.fill: parent
                        radius: searchBox.radius
                        color: searchBox.color
                        shadow.color: Qt.alpha(ambient.accent, 0.6 + 0.4 * halo.breath)
                        shadow.size: Kirigami.Units.gridUnit * (0.9 + 1.3 * halo.breath)
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -Kirigami.Units.smallSpacing
                        radius: searchBox.radius + Kirigami.Units.smallSpacing
                        color: "transparent"
                        border.width: 3
                        border.color: ambient.accent
                        opacity: 0.5 + 0.5 * halo.breath
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Kirigami.Units.smallSpacing
                    anchors.rightMargin: Kirigami.Units.smallSpacing
                    spacing: 0

                    // Buscador atual + menu para trocar
                    QQC2.AbstractButton {
                        id: engineButton
                        Layout.fillHeight: true
                        Layout.topMargin: Kirigami.Units.smallSpacing
                        Layout.bottomMargin: Kirigami.Units.smallSpacing
                        leftPadding: Kirigami.Units.largeSpacing
                        rightPadding: Kirigami.Units.mediumSpacing
                        hoverEnabled: true
                        onClicked: {
                            if (page.keywordEngine) { page.keywordEngine = ""; search.forceActiveFocus() }
                            else engineMenu.visible ? engineMenu.close() : engineMenu.open()
                        }
                        QQC2.ToolTip.text: page.keywordEngine ? "Pesquisando com " + (page.keywordInfo.name || "") + " — clique para voltar ao buscador padrão"
                                         : "Buscador: " + (page.store.engines, page.store.engine(page.store.defaultEngine).name || "") + " — clique para trocar"
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        background: Rectangle {
                            radius: height / 2
                            color: page.keywordEngine ? Qt.alpha(Kirigami.Theme.highlightColor, engineButton.hovered ? 0.35 : 0.22)
                                 : engineButton.hovered || engineMenu.visible ? Qt.alpha(Kirigami.Theme.textColor, 0.1) : "transparent"
                            Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
                        }
                        contentItem: RowLayout {
                            spacing: Kirigami.Units.smallSpacing
                            EngineIcon {
                                store: page.store
                                engineId: page.keywordEngine || page.store.defaultEngine
                                implicitWidth: Kirigami.Units.iconSizes.smallMedium
                            }
                            QQC2.Label {
                                visible: page.keywordEngine !== ""
                                textFormat: Text.PlainText
                                text: page.keywordInfo.name || ""
                                font.bold: true
                            }
                            Kirigami.Icon {
                                source: page.keywordEngine ? "window-close-symbolic" : "arrow-down"
                                implicitWidth: Kirigami.Units.iconSizes.small
                                implicitHeight: implicitWidth
                                opacity: 0.6
                            }
                        }

                        QQC2.Menu {
                            id: engineMenu
                            modal: false
                            dim: false
                            y: engineButton.height + Kirigami.Units.smallSpacing
                            closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutsideParent
                            Instantiator {
                                model: page.store.engines
                                delegate: QQC2.MenuItem {
                                    id: engineItem
                                    required property var modelData
                                    text: modelData.name
                                    onTriggered: { page.store.setDefaultEngine(modelData.id); search.forceActiveFocus() }
                                    contentItem: RowLayout {
                                        spacing: Kirigami.Units.largeSpacing
                                        EngineIcon { store: page.store; engineId: engineItem.modelData.id }
                                        QQC2.Label {
                                            textFormat: Text.PlainText
                                            Layout.fillWidth: true
                                            text: engineItem.modelData.name
                                            font.bold: engineItem.modelData.id === page.store.defaultEngine
                                        }
                                        QQC2.Label {
                                            text: engineItem.modelData.keyword ? engineItem.modelData.keyword + " + espaço" : ""
                                            opacity: 0.5
                                            font: Kirigami.Theme.smallFont
                                        }
                                        Kirigami.Icon {
                                            source: "checkmark"
                                            visible: engineItem.modelData.id === page.store.defaultEngine
                                            implicitWidth: Kirigami.Units.iconSizes.small
                                            implicitHeight: implicitWidth
                                        }
                                    }
                                }
                                onObjectAdded: (index, object) => engineMenu.insertItem(index, object)
                                onObjectRemoved: (index, object) => engineMenu.removeItem(object)
                            }
                        }
                    }

                    Kirigami.Separator {
                        Layout.fillHeight: true
                        Layout.topMargin: Kirigami.Units.largeSpacing
                        Layout.bottomMargin: Kirigami.Units.largeSpacing
                        Layout.rightMargin: Kirigami.Units.mediumSpacing
                    }

                    QQC2.TextField {
                        id: search
                        Layout.fillWidth: true
                        background: null
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.15
                        placeholderText: page.keywordEngine ? "Pesquisar com " + (page.keywordInfo.name || "")
                                         : "Pesquisar com " + (page.store.engines, page.store.engine(page.store.defaultEngine).name || "") + " ou digitar endereço"
                        onAccepted: page.submit()
                        onTextEdited: {
                            // "yt " (ou "yt gatos" colado) → selo do YouTube e só o termo no campo
                            if (page.keywordEngine) return
                            const m = /^(\S+) (.*)$/.exec(text)
                            if (!m || !page.store.isKeyword(m[1])) return
                            const e = page.store.engines.find(x => x.keyword === m[1])
                            page.keywordEngine = e.id
                            text = m[2]
                        }
                        onTextChanged: { page.updateRemote(); page.poke() }
                        onActiveFocusChanged: if (!activeFocus) page.remote = []
                        Keys.onEscapePressed: {
                            if (page.remote.length > 0) page.remote = []
                            else { text = ""; page.keywordEngine = "" }
                        }
                        Keys.onDownPressed: if (page.remote.length > 0) page.sel = Math.min(page.remote.length - 1, page.sel + 1)
                        Keys.onUpPressed: if (page.remote.length > 0) page.sel = Math.max(-1, page.sel - 1)
                        Keys.onPressed: (event) => {
                            if (event.key === Qt.Key_Backspace && text === "" && page.keywordEngine) {
                                page.keywordEngine = ""
                                event.accepted = true
                            }
                        }
                    }
                    // Botão de pesquisar: afastado da borda arredondada, com área de clique confortável
                    QQC2.AbstractButton {
                        id: goButton
                        Layout.leftMargin: Kirigami.Units.smallSpacing
                        Layout.rightMargin: Kirigami.Units.smallSpacing
                        padding: Kirigami.Units.smallSpacing * 1.5
                        hoverEnabled: true
                        onClicked: page.submit()
                        QQC2.ToolTip.text: "Pesquisar"
                        QQC2.ToolTip.visible: hovered
                        contentItem: Kirigami.Icon {
                            source: "search"
                            implicitWidth: Kirigami.Units.iconSizes.small
                            implicitHeight: implicitWidth
                            opacity: search.text || goButton.hovered ? 1 : 0.55
                        }
                        background: Rectangle {
                            radius: height / 2
                            color: goButton.hovered ? Qt.alpha(Kirigami.Theme.textColor, 0.1) : "transparent"
                        }
                    }
                }
            }

            Kirigami.InlineMessage {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: searchBox.Layout.preferredWidth
                Layout.topMargin: Kirigami.Units.gridUnit
                visible: page.incognito
                type: Kirigami.MessageType.Information
                icon.name: "view-private"
                text: "Nada desta sessão entra no histórico. Ao fechar a última aba anônima, cookies, logins, cache e dados dos sites "
                    + "são apagados. Downloads e favoritos continuam salvos. Isso não esconde você do seu provedor nem dos sites."
            }

            // ---- fixados: uma linha só; arraste um cartão para mudar a ordem
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: page.gridWidth
                Layout.maximumWidth: page.gridWidth
                Layout.topMargin: Kirigami.Units.gridUnit * 2
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                visible: page.pinned.length > 0
                Kirigami.Heading { text: "Fixados"; level: 4; opacity: 0.8 }
                Item { Layout.fillWidth: true }
                QQC2.Label {
                    visible: page.pinned.length > 1
                    text: "Arraste para organizar"
                    font: Kirigami.Theme.smallFont
                    opacity: 0.5
                }
            }
            PinnedRow { visible: page.pinned.length > 0 }

            // ---- mais visitados
            SectionTitle { text: "Mais visitados"; visible: page.topList.length > 0 }
            CardGrid { model: page.topList; isPinned: false; visible: page.topList.length > 0 }

            // ---- vazio
            ColumnLayout {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: Kirigami.Units.gridUnit * 2.5
                Layout.maximumWidth: Kirigami.Units.gridUnit * 24
                visible: page.empty
                spacing: Kirigami.Units.smallSpacing
                QQC2.Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Seus sites vão aparecer aqui"
                    opacity: 0.7
                    font.weight: Font.DemiBold
                }
                QQC2.Label {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    opacity: 0.55
                    text: page.incognito
                        ? "Sites fixados aparecem também na aba anônima."
                        : "Os sites que você mais visita viram cartões nesta página. Fixe os favoritos com a estrela (Ctrl+D)."
                }
            }

            Item { Layout.preferredHeight: Kirigami.Units.gridUnit * 3 }
        }
    }

    component SectionTitle: Kirigami.Heading {
        Layout.alignment: Qt.AlignHCenter
        Layout.preferredWidth: page.gridWidth
        Layout.topMargin: Kirigami.Units.gridUnit * 2
        Layout.bottomMargin: Kirigami.Units.largeSpacing
        level: 4
        opacity: 0.8
    }

    // ---------------------------------------------------------------- menu dos cartões
    // Um menu só para todos os cartões (antes, cada cartão criava o seu). Como o QMenu do KDE:
    // modal sem escurecer, então o clique fora só fecha o menu e não chega pela metade ao que
    // está embaixo (um botão que recebia o "apertou" sem o "soltou" ficava preso e o menu
    // reabria ou não fechava). Também fecha com Esc, ao trocar de janela ou de aba.
    QQC2.Menu {
        id: cardMenu
        property var site: ({})
        property bool pinned: false
        property Item opener: null
        property var queued: null                // pedido feito enquanto o anterior fechava
        popupType: QQC2.Popup.Item
        modal: true
        dim: false
        closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutside
        onClosed: if (queued) { const q = queued; queued = null; page.showCardMenu(q) }

        QQC2.MenuItem {
            text: "Abrir em nova aba"
            icon.name: "tab-new"
            onTriggered: page.openInNewTabRequested(cardMenu.site.url)
        }
        QQC2.MenuItem {
            text: cardMenu.pinned ? "Desafixar (remover dos favoritos)" : "Fixar nos favoritos"
            icon.name: cardMenu.pinned ? "starred-symbolic" : "bookmark-new"
            onTriggered: page.togglePin(cardMenu.site, cardMenu.pinned)
        }
        QQC2.MenuItem {
            text: "Copiar endereço"
            icon.name: "edit-copy"
            onTriggered: page.store.copyText(cardMenu.site.url)
        }
        QQC2.MenuSeparator { visible: !cardMenu.pinned; height: visible ? implicitHeight : 0 }
        QQC2.MenuItem {
            visible: !cardMenu.pinned
            height: visible ? implicitHeight : 0
            text: "Não mostrar aqui"
            icon.name: "view-hidden"
            onTriggered: page.store.hideTopSite(cardMenu.site.url)
        }
    }
    // menuWasOpen: o menu deste botão estava aberto quando ele foi pressionado. Esse mesmo
    // aperto já fechou o menu (clique fora), então o clique só fecha, não reabre.
    function openCardMenu(site, pinned, opener, menuWasOpen, mouseX, mouseY) {
        if (menuWasOpen) return
        // Sempre a partir da página (o menu não muda de pai): abaixo do botão ou no ponteiro
        const p = mouseX === undefined ? opener.mapToItem(page, 0, opener.height)
                                       : opener.mapToItem(page, mouseX, mouseY)
        const req = { site: site, pinned: pinned, opener: opener, x: p.x, y: p.y }
        if (cardMenu.visible) {                  // o de outro cartão ainda está saindo: abre em seguida
            cardMenu.queued = req
            if (cardMenu.opened) cardMenu.dismiss()
            return
        }
        showCardMenu(req)
    }
    function closeCardMenu() {
        cardMenu.queued = null
        cardMenu.dismiss()
    }
    function showCardMenu(req) {
        cardMenu.site = req.site
        cardMenu.pinned = req.pinned
        cardMenu.opener = req.opener
        cardMenu.popup(req.x, req.y)
    }
    function togglePin(site, pinned) {
        if (pinned) page.store.removeBookmark(site.url)
        else page.store.toggleBookmark(site.url, site.title || site.host || site.url, site.icon || "")
    }
    Connections {
        target: scroller.contentItem
        function onContentYChanged() { page.closeCardMenu() }
    }
    Connections {
        target: page.Window.window
        function onActiveChanged() { if (!page.Window.window.active) page.closeCardMenu() }
    }

    // ---------------------------------------------------------------- fixados (uma linha)
    // Cópia local da lista (ListModel) para o arraste mover os cartões na hora; a nova ordem
    // vai para os favoritos quando o cartão é solto.
    ListModel { id: pinModel }
    property bool pinDragging: false
    function syncPins() {
        if (pinDragging) return                      // atualiza ao soltar
        const src = page.pinned
        let same = src.length === pinModel.count
        for (let i = 0; same && i < src.length; i++) {
            const m = pinModel.get(i)
            same = m.url === src[i].url && m.title === (src[i].title || "") && m.icon === (src[i].icon || "")
        }
        if (same) return
        pinModel.clear()
        for (const b of src) pinModel.append({ url: b.url, title: b.title || "", icon: b.icon || "" })
    }
    onPinnedChanged: syncPins()
    Component.onCompleted: syncPins()
    function commitPins() {
        const urls = []
        for (let i = 0; i < pinModel.count; i++) urls.push(pinModel.get(i).url)
        page.store.setBookmarkOrder(urls)
        syncPins()
    }

    component PinnedRow: Item {
        id: row
        Layout.alignment: Qt.AlignHCenter
        Layout.preferredWidth: page.gridWidth
        Layout.preferredHeight: page.cardHeight
        readonly property bool overflow: pinList.contentWidth > pinList.width + 1

        ListView {
            id: pinList
            anchors.fill: parent
            orientation: ListView.Horizontal
            spacing: page.cardSpacing
            clip: row.overflow
            interactive: false                       // arrastar = reordenar; a roda rola a página
            boundsBehavior: Flickable.StopAtBounds
            model: pinModel
            cacheBuffer: page.cardWidth * 4
            Behavior on contentX {
                enabled: !page.pinDragging
                NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
            }
            moveDisplaced: Transition {
                NumberAnimation { properties: "x"; duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic }
            }
            delegate: Item {
                id: slot
                required property int index
                required property string url
                required property string title
                required property string icon
                width: page.cardWidth
                height: page.cardHeight

                SiteCard {
                    id: pcard
                    width: page.cardWidth
                    height: page.cardHeight
                    site: ({ url: slot.url, title: slot.title, icon: slot.icon })
                    isPinned: true
                    dragging: pinDrag.moved
                    Drag.active: pinDrag.moved
                    Drag.source: slot
                    Drag.hotSpot.x: width / 2
                    Drag.hotSpot.y: height / 2
                    states: State {
                        when: pinDrag.moved
                        ParentChange { target: pcard; parent: row }
                    }
                    DragHandler {
                        id: pinDrag
                        yAxis.enabled: false
                        // Sobre a estrela ou o "…" não arrasta: o clique é do botão
                        enabled: moved || !pcard.overButtons
                        cursorShape: moved ? Qt.ClosedHandCursor : undefined
                        // O motor às vezes ativa o arraste num simples clique num botão do cartão
                        // (sem mover nada): só vale como arraste quando o cartão anda de verdade
                        property bool moved: false
                        onActiveTranslationChanged: if (active && !moved && activeTranslation.x !== 0) {
                            moved = true
                            page.pinDragging = true
                            page.closeCardMenu()
                        }
                        onActiveChanged: if (!active && moved) {
                            moved = false
                            pcard.x = 0
                            pcard.y = 0
                            page.pinDragging = false
                            page.commitPins()
                        }
                    }
                }
                DropArea {
                    anchors.fill: parent
                    onEntered: (ev) => {
                        const from = ev.source ? ev.source.index : -1
                        if (from >= 0 && from !== slot.index) pinModel.move(from, slot.index, 1)
                    }
                }
            }
        }
        // Cartão arrastado perto da borda: a linha anda sozinha
        Timer {
            interval: 16
            repeat: true
            running: page.pinDragging && row.overflow
            onTriggered: {
                for (let i = 0; i < row.children.length; i++) {
                    const c = row.children[i]
                    if (c.dragging) {
                        const step = Kirigami.Units.gridUnit * 0.6
                        if (c.x < page.cardWidth * 0.3) pinList.contentX = Math.max(0, pinList.contentX - step)
                        else if (c.x > row.width - page.cardWidth * 1.3)
                            pinList.contentX = Math.min(pinList.contentWidth - pinList.width, pinList.contentX + step)
                    }
                }
            }
        }
        // Mais favoritos do que cabem: setas para correr a linha
        QQC2.RoundButton {
            anchors.right: parent.left
            anchors.rightMargin: Kirigami.Units.smallSpacing
            anchors.verticalCenter: parent.verticalCenter
            visible: row.overflow && pinList.contentX > 1
            icon.name: "go-previous"
            onClicked: pinList.contentX = Math.max(0, pinList.contentX - pinList.width + page.cardWidth / 2)
            QQC2.ToolTip.text: "Anteriores"
            QQC2.ToolTip.visible: hovered
        }
        QQC2.RoundButton {
            anchors.left: parent.right
            anchors.leftMargin: Kirigami.Units.smallSpacing
            anchors.verticalCenter: parent.verticalCenter
            visible: row.overflow && pinList.contentX < pinList.contentWidth - pinList.width - 1
            icon.name: "go-next"
            onClicked: pinList.contentX = Math.min(pinList.contentWidth - pinList.width,
                                                   pinList.contentX + pinList.width - page.cardWidth / 2)
            QQC2.ToolTip.text: "Próximos"
            QQC2.ToolTip.visible: hovered
        }
    }

    // Grade de cartões de tamanho fixo, centralizada
    component CardGrid: Flow {
        id: grid
        property alias model: rep.model
        property bool isPinned: false
        Layout.alignment: Qt.AlignHCenter
        Layout.preferredWidth: page.gridWidth
        spacing: page.cardSpacing
        Repeater {
            id: rep
            delegate: SiteCard {
                required property var modelData
                site: modelData
                isPinned: grid.isPinned
            }
        }
    }

    // Cartão de site: favicon, nome, endereço, estrela e menu de ações.
    component SiteCard: Kirigami.AbstractCard {
        id: card
        objectName: "siteCard"
        property var site: ({})
        property bool isPinned: false
        property bool dragging: false
        readonly property bool overButtons: starButton.hovered || moreButton.hovered
        readonly property string host: site.host || (site.url || "").replace(/^https?:\/\/(www\.)?/, "").split("/")[0]

        width: page.cardWidth
        height: page.cardHeight
        showClickFeedback: true
        hoverEnabled: true
        z: dragging ? 10 : 0
        scale: dragging ? 1.04 : 1
        Behavior on scale { NumberAnimation { duration: Kirigami.Units.shortDuration } }
        onClicked: page.openRequested(site.url)

        TapHandler {
            acceptedButtons: Qt.MiddleButton
            onTapped: page.openInNewTabRequested(card.site.url)
        }
        TapHandler {
            id: rightTap
            acceptedButtons: Qt.RightButton
            property bool menuWasOpen: false
            onPressedChanged: if (pressed) menuWasOpen = cardMenu.visible && cardMenu.opener === card
            onTapped: (point) => page.openCardMenu(card.site, card.isPinned, card, menuWasOpen,
                                                   point.position.x, point.position.y)
        }
        QQC2.ToolTip.visible: hovered && !dragging && !(cardMenu.visible && cardMenu.opener === moreButton)
        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay * 2
        QQC2.ToolTip.text: site.url || ""

        contentItem: RowLayout {
            spacing: Kirigami.Units.mediumSpacing

            Rectangle {
                implicitWidth: Kirigami.Units.iconSizes.medium + Kirigami.Units.smallSpacing * 2
                implicitHeight: implicitWidth
                radius: Kirigami.Units.cornerRadius * 2
                color: Qt.alpha(Kirigami.Theme.highlightColor, 0.15)
                Image {
                    id: fav
                    anchors.centerIn: parent
                    width: Kirigami.Units.iconSizes.smallMedium
                    height: width
                    source: card.site.icon || ""
                    sourceSize: Qt.size(width * 2, height * 2)
                    visible: status === Image.Ready && implicitWidth > 0
                }
                QQC2.Label {
                    anchors.centerIn: parent
                    visible: !fav.visible
                    text: (card.site.title || card.host || "?").charAt(0).toUpperCase()
                    font.bold: true
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.2
                    color: Kirigami.Theme.highlightColor
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                QQC2.Label {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    text: card.site.title || card.host
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    font.weight: Font.DemiBold
                }
                QQC2.Label {
                    Layout.fillWidth: true
                    text: card.host
                    elide: Text.ElideRight
                    opacity: 0.6
                    font: Kirigami.Theme.smallFont
                }
            }

            // Estrela: fixar/desafixar direto (aparece ao passar o mouse; sempre visível se fixado)
            QQC2.ToolButton {
                id: starButton
                icon.name: card.isPinned ? "starred-symbolic" : "non-starred-symbolic"
                opacity: card.isPinned || card.hovered || hovered ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
                onClicked: page.togglePin(card.site, card.isPinned)
                QQC2.ToolTip.text: card.isPinned ? "Desafixar (remover dos favoritos)" : "Fixar nos favoritos"
                QQC2.ToolTip.visible: hovered
            }
            QQC2.ToolButton {
                id: moreButton
                objectName: "cardMore"
                icon.name: "overflow-menu"
                checked: cardMenu.visible && cardMenu.opener === moreButton
                property bool menuWasOpen: false
                onPressed: menuWasOpen = cardMenu.visible && cardMenu.opener === moreButton
                onClicked: page.openCardMenu(card.site, card.isPinned, moreButton, menuWasOpen)
                QQC2.ToolTip.text: "Mais ações"
                QQC2.ToolTip.visible: hovered && !checked
            }
        }
    }
}
