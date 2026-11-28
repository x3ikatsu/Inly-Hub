import Foundation

/// Metal source compiled at runtime (same approach as the Bloodbook and Field
/// renderers), so the module drops into the app without a metallib step.
/// Scene pass: sky, short raymarched cloud slab (cumulus to cumulonimbus
/// anvils), lightning glow, horizon silhouette. Composite pass: light
/// shafts, rain streaks at full res, bloom, grain, vignette.
nonisolated enum BBSIShaders {
    static let source = #"""
#include <metal_stdlib>
using namespace metal;

struct U {
    float4 resTime;  // w, h, sim time, quality (0 base, 1 enhanced)
    float4 cover;    // coverNear, coverFar, tower, dark
    float4 air;      // rain, haze, shafts, wind
    float4 windv;    // windOff.x, windOff.y, windAngle, reduceMotion
    float4 bolt;     // x, z, flash 0..1, reduceFlash
    float4 sun;      // uv.x, uv.y, elevation, dayness
    float4 look;     // grain, unravel, mark reveal, breath
    float4 misc;     // offsetA, offsetB, cloudScale, season
    float4 living;   // zoom, intensity, act, inkTime
    float4 living2;  // zoomFrom, fade, paused, focusY
    float4 living3;  // focusX, glitch tear 0..1, glitch seed, flash (+ near-white, - fade to black)
};

struct VOut { float4 pos [[position]]; float2 uv; };

vertex VOut bbsi_vertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    VOut o;
    o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv = float2(p.x, 1.0 - p.y);
    return o;
}

constant float HORIZON = 0.70;   // uv.y of the horizon (portrait, sky-heavy)
constant float H0 = 1.3;          // cloud base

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
    for (int i = 0; i < oct; i++) {
        s += a * vnoise(p);
        p = m * p + 0.17;
        a *= 0.5;
    }
    return s;
}

static float segDist(float2 p, float2 a, float2 b) {
    float2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

\#(BBSIShaderPalette.msl)
constant float3 CORE = float3(255.0, 227.0, 224.0) / 255.0;
\#(BBSIShaderPalette.gradeMSL)

// Overhead cloud deck: noise on a plane at height H, seen in perspective.
// Returns (density, shade) where shade comes from a second tap toward the
// light, a cheap bump-lighting that reads as volume.
static float fbmN(float2 p, int oct) { return fbm(p, oct) / (1.0 - pow(0.5, float(oct))); }

// Broad volumetric mass field: large-scale shape, domain-warped, eroded by
// finer octaves only near the edges (cores stay solid, edges go wispy).
static float massField(float2 q, int oct) {
    float2 w = float2(fbmN(q * 0.30 + float2(3.1, 1.7), 3), fbmN(q * 0.30 + float2(7.7, 5.3), 3)) - 0.5;
    q += w * 2.2;
    float base = fbmN(q * 0.42, 3);
    float det = fbmN(q * 2.1 + float2(5.0, 2.0), max(oct - 1, 2));
    float edge = 1.0 - smoothstep(0.45, 0.85, base);
    return base + (det - 0.5) * 0.62 * edge;
}

// Overhead cloud deck: mass field on a plane at height H, seen in
// perspective. Returns (density, shade); shade is a self-shadow tap toward
// the light, so lit flanks and dark bellies read as volume.
static float2 deck(float3 rd, float H, float scale, float cov, float2 wind, float2 lightDir2, int oct, float2 seed) {
    float2 q = rd.xz / rd.y * H * scale + wind + seed;
    float n = massField(q, oct);
    float lo = mix(0.76, 0.40, cov);
    float d = smoothstep(lo, lo + 0.20, n);
    float n2 = massField(q + lightDir2 * 0.55, 3);
    float shade = saturate(0.55 + (n - n2) * 2.6);
    return float2(d, shade);
}

fragment float4 bbsi_scene(VOut in [[stage_in]], constant U& u [[buffer(0)]]) {
    float2 res = u.resTime.xy;
    float t = u.resTime.z;
    bool hq = u.resTime.w > 0.5;
    float aspect = res.x / res.y;
    float2 sp = float2((in.uv.x - 0.5) * aspect * 2.0, (HORIZON - in.uv.y) * 2.0);
    float3 rd = normalize(float3(sp.x, sp.y, 1.7));

    float dayness = u.sun.w;
    float elev = u.sun.z;
    float2 sunUV = u.sun.xy;
    float2 sunSP = float2((sunUV.x - 0.5) * aspect * 2.0, (HORIZON - sunUV.y) * 2.0);
    float dark = u.cover.w;
    float haze = u.air.y;
    float tower = u.cover.z;
    float flash = u.bolt.z;
    int oct = hq ? 6 : 4;

    float low = 1.0 - smoothstep(0.0, 0.6, abs(elev));
    float3 lightCol = mix(CRIM * 1.2, mix(HOT, CORE * 0.85, 0.35), dayness);
    lightCol = mix(lightCol, HOT * 1.1, low * 0.5);
    float lightAmt = mix(0.55, 1.0, dayness) * (1.0 - 0.55 * dark);

    // Sky: black zenith, glowing crimson horizon, sun or moon halo.
    float up = saturate(sp.y / 1.4);
    float3 sky = mix(CRIM * (0.55 + 0.5 * dayness) + HOT * 0.10 * dayness, float3(0.006, 0.0, 0.002), pow(up, 0.45));
    sky *= 1.0 - 0.55 * dark;
    float sunD = length(sp - sunSP);
    sky += lightCol * (exp(-sunD * 7.0) * 0.8 + exp(-sunD * 1.8) * 0.22) * lightAmt;
    sky += CORE * smoothstep(0.06, 0.0, sunD) * 0.55 * lightAmt * (1.0 - dark);

    // The Inly cross surfaces faintly in the sky, seen only through gaps.
    float reveal = u.look.z;
    if (reveal > 0.001) {
        float2 mp = (sp - float2(0.0, 0.95)) / 0.9 * float2(1.0, -1.0) + 0.5;
        float md = min(segDist(mp, float2(0.5, 0.0), float2(0.5, 1.0)), segDist(mp, float2(0.0, 1.0), float2(1.0, 0.0)));
        float soft = 0.5 + 0.5 * vnoise(mp * 9.0 + u.misc.xy);
        sky += CRIM * exp(-md * 7.0) * reveal * 0.16 * soft * soft;
    }

    float3 col = sky;
    float2 wdir = float2(cos(u.windv.z), sin(u.windv.z));
    float2 wind = u.windv.xy * u.misc.z;
    float2 l2 = normalize(float2(sunSP.x, 1.0));

    // Distant towers on the horizon (polish 2): two depth layers of
    // cumulonimbus. Each tower is a stack of billowing turrets (smooth-
    // unioned, vertically flattened ellipses with noise-eroded crowns), leaning downwind, with a
    // flat fibrous anvil sheared downwind on tall cells, inner glow from the
    // (already capped) lightning envelope breaking through the gaps between
    // turrets, and a rain-shaft curtain under the bases.
    float covFar = u.cover.y;
    if (covFar > 0.02 && sp.y > -0.03 && sp.y < 1.6) {
        float2 bq = sp * float2(3.2, 3.6) + float2(u.windv.x * 0.03, 0.0) + u.misc.yx;
        float2 bw = float2(fbmN(bq * 0.5 + 1.3, 2), fbmN(bq * 0.5 + 8.1, 2)) - 0.5;
        float billow = fbmN(bq + bw * 1.4, min(oct, 5)) - 0.5;
        float billowF = fbmN(bq * 2.9 + bw * 2.0 + 4.0, 3) - 0.5;
        float chew = fbmN(bq * 6.4 + bw * 3.0 + 11.0, 2) - 0.5;
        float fib = 0.5, streak = 0.5;
        if (tower > 0.5) fib = fbmN(float2(sp.x * 2.6 + u.misc.x * 3.0 + bw.x, sp.y * 19.0 + bw.y * 2.0), 3);
        float bump = billowF - (fbmN((bq + float2(sunSP.x > 0.0 ? 0.05 : -0.05, 0.06)) * 2.9 + bw * 2.0 + 4.0, 2) - 0.5);
        if (u.air.x > 0.03 && sp.y < 0.45) streak = fbmN(float2(sp.x * 34.0 + u.misc.y, sp.y * 2.4 - t * 0.35), 3);
        // Far layer first (smaller, hazier), then the near layer over it.
        for (int L = 0; L < 2; L++) {
            float xs = L == 0 ? 2.9 : 1.8;
            float ys = xs / 1.25;
            if (sp.y * ys > 2.25) continue;
            float lseed = L == 0 ? 17.3 : 0.0;
            int nT = L == 0 ? 5 : 9;
            int kr = L == 0 ? 1 : 2;
            float x = sp.x * xs + u.windv.x * 0.04 * xs + u.misc.x + lseed;
            float py = sp.y * ys;
            float m = 0.0, lit = 0.0, rim = 0.0, hgtAt = 0.0, glow = 0.0, curtain = 0.0;
            float lean = wdir.x;
            for (int k = -2; k <= 2; k++) {
                if (abs(k) > kr) continue;
                float id = floor(x) + float(k);
                float2 hs = u.misc.xy + lseed;
                float h1 = hash21(float2(id, 1.3) + hs);
                float h2 = hash21(float2(id, 7.9) + hs.yx);
                float h3 = hash21(float2(id, 4.1) + lseed);
                float present = smoothstep(h1 - 0.06, h1 + 0.06, covFar * (L == 0 ? 0.98 : 0.92)) * step(L == 0 ? 0.25 : 0.35, hash21(float2(id, 2.7) + hs));
                if (present <= 0.0) continue;
                float cx = id + 0.5 + (h3 - 0.5) * 0.5;
                float H = present * (0.08 + 1.9 * tower * tower * (0.35 + 0.65 * h2) * (0.7 + 0.3 * covFar));
                float ws = (0.36 + 0.30 * h3 + 0.20 * min(H, 1.6)) / 1.25 * 0.62;
                float2 p = float2((x - cx) / 1.25, py);
                float leanAmt = lean * 0.35 * min(H, 1.8) / 1.25;
                // Turret stack.
                float sd = 1e3, sdN = 1e3, depthMax = 0.0;
                float2 nrm = float2(0.0, 1.0);
                bool reach = abs(p.x - 0.5 * leanAmt) < ws * 2.2 + abs(leanAmt) && p.y < H * 1.15 + 0.12;
                for (int i = 0; i < 9; i++) {
                    if (!reach) break;
                    if (i >= nT) break;
                    float f = (float(i) + 0.5) / float(nT);
                    float hi = hash21(float2(id * 7.31 + float(i) * 1.7, lseed + 3.3));
                    float hj = hash21(float2(id * 3.17 + float(i) * 2.9, lseed + 9.1));
                    float yc = H * (0.10 + 0.78 * f + 0.06 * (hi - 0.5));
                    float r = min(ws * (0.55 + 0.35 * hi) * (1.0 - 0.25 * f) + 0.02, 0.04 + H * 0.36);
                    float xc = leanAmt * f * f + (hj - 0.5) * ws * 1.3 * (0.45 + f);
                    float2 d = p - float2(xc, yc);
                    float sq = 1.0 + 0.22 * f; // flatten caps with height: less of a sphere
                    d.y *= sq;
                    float dl = length(d);
                    float si = dl - r;
                    if (si < sdN) { sdN = si; nrm = float2(d.x, d.y * sq) / max(dl, 1e-4); }
                    float hh = saturate(0.5 + 0.5 * (sd - si) / 0.10);
                    sd = mix(sd, si, hh) - 0.10 * hh * (1.0 - hh);
                    depthMax = max(depthMax, saturate(-si / r));
                }
                // Trunk down to the base.
                float2 tb = abs(p - float2(0.0, H * 0.07)) - float2(ws * 0.92, H * 0.09 + 0.015);
                float sdT = length(max(tb, 0.0)) + min(max(tb.x, tb.y), 0.0);
                float hh = saturate(0.5 + 0.5 * (sd - sdT) / 0.05);
                sd = mix(sd, sdT, hh) - 0.05 * hh * (1.0 - hh);
                // Cauliflower erosion: lumpy, broken silhouette. Crowns are
                // chewed so the rim reads as billowing cumulus, not a smooth circle.
                float sc = 0.35 + 0.65 * saturate(H / 1.4);
                float ht = max(H, 0.05);
                float crownH = saturate(p.y / ht);
                float topBias = smoothstep(0.45, 0.92, crownH);
                sd += smoothstep(0.74, 1.04, crownH) * 0.022 * sc; // flatten the sphere cap a little
                sd += (billow * 0.10 + billowF * 0.10) * sc;
                sd += (billowF * 0.45 + chew * 0.70) * (0.03 + 0.08 * topBias) * sc;
                float body = smoothstep(0.022 + 0.012 * topBias, -0.032, sd);
                // Anvil: flat top near the tropopause, sheared downwind, fibrous edges.
                float tall = smoothstep(0.55, 1.2, H) * smoothstep(0.5, 0.85, tower);
                float anv = 0.0;
                if (tall > 0.0) {
                    float cy = H * 0.93;
                    float aw = ws * (2.0 + 3.2 * tall);
                    float ax0 = leanAmt + lean * aw * 0.55;
                    float e = abs(p.x - ax0) / aw;
                    float th = 0.045 + 0.075 * tall;
                    float topY = cy + th * (0.55 - 0.45 * e * e) + 0.012 * billowF;
                    float sag = smoothstep(1.2, 0.0, abs(p.x - leanAmt) / max(ws * 1.3, 1e-3));
                    float botY = cy - th * (0.7 + 1.6 * sag) + 0.035 * billow - 0.03 * (fib - 0.5);
                    float v = smoothstep(botY - 0.01, botY + 0.025, p.y) * smoothstep(topY + 0.008, topY - 0.02, p.y);
                    float fibers = smoothstep(0.32, 0.62, fib + (1.0 - e) * 0.6 - 0.12);
                    anv = v * fibers * smoothstep(1.0, 0.72, e - 0.16 * (fib - 0.5)) * tall;
                }
                float cell = max(body, anv);
                // Lighting: wrap-lit flanks with mottled, noise-broken crowns —
                // volume stays, but no smooth specular dome on the turret tops.
                float wx = (cx - u.misc.x - lseed - u.windv.x * 0.04 * xs) / xs;
                float2 Ld = normalize(float2(sunSP.x - wx, 0.7 + max(sunSP.y, 0.0)));
                nrm = normalize(nrm + float2(billowF + chew, billow - chew) * (0.50 + 0.45 * topBias));
                float ndl = saturate(0.55 + 0.38 * dot(nrm, Ld));
                float seam = smoothstep(-0.01, -0.05, sd) * (1.0 - smoothstep(0.06, 0.38, depthMax));
                float mottled = saturate(0.42 + billowF * 1.20 + billow * 0.50 + chew * 0.90);
                float lump = saturate(0.22 + 1.35 * mottled); // lit cauliflower patches, dark pockets
                float crown = smoothstep(0.15, 1.0, crownH);
                float shade = saturate((0.35 + 0.42 * ndl) * (1.0 - 0.60 * seam)
                                      * (0.48 + 0.52 * crown * (0.55 + 0.45 * lump))
                                      + bump * 1.85 * body * lump * (1.0 - 0.35 * topBias));
                lit = max(lit, body * shade + anv * (0.35 + 0.35 * fib));
                float rimMask = saturate(0.25 + 1.10 * mottled);
                rim = max(rim, smoothstep(0.016, -0.005, sd) * smoothstep(-0.055, -0.014, sd) * ndl * body * rimMask);
                float bx = u.bolt.x * 0.12;
                float near = exp(-abs(wx - bx) * 1.4);
                float gm = cell * near * smoothstep(0.0, 0.3 * H, p.y) * (1.0 - 0.45 * crown) * saturate(0.3 + 0.9 * seam + 0.5 * (1.0 - depthMax));
                glow = max(glow, saturate(gm));
                // Rain-shaft curtain under the base, slanted downwind.
                float rainy = saturate(u.air.x * 1.2 + 0.4 * tall) * smoothstep(0.35, 0.8, H);
                if (rainy > 0.0) {
                    float baseY = H * 0.14;
                    float qx = p.x - lean * 0.18 * (baseY - p.y);
                    float wsh = ws * (0.85 + 0.25 * fib);
                    float cv = smoothstep(wsh, wsh * 0.35, abs(qx)) * smoothstep(baseY + 0.02, baseY - 0.05, p.y);
                    cv *= 0.45 + 0.55 * smoothstep(0.35, 0.7, streak);
                    curtain = max(curtain, cv * rainy * (1.0 - body));
                }
                if (cell > m) { m = cell; hgtAt = H; }
            }
            m *= step(-0.01, sp.y);
            float base = smoothstep(0.0, 0.45, py / max(hgtAt, 0.2));
            float3 tc = float3(0.008, 0.0, 0.002) + DEEP * 0.42 * (1.0 - 0.7 * dark) * (0.4 + 0.6 * dayness) * base;
            tc += lightCol * lightAmt * lit * mix(lit, 0.90, 0.22) * 1.12 * mix(0.7, 1.35, dayness);
            tc += mix(HOT, CORE, 0.25) * 0.22 * rim * lightAmt * (0.5 + 0.5 * dayness);
            tc *= mix(0.30, 1.0, base);
            tc += CRIM * 0.06 * smoothstep(0.25, 0.0, sp.y) * (1.0 - 0.5 * dark);
            tc += mix(HOT, CORE, 0.35) * flash * glow * (0.55 + 0.45 * saturate(0.5 + billow * 2.0)) * (L == 0 ? 0.6 : 1.0);
            float aerial = L == 0 ? (0.42 + 0.25 * haze) : (0.10 + 0.35 * haze) * 0.4 * (1.0 - 0.5 * base);
            tc = mix(tc, sky, aerial);
            float3 cc = mix(DEEP * 0.22, sky * 0.55, L == 0 ? 0.5 : 0.25) + HOT * flash * 0.05;
            col = mix(col, cc, saturate(curtain) * (L == 0 ? 0.35 : 0.55) * step(-0.01, sp.y));
            col = mix(col, tc, saturate(m));
        }
    }

    // Overhead decks: high thin haze and the low, heavy main deck.
    if (rd.y > 0.02) {
        // Storm towers stay readable: the deck thins further above the horizon.
        float fade = smoothstep(0.03, 0.40 + 0.30 * tower * u.cover.y, rd.y);
        float covNear = u.cover.x;
        float2 hi = deck(rd, 6.0, 0.9, saturate(covNear * 0.6 + haze * 0.35), wind * 0.4 - wdir * t * 0.002, l2, max(oct - 1, 3), u.misc.xy + 11.0);
        float3 hc = mix(DEEP * 0.8, lightCol * lightAmt, hi.y * 0.7) * (0.6 + 0.4 * dayness);
        col = mix(col, hc, hi.x * 0.45 * fade);

        float2 lo = deck(rd, 1.6, 1.3, covNear, wind, l2, oct, u.misc.xy);
        float h = lo.y;
        float3 base = mix(float3(0.012, 0.0, 0.003), DEEP * 0.55, 0.5 * (1.0 - dark));
        float3 lit = base + lightCol * lightAmt * (0.08 + 0.80 * h * h * h) * mix(0.8, 1.1, dayness) * (1.0 - 0.6 * lo.x * dark);
        lit += CRIM * 0.30 * (1.0 - up) * (1.0 - 0.4 * dark);
        lit += HOT * smoothstep(0.75, 1.0, h) * (1.0 - lo.x) * 0.25 * lightAmt; // silver-crimson lining
        float2 bp = rd.xz / rd.y * 1.6;
        lit += mix(HOT, CORE, 0.3) * flash * exp(-length(bp - u.bolt.xy * 0.12) * 0.6) * 1.1;
        float rimE = smoothstep(0.0, 0.45, lo.x) * (1.0 - smoothstep(0.45, 0.95, lo.x));
        lit += mix(HOT, CORE, 0.25 + 0.35 * dayness) * rimE * (0.35 + 0.65 * h) * 0.28 * lightAmt;
        lit *= mix(1.0, 0.55, smoothstep(0.6, 1.0, lo.x) * (1.0 - h)); // heavy bellies
        lit = mix(lit, col, (1.0 - smoothstep(0.02, 0.45, rd.y)) * 0.45);  // aerial depth
        float a = smoothstep(0.0, 1.0, lo.x) * fade;
        col = mix(col, lit, a);
    }

    // Horizon: black hills; wet ground faintly mirrors the sky.
    float hill = 0.018 + 0.03 * fbm(float2(sp.x * 2.2 + u.misc.x, 1.7), 3) + 0.012 * vnoise(float2(sp.x * 14.0, 0.3));
    if (sp.y < hill + 0.003) {
        float wet = saturate(u.air.x * 1.2 + haze * 0.4);
        float rip = 0.6 + 0.4 * vnoise(float2(sp.x * 40.0, sp.y * 260.0 + t * 0.7));
        float sunCol = exp(-abs(sp.x - sunSP.x) * (5.0 + 30.0 * (hill - sp.y))) * smoothstep(-0.2, 0.0, sp.y);
        float3 ground = sky * 0.06 * wet + DEEP * 0.02 + HOT * flash * 0.04 * wet
                      + lightCol * lightAmt * sunCol * 0.10 * wet * rip * (1.0 - 0.5 * dark);
        col = mix(ground, col, smoothstep(hill - 0.003, hill + 0.003, sp.y));
    }

    // Low mist and rain veil.
    float mist = (haze * 0.55 + u.air.x * 0.35) * exp(-abs(sp.y - hill) * 4.0);
    col = mix(col, CRIM * (0.30 + 0.3 * dayness) * (1.0 - 0.4 * dark), saturate(mist) * 0.8);
    col *= 0.88 + 0.12 * u.look.w;
    return float4(col, 1.0);
}

static float rainLayer(float2 uv, float aspect, float t, float slant, float scale, float speed, float seed) {
    float2 q = float2(uv.x * aspect * scale, uv.y * scale * 0.22);
    q.x += q.y * slant;
    q.y -= t * speed;
#ifdef BBSI_RAIN_STAGGER
    // Public (GB-27): every drop used to start at the top of its grid cell, so drops lined up in
    // rows and read as a lattice of vertical streaks in stills. Each column now gets its own
    // vertical offset and speed, each drop its own start inside the cell, and the drop tapers
    // at both ends instead of starting on a hard edge.
    float hc = hash21(float2(floor(q.x), seed + 3.7));
    q.y += hc * 13.0 + t * speed * (0.4 * hc - 0.2);
    float2 id = floor(q);
    float2 f = fract(q);
    float h = hash21(id + seed);
    float h2 = hash21(id + seed + 7.3);
    float h3 = hash21(id + seed + 2.1);
    float x = abs(f.x - (0.15 + 0.7 * h));
    float len = 0.30 + 0.35 * h2;
    float k = saturate((f.y - h3 * (1.0 - len)) / len);
    float s = smoothstep(0.045, 0.0, x) * k * (1.0 - k) * 4.0 * step(k, 0.999) * step(0.001, k);
    return s * step(0.45, h2) * 0.8;
#else
    float2 id = floor(q);
    float2 f = fract(q);
    float h = hash21(id + seed);
    float h2 = hash21(id + seed + 7.3);
    float x = abs(f.x - (0.15 + 0.7 * h));
    float len = 0.35 + 0.4 * h2;
    float s = smoothstep(0.045, 0.0, x) * smoothstep(0.0, 0.1, f.y) * (1.0 - smoothstep(len - 0.1, len, f.y));
    return s * step(0.45, h2);
#endif
}


static float2 livingZoomed(float2 uv, float z, float2 focus) {
#ifdef BBSI_DEEP_FLIGHT
    // Public (GB-33): the scene pass renders the zoom itself at full detail, so the composite never magnifies it.
    return uv;
#else
    return focus + (uv - focus) / max(z, 1.0);
#endif
}

static float livingDepth(float2 p) {
    return fbm(p * 3.1 + float2(1.7, 4.4), 3);
}

// pub-her-look-around: the look-around camera moves the focus; 0.5 x when unset.
static float2 livingFocus(constant U& u) {
    return float2(u.living3.x > 0.001 ? u.living3.x : 0.5, u.living2.w > 0.01 ? u.living2.w : 0.40);
}

// Lightning glitch: a few horizontal bands tear sideways. Image only; never full-screen strobing.
static float2 livingTear(float2 uv, constant U& u) {
    float g = u.living3.y;
    if (g <= 0.001) return uv;
    float seed = u.living3.z;
    float band = floor(uv.y * 22.0 + seed * 7.0);
    float h = hash21(float2(band, seed));
    float on = step(0.62, h);
    float shift = (hash21(float2(seed, band * 1.37)) - 0.5) * 0.16 * g * on;
    float block = floor(uv.x * 9.0);
    shift += (hash21(float2(block, band + seed)) - 0.5) * 0.03 * g * step(0.86, h);
    return float2(uv.x + shift, uv.y);
}

static float2 livingSampleUV(float2 uv, constant U& u) {
    float z = max(u.living.x, 1.0);
    float2 focus = livingFocus(u);
    float2 p = livingZoomed(uv, z, focus);
    bool reduce = u.windv.w > 0.5;
    bool paused = u.living2.z > 0.5;
    if (!reduce && !paused) {
        float d = livingDepth(p);
#ifdef BBSI_DEEP_FLIGHT
        p += (uv - 0.5) * (d - 0.45) * (min(z, 1.6) - 1.0) * 0.18;   // the jump's big lens doesn't over-warp
#else
        p += (uv - 0.5) * (d - 0.45) * (z - 1.0) * 0.18;
#endif
        float t = u.living.w;
        float amp = u.living.y * 0.010;
        float2 w = float2(fbm(p * 2.0 + t * 0.05, 2), fbm(p * 2.0 + float2(4.2, -t * 0.04), 2)) - 0.5;
        p += w * amp;
    }
    return p;
}

static float livingInk(float2 p, float t, float z, float intensity, bool hq, bool reduce, bool paused) {
    if (intensity < 0.01) return 0.0;
    float te = (reduce || paused) ? 0.0 : t;
    float2 q = p * (2.0 + z * 2.2);
    float n = fbm(q + float2(te * 0.035, -te * 0.02), hq ? 4 : 3);
    float veins = smoothstep(0.46, 0.505, n) * (1.0 - smoothstep(0.52, 0.63, n));
    float fine = 0.0;
    if (z > 1.06) {
        float n2 = fbm(q * 2.7 + float2(8.1, te * 0.02), 3);
        fine = smoothstep(0.48, 0.512, n2) * (1.0 - smoothstep(0.535, 0.59, n2));
        fine *= saturate((z - 1.06) / 0.35);
    }
    float micro = 0.0;
    if (z > 1.42 && hq) {
        float n3 = fbm(q * 5.2 + float2(13.7, 2.8), 2);
        micro = smoothstep(0.49, 0.516, n3) * (1.0 - smoothstep(0.53, 0.57, n3));
        micro *= saturate((z - 1.42) / 0.25);
    }
    float bleed = fbm(p * 1.4 + float2(0.0, -te * 0.03), 3);
    float resolve = mix(0.55, 1.0, smoothstep(0.2, 0.75, bleed + intensity * 0.25));
    return (veins * 0.42 + fine * 0.72 + micro * 0.9) * intensity * resolve;
}

static float3 livingApply(float3 c, float2 p, constant U& u, bool hq) {
    float intensity = u.living.y;
    float z = max(u.living.x, 1.0);
    bool reduce = u.windv.w > 0.5;
    bool paused = u.living2.z > 0.5;
    float ink = livingInk(p, u.living.w, z, intensity, hq, reduce, paused);
    if (ink <= 0.0001) return c;
    float3 vein = mix(DEEP, CRIM, 0.55 + 0.25 * saturate(z - 1.0));
    c = mix(c, vein, ink * 0.28);
    c += CORE * ink * 0.14;
    c += HOT * ink * 0.05;
    return c;
}

fragment float4 bbsi_composite(VOut in [[stage_in]],
                               constant U& u [[buffer(0)]],
#ifdef BBSI_DEEP_FLIGHT
                               constant float4* dv [[buffer(1)]],   // GB-33: VU (a, b, c, d) from the scene pass
#endif
                               texture2d<float> scene [[texture(0)]]) {
    constexpr sampler smp(filter::linear, address::clamp_to_edge);
    bool hq = u.resTime.w > 0.5;
    float t = u.resTime.z;
    float2 uvRaw = livingTear(in.uv, u);
    float zLive = max(u.living.x, 1.0);
    float zFrom = max(u.living2.x, 1.0);
    float fade = saturate(u.living2.y);
    bool reduceLive = u.windv.w > 0.5;
    float2 focus = livingFocus(u);
    float2 uv = livingSampleUV(uvRaw, u);
    float aspect = u.resTime.x / u.resTime.y;
    float3 c;
    if (reduceLive && fade < 0.999 && abs(zLive - zFrom) > 0.01) {
        c = mix(scene.sample(smp, livingZoomed(uvRaw, zFrom, focus)).rgb,
                scene.sample(smp, livingZoomed(uvRaw, zLive, focus)).rgb,
                fade);
    } else {
        c = scene.sample(smp, uv).rgb;
    }
    float2 px = 1.0 / float2(scene.get_width(), scene.get_height());

    // Light shafts: march toward the sun/moon, gathering bright gaps.
    float shafts = u.air.z * u.sun.w * (1.0 - 0.6 * u.cover.w);
    if (shafts > 0.01) {
        int n = hq ? 24 : 12;
        float2 dir = (u.sun.xy - uv);
        // Interleaved-gradient (blue-noise-like) offset per pixel, so the
        // march never lines up into straight streaks.
        float j = fract(52.9829189 * fract(dot(in.pos.xy, float2(0.06711056, 0.00583715))));
        float3 g = float3(0.0);
        float w = 1.0, ws = 0.0;
        for (int i = 0; i < 24; i++) {
            if (i >= n) break;
            float f = (float(i) + j) / float(n);
            float2 s = uv + dir * f * 0.85;
            float3 v = scene.sample(smp, s).rgb;
            float l = dot(v, float3(0.5, 0.35, 0.15));
            g += min(v, 0.6) * smoothstep(0.10, 0.40, l) * w;
            ws += w;
            w *= 0.92;
        }
        float fall = exp(-length(dir * float2(aspect, 1.0)) * 1.6);
        c += g / max(ws, 1e-3) * shafts * 0.9 * (0.35 + 0.65 * fall);
    }

    // Bloom.
    int taps = hq ? 16 : 8;
    float rad = hq ? 11.0 : 7.0;
    float3 b = float3(0.0);
    for (int i = 0; i < 16; i++) {
        if (i >= taps) break;
        float fi = float(i);
        float a = fi * 2.39996323;
        float rr = sqrt((fi + 0.5) / float(taps)) * rad;
        b += scene.sample(smp, uv + float2(cos(a), sin(a)) * rr * px).rgb;
    }
    b /= float(taps);
    c += max(b - 0.14, 0.0) * (hq ? 0.9 : 0.6) * BBSI_BLOOM;

    if (hq) {
        float3 lo = (scene.sample(smp, uv + float2(px.x, 0)).rgb + scene.sample(smp, uv - float2(px.x, 0)).rgb
                   + scene.sample(smp, uv + float2(0, px.y)).rgb + scene.sample(smp, uv - float2(0, px.y)).rgb) * 0.25;
        c += (c - lo) * 0.5;
    }

    // Blood-red rain at full resolution. Falls with sim time, so in Enough it
    // rises back into the clouds.
    float rain = u.air.x;
#ifdef BBSI_DEEP_FLIGHT
    // 360: the rain streaks are drawn upright on screen, so they fade out as you look far up or down.
    if (dv[7].w > 0.5) rain *= 1.0 - smoothstep(0.35, 0.9, abs(dv[6].y));
#endif
    if (rain > 0.01) {
        float rm = u.windv.w > 0.5 ? 0.35 : 1.0;
        float slant = cos(u.windv.z) * 0.45 * u.air.w;
        float r = rainLayer(uv, aspect, t, slant, 46.0, 1.9 * rm, u.misc.x);
        r += 0.6 * rainLayer(uv, aspect, t + 3.1, slant * 0.8, 70.0, 1.4 * rm, u.misc.y);
        r += 0.35 * rainLayer(uv, aspect, t + 7.7, slant * 0.6, 120.0, 1.05 * rm, u.misc.x + 9.0);
        r = r * (0.55 + 0.45 * smoothstep(0.0, 0.6, uv.y)) + 0.6 * rainLayer(uv, aspect, t + 1.3, slant * 1.25, 24.0, 2.6 * rm, u.misc.y + 3.0) * smoothstep(0.4, 1.0, rain);
        float3 rc = mix(CRIM, HOT, 0.35 + 0.4 * u.sun.w) * (0.5 + 0.8 * u.bolt.z);
        c += rc * r * rain * 0.55;
        c = mix(c, DEEP * 0.5, rain * 0.10);
    }

    // Soft global lift from distant lightning (never a strobe).
    c += HOT * u.bolt.z * 0.035;

    float2 v = uv - 0.5;
    c *= 1.0 - dot(v, v) * 1.0;
    c *= 1.35;
    c = c / (1.0 + c * 0.22);

#ifdef BBSI_DEEP_FLIGHT
    // GB-33: the ink is procedural, so it zooms with the lens and is re-seeded every level: always sharp.
    float2 inkP = focus + (uv - focus) / zLive + dv[3].z * float2(0.173, 0.091);
    c = livingApply(c, inkP, u, hq);
    {
        // Speed lines streaming out from the focus while the camera flies; strongest through a dimension jump.
        float jw = dv[2].w >= 0.0 ? smoothstep(0.0, 1.0, 1.0 - abs(2.0 * dv[2].w - 1.0)) : 0.0;
        float amt = max(jw, saturate(dv[3].w) * 0.35) * (reduceLive ? 0.0 : 1.0);
        if (amt > 0.002) {
            float2 dq = (uvRaw - focus) * float2(aspect, 1.0);
            float r = length(dq);
            float ang = atan2(dq.y, dq.x);
            float cell = floor(ang * 41.0);
            float hs = hash21(float2(cell, 5.3));
            float run = fract(r * 2.2 - t * (1.2 + 2.5 * jw) - hs * 7.0);
            float line = step(0.78, hs) * smoothstep(0.08, 0.55, r) * smoothstep(0.0, 0.25, run) * (1.0 - smoothstep(0.35, 0.9, run));
            c += CORE * line * amt * 0.22;
        }
        // Each world's tone curve, before the one-red grade (so it stays one red).
        c = pow(max(c, 0.0), float3(max(dv[3].y, 0.3))) * max(dv[3].x, 0.0);
    }
#else
    c = livingApply(c, uv, u, hq);
#endif
    float2 gp = floor(in.pos.xy / (hq ? 1.0 : 2.0));
    float gt = u.windv.w > 0.5 || u.living2.z > 0.5 ? 0.0 : fract(t * 7.13);
#ifdef BBSI_GRAIN_PCG
    // Public (GB-27): hash21 on a regular pixel grid has a per-column bias, which the dark grade lifted into
    // faint vertical lines. An integer PCG hash per grain cell has no row or column structure.
    uint gseed = uint(gt * 4096.0);
    uint gh = (uint(gp.x) * 1597334677u) ^ (uint(gp.y) * 3812015801u) ^ (gseed * 2654435769u);
    gh = gh * 747796405u + 2891336453u;
    gh = ((gh >> ((gh >> 28u) + 4u)) ^ gh) * 277803737u;
    gh = (gh >> 22u) ^ gh;
    float g = float(gh) * (1.0 / 4294967296.0) - 0.5;
#else
    float g = hash21(gp * 0.731 + gt * 91.0) - 0.5;
#endif
    c += g * u.look.x * (hq ? 0.03 : 0.05) * (1.0 + 0.35 * (zLive - 1.0));
    // Lightning glitch (pub-her-look-around): torn bands lose a little colour, then one flash
    // toward a pale, low-saturation white (never saturated red), or a soft fade under Reduce Motion.
    float gl = u.living3.y;
    if (gl > 0.001) {
        float band = floor(in.uv.y * 22.0 + u.living3.z * 7.0);
        float torn = step(0.62, hash21(float2(band, u.living3.z)));
        c = mix(c, float3(dot(c, float3(0.4, 0.4, 0.2))), torn * gl * 0.6);
        c *= 1.0 - 0.18 * gl * step(0.5, fract(in.pos.y * 0.25));
    }
    float fl = u.living3.w;
    if (fl > 0.0) {
        c = mix(c, float3(1.0, 0.95, 0.93), saturate(fl) * 0.78);
    } else if (fl < 0.0) {
        c *= 1.0 - saturate(-fl);
    }
    c = bbsiGrade(max(c, 0.0));
    return float4(max(c, 0.0), 1.0);
}
\#(BBSIShaderPalette.extraMSL)
"""#
}


/// The BBSI sky's brand reds. Public: Inly crimson (t810u); Admin unchanged.
nonisolated enum BBSIShaderPalette {
    #if INLY_ADMIN
    static let msl = """
    constant float3 DEEP = float3(77.0, 6.0, 11.0) / 255.0;
    constant float3 CRIM = float3(139.0, 13.0, 22.0) / 255.0;
    constant float3 HOT  = float3(199.0, 56.0, 56.0) / 255.0;
    """
    static let gradeMSL = "constant float BBSI_BLOOM = 1.0;\nstatic float3 bbsiGrade(float3 c) { return c; }"
    static let extraMSL = ""
    #else
    static let msl = """
    constant float3 DEEP = float3(105.0, 0.0, 8.0) / 255.0;
    constant float3 CRIM = float3(105.0, 0.0, 8.0) / 255.0;
    constant float3 HOT  = float3(105.0, 0.0, 8.0) / 255.0;
    """
    /// Public: live volumetric clouds and one-red grade (BBSIVolumetric, t1353u, t1357u).
    static let gradeMSL = BBSIVolumetric.gradeMSL
    static let extraMSL = BBSIVolumetric.msl
    #endif
}
