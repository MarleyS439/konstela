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

    // Paleta derivada do tema ativo do Plasma (Breeze, Oxygen Labs Maestral, Minuano, Kvantum)
    readonly property color lineColor: Kirigami.ColorUtils.linearInterpolation(Kirigami.Theme.backgroundColor, Kirigami.Theme.textColor, 0.14)
    readonly property color subtleFill: Kirigami.ColorUtils.linearInterpolation(Kirigami.Theme.backgroundColor, Kirigami.Theme.textColor, 0.04)
    readonly property color codeFill: Kirigami.ColorUtils.linearInterpolation(Kirigami.Theme.backgroundColor, Kirigami.Theme.textColor, 0.065)
    readonly property color mutedText: Kirigami.Theme.disabledTextColor

    onShownChanged: {
        if (shown && msgList.count > 0) {
            msgList.followBottom = true
            Qt.callLater(() => msgList.pinToBottom())
        }
    }

    Timer {
        id: previewDebounce
        interval: 260
        onTriggered: {
            if (panel.hoveredPreviewUrl && panel.kepler) {
                panel.kepler.requestLinkPreview(panel.hoveredPreviewUrl)
            }
        }
    }

    function isSafeChatUrl(rawUrl) {
        const u = String(rawUrl || "").trim()
        if (!/^https:\/\//i.test(u) || /[\x00-\x1f\x7f]/.test(u)) return false
        const m = /^https:\/\/([^\/?#]+)/i.exec(u)
        if (!m || m[1].indexOf("@") >= 0) return false
        const host = m[1].split(":")[0].toLowerCase().replace(/^\[|\]$/g, "")
        if (!host || host === "localhost" || host.endsWith(".local")) return false
        if (host.split(".").some(lbl => lbl.startsWith("xn--"))) return false
        return true
    }

    function requestHoverPreview(url) {
        const clean = String(url || "").trim()
        if (clean === panel.hoveredPreviewUrl) return
        panel.previewCard = null
        panel.hoveredPreviewUrl = clean
        previewDebounce.stop()
        if (panel.isSafeChatUrl(clean)) {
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
            if (msgList.followBottom) Qt.callLater(() => msgList.pinToBottom())
        }
    }

    function copyToClipboard(txt) {
        if (!txt) return
        if (panel.store && panel.store.copyText) panel.store.copyText(String(txt))
    }

    function extractDomain(url) {
        const m = /^https?:\/\/([^\/?#]+)/i.exec(String(url || ""))
        return m ? m[1].replace(/^www\./i, "") : ""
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
        let txt = String(raw || "").replace(/\r\n/g, "\n")
        const tokens = []
        const mono = escapeHtml(Kirigami.Theme.fixedWidthFont.family || "monospace")
        const codeBg = String(panel.codeFill)
        const borderC = String(panel.lineColor)
        const linkC = String(Kirigami.Theme.linkColor)

        // 1. Blocos de código (```...```)
        txt = txt.replace(/```[^\n]*\n([\s\S]*?)```/g, function(_, code) {
            const idx = tokens.length
            const clean = escapeHtml(String(code || "").replace(/\n$/, ""))
            tokens.push(
                '<table width="100%" cellspacing="0" cellpadding="6" style="margin:4px 0;background-color:' + codeBg
                + ';border:1px solid ' + borderC + ';"><tr><td>'
                + '<pre style="margin:0;font-family:\'' + mono + '\';white-space:pre-wrap;">' + clean + '</pre>'
                + '</td></tr></table>'
            )
            return "\x00B" + idx + "\x00"
        })

        // 2. Links Markdown [texto](https://...) — bloqueia http:// e punycode (xn--)
        txt = txt.replace(/\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/gi, function(_, label, url) {
            const idx = tokens.length
            if (panel.isSafeChatUrl(url)) {
                tokens.push('<a style="color:' + linkC + ';text-decoration:none;" href="' + escapeHtml(url) + '">' + escapeHtml(label) + '</a>')
            } else {
                tokens.push('<span>' + escapeHtml(label) + ' [link bloqueado]</span>')
            }
            return "\x00L" + idx + "\x00"
        })

        // 3. URLs soltas — apenas HTTPS seguro vira link clicável
        txt = txt.replace(/https?:\/\/[^\s<>"')]+/gi, function(url) {
            const clean = url.replace(/[.,;:!?]+$/, "")
            const tail = url.slice(clean.length)
            const idx = tokens.length
            if (panel.isSafeChatUrl(clean)) {
                tokens.push('<a style="color:' + linkC + ';text-decoration:none;" href="' + escapeHtml(clean) + '">' + escapeHtml(clean) + '</a>')
            } else {
                tokens.push('<span>[link bloqueado por segurança]</span>')
            }
            return "\x00L" + idx + "\x00" + tail
        })

        // 4. Escapa e formata inline
        let html = escapeHtml(txt)
        html = html.replace(/`([^`\n]+)`/g, '<span style="font-family:\'' + mono + '\';background-color:' + codeBg + ';">&nbsp;$1&nbsp;</span>')
        html = html.replace(/\*\*([^*\n]+)\*\*/g, "<b>$1</b>")
        html = html.replace(/(^|[^\w*])\*([^\s*](?:[^*\n]*?[^\s*])?)\*(?=[^\w*]|$)/g, "$1<i>$2</i>")
        html = html.replace(/^#{1,3}\s+(.+)$/gm, "<b>$1</b>")
        html = html.replace(/^[-*]\s+(.+)$/gm, "• $1")
        html = html.replace(/\n/g, "<br>")
        // Remove quebras imediatas em volta de blocos de código
        html = html.replace(/(?:<br>)?\x00B(\d+)\x00(?:<br>)?/g, function(_, i) { return tokens[Number(i)] || "" })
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
            onTriggered: if (panel.isSafeChatUrl(linkMenu.targetUrl)) panel.openUrl(linkMenu.targetUrl, true)
        }
        QQC2.MenuItem {
            text: "Abrir nesta aba"
            icon.name: "globe"
            onTriggered: if (panel.isSafeChatUrl(linkMenu.targetUrl)) panel.openUrl(linkMenu.targetUrl, false)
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
        msgList.followBottom = true
        dispatchMessage(txt)
        Qt.callLater(() => msgList.pinToBottom())
    }

    function summarizeCurrentPage() {
        if (!panel.kepler || !panel.currentTab || panel.currentTab.isBlank) return
        msgList.followBottom = true
        panel.requestPageContext((ctx) => {
            const payload = Object.assign({}, ctx || ({}), { attach: true })
            panel.kepler.sendMessage("Resuma esta página de forma clara e objetiva.", payload)
        })
    }

    function readCurrentScreen() {
        if (!panel.kepler || !panel.currentTab) return
        msgList.followBottom = true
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

        // Cabeçalho nativo do painel (alinhado ao Sidebar.qml)
        QQC2.ToolBar {
            Layout.fillWidth: true
            Kirigami.Theme.colorSet: Kirigami.Theme.Window
            Kirigami.Theme.inherit: false
            topPadding: Kirigami.Units.smallSpacing
            bottomPadding: Kirigami.Units.smallSpacing
            leftPadding: Kirigami.Units.smallSpacing + 2
            rightPadding: Kirigami.Units.smallSpacing

            RowLayout {
                anchors.fill: parent
                spacing: Kirigami.Units.smallSpacing

                Kirigami.Icon {
                    Layout.alignment: Qt.AlignVCenter
                    source: Qt.resolvedUrl(panel.kepler && panel.kepler.busy ? "../icons/kepler-active.svg" : "../icons/kepler.svg")
                    color: panel.kepler && panel.kepler.busy ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor
                    isMask: true
                    implicitWidth: Kirigami.Units.iconSizes.medium
                    implicitHeight: implicitWidth
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 0
                    QQC2.Label {
                        Layout.fillWidth: true
                        text: "Kepler"
                        font.bold: true
                        elide: Text.ElideRight
                    }
                    QQC2.ToolButton {
                        id: modelBtn
                        Layout.fillWidth: true
                        Layout.maximumWidth: Kirigami.Units.gridUnit * 14
                        leftPadding: 0
                        rightPadding: 4
                        topPadding: 1
                        bottomPadding: 1
                        implicitHeight: Math.max(20, modelLbl.implicitHeight + 4)
                        flat: true
                        enabled: !!(panel.kepler && panel.kepler.available && !panel.kepler.busy)
                        onClicked: {
                            if (panel.kepler && panel.kepler.models.length === 0) panel.kepler.requestDetails()
                            modelMenu.visible ? modelMenu.close() : modelMenu.open()
                        }
                        contentItem: RowLayout {
                            spacing: 4
                            QQC2.Label {
                                id: modelLbl
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                text: !panel.kepler ? ""
                                      : panel.kepler.busy ? (panel.kepler.statusLabel || "Processando…")
                                      : (panel.kepler.modelName || "Escolher modelo")
                                color: panel.mutedText
                                font: Kirigami.Theme.smallFont
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                            }
                            Kirigami.Icon {
                                Layout.alignment: Qt.AlignVCenter
                                source: "arrow-down"
                                color: panel.mutedText
                                implicitWidth: 12
                                implicitHeight: 12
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

                // Ações agrupadas à direita (voz, opções e fechar painel)
                RowLayout {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: StyleTokens.tightSpacing

                // Modo de resposta (texto / híbrido com voz / voz contínua)
                QQC2.ToolButton {
                    id: voiceModeBtn
                    icon.name: panel.kepler && panel.kepler.mode !== "texto" ? "audio-volume-high" : "audio-volume-muted"
                    text: "Modo de voz"
                    display: QQC2.AbstractButton.IconOnly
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

                        QQC2.MenuSeparator {}

                        QQC2.MenuItem {
                            text: "Escuta por palavra (“Kepler”)"
                            icon.name: "waveform"
                            checkable: true
                            checked: !!(panel.store && panel.store.keplerWakeWord)
                            onTriggered: if (panel.store) panel.store.setKeplerWakeWord(checked)
                        }

                        QQC2.MenuSeparator {}

                        QQC2.Menu {
                            id: voiceSubMenu
                            title: "Voz do Kepler"
                            enabled: !!(panel.kepler && (panel.kepler.voices || []).length > 0)
                            Instantiator {
                                model: panel.kepler ? (panel.kepler.voices || []) : []
                                delegate: QQC2.MenuItem {
                                    required property var modelData
                                    readonly property string voiceId: typeof modelData === "string" ? modelData : (modelData.id || "")
                                    checkable: true
                                    checked: !!(panel.kepler && panel.kepler.voice === voiceId)
                                    text: typeof modelData === "string" ? modelData : (modelData.label || modelData.id || "")
                                    onTriggered: if (panel.kepler && voiceId) panel.kepler.setVoiceSettings(voiceId, -1, "")
                                }
                                onObjectAdded: (idx, obj) => voiceSubMenu.insertItem(idx, obj)
                                onObjectRemoved: (idx, obj) => voiceSubMenu.removeItem(obj)
                            }
                        }
                        QQC2.Menu {
                            id: speedSubMenu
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
                                onObjectAdded: (idx, obj) => speedSubMenu.insertItem(idx, obj)
                                onObjectRemoved: (idx, obj) => speedSubMenu.removeItem(obj)
                            }
                        }
                        QQC2.Menu {
                            id: whisperSubMenu
                            title: "Reconhecimento de fala (Whisper)"
                            enabled: !!(panel.kepler && (panel.kepler.whisperModels || []).length > 0)
                            Instantiator {
                                model: panel.kepler ? (panel.kepler.whisperModels || []) : []
                                delegate: QQC2.MenuItem {
                                    required property var modelData
                                    readonly property string wName: typeof modelData === "string" ? modelData : (modelData.name || "")
                                    readonly property string wText: typeof modelData === "string" ? "" : (modelData.text || "")
                                    checkable: true
                                    checked: !!(panel.kepler && panel.kepler.whisperModel === wName)
                                    text: wName + (wText ? " · " + wText : "")
                                    onTriggered: if (panel.kepler && wName) panel.kepler.setVoiceSettings("", -1, wName)
                                }
                                onObjectAdded: (idx, obj) => whisperSubMenu.insertItem(idx, obj)
                                onObjectRemoved: (idx, obj) => whisperSubMenu.removeItem(obj)
                            }
                        }
                    }
                }

                // Menu de navegação, conversa e motor
                QQC2.ToolButton {
                    id: moreBtn
                    icon.name: "application-menu"
                    text: "Opções do Kepler"
                    display: QQC2.AbstractButton.IconOnly
                    onClicked: moreMenu.visible ? moreMenu.close() : moreMenu.open()
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: "Opções do Kepler"

                    QQC2.Menu {
                        id: moreMenu
                        y: moreBtn.height
                        x: moreBtn.width - width

                        QQC2.MenuItem {
                            text: "Pesquisa interativa (abrir abas)"
                            icon.name: "tab-new"
                            checkable: true
                            checked: !!(panel.store && panel.store.keplerInteractiveResearch)
                            onTriggered: if (panel.store) panel.store.setKeplerInteractiveResearch(checked)
                            QQC2.ToolTip.visible: hovered
                            QQC2.ToolTip.text: "Ligado: abre e navega em abas. Desligado: pesquisa direta sem manipular abas (exceto música/vídeo)."
                        }

                        QQC2.MenuSeparator {}

                        QQC2.MenuItem {
                            text: "Limpar conversa"
                            icon.name: "edit-clear-all"
                            onTriggered: if (panel.kepler) panel.kepler.clearConversation()
                        }

                        QQC2.MenuSeparator {}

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
                    text: "Fechar painel"
                    display: QQC2.AbstractButton.IconOnly
                    onClicked: panel.closeRequested()
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: "Fechar painel (Ctrl+Shift+K)"
                }
                }
            }
        }

        // Barra compacta de ações da página (estilo barra de ferramentas secundária do KDE)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: quickRow.implicitHeight + 6
            Kirigami.Theme.colorSet: Kirigami.Theme.Window
            Kirigami.Theme.inherit: false
            color: Kirigami.ColorUtils.linearInterpolation(Kirigami.Theme.backgroundColor, Kirigami.Theme.textColor, 0.025)

            RowLayout {
                id: quickRow
                anchors.fill: parent
                anchors.leftMargin: Kirigami.Units.smallSpacing
                anchors.rightMargin: Kirigami.Units.smallSpacing
                spacing: 2

                QQC2.ToolButton {
                    text: "Resumir"
                    icon.name: "document-edit"
                    display: QQC2.AbstractButton.TextBesideIcon
                    font: Kirigami.Theme.smallFont
                    enabled: !!(panel.currentTab && !panel.currentTab.isBlank && panel.kepler && !panel.kepler.busy)
                    onClicked: panel.summarizeCurrentPage()
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: "Resumir a página aberta"
                }

                QQC2.ToolButton {
                    text: "Ler tela"
                    icon.name: "view-preview"
                    display: QQC2.AbstractButton.TextBesideIcon
                    font: Kirigami.Theme.smallFont
                    enabled: !!(panel.currentTab && panel.kepler && !panel.kepler.busy)
                    onClicked: panel.readCurrentScreen()
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: "Ler e interpretar o conteúdo visível da aba"
                }

                Item { Layout.fillWidth: true }

                QQC2.ToolButton {
                    text: "Contexto"
                    icon.name: "globe"
                    display: QQC2.AbstractButton.TextBesideIcon
                    font: Kirigami.Theme.smallFont
                    checkable: true
                    checked: panel.includePageContext
                    onToggled: panel.includePageContext = checked
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: "Enviar contexto da aba ativa junto às perguntas"
                }
            }
        }

        Kirigami.Separator { Layout.fillWidth: true }

        // Erro de conexão/instalação (fechável)
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.smallSpacing
            type: Kirigami.MessageType.Warning
            visible: !!(panel.kepler && panel.kepler.errorText !== "")
            text: panel.kepler ? panel.kepler.errorText : ""
            actions: [
                Kirigami.Action {
                    icon.name: "dialog-close"
                    text: "Fechar aviso"
                    displayHint: Kirigami.DisplayHint.IconOnly
                    onTriggered: if (panel.kepler) panel.kepler.clearError()
                }
            ]
        }

        // Lista de mensagens (estilo transcrição limpa do KDE, sem balões genéricos)
        ListView {
            id: msgList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 0
            topMargin: 0
            bottomMargin: Kirigami.Units.smallSpacing
            model: panel.kepler ? panel.kepler.messagesModel : null
            property bool followBottom: true
            property bool _programmaticScroll: false
            readonly property int scrollReserve: msgScrollBar.visible
                                                 ? msgScrollBar.width + Kirigami.Units.smallSpacing
                                                 : Kirigami.Units.smallSpacing
            function isNearBottom() {
                const maxY = Math.max(originY, originY + contentHeight - height)
                return contentY >= maxY - 36
            }
            function pinToBottom() {
                if (!followBottom || moving || dragging || msgScrollBar.pressed) return
                const maxY = Math.max(originY, originY + contentHeight - height)
                if (Math.abs(contentY - maxY) < 1) return
                _programmaticScroll = true
                contentY = maxY
                _programmaticScroll = false
            }
            onMovementStarted: if (!_programmaticScroll) followBottom = isNearBottom()
            onMovementEnded: if (!_programmaticScroll) followBottom = isNearBottom()
            onContentYChanged: if (!_programmaticScroll) followBottom = isNearBottom()
            onContentHeightChanged: {
                if (followBottom && !moving && !dragging && !msgScrollBar.pressed) {
                    Qt.callLater(() => msgList.pinToBottom())
                }
            }
            onHeightChanged: {
                if (followBottom && !moving && !dragging && !msgScrollBar.pressed) {
                    Qt.callLater(() => msgList.pinToBottom())
                }
            }

            QQC2.RoundButton {
                z: 5
                visible: !msgList.followBottom && msgList.count > 0
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.rightMargin: msgList.scrollReserve + Kirigami.Units.smallSpacing
                anchors.bottomMargin: Kirigami.Units.smallSpacing
                icon.name: "go-down"
                onClicked: {
                    msgList.followBottom = true
                    msgList.pinToBottom()
                }
                QQC2.ToolTip.visible: hovered
                QQC2.ToolTip.text: "Ir para o final"
            }

            QQC2.ScrollBar.vertical: QQC2.ScrollBar {
                id: msgScrollBar
                policy: QQC2.ScrollBar.AsNeeded
                onPressedChanged: if (!pressed) msgList.followBottom = msgList.isNearBottom()
            }

            Item {
                id: emptyChatState
                anchors.fill: parent
                visible: msgList.count === 0

                property int suggestionPage: 0
                readonly property int pageSize: 4
                readonly property var suggestionPool: [
                    // Página 1: Página atual
                    { icon: "document-edit", title: "Resumir esta página", prompt: "Resuma os pontos principais desta página de forma clara e objetiva." },
                    { icon: "link", title: "Listar links desta página", prompt: "Liste os principais links disponíveis nesta página." },
                    { icon: "help-contextual", title: "Explicar o que está aberto", prompt: "Explique de forma simples o conteúdo desta aba." },
                    { icon: "languages", title: "Traduzir e resumir em PT-BR", prompt: "Traduza os pontos principais desta página para português do Brasil." },
                    // Página 2: Pesquisa e comparação
                    { icon: "edit-find", title: "Pesquisar notícias de tecnologia", prompt: "Pesquise na web as principais notícias de tecnologia de hoje." },
                    { icon: "view-list-details", title: "Extrair prós e contras", prompt: "Analise esta página e liste os principais prós, contras e pontos de atenção." },
                    { icon: "view-statistics", title: "Comparar opções desta página", prompt: "Compare os itens, planos ou preços apresentados nesta página em uma lista objetiva." },
                    { icon: "checkmark", title: "Criar checklist de ações", prompt: "Transforme as instruções desta página em uma lista prática de passos." },
                    // Página 3: Produtividade e mídia
                    { icon: "code-context", title: "Explicar código ou documentação", prompt: "Explique de forma didática o código ou a documentação técnica aberta nesta aba." },
                    { icon: "media-playback-start", title: "Buscar vídeo ou música no YouTube", prompt: "Pesquise uma playlist de música lo-fi instrumental no YouTube." },
                    { icon: "weather-clear", title: "Consultar previsão do tempo", prompt: "Pesquise a previsão do tempo para hoje." },
                    { icon: "bookmarks", title: "Sugerir leituras relacionadas", prompt: "Com base no assunto desta aba, sugira temas e fontes confiáveis para aprofundar." }
                ]
                readonly property int totalPages: Math.max(1, Math.ceil(suggestionPool.length / pageSize))
                readonly property var currentSuggestions: {
                    const start = (suggestionPage % totalPages) * pageSize
                    return suggestionPool.slice(start, start + pageSize)
                }

                HoverHandler { id: starterHover }

                Timer {
                    interval: 12000
                    repeat: true
                    running: emptyChatState.visible && panel.shown && !starterHover.hovered
                    onTriggered: emptyChatState.suggestionPage = (emptyChatState.suggestionPage + 1) % emptyChatState.totalPages
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 20)
                    spacing: Kirigami.Units.largeSpacing

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing

                        Kirigami.Icon {
                            Layout.alignment: Qt.AlignHCenter
                            source: Qt.resolvedUrl("../icons/kepler.svg")
                            color: Kirigami.Theme.highlightColor
                            isMask: true
                            implicitWidth: Kirigami.Units.iconSizes.large
                            implicitHeight: implicitWidth
                        }
                        QQC2.Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Kepler"
                            font.pointSize: Kirigami.Theme.defaultFont.pointSize + 2
                            font.bold: true
                        }
                        QQC2.Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            color: panel.mutedText
                            font: Kirigami.Theme.smallFont
                            text: "Escolha uma sugestão, digite sua pergunta ou use o microfone."
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing

                        Repeater {
                            model: emptyChatState.currentSuggestions
                            delegate: Rectangle {
                                id: starterCard
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: starterRow.implicitHeight + Kirigami.Units.smallSpacing * 2.2
                                radius: StyleTokens.radiusSmall
                                color: starterMouse.containsMouse
                                       ? Kirigami.Theme.hoverColor
                                       : panel.subtleFill
                                border.width: 1
                                border.color: starterMouse.containsMouse
                                              ? Qt.alpha(Kirigami.Theme.highlightColor, 0.55)
                                              : panel.lineColor

                                RowLayout {
                                    id: starterRow
                                    anchors.fill: parent
                                    anchors.leftMargin: Kirigami.Units.smallSpacing * 1.4
                                    anchors.rightMargin: Kirigami.Units.smallSpacing * 1.4
                                    spacing: Kirigami.Units.smallSpacing

                                    Kirigami.Icon {
                                        source: starterCard.modelData.icon
                                        implicitWidth: 16
                                        implicitHeight: 16
                                        color: starterMouse.containsMouse
                                               ? Kirigami.Theme.highlightColor
                                               : panel.mutedText
                                    }
                                    QQC2.Label {
                                        Layout.fillWidth: true
                                        text: starterCard.modelData.title
                                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                                        elide: Text.ElideRight
                                        textFormat: Text.PlainText
                                    }
                                    Kirigami.Icon {
                                        source: "arrow-right"
                                        implicitWidth: 12
                                        implicitHeight: 12
                                        opacity: starterMouse.containsMouse ? 0.9 : 0.35
                                    }
                                }

                                MouseArea {
                                    id: starterMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    enabled: !!(panel.kepler && panel.kepler.available)
                                    onClicked: panel.dispatchMessage(starterCard.modelData.prompt)
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: StyleTokens.tightSpacing
                            QQC2.Label {
                                text: "Sugestões " + (emptyChatState.suggestionPage + 1) + "/" + emptyChatState.totalPages
                                font: Kirigami.Theme.smallFont
                                color: panel.mutedText
                            }
                            Item { Layout.fillWidth: true }
                            QQC2.ToolButton {
                                flat: true
                                icon.name: "view-refresh"
                                text: "Mais ideias"
                                display: QQC2.AbstractButton.TextBesideIcon
                                font: Kirigami.Theme.smallFont
                                onClicked: emptyChatState.suggestionPage = (emptyChatState.suggestionPage + 1) % emptyChatState.totalPages
                                QQC2.ToolTip.text: "Mostrar outras sugestões"
                                QQC2.ToolTip.visible: hovered
                                QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                            }
                        }
                    }
                }
            }

            delegate: Item {
                id: rowItem
                required property int index
                required property string msgKind
                required property string msgText
                required property string msgDetail
                required property bool msgOk
                required property var msgItems
                width: msgList.width
                implicitHeight: rowCol.implicitHeight

                ColumnLayout {
                    id: rowCol
                    width: parent.width
                    spacing: 0

                    // Separador sutil entre turnos (exceto antes de linhas de log de ferramenta)
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        visible: rowItem.index > 0 && rowItem.msgKind !== "tool"
                        color: panel.lineColor
                        opacity: 0.7
                    }

                    // ── Mensagem do usuário: faixa limpa com marcador lateral de destaque
                    Rectangle {
                        id: userEntry
                        visible: rowItem.msgKind === "user"
                        Layout.fillWidth: true
                        implicitHeight: userCol.implicitHeight + Kirigami.Units.largeSpacing * 1.2
                        color: Qt.alpha(Kirigami.Theme.highlightColor, 0.055)

                        HoverHandler { id: userHover }

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: 3
                            color: Kirigami.Theme.highlightColor
                        }

                        ColumnLayout {
                            id: userCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: Kirigami.Units.largeSpacing + 2
                            anchors.rightMargin: Kirigami.Units.largeSpacing + msgList.scrollReserve
                            spacing: 2

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Kirigami.Units.smallSpacing
                                QQC2.Label {
                                    text: "Você"
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    font.weight: Font.DemiBold
                                    color: Kirigami.Theme.highlightColor
                                    textFormat: Text.PlainText
                                }
                                Item { Layout.fillWidth: true }
                                QQC2.ToolButton {
                                    id: userCopyBtn
                                    property bool copied: false
                                    opacity: (userHover.hovered || copied) ? 0.85 : 0.0
                                    Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
                                    implicitWidth: 20
                                    implicitHeight: 20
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

                            QQC2.Label {
                                Layout.fillWidth: true
                                text: rowItem.msgText
                                wrapMode: Text.Wrap
                                textFormat: Text.PlainText
                                color: Kirigami.Theme.textColor
                            }
                        }
                    }

                    // ── Resposta do assistente: diretamente sobre a superfície View do tema
                    Item {
                        visible: rowItem.msgKind === "assistant"
                        Layout.fillWidth: true
                        implicitHeight: assistCol.implicitHeight + Kirigami.Units.largeSpacing * 1.4

                        HoverHandler { id: assistHover }

                        ColumnLayout {
                            id: assistCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: Kirigami.Units.largeSpacing + 2
                            anchors.rightMargin: Kirigami.Units.largeSpacing + msgList.scrollReserve
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 5

                                Kirigami.Icon {
                                    source: Qt.resolvedUrl("../icons/kepler.svg")
                                    color: Kirigami.Theme.textColor
                                    isMask: true
                                    opacity: 0.72
                                    implicitWidth: 13
                                    implicitHeight: 13
                                }
                                QQC2.Label {
                                    text: "Kepler"
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    font.weight: Font.DemiBold
                                    opacity: 0.85
                                    textFormat: Text.PlainText
                                }
                                QQC2.Label {
                                    visible: rowItem.msgDetail !== ""
                                    Layout.fillWidth: true
                                    text: "· " + rowItem.msgDetail
                                    color: panel.mutedText
                                    font: Kirigami.Theme.smallFont
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                }
                            }

                            TextEdit {
                                id: assistEdit
                                Layout.fillWidth: true
                                readOnly: true
                                selectByMouse: true
                                wrapMode: Text.Wrap
                                color: Kirigami.Theme.textColor
                                font: Kirigami.Theme.defaultFont
                                selectionColor: Kirigami.Theme.highlightColor
                                selectedTextColor: Kirigami.Theme.highlightedTextColor
                                text: panel.formatAssistantRichText(rowItem.msgText)
                                textFormat: TextEdit.RichText
                                onHoveredLinkChanged: panel.requestHoverPreview(hoveredLink)
                                onLinkActivated: (link) => { if (panel.isSafeChatUrl(link)) panel.openUrl(link, true) }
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

                            // Ações discretas da resposta
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.topMargin: 2
                                spacing: 2
                                property var msgUrls: panel.extractUrls(rowItem.msgText)

                                QQC2.ToolButton {
                                    id: assistCopyBtn
                                    property bool copied: false
                                    opacity: (assistHover.hovered || hovered || copied) ? 1.0 : 0.65
                                    padding: 2
                                    leftPadding: 4
                                    rightPadding: 6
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
                                    opacity: (assistHover.hovered || hovered) ? 1.0 : 0.65
                                    padding: 2
                                    leftPadding: 4
                                    rightPadding: 6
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

                    // ── Execução de ferramenta: linha compacta de log nativo
                    Item {
                        visible: rowItem.msgKind === "tool"
                        Layout.fillWidth: true
                        implicitHeight: toolCol.implicitHeight + Kirigami.Units.smallSpacing * 1.6

                        Rectangle {
                            anchors.left: parent.left
                            anchors.leftMargin: Kirigami.Units.largeSpacing + 2
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.topMargin: 2
                            anchors.bottomMargin: 2
                            width: 2
                            color: rowItem.msgOk ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.negativeTextColor
                            opacity: 0.55
                        }

                        ColumnLayout {
                            id: toolCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: Kirigami.Units.largeSpacing + 12
                            anchors.rightMargin: Kirigami.Units.largeSpacing + msgList.scrollReserve
                            spacing: Kirigami.Units.smallSpacing

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 5
                                Kirigami.Icon {
                                    source: rowItem.msgOk ? "emblem-success" : "dialog-error"
                                    fallback: rowItem.msgOk ? "checkmark" : "dialog-error"
                                    implicitWidth: 14
                                    implicitHeight: 14
                                }
                                QQC2.Label {
                                    Layout.fillWidth: true
                                    text: rowItem.msgText + (rowItem.msgDetail !== "" ? " · " + rowItem.msgDetail : "")
                                    font: Kirigami.Theme.smallFont
                                    color: rowItem.msgOk ? panel.mutedText : Kirigami.Theme.negativeTextColor
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                }
                            }

                            Rectangle {
                                readonly property string imgPath: (rowItem.msgItems && rowItem.msgItems.length > 0 && rowItem.msgItems[0].image)
                                                                  ? String(rowItem.msgItems[0].image) : ""
                                visible: imgPath !== ""
                                Layout.alignment: Qt.AlignHCenter
                                Layout.topMargin: Kirigami.Units.smallSpacing
                                implicitWidth: 196
                                implicitHeight: 196
                                radius: Kirigami.Units.cornerRadius
                                color: "#ffffff"
                                border.width: 1
                                border.color: panel.lineColor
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

                    // ── Resultados de pesquisa: lista agrupada nativa (estilo KRunner/Dolphin)
                    Item {
                        visible: rowItem.msgKind === "search"
                        Layout.fillWidth: true
                        implicitHeight: searchCol.implicitHeight + Kirigami.Units.largeSpacing * 1.2

                        ColumnLayout {
                            id: searchCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: Kirigami.Units.largeSpacing + 2
                            anchors.rightMargin: Kirigami.Units.largeSpacing + msgList.scrollReserve
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 5
                                Kirigami.Icon {
                                    source: "search"
                                    implicitWidth: 13
                                    implicitHeight: 13
                                    opacity: 0.7
                                }
                                QQC2.Label {
                                    Layout.fillWidth: true
                                    text: "Resultados: " + rowItem.msgText
                                    font: Kirigami.Theme.smallFont
                                    color: panel.mutedText
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: resListCol.implicitHeight
                                radius: Kirigami.Units.cornerRadius
                                color: Kirigami.Theme.backgroundColor
                                border.width: 1
                                border.color: panel.lineColor
                                clip: true

                                ColumnLayout {
                                    id: resListCol
                                    width: parent.width
                                    spacing: 0

                                    Repeater {
                                        model: rowItem.msgItems || []
                                        delegate: ColumnLayout {
                                            id: resRowWrap
                                            required property int index
                                            required property var modelData
                                            Layout.fillWidth: true
                                            spacing: 0

                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: 1
                                                visible: resRowWrap.index > 0
                                                color: panel.lineColor
                                                opacity: 0.7
                                            }

                                            QQC2.ItemDelegate {
                                                id: resItem
                                                Layout.fillWidth: true
                                                leftPadding: Kirigami.Units.smallSpacing + 2
                                                rightPadding: Kirigami.Units.smallSpacing
                                                topPadding: Kirigami.Units.smallSpacing
                                                bottomPadding: Kirigami.Units.smallSpacing
                                                onHoveredChanged: {
                                                    if (hovered && resRowWrap.modelData.url) panel.requestHoverPreview(resRowWrap.modelData.url)
                                                    else if (!hovered && panel.hoveredPreviewUrl === resRowWrap.modelData.url) panel.requestHoverPreview("")
                                                }
                                                onClicked: if (resRowWrap.modelData.url) panel.openUrl(resRowWrap.modelData.url, true)
                                                background: Rectangle {
                                                    color: resItem.hovered ? Qt.alpha(Kirigami.Theme.highlightColor, 0.12) : "transparent"
                                                }
                                                contentItem: ColumnLayout {
                                                    spacing: 1
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        QQC2.Label {
                                                            Layout.fillWidth: true
                                                            text: resRowWrap.modelData.title || resRowWrap.modelData.url || ""
                                                            font.weight: Font.DemiBold
                                                            color: Kirigami.Theme.linkColor
                                                            elide: Text.ElideRight
                                                            textFormat: Text.PlainText
                                                        }
                                                        QQC2.ToolButton {
                                                            visible: !!(resRowWrap.modelData.url)
                                                            implicitWidth: 20
                                                            implicitHeight: 20
                                                            padding: 2
                                                            opacity: resItem.hovered || hovered ? 1.0 : 0.45
                                                            icon.name: "globe"
                                                            onClicked: panel.openUrl(resRowWrap.modelData.url, false)
                                                            QQC2.ToolTip.visible: hovered
                                                            QQC2.ToolTip.text: "Abrir nesta aba"
                                                        }
                                                        QQC2.ToolButton {
                                                            visible: !!(resRowWrap.modelData.url)
                                                            implicitWidth: 20
                                                            implicitHeight: 20
                                                            padding: 2
                                                            opacity: resItem.hovered || hovered ? 1.0 : 0.45
                                                            icon.name: "edit-copy"
                                                            onClicked: panel.copyToClipboard(resRowWrap.modelData.url)
                                                            QQC2.ToolTip.visible: hovered
                                                            QQC2.ToolTip.text: "Copiar link"
                                                        }
                                                    }
                                                    QQC2.Label {
                                                        visible: panel.extractDomain(resRowWrap.modelData.url) !== ""
                                                        Layout.fillWidth: true
                                                        text: panel.extractDomain(resRowWrap.modelData.url)
                                                        font.pointSize: Math.max(7, Kirigami.Theme.smallFont.pointSize - 1)
                                                        color: panel.mutedText
                                                        elide: Text.ElideRight
                                                        textFormat: Text.PlainText
                                                    }
                                                    QQC2.Label {
                                                        visible: (resRowWrap.modelData.snippet || "") !== ""
                                                        Layout.fillWidth: true
                                                        text: resRowWrap.modelData.snippet || ""
                                                        font: Kirigami.Theme.smallFont
                                                        opacity: 0.8
                                                        wrapMode: Text.Wrap
                                                        maximumLineCount: 2
                                                        elide: Text.ElideRight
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

                    // ── Aviso e opções de recuperação (InlineMessage nativo do Kirigami)
                    Item {
                        visible: rowItem.msgKind === "notice"
                        Layout.fillWidth: true
                        implicitHeight: noticeCol.implicitHeight + Kirigami.Units.largeSpacing

                        ColumnLayout {
                            id: noticeCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: Kirigami.Units.largeSpacing
                            anchors.rightMargin: Kirigami.Units.largeSpacing + msgList.scrollReserve - Kirigami.Units.smallSpacing
                            spacing: Kirigami.Units.smallSpacing

                            Kirigami.InlineMessage {
                                Layout.fillWidth: true
                                type: rowItem.msgDetail === "warn" ? Kirigami.MessageType.Warning
                                      : rowItem.msgDetail === "error" ? Kirigami.MessageType.Error
                                      : rowItem.msgDetail === "ok" ? Kirigami.MessageType.Positive
                                      : Kirigami.MessageType.Information
                                visible: rowItem.msgKind === "notice"
                                text: rowItem.msgText
                                actions: [
                                    Kirigami.Action {
                                        icon.name: "dialog-close"
                                        text: "Fechar notificação"
                                        displayHint: Kirigami.DisplayHint.IconOnly
                                        onTriggered: if (panel.kepler) panel.kepler.dismissMessage(rowItem.index)
                                    }
                                ]
                            }

                            Rectangle {
                                visible: rowItem.msgKind === "notice" && (rowItem.msgItems || []).length > 0
                                Layout.fillWidth: true
                                implicitHeight: fbListCol.implicitHeight
                                radius: Kirigami.Units.cornerRadius
                                color: Kirigami.Theme.backgroundColor
                                border.width: 1
                                border.color: panel.lineColor
                                clip: true

                                ColumnLayout {
                                    id: fbListCol
                                    width: parent.width
                                    spacing: 0

                                    Repeater {
                                        model: rowItem.msgKind === "notice" ? (rowItem.msgItems || []) : []
                                        delegate: ColumnLayout {
                                            id: fbWrap
                                            required property int index
                                            required property var modelData
                                            Layout.fillWidth: true
                                            spacing: 0

                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: 1
                                                visible: fbWrap.index > 0
                                                color: panel.lineColor
                                                opacity: 0.7
                                            }

                                            QQC2.ItemDelegate {
                                                id: fbOpt
                                                readonly property bool isBest: !!(fbWrap.modelData.recommended || fbWrap.modelData.is_default)
                                                readonly property color badgeColor: fbWrap.modelData.recommended && !fbWrap.modelData.is_default
                                                                                   ? Kirigami.Theme.positiveTextColor
                                                                                   : Kirigami.Theme.highlightColor
                                                Layout.fillWidth: true
                                                padding: Kirigami.Units.smallSpacing
                                                onClicked: {
                                                    if (!panel.kepler) return
                                                    if (fbWrap.modelData.provider === "local") {
                                                        const localMod = fbWrap.modelData.model || ((panel.kepler.models || []).length ? panel.kepler.models[0].name : "")
                                                        panel.kepler.switchFallbackModel("local", localMod)
                                                    } else if (fbWrap.modelData.provider) {
                                                        panel.kepler.switchFallbackModel(fbWrap.modelData.provider, fbWrap.modelData.model || "")
                                                    }
                                                }
                                                background: Rectangle {
                                                    color: fbOpt.hovered
                                                           ? Qt.alpha(fbOpt.badgeColor, 0.14)
                                                           : fbOpt.isBest
                                                             ? Qt.alpha(fbOpt.badgeColor, 0.05)
                                                             : "transparent"
                                                }
                                                contentItem: ColumnLayout {
                                                    spacing: 1
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 6
                                                        QQC2.Label {
                                                            Layout.fillWidth: true
                                                            text: fbWrap.modelData.label || ""
                                                            font.weight: fbOpt.isBest ? Font.DemiBold : Font.Normal
                                                            font.pointSize: Kirigami.Theme.smallFont.pointSize
                                                            elide: Text.ElideRight
                                                            textFormat: Text.PlainText
                                                        }
                                                        Rectangle {
                                                            visible: (fbWrap.modelData.badge || "") !== ""
                                                            radius: 2
                                                            color: Qt.alpha(fbOpt.badgeColor, 0.14)
                                                            border.width: 1
                                                            border.color: Qt.alpha(fbOpt.badgeColor, 0.4)
                                                            implicitWidth: badgeLbl.implicitWidth + 8
                                                            implicitHeight: badgeLbl.implicitHeight + 2
                                                            QQC2.Label {
                                                                id: badgeLbl
                                                                anchors.centerIn: parent
                                                                text: fbWrap.modelData.badge || ""
                                                                color: fbOpt.badgeColor
                                                                font.weight: Font.DemiBold
                                                                font.pointSize: Math.max(7, Kirigami.Theme.smallFont.pointSize - 1)
                                                                textFormat: Text.PlainText
                                                            }
                                                        }
                                                    }
                                                    QQC2.Label {
                                                        visible: (fbWrap.modelData.reason || "") !== ""
                                                        Layout.fillWidth: true
                                                        text: fbWrap.modelData.reason || ""
                                                        font.pointSize: Math.max(7, Kirigami.Theme.smallFont.pointSize - 1)
                                                        color: panel.mutedText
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
                }
            }
        }

        // Pedido de autorização interativa (InlineMessage nativo do Kirigami)
        Kirigami.InlineMessage {
            visible: !!(panel.kepler && panel.kepler.pendingAsk && panel.kepler.pendingAsk.id > 0)
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.smallSpacing
            type: Kirigami.MessageType.Warning
            text: {
                if (!panel.kepler || !panel.kepler.pendingAsk) return ""
                const lbl = panel.kepler.pendingAsk.label || ""
                const det = panel.kepler.pendingAsk.detail || ""
                return det ? ("<b>" + panel.escapeHtml(lbl) + "</b><br>" + panel.escapeHtml(det)) : panel.escapeHtml(lbl)
            }
            actions: [
                Kirigami.Action {
                    text: "Autorizar"
                    icon.name: "dialog-ok-apply"
                    onTriggered: if (panel.kepler && panel.kepler.pendingAsk) panel.kepler.answerConfirm(panel.kepler.pendingAsk.id, true)
                },
                Kirigami.Action {
                    text: "Negar"
                    icon.name: "dialog-cancel"
                    onTriggered: if (panel.kepler && panel.kepler.pendingAsk) panel.kepler.answerConfirm(panel.kepler.pendingAsk.id, false)
                }
            ]
        }

        // Fluxo visual de etapas (linha vertical conectando checks da primeira à última etapa)
        Rectangle {
            id: progressFlowCard
            property bool expanded: true
            readonly property var steps: panel.kepler && panel.kepler.progressSteps ? panel.kepler.progressSteps : []
            readonly property bool hasAction: !!(panel.kepler && panel.kepler.progressHasAction)
            readonly property int doneCount: steps.filter(s => s.state === "done").length
            readonly property bool isWorking: !!(panel.kepler && (panel.kepler.busy || panel.kepler.statusActivity === "working"))
            readonly property bool wasCancelled: !!(panel.kepler && panel.kepler.progressCancelled)
            readonly property bool allDone: steps.length > 0 && !isWorking && steps.every(s => s.state === "done" || s.state === "error")
            // Só mostra as etapas depois que o assistente realmente começou a agir (não antes de nada)
            visible: hasAction && steps.length > 0
            Layout.fillWidth: true
            implicitHeight: flowCol.implicitHeight + Kirigami.Units.smallSpacing * 1.5
            Kirigami.Theme.colorSet: Kirigami.Theme.View
            Kirigami.Theme.inherit: false
            color: panel.subtleFill

            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 1
                color: panel.lineColor
            }

            ColumnLayout {
                id: flowCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: Kirigami.Units.largeSpacing
                anchors.rightMargin: Kirigami.Units.smallSpacing
                anchors.topMargin: 6
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    Kirigami.Icon {
                        source: progressFlowCard.wasCancelled
                                ? "process-stop"
                                : (progressFlowCard.allDone ? "emblem-checked" : "process-working")
                        implicitWidth: 14
                        implicitHeight: 14
                        color: progressFlowCard.wasCancelled
                               ? Kirigami.Theme.neutralTextColor
                               : (progressFlowCard.allDone ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.highlightColor)
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        text: progressFlowCard.wasCancelled
                              ? ("Interrompido por você · " + progressFlowCard.doneCount + "/" + progressFlowCard.steps.length + " etapas")
                              : progressFlowCard.allDone
                                ? ("Concluído · " + progressFlowCard.doneCount + "/" + progressFlowCard.steps.length + " etapas")
                                : ("Progresso · " + progressFlowCard.doneCount + "/" + progressFlowCard.steps.length + " etapas")
                        font.weight: Font.DemiBold
                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                        color: progressFlowCard.wasCancelled
                               ? Kirigami.Theme.neutralTextColor
                               : (progressFlowCard.allDone ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.textColor)
                    }
                    QQC2.ToolButton {
                        icon.name: progressFlowCard.expanded ? "go-down" : "go-up"
                        implicitWidth: 22
                        implicitHeight: 22
                        onClicked: progressFlowCard.expanded = !progressFlowCard.expanded
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.text: progressFlowCard.expanded ? "Recolher etapas" : "Expandir etapas"
                    }
                    QQC2.ToolButton {
                        visible: progressFlowCard.isWorking
                        icon.name: "process-stop"
                        implicitWidth: 22
                        implicitHeight: 22
                        onClicked: if (panel.kepler) panel.kepler.cancel()
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.text: "Parar"
                    }
                    QQC2.ToolButton {
                        visible: progressFlowCard.allDone
                        icon.name: "window-close"
                        implicitWidth: 22
                        implicitHeight: 22
                        onClicked: if (panel.kepler) panel.kepler.dismissProgress()
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.text: "Ocultar progresso"
                    }
                }

                Column {
                    visible: progressFlowCard.expanded
                    Layout.fillWidth: true
                    spacing: 0

                    Repeater {
                        model: progressFlowCard.steps
                        delegate: Item {
                            id: stepItem
                            required property var modelData
                            required property int index
                            readonly property bool isFirst: index === 0
                            readonly property bool isLast: index === progressFlowCard.steps.length - 1
                            readonly property string st: modelData.state || "pending"
                            readonly property color nodeColor: st === "done"
                                                               ? Kirigami.Theme.positiveTextColor
                                                               : st === "error"
                                                                 ? Kirigami.Theme.negativeTextColor
                                                                 : st === "active"
                                                                   ? Kirigami.Theme.highlightColor
                                                                   : panel.mutedText
                            width: parent ? parent.width : 0
                            height: Math.max(24, stepTextCol.implicitHeight + 6)

                            // Linha superior conectando à etapa anterior (mais fina e centralizada)
                            Rectangle {
                                visible: !stepItem.isFirst
                                x: 7.5
                                y: 0
                                width: 1
                                height: stepCircle.y
                                color: stepItem.st === "pending"
                                       ? Qt.alpha(panel.mutedText, 0.35)
                                       : Qt.alpha(stepItem.nodeColor, 0.7)
                            }
                            // Linha inferior conectando à próxima etapa (mais fina e centralizada)
                            Rectangle {
                                visible: !stepItem.isLast
                                x: 7.5
                                y: stepCircle.y + stepCircle.height
                                width: 1
                                height: Math.max(0, stepItem.height - (stepCircle.y + stepCircle.height))
                                color: stepItem.st === "done"
                                       ? Qt.alpha(Kirigami.Theme.positiveTextColor, 0.7)
                                       : Qt.alpha(panel.mutedText, 0.35)
                            }
                            // Círculo de check / estado
                            Rectangle {
                                id: stepCircle
                                x: 1
                                anchors.verticalCenter: parent.verticalCenter
                                width: 14
                                height: 14
                                radius: 7
                                color: stepItem.st === "done" || stepItem.st === "error"
                                       ? stepItem.nodeColor
                                       : (stepItem.st === "active" ? Qt.alpha(stepItem.nodeColor, 0.22) : "transparent")
                                border.width: stepItem.st === "done" || stepItem.st === "error" ? 0 : 1.2
                                border.color: stepItem.nodeColor

                                Rectangle {
                                    visible: stepItem.st === "active"
                                    anchors.centerIn: parent
                                    width: 6
                                    height: 6
                                    radius: 3
                                    color: Kirigami.Theme.highlightColor
                                    SequentialAnimation on opacity {
                                        running: stepItem.st === "active"
                                        loops: Animation.Infinite
                                        NumberAnimation { from: 1.0; to: 0.3; duration: 550; easing.type: Easing.InOutSine }
                                        NumberAnimation { from: 0.3; to: 1.0; duration: 550; easing.type: Easing.InOutSine }
                                    }
                                }
                                Text {
                                    visible: stepItem.st === "done" || stepItem.st === "error"
                                    anchors.fill: parent
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    renderType: Text.NativeRendering
                                    text: stepItem.st === "done" ? "✓" : "✕"
                                    color: "white"
                                    font.pixelSize: 9
                                    font.bold: true
                                    lineHeight: 1.0
                                }
                            }

                            Column {
                                id: stepTextCol
                                anchors.left: stepCircle.right
                                anchors.leftMargin: Kirigami.Units.smallSpacing
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 0

                                QQC2.Label {
                                    width: parent.width
                                    text: stepItem.modelData.label || ""
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    font.weight: stepItem.st === "active" ? Font.DemiBold : Font.Normal
                                    color: stepItem.st === "error"
                                           ? Kirigami.Theme.negativeTextColor
                                           : (stepItem.st === "pending" ? panel.mutedText : Kirigami.Theme.textColor)
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                }
                                QQC2.Label {
                                    visible: !!(stepItem.modelData.detail)
                                    width: parent.width
                                    text: stepItem.modelData.detail || ""
                                    font.pointSize: Math.max(7, Kirigami.Theme.smallFont.pointSize - 1)
                                    color: panel.mutedText
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                }
                            }
                        }
                    }
                }
            }
        }

        // Barra fina de status / voz nativa do KDE (sem pílulas ou equalizadores exagerados)
        Rectangle {
            id: voiceStatusBox
            readonly property bool isListening: !!(panel.kepler && panel.kepler.listening)
            readonly property bool isVoiceHearing: !!(panel.kepler && panel.kepler.statusSpeaking)
            readonly property bool isSpeakingReply: !!(panel.kepler && panel.kepler.speakingReply)
            readonly property bool isWaveMode: isListening || isSpeakingReply
            readonly property color accentColor: isSpeakingReply ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.highlightColor
            visible: !!(panel.kepler && (isListening || isSpeakingReply || panel.kepler.statusLabel !== ""))
            Layout.fillWidth: true
            implicitHeight: statusRow.implicitHeight + 8
            Kirigami.Theme.colorSet: Kirigami.Theme.Window
            Kirigami.Theme.inherit: false
            color: (isListening && isVoiceHearing) || isSpeakingReply
                   ? Qt.alpha(accentColor, 0.08)
                   : panel.subtleFill

            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 1
                color: (voiceStatusBox.isListening && voiceStatusBox.isVoiceHearing) || voiceStatusBox.isSpeakingReply
                       ? Qt.alpha(voiceStatusBox.accentColor, 0.45)
                       : panel.lineColor
            }

            RowLayout {
                id: statusRow
                anchors.fill: parent
                anchors.leftMargin: Kirigami.Units.largeSpacing
                anchors.rightMargin: Kirigami.Units.smallSpacing
                spacing: Kirigami.Units.smallSpacing

                readonly property bool isWorking: !!(panel.kepler && (panel.kepler.busy || panel.kepler.statusActivity === "working"))
                // Indicador nativo do Plasma quando processando/transcrevendo
                QQC2.BusyIndicator {
                    visible: !voiceStatusBox.isWaveMode && statusRow.isWorking
                    running: visible
                    Layout.preferredWidth: 16
                    Layout.preferredHeight: 16
                }
                // Ícone discreto de microfone quando apenas aguardando a palavra de ativação
                Kirigami.Icon {
                    visible: !voiceStatusBox.isWaveMode && !statusRow.isWorking && voiceStatusBox.visible
                    source: "audio-input-microphone"
                    implicitWidth: 14
                    implicitHeight: 14
                    color: panel.mutedText
                }

                // Medidor compacto de nível de áudio (estilo applet de som do Plasma)
                Row {
                    visible: voiceStatusBox.isWaveMode
                    spacing: 2
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredHeight: 14
                    Repeater {
                        model: 5
                        delegate: Rectangle {
                            required property int index
                            readonly property var lv: panel.kepler ? panel.kepler.levels : []
                            readonly property int amp: lv.length > 0
                                                       ? Number(lv[Math.max(0, lv.length - 5 + index)] || 0)
                                                       : 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: 2
                            radius: 1
                            color: voiceStatusBox.accentColor
                            opacity: voiceStatusBox.isVoiceHearing ? 0.9 : 0.45
                            height: voiceStatusBox.isVoiceHearing
                                    ? Math.max(3, Math.min(14, 3 + amp * 1.4))
                                    : 4
                            Behavior on height { NumberAnimation { duration: 75; easing.type: Easing.OutQuad } }
                        }
                    }
                }

                QQC2.Label {
                    Layout.fillWidth: true
                    text: {
                        if (!panel.kepler) return ""
                        if (voiceStatusBox.isListening) {
                            return voiceStatusBox.isVoiceHearing ? "Ouvindo…" : "Pode falar…"
                        }
                        if (voiceStatusBox.isSpeakingReply) return "Falando resposta…"
                        return panel.kepler.statusLabel || ""
                    }
                    font: Kirigami.Theme.smallFont
                    color: voiceStatusBox.isWaveMode ? Kirigami.Theme.textColor : panel.mutedText
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                }

                QQC2.ToolButton {
                    visible: voiceStatusBox.isListening && voiceStatusBox.isVoiceHearing
                    padding: 2
                    leftPadding: 6
                    rightPadding: 6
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
                    padding: 2
                    leftPadding: 6
                    rightPadding: 6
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

        // Área de entrada com superfície Window (padrão KMail / NeoChat / Kate)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: composerRow.implicitHeight + Kirigami.Units.smallSpacing * 2
            Kirigami.Theme.colorSet: Kirigami.Theme.Window
            Kirigami.Theme.inherit: false
            color: Kirigami.Theme.backgroundColor

            RowLayout {
                id: composerRow
                anchors.fill: parent
                anchors.leftMargin: Kirigami.Units.smallSpacing + 2
                anchors.rightMargin: Kirigami.Units.smallSpacing + 2
                anchors.topMargin: Kirigami.Units.smallSpacing
                anchors.bottomMargin: Kirigami.Units.smallSpacing
                spacing: Kirigami.Units.smallSpacing

                Rectangle {
                    id: inputBox
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignBottom
                    readonly property int minInputHeight: Math.max(micBtn.implicitHeight, 34)
                    implicitHeight: Math.min(Kirigami.Units.gridUnit * 6, Math.max(inputScroll.implicitHeight + 2, minInputHeight))
                    radius: Kirigami.Units.cornerRadius
                    color: Kirigami.Theme.backgroundColor
                    Kirigami.Theme.colorSet: Kirigami.Theme.View
                    Kirigami.Theme.inherit: false
                    border.width: 1
                    border.color: inputField.activeFocus ? Kirigami.Theme.highlightColor : panel.lineColor
                    clip: true

                    QQC2.ScrollView {
                        id: inputScroll
                        anchors.fill: parent
                        anchors.margins: 1
                        QQC2.TextArea {
                            id: inputField
                            placeholderText: "Pergunte ou peça uma pesquisa…"
                            wrapMode: TextEdit.Wrap
                            verticalAlignment: inputField.lineCount <= 1 ? TextEdit.AlignVCenter : TextEdit.AlignTop
                            background: null
                            leftPadding: Kirigami.Units.smallSpacing + 4
                            rightPadding: Kirigami.Units.smallSpacing + 4
                            topPadding: 6
                            bottomPadding: 6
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
                }

                QQC2.ToolButton {
                    id: micBtn
                    Layout.alignment: Qt.AlignBottom
                    Layout.preferredWidth: inputBox.minInputHeight
                    Layout.preferredHeight: inputBox.minInputHeight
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
                    id: sendBtn
                    readonly property bool showCancelBusy: !!(panel.kepler && (panel.kepler.busy || panel.kepler.statusActivity === "working") && !panel.kepler.listening && !panel.kepler.speakingReply)
                    Layout.alignment: Qt.AlignBottom
                    Layout.preferredWidth: inputBox.minInputHeight
                    Layout.preferredHeight: inputBox.minInputHeight
                    icon.name: showCancelBusy ? "process-stop" : "document-send"
                    highlighted: !showCancelBusy && inputField.text.trim() !== ""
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

    // Prévia flutuante de link sob o mouse (não empurra nem faz a conversa pular)
    Rectangle {
        visible: panel.hoveredPreviewUrl !== ""
        z: 20
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: Kirigami.Units.smallSpacing
        anchors.rightMargin: Kirigami.Units.smallSpacing
        anchors.bottomMargin: Kirigami.Units.gridUnit * 3.4
        implicitHeight: previewRow.implicitHeight + Kirigami.Units.smallSpacing * 1.6
        radius: Kirigami.Units.cornerRadius
        Kirigami.Theme.colorSet: Kirigami.Theme.View
        Kirigami.Theme.inherit: false
        color: Kirigami.Theme.backgroundColor
        border.width: 1
        border.color: panel.lineColor

        RowLayout {
            id: previewRow
            anchors.fill: parent
            anchors.leftMargin: Kirigami.Units.smallSpacing * 1.4
            anchors.rightMargin: Kirigami.Units.smallSpacing * 1.4
            anchors.topMargin: 5
            anchors.bottomMargin: 5
            spacing: Kirigami.Units.smallSpacing

            Image {
                visible: !!(panel.previewCard && panel.previewCard.favicon)
                source: panel.previewCard && panel.previewCard.favicon ? panel.previewCard.favicon : ""
                Layout.preferredWidth: 16
                Layout.preferredHeight: 16
                fillMode: Image.PreserveAspectFit
            }
            Kirigami.Icon {
                visible: !(panel.previewCard && panel.previewCard.favicon)
                source: "globe"
                implicitWidth: 14
                implicitHeight: 14
                opacity: 0.7
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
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
                    color: panel.mutedText
                    maximumLineCount: 1
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                }
            }
        }
    }
}
