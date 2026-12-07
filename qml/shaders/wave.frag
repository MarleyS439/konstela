#version 440

// Onda reativa à saída de áudio, na aba que está tocando.
// uniforms custom (time, level, style, tone, colorA, colorB) vêm do ShaderEffect por nome.
// A cor é a do tema do KDE (colorA/colorB); o som a torna dinâmica: 'tone' (grave↔agudo)
// mistura entre as duas, e o volume (level) ilumina.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;      // segundos, sempre correndo (dá o movimento)
    float level;     // 0..1 nível de áudio (dá a amplitude)
    float style;     // 0 = linhas, 1 = gauss, 2 = partículas
    float tone;      // 0 = grave, 1 = agudo (desloca a cor)
    vec4 colorA;     // cor do tema (destaque)
    vec4 colorB;     // cor do tema (foco/secundária)
};

float hash11(float n) { return fract(sin(n * 127.1) * 43758.5453123); }

void main() {
    vec2 uv = qt_TexCoord0;
    float t = time;
    float lvl = clamp(level * 1.5, 0.0, 1.0);
    float punch = pow(lvl, 0.65);

    // Cor dinâmica, com base na cor do PC (tema): grave puxa para colorA, agudo para colorB,
    // e a batida clareia.
    vec3 base = mix(colorA.rgb, colorB.rgb, clamp(tone, 0.0, 1.0));
    vec3 col = mix(base, vec3(1.0), 0.22 * punch);

    float shape = 0.0;

    if (style < 0.5) {
        // ---------- LINHAS: três senoides com glow ----------
        float amp = 0.07 + punch * 0.55;
        float line1 = 0.5 + sin(uv.x * 10.0 + t * 2.4) * amp * (0.5 + 0.5 * punch);
        float line2 = 0.5 + sin(uv.x * 6.5 - t * 1.6 + 1.0) * amp * 0.85;
        float line3 = 0.5 + sin(uv.x * 15.0 + t * 3.2 + 2.0) * amp * 0.6;
        float g1 = smoothstep(0.09, 0.0, abs(uv.y - line1));
        float g2 = smoothstep(0.07, 0.0, abs(uv.y - line2));
        float g3 = smoothstep(0.055, 0.0, abs(uv.y - line3));
        shape = g1 + g2 * 0.8 + g3 * 0.6;
        shape *= (0.10 + 0.90 * punch);
    } else if (style < 1.5) {
        // ---------- GAUSS: curva gaussiana macia que cresce/pulsa ----------
        float sigma = 0.17 + 0.03 * sin(t * 0.7);
        float bell = exp(-(uv.x - 0.5) * (uv.x - 0.5) / (2.0 * sigma * sigma));
        bell *= 1.0 + 0.06 * sin(uv.x * 20.0 + t * 3.0);
        float height = 0.14 + punch * 0.82;
        float top = 1.0 - bell * height;
        float fill = smoothstep(top + 0.04, top - 0.02, uv.y);
        float rim = smoothstep(0.06, 0.0, abs(uv.y - top));
        col += col * rim;                                   // crista mais acesa
        shape = fill * 0.30 + rim * 0.9;
        shape *= (0.12 + 0.90 * punch);
    } else {
        // ---------- PARTÍCULAS: pontos que sobem e acendem/incham com o som ----------
        float sum = 0.0;
        for (int i = 0; i < 16; i++) {
            float fi = float(i) + 1.0;
            float sp = 0.25 + hash11(fi * 2.3) * 0.7;                 // velocidade de subida
            float px = fract(hash11(fi * 1.7) + 0.02 * sin(t * 0.8 + fi));
            float py = fract(hash11(fi * 3.1) - t * sp * (0.15 + 0.55 * punch));
            float size = 0.010 + 0.030 * punch * (0.4 + hash11(fi * 4.7));
            float d = distance(uv, vec2(px, py));
            sum += smoothstep(size, 0.0, d);
        }
        shape = sum * (0.12 + 0.90 * punch);
    }

    float alpha = clamp(shape, 0.0, 1.0) * qt_Opacity * 0.9;
    // Qt Quick usa alfa pré-multiplicado.
    fragColor = vec4(col * alpha, alpha);
}
