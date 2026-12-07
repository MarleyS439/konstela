#version 440

// Onda reativa ao nível da saída de áudio (atrás da barra de endereço).
// uniforms custom (time, level, colorA, colorB) são preenchidos pelo ShaderEffect por nome.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;      // segundos, sempre correndo (dá o movimento)
    float level;     // 0..1 nível de áudio (dá a amplitude)
    vec4 colorA;     // cor de destaque
    vec4 colorB;     // cor secundária
};

void main() {
    vec2 uv = qt_TexCoord0;
    float t = time;
    // Ganho + curva: realça a batida (pulsa forte) e mantém um fio de vida no silêncio.
    float lvl = clamp(level * 1.5, 0.0, 1.0);
    float punch = pow(lvl, 0.65);

    // Amplitude: base pequena + forte reação ao áudio.
    float amp = 0.07 + punch * 0.55;

    // Três linhas senoidais com frequências/velocidades diferentes, centradas na vertical.
    float line1 = 0.5 + sin(uv.x * 10.0 + t * 2.4) * amp * (0.5 + 0.5 * punch);
    float line2 = 0.5 + sin(uv.x * 6.5 - t * 1.6 + 1.0) * amp * 0.85;
    float line3 = 0.5 + sin(uv.x * 15.0 + t * 3.2 + 2.0) * amp * 0.6;

    // Brilho: perto da linha acende, com queda suave (glow).
    float g1 = smoothstep(0.09, 0.0, abs(uv.y - line1));
    float g2 = smoothstep(0.07, 0.0, abs(uv.y - line2));
    float g3 = smoothstep(0.055, 0.0, abs(uv.y - line3));

    vec3 c = colorA.rgb * (g1 + 0.6 * g3) + colorB.rgb * g2;
    float alpha = g1 + g2 * 0.8 + g3 * 0.6;

    // Throb: quase some no silêncio e estoura na batida.
    alpha *= (0.10 + 0.90 * punch);
    alpha = clamp(alpha, 0.0, 1.0) * qt_Opacity * 0.9;

    // Qt Quick usa alfa pré-multiplicado.
    fragColor = vec4(c * alpha, alpha);
}
