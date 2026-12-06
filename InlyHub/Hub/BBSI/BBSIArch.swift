// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public Bloodbook realism step 2: architecture and wet ground (Marketing's SPEC §4). Inly's own code and geometry,
// no assets, no outside services.
// - The world gets surfaces: cold, empty, scaleless concrete forms (long walls, slab monoliths, low blocks, some on
//   stepped plinths) standing on a wet plain under the storm. They are analytic boxes laid out on an infinite grid
//   (one cell, at most one form and its plinth), traced exactly in the volumetric pass, so they cost a handful of
//   ray/box tests per pixel, never alias, and stay put while the camera flies through the sky.
// - Lit physically (one hue, luminance only): GGX specular + Lambert diffuse, Schlick Fresnel, wet streaks that
//   lower the roughness, contact AO at the base. Lights: the lightning strike as a point light inside the cloud
//   (it casts hard shadows from the forms onto the ground and onto each other), the moon/sun through the cloud
//   shadows, and the sky as image-based light (sky radiance for diffuse; the live cloud frame for reflections).
// - Wet ground: dark stone with sheets of standing water (puddle mask), wind ruffle on the water, mirror
//   reflections of the real forms (traced) and of the actual clouds and flash (the last frame, re-projected).
// - A corridor |x| < corridorHalf stays clear for the straight Deeper flight, and any form the camera comes close
//   to is skipped, so the camera never flies into a wall.
// The layout lives here once: the Metal below is generated from these constants and HubSuite checks the Swift
// mirror (no Metal on Linux).

import Foundation

#if !INLY_ADMIN
nonisolated enum BBSIArch {
    /// Grid cell, km. One form (and maybe a plinth) per occupied cell.
    static let cell: Float = 1.7
    /// Fraction of cells left empty (open wet plain).
    static let emptyFraction: Float = 0.45
    /// Half-width of the always-clear Deeper flight corridor around x = 0, km.
    static let corridorHalf: Float = 0.6
    /// Cells traced along a ray (range = traceCells * cell).
    static let traceCells = 14
    /// Tallest form, km (a monolith can reach the cloud base at 1.4 km).
    static let maxHeight: Float = 1.6
    /// The camera never comes closer than this to a drawn form, km (closer forms are skipped).
    static let cameraClearance: Float = 0.06
    /// Lamps: the fraction of walls and monoliths that carry a slit light, its HDR luminance, the chance a lamp lights
    /// in a flicker pulse, and the luminance of the pool it throws on the wet ground.
    static let lampFraction: Float = 0.5
    static let lampIntensity: Float = 2.4
    static let lampGate: Float = 0.62
    static let lampGlow: Float = 0.16

    enum Kind: Int { case wall = 0, monolith = 1, block = 2 }

    struct Box: Equatable {
        var center: SIMD2<Float>   // x, z km (base at y = 0)
        var half: SIMD2<Float>     // half extents x, z (local, before yaw)
        var height: Float
        var yaw: Float
        var kind: Kind
        var plinth: SIMD3<Float>?  // half x, half z, height (same centre and yaw)
        /// Radius of the footprint (plinth included).
        var radius: Float {
            let p = plinth.map { SIMD2($0.x, $0.y) } ?? half
            let h = SIMD2(max(half.x, p.x), max(half.y, p.y))
            return (h.x * h.x + h.y * h.y).squareRoot()
        }
    }

    /// The same integer hash as the Metal (lowbias32).
    static func hash(_ v: UInt32) -> UInt32 {
        var x = v
        x ^= x >> 16; x = x &* 0x7feb_352d
        x ^= x >> 15; x = x &* 0x846c_a68b
        x ^= x >> 16
        return x
    }

    static func rand(_ i: Int32, _ j: Int32, _ seed: UInt32, _ k: UInt32) -> Float {
        let a = UInt32(bitPattern: i) &* 73_856_093
        let b = UInt32(bitPattern: j) &* 19_349_663
        let c = seed &* 83_492_791
        let d = k &* 2_654_435_761
        return Float(hash(a ^ b ^ c ^ d)) / 4_294_967_296.0
    }

    /// The world's layout seed from its level seed (VU d.z): each Deeper world has its own forms.
    static func seed(level: Float) -> UInt32 { UInt32(min(abs(level) * 977.0, 4_000_000_000.0)) }
    /// Zoey's affection (BBSIAffection) in the layout seed: bit 3 marks it, bits 0-2 hold the band (0 cold ... 7
    /// warm). Cold worlds close in (fewer empty cells, taller forms); warm ones open out a little.
    static func seed(level: Float, affection: Float) -> UInt32 {
        let band = UInt32(min(max(affection.isFinite ? affection : 0.5, 0), 1) * 7 + 0.5)
        return (seed(level: level) & ~15) | 8 | band
    }
    /// (empty fraction, height scale) for a layout seed.
    static func shape(seed: UInt32) -> (empty: Float, height: Float) {
        guard seed & 8 != 0 else { return (emptyFraction, 1) }
        let w = BBSIAffection.world(Float(seed & 7) / 7)
        return (w.archEmpty, w.archHeight)
    }

    /// The form in grid cell (i, j), or nil (empty plain, or inside the flight corridor).
    static func box(i: Int32, j: Int32, seed: UInt32) -> Box? {
        func r(_ k: UInt32) -> Float { rand(i, j, seed, k) }
        let sh = shape(seed: seed)
        if r(0) < sh.empty { return nil }
        let kr = r(1)
        let kind: Kind = kr < 0.40 ? .wall : (kr < 0.85 ? .monolith : .block)
        var half: SIMD2<Float>, height: Float
        switch kind {
        case .wall: half = SIMD2(0.22 + 0.36 * r(2), 0.025 + 0.03 * r(3)); height = 0.12 + 0.35 * r(4)
        case .monolith: half = SIMD2(0.07 + 0.16 * r(2), 0.035 + 0.07 * r(3)); height = 0.35 + 1.25 * r(4) * r(4)
        case .block: half = SIMD2(0.12 + 0.20 * r(2), 0.12 + 0.20 * r(3)); height = 0.06 + 0.12 * r(4)
        }
        height = min(height * sh.height, maxHeight)
        let yaw = r(5) * Float.pi
        var plinth: SIMD3<Float>? = nil
        if r(7) < 0.55 {
            let g = 0.04 + 0.06 * r(8)
            plinth = SIMD3(half.x + g, half.y + g, 0.012 + 0.02 * r(9))
        }
        var b = Box(center: .zero, half: half, height: height, yaw: yaw, kind: kind, plinth: plinth)
        let rad = b.radius
        let room = max(cell * 0.5 - rad - 0.02, 0)
        b.center = SIMD2((Float(i) + 0.5) * cell + (r(6) * 2 - 1) * room,
                         (Float(j) + 0.5) * cell + (r(10) * 2 - 1) * room)
        if abs(b.center.x) - rad < corridorHalf { return nil }
        return b
    }

    // MARK: Metal
    static var msl: String {
        func f(_ v: Float) -> String { String(format: "%.9g", Double(v)) }
        return """
        // ---- Realism step 2: architecture (BBSIArch; generated from the Swift layout) ----
        constant float ARCH_CELL = \(f(cell));
        constant float ARCH_EMPTY = \(f(emptyFraction));
        constant float ARCH_CORRIDOR = \(f(corridorHalf));
        constant int ARCH_CELLS = \(traceCells);
        constant float ARCH_MAXH = \(f(maxHeight));
        constant float ARCH_CLEAR = \(f(cameraClearance));
        constant float ARCH_LAMP_GLOW = \(f(lampGlow));
        static uint archHash(uint x) {
            x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15; x *= 0x846ca68bu; x ^= x >> 16;
            return x;
        }
        static float archRand(int i, int j, uint seed, uint k) {
            uint h = archHash((uint(i) * 73856093u) ^ (uint(j) * 19349663u) ^ (seed * 83492791u) ^ (k * 2654435761u));
            return float(h) / 4294967296.0;
        }
        static uint archSeed(float level) { return uint(min(abs(level) * 977.0, 4.0e9)); }
        // Zoey's affection in the layout (BBSIArch.seed(level:affection:)): bit 3 marks it, bits 0-2 the band.
        static uint archSeedA(float level, float aff) {
            uint band = uint(clamp(isfinite(aff) ? aff : 0.5, 0.0, 1.0) * 7.0 + 0.5);
            return (archSeed(level) & ~15u) | 8u | band;
        }
        static float2 archShape(uint seed) {
            if ((seed & 8u) == 0u) return float2(ARCH_EMPTY, 1.0);
            float t = float(seed & 7u) / 7.0;
            return float2(\(f(BBSIAffection.world(0).archEmpty)) + (\(f(BBSIAffection.world(1).archEmpty)) - \(f(BBSIAffection.world(0).archEmpty))) * t,
                          \(f(BBSIAffection.world(0).archHeight)) + (\(f(BBSIAffection.world(1).archHeight)) - \(f(BBSIAffection.world(0).archHeight))) * t);
        }
        struct ArchBox { float2 c; float2 hf; float h; float yaw; float kind; float3 pl; bool ok; };
        static ArchBox archBox(int i, int j, uint seed) {
            ArchBox b; b.ok = false; b.pl = float3(0.0); b.c = float2(0.0); b.hf = float2(0.0); b.h = 0.0; b.yaw = 0.0; b.kind = 0.0;
            float2 shp = archShape(seed);
            if (archRand(i, j, seed, 0u) < shp.x) return b;
            float kr = archRand(i, j, seed, 1u);
            float r2 = archRand(i, j, seed, 2u), r3 = archRand(i, j, seed, 3u), r4 = archRand(i, j, seed, 4u);
            if (kr < 0.40) { b.kind = 0.0; b.hf = float2(0.22 + 0.36 * r2, 0.025 + 0.03 * r3); b.h = 0.12 + 0.35 * r4; }
            else if (kr < 0.85) { b.kind = 1.0; b.hf = float2(0.07 + 0.16 * r2, 0.035 + 0.07 * r3); b.h = 0.35 + 1.25 * r4 * r4; }
            else { b.kind = 2.0; b.hf = float2(0.12 + 0.20 * r2, 0.12 + 0.20 * r3); b.h = 0.06 + 0.12 * r4; }
            b.h = min(b.h * shp.y, ARCH_MAXH);
            b.yaw = archRand(i, j, seed, 5u) * 3.14159265;
            float2 ext = b.hf;
            if (archRand(i, j, seed, 7u) < 0.55) {
                float g = 0.04 + 0.06 * archRand(i, j, seed, 8u);
                b.pl = float3(b.hf + g, 0.012 + 0.02 * archRand(i, j, seed, 9u));
                ext = max(ext, b.pl.xy);
            }
            float rad = length(ext);
            float room = max(ARCH_CELL * 0.5 - rad - 0.02, 0.0);
            b.c = float2((float(i) + 0.5) * ARCH_CELL + (archRand(i, j, seed, 6u) * 2.0 - 1.0) * room,
                         (float(j) + 0.5) * ARCH_CELL + (archRand(i, j, seed, 10u) * 2.0 - 1.0) * room);
            b.ok = abs(b.c.x) - rad >= ARCH_CORRIDOR;
            return b;
        }
        // Ray vs a yawed box standing on y = 0. Returns t (or 1e5) and the world normal.
        static float archSlab(float3 ro, float3 rd, float2 c, float yaw, float3 hf, float tMax, thread float3 &n) {
            float cs = cos(yaw), sn = sin(yaw);
            float3 o = ro - float3(c.x, hf.z * 0.5, c.y);
            float3 lo = float3(cs * o.x + sn * o.z, o.y, -sn * o.x + cs * o.z);
            float3 ld = float3(cs * rd.x + sn * rd.z, rd.y, -sn * rd.x + cs * rd.z);
            float3 e = float3(hf.x, hf.z * 0.5, hf.y);
            float3 inv = 1.0 / select(ld, float3(1e-6), abs(ld) < 1e-6);
            float3 t1 = (-e - lo) * inv, t2 = (e - lo) * inv;
            float3 tn = min(t1, t2), tf = max(t1, t2);
            float tN = max(max(tn.x, tn.y), tn.z), tF = min(min(tf.x, tf.y), tf.z);
            if (tN > tF || tF < 0.0 || tN < 0.0 || tN > tMax) return 1e5;
            float3 ln = tN == tn.x ? float3(-sign(ld.x), 0, 0) : (tN == tn.y ? float3(0, -sign(ld.y), 0) : float3(0, 0, -sign(ld.z)));
            n = float3(cs * ln.x - sn * ln.z, ln.y, sn * ln.x + cs * ln.z);
            return tN;
        }
        static bool archNearCam(ArchBox b, float3 cam) {
            float cs = cos(b.yaw), sn = sin(b.yaw);
            float2 o = cam.xz - b.c;
            float2 l = abs(float2(cs * o.x + sn * o.y, -sn * o.x + cs * o.y));
            float2 hf = max(b.hf, b.pl.xy);
            return l.x < hf.x + ARCH_CLEAR && l.y < hf.y + ARCH_CLEAR && cam.y < b.h + ARCH_CLEAR;
        }
        struct ArchHit { float t; float3 n; float3 p; float h; float kind; float2 c; float yaw; float2 hf; };
        // Exact trace through the grid (2D DDA), nearest form first. `cam` skips forms the camera is at.
        static ArchHit archTrace(float3 ro, float3 rd, float tMax, uint seed, float3 cam, int cells = ARCH_CELLS) {
            ArchHit hit; hit.t = 1e5; hit.n = float3(0, 1, 0); hit.p = float3(0.0); hit.h = 0.0; hit.kind = 0.0; hit.c = float2(0.0); hit.yaw = 0.0; hit.hf = float2(0.0);
            float2 p = ro.xz / ARCH_CELL;
            int2 cl = int2(floor(p));
            float2 d = rd.xz;
            int2 stp = int2(d.x >= 0.0 ? 1 : -1, d.y >= 0.0 ? 1 : -1);
            float2 inv = 1.0 / max(abs(d), float2(1e-6));
            float2 nxt = (float2(cl) + float2(stp > 0) - p) * float2(stp) * inv * ARCH_CELL;
            float2 dl = inv * ARCH_CELL;
            float tCell = 0.0;
            for (int k = 0; k < ARCH_CELLS; k++) {
                if (k >= cells || tCell > tMax || tCell > hit.t) break;
                if (ro.y + rd.y * tCell > ARCH_MAXH && rd.y >= 0.0) break;
                ArchBox b = archBox(cl.x, cl.y, seed);
                if (b.ok && !archNearCam(b, cam)) {
                    float3 n;
                    float t = archSlab(ro, rd, b.c, b.yaw, float3(b.hf, b.h), min(tMax, hit.t), n);
                    if (t < hit.t) { hit.t = t; hit.n = n; hit.h = b.h; hit.kind = b.kind; hit.c = b.c; hit.yaw = b.yaw; hit.hf = b.hf; }
                    if (b.pl.z > 0.0) {
                        float tp = archSlab(ro, rd, b.c, b.yaw, b.pl, min(tMax, hit.t), n);
                        if (tp < hit.t) { hit.t = tp; hit.n = n; hit.h = b.pl.z; hit.kind = 3.0; hit.c = b.c; hit.yaw = b.yaw; hit.hf = b.pl.xy; }
                    }
                }
                tCell = min(nxt.x, nxt.y);
                if (nxt.x < nxt.y) { nxt.x += dl.x; cl.x += stp.x; } else { nxt.y += dl.y; cl.y += stp.y; }
            }
            hit.p = ro + rd * hit.t;
            return hit;
        }
        static bool archOccluded(float3 p, float3 dir, float dist, uint seed, float3 cam) {
            return archTrace(p, dir, dist, seed, cam, ARCH_CELLS / 2).t < dist;   // shadows: the near half of the range
        }
        // ---- Lamps (Ry: lights in the world, so the wet ground has something to mirror, and the dark has something to
        // flicker). Some walls and monoliths carry one cold slit light on a long face. `lf` = (dark-hold amount, flicker
        // pulse, pulse index, _). On a normal night every lamp is steady. In a dark hold the lamps follow the global
        // pulse, each gated by its own luck per pulse, so nothing strobes faster than the pulses (BBSIUnease).
        constant float ARCH_LAMP_I = \(f(lampIntensity));
        static bool archHasLamp(int2 cl, uint seed, float kind) { return kind < 1.5 && archRand(cl.x, cl.y, seed, 11u) < \(f(lampFraction)); }
        static float archLampK(int2 cl, uint seed, float4 lf, float t) {
            if (lf.x < 0.001) return 1.0;
            float gate = step(archRand(cl.x, cl.y, seed ^ (uint(lf.z) * 2654435761u), 13u), \(f(lampGate)));
            float buzz = 0.86 + 0.14 * archRand(cl.x, cl.y, seed, 100u + uint(t * 30.0) % 4096u);   // a failing filament
            return mix(1.0, lf.y * gate * buzz, lf.x);
        }
        // The lamp's slit in local box space: x offset, y start, y length, half width, face (+1 or -1 along local z).
        static float4 archLampSlit(int2 cl, uint seed, float2 hf, float h) {
            float lx = (archRand(cl.x, cl.y, seed, 16u) * 2.0 - 1.0) * hf.x * 0.6;
            float len = clamp(h * 0.22, 0.03, 0.30);
            float y0 = h * (0.12 + 0.50 * archRand(cl.x, cl.y, seed, 17u));
            return float4(lx, y0, len, 0.006 + 0.010 * archRand(cl.x, cl.y, seed, 18u));
        }
        static float archLampFace(int2 cl, uint seed) { return archRand(cl.x, cl.y, seed, 12u) < 0.5 ? 1.0 : -1.0; }
        // Emission (HDR luminance) of the lamp where a ray hit a form.
        static float archLamp(ArchHit h, uint seed, float4 lf, float t) {
            int2 cl = int2(floor(h.c / ARCH_CELL));
            if (!archHasLamp(cl, seed, h.kind)) return 0.0;
            float cs = cos(h.yaw), sn = sin(h.yaw);
            float3 o = h.p - float3(h.c.x, 0.0, h.c.y);
            float3 lp = float3(cs * o.x + sn * o.z, o.y, -sn * o.x + cs * o.z);
            float lnz = -sn * h.n.x + cs * h.n.z;
            if (lnz * archLampFace(cl, seed) < 0.9) return 0.0;
            float4 sl = archLampSlit(cl, seed, h.hf, h.h);
            float m = (1.0 - smoothstep(sl.w * 0.55, sl.w, abs(lp.x - sl.x)))
                    * smoothstep(sl.y - 0.004, sl.y, lp.y) * (1.0 - smoothstep(sl.y + sl.z - 0.004, sl.y + sl.z, lp.y));
            return m > 0.0 ? m * ARCH_LAMP_I * archLampK(cl, seed, lf, t) : 0.0;
        }
        // Contact AO on the ground: distance to the forms in this cell and its neighbours along the main axis. Also the
        // lamps' light pooled on the ground (`glow`, luminance): the nearby lamps, falling off with distance.
        static float archGroundLit(float3 p, uint seed, float3 cam, float4 lf, thread float &glow) {
            int2 cl = int2(floor(p.xz / ARCH_CELL));
            float ao = 1.0;
            glow = 0.0;
            for (int k = 0; k < 5; k++) {
                int2 q = cl + (k == 0 ? int2(0) : (k == 1 ? int2(1, 0) : (k == 2 ? int2(-1, 0) : (k == 3 ? int2(0, 1) : int2(0, -1)))));
                ArchBox b = archBox(q.x, q.y, seed);
                if (!b.ok || archNearCam(b, cam)) continue;
                float cs = cos(b.yaw), sn = sin(b.yaw);
                float2 o = p.xz - b.c;
                float2 l = float2(cs * o.x + sn * o.y, -sn * o.x + cs * o.y);
                float2 hf = max(b.hf, b.pl.xy);
                float2 dd = max(abs(l) - hf, 0.0);
                float dist = length(dd);
                ao = min(ao, 1.0 - 0.75 * exp(-dist / max(0.12 * b.h + 0.01, 0.015)));
                if (archHasLamp(q, seed, b.kind)) {
                    // The pool lies in front of the lit face: on that side of the form, fading away from the base.
                    float face = archLampFace(q, seed);
                    float inFront = smoothstep(-0.04, 0.02, l.y * face - b.hf.y);
                    float4 sl = archLampSlit(q, seed, b.hf, b.h);
                    float across = exp(-abs(l.x - sl.x) / (0.35 + 0.5 * sl.z));
                    float away = exp(-max(l.y * face - b.hf.y, 0.0) / (0.28 + 0.6 * sl.z));
                    glow += ARCH_LAMP_GLOW * inFront * across * away * (sl.z / 0.3 + 0.35) * archLampK(q, seed, lf, 0.0);
                }
            }
            return ao;
        }
        """
    }
}
#endif
