// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// SwiftUI stitchable shader for RR (and any image view) living artwork.
// Cheap enough for an iPhone 14: a few hash / fbm taps, no loops over 4.

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

#ifdef INLY_PUBLIC
// Public InlyHub: Inly crimson #690008 and its same-hue members (t810u). INLY_PUBLIC is set only in InlyHub.xcodeproj.
constant half3 DEEP = half3(105.0h, 0.0h, 8.0h) / 255.0h;
constant half3 CRIM = half3(105.0h, 0.0h, 8.0h) / 255.0h;
constant half3 HOT  = half3(105.0h, 0.0h, 8.0h) / 255.0h;
#else
constant half3 DEEP = half3(77.0h, 6.0h, 11.0h) / 255.0h;
constant half3 CRIM = half3(139.0h, 13.0h, 22.0h) / 255.0h;
constant half3 HOT  = half3(199.0h, 56.0h, 56.0h) / 255.0h;
#endif
constant half3 CORE = half3(255.0h, 227.0h, 224.0h) / 255.0h;

static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float vnoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1, 0));
    float c = hash21(i + float2(0, 1));
    float d = hash21(i + float2(1, 1));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static float fbm(float2 p, int oct) {
    float s = 0.0, a = 0.5;
    const float2x2 m = float2x2(1.6, 1.2, -1.2, 1.6);
    for (int i = 0; i < 4; i++) {
        if (i >= oct) break;
        s += a * vnoise(p);
        p = m * p + 0.17;
        a *= 0.5;
    }
    return s;
}

static float2 zoomed(float2 uv, float z, float2 focus) {
    return focus + (uv - focus) / max(z, 1.0);
}

static float ink(float2 p, float t, float z, float intensity, float still) {
    if (intensity < 0.01) return 0.0;
    float te = still > 0.5 ? 0.0 : t;
    float2 q = p * (2.0 + z * 2.2);
    float n = fbm(q + float2(te * 0.035, -te * 0.02), 4);
    float veins = smoothstep(0.46, 0.505, n) * (1.0 - smoothstep(0.52, 0.63, n));
    float fine = 0.0;
    if (z > 1.06) {
        float n2 = fbm(q * 2.7 + float2(8.1, te * 0.02), 3);
        fine = smoothstep(0.48, 0.512, n2) * (1.0 - smoothstep(0.535, 0.59, n2));
        fine *= saturate((z - 1.06) / 0.35);
    }
    float micro = 0.0;
    if (z > 1.42) {
        float n3 = fbm(q * 5.2 + float2(13.7, 2.8), 2);
        micro = smoothstep(0.49, 0.516, n3) * (1.0 - smoothstep(0.53, 0.57, n3));
        micro *= saturate((z - 1.42) / 0.25);
    }
    float bleed = fbm(p * 1.4 + float2(0.0, -te * 0.03), 3);
    float resolve = mix(0.55, 1.0, smoothstep(0.2, 0.75, bleed + intensity * 0.25));
    return (veins * 0.42 + fine * 0.72 + micro * 0.9) * intensity * resolve;
}


static half3 wash(float2 q, float time, float z, float intensity, float still, float2 size) {
    float n = fbm(q * 1.8 + 0.7, 4);
    float blot = smoothstep(0.28, 0.72, n);
    half3 base = mix(half3(0.0), DEEP, 0.65h);
    base = mix(base, CRIM * 0.55h, half(blot * 0.55));
    float v = ink(q, time, z, intensity, still);
    base = mix(base, mix(DEEP, CRIM, 0.6h), half(v * 0.45));
    base += CORE * half(v * 0.16);
    base += HOT * half(v * 0.06);
    float2 gp = floor(q * size / (still > 0.5 ? 2.0 : 1.0));
    float g = hash21(gp * 0.731 + (still > 0.5 ? 0.0 : fract(time * 7.13) * 91.0)) - 0.5;
    base += half(g) * 0.035h * half(intensity) * half(1.0 + 0.35 * (z - 1.0));
    float2 o = q - 0.5;
    base *= half(1.0 - dot(o, o) * 1.15);
    return base;
}

/// Generates the RR ink field (and any solid artwork plate).
/// time, intensity, zoom, act, still (reduce/pause), zoomFrom, fade, sizeW, sizeH, focusY, focusX (look-around)
[[ stitchable ]] half4 livingArtField(float2 position, half4 color,
                                      float time, float intensity, float zoom, float act,
                                      float still, float zoomFrom, float fade,
                                      float sizeW, float sizeH, float focusY,
                                      float focusX) {
    float2 size = float2(max(sizeW, 1.0), max(sizeH, 1.0));
    float2 uv = position / size;
    float2 focus = float2(focusX > 0.001 ? focusX : 0.5, focusY > 0.01 ? focusY : 0.40);
    float z = max(zoom, 1.0);
    float2 p = zoomed(uv, z, focus);
    if (still < 0.5) {
        float d = fbm(p * 3.1 + float2(1.7, 4.4), 3);
        p += (uv - 0.5) * (d - 0.45) * (z - 1.0) * 0.18;
        float2 w = float2(fbm(p * 2.0 + time * 0.05, 2), fbm(p * 2.0 + float2(4.2, -time * 0.04), 2)) - 0.5;
        p += w * intensity * 0.010;
    }
    (void)act;
    (void)color;

    // Reduce Motion: crossfade a wider crop into a closer one, no live warp.
    bool fading = still > 0.5 && fade < 0.999 && abs(z - max(zoomFrom, 1.0)) > 0.01;
    float2 pA = fading ? zoomed(uv, max(zoomFrom, 1.0), focus) : p;
    float2 pB = p;
    float mixF = fading ? saturate(fade) : 1.0;

    half3 c = mix(wash(pA, time, z, intensity, still, size), wash(pB, time, z, intensity, still, size), half(mixF));
    return half4(c, 1.0h);
}

/// Post-process for a SwiftUI image layer (unused by the Bloodbook Metal sky,
/// which applies the same look in its composite pass).
[[ stitchable ]] half4 livingArtLayer(float2 position, SwiftUI::Layer layer,
                                      float time, float intensity, float zoom,
                                      float still, float zoomFrom, float fade,
                                      float sizeW, float sizeH, float focusY) {
    float2 size = float2(max(sizeW, 1.0), max(sizeH, 1.0));
    float2 uv = position / size;
    float2 focus = float2(0.5, focusY > 0.01 ? focusY : 0.40);
    float z = max(zoom, 1.0);
    float2 p = zoomed(uv, z, focus);
    if (still < 0.5) {
        float d = fbm(p * 3.1 + float2(1.7, 4.4), 3);
        p += (uv - 0.5) * (d - 0.45) * (z - 1.0) * 0.18;
        float2 w = float2(fbm(p * 2.0 + time * 0.05, 2), fbm(p * 2.0 + float2(4.2, -time * 0.04), 2)) - 0.5;
        p += w * intensity * 0.010;
    }
    half4 src;
    if (still > 0.5 && fade < 0.999 && abs(z - max(zoomFrom, 1.0)) > 0.01) {
        half4 a = layer.sample(zoomed(uv, max(zoomFrom, 1.0), focus) * size);
        half4 b = layer.sample(zoomed(uv, z, focus) * size);
        src = mix(a, b, half(saturate(fade)));
        p = zoomed(uv, z, focus);
    } else {
        src = layer.sample(p * size);
    }
    float v = ink(p, time, z, intensity, still);
    half3 c = src.rgb;
    c = mix(c, mix(DEEP, CRIM, 0.6h), half(v * 0.28));
    c += CORE * half(v * 0.14);
    c += HOT * half(v * 0.05);
    float2 gp = floor(position / (still > 0.5 ? 2.0 : 1.0));
    float g = hash21(gp * 0.731 + (still > 0.5 ? 0.0 : fract(time * 7.13) * 91.0)) - 0.5;
    c += half(g) * 0.03h * half(intensity);
    return half4(c, src.a);
}
