// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// GB-49 Home refresh morph: the official Inly logo's two strokes, traced from the official 768 px InlyLogo asset
// (least-squares fit of its alpha: tapered core + glow per stroke, see InlyLogoMorph.swift), drawn per pixel so the
// morph from the cross into one thin line keeps the logo's exact shape and glow. Colour is always #690008; only
// alpha varies. At rest the app shows the real InlyLogo image, never this.

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// tab layout: 19 knots of |s| shared, then per stroke (v, d): P[19], A[19], SG[19], LM[19]  => 19 + 2*76 = 171 floats
constant int KN = 19;

static float tabAt(device const float *tab, int col, float sa) {
    // col: offset of the column's first knot. Knots in tab[0..KN).
    if (sa <= tab[0]) return tab[col];
    for (int i = 1; i < KN; i++) {
        float s1 = tab[i];
        if (sa <= s1) {
            float s0 = tab[i - 1];
            float t = (sa - s0) / max(s1 - s0, 1e-5);
            return mix(tab[col + i - 1], tab[col + i], t);
        }
    }
    return tab[col + KN - 1];
}

static float strokeAlpha(float2 X, float4 q, int base, float skewA, float skewB, float ws, float ps, device const float *tab) {
    float2 u = float2(cos(q.z), -sin(q.z));
    float2 n = float2(-u.y, u.x);
    float2 r = X - q.xy;
    float al = dot(r, u);
    float d = dot(r, n);
    float s = al / q.w;
    float sa = abs(s);
    if (sa >= 1.0) return 0.0;
    float P  = tabAt(tab, base + 0 * KN, sa) * ps;
    float A  = tabAt(tab, base + 1 * KN, sa);
    float SG = tabAt(tab, base + 2 * KN, sa) * ws;
    float LM = tabAt(tab, base + 3 * KN, sa) * ws;
    float x = d - (skewA + skewB * s) * ws;
    return P * (A * exp(-x * x / (2.0 * SG * SG)) + (1.0 - A) * exp(-abs(x) / LM)) / 255.0;
}

// v, d: (cx, cy, theta, H) in official-asset pixels (768 box). m: (asset px per point, ws, ps, opacity).
[[ stitchable ]] half4 inlyLogoMorph(float2 position, half4 color, float4 v, float4 d, float4 m, device const float *tab, int count) {
    if (count < KN + 8 * KN) return half4(0.0h);
    float2 X = (position) * m.x - 0.5;
    float av = strokeAlpha(X, v, KN, 0.0, 0.0, m.y, m.z, tab);
    float ad = strokeAlpha(X, d, KN + 4 * KN, -0.71, -0.79, m.y, m.z, tab);
    float a = clamp(max(av, ad), 0.0, 1.0) * m.w;
    half3 red = half3(105.0h, 0.0h, 8.0h) / 255.0h;   // #690008, the only red
    return half4(red * half(a), half(a));
}
