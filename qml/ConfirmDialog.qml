// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// Confirmação compacta (o PromptDialog do Kirigami estica até o texto caber numa linha só).
Kirigami.Dialog {
    id: confirm
    property string subtitle
    padding: Kirigami.Units.largeSpacing
    standardButtons: Kirigami.Dialog.NoButton

    Item {
        implicitWidth: Kirigami.Units.gridUnit * 21
        implicitHeight: label.implicitHeight
        QQC2.Label {
            id: label
            width: parent.width
            text: confirm.subtitle
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
        }
    }
}
