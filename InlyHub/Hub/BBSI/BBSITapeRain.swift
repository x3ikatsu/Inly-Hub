// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Bloodbook's rain, second version (Ry, Dec 13 2026, 3:04 PM ET: "B but add the rain back in but make it Inly Red and
// better"). It sits on top of the worn tape B (BBSITapeLook) and replaces the old white screen rain, which stays in the
// shader, switched off by BBSI_TAPE, so it is recoverable.
//
// Look: The Ring (2002): cold, sparse, wrong, never cartoon streaks.
//  - Three screen layers over black: fine far sheets, mid streaks, and a few heavy soft near drops (public high tier only).
//  - Streak length is fall speed times a shutter time, so the fast near drops smear long and the far sheets stay short.
//  - A slight lean from the weather's wind, with slow gusts that lean every layer together.
//  - The tape catches it: the drops are drawn at the tape's wobbled row position, ghost 4 px right like the picture does,
//    and inside a tracking band they thicken and tear into short horizontal dashes.
//  - Ripples on the wet ground, found by casting the pixel's ray onto the ground (flat ellipses in perspective).
//  - Thinner and thicker with the weather's rain amount (far sheets from the first drizzle, mid streaks with it, the near
//    drops only in a real storm).
//  - First person: the layers ride the handheld camera (they are drawn at the already-swayed picture position), the near
//    drops lean more than the far ones (parallax), and fade out as you look far up or down like the old rain did. The
//    renderer has one view, no stereo pair, so there is nothing to match between eyes.
//
// Colour: every rain pixel is #690008 at some opacity over the world. Depth comes from size, density and opacity, never
// from a lighter red. Over black the rain is #690008 times its opacity, so it can never be brighter than #690008.
//
// Calm: Reduce Motion freezes the rain into a faint still layer (30%) with no ground ripples. Reduce Flashing (and Dim
// Flashing Lights) slows it to 60% speed and 60% opacity, with no lightning lift and no ripple flash.
// Cost: the full tier draws three screen layers plus ground ripples on the lower part of the frame (the old rain drew four
// screen layers plus four 3D shells). Slower phones (no atmosphere tier) draw only the far and mid layers.
// Public Hub only. Foundation only, so the Linux HubSuite runs it.

#if !INLY_ADMIN
import Foundation

nonisolated enum BBSITapeRain {
    /// #690008, the only red (0...1 per channel), the same as BBSI_RED in the film grade.
    static let red: (r: Double, g: Double, b: Double) = (105.0 / 255, 0, 8.0 / 255)

    struct Layer: Equatable, Sendable {
        var cols: Double      // drop columns per screen height
        var rows: Double      // cells per screen height
        var speed: Double     // fall speed, screen heights per second
        var width: Double     // half width of a drop, in cell widths
        var density: Double   // chance a cell holds a drop (before the weather)
        var opacity: Double   // peak opacity of the layer
        var lean: Double      // multiplier on the wind lean (near drops lean more)
        /// Streak length in cells: fall speed in cells per second times the shutter.
        var length: Double { min(max(speed * rows * BBSITapeRain.shutter, 0.04), 0.9) }
    }

    /// Cinematic shutter (seconds): the blur length of a drop is speed times this.
    static let shutter = 0.12
    static let far = Layer(cols: 220, rows: 20, speed: 0.35, width: 0.08, density: 0.40, opacity: 0.24, lean: 0.8)
    static let mid = Layer(cols: 70, rows: 9, speed: 0.80, width: 0.045, density: 0.16, opacity: 0.42, lean: 1.0)
    static let near = Layer(cols: 10, rows: 3, speed: 1.9, width: 0.045, density: 0.11, opacity: 0.50, lean: 1.45)

    /// Opacity the rain is allowed under each accessibility setting.
    static let calmReduceMotion = 0.30
    static let calmReduceFlashing = 0.60

    /// Ground ripples: metres. Ring radius, grid cell, camera height, how long of each period a ring is alive.
    static let rippleRadius = 0.14
    static let rippleCell = 0.5
    static let cameraHeight = 1.6
    static let rippleDuty = 0.4

    /// The rain over one world pixel (display colour 0...1) at 'opacity' 0...1. Mirrors 'tapeRainBlend' in the MSL.
    /// The rain's own colour is #690008; the world under it is darkened and loses its green and blue quickly, so there is
    /// never a lighter red and never pink.
    static func blend(world w: (r: Double, g: Double, b: Double), opacity: Double) -> (r: Double, g: Double, b: Double) {
        let a = min(max(opacity.isFinite ? opacity : 0, 0), 1)
        let fade = pow(1 - a, 3)
        let r = w.r * (1 - 0.7 * a) * (1 - a) + red.r * a
        return (min(r, 1), w.g * (1 - 0.7 * a) * fade + red.g * a, w.b * (1 - 0.7 * a) * fade + red.b * a)
    }

    static var msl: String {
        func f(_ v: Double) -> String { String(format: "%.6g", v) }
        func layer(_ n: String, _ l: Layer) -> String {
            "constant float \(n)_COLS = \(f(l.cols)), \(n)_ROWS = \(f(l.rows)), \(n)_SPD = \(f(l.speed)), \(n)_W = \(f(l.width)), \(n)_DENS = \(f(l.density)), \(n)_OPA = \(f(l.opacity)), \(n)_LEAN = \(f(l.lean));"
        }
        return """
        // ---- Bloodbook rain v2 (BBSITapeRain): Inly Red only, over the worn tape ----
        \(layer("RAIN_FAR", far))
        \(layer("RAIN_MID", mid))
        \(layer("RAIN_NEAR", near))
        constant float RAIN_SHUTTER = \(f(shutter));
        constant float RAIN_CALM_RM = \(f(calmReduceMotion)), RAIN_CALM_RF = \(f(calmReduceFlashing));
        constant float RAIN_RIPPLE_R = \(f(rippleRadius)), RAIN_RIPPLE_CELL = \(f(rippleCell)), RAIN_CAM_H = \(f(cameraHeight)), RAIN_RIPPLE_DUTY = \(f(rippleDuty));
        \(functionsMSL)
        """
    }

    static let functionsMSL = """
    // One layer of falling drops. x is in screen heights (uv.x * aspect), y is uv.y (0 at the top). One drop per cell at
    // most; the streak is as long as speed * shutter and brightest at its leading (lower) end.
    static float tapeRainLayer(float x, float y, float tsec, float tanA, float cols, float rows, float spd, float width,
                               float dens, float seed, float ghostCells) {
        float qx = (x + y * tanA) * cols;
        float colId = floor(qx);
        float fxp = qx - colId;
        uint cu = uint(int(colId) + 1048576);
        uint sd = uint(seed);
        float hc = tapeHash(cu, 3u, sd);
        float ph = fmod(tsec * spd * rows, 1024.0);
        float qy = y * rows - ph + hc * 61.0;
        float rowF = floor(qy);
        float fy = qy - rowF;
        uint ru = uint(rowF - 1024.0 * floor(rowF / 1024.0));
        if (tapeHash(cu, ru, sd + 1u) > dens) return 0.0;
        float h2 = tapeHash(cu, ru, sd + 3u);
        float len = clamp(spd * rows * RAIN_SHUTTER * (0.8 + 0.4 * h2), 0.04, 0.9);
        float y0 = tapeHash(cu, ru, sd + 2u) * (1.0 - len);
        float k = (fy - y0) / len;
        if (k <= 0.0 || k >= 1.0) return 0.0;
        float along = smoothstep(0.0, 0.75, k) * (1.0 - smoothstep(0.88, 1.0, k));
        float cx = 0.2 + 0.6 * tapeHash(cu, ru, sd + 4u);
        float dx = (fxp - cx) / width;
        float dg = (fxp - cx - ghostCells) / width;
        float prof = exp(-dx * dx) + 0.3 * exp(-dg * dg);
        return along * prof * (0.55 + 0.45 * h2);
    }

    // One ring on the ground: P in metres on the ground plane. Alive for RAIN_RIPPLE_DUTY of each period; a ring that
    // grows and fades, with a tiny impact point (core) at its start.
    static float tapeRipple(float2 P, float tsec, float cs, float off, float seed, float dens, float rate, float wmin, float core) {
        float2 g = P / cs + off;
        float2 id = floor(g);
        float2 f = g - id;
        uint a = uint(int(id.x) + 65536);
        uint b = uint(int(id.y) + 65536);
        uint sd = uint(seed);
        if (tapeHash(a, b, sd) > dens) return 0.0;
        float ph = fract(tsec * rate + tapeHash(a, b, sd + 1u)) / RAIN_RIPPLE_DUTY;
        if (ph >= 1.0) return 0.0;
        float2 c = float2(0.3 + 0.4 * tapeHash(a, b, sd + 2u), 0.3 + 0.4 * tapeHash(a, b, sd + 3u));
        float2 d = (f - c) * cs;
        float dist = sqrt(d.x * d.x + d.y * d.y);
        float rr = ph * RAIN_RIPPLE_R;
        float wd = max(0.007 + 0.014 * ph, wmin);
        float u0 = (dist - rr) / wd;
        float ring = exp(-u0 * u0) * pow(1.0 - ph, 1.5);
        float u1 = dist / max(0.012, wmin * 0.8);
        float pt = core * exp(-u1 * u1) * (1.0 - smoothstep(0.0, 0.25, ph));
        float u2 = (dist - rr * 0.55) / (wd * 1.6);
        float inner = exp(-u2 * u2) * pow(1.0 - ph, 2.0) * smoothstep(0.1, 0.35, ph);
        return ring * 1.5 + inner * 0.5 + pt * 1.0;
    }

    // The rain over the graded pixel g (display colour). Its colour is #690008 at opacity 'al'; the world under it is
    // darkened and loses green and blue fast, so the result is never a lighter red or pink. Mirrors BBSITapeRain.blend.
    static float3 tapeRainBlend(float3 g, float al) {
        al = saturate(al);
        float fade = pow(1.0 - al, 3.0);
        float dim = 1.0 - 0.7 * al;
        float3 o;
        o.x = g.x * dim * (1.0 - al) + BBSI_RED.x * al;
        o.y = g.y * dim * fade + BBSI_RED.y * al;
        o.z = g.z * dim * fade + BBSI_RED.z * al;
        return saturate(o);
    }

    // uv: the picture position after the tape's row wobble and the handheld camera. uvScreen: the raw screen position.
    // rain: the weather's amount. rd: the pixel's ray (only when 'full', the high tier).
    static float3 tapeRain(float3 g, float2 uv, float2 uvScreen, float aspect, float tsim, float rain, float windAng, float windAmt,
                           float rm, float rf, float bolt, bool full, float3 rd) {
        TapeState s = tapeState(tsim, rm, rf);
        float wk = smoothstep(0.02, 0.6, rain);
        float calm = rm > 0.5 ? RAIN_CALM_RM : (rf > 0.5 ? RAIN_CALM_RF : 1.0);
        float tt = rm > 0.5 ? 0.0 : tsim * (rf > 0.5 ? 0.6 : 1.0);
        float gust = 0.5 * sin(tt * 0.53) + 0.3 * sin(tt * 1.31 + 1.7) + 0.2 * sin(tt * 2.9 + 0.4);
        float tanA = 0.10 + cos(windAng) * 0.20 * windAmt + gust * 0.05 * (0.4 + windAmt);
        float x = uv.x * aspect;
        // Slow curtains of heavier and lighter rain drifting with the wind (never uniform, never a pattern you can count).
        float curtain = 0.5 + 0.5 * sin(x * 3.1 + tt * 0.35 + 1.4 * sin(uv.y * 2.0 + tt * 0.2));
        float ghostK = 0.00143;   // the tape's 4 px ghost, in screen heights
        float a = 0.0;
        float lf = tapeRainLayer(x, uv.y, tt, tanA * RAIN_FAR_LEAN, RAIN_FAR_COLS, RAIN_FAR_ROWS, RAIN_FAR_SPD, RAIN_FAR_W,
                                 RAIN_FAR_DENS * wk * curtain, 11.0, ghostK * RAIN_FAR_COLS) * RAIN_FAR_OPA;
        float lm = tapeRainLayer(x, uv.y, tt, tanA * RAIN_MID_LEAN, RAIN_MID_COLS, RAIN_MID_ROWS, RAIN_MID_SPD, RAIN_MID_W,
                                 RAIN_MID_DENS * wk * curtain, 23.0, ghostK * RAIN_MID_COLS) * RAIN_MID_OPA;
        a = 1.0 - (1.0 - lf) * (1.0 - lm);
        if (full) {
            float nk = smoothstep(0.35, 0.9, rain);
            if (nk > 0.0) {
                float ln = tapeRainLayer(x, uv.y, tt, tanA * RAIN_NEAR_LEAN, RAIN_NEAR_COLS, RAIN_NEAR_ROWS, RAIN_NEAR_SPD, RAIN_NEAR_W,
                                         RAIN_NEAR_DENS * nk, 37.0, ghostK * RAIN_NEAR_COLS) * RAIN_NEAR_OPA;
                a = 1.0 - (1.0 - a) * (1.0 - ln);
            }
            if (rm < 0.5 && rd.y < -0.003) {
                float dsc = RAIN_CAM_H / (-rd.y);
                float2 P = rd.xz * dsc;
                float D = sqrt(P.x * P.x + P.y * P.y);
                if (D < 18.0) {
                    float wmin = 0.0016 * D;
                    float core = rf > 0.5 ? 0.0 : 1.0;
                    float rate = rf > 0.5 ? 0.6 : 1.0;
                    float rp = tapeRipple(P, tt, RAIN_RIPPLE_CELL, 0.0, 5.0, 0.65 * wk, rate, wmin, core)
                             + tapeRipple(P, tt, RAIN_RIPPLE_CELL, 0.37, 17.0, 0.65 * wk, rate * 0.8, wmin, core);
                    a = max(a, saturate(rp) * (1.0 - smoothstep(8.0, 18.0, D)) * 0.85);
                }
            }
        }
        // The tracking band catches the drops: thicker, and torn into short horizontal dashes.
        float amp;
        float b = tapeBand(uvScreen.y, tsim, s, amp);
        if (b > 0.0) {
            a = min(a * (1.0 + 1.2 * b), 1.0);
            uint dc = uint(uvScreen.x * TAPE_REF_W / 70.0);
            uint dr = uint(uvScreen.y * TAPE_REF_H / 3.0);
            float dd = tapeHash(dc, dr, 91u + (s.calmFlash ? 0u : uint(s.fi) / 3u));
            a = max(a, b * step(0.9, dd) * 0.7 * wk);
        }
        // Lightning lifts the rain a little, but never under Reduce Flashing or Reduce Motion.
        if (rf < 0.5) a = min(a * (1.0 + 0.5 * saturate(bolt)), 1.0);
        return tapeRainBlend(g, a * calm);
    }
    """
}
#endif
