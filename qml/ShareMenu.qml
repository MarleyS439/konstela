// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import "Text.js" as T

// "Compartilhar página": KDE Connect (aparelhos pareados e conectados agora), copiar link,
// e-mail e código QR. Só endereços web: páginas internas e arquivos locais não são compartilhados.
QQC2.Menu {
    id: menu

    property var plasma
    property var store
    property string url
    property string pageTitle
    signal qrRequested(string url, string title)
    signal shared(string message)

    readonly property bool webPage: /^https?:\/\//i.test(url)
    readonly property var devices: plasma ? plasma.devices : []

    title: "Compartilhar página"
    icon.name: "document-share"
    enabled: webPage

    onAboutToShow: if (plasma) plasma.refreshDevices()

    function deviceIcon(type) {
        return type === "smartphone" || type === "phone" ? "smartphone"
             : type === "tablet" ? "tablet"
             : type === "tv" ? "video-television"
             : type === "laptop" ? "computer-laptop" : "computer"
    }

    Instantiator {
        model: menu.devices
        delegate: QQC2.MenuItem {
            required property var modelData
            text: "Enviar para " + (modelData.name || "aparelho") + " (KDE Connect)"
            icon.name: menu.deviceIcon(modelData.type)
            onTriggered: {
                const ok = menu.plasma.shareToDevice(modelData.id, menu.url)
                menu.shared(ok ? "Página enviada para " + modelData.name
                               : "Não foi possível enviar para " + modelData.name)
            }
        }
        onObjectAdded: (index, object) => menu.insertItem(index, object)
        onObjectRemoved: (index, object) => menu.removeItem(object)
    }
    QQC2.MenuItem {
        visible: menu.devices.length === 0
        height: visible ? implicitHeight : 0
        enabled: false
        text: "KDE Connect: nenhum aparelho conectado"
        icon.name: "kdeconnect"
    }
    QQC2.MenuSeparator {}
    QQC2.MenuItem {
        text: "Copiar link"
        icon.name: "edit-copy"
        onTriggered: { menu.store.copyText(menu.url); menu.shared("Link copiado") }
    }
    QQC2.MenuItem {
        text: "Enviar por e-mail…"
        icon.name: "mail-message-new"
        onTriggered: menu.store.openExternally("mailto:?subject=" + encodeURIComponent(T.clean(menu.pageTitle))
                                               + "&body=" + encodeURIComponent(menu.url))
    }
    QQC2.MenuItem {
        text: "Mostrar código QR…"
        icon.name: "view-barcode-qr"
        onTriggered: menu.qrRequested(menu.url, menu.pageTitle)
    }
}
