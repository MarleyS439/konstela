// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.prison as Prison
import "Text.js" as T

// Código QR da página atual, para abrir no celular pela câmera.
Kirigami.Dialog {
    id: dialog
    property string url
    property string pageTitle

    function show(u, t) { url = u; pageTitle = t; open() }

    title: "Código QR da página"
    padding: Kirigami.Units.largeSpacing
    standardButtons: Kirigami.Dialog.NoButton
    customFooterActions: [
        Kirigami.Action { text: "Fechar"; icon.name: "dialog-close"; onTriggered: dialog.close() }
    ]

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing
        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: Kirigami.Units.gridUnit * 14
            implicitHeight: implicitWidth
            color: "white"                     // QR legível em tema escuro
            radius: Kirigami.Units.smallSpacing
            Prison.Barcode {
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing
                barcodeType: Prison.Barcode.QRCode
                content: dialog.url
                foregroundColor: "black"
                backgroundColor: "white"
            }
        }
        QQC2.Label {
            Layout.alignment: Qt.AlignHCenter
            Layout.maximumWidth: Kirigami.Units.gridUnit * 16
            textFormat: Text.PlainText
            text: T.clean(dialog.pageTitle)
            elide: Text.ElideRight
            font.bold: true
        }
        QQC2.Label {
            Layout.alignment: Qt.AlignHCenter
            Layout.maximumWidth: Kirigami.Units.gridUnit * 16
            textFormat: Text.PlainText
            text: T.displayUrl(dialog.url)
            elide: Text.ElideMiddle
            opacity: 0.7
            font: Kirigami.Theme.smallFont
        }
    }
}
