// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public Bloodbook realism (SPEC §4 step 2.3): the storm sky as image-based light. Inly's own code.
// - A small HDR cubemap of the sky you see (sky glow, the cloud deck from below with its own light, the flash lit
//   inside the cells, the wet ground below the horizon) is rendered by a compute pass and mip-mapped, so rough
//   surfaces read a blurred sky and smooth ones a sharp one (roughness picks the level: pre-filtered specular).
// - A second pass convolves it into an 8 px irradiance cube (cosine-weighted), the diffuse sky light for the
//   architecture, the wet plain, the fog and the figures.
// - Cheap to keep live: a calm sky moves slowly, so both cubes refresh every `calmEvery` frames; while the strike's
//   envelope is lit (or fading) they refresh every frame, so walls, hands and Zoey brighten with the storm.
// Luminance only (one hue): the grade adds #690008 later, with its hard clamp.

import Foundation

#if !INLY_ADMIN
nonisolated enum BBSIIBL {
    static let envSize = 32
    static let irrSize = 8
    static var envMips: Int { Int(log2(Double(envSize))) + 1 }
    /// Calm frames between refreshes (about 7 a second at 60 fps).
    static let calmEvery = 8
    /// Refresh this frame? Always on the first, while a flash is lit or changing, after the camera jumps, else every `calmEvery`.
    static func needsUpdate(framesSince: Int, flash: Float, lastFlash: Float, cameraJump: Bool) -> Bool {
        if framesSince >= calmEvery || cameraJump { return true }
        return flash > 0.001 || abs(flash - lastFlash) > 0.0005
    }
    /// Mip level for a roughness (0 sharp ... 1 the 1 px average).
    static func lod(roughness r: Float) -> Float { min(max(r, 0), 1) * Float(envMips - 1) * 0.85 }

    /// Lookups, included early (the surfaces, the fog and the figures use them).
    static var commonMSL: String {
        """
        // ---- Realism: sky IBL lookups (BBSIIBL) ----
        constant float IBL_MIPS = \(envMips).0;
        static float iblSpec(texturecube<float> env, float3 r, float rough) {
            constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
            return env.sample(s, r, level(saturate(rough) * (IBL_MIPS - 1.0) * 0.85)).r;
        }
        static float iblIrr(texturecube<float> irr, float3 n) {
            constexpr sampler s(filter::linear, address::clamp_to_edge);
            return irr.sample(s, n).r;
        }
        static float3 iblFaceDir(uint face, float2 st) {
            float s = st.x, t = st.y;
            float3 d = face == 0u ? float3(1.0, -t, -s) : face == 1u ? float3(-1.0, -t, s)
                     : face == 2u ? float3(s, 1.0, t) : face == 3u ? float3(s, -1.0, -t)
                     : face == 4u ? float3(s, -t, 1.0) : float3(-s, -t, -1.0);
            return normalize(d);
        }
        """
    }

    /// The two compute passes (after the volumetric sky: they use its cloud field and sky model).
    static let kernelsMSL = #"""
    // ---- Realism: sky IBL bake (env cube + irradiance cube) ----
    kernel void bbsi_ibl_env(constant U& u [[buffer(0)]], constant VU& v [[buffer(1)]],
                             texturecube<half, access::write> env [[texture(0)]],
                             texture3d<float> shape [[texture(1)]], texture3d<float> detail [[texture(2)]],
                             uint3 gid [[thread_position_in_grid]]) {
        uint N = env.get_width();
        if (gid.x >= N || gid.y >= N || gid.z >= 6u) return;
        constexpr sampler rs(filter::linear, address::repeat);
        float3 r = iblFaceDir(gid.z, (float2(gid.xy) + 0.5) / float(N) * 2.0 - 1.0);
        float aspect = u.resTime.x / max(u.resTime.y, 1.0);
        float t = u.resTime.z;
        bool v360 = v.h.w > 0.5;
        float3 ro = v360 ? v.h.xyz : float3(0.0, 0.25, v.c.x);
        float dark = v360 ? min(u.cover.w, 0.30) : u.cover.w;
        float haze = u.air.y, rain = u.air.x, tower = u.cover.z, flash = u.bolt.z;
        float2 sunSP = float2((u.sun.x - 0.5) * aspect * 2.0, (HORIZON - u.sun.y) * 2.0);
        float3 sd = normalize(float3(sunSP.x, max(sunSP.y, 0.03), 1.7));
        float sunI = mix(0.30, 1.0, u.sun.w) * (1.0 - 0.55 * dark);
        float cscale = max(v.c.z, 0.25);
        float top = vcTop(tower, u.cover.y);
        float3 wind = float3(u.windv.x, 0.0, u.windv.y) * 0.45 * u.misc.z + float3(u.misc.x * 1.7, 0.0, u.misc.y * 1.7);
        float evo = t * (u.windv.w > 0.5 ? 0.003 : 0.011);
        float3 boltL = v360 ? float3(u.bolt.x * 0.6 + ro.x, VC_BASE + 0.9 * VC_ALT, u.bolt.y * 0.42 + ro.z)
                            : float3(u.bolt.x * 0.6, VC_BASE + 0.9 * VC_ALT, u.bolt.y * 0.42 + v.c.x);
        float skyL = vSkyRad(r, sd, sunI, haze, rain, v360) * (1.0 - 0.45 * dark);
        float L = 0.0, T = 1.0;
        if (r.y > 0.02) {
            float t0 = (VC_BASE - ro.y) / r.y;
            float t1 = min((top - ro.y) / r.y, t0 + 8.0 * VC_ALT);
            if (t0 < 60.0 * VC_ALT) {
                float dt = (t1 - t0) / 10.0;
                float tt = t0 + dt * 0.5;
                for (int i = 0; i < 10; i++) {
                    if (T < 0.03) break;
                    float3 p = ro + r * tt;
                    float covL = mix(u.cover.x, u.cover.y, smoothstep(3.0, 30.0, tt));
                    float d = vCloud(p, covL, top, wind, evo, shape, detail, rs, false, cscale);
                    if (d > 0.002) {
                        float h = saturate((p.y - VC_BASE) / (top - VC_BASE));
                        // A cloud deck seen from below: its own diffuse light (dark cores, glowing thin spots).
                        float S = (0.05 + sunI * 0.30) * (0.35 + 0.65 * h) + sunI * 0.25 * exp(-d * 2.0);
                        if (flash > 0.001) {
                            float db = length(boltL - p);
                            S += flash * 14.0 * exp(-db / 4.5) / (1.0 + db * db * 0.05);
                        }
                        float ext = exp(-d * VC_SIG * dt);
                        L += T * S * (1.0 - ext);
                        T *= ext;
                    }
                    tt += dt;
                }
                float fogT = exp(-t0 * (0.020 + 0.025 * haze + 0.02 * rain) / VC_ALT);
                L *= fogT;
                T = mix(1.0, T, fogT);
            }
        } else if (r.y < -0.02 && v.c.y < 4.5) {
            // Below the horizon: the dark wet plain, a dim mirror of the sky glow, bounce from the flash.
            float3 m = float3(r.x, -r.y, r.z);
            skyL = 0.05 * (vSkyRad(float3(0.0, 1.0, 0.0), sd, sunI, haze, rain, false) + flash * 0.55)
                 + 0.25 * vSkyRad(m, sd, sunI, haze, rain, v360) * saturate(0.45 + rain * 1.2);
        }
        float c = skyL * T + L;
        env.write(half4(half(isfinite(c) ? c : 0.0), 0.0h, 0.0h, 1.0h), uint2(gid.xy), gid.z);
    }

    kernel void bbsi_ibl_irr(texturecube<float> env [[texture(0)]], texturecube<half, access::write> irr [[texture(1)]],
                             uint3 gid [[thread_position_in_grid]]) {
        uint N = irr.get_width();
        if (gid.x >= N || gid.y >= N || gid.z >= 6u) return;
        constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
        float3 n = iblFaceDir(gid.z, (float2(gid.xy) + 0.5) / float(N) * 2.0 - 1.0);
        float3 up = abs(n.y) < 0.95 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0);
        float3 tx = normalize(cross(up, n)), ty = cross(n, tx);
        float sum = 0.0;
        // 48 cosine-weighted directions (Fibonacci spiral on the hemisphere), from a blurred level of the sky.
        for (int i = 0; i < 48; i++) {
            float u1 = (float(i) + 0.5) / 48.0;
            float ph = float(i) * 2.39996323;
            float sr = sqrt(u1);
            float3 d = tx * (sr * cos(ph)) + ty * (sr * sin(ph)) + n * sqrt(1.0 - u1);
            sum += env.sample(s, d, level(2.0)).r;
        }
        irr.write(half4(half(sum / 48.0), 0.0h, 0.0h, 1.0h), uint2(gid.xy), gid.z);
    }
    """#
}
#endif
