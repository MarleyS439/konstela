.pragma library
// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
// Texto vindo de fora (títulos de páginas, nomes de arquivo, usuários, certificados).

// Para Labels com StyledText/RichText: escapa os caracteres especiais do HTML.
function escapeHtml(s) {
    return String(s === undefined || s === null ? "" : s)
        .replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;")
}

// Para textos que o Qt mostra em "AutoText" sem permitir trocar o formato (ToolTip anexado,
// MenuItem, notificações passivas): um espaço de largura zero depois de "<" impede que o
// texto seja reconhecido como HTML, sem mudar o que aparece.
function plain(s) {
    return clean(s).replace(/</g, "<​")
}

// Caracteres invisíveis que invertem ou escondem texto (RLO, isolamentos bidi, marcas de direção,
// largura zero) e controles. Numa URL ou título, servem para disfarçar "exe.gnp" de "png.exe".
const SNEAKY = /[\u0000-\u001f\u007f-\u009f؜ᅟᅠ᠎​-‏‪-‮⁠-⁩ㅤ﻿ﾠ￹-￻]/g

// Remove os caracteres de disfarce de um texto mostrado (títulos, nomes de arquivo, mídia)
function clean(s) {
    return String(s === undefined || s === null ? "" : s).replace(SNEAKY, "")
}

// Endereço para MOSTRAR (nunca para navegar): sem usuário/senha embutidos e com os caracteres
// de disfarce trocados pelo código %XX, para ficarem visíveis.
function displayUrl(u) {
    const s = String(u === undefined || u === null ? "" : u)
    const p = urlParts(s)
    let out = s
    if (p.userinfo) out = s.replace(p.scheme + "://" + p.userinfo + "@", p.scheme + "://")
    return out.replace(SNEAKY, c => encodeURIComponent(c))
}

// Partes de uma URL canônica (como o motor web entrega). O host é o que vem DEPOIS do último "@"
// da autoridade: "https://banco.com:x@atacante.com/" é atacante.com, nunca banco.com.
function urlParts(u) {
    const s = String(u === undefined || u === null ? "" : u)
    const m = s.match(/^([a-z][a-z0-9+.\-]*):\/\/([^\/?#]*)/i)
    if (!m) return { scheme: "", userinfo: "", host: "", port: 0, origin: "" }
    const scheme = m[1].toLowerCase()
    let auth = m[2]
    let userinfo = ""
    const at = auth.lastIndexOf("@")
    if (at >= 0) { userinfo = auth.slice(0, at); auth = auth.slice(at + 1) }
    let host = auth, port = 0
    const hm = auth.match(/^(\[[^\]]*\]|[^:]*)(?::(\d*))?$/)
    if (hm) { host = hm[1]; port = hm[2] ? parseInt(hm[2]) : 0 }
    host = host.toLowerCase()
    const origin = (scheme === "http" || scheme === "https") && host
                   ? scheme + "://" + host + (port ? ":" + port : "") : ""
    return { scheme: scheme, userinfo: userinfo, host: host, port: port, origin: origin }
}
