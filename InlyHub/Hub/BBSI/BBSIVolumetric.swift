// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public Bloodbook sky: live volumetric clouds and light (t1353u, t1357u). Inly's own code, no plugins or assets.
// - Clouds: raymarched through baked, tileable Perlin-Worley and Worley 3D noise (baked once on the GPU at
//   warm-up), lit with Beer's law, a powder term, a dual-lobe Henyey-Greenstein phase (silver lining) and a
//   three-octave multiple-scattering approximation. They drift with the sim wind and slowly billow.
// - Light shafts: a second march through the air in front of the clouds; each sample asks how much cloud lies
//   between it and the sun, so the clouds cast real shadow volumes and the sun's light shows through the gaps.
// - Atmosphere: Rayleigh + Mie single scattering (forward sun glow), aerial perspective toward the horizon.
// - Cost: the scene pass runs at a fraction of the drawable with blue-noise ray offsets and sub-pixel jitter,
//   accumulated over frames (static camera, so reprojection is the identity). Tiers step down on slow frames.
// - Colour: the public palette has one red. Clouds, sky, haze, ground, rays and sun glow are #690008 scaled by
//   brightness and hard-clamped at #690008 (BBSIFilm.filmGrade). The old GB-27 ray exception (up to 255, 0, 19)
//   was removed in the realism pass (Dec 1): rays fold into the scene light and are capped like everything else.
// - Output (realism pass): scene-referred linear HDR in rgb, view depth (km) in alpha; BBSIFilm tone-maps it.
//   Admin keeps its own renderer.

import Foundation
import Metal

#if !INLY_ADMIN
nonisolated enum BBSIVolumetric {
    /// Step counts for the scene pass.
    struct Steps: Equatable, Sendable {
        var view: Int
        var light: Int
        var shaft: Int
    }

    /// Quality tiers: 0 is the best; the renderer steps down after slow seconds and back up after fast ones.
    static let maxTier = 3

    /// `nativeScale` is the screen's pixels per point (3 on iPhone 14 and the Pro models). GB-27: tiers 0 and 1 draw the
    /// composite at the native scale, so the grade, grain and bloom land on real screen pixels and no 2x-to-3x
    /// resample leaves a faint vertical texture. The scene field keeps its old pixel count (its scale is a
    /// fraction of the drawable, so it is rescaled by 2/drawable). Tier 2, 3 and thermal pressure step the drawable
    /// down to 2x and 1.5x exactly as before, so the frame-rate step-down and heat throttling still work.
    static func quality(base: BBSIQuality, pro: Bool, enhanced: Bool, tier: Int, thermal: ProcessInfo.ThermalState, nativeScale: CGFloat = 2) -> (BBSIQuality, Steps) {
        var t = max(0, min(tier, maxTier))
        if thermal == .serious { t = max(t, 2) }
        if thermal == .critical { t = maxTier }
        // Photoreal B&W pass (Dec 1): tiers 0-2 render the field finer (the old 0.36 read as mush); tier 3 is unchanged.
        let scales: [Float] = pro ? [0.52, 0.44, 0.36, 0.28] : [0.44, 0.36, 0.30, 0.24]
        let steps: [Steps] = pro
            ? [Steps(view: 36, light: 5, shaft: 12), Steps(view: 28, light: 4, shaft: 10), Steps(view: 22, light: 4, shaft: 8), Steps(view: 18, light: 3, shaft: 6)]
            : [Steps(view: 28, light: 4, shaft: 10), Steps(view: 22, light: 4, shaft: 8), Steps(view: 18, light: 3, shaft: 6), Steps(view: 16, light: 3, shaft: 6)]
        var q = base
        q.fps = t == maxTier ? 30 : 60
        q.sceneScale = scales[t] + (enhanced ? 0.06 : 0)
        let native = Float(min(max(nativeScale, 2), 3))
        let drawable: Float = thermal == .critical ? 1.5 : ((t >= 2 || thermal == .serious) ? 2 : native)
        q.drawableScale = drawable
        if drawable > 2 { q.sceneScale *= 2 / drawable }
        return (q, steps[t])
    }

    /// Shape (64^3 Perlin-Worley + Worley octaves), detail (32^3 Worley) and 64x64 blue noise.
    struct Textures {
        let shape: MTLTexture
        let detail: MTLTexture
        let blue: MTLTexture
    }

    /// Bakes the noise on the GPU. Committed on `queue`, so frames on the same queue see it finished.
    static func bake(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary) -> Textures? {
        func tex3D(_ n: Int) -> MTLTexture? {
            let d = MTLTextureDescriptor()
            d.textureType = .type3D
            d.pixelFormat = .rgba8Unorm
            d.width = n; d.height = n; d.depth = n
            d.usage = [.shaderRead, .shaderWrite]
            d.storageMode = .private
            return device.makeTexture(descriptor: d)
        }
        guard let shape = tex3D(64), let detail = tex3D(32),
              let fs = library.makeFunction(name: "bbsi_bake_shape"), let fd = library.makeFunction(name: "bbsi_bake_detail"),
              let ps = try? device.makeComputePipelineState(function: fs), let pd = try? device.makeComputePipelineState(function: fd),
              let cmd = queue.makeCommandBuffer(), let enc = cmd.makeComputeCommandEncoder() else { return nil }
        let tg = MTLSize(width: 4, height: 4, depth: 4)
        enc.setComputePipelineState(ps)
        enc.setTexture(shape, index: 0)
        enc.dispatchThreadgroups(MTLSize(width: 16, height: 16, depth: 16), threadsPerThreadgroup: tg)
        enc.setComputePipelineState(pd)
        enc.setTexture(detail, index: 0)
        enc.dispatchThreadgroups(MTLSize(width: 8, height: 8, depth: 8), threadsPerThreadgroup: tg)
        enc.endEncoding()
        cmd.commit()

        let bd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 64, height: 64, mipmapped: false)
        bd.usage = [.shaderRead]
        bd.storageMode = .shared
        guard let blue = device.makeTexture(descriptor: bd) else { return nil }
        let bytes = blueNoise64
        bytes.withUnsafeBytes { raw in
            blue.replace(region: MTLRegionMake2D(0, 0, 64, 64), mipmapLevel: 0, withBytes: raw.baseAddress!, bytesPerRow: 64)
        }
        return Textures(shape: shape, detail: detail, blue: blue)
    }

    /// 64x64 void-and-cluster blue noise (generated once offline by Inly, rank-ordered, 8-bit).
    static let blueNoise64: [UInt8] = Array(Data(base64Encoded: blueNoiseB64) ?? Data(count: 4096))
    private static let blueNoiseB64 = """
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
""".replacingOccurrences(of: "\n", with: "")

    /// Public grade: one red, capped at #690008, plus the isolated ray and sun-glow exception.
    static let gradeMSL = """
    #define BBSI_RAIN_STAGGER 1
    #define BBSI_GRAIN_PCG 1
    #define BBSI_DEEP_FLIGHT 1
    constant float BBSI_BLOOM = 0.35;
    \(BBSIFilm.msl)
    \(BBSIFilm.meterMSL)
    \(BBSIIBL.commonMSL)
    \(BBSIArch.msl)
    \(BBSIAtmos.commonMSL)
    \(BBSIFigures.msl)
    \(BBSIFlora.msl)
    // Realism pass: the one-red grade is BBSIFilm.filmGrade (hard clamp at #690008). Kept for any older caller.
    static float bbsiGradeCapped(float3 c) { return saturate(max(c.r, max(c.g, c.b))); }
    #define bbsiGrade(c) filmGrade(bbsiGradeCapped(c), 0.0)
    """

    static let msl = #"""
// ---- Public volumetric sky (BBSIVolumetric) ----
struct VU {
    float4 a; // frame, history weight (1 = no history), view steps, light steps
    float4 b; // shaft steps, unused, sub-pixel jitter x, y (0...1)
    float4 c; // GB-33: dolly km, structure, cloud scale, jump (-1 none, 0...1)
    float4 d; // GB-33: exposure, gamma, level seed, motion
    float4 e; // GB-33 360: camera right
    float4 f; // camera up
    float4 g; // camera forward
    float4 h; // camera position km, w = 1 for the 360 view
    float4 x8, x9, x10, x11, x12;   // film, drift, body, Zoey, figure pass (BBSIGPU.filmVU)
    float4 x13; // House of H3r: Zoey's affection, head tilt, head turn, wrongness (BBSIZoeyMind)
    float4 x14; // exposure bias (stops), fog wander x, z (km), rain gust
    float4 x15; // lamps: dark-hold amount, flicker pulse, pulse index; ground reflections (0 full, 0.5 cheap, 1 off)
    float4 x16; // Bloodbook flora: open book direction xyz, bloom 0..1 (BBSIFlora)
    float4 x17; // Bloodbook flora: zoeyLilyBloom, zoeyLilyScale, bookLilyScale, grassEnabled
};

constant float VC_ALT = 1.2;     // Ry: the clouds sit 1.2x higher (base, top and thickness); the noise keeps its shape
constant float VC_BASE = 1.4 * VC_ALT;   // cloud base, km
constant float VC_SIG = 40.0 / VC_ALT;   // extinction per km at density 1 (a 1.2x taller deck keeps its optical depth)
constant float VC_UNDER = 0.7 * VC_ALT;  // how far storm-deck bases rise and sink, km
// Cloud top, km. The tower height scales with the altitude, so the whole layer is 1.2x higher.
static float vcTop(float tower, float coverFar) { return VC_BASE + (2.4 + 4.5 * tower * (0.6 + 0.4 * coverFar)) * VC_ALT; }
constant float BBSI_RAY_GAIN = 0.9;  // ray tone curve (1 - exp(-E^1.5 * gain): the power keeps shafts crisp)
constant float BBSI_RAY_SHAFT = 0.20; // how much sunlit air goes into the ray light
constant float BBSI_RAY_LIGHT = 1.6;  // realism pass: ray light folded into the scene (capped by the grade, never above #690008)

static float vRemap(float x, float a, float b, float c, float d) { return c + (x - a) / (b - a) * (d - c); }

static float3 vHash33(float3 p) {
    p = fract(p * float3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.xxy + p.yxx) * p.zyx);
}

// Tileable Worley (inverted: cell centres bright).
static float vWorley(float3 p, float freq) {
    float3 q = p * freq;
    float3 id = floor(q);
    float3 f = q - id;
    float md = 1.0;
    for (int z = -1; z <= 1; z++)
    for (int y = -1; y <= 1; y++)
    for (int x = -1; x <= 1; x++) {
        float3 o = float3(float(x), float(y), float(z));
        float3 c = id + o;
        float3 w = c - freq * floor(c / freq);
        float3 d = o + vHash33(w) - f;
        md = min(md, dot(d, d));
    }
    return 1.0 - saturate(sqrt(md));
}

// Tileable gradient noise.
static float vGrad(float3 p, float freq) {
    float3 q = p * freq;
    float3 i = floor(q);
    float3 f = q - i;
    float3 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float n[8];
    for (int k = 0; k < 8; k++) {
        float3 o = float3(float(k & 1), float((k >> 1) & 1), float((k >> 2) & 1));
        float3 c = i + o;
        float3 w = c - freq * floor(c / freq);
        float3 g = normalize(vHash33(w) * 2.0 - 1.0 + 1e-4);
        n[k] = dot(g, f - o);
    }
    float x00 = mix(n[0], n[1], u.x), x10 = mix(n[2], n[3], u.x);
    float x01 = mix(n[4], n[5], u.x), x11 = mix(n[6], n[7], u.x);
    return mix(mix(x00, x10, u.y), mix(x01, x11, u.y), u.z);
}

static float vPerlinFbm(float3 p, float freq, int oct) {
    float s = 0.0, a = 1.0, w = 0.0;
    for (int i = 0; i < oct; i++) { s += a * vGrad(p, freq); w += a; freq *= 2.0; a *= 0.5; }
    return saturate(s / w + 0.5);
}

kernel void bbsi_bake_shape(texture3d<float, access::write> out [[texture(0)]], uint3 gid [[thread_position_in_grid]]) {
    uint n = out.get_width();
    if (gid.x >= n || gid.y >= n || gid.z >= n) return;
    float3 p = (float3(gid) + 0.5) / float(n);
    float pf = vPerlinFbm(p, 4.0, 5);
    float w1 = vWorley(p, 4.0), w2 = vWorley(p, 8.0), w3 = vWorley(p, 16.0), w4 = vWorley(p, 32.0);
    float wf = w1 * 0.625 + w2 * 0.25 + w3 * 0.125;
    float pw = saturate(vRemap(pf, wf - 1.0, 1.0, 0.0, 1.0));
    out.write(float4(pw, w2 * 0.625 + w3 * 0.25 + w4 * 0.125, w3 * 0.625 + w4 * 0.25 + vWorley(p, 64.0) * 0.125, w4), gid);
}

kernel void bbsi_bake_detail(texture3d<float, access::write> out [[texture(0)]], uint3 gid [[thread_position_in_grid]]) {
    uint n = out.get_width();
    if (gid.x >= n || gid.y >= n || gid.z >= n) return;
    float3 p = (float3(gid) + 0.5) / float(n);
    float a = vWorley(p, 4.0), b = vWorley(p, 8.0), c = vWorley(p, 16.0), d = vWorley(p, 32.0);
    out.write(float4(a * 0.625 + b * 0.25 + c * 0.125, b * 0.625 + c * 0.25 + d * 0.125, c * 0.75 + d * 0.25, 1.0), gid);
}

static float vHG(float mu, float g) {
    float g2 = g * g;
    return (1.0 - g2) / (12.566371 * pow(max(1.0 + g2 - 2.0 * g * mu, 1e-4), 1.5));
}

// Cloud density at p (km). `full` adds the fine erosion (view rays only).
static float vCloud(float3 p, float cov, float top, float3 wind, float evo,
                    texture3d<float> shape, texture3d<float> detail, sampler s, bool full, float cs) {
    if (p.y <= VC_BASE || p.y >= top) return 0.0;
    float3 q = float3(p.x * cs, p.y / VC_ALT, p.z * cs) + wind;   // GB-33: each dimension has its own cloud size; the layer is stretched in height only (VC_ALT)
    float4 wm = shape.sample(s, float3(q.x * 0.040, 0.37 + evo * 0.07, q.z * 0.040));
    // Storm undersides: the base rises and sinks in cells as cover grows, so a deck has lumps, not a lid.
    float hb = VC_BASE + VC_UNDER * smoothstep(0.55, 0.95, cov) * wm.b;
    float h = (p.y - hb) / (top - hb);
    if (h <= 0.0) return 0.0;
    float weather = wm.r * 0.65 + wm.g * 0.35;
    // Even a storm keeps structure: coverage is capped so the deck never fills in flat.
    float th = 1.0 - (0.22 + clamp(cov, 0.36, 0.74) * 0.62);
    float c = smoothstep(th, th + 0.22, weather);
    if (c <= 0.0) return 0.0;
    // Cumulus profile: rounded base, towers whose height grows with local coverage.
    float localTop = 0.20 + 0.80 * saturate(c * 1.7);
    float prof = smoothstep(0.0, 0.08, h) * (1.0 - smoothstep(localTop * 0.45, localTop, h));
    if (prof <= 0.0) return 0.0;
    float4 sn = shape.sample(s, q * 0.19 + float3(0.0, -evo, evo * 0.3));
    float wf = sn.g * 0.625 + sn.b * 0.25 + sn.a * 0.125;
    float base = vRemap(sn.r, wf - 1.0, 1.0, 0.0, 1.0);
    // Coverage never reaches 1, so every cell keeps billows; it also thins with height (rounded crowns).
    float cc = c * 0.64 * (1.0 - 0.65 * smoothstep(0.25, 1.0, h / localTop));
    base = saturate(vRemap(base * prof, 1.0 - cc, 1.0, 0.0, 1.0));
    if (base <= 0.0 || !full) return base * cc;
    float3 dn = detail.sample(s, q * 1.3 + float3(evo * 2.0, -evo * 3.0, 0.0)).rgb;
    float df = dn.r * 0.625 + dn.g * 0.25 + dn.b * 0.125;
    float m = mix(df, 1.0 - df, saturate(h * 5.0));
    return saturate(vRemap(base, m * 0.45, 1.0, 0.0, 1.0)) * cc;
}

// GB-33: each dimension's horizon. Returns the silhouette height in screen units (< -0.5 = no ground).
static float vStructure(float x, float type, float seed) {
    if (type < 0.5) {   // rolling hills (home)
        return 0.018 + 0.03 * fbm(float2(x * 2.2 + seed, 1.7), 3) + 0.012 * vnoise(float2(x * 14.0, 0.3));
    } else if (type < 1.5) {   // sharp ridges
        float n = fbm(float2(x * 1.6 + seed, 4.1), 4);
        float r = 1.0 - abs(2.0 * fbm(float2(x * 3.1 + seed * 1.3, 7.7), 4) - 1.0);
        return 0.02 + 0.11 * n * n + 0.07 * r * r * r;
    } else if (type < 2.5) {   // monolith spires
        float xs = x * 7.0 + seed * 5.0;
        float cell = floor(xs), f = fract(xs);
        float h = hash21(float2(cell, 1.3));
        float w = 0.10 + 0.22 * hash21(float2(cell, 7.9));
        float spire = step(0.42, h) * (0.06 + 0.34 * h * h) * (1.0 - smoothstep(w * 0.7, w, abs(f - 0.5)));
        spire *= 1.0 - 0.35 * smoothstep(0.2, 0.5, abs(f - 0.5) / max(w, 1e-3));
        return 0.012 + 0.008 * vnoise(float2(x * 18.0, 2.0)) + spire;
    } else if (type < 3.5) {   // open sea
        return 0.004;
    } else if (type < 4.5) {   // flat-topped mesas
        float n = fbm(float2(x * 1.3 + seed, 2.3), 3);
        float m = smoothstep(0.47, 0.53, n) * (0.06 + 0.05 * fbm(float2(x * 0.5 + seed, 9.1), 2));
        return 0.014 + m + 0.006 * vnoise(float2(x * 20.0, 1.1));
    }
    return -1.0;   // void: no ground, the sky goes on below
}

// GB-33 360: the same horizons as vStructure, but on a circle of azimuth (radians), so they wrap seamlessly.
// Frequencies match the old screen mapping (1.7 screen units per radian).
static float vRing(float a, float r, float2 o, int oct) { return fbm(float2(cos(a), sin(a)) * r + o, oct); }
static float vStructure360(float a, float type, float seed) {
    if (type < 0.5) {
        return 0.018 + 0.03 * vRing(a, 3.74, float2(seed, 1.7), 3) + 0.012 * vnoise(float2(cos(a), sin(a)) * 23.8 + float2(0.0, 0.3));
    } else if (type < 1.5) {
        float n = vRing(a, 2.72, float2(seed, 4.1), 4);
        float r = 1.0 - abs(2.0 * vRing(a, 5.27, float2(seed * 1.3, 7.7), 4) - 1.0);
        return 0.02 + 0.11 * n * n + 0.07 * r * r * r;
    } else if (type < 2.5) {
        const float N = 75.0;
        float xs = (a / 6.2831853 + 0.5) * N + floor(seed * 5.0);
        float cell = floor(xs), f = fract(xs);
        float cw = cell - N * floor(cell / N);
        float h = hash21(float2(cw, 1.3));
        float w = 0.10 + 0.22 * hash21(float2(cw, 7.9));
        float spire = step(0.42, h) * (0.06 + 0.34 * h * h) * (1.0 - smoothstep(w * 0.7, w, abs(f - 0.5)));
        spire *= 1.0 - 0.35 * smoothstep(0.2, 0.5, abs(f - 0.5) / max(w, 1e-3));
        return 0.012 + 0.008 * vnoise(float2(cos(a), sin(a)) * 30.6 + float2(0.0, 2.0)) + spire;
    } else if (type < 3.5) {
        return 0.004;
    } else if (type < 4.5) {
        float n = vRing(a, 2.21, float2(seed, 2.3), 3);
        float m = smoothstep(0.47, 0.53, n) * (0.06 + 0.05 * vRing(a, 0.85, float2(seed, 9.1), 2));
        return 0.014 + m + 0.006 * vnoise(float2(cos(a), sin(a)) * 34.0 + float2(0.0, 1.1));
    }
    return -1.0;
}

// ---- Realism step 2: light on surfaces (one hue, luminance) ----
// Sky radiance in a direction: the same single-scattering model as the sky above, for image-based light.
static float vSkyRad(float3 r, float3 sd, float sunI, float haze, float rain, bool v360) {
    float up = max(r.y, 0.0);
    float airm = 1.0 / (up + 0.045);
    float mu = dot(r, sd);
    float optM = 0.03 + 0.05 * haze + 0.03 * rain;
    float s = sunI * 0.0596831 * (1.0 + mu * mu) * 0.20 * (1.0 - exp(-airm * 0.09)) + sunI * vHG(mu, 0.86) * 0.10 * (1.0 - exp(-airm * optM));
    s += 0.004 + 0.07 * exp(-up * 7.0);
    if (v360) s += 0.006 + 0.02 * exp(-abs(r.y) * 3.0);
    return s;
}
// The live sky in a reflected direction: last frame's clouds (and their flash), re-projected through the camera.
// `ok` is 0 off screen or where the history holds a surface rather than sky.
static float vSkyFrame(float3 r, constant VU& v, float aspect, float lens, float2 spF, texture2d<float> hist, sampler cs, thread float &ok) {
    float2 uv;
    ok = 0.0;
    if (v.h.w > 0.5) {
        float z = dot(r, v.g.xyz);
        if (z < 0.05) return 0.0;
        float2 sc = float2(dot(r, v.e.xyz), dot(r, v.f.xyz)) / z * 1.7 * lens;
        uv = float2(sc.x / (aspect * 2.0) + 0.5, 0.5 - sc.y * 0.5);
    } else {
        if (r.z < 0.05) return 0.0;
        float2 sp = spF + (r.xy / r.z * 1.7 - spF) * lens;
        uv = float2(sp.x / (aspect * 2.0) + 0.5, HORIZON - sp.y * 0.5);
    }
    float2 e = min(uv, 1.0 - uv);
    if (min(e.x, e.y) <= 0.0) return 0.0;
    float4 hs = hist.sample(cs, uv);
    if (!all(isfinite(hs)) || hs.a < 15.0) return 0.0;
    ok = saturate(min(e.x, e.y) * 10.0);
    return hs.r / 0.8;
}
struct VSurfCtx { float3 boltL; float flash; float3 sd; float sunI; float haze; float rain; float dark; bool v360; uint seed; float3 cam; bool shadows; };
// Physically based shading, luminance only: Lambert + GGX (Smith-Schlick G, Schlick F), the sky as image-based
// light, the lightning strike as a point light with hard shadows from the forms, the moon/sun through the clouds.
static float vSurf(float3 p, float3 n, float3 V, float albedo, float rough, float F0, float ao, float sunSh, float envSpec, VSurfCtx s,
                   texturecube<float> irrC, bool ibl) {
    float NdV = saturate(dot(n, V)) + 1e-3;
    float a = max(rough * rough, 0.002);
    float k = a * 0.5;
    float Fv = F0 + (1.0 - F0) * pow(1.0 - NdV, 5.0);
    // Diffuse sky light without the 360 view's display lift (that lift is for the sky you look at, not light).
    // Sky IBL (BBSIIBL): the irradiance cube is the storm you see, convolved (its flash-lit cells included).
    float L;
    if (ibl) {
        L = albedo * iblIrr(irrC, n) * ao * (1.0 - Fv);
        L += albedo * s.flash * 0.18 * saturate(0.40 + 0.60 * n.y) * ao;   // the rest of the deck (outside the cube's view)
    } else {
        float skyD = vSkyRad(normalize(n + float3(0.0, 1.2, 0.0)), s.sd, s.sunI, s.haze, s.rain, false) * (1.0 - 0.55 * s.dark);
        L = albedo * skyD * (0.25 + 0.75 * saturate(0.5 + 0.5 * n.y)) * ao * (1.0 - Fv);
        L += albedo * s.flash * 0.55 * saturate(0.40 + 0.60 * n.y) * ao;   // the whole cloud deck lights up in a flash
    }
    L += Fv * envSpec * ao;
    float3 lv = s.boltL - p;
    float dl = length(lv);
    float3 l = lv / max(dl, 1e-4);
    float NdL = dot(n, l);
    if (s.flash > 0.001 && NdL > 0.0) {
        float vis = (s.shadows && archOccluded(p + n * 0.003, l, dl, s.seed, s.cam)) ? 0.0 : 1.0;
        float I = s.flash * 70.0 / (dl * dl + 0.8) * vis;
        float3 h = normalize(l + V);
        float NdH = saturate(dot(n, h));
        float F = F0 + (1.0 - F0) * pow(1.0 - saturate(dot(h, V)), 5.0);
        float G = (NdL / (NdL * (1.0 - k) + k)) * (NdV / (NdV * (1.0 - k) + k));
        float a2 = a * a, dd = NdH * NdH * (a2 - 1.0) + 1.0;
        float spec = a2 / (3.14159265 * dd * dd) * G * F / (4.0 * NdL * NdV);
        L += I * NdL * ((1.0 - F) * albedo + min(spec, 40.0) * 3.14159265 * 0.25);
    }
    float NdS = dot(n, s.sd);
    if (NdS > 0.0 && s.sunI * sunSh > 0.02) {
        // Moon/sun shadows from the forms only where that light is strong enough to show them.
        float vis = (s.shadows && s.sunI * sunSh > 0.15 && archOccluded(p + n * 0.003, s.sd, 30.0, s.seed, s.cam)) ? 0.0 : 1.0;
        float3 h = normalize(s.sd + V);
        float a2 = a * a, NdH = saturate(dot(n, h)), dd = NdH * NdH * (a2 - 1.0) + 1.0;
        float spec = a2 / (3.14159265 * dd * dd) * Fv * 0.25 / max(NdS * NdV, 0.05);
        L += s.sunI * 0.9 * sunSh * vis * NdS * (albedo + min(spec, 20.0) * 0.5);
    }
    return L;
}

fragment float4 bbsi_scene_vol(VOut in [[stage_in]], constant U& u [[buffer(0)]], constant VU& v [[buffer(1)]],
                               texture2d<float> hist [[texture(0)]], texture3d<float> shape [[texture(1)]],
                               texture3d<float> detail [[texture(2)]], texture2d<float> blue [[texture(3)]],
                               texturecube<float> envC [[texture(4)]], texturecube<float> irrC [[texture(5)]]) {
    constexpr sampler rs(filter::linear, address::repeat);
    bool ibl = v.b.y > 0.5;   // the sky IBL cubes were baked this frame (BBSIIBL)
    constexpr sampler cs(filter::linear, address::clamp_to_edge);
    float2 res = u.resTime.xy;
    float t = u.resTime.z;
    float aspect = res.x / res.y;
    float2 uv = in.uv + (v.b.zw - 0.5) / res;
    float2 sp = float2((uv.x - 0.5) * aspect * 2.0, (HORIZON - uv.y) * 2.0);
    // GB-33: the Deeper zoom is rendered here, fresh, around the living-art focus: never a magnified old frame.
    float lens = max(u.living.x, 1.0);
    float2 fo = float2(u.living3.x > 0.001 ? u.living3.x : 0.5, u.living2.w > 0.01 ? u.living2.w : 0.40);
    float2 spF = float2((fo.x - 0.5) * aspect * 2.0, (HORIZON - fo.y) * 2.0);
    sp = spF + (sp - spF) / lens;
    float cscale = max(v.c.z, 0.25);
    float dolly = v.c.x;
    float structure = v.c.y;
    // GB-33 360: the phone is a window. The ray turns with the camera basis (yaw, pitch, roll from the gyro or a
    // drag); `sp` becomes the world azimuth and elevation, so the horizon wraps all the way round with no seam.
    bool v360 = v.h.w > 0.5;
    float2 spS = sp;   // screen-space coords for the jump's fog wall
    float3 rd, ro;
    float2 spMark = sp;
    if (v360) {
        float2 sc = float2((uv.x - 0.5) * aspect * 2.0, (0.5 - uv.y) * 2.0) / lens;
        rd = normalize(v.e.xyz * sc.x + v.f.xyz * sc.y + v.g.xyz * 1.7);
        ro = v.h.xyz;
        spS = sc; spF = float2(0.0);
        sp = float2(atan2(rd.x, rd.z) * 1.7, rd.y / max(length(rd.xz), 1e-4) * 1.7);
        spMark = rd.z > 0.2 ? rd.xy / rd.z * 1.7 : float2(0.0, -9.0);
    } else {
        rd = normalize(float3(sp.x, sp.y, 1.7));
        ro = float3(0.0, 0.25, dolly);   // flying forward into the sky; reset at each dimension
    }
    uint2 bpx = uint2(in.pos.xy) & 63u;
    float bn = fract(blue.read(bpx).r + v.a.x * 0.61803398875);

    float dayness = u.sun.w;
    // GB-33 360: deep levels must stay luminous. A storm keeps its structure but never sinks into murk.
    float dark = v360 ? min(u.cover.w, 0.30) : u.cover.w;
    float haze = u.air.y;
    float tower = u.cover.z;
    float flash = u.bolt.z;
    float2 sunSP = float2((u.sun.x - 0.5) * aspect * 2.0, (HORIZON - u.sun.y) * 2.0);
    float3 sd = normalize(float3(sunSP.x, max(sunSP.y, 0.03), 1.7));
    float sunI = mix(0.30, 1.0, dayness) * (1.0 - 0.55 * dark);
    float mu = dot(rd, sd);

    // Ground and the far hills.
    // The horizon grows as you fly toward it (bounded: it eases to 1.5x over a dimension).
    float grow = 1.0 + 0.5 * (1.0 - exp(-dolly / 30.0));
    float hill = (v360 ? vStructure360(sp.x / 1.7, structure, u.misc.x) : vStructure(sp.x / grow, structure, u.misc.x)) * mix(1.0, grow, 0.6);
    bool ground = sp.y < hill;
    bool voidW = structure > 4.5;
    bool sea = structure > 2.5 && structure < 3.5;

    // Atmosphere: Rayleigh + Mie single scattering (luminance; the public palette is one hue).
    float up = voidW ? abs(rd.y) : max(rd.y, 0.0);
    float airm = 1.0 / (up + 0.045);
    float optM = 0.03 + 0.05 * haze + 0.03 * u.air.x;
    float mieGlow = sunI * vHG(mu, 0.86) * 0.10 * (1.0 - exp(-airm * optM));
    float skyL = sunI * 0.0596831 * (1.0 + mu * mu) * 0.20 * (1.0 - exp(-airm * 0.09)) + mieGlow;
    float sunDisk = sunI * 3.0 * smoothstep(0.99955, 0.99988, mu) * (1.0 - 0.7 * dark);
    // Ray-exception light (god rays + sun glow), kept apart from `col` all the way to the alpha output.
    // The glow is the tight forward core of the Mie lobe; the broad halo stays in the capped sky.
    float glowE = ground ? 0.0 : sunI * vHG(mu, 0.97) * 0.006 * (0.25 + 1.0 - exp(-airm * optM)) + sunDisk;
    // The BLOODBOOK horizon always glows a little, so storm towers still read as silhouettes.
    skyL += 0.004 + 0.07 * exp(-up * 7.0);
    // GB-33 360: with the whole world around you, the sky away from the sun must not sink to black.
    // Realism pass: a third of the old lift; the auto-exposure now keeps a dark sky readable without the haze.
    if (v360) skyL += 0.006 + 0.02 * exp(-abs(rd.y) * 3.0);
    float reveal = u.look.z;
    if (reveal > 0.001) {
        float2 mp = (spMark - float2(0.0, 0.95)) / 0.9 * float2(1.0, -1.0) + 0.5;
        float md = min(segDist(mp, float2(0.5, 0.0), float2(0.5, 1.0)), segDist(mp, float2(0.0, 1.0), float2(1.0, 0.0)));
        float soft = 0.5 + 0.5 * vnoise(mp * 9.0 + u.misc.xy);
        skyL += exp(-md * 7.0) * reveal * 0.10 * soft * soft;
    }

    float stormK = smoothstep(0.35, 0.80, dark);   // storm-only shading weight
    float top = vcTop(tower, u.cover.y);
    float3 wind = float3(u.windv.x, 0.0, u.windv.y) * 0.45 * u.misc.z + float3(u.misc.x * 1.7, 0.0, u.misc.y * 1.7);
    float evo = t * (u.windv.w > 0.5 ? 0.003 : 0.011);
    float3 bolt = v360 ? float3(u.bolt.x + ro.x, VC_BASE + 1.2 * VC_ALT, u.bolt.y + ro.z) : float3(u.bolt.x, VC_BASE + 1.2 * VC_ALT, u.bolt.y + dolly);
    // Realism pass: the strike's light source sits inside the nearer storm cells (the sim's strike spot, pulled to
    // about half the distance), so a flash lights the clouds you are looking at from within, like the reference.
    float3 boltL = v360 ? float3(u.bolt.x * 0.6 + ro.x, VC_BASE + 0.9 * VC_ALT, u.bolt.y * 0.42 + ro.z)
                        : float3(u.bolt.x * 0.6, VC_BASE + 0.9 * VC_ALT, u.bolt.y * 0.42 + dolly);

    float L = 0.0, T = 1.0, tHit = 1e5;
    int steps = int(v.a.z);
    int lsteps = int(v.a.w);
    if (!ground && rd.y > 0.012) {
        float t0 = (VC_BASE - ro.y) / rd.y;
        float t1 = min((top - ro.y) / rd.y, t0 + 10.0 * VC_ALT);
        if (t0 < 80.0 * VC_ALT) {
            float dt = (t1 - t0) / float(steps);
            float tt = t0 + dt * bn;
            for (int i = 0; i < 64; i++) {
                if (i >= steps || T < 0.02) break;
                float3 p = ro + rd * tt;
                float covL = mix(u.cover.x, u.cover.y, smoothstep(3.0, 30.0, tt));
                float d = vCloud(p, covL, top, wind, evo, shape, detail, rs, true, cscale);
                if (d > 0.002) {
                    tHit = min(tHit, tt);
                    float od = 0.0, ls = 0.12 * VC_ALT;
                    float3 lp = p;
                    for (int j = 0; j < 6; j++) {
                        if (j >= lsteps) break;
                        lp += sd * ls;
                        od += vCloud(lp, covL, top, wind, evo, shape, detail, rs, false, cscale) * ls;
                        ls *= 1.9;
                    }
                    float ods = od * VC_SIG;
                    float ms = 0.0, a = 1.0, b = 1.0, cg = 1.0;
                    for (int k = 0; k < 3; k++) {
                        float ph = mix(vHG(mu, 0.80 * cg), vHG(mu, -0.25 * cg), 0.30);
                        ms += a * exp(-ods * b) * ph;
                        a *= 0.5; b *= 0.6; cg *= 0.5;
                    }
                    float powder = 1.0 - exp(-ods * 2.0 - d * 0.8);
                    float h = saturate((p.y - VC_BASE) / (top - VC_BASE));
                    // Light from above through the deck: thin spots overhead glow, thick cells stay dark.
                    float odUp = vCloud(p + float3(0.0, 0.45, 0.0), covL, top, wind, evo, shape, detail, rs, false, cscale) * 0.45
                               + vCloud(p + float3(0.0, 1.30, 0.0), covL, top, wind, evo, shape, detail, rs, false, cscale) * 0.85;
                    float topLight = exp(-odUp * VC_SIG * 0.02);
                    float S = sunI * ms * 7.0 * mix(1.0, 2.0 * powder, 0.5)
                            + (0.05 + sunI * 0.30) * (0.45 + 0.55 * h) * (0.30 + 0.70 * exp(-ods * 0.03))
                            + sunI * 0.55 * exp(-ods * 0.03) * (1.0 - h * 0.5);  // deep diffuse light: thin spots in a deck glow
                    // Storms: thick cells go dark and thin spots overhead glow, so the deck has structure, not a lid.
                    float tl2 = topLight * topLight;
                    float tl8 = tl2 * tl2 * tl2 * tl2;
                    S = mix(S, S * 0.2 + (0.010 + 40.0 * sunI * tl8) * (1.0 - 0.4 * h), stormK);
                    // Realism pass: lightning lights the cloud from inside (after the storm darkening, so a storm's
                    // own flash is not crushed): a bright core falling off through the cell, self-shadowed by the
                    // cloud between the sample and the bolt (one cheap tap), so lumps facing the bolt glow and the
                    // far sides stay dark. The flash envelope and its caps are unchanged (BBSILook.flash).
                    if (flash > 0.001) {
                        float3 tb = boltL - p;
                        float db = length(tb);
                        float odB = vCloud(p + tb / max(db, 1e-3) * min(0.35, db * 0.5), covL, top, wind, evo, shape, detail, rs, false, cscale);
                        S += flash * 14.0 * exp(-db / 4.5) / (1.0 + db * db * 0.05) * exp(-odB * VC_SIG * 0.10);
                    }
                    float sig = d * VC_SIG;
                    float ext = exp(-sig * dt);
                    L += T * S * (1.0 - ext);
                    T *= ext;
                }
                tt += dt;
            }
            if (tHit < 1e4) {
                // Aerial perspective: distant clouds sink into the sky glow.
                // The raised deck is 1.2x farther along each ray: the aerial perspective follows, so it fades as it did.
                float fogT = exp(-tHit * (0.020 + 0.025 * haze + 0.02 * u.air.x) / VC_ALT);
                L = L * fogT + (1.0 - T) * skyL * (1.0 - fogT);
            }
        }
    }
    float col = skyL * T + L;
    float3 colRGB = float3(col);

    // Realism step 2: the forms (exact, through the grid) and the wet plain.
    uint aseed = archSeedA(v.d.z, v.x13.x);
    VSurfCtx sx;
    sx.boltL = boltL; sx.flash = flash; sx.sd = sd; sx.sunI = sunI; sx.haze = haze; sx.rain = u.air.x;
    sx.dark = dark; sx.v360 = v360; sx.seed = aseed; sx.cam = ro; sx.shadows = true;
    VSurfCtx sxR = sx; sxR.shadows = false;   // surfaces seen in a reflection: no shadow rays
    float tPlane = rd.y < -1e-4 ? -ro.y / rd.y : 1e5;
    ArchHit ah = archTrace(ro, rd, voidW ? -1.0 : min(tPlane, ARCH_CELL * float(ARCH_CELLS)), aseed, ro);
    bool archHit = ah.t < 1e4;
    float fogK = 0.020 + 0.025 * haze + 0.02 * u.air.x;

    float tEnd = min(tHit, 26.0);
    if (ground) {
        float gd = rd.y < -0.002 ? min(-ro.y / rd.y, 7.0) : 7.0;
        tEnd = min(tEnd, gd);
        float3 gp = ro + rd * gd;
        float3 cp = gp + sd * ((VC_BASE + 0.5 - gp.y) / max(sd.y, 0.05));
        float sh = exp(-vCloud(cp, u.cover.x, top, wind, evo, shape, detail, rs, false, cscale) * VC_SIG * 0.6);
        float wet = saturate(u.air.x * 1.2 + haze * 0.4);
        // Far hills (the silhouette above the plane's horizon): dark meadow-moss silhouette when grass is active.
        col = 0.002 + sunI * 0.012 * sh + skyL * 0.04 * wet;
        colRGB = (v.x17.w > 0.5 && !sea) ? col * float3(0.56, 1.0, 0.42) : float3(col);
        if (!sea && rd.y < -0.002 && v.x17.w > 0.5) {
            // Bloodbook world flora (BBSIFlora): realistic green meadow grass + #690008 red spider lilies
            // blooming organically around books and more prevalently whenever Zoey is around.
            float gdx = min(tPlane, 60.0);
            float3 wp = ro + rd * gdx;
            float grl = v.x15.w;
            float lampG;
            float ao = archGroundLit(wp, aseed, ro, v.x15, lampG);
            float3 cp2 = wp + sd * ((VC_BASE + 0.5 - wp.y) / max(sd.y, 0.05));
            float sh2 = exp(-vCloud(cp2, u.cover.x, top, wind, evo, shape, detail, rs, false, cscale) * VC_SIG * 0.6);
            float3 grassRGB = floraGrassGround(wp, ro, rd, gdx, t, u.windv.z, u.air.w, u.air.x, u.windv.w,
                                               aseed, grl, sd, sunI, sh2, skyL, ao, lampG,
                                               boltL, flash, haze, v360, envC, irrC, ibl);
            float3 floraRGB = floraMeadowLilies(grassRGB, wp, ro, rd, gdx, t, u.windv.z, u.air.w, u.windv.w,
                                                aseed, v.x16, v.x11, v.x17, sd, sunI, sh2, skyL, flash, irrC, ibl);
            float gf = exp(-gdx * fogK);
            colRGB = floraRGB * gf + float3(skyL) * (1.0 - gf);
            gd = gdx;
            tEnd = min(tHit, min(gdx, 26.0));
        } else if (!sea && rd.y < -0.002) {
            // Realism step 2: the wet plain. Dark stone with sheets of standing water; the water mirrors the real
            // forms (traced) and the actual clouds and flash (last frame, re-projected); wind ruffles it.
            float gdx = min(tPlane, 60.0);
            float3 wp = ro + rd * gdx;
            float wetK = saturate(0.45 + u.air.x * 1.2 + haze * 0.3);
            float2 pq = wp.xz + float2(float(aseed % 97u) * 0.37, 3.1);
            float puddle = smoothstep(0.44, 0.62, fbm(pq * 0.55, 4)) * wetK;
            // Patchy wet: the stone between the puddles is damp in streaks and patches (a second, finer field), so
            // the sheen breaks up instead of lying flat. `pm` is how mirror-like this spot is.
            float damp = smoothstep(0.38, 0.72, fbm(pq * 2.3 + float2(9.1, 4.7), 3)) * wetK;
            float pm = max(puddle, 0.55 * damp);
            float gdet = 0.7 + 0.6 * fbm(wp.xz * 6.0, 3);
            float fade = exp(-gdx / 5.0);
            float2 rp = wp.xz * 7.0 + float2(t * 0.05, -t * 0.03) * (1.0 - u.windv.w);
            float2 grad = float2(vnoise(rp + float2(0.05, 0.0)) - vnoise(rp - float2(0.05, 0.0)),
                                 vnoise(rp + float2(0.0, 0.05)) - vnoise(rp - float2(0.0, 0.05))) * 10.0;
            // Photoreal pass: rain splashes. Each small cell takes a drop at its own time; a ring spreads and fades.
            if (u.air.x > 0.05 && gdx < 9.0) {
                float2 sp = wp.xz * 9.0;
                float2 ci = floor(sp), cf = fract(sp) - 0.5;
                float hR = hash21(ci + float2(17.0, float(aseed % 31u)));
                float ph = fract(t * (1.1 + 0.9 * hR) + hR * 7.3);
                float2 off = float2(hash21(ci + 3.1), hash21(ci + 9.7)) - 0.5;
                float2 dq = cf - off * 0.6;
                float rr2 = length(dq);
                float ring = sin(clamp((rr2 - ph * 0.45) * 60.0, -3.14159, 3.14159)) * (1.0 - ph) * step(hR, u.air.x * 1.4);
                grad += dq / max(rr2, 1e-3) * ring * 0.9 * (1.0 - u.windv.w);
            }
            float amp = (0.010 + 0.025 * u.air.x) * fade + 0.05 * (1.0 - pm) * fade;
            float3 n = normalize(float3(grad.x * amp, 1.0, grad.y * amp));
            float3 V = -rd;
            // Roughness varies across the plain: still water is a mirror, damp stone a blur, dry stone matte.
            float rv = vnoise(wp.xz * 11.0 + 5.3);
            float rough = mix(0.46, 0.04, pm) * (0.75 + 0.5 * rv);
            float albedo = mix(0.09 * gdet, 0.02, pm);
            float F0 = mix(0.04, 0.02, pm);
            // Ground reflections (Ry): the water mirrors the forms, their lights, the clouds and the flash. `grl` is
            // 0 full, 0.5 cheap (no traced forms, no glossy blur: the lowest perf tier) and 1 off (DEBUG A/B).
            float grl = v.x15.w;
            // Glossy blur without extra rays: one stochastic direction per pixel, stretched along the view (wet
            // stone smears a light into a streak toward you); the frame history resolves the blur over a few frames.
            float3 r = reflect(rd, n);
            if (grl < 0.25 && rough > 0.07) {
                float2 jn = float2(fract(bn * 7.13 + hash21(in.pos.xy * 0.37)), fract(bn * 3.71 + hash21(in.pos.yx * 0.53))) - 0.5;
                float3 vh = normalize(float3(rd.x, 0.0, rd.z) + float3(1e-4, 0.0, 0.0));
                r = normalize(r + (vh * jn.x * 2.4 + float3(0.0, jn.y * 0.8, 0.0) + cross(vh, float3(0.0, 1.0, 0.0)) * jn.x * 0.3) * rough * rough * 3.2);
                r.y = max(r.y, 0.01);
            }
            float okR;
            float skyR = vSkyRad(r, sd, sunI, haze, u.air.x, v360);
            float frameR = vSkyFrame(r, v, aspect, lens, spF, hist, cs, okR);
            float skyP = ibl ? iblSpec(envC, r, rough) : skyR;   // pre-filtered sky for this roughness
            float env = mix(skyP, frameR, okR * (1.0 - rough));
            env = mix(env, ibl ? skyP : skyR * 0.8, saturate(rough * 1.6));
            float mirrorK = grl > 0.75 ? 0.0 : saturate(1.35 - rough * 2.6) * saturate(0.25 + pm);   // how much of the mirror image shows
            if (grl < 0.25 && mirrorK > 0.01) {
                ArchHit rh = archTrace(wp + float3(0.0, 0.0005, 0.0), r, 30.0, aseed, ro, ARCH_CELLS / 2);
                if (rh.t < 1e4) {
                    float rc = vSurf(rh.p, rh.n, -r, 0.22, 0.6, 0.04, 0.8, 1.0, (ibl ? iblSpec(envC, reflect(r, rh.n), 0.6) : skyR) * 0.5, sxR, irrC, ibl);
                    rc += archLamp(rh, aseed, v.x15, t);   // the forms' lights in the water
                    float rf = exp(-rh.t * fogK);
                    env = mix(env, rc * rf + skyR * (1.0 - rf), mirrorK * (1.0 - rough * 0.8));
                }
            } else if (grl > 0.25) {
                env = mix(env, skyR * 0.8, 0.5);   // off or cheap: only the sky's own glow, as before
            }
            float lampG;
            float ao = archGroundLit(wp, aseed, ro, v.x15, lampG);
            float3 cp2 = wp + sd * ((VC_BASE + 0.5 - wp.y) / max(sd.y, 0.05));
            float sh2 = exp(-vCloud(cp2, u.cover.x, top, wind, evo, shape, detail, rs, false, cscale) * VC_SIG * 0.6);
            float gl = vSurf(wp, n, V, albedo, rough, F0, ao, sh2, env, sx, irrC, ibl);
            gl += lampG * mix(0.35, 1.0, pm) * (grl > 0.75 ? 0.0 : 1.0);   // the lamps' light pooled on wet stone
            float gf = exp(-gdx * fogK);
            col = gl * gf + skyL * (1.0 - gf);
            colRGB = float3(col);
            gd = gdx;
            tEnd = min(tHit, min(gdx, 26.0));
        }
        if (sea) {
            // Open sea: it mirrors the real clouds and flash (last frame, re-projected) through the ripples, with
            // a glitter path under the sun. Fresnel: near-clear looking down, a mirror toward the horizon.
            float rip = vnoise(float2(gp.x * 3.0, gp.z * 0.6 - t * 0.4)) * 0.6 + vnoise(float2(gp.x * 9.0 + t * 0.2, gp.z * 2.0)) * 0.4;
            float3 rr = reflect(rd, normalize(float3((rip - 0.5) * 0.08, 1.0, 0.0)));
            float fr = 0.25 + 0.75 * pow(1.0 - saturate(-rd.y), 5.0);
            float grlS = v.x15.w;
            float okS = 0.0;
            float envS = vSkyRad(rr, sd, sunI, haze, u.air.x, v360);
            if (grlS < 0.75) {
                float frS = vSkyFrame(rr, v, aspect, lens, spF, hist, cs, okS);
                envS = mix(ibl ? iblSpec(envC, rr, 0.10) : envS, frS, okS * (grlS < 0.25 ? 0.9 : 0.0));
                col = (skyL * 0.30 + envS * (0.10 + 0.90 * fr)) * sh;
            } else {
                col = skyL * (0.30 + 0.45 * fr) * sh;
            }
            col += sunI * 0.9 * pow(saturate(dot(rr, sd)), 60.0) * sh;
            colRGB = float3(col);
        }
        if (sea || rd.y >= -0.002) colRGB += float3(flash * 0.05 * wet);
    }
    if (archHit) {
        // A form: wet concrete. Rain streaks run down the faces (wetter, darker, glossier), the base sits in AO.
        float cs2 = cos(ah.yaw), sn2 = sin(ah.yaw);
        float3 o = ah.p - float3(ah.c.x, 0.0, ah.c.y);
        float3 lp = float3(cs2 * o.x + sn2 * o.z, o.y, -sn2 * o.x + cs2 * o.z);
        float side = abs(ah.n.y) < 0.5 ? 1.0 : 0.0;
        float fu = side * (lp.x + lp.z) + (1.0 - side) * lp.x;
        float fv = side * lp.y + (1.0 - side) * lp.z;
        float tex = 0.75 + 0.5 * fbm(float2(fu, fv) * 9.0 + float2(ah.c.x, ah.c.y), 4);
        float streak = side * smoothstep(0.55, 0.85, vnoise(float2(fu * 38.0, fv * 1.5 + ah.c.x))) * saturate(0.4 + u.air.x * 1.5);
        float seam = side * (1.0 - smoothstep(0.0, 0.004, abs(fract(lp.y / 0.06) - 0.5) * 0.06 - 0.028));
        // Photoreal pass: worn edges (lighter, rougher where corners have chipped), pitted micro-relief (normal
        // from the texture's slope), and wet darkening that follows the rain (water soaks the porous face).
        float2 eD = float2(ah.hf.x - abs(lp.x), ah.hf.y - abs(lp.z));
        float eY = ah.h - lp.y;
        float edgeD = side > 0.5 ? min(min(eD.x, eD.y), eY) : min(eD.x, eD.y);
        float wear = (1.0 - smoothstep(0.0, 0.012, edgeD)) * (0.55 + 0.45 * vnoise(float2(fu, fv) * 140.0));
        float wetC = saturate(0.25 + u.air.x * 1.4 + 0.5 * streak) * (1.0 - 0.6 * wear);
        float albedo = 0.24 * tex * (1.0 - 0.35 * streak) * (1.0 - 0.25 * seam) * mix(1.0, 0.62, wetC) * (1.0 + 0.45 * wear);
        float rough = mix(0.62, 0.22, streak) * mix(1.0, 0.75, saturate(u.air.x * 1.5));
        rough = mix(rough, 0.85, wear);
        float2 tq = float2(fu, fv) * 26.0 + float2(ah.c.x, ah.c.y);
        float2 tg = float2(vnoise(tq + float2(0.07, 0.0)) - vnoise(tq - float2(0.07, 0.0)),
                           vnoise(tq + float2(0.0, 0.07)) - vnoise(tq - float2(0.0, 0.07))) * (0.10 * (1.0 - 0.5 * wetC));
        float3 tU = side > 0.5 ? normalize(cross(float3(0.0, 1.0, 0.0), ah.n)) : float3(cs2, 0.0, sn2);
        float3 tV = normalize(cross(ah.n, tU));
        ah.n = normalize(ah.n + tU * tg.x + tV * tg.y);
        float ao = 0.45 + 0.55 * smoothstep(0.0, 0.03 + 0.12 * ah.h, ah.p.y);
        float3 r = reflect(rd, ah.n);
        float okR;
        float skyR = vSkyRad(r, sd, sunI, haze, u.air.x, v360);
        float frameR = vSkyFrame(r, v, aspect, lens, spF, hist, cs, okR);
        float skyP = ibl ? iblSpec(envC, r, rough) : skyR;
        float env = mix(mix(skyP, frameR, okR * (1.0 - rough)), ibl ? skyP : skyR * 0.8, saturate(rough * 1.4));
        float3 cp3 = ah.p + sd * ((VC_BASE + 0.5 - ah.p.y) / max(sd.y, 0.05));
        float sh3 = exp(-vCloud(cp3, u.cover.x, top, wind, evo, shape, detail, rs, false, cscale) * VC_SIG * 0.6);
        float al = vSurf(ah.p, ah.n, -rd, albedo, rough, 0.04, ao, sh3, env, sx, irrC, ibl);
        al += archLamp(ah, aseed, v.x15, t);   // a lit slit on a long face
        float af = exp(-ah.t * fogK);
        al = al * af + skyL * (1.0 - af);
        col = tHit < ah.t ? L + T * al : al;
        colRGB = float3(col);
        tEnd = min(tEnd, ah.t);
    }

    // Volumetric light shafts: each air sample asks how much cloud lies between it and the sun,
    // so the clouds cast shadow volumes and the light shows through the gaps.
    int ns = int(v.b.x);
    float fogD = (0.014 + 0.020 * haze + 0.02 * u.air.x) * (0.45 + 0.55 * u.air.z);
    float ds = tEnd / float(max(ns, 1));
    float tt2 = ds * fract(bn + 0.5);
    float mieS = vHG(mu, 0.70) + 0.06;
    float mieR = vHG(mu, 0.86);   // rays: a tighter lobe, so they fan from the sun instead of washing the sky
    // Shafts read strongest with a low sun (golden hour); a high sun keeps the air clearer.
    float shaftK = 12.0 * mix(1.0, 0.35, smoothstep(0.25, 0.75, u.sun.z));
    float shaftL = 0.0, shaftE = 0.0, Tair = 1.0;
    float hA = VC_BASE + 0.12 * (top - VC_BASE), hB = VC_BASE + 0.40 * (top - VC_BASE);
    for (int i = 0; i < 16; i++) {
        if (i >= ns) break;
        float3 q = ro + rd * tt2;
        float dens = fogD * exp(-max(q.y, 0.0) / 3.0);
        float shadow = 1.0;
        if (q.y < top) {
            // Two taps toward the sun: through the cloud layer from below, or a short way along it from inside.
            float3 c1 = q.y < hA ? q + sd * ((hA - q.y) / sd.y) : q + sd * 0.35;
            float3 c2 = q.y < hB ? q + sd * ((hB - q.y) / sd.y) : q + sd * 1.4;
            float covL = mix(u.cover.x, u.cover.y, smoothstep(3.0, 30.0, length(c1.xz)));
            float occ = vCloud(c1, covL, top, wind, evo, shape, detail, rs, false, cscale)
                      + vCloud(c2, covL, top, wind, evo, shape, detail, rs, false, cscale);
            shadow = exp(-occ * VC_SIG * 0.55);
        }
        shaftE += Tair * dens * ds * shadow * sunI * mieR * shaftK * BBSI_RAY_SHAFT * exp(-tt2 / 9.0);  // near sunlit air: the exception
        shaftL += Tair * dens * ds * (shadow * sunI * mieS * shaftK * 0.25 + 0.01);  // a soft capped base under it
        Tair *= exp(-dens * ds);
        tt2 += ds;
    }
    colRGB = colRGB * Tair + float3(shaftL);
    colRGB *= 0.88 + 0.12 * u.look.w;
    if (v360) colRGB = colRGB * 1.3 + float3(0.012 * (0.4 + 0.6 * T));   // brighter, clearer deep worlds
    // Rays and glow are bright at golden hour and dim at night (the moon gets a faint trace).
    // Over an opaque cloud the exception fades, so cloud bodies stay capped and rays read in gaps and below.
    float E = (glowE * T * Tair + shaftE * (0.40 + 0.60 * T)) * mix(0.15, 1.0, dayness) * (0.88 + 0.12 * u.look.w);
    // GB-33 dimension jump: the camera rushes into a fog wall (peaks at the swap, so it hides it) and out the
    // other side. Billows stream out from the focus, drawn fresh every frame; the ray exception fades inside it.
    if (v.c.w >= 0.0) {
        float jw = 1.0 - abs(2.0 * v.c.w - 1.0);
        jw = smoothstep(0.0, 1.0, jw);
        float2 dq = spS - spF;
        float rq = length(dq);
        float2 fq = dq / max(rq, 1e-3) * (1.0 / (rq + 0.25)) * 1.6 - normalize(dq + 1e-4) * v.c.w * 9.0;
        float bill = fbm(fq + float2(3.1, 7.3) + t * 0.05, 3);
        float fogL = (0.30 + 0.18 * dayness) * (0.75 + 0.5 * bill);
        colRGB = mix(colRGB, float3(fogL), jw);
        E *= 1.0 - jw;
    }

    // Realism pass: scene-referred linear HDR (BBSIFilm tone-maps it in the composite). The rays and sun glow that
    // used to ride in alpha as the GB-27 exception are folded into the light here, so the grade caps them too.
    // Alpha is the view depth in km (sky: 100), for the fog and the rain's occlusion.
    colRGB += float3((1.0 - exp(-pow(E, 1.5) * BBSI_RAY_GAIN)) * BBSI_RAY_LIGHT);
    float viewDepth = archHit ? ah.t : (ground ? tEnd : (tHit < 1e4 ? min(tHit, 100.0) : 100.0));
    float4 cur = float4(max(colRGB, float3(0.0)) * 0.8, viewDepth);
    float w = max(v.a.y, saturate(flash * 1.5) * 0.5);
    // A new history texture holds garbage (NaN in the simulator), and mix(NaN, cur, 1) is still NaN,
    // so the first frame takes `cur` outright and any non-finite history is dropped.
    float4 prev = hist.sample(cs, in.uv);
    if (w >= 0.999 || any(isnan(prev)) || any(isinf(prev))) return cur;
    return mix(prev, cur, w);
}
"""#
}

/// GB-33: the worlds that unlimited Deeper carries you into. Dimension 0 is the session's own sky, untouched.
/// Every other dimension is a distinct world: its own hour (sun or moon), weather, cloud size, horizon
/// structure and tone curve. All of it stays inside the one-red rule: the tone curve runs before the grade,
/// so everything still lands on #690008 scaled by brightness, and only rays and sun glow go brighter.
/// Pure functions of the frame, so Stay and Enough replay them exactly.
nonisolated enum BBSIDimension {
    struct Preset {
        var name: String
        var hour: Float
        /// coverNear, coverFar, tower, dark
        var cover: SIMD4<Float>
        /// rain, haze, shafts
        var air: SIMD3<Float>
        /// How much of the preset weather replaces the live sim (the rest keeps it moving).
        var weight: Float
        /// Cloud field frequency (1 = home size; below 1 bigger cells, above 1 smaller).
        var cloudScale: Float
        /// 0 hills, 1 ridges, 2 spires, 3 open sea, 4 mesas, 5 void (no ground, a sea of cloud below)
        var structure: Float
        /// Tone before the grade: exposure and gamma.
        var exposure: Float
        var gamma: Float
    }

    static let presets: [Preset] = [
        Preset(name: "ember ridges", hour: 18.3, cover: [0.46, 0.58, 0.55, 0.22], air: [0.00, 0.35, 0.95],
               weight: 0.75, cloudScale: 0.75, structure: 1, exposure: 1.10, gamma: 0.90),
        Preset(name: "night spires", hour: 23.4, cover: [0.70, 0.80, 0.90, 0.68], air: [0.55, 0.20, 0.00],
               weight: 0.75, cloudScale: 1.00, structure: 2, exposure: 1.30, gamma: 0.82),
        Preset(name: "noon sea", hour: 11.6, cover: [0.30, 0.42, 0.25, 0.05], air: [0.00, 0.15, 0.45],
               weight: 0.80, cloudScale: 1.65, structure: 3, exposure: 1.00, gamma: 1.18),
        Preset(name: "dawn mesas", hour: 6.6, cover: [0.50, 0.66, 0.40, 0.18], air: [0.10, 0.62, 1.00],
               weight: 0.75, cloudScale: 0.62, structure: 4, exposure: 1.05, gamma: 0.95),
        Preset(name: "storm wall", hour: 15.4, cover: [0.86, 0.92, 1.00, 0.86], air: [0.90, 0.40, 0.00],
               weight: 0.80, cloudScale: 1.20, structure: 1, exposure: 1.35, gamma: 0.80),
        Preset(name: "cloud void", hour: 17.2, cover: [0.36, 0.62, 0.30, 0.10], air: [0.00, 0.80, 0.70],
               weight: 0.80, cloudScale: 2.10, structure: 5, exposure: 0.95, gamma: 1.00),
        Preset(name: "moon hills", hour: 2.6, cover: [0.55, 0.50, 0.50, 0.35], air: [0.20, 0.30, 0.20],
               weight: 0.70, cloudScale: 0.90, structure: 0, exposure: 1.25, gamma: 0.85),
    ]

    static func preset(_ dimension: Int) -> Preset? {
        guard dimension > 0 else { return nil }
        return presets[(dimension - 1) % presets.count]
    }

    /// Weather, hour and cloud seed for this dimension, applied over the packed uniforms.
    static func apply(_ u: inout [SIMD4<Float>], frame f: BBSIFrame) {
        let d = Int(f.living.dimension.rounded())
        guard let p = preset(d) else { return }
        let w = p.weight
        u[1] = u[1] * (1 - w) + p.cover * w
        u[2].x = u[2].x * (1 - w) + p.air.x * w
        u[2].y = u[2].y * (1 - w) + p.air.y * w
        u[2].z = u[2].z * (1 - w) + p.air.z * w
        u[5] = BBSILook.sky(hour: p.hour)
        // A new cloud field and horizon for every dimension (offsets stay small, so precision holds).
        let k = Float(d % 97)
        u[7].x = (u[7].x + k * 3.71).truncatingRemainder(dividingBy: 64)
        u[7].y = (u[7].y + k * 2.13).truncatingRemainder(dividingBy: 64)
    }

    /// Two extra float4s for the scene and composite: (dolly, structure, cloud scale, jump),
    /// (exposure, gamma, level seed, motion).
    static func vu(_ f: BBSIFrame?) -> [SIMD4<Float>] {
        guard let f else {
            return [SIMD4(0, 0, 1, -1), SIMD4(1, 1, 0, 0), SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0.25, 0, 0)]
        }
        let live = f.living
        let p = preset(Int(live.dimension.rounded()))
        return [
            SIMD4(live.dolly, p?.structure ?? 0, p?.cloudScale ?? 1, live.jump),
            SIMD4(p?.exposure ?? 1, p?.gamma ?? 1, live.levelSeed, live.motion),
            // GB-33 360: camera right, up, forward and position (w = 1 when the 360 view is on).
            SIMD4(live.camRight, 0), SIMD4(live.camUp, 0), SIMD4(live.camForward, 0),
            SIMD4(live.camPos, live.view360 ? 1 : 0),
        ]
    }
}

#endif
