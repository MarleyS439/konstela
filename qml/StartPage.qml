// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Página de nova aba: busca com o buscador padrão (e menu para trocá-lo) e cartões
// leves de pastas de favoritos, sites fixados e mais visitados.
Rectangle {
    id: page

    property var store
    property bool incognito: false
    property string brandIcon: ""
    signal openRequested(url target)
    signal openInNewTabRequested(url target)

    property string currentFolderId: ""
    property int bookmarkLimit: 30
    property var folderView: ({
        folderId: "",
        breadcrumbs: [{ id: "", name: "Favoritos" }],
        folders: [],
        bookmarks: [],
        totalBookmarks: 0,
        totalFolders: 0
    })

    readonly property var currentFolders: folderView.folders || []
    readonly property var allFolderBookmarks: folderView.bookmarks || []
    readonly property var breadcrumbs: folderView.breadcrumbs || [{ id: "", name: "Favoritos" }]
    readonly property bool inSubfolder: currentFolderId !== "" && breadcrumbs.length > 1
    readonly property int hiddenBookmarksCount: Math.max(0, allFolderBookmarks.length - bookmarkLimit)
    readonly property var topList: (incognito || inSubfolder) ? [] : (store ? store.topSites : [])
    readonly property bool empty: (folderView.totalBookmarks || 0) === 0
                                  && (folderView.totalFolders || 0) === 0
                                  && topList.length === 0

    // Cartões com tamanho fixo
    readonly property real cardWidth: Kirigami.Units.gridUnit * 14
    readonly property real cardHeight: Kirigami.Units.gridUnit * 3.6
    readonly property real cardSpacing: Kirigami.Units.largeSpacing
    readonly property int columns: Math.max(1, Math.min(5, Math.floor((width - Kirigami.Units.gridUnit * 4 + cardSpacing) / (cardWidth + cardSpacing))))
    readonly property real gridWidth: columns * cardWidth + (columns - 1) * cardSpacing

    function focusSearch() {
        search.forceActiveFocus()
    }

    function reset() {
        page.closeMenus()
        search.text = ""
        keywordEngine = ""
        remote = []
        currentFolderId = ""
        bookmarkLimit = 30
        refreshBookmarks()
        if (scroller.contentItem) scroller.contentItem.contentY = 0
    }

    function openFolder(fid) {
        closeMenus()
        currentFolderId = fid || ""
        bookmarkLimit = 30
        refreshBookmarks()
    }

    function refreshBookmarks() {
        if (!page.store) return
        const view = page.store.homeFolderView(page.currentFolderId)
        if (view.folderId !== page.currentFolderId) {
            page.currentFolderId = view.folderId
        }
        folderView = view
        syncPins()
    }

    onVisibleChanged: {
        if (!visible) closeMenus()
        else refreshBookmarks()
    }

    // Buscador escolhido por atalho ("yt" + espaço): vale só para esta pesquisa
    property string keywordEngine: ""
    readonly property var keywordInfo: page.store ? (page.store.engineRevision, (keywordEngine ? page.store.engine(keywordEngine) : ({}))) : ({})

    // Sugestões do buscador em uso para o que está sendo digitado (nunca em abas anônimas)
    property var remote: []
    property int sel: -1
    property string remoteEngine: ""
    property string remoteQuery: ""
    readonly property string suggestEngine: keywordEngine || (store ? store.defaultEngine : "ddg")
    function updateRemote() {
        if (!store) return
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
        onTriggered: if (page.store) page.store.requestSuggestions(page.remoteEngine, page.remoteQuery)
    }
    Connections {
        target: page.store
        function onSuggestionsReady(engine, query, items) {
            if (engine !== page.remoteEngine || query !== page.remoteQuery || !search.activeFocus) return
            if (page.sel >= 0) return
            page.remote = items.filter(s => s.toLowerCase() !== query.toLowerCase()).slice(0, 6)
        }
        function onBookmarksChanged() { page.refreshBookmarks() }
        function onFoldersChanged() { page.refreshBookmarks() }
    }

    function submit() {
        if (!page.store) return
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
    property string dropErrorMessage: ""

    // Permite arrastar arquivos locais (.html, imagens, PDFs) direto na Nova Aba
    DropArea {
        id: fileDropArea
        anchors.fill: parent
        z: 0
        onEntered: (drag) => {
            if (drag.keys.indexOf("konstela-bookmark") >= 0 || !drag.hasUrls) {
                drag.accepted = false
                return
            }
            const hasFile = drag.urls.some(u => String(u).startsWith("file://"))
            if (hasFile) drag.accept(Qt.CopyAction)
            else drag.accepted = false
        }
        onDropped: (drop) => {
            if (!drop.hasUrls) { drop.accepted = false; return }
            const readable = []
            const blocked = []
            for (let i = 0; i < drop.urls.length; i++) {
                const u = String(drop.urls[i])
                if (!u.startsWith("file://")) continue
                if (!page.store || page.store.isReadableFile(u)) readable.push(u)
                else {
                    const name = decodeURIComponent(u.split("/").pop() || u)
                    blocked.push(name)
                }
            }
            if (readable.length > 0) {
                page.dropErrorMessage = ""
                page.openRequested(readable[0])
                for (let j = 1; j < Math.min(readable.length, 6); j++) {
                    page.openInNewTabRequested(readable[j])
                }
            }
            if (blocked.length > 0) {
                page.dropErrorMessage = "Não foi possível abrir " + blocked.join(", ")
                    + " no modo isolado. Mova o arquivo para Downloads, Documentos, Imagens, Vídeos, Música ou Área de trabalho, ou use Ctrl+O."
            }
            drop.accept(Qt.CopyAction)
        }
    }

    Kirigami.InlineMessage {
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Kirigami.Units.largeSpacing }
        z: 20
        visible: page.dropErrorMessage !== ""
        type: Kirigami.MessageType.Warning
        icon.name: "document-open-folder"
        showCloseButton: true
        text: page.dropErrorMessage
        onVisibleChanged: if (!visible) page.dropErrorMessage = ""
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
            }

            // ---- marca
            Kirigami.Icon {
                Layout.alignment: Qt.AlignHCenter
                source: page.incognito ? "view-private"
                                       : (page.brandIcon || Qt.resolvedUrl("../icons/konstela.svg"))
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
                    background: PopupFrame {}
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
                                         : (page.store ? "Buscador: " + (page.store.engineRevision, page.store.engine(page.store.defaultEngine).name || "") + " — clique para trocar" : "")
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
                                engineId: page.keywordEngine || (page.store ? page.store.defaultEngine : "ddg")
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
                                model: page.store ? page.store.engines : []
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
                                         : (page.store ? "Pesquisar com " + (page.store.engineRevision, page.store.engine(page.store.defaultEngine).name || "") + " ou digitar endereço" : "")
                        onAccepted: page.submit()
                        onTextEdited: {
                            if (page.keywordEngine || !page.store) return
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

            // ---- favoritos (pastas + grade paginada de alta performance)
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: page.gridWidth
                Layout.maximumWidth: page.gridWidth
                Layout.topMargin: Kirigami.Units.gridUnit * 2
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                visible: !page.empty || page.inSubfolder
                spacing: Kirigami.Units.smallSpacing

                QQC2.ToolButton {
                    visible: page.inSubfolder
                    icon.name: "go-previous"
                    onClicked: {
                        const bc = page.breadcrumbs
                        page.openFolder(bc.length >= 2 ? bc[bc.length - 2].id : "")
                    }
                    QQC2.ToolTip.text: "Voltar"
                    QQC2.ToolTip.visible: hovered
                }

                // Breadcrumb clicável quando dentro de pastas; título simples na raiz
                Row {
                    spacing: Kirigami.Units.smallSpacing
                    Layout.alignment: Qt.AlignVCenter
                    Repeater {
                        model: page.breadcrumbs
                        delegate: Row {
                            required property var modelData
                            required property int index
                            readonly property bool isLast: index === page.breadcrumbs.length - 1
                            spacing: Kirigami.Units.smallSpacing
                            QQC2.Label {
                                visible: index > 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: "›"
                                opacity: 0.45
                            }
                            QQC2.AbstractButton {
                                anchors.verticalCenter: parent.verticalCenter
                                enabled: !isLast
                                hoverEnabled: !isLast
                                padding: 2
                                onClicked: page.openFolder(modelData.id)
                                contentItem: QQC2.Label {
                                    textFormat: Text.PlainText
                                    text: modelData.name
                                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.15
                                    font.weight: isLast ? Font.DemiBold : Font.Normal
                                    opacity: isLast ? 0.85 : (parent.hovered ? 1 : 0.6)
                                }
                            }
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                QQC2.Label {
                    visible: pinModel.count > 1
                    text: "Arraste para organizar"
                    font: Kirigami.Theme.smallFont
                    opacity: 0.5
                }

                QQC2.ToolButton {
                    icon.name: "folder-new"
                    text: "Nova pasta"
                    display: QQC2.AbstractButton.TextBesideIcon
                    onClicked: page.openFolderDialog("create", page.currentFolderId, "")
                    QQC2.ToolTip.text: page.inSubfolder ? "Criar subpasta aqui" : "Criar pasta de favoritos"
                    QQC2.ToolTip.visible: hovered
                }
            }

            // Pastas do nível atual
            Flow {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: page.gridWidth
                Layout.bottomMargin: page.currentFolders.length > 0 && pinModel.count > 0 ? page.cardSpacing : 0
                visible: page.currentFolders.length > 0
                spacing: page.cardSpacing
                Repeater {
                    model: page.currentFolders
                    delegate: FolderCard {
                        required property var modelData
                        folder: modelData
                    }
                }
            }

            // Grade de favoritos do nível atual (multi-linha com arrastar e paginação leve)
            Item {
                id: pinGridContainer
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: page.gridWidth
                Layout.preferredHeight: pinModel.count > 0
                    ? Math.ceil(pinModel.count / page.columns) * (page.cardHeight + page.cardSpacing) - page.cardSpacing
                    : 0
                visible: pinModel.count > 0

                GridView {
                    id: pinGrid
                    x: 0
                    y: 0
                    width: page.gridWidth + page.cardSpacing
                    height: parent.height + page.cardSpacing
                    cellWidth: page.cardWidth + page.cardSpacing
                    cellHeight: page.cardHeight + page.cardSpacing
                    interactive: false
                    boundsBehavior: Flickable.StopAtBounds
                    model: pinModel
                    displaced: Transition {
                        NumberAnimation { properties: "x,y"; duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic }
                    }
                    delegate: Item {
                        id: slot
                        required property int index
                        required property string url
                        required property string title
                        required property string icon
                        required property string host
                        width: pinGrid.cellWidth
                        height: pinGrid.cellHeight

                        SiteCard {
                            id: pcard
                            width: page.cardWidth
                            height: page.cardHeight
                            site: ({ url: slot.url, title: slot.title, icon: slot.icon, host: slot.host })
                            isPinned: true
                            dragging: pinDrag.moved
                            Drag.active: pinDrag.moved
                            Drag.source: slot
                            Drag.hotSpot.x: width / 2
                            Drag.hotSpot.y: height / 2
                            states: State {
                                when: pinDrag.moved
                                ParentChange { target: pcard; parent: pinGridContainer }
                            }
                            DragHandler {
                                id: pinDrag
                                enabled: moved || !pcard.overButtons
                                cursorShape: moved ? Qt.ClosedHandCursor : undefined
                                property bool moved: false
                                onActiveTranslationChanged: if (active && !moved
                                        && (Math.abs(activeTranslation.x) > 4 || Math.abs(activeTranslation.y) > 4)) {
                                    moved = true
                                    page.pinDragging = true
                                    page.closeMenus()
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
                            width: page.cardWidth
                            height: page.cardHeight
                            onEntered: (ev) => {
                                const from = ev.source ? ev.source.index : -1
                                if (from >= 0 && from !== slot.index) pinModel.move(from, slot.index, 1)
                            }
                        }
                    }
                }
            }

            // Paginação para pastas grandes (evita criar centenas de cartões de uma vez)
            QQC2.Button {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: Kirigami.Units.largeSpacing
                visible: page.hiddenBookmarksCount > 0
                icon.name: "view-more-symbolic"
                text: "Mostrar mais favoritos (" + page.hiddenBookmarksCount + " restantes)"
                onClicked: {
                    page.bookmarkLimit += 30
                    page.syncPins()
                }
            }

            // Pasta vazia (quando dentro de uma pasta sem subpastas nem favoritos)
            Kirigami.PlaceholderMessage {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: Kirigami.Units.gridUnit * 2
                Layout.maximumWidth: Kirigami.Units.gridUnit * 26
                visible: page.inSubfolder && page.currentFolders.length === 0 && pinModel.count === 0
                icon.name: "folder-open"
                text: "Esta pasta está vazia"
                explanation: "Mova favoritos para cá pela estrela (Ctrl+D), pelo menu dos cartões ou pelo painel lateral."
                helpfulAction: Kirigami.Action {
                    icon.name: "folder-new"
                    text: "Nova subpasta"
                    onTriggered: page.openFolderDialog("create", page.currentFolderId, "")
                }
            }

            // ---- mais visitados
            SectionTitle { text: "Mais visitados"; visible: page.topList.length > 0 }
            CardGrid { model: page.topList; isPinned: false; visible: page.topList.length > 0 }

            // ---- vazio
            Kirigami.PlaceholderMessage {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: Kirigami.Units.gridUnit * 2.5
                Layout.maximumWidth: Kirigami.Units.gridUnit * 26
                visible: page.empty && !page.inSubfolder
                icon.name: page.incognito ? "view-private" : "bookmarks"
                text: "Seus sites vão aparecer aqui"
                explanation: page.incognito
                    ? "Sites fixados aparecem também na aba anônima."
                    : "Os sites que você mais visita viram cartões nesta página. Fixe os favoritos com a estrela (Ctrl+D)."
                helpfulAction: Kirigami.Action {
                    icon.name: "folder-new"
                    text: "Criar pasta de favoritos"
                    onTriggered: page.openFolderDialog("create", "", "")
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

    // ---------------------------------------------------------------- menus e diálogos
    QQC2.Menu {
        id: cardMenu
        property var site: ({})
        property bool pinned: false
        property Item opener: null
        property var queued: null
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
            visible: cardMenu.pinned
            height: visible ? implicitHeight : 0
            text: "Mover para pasta…"
            icon.name: "folder"
            onTriggered: page.openMoveDialog(cardMenu.site.url)
        }
        QQC2.MenuItem {
            text: cardMenu.pinned ? "Desafixar (remover dos favoritos)" : "Fixar nos favoritos"
            icon.name: cardMenu.pinned ? "edit-delete-remove" : "bookmark-new"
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

    QQC2.Menu {
        id: folderMenu
        property var folder: ({})
        property Item opener: null
        popupType: QQC2.Popup.Item
        modal: true
        dim: false
        closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutside

        QQC2.MenuItem {
            text: "Abrir pasta"
            icon.name: "folder-open"
            onTriggered: page.openFolder(folderMenu.folder.id)
        }
        QQC2.MenuItem {
            text: "Nova subpasta"
            icon.name: "folder-new"
            onTriggered: page.openFolderDialog("create", folderMenu.folder.id, "")
        }
        QQC2.MenuItem {
            text: "Renomear"
            icon.name: "edit-rename"
            onTriggered: page.openFolderDialog("rename", folderMenu.folder.id, folderMenu.folder.name)
        }
        QQC2.MenuSeparator {}
        QQC2.MenuItem {
            text: "Excluir pasta"
            icon.name: "edit-delete"
            onTriggered: page.requestDeleteFolder(folderMenu.folder)
        }
    }

    Kirigami.Dialog {
        id: folderDialog
        property string mode: "create"     // "create" | "rename"
        property string targetId: ""
        padding: Kirigami.Units.largeSpacing
        title: mode === "rename" ? "Renomear pasta" : "Nova pasta de favoritos"
        standardButtons: QQC2.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: folderDialog.mode === "rename" ? "Salvar" : "Criar"
                icon.name: "dialog-ok-apply"
                enabled: folderNameField.text.trim().length > 0
                onTriggered: folderDialog.submit()
            },
            Kirigami.Action {
                text: "Cancelar"
                icon.name: "dialog-cancel"
                onTriggered: folderDialog.close()
            }
        ]
        function submit() {
            const name = folderNameField.text.trim()
            if (!name || !page.store) return
            if (mode === "rename") page.store.renameBookmarkFolder(targetId, name)
            else page.store.createBookmarkFolder(name, targetId)
            close()
        }
        Item {
            implicitWidth: Kirigami.Units.gridUnit * 20
            implicitHeight: folderNameField.implicitHeight
            QQC2.TextField {
                id: folderNameField
                width: parent.width
                placeholderText: "Nome da pasta"
                onAccepted: folderDialog.submit()
            }
        }
    }

    Kirigami.Dialog {
        id: moveDialog
        property string bookmarkUrl: ""
        property var choices: []
        padding: Kirigami.Units.largeSpacing
        title: "Mover favorito para pasta"
        standardButtons: QQC2.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: "Nova pasta…"
                icon.name: "folder-new"
                onTriggered: {
                    moveDialog.close()
                    page.openFolderDialog("create", page.currentFolderId, "")
                }
            },
            Kirigami.Action {
                text: "Cancelar"
                icon.name: "dialog-cancel"
                onTriggered: moveDialog.close()
            }
        ]
        Item {
            implicitWidth: Kirigami.Units.gridUnit * 20
            implicitHeight: Math.min(Kirigami.Units.gridUnit * 16, moveList.contentHeight)
            QQC2.ScrollView {
                anchors.fill: parent
                ListView {
                    id: moveList
                    clip: true
                    model: moveDialog.choices
                    delegate: QQC2.ItemDelegate {
                        required property var modelData
                        width: ListView.view.width
                        icon.name: modelData.id ? "folder" : "bookmarks"
                        text: "  ".repeat(modelData.depth) + modelData.name
                        onClicked: {
                            if (page.store && moveDialog.bookmarkUrl) {
                                page.store.moveBookmarkToFolder(moveDialog.bookmarkUrl, modelData.id)
                            }
                            moveDialog.close()
                        }
                    }
                }
            }
        }
    }

    ConfirmDialog {
        id: deleteFolderDialog
        property string folderId: ""
        title: "Excluir pasta?"
        customFooterActions: [
            Kirigami.Action {
                text: "Excluir"
                icon.name: "edit-delete"
                onTriggered: {
                    if (page.store && deleteFolderDialog.folderId) {
                        page.store.deleteBookmarkFolder(deleteFolderDialog.folderId, false)
                    }
                    deleteFolderDialog.close()
                }
            },
            Kirigami.Action {
                text: "Cancelar"
                icon.name: "dialog-cancel"
                onTriggered: deleteFolderDialog.close()
            }
        ]
    }

    function openFolderDialog(mode, targetId, initialName) {
        closeMenus()
        folderDialog.mode = mode
        folderDialog.targetId = targetId || ""
        folderNameField.text = initialName || ""
        folderDialog.open()
        folderNameField.forceActiveFocus()
        folderNameField.selectAll()
    }

    function openMoveDialog(url) {
        if (!page.store) return
        closeMenus()
        const list = [{ id: "", name: "Favoritos (Raiz)", depth: 0 }]
        for (const f of page.store.allFolders()) {
            list.push({ id: f.id, name: f.name, depth: f.depth + 1 })
        }
        moveDialog.bookmarkUrl = url
        moveDialog.choices = list
        moveDialog.open()
    }

    function requestDeleteFolder(folder) {
        if (!folder || !page.store) return
        if ((folder.totalCount || 0) === 0) {
            page.store.deleteBookmarkFolder(folder.id, false)
            return
        }
        deleteFolderDialog.folderId = folder.id
        deleteFolderDialog.title = "Excluir a pasta “" + folder.name + "”?"
        deleteFolderDialog.subtitle = "Os favoritos e subpastas dentro dela serão movidos para fora da pasta."
        deleteFolderDialog.open()
    }

    function openCardMenu(site, pinned, opener, menuWasOpen, mouseX, mouseY) {
        if (menuWasOpen) return
        folderMenu.dismiss()
        const p = mouseX === undefined ? opener.mapToItem(page, 0, opener.height)
                                       : opener.mapToItem(page, mouseX, mouseY)
        const req = { site: site, pinned: pinned, opener: opener, x: p.x, y: p.y }
        if (cardMenu.visible) {
            cardMenu.queued = req
            if (cardMenu.opened) cardMenu.dismiss()
            return
        }
        showCardMenu(req)
    }

    function openFolderMenu(folder, opener, menuWasOpen, mouseX, mouseY) {
        if (menuWasOpen) return
        cardMenu.dismiss()
        const p = mouseX === undefined ? opener.mapToItem(page, 0, opener.height)
                                       : opener.mapToItem(page, mouseX, mouseY)
        folderMenu.folder = folder
        folderMenu.opener = opener
        folderMenu.popup(p.x, p.y)
    }

    function closeMenus() {
        cardMenu.queued = null
        cardMenu.dismiss()
        folderMenu.dismiss()
    }
    function closeCardMenu() { closeMenus() }

    function showCardMenu(req) {
        cardMenu.site = req.site
        cardMenu.pinned = req.pinned
        cardMenu.opener = req.opener
        cardMenu.popup(req.x, req.y)
    }
    function togglePin(site, pinned) {
        if (!page.store) return
        if (pinned) page.store.removeBookmark(site.url)
        else page.store.addBookmarkToFolder(site.url, site.title || site.host || site.url, site.icon || "", page.currentFolderId)
    }
    Connections {
        target: scroller.contentItem
        function onContentYChanged() { page.closeMenus() }
    }
    Connections {
        target: page.Window.window
        function onActiveChanged() { if (!page.Window.window.active) page.closeMenus() }
    }

    // ---------------------------------------------------------------- modelo paginado de fixados
    ListModel { id: pinModel }
    property bool pinDragging: false
    function syncPins() {
        if (pinDragging) return
        const full = page.allFolderBookmarks
        const src = full.slice(0, page.bookmarkLimit)
        let same = src.length === pinModel.count
        for (let i = 0; same && i < src.length; i++) {
            const m = pinModel.get(i)
            same = m.url === src[i].url && m.title === (src[i].title || "") && m.icon === (src[i].icon || "")
        }
        if (same) return
        pinModel.clear()
        for (const b of src) {
            pinModel.append({
                url: b.url,
                title: b.title || "",
                icon: b.icon || "",
                host: b.host || ""
            })
        }
    }
    Component.onCompleted: refreshBookmarks()
    function commitPins() {
        if (!page.store) return
        const urls = []
        for (let i = 0; i < pinModel.count; i++) urls.push(pinModel.get(i).url)
        page.store.setBookmarkOrderInFolder(urls, page.currentFolderId)
        syncPins()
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

    // Cartão leve de pasta de favoritos
    component FolderCard: Rectangle {
        id: fcard
        property var folder: ({})
        readonly property bool hovered: fHover.hovered
        readonly property string summary: {
            const sc = folder.subfolderCount || 0
            const bc = folder.bookmarkCount || 0
            if (sc === 0 && bc === 0) return "Pasta vazia"
            const parts = []
            if (sc > 0) parts.push(sc === 1 ? "1 pasta" : sc + " pastas")
            if (bc > 0) parts.push(bc === 1 ? "1 favorito" : bc + " favoritos")
            return parts.join(" · ")
        }

        width: page.cardWidth
        height: page.cardHeight
        radius: Kirigami.Units.cornerRadius * 2
        Kirigami.Theme.colorSet: Kirigami.Theme.View
        Kirigami.Theme.inherit: false
        color: hovered ? Qt.tint(Kirigami.Theme.backgroundColor, Qt.alpha(Kirigami.Theme.highlightColor, 0.08))
                       : Kirigami.Theme.backgroundColor
        border.width: 1
        border.color: hovered ? Qt.alpha(Kirigami.Theme.highlightColor, 0.45)
                              : Qt.alpha(Kirigami.Theme.textColor, 0.14)

        HoverHandler { id: fHover; cursorShape: Qt.PointingHandCursor }
        TapHandler {
            acceptedButtons: Qt.LeftButton
            onTapped: if (!fMoreBtn.hovered) page.openFolder(fcard.folder.id)
        }
        TapHandler {
            acceptedButtons: Qt.RightButton
            property bool menuWasOpen: false
            onPressedChanged: if (pressed) menuWasOpen = folderMenu.visible && folderMenu.opener === fcard
            onTapped: (point) => page.openFolderMenu(fcard.folder, fcard, menuWasOpen,
                                                     point.position.x, point.position.y)
        }

        Rectangle {
            id: fIconBox
            anchors.left: parent.left
            anchors.leftMargin: Kirigami.Units.mediumSpacing
            anchors.verticalCenter: parent.verticalCenter
            width: Kirigami.Units.iconSizes.medium + Kirigami.Units.smallSpacing * 2
            height: width
            radius: Kirigami.Units.cornerRadius * 2
            color: Qt.alpha(Kirigami.Theme.highlightColor, 0.16)
            Kirigami.Icon {
                anchors.centerIn: parent
                width: Kirigami.Units.iconSizes.smallMedium
                height: width
                source: "folder"
                color: Kirigami.Theme.highlightColor
            }
        }

        Column {
            anchors.left: fIconBox.right
            anchors.leftMargin: Kirigami.Units.mediumSpacing
            anchors.right: fMoreBtn.left
            anchors.rightMargin: Kirigami.Units.smallSpacing
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1
            QQC2.Label {
                width: parent.width
                textFormat: Text.PlainText
                text: fcard.folder.name || ""
                elide: Text.ElideRight
                maximumLineCount: 1
                font.weight: Font.DemiBold
            }
            QQC2.Label {
                width: parent.width
                text: fcard.summary
                elide: Text.ElideRight
                opacity: 0.6
                font: Kirigami.Theme.smallFont
            }
        }

        QQC2.ToolButton {
            id: fMoreBtn
            anchors.right: parent.right
            anchors.rightMargin: StyleTokens.itemSpacing
            anchors.verticalCenter: parent.verticalCenter
            icon.name: "overflow-menu"
            text: "Ações da pasta"
            display: QQC2.AbstractButton.IconOnly
            opacity: fcard.hovered || hovered || checked ? 1 : 0.55
            Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
            checked: folderMenu.visible && folderMenu.opener === fMoreBtn
            property bool menuWasOpen: false
            onPressed: menuWasOpen = folderMenu.visible && folderMenu.opener === fMoreBtn
            onClicked: page.openFolderMenu(fcard.folder, fMoreBtn, menuWasOpen)
            QQC2.ToolTip.text: text
            QQC2.ToolTip.visible: hovered && !checked
        }
    }

    // Cartão leve de site: favicon assíncrono, nome, endereço, estrela e menu de ações.
    component SiteCard: Rectangle {
        id: card
        objectName: "siteCard"
        property var site: ({})
        property bool isPinned: false
        property bool dragging: false
        readonly property bool hovered: cardHover.hovered
        readonly property bool overButtons: starButton.hovered || moreButton.hovered
        readonly property string host: site.host || (site.url || "").replace(/^https?:\/\/(www\.)?/, "").split("/")[0]

        width: page.cardWidth
        height: page.cardHeight
        radius: Kirigami.Units.cornerRadius * 2
        Kirigami.Theme.colorSet: Kirigami.Theme.View
        Kirigami.Theme.inherit: false
        color: dragging || hovered
               ? Qt.tint(Kirigami.Theme.backgroundColor, Qt.alpha(Kirigami.Theme.highlightColor, dragging ? 0.14 : 0.07))
               : Kirigami.Theme.backgroundColor
        border.width: 1
        border.color: dragging || hovered
                      ? Qt.alpha(Kirigami.Theme.highlightColor, dragging ? 0.65 : 0.35)
                      : Qt.alpha(Kirigami.Theme.textColor, 0.13)
        z: dragging ? 10 : 0
        scale: dragging ? 1.03 : 1

        HoverHandler { id: cardHover; cursorShape: dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor }
        TapHandler {
            acceptedButtons: Qt.LeftButton
            onTapped: if (!card.overButtons && !card.dragging) page.openRequested(card.site.url)
        }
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

        Rectangle {
            id: iconBox
            anchors.left: parent.left
            anchors.leftMargin: Kirigami.Units.mediumSpacing
            anchors.verticalCenter: parent.verticalCenter
            width: Kirigami.Units.iconSizes.medium + Kirigami.Units.smallSpacing * 2
            height: width
            radius: Kirigami.Units.cornerRadius * 2
            color: Qt.alpha(Kirigami.Theme.highlightColor, 0.15)
            Image {
                id: fav
                anchors.centerIn: parent
                width: Kirigami.Units.iconSizes.smallMedium
                height: width
                asynchronous: true
                cache: true
                fillMode: Image.PreserveAspectFit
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

        Column {
            anchors.left: iconBox.right
            anchors.leftMargin: Kirigami.Units.mediumSpacing
            anchors.right: starButton.left
            anchors.rightMargin: Kirigami.Units.smallSpacing
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1
            QQC2.Label {
                width: parent.width
                textFormat: Text.PlainText
                text: card.site.title || card.host
                elide: Text.ElideRight
                maximumLineCount: 1
                font.weight: Font.DemiBold
            }
            QQC2.Label {
                width: parent.width
                text: card.host
                elide: Text.ElideRight
                opacity: 0.6
                font: Kirigami.Theme.smallFont
            }
        }

        QQC2.ToolButton {
            id: starButton
            anchors.right: moreButton.left
            anchors.verticalCenter: parent.verticalCenter
            icon.name: card.isPinned ? "starred-symbolic" : "non-starred-symbolic"
            text: card.isPinned ? "Desafixar (remover dos favoritos)" : "Fixar nos favoritos"
            display: QQC2.AbstractButton.IconOnly
            opacity: card.isPinned || card.hovered || hovered ? 1 : 0.45
            Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
            onClicked: page.togglePin(card.site, card.isPinned)
            QQC2.ToolTip.text: text
            QQC2.ToolTip.visible: hovered
        }
        QQC2.ToolButton {
            id: moreButton
            objectName: "cardMore"
            anchors.right: parent.right
            anchors.rightMargin: StyleTokens.itemSpacing
            anchors.verticalCenter: parent.verticalCenter
            icon.name: "overflow-menu"
            text: "Mais ações"
            display: QQC2.AbstractButton.IconOnly
            checked: cardMenu.visible && cardMenu.opener === moreButton
            property bool menuWasOpen: false
            onPressed: menuWasOpen = cardMenu.visible && cardMenu.opener === moreButton
            onClicked: page.openCardMenu(card.site, card.isPinned, moreButton, menuWasOpen)
            QQC2.ToolTip.text: text
            QQC2.ToolTip.visible: hovered && !checked
        }
    }
}
