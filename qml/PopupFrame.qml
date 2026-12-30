// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import org.kde.kirigami as Kirigami

// Fundo padrão para popups e sobreposições com contorno contrastante (KDE HIG),
// garantindo separação visual nítida tanto no tema claro quanto no tema escuro.
Kirigami.ShadowedRectangle {
    Kirigami.Theme.colorSet: Kirigami.Theme.View
    Kirigami.Theme.inherit: false
    color: Kirigami.Theme.backgroundColor
    radius: StyleTokens.radiusMedium
    border.width: 1
    border.color: Qt.alpha(Kirigami.Theme.textColor, StyleTokens.popupBorderAlpha)
    shadow.size: Kirigami.Units.gridUnit
    shadow.yOffset: 2
    shadow.color: Qt.rgba(0, 0, 0, StyleTokens.popupShadowAlpha)
}
