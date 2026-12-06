// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public Bloodbook film pipeline (realism pass, Dec 1: "it looks like a ps2 game"). Inly's own code, no assets.
// - The volumetric scene pass now writes scene-referred linear HDR (rgba16Float; alpha = view depth in km).
// - Auto-exposure: a 1x1 meter pass reads the HDR frame (log-average, centre-weighted) and adapts like a camera:
//   brighter scenes pull exposure down fast (0.35 s), darker scenes recover slowly (0.9 s). A lightning flash
//   therefore pops, is caught, and the frame sits a touch under for a second before it recovers. The meter also
//   keeps the sky's average brightness for the lit surfaces (image-based light from the live sky).
// - Filmic tone curve (toe + long shoulder) with a black pivot, so true black lands on #000000 and highlights
//   roll off instead of clipping. Then luminance-weighted film grain at 24 fps cadence (zero at black), an 8-bit
//   dither (zero at black) and the one-red grade.
// - The one-red grade is a hard clamp: every output pixel is #690008 times a brightness in 0...1, and each
//   channel is min()'d against #690008, so nothing on the Bloodbook world can exceed (105, 0, 8). The old GB-27
//   god-ray exception (up to 255, 0, 19) is gone: rays and sun glow now fold into the scene light and are capped
//   like everything else (Ry kept the red wash; Marketing: "keep the wash within #690008").
// - Handheld camera: a slow 1/f drift and a hair of roll, off with Reduce Motion or while paused.
// Photosensitivity caps are untouched: bolts are still >= 4 s apart with the same envelope, Reduce Flashing /
// Reduce Motion / Dim Flashing Lights still cap a flash at 20%, and exposure never adds light beyond the scene.
// The constants live here once; the Metal source below is generated from them and HubSuite checks the Swift
// mirror (Linux has no Metal).

import Foundation

#if !INLY_ADMIN
nonisolated enum BBSIFilm {
    // MARK: One red
    /// #690008, the only red. Every Bloodbook world pixel is this times a brightness in 0...1.
    static let red: (r: Double, g: Double, b: Double) = (105.0 / 255.0, 0.0, 8.0 / 255.0)

    // MARK: Tone curve (Hable filmic, black-pivoted)
    static let toeA = 0.22, toeB = 0.30, toeC = 0.10, toeD = 0.20, toeE = 0.01, toeF = 0.30
    /// Linear white point: scene light this bright reaches #690008.
    static let white = 6.0
    /// Linear light below this is black (#000000), so the dark sky and shadows crush like film, not lift to a haze.
    static let blackPoint = 0.02

    // MARK: Exposure
    /// Base exposure (scene-referred linear light to the curve's input).
    static let baseExposure = 3.5
    /// Mid-grey the meter steers toward (log-average). 60% of the difference is corrected (like a phone at night), so a night stays a night but its clouds read.
    static let key = 0.65   // photoreal pass (Ry, Dec 1): ~0.9 stop more readable midtones; black stays black
    static let compensation = 0.6
    /// Exposure never moves more than this many stops either way.
    static let maxStops = 2.0
    /// Seconds: getting brighter (a flash) is caught fast; getting darker recovers slowly.
    static let tauBrighter = 0.35
    static let tauDarker = 0.9

    // MARK: Grain, dither, camera
    static let grainAmount = 0.075   // photoreal B&W pass (Dec 1): a little more analog-film grain
    static let grainFPS = 24.0
    static let driftUV = 0.0022
    static let driftRoll = 0.0015
    static let driftZoom = 1.012

    /// Filmic curve, 0 at 0 (after the black pivot), 1 at `white`, monotonic, rolls off toward the top.
    static func hable(_ x: Double) -> Double {
        ((x * (toeA * x + toeC * toeB) + toeD * toeE) / (x * (toeA * x + toeB) + toeD * toeF)) - toeE / toeF
    }

    /// Scene-referred linear light (already exposed) to display brightness 0...1.
    static func tone(_ linear: Double) -> Double {
        guard linear.isFinite else { return linear.isNaN ? 0 : (linear > 0 ? 1 : 0) }
        let x = max(linear - blackPoint, 0) * (white / (white - blackPoint))
        let y = hable(min(x, white)) / hable(white)
        return min(max(y, 0), 1)
    }

    /// The one-red grade. Brightness (any value, HDR, NaN) to 8-bit RGB, never above #690008, black at 0.
    static func grade(_ brightness: Double, dither: Double = 0) -> (r: UInt8, g: UInt8, b: UInt8) {
        let l = brightness.isFinite ? min(max(brightness, 0), 1) : 0
        guard l > 0 else { return (0, 0, 0) }
        func q(_ c: Double, _ cap: Double) -> UInt8 {
            let v = min(max(c * l + dither / 255.0, 0), cap)
            return UInt8(min(max((v * 255.0).rounded(), 0), 255))
        }
        return (q(red.r, red.r), 0, q(red.b, red.b))
    }

    // MARK: Black-and-white film with one red (photoreal pass, Dec 1: "must look real, not PS2")
    /// The world is neutral black-and-white film (cold architecture, grain, real ground). #690008 is only an accent:
    /// a wash in the deep shadows (stronger when Zoey is cold and in a strike) and her inset panel / lips.
    /// Any pixel that carries red is held at or under #690008 and never turns pink (the grey under it is capped first).
    static let paper = 0.92          // display white of the neutral film (never pure white)
    static let washTop = 0.18        // the red wash only lives below this brightness (deep shadows, not mid-greys)
    static let washBase = 0.10, washCold = 0.30, washFlash = 0.45
    static let detail = 0.55         // micro-contrast (log-luminance high-pass) at the composite

    /// How much of the deep shadows the red takes: Zoey's affection (cold = more) and the strike envelope.
    static func wash(affection: Double, flash: Double) -> Double {
        let a = affection.isFinite ? min(max(affection, 0), 1) : 0.5
        let f = flash.isFinite ? min(max(flash, 0), 1) : 0
        return min(max(washBase + washCold * (1 - a) + washFlash * f, 0), 1)
    }

    /// Black-and-white film grade with the one-red accent. Black stays #000000; a neutral pixel is grey (r = g = b);
    /// a pixel with any red is at most #690008 in red and never brighter in green/blue than in red (no pink).
    static func gradeBW(_ brightness: Double, wash: Double, accent: Double, dither: Double = 0) -> (r: UInt8, g: UInt8, b: UInt8) {
        let l = brightness.isFinite ? min(max(brightness, 0), 1) : 0
        guard l > 0 else { return (0, 0, 0) }
        func cl(_ x: Double) -> Double { x.isFinite ? min(max(x, 0), 1) : 0 }
        func sm(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }
        let ws = cl(wash) * (1 - sm(washTop * 0.15, washTop, l))
        let w = max(ws, cl(accent))
        let g0 = l * paper + dither / 255.0
        let gt = min(g0, washTop * paper)
        let gg = g0 + (gt - g0) * min(w * 4, 1)
        let k = min(l / 0.4, 1)
        let ka = max(k, 0.5 * cl(accent))   // her panel stays a visible red even in the calm dark
        var r = gg * (1 - w) + red.r * ka * w
        // Green and blue fall away much faster than red, so a tinted pixel is a dark #690008, never a mauve or pink.
        let fade = pow(1 - w, 4)
        var gc = gg * fade
        var b = gg * fade + red.b * ka * w
        if w > 0 {
            r = min(r, red.r)
            gc = min(gc, r); b = min(b, r)
        }
        func q(_ v: Double) -> UInt8 { UInt8(min(max((min(max(v, 0), 1) * 255.0).rounded(), 0), 255)) }
        return (q(r), q(gc), q(b))
    }

    /// One exposure step (multiplier), the same math as the meter pass. `measured` is the log-average luminance.
    static func adapt(current: Double, measured: Double, dt: Double) -> Double {
        let target = targetExposure(measured: measured)
        guard current.isFinite, current > 0 else { return target }
        let brighter = target < current   // the scene got brighter, so exposure must come down
        let tau = brighter ? tauBrighter : tauDarker
        let k = 1 - exp(-max(dt, 0) / tau)
        return exp(log(current) + (log(target) - log(current)) * k)
    }

    static func targetExposure(measured: Double) -> Double {
        let m = max(measured.isFinite ? measured : key, 1e-5)
        let stops = min(max(log2(key / (m * baseExposure)) * compensation, -maxStops), maxStops)
        return baseExposure * pow(2, stops)
    }

    /// Handheld drift in uv (x, y) and roll (radians) at time t. Zero under Reduce Motion.
    static func drift(t: Double, reduceMotion: Bool) -> (x: Double, y: Double, roll: Double) {
        guard !reduceMotion else { return (0, 0, 0) }
        // Three incommensurate octaves with 1/f amplitudes: slow sway, a breath, a small tremor.
        let x = sin(t * 0.83 + 1.3) * 1.0 + sin(t * 1.97 + 0.4) * 0.5 + sin(t * 4.31 + 2.2) * 0.22
        let y = sin(t * 0.61 + 0.2) * 1.0 + sin(t * 2.33 + 1.9) * 0.5 + sin(t * 5.07 + 0.7) * 0.22
        let r = sin(t * 0.47 + 0.9) * 0.7 + sin(t * 1.61) * 0.3
        return (x / 1.72 * driftUV, y / 1.72 * driftUV, r * driftRoll)
    }

    // MARK: Metal
    /// Constants and functions shared by the scene, meter and composite passes (included before the composite).
    static var msl: String {
        func f(_ v: Double) -> String { String(format: "%.9g", v) }
        return """
        #define BBSI_FILM 1
        constant float3 BBSI_RED = float3(105.0, 0.0, 8.0) / 255.0;
        constant float FILM_A = \(f(toeA)), FILM_B = \(f(toeB)), FILM_C = \(f(toeC)), FILM_D = \(f(toeD)), FILM_E = \(f(toeE)), FILM_F = \(f(toeF));
        constant float FILM_WHITE = \(f(white));
        constant float FILM_BLACK = \(f(blackPoint));
        constant float FILM_BASE_EXP = \(f(baseExposure));
        constant float FILM_KEY = \(f(key));
        constant float FILM_COMP = \(f(compensation));
        constant float FILM_MAX_STOPS = \(f(maxStops));
        constant float FILM_TAU_UP = \(f(tauBrighter));
        constant float FILM_TAU_DOWN = \(f(tauDarker));
        constant float FILM_GRAIN = \(f(grainAmount));
        constant float FILM_GRAIN_FPS = \(f(grainFPS));
        constant float FILM_DRIFT_UV = \(f(driftUV));
        constant float FILM_DRIFT_ROLL = \(f(driftRoll));
        constant float FILM_DRIFT_ZOOM = \(f(driftZoom));
        static float filmHable(float x) {
            return ((x * (FILM_A * x + FILM_C * FILM_B) + FILM_D * FILM_E) / (x * (FILM_A * x + FILM_B) + FILM_D * FILM_F)) - FILM_E / FILM_F;
        }
        static float filmTone(float lin) {
            if (isnan(lin)) return 0.0;
            float x = max(lin - FILM_BLACK, 0.0) * (FILM_WHITE / (FILM_WHITE - FILM_BLACK));
            return saturate(filmHable(min(x, FILM_WHITE)) / filmHable(FILM_WHITE));
        }
        constant float FILM_PAPER = \(f(paper));
        constant float FILM_WASH_TOP = \(f(washTop));
        constant float FILM_WASH_BASE = \(f(washBase)), FILM_WASH_COLD = \(f(washCold)), FILM_WASH_FLASH = \(f(washFlash));
        constant float FILM_DETAIL = \(f(detail));
        static float filmLum(float3 c) { return max(c.r, max(c.g, c.b)); }
        static float filmTargetExposure(float measured) {
            float m = max(isfinite(measured) ? measured : FILM_KEY, 1e-5);
            float stops = clamp(log2(FILM_KEY / (m * FILM_BASE_EXP)) * FILM_COMP, -FILM_MAX_STOPS, FILM_MAX_STOPS);
            return FILM_BASE_EXP * exp2(stops);
        }
        // The one-red grade and hard clamp: #690008 times brightness, each channel capped at #690008, black at 0.
        // `dither` is in 8-bit steps (-1...1); it never lifts a black pixel.
        static float3 filmGrade(float l, float dither) {
            l = isfinite(l) ? saturate(l) : 0.0;
            if (l <= 0.0) return float3(0.0);
            float3 c = BBSI_RED * l + float3(dither / 255.0, 0.0, dither / 255.0 * (8.0 / 105.0));
            return clamp(c, float3(0.0), BBSI_RED);
        }
        // Black-and-white film with the one-red accent (BBSIFilm.gradeBW, same math).
        static float3 filmGradeBW(float l, float wash, float accent, float dither) {
            l = isfinite(l) ? saturate(l) : 0.0;
            if (l <= 0.0) return float3(0.0);
            wash = isfinite(wash) ? saturate(wash) : 0.0;
            accent = isfinite(accent) ? saturate(accent) : 0.0;
            float ws = wash * (1.0 - smoothstep(FILM_WASH_TOP * 0.15, FILM_WASH_TOP, l));
            float w = max(ws, accent);
            float g0 = l * FILM_PAPER + dither / 255.0;
            float gt = min(g0, FILM_WASH_TOP * FILM_PAPER);
            float gg = g0 + (gt - g0) * min(w * 4.0, 1.0);
            float k = min(l / 0.4, 1.0);
            float fade = pow(1.0 - w, 4.0);   // green/blue fall away fast: a dark #690008, never mauve or pink
            float3 c = float3(gg * (1.0 - w), gg * fade, gg * fade) + BBSI_RED * max(k, 0.5 * accent) * w;
            if (w > 0.0) {
                c.r = min(c.r, BBSI_RED.r);
                c.g = min(c.g, c.r); c.b = min(c.b, c.r);
            }
            return saturate(c);
        }
        """
    }

    /// The meter pass: 1x1, reads the HDR scene and last frame's meter. Out: r = exposure, g = log-average scene
    /// luminance, b = sky light (upper half, for image-based light), a = horizon band light.
    static let meterMSL = #"""
    struct FilmMeterU { float4 a; };   // dt (s), reset (1 = jump straight to target), unused, unused
    fragment float4 bbsi_film_meter(VOut in [[stage_in]], constant FilmMeterU& m [[buffer(0)]],
                                    texture2d<float> scene [[texture(0)]], texture2d<float> prev [[texture(1)]]) {
        constexpr sampler smp(filter::linear, address::clamp_to_edge);
        float lw = 0.0, ww = 0.0, sky = 0.0, hor = 0.0;
        for (int y = 0; y < 12; y++) {
            for (int x = 0; x < 7; x++) {
                float2 uv = (float2(x, y) + 0.5) / float2(7.0, 12.0);
                float3 c = scene.sample(smp, uv).rgb;
                float l = filmLum(c);
                if (!isfinite(l)) l = 0.0;
                float2 d = (uv - float2(0.5, 0.45)) * float2(1.4, 1.0);
                float w = exp(-dot(d, d) * 3.0);   // centre-weighted, like a phone camera
                lw += log(max(l, 1e-5)) * w;
                ww += w;
                if (uv.y < 0.62) sky += l;
                if (uv.y > 0.62 && uv.y < 0.78) hor += l;
            }
        }
        float measured = exp(lw / max(ww, 1e-4));
        sky /= 7.0 * 7.0;   // rows 0-6 sit above uv.y 0.62
        hor /= 7.0 * 2.0;
        float target = filmTargetExposure(measured);
        float4 p = prev.read(uint2(0, 0));
        float cur = p.r;
        if (m.a.y > 0.5 || !isfinite(cur) || cur <= 0.0) return float4(target, measured, sky, hor);
        float tau = target < cur ? FILM_TAU_UP : FILM_TAU_DOWN;
        float k = 1.0 - exp(-max(m.a.x, 0.0) / tau);
        float e = exp(mix(log(cur), log(target), k));
        float kl = 1.0 - exp(-max(m.a.x, 0.0) / 0.25);
        float sk = isfinite(p.b) ? mix(p.b, sky, kl) : sky;
        float hz = isfinite(p.a) ? mix(p.a, hor, kl) : hor;
        return float4(e, measured, sk, hz);
    }
    """#
}
#endif
