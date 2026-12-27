// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "Text.js" as T
import "Zoom.js" as Zoom

// Barra de endereço: autocompletar em linha pelo histórico, sugestões,
// modo de busca (Ctrl+K), palavras-chave de buscador ("yt gatos") e senhas.
QQC2.TextField {
    id: field

    property var store
    property var passwords
    property var adblock
    property var permissions
    property var security
    property var tab
    readonly property var view: tab ? tab.view : null

    property bool searchMode: false
    property string searchEngine: ""
    property var suggestions: []
    property int lastLength: 0

    // Sugestões do buscador em uso (pedidas com uma pequena espera; nunca em abas anônimas)
    property string remoteEngine: ""
    property string remoteQuery: ""
    property var remote: []            // sugestões recebidas para remoteQuery
    property string remoteFor: ""
    property string typed: ""          // o que você digitou (sem o pedaço completado pelo histórico)

    readonly property var engineInfo: store.engineRevision, store.engine(searchEngine)
    readonly property string scheme: view ? view.url.toString().split(":")[0] : ""
    // Estado da conexão para o cadeado: "secure", "insecure" (HTTP) ou "overridden" (certificado aceito à força)
    readonly property string connection: !tab || tab.isBlank ? ""
        : scheme === "https" ? (tab.certOverridden ? "overridden" : "secure")
        : scheme === "http" ? "insecure" : ""
    readonly property bool hasLogins: passwords.entryCount, (tab !== null && !tab.isBlank && passwords.hasFor(tab.origin))

    signal navigateRequested(string url, bool newTab)
    signal manageEnginesRequested()
    signal managePasswordsRequested()
    signal fillRequested(string user)
    signal unlockPasswordsRequested()
    signal sitePermissionsRequested(string origin)
    signal escaped()
    signal zoomInRequested()
    signal zoomOutRequested()
    signal zoomResetRequested()

    placeholderText: searchMode ? "Pesquisar com " + (engineInfo.name || "")
                                : "Pesquisar ou digitar endereço"
    leftPadding: leading.width + Kirigami.Units.largeSpacing + Kirigami.Units.smallSpacing
    rightPadding: trailing.width + Kirigami.Units.largeSpacing
    inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoPredictiveText

    // ---------------------------------------------------------- lógica
    function sync() {
        if (!activeFocus) reset()
    }

    function reset() {
        searchMode = false
        popup.close()
        text = tab && !tab.isBlank ? T.displayUrl(view.url.toString()) : ""
        lastLength = text.length
    }

    function showSiteInfo() {
        if (connection !== "") siteInfo.show()
    }

    function focusAddress() {
        searchMode = false
        forceActiveFocus()
        selectAll()
    }

    function startSearch(engineId) {
        searchMode = true
        searchEngine = engineId || ""
        text = ""
        lastLength = 0
        suggestions = []
        popup.close()
        forceActiveFocus()
    }

    function accept(newTab) {
        const row = list.currentIndex >= 0 ? suggestions[list.currentIndex] : null
        let url = ""
        if (row) url = row.url
        else if (searchMode) url = text.trim() ? store.searchUrl(text, searchEngine) : ""
        else url = text.trim() ? store.fixUrl(text) : ""
        if (!url) return
        popup.close()
        searchMode = false
        navigateRequested(url, newTab)
    }

    // Buscador e termo cujas sugestões interessam para o texto digitado ("" = nenhum)
    function remoteTarget(t) {
        if (searchMode) return { engine: searchEngine, query: t }
        const kw = store.keywordEngine(t)
        if (kw.engine) return { engine: kw.engine, query: kw.query }
        if (store.looksLikeUrl(t)) return { engine: "", query: "" }
        return { engine: store.defaultEngine, query: t }
    }

    function buildRows(t) {
        const rows = []
        const target = remoteTarget(t)
        if (searchMode) {
            rows.push({ title: t, subtitle: "Pesquisar com " + engineInfo.name,
                        url: store.searchUrl(t, searchEngine), icon: "search" })
        } else {
            const kw = store.keywordEngine(t)
            if (kw.engine)
                rows.push({ title: kw.query, subtitle: "Pesquisar com " + kw.name, url: store.fixUrl(t), icon: "search" })
            else if (store.looksLikeUrl(t))
                rows.push({ title: t, subtitle: "Abrir endereço", url: store.fixUrl(t), icon: "globe" })
            else
                rows.push({ title: t, subtitle: "Pesquisar com " + store.engine("").name,
                            url: store.searchUrl(t, ""), icon: "search" })
        }
        // Sugestões do buscador: as do termo exato ou, até chegarem, as do termo anterior que ainda servem
        if (target.query && target.engine === remoteEngine) {
            const q = target.query.toLowerCase()
            const usable = remoteFor.toLowerCase() === q ? remote
                         : remote.filter(s => s.toLowerCase().startsWith(q))
            const name = store.engine(target.engine).name || ""
            for (const s of usable.filter(s => s.toLowerCase() !== q).slice(0, 4))
                rows.push({ title: s, subtitle: "Pesquisar com " + name, url: store.searchUrl(s, target.engine), icon: "search" })
        }
        if (!searchMode)
            for (const s of store.suggest(t))
                rows.push({ title: s.title, subtitle: s.url, url: s.url, favicon: s.icon,
                            icon: s.bookmarked ? "starred-symbolic" : "view-history" })
        return rows
    }

    function showRows(rows) {
        suggestions = rows
        list.currentIndex = -1
        if (rows.length > 0) popup.open(); else popup.close()
    }

    function updateSuggestions(query) {
        const t = query.trim()
        typed = t
        if (!t) {
            suggestions = []
            popup.close()
            remoteTimer.stop()
            return
        }
        const target = remoteTarget(t)
        if (target.engine !== remoteEngine) { remote = []; remoteFor = "" }
        remoteEngine = target.engine
        remoteQuery = target.query
        if (target.query && store.searchSuggestions && !(tab && tab.incognito) && store.hasSuggestions(target.engine))
            remoteTimer.restart()
        else
            remoteTimer.stop()
        showRows(buildRows(t))
    }

    Timer {
        id: remoteTimer
        interval: 150
        onTriggered: field.store.requestSuggestions(field.remoteEngine, field.remoteQuery)
    }
    Connections {
        target: field.store
        function onSuggestionsReady(engine, query, items) {
            if (engine !== field.remoteEngine || query !== field.remoteQuery || !field.activeFocus) return
            field.remote = items
            field.remoteFor = query
            // Não reorganiza a lista enquanto você escolhe com as setas
            if (list.currentIndex < 0 && field.typed) field.showRows(field.buildRows(field.typed))
        }
    }

    onTextEdited: {
        const typed = text
        // "yt " + espaço (ou "yt gatos" colado) → modo de busca do YouTube, com o selo dele
        const kw = searchMode ? null : /^(\S+) (.*)$/.exec(typed)
        if (kw && store.isKeyword(kw[1])) {
            const e = store.engines.find(x => x.keyword === kw[1])
            startSearch(e.id)
            if (kw[2]) {
                text = kw[2]
                lastLength = text.length
                updateSuggestions(text)
            }
            return
        }
        const growing = typed.length > lastLength && cursorPosition === typed.length
        lastLength = typed.length
        if (growing && !searchMode && !/\s/.test(typed)) {
            const completed = store.complete(typed)
            if (completed.length > typed.length) {
                text = completed
                select(typed.length, completed.length)
            }
        }
        updateSuggestions(typed)
    }

    onAccepted: accept(false)
    onActiveFocusChanged: {
        if (activeFocus) {
            // Seleciona tudo ao clicar na barra, mas não atropela o que já foi digitado.
            const before = text
            if (!searchMode) Qt.callLater(() => { if (text === before) selectAll() })
        } else {
            popup.close()
            sync()
        }
    }

    // Ctrl+K / Ctrl+E dentro do campo: o TextField usaria Ctrl+K para "apagar até o fim".
    Keys.onShortcutOverride: (event) => {
        if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_K || event.key === Qt.Key_E))
            event.accepted = true
    }

    Keys.onPressed: (event) => {
        if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_K || event.key === Qt.Key_E)) {
            startSearch("")
            event.accepted = true
        } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.AltModifier)) {
            accept(true)
            event.accepted = true
        } else if (event.key === Qt.Key_Backspace && searchMode && text === "") {
            searchMode = false
            event.accepted = true
        } else if (event.key === Qt.Key_Down && popup.opened) {
            list.incrementCurrentIndex()
            event.accepted = true
        } else if (event.key === Qt.Key_Up && popup.opened) {
            list.currentIndex = Math.max(-1, list.currentIndex - 1)
            event.accepted = true
        } else if (event.key === Qt.Key_Escape) {
            if (popup.opened) popup.close()
            else { searchMode = false; escaped() }
            event.accepted = true
        }
    }

    // --------------------------------------------- ícone/buscador à esquerda
    RowLayout {
        id: leading
        anchors.left: parent.left
        anchors.leftMargin: Kirigami.Units.smallSpacing
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0

        // Selo de aba anônima
        Rectangle {
            visible: field.tab !== null && field.tab.incognito && !field.searchMode
            implicitWidth: incognitoRow.implicitWidth + Kirigami.Units.mediumSpacing * 2
            implicitHeight: field.height - Kirigami.Units.smallSpacing * 3
            radius: Kirigami.Units.cornerRadius
            color: Qt.alpha("#8e44ad", 0.35)
            Layout.rightMargin: Kirigami.Units.smallSpacing
            RowLayout {
                id: incognitoRow
                anchors.centerIn: parent
                spacing: Kirigami.Units.smallSpacing
                Kirigami.Icon { source: "view-private"; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
                QQC2.Label { text: "Anônima"; font: Kirigami.Theme.smallFont }
            }
        }

        QQC2.BusyIndicator {
            visible: !field.searchMode && field.view !== null && field.view.loading && !field.activeFocus
            running: visible
            Layout.leftMargin: Kirigami.Units.smallSpacing
            implicitWidth: Kirigami.Units.iconSizes.small
            implicitHeight: implicitWidth
            padding: 0
        }

        // Cadeado / aviso: clique abre as informações do site
        QQC2.AbstractButton {
            id: lockButton
            visible: !field.searchMode && !(field.view !== null && field.view.loading && !field.activeFocus)
            enabled: field.connection !== "" && !field.activeFocus
            Layout.leftMargin: Kirigami.Units.smallSpacing
            implicitHeight: field.height - Kirigami.Units.smallSpacing * 3
            implicitWidth: lockRow.implicitWidth + (insecureLabel.visible ? Kirigami.Units.mediumSpacing * 2 : 0)
            hoverEnabled: true
            onClicked: siteInfo.visible ? siteInfo.close() : siteInfo.show()
            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            QQC2.ToolTip.text: "Informações e permissões do site"

            background: Rectangle {
                radius: Kirigami.Units.cornerRadius
                color: field.connection === "insecure" || field.connection === "overridden"
                       ? Qt.alpha(Kirigami.Theme.negativeTextColor, lockButton.hovered ? 0.25 : 0.15)
                       : lockButton.hovered ? Qt.alpha(Kirigami.Theme.textColor, 0.1) : "transparent"
                Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
            }
            contentItem: Item {
                RowLayout {
                    id: lockRow
                    anchors.centerIn: parent
                    spacing: Kirigami.Units.smallSpacing
                    Kirigami.Icon {
                        implicitWidth: Kirigami.Units.iconSizes.small
                        implicitHeight: implicitWidth
                        source: field.activeFocus || field.connection === "" ? "search"
                              : field.connection === "secure" ? "lock" : "security-low"
                        color: field.connection === "insecure" || field.connection === "overridden"
                               ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
                    }
                    QQC2.Label {
                        id: insecureLabel
                        visible: !field.activeFocus && (field.connection === "insecure" || field.connection === "overridden")
                        text: field.connection === "overridden" ? "Certificado inválido" : "Não seguro"
                        color: Kirigami.Theme.negativeTextColor
                        font: Kirigami.Theme.smallFont
                    }
                }
            }

            // ---- painel "informações do site"
            QQC2.Popup {
                id: siteInfo
                property var cert: ({})
                function show() {
                    cert = ({})
                    // Aba anônima: nada de consulta extra pela rede (fora do perfil e do proxy)
                    if (field.scheme === "https" && field.security && !field.tab.incognito)
                        field.security.inspect(field.tab.host, field.tab.portOf(field.view.url.toString()))
                    if (field.permissions) field.permissions.refresh()
                    open()
                }
                y: lockButton.height + Kirigami.Units.smallSpacing
                width: Kirigami.Units.gridUnit * 22
                padding: Kirigami.Units.largeSpacing
                modal: false
                dim: false
                closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutsideParent
                enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Kirigami.Units.shortDuration } }
                exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Kirigami.Units.shortDuration } }

                Connections {
                    target: field.security
                    ignoreUnknownSignals: true
                    function onCertificateReady(key, info) {
                        if (field.tab && key.startsWith(field.tab.host + ":")) siteInfo.cert = info
                    }
                }

                readonly property var sitePermissions: field.permissions && field.tab
                    ? field.permissions.items.filter(p => p.origin === field.tab.origin && p.private === field.tab.incognito) : []

                contentItem: ColumnLayout {
                    spacing: Kirigami.Units.largeSpacing

                    RowLayout {
                        spacing: Kirigami.Units.largeSpacing
                        Kirigami.Icon {
                            source: field.connection === "secure" ? "security-high" : "security-low"
                            color: field.connection === "secure" ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.negativeTextColor
                            implicitWidth: Kirigami.Units.iconSizes.medium
                            implicitHeight: implicitWidth
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Kirigami.Heading { level: 4; text: field.tab ? field.tab.host : ""; elide: Text.ElideMiddle; Layout.fillWidth: true }
                            QQC2.Label {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                opacity: 0.8
                                text: field.connection === "secure" ? "Conexão segura (HTTPS). O motor web aceitou o certificado."
                                    : field.connection === "overridden" ? "Você aceitou um certificado inválido para este site. A conexão pode estar sendo interceptada."
                                    : "Conexão sem criptografia (HTTP). Não digite senhas nem dados pessoais aqui."
                            }
                        }
                    }

                    // Certificado
                    GridLayout {
                        Layout.fillWidth: true
                        visible: field.scheme === "https"
                        columns: 2
                        columnSpacing: Kirigami.Units.largeSpacing
                        rowSpacing: 2
                        QQC2.Label {
                            Layout.columnSpan: 2
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            font: Kirigami.Theme.smallFont
                            opacity: 0.6
                            text: field.tab && field.tab.incognito
                                  ? "Em abas anônimas os detalhes do certificado não são consultados."
                                  : "Detalhes obtidos numa consulta separada ao site."
                        }
                        QQC2.BusyIndicator {
                            Layout.columnSpan: 2
                            visible: !(field.tab && field.tab.incognito) && !siteInfo.cert.ok && !siteInfo.cert.error
                            running: visible
                            implicitHeight: Kirigami.Units.iconSizes.medium
                        }
                        QQC2.Label { visible: !!siteInfo.cert.ok; text: "Emitido para"; opacity: 0.6; font: Kirigami.Theme.smallFont }
                        QQC2.Label { textFormat: Text.PlainText; visible: !!siteInfo.cert.ok; text: siteInfo.cert.subject || ""; Layout.fillWidth: true; elide: Text.ElideRight; font: Kirigami.Theme.smallFont }
                        QQC2.Label { visible: !!siteInfo.cert.ok; text: "Emitido por"; opacity: 0.6; font: Kirigami.Theme.smallFont }
                        QQC2.Label { textFormat: Text.PlainText; visible: !!siteInfo.cert.ok; text: siteInfo.cert.issuer || ""; Layout.fillWidth: true; elide: Text.ElideRight; font: Kirigami.Theme.smallFont }
                        QQC2.Label { visible: !!siteInfo.cert.ok; text: "Válido até"; opacity: 0.6; font: Kirigami.Theme.smallFont }
                        QQC2.Label { visible: !!siteInfo.cert.ok; text: siteInfo.cert.validTo || ""; font: Kirigami.Theme.smallFont }
                        QQC2.Label { visible: !!siteInfo.cert.ok; text: "Protocolo"; opacity: 0.6; font: Kirigami.Theme.smallFont }
                        QQC2.Label { visible: !!siteInfo.cert.ok; text: siteInfo.cert.protocol || ""; font: Kirigami.Theme.smallFont }
                    }
                    // Sem "desfazer": o motor web guarda a aceitação até o navegador fechar, e
                    // "desfazer" faria o cadeado parecer seguro com o certificado ruim ainda aceito.
                    Kirigami.InlineMessage {
                        Layout.fillWidth: true
                        visible: field.connection === "overridden"
                        type: Kirigami.MessageType.Warning
                        text: "A exceção vale até você fechar o Konstela."
                    }

                    Kirigami.Separator { Layout.fillWidth: true }

                    // Permissões deste site
                    QQC2.Label { text: "Permissões"; font.weight: Font.DemiBold }
                    Repeater {
                        model: siteInfo.sitePermissions
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Kirigami.Icon { source: modelData.icon; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
                            QQC2.Label { textFormat: Text.PlainText; text: modelData.label; Layout.fillWidth: true }
                            QQC2.Switch {
                                checked: modelData.granted
                                onToggled: field.permissions.set(modelData.origin, modelData.type, checked ? "grant" : "deny")
                                QQC2.ToolTip.text: checked ? "Permitido" : "Bloqueado"
                                QQC2.ToolTip.visible: hovered
                            }
                            QQC2.ToolButton {
                                icon.name: "edit-reset"
                                onClicked: field.permissions.set(modelData.origin, modelData.type, "reset")
                                QQC2.ToolTip.text: "Esquecer (o site vai perguntar de novo)"
                                QQC2.ToolTip.visible: hovered
                            }
                        }
                    }
                    QQC2.Label {
                        visible: siteInfo.sitePermissions.length === 0
                        text: "Nenhuma permissão salva para este site."
                        opacity: 0.6
                    }
                    QQC2.Button {
                        Layout.alignment: Qt.AlignRight
                        flat: true
                        text: "Todas as permissões…"
                        icon.name: "security-medium"
                        onClicked: {
                            siteInfo.close()
                            field.sitePermissionsRequested(field.tab.origin)
                        }
                    }
                }
                background: Kirigami.ShadowedRectangle {
                    Kirigami.Theme.colorSet: Kirigami.Theme.View
                    Kirigami.Theme.inherit: false
                    color: Kirigami.Theme.backgroundColor
                    radius: Kirigami.Units.cornerRadius
                    border.width: 1
                    border.color: Qt.alpha(Kirigami.Theme.textColor, 0.15)
                    shadow.size: Kirigami.Units.gridUnit
                    shadow.yOffset: 2
                    shadow.color: Qt.rgba(0, 0, 0, 0.3)
                }
            }
        }

        QQC2.ToolButton {
            id: engineChip
            visible: field.searchMode
            implicitHeight: field.height - Kirigami.Units.smallSpacing * 2
            leftPadding: Kirigami.Units.mediumSpacing
            rightPadding: Kirigami.Units.mediumSpacing
            topPadding: 0
            bottomPadding: 0
            onClicked: engineMenu.open()
            QQC2.ToolTip.text: "Pesquisando com " + (field.engineInfo.name || "") + " — clique para trocar; Backspace volta ao endereço"
            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay

            // Ícone e nome sempre visíveis: o estilo do ToolButton escondia o texto
            contentItem: RowLayout {
                spacing: Kirigami.Units.smallSpacing
                EngineIcon {
                    store: field.store
                    engineId: field.engineInfo.id || ""
                }
                QQC2.Label {
                    textFormat: Text.PlainText
                    text: field.engineInfo.name || ""
                    font.bold: true
                }
            }

            background: Rectangle {
                radius: Kirigami.Units.cornerRadius
                color: Qt.alpha(Kirigami.Theme.highlightColor, engineChip.hovered ? 0.35 : 0.22)
            }

            QQC2.Menu {
                id: engineMenu
                modal: false
                dim: false
                y: engineChip.height

                Instantiator {
                    model: field.store.engines
                    delegate: QQC2.MenuItem {
                        required property var modelData
                        text: modelData.name + (modelData.keyword ? "    (" + modelData.keyword + ")" : "")
                        checkable: true
                        checked: modelData.id === field.engineInfo.id
                        onTriggered: {
                            field.searchEngine = modelData.id
                            field.forceActiveFocus()
                            field.updateSuggestions(field.text)
                        }
                    }
                    onObjectAdded: (index, object) => engineMenu.insertItem(index, object)
                    onObjectRemoved: (index, object) => engineMenu.removeItem(object)
                }
                QQC2.MenuSeparator {}
                QQC2.MenuItem {
                    text: "Gerenciar buscadores…"
                    icon.name: "configure"
                    onTriggered: field.manageEnginesRequested()
                }
            }
        }
    }

    // --------------------------------------------- senhas à direita
    RowLayout {
        id: trailing
        anchors.right: parent.right
        anchors.rightMargin: Kirigami.Units.smallSpacing
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0

        // Zoom fora de 100%: porcentagem com lupa; clicar abre − / + / Restaurar. Ao mudar o
        // zoom, o indicador dá um pulinho para mostrar que algo mudou.
        QQC2.ToolButton {
            id: zoomButton
            readonly property real factor: field.view ? field.view.zoomFactor : 1
            readonly property bool zoomed: !Zoom.isDefault(factor)
            visible: !field.searchMode && field.tab !== null && !field.tab.isBlank && (zoomed || zoomPopup.opened)
            implicitHeight: Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing * 3
            implicitWidth: zoomRow.implicitWidth + Kirigami.Units.smallSpacing * 3
            padding: 0
            flat: true
            checked: zoomPopup.opened
            onClicked: zoomPopup.opened ? zoomPopup.close() : zoomPopup.open()
            QQC2.ToolTip.text: "Zoom de " + Zoom.percent(factor) + " nesta aba (Ctrl+0 restaura)"
            QQC2.ToolTip.visible: hovered && !zoomPopup.opened
            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            onFactorChanged: if (visible && Kirigami.Units.longDuration > 0) bump.restart()
            transform: Scale {
                id: bumpScale
                origin.x: zoomButton.width / 2
                origin.y: zoomButton.height / 2
            }
            SequentialAnimation {
                id: bump
                NumberAnimation { target: bumpScale; properties: "xScale,yScale"; to: 1.18; duration: 90; easing.type: Easing.OutQuad }
                NumberAnimation { target: bumpScale; properties: "xScale,yScale"; to: 1; duration: 160; easing.type: Easing.OutBack }
            }
            contentItem: Item {
                RowLayout {
                    id: zoomRow
                    anchors.centerIn: parent
                    spacing: 2
                    Kirigami.Icon {
                        source: zoomButton.factor >= 1 ? "zoom-in" : "zoom-out"
                        implicitWidth: Kirigami.Units.iconSizes.small
                        implicitHeight: implicitWidth
                    }
                    QQC2.Label {
                        text: Zoom.percent(zoomButton.factor)
                        font: Kirigami.Theme.smallFont
                    }
                }
            }

            QQC2.Popup {
                id: zoomPopup
                y: zoomButton.height + Kirigami.Units.smallSpacing
                x: zoomButton.width - width
                padding: Kirigami.Units.smallSpacing
                closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutsideParent
                focus: true                      // recebe o Esc
                onClosed: if (field.view) field.view.forceActiveFocus()
                contentItem: RowLayout {
                    spacing: 0
                    QQC2.ToolButton {
                        icon.name: "zoom-out"
                        display: QQC2.AbstractButton.IconOnly
                        text: "Diminuir (Ctrl+−)"
                        enabled: zoomButton.factor > Zoom.LEVELS[0] + 0.001
                        onClicked: field.zoomOutRequested()
                        QQC2.ToolTip.visible: hovered; QQC2.ToolTip.text: text
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                    }
                    QQC2.Label {
                        text: Zoom.percent(zoomButton.factor)
                        horizontalAlignment: Text.AlignHCenter
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 3
                    }
                    QQC2.ToolButton {
                        icon.name: "zoom-in"
                        display: QQC2.AbstractButton.IconOnly
                        text: "Aumentar (Ctrl++)"
                        enabled: zoomButton.factor < Zoom.LEVELS[Zoom.LEVELS.length - 1] - 0.001
                        onClicked: field.zoomInRequested()
                        QQC2.ToolTip.visible: hovered; QQC2.ToolTip.text: text
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                    }
                    Kirigami.Separator {
                        Layout.fillHeight: true
                        Layout.leftMargin: Kirigami.Units.smallSpacing
                        Layout.rightMargin: Kirigami.Units.smallSpacing
                    }
                    QQC2.ToolButton {
                        icon.name: "zoom-original"
                        text: "Restaurar"
                        enabled: zoomButton.zoomed
                        onClicked: { field.zoomResetRequested(); zoomPopup.close() }
                        QQC2.ToolTip.visible: hovered; QQC2.ToolTip.text: "Voltar a 100% (Ctrl+0)"
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                    }
                }
            }
        }

        // Escudo do bloqueador de anúncios
        QQC2.ToolButton {
            id: shieldButton
            readonly property bool siteAllowed: field.store.adblockAllow, (field.tab !== null && field.store.isAdblockAllowed(field.tab.host))
            readonly property bool active: field.store.adblockEnabled && !siteAllowed
            readonly property int count: field.adblock.totalBlocked, (field.tab ? field.adblock.blockedFor(field.tab.host) : 0)
            visible: !field.searchMode && field.tab !== null && !field.tab.isBlank
            implicitHeight: Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing * 3
            implicitWidth: Math.max(implicitHeight, shieldRow.implicitWidth + Kirigami.Units.smallSpacing * 2)
            padding: 0
            flat: true
            onClicked: shieldMenu.visible ? shieldMenu.close() : shieldMenu.open()
            QQC2.ToolTip.text: active ? shieldButton.count + " anúncios/rastreadores bloqueados nesta página" : "Bloqueador desativado aqui"
            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay

            contentItem: Item {
                RowLayout {
                    id: shieldRow
                    anchors.centerIn: parent
                    spacing: 2
                    QQC2.BusyIndicator {
                        visible: field.adblock.updating
                        running: visible
                        implicitWidth: Kirigami.Units.iconSizes.small
                        implicitHeight: implicitWidth
                        padding: 0
                    }
                    Kirigami.Icon {
                        visible: !field.adblock.updating
                        source: shieldButton.active ? "security-high" : "security-low"
                        implicitWidth: Kirigami.Units.iconSizes.small
                        implicitHeight: implicitWidth
                        opacity: shieldButton.active ? 1 : 0.5
                    }
                    QQC2.Label {
                        visible: shieldButton.active && shieldButton.count > 0
                        text: shieldButton.count > 99 ? "99+" : shieldButton.count
                        font: Kirigami.Theme.smallFont
                    }
                }
            }

            QQC2.Menu {
                id: shieldMenu
                modal: false
                dim: false
                y: shieldButton.height
                x: shieldButton.width - width
                closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutsideParent

                QQC2.MenuItem {
                    text: shieldButton.count + " bloqueados nesta página"
                    icon.name: "security-high"
                    enabled: false
                }
                QQC2.MenuSeparator {}
                QQC2.MenuItem {
                    text: "Bloquear em " + (field.tab ? field.tab.host : "")
                    checkable: true
                    checked: !shieldButton.siteAllowed
                    enabled: field.store.adblockEnabled
                    onTriggered: {
                        field.store.setAdblockAllowed(field.tab.host, !checked)
                        field.view.reload()
                    }
                }
                QQC2.MenuItem {
                    text: "Bloqueador ativado (todos os sites)"
                    checkable: true
                    checked: field.store.adblockEnabled
                    onTriggered: {
                        field.store.setAdblockEnabled(checked)
                        field.view.reload()
                    }
                }
                QQC2.MenuSeparator {}
                QQC2.MenuItem {
                    text: "Atualizar listas de bloqueio"
                    icon.name: "view-refresh"
                    onTriggered: field.adblock.update()
                }
                QQC2.MenuItem {
                    text: field.adblock.status
                    enabled: false
                }
            }
        }

        QQC2.ToolButton {
            id: keyButton
            // Com senhas bloqueadas e formulário de login na página: oferece desbloquear
            readonly property bool lockedLogin: !field.passwords.unlocked && field.passwords.state === "locked"
                                                && field.tab !== null && field.tab.loginFormPresent
            visible: (field.hasLogins || lockedLogin) && !field.searchMode
            implicitWidth: Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing * 3
            implicitHeight: implicitWidth
            padding: 0
            flat: true
            icon.name: "dialog-password"
            icon.width: Kirigami.Units.iconSizes.small
            icon.height: Kirigami.Units.iconSizes.small
            onClicked: lockedLogin ? field.unlockPasswordsRequested() : keyMenu.visible ? keyMenu.close() : keyMenu.open()
            QQC2.ToolTip.text: lockedLogin ? "Desbloquear senhas salvas" : "Preencher login salvo"
            QQC2.ToolTip.visible: hovered
            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay

            QQC2.Menu {
                id: keyMenu
                modal: false
                dim: false
                y: keyButton.height
                x: keyButton.width - width
                closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutsideParent

                Instantiator {
                    model: field.hasLogins ? field.passwords.usersFor(field.tab.origin) : []
                    delegate: QQC2.MenuItem {
                        required property string modelData
                        text: T.plain(modelData || "(sem usuário)")
                        icon.name: "user-identity"
                        onTriggered: field.fillRequested(modelData)
                    }
                    onObjectAdded: (index, object) => keyMenu.insertItem(index, object)
                    onObjectRemoved: (index, object) => keyMenu.removeItem(object)
                }
                QQC2.MenuSeparator {}
                HintMenuItem {
                    hint: "Ctrl+Shift+P"
                    text: "Gerenciar senhas…"
                    icon.name: "configure"
                    onTriggered: field.managePasswordsRequested()
                }
            }
        }
    }

    // --------------------------------------------- sugestões
    QQC2.Popup {
        id: popup
        y: field.height + Kirigami.Units.smallSpacing
        width: field.width
        padding: Kirigami.Units.smallSpacing
        closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutsideParent

        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Kirigami.Units.shortDuration }
            NumberAnimation { property: "y"; from: field.height - Kirigami.Units.smallSpacing; to: field.height + Kirigami.Units.smallSpacing; duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; to: 0; duration: Kirigami.Units.shortDuration }
        }

        background: Kirigami.ShadowedRectangle {
            Kirigami.Theme.colorSet: Kirigami.Theme.View
            Kirigami.Theme.inherit: false
            color: Kirigami.Theme.backgroundColor
            radius: Kirigami.Units.cornerRadius
            border.width: 1
            border.color: Qt.alpha(Kirigami.Theme.textColor, 0.15)
            shadow.size: Kirigami.Units.gridUnit
            shadow.yOffset: 2
            shadow.color: Qt.rgba(0, 0, 0, 0.3)
        }

        contentItem: ListView {
            id: list
            implicitHeight: contentHeight
            model: field.suggestions
            currentIndex: -1
            interactive: false
            delegate: QQC2.ItemDelegate {
                required property var modelData
                required property int index
                width: ListView.view.width
                highlighted: ListView.isCurrentItem
                onClicked: {
                    list.currentIndex = index
                    field.accept(false)
                }
                contentItem: RowLayout {
                    spacing: Kirigami.Units.largeSpacing
                    Item {
                        implicitWidth: Kirigami.Units.iconSizes.small
                        implicitHeight: implicitWidth
                        Image {
                            id: fav
                            anchors.fill: parent
                            source: modelData.favicon || ""
                            sourceSize: Qt.size(width, height)
                            visible: status === Image.Ready
                        }
                        Kirigami.Icon {
                            anchors.fill: parent
                            visible: !fav.visible
                            source: modelData.icon
                        }
                    }
                    QQC2.Label {
                        textFormat: Text.PlainText
                        text: T.clean(modelData.title)
                        elide: Text.ElideRight
                        Layout.maximumWidth: list.width * 0.55
                    }
                    QQC2.Label {
                        textFormat: Text.PlainText
                        Layout.fillWidth: true
                        text: "— " + T.displayUrl(modelData.subtitle)
                        elide: Text.ElideMiddle
                        opacity: 0.6
                    }
                }
            }
        }
    }
}
