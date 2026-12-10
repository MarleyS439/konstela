// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick

// Favicon de uma aba, com reserva. Uma página que já passou por "Discarded" (aba que dormiu)
// nunca mais recebe o ícone do motor (defeito do QtWebEngine 6.12), então tenta, em ordem:
// o ícone que o motor entregou e o ícone durável guardado na store para aquele endereço.
// Um endereço sem ícone conhecido volta "pronto" com 0×0: conta como falha (cai no globo).
Image {
    id: img

    property var tab: null                 // BrowserTab
    readonly property bool ok: status === Image.Ready && implicitWidth > 0

    readonly property var sources: {
        if (!tab || tab.isBlank) return []
        const out = []
        const live = tab.view.icon.toString()
        if (live) out.push(live)
        // NÃO usamos o provedor image://favicon do QtWebEngine: ele resolve o ícone tocando o
        // WebContents VIVO da aba daquele endereço (casa por URL) e, se a aba fecha com o pedido
        // pendente, o motor acessa memória já liberada e o app cai (SIGSEGV em
        // WebContentsAdapter::icon). A aba descartada (sem ícone do motor) usa o ícone DURÁVEL que
        // a store guardou para o endereço; sem ele, aparece a reserva (globo).
        if (tab.discarded && tab.store) {
            const stored = tab.store.iconFor(tab.pageUrl)
            if (stored) out.push(stored)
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
