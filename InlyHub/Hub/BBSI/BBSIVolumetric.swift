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
// - Colour: the public palette has one red. Clouds, sky, haze, ground and UI are #690008 scaled by brightness and
//   capped at #690008 (bbsiGradeCapped). The one exception (Ry, GB-27): god rays and the sun glow may go brighter,
//   as a brighter tint of the same hue (up to 255, 0, 19), never more orange or pink. The volumetric pass writes
//   that light alone into the scene alpha; only bbsiGradeRays reads it. Admin keeps its own renderer.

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
        let scales: [Float] = pro ? [0.45, 0.38, 0.32, 0.28] : [0.36, 0.30, 0.26, 0.24]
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
    constant float3 BBSI_RED = float3(105.0, 0.0, 8.0) / 255.0;
    // Everything except rays and sun glow: #690008 scaled by brightness, never brighter than #690008.
    static float bbsiGradeCapped(float3 c) {
        return pow(saturate(max(c.r, max(c.g, c.b))), 0.9);
    }
    // ==== One-red exception: god rays and sun glow only (Ry, GB-27) ====
    // `rayAlpha` is the volumetric pass's alpha: 1 means no ray light, 0 the most. Nothing else writes it
    // (the classic sky and every other surface leave it at 1), so the exception cannot reach clouds, sky or UI.
    // The result is #690008 times a multiplier up to 255/105, a brighter tint of the same hue, never a new one.
    constant float BBSI_RAY_MAX = 255.0 / 105.0;
    static float3 bbsiGradeRays(float3 c, float rayAlpha) {
        float e = saturate(1.0 - rayAlpha);
        return BBSI_RED * min(bbsiGradeCapped(c) + e * BBSI_RAY_MAX, BBSI_RAY_MAX);
    }
    // The composite's last line is `c = bbsiGrade(c)`; in the public build it also reads the ray alpha there.
    #define bbsiGrade(c) bbsiGradeRays((c), scene.sample(smp, uv).a)
    // ==== end of the exception ====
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
};

constant float VC_BASE = 1.4;    // cloud base, km
constant float VC_SIG = 40.0;    // extinction per km at density 1
constant float VC_UNDER = 0.7;   // how far storm-deck bases rise and sink, km
constant float BBSI_RAY_GAIN = 0.9;  // ray-exception tone curve (alpha = exp(-E^1.5 * gain): the power keeps shafts crisp)
constant float BBSI_RAY_SHAFT = 0.20; // how much sunlit air goes into the exception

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
    float3 q = float3(p.x * cs, p.y, p.z * cs) + wind;   // GB-33: each dimension has its own cloud size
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

fragment float4 bbsi_scene_vol(VOut in [[stage_in]], constant U& u [[buffer(0)]], constant VU& v [[buffer(1)]],
                               texture2d<float> hist [[texture(0)]], texture3d<float> shape [[texture(1)]],
                               texture3d<float> detail [[texture(2)]], texture2d<float> blue [[texture(3)]]) {
    constexpr sampler rs(filter::linear, address::repeat);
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
    if (v360) skyL += 0.018 + 0.06 * exp(-abs(rd.y) * 3.0);
    float reveal = u.look.z;
    if (reveal > 0.001) {
        float2 mp = (spMark - float2(0.0, 0.95)) / 0.9 * float2(1.0, -1.0) + 0.5;
        float md = min(segDist(mp, float2(0.5, 0.0), float2(0.5, 1.0)), segDist(mp, float2(0.0, 1.0), float2(1.0, 0.0)));
        float soft = 0.5 + 0.5 * vnoise(mp * 9.0 + u.misc.xy);
        skyL += exp(-md * 7.0) * reveal * 0.10 * soft * soft;
    }

    float stormK = smoothstep(0.35, 0.80, dark);   // storm-only shading weight
    float top = VC_BASE + 2.4 + 4.5 * tower * (0.6 + 0.4 * u.cover.y);
    float3 wind = float3(u.windv.x, 0.0, u.windv.y) * 0.45 * u.misc.z + float3(u.misc.x * 1.7, 0.0, u.misc.y * 1.7);
    float evo = t * (u.windv.w > 0.5 ? 0.003 : 0.011);
    float3 bolt = v360 ? float3(u.bolt.x + ro.x, VC_BASE + 1.2, u.bolt.y + ro.z) : float3(u.bolt.x, VC_BASE + 1.2, u.bolt.y + dolly);

    float L = 0.0, T = 1.0, tHit = 1e5;
    int steps = int(v.a.z);
    int lsteps = int(v.a.w);
    if (!ground && rd.y > 0.012) {
        float t0 = (VC_BASE - ro.y) / rd.y;
        float t1 = min((top - ro.y) / rd.y, t0 + 10.0);
        if (t0 < 80.0) {
            float dt = (t1 - t0) / float(steps);
            float tt = t0 + dt * bn;
            for (int i = 0; i < 64; i++) {
                if (i >= steps || T < 0.02) break;
                float3 p = ro + rd * tt;
                float covL = mix(u.cover.x, u.cover.y, smoothstep(3.0, 30.0, tt));
                float d = vCloud(p, covL, top, wind, evo, shape, detail, rs, true, cscale);
                if (d > 0.002) {
                    tHit = min(tHit, tt);
                    float od = 0.0, ls = 0.12;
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
                            + sunI * 0.55 * exp(-ods * 0.03) * (1.0 - h * 0.5)   // deep diffuse light: thin spots in a deck glow
                            + flash * 3.0 * exp(-length(p - bolt) / 5.0);
                    // Storms: thick cells go dark and thin spots overhead glow, so the deck has structure, not a lid.
                    float tl2 = topLight * topLight;
                    float tl8 = tl2 * tl2 * tl2 * tl2;
                    S = mix(S, S * 0.2 + (0.010 + 40.0 * sunI * tl8) * (1.0 - 0.4 * h), stormK);
                    float sig = d * VC_SIG;
                    float ext = exp(-sig * dt);
                    L += T * S * (1.0 - ext);
                    T *= ext;
                }
                tt += dt;
            }
            if (tHit < 1e4) {
                // Aerial perspective: distant clouds sink into the sky glow.
                float fogT = exp(-tHit * (0.020 + 0.025 * haze + 0.02 * u.air.x));
                L = L * fogT + (1.0 - T) * skyL * (1.0 - fogT);
            }
        }
    }
    float col = skyL * T + L;

    float tEnd = min(tHit, 26.0);
    if (ground) {
        float gd = rd.y < -0.002 ? min(-ro.y / rd.y, 7.0) : 7.0;
        tEnd = min(tEnd, gd);
        float3 gp = ro + rd * gd;
        float3 cp = gp + sd * ((VC_BASE + 0.5 - gp.y) / max(sd.y, 0.05));
        float sh = exp(-vCloud(cp, u.cover.x, top, wind, evo, shape, detail, rs, false, cscale) * VC_SIG * 0.6);
        float wet = saturate(u.air.x * 1.2 + haze * 0.4);
        col = 0.004 + sunI * 0.02 * sh + skyL * 0.08 * wet;
        if (v360 && !sea) {
            // Looking down (360): fields and ridges below, drawn fresh at any height, fading into the haze.
            float gtex = 0.55 + 0.6 * fbm(gp.xz * 0.9 + u.misc.xy, 3) + 0.25 * vnoise(gp.xz * 7.0);
            float gfog = 1.0 - exp(-gd * (0.35 + 0.4 * haze));
            col = mix((0.05 + sunI * 0.16 * sh + skyL * 0.35) * gtex, skyL * 0.9 + 0.02, gfog);
        }
        if (sea) {
            // Open sea: the sky's glow in the water, broken by ripples, and a glitter path under the sun.
            float rip = vnoise(float2(gp.x * 3.0, gp.z * 0.6 - t * 0.4)) * 0.6 + vnoise(float2(gp.x * 9.0 + t * 0.2, gp.z * 2.0)) * 0.4;
            float3 rr = reflect(rd, normalize(float3((rip - 0.5) * 0.08, 1.0, 0.0)));
            float fr = 0.25 + 0.75 * pow(1.0 - saturate(-rd.y), 5.0);
            col = skyL * (0.30 + 0.45 * fr) * sh + sunI * 0.9 * pow(saturate(dot(rr, sd)), 60.0) * sh;
        }
        col += flash * 0.05 * wet;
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
    col = col * Tair + shaftL;
    col *= 0.88 + 0.12 * u.look.w;
    if (v360) col = col * 1.3 + 0.012 * (0.4 + 0.6 * T);   // brighter, clearer deep worlds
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
        col = mix(col, fogL, jw);
        E *= 1.0 - jw;
    }

    // Scene-referred to display: the composite and the one-red grade expect 0...1.
    // Alpha carries only the ray exception, inverted (1 = none) so any other writer means "no rays".
    float4 cur = float4(float3(1.0 - exp(-col * 0.8)), exp(-pow(E, 1.5) * BBSI_RAY_GAIN));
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
