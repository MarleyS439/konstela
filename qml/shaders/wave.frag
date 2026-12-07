#version 440

// Onda reativa ao nível da saída de áudio, desenhada na aba que está tocando.
// uniforms custom (time, level, style, colorA, colorB) são preenchidos pelo ShaderEffect por nome.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;      // segundos, sempre correndo (dá o movimento)
    float level;     // 0..1 nível de áudio (dá a amplitude)
    float style;     // 0 = linhas, 1 = gauss (curva gaussiana)
    vec4 colorA;     // cor de destaque
    vec4 colorB;     // cor secundária
};

void main() {
    vec2 uv = qt_TexCoord0;
    float t = time;
    // Ganho + curva: realça a batida (pulsa forte) e mantém um fio de vida no silêncio.
    float lvl = clamp(level * 1.5, 0.0, 1.0);
    float punch = pow(lvl, 0.65);

    vec3 c = vec3(0.0);
    float alpha = 0.0;

    if (style < 0.5) {
        // ---------- LINHAS: três senoides com glow ----------
        float amp = 0.07 + punch * 0.55;
        float line1 = 0.5 + sin(uv.x * 10.0 + t * 2.4) * amp * (0.5 + 0.5 * punch);
        float line2 = 0.5 + sin(uv.x * 6.5 - t * 1.6 + 1.0) * amp * 0.85;
        float line3 = 0.5 + sin(uv.x * 15.0 + t * 3.2 + 2.0) * amp * 0.6;

        float g1 = smoothstep(0.09, 0.0, abs(uv.y - line1));
        float g2 = smoothstep(0.07, 0.0, abs(uv.y - line2));
        float g3 = smoothstep(0.055, 0.0, abs(uv.y - line3));

        c = colorA.rgb * (g1 + 0.6 * g3) + colorB.rgb * g2;
        alpha = g1 + g2 * 0.8 + g3 * 0.6;
        alpha *= (0.10 + 0.90 * punch);
    } else {
        // ---------- GAUSS: curva gaussiana macia que cresce/pulsa com o som ----------
        float sigma = 0.17 + 0.03 * sin(t * 0.7);              // "respira" de leve
        float bell = exp(-(uv.x - 0.5) * (uv.x - 0.5) / (2.0 * sigma * sigma));
        bell *= 1.0 + 0.06 * sin(uv.x * 20.0 + t * 3.0);       // leve ondulação viva na crista
        float height = 0.14 + punch * 0.82;                    // altura do sino conforme o som
        float top = 1.0 - bell * height;                       // y do topo (uv.y: 0 topo, 1 base)

        float fill = smoothstep(top + 0.04, top - 0.02, uv.y); // preenche abaixo da curva
        float rim = smoothstep(0.06, 0.0, abs(uv.y - top));     // crista brilhante
        float grad = clamp((uv.y - top) / max(0.001, 1.0 - top), 0.0, 1.0);

        c = mix(colorA.rgb, colorB.rgb, grad) + colorA.rgb * rim;
        alpha = fill * 0.30 + rim * 0.9;
        alpha *= (0.12 + 0.90 * punch);
    }

    alpha = clamp(alpha, 0.0, 1.0) * qt_Opacity * 0.9;
    // Qt Quick usa alfa pré-multiplicado.
    fragColor = vec4(c * alpha, alpha);
}
