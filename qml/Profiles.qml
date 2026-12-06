// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtWebEngine
import org.kde.kirigami as Kirigami

// Perfis e downloads compartilhados por todas as janelas.
// A sessão anônima é uma só para o navegador inteiro: termina quando a última aba
// anônima fecha, em qualquer janela.
Item {
    id: profiles

    required property var passwords
    property var store: null                // definido por main.py (preferência de AV1)
    property var privacy: null              // definido por main.py
    property var security: null             // definido por main.py

    // Perfil em disco: cookies, logins e permissões persistem entre execuções.
    // (UA de Chrome, client hints e idioma são definidos em main.py.)
    WebEngineProfilePrototype {
        id: profilePrototype
        storageName: "konstela"
        persistentCookiesPolicy: WebEngineProfile.ForcePersistentCookies
        httpCacheType: WebEngineProfile.DiskHttpCache
    }
    // Perfil anônimo: sem storageName = tudo em memória, nada vai para o disco.
    // Cada sessão anônima ganha um perfil novo; o antigo é destruído inteiro.
    Component { id: incognitoComponent; WebEngineProfilePrototype {} }
    property var incognitoPrototype: null

    property WebEngineProfile browserProfile: null
    property WebEngineProfile incognitoProfile: null

    property var downloads: []
    property var privateDownloads: []
    property int incognitoTabs: 0

    signal downloadStarted(var download)
    signal downloadFinished(var download)
    signal sessionEnded()

    Component.onCompleted: {
        browserProfile = profilePrototype.instance()
        newIncognitoSession()
        installScripts(browserProfile)
        installScripts(incognitoProfile)
    }

    // "Evitar AV1 no YouTube" (Desempenho): ligar/desligar troca os scripts na hora; vale para
    // páginas do YouTube abertas ou recarregadas depois disso.
    property bool avoidAv1: store ? store.resourcePrefs.avoidAv1 === true : false
    onAvoidAv1Changed: if (browserProfile) { installScripts(browserProfile); installScripts(incognitoProfile) }

    function installScripts(profile) {
        if (!profile) return
        const extra = avoidAv1 ? [{
            name: "konstela-no-av1",
            sourceCode: passwords.noAv1Script(),     // só age no YouTube (ver js/no-av1.js)
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: true,
        }] : []
        profile.userScripts.collection = extra.concat([{
            // Login do Google com identidade de Firefox (só accounts.google.com; ver main.py)
            name: "konstela-ua-quirk",
            sourceCode: passwords.uaQuirkScript(),
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: true,
        }, {
            // Canal com o navegador (QWebChannel) no mundo isolado: senhas e filtro cosmético
            name: "konstela-bridge",
            sourceCode: passwords.bridgeScript(),
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.ApplicationWorld,
            runsOnSubFrames: false,
        }, {
            name: "konstela-passwords",
            sourceCode: passwords.script(),          // com a tag secreta da sessão
            injectionPoint: WebEngineScript.DocumentReady,
            worldId: WebEngineScript.ApplicationWorld,
            runsOnSubFrames: false,
        }, {
            name: "konstela-scrollbars",
            sourceCode: passwords.scrollbarScript(Kirigami.Theme.highlightColor.toString()),
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.ApplicationWorld,
            runsOnSubFrames: true,
        }])
    }

    function newIncognitoSession() {
        const oldPrototype = incognitoPrototype
        const oldProfile = incognitoProfile
        incognitoPrototype = incognitoComponent.createObject(profiles)
        incognitoProfile = incognitoPrototype.instance()
        if (oldPrototype) {
            installScripts(incognitoProfile)
            privacy.setupProfile(incognitoProfile)
            privacy.endSession(oldProfile)
            // Destrói o perfil antigo depois que as abas fechadas terminarem de ser liberadas.
            destroyLater.victims = destroyLater.victims.concat([oldPrototype])
            destroyLater.restart()
        }
    }

    // As janelas avisam quando abrem/fecham abas anônimas.
    function incognitoTabAdded() { incognitoTabs++ }
    function incognitoTabRemoved() {
        incognitoTabs = Math.max(0, incognitoTabs - 1)
        if (incognitoTabs === 0) endTimer.restart()
    }
    // Pequena espera: ao desanexar uma aba, a janela nova abre a aba antes de a velha fechar.
    Timer {
        id: endTimer
        interval: 300
        onTriggered: if (profiles.incognitoTabs === 0 && profiles.privacy) profiles.endIncognitoSession()
    }

    // Fim da sessão anônima: some com tudo o que ela deixou no navegador.
    function endIncognitoSession() {
        downloads = downloads.filter(d => !privateDownloads.includes(d))
        privateDownloads = []
        newIncognitoSession()
        sessionEnded()
    }

    // Esquece downloads da lista (não apaga os arquivos)
    function clearDownloads() {
        downloads = downloads.filter(d => d.state === WebEngineDownloadRequest.DownloadInProgress)
        privateDownloads = privateDownloads.filter(d => downloads.includes(d))
    }

    Timer {
        id: destroyLater
        property var victims: []
        interval: 1500
        onTriggered: {
            for (const v of victims) v.destroy()
            victims = []
        }
    }

    // Downloads automáticos em rajada: até 3 por aba a cada 15 s; o excesso é cancelado
    // (um site não enche a pasta de Downloads sozinho). O primeiro sempre passa.
    property var recentDownloads: []
    property var plasma: null               // integração com o Plasma (main.py)
    signal downloadsBlocked(string host, var view)
    signal downloadRefused(var view, string raw, string url)

    // Destino tem de ficar DENTRO da pasta de Downloads, com um nome simples (sem caminho,
    // sem arquivo oculto, sem caracteres de disfarce). Fora disso, o download é cancelado.
    function vetDownload(download, profile) {
        if (!security) { download.cancel(); return false }
        // "Salvar página como…": a página inteira, com imagens e estilos, num arquivo .mhtml
        if (download.isSavePageDownload) {
            download.savePageFormat = WebEngineDownloadRequest.MimeHtmlSaveFormat
            const base = download.downloadFileName.replace(/\.[^.]*$/, "") || "pagina"
            download.downloadFileName = base + ".mhtml"
        }
        const r = security.vetDownload(download.downloadDirectory, download.downloadFileName, profile.downloadPath)
        if (!r.ok) {
            download.cancel()
            downloadRefused(download.view, r.raw, download.url.toString())
            return false
        }
        download.downloadDirectory = profile.downloadPath
        if (r.name !== download.downloadFileName) download.downloadFileName = r.name
        return true
    }
    function admitDownload(download) {
        const now = Date.now()
        const who = download.view ? download.view : download.url.toString().split("/")[2]
        recentDownloads = recentDownloads.filter(d => now - d.t < 15000)
        if (recentDownloads.filter(d => d.who === who).length >= 3) {
            download.cancel()
            downloadsBlocked(download.url.toString().split("/")[2] || "", download.view)
            return false
        }
        recentDownloads = recentDownloads.concat([{ who: who, t: now }])
        return true
    }

    Connections {
        target: profiles.browserProfile
        function onDownloadRequested(download) {
            if (!profiles.vetDownload(download, profiles.browserProfile) || !profiles.admitDownload(download)) return
            download.accept()
            profiles.downloads = profiles.downloads.concat([download])
            if (profiles.plasma) profiles.plasma.track(download, false)
            profiles.downloadStarted(download)
        }
        function onDownloadFinished(download) { profiles.downloadFinished(download) }
    }
    Connections {
        target: profiles.incognitoProfile
        function onDownloadRequested(download) {
            if (!profiles.vetDownload(download, profiles.incognitoProfile) || !profiles.admitDownload(download)) return
            download.accept()
            profiles.downloads = profiles.downloads.concat([download])
            profiles.privateDownloads = profiles.privateDownloads.concat([download])
            if (profiles.plasma) profiles.plasma.track(download, true)
            profiles.downloadStarted(download)
        }
        function onDownloadFinished(download) { profiles.downloadFinished(download) }
    }
}
