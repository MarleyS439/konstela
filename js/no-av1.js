// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
// Konstela: no YouTube, entrega o vídeo num formato que a placa de vídeo decodifica. Diz que AV1
// não é suportado (muitas placas, como Intel até a 10ª geração, não decodificam AV1, e aí o
// processador faz o trabalho: mais calor e bateria) e, se a placa também não decodifica VP9
// (o próprio motor informa: "powerEfficient"), recusa VP9 e o site manda H.264, o mais leve de
// decodificar no processador. Placa que decodifica VP9 continua recebendo VP9. Só muda as
// respostas às perguntas "toca este formato?"; nada mais na página. Fora do YouTube não faz nada.
(function () {
    "use strict";
    if (!/(^|\.)(youtube\.com|youtube-nocookie\.com|youtubekids\.com)$/.test(location.hostname)) return;
    let noVp9 = false;                     // decidido logo abaixo, antes de o player começar
    const refused = (t) => typeof t === "string" && (/av01|\bav1\b/i.test(t) || (noVp9 && /vp0?9/i.test(t)));

    function wrapStatic(obj, name) {
        if (!obj || typeof obj[name] !== "function") return;
        const orig = obj[name];
        try {
            Object.defineProperty(obj, name, {
                configurable: true, writable: true,
                value: function isTypeSupported(type) { return refused(type) ? false : orig.call(this, type); },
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
            value: function canPlayType(type) { return refused(type) ? "" : canPlay.call(this, type); },
        });
    } catch (e) { /* deixa como está */ }

    try {
        const mc = navigator.mediaCapabilities;
        if (mc && typeof mc.decodingInfo === "function") {
            const decodingInfo = mc.decodingInfo;
            decodingInfo.call(mc, { type: "media-source", video: { contentType: 'video/webm; codecs="vp09.00.40.08"',
                                                                    width: 1920, height: 1080, bitrate: 4000000, framerate: 30 } })
                .then((r) => { noVp9 = !(r && r.supported && r.powerEfficient); }, () => {});
            Object.defineProperty(Object.getPrototypeOf(mc), "decodingInfo", {
                configurable: true, writable: true,
                value: function decodingInfo_(config) {
                    if (config && config.video && refused(config.video.contentType))
                        return Promise.resolve({ supported: false, smooth: false, powerEfficient: false, configuration: config });
                    return decodingInfo.call(this, config);
                },
            });
        }
    } catch (e) { /* deixa como está */ }
})();
