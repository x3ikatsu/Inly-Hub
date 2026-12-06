// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public Bloodbook realism step 3: froxel volumetric fog and lit 3D rain (Marketing's SPEC §5). Inly's own code.
// - Froxel fog: a camera-aligned volume (froxX x froxY cells across the screen, froxZ slices spread exponentially
//   from `near` to `far` km). A compute pass injects fog density (a thick layer on the wet plain that thins with
//   height, a thin air haze above, more in rain, slowly drifting) and the light it scatters: the sky, the moon/sun
//   (Henyey-Greenstein) and the lightning strike, shadowed by the architecture, so a flash shows light volumes and
//   the forms cut shadow shafts through the mist. A second pass integrates the slices front to back
//   (in-scatter, transmittance); the composite looks each pixel up at its own depth (the scene's alpha), so near
//   forms stay crisp and far ones dissolve into one tone at the horizon.
// - Rain: drops on nested cylinders around the camera (4 to 34 m), streaked by a 1/48 s shutter, falling with sim
//   time (they rise in Enough), slanting with the wind, hidden behind nearer surfaces (scene depth), and lit by
//   the sky and the flash (bright when you look toward the strike: forward scattering in the drops). The old
//   screen-space streaks stay only as faint far layers. Reduce Motion slows the fall like before.
// No new flashes or rates: the light follows the existing strike envelope and its caps.

import Foundation

#if !INLY_ADMIN
nonisolated enum BBSIAtmos {
    // MARK: Froxels
    static let froxX = 40, froxY = 72, froxZ = 48
    static let near = 0.008, far = 32.0   // km

    /// Depth (km) at the start of slice z (z may be fractional; z = froxZ is `far`).
    static func sliceDepth(_ z: Double) -> Double { near * pow(far / near, z / Double(froxZ)) }
    /// Texture coordinate (0...1) of the integrated volume for a surface at `depth` km.
    /// Integrated slice z holds the fog from the camera to the far edge of slice z.
    static func sliceCoord(depth: Double) -> Double {
        let d = max(depth.isFinite ? depth : far, 1e-6)
        let s = log(d / near) / log(far / near) * Double(froxZ) - 1
        return min(max((s + 0.5) / Double(froxZ), 0), 1)
    }

    // MARK: Fog density (per km)
    static let groundSigma = 0.14
    static let groundScale = 0.10   // km
    static let airSigma = 0.006
    static let airScale = 1.2
    static let rainBoost = 1.5
    static func density(height y: Double, rain: Double) -> Double {
        let h = max(y, 0)
        return (groundSigma * exp(-h / groundScale) + airSigma * exp(-h / airScale)) * (1 + rainBoost * min(max(rain, 0), 1))
    }

    // MARK: Rain
    static let rainRadii: [Double] = [0.004, 0.009, 0.018, 0.034]   // km
    static let rainSpacing = 0.6          // m between drop columns
    static let rainCellHeight = 1.3       // m
    static let rainFall = 8.5             // m/s
    static let rainWidth = 0.0025         // m
    static let rainShutter = 1.0 / 48.0   // s (streak = fall * shutter)
    /// Columns around a layer: a whole number, so the ring closes with no seam.
    static func rainColumns(radius: Double) -> Int { max(8, Int((2 * Double.pi * radius * 1000 / rainSpacing).rounded())) }
    static var streakLength: Double { rainFall * rainShutter }

    // MARK: Temporal reuse
    /// Reuse last frame's froxels (half are re-lit each frame) unless a flash is lit or the camera moved far (km).
    static func canReuse(flash: Float, prevPos: SIMD3<Float>, pos: SIMD3<Float>) -> Bool {
        let d = prevPos - pos
        return flash < 0.001 && (d * d).sum() < 0.02 * 0.02
    }

    // MARK: Metal
    /// Constants and the slice lookup, included early (the composite uses them).
    static var commonMSL: String {
        func f(_ v: Double) -> String { String(format: "%.9g", v) }
        let cols = rainRadii.map { "\(rainColumns(radius: $0)).0" }.joined(separator: ", ")
        let radii = rainRadii.map { f($0) }.joined(separator: ", ")
        return """
        // ---- Realism step 3: froxel fog and rain (BBSIAtmos) ----
        #define BBSI_ATMOS 1
        constant int FROX_X = \(froxX), FROX_Y = \(froxY), FROX_Z = \(froxZ);
        constant float FROX_NEAR = \(f(near)), FROX_FAR = \(f(far));
        constant float ATM_GROUND_SIG = \(f(groundSigma)), ATM_GROUND_H = \(f(groundScale));
        constant float ATM_AIR_SIG = \(f(airSigma)), ATM_AIR_H = \(f(airScale)), ATM_RAIN_BOOST = \(f(rainBoost));
        constant float RAIN_R[4] = { \(radii) };
        constant float RAIN_N[4] = { \(cols) };
        constant float RAIN_SPACING = \(f(rainSpacing)), RAIN_CELL_H = \(f(rainCellHeight)), RAIN_FALL = \(f(rainFall));
        constant float RAIN_W = \(f(rainWidth)), RAIN_LEN = \(f(streakLength));
        static float atmosSliceDepth(float z) { return FROX_NEAR * pow(FROX_FAR / FROX_NEAR, z / float(FROX_Z)); }
        static float atmosSliceCoord(float depth) {
            float d = max(isfinite(depth) ? depth : FROX_FAR, 1e-6);
            float s = log(d / FROX_NEAR) / log(FROX_FAR / FROX_NEAR) * float(FROX_Z) - 1.0;
            return saturate((s + 0.5) / float(FROX_Z));
        }
        static float atmosDensity(float y, float rain) {
            float h = max(y, 0.0);
            return (ATM_GROUND_SIG * exp(-h / ATM_GROUND_H) + ATM_AIR_SIG * exp(-h / ATM_AIR_H)) * (1.0 + ATM_RAIN_BOOST * saturate(rain));
        }
        """
    }

    /// The two compute passes, included after the volumetric sky (they use its structs and light functions).
    static let kernelsMSL = #"""
    // ---- Realism step 3: froxel inject + integrate ----
    kernel void bbsi_froxel_inject(constant U& u [[buffer(0)]], constant VU& v [[buffer(1)]],
                                   constant float4* pc [[buffer(2)]],   // last frame's camera: e, f, g, pos (w reuse), (lens, aspect, horizon, parity)
                                   texture3d<half, access::write> outV [[texture(0)]],
                                   texture3d<float> prevV [[texture(1)]],
                                   texturecube<float> envC [[texture(2)]], texturecube<float> irrC [[texture(3)]],
                                   uint3 gid [[thread_position_in_grid]]) {
        if (gid.x >= uint(FROX_X) || gid.y >= uint(FROX_Y) || gid.z >= uint(FROX_Z)) return;
        bool iblA = v.b.y > 0.5;
        float2 uv = (float2(gid.xy) + 0.5) / float2(FROX_X, FROX_Y);
        float aspect = u.resTime.x / u.resTime.y;
        bool v360 = v.h.w > 0.5;
        float lens = max(u.living.x, 1.0);
        float3 rd, ro;
        if (v360) {
            float2 sc = float2((uv.x - 0.5) * aspect * 2.0, (0.5 - uv.y) * 2.0) / lens;
            rd = normalize(v.e.xyz * sc.x + v.f.xyz * sc.y + v.g.xyz * 1.7);
            ro = v.h.xyz;
        } else {
            rd = normalize(float3((uv.x - 0.5) * aspect * 2.0, (HORIZON - uv.y) * 2.0, 1.7));
            ro = float3(0.0, 0.25, v.c.x);
        }
        float d = atmosSliceDepth(float(gid.z) + 0.5);
        float3 p = ro + rd * d;
        if (p.y < 0.0) { outV.write(half4(0.0), gid); return; }
        // Temporal reuse: half the froxels (alternating checkerboard) take last frame's value, re-projected.
        if (pc[3].w > 0.5 && ((gid.x + gid.y + gid.z + uint(pc[4].w)) & 1u) == 1u) {
            float3 rel = p - pc[3].xyz;
            float dist = length(rel);
            float3 dirP = rel / max(dist, 1e-6);
            float zP = dot(dirP, pc[2].xyz);
            if (zP > 0.05) {
                float2 scP = float2(dot(dirP, pc[0].xyz), dot(dirP, pc[1].xyz)) / zP * 1.7 * pc[4].x;
                float3 tc = float3(scP.x / (pc[4].y * 2.0) + 0.5, pc[4].z - scP.y * 0.5,
                                   log(max(dist, 1e-6) / FROX_NEAR) / log(FROX_FAR / FROX_NEAR));
                if (all(tc > 0.0) && all(tc < 1.0)) {
                    constexpr sampler ls(filter::linear, address::clamp_to_edge);
                    { float4 pv = prevV.sample(ls, tc);
                      if (all(isfinite(pv))) { outV.write(half4(clamp(pv, 0.0, 6.0e4)), gid); return; } }
                    // Non-finite history: fall through and recompute this froxel.
                }
            }
        }
        float t = u.resTime.z;
        float rain = u.air.x, haze = u.air.y;
        float2 drift = float2(u.windv.x, u.windv.y) * 0.3 + float2(t * 0.004, t * 0.0015) * (1.0 - u.windv.w) + v.x14.yz * 2.2;   // + the mist's own wander (H3r)
        float n = 0.55 + 0.9 * vnoise(p.xz * 2.2 + drift + float2(p.y * 6.0, 0.0)) * (0.6 + 0.4 * vnoise(p.xz * 9.0 - drift * 2.0));
        float sig = atmosDensity(p.y, rain) * n * (0.8 + 0.6 * haze);
        float dark = v360 ? min(u.cover.w, 0.30) : u.cover.w;
        float2 sunSP = float2((u.sun.x - 0.5) * aspect * 2.0, (HORIZON - u.sun.y) * 2.0);
        float3 sd = normalize(float3(sunSP.x, max(sunSP.y, 0.03), 1.7));
        float sunI = mix(0.30, 1.0, u.sun.w) * (1.0 - 0.55 * dark);
        // Light on the mist: the storm overhead (the IBL irradiance looking up) and the horizon glow along the view.
        float L = iblA ? 0.5 * (iblIrr(irrC, float3(0.0, 1.0, 0.0)) + iblSpec(envC, normalize(float3(rd.x, 0.12, rd.z)), 0.7))
                       : 0.5 * (vSkyRad(float3(0.0, 1.0, 0.0), sd, sunI, haze, rain, false)
                       + vSkyRad(normalize(float3(rd.x, 0.12, rd.z)), sd, sunI, haze, rain, false)) * (1.0 - 0.55 * dark);
        L += sunI * vHG(dot(rd, sd), 0.5) * 4.0 * (1.0 - 0.6 * dark);
        float flash = u.bolt.z;
        if (flash > 0.001) {
            float3 boltL = v360 ? float3(u.bolt.x * 0.6 + ro.x, VC_BASE + 0.9 * VC_ALT, u.bolt.y * 0.42 + ro.z)
                                : float3(u.bolt.x * 0.6, VC_BASE + 0.9 * VC_ALT, u.bolt.y * 0.42 + v.c.x);
            float3 lv = boltL - p;
            float dl = length(lv);
            float3 l = lv / max(dl, 1e-4);
            bool shadowed = (v.c.y < 4.5) && archOccluded(p, l, dl, archSeedA(v.d.z, v.x13.x), ro);
            float I = flash * 70.0 / (dl * dl + 0.8) * (shadowed ? 0.0 : 1.0);
            L += I * vHG(dot(rd, l), 0.35) * 3.14159265;
        }
        float sl = sig * L; sl = isfinite(sl) ? clamp(sl, 0.0, 6.0e4) : 0.0;
        float sg = isfinite(sig) ? clamp(sig, 0.0, 6.0e4) : 0.0;
        outV.write(half4(half(sl), half(sg), 0.0h, 0.0h), gid);
    }

    kernel void bbsi_froxel_integrate(texture3d<half, access::read> inV [[texture(0)]],
                                      texture3d<half, access::write> outV [[texture(1)]],
                                      uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= uint(FROX_X) || gid.y >= uint(FROX_Y)) return;
        float T = 1.0, S = 0.0;
        for (int z = 0; z < FROX_Z; z++) {
            float dz = atmosSliceDepth(float(z + 1)) - atmosSliceDepth(float(z));
            half4 s = inV.read(uint3(gid, uint(z)));
            float sig = float(s.g);
            float Ts = exp(-sig * dz);
            S += T * (sig > 1e-6 ? float(s.r) / sig : 0.0) * (1.0 - Ts);
            T *= Ts;
            outV.write(half4(half(S), half(T), 0.0h, 0.0h), uint3(gid, uint(z)));
        }
    }
    """#
}
#endif
