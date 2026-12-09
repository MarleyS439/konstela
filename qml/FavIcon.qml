// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick

// Favicon de uma aba, com reserva. Uma página que já passou por "Discarded" (aba que dormiu)
// nunca mais recebe o ícone do motor (defeito do QtWebEngine 6.12), então tenta, em ordem:
// o ícone que o motor entregou, o guardado no banco do perfil para a página e o da raiz do site.
// Um endereço que o banco não conhece volta "pronto" com 0×0: conta como falha.
Image {
    id: img

    property var tab: null                 // BrowserTab
    readonly property bool ok: status === Image.Ready && implicitWidth > 0

    readonly property var sources: {
        if (!tab || tab.isBlank) return []
        const out = []
        const live = tab.view.icon.toString()
        if (live) out.push(live)
        // O provedor image://favicon do QtWebEngine resolve o ícone tocando o WebContents da aba; se
        // a aba VIVA é fechada com um pedido ainda pendente, o motor acessa memória já liberada e o
        // app cai (SIGSEGV em WebContentsAdapter::icon, defeito do QtWebEngine). Por isso só usamos
        // esse provedor para abas descartadas/preguiçosas, que não têm WebContents vivo para
        // pendurar (o motor lê do banco de favicons). A aba viva se vira com o ícone do próprio
        // motor (view.icon); enquanto ela ainda não tem ícone, aparece a reserva (globo).
        if (tab.discarded) {
            const page = tab.pageUrl
            const m = /^https?:\/\/[^\/?#]+/i.exec(page)
            if (m) {
                out.push("image://favicon/" + page)
                if (page !== m[0] + "/") out.push("image://favicon/" + m[0] + "/")
            }
        }
        return out
    }
    property int attempt: 0
    onSourcesChanged: attempt = 0

    source: attempt < sources.length ? sources[attempt] : ""
    sourceSize: Qt.size(width * 2, height * 2)
    asynchronous: true
    // Próxima fonte no ciclo seguinte (a resposta do cache chega durante a própria troca de fonte)
    function next() {
        if ((status === Image.Error || (status === Image.Ready && implicitWidth <= 0)) && attempt < sources.length)
            attempt++
    }
    onStatusChanged: if (status === Image.Error || (status === Image.Ready && implicitWidth <= 0)) Qt.callLater(next)
}
