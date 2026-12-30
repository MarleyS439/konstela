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
    // O navegador padrão ou o tema de ícones/Plasma podem ter mudado enquanto a janela estava fora de foco
    onActiveChanged: if (active) {
        if (defaultBrowser) defaultBrowser.refresh()
        if (windows) windows.refreshThemeIcon()
    }
    property var plasma: null               // definido por main.py (integração com o Plasma)
    property var kepler: null               // definido por main.py (painel opcional do Kepler)
    property var appInfo: ({})              // definido por main.py (versões e proteções ativas)
    property var resources: null            // definido por main.py (memória: ResourceMonitor)
    property var compactor: null            // definido por main.py (abas em repouso no zram)
    property bool offerRestore: false       // definido por main.py (só a primeira janela)

    // ---- sessão: abas normais abertas, para restaurar na próxima vez
    function sessionUrls() {
        const out = []
        for (let i = 0; i < tabs.count; i++) {
            const t = tabAt(i)
            if (t && !tabs.get(i).incognito && !t.isBlank) out.push(t.pageUrl)
        }
        return out
    }
    function sessionTitles() {
        const out = []
        for (let i = 0; i < tabs.count; i++) {
            const t = tabAt(i)
            if (t && !tabs.get(i).incognito && !t.isBlank) out.push(t.pageTitle)
        }
        return out
    }
    function sessionGroups() {
        const out = []
        for (let i = 0; i < tabs.count; i++) {
            const t = tabAt(i)
            if (t && !tabs.get(i).incognito && !t.isBlank)
                out.push(t.tabGroupId === "" ? null : { id: t.tabGroupId, name: t.tabGroupName,
                                                        color: t.tabGroupColor, collapsed: t.tabGroupCollapsed })
        }
        return out
    }
    // Abas normais abertas, para o KRunner encontrar e pular direto para elas (anônimas nunca entram)
    function sessionTabs() {
        const out = []
        for (let i = 0; i < tabs.count; i++) {
            const t = tabAt(i)
            if (t && !tabs.get(i).incognito && !t.isBlank)
                out.push({ id: t.tabId, title: t.pageTitle, url: t.pageUrl })
        }
        return out
    }
    property bool sessionDirty: true
    function saveSession() {
        if (incognitoWindow || !sessionDirty) return
        sessionDirty = false
        const urls = [], titles = [], groups = []
        for (let i = 0; i < tabs.count; i++) {
            const t = tabAt(i)
            if (t && !tabs.get(i).incognito && !t.isBlank) {
                urls.push(t.pageUrl)
                titles.push(t.pageTitle)
                groups.push(t.tabGroupId === "" ? null : {
                    id: t.tabGroupId, name: t.tabGroupName,
                    color: t.tabGroupColor, collapsed: t.tabGroupCollapsed
                })
            }
        }
        windows.update(root, urls, currentIndex, titles, groups)
        windows.updateTabs(root, sessionTabs())
    }
    // Pedido do KRunner: mostrar uma aba já aberta
    function activateTab(id) {
        for (let i = 0; i < tabs.count; i++) {
            const t = tabAt(i)
            if (t && t.tabId === id && !tabs.get(i).incognito) {
                currentIndex = i
                raiseWindow()
                return true
            }
        }
        return false
    }
    onCurrentIndexChanged: {
        sessionDirty = true
        if (root.kepler && (root.kepler.busy || root.keplerAutonomous)) {
            if (Date.now() - root._lastKeplerActionMs > 1200) {
                root.kepler.autoPauseByUser("troca de aba")
            }
        }
    }
    Timer { interval: 3000; repeat: true; running: true; onTriggered: root.saveSession() }

    function restoreTabs(urls, current, titles, groups) {
        // Troca a aba vazia inicial pelas abas restauradas. Elas entram sem carregar: só a que
        // ficar visível carrega (BrowserTab.wake); as outras, quando você clicar nelas.
        const onlyBlank = tabs.count === 1 && tabAt(0) && tabAt(0).isBlank
        urls.forEach((u, i) => {
            tabs.append({ initialUrl: "", incognito: false, group: "" })
            const t = createTabItem("", false)
            if (t) { t.lazyTitle = (titles && typeof titles[i] === "string") ? titles[i] : ""; t.lazyUrl = store.fixUrl(u) }
            const g = groups && groups[i]
            if (t && g && g.id) {
                t.tabGroupId = String(g.id)
                t.tabGroupName = String(g.name || "Grupo")
                t.tabGroupColor = tabGroupColors.indexOf(g.color) >= 0 ? g.color : tabGroupColors[0]
                t.tabGroupCollapsed = g.collapsed === true
                const n = parseInt(t.tabGroupName.replace("Grupo ", ""))
                if (n >= nextTabGroupNumber) nextTabGroupNumber = n + 1
            }
        })
        if (onlyBlank) closeTab(0)
        currentIndex = Math.max(0, Math.min(tabs.count - 1, (onlyBlank ? 0 : tabs.count - urls.length) + (current || 0)))
        syncGroups()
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
    property bool startDeferred: false

    property int currentIndex: 0
    property var tabItems: []
    onTabItemsChanged: { sessionDirty = true; pruneTabSelection(); Qt.callLater(syncGroups) }
    function tabAt(index) { return tabItems[index] || null }
    function createTabItem(target, incognito) {
        const item = windows.tabFactory.createTab(tabStack, root, target ? target.toString() : "", incognito === true)
        if (!item) return null
        windows.keepTab(item)
        const next = tabItems.slice()
        next.push(item)
        tabItems = next
        return item
    }
    function closeTabObject(item) {
        const index = tabItems.indexOf(item)
        if (index >= 0) closeTab(index)
    }
    // Downloads anônimos só aparecem em janelas que têm abas anônimas
    readonly property var downloads: hasIncognitoTabs || incognitoWindow ? profiles.downloads
        : profiles.downloads.filter(d => !profiles.privateDownloads.includes(d))
    readonly property int activeDownloadCount: downloads.filter(d => d.state === WebEngineDownloadRequest.DownloadInProgress).length
                                               + (profiles.downloadResume ? profiles.downloadResume.activeCount : 0)
    readonly property real runningReceived: profiles.activeReceived
                                            + (profiles.downloadResume ? profiles.downloadResume.activeReceived : 0)
    readonly property real runningSpeed: profiles.totalSpeed
                                         + (profiles.downloadResume ? profiles.downloadResume.totalSpeed : 0)
    readonly property real runningTotal: {
        const a = profiles.activeDownloads.length > 0
        const b = profiles.downloadResume && profiles.downloadResume.activeCount > 0
        if (a && profiles.activeTotal <= 0) return 0
        if (b && profiles.downloadResume.activeTotal <= 0) return 0
        return (a ? profiles.activeTotal : 0) + (b ? profiles.downloadResume.activeTotal : 0)
    }
    property var pendingPermissions: []
    property var pendingLogin: null          // {host, user, password, update}
    property var closedUrls: []
    property bool webFullScreen: false
    property bool browserFullScreen: false
    property bool _wasMaximizedBeforeFullScreen: false
    property int _prevVisibility: Window.Windowed
    readonly property bool inFullScreen: webFullScreen || browserFullScreen
    onVisibilityChanged: (visibility) => {
        if (_prevVisibility === Window.FullScreen && visibility !== Window.FullScreen && visibility !== Window.Minimized) {
            if (webFullScreen && root.currentView) root.currentView.triggerWebAction(WebEngineView.ExitFullScreen)
            webFullScreen = false
            browserFullScreen = false
        }
        _prevVisibility = visibility
    }
    property bool findVisible: false
    property bool sidebarVisible: false
    property real sidebarWidth: Kirigami.Units.gridUnit * 20
    property bool keplerVisible: false
    property real keplerWidth: Kirigami.Units.gridUnit * 22
    property bool keplerAutonomous: false
    onKeplerAutonomousChanged: {
        if (root.kepler && root.kepler.setKeepScreenAwake) {
            root.kepler.setKeepScreenAwake(root.keplerAutonomous)
        }
    }
    Component.onDestruction: {
        if (root.kepler && root.kepler.setKeepScreenAwake) {
            root.kepler.setKeepScreenAwake(false)
        }
    }
    property bool _keplerAutoHiddenPanel: false
    property bool _keplerWasYoutubePlay: false
    property bool keplerDoneUnread: false
    property var _keplerOpenedTabs: []
    property double _lastKeplerActionMs: 0
    onKeplerVisibleChanged: {
        if (keplerVisible) {
            keplerDoneUnread = false
            _keplerAutoHiddenPanel = false
        }
    }
    // Largura da lista de abas verticais (quando ligada em Ajustes)
    property real verticalTabsWidth: Kirigami.Units.gridUnit * 15

    readonly property var currentTab: tabItems.length, tabAt(currentIndex)
    readonly property var currentView: currentTab ? currentTab.view : null

    // ---- visualização dividida (lado a lado ou empilhada)
    property var splitFirstTab: null
    property var splitSecondTab: null
    property string splitOrientation: "horizontal"   // "horizontal" (lado a lado) | "vertical" (empilhada)
    property real splitRatio: 0.5
    readonly property bool splitActive: splitFirstTab !== null && splitSecondTab !== null
                                        && splitFirstTab !== splitSecondTab
                                        && tabItems.indexOf(splitFirstTab) >= 0
                                        && tabItems.indexOf(splitSecondTab) >= 0
    readonly property bool splitShown: splitActive && isInSplit(currentTab) && !webFullScreen
    function isInSplit(tab) {
        return splitActive && tab !== null && (tab === splitFirstTab || tab === splitSecondTab)
    }
    function openSplitWith(index) {
        const target = tabAt(index)
        if (!target) return
        if (isInSplit(target)) { closeSplit(); return }
        let first = currentTab
        let second = target
        if (!first || first === second) {
            const idx = tabs.count
            const priv = incognitoWindow === true
            tabs.append({ initialUrl: "", incognito: priv, group: "" })
            if (priv) profiles.incognitoTabAdded()
            second = createTabItem("", priv)
            if (!second) {
                tabs.remove(idx)
                if (priv) profiles.incognitoTabRemoved()
                return
            }
            first = tabAt(currentIndex)
            currentIndex = idx
        } else {
            currentIndex = index
        }
        splitFirstTab = first
        splitSecondTab = second
        if (first && first.wake) first.wake()
        if (second && second.wake) second.wake()
        Qt.callLater(tabStack.layoutTabs)
    }
    function toggleSplit() {
        if (splitActive) { closeSplit(); return }
        if (selectedTabs.length === 2) { splitSelectedTabs(); return }
        if (tabs.count > 1) {
            const other = currentIndex + 1 < tabs.count ? currentIndex + 1 : currentIndex - 1
            openSplitWith(other)
        } else {
            openSplitWith(currentIndex)
        }
    }
    function swapSplit() {
        if (!splitActive) return
        const a = splitFirstTab
        splitFirstTab = splitSecondTab
        splitSecondTab = a
    }
    function toggleSplitOrientation() {
        splitOrientation = splitOrientation === "horizontal" ? "vertical" : "horizontal"
    }
    function closeSplit() {
        splitFirstTab = null
        splitSecondTab = null
    }
    function clearSplitIfRemoved(item) {
        if (item && (item === splitFirstTab || item === splitSecondTab)) closeSplit()
    }
    // Abre duas abas já existentes lado a lado, respeitando a ordem delas na faixa.
    function openSplitWithTabs(first, second) {
        if (!first || !second || first === second) return
        const i1 = tabItems.indexOf(first)
        const i2 = tabItems.indexOf(second)
        if (i1 < 0 || i2 < 0) return
        if (i1 > i2) { const a = first; first = second; second = a }
        splitFirstTab = first
        splitSecondTab = second
        // Se a aba atual não é uma das escolhidas, foca o primeiro painel para a divisão aparecer.
        if (currentTab !== first && currentTab !== second) currentIndex = tabItems.indexOf(first)
        if (first.wake) first.wake()
        if (second.wake) second.wake()
        Qt.callLater(tabStack.layoutTabs)
    }

    // ---- seleção múltipla de abas (clique normal, Ctrl+clique, Shift+clique) e grupos
    property var selectedTabs: []          // abas marcadas na faixa (objetos BrowserTab)
    property var selectionAnchorTab: null  // âncora do Shift+clique
    property int nextTabGroupNumber: 1
    readonly property int selectedTabCount: selectedTabs.length
    readonly property bool hasTabSelection: selectedTabs.length > 1
    readonly property bool selectionHasGroup: selectedTabs.some(t => t && t.tabGroupId !== "")
    readonly property var tabGroupColors: ["#3daee9", "#2ec27e", "#e5a50a", "#ff7800", "#e01b24", "#9141ac", "#1a9fd4", "#e66100"]

    function isTabSelected(item) { return selectedTabs.indexOf(item) >= 0 }
    function clearTabSelection() {
        selectedTabs = []
        selectionAnchorTab = null
    }
    function pruneTabSelection() {
        const valid = selectedTabs.filter(t => t && tabItems.indexOf(t) >= 0)
        if (valid.length !== selectedTabs.length) selectedTabs = valid
        if (selectionAnchorTab && tabItems.indexOf(selectionAnchorTab) < 0) selectionAnchorTab = null
    }
    function handleTabClick(index, modifiers) {
        const t = tabAt(index)
        if (!t) return
        if (modifiers & Qt.ShiftModifier) {
            let anchor = selectionAnchorTab
            if (!anchor || tabItems.indexOf(anchor) < 0) anchor = currentTab || t
            const ai = tabItems.indexOf(anchor)
            if (ai < 0) return
            const from = Math.min(ai, index)
            const to = Math.max(ai, index)
            const picked = []
            for (let i = from; i <= to && i < tabItems.length; i++) if (tabItems[i] && !tabItems[i].tabGroupCollapsed) picked.push(tabItems[i])
            selectedTabs = picked
            selectionAnchorTab = anchor
            return
        }
        if (modifiers & Qt.ControlModifier) {
            const picked = selectedTabs.slice()
            const at = picked.indexOf(t)
            if (at >= 0) picked.splice(at, 1)
            else picked.push(t)
            picked.sort((a, b) => tabItems.indexOf(a) - tabItems.indexOf(b))
            selectedTabs = picked
            selectionAnchorTab = picked.length ? t : null
            return
        }
        currentIndex = index
        selectedTabs = [t]
        selectionAnchorTab = t
    }
    // Botão direito: se a aba clicada faz parte de uma seleção múltipla, mantém a seleção;
    // senão, o menu passa a valer só para a aba clicada.
    function prepareTabContext(index) {
        const t = tabAt(index)
        if (!t) return
        if (selectedTabs.length > 1 && selectedTabs.indexOf(t) >= 0) return
        selectedTabs = [t]
        selectionAnchorTab = t
    }
    function selectedTabsInOrder() {
        return selectedTabs.filter(t => tabItems.indexOf(t) >= 0)
                           .sort((a, b) => tabItems.indexOf(a) - tabItems.indexOf(b))
    }
    function groupSelectedTabs() {
        const members = selectedTabsInOrder()
        if (members.length < 2) return
        const n = nextTabGroupNumber++
        const color = tabGroupColors[(n - 1) % tabGroupColors.length]
        const id = "group-" + Date.now().toString(36) + "-" + n
        for (const t of members) {
            t.tabGroupId = id
            t.tabGroupName = "Grupo " + n
            t.tabGroupColor = color
            t.tabGroupCollapsed = false
        }
        clearTabSelection()
        syncGroups()
    }
    function ungroupTabs(items) {
        let changed = false
        for (const t of items || []) {
            if (t && (t.tabGroupId !== "" || t.tabGroupName !== "" || t.tabGroupColor !== "")) {
                t.tabGroupId = ""
                t.tabGroupName = ""
                t.tabGroupColor = ""
                t.tabGroupCollapsed = false
                changed = true
            }
        }
        if (changed) Qt.callLater(syncGroups)
        return changed
    }
    function ungroupSelectedTabs() {
        if (ungroupTabs(selectedTabs)) clearTabSelection()
    }
    function ungroupTab(index) { ungroupTabs([tabAt(index)]) }
    // ---- pastas de abas
    property var groupInfo: ({})       // id → {name, color, collapsed, count}
    function groupMembers(id) { return tabItems.filter(t => t && t.tabGroupId === id) }
    // Mantém os membros de cada grupo juntos (o cabeçalho depende disso) e atualiza o modelo
    function syncGroups() {
        const current = currentTab
        const order = []
        for (const t of tabItems) {
            if (order.indexOf(t) >= 0) continue
            if (t.tabGroupId === "") order.push(t)
            else order.push(...groupMembers(t.tabGroupId))
        }
        if (order.some((t, i) => t !== tabItems[i])) {
            const now = tabItems.slice()
            for (let i = 0; i < order.length; i++) {
                const from = now.indexOf(order[i])
                if (from === i) continue
                tabs.move(from, i, 1)
                now.splice(i, 0, now.splice(from, 1)[0])
            }
            tabItems = now
            if (current) currentIndex = now.indexOf(current)
        }
        const info = {}
        for (let i = 0; i < tabItems.length && i < tabs.count; i++) {
            const t = tabItems[i]
            const id = t.tabGroupId
            tabs.setProperty(i, "group", id)
            if (id === "") continue
            if (!info[id]) info[id] = { name: t.tabGroupName, color: t.tabGroupColor, collapsed: t.tabGroupCollapsed, count: 0 }
            info[id].count++
        }
        groupInfo = info
    }
    function copyGroup(from, to) {
        to.tabGroupId = from.tabGroupId
        to.tabGroupName = from.tabGroupName
        to.tabGroupColor = from.tabGroupColor
        to.tabGroupCollapsed = false
    }
    // Depois de arrastar: entre duas abas de um grupo, entra nele; longe do próprio grupo, sai
    function adoptGroup(item) {
        const i = tabItems.indexOf(item)
        if (i < 0) return
        const prev = tabAt(i - 1), next = tabAt(i + 1)
        const a = prev ? prev.tabGroupId : "", b = next ? next.tabGroupId : ""
        const g = item.tabGroupId
        if (a !== "" && a === b) { if (g !== a) { setGroupCollapsed(a, false); copyGroup(prev, item) } }
        else if (g !== "" && a !== g && b !== g && groupMembers(g).length > 1) ungroupTabs([item])
        Qt.callLater(syncGroups)
    }
    function groupRange(id) {
        const at = groupMembers(id).map(t => tabItems.indexOf(t))
        return { first: Math.min(...at), last: Math.max(...at) }
    }
    // Aba solta depois de arrastada na própria faixa
    function releaseTab(from, to, steps) {
        const item = tabAt(from)
        if (!item) return
        const g = item.tabGroupId
        if (g !== "") {
            const r = groupRange(g)
            const fromEdge = (steps < 0 && from === r.first) || (steps > 0 && from === r.last)
            if (fromEdge || to < r.first || to > r.last) {
                ungroupTabs([item])
                // um passo a partir da ponta: só sai do grupo, sem trocar de lugar
                if (fromEdge && Math.abs(steps) === 1) return
            }
        }
        if (to !== from) reorderTab(from, to)
    }
    function setGroupCollapsed(id, collapsed) {
        const members = groupMembers(id)
        if (collapsed && members.indexOf(currentTab) >= 0) {
            // a aba atual não pode ficar escondida: vai para a visível mais próxima
            const free = t => t.tabGroupId !== id && !t.tabGroupCollapsed
            const other = tabItems.slice(currentIndex + 1).find(free) || tabItems.slice(0, currentIndex).reverse().find(free)
            if (other) currentIndex = tabItems.indexOf(other)
            else if (!newTab("")) return
        }
        if (collapsed && members.some(t => t === splitFirstTab || t === splitSecondTab)) closeSplit()
        for (const t of members) t.tabGroupCollapsed = collapsed
        clearTabSelection()
        syncGroups()
    }
    function toggleGroup(id) { const g = groupInfo[id]; if (g) setGroupCollapsed(id, !g.collapsed) }
    function newTabInGroup(id) {
        const first = groupMembers(id)[0]
        if (!first) return
        setGroupCollapsed(id, false)
        const item = newTab("")
        if (item) { copyGroup(first, item); syncGroups() }
    }
    function suspendGroup(id) {
        setGroupCollapsed(id, true)
        Qt.callLater(() => groupMembers(id).forEach(t => t.suspend()))
    }
    function closeGroup(id) {
        const members = groupMembers(id)
        if (members.length === tabItems.length && !newTab("")) return
        members.forEach(t => closeTabObject(t))
    }
    property string menuGroupId: ""
    function openGroupMenu(id) { menuGroupId = id; groupMenu.popup() }
    QQC2.Menu {
        id: groupMenu
        QQC2.MenuItem { text: "Nova aba no grupo"; icon.name: "tab-new"; onTriggered: root.newTabInGroup(root.menuGroupId) }
        QQC2.MenuItem { text: "Renomear…"; icon.name: "edit-rename"; onTriggered: renameGroupDialog.openFor(root.menuGroupId) }
        QQC2.Menu {
            title: "Cor"
            Repeater {
                model: ["Azul", "Verde", "Amarelo", "Laranja", "Vermelho", "Roxo"]
                delegate: QQC2.MenuItem {
                    required property int index
                    required property string modelData
                    text: modelData
                    onTriggered: {
                        for (const t of root.groupMembers(root.menuGroupId)) t.tabGroupColor = root.tabGroupColors[index]
                        root.syncGroups()
                    }
                }
            }
        }
        QQC2.MenuItem { text: "Recolher e suspender"; icon.name: "media-playback-pause"; onTriggered: root.suspendGroup(root.menuGroupId) }
        QQC2.MenuSeparator {}
        QQC2.MenuItem { text: "Desagrupar"; icon.name: "list-remove"; onTriggered: root.ungroupTabs(root.groupMembers(root.menuGroupId)) }
        QQC2.MenuItem { text: "Fechar grupo"; icon.name: "window-close"; onTriggered: root.closeGroup(root.menuGroupId) }
    }
    Kirigami.PromptDialog {
        id: renameGroupDialog
        property string groupId: ""
        title: "Renomear grupo"
        standardButtons: QQC2.Dialog.Ok | QQC2.Dialog.Cancel
        function openFor(id) {
            groupId = id
            nameField.text = root.groupInfo[id] ? root.groupInfo[id].name : ""
            open()
            nameField.forceActiveFocus()
            nameField.selectAll()
        }
        onAccepted: {
            const name = nameField.text.trim().slice(0, 40)
            if (!name) return
            for (const t of root.groupMembers(groupId)) t.tabGroupName = name
            root.syncGroups()
        }
        QQC2.TextField { id: nameField; maximumLength: 40; onAccepted: renameGroupDialog.accept() }
    }

    function splitSelectedTabs() {
        const members = selectedTabsInOrder()
        if (members.length !== 2) return
        openSplitWithTabs(members[0], members[1])
        clearTabSelection()
    }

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
    // Downloads retomados após reiniciar (DownloadResume)
    Connections {
        target: root.profiles.downloadResume
        function onFinished(name, path) {
            if (!root.active) return
            root.showPassiveNotification("Download concluído: " + T.plain(name),
                                         "long", "Abrir pasta",
                                         () => root.store.openFolder(path.substring(0, path.lastIndexOf("/"))))
        }
    }

    // Fechar uma janela com várias abas: pergunta antes (como o Konsole e o Dolphin), a menos
    // que a pessoa tenha desligado a pergunta ou a sessão do Plasma esteja terminando
    property bool closeConfirmed: false
    function openTabCount() {
        let n = 0
        for (let i = 0; i < tabs.count; i++) {
            const t = tabAt(i)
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
        screenShareDialog.close()
        devPanel.close()
        for (let i = 0; i < tabs.count; i++)
            if (tabs.get(i).incognito) profiles.incognitoTabRemoved()
        const closingTabs = tabItems.slice()
        tabItems = []
        tabs.clear()
        for (const item of closingTabs) if (item) item.destroy()
        windows.closed(root)
    }

    ListModel { id: tabs }

    // ------------------------------------------------------------ lógica
    // Chamado por main.py depois de configurar o perfil.
    function start() {
        if (startUrls.length > 0)
            for (const u of startUrls) newTab(store.fixUrl(u), false, startIncognito)
        else if (!startDeferred)
            newTab("", false, startIncognito)
    }

    function newTab(target, background, incognito) {
        if (incognitoWindow) incognito = true
        if (incognito === true) profiles.incognitoTabAdded()
        tabs.append({ initialUrl: target ? target.toString() : "", incognito: incognito === true, group: "" })
        const item = createTabItem(target, incognito)
        const index = tabs.count - 1
        if (!item) { tabs.remove(index); if (incognito === true) profiles.incognitoTabRemoved(); return null }
        if (!background) currentIndex = index
        if (!target && !background && item.focusStartSearch)
            item.focusStartSearch()   // a página da aba já está carregando; o foco vai nela
        return item
    }

    function closeTab(index) {
        const item = tabAt(index)
        clearSplitIfRemoved(item)
        if (devPanel.tab === item) devPanel.close()
        if (screenShareDialog.ownerTab === item) screenShareDialog.close()
        // Pedidos de permissão da aba que fecha: descartados sem resposta (o Chromium os
        // cancela com a página). deny() aqui gravaria um bloqueio permanente do site.
        if (pendingPermissions.some(r => r.tab === item))
            pendingPermissions = pendingPermissions.filter(r => r.tab !== item)
        const wasIncognito = tabs.get(index).incognito
        if (item && !item.isBlank && !wasIncognito && item.pageUrl !== "")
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
            tabItems = []
            if (item) item.destroy()
            newTab("")
        } else {
            if (index < currentIndex || (index === currentIndex && index === tabs.count - 1))
                currentIndex = currentIndex - 1
            const next = tabItems.slice()
            next.splice(index, 1)
            tabItems = next
            tabs.remove(index)
            if (item) item.destroy()
        }
        // Fechou a última aba anônima (de todas as janelas): a sessão inteira é descartada.
        if (wasIncognito) profiles.incognitoTabRemoved()
    }

    // Desanexa a mesma BrowserTab para outra janela; a WebEngineView continua viva e não navega de novo.
    function detachTab(index, globalX, globalY) {
        const item = tabAt(index)
        if (!item) return
        if (tabs.count === 1 && globalX < 0) return       // única aba e sem posição: nada a fazer
        if (tabs.count > 1) ungroupTabs([item])            // saiu da janela: sai do grupo
        const detached = windows.openForTransfer(tabs.get(index).incognito, globalX, globalY, root.width, root.height)
        if (detached) detached.insertTransferredTab(item, 0)
    }

    // ---- arrastar abas entre janelas (o main.py guarda qual aba está sendo arrastada)
    // Soltaram uma aba nesta faixa: da própria janela → reordena; de outra → entra aqui.
    function acceptTabDrop(id, index) {
        const r = windows.dropTab(root, id, index)
        return r === "self" ? Qt.CopyAction : r === "moved" ? Qt.MoveAction : Qt.IgnoreAction
    }
    function reorderTab(from, to) {
        if (from < 0 || from >= tabs.count || to < 0 || to >= tabs.count || from === to) return
        const current = currentTab
        tabs.move(from, to, 1)
        const next = tabItems.slice()
        next.splice(to, 0, next.splice(from, 1)[0])
        tabItems = next
        for (let i = 0; i < tabItems.length; i++) if (tabItems[i] === current) currentIndex = i
        adoptGroup(next[to])
    }
    function moveTabTo(id, index) {
        for (let from = 0; from < tabs.count; from++) {
            const t = tabAt(from)
            if (!t || t.tabId !== id) continue
            if (t.tabGroupId !== "") {
                const r = groupRange(t.tabGroupId)
                if (index < r.first || index > r.last) ungroupTabs([t])
            }
            const to = Math.max(0, Math.min(tabs.count - 1, index > from ? index - 1 : index))
            if (to !== from) {
                tabs.move(from, to, 1)
                const next = tabItems.slice()
                next.splice(to, 0, next.splice(from, 1)[0])
                tabItems = next
            }
            currentIndex = to
            adoptGroup(t)
            return
        }
    }
    function insertTransferredTab(item, index) {
        if (!item || !item.hostWindow || item.hostWindow === root) return
        const source = item.hostWindow
        const from = source.tabItems.indexOf(item)
        if (from < 0) return
        const to = Math.max(0, Math.min(index, tabs.count))
        const incognito = item.incognito === true

        // Reparenta primeiro: a janela de origem pode fechar quando esta era sua única aba.
        source.ungroupTabs([item])
        item.hostWindow = root
        item.parent = tabStack
        tabs.insert(to, { initialUrl: "", incognito: incognito, group: "" })
        const next = tabItems.slice()
        next.splice(to, 0, item)
        tabItems = next

        const requests = source.pendingPermissions.filter(req => req.tab === item)
        source.pendingPermissions = source.pendingPermissions.filter(req => req.tab !== item)
        pendingPermissions = pendingPermissions.concat(requests)
        source.completeTabTransfer(item)

        currentIndex = to
        adoptGroup(item)
        raiseWindow()
        item.view.forceActiveFocus()
        saveSession()
    }
    function completeTabTransfer(item) {
        const index = tabItems.indexOf(item)
        if (index < 0) return
        clearSplitIfRemoved(item)
        const oldCurrent = currentIndex
        const wasCurrent = index === oldCurrent
        const next = tabItems.slice()
        next.splice(index, 1)
        tabItems = next
        tabs.remove(index)
        if (tabs.count === 0) {
            currentIndex = 0
            root.close()
        } else {
            currentIndex = oldCurrent > index ? oldCurrent - 1
                         : wasCurrent ? Math.min(index, tabs.count - 1) : oldCurrent
            saveSession()
        }
    }
    // A transferência já removeu a aba da origem ao inserir o mesmo objeto no destino.
    function finishTabDrag(index, action) {
        windows.endTabDrag()
        if (action === Qt.IgnoreAction) detachTab(index, -1, -1)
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
        if (currentTab && currentTab.tabGroupCollapsed) setGroupCollapsed(currentTab.tabGroupId, false)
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
        const inSplit = t => root.splitShown && root.isInSplit(t)
        const shared = {}, busyPids = {}
        for (let i = 0; i < tabs.count; i++) {
            const t = tabAt(i), pid = pidOf(t)
            if (!pid || t.view.lifecycleState === Discarded) continue
            shared[pid] = (shared[pid] || 0) + 1
            if (i === currentIndex || inSplit(t) || !t.canSleep) busyPids[pid] = true      // a CPU desse processo é de quem está em uso
        }
        const background = []
        for (let i = 0; i < tabs.count; i++) {
            const t = tabAt(i)
            if (i !== currentIndex && !inSplit(t) && t && !t.pending && t.canSleep && t.view.lifecycleState === Active && pidOf(t))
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
            const t = tabAt(i)
            if (!t || t.pending) continue
            if (i === currentIndex || inSplit(t)) { t.lastActive = now; continue }
            if (!t.canSleep) { if (!t.view.loading) t.lastActive = Math.max(t.lastActive, now - 60000); continue }
            const idle = now - t.lastActive
            if (t.view.lifecycleState === Active && (idle > 20000 || pressure >= 1)) t.checkUnsavedInput()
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

    function navigate(target, inNewTab, inBackground) {
        // Nova aba a partir de uma aba anônima continua anônima (nada vaza para o perfil normal)
        if (inNewTab || !currentTab) newTab(target, !!inBackground, currentTab ? currentTab.incognito : false)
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

    function setKeplerAutonomousActive(isYoutube) {
        if (!root.store || !root.store.keplerEnabled || !root.kepler || !root.kepler.busy) return
        if (isYoutube) root._keplerWasYoutubePlay = true
        if (!root.keplerAutonomous) {
            root.keplerAutonomous = true
            root._keplerWasYoutubePlay = !!isYoutube
            const hideDuringResearch = !root.store || root.store.keplerHideDuringResearch !== false
            if (hideDuringResearch && root.keplerVisible) {
                root._keplerAutoHiddenPanel = true
                root.keplerVisible = false
            }
        }
    }

    function openKeplerTab(url, privateTab) {
        root._lastKeplerActionMs = Date.now()
        const t = root.newTab(url, false, !!privateTab)
        if (t) {
            const list = root._keplerOpenedTabs.slice()
            list.push(t)
            root._keplerOpenedTabs = list
        }
        return t
    }

    function closeKeplerResearchTabs() {
        const keep = root.currentTab
        const toClose = root._keplerOpenedTabs.slice()
        for (let i = 0; i < toClose.length; i++) {
            const t = toClose[i]
            if (!t || t === keep) continue
            const idx = root.tabItems.indexOf(t)
            if (idx >= 0) root.closeTab(idx)
        }
        root._keplerOpenedTabs = keep ? [keep] : []
    }

    function toggleKepler() {
        if (!root.store || !root.store.keplerEnabled) return
        keplerVisible = !keplerVisible
        if (keplerVisible) {
            keplerDoneUnread = false
            _keplerAutoHiddenPanel = false
            if (keplerLoader) keplerLoader.active = true
            if (root.kepler) root.kepler.ensureStarted()
        }
    }

    function toggleKeplerVoice() {
        if (!root.store || !root.store.keplerEnabled || !root.kepler) return
        keplerVisible = true
        if (keplerLoader) keplerLoader.active = true
        root.kepler.ensureStarted()
        if (root.currentTab && !root.currentTab.isBlank) {
            extractActivePageContext((ctx) => root.kepler.toggleListen(ctx || ({})))
        } else {
            root.kepler.toggleListen(({}))
        }
    }

    function askKeplerAboutSelection(action, selectedText, pageUrl, pageTitle) {
        if (!root.store || !root.store.keplerEnabled || !root.kepler) return
        const clean = String(selectedText || "").trim()
        if (!clean) return
        keplerVisible = true
        keplerDoneUnread = false
        _keplerAutoHiddenPanel = false
        if (keplerLoader) keplerLoader.active = true
        root.kepler.ensureStarted()
        const promptText = action === "explain"
            ? "Explique o trecho selecionado de forma clara e simples."
            : "Resuma o trecho selecionado de forma clara e objetiva."
        root.kepler.sendMessage(promptText, {
            url: String(pageUrl || ""),
            title: String(pageTitle || ""),
            selection: clean.slice(0, 6000),
            text: "",
            attach: true
        })
    }

    property var _keplerLoadJob: null
    Timer {
        id: keplerLoadTimer
        interval: 180
        repeat: true
        running: false
        onTriggered: {
            const job = root._keplerLoadJob
            if (!job) { running = false; return }
            const tab = root.currentTab
            const view = tab ? tab.view : null
            if (view && view.loading) job.seenLoading = true
            const timedOut = Date.now() >= job.deadline
            const settled = !tab || tab.isBlank || !view || (!view.loading && (job.seenLoading || Date.now() >= job.minWait))
            if (timedOut || settled) {
                running = false
                root._keplerLoadJob = null
                const cb = job.callback
                if (cb) cb()
            }
        }
    }

    property var _keplerYtJob: null
    Timer {
        id: keplerYtTimer
        interval: 450
        repeat: true
        running: false
        onTriggered: {
            const job = root._keplerYtJob
            if (!job) { running = false; return }
            const tab = root.currentTab
            if (!tab || tab.isBlank || !tab.view) {
                running = false
                root._keplerYtJob = null
                root.kepler.replyBrowserRequest(job.reqId, { error: "A aba do YouTube foi fechada." })
                return
            }
            job.tries += 1
            const js = "(function(){"
                     + "var a=document.querySelector('ytd-video-renderer a#video-title[href*=\"/watch\"], a#video-title[href*=\"/watch\"], ytd-video-renderer a[href*=\"/watch\"]');"
                     + "if(!a||!a.href)return {pending:true};"
                     + "var t=(a.getAttribute('title')||a.innerText||a.getAttribute('aria-label')||'vídeo no YouTube').replace(/\\s+/g,' ').trim().slice(0,100);"
                     + "a.scrollIntoView({block:'center'});"
                     + "a.click();"
                     + "return {played:t,href:a.href};})()"
            tab.view.runJavaScript(js, function(res) {
                if (root._keplerYtJob !== job) return
                if (res && res.href) {
                    keplerYtTimer.stop()
                    root._keplerYtJob = null
                    waitForKeplerTabReady(3000, 600, () => {
                        const safeAfter = checkKeplerTabSafe(root.currentTab)
                        if (!safeAfter.ok) {
                            root.kepler.replyBrowserRequest(job.reqId, { error: safeAfter.reason })
                            return
                        }
                        root.kepler.replyBrowserRequest(job.reqId, {
                            played: res.played || "vídeo no YouTube",
                            url: res.href,
                            title: root.currentTab ? root.currentTab.pageTitle : ""
                        })
                    })
                } else if (job.tries >= 7) {
                    keplerYtTimer.stop()
                    root._keplerYtJob = null
                    extractActivePageContext((ctx) => root.kepler.replyBrowserRequest(job.reqId, ctx || ({})), true)
                }
            })
        }
    }

    function waitForKeplerTabReady(maxMs, minMs, callback) {
        keplerLoadTimer.stop()
        const tab = root.currentTab
        const now = Date.now()
        root._keplerLoadJob = {
            deadline: now + maxMs,
            minWait: now + minMs,
            seenLoading: !!(tab && tab.view && tab.view.loading),
            callback: callback
        }
        keplerLoadTimer.start()
    }

    function checkKeplerTargetSecurity(rawUrl) {
        const u = String(rawUrl || "").trim()
        if (!u) return { ok: false, reason: "Endereço vazio." }
        if (/[\x00-\x1f\x7f]/.test(u)) {
            return { ok: false, reason: "Endereço inválido bloqueado (caracteres de controle)." }
        }
        if (!/^https:\/\//i.test(u)) {
            return { ok: false, reason: "Navegação automática bloqueada: o Kepler só entra em sites HTTPS confiáveis." }
        }
        const parts = T.urlParts(u)
        if (parts.userinfo && parts.userinfo !== "") {
            return { ok: false, reason: "Endereço suspeito bloqueado (userinfo disfarçado na URL)." }
        }
        const host = String(parts.host || "").toLowerCase().replace(/^\[|\]$/g, "")
        if (!host || host === "localhost" || host === "localhost.localdomain" || host.endsWith(".local")) {
            return { ok: false, reason: "Acesso automático a endereço local bloqueado por segurança." }
        }
        if (host.split(".").some(lbl => lbl.startsWith("xn--"))) {
            return { ok: false, reason: "Endereço suspeito bloqueado (domínio punycode/IDN)." }
        }
        if (/^(?:127\.|10\.|0\.|169\.254\.|192\.168\.|172\.(?:1[6-9]|2\d|3[01])\.|::1$|fe80:|fc|fd)/i.test(host)
                || /^::ffff:(?:127\.|10\.|0\.|169\.254\.|192\.168\.|172\.(?:1[6-9]|2\d|3[01])\.)/i.test(host)) {
            return { ok: false, reason: "Acesso automático a rede privada ou loopback bloqueado por segurança." }
        }
        if (root.adblock && root.adblock.isHostBlocked(u)) {
            return { ok: false, reason: "Site bloqueado pelos filtros de proteção do Konstela." }
        }
        return { ok: true, reason: "" }
    }

    function checkKeplerTabSafe(tab) {
        if (!tab || tab.isBlank || !tab.view) {
            return { ok: false, reason: "Nenhuma página aberta nesta aba." }
        }
        if (tab.alert !== null) {
            return { ok: false, reason: "Interação bloqueada: o Konstela detectou um alerta de segurança nesta página." }
        }
        if (tab.certError !== null) {
            return { ok: false, reason: "Interação bloqueada: o certificado HTTPS desta página não é confiável." }
        }
        if (tab.netError !== null) {
            return { ok: false, reason: "Não foi possível usar a página porque houve erro de carregamento." }
        }
        return checkKeplerTargetSecurity(tab.pageUrl)
    }

    function keplerHasSensitiveText(val) {
        const s = String(val || "")
        if (/\b\d{3}\.?\d{3}\.?\d{3}-?\d{2}\b/.test(s)) return true          // CPF
        if (/\b\d{2}\.?\d{3}\.?\d{3}\/?\d{4}-?\d{2}\b/.test(s)) return true  // CNPJ
        if (/\b(?:\d[ -]*?){13,19}\b/.test(s)) return true                   // cartão
        if (/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/.test(s)) return true // e-mail
        return false
    }

    function keplerPageJs(includeElements) {
        const scanEls = includeElements
            ? "var mainRoot=document.querySelector('main,article,[role=\"main\"],#search,#rso,#results,.results,.ui-search-results')||document.body;"
            + "var els=[],seenEls=new Set(),domEls=[];"
            + "var sensRe=/\\b(?:password|passwd|senha|pin|cvv|cvc|cpf|cnpj|rg|ssn|passport|passaporte|e-?mail|telefone|phone|celular|mobile|cep|postal|zip|address|endere[cç]o|rua|bairro|pix|agencia|banco|otp|2fa|token|secret|segredo|nascimento|birth|cartao|cart[aã]o|credit|debit)\\b/i;"
            + "var riskRe=/(finalizar(\\s+a)?\\s*compra|finalizar\\s*pedido|concluir\\s*compra|confirmar\\s*compra|fechar\\s*pedido|efetuar\\s*pagamento|realizar\\s*pagamento|pagar\\s*agora|ir\\s*para\\s*o?\\s*pagamento|comprar\\s*agora|buy\\s*now|place\\s*order|pay\\s*now|checkout|pagar\\s*com\\s*pix|gerar\\s*pix|gerar\\s*boleto|transferir|excluir\\s*conta|apagar\\s*conta|deletar\\s*conta|delete\\s*account)/i;"
            + "var pushEl=function(el){"
            + "if(!el||seenEls.has(el)||els.length>=45)return;"
            + "seenEls.add(el);"
            + "var r=el.getBoundingClientRect();if(!r||r.width<2||r.height<2)return;"
            + "var st=getComputedStyle(el);if(st.visibility==='hidden'||st.display==='none'||el.disabled)return;"
            + "var tag=el.tagName.toLowerCase(),tp=(el.type||'').toLowerCase(),rl=(el.getAttribute('role')||'').toLowerCase();"
            + "var meta=((el.name||'')+' '+(el.id||'')+' '+(el.placeholder||'')+' '+(el.getAttribute('aria-label')||'')+' '+(el.autocomplete||'')).trim();"
            + "var lblEl=(el.id&&document.querySelector('label[for=\"'+CSS.escape(el.id)+'\"]'))||el.closest('label');"
            + "var label=(el.getAttribute('aria-label')||el.placeholder||(lblEl?lblEl.innerText:'')||el.innerText||el.value||el.title||el.name||'').replace(/\\s+/g,' ').trim();"
            + "if(tag==='a'&&(!label||label.length<2))return;"
            + "var isCheck=(tp==='checkbox'||tp==='radio'||rl==='checkbox'||rl==='radio');"
            + "var kind=(tag==='select'||rl==='combobox'||rl==='listbox')?'select':(isCheck?'checkbox':((tag==='input'||tag==='textarea'||rl==='searchbox'||rl==='textbox')&&tp!=='submit'&&tp!=='button')?'input':(tag==='a'?'link':'button'));"
            + "var isField=(kind==='input'||kind==='select'||kind==='checkbox');"
            + "var isSens=(tp==='password'||tp==='file'||tp==='tel'||tp==='email'||(isField&&(sensRe.test(meta)||sensRe.test(label))));"
            + "var isBlocked=riskRe.test(label);"
            + "var info={index:els.length+1,kind:kind,label:label.slice(0,80),sensitive:isSens,blocked:isBlocked};"
            + "if(kind==='input'&&!isSens){info.value=String(el.value||'').slice(0,60);}"
            + "if(kind==='checkbox'){info.value=(el.checked||el.getAttribute('aria-checked')==='true')?'marcado':'desmarcado';}"
            + "if(kind==='link'){info.href=el.href||'';}"
            + "if(kind==='select'&&tag==='select'){var opts=[];for(var o=0;o<el.options.length&&opts.length<12;o++){opts.push((el.options[o].text||'').trim().slice(0,40));}info.options=opts;info.value=el.options[el.selectedIndex]?el.options[el.selectedIndex].text:'';}"
            + "domEls.push(el);els.push(info);};"
            + "var searchSel='input[type=\"search\"],input[name*=\"q\" i],input[placeholder*=\"busc\" i],input[placeholder*=\"pesquis\" i],input[placeholder*=\"procur\" i],[role=\"searchbox\"]';"
            + "var ctrlSel='input:not([type=\"hidden\"]),textarea,select,button,[role=\"button\"],[role=\"combobox\"],[role=\"listbox\"],[role=\"checkbox\"],[role=\"radio\"],[role=\"tab\"],a[href]';"
            + "document.querySelectorAll(searchSel).forEach(pushEl);"
            + "mainRoot.querySelectorAll(ctrlSel).forEach(pushEl);"
            + "if(els.length<35){document.querySelectorAll(ctrlSel).forEach(function(e){if(!e.closest('footer'))pushEl(e);});}"
            + "window.__konstelaEls=domEls;"
            : "var els=[];"
        return "(function(){var s=window.getSelection?String(window.getSelection()||''):'';"
             + "var m=document.querySelector('article,main,[role=\"main\"],#search,#rso,#results')||document.body;"
             + "var t=m?(m.innerText||m.textContent||''):'';"
             + "var seen={},links=[],linkEls=[];"
             + "var addLink=function(a){if(links.length>=25)return;var h=a.href||'';if(!/^https:\\/\\//i.test(h)||seen[h])return;var r=a.getBoundingClientRect();if(!r||r.width<2||r.height<2)return;var txt=(a.innerText||a.getAttribute('aria-label')||a.title||'').replace(/\\s+/g,' ').trim();if(!txt||txt.length<2)return;seen[h]=1;links.push({text:txt.slice(0,90),href:h});linkEls.push(a);};"
             + "m.querySelectorAll('a[href]').forEach(addLink);"
             + "if(links.length<25){document.querySelectorAll('a[href]').forEach(function(a){if(!a.closest('footer'))addLink(a);});}"
             + "window.__konstelaLinks=linkEls;"
             + scanEls
             + "return {url:location.href||'',title:document.title||'',"
             + "selection:s.slice(0,4000),text:t.replace(/\\n{3,}/g,'\\n\\n').trim().slice(0,14000),links:links,elements:els};})()"
    }

    function extractActivePageContext(callback, includeElements) {
        const tab = root.currentTab
        if (!tab || tab.isBlank || !tab.view) {
            callback({})
            return
        }
        tab.view.runJavaScript(keplerPageJs(!!includeElements), function(res) {
            callback(res && typeof res === "object" ? res : { url: tab.pageUrl, title: tab.pageTitle, selection: "", text: "", links: [], elements: [] })
        })
    }

    function performKeplerSplit(act) {
        if (!act) return { error: "Pedido de divisão inválido." }
        if (act.orientation === "horizontal" || act.orientation === "vertical") {
            root.splitOrientation = act.orientation
        }
        const tabLabel = (t) => !t ? "" : (t.isBlank ? "Nova aba" : (t.pageTitle || T.displayUrl(t.pageUrl)))
        const finish = () => {
            if (!root.splitActive) {
                return { error: "Não consegui ativar o modo lado a lado agora." }
            }
            if (!root.isInSplit(root.currentTab)) {
                const fIdx = tabItems.indexOf(root.splitFirstTab)
                if (fIdx >= 0) root.currentIndex = fIdx
            }
            tabStack.layoutTabs()
            Qt.callLater(tabStack.layoutTabs)
            return {
                ok: true,
                shown: root.splitShown,
                orientation: root.splitOrientation,
                first: tabLabel(root.splitFirstTab),
                second: tabLabel(root.splitSecondTab)
            }
        }
        const splitWithIndex = (idx) => {
            const target = (idx >= 0 && idx < tabs.count) ? tabAt(idx) : null
            if (!target) return { error: "Aba não encontrada para dividir." }
            if (root.isInSplit(target)) return finish()
            if (target === root.currentTab && tabs.count > 1) {
                const other = root.currentIndex + 1 < tabs.count ? root.currentIndex + 1 : root.currentIndex - 1
                root.openSplitWith(other)
            } else {
                root.openSplitWith(idx)
            }
            return finish()
        }
        if (act.url) {
            const sec = checkKeplerTargetSecurity(String(act.url))
            if (!sec.ok) {
                root.showPassiveNotification(sec.reason, "short")
                return { error: sec.reason }
            }
            const first = root.currentTab
            const second = root.openKeplerTab(String(act.url), false)
            if (first && second && first !== second) {
                root.openSplitWithTabs(first, second)
                return finish()
            }
            return { error: "Não consegui abrir a nova aba para dividir." }
        }
        if (act.index !== undefined) {
            const idx = Number(act.index) - 1
            return splitWithIndex(idx)
        }
        if (act.query) {
            const needle = String(act.query).toLowerCase()
            let matchIdx = -1
            for (let i = 0; i < tabs.count; i++) {
                const t = tabAt(i)
                if (!t) continue
                const hit = (t.pageTitle || "").toLowerCase().indexOf(needle) >= 0 || (t.pageUrl || "").toLowerCase().indexOf(needle) >= 0
                if (hit) {
                    matchIdx = i
                    if (i !== root.currentIndex) break
                }
            }
            if (matchIdx >= 0) return splitWithIndex(matchIdx)
            if (!root.splitActive) root.toggleSplit()
            return finish()
        }
        if (!root.splitActive) root.toggleSplit()
        return finish()
    }

    function handleKeplerBrowserRequest(reqId, kind, payload) {
        if (!root.kepler) return
        root._lastKeplerActionMs = Date.now()
        if (kind === "search_tab" || kind === "play_youtube" || kind === "inspect_page"
                || kind === "click_element" || kind === "fill_element" || kind === "select_option"
                || (kind === "get_page" && !!(payload && payload.waitForLoad))) {
            root.setKeplerAutonomousActive(kind === "play_youtube")
        }
        if (kind === "check_url") {
            const sec = checkKeplerTargetSecurity(payload && payload.url)
            root.kepler.replyBrowserRequest(reqId, { blocked: !sec.ok, reason: sec.reason })
            return
        }
        if (kind === "get_page" || kind === "inspect_page") {
            const withEls = kind === "inspect_page" || !!(payload && payload.elements)
            const runExtract = () => {
                const tab = root.currentTab
                if (payload && payload.enforceSafe) {
                    const safe = checkKeplerTabSafe(tab)
                    if (!safe.ok) {
                        root.kepler.replyBrowserRequest(reqId, { error: safe.reason })
                        return
                    }
                }
                extractActivePageContext((ctx) => root.kepler.replyBrowserRequest(reqId, ctx || ({})), withEls)
            }
            if (payload && payload.waitForLoad) {
                waitForKeplerTabReady(4200, 350, runExtract)
            } else {
                runExtract()
            }
            return
        }
        if (kind === "search_tab") {
            const q = String((payload && payload.query) || "").trim()
            if (!q || !root.store) {
                root.kepler.replyBrowserRequest(reqId, { error: "Termo de busca vazio." })
                return
            }
            const eng = String((payload && payload.engine) || "").trim()
            const targetUrl = root.store.resolveSearchUrl(q, eng)
            const sec = checkKeplerTargetSecurity(targetUrl)
            if (!sec.ok) {
                root.kepler.replyBrowserRequest(reqId, { error: sec.reason })
                return
            }
            if (!payload || payload.newTab !== false) root.openKeplerTab(targetUrl, false)
            else root.navigate(targetUrl, false)
            waitForKeplerTabReady(4500, 450, () => {
                const safe = checkKeplerTabSafe(root.currentTab)
                if (!safe.ok) {
                    root.kepler.replyBrowserRequest(reqId, { error: safe.reason })
                    return
                }
                extractActivePageContext((ctx) => root.kepler.replyBrowserRequest(reqId, ctx || ({})), true)
            })
            return
        }
        if (kind === "play_youtube") {
            const q = String((payload && payload.query) || "").trim()
            const targetUrl = q
                ? (root.store ? root.store.resolveSearchUrl(q, "youtube")
                              : ("https://www.youtube.com/results?search_query=" + encodeURIComponent(q)))
                : "https://www.youtube.com/"
            const sec = checkKeplerTargetSecurity(targetUrl)
            if (!sec.ok) {
                root.kepler.replyBrowserRequest(reqId, { error: sec.reason })
                return
            }
            if (!payload || payload.newTab !== false) root.openKeplerTab(targetUrl, false)
            else root.navigate(targetUrl, false)
            if (!q) {
                waitForKeplerTabReady(4200, 450, () => {
                    extractActivePageContext((ctx) => root.kepler.replyBrowserRequest(reqId, ctx || ({})), true)
                })
                return
            }
            waitForKeplerTabReady(4500, 500, () => {
                const safe = checkKeplerTabSafe(root.currentTab)
                if (!safe.ok) {
                    root.kepler.replyBrowserRequest(reqId, { error: safe.reason })
                    return
                }
                keplerYtTimer.stop()
                root._keplerYtJob = { reqId: reqId, tries: 0 }
                keplerYtTimer.start()
            })
            return
        }
        if (kind === "click_element") {
            const tab = root.currentTab
            const safe = checkKeplerTabSafe(tab)
            if (!safe.ok) {
                root.kepler.replyBrowserRequest(reqId, { error: safe.reason })
                return
            }
            const q = JSON.stringify(String((payload && payload.query) || "").toLowerCase())
            const idx = (payload && payload.index !== undefined) ? Number(payload.index) : -1
            const byEl = !!(payload && payload.byElement)
            const js = "(function(){"
                     + "var idx=" + idx + ",q=" + q + ",byEl=" + (byEl ? "true" : "false") + ";"
                     + "var sensRe=/(password|passwd|senha|pin|cvv|cvc|card|cartao|cart[aã]o|cpf|cnpj|email|telefone|celular|cep|endereco|endere[cç]o|pix|conta|banco)/i;"
                     + "var riskRe=/(finalizar(\\s+a)?\\s*compra|finalizar\\s*pedido|concluir\\s*compra|confirmar\\s*compra|fechar\\s*pedido|efetuar\\s*pagamento|realizar\\s*pagamento|pagar\\s*agora|ir\\s*para\\s*o?\\s*pagamento|comprar\\s*agora|buy\\s*now|place\\s*order|pay\\s*now|checkout|pagar\\s*com\\s*pix|gerar\\s*pix|gerar\\s*boleto|transferir|excluir\\s*conta|apagar\\s*conta|deletar\\s*conta|delete\\s*account)/i;"
                     + "var links=Array.isArray(window.__konstelaLinks)&&window.__konstelaLinks.length?window.__konstelaLinks:[];"
                     + "if(!links.length){"
                     + "var seen={},mRoot=document.querySelector('article,main,[role=\"main\"],#search,#rso,#results')||document.body;"
                     + "var addL=function(a){if(links.length>=25)return;var h=a.href||'';if(!/^https:\\/\\//i.test(h)||seen[h])return;var r=a.getBoundingClientRect();if(!r||r.width<2||r.height<2)return;var txt=(a.innerText||a.getAttribute('aria-label')||a.title||'').replace(/\\s+/g,' ').trim();if(!txt||txt.length<2)return;seen[h]=1;links.push(a);};"
                     + "mRoot.querySelectorAll('a[href]').forEach(addL);"
                     + "if(links.length<25)document.querySelectorAll('a[href]').forEach(function(a){if(!a.closest('footer'))addL(a);});}"
                     + "var target=null;"
                     + "if(byEl&&Array.isArray(window.__konstelaEls)&&idx>=1&&idx<=window.__konstelaEls.length){target=window.__konstelaEls[idx-1];}"
                     + "if(!target&&idx>=1&&idx<=links.length){target=links[idx-1];}"
                     + "if(!target&&idx>=1&&Array.isArray(window.__konstelaEls)&&idx<=window.__konstelaEls.length){target=window.__konstelaEls[idx-1];}"
                     + "if(!target&&q){"
                     + "var words=q.split(/\\s+/).filter(function(w){return w.length>=2;}),bestScore=-1;"
                     + "var els=document.querySelectorAll('a[href],button,[role=\"button\"],[role=\"tab\"],[role=\"checkbox\"],[role=\"radio\"],input[type=\"submit\"]');"
                     + "for(var j=0;j<els.length;j++){"
                     + "var e=els[j],rc=e.getBoundingClientRect();if(!rc||rc.width<2||rc.height<2)continue;"
                     + "var label=(e.innerText||e.value||e.getAttribute('aria-label')||e.title||'').replace(/\\s+/g,' ').trim().toLowerCase();"
                     + "if(!label)continue;"
                     + "var sc=0;"
                     + "if(label.indexOf(q)>=0)sc+=6;"
                     + "else if(words.length>0&&words.every(function(w){return label.indexOf(w)>=0;}))sc+=4;"
                     + "else continue;"
                     + "if(e.closest('main,article,[role=\"main\"],#search,#rso,#results,.ui-search-results'))sc+=5;"
                     + "if(!e.closest('header,nav,footer'))sc+=3;"
                     + "if(sc>bestScore){bestScore=sc;target=e;}}}"
                     + "if(!target)return {error:'Não encontrei link ou botão correspondente na página.'};"
                     + "var name=(target.innerText||target.value||target.getAttribute('aria-label')||target.href||'elemento').replace(/\\s+/g,' ').trim().slice(0,80);"
                     + "var tp=(target.type||'').toLowerCase();"
                     + "var meta=((target.name||'')+' '+(target.id||'')+' '+(target.getAttribute('aria-label')||'')+' '+name).trim();"
                     + "if(tp==='password'||tp==='file'||(target.tagName==='INPUT'&&tp!=='submit'&&tp!=='button'&&sensRe.test(meta))){return {error:'Bloqueado por privacidade: não interajo com campos sensíveis ou arquivos.'};}"
                     + "if(riskRe.test(name)||riskRe.test(target.getAttribute('aria-label')||'')){return {error:'Ação bloqueada por segurança: não executo pagamentos, compras finais nem exclusões automaticamente. Conclua essa etapa você mesmo.'};}"
                     + "if(target.href&&!/^https:\\/\\//i.test(target.href)){return {error:'Link bloqueado por segurança: apenas endereços HTTPS são permitidos.'};}"
                     + "target.scrollIntoView({block:'center'});"
                     + "var _hc=" + JSON.stringify(Kirigami.Theme.highlightColor.toString()) + ";"
                     + "try{var _o=target.style.outline,_oo=target.style.outlineOffset;"
                     + "target.style.outline='3px solid '+_hc;target.style.outlineOffset='2px';"
                     + "setTimeout(function(){try{target.style.outline=_o;target.style.outlineOffset=_oo;}catch(e){}},900);}catch(e){}"
                     + "if(target.tagName==='A'&&target.target==='_blank')target.removeAttribute('target');"
                     + "target.click();"
                     + "return {clicked:name,href:target.href||''};})()"
            tab.view.runJavaScript(js, function(res) {
                if (!res || res.error) {
                    root.kepler.replyBrowserRequest(reqId, res || { error: "Falha ao clicar na página." })
                    return
                }
                if (res.href) {
                    const sec = checkKeplerTargetSecurity(res.href)
                    if (!sec.ok) {
                        root.kepler.replyBrowserRequest(reqId, { error: sec.reason })
                        return
                    }
                }
                if (payload && payload.newTab && res.href) {
                    root.openKeplerTab(res.href, !!payload.private)
                }
                waitForKeplerTabReady(4000, 750, () => {
                    const safeAfter = checkKeplerTabSafe(root.currentTab)
                    if (!safeAfter.ok) {
                        root.kepler.replyBrowserRequest(reqId, { error: safeAfter.reason })
                        return
                    }
                    extractActivePageContext((ctx) => {
                        const out = ctx && typeof ctx === "object" ? ctx : ({})
                        out.clicked = res.clicked || ""
                        root.kepler.replyBrowserRequest(reqId, out)
                    }, true)
                })
            })
            return
        }
        if (kind === "fill_element") {
            const tab = root.currentTab
            const safe = checkKeplerTabSafe(tab)
            if (!safe.ok) {
                root.kepler.replyBrowserRequest(reqId, { error: safe.reason })
                return
            }
            const valStr = String((payload && payload.value) || "")
            if (keplerHasSensitiveText(valStr)) {
                root.kepler.replyBrowserRequest(reqId, { error: "Bloqueado por privacidade: não preencho dados pessoais ou financeiros (CPF, cartão, e-mail, senha)." })
                return
            }
            const q = JSON.stringify(String((payload && payload.query) || "").toLowerCase())
            const idx = (payload && payload.index !== undefined) ? Number(payload.index) : -1
            const valJs = JSON.stringify(valStr)
            const submit = !(payload && payload.submit === false)
            const js = "(function(){"
                     + "var idx=" + idx + ",q=" + q + ",val=" + valJs + ",sub=" + (submit ? "true" : "false") + ";"
                     + "var sensRe=/(password|passwd|senha|pin|cvv|cvc|cid|card|cartao|cart[aã]o|credit|debit|cpf|cnpj|rg|ssn|passport|passaporte|email|e-mail|telefone|phone|celular|mobile|cep|postal|zip|address|endereco|endere[cç]o|rua|bairro|pix|conta|agencia|banco|otp|2fa|token|secret|segredo|nascimento|birth)/i;"
                     + "var target=null;"
                     + "if(idx>=1&&Array.isArray(window.__konstelaEls)&&idx<=window.__konstelaEls.length){target=window.__konstelaEls[idx-1];}"
                     + "if(!target){"
                     + "var inputs=document.querySelectorAll('input:not([type=\"hidden\"]):not([type=\"submit\"]):not([type=\"button\"]),textarea,[role=\"searchbox\"],[role=\"textbox\"]');"
                     + "for(var i=0;i<inputs.length;i++){"
                     + "var el=inputs[i],r=el.getBoundingClientRect();if(!r||r.width<2||r.height<2||el.disabled)continue;"
                     + "var lb=(el.getAttribute('aria-label')||el.placeholder||el.name||el.id||'').toLowerCase();"
                     + "if(!q||(lb&&lb.indexOf(q)>=0)){target=el;break;}}}"
                     + "if(!target)return {error:'Não encontrei campo de texto correspondente na página.'};"
                     + "var tp=(target.type||'').toLowerCase();"
                     + "var meta=((target.name||'')+' '+(target.id||'')+' '+(target.placeholder||'')+' '+(target.getAttribute('aria-label')||'')+' '+(target.autocomplete||'')).trim();"
                     + "if(tp==='password'||tp==='file'||tp==='email'||tp==='tel'||sensRe.test(meta)){return {error:'Campo bloqueado por privacidade: não preencho dados pessoais, senhas nem pagamento.'};}"
                     + "target.scrollIntoView({block:'center'});target.focus();"
                     + "var _hc=" + JSON.stringify(Kirigami.Theme.highlightColor.toString()) + ";"
                     + "try{var _o=target.style.outline,_oo=target.style.outlineOffset;"
                     + "target.style.outline='3px solid '+_hc;target.style.outlineOffset='2px';"
                     + "setTimeout(function(){try{target.style.outline=_o;target.style.outlineOffset=_oo;}catch(e){}},900);}catch(e){}"
                     + "if(target.tagName==='INPUT'||target.tagName==='TEXTAREA'){"
                     + "var proto=target.tagName==='TEXTAREA'?HTMLTextAreaElement.prototype:HTMLInputElement.prototype;"
                     + "var desc=Object.getOwnPropertyDescriptor(proto,'value');"
                     + "if(desc&&desc.set)desc.set.call(target,val);else target.value=val;"
                     + "}else{target.textContent=val;}"
                     + "target.dispatchEvent(new Event('input',{bubbles:true}));"
                     + "target.dispatchEvent(new Event('change',{bubbles:true}));"
                     + "if(sub){"
                     + "target.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',code:'Enter',keyCode:13,which:13,bubbles:true}));"
                     + "target.dispatchEvent(new KeyboardEvent('keypress',{key:'Enter',code:'Enter',keyCode:13,which:13,bubbles:true}));"
                     + "target.dispatchEvent(new KeyboardEvent('keyup',{key:'Enter',code:'Enter',keyCode:13,which:13,bubbles:true}));"
                     + "if(target.form){if(typeof target.form.requestSubmit==='function')target.form.requestSubmit();else target.form.submit();}}"
                     + "return {filled:(target.getAttribute('aria-label')||target.placeholder||target.name||'campo').slice(0,60)};})()"
            tab.view.runJavaScript(js, function(res) {
                if (!res || res.error) {
                    root.kepler.replyBrowserRequest(reqId, res || { error: "Falha ao preencher o campo." })
                    return
                }
                waitForKeplerTabReady(4000, 750, () => {
                    const safeAfter = checkKeplerTabSafe(root.currentTab)
                    if (!safeAfter.ok) {
                        root.kepler.replyBrowserRequest(reqId, { error: safeAfter.reason })
                        return
                    }
                    extractActivePageContext((ctx) => {
                        const out = ctx && typeof ctx === "object" ? ctx : ({})
                        out.filled = res.filled || ""
                        root.kepler.replyBrowserRequest(reqId, out)
                    }, true)
                })
            })
            return
        }
        if (kind === "select_option") {
            const tab = root.currentTab
            const safe = checkKeplerTabSafe(tab)
            if (!safe.ok) {
                root.kepler.replyBrowserRequest(reqId, { error: safe.reason })
                return
            }
            const q = JSON.stringify(String((payload && payload.query) || "").toLowerCase())
            const opt = JSON.stringify(String((payload && payload.option) || "").toLowerCase())
            const idx = (payload && payload.index !== undefined) ? Number(payload.index) : -1
            const js = "(function(){"
                     + "var idx=" + idx + ",q=" + q + ",opt=" + opt + ";"
                     + "var _hc=" + JSON.stringify(Kirigami.Theme.highlightColor.toString()) + ";"
                     + "var hl=function(el){try{var _o=el.style.outline,_oo=el.style.outlineOffset;"
                     + "el.style.outline='3px solid '+_hc;el.style.outlineOffset='2px';"
                     + "setTimeout(function(){try{el.style.outline=_o;el.style.outlineOffset=_oo;}catch(e){}},900);}catch(e){}};"
                     + "var target=null;"
                     + "if(idx>=1&&Array.isArray(window.__konstelaEls)&&idx<=window.__konstelaEls.length){target=window.__konstelaEls[idx-1];}"
                     + "if(target&&target.tagName==='SELECT'){"
                     + "var chosen=null;"
                     + "for(var j=0;j<target.options.length;j++){"
                     + "var o=target.options[j],txt=(o.text||'').toLowerCase(),val=(o.value||'').toLowerCase();"
                     + "if(txt.indexOf(opt)>=0||val.indexOf(opt)>=0){chosen=o;break;}}"
                     + "if(!chosen)return {error:'Opção não encontrada na lista.'};"
                     + "target.scrollIntoView({block:'center'});hl(target);"
                     + "target.value=chosen.value;chosen.selected=true;"
                     + "target.dispatchEvent(new Event('input',{bubbles:true}));"
                     + "target.dispatchEvent(new Event('change',{bubbles:true}));"
                     + "return {selected:chosen.text||chosen.value};}"
                     + "var sels=document.querySelectorAll('select');"
                     + "for(var i=0;i<sels.length;i++){"
                     + "var lb=(sels[i].getAttribute('aria-label')||sels[i].name||sels[i].id||'').toLowerCase();"
                     + "if(!q||(lb&&lb.indexOf(q)>=0)){target=sels[i];break;}}"
                     + "if(target&&target.tagName==='SELECT'){"
                     + "var chosen2=null;"
                     + "for(var j2=0;j2<target.options.length;j2++){"
                     + "var o2=target.options[j2],txt2=(o2.text||'').toLowerCase(),val2=(o2.value||'').toLowerCase();"
                     + "if(txt2.indexOf(opt)>=0||val2.indexOf(opt)>=0){chosen2=o2;break;}}"
                     + "if(chosen2){target.scrollIntoView({block:'center'});hl(target);target.value=chosen2.value;chosen2.selected=true;"
                     + "target.dispatchEvent(new Event('input',{bubbles:true}));target.dispatchEvent(new Event('change',{bubbles:true}));"
                     + "return {selected:chosen2.text||chosen2.value};}}"
                     + "if(target&&((target.getAttribute('role')||'')==='combobox'||target.tagName==='BUTTON')){target.scrollIntoView({block:'center'});hl(target);target.click();}"
                     + "var needle=opt||q;"
                     + "var custom=document.querySelectorAll('[role=\"option\"],[role=\"menuitem\"],[role=\"menuitemradio\"],[role=\"checkbox\"],[role=\"radio\"],input[type=\"checkbox\"],input[type=\"radio\"],label');"
                     + "for(var k=0;k<custom.length;k++){"
                     + "var c=custom[k],r=c.getBoundingClientRect();if(!r||r.width<2||r.height<2)continue;"
                     + "var lbl=(c.getAttribute('aria-label')||c.innerText||c.value||c.title||'').replace(/\\s+/g,' ').trim();"
                     + "if(lbl&&lbl.toLowerCase().indexOf(needle)>=0){c.scrollIntoView({block:'center'});hl(c);c.click();return {selected:lbl.slice(0,60)};}}"
                     + "return {error:'Não encontrei essa opção ou filtro na página.'};})()"
            tab.view.runJavaScript(js, function(res) {
                if (!res || res.error) {
                    root.kepler.replyBrowserRequest(reqId, res || { error: "Falha ao selecionar opção." })
                    return
                }
                waitForKeplerTabReady(2400, 450, () => {
                    const safeAfter = checkKeplerTabSafe(root.currentTab)
                    if (!safeAfter.ok) {
                        root.kepler.replyBrowserRequest(reqId, { error: safeAfter.reason })
                        return
                    }
                    extractActivePageContext((ctx) => {
                        const out = ctx && typeof ctx === "object" ? ctx : ({})
                        out.selected = res.selected || ""
                        root.kepler.replyBrowserRequest(reqId, out)
                    }, true)
                })
            })
            return
        }
        if (kind === "list_tabs") {
            const list = []
            for (let i = 0; i < tabs.count; i++) {
                const t = tabAt(i)
                if (!t) continue
                list.push({
                    index: i + 1,
                    title: t.isBlank ? "Nova aba" : (t.pageTitle || T.displayUrl(t.pageUrl)),
                    url: t.isBlank ? "" : t.pageUrl,
                    active: i === root.currentIndex,
                    incognito: !!tabs.get(i).incognito
                })
            }
            root.kepler.replyBrowserRequest(reqId, { tabs: list })
            return
        }
        if (kind === "split_tabs") {
            root.setKeplerAutonomousActive(false)
            root.kepler.replyBrowserRequest(reqId, root.performKeplerSplit(payload || ({})))
            return
        }
        if (kind === "capture_screen") {
            const tab = root.currentTab
            const target = tab ? (tab.isBlank ? tab : (tab.view || tab)) : root.mainPage
            if (!target) {
                root.kepler.replyBrowserRequest(reqId, { error: "Nenhuma janela aberta para capturar." })
                return
            }
            const outPath = root.kepler.makeScreenCapturePath()
            const ok = target.grabToImage((result) => {
                if (result && result.saveToFile(outPath)) {
                    root.kepler.replyBrowserRequest(reqId, {
                        path: outPath,
                        url: (tab && !tab.isBlank) ? tab.pageUrl : "",
                        title: tab ? (tab.isBlank ? "Nova aba" : tab.pageTitle) : "Konstela"
                    })
                } else {
                    root.kepler.replyBrowserRequest(reqId, { error: "Falha ao capturar a imagem da janela." })
                }
            })
            if (!ok) {
                root.kepler.replyBrowserRequest(reqId, { error: "Não foi possível iniciar a captura da janela." })
            }
            return
        }
        root.kepler.replyBrowserRequest(reqId, { error: "Pedido desconhecido: " + kind })
    }

    function handleKeplerBrowserAction(act) {
        if (!act) return
        root._lastKeplerActionMs = Date.now()
        const kind = act.action || ""
        if (kind === "navigate" || kind === "search" || kind === "scroll" || kind === "tab") {
            root.setKeplerAutonomousActive(false)
        }
        if (kind === "copy_text") {
            if (root.store) root.store.copyText(String(act.text || ""))
            return
        }
        if (kind === "focus") {
            if (root.visibility === Window.Minimized) root.showNormal()
            root.show()
            root.raise()
            root.requestActivate()
            if (act.hide_panel === true) {
                root.keplerVisible = false
            }
            return
        }
        if (kind === "navigate") {
            const url = String(act.url || "")
            if (!url) return
            const sec = checkKeplerTargetSecurity(url)
            if (!sec.ok) {
                root.showPassiveNotification(sec.reason, "short")
                return
            }
            if (act.newTab !== false) root.openKeplerTab(url, !!act.private)
            else root.navigate(url, false)
            return
        }
        if (kind === "search") {
            const q = String(act.query || "").trim()
            if (!q || !root.store) return
            const eng = String(act.engine || "").trim()
            const targetUrl = root.store.resolveSearchUrl(q, eng)
            const sec = checkKeplerTargetSecurity(targetUrl)
            if (!sec.ok) {
                root.showPassiveNotification(sec.reason, "short")
                return
            }
            if (act.newTab !== false) root.openKeplerTab(targetUrl, false)
            else root.navigate(targetUrl, false)
            return
        }
        if (kind === "scroll") {
            const dir = String(act.direction || "down")
            if (!root.currentView || !root.currentTab || root.currentTab.isBlank) return
            const js = dir === "top" ? "window.scrollTo({top:0,behavior:'smooth'})"
                     : dir === "bottom" ? "window.scrollTo({top:document.body.scrollHeight,behavior:'smooth'})"
                     : dir === "up" ? "window.scrollBy({top:-Math.round(window.innerHeight*0.75),behavior:'smooth'})"
                     : "window.scrollBy({top:Math.round(window.innerHeight*0.75),behavior:'smooth'})"
            root.currentView.runJavaScript(js)
            return
        }
        if (kind === "tab") {
            const op = String(act.op || "")
            if (op === "new") root.newTab("")
            else if (op === "close_others") {
                root.closeKeplerResearchTabs()
            } else if (op === "close_duplicates") {
                const seen = {}
                const cur = root.currentTab
                if (cur && !cur.isBlank && cur.pageUrl) seen[cur.pageUrl] = true
                for (let i = tabs.count - 1; i >= 0; i--) {
                    const t = tabAt(i)
                    if (!t || t === cur || t.isBlank || !t.pageUrl) continue
                    if (seen[t.pageUrl]) root.closeTab(i)
                    else seen[t.pageUrl] = true
                }
            } else if (op === "split") {
                const res = root.performKeplerSplit(act)
                if (res && res.error) root.showPassiveNotification(res.error, "short")
            } else if (op === "split_close") {
                root.closeSplit()
            } else if (op === "split_swap") {
                root.swapSplit()
            } else if (op === "split_orientation") {
                if (act.orientation === "horizontal" || act.orientation === "vertical") {
                    root.splitOrientation = act.orientation
                } else {
                    root.toggleSplitOrientation()
                }
            } else if (op === "close") {
                if (act.query) {
                    const needle = String(act.query).toLowerCase()
                    for (let i = tabs.count - 1; i >= 0; i--) {
                        const t = tabAt(i)
                        if (t && ((t.pageTitle || "").toLowerCase().indexOf(needle) >= 0 || (t.pageUrl || "").toLowerCase().indexOf(needle) >= 0)) {
                            root.closeTab(i)
                            break
                        }
                    }
                } else {
                    const idx = act.index !== undefined ? Number(act.index) - 1 : root.currentIndex
                    if (idx >= 0 && idx < tabs.count) root.closeTab(idx)
                }
            } else if (op === "next" && tabs.count > 0) root.currentIndex = (root.currentIndex + 1) % tabs.count
            else if (op === "prev" && tabs.count > 0) root.currentIndex = (root.currentIndex - 1 + tabs.count) % tabs.count
            else if (op === "reload" && root.currentView) root.currentView.reload()
            else if (op === "back" && root.currentView && root.currentView.canGoBack) root.currentView.goBack()
            else if (op === "forward" && root.currentView && root.currentView.canGoForward) root.currentView.goForward()
            else if (op === "stop" && root.currentView) root.currentView.stop()
            else if (op === "bookmark" && root.currentTab && !root.currentTab.isBlank) starButton.clicked()
            else if (op === "fullscreen") root.toggleFullScreen()
            else if (op === "zoom_in") root.zoomIn()
            else if (op === "zoom_out") root.zoomOut()
            else if (op === "zoom_reset") root.zoomReset()
            else if (op === "find") {
                root.findVisible = true
                findField.text = String(act.query || "")
                if (root.currentView && findField.text !== "") root.currentView.findText(findField.text)
            } else if (op === "switch") {
                if (act.index !== undefined) {
                    const idx = Number(act.index) - 1
                    if (idx >= 0 && idx < tabs.count) root.currentIndex = idx
                } else if (act.query) {
                    const needle = String(act.query).toLowerCase()
                    for (let i = 0; i < tabs.count; i++) {
                        const t = tabAt(i)
                        if (t && ((t.pageTitle || "").toLowerCase().indexOf(needle) >= 0 || (t.pageUrl || "").toLowerCase().indexOf(needle) >= 0)) {
                            root.currentIndex = i
                            break
                        }
                    }
                }
            }
        }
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
            for (let i = 0; i < tabs.count; i++) {
                const t = tabAt(i)
                if (t && t.incognito === priv) t.dropGrants(origin, types)
            }
        }
    }

    function tabForView(view) {
        if (!view) return null
        for (let i = 0; i < tabs.count; i++) {
            const t = tabAt(i)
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
        if (on && !inFullScreen) {
            _wasMaximizedBeforeFullScreen = (root.visibility === Window.Maximized)
        }
        webFullScreen = on
        // Aviso visível: uma página em tela cheia poderia imitar a interface do navegador.
        if (on) {
            showPassiveNotification("Tela cheia — pressione Esc para sair")
            if (root.visibility !== Window.FullScreen) root.showFullScreen()
            if (root.currentView) root.currentView.forceActiveFocus()
        } else if (!browserFullScreen) {
            if (_wasMaximizedBeforeFullScreen) root.showMaximized(); else root.showNormal()
        }
    }

    function toggleFullScreen() {
        if (webFullScreen) {
            browserFullScreen = false
            if (root.currentView) root.currentView.triggerWebAction(WebEngineView.ExitFullScreen)
            if (!webFullScreen) {
                if (_wasMaximizedBeforeFullScreen) root.showMaximized(); else root.showNormal()
            }
            return
        }
        if (browserFullScreen || root.visibility === Window.FullScreen) {
            browserFullScreen = false
            if (_wasMaximizedBeforeFullScreen) root.showMaximized(); else root.showNormal()
        } else {
            _wasMaximizedBeforeFullScreen = (root.visibility === Window.Maximized)
            browserFullScreen = true
            root.showFullScreen()
            showPassiveNotification("Tela cheia — pressione F11 para sair")
            if (root.currentView) root.currentView.forceActiveFocus()
        }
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
    Shortcut { sequence: StandardKey.Open; onActivated: root.openLocalFile() }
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
                onKeplerActionRequested: (action, selectedText, pageUrl, pageTitle) => root.askKeplerAboutSelection(action, selectedText, pageUrl, pageTitle)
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
    FileDialog {
        id: openLocalFileDialog
        title: "Abrir arquivo"
        fileMode: FileDialog.OpenFile
        currentFolder: (root.store && root.store.uploadRoots.length) ? root.store.uploadRoots[0].url : ""
        nameFilters: [
            "Arquivos suportados (*.html *.htm *.xhtml *.mhtml *.png *.jpg *.jpeg *.webp *.gif *.svg *.pdf *.txt)",
            "Páginas web (*.html *.htm *.xhtml *.mhtml)",
            "Imagens (*.png *.jpg *.jpeg *.webp *.gif *.svg)",
            "Documentos PDF (*.pdf)",
            "Todos os arquivos (*)"
        ]
        onAccepted: {
            const urlStr = selectedFile.toString()
            if (urlStr) root.navigate(urlStr, false)
        }
    }
    function openLocalFile() {
        if (appInfo.sandboxed) {
            const d = uploadPickerItem()
            d.parent = dialogHost()
            d.openForCallback(store.uploadRoots, "Abrir arquivo", "Abrir", (files) => {
                if (files && files.length && root.store) {
                    root.navigate(root.store.fileUrl(files[0]), false)
                }
            })
        } else {
            openLocalFileDialog.open()
        }
    }
    function handleTabUpload(request, multi, folder) {
        if (appInfo.sandboxed) {
            const d = uploadPickerItem()
            d.parent = dialogHost()
            d.openFor(request, store.uploadRoots, multi, folder)
        } else if (folder) {
            nativeUploadFolder.request = request
            nativeUploadFolder.open()
        } else {
            nativeUploadDialog.request = request
            nativeUploadDialog.fileMode = multi ? FileDialog.OpenFiles : FileDialog.OpenFile
            nativeUploadDialog.open()
        }
    }
    function handleTabSave(request) { saveFileDialog.request = request; saveFileDialog.open() }
    function handleTabScreenShare(tab, request, host) {
        if (!windows.claimScreenShareDialog(tab.tabId)) {
            request.cancel()
            tab.finishScreenShareRequest(false)
            return
        }
        if (!screenShareDialog.ask(request, host, tab)) {
            windows.releaseScreenShareDialog(tab.tabId)
            tab.finishScreenShareRequest(false)
        }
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
            const t = tabAt(i)
            if (!t) continue
            const inc = tabs.get(i).incognito
            out.push({
                id: t.tabId, blank: t.isBlank, incognito: inc,
                title: t.isBlank ? (inc ? "Aba anônima" : "Nova aba") : (t.pageTitle || T.displayUrl(t.pageUrl)),
                pid: t.pending ? 0 : Number(t.view.renderProcessPid),
                state: t.pending ? "pending" : t.isBlank ? "active" : ["active", "frozen", "discarded"][t.view.lifecycleState],
                current: i === currentIndex, audible: t.view.recentlyAudible === true, unsaved: t.hasUnsavedInput,
                keepAwake: t.keepAwake
            })
        }
        return out
    }
    function tabCommand(id, action) {
        for (let i = 0; i < tabs.count; i++) {
            const t = tabAt(i)
            if (!t || t.tabId !== id) continue
            if (action === "show") { currentIndex = i; raiseWindow() }
            else if (action === "close") closeTab(i)
            else if (action === "toggleLock") {
                t.keepAwake = !t.keepAwake
                if (t.keepAwake && !t.pending && t.view.lifecycleState === WebEngineView.LifecycleState.Frozen)
                    t.wake()
            }
            else if (action === "discard" && i !== currentIndex && !t.pending && !t.hasUnsavedInput && !t.keepAwake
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
        kepler: root.kepler
        appInfo: root.appInfo
    }
    Connections {
        target: root.kepler
        function onBrowserActionRequested(act) { root.handleKeplerBrowserAction(act) }
        function onBrowserRequestReceived(reqId, kind, payload) { root.handleKeplerBrowserRequest(reqId, kind, payload) }
        function onStateChanged() {
            if (root.kepler && !root.kepler.busy && root.keplerAutonomous) {
                root.keplerAutonomous = false
                const wasCancelled = !!(root.kepler.progressCancelled)
                const summary = wasCancelled
                    ? "Você interrompeu o Kepler."
                    : (root.kepler.lastAssistantSummary || "Pesquisa concluída.")
                const wasYoutube = root._keplerWasYoutubePlay
                root._keplerWasYoutubePlay = false
                root._keplerAutoHiddenPanel = false
                // Ao concluir o modo Skydive (exceto reprodução no YouTube), abre sempre o painel lateral com o resultado
                if (!wasYoutube) {
                    if (keplerLoader) keplerLoader.active = true
                    root.keplerVisible = true
                    root.keplerDoneUnread = false
                } else if (!root.keplerVisible) {
                    root.keplerDoneUnread = true
                }
                if (root.kepler && root.kepler.setKeepScreenAwake) {
                    root.kepler.setKeepScreenAwake(false)
                }
                root.showPassiveNotification(
                    wasCancelled ? "Você interrompeu o Kepler."
                    : wasYoutube ? "Reproduzindo no YouTube"
                    : ("Kepler concluiu: " + summary),
                    "long",
                    root.keplerVisible ? "" : (wasCancelled ? "Abrir painel" : "Ver resultados"),
                    () => {
                        root.keplerVisible = true
                        if (keplerLoader) keplerLoader.active = true
                    }
                )
                if (!wasCancelled) {
                    root.kepler.notifyCompletion(
                        wasYoutube ? "Kepler · YouTube" : "Kepler concluiu a pesquisa",
                        summary
                    )
                }
            }
        }
    }
    Connections {
        target: root.store
        function onPrefsChanged() {
            if (root.store && !root.store.keplerEnabled) {
                root.keplerVisible = false
                root.keplerAutonomous = false
                root.keplerDoneUnread = false
                root._keplerAutoHiddenPanel = false
                if (keplerLoader) keplerLoader.active = false
            }
        }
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
    Connections {
        target: screenShareDialog
        function onRequestFinished(tab, selected) {
            if (!tab) return
            root.windows.releaseScreenShareDialog(tab.tabId)
            tab.finishScreenShareRequest(selected)
        }
    }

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
                const item = tabAt(i)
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
    Shortcut { sequence: StandardKey.New; onActivated: root.windows.open([""], false, -1, -1, 0, 0) }
    Shortcut { sequence: "Ctrl+Shift+N"; onActivated: root.newTab("", false, true) }
    Shortcut { sequences: [StandardKey.Close]; onActivated: root.closeTab(root.currentIndex) }
    Shortcut { sequence: "Ctrl+Shift+T"; onActivated: root.reopenClosedTab() }
    Shortcut { sequence: "Ctrl+Shift+D"; onActivated: root.toggleSplit() }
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
                sequences: ["Ctrl+" + (index + 1), "Alt+" + (index + 1)]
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
    Shortcut { sequence: "F11"; onActivated: root.toggleFullScreen() }
    // Ctrl+B fica para o site (negrito em editores web, como no Chrome); favoritos em Ctrl+Shift+O.
    Shortcut { sequence: "Ctrl+Shift+O"; onActivated: root.showSidebar("bookmarks") }
    Shortcut { sequence: "Ctrl+Shift+K"; enabled: !!(root.store && root.store.keplerEnabled); onActivated: root.toggleKepler() }
    Shortcut { sequence: "Ctrl+Shift+M"; enabled: !!(root.store && root.store.keplerEnabled); onActivated: root.toggleKeplerVoice() }
    Shortcut { sequence: "Ctrl+H"; onActivated: root.showSidebar("history") }
    Shortcut { sequences: ["Ctrl+J", "Ctrl+Shift+Y"]; onActivated: root.showSidebar("downloads") }
    Shortcut { sequence: "Ctrl+Shift+P"; onActivated: root.showSidebar("passwords") }
    Shortcut { sequence: "Ctrl+Shift+L"; onActivated: if (root.currentTab) root.currentTab.requestFill("") }
    Shortcut {
        sequence: "Escape"
        enabled: root.webFullScreen && !mediaButton.down
        onActivated: root.currentView.triggerWebAction(WebEngineView.ExitFullScreen)
    }
    Shortcut {
        sequence: "Escape"
        enabled: root.selectedTabs.length > 1 && !root.inFullScreen
        onActivated: root.clearTabSelection()
    }

    // ---------------------------------------------------------- página
    // A página inicial vive dentro de cada BrowserTab (qml/BrowserTab.qml), montada só quando a
    // aba está visível. No modo dividido cada painel vazio tem a sua, sem depender do foco.

    property Kirigami.Page mainPage: Kirigami.Page {
        padding: 0
        globalToolBarStyle: Kirigami.ApplicationHeaderStyle.None

        ColumnLayout {
            id: mainColumn
            anchors.fill: parent
            spacing: 0
            readonly property bool compactWindow: root.width < StyleTokens.compactBreakpoint

            TabStrip {
                id: tabStrip
                Layout.fillWidth: true
                visible: !root.inFullScreen && !(root.store && root.store.verticalTabs)
                model: tabs
                tabItems: root.tabItems
                currentIndex: root.currentIndex
                activeColor: navBar.Kirigami.Theme.backgroundColor
                audioWaves: !!(root.store && root.store.audioWaves)
                audioWaveStyle: root.store ? root.store.audioWaveStyle : 0
                selectedTabs: root.selectedTabs
                groupInfo: root.groupInfo
                onGroupToggled: (id) => root.toggleGroup(id)
                onDragReleased: (from, to, steps) => root.releaseTab(from, to, steps)
                onGroupMenuRequested: (id) => root.openGroupMenu(id)
                onTabClicked: (index, modifiers) => root.handleTabClick(index, modifiers)
                onContextRequested: (index) => root.prepareTabContext(index)
                onGroupSelectionRequested: root.groupSelectedTabs()
                onUngroupSelectionRequested: root.ungroupSelectedTabs()
                onSplitSelectionRequested: root.splitSelectedTabs()
                onUngroupRequested: (index) => root.ungroupTab(index)
                onSelected: (index) => root.currentIndex = index
                onCloseRequested: (index) => root.closeTab(index)
                onNewTabRequested: root.newTab("")
                onDetachRequested: (index, gx, gy) => root.detachTab(index, gx, gy)
                onSplitRequested: (index) => root.openSplitWith(index)
                onTabDragStarting: (index) => {
                    const t = tabAt(index)
                    if (t) windows.startTabDrag(root, t.tabId, tabs.get(index).incognito, t)
                }
                onTabDragFinished: (index, action) => root.finishTabDrag(index, action)
                tabDropHandler: (id, index) => root.acceptTabDrop(id, index)
                onMoveRequested: (from, to) => root.reorderTab(from, to)
            }

            // Slot superior da barra de navegação (desktop largo); em janelas estreitas (tiling),
            // a barra migra para bottomNavSlot conforme convergência do KDE HIG.
            Item {
                id: topNavSlot
                Layout.fillWidth: true
                Layout.preferredHeight: !mainColumn.compactWindow && !root.inFullScreen ? navBar.implicitHeight : 0
                visible: Layout.preferredHeight > 0
            }

            // Navegação
            QQC2.ToolBar {
                id: navBar
                parent: mainColumn.compactWindow ? bottomNavSlot : topNavSlot
                anchors.fill: parent
                position: mainColumn.compactWindow ? QQC2.ToolBar.Footer : QQC2.ToolBar.Header
                visible: !root.inFullScreen
                Kirigami.Theme.colorSet: Kirigami.Theme.Window
                Kirigami.Theme.inherit: false
                topPadding: StyleTokens.itemSpacing
                bottomPadding: StyleTokens.itemSpacing

                RowLayout {
                    anchors.fill: parent
                    spacing: StyleTokens.itemSpacing

                    NavButton {
                        id: sidebarButton
                        Layout.rightMargin: StyleTokens.itemSpacing
                        readonly property int activeDownloads: root.activeDownloadCount
                        icon.name: root.sidebarVisible ? "sidebar-collapse-left" : "sidebar-expand-left"
                        checkable: true
                        checked: root.sidebarVisible
                        // Com download em andamento, abre direto na lista de downloads
                        onClicked: activeDownloads > 0 && !root.sidebarVisible ? root.openSidebar("downloads")
                                                                                : root.sidebarVisible = !root.sidebarVisible
                        tip: activeDownloads > 0
                             ? (activeDownloads === 1 ? "Baixando 1 arquivo" : "Baixando " + activeDownloads + " arquivos") + "\n"
                               + root.formatBytes(root.runningReceived)
                               + (root.runningTotal > 0 ? " de " + root.formatBytes(root.runningTotal) : "")
                               + (root.runningSpeed > 0 ? " · " + root.formatBytes(root.runningSpeed) + "/s" : "")
                               + (root.runningTotal > 0 && root.runningSpeed > 0
                                  ? " · " + root.formatEta((root.runningTotal - root.runningReceived) / root.runningSpeed).trim() + " restantes" : "")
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
                                width: root.runningTotal > 0
                                       ? parent.width * Math.min(1, root.runningReceived / root.runningTotal) : parent.width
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
                    RowLayout {
                        spacing: StyleTokens.tightSpacing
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
                        readonly property bool marked: (root.store.bookmarkRevision, root.currentView !== null && root.store.isBookmarked(root.currentView.url.toString()))
                        enabled: root.currentTab && !root.currentTab.isBlank
                        icon.name: marked ? "starred-symbolic" : "non-starred-symbolic"
                        icon.color: marked ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.textColor
                        down: bookmarkPopup.visible || pressed
                        property bool _wasOpen: false
                        onPressed: _wasOpen = bookmarkPopup.visible
                        onClicked: {
                            if (!enabled) return
                            if (_wasOpen) { _wasOpen = false; bookmarkPopup.close(); return }
                            const u = root.currentView.url.toString()
                            if (!marked) {
                                root.store.addBookmarkToFolder(u, root.currentView.title, root.currentTab.iconUrl, "")
                            }
                            bookmarkPopup.openFor(u)
                        }
                        tip: marked ? "Editar favorito ou escolher pasta (Ctrl+D)" : "Adicionar aos favoritos (Ctrl+D)"

                        QQC2.Popup {
                            id: bookmarkPopup
                            property string bmUrl: ""
                            property var folderChoices: []
                            property bool creatingFolder: false
                            x: Math.min(0, parent.width - width)
                            y: parent.height + Kirigami.Units.smallSpacing
                            width: Kirigami.Units.gridUnit * 20
                            padding: Kirigami.Units.largeSpacing
                            modal: true
                            dim: false
                            closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutside

                            background: PopupFrame {}

                            function refreshFolders(selectId) {
                                const list = [{ id: "", label: "Favoritos (Raiz)" }]
                                for (const f of root.store.allFolders()) {
                                    list.push({ id: f.id, label: "  ".repeat(f.depth) + f.name })
                                }
                                folderChoices = list
                                const target = selectId !== undefined ? selectId : root.store.bookmarkFolder(bmUrl)
                                const idx = list.findIndex(x => x.id === target)
                                bmFolderCombo.currentIndex = idx >= 0 ? idx : 0
                            }

                            function openFor(u) {
                                bmUrl = u
                                bmTitleField.text = root.store.bookmarkTitle(u) || (root.currentView ? root.currentView.title : "")
                                creatingFolder = false
                                newFolderField.text = ""
                                refreshFolders()
                                open()
                                bmTitleField.forceActiveFocus()
                                bmTitleField.selectAll()
                            }

                            function saveAndClose() {
                                if (bmUrl && bmTitleField.text.trim()) {
                                    root.store.updateBookmarkTitle(bmUrl, bmTitleField.text.trim())
                                }
                                close()
                            }

                            contentItem: ColumnLayout {
                                spacing: Kirigami.Units.mediumSpacing

                                Kirigami.Heading {
                                    level: 4
                                    text: "Favorito salvo"
                                }

                                QQC2.TextField {
                                    id: bmTitleField
                                    Layout.fillWidth: true
                                    placeholderText: "Nome do favorito"
                                    onAccepted: bookmarkPopup.saveAndClose()
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Kirigami.Units.smallSpacing
                                    QQC2.ComboBox {
                                        id: bmFolderCombo
                                        Layout.fillWidth: true
                                        model: bookmarkPopup.folderChoices
                                        textRole: "label"
                                        onActivated: (idx) => {
                                            const item = bookmarkPopup.folderChoices[idx]
                                            if (item && bookmarkPopup.bmUrl) {
                                                root.store.moveBookmarkToFolder(bookmarkPopup.bmUrl, item.id)
                                            }
                                        }
                                    }
                                    QQC2.ToolButton {
                                        icon.name: "folder-new"
                                        checked: bookmarkPopup.creatingFolder
                                        onClicked: {
                                            bookmarkPopup.creatingFolder = !bookmarkPopup.creatingFolder
                                            if (bookmarkPopup.creatingFolder) newFolderField.forceActiveFocus()
                                        }
                                        QQC2.ToolTip.text: "Nova pasta"
                                        QQC2.ToolTip.visible: hovered
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    visible: bookmarkPopup.creatingFolder
                                    spacing: Kirigami.Units.smallSpacing
                                    QQC2.TextField {
                                        id: newFolderField
                                        Layout.fillWidth: true
                                        placeholderText: "Nome da nova pasta"
                                        onAccepted: createFolderBtn.clicked()
                                    }
                                    QQC2.Button {
                                        id: createFolderBtn
                                        text: "Criar"
                                        enabled: newFolderField.text.trim().length > 0
                                        onClicked: {
                                            const parentId = bmFolderCombo.currentIndex >= 0 && bookmarkPopup.folderChoices[bmFolderCombo.currentIndex]
                                                ? bookmarkPopup.folderChoices[bmFolderCombo.currentIndex].id : ""
                                            const fid = root.store.createBookmarkFolder(newFolderField.text, parentId)
                                            if (fid) {
                                                root.store.moveBookmarkToFolder(bookmarkPopup.bmUrl, fid)
                                                bookmarkPopup.creatingFolder = false
                                                newFolderField.text = ""
                                                bookmarkPopup.refreshFolders(fid)
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    QQC2.Button {
                                        text: "Remover"
                                        icon.name: "edit-delete-remove"
                                        onClicked: {
                                            if (bookmarkPopup.bmUrl) root.store.removeBookmark(bookmarkPopup.bmUrl)
                                            bookmarkPopup.close()
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                    QQC2.Button {
                                        text: "Concluído"
                                        icon.name: "dialog-ok-apply"
                                        highlighted: true
                                        onClicked: bookmarkPopup.saveAndClose()
                                    }
                                }
                            }
                        }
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
                            background: PopupFrame {}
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
                        tabItems: root.tabItems
                        tabCount: tabs.count
                        onActivateTab: (index) => root.currentIndex = index
                    }
                    DownloadButton {
                        id: downloadButton
                        count: root.activeDownloadCount
                        progress: root.runningTotal > 0
                                  ? Math.min(1, root.runningReceived / root.runningTotal) : 0
                        tip: (count === 1 ? "Baixando 1 arquivo" : "Baixando " + count + " arquivos") + "\n"
                             + root.formatBytes(root.runningReceived)
                             + (root.runningTotal > 0 ? " de " + root.formatBytes(root.runningTotal) : "")
                             + (root.runningSpeed > 0 ? " · " + root.formatBytes(root.runningSpeed) + "/s" : "")
                             + (root.runningTotal > 0 && root.runningSpeed > 0
                                ? " · " + root.formatEta((root.runningTotal - root.runningReceived) / root.runningSpeed).trim() + " restantes" : "")
                        onOpenRequested: root.showSidebar("downloads")   // alterna: reabrir fecha
                    }
                    NavButton {
                        id: keplerButton
                        readonly property bool isListening: !!(root.kepler && root.kepler.listening)
                        readonly property bool isSpeaking: !!(root.kepler && root.kepler.speakingReply)
                        readonly property bool isVoiceWave: isListening || isSpeaking
                        readonly property bool isWorking: !!(root.kepler && (root.kepler.busy || root.kepler.statusActivity === "working"))
                        readonly property bool wakeOn: !!(root.store && root.store.keplerWakeWord)
                        readonly property color waveColor: isSpeaking
                                                           ? Kirigami.Theme.positiveTextColor
                                                           : Kirigami.Theme.highlightColor
                        readonly property var rawLevels: root.kepler && root.kepler.audioLevels ? root.kepler.audioLevels : []
                        visible: !!(root.store && root.store.keplerEnabled)
                        checkable: true
                        checked: root.keplerVisible || root.keplerAutonomous || isVoiceWave
                        contentItem: Item {
                            implicitWidth: Kirigami.Units.iconSizes.smallMedium
                            implicitHeight: Kirigami.Units.iconSizes.smallMedium

                            // Ícone do Kepler (quando não está no modo ondas de voz)
                            Kirigami.Icon {
                                anchors.centerIn: parent
                                visible: !keplerButton.isVoiceWave
                                width: Kirigami.Units.iconSizes.smallMedium
                                height: Kirigami.Units.iconSizes.smallMedium
                                source: Qt.resolvedUrl(root.keplerAutonomous || keplerButton.isWorking
                                                       ? "../icons/kepler-active.svg"
                                                       : "../icons/kepler.svg")
                                color: (root.keplerAutonomous || keplerButton.isWorking)
                                       ? Kirigami.Theme.highlightColor
                                       : Kirigami.Theme.textColor
                                isMask: true
                            }

                            // Ondas sonoras animadas (reagem à fala ou ao microfone)
                            Row {
                                anchors.centerIn: parent
                                visible: keplerButton.isVoiceWave
                                spacing: 2
                                height: 16

                                Repeater {
                                    model: 4
                                    delegate: Rectangle {
                                        id: waveBar
                                        required property int index
                                        readonly property real lvl: {
                                            const arr = keplerButton.rawLevels
                                            if (arr && arr.length > 0) {
                                                const pos = Math.min(arr.length - 1, Math.floor(index * arr.length / 4))
                                                return Math.max(0.18, Math.min(1.0, Number(arr[pos] || 0) / 7.0))
                                            }
                                            return 0.45 + (index % 2) * 0.25
                                        }
                                        property real fallbackFactor: 1.0
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 2.5
                                        radius: 1.25
                                        height: Math.max(4, Math.min(16, (4 + lvl * 12) * fallbackFactor))
                                        color: keplerButton.waveColor
                                        Behavior on height { NumberAnimation { duration: 90; easing.type: Easing.OutQuad } }
                                        SequentialAnimation on fallbackFactor {
                                            running: keplerButton.isVoiceWave && (!keplerButton.rawLevels || keplerButton.rawLevels.length === 0)
                                            loops: Animation.Infinite
                                            NumberAnimation { from: 0.4; to: 1.0; duration: 280 + waveBar.index * 95; easing.type: Easing.InOutSine }
                                            NumberAnimation { from: 1.0; to: 0.4; duration: 280 + waveBar.index * 95; easing.type: Easing.InOutSine }
                                        }
                                    }
                                }
                            }
                        }
                        tip: keplerButton.isSpeaking
                             ? "Kepler falando · Clique abre painel · Botão direito fala/para (Ctrl+Shift+M)"
                             : keplerButton.isListening
                               ? "Ouvindo você… · Clique abre painel · Botão direito envia (Ctrl+Shift+M)"
                               : root.keplerAutonomous
                                 ? "Kepler operando na página · Clique para abrir o painel (Ctrl+Shift+K)"
                                 : root.keplerDoneUnread
                                   ? "Kepler concluiu a tarefa · Clique para ver a resposta (Ctrl+Shift+K)"
                                   : keplerButton.wakeOn
                                     ? "Kepler ativo (diga 'Kepler') · Clique abre painel · Botão direito fala"
                                     : "Assistente Kepler · Clique abre painel · Botão direito fala (Ctrl+Shift+K)"
                        onClicked: root.toggleKepler()

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.RightButton | Qt.MiddleButton
                            onClicked: root.toggleKeplerVoice()
                        }

                        // Indicador sutil de estado (trabalhando / concluído / escuta ativa)
                        Rectangle {
                            width: 6
                            height: 6
                            radius: 3
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.topMargin: 4
                            anchors.rightMargin: 4
                            visible: !keplerButton.isVoiceWave && (root.keplerAutonomous || keplerButton.isWorking || root.keplerDoneUnread || keplerButton.wakeOn)
                            color: (root.keplerAutonomous || keplerButton.isWorking)
                                   ? Kirigami.Theme.highlightColor
                                   : root.keplerDoneUnread
                                     ? Kirigami.Theme.positiveTextColor
                                     : Kirigami.Theme.focusColor
                        }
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
                            HintMenuItem { hint: "Ctrl+O"; text: "Abrir arquivo…"; icon.name: "document-open"; onTriggered: root.openLocalFile() }
                            HintMenuItem { hint: "Ctrl+N"; text: "Nova janela"; icon.name: "window-new"; onTriggered: root.windows.open([""], false, -1, -1, 0, 0) }
                            HintMenuItem { hint: "Ctrl+Shift+N"; text: "Nova aba anônima"; icon.name: "view-private"; onTriggered: root.newTab("", false, true) }
                            HintMenuItem { hint: "Ctrl+Shift+T"; text: "Reabrir aba fechada"; icon.name: "edit-undo"; enabled: root.closedUrls.length > 0; onTriggered: root.reopenClosedTab() }
                            HintMenuItem {
                                hint: "Ctrl+Shift+D"
                                text: root.splitActive ? "Fechar visualização dividida" : "Dividir tela (lado a lado)"
                                icon.name: root.splitActive ? "view-close" : "view-split-left-right"
                                onTriggered: root.toggleSplit()
                            }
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
                            HintMenuItem { hint: "F11"; text: root.inFullScreen ? "Sair da tela cheia" : "Tela cheia"; icon.name: root.inFullScreen ? "view-restore" : "view-fullscreen"; onTriggered: root.toggleFullScreen() }
                            QQC2.MenuSeparator {}
                            HintMenuItem { hint: "Ctrl+Shift+O"; text: "Painel lateral"; icon.name: "sidebar-expand-left"; onTriggered: root.showSidebar("bookmarks") }
                            HintMenuItem {
                                hint: "Ctrl+Shift+K"
                                text: "Assistente Kepler"
                                icon.source: Qt.resolvedUrl("../icons/kepler.svg")
                                icon.color: Kirigami.Theme.textColor
                                visible: !!(root.store && root.store.keplerEnabled)
                                height: visible ? implicitHeight : 0
                                onTriggered: root.toggleKepler()
                            }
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
                visible: !root.inFullScreen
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
                    readonly property bool shown: root.store && root.store.verticalTabs && !root.inFullScreen
                    Layout.fillHeight: true
                    Layout.preferredWidth: shown ? (expanded ? root.verticalTabsWidth : collapsedWidth) : 0
                    Behavior on Layout.preferredWidth { NumberAnimation { duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic } }
                    visible: shown
                    model: tabs
                    tabItems: root.tabItems
                    currentIndex: root.currentIndex
                    activeColor: navBar.Kirigami.Theme.backgroundColor
                    collapsed: !!(root.store && root.store.verticalTabsCollapsed)
                    audioWaves: !!(root.store && root.store.audioWaves)
                    audioWaveStyle: root.store ? root.store.audioWaveStyle : 0
                    onCollapseToggled: if (root.store) root.store.setVerticalTabsCollapsed(!root.store.verticalTabsCollapsed)
                    selectedTabs: root.selectedTabs
                    groupInfo: root.groupInfo
                    onGroupToggled: (id) => root.toggleGroup(id)
                    onDragReleased: (from, to, steps) => root.releaseTab(from, to, steps)
                    onGroupMenuRequested: (id) => root.openGroupMenu(id)
                    onTabClicked: (index, modifiers) => root.handleTabClick(index, modifiers)
                    onContextRequested: (index) => root.prepareTabContext(index)
                    onGroupSelectionRequested: root.groupSelectedTabs()
                    onUngroupSelectionRequested: root.ungroupSelectedTabs()
                    onSplitSelectionRequested: root.splitSelectedTabs()
                    onUngroupRequested: (index) => root.ungroupTab(index)
                    onSelected: (index) => root.currentIndex = index
                    onCloseRequested: (index) => root.closeTab(index)
                    onNewTabRequested: root.newTab("")
                    onDetachRequested: (index, gx, gy) => root.detachTab(index, gx, gy)
                    onSplitRequested: (index) => root.openSplitWith(index)
                    onMoveRequested: (from, to) => root.reorderTab(from, to)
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
                    readonly property bool shown: root.sidebarVisible && !root.inFullScreen
                    readonly property real effectiveWidth: mainColumn.compactWindow
                        ? Math.min(root.sidebarWidth, Math.max(Kirigami.Units.gridUnit * 14, root.width * 0.44))
                        : root.sidebarWidth
                    Layout.fillHeight: true
                    Layout.preferredWidth: shown ? effectiveWidth : 0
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
                    width: sidebarHolder.effectiveWidth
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
                    onOpenUrl: (url, newTab, background) => root.navigate(url, newTab, background)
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

                Item {
                    id: tabStack
                    QQC2.SplitView.fillWidth: true
                    QQC2.SplitView.fillHeight: true
                    clip: true

                    // Pausa automaticamente o Kepler quando o usuário clica/rola na página manualmente.
                    // Só fica ativo enquanto o Kepler está trabalhando; ao detectar o evento, pausa e repassa o gesto.
                    MouseArea {
                        id: keplerUserInterruptArea
                        anchors.fill: parent
                        z: 999
                        visible: !!(root.kepler && (root.kepler.busy || root.kepler.statusActivity === "working" || root.keplerAutonomous))
                        acceptedButtons: Qt.AllButtons
                        hoverEnabled: false
                        propagateComposedEvents: true
                        onPressed: (mouse) => {
                            if (root.kepler) root.kepler.autoPauseByUser("clique manual")
                            mouse.accepted = false
                        }
                        onWheel: (wheel) => {
                            if (root.kepler) root.kepler.autoPauseByUser("rolagem manual")
                            wheel.accepted = false
                        }
                    }

                    readonly property real handleSize: 6
                    function layoutTabs() {
                        const list = root.tabItems
                        const w = tabStack.width
                        const h = tabStack.height
                        if (root.splitShown && w > 0 && h > 0) {
                            const horiz = root.splitOrientation === "horizontal"
                            const total = (horiz ? w : h) - handleSize
                            const firstSize = Math.max(0, Math.round(total * root.splitRatio))
                            const secondSize = Math.max(0, total - firstSize)
                            for (let i = 0; i < list.length; i++) {
                                const t = list[i]
                                if (!t) continue
                                if (t === root.splitFirstTab) {
                                    t.visible = true
                                    t.x = 0
                                    t.y = 0
                                    t.width = horiz ? firstSize : w
                                    t.height = horiz ? h : firstSize
                                } else if (t === root.splitSecondTab) {
                                    t.visible = true
                                    t.x = horiz ? firstSize + handleSize : 0
                                    t.y = horiz ? 0 : firstSize + handleSize
                                    t.width = horiz ? secondSize : w
                                    t.height = horiz ? h : secondSize
                                } else {
                                    t.visible = false
                                }
                            }
                        } else {
                            const cur = root.currentTab
                            for (let i = 0; i < list.length; i++) {
                                const t = list[i]
                                if (!t) continue
                                const show = t === cur
                                t.visible = show
                                if (show) {
                                    t.x = 0
                                    t.y = 0
                                    t.width = w
                                    t.height = h
                                }
                            }
                        }
                        // Força o repaint imediato no compositor (evita só atualizar ao mover a janela)
                        for (let i = 0; i < list.length; i++) {
                            const t = list[i]
                            if (t && t.visible) {
                                t.update()
                                if (t.view && t.view.update) t.view.update()
                            }
                        }
                        tabStack.update()
                    }

                    onWidthChanged: layoutTabs()
                    onHeightChanged: layoutTabs()
                    Component.onCompleted: layoutTabs()

                    function scheduleLayout() {
                        Qt.callLater(tabStack.layoutTabs)
                    }

                    Connections {
                        target: root
                        function onTabItemsChanged() { tabStack.scheduleLayout() }
                        function onCurrentIndexChanged() { tabStack.scheduleLayout() }
                        function onSplitShownChanged() { tabStack.scheduleLayout() }
                        function onSplitFirstTabChanged() { tabStack.scheduleLayout() }
                        function onSplitSecondTabChanged() { tabStack.scheduleLayout() }
                        function onSplitOrientationChanged() { tabStack.scheduleLayout() }
                        function onSplitRatioChanged() { tabStack.layoutTabs() }
                        function onInFullScreenChanged() { tabStack.scheduleLayout() }
                    }

                    // Foco visual e clique para ativar cada painel no modo dividido
                    Repeater {
                        model: root.splitShown ? [root.splitFirstTab, root.splitSecondTab] : []
                        delegate: Item {
                            id: paneOverlay
                            required property var modelData
                            readonly property bool focused: modelData === root.currentTab
                            x: modelData ? modelData.x : 0
                            y: modelData ? modelData.y : 0
                            width: modelData ? modelData.width : 0
                            height: modelData ? modelData.height : 0
                            z: 10

                            Rectangle {
                                anchors.fill: parent
                                color: "transparent"
                                border.width: paneOverlay.focused ? 2 : 0
                                border.color: Qt.alpha(Kirigami.Theme.highlightColor, 0.75)
                            }
                            MouseArea {
                                anchors.fill: parent
                                propagateComposedEvents: true
                                acceptedButtons: Qt.AllButtons
                                onPressed: (mouse) => {
                                    const idx = root.tabItems.indexOf(paneOverlay.modelData)
                                    if (idx >= 0 && idx !== root.currentIndex) root.currentIndex = idx
                                    mouse.accepted = false
                                }
                            }
                        }
                    }

                    // Escudo transparente durante o arraste: impede as WebEngineViews de engolir eventos
                    MouseArea {
                        id: splitDragShield
                        anchors.fill: parent
                        z: 19
                        visible: splitHandle.dragging
                        enabled: splitHandle.dragging
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton
                        cursorShape: splitHandle.horiz ? Qt.SplitHCursor : Qt.SplitVCursor
                    }

                    // Barra divisória arrastável + alça central moderna (botões só aparecem ao passar o mouse na alça)
                    Item {
                        id: splitHandle
                        readonly property bool horiz: root.splitOrientation === "horizontal"
                        property bool dragging: false
                        property real dragStartCoord: 0
                        property real dragStartRatio: 0.5
                        visible: root.splitShown
                        z: 20
                        x: horiz ? (root.splitFirstTab ? root.splitFirstTab.width : 0) : 0
                        y: horiz ? 0 : (root.splitFirstTab ? root.splitFirstTab.height : 0)
                        width: horiz ? tabStack.handleSize : tabStack.width
                        height: horiz ? tabStack.height : tabStack.handleSize

                        function beginDrag(sourceItem, mouseX, mouseY) {
                            const p = sourceItem.mapToItem(tabStack, mouseX, mouseY)
                            dragging = true
                            dragStartRatio = root.splitRatio
                            dragStartCoord = horiz ? p.x : p.y
                        }
                        function updateDrag(sourceItem, mouseX, mouseY) {
                            if (!dragging) return
                            const p = sourceItem.mapToItem(tabStack, mouseX, mouseY)
                            const coord = horiz ? p.x : p.y
                            const total = Math.max(1, (horiz ? tabStack.width : tabStack.height) - tabStack.handleSize)
                            root.splitRatio = Math.max(0.2, Math.min(0.8, dragStartRatio + (coord - dragStartCoord) / total))
                        }
                        function endDrag() {
                            dragging = false
                        }

                        // Linha sutil do divisor
                        Rectangle {
                            anchors.fill: parent
                            color: splitHandle.dragging
                                ? Qt.alpha(Kirigami.Theme.highlightColor, 0.75)
                                : splitDrag.containsMouse
                                    ? Qt.alpha(Kirigami.Theme.highlightColor, 0.45)
                                    : Qt.alpha(Kirigami.Theme.textColor, 0.14)
                            Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
                        }

                        // Área de arraste ao longo de toda a divisória
                        MouseArea {
                            id: splitDrag
                            anchors.fill: parent
                            anchors.leftMargin: splitHandle.horiz ? -5 : 0
                            anchors.rightMargin: splitHandle.horiz ? -5 : 0
                            anchors.topMargin: splitHandle.horiz ? 0 : -5
                            anchors.bottomMargin: splitHandle.horiz ? 0 : -5
                            hoverEnabled: true
                            preventStealing: true
                            cursorShape: splitHandle.horiz ? Qt.SplitHCursor : Qt.SplitVCursor
                            onDoubleClicked: root.splitRatio = 0.5
                            onPressed: (mouse) => splitHandle.beginDrag(splitDrag, mouse.x, mouse.y)
                            onPositionChanged: (mouse) => splitHandle.updateDrag(splitDrag, mouse.x, mouse.y)
                            onReleased: splitHandle.endDrag()
                            onCanceled: splitHandle.endDrag()
                        }

                        // Alça central compacta e evidente: em repouso mostra 3 pontos;
                        // ao passar o mouse expande suavemente revelando os 3 botões modernos.
                        Rectangle {
                            id: splitPill
                            readonly property bool expanded: splitPillHover.hovered && !splitHandle.dragging
                            readonly property int btnSize: 26
                            readonly property real gripW: splitHandle.horiz ? 14 : 44
                            readonly property real gripH: splitHandle.horiz ? 44 : 14
                            readonly property real openW: splitHandle.horiz ? btnSize + 6 : btnSize * 3 + 10
                            readonly property real openH: splitHandle.horiz ? btnSize * 3 + 10 : btnSize + 6
                            anchors.centerIn: parent
                            width: expanded ? openW : gripW
                            height: expanded ? openH : gripH
                            radius: Math.min(width, height) / 2
                            clip: true
                            color: expanded
                                ? Kirigami.Theme.backgroundColor
                                : (splitHandle.dragging || splitDrag.containsMouse
                                    ? Kirigami.Theme.highlightColor
                                    : Kirigami.Theme.backgroundColor)
                            border.width: 1
                            border.color: splitHandle.dragging || splitDrag.containsMouse || expanded
                                ? Qt.alpha(Kirigami.Theme.highlightColor, 0.7)
                                : Qt.alpha(Kirigami.Theme.textColor, 0.28)
                            Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
                            Behavior on border.color { ColorAnimation { duration: Kirigami.Units.shortDuration } }

                            HoverHandler { id: splitPillHover }

                            // Permite arrastar ou dar duplo clique diretamente na alça central
                            MouseArea {
                                id: gripDrag
                                anchors.fill: parent
                                enabled: !splitPill.expanded
                                preventStealing: true
                                cursorShape: splitHandle.horiz ? Qt.SplitHCursor : Qt.SplitVCursor
                                onDoubleClicked: root.splitRatio = 0.5
                                onPressed: (mouse) => splitHandle.beginDrag(gripDrag, mouse.x, mouse.y)
                                onPositionChanged: (mouse) => splitHandle.updateDrag(gripDrag, mouse.x, mouse.y)
                                onReleased: splitHandle.endDrag()
                                onCanceled: splitHandle.endDrag()
                            }

                            // 3 pontos de pegada visíveis quando recolhido (evidente que é clicável/arrastável)
                            Grid {
                                anchors.centerIn: parent
                                columns: splitHandle.horiz ? 1 : 3
                                rows: splitHandle.horiz ? 3 : 1
                                spacing: 4
                                opacity: splitPill.expanded ? 0 : 1
                                Behavior on opacity { NumberAnimation { duration: 90 } }

                                Repeater {
                                    model: 3
                                    Rectangle {
                                        width: 4
                                        height: 4
                                        radius: 2
                                        color: (splitHandle.dragging || splitDrag.containsMouse)
                                            ? Kirigami.Theme.highlightedTextColor
                                            : Qt.alpha(Kirigami.Theme.textColor, 0.65)
                                    }
                                }
                            }

                            // Barra compacta de ações: sempre renderizada, revelada apenas no hover da alça
                            Grid {
                                id: pillLayout
                                anchors.centerIn: parent
                                columns: splitHandle.horiz ? 1 : 3
                                rows: splitHandle.horiz ? 3 : 1
                                spacing: 2
                                enabled: splitPill.expanded
                                opacity: splitPill.expanded ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 120 } }

                                QQC2.ToolButton {
                                    id: orientBtn
                                    width: splitPill.btnSize
                                    height: splitPill.btnSize
                                    padding: 0
                                    contentItem: Item {
                                        Kirigami.Icon {
                                            anchors.centerIn: parent
                                            width: 16
                                            height: 16
                                            source: splitHandle.horiz ? "view-split-top-bottom" : "view-split-left-right"
                                            color: orientBtn.hovered ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor
                                        }
                                    }
                                    background: Rectangle {
                                        radius: width / 2
                                        color: orientBtn.down ? Qt.alpha(Kirigami.Theme.highlightColor, 0.28)
                                             : orientBtn.hovered ? Qt.alpha(Kirigami.Theme.highlightColor, 0.16)
                                             : "transparent"
                                        Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
                                    }
                                    QQC2.ToolTip.visible: hovered
                                    QQC2.ToolTip.text: splitHandle.horiz ? "Empilhar (cima / baixo)" : "Lado a lado"
                                    onClicked: root.toggleSplitOrientation()
                                }
                                QQC2.ToolButton {
                                    id: swapBtn
                                    width: splitPill.btnSize
                                    height: splitPill.btnSize
                                    padding: 0
                                    contentItem: Item {
                                        Kirigami.Icon {
                                            anchors.centerIn: parent
                                            width: 16
                                            height: 16
                                            source: splitHandle.horiz ? "transform-move-horizontal" : "transform-move-vertical"
                                            color: swapBtn.hovered ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor
                                        }
                                    }
                                    background: Rectangle {
                                        radius: width / 2
                                        color: swapBtn.down ? Qt.alpha(Kirigami.Theme.highlightColor, 0.28)
                                             : swapBtn.hovered ? Qt.alpha(Kirigami.Theme.highlightColor, 0.16)
                                             : "transparent"
                                        Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
                                    }
                                    QQC2.ToolTip.visible: hovered
                                    QQC2.ToolTip.text: "Trocar lados"
                                    onClicked: root.swapSplit()
                                }
                                QQC2.ToolButton {
                                    id: closeSplitBtn
                                    width: splitPill.btnSize
                                    height: splitPill.btnSize
                                    padding: 0
                                    contentItem: Item {
                                        Kirigami.Icon {
                                            anchors.centerIn: parent
                                            width: 16
                                            height: 16
                                            source: "view-close"
                                            color: closeSplitBtn.hovered ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
                                        }
                                    }
                                    background: Rectangle {
                                        radius: width / 2
                                        color: closeSplitBtn.down ? Qt.alpha(Kirigami.Theme.negativeTextColor, 0.28)
                                             : closeSplitBtn.hovered ? Qt.alpha(Kirigami.Theme.negativeTextColor, 0.16)
                                             : "transparent"
                                        Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
                                    }
                                    QQC2.ToolTip.visible: hovered
                                    QQC2.ToolTip.text: "Fechar divisão"
                                    onClicked: root.closeSplit()
                                }
                            }
                        }
                    }

                    // Borda envolvendo a página enquanto o Kepler opera autonomamente na tela
                    Rectangle {
                        id: keplerAutoBorder
                        anchors.fill: parent
                        z: 25
                        visible: root.keplerAutonomous
                        color: "transparent"
                        radius: 2
                        border.width: 3
                        border.color: Kirigami.Theme.highlightColor
                        property real pulseOpacity: 0.9
                        opacity: pulseOpacity
                        SequentialAnimation on pulseOpacity {
                            running: keplerAutoBorder.visible
                            loops: Animation.Infinite
                            NumberAnimation { from: 0.50; to: 1.0; duration: 750; easing.type: Easing.InOutSine }
                            NumberAnimation { from: 1.0; to: 0.50; duration: 750; easing.type: Easing.InOutSine }
                        }

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 3
                            color: "transparent"
                            border.width: 2
                            border.color: Qt.alpha(Kirigami.Theme.highlightColor, 0.35)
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

                // Borda arrastável para ajustar a largura do painel do Kepler
                Rectangle {
                    Layout.fillHeight: true
                    implicitWidth: 1
                    visible: keplerHolder.visible
                    color: Qt.alpha(Kirigami.Theme.textColor, keplerResize.containsMouse || keplerResize.pressed ? 0.35 : 0.15)
                    Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
                    MouseArea {
                        id: keplerResize
                        anchors.fill: parent
                        anchors.leftMargin: -4
                        anchors.rightMargin: -4
                        hoverEnabled: true
                        cursorShape: Qt.SplitHCursor
                        onPositionChanged: (mouse) => {
                            if (!pressed) return
                            const p = mapToItem(keplerHolder.parent, mouse.x, 0)
                            const maxW = Math.max(Kirigami.Units.gridUnit * 18, keplerHolder.parent.width * 0.55)
                            root.keplerWidth = Math.max(Kirigami.Units.gridUnit * 16, Math.min(maxW, keplerHolder.parent.width - p.x))
                        }
                    }
                }

                // Painel lateral direito do Kepler (opcional e carregado sob demanda)
                Item {
                    id: keplerHolder
                    readonly property bool shown: !!(root.store && root.store.keplerEnabled) && root.keplerVisible && !root.inFullScreen
                    readonly property real effectiveWidth: mainColumn.compactWindow
                        ? Math.min(root.keplerWidth, Math.max(Kirigami.Units.gridUnit * 15, root.width * 0.46))
                        : root.keplerWidth
                    Layout.fillHeight: true
                    Layout.preferredWidth: shown ? effectiveWidth : 0
                    visible: Layout.preferredWidth > 0
                    clip: true
                    Behavior on Layout.preferredWidth {
                        enabled: !keplerResize.pressed
                        NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
                    }

                    Loader {
                        id: keplerLoader
                        active: false
                        anchors.fill: parent
                        sourceComponent: Component {
                            KeplerPanel {
                                shown: keplerHolder.shown
                                kepler: root.kepler
                                store: root.store
                                currentTab: root.currentTab
                                onOpenUrl: (url, newTab, background) => root.navigate(url, newTab, background)
                                onCloseRequested: root.keplerVisible = false
                                onRequestPageContext: (cb) => root.extractActivePageContext(cb)
                            }
                        }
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
                    QQC2.ToolButton {
                        icon.name: "go-up"
                        text: "Ocorrência anterior"
                        display: QQC2.AbstractButton.IconOnly
                        onClicked: root.currentView.findText(findField.text, WebEngineView.FindBackward)
                        QQC2.ToolTip.text: text + " (Shift+Enter)"; QQC2.ToolTip.visible: hovered; QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                    }
                    QQC2.ToolButton {
                        icon.name: "go-down"
                        text: "Próxima ocorrência"
                        display: QQC2.AbstractButton.IconOnly
                        onClicked: root.currentView.findText(findField.text)
                        QQC2.ToolTip.text: text + " (Enter)"; QQC2.ToolTip.visible: hovered; QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                    }
                    QQC2.Label { id: findStatus; opacity: StyleTokens.secondaryTextOpacity }
                    Item { Layout.fillWidth: true }
                    QQC2.ToolButton {
                        id: findClose
                        icon.name: "window-close"
                        text: "Fechar busca na página"
                        display: QQC2.AbstractButton.IconOnly
                        QQC2.ToolTip.text: "Fechar (Esc)"; QQC2.ToolTip.visible: hovered; QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        onClicked: {
                            root.findVisible = false
                            findField.text = ""
                            if (root.currentView) { root.currentView.findText(""); root.currentView.forceActiveFocus() }
                        }
                    }
                }
            }

            // Slot inferior da barra de navegação em janelas estreitas (convergência KDE HIG)
            Item {
                id: bottomNavSlot
                Layout.fillWidth: true
                Layout.preferredHeight: mainColumn.compactWindow && !root.inFullScreen ? navBar.implicitHeight : 0
                visible: Layout.preferredHeight > 0
            }
        }
    }

    component NavButton: QQC2.ToolButton {
        property string tip
        text: tip
        display: QQC2.AbstractButton.IconOnly
        QQC2.ToolTip.text: tip
        QQC2.ToolTip.visible: hovered && tip !== ""
        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
    }
}
