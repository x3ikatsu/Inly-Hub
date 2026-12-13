// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Bloodbook's worn-tape look (Ry, Dec 13 2026: "remove the old, ugly rain effect thing that covers the whole screen in
// BB, and replace it with this one"). The full-screen rain streaks are gone from Bloodbook; the composite pass draws the
// cursed tape's damage over the world instead (the same vhs() pass as BBSITapeFrames / Marketing's tape.py, moved to
// the GPU): luma softness and edge ringing, a 4 px ghost, per-row time-base wobble, the head-switch skew at the bottom,
// a tracking band that rolls through now and then (with its snow), smeared grain and row hum, a slow rolling bar,
// dropouts, flicker and 3 px scan rows.
//
// Two looks, from the two proof tapes (bb-degrade-proof, Dec 12):
//   A  light wear: profile A, a new player (2 opens, 9 minutes, no book found). Grey only, no red.
//   B  worn tape:  profile B, a long-time player (61 opens, 7.5 hours, 3 books). Heavier tracking, more dropouts,
//                  #690008 bleeding off the tracking band, head switch and dropouts, and two #690008 frames about
//                  every 30 s, like the red frames on that tape.
// Shipped default is B (Ry picked B, Dec 13 2026, 3:04 PM ET). In DEBUG, -inlyBBTapeLook A|B picks the other without
// changing the default.
//
// The rain is back on top of the tape, new and in Inly Red only (BBSITapeRain below, BBSI_TAPE_RAIN): fine far sheets,
// mid streaks and a few heavy soft near drops over black, streak length tied to fall speed, a slight lean with gusts,
// caught by the tape (it rides the tape's row wobble, ghosts with it and smears into dashes inside the tracking band),
// ripples on the wet ground, thinner and thicker with the weather. Every rain pixel is #690008 at some opacity, never a
// lighter red. The old white rain code stays in the shader, switched off by BBSI_TAPE, so it is recoverable.
//
// Calm: Reduce Motion freezes the tape (no rolling, no band, no dropouts, no flicker, no red frames) and drops it to
// 35%; Reduce Flashing (or the system Dim Flashing Lights) keeps the slow motion at 60% but removes every flashing
// part: dropouts, flicker, per-frame snow and the red frames. Black stays #000000 (no grain on true black).
// Public Hub only. Admin never compiles any of this (its Bloodbook keeps its own sky untouched).
// Pure Foundation, so the Linux HubSuite runs it.
// (the rain's own header is on BBSITapeRain below)

#if !INLY_ADMIN
import Foundation

nonisolated enum BBSITapeLook: String, Equatable, Sendable, CaseIterable {
    case a = "A"
    case b = "B"

    /// Shipped default: B (Ry, Dec 13 2026).
    static let current: BBSITapeLook = .b

    /// DEBUG launch argument: -inlyBBTapeLook A|B (lowercase works too).
    static let launchArgumentKey = "inlyBBTapeLook"

    /// The look the shader is built with. 'launchValue' is for tests; the app passes nil and, in DEBUG only, reads
    /// -inlyBBTapeLook. Release builds always use 'current'.
    static func resolved(launchValue: String? = nil) -> BBSITapeLook {
        let raw: String?
        if let launchValue {
            raw = launchValue
        } else {
            #if DEBUG
            raw = UserDefaults.standard.string(forKey: launchArgumentKey)
            #else
            raw = nil
            #endif
        }
        if let raw, let look = BBSITapeLook(rawValue: raw.uppercased()) { return look }
        return current
    }

    struct Params: Equatable, Sendable {
        /// Tracking error (tape.py trk). Scales the wobble, the band's pull and the head-switch skew.
        var tracking: Double
        /// Noise level (tape.py noise): grain, row hum, head-switch snow, dropout odds.
        var noise: Double
        /// A tracking band episode can start every this many seconds ...
        var bandEvery: Double
        /// ... with this chance.
        var bandChance: Double
        /// Chance per tape frame (30 fps) of a burst of dropouts.
        var dropouts: Double
        /// #690008 bleed off the band, the head switch and dropouts (0 = grey only).
        var redBleed: Double
        /// Two #690008 frames about every 30 s (tape B's red frames).
        var redFrames: Bool
        /// Overall strength.
        var strength: Double
    }

    var params: Params {
        switch self {
        case .a: Params(tracking: 0.55, noise: 1.0, bandEvery: 7.0, bandChance: 0.6, dropouts: 0.18, redBleed: 0, redFrames: false, strength: 0.85)
        case .b: Params(tracking: 0.85, noise: 1.25, bandEvery: 3.6, bandChance: 0.9, dropouts: 0.32, redBleed: 0.55, redFrames: true, strength: 1.0)
        }
    }

    /// Strength under the accessibility settings (Reduce Motion wins over Reduce Flashing).
    static let calmReduceMotion = 0.35
    static let calmReduceFlashing = 0.6

    /// What survives under each setting. Mirrors 'tapeState' in the MSL below.
    struct Calm: Equatable, Sendable {
        var scale: Double
        var moves: Bool       // rolling bar, tracking band, wobble change frame to frame
        var flashes: Bool     // dropouts, flicker, per-frame snow, red frames
    }

    static func calm(reduceMotion: Bool, reduceFlashing: Bool) -> Calm {
        if reduceMotion { return Calm(scale: calmReduceMotion, moves: false, flashes: false) }
        if reduceFlashing { return Calm(scale: calmReduceFlashing, moves: true, flashes: false) }
        return Calm(scale: 1, moves: true, flashes: true)
    }

    /// Metal for the composite pass (included before it, public builds only). Defines BBSI_TAPE, which also stops
    /// the composite from drawing the rain streaks (screen and 3D).
    var msl: String {
        let p = params
        func f(_ v: Double) -> String { String(format: "%.6g", v) }
        return """
        // ---- Bloodbook worn tape (BBSITapeLook \(rawValue)); replaces the full-screen rain ----
        #define BBSI_TAPE 1
        #define BBSI_TAPE_RAIN 1
        constant float TAPE_TRK = \(f(p.tracking)), TAPE_NOISE = \(f(p.noise));
        constant float TAPE_BAND_EVERY = \(f(p.bandEvery)), TAPE_BAND_CHANCE = \(f(p.bandChance));
        constant float TAPE_DROP = \(f(p.dropouts)), TAPE_BLEED = \(f(p.redBleed)), TAPE_RED_FRAMES = \(p.redFrames ? "1.0" : "0.0");
        constant float TAPE_STRENGTH = \(f(p.strength));
        constant float TAPE_CALM_RM = \(f(Self.calmReduceMotion)), TAPE_CALM_RF = \(f(Self.calmReduceFlashing));
        constant float TAPE_REF_W = 1290.0, TAPE_REF_H = 2796.0;   // the tape's delivery size; offsets are in its pixels
        \(Self.functionsMSL)
        \(BBSITapeRain.msl)
        """
    }

    static let functionsMSL = """
    static float tapeHash(uint a, uint b, uint c) {
        uint h = (a * 1597334677u) ^ (b * 3812015801u) ^ (c * 2654435769u);
        h = h * 747796405u + 2891336453u;
        h = ((h >> ((h >> 28u) + 4u)) ^ h) * 277803737u;
        h = (h >> 22u) ^ h;
        return float(h) * (1.0 / 4294967296.0);
    }
    // About unit-variance noise from three uniforms.
    static float tapeGauss(uint a, uint b, uint c) {
        return (tapeHash(a, b, c) + tapeHash(a, b, c + 101u) + tapeHash(a, b, c + 202u) - 1.5) * 2.0;
    }
    // Smooth 1-D noise (tape.py smooth_noise): a gaussian control point every unit of x, linear between.
    static float tapeSmooth(float x, uint fi, uint salt) {
        float i = floor(x);
        float f = x - i;
        uint ii = uint(int(i) + 65536);
        return mix(tapeGauss(ii, fi, salt), tapeGauss(ii + 1u, fi, salt), f);
    }
    struct TapeState { float fi; float k; bool still; bool calmFlash; };
    // rm: Reduce Motion. rf: Reduce Flashing or Dim Flashing Lights (the composite's u.bolt.w, which is also on under rm).
    static TapeState tapeState(float t, float rm, float rf) {
        TapeState s;
        s.still = rm > 0.5;
        s.calmFlash = s.still || rf > 0.5;
        s.fi = s.still ? 0.0 : floor(abs(t) * 30.0);
        s.k = TAPE_STRENGTH * (s.still ? TAPE_CALM_RM : (rf > 0.5 ? TAPE_CALM_RF : 1.0));
        return s;
    }
    // A tracking band rolls through now and then: hann profile 0..1 at screen row y (0 top), amp in tape pixels.
    static float tapeBand(float y, float t, TapeState s, thread float& amp) {
        amp = 0.0;
        if (s.still) return 0.0;
        float tt = abs(t);
        float ep = floor(tt / TAPE_BAND_EVERY);
        uint e = uint(ep);
        if (tapeHash(e, 11u, 3u) > TAPE_BAND_CHANCE) return 0.0;
        float local = tt - ep * TAPE_BAND_EVERY;
        float dur = mix(0.6, 1.6, tapeHash(e, 12u, 3u));
        if (local > dur) return 0.0;
        float env = smoothstep(0.0, 0.12, local) * (1.0 - smoothstep(dur - 0.18, dur, local));
        float bh = mix(0.03, 0.10, tapeHash(e, 13u, 3u));
        float y0 = mix(0.55, 0.95 - bh, tapeHash(e, 14u, 3u)) + 0.02 * local;
        float kk = (y - y0) / bh;
        if (kk < 0.0 || kk > 1.0) return 0.0;
        float hann = 0.5 - 0.5 * cos(6.2831853 * kk);
        float sgn = tapeHash(e, 15u, 3u) < 0.5 ? -1.0 : 1.0;
        float jit = s.calmFlash ? 1.0 : (0.8 + 0.4 * tapeHash(uint(s.fi), 16u, 3u));
        amp = mix(7.0, 26.0, tapeHash(e, 17u, 3u)) * sgn * TAPE_TRK * jit * (s.calmFlash ? 0.5 : 1.0);
        return hann * env;
    }
    // Horizontal pull for this row, in uv: time-base wobble, the tracking band, the head-switch skew at the bottom.
    static float tapeWarpX(float2 uv, float t, float rm, float rf) {
        TapeState s = tapeState(t, rm, rf);
        float yp = uv.y * TAPE_REF_H;
        uint fi = uint(s.fi);
        float off = (tapeSmooth(yp / 45.0, fi, 1u) * 0.8 + tapeSmooth(yp / 3.0, fi, 2u) * 0.25
                     + 0.4 * sin(yp / 19.0 + s.fi * 0.35)) * TAPE_TRK;
        float amp;
        float b = tapeBand(uv.y, t, s, amp);
        off += b * amp;
        float hk = saturate((uv.y - 0.964) / 0.036);
        off += hk * hk * (14.0 + (s.still ? 0.0 : 9.0 * sin(s.fi * 0.9))) * (0.5 + TAPE_TRK * 0.6);
        return off * s.k / TAPE_REF_W;
    }
    // Luma softness, edge ringing and the 4 px ghost (tape.py: hblur 1 + vsoft, +0.55 (soft - wide), ghost 0.1).
    static float3 tapeSoft(texture2d<float> scene, sampler smp, float2 uv, float3 c, float t, float rm, float rf) {
        TapeState s = tapeState(t, rm, rf);
        float2 px = float2(1.0 / TAPE_REF_W, 0.0);
        float3 l1 = scene.sample(smp, uv - px).rgb, r1 = scene.sample(smp, uv + px).rgb;
        float3 soft = (l1 + 2.0 * c + r1) * 0.25;
        float3 wide = 0.5 * soft + 0.25 * (scene.sample(smp, uv - px * 5.0).rgb + scene.sample(smp, uv + px * 5.0).rgb);
        float3 o = soft + 0.55 * (soft - wide);
        o = o * 0.9 + scene.sample(smp, uv - px * 4.0).rgb * 0.1;
        return max(mix(c, o, saturate(s.k)), 0.0);
    }
    // The tape's damage on display luminance L (0..1). acc collects #690008 bleed (look B only).
    static float tapeLuma(float L, float2 uv, float2 pos, float t, float rm, float rf, thread float& acc) {
        TapeState s = tapeState(t, rm, rf);
        uint fi = uint(s.fi);
        float k = s.k;
        float2 rp = uv * float2(TAPE_REF_W, TAPE_REF_H);
        uint2 cell = uint2(max(rp, 0.0));
        float lum = L;
        float lit = smoothstep(0.0, 0.04, L);   // black stays #000000
        // Smeared grain and per-row hum.
        uint gs = fi * 3u + 1u;
        float nz = tapeGauss(cell.x, cell.y, gs) * 0.5 + 0.25 * (tapeGauss(cell.x + 1u, cell.y, gs) + tapeGauss(cell.x - 1u, cell.y, gs));
        float rown = tapeGauss(7u, cell.y, fi * 3u + 2u) * 0.010 * TAPE_NOISE;
        lum += (nz * 0.040 * TAPE_NOISE * 2.2 * 0.75 * 0.6 + rown) * k * lit;
        // Tracking-band snow (frozen under Reduce Flashing).
        float amp;
        float b = tapeBand(uv.y, t, s, amp);
        if (b > 0.0) {
            uint sf = s.calmFlash ? 0u : fi;
            lum += b * (0.22 + tapeGauss(cell.x / 2u, cell.y / 2u, sf * 3u + 5u) * 0.32) * k * 0.8;
            acc = max(acc, b * TAPE_BLEED * (s.calmFlash ? 0.5 : 1.0));
        }
        // Rolling bar (slow, smooth: about 35 s top to bottom).
        if (!s.still) {
            float yb = fmod(abs(t) * 30.0 * 3.65, TAPE_REF_H * 1.4) - TAPE_REF_H * 0.2;
            float bar = exp(-pow((rp.y - yb) / (TAPE_REF_H * 0.045), 2.0));
            lum = lum * (1.0 - 0.30 * bar * k) + 0.07 * bar * k * lit;
        }
        // Head-switch noise lines at the very bottom.
        if (uv.y > 0.99) {
            float hn = tapeHash(cell.x / 3u, cell.y, s.calmFlash ? 9u : fi * 3u + 7u);
            lum = mix(lum, lum * 0.5 + hn * 0.35 * TAPE_NOISE, k);
            acc = max(acc, TAPE_BLEED * 0.6 * k);
        }
        // Dropouts: short white streaks that taper to the right. Never under Reduce Flashing or Reduce Motion.
        if (!s.calmFlash && tapeHash(fi, 21u, 5u) < TAPE_DROP * TAPE_NOISE) {
            float n = 2.0 + 4.0 * tapeHash(fi, 22u, 5u);
            for (uint d = 0u; d < 6u; d++) {
                if (float(d) >= n) break;
                float dy = floor(tapeHash(fi, 23u + d * 8u, 5u) * (TAPE_REF_H - 4.0));
                float th = tapeHash(fi, 24u + d * 8u, 5u) < 0.5 ? 1.0 : 2.0;
                if (rp.y < dy || rp.y >= dy + th) continue;
                float dx = floor(tapeHash(fi, 25u + d * 8u, 5u) * (TAPE_REF_W - 30.0));
                float len = mix(20.0, 130.0, tapeHash(fi, 26u + d * 8u, 5u));
                float kx = (rp.x - dx) / len;
                if (kx < 0.0 || kx > 1.0) continue;
                float seg = sqrt(1.0 - kx);
                float v = mix(0.55, 0.95, tapeHash(fi, 27u + d * 8u, 5u)) * seg;
                lum = max(lum, mix(lum, v, k));
                acc = max(acc, TAPE_BLEED * 0.4 * seg);
            }
        }
        // Scan rows: a static 3 px pattern at native resolution.
        lum *= 1.0 - k * 0.10 * (0.5 + 0.5 * cos(pos.y * 2.0943951));
        // Flicker.
        if (!s.calmFlash) lum *= 1.0 + tapeGauss(fi, 31u, 5u) * 0.018 * k;
        // Look B: two #690008 frames about every 30 s.
        if (TAPE_RED_FRAMES > 0.5 && !s.calmFlash) {
            float win = floor(abs(t) / 30.0);
            float at = floor(mix(3.0, 27.0, tapeHash(uint(win), 41u, 5u)) * 30.0);
            float lf = s.fi - win * 900.0;
            if (lf >= at && lf < at + 2.0) acc = 1.0;
        }
        return max(lum, 0.0) * step(1e-6, L + b);
    }
    """
}
#endif
