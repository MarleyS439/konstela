// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
// Barras de rolagem no estilo Breeze (finas, arredondadas, destaque ao passar o mouse).
// Sites que definem scrollbar-color/scrollbar-width continuam com o estilo deles.
(function () {
    const css = `
::-webkit-scrollbar { width: 12px; height: 12px; background: transparent; }
::-webkit-scrollbar-track, ::-webkit-scrollbar-corner { background: transparent; }
::-webkit-scrollbar-thumb {
    background-color: rgba(128, 128, 128, 0.5);
    border: 3px solid transparent; border-radius: 6px;
    background-clip: content-box; min-height: 32px; min-width: 32px;
}
::-webkit-scrollbar-thumb:hover { background-color: HIGHLIGHT; border-width: 2px; }
::-webkit-scrollbar-thumb:active { background-color: HIGHLIGHT; }
::-webkit-scrollbar-button { display: none; }`;
    function add() {
        const s = document.createElement("style");
        s.textContent = css;
        (document.head || document.documentElement).appendChild(s);
    }
    if (document.documentElement) add();
    else new MutationObserver((_, o) => { if (document.documentElement) { o.disconnect(); add(); } })
        .observe(document, { childList: true });
})();
