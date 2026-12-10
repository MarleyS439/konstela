// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
// Konstela — detecção de login para o gerenciador de senhas (KWallet).
// Roda no "ApplicationWorld": isolado dos scripts da página.
//
// Modelo de segurança:
//  • Nada é preenchido sozinho. A senha só vai para a página quando a pessoa pede, pela chave
//    da barra de endereço (ou Ctrl+Shift+L) — um gesto na interface do navegador, que a página
//    não consegue forjar nem induzir com um clique disfarçado.
//  • Antes de escrever, o campo passa por uma checagem rigorosa (safeField): precisa estar
//    visível DE VERDADE e por cima de tudo. Se reprovar, o navegador NÃO escreve no ato: mostra o
//    motivo e só preenche se a pessoa confirmar explicitamente (force), ciente do risco.
//  • A oferta de salvar só vem de envios reais (isTrusted) e com limite de frequência.
(function () {
    "use strict";
    if (window.__konstelaPw) return;
    window.__konstelaPw = true;

    // Fala com o navegador pelo QWebChannel do mundo isolado (konstela-bridge)
    const call = (name, ...args) => {
        const b = window.__konstelaBridge;
        if (b) b.then((obj) => { if (obj && obj[name]) obj[name](...args); });
    };

    // Checagem básica (para achar campos): tamanho, posição e visibilidade CSS
    const visible = (el) => {
        if (el.disabled) return false;
        const r = el.getBoundingClientRect();
        if (r.width < 8 || r.height < 8) return false;
        if (r.right + window.scrollX <= 0 || r.bottom + window.scrollY <= 0) return false;
        if (el.checkVisibility && !el.checkVisibility({ opacityProperty: true, visibilityProperty: true, contentVisibilityAuto: true }))
            return false;
        return true;
    };

    // Checagem rigorosa antes de escrever uma senha: devolve "" (seguro) ou o motivo da recusa.
    function safeField(el) {
        if (!el || !el.isConnected) return "o campo não existe mais na página";
        if (el.disabled || el.readOnly) return "o campo está desativado ou somente leitura";
        if (el.getRootNode() !== document) return "o campo está escondido dentro de um componente isolado (shadow DOM)";
        if (window.top !== window) return "o campo está dentro de um quadro (iframe)";
        if (!visible(el)) return "o campo está invisível ou minúsculo";
        const r0 = el.getBoundingClientRect();
        // Traz o campo para a tela antes de olhar o que está por cima dele
        if (r0.top < 0 || r0.bottom > window.innerHeight || r0.left < 0 || r0.right > window.innerWidth)
            el.scrollIntoView({ block: "center", inline: "center" });
        const r = el.getBoundingClientRect();
        if (r.width < 40 || r.height < 14) return "o campo é pequeno demais para ser um campo de verdade";
        for (let n = el; n && n.nodeType === 1; n = n.parentElement) {
            const cs = getComputedStyle(n);
            if (parseFloat(cs.opacity) < 0.9) return "o campo (ou algo em volta dele) está transparente";
            if (cs.filter && cs.filter !== "none" && cs.filter.replace(/drop-shadow\([^)]*(\([^)]*\)[^)]*)*\)/g, "").trim() !== "")
                return "o campo tem um filtro visual aplicado (" + cs.filter + ")";
            if (cs.mixBlendMode && cs.mixBlendMode !== "normal") return "o campo usa mistura de cores para se esconder";
            if (cs.clipPath && cs.clipPath !== "none") return "o campo está recortado (clip-path)";
            if (cs.clip && cs.clip !== "auto") return "o campo está recortado (clip)";
            if (cs.mask && cs.mask !== "none" && cs.mask !== "") return "o campo usa uma máscara visual";
            if (cs.visibility !== "visible") return "o campo está oculto";
            if (cs.transform && cs.transform !== "none") {
                const m = new DOMMatrixReadOnly(cs.transform);
                if (Math.abs(m.a) < 0.5 || Math.abs(m.d) < 0.5) return "o campo está encolhido com transformação";
            }
        }
        const cs = getComputedStyle(el);
        const rgba = (c) => { const v = c.match(/[\d.]+/g); return v ? v.map(Number) : [0, 0, 0, 1]; };
        const col = rgba(cs.color);
        if (col.length > 3 && col[3] < 0.5) return "o texto do campo é transparente";
        if (parseFloat(cs.fontSize) < 6) return "o texto do campo é minúsculo";
        // Oclusão: em vários pontos do campo, nada OPACO pode estar pintado por cima dele.
        // elementsFromPoint ignora camadas com pointer-events:none (justamente as de um ataque),
        // então elas são forçadas a contar durante a checagem (síncrona: a página não vê).
        return withHitTesting(() => {
            const pts = [[0.5, 0.5], [0.15, 0.5], [0.85, 0.5], [0.5, 0.2], [0.5, 0.8]];
            for (const [fx, fy] of pts) {
                const x = r.left + r.width * fx, y = r.top + r.height * fy;
                if (x < 0 || y < 0 || x >= window.innerWidth || y >= window.innerHeight) return "o campo está fora da área visível";
                for (const top of document.elementsFromPoint(x, y)) {
                    if (top === el || el.contains(top)) break;          // chegou ao campo: nada opaco por cima
                    if (top.contains(el)) continue;                    // ancestral (fundo da página)
                    if (paintsOpaque(top)) return "há outro elemento cobrindo o campo (" + top.tagName.toLowerCase() + (top.id ? "#" + top.id : "") + ")";
                }
            }
            return "";
        });
    }

    // Elemento que esconde o que está atrás: fundo sólido, imagem, mídia, quadro ou componente
    // com conteúdo fechado. Rótulos só com texto (fundo transparente) não contam.
    function paintsOpaque(n) {
        let op = 1;
        for (let a = n; a && a.nodeType === 1; a = a.parentElement) op *= parseFloat(getComputedStyle(a).opacity);
        if (op < 0.1) return false;
        if (/^(IMG|CANVAS|VIDEO|IFRAME|OBJECT|EMBED|svg|PICTURE)$/.test(n.tagName)) return true;
        if (n.tagName.includes("-") && !n.shadowRoot) return true;   // shadow DOM fechado: não dá para ver dentro
        const cs = getComputedStyle(n);
        if (cs.backgroundImage && cs.backgroundImage !== "none") return true;
        const v = (cs.backgroundColor.match(/[\d.]+/g) || []).map(Number);
        const alpha = v.length > 3 ? v[3] : (v.length === 3 ? 1 : 0);
        return alpha * op >= 0.5;
    }

    function withHitTesting(fn) {
        const changed = [];
        for (const n of document.querySelectorAll("*")) {
            if (getComputedStyle(n).pointerEvents !== "none") continue;
            changed.push([n, n.style.getPropertyValue("pointer-events"), n.style.getPropertyPriority("pointer-events")]);
            n.style.setProperty("pointer-events", "auto", "important");
        }
        try { return fn(); }
        finally {
            for (const [n, v, pr] of changed) {
                if (v) n.style.setProperty("pointer-events", v, pr);
                else n.style.removeProperty("pointer-events");
            }
        }
    }


    const passwordFields = (scope) =>
        Array.from((scope || document).querySelectorAll("input[type=password]")).filter(visible);

    function userFieldFor(pw) {
        const scope = pw.form || document;
        const inputs = Array.from(scope.querySelectorAll("input")).filter(
            (i) => /^(text|email|tel|)$/i.test(i.getAttribute("type") || "") && visible(i));
        let before = null;
        for (const i of inputs)
            if (i.compareDocumentPosition(pw) & Node.DOCUMENT_POSITION_FOLLOWING) before = i;
        return before || inputs.find((i) => /user|email|login|conta|cpf/i.test(i.name + i.id + i.autocomplete)) || null;
    }

    // ---- captura de login (oferta de salvar): só envio REAL, no máximo 1 a cada 10 s
    let lastSent = "", lastTime = 0, forged = 0;
    function capture(pw, e) {
        if (!e || !e.isTrusted) {
            if (++forged === 3) call("anomaly", "forged-submit", "A página simulou envios de formulário de login.");
            return;
        }
        if (!pw || !pw.value) return;
        const u = userFieldFor(pw);
        const user = u ? u.value.trim() : "";
        const key = user + "\u0000" + pw.value;
        const now = Date.now();
        if (key === lastSent || now - lastTime < 10000) return;
        lastSent = key;
        lastTime = now;
        call("submit", user, pw.value);
    }
    document.addEventListener("submit", (e) => {
        const pw = e.target.querySelector && e.target.querySelector("input[type=password]");
        if (pw) capture(pw, e);
    }, true);
    document.addEventListener("keydown", (e) => {
        if (e.key !== "Enter" || !(e.target instanceof HTMLInputElement)) return;
        const pw = e.target.type === "password" ? e.target : passwordFields(e.target.form || document).find((p) => p.value);
        capture(pw, e);
    }, true);
    document.addEventListener("click", (e) => {
        const b = e.target.closest && e.target.closest("button, input[type=submit], [role=button]");
        if (!b) return;
        capture(passwordFields(b.form || document).find((p) => p.value), e);
    }, true);

    // Avisa o navegador quando surge um campo de senha (só para acender a chave da barra).
    // Barato mesmo em páginas que mudam o tempo todo: cada mudança só olha os elementos que
    // acabaram de entrar (nunca a página inteira) e a visibilidade vem de um IntersectionObserver,
    // que não força o navegador a recalcular o layout. Campos presentes mas escondidos
    // (opacidade, fora da tela) são conferidos de novo no máximo uma vez por segundo.
    let asked = false;
    const seen = new WeakSet();
    const hidden = new Set();
    let recheck = 0;
    const PW = "input[type=password]";
    function found() {
        if (asked) return;
        asked = true;
        observer.disconnect();
        sight.disconnect();
        hidden.clear();
        clearTimeout(recheck);
        call("needFill");
    }
    function recheckHidden() {
        recheck = 0;
        if (asked || hidden.size === 0) return;
        if (document.visibilityState === "visible")
            for (const el of hidden) {
                if (!el.isConnected || el.type !== "password") hidden.delete(el);
                else if (visible(el)) return found();
            }
        if (hidden.size) recheck = setTimeout(recheckHidden, 1000);
    }
    // Margem enorme: "à vista" quer dizer desenhado com tamanho, mesmo abaixo da dobra
    const sight = new IntersectionObserver((entries) => {
        for (const e of entries) {
            if (!e.isIntersecting) { hidden.delete(e.target); continue; }
            if (visible(e.target)) return found();
            hidden.add(e.target);
        }
        if (hidden.size && !recheck) recheck = setTimeout(recheckHidden, 1000);
    }, { rootMargin: "100000px" });
    function watch(el) {
        if (seen.has(el)) return;
        seen.add(el);
        sight.observe(el);
    }
    function scan(node) {
        if (node.nodeType !== 1) return;
        if (node.matches(PW)) watch(node);
        else if (node.firstElementChild) for (const el of node.querySelectorAll(PW)) watch(el);
    }
    const observer = new MutationObserver((records) => {
        for (const r of records) {
            if (r.type === "attributes") { if (r.target.matches && r.target.matches(PW)) watch(r.target); }
            else for (const n of r.addedNodes) scan(n);
        }
    });
    observer.observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ["type"] });
    for (const el of document.querySelectorAll(PW)) watch(el);

    const setValue = (el, value) => {
        const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value").set;
        setter.call(el, value);
        el.dispatchEvent(new Event("input", { bubbles: true }));
        el.dispatchEvent(new Event("change", { bubbles: true }));
    };

    // Último campo de senha que a PESSOA tocou (foco ou clique reais). Eventos sintéticos
    // (el.focus() do próprio site) têm isTrusted=false e são ignorados, então o site não consegue
    // "roubar" essa marca para desviar o preenchimento forçado para um campo escondido.
    let lastTouched = null;
    const noteTouch = (e) => {
        if (!e.isTrusted) return;
        const t = e.target;
        if (t && t.matches && t.matches("input[type=password]")) lastTouched = t;
    };
    document.addEventListener("focusin", noteTouch, true);
    document.addEventListener("pointerdown", noteTouch, true);

    // Primeiro passo do preenchimento: escolhe o campo e confere se é seguro (sem senha ainda).
    // Devolve JSON {ok, reason}.
    window.__konstelaCheckFill = function () {
        const all = Array.from(document.querySelectorAll("input[type=password]"));
        if (all.length === 0) return JSON.stringify({ ok: false, reason: "", none: true });
        const pw = all.find((p) => safeField(p) === "");
        if (!pw) return JSON.stringify({ ok: false, reason: safeField(all[0]) });
        return JSON.stringify({ ok: true, reason: "" });
    };
    // Segundo passo (só se o primeiro deu certo): escreve, conferindo de novo no mesmo instante.
    // force = a pessoa confirmou explicitamente preencher mesmo com a checagem reprovando (ela viu o
    // motivo num diálogo do navegador). Aí aceita o primeiro campo de senha visível, ou qualquer um.
    window.__konstelaFill = function (user, password, force) {
        const all = Array.from(document.querySelectorAll("input[type=password]"));
        let pw = all.find((p) => safeField(p) === "");
        if (!pw && force) {
            // No modo forçado, preferir o campo que a pessoa tocou por último (ainda presente): o
            // campo real que ela estava vendo, não um que o site tenha plantado em primeiro na lista.
            if (lastTouched && lastTouched.isConnected && all.indexOf(lastTouched) >= 0) pw = lastTouched;
            else pw = all.find(visible) || all[0];
        }
        if (!pw) return JSON.stringify({ ok: false, reason: "o campo mudou ou ficou escondido no último instante" });
        const u = userFieldFor(pw);
        if (u && user && (force || safeField(u) === "")) setValue(u, user);
        setValue(pw, password);
        lastSent = (user || "") + "\u0000" + password;    // não oferecer salvar o que acabou de preencher
        lastTime = Date.now();
        return JSON.stringify({ ok: true, reason: "" });
    };

    // Preenche um valor no campo que a pessoa clicou com o botão direito (o campo em foco). Usado pelo
    // "Gerar senha segura" do menu de contexto. NÃO marca lastSent de propósito: ao enviar o cadastro,
    // o navegador ainda oferece salvar a senha gerada.
    window.__konstelaFillActive = function (value) {
        let el = document.activeElement;
        if (!el || el.tagName !== "INPUT" || el.disabled || el.readOnly)
            // Alguns sites não deixam o foco no campo após o clique direito: cai no último campo de
            // senha que a pessoa tocou (o clique direito conta como pointerdown real).
            el = (lastTouched && lastTouched.isConnected && !lastTouched.disabled && !lastTouched.readOnly)
                ? lastTouched : null;
        if (!el) return JSON.stringify({ ok: false });
        setValue(el, value);
        return JSON.stringify({ ok: true });
    };

    // Classifica o campo em foco (o que a pessoa clicou com o botão direito) para o menu de contexto.
    // JSON {pw, login}: pw = é um campo de senha; login = pertence a um formulário de login/cadastro
    // (o próprio campo de senha, ou um campo de usuário que acompanha um campo de senha na página).
    // Assim "Gerar senha" e "Preencher login salvo" só aparecem onde fazem sentido.
    window.__konstelaActiveField = function () {
        const el = document.activeElement;
        if (!el || el.tagName !== "INPUT") return JSON.stringify({ pw: false, login: false });
        const t = (el.getAttribute("type") || "text").toLowerCase();
        if (t === "password") return JSON.stringify({ pw: true, login: true });
        const scope = el.form || document;
        const login = /^(text|email|tel)$/.test(t) && !!scope.querySelector("input[type=password]");
        return JSON.stringify({ pw: false, login: login });
    };
})();
