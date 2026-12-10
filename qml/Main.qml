// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Window
import QtQuick.Dialogs
import QtWebEngine
import org.kde.kirigami as Kirigami
import "Text.js" as T
import "Zoom.js" as Zoom

Kirigami.ApplicationWindow {
    id: root

    required property var store
    required property var passwords
    required property var notifier
    required property var adblock
    required property var profiles          // perfis e downloads compartilhados (Profiles.qml)
    required property var windows           // gerenciador de janelas (main.py)
    property bool startIncognito: false
    // Janela anônima (nasce de uma aba anônima desanexada): toda aba nova nela é anônima,
    // para nada da sessão anônima escapar para o perfil normal.
    readonly property bool incognitoWindow: startIncognito
    readonly property bool hasIncognitoTabs: tabs.count, tabsIncognitoCount() > 0
    function tabsIncognitoCount() {
        let n = 0
        for (let i = 0; i < tabs.count; i++) if (tabs.get(i).incognito) n++
        return n
    }
    property var extensions: null           // definido por main.py
    property var privacy: null              // definido por main.py
    property var permissions: null          // definido por main.py
    property var security: null             // definido por main.py
    property var capture: null              // definido por main.py (uso real de câmera/microfone)
    property var securityLog: null          // definido por main.py
    property var cleaner: null              // definido por main.py
    property var defaultBrowser: null       // definido por main.py
    property var printer: null              // definido por main.py (impressão pelo portal)
    property var sync: null                 // definido por main.py (Nextcloud)
    property bool syncLoginHere: false      // esta janela pediu o login do Nextcloud
    property bool syncWaiting: false
    // Aviso "acabei de conectar e estou trazendo os dados": ligado ao conectar (login/senha do
    // cofre → ready) e desligado quando o 1º sync termina. _syncPrevState/_syncWasBusy acompanham
    // as transições (busy também dispara stateChanged).
    property bool syncIntro: false
    property string _syncPrevState: ""
    property bool _syncWasBusy: false
    // Ícone de sincronização na barra do topo enquanto navega: aparece enquanto o sync roda. Um
    // tempo mínimo de exibição evita piscar em sincronizações muito rápidas.
    readonly property bool syncActive: !!sync && sync.state === "ready" && sync.busy
    property bool syncShow: false
    onSyncActiveChanged: {
        if (syncActive) { syncShow = true; syncMinTimer.restart() }
        else if (!syncMinTimer.running) syncShow = false
    }
    // O navegador padrão pode ter mudado nas Configurações do Sistema enquanto a janela estava fora de foco
    onActiveChanged: if (active && defaultBrowser) defaultBrowser.refresh()
    property var plasma: null               // definido por main.py (integração com o Plasma)
    property var appInfo: ({})              // definido por main.py (versões e proteções ativas)
    property var resources: null            // definido por main.py (memória: ResourceMonitor)
    property var compactor: null            // definido por main.py (abas em repouso no zram)
    property bool offerRestore: false       // definido por main.py (só a primeira janela)

    // ---- sessão: abas normais abertas, para restaurar na próxima vez
    function sessionUrls() {
        const out = []
        for (let i = 0; i < tabs.count; i++) {
            const t = tabRepeater.itemAt(i)
            if (t && !tabs.get(i).incognito && !t.isBlank) out.push(t.pageUrl)
        }
        return out
    }
    function sessionTitles() {
        const out = []
        for (let i = 0; i < tabs.count; i++) {
            const t = tabRepeater.itemAt(i)
            if (t && !tabs.get(i).incognito && !t.isBlank) out.push(t.pageTitle)
        }
        return out
    }
    // Abas normais abertas, para o KRunner encontrar e pular direto para elas (anônimas nunca entram)
    function sessionTabs() {
        const out = []
        for (let i = 0; i < tabs.count; i++) {
            const t = tabRepeater.itemAt(i)
            if (t && !tabs.get(i).incognito && !t.isBlank)
                out.push({ id: t.tabId, title: t.pageTitle, url: t.pageUrl })
        }
        return out
    }
    function saveSession() {
        if (incognitoWindow) return
        windows.update(root, sessionUrls(), currentIndex, sessionTitles())
        windows.updateTabs(root, sessionTabs())
    }
    // Pedido do KRunner: mostrar uma aba já aberta
    function activateTab(id) {
        for (let i = 0; i < tabs.count; i++) {
            const t = tabRepeater.itemAt(i)
            if (t && t.tabId === id && !tabs.get(i).incognito) {
                currentIndex = i
                raiseWindow()
                return true
            }
        }
        return false
    }
    Timer { interval: 3000; repeat: true; running: true; onTriggered: root.saveSession() }

    function restoreTabs(urls, current, titles) {
        // Troca a aba vazia inicial pelas abas restauradas. Elas entram sem carregar: só a que
        // ficar visível carrega (BrowserTab.wake); as outras, quando você clicar nelas.
        const onlyBlank = tabs.count === 1 && tabRepeater.itemAt(0) && tabRepeater.itemAt(0).isBlank
        urls.forEach((u, i) => {
            tabs.append({ initialUrl: "", incognito: false })
            const t = tabRepeater.itemAt(tabs.count - 1)
            if (t) { t.lazyTitle = (titles && typeof titles[i] === "string") ? titles[i] : ""; t.lazyUrl = store.fixUrl(u) }
        })
        if (onlyBlank) closeTab(0)
        currentIndex = Math.max(0, Math.min(tabs.count - 1, (onlyBlank ? 0 : tabs.count - urls.length) + (current || 0)))
        if (currentTab) currentTab.wake()
    }
    function openExternal(url, priv) { newTab(url, false, priv === true) }
    // Arquivos locais pedidos por outro programa: só abrem com confirmação
    property var pendingFiles: []           // [{url, private}]
    function askOpenFiles(urls, priv) {
        pendingFiles = pendingFiles.concat(urls.slice(0, 20).map(u => ({ url: u, isPrivate: priv === true })))
        fileArm.restart()
        raiseWindow()
    }
    Timer { id: fileArm; property bool armed: false; interval: 750; onRunningChanged: if (running) armed = false; onTriggered: armed = true }
    function makeDefaultBrowser() {
        const err = defaultBrowser.makeDefault()
        showPassiveNotification(defaultBrowser.isDefault ? "O Konstela agora é o navegador padrão"
                                                         : "Não foi possível: " + err, "long")
    }
    function raiseWindow() {
        if (visibility === Window.Minimized) showNormal()
        raise()
        requestActivate()
    }
    property var startUrls: []

    property int currentIndex: 0
    // Downloads anônimos só aparecem em janelas que têm abas anônimas
    readonly property var downloads: hasIncognitoTabs || incognitoWindow ? profiles.downloads
        : profiles.downloads.filter(d => !profiles.privateDownloads.includes(d))
    property var pendingPermissions: []
    property var pendingLogin: null          // {host, user, password, update}
    property var closedUrls: []
    property bool webFullScreen: false
    property bool findVisible: false
    property bool sidebarVisible: false
    property real sidebarWidth: Kirigami.Units.gridUnit * 20
    // Largura da lista de abas verticais (quando ligada em Ajustes)
    property real verticalTabsWidth: Kirigami.Units.gridUnit * 15

    readonly property var currentTab: tabRepeater.count, tabRepeater.itemAt(currentIndex)
    readonly property var currentView: currentTab ? currentTab.view : null

    width: Kirigami.Units.gridUnit * 70
    height: Kirigami.Units.gridUnit * 45
    minimumWidth: Kirigami.Units.gridUnit * 25
    title: (currentTab && !currentTab.isBlank && currentView.title ? T.clean(currentView.title) : "Nova aba")
           + (incognitoWindow ? " — Janela anônima" : "")

    pageStack.initialPage: mainPage
    pageStack.globalToolBar.style: Kirigami.ApplicationHeaderStyle.None

    // ------------------------------------------------------------ perfil
    readonly property WebEngineProfile browserProfile: profiles.browserProfile
    readonly property WebEngineProfile incognitoProfile: profiles.incognitoProfile

    // Fim da sessão anônima (última aba anônima fechada, em qualquer janela)
    Connections {
        target: root.profiles
        function onSessionEnded() {
            root.pendingPermissions = root.pendingPermissions.filter(req => !req.isPrivate)
            if (root.security) root.security.forgetPrivate()
            if (root.active) root.showPassiveNotification("Sessão anônima encerrada: dados apagados")
        }
        function onDownloadsBlocked(host, view) {
            const t = root.tabForView(view)
            if (t) t.anomaly("download-burst", { host: host })
            else if (root.active) root.showPassiveNotification("Downloads em excesso de " + T.plain(host) + " foram bloqueados", "long")
        }
        function onDownloadRefused(view, raw, url) {
            const t = root.tabForView(view)
            if (t) t.anomaly("download-traversal", { raw: raw, url: url, host: T.urlParts(url).host, repeat: true })
            else if (root.active && root.securityLog) {
                root.securityLog.report({ kind: "download-traversal", severity: "alta", title: "Download perigoso bloqueado",
                                          host: T.urlParts(url).host, url: url, summary: "Destino fora da pasta de Downloads",
                                          details: raw }, false)
                root.showPassiveNotification("Download perigoso bloqueado (gravaria fora da pasta de Downloads)", "long")
            }
        }
        // Sem aviso de "Baixando" na janela: o selo pulsante no botão do painel lateral mostra o
        // download em andamento, e o aviso ficava dizendo "Baixando" depois de o arquivo chegar
        function onDownloadFinished(download) {
            const isPrivate = root.profiles.privateDownloads.indexOf(download) >= 0
            // Com o painel do Plasma mostrando os downloads, o aviso de concluído vem de lá
            if (root.plasma && root.plasma.panelDownloads) return
            if (root.active && (!isPrivate || root.hasIncognitoTabs) && download.state === WebEngineDownloadRequest.DownloadCompleted)
                root.showPassiveNotification("Download concluído: " + T.plain(download.downloadFileName),
                                             "long", "Abrir pasta",
                                             () => root.store.openFolder(download.downloadDirectory))
        }
    }

    // Fechar uma janela com várias abas: pergunta antes (como o Konsole e o Dolphin), a menos
    // que a pessoa tenha desligado a pergunta ou a sessão do Plasma esteja terminando
    property bool closeConfirmed: false
    function openTabCount() {
        let n = 0
        for (let i = 0; i < tabs.count; i++) {
            const t = tabRepeater.itemAt(i)
            if (t && !t.isBlank) n++
        }
        return n
    }
    Kirigami.PromptDialog {
        id: closeConfirm
        parent: root.overlay
        property int count: 0
        title: "Fechar " + count + " abas?"
        subtitle: root.incognitoWindow
            ? "Esta janela anônima tem " + count + " abas abertas. Ao fechar, os dados desta sessão anônima são apagados."
            : "Esta janela tem " + count + " abas abertas."
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: "Fechar abas"
                icon.name: "tab-close"
                onTriggered: {
                    if (dontAsk.checked) root.store.setConfirmCloseTabs(false)
                    root.closeConfirmed = true
                    closeConfirm.close()
                    root.close()
                }
            },
            Kirigami.Action {
                text: "Cancelar"
                icon.name: "dialog-cancel"
                onTriggered: closeConfirm.close()
            }
        ]
        QQC2.CheckBox {
            id: dontAsk
            text: "Não perguntar de novo"
        }
        onOpened: dontAsk.checked = false
    }

    // Preencher a senha mesmo com a checagem de segurança reprovando o campo — só no seu clique.
    Kirigami.PromptDialog {
        id: fillConfirm
        parent: root.overlay
        // Sem teto, a largura segue a maior linha do texto e o modal fica largo demais; com o teto,
        // o texto quebra em linhas e fica bem distribuído.
        maximumWidth: Kirigami.Units.gridUnit * 26
        property var theTab: null
        property string theUser: ""
        property string reason: ""
        title: "Preencher a senha mesmo assim?"
        subtitle: "Site: " + (theTab ? theTab.host : "") + "\n\n"
                  + "Por segurança, o Konstela não teve certeza de que o campo de senha é o que você está vendo na página.\n\n"
                  + "Motivo: " + (reason || "campo de login em formato incomum") + ".\n\n"
                  + "Preencher assim mesmo coloca sua senha salva nesse campo. Se este site não for confiável, "
                  + "ele poderia ler a senha sem você perceber. Só continue se você confia neste site e sabe que o campo é real."
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: "Preencher assim mesmo"
                icon.name: "dialog-password"
                onTriggered: {
                    const t = fillConfirm.theTab, u = fillConfirm.theUser
                    fillConfirm.close()
                    if (t) t.fillAnyway(u)
                }
            },
            Kirigami.Action {
                text: "Cancelar"
                icon.name: "dialog-cancel"
                onTriggered: fillConfirm.close()
            }
        ]
    }

    // Fechar a janela: libera as abas (e a contagem de abas anônimas) e avisa o main.py
    onClosing: (close) => {
        if (!closeConfirmed && store.confirmCloseTabs && !windows.isEnding()) {
            const n = openTabCount()
            if (n > 1) {
                close.accepted = false
                closeConfirm.count = n
                // Fechar pela barra de tarefas com outro programa em foco: traz a janela para a
                // frente, senão a pergunta fica numa janela de fundo, sem teclado
                root.raiseWindow()
                if (!closeConfirm.opened) closeConfirm.open()
                return
            }
        }
        saveSession()
        devPanel.close()
        for (let i = 0; i < tabs.count; i++)
            if (tabs.get(i).incognito) profiles.incognitoTabRemoved()
        tabs.clear()
        windows.closed(root)
    }

    ListModel { id: tabs }

    // ------------------------------------------------------------ lógica
    // Chamado por main.py depois de configurar o perfil.
    function start() {
        if (startUrls.length > 0)
            for (const u of startUrls) newTab(store.fixUrl(u), false, startIncognito)
        else
            newTab("", false, startIncognito)
    }

    function newTab(target, background, incognito) {
        if (incognitoWindow) incognito = true
        if (incognito === true) profiles.incognitoTabAdded()
        tabs.append({ initialUrl: target ? target.toString() : "", incognito: incognito === true })
        const index = tabs.count - 1
        if (!background)
            currentIndex = index
        if (!target && !background)
            if (startPage) startPage.focusSearch()   // a página já existe: o foco vai na hora
        return tabRepeater.itemAt(index)
    }

    function closeTab(index) {
        const item = tabRepeater.itemAt(index)
        // Pedidos de permissão da aba que fecha: descartados sem resposta (o Chromium os
        // cancela com a página). deny() aqui gravaria um bloqueio permanente do site.
        if (pendingPermissions.some(r => r.tab === item))
            pendingPermissions = pendingPermissions.filter(r => r.tab !== item)
        const wasIncognito = tabs.get(index).incognito
        if (item && !item.isBlank && !wasIncognito)
            closedUrls = closedUrls.concat([item.pageUrl]).slice(-20)
        // Só a página inicial vazia aberta: Ctrl+W não tem o que fechar (recriar a aba a cada
        // toque travava a janela à toa)
        if (tabs.count === 1 && item && item.isBlank && !incognitoWindow && !item.pending) return
        if (tabs.count === 1) {
            // Janela anônima: fechar a última aba fecha a janela (o onClosing desconta a aba e,
            // se for a última anônima de todas, a sessão é destruída). Abrir uma aba vazia aqui
            // somaria uma aba anônima antes de descontar, e a sessão nunca terminaria.
            if (incognitoWindow) { root.close(); return }
            tabs.remove(0)
            newTab("")
        } else {
            if (index < currentIndex || (index === currentIndex && index === tabs.count - 1))
                currentIndex = currentIndex - 1
            tabs.remove(index)
        }
        // Fechou a última aba anônima (de todas as janelas): a sessão inteira é descartada.
        if (wasIncognito) profiles.incognitoTabRemoved()
    }

    // Desanexa a aba para uma janela nova (arrastar para fora da faixa de abas)
    function detachTab(index, globalX, globalY) {
        const item = tabRepeater.itemAt(index)
        if (!item) return
        const incognito = tabs.get(index).incognito
        const url = item.isBlank ? "" : item.pageUrl
        if (tabs.count === 1 && globalX < 0) return       // única aba e sem posição: nada a fazer
        windows.open(url ? [url] : [], incognito, globalX, globalY, root.width, root.height)
        if (tabs.count === 1) {
            root.close()                                  // era a única: a janela vai junto
            return
        }
        if (index < currentIndex || (index === currentIndex && index === tabs.count - 1))
            currentIndex = currentIndex - 1
        tabs.remove(index)
        if (incognito) profiles.incognitoTabRemoved()
    }

    // ---- arrastar abas entre janelas (o main.py guarda qual aba está sendo arrastada)
    // Soltaram uma aba nesta faixa: da própria janela → reordena; de outra → entra aqui.
    function acceptTabDrop(id, index) {
        const r = windows.dropTab(root, id, index)
        return r === "self" ? Qt.CopyAction : r === "moved" ? Qt.MoveAction : Qt.IgnoreAction
    }
    function moveTabTo(id, index) {
        for (let from = 0; from < tabs.count; from++) {
            const t = tabRepeater.itemAt(from)
            if (!t || t.tabId !== id) continue
            const to = Math.max(0, Math.min(tabs.count - 1, index > from ? index - 1 : index))
            if (to !== from) tabs.move(from, to, 1)
            currentIndex = to
            return
        }
    }
    function insertTransferredTab(url, incognito, index) {
        newTab(url, false, incognito === true)
        const last = tabs.count - 1
        const to = Math.max(0, Math.min(index, last))
        if (to !== last) tabs.move(last, to, 1)
        currentIndex = to
        raiseWindow()
    }
    // Fim do arrasto na janela de origem: a aba foi para outra janela (sai daqui) ou caiu
    // fora de qualquer janela (vira janela nova). Cópia = reordenou aqui mesmo; nada a fazer.
    function finishTabDrag(index, action) {
        windows.endTabDrag()
        if (action === Qt.MoveAction) removeTransferredTab(index)
        else if (action === Qt.IgnoreAction) detachTab(index, -1, -1)
    }
    function removeTransferredTab(index) {
        if (index < 0 || index >= tabs.count) return
        const incognito = tabs.get(index).incognito
        if (tabs.count === 1) {
            root.close()                                  // era a única: a janela vai junto
            return
        }
        if (index < currentIndex || (index === currentIndex && index === tabs.count - 1))
            currentIndex = currentIndex - 1
        tabs.remove(index)
        if (incognito) profiles.incognitoTabRemoved()
    }

    // ---- repouso das abas (economia de memória e processador)
    // A cada 15 s: aba parada há "freezeMinutes" congela; há "discardMinutes" (ou já, se a
    // memória apertar) sai da memória. Só o que o motor recomenda (recommendedState) e nunca a
    // aba atual, nem as que tocam som/vídeo, usam câmera/microfone/tela, carregam ou têm texto
    // digitado não enviado. Memória apertada (< 20% livre): uma aba parada há 30 s por vez, a que
    // mais vale tirar (memória liberada × tempo parada ÷ uso recente); crítica (< 10%): todas as
    // paradas há 5 s. A cada medição, não só a cada 15 s. Aba de fundo gastando processador há
    // 30 s congela antes, quando o computador disputa CPU ou ela come meio núcleo.
    property var lastCurrentTab: null
    onCurrentTabChanged: {
        if (lastCurrentTab && lastCurrentTab !== currentTab) lastCurrentTab.lastActive = Date.now()
        if (currentTab) { currentTab.touchUse(Date.now()); currentTab.wake() }
        lastCurrentTab = currentTab
    }
    function manageTabs(force) {
        const prefs = store.resourcePrefs
        if (!prefs.enabled && !force) return
        const now = Date.now()
        const pressure = resources ? resources.pressure : 0
        const Active = WebEngineView.LifecycleState.Active
        const Frozen = WebEngineView.LifecycleState.Frozen
        const Discarded = WebEngineView.LifecycleState.Discarded
        const sleepers = []
        // Processador: abas de fundo que gastam CPU há 30 s (duas medições) congelam já, sem
        // esperar "freezeMinutes", se o computador está disputando processador (PSI) ou se a aba
        // sozinha come meio núcleo. A aba atual fica com a CPU, sem limite fixo para nada.
        const pidOf = t => (t && !t.pending) ? Number(t.view.renderProcessPid) || 0 : 0
        const shared = {}, busyPids = {}
        for (let i = 0; i < tabs.count; i++) {
            const t = tabRepeater.itemAt(i), pid = pidOf(t)
            if (!pid || t.view.lifecycleState === Discarded) continue
            shared[pid] = (shared[pid] || 0) + 1
            if (i === currentIndex || !t.canSleep) busyPids[pid] = true      // a CPU desse processo é de quem está em uso
        }
        const background = []
        for (let i = 0; i < tabs.count; i++) {
            const t = tabRepeater.itemAt(i)
            if (i !== currentIndex && t && !t.pending && t.canSleep && t.view.lifecycleState === Active && pidOf(t))
                background.push(t)
        }
        const cpu = (resources && background.length) ? resources.cpuOf(background.map(pidOf)) : ({})
        const cpuBusy = resources && background.length ? resources.cpuPressure() >= 10 : false
        for (const t of background) {
            const pid = pidOf(t)
            const pct = busyPids[pid] ? 0 : (cpu[String(pid)] || 0) / (shared[pid] || 1)
            t.hotChecks = (pct >= 25 || (cpuBusy && pct >= 10)) ? t.hotChecks + 1 : 0
            t.hotNow = pct >= 50 || cpuBusy
        }
        for (let i = 0; i < tabs.count; i++) {
            const t = tabRepeater.itemAt(i)
            if (!t || t.pending) continue
            if (i === currentIndex) { t.lastActive = now; continue }
            if (!t.canSleep) { if (!t.view.loading) t.lastActive = Math.max(t.lastActive, now - 60000); continue }
            if (t.view.lifecycleState === Active) t.checkUnsavedInput()
            const idle = now - t.lastActive
            // O motor recomenda "Frozen" para aba ativa e só depois "Discarded"; com memória
            // apertada não dá para esperar: qualquer aba que ele aceite pôr em repouso serve.
            const restable = t.view.recommendedState !== Active
            if (t.view.lifecycleState === Active && restable
                    && (idle > prefs.freezeMinutes * 60000 || (pressure >= 1 && idle > 5000)
                        || (t.hotChecks >= 2 && t.hotNow && idle > 60000)))
                t.view.lifecycleState = Frozen
            if (t.view.lifecycleState !== Discarded && restable && !t.hasUnsavedInput)
                sleepers.push(t)
        }
        // Ordem de saída: mais memória liberada, mais tempo parada e menos uso primeiro. Sem aperto
        // a ordem pouco importa (cada uma sai no seu prazo), então a memória só é medida com aperto.
        const mem = (resources && sleepers.length > 1 && (pressure >= 1 || force)) ? resources.memOf(sleepers.map(pidOf)) : ({})
        const worth = t => {
            const pid = pidOf(t)
            const mb = mem[String(pid)] !== undefined ? mem[String(pid)] / (shared[pid] || 1) : 100
            return (mb + 50) * ((now - t.lastActive) / 60000 + 1) / (1 + 3 * t.useValue(now))
        }
        sleepers.sort((a, b) => worth(b) - worth(a))
        for (const t of sleepers) {
            const idle = now - t.lastActive
            const byTime = prefs.discardMinutes > 0 && idle > prefs.discardMinutes * 60000
            const byMemory = force || (pressure >= 2 && idle > 5000) || (pressure === 1 && idle > 30000)
            if (byTime || byMemory) {
                t.view.lifecycleState = Discarded
                if (pressure === 1 && !force && !byTime) break       // apertada: uma por vez
            }
        }
    }
    Timer { interval: 15000; repeat: true; running: true; onTriggered: root.manageTabs(false) }
    Connections {
        target: root.resources
        function onFreeRequested() { root.manageTabs(true) }
        function onChanged() { if (root.resources.pressure >= 1) root.manageTabs(false) }    // apertada: não espera
    }

    function reopenClosedTab() {
        if (closedUrls.length === 0)
            return
        const target = closedUrls[closedUrls.length - 1]
        closedUrls = closedUrls.slice(0, -1)
        newTab(target)
    }

    function navigate(target, inNewTab) {
        // Nova aba a partir de uma aba anônima continua anônima (nada vaza para o perfil normal)
        if (inNewTab || !currentTab) newTab(target, false, currentTab ? currentTab.incognito : false)
        else currentTab.load(target)
    }

    function handleNewWindow(request, incognito) {
        const background = request.destination === WebEngineNewWindowRequest.InNewBackgroundTab
        const item = newTab("", background, incognito)
        request.openIn(item.view)
    }

    function sidebarItem() { return root.loadNow(sidebarLoader) }
    function openSidebar(section) {
        sidebarItem().section = section
        sidebarVisible = true
    }

    function showSidebar(section) {
        if (sidebarVisible && sidebarLoader.item && sidebarLoader.item.section === section) {
            sidebarVisible = false
            return
        }
        sidebarItem().section = section
        sidebarVisible = true
    }
    // Tamanhos e tempos dos downloads (também usados pelo painel lateral)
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

    // Revogação pedida pelo main.py (desligar, recarregar após "desta vez", fechar o site…)
    Connections {
        target: root.permissions
        function onDropRequested(priv, origin, types) {
            for (let i = 0; i < tabRepeater.count; i++) {
                const t = tabRepeater.itemAt(i)
                if (t && t.incognito === priv) t.dropGrants(origin, types)
            }
        }
    }

    function tabForView(view) {
        if (!view) return null
        for (let i = 0; i < tabRepeater.count; i++) {
            const t = tabRepeater.itemAt(i)
            if (t && t.view === view) return t
        }
        return null
    }

    // ---- permissões: as decisões são do Konstela (main.py → Permissions), não do motor
    function permissionOrigin(p) { return p.origin.toString().replace(/\/$/, "") }
    function handlePermission(permission, tab, priv) {
        const origin = permissionOrigin(permission)
        const type = permission.permissionType
        const d = permissions ? permissions.decision(origin, type, priv) : ""
        if (d === "grant") {
            permission.grant()
            tab.keepGrant(permission, origin, type)
            permissions.granted(origin, type, priv, "always", tab.tabId)
            return
        }
        if (d === "deny") { permission.deny(); return }
        // Insistência: 3 recusas em 2 minutos → recusa sozinho até a página recarregar
        const now = Date.now()
        const recent = tab.permissionDenials.filter(t => now - t < 120000)
        if (recent.length >= 3) {
            permission.deny()
            if (permissions) permissions.resetEngine(origin, type, priv)
            tab.anomaly("permission-spam", { what: permissionWhat(permission), count: recent.length + 1 })
            return
        }
        // Um pedido igual da mesma aba já esperando: não empilha
        if (pendingPermissions.some(r => r.tab === tab && r.permission.permissionType === type
                                    && permissionOrigin(r.permission) === origin)) {
            permission.deny()
            if (permissions) permissions.resetEngine(origin, type, priv)
            return
        }
        pendingPermissions = pendingPermissions.concat([{ permission: permission, isPrivate: priv, tab: tab }])
    }

    function permissionWhat(p) {
        let what = "usar um recurso do sistema"
        const labels = [
            ["MediaAudioCapture", "usar o microfone"],
            ["MediaVideoCapture", "usar a câmera"],
            ["MediaAudioVideoCapture", "usar o microfone e a câmera"],
            ["DesktopVideoCapture", "compartilhar sua tela"],
            ["DesktopAudioVideoCapture", "compartilhar sua tela e o áudio"],
            ["Notifications", "mostrar notificações"],
            ["Geolocation", "saber sua localização"],
            ["ClipboardReadWrite", "acessar a área de transferência"],
            ["MouseLock", "capturar o ponteiro do mouse"],
            ["LocalFontsAccess", "ler as fontes instaladas"],
        ]
        for (const [key, label] of labels) {
            const value = WebEnginePermission.PermissionType[key]
            if (value !== undefined && p.permissionType === value) {
                what = label
                break
            }
        }
        return what
    }
    function permissionText(p) {
        return "<b>" + escapeHtml(p.origin.toString().replace(/\/$/, "")) + "</b> quer " + permissionWhat(p) + "."
    }

    function escapeHtml(t) { return T.escapeHtml(t) }

    // Pedido da aba atual (os de abas em segundo plano esperam ela vir para a frente)
    readonly property var currentPermission: pendingPermissions.find(r => r.tab === currentTab) || null
    onCurrentPermissionChanged: { permissionArm.armed = false; if (currentPermission) permissionArm.restart() }
    Timer {
        id: permissionArm
        property bool armed: false
        interval: 750
        onTriggered: armed = true
    }

    // choice: "once" (desta vez), "always" (sempre neste site), "block" (bloquear), "notnow" (agora não)
    function answerPermission(choice) {
        const req = currentPermission
        if (!req) return
        const p = req.permission
        const origin = permissionOrigin(p), type = p.permissionType
        pendingPermissions = pendingPermissions.filter(r => r !== req)
        if (choice === "once" || choice === "always") {
            p.grant()
            req.tab.keepGrant(p, origin, type)
            if (permissions) permissions.granted(origin, type, req.isPrivate, choice, req.tab.tabId)
        } else {
            p.deny()
            if (choice === "block") {
                if (permissions) permissions.denied(origin, type, req.isPrivate)
            } else {
                // "Agora não": não vira regra; o motor esquece e a contagem anti-insistência sobe
                if (permissions) permissions.resetEngine(origin, type, req.isPrivate)
                req.tab.permissionDenials = req.tab.permissionDenials.concat([Date.now()])
            }
        }
    }

    function setWebFullScreen(on) {
        webFullScreen = on
        // Aviso visível: uma página em tela cheia poderia imitar a interface do navegador.
        if (on) showPassiveNotification("Tela cheia — pressione Esc para sair")
        if (on) root.showFullScreen(); else root.showNormal()
    }

    // ---- senhas
    property int loginCheckId: -1
    property var loginCandidate: null

    // A checagem de segurança barrou um preenchimento que a pessoa pediu (ex.: campo em iframe,
    // shadow DOM ou coberto por algo no layout). Em vez do beco-sem-saída, mostra o motivo e deixa
    // a pessoa decidir, ciente do risco. fillAnyway só é chamado no clique explícito dela.
    function askFillAnyway(tab, reason, user) {
        if (tab !== root.currentTab) return
        fillConfirm.theTab = tab
        fillConfirm.theUser = user || ""
        fillConfirm.reason = reason || ""
        fillConfirm.open()
    }

    function onLoginSubmitted(host, user, password) {
        if (!host || store.isNeverSave(host))
            return
        loginCandidate = { host: host, user: user, password: password }
        if (passwords.hasFor(host)) {
            // Já existe algo salvo: só pergunta se for um usuário novo ou uma senha diferente.
            loginCheckId = Math.floor(Math.random() * 1e9)
            passwords.requestFor(loginCheckId, host, false)
        } else {
            pendingLogin = Object.assign({ update: false }, loginCandidate)
        }
    }

    function answerLogin(action) {
        const l = pendingLogin
        pendingLogin = null
        if (!l) return
        if (action === "save") passwords.save(l.host, l.user, l.password)
        else if (action === "never") store.addNeverSave(l.host)
    }

    // Diálogos, menu da página, gerenciador de tarefas e painel lateral só nascem na primeira vez
    // que são usados: criá-los com cada janela custava ~250 ms (mais num processador simples)
    Loader {
        id: clearLoader
        active: false
        sourceComponent: Component { ClearDataDialog { store: root.store; cleaner: root.cleaner } }
    }
    function clearItem() { clearLoader.active = true; return clearLoader.item }
    Connections {
        target: root.cleaner
        ignoreUnknownSignals: true
        function onDone(text) { if (root.active) root.showPassiveNotification(text) }
    }
    Shortcut { sequences: ["Ctrl+Shift+Del", "Ctrl+Shift+Backspace"]; onActivated: root.clearItem().open() }

    Loader {
        id: masterLoader
        active: false
        sourceComponent: Component { MasterPasswordDialog { passwords: root.passwords } }
    }
    function masterItem() { masterLoader.active = true; return masterLoader.item }
    // Onde abrir um diálogo: na janela de configurações, se é ela que está na frente (senão o
    // diálogo nasceria aqui, atrás dela), ou nesta janela
    function dialogHost() {
        const cfg = settingsView.configWindow
        return cfg && cfg.visible && cfg.active ? cfg.overlay : root.overlay
    }
    function askMasterPassword(mode) {
        const d = masterItem()
        d.parent = dialogHost()
        d.ask(mode)
    }
    function openClearDialog() { clearItem().open() }

    QrDialog { id: qrDialog }

    // ---- Avisos no jeito KDE: mensagem embutida (KMessageWidget/InlineMessage) no alto da
    // página, em vez do balão flutuante do Kirigami no meio da tela. Mesma assinatura do
    // showPassiveNotification, que é substituído aqui para valer em todo o Konstela.
    property var notice: null             // {text, type, actionText, callBack, interval}
    function showPassiveNotification(message, timeout, actionText, callBack) {
        if (!message) return
        const text = String(message)
        let interval = timeout === "long" ? 9000 : (typeof timeout === "number" && timeout > 0 ? timeout : 5000)
        let type = Kirigami.MessageType.Information
        if (/\b(erro|falha|falhou|não foi possível|não respondeu|incorret|inválid)/i.test(text)) type = Kirigami.MessageType.Error
        else if (/\b(bloquead|perigos|excesso|interrompid)/i.test(text)) type = Kirigami.MessageType.Warning
        else if (/\b(concluído|salva|salvo|copiad|enviad|ligada|agora é|escondido)/i.test(text)) type = Kirigami.MessageType.Positive
        notice = { text: text, type: type, actionText: actionText || "", callBack: callBack || null, interval: interval }
        noticeTimer.interval = interval
        noticeTimer.restart()
    }
    function hidePassiveNotification() { notice = null }
    onNoticeChanged: noticeBox.visible = notice !== null
    Timer {
        id: noticeTimer
        onTriggered: if (noticeBox.mouseOver) restart(); else root.notice = null
    }
    Timer {                               // tempo mínimo que o ícone de sync fica visível (anti-piscar)
        id: syncMinTimer
        interval: 1200
        onTriggered: if (!root.syncActive) root.syncShow = false
    }
    function printPage(t) {
        if (!t || t.isBlank || !printer) return
        t.printPage(printer)
    }
    Connections {
        target: root.printer
        function onFinished(ok, message) { if (message) root.showPassiveNotification(message, ok ? "short" : "long") }
    }
    Shortcut { sequence: StandardKey.Print; onActivated: root.printPage(root.currentTab) }
    Shortcut { sequence: StandardKey.Save; onActivated: if (root.currentTab && !root.currentTab.isBlank) root.currentView.triggerWebAction(WebEngineView.SavePage) }
    Loader {
        id: pageMenuLoader
        active: false
        sourceComponent: Component {
            PageMenu {
                id: pageMenu
                store: root.store
                plasma: root.plasma
                profiles: root.profiles
                onOpenInNewTab: (url, incognito) => root.newTab(url, true, incognito)
                onQrRequested: (url, title) => qrDialog.show(url, title)
                onPrintRequested: root.printPage(pageMenu.tab)
                onBlockElementRequested: (x, y) => pageMenu.tab.pickElement(x, y)
                onNotify: (message) => root.showPassiveNotification(message, "short")
            }
        }
    }
    function pageMenuItem() { return root.loadNow(pageMenuLoader) }

    // Seletor de upload limitado às pastas acessíveis (ver UploadPicker.qml)
    Loader {
        id: uploadPickerLoader
        active: false
        sourceComponent: Component { UploadPicker { store: root.store } }
    }
    function uploadPickerItem() { return root.loadNow(uploadPickerLoader) }

    // Salvar arquivo pedido pela página (raro): diálogo padrão, começando em Downloads. No modo
    // isolado ele já fica restrito ao que o sandbox monta.
    FileDialog {
        id: saveFileDialog
        property var request: null
        fileMode: FileDialog.SaveFile
        currentFolder: (root.store && root.store.uploadRoots.length) ? root.store.uploadRoots[0].url : ""
        onAccepted: { if (request) { request.dialogAccept([root.store.localPath(selectedFile.toString())]); request = null } }
        onRejected: { if (request) { request.dialogReject(); request = null } }
    }
    // Upload SEM isolamento: diálogo nativo normal (navega qualquer pasta). fileMode definido na hora.
    FileDialog {
        id: nativeUploadDialog
        property var request: null
        currentFolder: (root.store && root.store.uploadRoots.length) ? root.store.uploadRoots[0].url : ""
        onAccepted: {
            if (!request) return
            const urls = (fileMode === FileDialog.OpenFiles) ? selectedFiles : [selectedFile]
            const paths = []
            for (let i = 0; i < urls.length; i++) paths.push(root.store.localPath(urls[i].toString()))
            request.dialogAccept(paths); request = null
        }
        onRejected: { if (request) { request.dialogReject(); request = null } }
    }
    FolderDialog {
        id: nativeUploadFolder
        property var request: null
        onAccepted: { if (request) { request.dialogAccept([root.store.localPath(selectedFolder.toString())]); request = null } }
        onRejected: { if (request) { request.dialogReject(); request = null } }
    }
    // Liga um Loader e devolve o item já pronto; se ele estava sendo pré-carregado aos poucos,
    // termina a criação agora
    function loadNow(loader) {
        loader.asynchronous = false
        loader.active = true
        return loader.item
    }
    // Painel lateral e menu da página são pré-carregados aos pedaços, sem travar, alguns segundos
    // depois de a janela aparecer: a janela abre mais rápido e o primeiro uso não engasga
    Timer {
        interval: 3000
        running: true
        onTriggered: {
            for (const loader of [sidebarLoader, pageMenuLoader]) {
                if (loader.active) continue
                loader.asynchronous = true
                loader.active = true
            }
        }
    }
    Loader {
        id: taskManagerLoader
        active: false
        sourceComponent: Component { TaskManager { windows: root.windows; resources: root.resources } }
    }
    function openTaskManager() { taskManagerLoader.active = true; taskManagerLoader.item.open() }
    Shortcut { sequence: "Shift+Esc"; onActivated: root.openTaskManager() }

    // Para o gerenciador de tarefas (main.py junta as abas de todas as janelas)
    function tabsInfo() {
        const out = []
        for (let i = 0; i < tabs.count; i++) {
            const t = tabRepeater.itemAt(i)
            if (!t) continue
            const inc = tabs.get(i).incognito
            out.push({
                id: t.tabId, blank: t.isBlank, incognito: inc,
                title: t.isBlank ? (inc ? "Aba anônima" : "Nova aba") : (t.pageTitle || T.displayUrl(t.pageUrl)),
                pid: t.pending ? 0 : Number(t.view.renderProcessPid),
                state: t.pending ? "pending" : t.isBlank ? "active" : ["active", "frozen", "discarded"][t.view.lifecycleState],
                current: i === currentIndex, audible: t.view.recentlyAudible === true, unsaved: t.hasUnsavedInput
            })
        }
        return out
    }
    function tabCommand(id, action) {
        for (let i = 0; i < tabs.count; i++) {
            const t = tabRepeater.itemAt(i)
            if (!t || t.tabId !== id) continue
            if (action === "show") { currentIndex = i; raiseWindow() }
            else if (action === "close") closeTab(i)
            else if (action === "discard" && i !== currentIndex && !t.pending && !t.hasUnsavedInput
                     && t.view.lifecycleState !== WebEngineView.LifecycleState.Discarded)
                t.view.lifecycleState = WebEngineView.LifecycleState.Discarded
            return true
        }
        return false
    }

    SettingsView {
        id: settingsView
        window: root
        store: root.store
        cleaner: root.cleaner
        passwords: root.passwords
        adblock: root.adblock
        permissions: root.permissions
        securityLog: root.securityLog
        defaultBrowser: root.defaultBrowser
        extensions: root.extensions
        plasma: root.plasma
        resources: root.resources
        compactor: root.compactor
        sync: root.sync
        appInfo: root.appInfo
    }
    Connections {
        target: root.sync
        // Login do Nextcloud: abre a página de autorização numa aba (só a janela ativa)
        // Login autorizado: volta às configurações para a senha do cofre
        function onStateChanged() {
            if (root.syncWaiting && root.sync.state !== "login") {
                root.syncWaiting = false
                if (root.sync.state === "needPass") settingsView.open("sync")
            }
            const s = root.sync
            if (s) {
                // Acabei de conectar (login/senha do cofre → ready): mostra o aviso de que está
                // trazendo os dados. Não dispara no arranque normal (checking → ready).
                if (s.state === "ready" && (root._syncPrevState === "login" || root._syncPrevState === "needPass"))
                    root.syncIntro = true
                // 1º sync após conectar terminou (busy caiu): confirma e tira o aviso
                if (root.syncIntro && root._syncWasBusy && !s.busy && s.state === "ready") {
                    root.syncIntro = false
                    root.showPassiveNotification("Nextcloud sincronizado: favoritos e senhas atualizados", "short")
                }
                // Desconectou ou deu erro: não deixa o aviso preso
                if (s.state !== "ready" && s.state !== "checking") root.syncIntro = false
                root._syncPrevState = s.state
                root._syncWasBusy = s.busy
            }
        }
        function onOpenUrl(url) {
            if (!root.syncLoginHere) return
            root.syncLoginHere = false
            root.syncWaiting = true
            root.newTab(url, false, false)
            root.raiseWindow()
        }
        function onMessage(text, isError) { if (root.active || root.syncLoginHere) root.showPassiveNotification(text, isError ? "long" : "short") }
    }
    // Atalho padrão do KDE para "Configurar…"
    Shortcut { sequence: "Ctrl+Shift+,"; onActivated: settingsView.open() }

    Connections {
        target: root.passwords
        function onUnlockRequested() {
            // Todas as janelas recebem o pedido: só a que está na frente abre a caixa (uma só)
            if (root.windows.dialogOwner() !== root) return
            if (masterLoader.item && masterLoader.item.opened) return
            // Tira o foco de qualquer campo da página ANTES de abrir a caixa: senão o Chromium segura
            // o foco do teclado e a senha mestra seria digitada num campo do site sem a pessoa notar.
            if (root.currentTab) root.currentTab.blurPage()
            const d = root.masterItem()
            d.parent = root.dialogHost()
            d.ask()
        }
        function onCredentialsReady(requestId, host, creds) {
            if (requestId !== root.loginCheckId || !root.loginCandidate) return
            root.loginCheckId = -1
            const c = root.loginCandidate
            const existing = creds.find(x => x.user === c.user)
            if (!existing) root.pendingLogin = Object.assign({ update: false }, c)
            else if (existing.password !== c.password) root.pendingLogin = Object.assign({ update: true }, c)
            root.loginCandidate = null
        }
        function onSaved(host, user) { root.showPassiveNotification("Senha salva no KWallet") }
        function onFailed(message) { root.showPassiveNotification("KWallet: " + message, "long") }
        function onInsecureFillBlocked(host) {
            root.showPassiveNotification("Senha salva para HTTPS — não preenchida nesta página sem criptografia (HTTP).", "long")
        }
    }

    ScreenShareDialog { id: screenShareDialog }

    // ---- ferramentas do desenvolvedor
    function inspect(tab, fromMenu) {
        if (devPanel.opened && devPanel.inspectedView === tab.view) return   // já ligado: o Chromium inspeciona
        devPanel.open(tab)
        // Repetir o InspectElement sem um menu de contexto derruba o QtWebEngine (pedido de menu nulo)
        if (fromMenu !== true) return
        inspectAgain.target = tab
        inspectAgain.restart()
    }
    Timer {
        id: inspectAgain
        property var target: null
        interval: 600                       // espera o DevTools carregar e repete o "Inspecionar"
        onTriggered: if (target && devPanel.inspectedView === target.view) target.view.triggerWebAction(WebEngineView.InspectElement)
    }
    Shortcut { sequences: ["F12", "Ctrl+Shift+I"]; onActivated: devPanel.toggle(root.currentTab) }
    Shortcut { sequence: "Ctrl+U"; onActivated: if (root.currentTab) root.currentTab.viewSource() }

    onCurrentViewChanged: {
        if (devPanel.opened && currentTab) devPanel.attach(currentTab)   // as ferramentas seguem a aba atual
        if (startPage) startPage.reset()            // a página inicial é uma só: limpa a busca da outra aba
        // Troca de aba: a barra sempre mostra o endereço da aba nova, mesmo se estava com foco
        urlBar.reset()
        // (a barra só enxerga a aba nova no próximo ciclo)
        Qt.callLater(() => { if (!urlBar.activeFocus || (root.currentTab && root.currentTab.isBlank)) urlBar.reset() })
        // Aba nova/em branco NÃO recebe foco na busca: o cursor não é injetado na barra ao abrir.
        if (findVisible && currentView)
            currentView.findText("")
    }

    Connections {
        target: root.currentView
        ignoreUnknownSignals: true
        function onUrlChanged() { urlBar.sync() }
        function onFindTextFinished(result) {
            findStatus.text = result.numberOfMatches > 0
                ? result.activeMatch + " de " + result.numberOfMatches
                : (findField.text ? "Nada encontrado" : "")
        }
    }

    Connections {
        target: root.extensions
        ignoreUnknownSignals: true
        function onMessage(text) { root.showPassiveNotification(text, "long") }
    }

    Connections {
        target: root.notifier
        function onActivated(origin) {
            for (let i = 0; i < tabs.count; i++) {
                const item = tabRepeater.itemAt(i)
                if (item && item.pageUrl.startsWith(origin)) {
                    root.currentIndex = i
                    break
                }
            }
            root.show()
            root.raise()
            root.requestActivate()
        }
    }

    // -------------------------------------------------------- atalhos
    Shortcut { sequences: [StandardKey.AddTab]; onActivated: root.newTab("") }
    Shortcut { sequence: "Ctrl+Shift+N"; onActivated: root.newTab("", false, true) }
    Shortcut { sequences: [StandardKey.Close]; onActivated: root.closeTab(root.currentIndex) }
    Shortcut { sequence: "Ctrl+Shift+T"; onActivated: root.reopenClosedTab() }
    // Teclas de mídia do teclado (quando a janela está em foco)
    Shortcut { sequences: ["Media Play", "Toggle Media Play/Pause", "Media Pause"]; context: Qt.ApplicationShortcut; onActivated: mediaButton.toggleLatest() }
    Shortcut { sequences: ["Ctrl+Shift+Space"]; onActivated: mediaButton.toggleLatest() }
    Shortcut { sequences: ["Ctrl+L", "Alt+D", "F6"]; onActivated: urlBar.focusAddress() }
    Shortcut { sequences: ["Ctrl+K", "Ctrl+E"]; onActivated: urlBar.startSearch(""); onActivatedAmbiguously: console.warn("Ctrl+K ambíguo") }
    Shortcut { sequences: [StandardKey.Refresh, "Ctrl+R"]; onActivated: root.currentView && root.currentView.reload() }
    Shortcut { sequences: ["Ctrl+Shift+R", "Shift+F5"]; onActivated: root.currentView && root.currentView.triggerWebAction(WebEngineView.ReloadAndBypassCache) }
    Shortcut { sequences: [StandardKey.Back]; onActivated: root.currentView && root.currentView.goBack() }
    Shortcut { sequences: [StandardKey.Forward]; onActivated: root.currentView && root.currentView.goForward() }
    Shortcut { sequence: "Ctrl+D"; onActivated: starButton.clicked() }
    Shortcut { sequences: ["Ctrl+Tab", "Ctrl+PgDown"]; onActivated: root.currentIndex = (root.currentIndex + 1) % tabs.count }
    Shortcut { sequences: ["Ctrl+Shift+Tab", "Ctrl+PgUp"]; onActivated: root.currentIndex = (root.currentIndex - 1 + tabs.count) % tabs.count }
    Repeater {
        model: 9
        delegate: Item {
            required property int index
            Shortcut {
                sequence: "Alt+" + (index + 1)
                onActivated: root.currentIndex = index === 8 ? tabs.count - 1 : Math.min(index, tabs.count - 1)
            }
        }
    }
    Shortcut { sequences: [StandardKey.Find]; onActivated: { root.findVisible = true; findField.forceActiveFocus(); findField.selectAll() } }
    // Zoom da aba atual, pelos níveis padrão (Zoom.js); o indicador na barra de endereço mostra
    function zoomIn() { if (root.currentView) root.currentView.zoomFactor = Zoom.bigger(root.currentView.zoomFactor) }
    function zoomOut() { if (root.currentView) root.currentView.zoomFactor = Zoom.smaller(root.currentView.zoomFactor) }
    function zoomReset() { if (root.currentView) root.currentView.zoomFactor = 1.0 }
    Shortcut { sequences: [StandardKey.ZoomIn, "Ctrl+="]; onActivated: root.zoomIn() }
    Shortcut { sequences: [StandardKey.ZoomOut]; onActivated: root.zoomOut() }
    Shortcut { sequence: "Ctrl+0"; onActivated: root.zoomReset() }
    Shortcut { sequence: "F11"; onActivated: root.visibility === Window.FullScreen ? root.showNormal() : root.showFullScreen() }
    // Ctrl+B fica para o site (negrito em editores web, como no Chrome); favoritos em Ctrl+Shift+O.
    Shortcut { sequence: "Ctrl+Shift+O"; onActivated: root.showSidebar("bookmarks") }
    Shortcut { sequence: "Ctrl+H"; onActivated: root.showSidebar("history") }
    Shortcut { sequences: ["Ctrl+J", "Ctrl+Shift+Y"]; onActivated: root.showSidebar("downloads") }
    Shortcut { sequence: "Ctrl+Shift+P"; onActivated: root.showSidebar("passwords") }
    Shortcut { sequence: "Ctrl+Shift+L"; onActivated: if (root.currentTab) root.currentTab.requestFill("") }
    Shortcut {
        sequence: "Escape"
        enabled: root.webFullScreen && !mediaButton.down
        onActivated: root.currentView.triggerWebAction(WebEngineView.ExitFullScreen)
    }

    // ---------------------------------------------------------- página
    // Página inicial: uma só por janela, montada junto com ela e encaixada na aba vazia que
    // estiver na frente. Abrir aba nova não cria página nenhuma (nada de cartões surgindo).
    // (criada assim que a janela recebe o store; síncrona: aparece inteira, de uma vez)
    readonly property var startPage: startLoader.item
    Loader {
        id: startLoader
        active: root.store !== null
        parent: root.currentTab && root.currentTab.showsStart ? root.currentTab : startPark
        anchors.fill: parent
        z: 1
        visible: parent !== startPark
        sourceComponent: StartPage {
            store: root.store
            incognito: root.currentTab ? root.currentTab.incognito : root.incognitoWindow
            onOpenRequested: (target) => { if (root.currentTab) root.currentTab.load(target) }
            onOpenInNewTabRequested: (target) => root.newTab(target, true, root.currentTab ? root.currentTab.incognito : false)
        }
    }
    Item { id: startPark; visible: false }

    property Kirigami.Page mainPage: Kirigami.Page {
        padding: 0
        globalToolBarStyle: Kirigami.ApplicationHeaderStyle.None

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            TabStrip {
                id: tabStrip
                Layout.fillWidth: true
                visible: !root.webFullScreen && !(root.store && root.store.verticalTabs)
                model: tabs
                tabRepeater: tabRepeater
                currentIndex: root.currentIndex
                activeColor: navBar.Kirigami.Theme.backgroundColor
                audioWaves: !!(root.store && root.store.audioWaves)
                audioWaveStyle: root.store ? root.store.audioWaveStyle : 0
                onSelected: (index) => root.currentIndex = index
                onCloseRequested: (index) => root.closeTab(index)
                onNewTabRequested: root.newTab("")
                onDetachRequested: (index, gx, gy) => root.detachTab(index, gx, gy)
                onTabDragStarting: (index) => {
                    const t = tabRepeater.itemAt(index)
                    if (t) windows.startTabDrag(root, t.tabId, t.isBlank ? "" : t.pageUrl, tabs.get(index).incognito)
                }
                onTabDragFinished: (index, action) => root.finishTabDrag(index, action)
                tabDropHandler: (id, index) => root.acceptTabDrop(id, index)
                onMoveRequested: (from, to) => {
                    const cur = root.currentTab
                    tabs.move(from, to, 1)
                    for (let i = 0; i < tabs.count; i++) if (tabRepeater.itemAt(i) === cur) root.currentIndex = i
                }
            }

            // Navegação
            QQC2.ToolBar {
                id: navBar
                Layout.fillWidth: true
                visible: !root.webFullScreen
                Kirigami.Theme.colorSet: Kirigami.Theme.Window
                Kirigami.Theme.inherit: false
                topPadding: Kirigami.Units.smallSpacing
                bottomPadding: Kirigami.Units.smallSpacing

                RowLayout {
                    anchors.fill: parent
                    spacing: Kirigami.Units.smallSpacing

                    NavButton {
                        id: sidebarButton
                        readonly property int activeDownloads: root.downloads.filter(d => d.state === WebEngineDownloadRequest.DownloadInProgress).length
                        icon.name: root.sidebarVisible ? "sidebar-collapse-left" : "sidebar-expand-left"
                        checkable: true
                        checked: root.sidebarVisible
                        // Com download em andamento, abre direto na lista de downloads
                        onClicked: activeDownloads > 0 && !root.sidebarVisible ? root.openSidebar("downloads")
                                                                                : root.sidebarVisible = !root.sidebarVisible
                        tip: activeDownloads > 0
                             ? (activeDownloads === 1 ? "Baixando 1 arquivo" : "Baixando " + activeDownloads + " arquivos") + "\n"
                               + root.formatBytes(root.profiles.activeReceived)
                               + (root.profiles.activeTotal > 0 ? " de " + root.formatBytes(root.profiles.activeTotal) : "")
                               + (root.profiles.totalSpeed > 0 ? " · " + root.formatBytes(root.profiles.totalSpeed) + "/s" : "")
                               + (root.profiles.activeTotal > 0 && root.profiles.totalSpeed > 0
                                  ? " · " + root.formatEta((root.profiles.activeTotal - root.profiles.activeReceived) / root.profiles.totalSpeed).trim() + " restantes" : "")
                             : "Favoritos, histórico, downloads, senhas e mais (Ctrl+Shift+O)"
                        // Progresso total dos downloads, numa barra fina na base do botão
                        Rectangle {
                            visible: sidebarButton.activeDownloads > 0
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: 3
                            height: 3
                            radius: 1.5
                            color: Qt.alpha(Kirigami.Theme.textColor, 0.2)
                            Rectangle {
                                height: parent.height
                                radius: parent.radius
                                color: Kirigami.Theme.highlightColor
                                width: root.profiles.activeTotal > 0
                                       ? parent.width * Math.min(1, root.profiles.activeReceived / root.profiles.activeTotal) : parent.width
                                Behavior on width { NumberAnimation { duration: 400 } }
                            }
                        }
                        // Selo com o número de downloads em andamento
                        Rectangle {
                            visible: sidebarButton.activeDownloads > 0
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 2
                            width: Math.max(height, badgeText.implicitWidth + 6)
                            height: badgeText.implicitHeight + 2
                            radius: height / 2
                            color: Kirigami.Theme.highlightColor
                            QQC2.Label {
                                id: badgeText
                                anchors.centerIn: parent
                                text: sidebarButton.activeDownloads
                                color: Kirigami.Theme.highlightedTextColor
                                font.pointSize: Kirigami.Theme.smallFont.pointSize * 0.85
                                font.bold: true
                            }
                            SequentialAnimation on opacity {
                                running: sidebarButton.activeDownloads > 0
                                loops: Animation.Infinite
                                NumberAnimation { to: 0.55; duration: 700; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
                            }
                        }
                    }
                    Kirigami.Separator {
                        Layout.fillHeight: true
                        Layout.topMargin: Kirigami.Units.smallSpacing
                        Layout.bottomMargin: Kirigami.Units.smallSpacing
                    }
                    NavButton {
                        icon.name: "go-previous"
                        enabled: root.currentView && root.currentView.canGoBack
                        onClicked: root.currentView.goBack()
                        tip: "Voltar (Alt+←)"
                    }
                    NavButton {
                        icon.name: "go-next"
                        enabled: root.currentView && root.currentView.canGoForward
                        onClicked: root.currentView.goForward()
                        tip: "Avançar (Alt+→)"
                    }
                    NavButton {
                        readonly property bool loading: root.currentView && root.currentView.loading
                        icon.name: loading ? "process-stop" : "view-refresh"
                        enabled: root.currentTab && !root.currentTab.isBlank
                        onClicked: loading ? root.currentView.stop() : root.currentView.reload()
                        tip: loading ? "Parar" : "Recarregar (F5)"
                    }

                    UrlBar {
                        id: urlBar
                        Layout.fillWidth: true
                        store: root.store
                        passwords: root.passwords
                        tab: root.currentTab
                        adblock: root.adblock
                        permissions: root.permissions
                        security: root.security
                        onNavigateRequested: (url, newTab) => root.navigate(url, newTab)
                        onManageEnginesRequested: root.showSidebar("engines")
                        onManagePasswordsRequested: root.showSidebar("passwords")
                        onSitePermissionsRequested: (origin) => {
                            root.sidebarItem().permissionFilter = origin
                            root.openSidebar("permissions")
                        }
                        onFillRequested: (user) => root.currentTab.requestFill(user)
                        onUnlockPasswordsRequested: root.passwords.requestUnlock()
                        onZoomInRequested: root.zoomIn()
                        onZoomOutRequested: root.zoomOut()
                        onZoomResetRequested: root.zoomReset()
                        onEscaped: {
                            urlBar.reset()
                            if (root.currentTab && !root.currentTab.isBlank) root.currentView.forceActiveFocus()
                        }
                    }

                    // Câmera/microfone/tela em uso pelo site da aba atual (fora da barra de endereços)
                    CaptureIndicator {
                        Layout.leftMargin: Kirigami.Units.smallSpacing
                        Layout.rightMargin: Kirigami.Units.smallSpacing
                        Layout.alignment: Qt.AlignVCenter
                        tab: root.currentTab
                        permissions: root.permissions
                        capture: root.capture
                        onSitePermissionsRequested: (origin) => {
                            root.sidebarItem().permissionFilter = origin
                            root.openSidebar("permissions")
                        }
                    }

                    NavButton {
                        id: starButton
                        readonly property bool marked: root.store.bookmarks, root.currentView !== null && root.store.isBookmarked(root.currentView.url.toString())
                        enabled: root.currentTab && !root.currentTab.isBlank
                        icon.name: marked ? "starred-symbolic" : "non-starred-symbolic"
                        icon.color: marked ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.textColor
                        onClicked: if (enabled) root.store.toggleBookmark(root.currentView.url.toString(),
                                                                          root.currentView.title,
                                                                          root.currentTab.iconUrl)
                        tip: marked ? "Remover dos favoritos" : "Adicionar aos favoritos (Ctrl+D)"
                    }
                    NavButton {
                        id: extButton
                        readonly property var withPopup: root.extensions ? root.extensions.items.filter(e => e.enabled && e.popupUrl) : []
                        visible: withPopup.length > 0
                        icon.name: "plugins"
                        tip: "Extensões"
                        down: extMenu.visible || pressed
                        onClicked: extMenu.visible ? extMenu.close() : extMenu.open()

                        QQC2.Menu {
                            id: extMenu
                            modal: false
                            dim: false
                            y: extButton.height
                            closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutsideParent
                            Instantiator {
                                model: extButton.withPopup
                                delegate: QQC2.MenuItem {
                                    required property var modelData
                                    text: modelData.name
                                    icon.name: "plugins"
                                    onTriggered: extPopup.show(modelData)
                                }
                                onObjectAdded: (index, object) => extMenu.insertItem(index, object)
                                onObjectRemoved: (index, object) => extMenu.removeItem(object)
                            }
                            QQC2.MenuSeparator {}
                            QQC2.MenuItem { text: "Gerenciar extensões…"; icon.name: "configure"; onTriggered: root.showSidebar("extensions") }
                        }

                        // Popup da extensão (a "janelinha" que abre ao clicar no ícone)
                        QQC2.Popup {
                            id: extPopup
                            property string popupUrl: ""
                            function show(ext) { popupUrl = ext.popupUrl; open() }
                            y: extButton.height + Kirigami.Units.smallSpacing
                            x: extButton.width - width
                            width: Kirigami.Units.gridUnit * 22
                            height: Kirigami.Units.gridUnit * 28
                            padding: 1
                            onClosed: popupUrl = ""
                            contentItem: Loader {
                                active: extPopup.popupUrl !== ""
                                sourceComponent: WebEngineView {
                                    profile: root.browserProfile
                                    url: extPopup.popupUrl
                                    onWindowCloseRequested: extPopup.close()
                                }
                            }
                        }
                    }
                    NavButton {
                        id: syncButton
                        visible: root.syncShow
                        icon.name: "state-sync"
                        tip: "Sincronizando com o Nextcloud…"
                        onClicked: settingsView.open("sync")
                    }
                    MediaButton {
                        id: mediaButton
                        tabRepeater: tabRepeater
                        tabCount: tabs.count
                        onActivateTab: (index) => root.currentIndex = index
                    }
                    DownloadButton {
                        id: downloadButton
                        count: root.downloads.filter(d => d.state === WebEngineDownloadRequest.DownloadInProgress).length
                        progress: root.profiles.activeTotal > 0
                                  ? Math.min(1, root.profiles.activeReceived / root.profiles.activeTotal) : 0
                        tip: (count === 1 ? "Baixando 1 arquivo" : "Baixando " + count + " arquivos") + "\n"
                             + root.formatBytes(root.profiles.activeReceived)
                             + (root.profiles.activeTotal > 0 ? " de " + root.formatBytes(root.profiles.activeTotal) : "")
                             + (root.profiles.totalSpeed > 0 ? " · " + root.formatBytes(root.profiles.totalSpeed) + "/s" : "")
                             + (root.profiles.activeTotal > 0 && root.profiles.totalSpeed > 0
                                ? " · " + root.formatEta((root.profiles.activeTotal - root.profiles.activeReceived) / root.profiles.totalSpeed).trim() + " restantes" : "")
                        onOpenRequested: root.showSidebar("downloads")   // alterna: reabrir fecha
                    }
                    NavButton {
                        id: menuButton
                        icon.name: "application-menu"
                        down: mainMenu.visible || pressed
                        // Alterna: clicar com o menu aberto fecha (sem precisar esperar).
                        onClicked: mainMenu.visible ? mainMenu.close() : mainMenu.open()
                        tip: "Menu"

                        QQC2.Menu {
                            id: mainMenu
                            modal: false
                            dim: false
                            y: menuButton.height
                            x: menuButton.width - width
                            // Clique no próprio botão não conta como "clique fora".
                            closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutsideParent

                            // Conta do Nextcloud conectada (foto, nome e e-mail); clique abre a sincronização
                            QQC2.MenuItem {
                                id: accountItem
                                readonly property var prof: root.sync ? root.sync.profile : ({})
                                readonly property bool connected: !!root.sync && (root.sync.state === "ready" || root.sync.state === "needPass")
                                visible: !root.incognitoWindow
                                height: visible ? implicitHeight : 0
                                onTriggered: settingsView.open("sync")
                                contentItem: RowLayout {
                                    spacing: Kirigami.Units.smallSpacing * 2
                                    Kirigami.Avatar {
                                        Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                                        Layout.preferredHeight: Layout.preferredWidth
                                        source: accountItem.connected ? (accountItem.prof.avatarUrl || "") : ""
                                        name: accountItem.connected ? (accountItem.prof.title || "") : ""
                                    }
                                    ColumnLayout {
                                        spacing: 0
                                        Layout.fillWidth: true
                                        QQC2.Label {
                                            text: accountItem.connected ? (accountItem.prof.title || "Nextcloud") : "Sincronizar com o Nextcloud"
                                            font.bold: accountItem.connected
                                            textFormat: Text.PlainText
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                        QQC2.Label {
                                            text: !accountItem.connected ? "Favoritos e senhas, cifrados"
                                                  : root.sync.state === "needPass" ? "Falta a senha do cofre"
                                                  : root.sync.error ? "Erro na sincronização"
                                                  : ((accountItem.prof.details || [])[0] || accountItem.prof.server || "")
                                            color: root.sync && root.sync.error && accountItem.connected ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.disabledTextColor
                                            font: Kirigami.Theme.smallFont
                                            textFormat: Text.PlainText
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }
                            }
                            QQC2.MenuSeparator { visible: accountItem.visible; height: visible ? implicitHeight : 0 }

                            HintMenuItem { hint: "Ctrl+T"; text: "Nova aba"; icon.name: "tab-new"; onTriggered: root.newTab("") }
                            HintMenuItem { hint: "Ctrl+Shift+N"; text: "Nova aba anônima"; icon.name: "view-private"; onTriggered: root.newTab("", false, true) }
                            HintMenuItem { hint: "Ctrl+Shift+T"; text: "Reabrir aba fechada"; icon.name: "edit-undo"; enabled: root.closedUrls.length > 0; onTriggered: root.reopenClosedTab() }
                            QQC2.MenuSeparator {}
                            ShareMenu {
                                plasma: root.plasma
                                store: root.store
                                url: root.currentTab && !root.currentTab.isBlank ? root.currentTab.view.url.toString() : ""
                                pageTitle: root.currentTab ? root.currentTab.view.title : ""
                                onQrRequested: (url, title) => qrDialog.show(url, title)
                                onShared: (message) => root.showPassiveNotification(message, "short")
                            }
                            QQC2.MenuSeparator {}
                            QQC2.MenuItem {
                                text: "Modo escuro nas páginas"
                                icon.name: "weather-clear-night"
                                checkable: true
                                checked: root.store.forceDark
                                onTriggered: root.store.setForceDark(checked)
                            }
                            QQC2.MenuSeparator {}
                            HintMenuItem { hint: "Ctrl+F"; text: "Procurar na página"; icon.name: "edit-find"; onTriggered: { root.findVisible = true; findField.forceActiveFocus() } }
                            // Zoom: item normal do menu (clicar volta a 100%), com − porcentagem + à direita,
                            // que mudam o zoom sem fechar o menu
                            QQC2.MenuItem {
                                id: zoomMenuRow
                                readonly property real factor: root.currentView ? root.currentView.zoomFactor : 1
                                text: "Zoom"
                                icon.name: "zoom"
                                enabled: root.currentView !== null
                                onTriggered: root.zoomReset()
                                QQC2.ToolTip.visible: hovered && !zoomOutBtn.hovered && !zoomInBtn.hovered
                                QQC2.ToolTip.text: "Clique para voltar a 100% (Ctrl+0)"
                                QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                                RowLayout {
                                    anchors.right: parent.right
                                    anchors.rightMargin: zoomMenuRow.rightPadding
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 0
                                    QQC2.ToolButton {
                                        id: zoomOutBtn
                                        icon.name: "zoom-out"
                                        display: QQC2.AbstractButton.IconOnly
                                        text: "Diminuir (Ctrl+−)"
                                        enabled: zoomMenuRow.factor > Zoom.LEVELS[0] + 0.001
                                        onClicked: root.zoomOut()
                                        QQC2.ToolTip.visible: hovered; QQC2.ToolTip.text: text
                                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                                    }
                                    QQC2.Label {
                                        text: Zoom.percent(zoomMenuRow.factor)
                                        horizontalAlignment: Text.AlignHCenter
                                        Layout.preferredWidth: Kirigami.Units.gridUnit * 2.8
                                    }
                                    QQC2.ToolButton {
                                        id: zoomInBtn
                                        icon.name: "zoom-in"
                                        display: QQC2.AbstractButton.IconOnly
                                        text: "Aumentar (Ctrl++)"
                                        enabled: zoomMenuRow.factor < Zoom.LEVELS[Zoom.LEVELS.length - 1] - 0.001
                                        onClicked: root.zoomIn()
                                        QQC2.ToolTip.visible: hovered; QQC2.ToolTip.text: text
                                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                                    }
                                }
                            }
                            HintMenuItem { hint: "F11"; text: "Tela cheia"; icon.name: "view-fullscreen"; onTriggered: root.visibility === Window.FullScreen ? root.showNormal() : root.showFullScreen() }
                            QQC2.MenuSeparator {}
                            QQC2.MenuItem { text: "Painel lateral"; icon.name: "sidebar-expand-left"; onTriggered: root.sidebarVisible = true }
                            HintMenuItem { hint: "F12"; text: "Ferramentas do desenvolvedor"; icon.name: "tools"; onTriggered: devPanel.toggle(root.currentTab) }
                            HintMenuItem { hint: "Ctrl+S"; text: "Salvar página como…"; icon.name: "document-save-as"; enabled: root.currentTab && !root.currentTab.isBlank; onTriggered: root.currentView.triggerWebAction(WebEngineView.SavePage) }
                            HintMenuItem { hint: "Ctrl+P"; text: "Imprimir…"; icon.name: "document-print"; enabled: root.currentTab && !root.currentTab.isBlank; onTriggered: root.printPage(root.currentTab) }
                            HintMenuItem { hint: "Ctrl+U"; text: "Ver código-fonte"; icon.name: "text-html"; enabled: root.currentTab && !root.currentTab.isBlank; onTriggered: root.currentTab.viewSource() }
                            HintMenuItem { hint: "Ctrl+Shift+Del"; text: "Apagar dados de navegação…"; icon.name: "edit-clear-history"; onTriggered: root.clearItem().open() }
                            QQC2.MenuSeparator { visible: root.defaultBrowser && !root.defaultBrowser.isDefault }
                            QQC2.MenuItem {
                                visible: root.defaultBrowser && !root.defaultBrowser.isDefault
                                height: visible ? implicitHeight : 0
                                text: "Tornar o Konstela o navegador padrão"
                                icon.name: "starred-symbolic"
                                onTriggered: root.makeDefaultBrowser()
                            }
                            QQC2.MenuSeparator {}
                            HintMenuItem { hint: "Shift+Esc"; text: "Gerenciador de tarefas"; icon.name: "speedometer"; onTriggered: root.openTaskManager() }
                            HintMenuItem { hint: "Ctrl+Shift+,"; text: "Configurar Konstela…"; icon.name: "configure"; onTriggered: settingsView.open() }
                            QQC2.MenuItem { text: "Sobre o Konstela"; icon.name: "help-about"; onTriggered: settingsView.open("about") }
                        }
                    }
                }
            }

            // Progresso de carregamento
            LoadingBar {
                id: progressTrack
                Layout.fillWidth: true
                visible: !root.webFullScreen
                loading: root.currentView !== null && root.currentView.loading
                progress: root.currentView ? root.currentView.loadProgress : 0
            }

            // Aviso do Konstela (ver showPassiveNotification)
            Kirigami.InlineMessage {
                id: noticeBox
                readonly property bool mouseOver: noticeHover.hovered
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.smallSpacing
                visible: false                // controlado em onNoticeChanged (o × do InlineMessage desfaz vínculos)
                type: root.notice ? root.notice.type : Kirigami.MessageType.Information
                text: root.notice ? root.notice.text : ""
                showCloseButton: true
                onVisibleChanged: if (!visible) root.notice = null
                actions: Kirigami.Action {
                    visible: !!(root.notice && root.notice.actionText)
                    text: root.notice ? root.notice.actionText : ""
                    onTriggered: {
                        const cb = root.notice ? root.notice.callBack : null
                        root.notice = null
                        if (typeof cb === "function") cb()
                    }
                }
                HoverHandler { id: noticeHover }
            }

            // Acabei de conectar ao Nextcloud: aviso de que está trazendo os dados (some ao terminar)
            Kirigami.InlineMessage {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.smallSpacing
                visible: root.syncIntro
                type: Kirigami.MessageType.Information
                icon.name: "state-sync"
                text: root.sync && root.sync.busy
                    ? "Conectado ao Nextcloud — trazendo seus favoritos e senhas…"
                    : "Conectado ao Nextcloud — preparando a sincronização…"
            }

            // Pedidos de permissão (microfone, câmera, notificações…)
            // Restaurar as abas da última vez
            Kirigami.InlineMessage {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.smallSpacing
                visible: root.offerRestore && root.windows.restoreCount > 0
                type: Kirigami.MessageType.Information
                icon.name: "tab-duplicate"
                text: (root.windows.restoreCount === 1 ? "Restaurar a aba" : "Restaurar as " + root.windows.restoreCount + " abas")
                      + " da última vez"
                      + (root.windows.restoreWindows > 1 ? " (em " + root.windows.restoreWindows + " janelas)" : "") + "?"
                actions: [
                    Kirigami.Action { text: "Restaurar"; icon.name: "edit-undo"; onTriggered: root.windows.restore(root) },
                    Kirigami.Action { text: "Agora não"; icon.name: "dialog-close"; onTriggered: root.windows.dismissRestore() }
                ]
            }

            Kirigami.InlineMessage {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.smallSpacing
                visible: root.pendingFiles.length > 0
                type: Kirigami.MessageType.Warning
                icon.name: "document-open"
                text: root.pendingFiles.length === 0 ? ""
                    : "Outro programa pediu para abrir " + (root.pendingFiles.length === 1 ? "o arquivo local " : root.pendingFiles.length + " arquivos locais, começando por ")
                      + "<b>" + root.escapeHtml(T.displayUrl(decodeURIComponent(root.pendingFiles[0].url.replace(/^file:\/\//, "")))) + "</b>. Abrir?"
                actions: [
                    Kirigami.Action {
                        text: "Abrir"; icon.name: "document-open"; enabled: fileArm.armed
                        onTriggered: {
                            for (const f of root.pendingFiles) root.newTab(f.url, false, f.isPrivate)
                            root.pendingFiles = []
                        }
                    },
                    Kirigami.Action { text: "Ignorar"; icon.name: "dialog-cancel"; onTriggered: root.pendingFiles = [] }
                ]
            }

            Kirigami.InlineMessage {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.smallSpacing
                visible: root.currentPermission !== null
                type: Kirigami.MessageType.Information
                icon.name: "dialog-question"
                text: root.currentPermission ? root.permissionText(root.currentPermission.permission) : ""
                actions: [
                    // "Permitir" só depois de um instante: um clique já em andamento (ou um site que
                    // pede duplo clique e faz a barra surgir sob o ponteiro) não aceita sem querer
                    Kirigami.Action {
                        text: "Permitir desta vez"; icon.name: "dialog-ok-apply"; enabled: permissionArm.armed
                        tooltip: "Vale até a página recarregar, mudar de site ou a aba fechar"
                        onTriggered: root.answerPermission("once")
                    },
                    Kirigami.Action {
                        text: root.currentPermission && root.currentPermission.isPrivate ? "Permitir nesta sessão anônima" : "Sempre permitir"
                        icon.name: "emblem-favorite"; enabled: permissionArm.armed
                        tooltip: "O site não pergunta de novo (pode ser revogado no cadeado ou no painel Permissões)"
                        onTriggered: root.answerPermission("always")
                    },
                    Kirigami.Action {
                        text: "Bloquear"; icon.name: "dialog-cancel"
                        tooltip: "O site não pode mais pedir isso"
                        onTriggered: root.answerPermission("block")
                    },
                    Kirigami.Action {
                        text: "Agora não"; icon.name: "dialog-close"
                        displayHint: Kirigami.DisplayHint.IconOnly
                        onTriggered: root.answerPermission("notnow")
                    }
                ]
            }

            // Salvar senha no KWallet
            Kirigami.InlineMessage {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.smallSpacing
                visible: root.pendingLogin !== null
                type: root.pendingLogin && root.pendingLogin.host.startsWith("http://") ? Kirigami.MessageType.Warning : Kirigami.MessageType.Positive
                icon.name: "dialog-password"
                text: !root.pendingLogin ? ""
                    : (root.pendingLogin.update ? "Atualizar a senha salva de " : "Salvar a senha de ")
                      + "<b>" + root.escapeHtml(root.pendingLogin.user || "(sem usuário)") + "</b> em <b>" + root.escapeHtml(root.pendingLogin.host) + "</b> no KWallet?"
                      + (root.pendingLogin.host.startsWith("http://") ? "<br>⚠ Esta página não usa HTTPS: a senha trafegou sem criptografia." : "")
                actions: [
                    Kirigami.Action {
                        text: root.pendingLogin && root.pendingLogin.update ? "Atualizar" : "Salvar"
                        icon.name: "document-save"
                        onTriggered: root.answerLogin("save")
                    },
                    Kirigami.Action { text: "Nunca neste site"; icon.name: "dialog-cancel"; onTriggered: root.answerLogin("never") },
                    Kirigami.Action { text: "Agora não"; icon.name: "window-close"; onTriggered: root.answerLogin("later") }
                ]
            }

            // Painel lateral + conteúdo
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Lista de abas na lateral (modo vertical, ligado em Ajustes → Abas)
                VerticalTabStrip {
                    id: verticalTabStrip
                    readonly property bool shown: root.store && root.store.verticalTabs && !root.webFullScreen
                    Layout.fillHeight: true
                    Layout.preferredWidth: shown ? (expanded ? root.verticalTabsWidth : collapsedWidth) : 0
                    Behavior on Layout.preferredWidth { NumberAnimation { duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic } }
                    visible: shown
                    model: tabs
                    tabRepeater: tabRepeater
                    currentIndex: root.currentIndex
                    activeColor: navBar.Kirigami.Theme.backgroundColor
                    collapsed: !!(root.store && root.store.verticalTabsCollapsed)
                    audioWaves: !!(root.store && root.store.audioWaves)
                    audioWaveStyle: root.store ? root.store.audioWaveStyle : 0
                    onCollapseToggled: if (root.store) root.store.setVerticalTabsCollapsed(!root.store.verticalTabsCollapsed)
                    onSelected: (index) => root.currentIndex = index
                    onCloseRequested: (index) => root.closeTab(index)
                    onNewTabRequested: root.newTab("")
                    onDetachRequested: (index, gx, gy) => root.detachTab(index, gx, gy)
                    onMoveRequested: (from, to) => {
                        const cur = root.currentTab
                        tabs.move(from, to, 1)
                        for (let i = 0; i < tabs.count; i++) if (tabRepeater.itemAt(i) === cur) root.currentIndex = i
                    }
                }
                // Borda arrastável para ajustar a largura da lista de abas verticais
                Rectangle {
                    Layout.fillHeight: true
                    implicitWidth: 1
                    visible: verticalTabStrip.visible
                    color: Qt.alpha(Kirigami.Theme.textColor, vtResize.containsMouse || vtResize.pressed ? 0.35 : 0.15)
                    Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
                    MouseArea {
                        id: vtResize
                        anchors.fill: parent
                        anchors.leftMargin: -4
                        anchors.rightMargin: -4
                        hoverEnabled: true
                        cursorShape: Qt.SplitHCursor
                        onPositionChanged: (mouse) => {
                            if (!pressed) return
                            const p = mapToItem(verticalTabStrip.parent, mouse.x, 0)
                            root.verticalTabsWidth = Math.max(Kirigami.Units.gridUnit * 10, Math.min(Kirigami.Units.gridUnit * 28, p.x))
                        }
                    }
                }

                // O painel desliza pela esquerda; a largura anima ao abrir e fechar.
                Item {
                    id: sidebarHolder
                    readonly property bool shown: root.sidebarVisible && !root.webFullScreen
                    Layout.fillHeight: true
                    Layout.preferredWidth: shown ? root.sidebarWidth : 0
                    visible: Layout.preferredWidth > 0
                    clip: true
                    Behavior on Layout.preferredWidth {
                        enabled: !resizeHandle.pressed
                        NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
                    }

                    onShownChanged: if (shown) root.loadNow(sidebarLoader)

                Loader {
                    id: sidebarLoader
                    active: false
                    anchors.fill: parent
                    sourceComponent: Component {
                Sidebar {
                    id: sidebar
                    shown: sidebarHolder.shown
                    width: root.sidebarWidth
                    height: parent.height
                    x: sidebarHolder.width - width          // entra deslizando da esquerda
                    opacity: sidebarHolder.shown ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Kirigami.Units.longDuration } }
                    store: root.store
                    passwords: root.passwords
                    downloads: root.downloads
                    profiles: root.profiles
                    extensions: root.extensions
                    permissions: root.permissions
                    securityLog: root.securityLog
                    onOpenUrl: (url, newTab) => root.navigate(url, newTab)
                    onMasterPasswordRequested: (mode) => root.masterItem().ask(mode)
                    onCloseRequested: root.sidebarVisible = false
                }
                    }
                }
                }

                // Borda arrastável para ajustar a largura do painel
                Rectangle {
                    Layout.fillHeight: true
                    implicitWidth: 1
                    visible: sidebarHolder.visible
                    color: Qt.alpha(Kirigami.Theme.textColor, resizeHandle.containsMouse || resizeHandle.pressed ? 0.35 : 0.15)
                    Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
                    MouseArea {
                        id: resizeHandle
                        anchors.fill: parent
                        anchors.leftMargin: -4
                        anchors.rightMargin: -4
                        hoverEnabled: true
                        cursorShape: Qt.SplitHCursor
                        onPositionChanged: (mouse) => {
                            if (!pressed) return
                            const p = mapToItem(sidebarHolder.parent, mouse.x, 0)
                            root.sidebarWidth = Math.max(Kirigami.Units.gridUnit * 14, Math.min(Kirigami.Units.gridUnit * 40, p.x))
                        }
                    }
                }

                QQC2.SplitView {
                    id: contentSplit
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    orientation: devPanel.dock === "right" ? Qt.Horizontal : Qt.Vertical

                StackLayout {
                    QQC2.SplitView.fillWidth: true
                    QQC2.SplitView.fillHeight: true
                    currentIndex: root.currentIndex

                    Repeater {
                        id: tabRepeater
                        model: tabs
                        delegate: BrowserTab {
                            id: tabDelegate
                            required property int index
                            required property var model
                            store: root.store
                            passwords: root.passwords
                            security: root.security
                            adblock: root.adblock
                            incognito: model.incognito
                            // Onda de áudio na aba: mede o nível em QUALQUER aba que esteja tocando som
                            // (inclusive em segundo plano), com as waves ligadas. Assim a aba que toca pulsa.
                            waveActive: !!(root.store && root.store.audioWaves) && view.recentlyAudible && !root.webFullScreen
                            onOpenInNewTabRequested: (target) => root.newTab(target, true, model.incognito)
                            profile: model.incognito ? root.incognitoProfile : root.browserProfile
                            initialUrl: model.initialUrl
                            onNewWindowRequested: (request) => root.handleNewWindow(request, model.incognito)
                            permissions: root.permissions
                            securityLog: root.securityLog
                            onSecurityLogRequested: root.openSidebar("security")
                            onPermissionRequested: (permission) => root.handlePermission(permission, tabDelegate, model.incognito)
                            onFullScreenToggled: (on) => root.setWebFullScreen(on)
                            onCloseRequested: root.closeTab(index)
                            onLoginSubmitted: (host, user, password) => root.onLoginSubmitted(host, user, password)
                            onFillBlocked: (reason, user) => root.askFillAnyway(tabDelegate, reason, user)
                            onInspectRequested: fromMenu => root.inspect(tabDelegate, fromMenu)
                            onContextMenuRequested: info => root.pageMenuItem().show(tabDelegate, info)
                            onUploadFileRequested: (request, multi, folder) => {
                                // Só o modo isolado limita às pastas acessíveis; sem isolamento o
                                // navegador lê qualquer pasta, então abre o diálogo nativo normal.
                                if (root.appInfo.sandboxed) {
                                    const d = root.uploadPickerItem()
                                    d.parent = root.dialogHost()
                                    d.openFor(request, root.store.uploadRoots, multi, folder)
                                } else if (folder) {
                                    nativeUploadFolder.request = request
                                    nativeUploadFolder.open()
                                } else {
                                    nativeUploadDialog.request = request
                                    nativeUploadDialog.fileMode = multi ? FileDialog.OpenFiles : FileDialog.OpenFile
                                    nativeUploadDialog.open()
                                }
                            }
                            onSaveFileRequested: (request) => { saveFileDialog.request = request; saveFileDialog.open() }
                            onElementBlocked: rule => rule
                                ? root.showPassiveNotification("Elemento escondido em " + tabDelegate.host, 6000,
                                      "Desfazer", () => { root.store.removeUserRule(rule); tabDelegate.view.reload() })
                                : root.showPassiveNotification("Elemento escondido só nesta página (aba anônima não guarda regras)", "short")
                            onScreenShareRequested: request => screenShareDialog.ask(request, tabDelegate.host)
                        }
                    }
                }

                DevToolsPanel {
                    id: devPanel
                    visible: opened
                    QQC2.SplitView.preferredHeight: Kirigami.Units.gridUnit * 16
                    QQC2.SplitView.preferredWidth: Kirigami.Units.gridUnit * 30
                    QQC2.SplitView.minimumHeight: Kirigami.Units.gridUnit * 6
                    QQC2.SplitView.minimumWidth: Kirigami.Units.gridUnit * 16
                }
                }
            }

            // Barra de busca na página
            QQC2.ToolBar {
                Layout.fillWidth: true
                visible: root.findVisible
                position: QQC2.ToolBar.Footer

                RowLayout {
                    anchors.fill: parent
                    Kirigami.SearchField {
                        focusSequences: []    // sem atalho próprio (evita Ctrl+F ambíguo)
                        id: findField
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 18
                        placeholderText: "Procurar na página"
                        autoAccept: false
                        onTextChanged: if (root.currentView) root.currentView.findText(text)
                        Keys.onEscapePressed: findClose.clicked()
                        Keys.onReturnPressed: (event) => {
                            if (!root.currentView) return
                            if (event.modifiers & Qt.ShiftModifier)
                                root.currentView.findText(text, WebEngineView.FindBackward)
                            else
                                root.currentView.findText(text)
                        }
                    }
                    QQC2.ToolButton { icon.name: "go-up"; onClicked: root.currentView.findText(findField.text, WebEngineView.FindBackward) }
                    QQC2.ToolButton { icon.name: "go-down"; onClicked: root.currentView.findText(findField.text) }
                    QQC2.Label { id: findStatus; opacity: 0.7 }
                    Item { Layout.fillWidth: true }
                    QQC2.ToolButton {
                        id: findClose
                        icon.name: "window-close"
                        onClicked: {
                            root.findVisible = false
                            findField.text = ""
                            if (root.currentView) { root.currentView.findText(""); root.currentView.forceActiveFocus() }
                        }
                    }
                }
            }
        }
    }

    component NavButton: QQC2.ToolButton {
        property string tip
        QQC2.ToolTip.text: tip
        QQC2.ToolTip.visible: hovered && tip !== ""
        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
    }
}
