// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
// "Bloquear elemento": destaca o elemento sob o clique e deixa ajustar (maior/menor) antes de
// escondê-lo para sempre naquele site. Roda no mundo isolado (ApplicationWorld) e só aceita
// cliques de verdade (isTrusted): os scripts da página não conseguem criar regras.
(function (X, Y) {
    "use strict";
    if (window.__konstelaPicker) window.__konstelaPicker.close();

    const SAFE = /^[A-Za-z_][\w-]{0,60}$/;
    const generated = (s) => /\d{4,}/.test(s) || /^(css|sc|jsx|tw|_)-?[a-z0-9]{5,}$/i.test(s);

    // Seletor CSS estável e sem caracteres especiais (o Konstela recusa "\", "{", ";" e afins)
    function selectorFor(el) {
        if (el.id && SAFE.test(el.id) && !generated(el.id)) return "#" + el.id;
        const parts = [];
        for (let cur = el; cur && cur.nodeType === 1 && cur !== document.body && cur !== document.documentElement && parts.length < 5; cur = cur.parentElement) {
            let s = cur.localName;
            if (!SAFE.test(s)) return "";
            const cls = [...cur.classList].filter(c => SAFE.test(c) && !generated(c)).slice(0, 3);
            if (cls.length) s += "." + cls.join(".");
            else if (cur.parentElement) {
                const same = [...cur.parentElement.children].filter(c => c.localName === cur.localName);
                if (same.length > 1) s += ":nth-of-type(" + (same.indexOf(cur) + 1) + ")";
            }
            if (cur !== el && cur.id && SAFE.test(cur.id) && !generated(cur.id)) {
                parts.unshift("#" + cur.id);
                return parts.join(" > ");
            }
            parts.unshift(s);
            const sel = parts.join(" > ");
            try { if (cls.length && document.querySelectorAll(sel).length <= 20) return sel; } catch (e) { return ""; }
        }
        return parts.join(" > ");
    }
    function count(sel) { try { return document.querySelectorAll(sel).length; } catch (e) { return 0; } }

    let el = document.elementFromPoint(X, Y);
    if (!el || el === document.documentElement || el === document.body) return;
    const history = [];

    const host = document.createElement("konstela-picker");
    host.style.cssText = "all:initial;position:fixed;inset:0;z-index:2147483647;pointer-events:none";
    const root = host.attachShadow({ mode: "closed" });
    root.innerHTML = `
<style>
  .box { position: fixed; pointer-events: none; background: rgba(218,68,83,.25); outline: 2px solid #da4453;
         border-radius: 3px; transition: all .12s ease-out; }
  .bar { position: fixed; left: 50%; bottom: 18px; transform: translateX(-50%); pointer-events: auto;
         display: flex; align-items: center; gap: 8px; padding: 8px 10px; border-radius: 10px;
         background: #232629; color: #eff0f1; font: 13px/1.3 "Noto Sans", sans-serif;
         box-shadow: 0 6px 24px rgba(0,0,0,.45); max-width: 92vw; }
  .txt { display: flex; flex-direction: column; min-width: 0; margin-right: 6px; }
  .sel { font: 11px/1.3 monospace; opacity: .7; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; max-width: 40vw; }
  button { all: unset; cursor: pointer; padding: 6px 12px; border-radius: 6px; background: #31363b; color: #eff0f1; font: inherit; }
  button:hover { background: #3daee9; color: #fff; }
  button.main { background: #da4453; color: #fff; font-weight: bold; }
  button.main:hover { background: #ed1515; }
  button:disabled { opacity: .4; pointer-events: none; }
</style>
<div class="box"></div>
<div class="bar">
  <div class="txt"><b class="title">Esconder este elemento?</b><span class="sel"></span></div>
  <button class="bigger" title="Pegar o bloco em volta">Maior</button>
  <button class="smaller" title="Voltar ao elemento anterior">Menor</button>
  <button class="main">Esconder</button>
  <button class="cancel">Cancelar</button>
</div>`;
    const box = root.querySelector(".box"), selLabel = root.querySelector(".sel"), title = root.querySelector(".title");
    const smaller = root.querySelector(".smaller");

    function update() {
        const r = el.getBoundingClientRect();
        Object.assign(box.style, { left: r.left + "px", top: r.top + "px", width: r.width + "px", height: r.height + "px" });
        const sel = selectorFor(el), n = sel ? count(sel) : 0;
        selLabel.textContent = sel || "(não dá para criar uma regra para este elemento)";
        title.textContent = n > 1 ? `Esconder ${n} elementos parecidos?` : "Esconder este elemento?";
        smaller.disabled = history.length === 0;
    }
    function close() {
        host.remove();
        removeEventListener("click", pick, true);
        removeEventListener("keydown", key, true);
        removeEventListener("scroll", update, true);
        removeEventListener("resize", update);
        window.__konstelaPicker = null;
    }
    // Clicar em outra parte da página escolhe aquele elemento
    function pick(ev) {
        if (!ev.isTrusted || ev.composedPath().includes(host)) return;
        ev.preventDefault();
        ev.stopImmediatePropagation();
        const t = document.elementFromPoint(ev.clientX, ev.clientY);
        if (t && t !== document.body && t !== document.documentElement) { history.length = 0; el = t; update(); }
    }
    function key(ev) { if (ev.key === "Escape") { ev.preventDefault(); close(); } }

    root.querySelector(".bigger").addEventListener("click", (ev) => {
        if (!ev.isTrusted) return;
        const p = el.parentElement;
        if (p && p !== document.body && p !== document.documentElement) { history.push(el); el = p; update(); }
    });
    smaller.addEventListener("click", (ev) => { if (ev.isTrusted && history.length) { el = history.pop(); update(); } });
    root.querySelector(".cancel").addEventListener("click", (ev) => { if (ev.isTrusted) close(); });
    root.querySelector(".main").addEventListener("click", (ev) => {
        if (!ev.isTrusted) return;
        const sel = selectorFor(el);
        if (!sel) return;
        const st = document.createElement("style");
        st.textContent = sel + "{display:none!important}";
        (document.head || document.documentElement).appendChild(st);
        close();
        window.__konstelaBridge.then((b) => { if (b && b.blockElement) b.blockElement(sel); });
    });

    addEventListener("click", pick, true);
    addEventListener("keydown", key, true);
    addEventListener("scroll", update, true);
    addEventListener("resize", update);
    document.documentElement.appendChild(host);
    window.__konstelaPicker = { close };
    update();
})
