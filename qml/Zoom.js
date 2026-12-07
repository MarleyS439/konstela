// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
.pragma library

// Níveis de zoom (os mesmos do Firefox e do Chrome): Ctrl+/Ctrl− e os botões andam por eles
var LEVELS = [0.3, 0.5, 0.67, 0.8, 0.9, 1, 1.1, 1.2, 1.33, 1.5, 1.7, 2, 2.4, 3, 4, 5]

function bigger(z) {
    for (var i = 0; i < LEVELS.length; i++) if (LEVELS[i] > z + 0.001) return LEVELS[i]
    return LEVELS[LEVELS.length - 1]
}
function smaller(z) {
    for (var i = LEVELS.length - 1; i >= 0; i--) if (LEVELS[i] < z - 0.001) return LEVELS[i]
    return LEVELS[0]
}
function percent(z) { return Math.round((z || 1) * 100) + "%" }
function isDefault(z) { return Math.abs((z || 1) - 1) < 0.005 }
