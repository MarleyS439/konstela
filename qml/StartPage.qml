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

    function focusSearch(typed) {
        if (typed) search.insert(search.cursorPosition, typed)     // digitado enquanto a página montava
        search.forceActiveFocus()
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
    opacity: visible ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutQuad } }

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
                        onTextChanged: page.updateRemote()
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

            // ---- fixados
            SectionTitle { text: "Fixados"; visible: page.pinned.length > 0 }
            CardGrid { model: page.pinned; isPinned: true; visible: page.pinned.length > 0 }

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
        property var site: ({})
        property bool isPinned: false
        readonly property string host: site.host || site.url.replace(/^https?:\/\/(www\.)?/, "").split("/")[0]

        width: page.cardWidth
        height: page.cardHeight
        showClickFeedback: true
        hoverEnabled: true
        onClicked: page.openRequested(site.url)

        TapHandler {
            acceptedButtons: Qt.MiddleButton
            onTapped: page.openInNewTabRequested(card.site.url)
        }
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: moreMenu.popup()
        }
        QQC2.ToolTip.visible: hovered && !moreMenu.visible
        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay * 2
        QQC2.ToolTip.text: site.url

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
                    visible: status === Image.Ready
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
                icon.name: card.isPinned ? "starred-symbolic" : "non-starred-symbolic"
                opacity: card.isPinned || card.hovered || hovered ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
                onClicked: card.isPinned ? page.store.removeBookmark(card.site.url)
                                         : page.store.toggleBookmark(card.site.url, card.site.title || card.host, card.site.icon || "")
                QQC2.ToolTip.text: card.isPinned ? "Desafixar (remover dos favoritos)" : "Fixar nos favoritos"
                QQC2.ToolTip.visible: hovered
            }
            QQC2.ToolButton {
                id: moreButton
                icon.name: "overflow-menu"
                onClicked: moreMenu.visible ? moreMenu.close() : moreMenu.popup(moreButton, 0, moreButton.height)
                QQC2.ToolTip.text: "Mais ações"
                QQC2.ToolTip.visible: hovered
            }
        }

        QQC2.Menu {
            id: moreMenu
            QQC2.MenuItem {
                text: "Abrir em nova aba"
                icon.name: "tab-new"
                onTriggered: page.openInNewTabRequested(card.site.url)
            }
            QQC2.MenuItem {
                text: card.isPinned ? "Desafixar (remover dos favoritos)" : "Fixar nos favoritos"
                icon.name: card.isPinned ? "starred-symbolic" : "bookmark-new"
                onTriggered: card.isPinned ? page.store.removeBookmark(card.site.url)
                                           : page.store.toggleBookmark(card.site.url, card.site.title || card.host, card.site.icon || "")
            }
            QQC2.MenuItem {
                text: "Copiar endereço"
                icon.name: "edit-copy"
                onTriggered: page.store.copyText(card.site.url)
            }
            QQC2.MenuSeparator { visible: !card.isPinned }
            QQC2.MenuItem {
                visible: !card.isPinned
                height: visible ? implicitHeight : 0
                text: "Não mostrar aqui"
                icon.name: "view-hidden"
                onTriggered: page.store.hideTopSite(card.site.url)
            }
        }
    }
}
