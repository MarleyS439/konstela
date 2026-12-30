// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import QtQuick.Layouts
import QtWebEngine
import org.kde.kirigami as Kirigami
import "Text.js" as T
import "Days.js" as Days

// Painel lateral fixo: favoritos, histórico, downloads, senhas e buscadores.
Rectangle {
    id: side

    property var store
    property var passwords
    property var downloads: []
    property var profiles: null
    property var extensions: null
    property var permissions: null
    property var securityLog: null
    property string permissionFilter: ""
    property string section: "bookmarks"
    property bool shown: true           // fechada, as listas pesadas (histórico) nem são montadas
    property var collapsedBookmarkFolders: ({})
    property var collapsedFolderIds: []

    function toggleBookmarkFolder(fid) {
        const next = Object.assign({}, collapsedBookmarkFolders)
        if (next[fid]) delete next[fid]
        else next[fid] = true
        collapsedBookmarkFolders = next
        collapsedFolderIds = Object.keys(next)
    }

    function openBookmarkFolderDialog(mode, targetId, initialName) {
        bmFolderDialog.mode = mode
        bmFolderDialog.targetId = targetId || ""
        bmFolderNameField.text = initialName || ""
        bmFolderDialog.open()
        bmFolderNameField.forceActiveFocus()
        bmFolderNameField.selectAll()
    }

    function openBookmarkMoveDialog(url) {
        const list = [{ id: "", name: "Favoritos (Raiz)", depth: 0 }]
        for (const f of side.store.allFolders()) {
            list.push({ id: f.id, name: f.name, depth: f.depth + 1 })
        }
        bmMoveDialog.bookmarkUrl = url
        bmMoveDialog.choices = list
        bmMoveDialog.open()
    }

    function requestDeleteBookmarkFolder(folder) {
        if (!folder) return
        if ((folder.count || 0) === 0) {
            side.store.deleteBookmarkFolder(folder.id, false)
            return
        }
        side.confirm("Excluir a pasta “" + folder.name + "”?",
                     "Os favoritos e subpastas dentro dela serão movidos para fora da pasta.",
                     () => side.store.deleteBookmarkFolder(folder.id, false), "Excluir")
    }

    signal openUrl(string url, bool newTab, bool background)
    signal closeRequested()
    signal masterPasswordRequested(string mode)

    readonly property var sections: [
        { id: "bookmarks", title: "Favoritos", icon: "bookmarks" },
        { id: "history", title: "Histórico", icon: "view-history" },
        { id: "downloads", title: "Downloads", icon: "download" },
        { id: "passwords", title: "Senhas", icon: "dialog-password" },
        { id: "permissions", title: "Permissões", icon: "security-medium" },
        { id: "engines", title: "Buscadores", icon: "search" },
        { id: "extensions", title: "Extensões", icon: "plugins" },
        { id: "security", title: "Segurança", icon: "security-high" },
    ]

    Kirigami.Theme.colorSet: Kirigami.Theme.View
    Kirigami.Theme.inherit: false
    color: Kirigami.Theme.backgroundColor

    // Confirmação antes de ações que apagam dados (ou que expõem algo sensível na tela)
    function confirm(title, subtitle, action, actionText, actionIcon) {
        confirmDialog.actionText = actionText || "Apagar"
        confirmDialog.actionIcon = actionIcon || "edit-delete"
        confirmDialog.title = title
        confirmDialog.subtitle = subtitle
        confirmDialog.action = action
        confirmDialog.open()
    }

    ConfirmDialog {
        id: confirmDialog
        preferredWidth: Kirigami.Units.gridUnit * 22
        property var action: null
        property string actionText: "Apagar"
        property string actionIcon: "edit-delete"
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: confirmDialog.actionText
                icon.name: confirmDialog.actionIcon
                onTriggered: {
                    if (confirmDialog.action) confirmDialog.action()
                    confirmDialog.action = null
                    confirmDialog.close()
                }
            },
            Kirigami.Action {
                text: "Cancelar"
                icon.name: "dialog-cancel"
                onTriggered: { confirmDialog.action = null; confirmDialog.close() }
            }
        ]
    }

    function formatBytes(n) {
        if (n < 0) return "?"
        const units = ["B", "KB", "MB", "GB", "TB"]
        let i = 0
        while (n >= 1024 && i < units.length - 1) { n /= 1024; i++ }
        return Number(n).toLocaleString(Qt.locale(), "f", i === 0 ? 0 : 1) + " " + units[i]
    }
    function formatEta(s) {
        s = Math.round(s)
        if (s < 60) return s + " s"
        if (s < 3600) return Math.floor(s / 60) + " min " + (s % 60 ? (s % 60) + " s" : "")
        return Math.floor(s / 3600) + " h " + Math.floor((s % 3600) / 60) + " min"
    }
    // "12,3 MB de 45,0 MB · 2,1 MB/s · 15 s restantes"
    function progressText(d) {
        if (d.isPaused) return "Pausado · " + formatBytes(d.receivedBytes) + (d.totalBytes > 0 ? " de " + formatBytes(d.totalBytes) : "")
        const sp = profiles ? profiles.statsFor(d).speed : 0
        let t = formatBytes(d.receivedBytes) + (d.totalBytes > 0 ? " de " + formatBytes(d.totalBytes) : " (tamanho desconhecido)")
        if (sp > 0) {
            t += " · " + formatBytes(sp) + "/s"
            if (d.totalBytes > 0) t += " · " + formatEta((d.totalBytes - d.receivedBytes) / sp).trim() + " restantes"
        }
        return t
    }
    function hostOf(u) { const m = /^[a-z]+:\/\/([^\/?#]+)/i.exec(u || ""); return m ? m[1] : "" }

    // Rótulo do dia, com cache por dia (Days.js)
    function dayLabel(ts) { return Days.label(ts) }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Cabeçalho com as seções
        QQC2.ToolBar {
            Layout.fillWidth: true
            Kirigami.Theme.colorSet: Kirigami.Theme.Window
            Kirigami.Theme.inherit: false

            RowLayout {
                anchors.fill: parent
                spacing: 0
                Repeater {
                    model: side.sections
                    delegate: QQC2.ToolButton {
                        required property var modelData
                        icon.name: modelData.icon
                        checkable: true
                        checked: side.section === modelData.id
                        onClicked: side.section = modelData.id
                        display: QQC2.AbstractButton.IconOnly
                        text: modelData.title
                        QQC2.ToolTip.text: modelData.title
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                    }
                }
                Item { Layout.fillWidth: true }
                QQC2.ToolButton {
                    icon.name: "window-close"
                    text: "Fechar painel lateral"
                    display: QQC2.AbstractButton.IconOnly
                    onClicked: side.closeRequested()
                    QQC2.ToolTip.text: text
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                }
            }
        }

        Kirigami.Heading {
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.largeSpacing
            Layout.bottomMargin: Kirigami.Units.smallSpacing
            level: 2
            text: side.sections.find(s => s.id === side.section).title
        }

        StackLayout {
            id: sectionStack
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: side.sections.findIndex(s => s.id === side.section)
            onCurrentIndexChanged: sectionFade.restart()
            NumberAnimation {
                id: sectionFade
                target: sectionStack
                property: "opacity"
                from: 0
                to: 1
                duration: Kirigami.Units.longDuration
                easing.type: Easing.OutQuad
            }

            // ------------------------------------------------ favoritos
            Item {
                id: bookmarksPane
                property string dragUrl: ""
                property string dragTitle: ""
                property string dragIcon: ""
                property string dragFolder: ""
                property real dragLocalY: -1
                readonly property bool dragging: dragUrl !== ""

                function startBookmarkDrag(item, sceneX, sceneY) {
                    dragUrl = item.url || ""
                    dragTitle = item.title || item.url || ""
                    dragIcon = item.icon || ""
                    dragFolder = item.folder || ""
                    updateBookmarkDrag(sceneX, sceneY)
                }

                function updateBookmarkDrag(sceneX, sceneY) {
                    const local = bookmarksPane.mapFromItem(null, sceneX, sceneY)
                    dragGhost.x = Math.max(4, Math.min(bookmarksPane.width - dragGhost.width - 4, local.x - dragGhost.width / 2))
                    dragGhost.y = Math.max(4, Math.min(bookmarksPane.height - dragGhost.height - 4, local.y - dragGhost.height / 2))
                    const listPt = bookmarkList.mapFromItem(null, sceneX, sceneY)
                    dragLocalY = listPt.y
                }

                function endBookmarkDrag() {
                    if (!dragging) return
                    dragGhost.Drag.drop()
                    dragUrl = ""
                    dragTitle = ""
                    dragIcon = ""
                    dragFolder = ""
                    dragLocalY = -1
                }

                function reorderOverTarget(draggedUrl, targetUrl, targetFolder) {
                    if (!draggedUrl || !targetUrl || draggedUrl === targetUrl) return
                    if (side.store.bookmarkFolder(draggedUrl) !== targetFolder) {
                        side.store.moveBookmarkToFolder(draggedUrl, targetFolder)
                    }
                    const items = side.store.homeFolderView(targetFolder).bookmarks || []
                    const urls = []
                    for (const b of items) {
                        if (b.url !== draggedUrl) urls.push(b.url)
                    }
                    const targetIdx = urls.indexOf(targetUrl)
                    if (targetIdx >= 0) urls.splice(targetIdx, 0, draggedUrl)
                    else urls.push(draggedUrl)
                    side.store.setBookmarkOrderInFolder(urls, targetFolder)
                }

                Timer {
                    interval: 25
                    repeat: true
                    running: bookmarksPane.dragging && bookmarkList.contentHeight > bookmarkList.height
                    onTriggered: {
                        const y = bookmarksPane.dragLocalY
                        if (y < 0) return
                        const edge = Kirigami.Units.gridUnit * 2
                        const step = Kirigami.Units.gridUnit * 0.65
                        if (y < edge) {
                            bookmarkList.contentY = Math.max(0, bookmarkList.contentY - step)
                        } else if (y > bookmarkList.height - edge) {
                            bookmarkList.contentY = Math.min(bookmarkList.contentHeight - bookmarkList.height,
                                                             bookmarkList.contentY + step)
                        }
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    spacing: Kirigami.Units.smallSpacing
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: Kirigami.Units.largeSpacing
                        Layout.rightMargin: Kirigami.Units.largeSpacing
                        spacing: Kirigami.Units.smallSpacing
                        Kirigami.SearchField {
                            focusSequences: []    // sem atalho próprio (evita Ctrl+F ambíguo)
                            id: bookmarkSearch
                            Layout.fillWidth: true
                            placeholderText: "Filtrar favoritos"
                        }
                        QQC2.ToolButton {
                            icon.name: "folder-new"
                            onClicked: side.openBookmarkFolderDialog("create", "", "")
                            QQC2.ToolTip.text: "Nova pasta de favoritos"
                            QQC2.ToolTip.visible: hovered
                        }
                    }

                    // Zona rápida para tirar um favorito da pasta e soltar na raiz
                    QQC2.Label {
                        Layout.fillWidth: true
                        Layout.leftMargin: Kirigami.Units.largeSpacing
                        Layout.rightMargin: Kirigami.Units.largeSpacing
                        text: "Dica: Ctrl+clique ou botão do meio abre em nova aba."
                        font: Kirigami.Theme.smallFont
                        opacity: 0.65
                        wrapMode: Text.WordWrap
                    }

                    Rectangle {
                        id: rootDropZone
                        Layout.fillWidth: true
                        Layout.leftMargin: Kirigami.Units.largeSpacing
                        Layout.rightMargin: Kirigami.Units.largeSpacing
                        Layout.preferredHeight: visible ? Kirigami.Units.gridUnit * 2 : 0
                        visible: bookmarksPane.dragging && bookmarksPane.dragFolder !== ""
                        radius: Kirigami.Units.cornerRadius * 2
                        color: rootDrop.containsDrag ? Qt.alpha(Kirigami.Theme.highlightColor, 0.22)
                                                     : Qt.alpha(Kirigami.Theme.highlightColor, 0.08)
                        border.width: rootDrop.containsDrag ? 2 : 1
                        border.color: rootDrop.containsDrag ? Kirigami.Theme.highlightColor
                                                            : Qt.alpha(Kirigami.Theme.highlightColor, 0.4)
                        Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: Kirigami.Units.smallSpacing
                            Kirigami.Icon {
                                source: "bookmarks"
                                implicitWidth: Kirigami.Units.iconSizes.small
                                implicitHeight: implicitWidth
                                color: Kirigami.Theme.highlightColor
                            }
                            QQC2.Label {
                                text: "Soltar aqui para mover para a raiz"
                                font.pointSize: Kirigami.Theme.smallFont.pointSize
                                font.weight: Font.DemiBold
                                color: Kirigami.Theme.highlightColor
                            }
                        }

                        DropArea {
                            id: rootDrop
                            anchors.fill: parent
                            keys: ["konstela-bookmark"]
                            onDropped: (drop) => {
                                if (bookmarksPane.dragUrl) {
                                    side.store.moveBookmarkToFolder(bookmarksPane.dragUrl, "")
                                    drop.accept(Qt.MoveAction)
                                }
                            }
                        }
                    }

                    QQC2.ScrollView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        ListView {
                            id: bookmarkList
                            clip: true
                            model: {
                                if (!side.shown || side.section !== "bookmarks") return []
                                return (side.store.bookmarkRevision, side.store.folderRevision,
                                        side.store.sidebarBookmarkTree(bookmarkSearch.text, side.collapsedFolderIds))
                            }
                            delegate: Loader {
                                id: bmLoader
                                required property var modelData
                                width: ListView.view.width
                                sourceComponent: modelData.isFolder ? bmFolderComp : bmRowComp

                                Component {
                                    id: bmFolderComp
                                    QQC2.ItemDelegate {
                                        readonly property var folder: bmLoader.modelData
                                        readonly property bool dropHover: folderDrop.containsDrag && bookmarksPane.dragFolder !== folder.id
                                        width: ListView.view ? ListView.view.width : bmLoader.width
                                        leftPadding: Kirigami.Units.largeSpacing + folder.depth * Kirigami.Units.gridUnit
                                        onClicked: if (!bookmarkSearch.text) side.toggleBookmarkFolder(folder.id)

                                        background: Rectangle {
                                            color: dropHover ? Qt.alpha(Kirigami.Theme.highlightColor, 0.2)
                                                 : hovered ? Qt.alpha(Kirigami.Theme.textColor, 0.06) : "transparent"
                                            border.width: dropHover ? 1.5 : 0
                                            border.color: Kirigami.Theme.highlightColor
                                            radius: Kirigami.Units.cornerRadius
                                            Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
                                        }

                                        DropArea {
                                            id: folderDrop
                                            anchors.fill: parent
                                            keys: ["konstela-bookmark"]
                                            onDropped: (drop) => {
                                                if (bookmarksPane.dragUrl) {
                                                    side.store.moveBookmarkToFolder(bookmarksPane.dragUrl, folder.id)
                                                    if (!folder.expanded && !bookmarkSearch.text) {
                                                        side.toggleBookmarkFolder(folder.id)
                                                    }
                                                    drop.accept(Qt.MoveAction)
                                                }
                                            }
                                        }

                                        Timer {
                                            interval: 550
                                            running: folderDrop.containsDrag && !folder.expanded && !bookmarkSearch.text
                                            onTriggered: side.toggleBookmarkFolder(folder.id)
                                        }

                                        TapHandler {
                                            acceptedButtons: Qt.RightButton
                                            onTapped: (pt) => {
                                                bmFolderMenu.folder = folder
                                                bmFolderMenu.popup(parent, pt.position.x, pt.position.y)
                                            }
                                        }

                                        contentItem: RowLayout {
                                            spacing: Kirigami.Units.smallSpacing
                                            Kirigami.Icon {
                                                source: folder.expanded ? "go-down" : "go-next"
                                                implicitWidth: Kirigami.Units.iconSizes.small
                                                implicitHeight: implicitWidth
                                                opacity: 0.6
                                            }
                                            Kirigami.Icon {
                                                source: folder.expanded || dropHover ? "folder-open" : "folder"
                                                implicitWidth: Kirigami.Units.iconSizes.small
                                                implicitHeight: implicitWidth
                                                color: Kirigami.Theme.highlightColor
                                            }
                                            QQC2.Label {
                                                Layout.fillWidth: true
                                                textFormat: Text.PlainText
                                                text: folder.name
                                                font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                            }
                                            QQC2.Label {
                                                visible: folder.count > 0
                                                text: folder.count
                                                opacity: 0.55
                                                font: Kirigami.Theme.smallFont
                                            }
                                            QQC2.ToolButton {
                                                id: fMenuBtn
                                                icon.name: "overflow-menu"
                                                text: "Ações da pasta"
                                                display: QQC2.AbstractButton.IconOnly
                                                onClicked: {
                                                    bmFolderMenu.folder = folder
                                                    bmFolderMenu.popup(fMenuBtn, 0, fMenuBtn.height)
                                                }
                                                QQC2.ToolTip.text: text
                                                QQC2.ToolTip.visible: hovered
                                            }
                                        }
                                    }
                                }

                                Component {
                                    id: bmRowComp
                                    SiteRow {
                                        id: bookmarkRow
                                        readonly property var item: bmLoader.modelData
                                        width: ListView.view ? ListView.view.width : bmLoader.width
                                        leftPadding: Kirigami.Units.largeSpacing + item.depth * Kirigami.Units.gridUnit
                                        site: item
                                        subtitle: item.url
                                        opacity: bookmarksPane.dragUrl === item.url ? 0.35 : 1
                                        Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            height: 2
                                            radius: 1
                                            color: Kirigami.Theme.highlightColor
                                            visible: rowDrop.containsDrag && bookmarksPane.dragUrl !== item.url
                                        }

                                        DropArea {
                                            id: rowDrop
                                            anchors.fill: parent
                                            keys: ["konstela-bookmark"]
                                            onDropped: (drop) => {
                                                if (bookmarksPane.dragUrl && bookmarksPane.dragUrl !== item.url) {
                                                    bookmarksPane.reorderOverTarget(bookmarksPane.dragUrl, item.url, item.folder || "")
                                                    drop.accept(Qt.MoveAction)
                                                }
                                            }
                                        }

                                        DragHandler {
                                            id: rowDrag
                                            target: null
                                            acceptedButtons: Qt.LeftButton
                                            enabled: !bMenuBtn.hovered && !bDelBtn.hovered
                                            dragThreshold: 6
                                            grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromAnything
                                            onActiveChanged: {
                                                if (active) {
                                                    const p = centroid.scenePosition
                                                    bookmarksPane.startBookmarkDrag(item, p.x, p.y)
                                                } else if (bookmarksPane.dragUrl === item.url) {
                                                    bookmarksPane.endBookmarkDrag()
                                                }
                                            }
                                            onCentroidChanged: if (active && bookmarksPane.dragUrl === item.url) {
                                                const p = centroid.scenePosition
                                                bookmarksPane.updateBookmarkDrag(p.x, p.y)
                                            }
                                        }

                                        TapHandler {
                                            acceptedButtons: Qt.RightButton
                                            onTapped: (pt) => {
                                                bmItemMenu.site = item
                                                bmItemMenu.popup(bookmarkRow, pt.position.x, pt.position.y)
                                            }
                                        }
                                        trailing: RowLayout {
                                            spacing: 0
                                            QQC2.ToolButton {
                                                id: bMenuBtn
                                                icon.name: "overflow-menu"
                                                text: "Mover ou abrir"
                                                display: QQC2.AbstractButton.IconOnly
                                                onClicked: {
                                                    bmItemMenu.site = bookmarkRow.site
                                                    bmItemMenu.popup(bMenuBtn, 0, bMenuBtn.height)
                                                }
                                                QQC2.ToolTip.text: text
                                                QQC2.ToolTip.visible: hovered
                                            }
                                            QQC2.ToolButton {
                                                id: bDelBtn
                                                icon.name: "edit-delete-remove"
                                                text: "Remover favorito"
                                                display: QQC2.AbstractButton.IconOnly
                                                onClicked: side.store.removeBookmark(bookmarkRow.site.url)
                                                QQC2.ToolTip.text: text
                                                QQC2.ToolTip.visible: hovered
                                            }
                                        }
                                    }
                                }
                            }
                            Kirigami.PlaceholderMessage {
                                anchors.centerIn: parent
                                width: parent.width - Kirigami.Units.gridUnit * 2
                                visible: bookmarkList.count === 0
                                icon.name: "bookmarks"
                                text: bookmarkSearch.text ? "Nada encontrado" : "Nenhum favorito"
                                explanation: bookmarkSearch.text ? "" : "Use a estrela na barra de endereço, Ctrl+D ou crie uma pasta."
                                helpfulAction: bookmarkSearch.text ? null : newBmFolderPlaceholderAction
                            }
                            Kirigami.Action {
                                id: newBmFolderPlaceholderAction
                                icon.name: "folder-new"
                                text: "Nova pasta"
                                onTriggered: side.openBookmarkFolderDialog("create", "", "")
                            }
                        }
                    }
                }

                // Cartão fantasma flutuante durante o arraste
                Rectangle {
                    id: dragGhost
                    visible: bookmarksPane.dragging
                    z: 50
                    width: Math.min(bookmarksPane.width - Kirigami.Units.largeSpacing * 2, Kirigami.Units.gridUnit * 16)
                    height: Kirigami.Units.gridUnit * 2.2
                    radius: Kirigami.Units.cornerRadius * 2
                    color: Kirigami.Theme.backgroundColor
                    border.width: 1.5
                    border.color: Kirigami.Theme.highlightColor
                    opacity: 0.94
                    Drag.active: bookmarksPane.dragging
                    Drag.keys: ["konstela-bookmark"]
                    Drag.hotSpot.x: width / 2
                    Drag.hotSpot.y: height / 2

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Kirigami.Units.mediumSpacing
                        anchors.rightMargin: Kirigami.Units.mediumSpacing
                        spacing: Kirigami.Units.smallSpacing
                        Item {
                            implicitWidth: Kirigami.Units.iconSizes.small
                            implicitHeight: implicitWidth
                            Image {
                                id: ghostFav
                                anchors.fill: parent
                                source: bookmarksPane.dragIcon
                                sourceSize: Qt.size(width, height)
                                asynchronous: true
                                cache: true
                                visible: status === Image.Ready && implicitWidth > 0
                            }
                            Kirigami.Icon {
                                anchors.fill: parent
                                visible: !ghostFav.visible
                                source: "bookmarks"
                            }
                        }
                        QQC2.Label {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: bookmarksPane.dragTitle
                            elide: Text.ElideRight
                            font.weight: Font.DemiBold
                        }
                    }
                }

                QQC2.Menu {
                    id: bmFolderMenu
                    property var folder: ({})
                    QQC2.MenuItem {
                        text: "Nova subpasta"
                        icon.name: "folder-new"
                        onTriggered: side.openBookmarkFolderDialog("create", bmFolderMenu.folder.id, "")
                    }
                    QQC2.MenuItem {
                        text: "Renomear pasta"
                        icon.name: "edit-rename"
                        onTriggered: side.openBookmarkFolderDialog("rename", bmFolderMenu.folder.id, bmFolderMenu.folder.name)
                    }
                    QQC2.MenuSeparator {}
                    QQC2.MenuItem {
                        text: "Excluir pasta"
                        icon.name: "edit-delete"
                        onTriggered: side.requestDeleteBookmarkFolder(bmFolderMenu.folder)
                    }
                }

                QQC2.Menu {
                    id: bmItemMenu
                    property var site: ({})
                    QQC2.MenuItem {
                        text: "Abrir em nova aba"
                        icon.name: "tab-new"
                        onTriggered: side.openUrl(bmItemMenu.site.url, true, false)
                    }
                    QQC2.MenuItem {
                        text: "Mover para pasta…"
                        icon.name: "folder"
                        onTriggered: side.openBookmarkMoveDialog(bmItemMenu.site.url)
                    }
                    QQC2.MenuSeparator {}
                    QQC2.MenuItem {
                        text: "Remover favorito"
                        icon.name: "edit-delete"
                        onTriggered: side.store.removeBookmark(bmItemMenu.site.url)
                    }
                }

                Kirigami.Dialog {
                    id: bmFolderDialog
                    property string mode: "create"
                    property string targetId: ""
                    padding: Kirigami.Units.largeSpacing
                    title: mode === "rename" ? "Renomear pasta" : "Nova pasta de favoritos"
                    standardButtons: QQC2.Dialog.NoButton
                    customFooterActions: [
                        Kirigami.Action {
                            text: bmFolderDialog.mode === "rename" ? "Salvar" : "Criar"
                            icon.name: "dialog-ok-apply"
                            enabled: bmFolderNameField.text.trim().length > 0
                            onTriggered: bmFolderDialog.submit()
                        },
                        Kirigami.Action {
                            text: "Cancelar"
                            icon.name: "dialog-cancel"
                            onTriggered: bmFolderDialog.close()
                        }
                    ]
                    function submit() {
                        const name = bmFolderNameField.text.trim()
                        if (!name) return
                        if (mode === "rename") side.store.renameBookmarkFolder(targetId, name)
                        else side.store.createBookmarkFolder(name, targetId)
                        close()
                    }
                    Item {
                        implicitWidth: Kirigami.Units.gridUnit * 18
                        implicitHeight: bmFolderNameField.implicitHeight
                        QQC2.TextField {
                            id: bmFolderNameField
                            width: parent.width
                            placeholderText: "Nome da pasta"
                            onAccepted: bmFolderDialog.submit()
                        }
                    }
                }

                Kirigami.Dialog {
                    id: bmMoveDialog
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
                                bmMoveDialog.close()
                                side.openBookmarkFolderDialog("create", "", "")
                            }
                        },
                        Kirigami.Action {
                            text: "Cancelar"
                            icon.name: "dialog-cancel"
                            onTriggered: bmMoveDialog.close()
                        }
                    ]
                    Item {
                        implicitWidth: Kirigami.Units.gridUnit * 18
                        implicitHeight: Math.min(Kirigami.Units.gridUnit * 15, bmMoveList.contentHeight)
                        QQC2.ScrollView {
                            anchors.fill: parent
                            ListView {
                                id: bmMoveList
                                clip: true
                                model: bmMoveDialog.choices
                                delegate: QQC2.ItemDelegate {
                                    required property var modelData
                                    width: ListView.view.width
                                    icon.name: modelData.id ? "folder" : "bookmarks"
                                    text: "  ".repeat(modelData.depth) + modelData.name
                                    onClicked: {
                                        if (bmMoveDialog.bookmarkUrl) {
                                            side.store.moveBookmarkToFolder(bmMoveDialog.bookmarkUrl, modelData.id)
                                        }
                                        bmMoveDialog.close()
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ------------------------------------------------ histórico
            ColumnLayout {
                spacing: Kirigami.Units.smallSpacing
                Kirigami.SearchField {
                    focusSequences: []    // sem atalho próprio (evita Ctrl+F ambíguo)
                    id: historySearch
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    placeholderText: "Pesquisar no histórico"
                }
                QQC2.ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ListView {
                        id: historyList
                        clip: true
                        model: {
                            // Só com o painel aberto: cada página carregada muda o histórico
                            if (!side.shown || side.section !== "history") return []
                            const q = historySearch.text.toLowerCase()
                            // (historyCount: só para refazer a lista quando o histórico muda)
                            const items = (side.store.historyCount, side.store.historyView(q, 500))
                            const out = []
                            let last = ""
                            for (const h of items) {
                                const label = side.dayLabel(h.time)
                                if (label !== last) { out.push({ header: label }); last = label }
                                out.push(h)
                            }
                            return out
                        }
                        delegate: Loader {
                            id: historyLoader
                            required property var modelData
                            width: ListView.view.width
                            sourceComponent: modelData.header ? headerRow : historyRow
                            Component {
                                id: headerRow
                                Kirigami.ListSectionHeader { text: historyLoader.modelData.header }
                            }
                            Component {
                                id: historyRow
                                SiteRow {
                                    site: historyLoader.modelData
                                    subtitle: new Date(site.time * 1000).toLocaleTimeString(Qt.locale(), "HH:mm") + " · " + site.url
                                    trailing: QQC2.ToolButton {
                                        icon.name: "edit-delete"
                                        onClicked: {
                                            const entry = historyLoader.modelData
                                            side.confirm("Apagar do histórico?", "“" + T.plain(entry.title) + "” será removido do histórico.",
                                                         () => side.store.removeHistory(entry.url))
                                        }
                                        QQC2.ToolTip.text: "Remover do histórico"
                                        QQC2.ToolTip.visible: hovered
                                    }
                                }
                            }
                        }
                        Kirigami.PlaceholderMessage {
                            anchors.centerIn: parent
                            width: parent.width - Kirigami.Units.gridUnit * 2
                            visible: historyList.count === 0
                            icon.name: "view-history"
                            text: historySearch.text ? "Nada encontrado" : "Histórico vazio"
                        }
                    }
                }
                QQC2.Button {
                    Layout.alignment: Qt.AlignRight
                    Layout.margins: Kirigami.Units.largeSpacing
                    text: "Limpar histórico"
                    icon.name: "edit-clear-history"
                    enabled: side.store.historyCount > 0
                    onClicked: side.confirm("Limpar todo o histórico?",
                                            "Todo o histórico de navegação será apagado. Isso não pode ser desfeito.",
                                            () => side.store.clearHistory())
                }
            }

            // ------------------------------------------------ downloads
            // "Baixando" (em andamento, pausados e interrompidos desta sessão) e "Baixados",
            // agrupados por data (histórico guardado; os da aba anônima só enquanto ela existe)
            ColumnLayout {
                spacing: Kirigami.Units.smallSpacing
                readonly property var rows: {
                    const out = []
                    // Downloads pausados/retomáveis guardados entre execuções
                    const pend = side.profiles && side.profiles.downloadResume
                               ? side.profiles.downloadResume.downloads.slice().reverse() : []
                    for (const p of pend)
                        out.push({ kind: "pending", p: p, group: "Baixando" })
                    const sess = side.downloads.slice().reverse()
                    for (const d of sess)
                        if (d.state !== WebEngineDownloadRequest.DownloadCompleted)
                            out.push({ kind: "active", d: d, group: "Baixando" })
                    const now = Date.now() / 1000
                    for (const d of sess)
                        if (d.state === WebEngineDownloadRequest.DownloadCompleted)      // só anônimos chegam aqui
                            out.push({ kind: "private", d: d, group: "Baixados · " + side.dayLabel(now) })
                    const done = !side.store || !side.shown || side.section !== "downloads" ? []
                               : (side.store.downloadHistoryCount, side.store.downloadHistoryList())
                    for (const r of done)
                        out.push({ kind: "done", r: r, group: "Baixados · " + side.dayLabel(r.time) })
                    return out
                }
                QQC2.ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ListView {
                        id: downloadList
                        clip: true
                        model: parent.parent.rows
                        // Cabeçalho do grupo dentro do item (seções do ListView não leem listas JS)
                        delegate: Column {
                            id: dlRow
                            required property var modelData
                            required property int index
                            width: ListView.view.width
                            Kirigami.ListSectionHeader {
                                width: parent.width
                                visible: dlRow.index === 0 || downloadList.model[dlRow.index - 1].group !== dlRow.modelData.group
                                text: dlRow.modelData.group === "Baixando"
                                      ? "Baixando (" + downloadList.model.filter(x => x.kind === "active" || x.kind === "pending").length + ")" : dlRow.modelData.group
                            }
                        QQC2.ItemDelegate {
                            id: dl
                            readonly property var modelData: dlRow.modelData
                            readonly property var d: modelData.d || null
                            readonly property var p: modelData.p || null
                            readonly property var r: modelData.r || null
                            readonly property bool pendingRow: modelData.kind === "pending"
                            readonly property bool running: d !== null && d.state === WebEngineDownloadRequest.DownloadInProgress
                            readonly property bool pendingActive: pendingRow && p !== null && p.state === "downloading"
                            readonly property bool failed: d !== null && (d.state === WebEngineDownloadRequest.DownloadInterrupted
                                                                            || d.state === WebEngineDownloadRequest.DownloadCancelled)
                            readonly property bool pendingFailed: pendingRow && p !== null && p.state === "interrupted"
                            readonly property bool anyFailed: failed || pendingFailed
                            readonly property bool finished: modelData.kind !== "active" && !pendingRow
                            readonly property bool missing: r !== null && !r.exists
                            width: dlRow.width
                            // Clique: abre o arquivo baixado (programas só pela pasta)
                            onClicked: if (r && r.exists) side.store.openDownloadedFile(r.path)
                                       else if (modelData.kind === "private") side.store.openFolder(d.downloadDirectory)
                                       else if (pendingRow && p) side.store.openFolder(p.dir)
                            QQC2.ToolTip.visible: hovered && (r ? r.url !== "" : p ? p.url !== "" : false)
                            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                            QQC2.ToolTip.text: r ? r.url : p ? p.url : ""
                            contentItem: RowLayout {
                                spacing: Kirigami.Units.largeSpacing
                                Kirigami.Icon {
                                    source: dl.r ? (dl.r.icon || "text-x-generic") : dl.anyFailed ? "dialog-error" : dl.finished ? "document-save" : "download"
                                    opacity: dl.missing ? 0.4 : 1
                                    implicitWidth: Kirigami.Units.iconSizes.medium
                                    implicitHeight: implicitWidth
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    QQC2.Label {
                                        textFormat: Text.PlainText
                                        Layout.fillWidth: true
                                        text: dl.r ? dl.r.name : dl.p ? dl.p.name : dl.d.downloadFileName
                                        elide: Text.ElideMiddle
                                        font.strikeout: dl.missing
                                        opacity: dl.missing ? 0.6 : 1
                                    }
                                    QQC2.ProgressBar {
                                        Layout.fillWidth: true
                                        visible: dl.running || (dl.pendingRow && dl.p !== null)
                                        from: 0
                                        to: dl.d ? (dl.d.totalBytes > 0 ? dl.d.totalBytes : 1)
                                                 : (dl.p && dl.p.total > 0 ? dl.p.total : 1)
                                        value: dl.d ? dl.d.receivedBytes : (dl.p ? dl.p.received : 0)
                                        indeterminate: dl.d !== null ? dl.d.totalBytes <= 0
                                                       : (dl.p !== null && dl.p.total <= 0 && dl.p.state === "downloading")
                                    }
                                    QQC2.Label {
                                        Layout.fillWidth: true
                                        opacity: 0.7
                                        font: Kirigami.Theme.smallFont
                                        textFormat: Text.PlainText
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                        // repinta a cada segundo com a taxa nova
                                        property int tick: side.profiles ? Math.round(side.profiles.totalSpeed) + side.profiles.activeReceived + (side.profiles.downloadResume ? Math.round(side.profiles.downloadResume.totalSpeed) : 0) : 0
                                        text: {
                                            tick
                                            if (dl.r) {
                                                const when = new Date(dl.r.time * 1000).toLocaleTimeString(Qt.locale(), "HH:mm")
                                                const host = side.hostOf(dl.r.url)
                                                return dl.missing ? "Arquivo apagado ou movido · " + when
                                                     : side.formatBytes(dl.r.size) + " · " + when + (host ? " · " + host : "")
                                            }
                                            if (dl.modelData.kind === "private") return side.formatBytes(dl.d.receivedBytes) + " · aba anônima"
                                            if (dl.pendingRow && dl.p) {
                                                const p = dl.p
                                                const host = side.hostOf(p.url)
                                                if (p.state === "downloading") {
                                                    let t = side.formatBytes(p.received) + (p.total > 0 ? " de " + side.formatBytes(p.total) : " (tamanho desconhecido)")
                                                    if (p.speed > 0) {
                                                        t += " · " + side.formatBytes(p.speed) + "/s"
                                                        if (p.total > 0) t += " · " + side.formatEta((p.total - p.received) / p.speed).trim() + " restantes"
                                                    }
                                                    return host ? t + " · " + host : t
                                                }
                                                if (p.state === "paused")
                                                    return "Pausado · " + side.formatBytes(p.received) + (p.total > 0 ? " de " + side.formatBytes(p.total) : "") + (host ? " · " + host : "")
                                                return "Interrompido: " + (p.error || "erro de rede") + (host ? " · " + host : "")
                                            }
                                            if (dl.failed) return dl.d.state === WebEngineDownloadRequest.DownloadCancelled ? "Cancelado"
                                                                  : "Interrompido: " + (dl.d.interruptReasonString || "erro de rede")
                                            return side.progressText(dl.d)
                                        }
                                    }
                                }
                                QQC2.ToolButton {
                                    visible: dl.running || (dl.pendingRow && dl.p !== null)
                                    icon.name: dl.pendingRow ? (dl.p.state === "downloading" ? "media-playback-pause" : "media-playback-start")
                                                             : (dl.d && dl.d.isPaused ? "media-playback-start" : "media-playback-pause")
                                    onClicked: {
                                        if (dl.pendingRow) {
                                            if (dl.p.state === "downloading") side.profiles.downloadResume.pause(dl.p.id)
                                            else side.profiles.downloadResume.start(dl.p.id)
                                        } else if (dl.d.isPaused) {
                                            dl.d.resume()
                                        } else {
                                            dl.d.pause()
                                        }
                                    }
                                    QQC2.ToolTip.text: dl.pendingRow ? (dl.p.state === "downloading" ? "Pausar" : "Continuar")
                                                                     : (dl.d && dl.d.isPaused ? "Continuar" : "Pausar")
                                    QQC2.ToolTip.visible: hovered
                                    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                                }
                                QQC2.ToolButton {
                                    visible: dl.running || (dl.pendingRow && dl.p !== null)
                                    icon.name: "dialog-cancel"
                                    onClicked: {
                                        if (dl.pendingRow) side.profiles.downloadResume.cancel(dl.p.id)
                                        else dl.d.cancel()
                                    }
                                    QQC2.ToolTip.text: dl.pendingRow ? "Cancelar download (apaga o parcial)" : "Cancelar download"
                                    QQC2.ToolTip.visible: hovered
                                    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                                }
                                QQC2.ToolButton {
                                    visible: dl.r !== null && dl.r.exists
                                    icon.name: "folder-open"
                                    onClicked: side.store.openFolder(dl.r.path.substring(0, dl.r.path.lastIndexOf("/")))
                                    QQC2.ToolTip.text: "Mostrar na pasta"
                                    QQC2.ToolTip.visible: hovered
                                    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                                }
                                QQC2.ToolButton {
                                    visible: dl.r !== null || (dl.d !== null && dl.failed)
                                    icon.name: "edit-delete-remove"
                                    onClicked: dl.r ? side.store.removeDownloadRecord(dl.r.id)
                                                    : side.profiles.downloads = side.profiles.downloads.filter(x => x !== dl.d)
                                    QQC2.ToolTip.text: "Tirar da lista (o arquivo fica)"
                                    QQC2.ToolTip.visible: hovered
                                    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                                }
                            }
                        }
                        }
                        Kirigami.PlaceholderMessage {
                            anchors.centerIn: parent
                            width: parent.width - Kirigami.Units.gridUnit * 2
                            visible: downloadList.count === 0
                            icon.name: "download"
                            text: "Nenhum download"
                            explanation: "Os arquivos baixados aparecem aqui, com a data."
                        }
                    }
                }
                RowLayout {
                    Layout.margins: Kirigami.Units.largeSpacing
                    Layout.fillWidth: true
                    QQC2.Button {
                        text: "Limpar lista"
                        icon.name: "edit-clear-history"
                        enabled: side.store && side.store.downloadHistoryCount > 0
                        onClicked: side.confirm("Limpar a lista de downloads?",
                                                "Os arquivos continuam na pasta; só a lista é apagada.",
                                                () => { side.store.clearDownloadHistory(0); if (side.profiles) side.profiles.clearDownloads() })
                    }
                    Item { Layout.fillWidth: true }
                    QQC2.Button {
                        text: "Abrir pasta"
                        icon.name: "folder-download"
                        onClicked: side.store.openFolder(side.store.downloadDir())
                    }
                }
            }

            // ------------------------------------------------ senhas
            ColumnLayout {
                id: passwordsPage
                spacing: Kirigami.Units.smallSpacing
                property var revealedMap: ({})
                readonly property string revealToken: Math.random().toString(36).slice(2) + Date.now()
                // Token para copiar a senha sem mostrá-la na tela
                readonly property string copyToken: "copy:" + Math.random().toString(36).slice(2) + Date.now()
                // Token para trazer a senha atual ao diálogo de edição (preenche o campo, não a tela)
                readonly property string editToken: "edit:" + Math.random().toString(36).slice(2) + Date.now()
                // Senha revelada some sozinha depois de 30 s
                Timer { id: hideRevealed; interval: 30000; onTriggered: passwordsPage.revealedMap = ({}) }

                Connections {
                    target: side.passwords
                    function onRevealed(host, user, password, requester) {
                        // Pedido de cópia: copia a senha sem exibi-la na tela
                        if (requester === passwordsPage.copyToken) { side.store.copySecret(password); return }
                        // Edição: traz a senha atual para o campo do diálogo (sem sobrescrever o que já foi digitado)
                        if (requester === passwordsPage.editToken) {
                            if (passwordDialog.visible && passwordDialog.origHost === host
                                && passwordDialog.origUser === user && dlgPass.text.length === 0)
                                dlgPass.text = password
                            return
                        }
                        if (requester !== passwordsPage.revealToken) return
                        hideRevealed.restart()
                        const m = Object.assign({}, passwordsPage.revealedMap)
                        m[host + "\t" + user] = password
                        passwordsPage.revealedMap = m
                    }
                    function onFailed(message) { passwordError.text = message; passwordError.visible = true }
                    function onStateChanged() { if (!side.passwords.unlocked) passwordsPage.revealedMap = ({}) }
                }
                // Senhas reveladas somem ao sair da seção
                Connections {
                    target: side
                    function onSectionChanged() { passwordsPage.revealedMap = ({}) }
                }
                onVisibleChanged: {
                    if (!visible) { passwordsPage.revealedMap = ({}); passwordDialog.close() }
                    else if (side.passwords.unlocked && !side.passwords.loaded) side.passwords.refresh()
                }

                // Abre o diálogo para adicionar (editing=false) ou editar (editing=true) uma credencial.
                function openEditor(editing, host, user) {
                    passwordDialog.editing = editing
                    passwordDialog.origHost = editing ? host : ""
                    passwordDialog.origUser = editing ? user : ""
                    dlgHost.text = editing ? host : ""
                    dlgUser.text = editing ? user : ""
                    dlgPass.text = ""
                    showPass.checked = false
                    passwordDialog.open()
                    // Traz a senha atual para o campo (via editToken); a tela não mostra nada até Mostrar
                    if (editing) side.passwords.reveal(host, user, passwordsPage.editToken)
                    dlgHost.forceActiveFocus()
                }

                Kirigami.Dialog {
                    id: passwordDialog
                    parent: QQC2.Overlay.overlay
                    property bool editing: false
                    property string origHost: ""
                    property string origUser: ""
                    title: editing ? "Editar senha" : "Adicionar senha"
                    padding: Kirigami.Units.largeSpacing
                    standardButtons: Kirigami.Dialog.NoButton
                    readonly property bool valid: dlgHost.text.trim().length > 0 && dlgPass.text.length > 0

                    customFooterActions: [
                        Kirigami.Action {
                            text: "Salvar"
                            icon.name: "document-save"
                            enabled: passwordDialog.valid
                            onTriggered: {
                                side.passwords.update(passwordDialog.origHost, passwordDialog.origUser,
                                                      dlgHost.text.trim(), dlgUser.text.trim(), dlgPass.text)
                                passwordDialog.close()
                            }
                        },
                        Kirigami.Action {
                            text: "Cancelar"
                            icon.name: "dialog-cancel"
                            onTriggered: passwordDialog.close()
                        }
                    ]
                    // Nada da senha fica para trás ao fechar
                    onClosed: { dlgHost.text = ""; dlgUser.text = ""; dlgPass.text = ""; showPass.checked = false }

                    ColumnLayout {
                        spacing: Kirigami.Units.smallSpacing
                        implicitWidth: Kirigami.Units.gridUnit * 22

                        QQC2.Label { text: "Site"; font: Kirigami.Theme.smallFont; opacity: 0.7 }
                        QQC2.TextField {
                            id: dlgHost
                            Layout.fillWidth: true
                            placeholderText: "exemplo.com"
                            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhUrlCharactersOnly
                        }
                        QQC2.Label {
                            Layout.topMargin: Kirigami.Units.smallSpacing
                            text: "Usuário"; font: Kirigami.Theme.smallFont; opacity: 0.7
                        }
                        QQC2.TextField {
                            id: dlgUser
                            Layout.fillWidth: true
                            placeholderText: "e-mail ou nome de usuário"
                            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                        }
                        QQC2.Label {
                            Layout.topMargin: Kirigami.Units.smallSpacing
                            text: "Senha"; font: Kirigami.Theme.smallFont; opacity: 0.7
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Kirigami.Units.smallSpacing
                            QQC2.TextField {
                                id: dlgPass
                                Layout.fillWidth: true
                                echoMode: showPass.checked ? TextInput.Normal : TextInput.Password
                                placeholderText: "senha"
                                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText | Qt.ImhSensitiveData
                            }
                            QQC2.ToolButton {
                                id: showPass
                                checkable: true
                                flat: true
                                icon.name: checked ? "password-show-off" : "password-show-on"
                                QQC2.ToolTip.text: checked ? "Ocultar senha" : "Mostrar senha"
                                QQC2.ToolTip.visible: hovered
                            }
                        }
                    }
                }

                Kirigami.InlineMessage {
                    id: passwordError
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    type: Kirigami.MessageType.Error
                    showCloseButton: true
                }
                QQC2.Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    wrapMode: Text.WordWrap
                    opacity: 0.7
                    font: Kirigami.Theme.smallFont
                    text: "Cifradas com a sua senha mestra (AES-256) e guardadas no KWallet. Copiar uma senha não a deixa no histórico do Klipper, e a área de transferência é limpa em 30 segundos."
                }
                // Estado da senha mestra
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    Kirigami.Icon {
                        source: side.passwords.unlocked ? "unlock" : "lock"
                        implicitWidth: Kirigami.Units.iconSizes.small
                        implicitHeight: implicitWidth
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        text: side.passwords.unlocked ? "Desbloqueadas" : side.passwords.state === "setup" ? "Sem senha mestra" : "Bloqueadas"
                    }
                    QQC2.ToolButton {
                        visible: side.passwords.unlocked
                        icon.name: "configure"
                        onClicked: side.masterPasswordRequested("change")
                        QQC2.ToolTip.text: "Trocar senha mestra"
                        QQC2.ToolTip.visible: hovered
                    }
                    QQC2.Button {
                        visible: side.passwords.state !== "checking"
                        text: side.passwords.unlocked ? "Bloquear" : side.passwords.state === "setup" ? "Criar senha mestra" : "Desbloquear"
                        icon.name: side.passwords.unlocked ? "lock" : "unlock"
                        onClicked: side.passwords.unlocked ? side.passwords.lock() : side.masterPasswordRequested("")
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    spacing: Kirigami.Units.smallSpacing
                    Kirigami.SearchField {
                        focusSequences: []    // sem atalho próprio (evita Ctrl+F ambíguo)
                        id: passwordSearch
                        Layout.fillWidth: true
                        placeholderText: "Filtrar por site ou usuário"
                    }
                    QQC2.Button {
                        visible: side.passwords.unlocked
                        text: "Adicionar"
                        icon.name: "list-add"
                        onClicked: passwordsPage.openEditor(false, "", "")
                        QQC2.ToolTip.text: "Adicionar uma senha manualmente"
                        QQC2.ToolTip.visible: hovered
                    }
                }
                QQC2.ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ListView {
                        id: passwordList
                        clip: true
                        model: {
                            const q = passwordSearch.text.toLowerCase()
                            return side.passwords.entries.filter(e => !q || e.host.includes(q) || e.user.toLowerCase().includes(q))
                        }
                        delegate: QQC2.ItemDelegate {
                            id: pwRow
                            required property var modelData
                            readonly property string key: modelData.host + "\t" + modelData.user
                            readonly property string secret: passwordsPage.revealedMap[key] || ""
                            width: ListView.view.width
                            // Clicar no card (fora dos botões) abre o site numa nova aba
                            onClicked: side.openUrl(modelData.host.includes("://") ? modelData.host : "https://" + modelData.host, true, false)
                            contentItem: RowLayout {
                                spacing: Kirigami.Units.smallSpacing
                                Kirigami.Icon {
                                    source: "dialog-password"
                                    implicitWidth: Kirigami.Units.iconSizes.medium
                                    implicitHeight: implicitWidth
                                    Layout.alignment: Qt.AlignTop
                                    Layout.topMargin: Kirigami.Units.smallSpacing
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    // ---- site + apagar
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Kirigami.Units.smallSpacing
                                        QQC2.Label {
                                            Layout.fillWidth: true
                                            text: pwRow.modelData.host
                                            elide: Text.ElideRight
                                            font.weight: Font.DemiBold
                                        }
                                        QQC2.ToolButton {
                                            flat: true
                                            icon.name: "document-edit"
                                            implicitWidth: Kirigami.Units.iconSizes.medium + Kirigami.Units.smallSpacing
                                            implicitHeight: implicitWidth
                                            onClicked: passwordsPage.openEditor(true, pwRow.modelData.host, pwRow.modelData.user)
                                            QQC2.ToolTip.text: "Editar"
                                            QQC2.ToolTip.visible: hovered
                                        }
                                        QQC2.ToolButton {
                                            flat: true
                                            icon.name: "edit-delete"
                                            implicitWidth: Kirigami.Units.iconSizes.medium + Kirigami.Units.smallSpacing
                                            implicitHeight: implicitWidth
                                            onClicked: side.confirm("Apagar senha?",
                                                                    "O login de " + T.plain(pwRow.modelData.user || "(sem usuário)") + " em " + pwRow.modelData.host + " será apagado do KWallet.",
                                                                    () => side.passwords.remove(pwRow.modelData.host, pwRow.modelData.user))
                                            QQC2.ToolTip.text: "Apagar"
                                            QQC2.ToolTip.visible: hovered
                                        }
                                    }

                                    // ---- usuário
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Kirigami.Units.smallSpacing
                                        QQC2.Label { text: "Usuário"; font: Kirigami.Theme.smallFont; opacity: 0.6 }
                                        QQC2.Label {
                                            Layout.fillWidth: true
                                            text: pwRow.modelData.user || "(sem usuário)"
                                            textFormat: Text.PlainText
                                            elide: Text.ElideRight
                                            opacity: pwRow.modelData.user ? 1 : 0.5
                                        }
                                        QQC2.ToolButton {
                                            id: copyUserBtn
                                            property bool done: false
                                            flat: true
                                            enabled: !!pwRow.modelData.user
                                            icon.name: done ? "checkmark" : "edit-copy"
                                            implicitWidth: Kirigami.Units.iconSizes.medium + Kirigami.Units.smallSpacing
                                            implicitHeight: implicitWidth
                                            onClicked: { side.store.copyText(pwRow.modelData.user); done = true; copyUserTimer.restart() }
                                            Timer { id: copyUserTimer; interval: 1200; onTriggered: copyUserBtn.done = false }
                                            QQC2.ToolTip.text: "Copiar usuário"
                                            QQC2.ToolTip.visible: hovered
                                        }
                                    }

                                    // ---- senha
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Kirigami.Units.smallSpacing
                                        QQC2.Label { text: "Senha"; font: Kirigami.Theme.smallFont; opacity: 0.6 }
                                        QQC2.Label {
                                            Layout.fillWidth: true
                                            text: pwRow.secret || "••••••••"
                                            textFormat: Text.PlainText
                                            elide: Text.ElideRight
                                            font.family: pwRow.secret ? "monospace" : Kirigami.Theme.defaultFont.family
                                        }
                                        QQC2.ToolButton {
                                            flat: true
                                            icon.name: pwRow.secret ? "password-show-off" : "password-show-on"
                                            implicitWidth: Kirigami.Units.iconSizes.medium + Kirigami.Units.smallSpacing
                                            implicitHeight: implicitWidth
                                            onClicked: {
                                                if (pwRow.secret) {
                                                    const m = Object.assign({}, passwordsPage.revealedMap)
                                                    delete m[pwRow.key]
                                                    passwordsPage.revealedMap = m
                                                } else {
                                                    const host = pwRow.modelData.host, user = pwRow.modelData.user
                                                    side.confirm("Mostrar senha na tela?",
                                                        "A senha vai aparecer em texto claro por 30 segundos. Se você estiver com a tela compartilhada, "
                                                        + "gravando ou com alguém por perto, ela ficará visível para quem estiver vendo. "
                                                        + "Para apenas usá-la em outro lugar, prefira o botão Copiar — ele não mostra a senha.",
                                                        () => side.passwords.reveal(host, user, passwordsPage.revealToken),
                                                        "Mostrar", "password-show-on")
                                                }
                                            }
                                            QQC2.ToolTip.text: pwRow.secret ? "Ocultar senha" : "Mostrar senha"
                                            QQC2.ToolTip.visible: hovered
                                        }
                                        QQC2.ToolButton {
                                            id: copyPassBtn
                                            property bool done: false
                                            flat: true
                                            icon.name: done ? "checkmark" : "edit-copy"
                                            implicitWidth: Kirigami.Units.iconSizes.medium + Kirigami.Units.smallSpacing
                                            implicitHeight: implicitWidth
                                            // Copia a senha mesmo sem revelá-la (token de cópia)
                                            onClicked: {
                                                if (pwRow.secret) side.store.copySecret(pwRow.secret)
                                                else side.passwords.reveal(pwRow.modelData.host, pwRow.modelData.user, passwordsPage.copyToken)
                                                done = true; copyPassTimer.restart()
                                            }
                                            Timer { id: copyPassTimer; interval: 1200; onTriggered: copyPassBtn.done = false }
                                            QQC2.ToolTip.text: "Copiar senha"
                                            QQC2.ToolTip.visible: hovered
                                        }
                                    }
                                }
                            }
                        }
                        QQC2.BusyIndicator {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: pwPlaceholder.top
                            visible: side.passwords.unlocked && !side.passwords.loaded && passwordList.count === 0
                            running: visible
                        }
                        Kirigami.PlaceholderMessage {
                            id: pwPlaceholder
                            anchors.centerIn: parent
                            width: parent.width - Kirigami.Units.gridUnit * 2
                            visible: passwordList.count === 0
                            icon.name: !side.passwords.unlocked ? "lock" : side.passwords.loaded ? "dialog-password" : ""
                            text: side.passwords.state === "setup" ? "Crie uma senha mestra"
                                : !side.passwords.unlocked ? "Senhas bloqueadas"
                                : side.passwords.loaded ? "Nenhuma senha salva" : "Abrindo o KWallet…"
                            explanation: side.passwords.state === "setup"
                                ? (side.passwords.legacyCount > 0 ? side.passwords.legacyCount + " senha(s) antigas estão sem criptografia. " : "")
                                  + "A senha mestra cifra as senhas antes de guardar no KWallet."
                                : !side.passwords.unlocked ? "Desbloqueie com a senha mestra para ver e usar as senhas."
                                : side.passwords.loaded ? "Ao entrar num site, o Konstela pergunta se quer salvar. Você também pode usar Adicionar para incluir uma manualmente." : ""
                        }
                    }
                }
            }

            // ------------------------------------------------ permissões
            ColumnLayout {
                id: permissionsPage
                spacing: Kirigami.Units.smallSpacing
                onVisibleChanged: if (visible && side.permissions) side.permissions.refresh()

                readonly property var filtered: {
                    if (!side.permissions) return []
                    const q = permissionSearch.text.toLowerCase()
                    const items = side.permissions.items.filter(p => !q || p.origin.toLowerCase().includes(q) || p.label.toLowerCase().includes(q))
                    const out = []
                    let last = ""
                    for (const p of items) {
                        if (p.origin !== last) { out.push({ header: p.origin }); last = p.origin }
                        out.push(p)
                    }
                    return out
                }
                readonly property bool anyMedia: side.permissions !== null && side.permissions.items.some(p => p.media)

                QQC2.Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    wrapMode: Text.WordWrap
                    opacity: 0.7
                    font: Kirigami.Theme.smallFont
                    text: "O que você mandou sempre permitir ou bloquear nos sites. “Esquecer” faz o site perguntar de novo. Câmera, microfone e tela permitidos “desta vez” não ficam aqui: acabam ao recarregar ou fechar a aba."
                }
                Kirigami.SearchField {
                    id: permissionSearch
                    focusSequences: []
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    placeholderText: "Filtrar por site"
                    text: side.permissionFilter
                    onTextChanged: side.permissionFilter = text
                }
                QQC2.ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ListView {
                        id: permissionList
                        clip: true
                        model: permissionsPage.filtered
                        delegate: Loader {
                            id: permLoader
                            required property var modelData
                            width: ListView.view.width
                            sourceComponent: modelData.header ? permHeader : permRow
                            Component {
                                id: permHeader
                                Kirigami.ListSectionHeader { text: permLoader.modelData.header.replace(/^https:\/\//, "") }
                            }
                            Component {
                                id: permRow
                                QQC2.ItemDelegate {
                                    readonly property var perm: permLoader.modelData
                                    contentItem: RowLayout {
                                        spacing: Kirigami.Units.largeSpacing
                                        Kirigami.Icon {
                                            source: perm.icon
                                            implicitWidth: Kirigami.Units.iconSizes.smallMedium
                                            implicitHeight: implicitWidth
                                        }
                                        QQC2.Label { Layout.fillWidth: true; text: perm.label + (perm.private ? " (anônima)" : ""); elide: Text.ElideRight }
                                        QQC2.Label {
                                            text: perm.granted ? "Permitido" : "Bloqueado"
                                            color: perm.granted ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.negativeTextColor
                                            font: Kirigami.Theme.smallFont
                                        }
                                        QQC2.ToolButton {
                                            icon.name: perm.granted ? "dialog-cancel" : "dialog-ok-apply"
                                            onClicked: side.permissions.set(perm.origin, perm.type, perm.granted ? "deny" : "grant")
                                            QQC2.ToolTip.text: perm.granted ? "Bloquear" : "Permitir"
                                            QQC2.ToolTip.visible: hovered
                                        }
                                        QQC2.ToolButton {
                                            icon.name: "edit-reset"
                                            onClicked: side.permissions.set(perm.origin, perm.type, "reset")
                                            QQC2.ToolTip.text: "Esquecer (o site vai perguntar de novo)"
                                            QQC2.ToolTip.visible: hovered
                                        }
                                    }
                                }
                            }
                        }
                        Kirigami.PlaceholderMessage {
                            anchors.centerIn: parent
                            width: parent.width - Kirigami.Units.gridUnit * 2
                            visible: permissionList.count === 0
                            icon.name: "security-medium"
                            text: permissionSearch.text ? "Nenhuma permissão para “" + permissionSearch.text + "”" : "Nenhuma permissão salva"
                            explanation: permissionSearch.text ? "" : "Quando um site pedir câmera, microfone ou notificações, sua resposta aparece aqui."
                        }
                    }
                }
                QQC2.Button {
                    Layout.alignment: Qt.AlignRight
                    Layout.margins: Kirigami.Units.largeSpacing
                    text: "Revogar câmera e microfone de todos"
                    icon.name: "camera-web"
                    enabled: permissionsPage.anyMedia
                    onClicked: side.confirm("Revogar câmera e microfone?",
                                            "Todos os sites terão que pedir de novo para usar câmera, microfone ou compartilhar a tela.",
                                            () => side.permissions.revokeAllMedia(), "Revogar")
                }
            }

            // ------------------------------------------------ buscadores
            ColumnLayout {
                id: enginesPage
                spacing: Kirigami.Units.smallSpacing
                property string editingId: ""

                function edit(e) {
                    editingId = e ? e.id : ""
                    nameField.text = e ? e.name : ""
                    keywordField.text = e ? e.keyword : ""
                    urlField.text = e ? e.url : ""
                    engineError.visible = false
                    nameField.forceActiveFocus()
                }

                QQC2.Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    wrapMode: Text.WordWrap
                    opacity: 0.7
                    font: Kirigami.Theme.smallFont
                    text: "Marque o buscador padrão. Na barra de endereço, digite a palavra-chave e um espaço (ex.: “yt gatos”) para usar outro. Ctrl+K abre a busca."
                }

                QQC2.ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ListView {
                        clip: true
                        model: side.store.engines
                        QQC2.ButtonGroup { id: defaultGroup }
                        delegate: QQC2.ItemDelegate {
                            id: engineRow
                            required property var modelData
                            width: ListView.view.width
                            highlighted: enginesPage.editingId === modelData.id
                            onClicked: enginesPage.edit(modelData)
                            contentItem: RowLayout {
                                QQC2.RadioButton {
                                    QQC2.ButtonGroup.group: defaultGroup
                                    checked: side.store.defaultEngine === engineRow.modelData.id
                                    onToggled: if (checked) side.store.setDefaultEngine(engineRow.modelData.id)
                                    QQC2.ToolTip.text: "Usar como padrão"
                                    QQC2.ToolTip.visible: hovered
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    QQC2.Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: engineRow.modelData.name; elide: Text.ElideRight }
                                    QQC2.Label {
                                        textFormat: Text.PlainText
                                        Layout.fillWidth: true
                                        text: engineRow.modelData.url
                                        elide: Text.ElideMiddle
                                        opacity: 0.6
                                        font: Kirigami.Theme.smallFont
                                    }
                                }
                                QQC2.Label {
                                    textFormat: Text.PlainText
                                    visible: engineRow.modelData.keyword !== ""
                                    text: engineRow.modelData.keyword
                                    font.family: "monospace"
                                    padding: Kirigami.Units.smallSpacing
                                    background: Rectangle {
                                        radius: Kirigami.Units.cornerRadius
                                        color: Qt.alpha(Kirigami.Theme.highlightColor, 0.2)
                                    }
                                }
                                QQC2.ToolButton {
                                    icon.name: "edit-delete"
                                    enabled: side.store.engines.length > 1
                                    onClicked: {
                                        if (enginesPage.editingId === engineRow.modelData.id) enginesPage.edit(null)
                                        side.store.removeEngine(engineRow.modelData.id)
                                    }
                                    QQC2.ToolTip.text: "Remover"
                                    QQC2.ToolTip.visible: hovered
                                }
                            }
                        }
                    }
                }

                Kirigami.Separator { Layout.fillWidth: true }

                Kirigami.Heading {
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    level: 4
                    text: enginesPage.editingId ? "Editar buscador" : "Adicionar buscador"
                }
                Kirigami.InlineMessage {
                    id: engineError
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    type: Kirigami.MessageType.Error
                }
                GridLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    columns: 2
                    QQC2.TextField { id: nameField; Layout.fillWidth: true; placeholderText: "Nome" }
                    QQC2.TextField { id: keywordField; Layout.preferredWidth: Kirigami.Units.gridUnit * 5; placeholderText: "Atalho" }
                    QQC2.TextField {
                        id: urlField
                        Layout.columnSpan: 2
                        Layout.fillWidth: true
                        placeholderText: "https://exemplo.com/busca?q=%s"
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.margins: Kirigami.Units.largeSpacing
                    Layout.topMargin: 0
                    QQC2.Button {
                        text: "Restaurar padrões"
                        flat: true
                        onClicked: { side.store.resetEngines(); enginesPage.edit(null) }
                    }
                    Item { Layout.fillWidth: true }
                    QQC2.Button {
                        visible: enginesPage.editingId !== ""
                        text: "Cancelar"
                        onClicked: enginesPage.edit(null)
                    }
                    QQC2.Button {
                        text: enginesPage.editingId ? "Salvar" : "Adicionar"
                        icon.name: enginesPage.editingId ? "document-save" : "list-add"
                        onClicked: {
                            const err = enginesPage.editingId
                                ? side.store.updateEngine(enginesPage.editingId, nameField.text, keywordField.text, urlField.text)
                                : side.store.addEngine(nameField.text, keywordField.text, urlField.text)
                            if (err) { engineError.text = err; engineError.visible = true }
                            else enginesPage.edit(null)
                        }
                    }
                }
            }

            // ------------------------------------------------ extensões
            ColumnLayout {
                spacing: Kirigami.Units.smallSpacing
                readonly property bool available: side.extensions !== null && side.extensions.available

                Kirigami.InlineMessage {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    visible: true
                    type: Kirigami.MessageType.Warning
                    text: "Recurso experimental do QtWebEngine: só extensões Manifest V3, e muitas APIs do Chrome ainda não existem. "
                        + "Instale a partir de uma pasta descompactada ou de um arquivo .zip/.crx."
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    enabled: parent.available
                    QQC2.Button {
                        Layout.fillWidth: true
                        text: "Instalar de pasta…"
                        icon.name: "folder-open"
                        onClicked: folderDialog.open()
                    }
                    QQC2.Button {
                        Layout.fillWidth: true
                        text: "De arquivo…"
                        icon.name: "document-open"
                        onClicked: fileDialog.open()
                    }
                }
                FolderDialog {
                    id: folderDialog
                    title: "Pasta da extensão (com manifest.json)"
                    onAccepted: side.extensions.install(selectedFolder.toString())
                }
                FileDialog {
                    id: fileDialog
                    title: "Arquivo da extensão"
                    nameFilters: ["Extensões (*.zip *.crx)"]
                    onAccepted: side.extensions.install(selectedFile.toString())
                }

                QQC2.ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ListView {
                        id: extList
                        clip: true
                        model: side.extensions ? side.extensions.items : []
                        delegate: QQC2.ItemDelegate {
                            id: extRow
                            required property var modelData
                            width: ListView.view.width
                            contentItem: RowLayout {
                                spacing: Kirigami.Units.largeSpacing
                                Kirigami.Icon {
                                    source: "plugins"
                                    implicitWidth: Kirigami.Units.iconSizes.medium
                                    implicitHeight: implicitWidth
                                    opacity: extRow.modelData.enabled ? 1 : 0.4
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    QQC2.Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: extRow.modelData.name || extRow.modelData.id; elide: Text.ElideRight }
                                    QQC2.Label {
                                        textFormat: Text.PlainText
                                        Layout.fillWidth: true
                                        text: extRow.modelData.error ? "Erro: " + extRow.modelData.error : extRow.modelData.description
                                        color: extRow.modelData.error ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
                                        wrapMode: Text.WordWrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                        opacity: 0.7
                                        font: Kirigami.Theme.smallFont
                                    }
                                }
                                QQC2.Switch {
                                    checked: extRow.modelData.enabled
                                    onToggled: side.extensions.setEnabled(extRow.modelData.id, checked)
                                    QQC2.ToolTip.text: checked ? "Desativar" : "Ativar"
                                    QQC2.ToolTip.visible: hovered
                                }
                                QQC2.ToolButton {
                                    icon.name: "edit-delete"
                                    onClicked: side.extensions.remove(extRow.modelData.id)
                                    QQC2.ToolTip.text: "Remover"
                                    QQC2.ToolTip.visible: hovered
                                }
                            }
                        }
                        Kirigami.PlaceholderMessage {
                            anchors.centerIn: parent
                            width: parent.width - Kirigami.Units.gridUnit * 2
                            visible: extList.count === 0
                            icon.name: "plugins"
                            text: parent.parent.parent.available ? "Nenhuma extensão" : "Extensões indisponíveis nesta versão do Qt"
                        }
                    }
                }
            }

            // ------------------------------------------------ segurança
            ColumnLayout {
                id: securityPage
                spacing: Kirigami.Units.smallSpacing
                readonly property var events: side.securityLog ? side.securityLog.events : []

                QQC2.Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    wrapMode: Text.WordWrap
                    opacity: 0.7
                    font: Kirigami.Theme.smallFont
                    text: "Comportamentos suspeitos que o Konstela detectou e bloqueou. Os da sessão anônima ficam só na memória e somem quando ela termina."
                }
                QQC2.ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ListView {
                        id: securityList
                        clip: true
                        model: securityPage.events
                        delegate: QQC2.ItemDelegate {
                            id: evRow
                            required property var modelData
                            width: ListView.view.width
                            contentItem: RowLayout {
                                spacing: Kirigami.Units.largeSpacing
                                Kirigami.Icon {
                                    Layout.alignment: Qt.AlignTop
                                    source: evRow.modelData.severity === "alta" ? "security-low" : "security-medium"
                                    implicitWidth: Kirigami.Units.iconSizes.smallMedium
                                    implicitHeight: implicitWidth
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    QQC2.Label {
                                        Layout.fillWidth: true
                                        textFormat: Text.PlainText
                                        text: evRow.modelData.title
                                        font.weight: Font.DemiBold
                                        wrapMode: Text.WordWrap
                                    }
                                    QQC2.Label {
                                        Layout.fillWidth: true
                                        textFormat: Text.PlainText
                                        text: (evRow.modelData.host || "—") + " · " + evRow.modelData.time
                                              + (evRow.modelData.private ? " · anônima" : "")
                                        elide: Text.ElideMiddle
                                        opacity: 0.7
                                        font: Kirigami.Theme.smallFont
                                    }
                                    QQC2.Label {
                                        Layout.fillWidth: true
                                        visible: text !== ""
                                        textFormat: Text.PlainText
                                        text: evRow.modelData.details || ""
                                        wrapMode: Text.WrapAnywhere
                                        maximumLineCount: 3
                                        elide: Text.ElideRight
                                        opacity: 0.6
                                        font.family: "monospace"
                                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    }
                                }
                            }
                        }
                        Kirigami.PlaceholderMessage {
                            anchors.centerIn: parent
                            width: parent.width - Kirigami.Units.gridUnit * 2
                            visible: securityList.count === 0
                            icon.name: "security-high"
                            text: "Nada suspeito por aqui"
                            explanation: "Quando um site tentar algo perigoso (roubar senha, gravar fora de Downloads, se disfarçar de outro site), o evento aparece aqui."
                        }
                    }
                }
                QQC2.Button {
                    Layout.alignment: Qt.AlignRight
                    Layout.margins: Kirigami.Units.largeSpacing
                    text: "Limpar registro"
                    icon.name: "edit-clear-history"
                    enabled: securityPage.events.length > 0
                    onClicked: side.confirm("Limpar o registro de segurança?", "Os eventos registrados serão apagados.",
                                            () => side.securityLog.clear(), "Limpar")
                }
            }
        }
    }

    // Linha de site (favoritos/histórico): clique abre na aba atual, botão do meio ou Ctrl+clique em nova aba em segundo plano.
    component SiteRow: QQC2.ItemDelegate {
        id: row
        property var site: ({})
        property string subtitle
        property alias trailing: trailingSlot.data
        property bool _openedInNewTab: false
        width: ListView.view ? ListView.view.width : (parent ? parent.width : 0)
        text: site.title || ""

        Timer {
            id: suppressClickTimer
            interval: 150
            onTriggered: row._openedInNewTab = false
        }

        TapHandler {
            acceptedButtons: Qt.MiddleButton
            onTapped: side.openUrl(row.site.url, true, true)
        }
        TapHandler {
            acceptedButtons: Qt.LeftButton
            acceptedModifiers: Qt.ControlModifier
            grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.ApprovesTakeOverByAnything
            onTapped: {
                row._openedInNewTab = true
                suppressClickTimer.restart()
                side.openUrl(row.site.url, true, true)
            }
        }
        onClicked: {
            if (row._openedInNewTab) {
                row._openedInNewTab = false
                return
            }
            side.openUrl(site.url, false, false)
        }
        Keys.onReturnPressed: side.openUrl(site.url, false, false)
        QQC2.ToolTip.text: (row.site.title ? row.site.title + "\n" : "") + "Clique: abrir · Ctrl+clique / botão do meio: nova aba"
        QQC2.ToolTip.visible: hovered
        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay

        contentItem: RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Item {
                implicitWidth: Kirigami.Units.iconSizes.small
                implicitHeight: implicitWidth
                Image {
                    id: fav
                    anchors.fill: parent
                    asynchronous: true
                    cache: true
                    source: row.site.icon || ""
                    sourceSize: Qt.size(width, height)
                    visible: status === Image.Ready
                }
                Kirigami.Icon { anchors.fill: parent; visible: !fav.visible; source: "globe" }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                QQC2.Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: row.site.title || ""; elide: Text.ElideRight }
                QQC2.Label {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    text: row.subtitle
                    elide: Text.ElideMiddle
                    opacity: 0.6
                    font: Kirigami.Theme.smallFont
                }
            }
            Item {
                id: trailingSlot
                implicitWidth: childrenRect.width
                implicitHeight: childrenRect.height
            }
        }
    }
}
