// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import Qt.labs.folderlistmodel
import org.kde.kirigami as Kirigami

// Seletor de arquivo para upload (<input type=file>), LIMITADO às pastas que o navegador pode ler.
// No modo isolado o renderizador só lê as pastas que o sandbox monta; store.uploadRoots já devolve
// exatamente essas. Assim a pessoa não navega para lugares vazios/inacessíveis achando que travou.
Kirigami.Dialog {
    id: dlg

    property var store: null
    property var request: null          // FileDialogRequest do WebEngineView
    property var onPickedCallback: null // callback opcional (para Ctrl+O "Abrir arquivo…")
    property string customTitle: ""
    property string customActionText: ""
    property var roots: []              // [{name, path, url, icon}]
    property bool multi: false
    property bool folderMode: false     // FileModeUploadFolder: escolher uma pasta inteira
    property string rootPath: ""        // raiz atual (limite: não dá para subir acima dela)
    property string rootUrl: ""
    property string path: ""            // pasta aberta agora
    property var picked: ({})           // conjunto de caminhos selecionados (arquivos)

    title: customTitle !== "" ? customTitle : (folderMode ? "Enviar uma pasta" : multi ? "Enviar arquivos" : "Enviar um arquivo")
    preferredWidth: Kirigami.Units.gridUnit * 32
    preferredHeight: Kirigami.Units.gridUnit * 28
    standardButtons: Kirigami.Dialog.NoButton

    function openFor(req, rootsList, isMulti, isFolder) {
        request = req
        onPickedCallback = null
        customTitle = ""
        customActionText = ""
        roots = rootsList || []
        multi = !!isMulti
        folderMode = !!isFolder
        picked = ({})
        if (roots.length) selectRoot(roots[0])
        else { path = ""; rootPath = "" }
        open()
    }
    function openForCallback(rootsList, titleText, actionText, cb) {
        request = null
        onPickedCallback = cb || null
        customTitle = titleText || "Abrir arquivo"
        customActionText = actionText || "Abrir"
        roots = rootsList || []
        multi = false
        folderMode = false
        picked = ({})
        if (roots.length) selectRoot(roots[0])
        else { path = ""; rootPath = "" }
        open()
    }
    function selectRoot(r) {
        rootPath = r.path; rootUrl = r.url; path = r.path; picked = ({})
    }
    readonly property bool atRoot: path === rootPath
    function up() {
        if (atRoot) return
        const i = path.lastIndexOf("/")
        if (i > rootPath.length - 1) path = path.slice(0, i)
        else path = rootPath
    }
    function toggle(fp) {
        const m = {}
        if (multi) for (const k in picked) m[k] = true
        if (picked[fp]) delete m[fp]; else m[fp] = true
        picked = m
    }
    readonly property var pickedList: Object.keys(picked)
    readonly property bool canSend: folderMode ? path !== "" : pickedList.length > 0

    function send() {
        const files = folderMode ? (path ? [path] : []) : pickedList
        if (onPickedCallback) {
            const cb = onPickedCallback; onPickedCallback = null
            if (files.length) cb(files)
            close()
            return
        }
        if (!request) return
        const r = request; request = null
        if (files.length) r.dialogAccept(files); else r.dialogReject()
        close()
    }
    // Esc, clique fora ou botão fechar: cancela de verdade (não deixa o pedido pendurado na página)
    onRejected: {
        onPickedCallback = null
        if (request) { const r = request; request = null; r.dialogReject() }
    }

    customFooterActions: [
        Kirigami.Action {
            text: dlg.customActionText !== "" ? dlg.customActionText : (dlg.folderMode ? "Enviar esta pasta" : "Enviar")
            icon.name: dlg.customActionText !== "" ? "document-open" : "document-send"
            enabled: dlg.canSend
            onTriggered: dlg.send()
        },
        Kirigami.Action {
            text: "Cancelar"
            icon.name: "dialog-cancel"
            onTriggered: dlg.reject()
        }
    ]

    ColumnLayout {
        spacing: Kirigami.Units.smallSpacing

        // Locais acessíveis (raízes). Trocar de raiz zera a navegação e a seleção.
        Flow {
            Layout.fillWidth: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 30
            spacing: Kirigami.Units.smallSpacing
            Repeater {
                model: dlg.roots
                delegate: QQC2.ToolButton {
                    required property var modelData
                    text: modelData.name
                    icon.name: modelData.icon
                    checkable: true
                    checked: dlg.rootPath === modelData.path
                    onClicked: { dlg.selectRoot(modelData); checked = true }
                }
            }
        }
        Kirigami.Separator { Layout.fillWidth: true }

        // Caminho atual + subir (nunca acima da raiz)
        RowLayout {
            Layout.fillWidth: true
            QQC2.ToolButton {
                icon.name: "go-up"
                enabled: !dlg.atRoot
                onClicked: dlg.up()
                QQC2.ToolTip.text: "Subir uma pasta"
                QQC2.ToolTip.visible: hovered
            }
            QQC2.Label {
                Layout.fillWidth: true
                elide: Text.ElideMiddle
                textFormat: Text.PlainText
                opacity: 0.8
                text: dlg.path && dlg.rootPath
                      ? (dlg.roots.find(r => r.path === dlg.rootPath) || {name: ""}).name
                        + (dlg.path.length > dlg.rootPath.length ? dlg.path.slice(dlg.rootPath.length) : "")
                      : ""
            }
        }

        FolderListModel {
            id: fm
            folder: dlg.store && dlg.path ? dlg.store.fileUrl(dlg.path) : ""
            showDirs: true
            showFiles: !dlg.folderMode          // em modo pasta, só pastas
            showDotAndDotDot: false
            showHidden: false
            showDirsFirst: true
            sortField: FolderListModel.Name
        }

        QQC2.ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: Kirigami.Units.gridUnit * 18
            ListView {
                id: list
                clip: true
                model: fm
                delegate: QQC2.ItemDelegate {
                    id: row
                    required property string fileName
                    required property string filePath
                    required property bool fileIsDir
                    width: ListView.view.width
                    highlighted: !fileIsDir && dlg.picked[filePath] === true
                    onClicked: fileIsDir ? (dlg.path = filePath) : dlg.toggle(filePath)
                    onDoubleClicked: { if (fileIsDir) dlg.path = filePath; else { dlg.toggle(filePath); dlg.send() } }
                    contentItem: RowLayout {
                        spacing: Kirigami.Units.largeSpacing
                        Kirigami.Icon {
                            source: row.fileIsDir ? "folder" : "text-x-generic"
                            implicitWidth: Kirigami.Units.iconSizes.smallMedium
                            implicitHeight: implicitWidth
                        }
                        QQC2.Label {
                            Layout.fillWidth: true
                            text: row.fileName
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                        }
                        Kirigami.Icon {
                            source: "checkmark"
                            visible: !row.fileIsDir && dlg.picked[row.filePath] === true
                            implicitWidth: Kirigami.Units.iconSizes.small
                            implicitHeight: implicitWidth
                        }
                    }
                }
                Kirigami.PlaceholderMessage {
                    anchors.centerIn: parent
                    width: parent.width - Kirigami.Units.gridUnit * 2
                    visible: fm.count === 0 && fm.status === FolderListModel.Ready
                    icon.name: "folder-open"
                    text: dlg.folderMode ? "Sem subpastas aqui" : "Pasta vazia"
                    explanation: dlg.atRoot ? "Escolha outra pasta acima." : "Suba um nível ou escolha outra pasta acima."
                    helpfulAction: dlg.atRoot ? null : goUpPlaceholderAction
                }
                Kirigami.Action {
                    id: goUpPlaceholderAction
                    icon.name: "go-up"
                    text: "Subir uma pasta"
                    onTriggered: dlg.up()
                }
            }
        }
    }
}
