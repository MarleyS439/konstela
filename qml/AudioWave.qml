// © 2026 MarleyS439. Todos os direitos reservados.
// SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
import QtQuick
import org.kde.kirigami as Kirigami

// Onda reativa ao nível da saída de áudio, desenhada ATRÁS da barra de endereço.
// O nível (0..1) vem de fora (BrowserTab mede pela Web Audio do próprio elemento que toca).
// O movimento é do shader (uniform time, sempre correndo); o áudio só muda a amplitude.
// Desenha na GPU (barato). Se o shader não compilar (sem GPU), cai para barras simples.
Item {
    id: wave

    property real level: 0           // 0..1, alimentado de fora (já vem pulsante da página)
    property real tone: 0            // 0 = grave, 1 = agudo (desloca a cor)
    property int style: 0            // 0 = linhas, 1 = gauss
    property bool animating: visible  // só gasta quadros quando aparece
    readonly property color colorA: Kirigami.Theme.highlightColor
    readonly property color colorB: Kirigami.Theme.focusColor

    // O nível já chega pulsante (sobe instantâneo, cai rápido) do medidor da página; não suavizamos
    // de novo aqui, para a onda reagir forte a cada batida.

    // Tempo contínuo (segundos) enquanto a onda aparece — dá o deslocamento das senoides.
    FrameAnimation {
        id: clock
        running: wave.animating
        // elapsedTime acumula enquanto roda; reinicia junto com a onda
    }

    ShaderEffect {
        id: fx
        anchors.fill: parent
        visible: !fallback.visible
        blending: true

        property real time: clock.elapsedTime
        property real level: wave.level
        property real style: wave.style
        property real tone: wave.tone
        property color colorA: wave.colorA
        property color colorB: wave.colorB

        fragmentShader: Qt.resolvedUrl("shaders/wave.frag.qsb")
    }

    // Fallback (shader indisponível): poucas barras animadas, bem leves.
    Row {
        id: fallback
        anchors.fill: parent
        visible: fx.status === ShaderEffect.Error
        spacing: Math.max(1, width / 64)
        Repeater {
            model: visible ? 28 : 0
            delegate: Rectangle {
                required property int index
                width: (fallback.width - fallback.spacing * 27) / 28
                radius: width / 2
                color: Kirigami.Theme.highlightColor
                anchors.verticalCenter: parent.verticalCenter
                readonly property real phase: Math.sin(clock.elapsedTime * 3 + index * 0.5) * 0.5 + 0.5
                height: parent.height * (0.12 + wave.level * 0.85 * phase)
                opacity: 0.25 + wave.level * 0.6
            }
        }
    }
}
