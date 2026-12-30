// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
pragma Singleton
import QtQuick
import org.kde.kirigami as Kirigami

// Tokens visuais centralizados alinhados ao KDE Human Interface Guidelines (Plasma 6).
// Todas as cores derivam dinamicamente de Kirigami.Theme para respeitar temas claro e escuro.
QtObject {
    // Espaçamentos em múltiplos de 4/8px via Kirigami.Units
    readonly property int tightSpacing: Math.max(2, Math.round(Kirigami.Units.smallSpacing * 0.5))
    readonly property int itemSpacing: Kirigami.Units.smallSpacing
    readonly property int groupSpacing: Kirigami.Units.largeSpacing
    readonly property int sectionSpacing: Kirigami.Units.largeSpacing * 2

    // Raios de borda sutis e consistentes
    readonly property int radiusSmall: Kirigami.Units.cornerRadius
    readonly property int radiusMedium: Kirigami.Units.cornerRadius * 2

    // Contornos e divisórias adaptativos ao tema (claro e escuro)
    readonly property real subtleBorderAlpha: 0.14
    readonly property real hoverBorderAlpha: 0.38
    readonly property real popupBorderAlpha: 0.24
    readonly property real popupShadowAlpha: 0.30

    // Opacidade hierárquica de tipografia
    readonly property real secondaryTextOpacity: 0.72
    readonly property real tertiaryTextOpacity: 0.55

    // Ponto de quebra responsivo (convergência / tiling em janelas estreitas)
    readonly property real compactBreakpoint: Kirigami.Units.gridUnit * 44
}
