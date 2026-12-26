// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick

// Vive no contexto do QQmlEngine, não no da janela. Assim a BrowserTab mantém
// seu contexto e sua WebEngineView ao ser reparentada para outra janela.
QtObject {
    id: factory

    function createTab(parentItem, host, url, privateTab) {
        return tabComponent.createObject(parentItem, {
            hostWindow: host,
            initialUrl: url || "",
            incognito: privateTab === true
        })
    }

    property Component tabComponent: Component {
        BrowserTab {
            id: tabDelegate
            property var hostWindow: null
            store: hostWindow ? hostWindow.store : null
            passwords: hostWindow ? hostWindow.passwords : null
            security: hostWindow ? hostWindow.security : null
            adblock: hostWindow ? hostWindow.adblock : null
            waveActive: !!(hostWindow && hostWindow.store && hostWindow.store.audioWaves)
                        && view.recentlyAudible && !hostWindow.inFullScreen
            profile: !hostWindow ? null : incognito ? hostWindow.incognitoProfile : hostWindow.browserProfile
            permissions: hostWindow ? hostWindow.permissions : null
            securityLog: hostWindow ? hostWindow.securityLog : null
            brandIcon: hostWindow && hostWindow.windows ? hostWindow.windows.brandIcon : ""
            onOpenInNewTabRequested: target => hostWindow.newTab(target, true, incognito)
            onPageUrlChanged: if (hostWindow) hostWindow.sessionDirty = true
            onPageTitleChanged: if (hostWindow) hostWindow.sessionDirty = true
            onTabGroupIdChanged: if (hostWindow) hostWindow.sessionDirty = true
            onTabGroupNameChanged: if (hostWindow) hostWindow.sessionDirty = true
            onTabGroupCollapsedChanged: if (hostWindow) hostWindow.sessionDirty = true
            onNewWindowRequested: request => hostWindow.handleNewWindow(request, incognito)
            onSecurityLogRequested: hostWindow.openSidebar("security")
            onPermissionRequested: permission => hostWindow.handlePermission(permission, tabDelegate, incognito)
            onFullScreenToggled: on => hostWindow.setWebFullScreen(on)
            onCloseRequested: hostWindow.closeTabObject(tabDelegate)
            onLoginSubmitted: (site, user, password) => hostWindow.onLoginSubmitted(site, user, password)
            onFillBlocked: (reason, user) => hostWindow.askFillAnyway(tabDelegate, reason, user)
            onInspectRequested: fromMenu => hostWindow.inspect(tabDelegate, fromMenu)
            onContextMenuRequested: info => hostWindow.pageMenuItem().show(tabDelegate, info)
            onUploadFileRequested: (request, multi, folder) => hostWindow.handleTabUpload(request, multi, folder)
            onSaveFileRequested: request => hostWindow.handleTabSave(request)
            onElementBlocked: rule => rule
                ? hostWindow.showPassiveNotification("Elemento escondido em " + tabDelegate.host, 6000,
                      "Desfazer", () => { hostWindow.store.removeUserRule(rule); tabDelegate.view.reload() })
                : hostWindow.showPassiveNotification("Elemento escondido só nesta página (aba anônima não guarda regras)", "short")
            onScreenShareRequested: request => hostWindow.handleTabScreenShare(tabDelegate, request, tabDelegate.host)
        }
    }
}
