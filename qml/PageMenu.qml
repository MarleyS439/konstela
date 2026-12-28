// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtWebEngine
import org.kde.kirigami as Kirigami
import "Text.js" as T

// Menu do botão direito nas páginas: muda conforme o que está sob o cursor (link, imagem,
// vídeo, texto selecionado, campo de texto ou a própria página).
QQC2.Menu {
    id: menu

    property var tab: null            // BrowserTab
    property var info: ({})           // cópia dos dados do ContextMenuRequest
    property var store
    property var plasma
    property var profiles             // Profiles.qml: para o "Salvar como" perguntar a pasta

    signal openInNewTab(string url, bool incognito)
    signal qrRequested(string url, string title)
    signal printRequested()
    signal blockElementRequested(real x, real y)
    signal keplerActionRequested(string action, string selectedText, string pageUrl, string pageTitle)
    signal notify(string message)

    readonly property var view: tab ? tab.view : null
    readonly property bool hasLink: !!info.linkUrl
    readonly property bool isImage: info.mediaType === ContextMenuRequest.MediaTypeImage || info.mediaType === ContextMenuRequest.MediaTypeCanvas
    readonly property bool isMedia: info.mediaType === ContextMenuRequest.MediaTypeVideo || info.mediaType === ContextMenuRequest.MediaTypeAudio
    readonly property bool hasSelection: !!info.selectedText
    readonly property bool editable: info.isContentEditable === true
    readonly property bool plainPage: !hasLink && !isImage && !isMedia && !hasSelection && !editable
    readonly property string pageUrl: view ? view.url.toString() : ""
    readonly property bool webPage: /^https?:\/\//i.test(pageUrl)
    readonly property bool keplerEnabled: !!(store && store.keplerEnabled)
    readonly property string selectionShort: hasSelection ? T.clean(info.selectedText).slice(0, 30) + (info.selectedText.length > 30 ? "…" : "") : ""

    function show(browserTab, data) {
        tab = browserTab
        info = data
        popup()
    }
    function act(a) { if (view) view.triggerWebAction(a) }
    // "Salvar como": marca para o próximo download abrir o diálogo de escolha de pasta
    function saveAs(a) { if (profiles) profiles.promptNext = true; act(a) }
    // Abrir em nova aba só endereços navegáveis: um link "javascript:"/"data:"/"view-source:" da
    // página viraria navegação feita pelo navegador (que passa por cima das travas do motor), e
    // "file:" só a partir de outra página local
    function openable(u) {
        const scheme = String(u || "").split(":")[0].toLowerCase()
        if (scheme === "file") return /^file:/i.test(pageUrl)
        return ["http", "https", "blob", "ftp"].indexOf(scheme) >= 0
    }
    function can(flag) { return ((info.editFlags || 0) & flag) !== 0 }

    // Item que some por inteiro (sem deixar espaço) quando não se aplica
    component Item_: HintMenuItem {
        property bool shown: true
        visible: shown
        height: shown ? implicitHeight : 0
    }
    component Sep_: QQC2.MenuSeparator {
        property bool shown: true
        visible: shown
        height: shown ? implicitHeight : 0
    }

    // ---- correção ortográfica
    Instantiator {
        model: menu.editable && menu.info.misspelledWord ? (menu.info.suggestions || []).slice(0, 5) : []
        delegate: QQC2.MenuItem {
            required property string modelData
            text: modelData
            font.bold: true
            onTriggered: menu.view.replaceMisspelledWord(modelData)
        }
        onObjectAdded: (index, object) => menu.insertItem(index, object)
        onObjectRemoved: (index, object) => menu.removeItem(object)
    }

    // ---- link
    Item_ { shown: menu.hasLink && menu.openable(menu.info.linkUrl); text: "Abrir link em nova aba"; icon.name: "tab-new"
            onTriggered: menu.openInNewTab(menu.info.linkUrl, menu.tab.incognito) }
    Item_ { shown: menu.hasLink && menu.openable(menu.info.linkUrl) && !menu.tab.incognito; text: "Abrir link em aba anônima"; icon.name: "view-private"
            onTriggered: menu.openInNewTab(menu.info.linkUrl, true) }
    Item_ { shown: menu.hasLink; text: "Copiar endereço do link"; icon.name: "edit-copy"
            onTriggered: menu.act(WebEngineView.CopyLinkToClipboard) }
    Item_ { shown: menu.hasLink; text: "Salvar link como…"; icon.name: "document-save-as"
            onTriggered: menu.saveAs(WebEngineView.DownloadLinkToDisk) }
    Sep_ { shown: menu.hasLink }

    // ---- imagem
    Item_ { shown: menu.isImage && menu.openable(menu.info.mediaUrl); text: "Abrir imagem em nova aba"; icon.name: "image-x-generic"
            onTriggered: menu.openInNewTab(menu.info.mediaUrl, menu.tab.incognito) }
    Item_ { shown: menu.isImage; text: "Salvar imagem como…"; icon.name: "document-save-as"
            onTriggered: menu.saveAs(WebEngineView.DownloadImageToDisk) }
    Item_ { shown: menu.isImage; text: "Copiar imagem"; icon.name: "edit-copy"
            onTriggered: menu.act(WebEngineView.CopyImageToClipboard) }
    Item_ { shown: menu.isImage && !!menu.info.mediaUrl; text: "Copiar endereço da imagem"; icon.name: "edit-link"
            onTriggered: menu.act(WebEngineView.CopyImageUrlToClipboard) }
    Sep_ { shown: menu.isImage }

    // ---- vídeo e áudio
    Item_ { shown: menu.isMedia; text: "Salvar mídia como…"; icon.name: "document-save-as"
            onTriggered: menu.saveAs(WebEngineView.DownloadMediaToDisk) }
    Item_ { shown: menu.isMedia && !!menu.info.mediaUrl; text: "Copiar endereço da mídia"; icon.name: "edit-link"
            onTriggered: menu.act(WebEngineView.CopyMediaUrlToClipboard) }
    Sep_ { shown: menu.isMedia }

    // ---- campo de texto: senhas
    Item_ { shown: menu.editable && menu.webPage && menu.info.loginField === true; text: "Preencher login salvo"; icon.name: "dialog-password"
            onTriggered: menu.tab.requestFill("") }
    Item_ { shown: menu.editable && menu.webPage && menu.info.passwordField === true; text: "Gerar senha segura"; icon.name: "password-generate"
            onTriggered: {
                const pw = menu.store.generatePassword()
                menu.tab.fillActiveField(pw)
                menu.store.copySecret(pw)
                menu.notify("Senha forte gerada, preenchida no campo e copiada (a área de transferência se limpa em 30 s).")
            } }
    Sep_ { shown: menu.editable && menu.webPage && (menu.info.loginField === true || menu.info.passwordField === true) }

    // ---- campo de texto
    Item_ { shown: menu.editable; hint: "Ctrl+Z"; text: "Desfazer"; icon.name: "edit-undo"; enabled: menu.can(ContextMenuRequest.CanUndo)
            onTriggered: menu.act(WebEngineView.Undo) }
    Item_ { shown: menu.editable; hint: "Ctrl+Shift+Z"; text: "Refazer"; icon.name: "edit-redo"; enabled: menu.can(ContextMenuRequest.CanRedo)
            onTriggered: menu.act(WebEngineView.Redo) }
    Sep_ { shown: menu.editable }
    Item_ { shown: menu.editable; hint: "Ctrl+X"; text: "Recortar"; icon.name: "edit-cut"; enabled: menu.can(ContextMenuRequest.CanCut)
            onTriggered: menu.act(WebEngineView.Cut) }
    Item_ { shown: menu.editable || menu.hasSelection; hint: "Ctrl+C"; text: "Copiar"; icon.name: "edit-copy"
            enabled: !menu.editable || menu.can(ContextMenuRequest.CanCopy)
            onTriggered: menu.act(WebEngineView.Copy) }
    Item_ { shown: menu.editable; hint: "Ctrl+V"; text: "Colar"; icon.name: "edit-paste"; enabled: menu.can(ContextMenuRequest.CanPaste)
            onTriggered: menu.act(WebEngineView.Paste) }
    Item_ { shown: menu.editable; hint: "Ctrl+Shift+V"; text: "Colar sem formatação"; icon.name: "edit-paste"; enabled: menu.can(ContextMenuRequest.CanPaste)
            onTriggered: menu.act(WebEngineView.PasteAndMatchStyle) }
    Item_ { shown: menu.editable; hint: "Ctrl+A"; text: "Selecionar tudo"; icon.name: "edit-select-all"; enabled: menu.can(ContextMenuRequest.CanSelectAll)
            onTriggered: menu.act(WebEngineView.SelectAll) }

    // ---- texto selecionado
    Item_ { shown: menu.hasSelection; text: "Pesquisar “" + menu.selectionShort + "” com " + (menu.store ? (menu.store.engines, menu.store.engine("").name) : "")
            icon.name: "search"
            onTriggered: menu.openInNewTab(menu.store.searchUrl(menu.info.selectedText, ""), menu.tab.incognito) }
    Item_ { shown: menu.hasSelection && menu.keplerEnabled; text: "Resumir com Kepler"
            icon.source: Qt.resolvedUrl("../icons/kepler.svg")
            icon.color: Kirigami.Theme.textColor
            onTriggered: menu.keplerActionRequested("summarize", menu.info.selectedText, menu.pageUrl, menu.view ? menu.view.title : "") }
    Item_ { shown: menu.hasSelection && menu.keplerEnabled; text: "Explicar com Kepler"
            icon.source: Qt.resolvedUrl("../icons/kepler.svg")
            icon.color: Kirigami.Theme.textColor
            onTriggered: menu.keplerActionRequested("explain", menu.info.selectedText, menu.pageUrl, menu.view ? menu.view.title : "") }
    Sep_ { shown: menu.hasSelection || menu.editable }

    // ---- página
    Item_ { shown: menu.plainPage; hint: "Alt+Left"; text: "Voltar"; icon.name: "go-previous"; enabled: menu.view && menu.view.canGoBack
            onTriggered: menu.view.goBack() }
    Item_ { shown: menu.plainPage; hint: "Alt+Right"; text: "Avançar"; icon.name: "go-next"; enabled: menu.view && menu.view.canGoForward
            onTriggered: menu.view.goForward() }
    Item_ { shown: menu.plainPage; hint: "F5"; text: "Recarregar"; icon.name: "view-refresh"
            onTriggered: menu.view.reload() }
    Sep_ { shown: menu.plainPage }
    Item_ { shown: menu.plainPage; hint: "Ctrl+S"; text: "Salvar página como…"; icon.name: "document-save-as"
            onTriggered: menu.act(WebEngineView.SavePage) }
    Item_ { shown: menu.plainPage; hint: "Ctrl+P"; text: "Imprimir…"; icon.name: "document-print"
            onTriggered: menu.printRequested() }
    // Compartilhar: o link sob o cursor ou, sem link, a página
    ShareMenu {
        id: share
        title: menu.hasLink ? "Compartilhar link" : "Compartilhar página"
        enabled: /^https?:\/\//i.test(url)
        plasma: menu.plasma
        store: menu.store
        url: menu.hasLink ? (menu.info.linkUrl || "") : menu.pageUrl
        pageTitle: menu.hasLink ? (menu.info.linkText || "") : (menu.view ? menu.view.title : "")
        onQrRequested: (url, title) => menu.qrRequested(url, title)
        onShared: (message) => menu.notify(message)
    }
    Item_ { shown: menu.plainPage && menu.webPage; text: "Código QR da página"; icon.name: "view-barcode-qr"
            onTriggered: menu.qrRequested(menu.pageUrl, menu.view.title) }
    Sep_ {}
    Item_ { shown: menu.plainPage && menu.webPage; hint: "Ctrl+U"; text: "Ver código-fonte"; icon.name: "text-html"
            onTriggered: menu.tab.viewSource() }
    Item_ { shown: !menu.editable && menu.webPage && menu.store && menu.store.adblockEnabled; text: "Bloquear elemento…"; icon.name: "edit-delete-shred"
            onTriggered: menu.blockElementRequested(menu.info.x, menu.info.y) }
    Item_ { hint: "Ctrl+Shift+I"; text: "Inspecionar"; icon.name: "code-context"
            // Abre o painel do desenvolvedor e então aponta o elemento (Main.inspect)
            onTriggered: menu.tab.inspectRequested(true) }
}
