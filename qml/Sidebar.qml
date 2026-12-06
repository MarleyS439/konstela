// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import QtQuick.Layouts
import QtWebEngine
import org.kde.kirigami as Kirigami
import "Text.js" as T

// Painel lateral fixo: favoritos, histórico, downloads, senhas e buscadores.
Rectangle {
    id: side

    property var store
    property var passwords
    property var downloads: []
    property var extensions: null
    property var permissions: null
    property var securityLog: null
    property string permissionFilter: ""
    property string section: "bookmarks"

    signal openUrl(string url, bool newTab)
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

    // Confirmação antes de ações que apagam dados
    function confirm(title, subtitle, action, actionText) {
        confirmDialog.actionText = actionText || "Apagar"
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
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: confirmDialog.actionText
                icon.name: "edit-delete"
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
        const units = ["B", "KB", "MB", "GB"]
        let i = 0
        while (n >= 1024 && i < units.length - 1) { n /= 1024; i++ }
        return n.toFixed(i === 0 ? 0 : 1) + " " + units[i]
    }

    function dayLabel(ts) {
        const d = new Date(ts * 1000)
        const today = new Date(); today.setHours(0, 0, 0, 0)
        const day = new Date(d); day.setHours(0, 0, 0, 0)
        const diff = Math.round((today - day) / 86400000)
        if (diff === 0) return "Hoje"
        if (diff === 1) return "Ontem"
        if (diff < 7) return d.toLocaleDateString(Qt.locale(), "dddd")
        return d.toLocaleDateString(Qt.locale(), "d 'de' MMMM 'de' yyyy")
    }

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
            ColumnLayout {
                spacing: Kirigami.Units.smallSpacing
                Kirigami.SearchField {
                    focusSequences: []    // sem atalho próprio (evita Ctrl+F ambíguo)
                    id: bookmarkSearch
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    placeholderText: "Filtrar favoritos"
                }
                QQC2.ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ListView {
                        id: bookmarkList
                        clip: true
                        model: {
                            const q = bookmarkSearch.text.toLowerCase()
                            return side.store.bookmarks.filter(b => !q || b.url.toLowerCase().includes(q) || b.title.toLowerCase().includes(q))
                        }
                        delegate: SiteRow {
                            id: bookmarkRow
                            required property var modelData
                            site: modelData
                            subtitle: modelData.url
                            trailing: QQC2.ToolButton {
                                icon.name: "edit-delete"
                                onClicked: side.store.removeBookmark(bookmarkRow.site.url)
                                QQC2.ToolTip.text: "Remover favorito"
                                QQC2.ToolTip.visible: hovered
                            }
                        }
                        Kirigami.PlaceholderMessage {
                            anchors.centerIn: parent
                            width: parent.width - Kirigami.Units.gridUnit * 2
                            visible: bookmarkList.count === 0
                            icon.name: "bookmarks"
                            text: bookmarkSearch.text ? "Nada encontrado" : "Nenhum favorito"
                            explanation: bookmarkSearch.text ? "" : "Use a estrela na barra de endereço ou Ctrl+D."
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
                            const q = historySearch.text.toLowerCase()
                            const items = side.store.history.filter(h => !q || h.url.toLowerCase().includes(q) || h.title.toLowerCase().includes(q)).slice(0, 500)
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
                    enabled: side.store.history.length > 0
                    onClicked: side.confirm("Limpar todo o histórico?",
                                            "Todo o histórico de navegação será apagado. Isso não pode ser desfeito.",
                                            () => side.store.clearHistory())
                }
            }

            // ------------------------------------------------ downloads
            ColumnLayout {
                spacing: Kirigami.Units.smallSpacing
                QQC2.ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ListView {
                        id: downloadList
                        clip: true
                        model: side.downloads.slice().reverse()
                        delegate: QQC2.ItemDelegate {
                            id: dl
                            required property var modelData
                            readonly property bool done: modelData.state === WebEngineDownloadRequest.DownloadCompleted
                            readonly property bool active: modelData.state === WebEngineDownloadRequest.DownloadInProgress
                            width: ListView.view.width
                            onClicked: if (done) side.store.openFolder(modelData.downloadDirectory)
                            contentItem: RowLayout {
                                spacing: Kirigami.Units.largeSpacing
                                Kirigami.Icon {
                                    source: dl.done ? "document-save" : dl.active ? "download" : "dialog-error"
                                    implicitWidth: Kirigami.Units.iconSizes.medium
                                    implicitHeight: implicitWidth
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    QQC2.Label { textFormat: Text.PlainText; Layout.fillWidth: true; text: dl.modelData.downloadFileName; elide: Text.ElideMiddle }
                                    QQC2.ProgressBar {
                                        Layout.fillWidth: true
                                        visible: dl.active
                                        from: 0
                                        to: dl.modelData.totalBytes > 0 ? dl.modelData.totalBytes : 1
                                        value: dl.modelData.receivedBytes
                                        indeterminate: dl.modelData.totalBytes <= 0
                                    }
                                    QQC2.Label {
                                        Layout.fillWidth: true
                                        opacity: 0.6
                                        font: Kirigami.Theme.smallFont
                                        elide: Text.ElideRight
                                        text: dl.done ? side.formatBytes(dl.modelData.totalBytes) + " · clique para abrir a pasta"
                                            : dl.active ? side.formatBytes(dl.modelData.receivedBytes) + " de " + side.formatBytes(dl.modelData.totalBytes)
                                            : "Interrompido"
                                    }
                                }
                                QQC2.ToolButton {
                                    visible: dl.active
                                    icon.name: "dialog-cancel"
                                    onClicked: dl.modelData.cancel()
                                }
                            }
                        }
                        Kirigami.PlaceholderMessage {
                            anchors.centerIn: parent
                            width: parent.width - Kirigami.Units.gridUnit * 2
                            visible: downloadList.count === 0
                            icon.name: "download"
                            text: "Nenhum download nesta sessão"
                        }
                    }
                }
                QQC2.Button {
                    Layout.alignment: Qt.AlignRight
                    Layout.margins: Kirigami.Units.largeSpacing
                    text: "Abrir pasta de downloads"
                    icon.name: "folder-download"
                    onClicked: side.store.openFolder(side.store.downloadDir())
                }
            }

            // ------------------------------------------------ senhas
            ColumnLayout {
                id: passwordsPage
                spacing: Kirigami.Units.smallSpacing
                property var revealedMap: ({})
                readonly property string revealToken: Math.random().toString(36).slice(2) + Date.now()
                // Senha revelada some sozinha depois de 30 s
                Timer { id: hideRevealed; interval: 30000; onTriggered: passwordsPage.revealedMap = ({}) }

                Connections {
                    target: side.passwords
                    function onRevealed(host, user, password, requester) {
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
                    if (!visible) passwordsPage.revealedMap = ({})
                    else if (side.passwords.unlocked && !side.passwords.loaded) side.passwords.refresh()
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
                Kirigami.SearchField {
                    focusSequences: []    // sem atalho próprio (evita Ctrl+F ambíguo)
                    id: passwordSearch
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    placeholderText: "Filtrar por site ou usuário"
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
                            onClicked: side.openUrl(modelData.host.includes("://") ? modelData.host : "https://" + modelData.host, true)
                            contentItem: RowLayout {
                                Kirigami.Icon {
                                    source: "dialog-password"
                                    implicitWidth: Kirigami.Units.iconSizes.smallMedium
                                    implicitHeight: implicitWidth
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    QQC2.Label { Layout.fillWidth: true; text: pwRow.modelData.host; elide: Text.ElideRight }
                                    QQC2.Label {
                                        textFormat: Text.PlainText
                                        Layout.fillWidth: true
                                        text: (pwRow.modelData.user || "(sem usuário)") + "  ·  " + (pwRow.secret || "••••••••")
                                        elide: Text.ElideRight
                                        opacity: 0.7
                                        font.family: pwRow.secret ? "monospace" : Kirigami.Theme.defaultFont.family
                                    }
                                }
                                QQC2.ToolButton {
                                    icon.name: pwRow.secret ? "password-show-off" : "password-show-on"
                                    onClicked: {
                                        if (pwRow.secret) {
                                            const m = Object.assign({}, passwordsPage.revealedMap)
                                            delete m[pwRow.key]
                                            passwordsPage.revealedMap = m
                                        } else {
                                            side.passwords.reveal(pwRow.modelData.host, pwRow.modelData.user, passwordsPage.revealToken)
                                        }
                                    }
                                    QQC2.ToolTip.text: pwRow.secret ? "Ocultar" : "Mostrar senha"
                                    QQC2.ToolTip.visible: hovered
                                }
                                QQC2.ToolButton {
                                    icon.name: "edit-copy"
                                    enabled: pwRow.secret !== ""
                                    onClicked: side.store.copySecret(pwRow.secret)
                                    QQC2.ToolTip.text: pwRow.secret ? "Copiar senha" : "Mostre a senha para copiar"
                                    QQC2.ToolTip.visible: hovered
                                }
                                QQC2.ToolButton {
                                    icon.name: "edit-delete"
                                    onClicked: side.confirm("Apagar senha?",
                                                            "O login de " + T.plain(pwRow.modelData.user || "(sem usuário)") + " em " + pwRow.modelData.host + " será apagado do KWallet.",
                                                            () => side.passwords.remove(pwRow.modelData.host, pwRow.modelData.user))
                                    QQC2.ToolTip.text: "Apagar"
                                    QQC2.ToolTip.visible: hovered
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
                                : side.passwords.loaded ? "Ao entrar num site, o Konstela pergunta se quer salvar." : ""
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

    // Linha de site (favoritos/histórico): clique abre na aba atual, botão do meio ou Ctrl+clique em nova aba.
    component SiteRow: QQC2.ItemDelegate {
        id: row
        property var site: ({})
        property string subtitle
        property alias trailing: trailingSlot.data
        width: ListView.view ? ListView.view.width : (parent ? parent.width : 0)
        text: site.title || ""

        TapHandler {
            acceptedButtons: Qt.MiddleButton
            onTapped: side.openUrl(row.site.url, true)
        }
        onClicked: side.openUrl(site.url, false)
        Keys.onReturnPressed: side.openUrl(site.url, false)

        contentItem: RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Item {
                implicitWidth: Kirigami.Units.iconSizes.small
                implicitHeight: implicitWidth
                Image {
                    id: fav
                    anchors.fill: parent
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
