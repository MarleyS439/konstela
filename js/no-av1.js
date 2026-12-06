// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
// Konstela: no YouTube, diz que AV1 não é suportado, para o site entregar VP9/H.264, que a
// placa de vídeo decodifica (muitas, como Intel até a 10ª geração, não decodificam AV1, e aí
// o processador faz o trabalho: mais calor e bateria). Só muda a resposta às perguntas
// "toca AV1?"; nada mais na página. Fora do YouTube não faz nada.
(function () {
    "use strict";
    if (!/(^|\.)(youtube\.com|youtube-nocookie\.com|youtubekids\.com)$/.test(location.hostname)) return;
    const isAv1 = (t) => typeof t === "string" && /av01|\bav1\b/i.test(t);

    function wrapStatic(obj, name) {
        if (!obj || typeof obj[name] !== "function") return;
        const orig = obj[name];
        try {
            Object.defineProperty(obj, name, {
                configurable: true, writable: true,
                value: function isTypeSupported(type) { return isAv1(type) ? false : orig.call(this, type); },
            });
        } catch (e) { /* deixa como está */ }
    }
    wrapStatic(window.MediaSource, "isTypeSupported");
    wrapStatic(window.ManagedMediaSource, "isTypeSupported");

    try {
        const proto = HTMLMediaElement.prototype;
        const canPlay = proto.canPlayType;
        Object.defineProperty(proto, "canPlayType", {
            configurable: true, writable: true,
            value: function canPlayType(type) { return isAv1(type) ? "" : canPlay.call(this, type); },
        });
    } catch (e) { /* deixa como está */ }

    try {
        const mc = navigator.mediaCapabilities;
        if (mc && typeof mc.decodingInfo === "function") {
            const decodingInfo = mc.decodingInfo;
            Object.defineProperty(Object.getPrototypeOf(mc), "decodingInfo", {
                configurable: true, writable: true,
                value: function decodingInfo_(config) {
                    if (config && config.video && isAv1(config.video.contentType))
                        return Promise.resolve({ supported: false, smooth: false, powerEfficient: false, configuration: config });
                    return decodingInfo.call(this, config);
                },
            });
        }
    } catch (e) { /* deixa como está */ }
})();
