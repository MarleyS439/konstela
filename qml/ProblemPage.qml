// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Tela de problema (erro de rede, certificado inválido…) no lugar da página do Chromium.
Rectangle {
    id: problem

    property string iconName: "dialog-warning"
    property color accent: Kirigami.Theme.neutralTextColor
    property string title
    property string text
    property string details
    property var facts: []          // [rótulo, valor, …] mostrados em duas colunas
    property list<Kirigami.Action> actions

    color: Kirigami.Theme.backgroundColor
    opacity: visible ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Kirigami.Units.longDuration } }

    QQC2.ScrollView {
        anchors.fill: parent
        contentWidth: availableWidth

        ColumnLayout {
            width: Math.min(parent.width - Kirigami.Units.gridUnit * 4, Kirigami.Units.gridUnit * 34)
            x: (parent.width - width) / 2
            spacing: Kirigami.Units.largeSpacing

            Item { Layout.preferredHeight: Kirigami.Units.gridUnit * 4 }

            Kirigami.Icon {
                source: problem.iconName
                color: problem.accent
                isMask: true
                implicitWidth: Kirigami.Units.iconSizes.huge
                implicitHeight: implicitWidth
            }
            Kirigami.Heading {
                textFormat: Text.PlainText
                Layout.fillWidth: true
                text: problem.title
                level: 1
                wrapMode: Text.WordWrap
            }
            QQC2.Label {
                Layout.fillWidth: true
                text: problem.text
                wrapMode: Text.WordWrap
                textFormat: Text.StyledText
            }

            GridLayout {
                Layout.fillWidth: true
                visible: problem.facts.length > 0
                columns: 2
                columnSpacing: Kirigami.Units.largeSpacing
                rowSpacing: Kirigami.Units.smallSpacing
                Repeater {
                    model: problem.facts
                    // facts = [rótulo, valor, rótulo, valor, …]
                    delegate: QQC2.Label {
                        textFormat: Text.PlainText
                        required property var modelData
                        required property int index
                        text: modelData
                        opacity: index % 2 === 0 ? 0.6 : 1
                        Layout.fillWidth: index % 2 === 1
                        elide: Text.ElideRight
                    }
                }
            }

            RowLayout {
                Layout.topMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.largeSpacing
                Repeater {
                    model: problem.actions
                    delegate: QQC2.Button {
                        required property var modelData
                        required property int index
                        action: modelData
                        highlighted: index === 0
                        visible: modelData.visible
                    }
                }
            }

            QQC2.Label {
                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.largeSpacing
                visible: problem.details !== ""
                textFormat: Text.PlainText
                text: problem.details
                wrapMode: Text.WrapAnywhere
                opacity: 0.5
                font.family: "monospace"
                font.pointSize: Kirigami.Theme.smallFont.pointSize
            }
        }
    }
}
