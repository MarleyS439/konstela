// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import org.kde.kirigami as Kirigami

// Constelação da página inicial parada: estrelas na cor de destaque que respiram no ritmo da
// barra de carregamento, ligadas por linhas finas, e de tempos em tempos uma linha acende e
// some. Só retângulos animados (desenhados pela placa de vídeo); com `running` falso nada
// anima e nada é redesenhado.
Item {
    id: sky

    property bool running: false
    // No tema escuro a cor de destaque é clareada: um destaque médio (roxo, azul) translúcido
    // sobre fundo quase preto mal aparecia
    readonly property bool dark: Kirigami.Theme.backgroundColor.hslLightness < 0.5
    readonly property color accent: dark ? Qt.lighter(Kirigami.Theme.highlightColor, 1.6) : Kirigami.Theme.highlightColor
    readonly property color glow: dark ? Qt.tint(accent, Qt.rgba(1, 1, 1, 0.45)) : Qt.lighter(accent, 1.45)

    // Pontos fixos (mesmo desenho sempre), nas laterais e embaixo: longe da marca, da busca e do texto
    readonly property var stars: {
        let seed = 7
        const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647
        const out = []
        while (out.length < 22) {
            const x = 0.04 + rnd() * 0.92, y = 0.05 + rnd() * 0.9
            if (x > 0.26 && x < 0.74 && y < 0.78) continue
            out.push({ x: x, y: y, size: 3 + Math.round(rnd() * 3), time: 2400 + Math.round(rnd() * 1800), delay: Math.round(rnd() * 2400) })
        }
        return out
    }
    // Cada estrela ligada às duas vizinhas mais perto (sem repetir e sem linhas longas)
    readonly property var edges: {
        const s = stars, out = [], seen = {}
        for (let i = 0; i < s.length; i++) {
            const near = []
            for (let j = 0; j < s.length; j++)
                if (j !== i) near.push({ j: j, d: Math.hypot((s[i].x - s[j].x) * 1.6, s[i].y - s[j].y) })
            near.sort((a, b) => a.d - b.d)
            for (const n of near.slice(0, 2)) {
                const k = Math.min(i, n.j) + "-" + Math.max(i, n.j)
                if (n.d < 0.42 && !seen[k]) { seen[k] = true; out.push({ a: i, b: n.j }) }
            }
        }
        return out
    }

    // Linhas
    Repeater {
        id: lines
        model: sky.edges
        delegate: Rectangle {
            id: line
            required property var modelData
            readonly property var p: sky.stars[modelData.a]
            readonly property var q: sky.stars[modelData.b]
            readonly property real dx: (q.x - p.x) * sky.width
            readonly property real dy: (q.y - p.y) * sky.height
            x: p.x * sky.width
            y: p.y * sky.height
            width: Math.hypot(dx, dy)
            height: 2
            transformOrigin: Item.Left
            rotation: Math.atan2(dy, dx) * 180 / Math.PI
            color: sky.accent
            opacity: 0.4
            function flash() { spark.restart() }
            SequentialAnimation {
                id: spark
                NumberAnimation { target: line; property: "opacity"; to: 1; duration: 900; easing.type: Easing.OutSine }
                NumberAnimation { target: line; property: "opacity"; to: 0.4; duration: 1600; easing.type: Easing.InOutSine }
            }
        }
    }
    Timer {
        interval: 2600
        repeat: true
        running: sky.running && lines.count > 0
        onTriggered: lines.itemAt(Math.floor(Math.random() * lines.count)).flash()
    }

    // Estrelas: ponto e brilho em volta, respirando cada uma no seu tempo
    Repeater {
        model: sky.stars
        delegate: Item {
            id: star
            required property var modelData
            readonly property real r: modelData.size
            x: modelData.x * sky.width - width / 2
            y: modelData.y * sky.height - height / 2
            width: r * 7
            height: width
            opacity: 0.55
            Rectangle {
                anchors.centerIn: parent
                width: parent.width; height: width; radius: width / 2
                color: Qt.alpha(sky.accent, 0.4)
            }
            Rectangle {
                anchors.centerIn: parent
                width: star.r * 2; height: width; radius: width / 2
                color: sky.glow
            }
            SequentialAnimation on opacity {
                running: sky.running
                loops: Animation.Infinite
                PauseAnimation { duration: star.modelData.delay }
                NumberAnimation { to: 1; duration: star.modelData.time / 2; easing.type: Easing.InOutSine }
                NumberAnimation { to: 0.55; duration: star.modelData.time / 2; easing.type: Easing.InOutSine }
            }
        }
    }
}
