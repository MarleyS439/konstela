// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Página do próprio navegador mostrada quando o Konstela detecta comportamento anômalo num site
// (campo de senha escondido, download tentando sair da pasta, endereço com credenciais falsas…).
// Tudo aqui é texto puro: nada vindo do site é interpretado como marcação.
Rectangle {
    id: page

    property var alert: null        // {kind, severity, title, summary, happened, did, advice[], facts[], details, time}
    property list<Kirigami.Action> actions

    readonly property bool high: alert !== null && alert.severity === "alta"
    readonly property color accent: high ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.neutralTextColor

    color: Kirigami.Theme.backgroundColor
    opacity: visible ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Kirigami.Units.longDuration } }

    // Faixa de cor no topo: deixa claro que esta é uma tela do navegador, não do site
    Rectangle {
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Kirigami.Units.smallSpacing
        color: page.accent
    }

    QQC2.ScrollView {
        anchors.fill: parent
        contentWidth: availableWidth

        ColumnLayout {
            width: Math.min(parent.width - Kirigami.Units.gridUnit * 4, Kirigami.Units.gridUnit * 36)
            x: (parent.width - width) / 2
            spacing: Kirigami.Units.largeSpacing

            Item { Layout.preferredHeight: Kirigami.Units.gridUnit * 3 }

            RowLayout {
                spacing: Kirigami.Units.smallSpacing
                Kirigami.Icon {
                    source: "security-high"
                    implicitWidth: Kirigami.Units.iconSizes.small
                    implicitHeight: implicitWidth
                }
                QQC2.Label {
                    textFormat: Text.PlainText
                    text: "Proteção do Konstela · gravidade " + (page.alert ? page.alert.severity : "")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                }
            }

            RowLayout {
                spacing: Kirigami.Units.largeSpacing
                Kirigami.Icon {
                    source: page.high ? "security-low" : "security-medium"
                    implicitWidth: Kirigami.Units.iconSizes.huge
                    implicitHeight: implicitWidth
                }
                Kirigami.Heading {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    text: page.alert ? page.alert.title : ""
                    level: 1
                    wrapMode: Text.WordWrap
                }
            }

            QQC2.Label {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: page.alert ? page.alert.summary : ""
                wrapMode: Text.WordWrap
            }

            component Section: ColumnLayout {
                property string heading
                property string body
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing
                visible: body !== ""
                Kirigami.Heading { level: 4; text: parent.heading; textFormat: Text.PlainText }
                QQC2.Label {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: parent.body
                    wrapMode: Text.WordWrap
                }
            }

            Section { heading: "O que aconteceu"; body: page.alert ? page.alert.happened : "" }
            Section { heading: "O que o Konstela fez"; body: page.alert ? page.alert.did : "" }
            Section {
                heading: "O que recomendamos"
                body: page.alert && page.alert.advice ? page.alert.advice.map(a => "• " + a).join("\n") : ""
            }

            Kirigami.Separator { Layout.fillWidth: true }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: Kirigami.Units.largeSpacing
                rowSpacing: Kirigami.Units.smallSpacing
                Repeater {
                    model: page.alert && page.alert.facts ? page.alert.facts : []
                    delegate: QQC2.Label {
                        required property var modelData
                        required property int index
                        textFormat: Text.PlainText
                        text: modelData
                        opacity: index % 2 === 0 ? 0.6 : 1
                        Layout.fillWidth: index % 2 === 1
                        Layout.alignment: Qt.AlignTop
                        wrapMode: index % 2 === 1 ? Text.WrapAnywhere : Text.NoWrap
                    }
                }
            }

            Flow {
                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.largeSpacing
                Repeater {
                    model: page.actions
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
                visible: text !== ""
                textFormat: Text.PlainText
                text: page.alert && page.alert.details ? "Detalhes técnicos: " + page.alert.details : ""
                wrapMode: Text.WrapAnywhere
                opacity: 0.5
                font.family: "monospace"
                font.pointSize: Kirigami.Theme.smallFont.pointSize
            }

            Item { Layout.preferredHeight: Kirigami.Units.gridUnit * 2 }
        }
    }
}
