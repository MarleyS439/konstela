// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "Text.js" as T

// Gerenciador de tarefas (Shift+Esc): quanto cada aba gasta de memória e processador, em
// todas as janelas, com atalhos para ir até ela, tirá-la da memória ou fechá-la.
Kirigami.Dialog {
    id: dialog
    property var windows
    property var resources

    property var rows: []           // [{id, title, state, mb, cpu, shared, ...}]
    property var other: ({ mb: 0, cpu: 0 })
    property int totalMb: 0

    title: "Gerenciador de tarefas"
    padding: 0
    preferredWidth: Kirigami.Units.gridUnit * 36
    preferredHeight: Kirigami.Units.gridUnit * 26
    standardButtons: Kirigami.Dialog.NoButton
    customFooterActions: [
        Kirigami.Action {
            text: "Liberar memória agora"; icon.name: "edit-clear"
            onTriggered: { dialog.resources.freeNow(); later.restart() }
        },
        Kirigami.Action { text: "Fechar"; icon.name: "dialog-close"; onTriggered: dialog.close() }
    ]

    // Colunas de largura fixa, as mesmas no cabeçalho e nas linhas (nada estica com o conteúdo)
    readonly property real colMem: Kirigami.Units.gridUnit * 5
    readonly property real colCpu: Kirigami.Units.gridUnit * 3.5
    readonly property real colActions: actionProbe.implicitWidth * 4
    readonly property int lockedCount: rows.filter(x => x.keepAwake === true).length
    readonly property real colIcon: Kirigami.Units.iconSizes.small
    readonly property real colSpacing: Kirigami.Units.largeSpacing

    // Memória que já merece atenção (vermelho). Uma aba com 400 MB é um site pesado; o Konstela
    // e o motor partem de ~370–440 MB só com Qt, Kirigami e Chromium, então o limite deles é 1 GB.
    readonly property int heavyTabMb: 400
    readonly property int heavyEngineMb: 1024

    readonly property var stateText: ({
        active: "", frozen: "Em repouso", discarded: "Fora da memória", pending: "Ainda não carregada"
    })

    function refresh() {
        if (!windows || !resources) return
        const tabs = windows.allTabs().filter(t => !t.blank)
        const pids = [...new Set(tabs.map(t => t.pid).filter(p => p > 0))]
        const stats = resources.processStats(pids)
        const perPid = {}
        for (const t of tabs) if (t.pid > 0) perPid[t.pid] = (perPid[t.pid] || 0) + 1
        let total = stats.other.mb
        for (const p of pids) total += (stats.procs[String(p)] || { mb: 0 }).mb
        const engine = { id: "", title: "Konstela e motor", detail: "Interface, placa de vídeo, rede e extensões",
                         mb: stats.other.mb, cpu: stats.other.cpu, fixed: true }
        rows = [engine].concat(tabs.map(t => {
            const s = t.pid > 0 ? stats.procs[String(t.pid)] : null
            return Object.assign({}, t, { mb: s ? s.mb : 0, cpu: s ? s.cpu : 0, zram: s ? (s.zram || 0) : 0, shared: t.pid > 0 ? perPid[t.pid] : 0 })
        }).sort((a, b) => (b.mb - a.mb) || (b.cpu - a.cpu)))
        other = stats.other
        totalMb = total
    }

    onOpened: { refresh(); ticker.start() }
    onClosed: ticker.stop()
    Timer { id: ticker; interval: 2000; repeat: true; onTriggered: dialog.refresh() }
    Timer { id: later; interval: 1500; onTriggered: dialog.refresh() }

    // (o diálogo dá a largura ao primeiro filho do conteúdo: este layout tem de ser o único)
    ColumnLayout {
        spacing: 0

        // Medidas do estilo (invisíveis, fora do layout): largura de um botão e recuo das linhas
        QQC2.ToolButton { id: actionProbe; visible: false; icon.name: "tab-close"; display: QQC2.AbstractButton.IconOnly }
        QQC2.ItemDelegate { id: rowProbe; visible: false }

        QQC2.ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            // Altura máxima da área de lista: sem este teto, o implicitHeight do ListView cresce
            // com o número de abas e estica o diálogo inteiro (em vez de rolar). Com o teto, muitas
            // abas passam a rolar dentro desta área.
            Layout.preferredHeight: Kirigami.Units.gridUnit * 20
            Layout.maximumHeight: Kirigami.Units.gridUnit * 20
            contentWidth: availableWidth
            ListView {
                id: list
                clip: true
                reuseItems: true
                model: dialog.rows
                delegate: row
                // Cabeçalho dentro da lista: mesmo recuo e mesma barra de rolagem das linhas
                headerPositioning: ListView.OverlayHeader
                header: QQC2.Control {
                    z: 2
                    width: list.width
                    leftPadding: rowProbe.leftPadding
                    rightPadding: rowProbe.rightPadding
                    topPadding: Kirigami.Units.largeSpacing
                    bottomPadding: Kirigami.Units.smallSpacing
                    background: Rectangle {
                        color: Kirigami.Theme.backgroundColor
                        Kirigami.Separator { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } }
                    }
                    contentItem: RowLayout {
                        spacing: dialog.colSpacing
                        QQC2.Label {
                            text: "Aba"; font.bold: true; Layout.fillWidth: true
                            Layout.leftMargin: dialog.colIcon + dialog.colSpacing      // alinhado ao título, depois do ícone
                        }
                        QQC2.Label {
                            text: "Memória"; font.bold: true; horizontalAlignment: Text.AlignRight
                            Layout.preferredWidth: dialog.colMem; Layout.minimumWidth: dialog.colMem; Layout.maximumWidth: dialog.colMem
                        }
                        QQC2.Label {
                            text: "CPU"; font.bold: true; horizontalAlignment: Text.AlignRight
                            Layout.preferredWidth: dialog.colCpu; Layout.minimumWidth: dialog.colCpu; Layout.maximumWidth: dialog.colCpu
                        }
                        Item { Layout.preferredWidth: dialog.colActions; Layout.minimumWidth: dialog.colActions }
                    }
                }
            }
        }
        Kirigami.Separator { Layout.fillWidth: true }
        QQC2.Label {
            // Largura preferida 0 + fillWidth: o texto quebra na largura do diálogo. Sem isso, a
            // largura do texto numa linha só esticava o layout para fora do diálogo e as colunas
            // Memória e CPU (alinhadas à direita) ficavam cortadas.
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            Layout.margins: Kirigami.Units.largeSpacing
            wrapMode: Text.WordWrap
            opacity: 0.8
            text: "Total: cerca de " + dialog.totalMb + " MB"
                  + (dialog.resources ? " · livre no sistema: " + (dialog.resources.availableMB / 1024).toFixed(1) + " GB" : "")
                  + ". Abas do mesmo site dividem um processo: a memória aparece em cada uma delas. Abas em repouso comprimidas mostram só o que ficou na RAM."
        }
        QQC2.Label {
            visible: dialog.lockedCount > 0
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            Layout.bottomMargin: Kirigami.Units.largeSpacing
            wrapMode: Text.WordWrap
            font: Kirigami.Theme.smallFont
            opacity: 0.75
            text: (dialog.lockedCount === 1 ? "1 aba travada" : dialog.lockedCount + " abas travadas")
                  + ". Manter muitas abas travadas impede a economia de memória e CPU, podendo causar aquecimento ou travamentos."
        }
    }

    Component {
        id: row
        QQC2.ItemDelegate {
            id: d
            required property var modelData
            readonly property var r: modelData
            readonly property bool fixed: r.fixed === true
            readonly property bool idle: !fixed && r.state !== "active"
            width: list.width
            hoverEnabled: true
            onClicked: if (!fixed) { dialog.windows.tabCommand(r.id, "show"); dialog.close() }
            contentItem: RowLayout {
                spacing: dialog.colSpacing
                Kirigami.Icon {
                    source: d.fixed ? "konstela" : d.r.incognito ? "view-private" : d.r.audible ? "audio-volume-high" : "tab-new"
                    fallback: "applications-internet"
                    Layout.preferredWidth: dialog.colIcon
                    Layout.preferredHeight: dialog.colIcon
                    opacity: d.idle ? 0.5 : 1
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    QQC2.Label {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        text: d.r.title || ""
                        font.bold: d.r.current === true
                        opacity: d.idle ? 0.6 : 1
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        font: Kirigami.Theme.smallFont
                        opacity: 0.7
                        visible: text !== ""
                        text: d.fixed ? d.r.detail : [
                            d.r.keepAwake ? "Travada (não suspende)" : "",
                            dialog.stateText[d.r.state] || "",
                            d.r.zram >= 1 ? "comprimida: " + d.r.zram + " MB no zram" : "",
                            d.r.shared > 1 ? "processo dividido com " + (d.r.shared - 1) + (d.r.shared === 2 ? " aba" : " abas") : "",
                            dialog.rows.some(x => x.window > 1) ? "janela " + d.r.window : ""
                        ].filter(x => x).join(" · ")
                    }
                }
                QQC2.Label {
                    text: d.r.mb > 0 ? d.r.mb + " MB" : "—"
                    horizontalAlignment: Text.AlignRight
                    Layout.preferredWidth: dialog.colMem; Layout.minimumWidth: dialog.colMem; Layout.maximumWidth: dialog.colMem
                    color: d.r.mb > (d.fixed ? dialog.heavyEngineMb : dialog.heavyTabMb) ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
                }
                QQC2.Label {
                    text: d.r.mb > 0 || d.fixed ? Math.round(d.r.cpu) + "%" : "—"
                    horizontalAlignment: Text.AlignRight
                    Layout.preferredWidth: dialog.colCpu; Layout.minimumWidth: dialog.colCpu; Layout.maximumWidth: dialog.colCpu
                    color: d.r.cpu > 50 ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
                }
                // Sempre ocupa a coluna (vazia na linha do motor): as outras colunas não andam
                RowLayout {
                    Layout.preferredWidth: dialog.colActions
                    Layout.minimumWidth: dialog.colActions
                    Layout.maximumWidth: dialog.colActions
                    spacing: 0
                    opacity: d.fixed ? 0 : 1
                    enabled: !d.fixed
                    QQC2.ToolButton {
                        icon.name: "go-jump"
                        display: QQC2.AbstractButton.IconOnly
                        text: "Ir para a aba"
                        QQC2.ToolTip.visible: hovered; QQC2.ToolTip.text: text
                        onClicked: { dialog.windows.tabCommand(d.r.id, "show"); dialog.close() }
                    }
                    QQC2.ToolButton {
                        icon.name: d.r.keepAwake ? "object-locked" : "object-unlocked"
                        checked: d.r.keepAwake === true
                        display: QQC2.AbstractButton.IconOnly
                        text: d.r.keepAwake
                            ? "Destravar aba (permitir suspender)"
                            : "Travar aba (não suspender)\nTravar muitas abas aumenta o uso de memória e CPU, podendo causar aquecimento ou travamentos."
                        QQC2.ToolTip.visible: hovered; QQC2.ToolTip.text: text
                        onClicked: { dialog.windows.tabCommand(d.r.id, "toggleLock"); dialog.refresh(); later.restart() }
                    }
                    QQC2.ToolButton {
                        icon.name: "media-playback-pause"
                        display: QQC2.AbstractButton.IconOnly
                        text: d.r.current ? "É a aba aberta: não dá para tirar da memória"
                            : d.r.keepAwake ? "Aba travada: destrave para poder tirar da memória"
                            : d.r.unsaved ? "Tem texto digitado e não enviado: tirar da memória o perderia"
                            : "Tirar da memória (recarrega ao abrir)"
                        enabled: !d.r.current && !d.r.keepAwake && !d.r.unsaved && (d.r.state === "active" || d.r.state === "frozen")
                        QQC2.ToolTip.visible: hovered; QQC2.ToolTip.text: text
                        onClicked: { dialog.windows.tabCommand(d.r.id, "discard"); later.restart() }
                    }
                    QQC2.ToolButton {
                        icon.name: "tab-close"
                        display: QQC2.AbstractButton.IconOnly
                        text: "Fechar a aba"
                        QQC2.ToolTip.visible: hovered; QQC2.ToolTip.text: text
                        onClicked: { dialog.windows.tabCommand(d.r.id, "close"); later.restart() }
                    }
                }
            }
        }
    }
}
