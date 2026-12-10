// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Pede (ou cria, ou troca) a senha mestra que cifra as senhas salvas.
Kirigami.Dialog {
    id: dialog

    property var passwords
    property string mode: "unlock"      // unlock | setup | change
    property string error: ""

    function focusField() {
        (mode === "change" ? current : first).forceActiveFocus()
    }
    function ask(m) {
        mode = m || (passwords.state === "setup" ? "setup" : "unlock")
        error = ""
        current.text = ""
        first.text = ""
        second.text = ""
        open()
    }
    // O foco vai para o campo só DEPOIS da transição de abertura (o antigo Qt.callLater disparava
    // cedo demais e a WebEngineView segurava o foco). O Timer reforça por uns instantes, vencendo a
    // corrida de foco com o motor; para assim que algum campo já está com o foco.
    onOpened: { focusField(); refocus.restart() }
    Timer {
        id: refocus
        interval: 50; repeat: true
        property int n: 0
        onTriggered: {
            if (current.activeFocus || first.activeFocus || second.activeFocus || ++n >= 6) { stop(); n = 0 }
            else dialog.focusField()
        }
    }

    readonly property bool valid: mode === "unlock" ? first.text.length > 0
                                  : first.text.length >= 8 && first.text === second.text
                                    && (mode !== "change" || current.text.length > 0)

    function submit() {
        if (!valid || passwords.busy) return
        error = ""
        if (mode === "unlock") passwords.unlock(first.text)
        else if (mode === "setup") passwords.createMaster(first.text)
        else passwords.changeMaster(current.text, first.text)
    }

    title: mode === "setup" ? "Criar senha mestra" : mode === "change" ? "Trocar senha mestra" : "Desbloquear senhas"
    padding: Kirigami.Units.largeSpacing
    preferredWidth: Kirigami.Units.gridUnit * 22
    standardButtons: Kirigami.Dialog.NoButton
    onRejected: passwords.cancelUnlock()
    // A senha mestra não fica guardada no campo depois de usada
    onClosed: { current.text = ""; first.text = ""; second.text = "" }

    Connections {
        target: dialog.passwords
        function onUnlockFailed(message) { dialog.error = message; first.selectAll(); first.forceActiveFocus() }
        function onStateChanged() {
            if (dialog.opened && dialog.mode !== "change" && dialog.passwords.unlocked) dialog.close()
        }
        function onSaved(host, user) {
            if (dialog.opened && dialog.mode === "change" && host === "") dialog.close()
        }
    }

    customFooterActions: [
        Kirigami.Action {
            text: dialog.mode === "setup" ? "Criar" : dialog.mode === "change" ? "Trocar" : "Desbloquear"
            icon.name: dialog.mode === "unlock" ? "unlock" : "dialog-ok"
            enabled: dialog.valid && !dialog.passwords.busy
            onTriggered: dialog.submit()
        },
        Kirigami.Action {
            text: "Cancelar"
            icon.name: "dialog-cancel"
            onTriggered: dialog.reject()
        }
    ]

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        QQC2.Label {
            Layout.fillWidth: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 20
            wrapMode: Text.WordWrap
            text: dialog.mode === "setup"
                ? "As senhas dos sites são cifradas com esta senha antes de ir para o KWallet. "
                  + "Outros programas e backups da carteira veem só dados embaralhados."
                  + (dialog.passwords.legacyCount > 0
                     ? "<br><br>As " + dialog.passwords.legacyCount + " senha(s) já salvas também serão cifradas." : "")
                : dialog.mode === "change" ? "Todas as senhas salvas serão cifradas de novo com a nova senha."
                : "Digite a senha mestra do Konstela para usar as senhas salvas. Elas se bloqueiam sozinhas após 15 minutos sem uso."
        }

        Kirigami.PasswordField {
            id: current
            Layout.fillWidth: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 20
            visible: dialog.mode === "change"
            placeholderText: "Senha mestra atual"
            onAccepted: first.forceActiveFocus()
        }
        Kirigami.PasswordField {
            id: first
            Layout.fillWidth: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 20
            placeholderText: dialog.mode === "unlock" ? "Senha mestra" : "Nova senha mestra (mín. 8 caracteres)"
            onAccepted: dialog.mode === "unlock" ? dialog.submit() : second.forceActiveFocus()
        }
        Kirigami.PasswordField {
            id: second
            Layout.fillWidth: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 20
            visible: dialog.mode !== "unlock"
            placeholderText: "Repita a senha mestra"
            onAccepted: dialog.submit()
        }
        QQC2.Label {
            Layout.fillWidth: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 20
            visible: dialog.mode !== "unlock" && second.text.length > 0 && first.text !== second.text
            text: "As senhas não conferem."
            color: Kirigami.Theme.negativeTextColor
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 20
            visible: dialog.mode === "setup"
            type: Kirigami.MessageType.Warning
            text: "Não há como recuperar a senha mestra. Se esquecê-la, as senhas salvas se perdem."
        }
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 20
            visible: dialog.error !== ""
            type: Kirigami.MessageType.Error
            text: dialog.error
        }
        RowLayout {
            visible: dialog.passwords.busy
            QQC2.BusyIndicator { running: visible; implicitHeight: Kirigami.Units.iconSizes.medium }
            QQC2.Label { text: dialog.mode === "unlock" ? "Verificando…" : "Cifrando…"; opacity: 0.7 }
        }
        QQC2.Button {
            visible: dialog.mode === "unlock"
            flat: true
            text: "Esqueci a senha mestra…"
            onClicked: forgot.open()
        }
    }

    ConfirmDialog {
        id: forgot
        title: "Apagar todas as senhas?"
        subtitle: "Sem a senha mestra, não é possível ler as senhas salvas. Você pode apagá-las e criar uma senha mestra nova."
        customFooterActions: [
            Kirigami.Action {
                text: "Apagar tudo"
                icon.name: "edit-delete"
                onTriggered: { forgot.close(); dialog.close(); dialog.passwords.resetAll() }
            },
            Kirigami.Action { text: "Cancelar"; icon.name: "dialog-cancel"; onTriggered: forgot.close() }
        ]
    }
}
