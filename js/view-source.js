// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
// Correção para a página interna "view-source:" do Chromium: ao marcar/desmarcar "quebra de linha",
// a tela às vezes fica em branco — um repaint que o QtWebEngine não dispara após o grande refluxo.
// Aqui forçamos o repaint logo depois de qualquer mudança no controle. Só age em páginas view-source:
// (nas demais a função retorna no ato, custo desprezível).
(function () {
    "use strict";
    if (String(location.href).lastIndexOf("view-source:", 0) !== 0) return;
    function repaint() {
        var el = document.scrollingElement || document.documentElement;
        if (!el) return;
        var prev = el.style.transform;
        el.style.transform = "translateZ(0)";       // obriga uma nova camada/pintura
        void el.offsetHeight;                         // força o cálculo de layout agora
        el.style.transform = prev;
    }
    var nudge = function () { requestAnimationFrame(repaint); };
    // O toggle é um <input type=checkbox>; cobre tanto o evento change quanto o clique no rótulo.
    document.addEventListener("change", nudge, true);
    document.addEventListener("click", function (e) {
        var t = e.target;
        if (t && t.matches && t.matches("input[type=checkbox], label, label *")) nudge();
    }, true);
})();
