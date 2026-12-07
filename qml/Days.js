.pragma library
// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
// Rótulo do dia de um horário: "Hoje", "Ontem", "segunda-feira", "3 de novembro de 2026".
// O histórico agrupa centenas de itens por dia, e operações de horário local no motor JS do Qt
// (setHours, toLocaleDateString) consultam o fuso a cada chamada: ~1 ms cada, segundos ao todo.
// Por item, só aritmética; o trabalho com o fuso é feito uma vez por dia distinto.
// (Cache aqui, numa biblioteca JS: numa "property var" cada leitura pode ser uma cópia.)

var _nextMidnight = 0    // quando "Hoje" e "Ontem" mudam
var _offset = 0          // deslocamento do fuso hoje, em ms
var _todayKey = 0
var _labels = {}
var _locale = null

function _refresh(now) {
    const today = new Date(now)
    today.setHours(0, 0, 0, 0)
    const tomorrow = new Date(today)
    tomorrow.setDate(tomorrow.getDate() + 1)
    _nextMidnight = tomorrow.getTime()
    _offset = -today.getTimezoneOffset() * 60000
    _todayKey = Math.floor((today.getTime() + _offset) / 86400000)
    _labels = {}
    _locale = Qt.locale()
}

function label(ts) {
    const now = Date.now()
    if (now >= _nextMidnight)
        _refresh(now)
    // Dia local pelo deslocamento de hoje (num dia com outro horário de verão, o erro só
    // aparece numa visita a menos de 1 h da meia-noite)
    const key = Math.floor((ts * 1000 + _offset) / 86400000)
    const hit = _labels[key]
    if (hit !== undefined)
        return hit
    const diff = _todayKey - key
    const day = new Date(key * 86400000 - _offset + 43200000)      // meio-dia desse dia
    const s = diff === 0 ? "Hoje" : diff === 1 ? "Ontem"
            : diff > 1 && diff < 7 ? day.toLocaleDateString(_locale, "dddd")
            : day.toLocaleDateString(_locale, "d 'de' MMMM 'de' yyyy")
    _labels[key] = s
    return s
}
