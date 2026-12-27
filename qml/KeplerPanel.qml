// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Painel lateral direito do assistente Kepler (carregado sob demanda quando ativado).
Rectangle {
    id: panel

    property var kepler: null
    property var store: null
    property var currentTab: null
    property bool shown: false
    property bool includePageContext: true
    property string hoveredPreviewUrl: ""
    property var previewCard: null

    signal openUrl(string url, bool newTab)
    signal closeRequested()
    signal requestPageContext(var callback)

    Kirigami.Theme.colorSet: Kirigami.Theme.View
    Kirigami.Theme.inherit: false
    color: Kirigami.Theme.backgroundColor

    Timer {
        id: previewDebounce
        interval: 260
        onTriggered: {
            if (panel.hoveredPreviewUrl && panel.kepler) {
                panel.kepler.requestLinkPreview(panel.hoveredPreviewUrl)
            }
        }
    }

    function requestHoverPreview(url) {
        const clean = String(url || "").trim()
        if (clean === panel.hoveredPreviewUrl) return
        panel.previewCard = null
        panel.hoveredPreviewUrl = clean
        previewDebounce.stop()
        if (clean.startsWith("http://") || clean.startsWith("https://")) {
            previewDebounce.start()
        }
    }

    Connections {
        target: panel.kepler
        function onLinkPreview(url, title, description, favicon) {
            if (url === panel.hoveredPreviewUrl) {
                panel.previewCard = { url: url, title: title, description: description, favicon: favicon }
            }
        }
        function onScrollToEnd() {
            if (msgList.followBottom) Qt.callLater(() => msgList.positionViewAtEnd())
        }
    }

    function copyToClipboard(txt) {
        if (!txt) return
        if (panel.store && panel.store.copyText) panel.store.copyText(String(txt))
    }

    function extractUrls(raw) {
        const s = String(raw || "")
        const out = []
        const seen = {}
        const re = /https?:\/\/[^\s<>"')]+/gi
        let m
        while ((m = re.exec(s)) !== null && out.length < 8) {
            const u = m[0].replace(/[.,;:!?]+$/, "")
            if (!seen[u]) { seen[u] = true; out.push(u) }
        }
        return out
    }

    function escapeHtml(s) {
        return String(s || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;")
    }

    function formatAssistantRichText(raw) {
        let txt = String(raw || "")
        const tokens = []
        // 1. Links Markdown [texto](https://...)
        txt = txt.replace(/\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/gi, function(_, label, url) {
            const idx = tokens.length
            tokens.push('<a href="' + escapeHtml(url) + '">' + escapeHtml(label) + '</a>')
            return "\x00L" + idx + "\x00"
        })
        // 2. URLs soltas
        txt = txt.replace(/https?:\/\/[^\s<>"')]+/gi, function(url) {
            const clean = url.replace(/[.,;:!?]+$/, "")
            const tail = url.slice(clean.length)
            const idx = tokens.length
            tokens.push('<a href="' + escapeHtml(clean) + '">' + escapeHtml(clean) + '</a>')
            return "\x00L" + idx + "\x00" + tail
        })
        let html = escapeHtml(txt)
        html = html.replace(/\*\*([^*\n]+)\*\*/g, "<b>$1</b>")
        html = html.replace(/`([^`\n]+)`/g, "<code>$1</code>")
        html = html.replace(/\n/g, "<br>")
        html = html.replace(/\x00L(\d+)\x00/g, function(_, i) { return tokens[Number(i)] || "" })
        return html
    }

    function openLinkContextMenu(url) {
        if (!url) return
        linkMenu.targetUrl = url
        linkMenu.popup()
    }

    QQC2.Menu {
        id: linkMenu
        property string targetUrl: ""
        QQC2.MenuItem {
            text: "Abrir em nova aba"
            icon.name: "tab-new"
            onTriggered: panel.openUrl(linkMenu.targetUrl, true)
        }
        QQC2.MenuItem {
            text: "Abrir nesta aba"
            icon.name: "globe"
            onTriggered: panel.openUrl(linkMenu.targetUrl, false)
        }
        QQC2.MenuItem {
            text: "Copiar endereço do link"
            icon.name: "edit-copy"
            onTriggered: panel.copyToClipboard(linkMenu.targetUrl)
        }
    }

    function dispatchMessage(text) {
        const clean = (text || "").trim()
        if (!clean || !panel.kepler) return
        if (panel.includePageContext && panel.currentTab && !panel.currentTab.isBlank) {
            panel.requestPageContext((ctx) => {
                panel.kepler.sendMessage(clean, ctx || ({}))
            })
        } else {
            panel.kepler.sendMessage(clean, ({}))
        }
    }

    function sendPrompt() {
        const txt = inputField.text.trim()
        if (!txt) return
        inputField.text = ""
        dispatchMessage(txt)
    }

    function summarizeCurrentPage() {
        if (!panel.kepler || !panel.currentTab || panel.currentTab.isBlank) return
        panel.requestPageContext((ctx) => {
            const payload = Object.assign({}, ctx || ({}), { attach: true })
            panel.kepler.sendMessage("Resuma esta página de forma clara e objetiva.", payload)
        })
    }

    function readCurrentScreen() {
        if (!panel.kepler || !panel.currentTab) return
        if (!panel.currentTab.isBlank) {
            panel.requestPageContext((ctx) => {
                const text = (ctx && ctx.text) ? String(ctx.text).trim() : ""
                if (text) {
                    const payload = Object.assign({}, ctx || ({}), { attach: true })
                    panel.kepler.sendMessage("Leia e interprete o que está visível na tela da aba atual agora.", payload)
                } else {
                    panel.kepler.sendMessage("Leia e interprete o que está na tela da aba atual agora.", ({}))
                }
            })
        } else {
            panel.kepler.sendMessage("Leia e interprete o que está na tela da aba atual agora.", ({}))
        }
    }

    function toggleVoice() {
        if (!panel.kepler) return
        if (panel.includePageContext && panel.currentTab && !panel.currentTab.isBlank) {
            panel.requestPageContext((ctx) => {
                panel.kepler.toggleListen(ctx || ({}))
            })
        } else {
            panel.kepler.toggleListen(({}))
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Cabeçalho compacto
        QQC2.ToolBar {
            Layout.fillWidth: true
            Kirigami.Theme.colorSet: Kirigami.Theme.Window
            Kirigami.Theme.inherit: false
            topPadding: Kirigami.Units.smallSpacing
            bottomPadding: Kirigami.Units.smallSpacing

            RowLayout {
                anchors.fill: parent
                spacing: Kirigami.Units.smallSpacing

                Kirigami.Icon {
                    source: Qt.resolvedUrl(panel.kepler && panel.kepler.busy ? "../icons/kepler-active.svg" : "../icons/kepler.svg")
                    color: panel.kepler && panel.kepler.busy ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor
                    isMask: true
                    implicitWidth: Kirigami.Units.iconSizes.smallMedium
                    implicitHeight: implicitWidth
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    QQC2.Label {
                        Layout.fillWidth: true
                        text: "Kepler"
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    QQC2.ToolButton {
                        id: modelBtn
                        Layout.fillWidth: true
                        Layout.maximumWidth: Kirigami.Units.gridUnit * 14
                        padding: 0
                        leftPadding: 0
                        rightPadding: 4
                        flat: true
                        enabled: !!(panel.kepler && panel.kepler.available && !panel.kepler.busy)
                        onClicked: {
                            if (panel.kepler && panel.kepler.models.length === 0) panel.kepler.requestDetails()
                            modelMenu.visible ? modelMenu.close() : modelMenu.open()
                        }
                        contentItem: RowLayout {
                            spacing: 4
                            QQC2.Label {
                                Layout.fillWidth: true
                                text: !panel.kepler ? ""
                                      : panel.kepler.busy ? (panel.kepler.statusLabel || "Processando…")
                                      : (panel.kepler.modelName || "Escolher modelo")
                                opacity: 0.72
                                font: Kirigami.Theme.smallFont
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                            }
                            Kirigami.Icon {
                                source: "arrow-down"
                                implicitWidth: 10
                                implicitHeight: 10
                                opacity: 0.65
                            }
                        }
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.text: "Trocar modelo de IA"

                        QQC2.Menu {
                            id: modelMenu
                            y: modelBtn.height
                            Instantiator {
                                model: panel.kepler ? panel.kepler.models : []
                                delegate: QQC2.MenuItem {
                                    required property var modelData
                                    checkable: true
                                    checked: !!(panel.kepler && panel.kepler.brain === "local" && panel.kepler.modelName === modelData.name)
                                    text: modelData.name + (modelData.size ? " (" + modelData.size + ")" : "")
                                    onTriggered: if (panel.kepler) panel.kepler.setModel(modelData.name)
                                }
                                onObjectAdded: (idx, obj) => modelMenu.insertItem(idx, obj)
                                onObjectRemoved: (idx, obj) => modelMenu.removeItem(obj)
                            }
                            QQC2.MenuSeparator { visible: !!(panel.kepler && panel.kepler.brains && panel.kepler.brains.some(b => b.configured)) }
                            Instantiator {
                                model: panel.kepler ? (panel.kepler.brains || []).filter(b => b.configured) : []
                                delegate: QQC2.Menu {
                                    id: brainSubMenu
                                    required property var modelData
                                    title: modelData.label + (modelData.paused ? " (pausado)" : (modelData.model ? " · " + modelData.model : ""))
                                    QQC2.MenuItem {
                                        visible: !!(brainSubMenu.modelData.paused)
                                        height: visible ? implicitHeight : 0
                                        enabled: false
                                        text: "Erro recente: " + (brainSubMenu.modelData.paused || "")
                                    }
                                    QQC2.MenuItem {
                                        visible: !!(brainSubMenu.modelData.models_loading)
                                        height: visible ? implicitHeight : 0
                                        enabled: false
                                        text: "Carregando modelos…"
                                    }
                                    Instantiator {
                                        model: brainSubMenu.modelData.models || []
                                        delegate: QQC2.MenuItem {
                                            required property string modelData
                                            checkable: true
                                            checked: !!(panel.kepler && panel.kepler.brain === brainSubMenu.modelData.name && panel.kepler.modelName.indexOf(modelData) === 0)
                                            text: modelData
                                            onTriggered: if (panel.kepler) panel.kepler.setBrainModel(brainSubMenu.modelData.name, modelData)
                                        }
                                        onObjectAdded: (idx, obj) => brainSubMenu.insertItem(idx, obj)
                                        onObjectRemoved: (idx, obj) => brainSubMenu.removeItem(obj)
                                    }
                                    QQC2.MenuItem {
                                        visible: !brainSubMenu.modelData.models_loading && (!brainSubMenu.modelData.models || brainSubMenu.modelData.models.length === 0)
                                        height: visible ? implicitHeight : 0
                                        text: "Usar padrão (" + (brainSubMenu.modelData.model || brainSubMenu.modelData.label) + ")"
                                        onTriggered: if (panel.kepler) panel.kepler.setBrainModel(brainSubMenu.modelData.name, brainSubMenu.modelData.model || "")
                                    }
                                }
                                onObjectAdded: (idx, obj) => modelMenu.insertMenu(idx, obj)
                                onObjectRemoved: (idx, obj) => modelMenu.removeMenu(obj)
                            }
                            QQC2.MenuSeparator {}
                            QQC2.MenuItem {
                                text: "Atualizar lista de modelos"
                                icon.name: "view-refresh"
                                onTriggered: if (panel.kepler) panel.kepler.requestDetails()
                            }
                        }
                    }
                }

                // Modo de resposta (texto / híbrido com voz / voz contínua)
                QQC2.ToolButton {
                    id: voiceModeBtn
                    icon.name: panel.kepler && panel.kepler.mode !== "texto" ? "audio-volume-high" : "audio-volume-muted"
                    checkable: true
                    checked: !!(panel.kepler && panel.kepler.mode !== "texto")
                    enabled: !!(panel.kepler && panel.kepler.available)
                    onClicked: modeMenu.visible ? modeMenu.close() : modeMenu.open()
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: !panel.kepler ? "Modo de voz"
                                       : panel.kepler.mode === "voz" ? "Modo voz contínua (clique para trocar)"
                                       : panel.kepler.mode === "hibrido" ? "Resposta em voz ativa (clique para trocar)"
                                       : "Resposta em voz desligada (clique para ativar)"

                    QQC2.Menu {
                        id: modeMenu
                        y: voiceModeBtn.height
                        x: voiceModeBtn.width - width
                        QQC2.MenuItem {
                            text: "Só texto (silencioso)"
                            icon.name: "audio-volume-muted"
                            checkable: true
                            checked: !!(panel.kepler && panel.kepler.mode === "texto")
                            onTriggered: if (panel.kepler) panel.kepler.setMode("texto")
                        }
                        QQC2.MenuItem {
                            text: "Híbrido (fala as respostas)"
                            icon.name: "audio-volume-high"
                            checkable: true
                            checked: !!(panel.kepler && panel.kepler.mode === "hibrido")
                            onTriggered: if (panel.kepler) panel.kepler.setMode("hibrido")
                        }
                        QQC2.MenuItem {
                            text: "Voz contínua (ouve e fala)"
                            icon.name: "audio-input-microphone"
                            checkable: true
                            checked: !!(panel.kepler && panel.kepler.mode === "voz")
                            onTriggered: if (panel.kepler) panel.kepler.setMode("voz")
                        }
                        QQC2.MenuSeparator { visible: !!(panel.kepler && ((panel.kepler.voices || []).length > 0 || (panel.kepler.whisperModels || []).length > 0)) }
                        QQC2.Menu {
                            title: "Voz do Kepler"
                            enabled: !!(panel.kepler && (panel.kepler.voices || []).length > 0)
                            Instantiator {
                                model: panel.kepler ? (panel.kepler.voices || []) : []
                                delegate: QQC2.MenuItem {
                                    required property var modelData
                                    checkable: true
                                    checked: !!(panel.kepler && panel.kepler.voice === modelData.id)
                                    text: modelData.label || modelData.id
                                    onTriggered: if (panel.kepler) panel.kepler.setVoiceSettings(modelData.id, -1, "")
                                }
                                onObjectAdded: (idx, obj) => parent.insertItem(idx, obj)
                                onObjectRemoved: (idx, obj) => parent.removeItem(obj)
                            }
                        }
                        QQC2.Menu {
                            title: "Velocidade da fala"
                            Instantiator {
                                model: [
                                    { speed: 0.85, label: "0,85x · Mais calma" },
                                    { speed: 1.0, label: "1,0x · Normal" },
                                    { speed: 1.15, label: "1,15x · Ágil" },
                                    { speed: 1.3, label: "1,3x · Rápida" }
                                ]
                                delegate: QQC2.MenuItem {
                                    required property var modelData
                                    checkable: true
                                    checked: !!(panel.kepler && Math.abs(panel.kepler.voiceSpeed - modelData.speed) < 0.05)
                                    text: modelData.label
                                    onTriggered: if (panel.kepler) panel.kepler.setVoiceSettings("", modelData.speed, "")
                                }
                                onObjectAdded: (idx, obj) => parent.insertItem(idx, obj)
                                onObjectRemoved: (idx, obj) => parent.removeItem(obj)
                            }
                        }
                        QQC2.Menu {
                            title: "Ouvido (Whisper)"
                            enabled: !!(panel.kepler && (panel.kepler.whisperModels || []).length > 0)
                            Instantiator {
                                model: panel.kepler ? (panel.kepler.whisperModels || []) : []
                                delegate: QQC2.MenuItem {
                                    required property var modelData
                                    checkable: true
                                    checked: !!(panel.kepler && panel.kepler.whisperModel === modelData.name)
                                    text: modelData.name + (modelData.text ? " · " + modelData.text : "")
                                    onTriggered: if (panel.kepler) panel.kepler.setVoiceSettings("", -1, modelData.name)
                                }
                                onObjectAdded: (idx, obj) => parent.insertItem(idx, obj)
                                onObjectRemoved: (idx, obj) => parent.removeItem(obj)
                            }
                        }
                    }
                }

                // Menu de economia de memória / conversa
                QQC2.ToolButton {
                    id: moreBtn
                    icon.name: "application-menu"
                    onClicked: moreMenu.visible ? moreMenu.close() : moreMenu.open()
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: "Opções do Kepler"

                    QQC2.Menu {
                        id: moreMenu
                        y: moreBtn.height
                        x: moreBtn.width - width
                        QQC2.MenuItem {
                            text: "Limpar conversa"
                            icon.name: "edit-clear-all"
                            onTriggered: if (panel.kepler) panel.kepler.clearConversation()
                        }
                        QQC2.MenuItem {
                            text: "Descarregar modelo da memória"
                            icon.name: "system-suspend"
                            enabled: !!(panel.kepler && panel.kepler.running && !panel.kepler.busy)
                            onTriggered: if (panel.kepler) panel.kepler.unloadModel()
                        }
                        QQC2.MenuItem {
                            text: "Desligar motor do Kepler"
                            icon.name: "process-stop"
                            enabled: !!(panel.kepler && panel.kepler.running)
                            onTriggered: if (panel.kepler) panel.kepler.stop()
                        }
                    }
                }

                QQC2.ToolButton {
                    icon.name: "window-close"
                    onClicked: panel.closeRequested()
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: "Fechar painel (Ctrl+Shift+K)"
                }
            }
        }

        // Ações rápidas da página atual
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: quickFlow.implicitHeight + Kirigami.Units.smallSpacing * 2
            color: Qt.alpha(Kirigami.Theme.textColor, 0.03)

            Flow {
                id: quickFlow
                anchors.fill: parent
                anchors.topMargin: Kirigami.Units.smallSpacing
                anchors.bottomMargin: Kirigami.Units.smallSpacing
                anchors.leftMargin: Kirigami.Units.largeSpacing
                anchors.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                QQC2.Button {
                    text: "Resumir página"
                    icon.name: "document-edit"
                    flat: false
                    enabled: !!(panel.currentTab && !panel.currentTab.isBlank && panel.kepler && !panel.kepler.busy)
                    onClicked: panel.summarizeCurrentPage()
                }
                QQC2.Button {
                    text: "Ler tela"
                    icon.name: "view-preview"
                    flat: false
                    enabled: !!(panel.currentTab && panel.kepler && !panel.kepler.busy)
                    onClicked: panel.readCurrentScreen()
                }
                QQC2.Button {
                    text: "Página atual"
                    icon.name: "globe"
                    checkable: true
                    checked: panel.includePageContext
                    onToggled: panel.includePageContext = checked
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: "Enviar contexto da aba ativa junto às perguntas"
                }
            }
        }

        Kirigami.Separator { Layout.fillWidth: true }

        // Erro de conexão/instalação
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.smallSpacing
            type: Kirigami.MessageType.Warning
            visible: !!(panel.kepler && panel.kepler.errorText !== "")
            text: panel.kepler ? panel.kepler.errorText : ""
        }

        // Lista de mensagens
        ListView {
            id: msgList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: Kirigami.Units.smallSpacing
            topMargin: Kirigami.Units.smallSpacing
            bottomMargin: Kirigami.Units.smallSpacing
            model: panel.kepler ? panel.kepler.messagesModel : null
            property bool followBottom: true
            readonly property int scrollReserve: msgScrollBar.visible
                                                 ? msgScrollBar.width + Kirigami.Units.smallSpacing
                                                 : Kirigami.Units.smallSpacing
            onMovementEnded: followBottom = atYEnd
            onContentHeightChanged: {
                if (followBottom && !moving && !dragging) {
                    Qt.callLater(() => { if (msgList.followBottom) msgList.positionViewAtEnd() })
                }
            }

            QQC2.ScrollBar.vertical: QQC2.ScrollBar { id: msgScrollBar; policy: QQC2.ScrollBar.AsNeeded }

            Kirigami.PlaceholderMessage {
                anchors.centerIn: parent
                width: parent.width - Kirigami.Units.gridUnit * 2
                visible: msgList.count === 0
                icon.name: "dialog-messages"
                text: "Kepler pronto para ajudar"
                explanation: "Use o texto ou o microfone para resumir páginas, ler a tela, pesquisar ou controlar abas por voz."
            }

            delegate: Item {
                id: rowItem
                required property string msgKind
                required property string msgText
                required property string msgDetail
                required property bool msgOk
                required property var msgItems
                width: msgList.width
                implicitHeight: rowCol.implicitHeight + Kirigami.Units.smallSpacing

                ColumnLayout {
                    id: rowCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: Kirigami.Units.largeSpacing
                    anchors.rightMargin: Kirigami.Units.largeSpacing + msgList.scrollReserve
                    spacing: 4

                    // Mensagem do usuário
                    Rectangle {
                        id: userBubble
                        visible: rowItem.msgKind === "user"
                        Layout.alignment: Qt.AlignRight
                        Layout.maximumWidth: rowCol.width * 0.88
                        implicitWidth: Math.min(rowCol.width * 0.88, userRow.implicitWidth + Kirigami.Units.largeSpacing * 1.2)
                        implicitHeight: userRow.implicitHeight + Kirigami.Units.smallSpacing * 2
                        radius: Kirigami.Units.cornerRadius * 2
                        color: Qt.alpha(Kirigami.Theme.highlightColor, 0.18)
                        border.width: 1
                        border.color: Qt.alpha(Kirigami.Theme.highlightColor, 0.35)

                        HoverHandler { id: userHover }

                        RowLayout {
                            id: userRow
                            anchors.fill: parent
                            anchors.margins: Kirigami.Units.smallSpacing
                            spacing: 4
                            QQC2.Label {
                                Layout.fillWidth: true
                                text: rowItem.msgText
                                wrapMode: Text.Wrap
                                textFormat: Text.PlainText
                            }
                            QQC2.ToolButton {
                                id: userCopyBtn
                                property bool copied: false
                                visible: userHover.hovered || copied
                                implicitWidth: 22
                                implicitHeight: 22
                                padding: 2
                                icon.name: copied ? "checkmark" : "edit-copy"
                                onClicked: {
                                    panel.copyToClipboard(rowItem.msgText)
                                    copied = true
                                    userCopyReset.restart()
                                }
                                QQC2.ToolTip.visible: hovered
                                QQC2.ToolTip.text: copied ? "Copiado!" : "Copiar mensagem"
                                Timer { id: userCopyReset; interval: 1500; onTriggered: userCopyBtn.copied = false }
                            }
                        }
                    }

                    // Resposta do assistente
                    Rectangle {
                        visible: rowItem.msgKind === "assistant"
                        Layout.fillWidth: true
                        implicitHeight: assistCol.implicitHeight + Kirigami.Units.smallSpacing * 2
                        radius: Kirigami.Units.cornerRadius * 2
                        color: Qt.alpha(Kirigami.Theme.textColor, 0.05)

                        ColumnLayout {
                            id: assistCol
                            anchors.fill: parent
                            anchors.margins: Kirigami.Units.smallSpacing
                            spacing: 4

                            QQC2.Label {
                                visible: rowItem.msgDetail !== ""
                                Layout.fillWidth: true
                                text: rowItem.msgDetail
                                opacity: 0.6
                                font: Kirigami.Theme.smallFont
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                            }

                            TextEdit {
                                id: assistEdit
                                Layout.fillWidth: true
                                readOnly: true
                                selectByMouse: true
                                wrapMode: Text.Wrap
                                color: Kirigami.Theme.textColor
                                selectionColor: Kirigami.Theme.highlightColor
                                selectedTextColor: Kirigami.Theme.highlightedTextColor
                                text: panel.formatAssistantRichText(rowItem.msgText)
                                textFormat: TextEdit.RichText
                                onHoveredLinkChanged: panel.requestHoverPreview(hoveredLink)
                                onLinkActivated: (link) => panel.openUrl(link, true)
                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.RightButton
                                    cursorShape: assistEdit.hoveredLink ? Qt.PointingHandCursor : Qt.IBeamCursor
                                    onClicked: (mouse) => {
                                        if (assistEdit.hoveredLink) {
                                            panel.openLinkContextMenu(assistEdit.hoveredLink)
                                            mouse.accepted = true
                                        }
                                    }
                                }
                            }

                            // Barra de ações da resposta: copiar mensagem e controlar links detectados
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                property var msgUrls: panel.extractUrls(rowItem.msgText)

                                QQC2.ToolButton {
                                    id: assistCopyBtn
                                    property bool copied: false
                                    icon.name: copied ? "checkmark" : "edit-copy"
                                    text: copied ? "Copiado" : "Copiar"
                                    display: QQC2.AbstractButton.TextBesideIcon
                                    font: Kirigami.Theme.smallFont
                                    onClicked: {
                                        panel.copyToClipboard(rowItem.msgText)
                                        copied = true
                                        assistCopyReset.restart()
                                    }
                                    Timer { id: assistCopyReset; interval: 1500; onTriggered: assistCopyBtn.copied = false }
                                }

                                QQC2.ToolButton {
                                    id: linksBtn
                                    visible: parent.msgUrls.length > 0
                                    icon.name: "link"
                                    text: parent.msgUrls.length === 1 ? "Link" : ("Links (" + parent.msgUrls.length + ")")
                                    display: QQC2.AbstractButton.TextBesideIcon
                                    font: Kirigami.Theme.smallFont
                                    onClicked: {
                                        if (parent.msgUrls.length === 1) panel.openLinkContextMenu(parent.msgUrls[0])
                                        else msgLinksMenu.visible ? msgLinksMenu.close() : msgLinksMenu.open()
                                    }
                                    QQC2.Menu {
                                        id: msgLinksMenu
                                        y: linksBtn.height
                                        Instantiator {
                                            model: linksBtn.parent.msgUrls
                                            delegate: QQC2.Menu {
                                                required property string modelData
                                                title: modelData.replace(/^https?:\/\//i, "").slice(0, 42)
                                                QQC2.MenuItem {
                                                    text: "Abrir em nova aba"
                                                    icon.name: "tab-new"
                                                    onTriggered: panel.openUrl(modelData, true)
                                                }
                                                QQC2.MenuItem {
                                                    text: "Abrir nesta aba"
                                                    icon.name: "globe"
                                                    onTriggered: panel.openUrl(modelData, false)
                                                }
                                                QQC2.MenuItem {
                                                    text: "Copiar link"
                                                    icon.name: "edit-copy"
                                                    onTriggered: panel.copyToClipboard(modelData)
                                                }
                                            }
                                            onObjectAdded: (idx, obj) => msgLinksMenu.insertMenu(idx, obj)
                                            onObjectRemoved: (idx, obj) => msgLinksMenu.removeMenu(obj)
                                        }
                                    }
                                }

                                Item { Layout.fillWidth: true }
                            }
                        }
                    }

                    // Ferramenta executada (com imagem opcional, ex.: QR Code de pareamento)
                    Rectangle {
                        visible: rowItem.msgKind === "tool"
                        Layout.fillWidth: true
                        implicitHeight: toolCol.implicitHeight + Kirigami.Units.smallSpacing * 2
                        radius: Kirigami.Units.cornerRadius
                        color: Qt.alpha(rowItem.msgOk ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.negativeTextColor, 0.08)

                        ColumnLayout {
                            id: toolCol
                            anchors.fill: parent
                            anchors.margins: Kirigami.Units.smallSpacing
                            spacing: Kirigami.Units.smallSpacing

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Kirigami.Units.smallSpacing
                                Kirigami.Icon {
                                    source: rowItem.msgOk ? "checkmark" : "dialog-error"
                                    implicitWidth: Kirigami.Units.iconSizes.small
                                    implicitHeight: implicitWidth
                                }
                                QQC2.Label {
                                    Layout.fillWidth: true
                                    text: rowItem.msgText + (rowItem.msgDetail !== "" ? " · " + rowItem.msgDetail : "")
                                    font: Kirigami.Theme.smallFont
                                    opacity: 0.85
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                }
                            }

                            Rectangle {
                                readonly property string imgPath: (rowItem.msgItems && rowItem.msgItems.length > 0 && rowItem.msgItems[0].image)
                                                                  ? String(rowItem.msgItems[0].image) : ""
                                visible: imgPath !== ""
                                Layout.alignment: Qt.AlignHCenter
                                implicitWidth: 196
                                implicitHeight: 196
                                radius: Kirigami.Units.cornerRadius
                                color: "#ffffff"
                                Image {
                                    anchors.centerIn: parent
                                    width: 184
                                    height: 184
                                    source: parent.imgPath !== "" ? ("file://" + parent.imgPath) : ""
                                    fillMode: Image.PreserveAspectFit
                                    smooth: false
                                }
                            }
                        }
                    }

                    // Cartões clicáveis de pesquisa interativa
                    ColumnLayout {
                        visible: rowItem.msgKind === "search"
                        Layout.fillWidth: true
                        spacing: 4

                        QQC2.Label {
                            Layout.fillWidth: true
                            text: "Resultados: " + rowItem.msgText
                            font: Kirigami.Theme.smallFont
                            opacity: 0.7
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                        }

                        Repeater {
                            model: rowItem.msgItems || []
                            delegate: QQC2.ItemDelegate {
                                id: resItem
                                required property var modelData
                                Layout.fillWidth: true
                                padding: Kirigami.Units.smallSpacing
                                onHoveredChanged: {
                                    if (hovered && resItem.modelData.url) panel.requestHoverPreview(resItem.modelData.url)
                                    else if (!hovered && panel.hoveredPreviewUrl === resItem.modelData.url) panel.requestHoverPreview("")
                                }
                                onClicked: if (resItem.modelData.url) panel.openUrl(resItem.modelData.url, true)
                                background: Rectangle {
                                    radius: Kirigami.Units.cornerRadius
                                    color: resItem.hovered ? Qt.alpha(Kirigami.Theme.highlightColor, 0.14) : Qt.alpha(Kirigami.Theme.textColor, 0.04)
                                    border.width: 1
                                    border.color: Qt.alpha(Kirigami.Theme.textColor, 0.12)
                                }
                                contentItem: ColumnLayout {
                                    spacing: 2
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        QQC2.Label {
                                            Layout.fillWidth: true
                                            text: resItem.modelData.title || resItem.modelData.url || ""
                                            font.weight: Font.DemiBold
                                            color: Kirigami.Theme.linkColor
                                            elide: Text.ElideRight
                                            textFormat: Text.PlainText
                                        }
                                        QQC2.ToolButton {
                                            visible: !!(resItem.modelData.url)
                                            implicitWidth: 22
                                            implicitHeight: 22
                                            padding: 2
                                            icon.name: "globe"
                                            onClicked: panel.openUrl(resItem.modelData.url, false)
                                            QQC2.ToolTip.visible: hovered
                                            QQC2.ToolTip.text: "Abrir nesta aba"
                                        }
                                        QQC2.ToolButton {
                                            visible: !!(resItem.modelData.url)
                                            implicitWidth: 22
                                            implicitHeight: 22
                                            padding: 2
                                            icon.name: "edit-copy"
                                            onClicked: panel.copyToClipboard(resItem.modelData.url)
                                            QQC2.ToolTip.visible: hovered
                                            QQC2.ToolTip.text: "Copiar link"
                                        }
                                    }
                                    QQC2.Label {
                                        visible: (resItem.modelData.snippet || "") !== ""
                                        Layout.fillWidth: true
                                        text: resItem.modelData.snippet || ""
                                        font: Kirigami.Theme.smallFont
                                        opacity: 0.75
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                        textFormat: Text.PlainText
                                    }
                                }
                            }
                        }
                    }

                    // Aviso e opções de recuperação de cota/fallback (padrão local + melhor alternativa destacada)
                    ColumnLayout {
                        visible: rowItem.msgKind === "notice"
                        Layout.fillWidth: true
                        spacing: 6
                        QQC2.Label {
                            Layout.fillWidth: true
                            text: rowItem.msgText
                            font: Kirigami.Theme.smallFont
                            opacity: 0.88
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                        }
                        ColumnLayout {
                            visible: (rowItem.msgItems || []).length > 0
                            Layout.fillWidth: true
                            spacing: 4
                            Repeater {
                                model: rowItem.msgKind === "notice" ? (rowItem.msgItems || []) : []
                                delegate: QQC2.ItemDelegate {
                                    id: fbOpt
                                    required property var modelData
                                    readonly property bool isBest: !!(modelData.recommended || modelData.is_default)
                                    readonly property color badgeColor: modelData.recommended && !modelData.is_default
                                                                       ? Kirigami.Theme.positiveTextColor
                                                                       : Kirigami.Theme.highlightColor
                                    Layout.fillWidth: true
                                    padding: Kirigami.Units.smallSpacing
                                    onClicked: {
                                        if (!panel.kepler) return
                                        if (modelData.provider === "local") {
                                            const localMod = modelData.model || ((panel.kepler.models || []).length ? panel.kepler.models[0].name : "")
                                            panel.kepler.switchFallbackModel("local", localMod)
                                        } else if (modelData.provider) {
                                            panel.kepler.switchFallbackModel(modelData.provider, modelData.model || "")
                                        }
                                    }
                                    background: Rectangle {
                                        radius: Kirigami.Units.cornerRadius * 1.5
                                        color: fbOpt.hovered
                                               ? Qt.alpha(fbOpt.badgeColor, 0.20)
                                               : fbOpt.isBest
                                                 ? Qt.alpha(fbOpt.badgeColor, 0.11)
                                                 : Qt.alpha(Kirigami.Theme.textColor, 0.05)
                                        border.width: fbOpt.isBest ? 1 : 0
                                        border.color: Qt.alpha(fbOpt.badgeColor, fbOpt.hovered ? 0.65 : 0.40)
                                    }
                                    contentItem: ColumnLayout {
                                        spacing: 2
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            QQC2.Label {
                                                Layout.fillWidth: true
                                                text: fbOpt.modelData.label || ""
                                                font.weight: fbOpt.isBest ? Font.DemiBold : Font.Normal
                                                font.pointSize: Kirigami.Theme.smallFont.pointSize
                                                elide: Text.ElideRight
                                                textFormat: Text.PlainText
                                            }
                                            Rectangle {
                                                visible: (fbOpt.modelData.badge || "") !== ""
                                                radius: height / 2
                                                color: Qt.alpha(fbOpt.badgeColor, 0.18)
                                                border.width: 1
                                                border.color: Qt.alpha(fbOpt.badgeColor, 0.45)
                                                implicitWidth: badgeLbl.implicitWidth + 12
                                                implicitHeight: badgeLbl.implicitHeight + 4
                                                QQC2.Label {
                                                    id: badgeLbl
                                                    anchors.centerIn: parent
                                                    text: fbOpt.modelData.badge || ""
                                                    color: fbOpt.badgeColor
                                                    font.weight: Font.DemiBold
                                                    font.pointSize: Math.max(7, Kirigami.Theme.smallFont.pointSize - 1)
                                                    textFormat: Text.PlainText
                                                }
                                            }
                                        }
                                        QQC2.Label {
                                            visible: (fbOpt.modelData.reason || "") !== ""
                                            Layout.fillWidth: true
                                            text: fbOpt.modelData.reason || ""
                                            font.pointSize: Math.max(7, Kirigami.Theme.smallFont.pointSize - 1)
                                            opacity: 0.72
                                            wrapMode: Text.Wrap
                                            textFormat: Text.PlainText
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Pedido de autorização interativa
        Rectangle {
            visible: !!(panel.kepler && panel.kepler.pendingAsk && panel.kepler.pendingAsk.id > 0)
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.smallSpacing
            implicitHeight: askCol.implicitHeight + Kirigami.Units.smallSpacing * 2
            radius: Kirigami.Units.cornerRadius * 2
            color: Qt.alpha(Kirigami.Theme.neutralTextColor, 0.12)
            border.width: 1
            border.color: Qt.alpha(Kirigami.Theme.neutralTextColor, 0.4)

            ColumnLayout {
                id: askCol
                anchors.fill: parent
                anchors.margins: Kirigami.Units.smallSpacing
                spacing: 6

                QQC2.Label {
                    Layout.fillWidth: true
                    text: panel.kepler && panel.kepler.pendingAsk ? (panel.kepler.pendingAsk.label || "") : ""
                    font.weight: Font.DemiBold
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                }
                QQC2.Label {
                    visible: text !== ""
                    Layout.fillWidth: true
                    text: panel.kepler && panel.kepler.pendingAsk ? (panel.kepler.pendingAsk.detail || "") : ""
                    font: Kirigami.Theme.smallFont
                    opacity: 0.8
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                }
                RowLayout {
                    Layout.fillWidth: true
                    Item { Layout.fillWidth: true }
                    QQC2.Button {
                        text: "Negar"
                        icon.name: "dialog-cancel"
                        onClicked: panel.kepler.answerConfirm(panel.kepler.pendingAsk.id, false)
                    }
                    QQC2.Button {
                        text: "Autorizar"
                        icon.name: "dialog-ok-apply"
                        highlighted: true
                        onClicked: panel.kepler.answerConfirm(panel.kepler.pendingAsk.id, true)
                    }
                }
            }
        }

        // Indicador de voz e processamento com as cores do tema do sistema
        Rectangle {
            id: voiceStatusBox
            readonly property bool isListening: !!(panel.kepler && panel.kepler.listening)
            readonly property bool isVoiceHearing: !!(panel.kepler && panel.kepler.statusSpeaking)
            readonly property bool isSpeakingReply: !!(panel.kepler && panel.kepler.speakingReply)
            readonly property bool isWaveMode: isListening || isSpeakingReply
            readonly property color accentColor: isSpeakingReply ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.highlightColor
            visible: !!(panel.kepler && (isListening || isSpeakingReply || panel.kepler.statusLabel !== ""))
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            Layout.topMargin: Kirigami.Units.smallSpacing
            Layout.bottomMargin: Kirigami.Units.smallSpacing
            implicitHeight: statusRow.implicitHeight + Kirigami.Units.smallSpacing * 2
            radius: Kirigami.Units.cornerRadius * 2.5
            color: (isListening && isVoiceHearing) || isSpeakingReply
                   ? Qt.alpha(accentColor, 0.14)
                   : isListening
                     ? Qt.alpha(Kirigami.Theme.highlightColor, 0.08)
                     : Qt.alpha(Kirigami.Theme.textColor, 0.05)
            border.width: isWaveMode ? 1 : 0
            border.color: (isListening && isVoiceHearing) || isSpeakingReply
                          ? Qt.alpha(accentColor, 0.45)
                          : Qt.alpha(Kirigami.Theme.highlightColor, 0.28)

            RowLayout {
                id: statusRow
                anchors.fill: parent
                anchors.leftMargin: Kirigami.Units.largeSpacing
                anchors.rightMargin: Kirigami.Units.smallSpacing
                anchors.topMargin: Kirigami.Units.smallSpacing
                anchors.bottomMargin: Kirigami.Units.smallSpacing
                spacing: Kirigami.Units.smallSpacing

                // Equalizador reativo durante escuta/fala
                Row {
                    visible: voiceStatusBox.isWaveMode
                    spacing: 3
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredHeight: 22
                    Repeater {
                        model: 12
                        delegate: Rectangle {
                            required property int index
                            readonly property var lv: panel.kepler ? panel.kepler.levels : []
                            readonly property int amp: lv.length > 0
                                                       ? Number(lv[Math.max(0, lv.length - 12 + index)] || 0)
                                                       : 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: 3
                            radius: 1.5
                            color: voiceStatusBox.accentColor
                            opacity: voiceStatusBox.isVoiceHearing ? (0.45 + 0.55 * (index / 11)) : 0.45
                            height: voiceStatusBox.isVoiceHearing
                                    ? Math.max(5, Math.min(22, 5 + amp * 2.4))
                                    : 6
                            Behavior on height { NumberAnimation { duration: 75; easing.type: Easing.OutQuad } }
                        }
                    }
                }

                // Pontos animados na cor do sistema ao parar de falar / transcrever / pensar
                Row {
                    id: dotsRow
                    visible: !voiceStatusBox.isWaveMode && voiceStatusBox.visible
                    spacing: 4
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredHeight: 18
                    Repeater {
                        model: 4
                        delegate: Item {
                            required property int index
                            width: 7
                            height: 18
                            Rectangle {
                                property real offset: 0
                                width: 7
                                height: 7
                                radius: 3.5
                                y: 5 + offset
                                color: Kirigami.Theme.highlightColor
                                opacity: 0.55 + 0.15 * index
                                SequentialAnimation on offset {
                                    running: dotsRow.visible
                                    loops: Animation.Infinite
                                    PauseAnimation { duration: index * 110 }
                                    NumberAnimation { to: -4; duration: 220; easing.type: Easing.OutQuad }
                                    NumberAnimation { to: 0; duration: 220; easing.type: Easing.InQuad }
                                    PauseAnimation { duration: Math.max(0, 440 - index * 110) }
                                }
                            }
                        }
                    }
                }

                QQC2.Label {
                    Layout.fillWidth: true
                    text: {
                        if (!panel.kepler) return ""
                        if (voiceStatusBox.isListening) {
                            return voiceStatusBox.isVoiceHearing ? "Ouvindo… fale normalmente" : "Pode falar…"
                        }
                        if (voiceStatusBox.isSpeakingReply) return "Falando resposta…"
                        return panel.kepler.statusLabel || ""
                    }
                    font.weight: voiceStatusBox.isWaveMode ? Font.Medium : Font.Normal
                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                }

                QQC2.ToolButton {
                    visible: voiceStatusBox.isListening && voiceStatusBox.isVoiceHearing
                    icon.name: "dialog-ok-apply"
                    text: "Enviar"
                    display: QQC2.AbstractButton.TextBesideIcon
                    font: Kirigami.Theme.smallFont
                    onClicked: if (panel.kepler) panel.kepler.toggleListen({})
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: "Concluir fala e enviar agora"
                }

                QQC2.ToolButton {
                    visible: voiceStatusBox.isListening || voiceStatusBox.isSpeakingReply
                    icon.name: "media-playback-stop"
                    text: voiceStatusBox.isSpeakingReply ? "Parar" : "Cancelar"
                    display: QQC2.AbstractButton.TextBesideIcon
                    font: Kirigami.Theme.smallFont
                    onClicked: {
                        if (!panel.kepler) return
                        if (voiceStatusBox.isSpeakingReply) panel.kepler.stopSpeaking()
                        else panel.kepler.cancel()
                    }
                }
            }
        }

        Kirigami.Separator { Layout.fillWidth: true }

        // Cartão flutuante de prévia de link ao passar o mouse
        Rectangle {
            visible: panel.hoveredPreviewUrl !== ""
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            Layout.bottomMargin: Kirigami.Units.smallSpacing
            implicitHeight: previewRow.implicitHeight + Kirigami.Units.smallSpacing * 2
            radius: Kirigami.Units.cornerRadius * 1.5
            color: Kirigami.Theme.backgroundColor
            border.width: 1
            border.color: Qt.alpha(Kirigami.Theme.highlightColor, 0.45)

            RowLayout {
                id: previewRow
                anchors.fill: parent
                anchors.margins: Kirigami.Units.smallSpacing
                spacing: Kirigami.Units.smallSpacing

                Image {
                    visible: !!(panel.previewCard && panel.previewCard.favicon)
                    source: panel.previewCard && panel.previewCard.favicon ? panel.previewCard.favicon : ""
                    Layout.preferredWidth: 18
                    Layout.preferredHeight: 18
                    fillMode: Image.PreserveAspectFit
                }
                Kirigami.Icon {
                    visible: !(panel.previewCard && panel.previewCard.favicon)
                    source: "globe"
                    implicitWidth: 16
                    implicitHeight: 16
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    QQC2.Label {
                        Layout.fillWidth: true
                        text: panel.previewCard && panel.previewCard.title
                              ? panel.previewCard.title : panel.hoveredPreviewUrl
                        font.weight: Font.DemiBold
                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                    }
                    QQC2.Label {
                        visible: !!(panel.previewCard && panel.previewCard.description)
                        Layout.fillWidth: true
                        text: panel.previewCard ? (panel.previewCard.description || "") : ""
                        font: Kirigami.Theme.smallFont
                        opacity: 0.75
                        maximumLineCount: 2
                        wrapMode: Text.Wrap
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                    }
                    QQC2.Label {
                        visible: !!(panel.previewCard && panel.previewCard.title)
                        Layout.fillWidth: true
                        text: panel.hoveredPreviewUrl
                        font: Kirigami.Theme.smallFont
                        color: Kirigami.Theme.linkColor
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                    }
                }
            }
        }

        // Barra de entrada (texto e comando de voz)
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            Layout.topMargin: Kirigami.Units.smallSpacing
            Layout.bottomMargin: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.smallSpacing

            QQC2.ScrollView {
                Layout.fillWidth: true
                Layout.maximumHeight: Kirigami.Units.gridUnit * 6
                QQC2.TextArea {
                    id: inputField
                    placeholderText: "Pergunte ou dê um comando…"
                    wrapMode: TextEdit.Wrap
                    Keys.onReturnPressed: (event) => {
                        if (event.modifiers & Qt.ShiftModifier) {
                            event.accepted = false
                            return
                        }
                        event.accepted = true
                        panel.sendPrompt()
                    }
                }
            }

            QQC2.ToolButton {
                icon.name: panel.kepler && panel.kepler.speakingReply
                           ? "media-playback-stop"
                           : "audio-input-microphone"
                checkable: true
                checked: !!(panel.kepler && (panel.kepler.listening || panel.kepler.speakingReply))
                highlighted: !!(panel.kepler && panel.kepler.listening && panel.kepler.statusSpeaking)
                enabled: !!(panel.kepler && panel.kepler.available)
                onClicked: panel.toggleVoice()
                QQC2.ToolTip.visible: hovered
                QQC2.ToolTip.text: panel.kepler && panel.kepler.speakingReply
                                   ? "Parar fala do Kepler"
                                   : panel.kepler && panel.kepler.listening
                                     ? "Concluir gravação e enviar"
                                     : "Falar comando de voz"
            }

            QQC2.ToolButton {
                readonly property bool showCancelBusy: !!(panel.kepler && panel.kepler.busy && !panel.kepler.listening && !panel.kepler.speakingReply)
                icon.name: showCancelBusy ? "process-stop" : "document-send"
                enabled: !!(panel.kepler && (showCancelBusy || inputField.text.trim() !== ""))
                onClicked: {
                    if (showCancelBusy) panel.kepler.cancel()
                    else panel.sendPrompt()
                }
                QQC2.ToolTip.visible: hovered
                QQC2.ToolTip.text: showCancelBusy ? "Cancelar resposta" : "Enviar (Enter)"
            }
        }
    }
}
