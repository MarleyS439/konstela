// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Item de menu que MOSTRA o atalho de teclado à direita (no formato do sistema, ex.: "Ctrl+T").
// Só mostra: o atalho de verdade continua nos Shortcut da janela. Uma Action com atalho
// registraria a mesma tecla duas vezes, e o Qt ignora teclas ambíguas.
QQC2.MenuItem {
    id: item

    property var hint: ""             // texto ("Ctrl+U") ou StandardKey

    Shortcut {
        id: keys
        enabled: false                // nunca captura a tecla; serve só para o texto nativo
        sequence: item.hint === undefined || item.hint === null ? "" : item.hint
    }

    contentItem: RowLayout {
        spacing: Kirigami.Units.smallSpacing
        Item {
            // mesmo recuo dos itens comuns: o estilo do KDE alinha tudo quando o menu tem item marcável
            Layout.preferredWidth: (item.ListView.view && item.ListView.view.hasCheckables) || item.checkable
                                   ? item.indicator.width : Kirigami.Units.smallSpacing
        }
        Kirigami.Icon {
            Layout.alignment: Qt.AlignVCenter
            visible: (item.ListView.view && item.ListView.view.hasIcons) || item.icon.name !== "" || item.icon.source.toString() !== ""
            source: item.icon.name !== "" ? item.icon.name : item.icon.source
            isMask: item.icon.name === "" && item.icon.color.a > 0
            color: item.icon.color.a > 0 ? item.icon.color : Kirigami.Theme.textColor
            selected: item.pressed
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
        }
        QQC2.Label {
            Layout.alignment: Qt.AlignVCenter
            Layout.fillWidth: true
            text: item.text
            font: item.font
            color: item.pressed ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
            elide: Text.ElideRight
        }
        QQC2.Label {
            Layout.alignment: Qt.AlignVCenter
            Layout.leftMargin: Kirigami.Units.gridUnit
            visible: text !== ""
            text: item.hint ? keys.nativeText : ""
            font: item.font
            color: item.pressed ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.disabledTextColor
        }
        Item {
            Layout.preferredWidth: Kirigami.Units.smallSpacing
        }
    }
}
