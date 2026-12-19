// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Bloodbook world flora (Ry, Dec 18 2026):
//   "grass will be realistic green grass, but also where theirs a book or whenever Zoey is around,
//    red spider lilies pop up, their more prevalent when she's around; also remember her appearances are rare"
//
// - Realistic green meadow grass across the Bloodbook ground (multi-layer parallax blade canopy + wind sway +
//   natural dark-to-mid green tonal variation + IBL/sun/cloud-shadow/rain-dew lighting, 60 fps on iPhone 14).
// - #690008 Inly Red spider lilies (Lycoris radiata): slender green stems, 6 recurved narrow petals and delicate
//   radiating stamens, strictly #690008 (rgb 105/255, 0, 8/255) lit by the world — never neon or other reds.
//   Pop up organically around books, and bloom noticeably denser & wider whenever Zoey is present.
// - Zoey's physical appearances are gated by BBSIZoeyRarity so she stays rare and uncanny, heralded by the
//   denser #690008 spider lilies blooming around her.
// Pure Foundation + Metal source string; zero external assets or downloads. Public Hub only (Admin untouched).

#if !INLY_ADMIN
import Foundation
import simd

/// Debug/screenshot flora state override (DEBUG builds only).
public nonisolated enum BBSIFloraDebugMode: String, Sendable, Equatable {
    case auto
    case grass
    case book
    case zoey
    case both

    public static func fromLaunchArguments() -> BBSIFloraDebugMode {
        #if DEBUG
        guard let raw = UserDefaults.standard.string(forKey: "inlyBBFloraDebug")?.lowercased() else { return .auto }
        return BBSIFloraDebugMode(rawValue: raw) ?? .auto
        #else
        return .auto
        #endif
    }
}

/// Rare-appearance gate for Zoey's physical manifestation in the Bloodbook world.
/// Keeps BBSIHuntRules.zoeyTier intact while ensuring Zoey does not constantly spawn every few seconds:
/// she waits through an initial quiet grace period, rolls rarely when you draw close to a pin, lingers
/// briefly, and then enters a long cooldown. Her #690008 spider lilies unfurl slightly ahead of her and
/// linger briefly after she fades.
public nonisolated struct BBSIZoeyRarity: Equatable, Sendable {
    public static let initialGraceRange: ClosedRange<Double> = 24...48
    public static let cooldownRange: ClosedRange<Double> = 85...165
    public static let sightingRange: ClosedRange<Double> = 11...18
    public static let rollPeriod: Double = 14.0

    public private(set) var active = false
    public private(set) var presence: Float = 0
    public private(set) var lilyBloom: Float = 0
    public private(set) var cooldownLeft: Double = 32
    public private(set) var sightingLeft: Double = 0
    private var awayTimer: Double = 0
    private var rollAccum: Double = 0
    private var lastBookOpen = false
    private var rng: BBSIRNG

    public init(seed: UInt64) {
        var r = BBSIRNG(seed: seed ^ 0x5A0E_7F10_2A11)
        let grace = Double(r.range(Float(Self.initialGraceRange.lowerBound), Float(Self.initialGraceRange.upperBound)))
        self.rng = r
        self.cooldownLeft = grace
    }

    public mutating func reset(seed: UInt64) {
        self = BBSIZoeyRarity(seed: seed)
    }

    /// Advance one frame. Returns the gated Zoey tier (.none unless she is currently manifesting)
    /// and updates presence (0...1) and lilyBloom (0...1).
    @discardableResult
    public mutating func tick(dt rawDt: Double, huntTier: BBSIZoeyTier, bookOpen: Bool,
                              reduceMotion: Bool, debugMode: BBSIFloraDebugMode = .auto) -> BBSIZoeyTier {
        let dt = min(max(rawDt, 0), 0.1)
        #if DEBUG
        if debugMode == .grass || debugMode == .book {
            active = false
            presence = 0
            lilyBloom = 0
            return .none
        }
        if debugMode == .zoey || debugMode == .both {
            active = true
            presence = 1
            lilyBloom = 1
            return huntTier >= .close ? huntTier : .close
        }
        #endif

        let bookJustOpened = bookOpen && !lastBookOpen
        lastBookOpen = bookOpen

        if active {
            sightingLeft -= dt
            if huntTier == .none {
                awayTimer += dt
            } else {
                awayTimer = 0
            }
            if sightingLeft <= 0 || awayTimer > 3.0 {
                active = false
                sightingLeft = 0
                awayTimer = 0
                cooldownLeft = Double(rng.range(Float(Self.cooldownRange.lowerBound), Float(Self.cooldownRange.upperBound)))
            }
        } else {
            if cooldownLeft > 0 {
                cooldownLeft = max(cooldownLeft - dt, 0)
            } else if huntTier >= .close || bookJustOpened {
                rollAccum += dt
                let shouldRoll = bookJustOpened || rollAccum >= Self.rollPeriod
                if shouldRoll {
                    rollAccum = 0
                    let chance: Float
                    if bookJustOpened {
                        chance = 0.35
                    } else {
                        switch huntTier {
                        case .inYourEar: chance = 0.45
                        case .superClose: chance = 0.28
                        case .close: chance = 0.14
                        default: chance = 0
                        }
                    }
                    if rng.unit() < chance {
                        active = true
                        awayTimer = 0
                        sightingLeft = Double(rng.range(Float(Self.sightingRange.lowerBound), Float(Self.sightingRange.upperBound)))
                    }
                }
            } else {
                rollAccum = min(rollAccum, Self.rollPeriod * 0.5)
            }
        }

        let targetP: Float = active ? 1 : 0
        if reduceMotion {
            presence = targetP
            lilyBloom = targetP
        } else {
            let pTau: Float = active ? 1.3 : 2.0
            let lTau: Float = active ? 0.95 : 3.6
            presence += (targetP - presence) * (1 - exp(-Float(dt) / pTau))
            lilyBloom += (targetP - lilyBloom) * (1 - exp(-Float(dt) / lTau))
            if presence < 0.002 && !active { presence = 0 }
            if lilyBloom < 0.002 && !active { lilyBloom = 0 }
        }

        guard active || presence > 0.02 else { return .none }
        return huntTier == .none ? .far : huntTier
    }
}

/// Smooth bloom state for book-proximity #690008 red spider lilies.
public nonisolated struct BBSIBookFlora: Equatable, Sendable {
    public private(set) var bloom: Float = 0
    public private(set) var direction = SIMD3<Float>(0, 0, 1)

    public init() {}

    public mutating func reset() {
        bloom = 0
        direction = SIMD3(0, 0, 1)
    }

    /// Pack (dir.x, dir.y, dir.z, bloom) for BBSIFrame.book.
    public mutating func tick(dt rawDt: Double, bookOpen: Bool, bookDirection: SIMD3<Float>,
                              forward: SIMD3<Float>, reduceMotion: Bool,
                              debugMode: BBSIFloraDebugMode = .auto) -> SIMD4<Float> {
        let dt = min(max(rawDt, 0), 0.1)
        #if DEBUG
        if debugMode == .grass || debugMode == .zoey {
            bloom = 0
            return .zero
        }
        if debugMode == .book || debugMode == .both {
            bloom = 1
            let d = bookOpen ? bookDirection : SIMD3<Float>(forward.x, -0.18, forward.z)
            let l = max(simd_length(d), 1e-5)
            direction = d / l
            return SIMD4(direction.x, direction.y, direction.z, 1)
        }
        #endif

        if bookOpen {
            let l = max(simd_length(bookDirection), 1e-5)
            direction = bookDirection / l
        }
        let target: Float = bookOpen ? 1 : 0
        if reduceMotion {
            bloom = target
        } else {
            let tau: Float = bookOpen ? 0.85 : 2.4
            bloom += (target - bloom) * (1 - exp(-Float(dt) / tau))
            if bloom < 0.002 && !bookOpen { bloom = 0 }
        }
        guard bloom > 0.002 else { return .zero }
        return SIMD4(direction.x, direction.y, direction.z, bloom)
    }
}

/// Procedural Metal shaders for Bloodbook's realistic green grass and #690008 Inly Red spider lilies.
nonisolated enum BBSIFlora {
    static let msl = #"""
    #define BBSI_FLORA 1

    // ---- Bloodbook world flora (BBSIFlora): realistic green grass + #690008 Inly Red spider lilies ----

    // Natural photographic green grass palette (linear HDR albedo, never neon).
    static float3 floraGrassAlbedo(float h, float patchN, float tuftN, float dryN) {
        float3 rootC = float3(0.024, 0.052, 0.015);
        float3 midC  = mix(float3(0.054, 0.138, 0.034), float3(0.086, 0.158, 0.040), patchN);
        float3 tipC  = mix(float3(0.118, 0.220, 0.050), float3(0.168, 0.242, 0.060), tuftN);
        float3 col = mix(rootC, midC, smoothstep(0.0, 0.55, h));
        col = mix(col, tipC, smoothstep(0.45, 1.0, h));
        // Subtle olive/straw flecks on a few mature tips for real-meadow imperfection.
        float dry = smoothstep(0.76, 0.94, dryN) * smoothstep(0.35, 0.95, h);
        col = mix(col, float3(0.155, 0.150, 0.058), dry * 0.42);
        return col;
    }

    // Procedural blade density at one grass-canopy height slice h (0 roots .. 1 tips).
    static float floraBladeField(float2 p, float h, thread float &tuft) {
        // Two rotated anisotropic noise grids create crisp, overlapping grass blade silhouettes.
        float2 p1 = float2(p.x * 1.15 + p.y * 0.35, -p.x * 0.35 + p.y * 1.15) * 34.0;
        float2 p2 = float2(p.x * 0.65 - p.y * 1.05,  p.x * 1.05 + p.y * 0.65) * 62.0;
        float n1 = vnoise(p1);
        float n2 = vnoise(p2);
        float ridge = 1.0 - abs(vnoise(p1 * 1.7 + 4.3) * 2.0 - 1.0);
        tuft = n1;
        // Blades taper as they rise: dense at the roots, sparser delicate tips near h = 1.
        float blade = n1 * 0.45 + n2 * 0.35 + ridge * 0.20;
        float thresh = 0.24 + 0.54 * h;
        return smoothstep(thresh - 0.10, thresh + 0.08, blade);
    }

    // Realistic green meadow grass for bbsi_scene_vol ground (!sea && rd.y < -0.002).
    // Returns linear HDR RGB lit by the world's sky IBL, sun/moon, cloud shadows, arch AO/lamps and lightning.
    static float3 floraGrassGround(float3 wp, float3 ro, float3 rd, float gdx, float t,
                                   float windAngle, float windAmt, float rain, float reduceMotion,
                                   uint aseed, float grl,
                                   float3 sd, float sunI, float sh2, float skyL, float ao, float lampG,
                                   float3 boltL, float flash, float haze, bool v360,
                                   texturecube<float> envC, texturecube<float> irrC, bool ibl) {
        float2 wdir = float2(cos(windAngle), sin(windAngle));
        float moveK = 1.0 - reduceMotion;
        float2 seedOff = float2(float(aseed % 97u) * 0.37, float((aseed / 97u) % 89u) * 0.41);
        float2 qBase = wp.xz + seedOff;

        // Traveling wind gusts rippling across the meadow.
        float gust = fbm(qBase * 1.35 - wdir * t * (0.28 + 0.38 * windAmt) * moveK, 2);
        float flutter = sin(t * (2.6 + 1.8 * windAmt) * moveK + dot(qBase, wdir) * 14.0 + gust * 5.0);
        float swayMag = (0.0035 + 0.011 * windAmt * (0.45 + 0.95 * gust) + 0.0018 * flutter) * moveK;
        float2 swayVec = wdir * swayMag;

        // Macro tonal patches across the field (rich dark-to-mid natural green variation).
        float patchN = fbm(qBase * 0.55 + float2(2.3, 6.1), 3);
        float dryN = vnoise(qBase * 3.8 + float2(11.4, 3.7));
        float macroShade = 0.78 + 0.44 * fbm(qBase * 1.9 + float2(7.1, 1.9), 2);

        // Multi-layer parallax blade canopy near the viewer; smoothly transitions to anisotropic turf afar.
        float nearK = 1.0 - smoothstep(4.5, 14.5, gdx);
        float hitH = 0.35 + 0.30 * patchN;
        float tuftN = patchN;
        float2 bladeGrad = float2(0.0);
        if (nearK > 0.01) {
            int layers = grl > 0.25 ? 3 : 5;
            float H = 0.018;
            float invY = 1.0 / max(-rd.y, 0.14);
            float2 stepDir = rd.xz * invY * H;
            float accH = 0.0, accW = 0.0, bestTuft = patchN;
            for (int i = 0; i < 5; i++) {
                if (i >= layers) break;
                float h = 1.0 - (float(i) + 0.5) / float(layers);
                float2 pL = qBase + stepDir * (1.0 - h) - swayVec * (h * h);
                float tf = 0.5;
                float d = floraBladeField(pL, h, tf);
                float w = d * (1.0 - accW);
                accH += h * w;
                accW += w;
                if (w > 0.18) bestTuft = tf;
                if (accW > 0.96) break;
            }
            float shellH = accW > 0.01 ? (accH / accW) * smoothstep(0.05, 0.55, accW) : 0.08;
            hitH = mix(hitH, shellH, nearK);
            tuftN = mix(tuftN, bestTuft, nearK);
            float eps = 0.008;
            float tf0;
            float gx = floraBladeField(qBase + float2(eps, 0.0) - swayVec * 0.4, 0.55, tf0)
                     - floraBladeField(qBase - float2(eps, 0.0) - swayVec * 0.4, 0.55, tf0);
            float gz = floraBladeField(qBase + float2(0.0, eps) - swayVec * 0.4, 0.55, tf0)
                     - floraBladeField(qBase - float2(0.0, eps) - swayVec * 0.4, 0.55, tf0);
            bladeGrad = float2(gx, gz) * (0.45 * nearK);
        }

        // Wind-bent meadow normal: blades lean with gusts and catch directional sunlight & sky IBL.
        float3 n = normalize(float3(bladeGrad.x - swayVec.x * 16.0, 1.0, bladeGrad.y - swayVec.y * 16.0));
        float3 V = -rd;
        float3 albedo = floraGrassAlbedo(hitH, patchN, tuftN, dryN) * macroShade;

        // Canopy self-occlusion: deep dark roots, bright sunlit tips.
        float grassAO = mix(0.24, 1.0, pow(saturate(hitH), 0.80)) * ao;

        // Diffuse sky IBL + sun/moon with cloud shadows (wrapped Lambert for fibrous grass).
        float skyIrr = ibl ? iblIrr(irrC, n) : (skyL * 0.85 + 0.03);
        float NdL = saturate(dot(n, sd) * 0.68 + 0.32);
        float3 diff = albedo * (skyIrr * (0.95 + 0.25 * gust) + sunI * sh2 * NdL * 1.15) * grassAO;

        // Backlit subsurface translucency through thin upper blades when facing the sun.
        float backLit = pow(saturate(dot(rd, sd)), 3.0) * sunI * sh2 * hitH * hitH;
        float3 sss = float3(0.11, 0.24, 0.04) * backLit * 0.55 * grassAO;

        // Dew / rain-wet specular sheen on blade tips (single IBL cubemap tap + sun lobe; zero extra rays).
        float wetK = saturate(0.20 + rain * 1.25 + haze * 0.20);
        float rough = mix(0.68, 0.24, wetK * smoothstep(0.25, 0.9, hitH));
        float NdV = saturate(dot(n, V));
        float Fr = 0.025 + 0.975 * pow(1.0 - NdV, 5.0);
        float3 reflDir = reflect(rd, n);
        float envSpec = ibl ? iblSpec(envC, reflDir, rough) : (skyL * 0.6);
        float3 halfV = normalize(sd + V);
        float sunSpec = pow(saturate(dot(n, halfV)), mix(14.0, 64.0, wetK)) * sunI * sh2 * (0.14 + 0.32 * wetK);
        float3 spec = (envSpec * Fr * (0.28 + 0.45 * wetK) + sunSpec) * mix(float3(0.65, 0.90, 0.55), float3(1.0), 0.55) * grassAO;

        // Lightning flash & architectural lamp light pools on the grass.
        float3 boltDiff = float3(0.0);
        if (flash > 0.001) {
            float3 lb = boltL - wp;
            float dl = length(lb);
            float ib = flash * 16.0 / (dl * dl + 0.9);
            boltDiff = albedo * ib * saturate(dot(n, lb / max(dl, 1e-3)) * 0.6 + 0.4) * grassAO;
        }
        float3 lampLight = albedo * lampG * (grl > 0.75 ? 0.0 : 1.15);

        return diff + sss + spec + boltDiff + lampLight;
    }

    // ---- #690008 Inly Red Spider Lily (Lycoris radiata) analytic silhouette ----
    // d is local 2D offset from the flower head center, normalized so 1.0 = outer stamen tips.
    static float floraSpiderLilyUmbel(float2 d, float phase, float bloom,
                                      thread float &stamenOut, thread float &shadeOut) {
        float r = length(d) / max(bloom, 0.08);
        if (r > 1.12) { stamenOut = 0.0; shadeOut = 0.0; return 0.0; }
        float ang = atan2(d.y, d.x) + phase;

        // 6 slender, recurved, slightly wavy petals radiating from a tight crimson crown.
        float curl = sin(r * 8.5 + phase) * 0.28;
        float pAng = ang * 6.0 + curl;
        float petalWave = pow(0.5 + 0.5 * cos(pAng), 3.2);
        float petalR = (0.34 + 0.34 * petalWave) * (0.90 + 0.10 * sin(ang * 3.0));
        float petalBody = (1.0 - smoothstep(petalR - 0.06, petalR + 0.03, r)) * smoothstep(0.03, 0.11, r);
        float core = 1.0 - smoothstep(0.11, 0.19, r);

        // 12 delicate, long radiating spider-lily stamens arcing beyond the petals + tiny anther tips.
        float sAng = ang * 12.0 + sin(r * 5.0 + phase * 1.7) * 0.45;
        float filament = pow(0.5 + 0.5 * cos(sAng), 26.0);
        float stamSpan = smoothstep(0.22, 0.34, r) * (1.0 - smoothstep(0.86, 1.04, r));
        float anther = pow(0.5 + 0.5 * cos(sAng), 18.0) * exp(-pow((r - 0.96) / 0.055, 2.0));
        float stam = saturate(filament * stamSpan * 0.92 + anther * 0.85);

        float mask = saturate(max(max(petalBody, core), stam));
        stamenOut = stam;
        shadeOut = saturate(0.42 + 0.46 * smoothstep(0.10, 0.62, r) * (0.55 + 0.45 * petalWave) + 0.20 * stam);
        return mask;
    }

    // Ground-plane projection of a world direction (camera-relative) onto y = 0 for meadow lily clusters.
    static float2 floraGroundAnchor(float3 ro, float3 dir, float fallbackDist) {
        float2 hz = dir.xz;
        float hl = length(hz);
        float2 hdir = hl > 1e-4 ? hz / hl : float2(0.0, 1.0);
        float dist = dir.y < -0.05 ? clamp(-ro.y / dir.y, 0.45, 3.6) : fallbackDist;
        return ro.xz + hdir * dist;
    }

    // Meadow-scale #690008 red spider lily clusters on the ground in bbsi_scene_vol.
    // Pops up organically around books, and noticeably wider & more prevalent around Zoey.
    static float3 floraMeadowLilies(float3 grassRGB, float3 wp, float3 ro, float3 rd, float gdx, float t,
                                    float windAngle, float windAmt, float reduceMotion, uint aseed,
                                    float4 bookU, float4 zoeyU, float4 floraU,
                                    float3 sd, float sunI, float sh2, float skyL, float flash,
                                    texturecube<float> irrC, bool ibl) {
        float bookBloom = saturate(bookU.w) * floraU.z;
        float zoeyBloom = saturate(floraU.x) * floraU.y;
        if (bookBloom < 0.005 && zoeyBloom < 0.005) return grassRGB;
        if (gdx > 18.0) return grassRGB;

        float2 seedOff = float2(float(aseed % 97u) * 0.37, float((aseed / 97u) % 89u) * 0.41);
        float edgeN = fbm((wp.xz + seedOff) * 1.6, 2) * 0.45;
        float bookZone = 0.0;
        if (bookBloom > 0.005) {
            float2 bPos = floraGroundAnchor(ro, normalize(bookU.xyz), 1.35);
            float dB = length(wp.xz - bPos);
            float rB = 0.95 * (0.78 + edgeN);
            bookZone = (1.0 - smoothstep(rB * 0.30, rB, dB)) * bookBloom;
        }
        float zoeyZone = 0.0;
        if (zoeyBloom > 0.005) {
            float zDist = zoeyU.w > 0.01 ? clamp(zoeyU.w * 0.08 + 0.55, 0.55, 2.8) : 1.45;
            float2 zPos = floraGroundAnchor(ro, normalize(zoeyU.xyz), zDist);
            float dZ = length(wp.xz - zPos);
            float rZ = 2.40 * (0.80 + edgeN);
            float inner = smoothstep(0.05, 0.16, dZ);
            zoeyZone = (1.0 - smoothstep(rZ * 0.32, rZ, dZ)) * inner * zoeyBloom;
        }
        float zone = max(bookZone, zoeyZone);
        if (zone < 0.01) return grassRGB;

        // Prevalence: Zoey drives noticeably denser clusters than a book alone.
        float prevalence = max(bookZone * 0.44, zoeyZone * 0.88);
        float activeBloom = max(bookZone > zoeyZone ? bookBloom : zoeyBloom, 0.15);
        float distFade = 1.0 - smoothstep(9.0, 17.5, gdx);
        float moveK = 1.0 - reduceMotion;
        float2 wdir = float2(cos(windAngle), sin(windAngle));

        float bestRed = 0.0, bestStem = 0.0, bestShade = 0.5;
        int passes = zoeyZone > 0.05 ? 2 : 1;
        for (int pass = 0; pass < 2; pass++) {
            if (pass >= passes) break;
            float scale = pass == 0 ? 15.0 : 23.0;
            float2 gp = (wp.xz + seedOff) * scale + float2(float(pass) * 19.3, float(pass) * 7.1);
            float2 id = floor(gp);
            float2 fv = fract(gp);
            for (int oy = -1; oy <= 1; oy++) {
                for (int ox = -1; ox <= 1; ox++) {
                    float2 cid = id + float2(float(ox), float(oy));
                    float h0 = hash21(cid + float2(3.7, 11.3));
                    float clump = vnoise(cid * 0.35 + 2.1);
                    float occ = prevalence * (0.55 + 0.70 * clump) * (pass == 0 ? 1.0 : 0.78);
                    if (h0 > occ) continue;

                    float2 jitter = float2(hash21(cid + 17.1), hash21(cid + 31.7)) * 0.72 + 0.14;
                    float2 cellOff = float2(float(ox), float(oy)) + jitter - fv;
                    float phase = hash21(cid + 53.3) * 6.2831853;
                    float sizeK = (0.28 + 0.16 * hash21(cid + 71.9)) * activeBloom;

                    float swayPh = t * (1.7 + 1.1 * windAmt) * moveK + phase;
                    float2 sway = wdir * (0.045 + 0.06 * windAmt) * sin(swayPh) * moveK;

                    float2 lift = sway - rd.xz * (0.14 * activeBloom / max(-rd.y, 0.20));
                    float2 headOff = cellOff - lift;
                    float stemD = segDist(cellOff, float2(0.0), lift);
                    float stemM = (1.0 - smoothstep(0.018, 0.036, stemD)) * activeBloom;
                    bestStem = max(bestStem, stemM);

                    float stam = 0.0, shd = 0.5;
                    float umbel = floraSpiderLilyUmbel(headOff / max(sizeK, 0.05), phase, activeBloom, stam, shd);
                    if (umbel > bestRed) {
                        bestRed = umbel;
                        bestShade = shd;
                    }
                }
            }
        }

        float skyIrr = ibl ? iblIrr(irrC, float3(0.0, 1.0, 0.0)) : (skyL * 0.85 + 0.04);
        float lightL = skyIrr * 1.05 + sunI * sh2 * 0.85 + flash * 0.65;
        float3 outC = grassRGB;
        if (bestStem > 0.01) {
            float3 stemCol = float3(0.040, 0.105, 0.028) * lightL;
            outC = mix(outC, stemCol, bestStem * 0.85 * distFade);
        }
        if (bestRed > 0.01) {
            // Strictly #690008 Inly Red base, naturally shaded by world light (never neon or other reds).
            float3 lilyLinear = BBSI_RED * max(lightL * (0.55 + 0.95 * bestShade), 0.06);
            outC = mix(outC, lilyLinear, bestRed * distFade);
        }
        return outC;
    }

    // ---- Close-up 2x-res grass & #690008 spider lily patch for figRender (Zoey's feet & open Books) ----
    // Returns float2(luminance, signedChroma): signedChroma > 0 = #690008 red accent, < 0 = natural green grass/stem.
    static float2 floraClosePatch(float3 p, float3 rdL, float gR, float maxR, float innerClear,
                                  float density, float bloom, float t, float windAngle, float windAmt,
                                  float reduceMotion, float skyF, float flashF, float I, float lLy,
                                  float wetF, float ao) {
        float moveK = 1.0 - reduceMotion;
        float2 wdir = float2(cos(windAngle), sin(windAngle));
        float gust = fbm(p.xz * 0.85 - wdir * t * (0.35 + 0.4 * windAmt) * moveK, 2);
        float2 swayBase = wdir * (0.018 + 0.032 * windAmt * (0.5 + gust)) * moveK;

        // 1. Realistic green grass blades on the local patch (metres scale).
        float bladeA = vnoise(p.xz * 26.0 - swayBase * 4.0);
        float bladeB = vnoise(float2(p.x * 42.0 + p.z * 18.0, -p.x * 18.0 + p.z * 42.0) - swayBase * 7.0);
        float bladeH = saturate(bladeA * 0.55 + bladeB * 0.45);
        float grassAO = mix(0.32, 1.0, bladeH) * ao;
        float grassLum = (0.085 + 0.105 * bladeH) * (skyF * 0.95 + flashF * 0.35) * grassAO
                       + (0.095 + 0.09 * bladeH) * I * saturate(lLy * 0.7 + 0.3) * grassAO;
        float dew = pow(saturate(-rdL.y), 2.0) * wetF * smoothstep(0.55, 0.95, bladeH) * (skyF * 0.18 + flashF * 0.14);
        grassLum += dew;
        float signedChroma = -mix(0.68, 0.96, bladeH);

        if (bloom < 0.01 || gR > maxR || gR < innerClear) {
            return float2(grassLum, signedChroma);
        }

        // 2. Close-up 3D-projected #690008 red spider lilies (stems + 6-petal recurved heads + stamens).
        float ringMask = smoothstep(innerClear, innerClear + 0.22, gR) * (1.0 - smoothstep(maxR * 0.48, maxR, gR));
        float occScale = density * ringMask;
        float bestRed = 0.0, bestStem = 0.0, bestShade = 0.5;
        float cellFreq = 2.65;
        float2 gp = p.xz * cellFreq;
        float2 id = floor(gp);
        float2 fv = fract(gp);
        for (int oy = -1; oy <= 1; oy++) {
            for (int ox = -1; ox <= 1; ox++) {
                float2 cid = id + float2(float(ox), float(oy));
                float h0 = hash21(cid + float2(5.1, 13.7));
                float clump = vnoise(cid * 0.45 + 3.3);
                if (h0 > occScale * (0.58 + 0.68 * clump)) continue;

                float2 jit = float2(hash21(cid + 21.3), hash21(cid + 43.9)) * 0.70 + 0.15;
                float2 baseOff = float2(float(ox), float(oy)) + jit - fv;
                float phase = hash21(cid + 67.1) * 6.2831853;
                float stemH = (0.24 + 0.22 * hash21(cid + 89.3)) * bloom;
                float headRad = (0.26 + 0.14 * hash21(cid + 101.7)) * bloom;

                float swayPh = t * (1.9 + 1.2 * windAmt) * moveK + phase;
                float2 topShift = wdir * (0.08 + 0.10 * windAmt) * sin(swayPh) * moveK
                                - rdL.xz * (stemH * cellFreq / max(-rdL.y, 0.22));
                float sd2 = segDist(baseOff, float2(0.0), topShift);
                float sm = (1.0 - smoothstep(0.022, 0.044, sd2)) * bloom;
                bestStem = max(bestStem, sm);

                float stam = 0.0, shd = 0.5;
                float umbel = floraSpiderLilyUmbel((baseOff - topShift) / max(headRad, 0.06), phase, bloom, stam, shd);
                if (umbel > bestRed) {
                    bestRed = umbel;
                    bestShade = shd;
                }
            }
        }

        float outLum = grassLum;
        float outChroma = signedChroma;
        if (bestStem > 0.01) {
            float stemLum = (0.065 * (skyF * 0.9 + flashF * 0.3) + 0.07 * I * saturate(lLy)) * (0.65 + 0.35 * ao);
            outLum = mix(outLum, stemLum, bestStem * 0.85);
            outChroma = mix(outChroma, -0.88, bestStem * 0.85);
        }
        if (bestRed > 0.01) {
            // Rich lit luminance for #690008 petals & stamens; positive chroma locks output strictly to BBSI_RED.
            float lilyLum = (0.14 + 0.26 * bestShade) * (skyF * 1.15 + flashF * 0.55 + I * 0.45 + 0.12);
            outLum = mix(outLum, lilyLum, bestRed);
            outChroma = mix(outChroma, 1.0, bestRed);
        }
        return float2(outLum, outChroma);
    }
    """#
}
#endif
