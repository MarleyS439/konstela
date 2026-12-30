// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
// Detecta arquivos arrastados (drag-and-drop) que o modo isolado (bubblewrap) não consegue ler
// por estarem fora das pastas montadas na caixa de areia. Roda no mundo isolado (ApplicationWorld)
// em fase de captura e não interfere em uploads válidos.
(function () {
    if (window.__konstelaDropGuard) return;
    window.__konstelaDropGuard = true;

    function probeFiles(fileList) {
        if (!fileList || !fileList.length) return;
        const files = [];
        for (let i = 0; i < Math.min(fileList.length, 12); i++) {
            const f = fileList[i];
            if (f && typeof f.slice === "function") files.push(f);
        }
        if (!files.length) return;
        Promise.all(files.map(function (f) {
            return f.slice(0, 1).arrayBuffer().then(
                function () { return null; },
                function () { return String(f.name || "arquivo").slice(0, 120); }
            );
        })).then(function (results) {
            const blocked = results.filter(Boolean);
            if (!blocked.length || !window.__konstelaBridge) return;
            window.__konstelaBridge.then(function (b) {
                if (b && typeof b.sandboxDropBlocked === "function") {
                    b.sandboxDropBlocked(blocked.join(", "));
                }
            });
        }).catch(function () {});
    }

    window.addEventListener("drop", function (ev) {
        if (ev && ev.dataTransfer && ev.dataTransfer.files && ev.dataTransfer.files.length) {
            probeFiles(ev.dataTransfer.files);
        }
    }, true);
})();
