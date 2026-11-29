// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// GB-49 (Ry, 26 Nov 2026): Home pull-to-refresh. The official logo's two crossing #690008 strokes morph into one thin
// line while you pull (1:1 with the finger), the line breathes while the feed refreshes, springs back into the cross
// (response 0.5, damping 0.6), then the logo springs back to its original size and its place at the top.
//
// The logo is never redrawn at rest: progress 0 shows the official `InlyLogo` image itself. Only while it moves does
// the traced model take over, crossfading in between e = 0.02 and 0.12. The model is a least-squares fit to the
// official 768 px asset's alpha (box: /workspace/hub-preview/fit_logo.py, logo_fit.json, logo_model.py; mean
// error 0.6/255 against the asset). Each stroke: centre, angle, half-length, and along its length a peak alpha P,
// a Gaussian core (weight A, sigma SG) and an exponential glow (decay LM), in asset pixels.

import SwiftUI

#if !INLY_ADMIN
enum InlyLogoTrace {
    /// |s| knots (s = position along the stroke / half-length), shared by both strokes.
    static let s: [Float] = [0.0000, 0.3233, 0.3638, 0.4042, 0.4446, 0.4850, 0.5254, 0.5658, 0.6062, 0.6467, 0.6871,
                             0.7275, 0.7679, 0.8083, 0.8487, 0.8892, 0.9296, 0.9700, 1.0000]
    // Vertical stroke.
    static let vP: [Float] = [212.75, 212.75, 215.18, 214.43, 210.75, 204.10, 195.56, 185.05, 172.83, 159.36, 144.35,
                              128.04, 110.77, 92.83, 74.17, 54.83, 35.30, 15.92, 0.00]
    static let vA: [Float] = [0.418, 0.418, 0.354, 0.335, 0.335, 0.348, 0.368, 0.388, 0.414, 0.434, 0.465, 0.489, 0.511,
                              0.535, 0.553, 0.563, 0.565, 0.564, 0.564]
    static let vSG: [Float] = [5.156, 5.156, 4.954, 4.859, 4.676, 4.472, 4.206, 3.904, 3.571, 3.211, 2.878, 2.549, 2.243,
                               1.956, 1.740, 1.558, 1.436, 1.345, 1.345]
    static let vLM: [Float] = [19.820, 19.820, 17.741, 17.081, 16.678, 16.458, 16.267, 15.919, 15.685, 15.259, 15.125,
                               14.848, 14.711, 14.680, 14.608, 14.537, 14.520, 14.269, 14.269]
    // Diagonal stroke.
    static let dP: [Float] = [219.09, 219.09, 219.17, 219.18, 219.25, 217.08, 211.81, 203.10, 191.90, 178.89, 163.69,
                              146.59, 127.89, 108.03, 86.78, 65.11, 41.71, 18.47, 0.00]
    static let dA: [Float] = [0.331, 0.331, 0.328, 0.329, 0.327, 0.327, 0.336, 0.352, 0.367, 0.390, 0.417, 0.438, 0.464,
                              0.488, 0.510, 0.522, 0.531, 0.521, 0.521]
    static let dSG: [Float] = [5.047, 5.047, 5.042, 5.044, 5.037, 4.942, 4.785, 4.571, 4.292, 3.949, 3.617, 3.267, 2.976,
                               2.659, 2.426, 2.203, 2.095, 1.993, 1.993]
    static let dLM: [Float] = [16.971, 16.971, 16.896, 16.903, 16.874, 16.717, 16.570, 16.350, 16.073, 15.752, 15.541,
                               15.221, 15.034, 14.931, 14.768, 14.550, 14.498, 14.114, 14.114]
    static let table: [Float] = s + vP + vA + vSG + vLM + dP + dA + dSG + dLM

    /// Rest geometry in asset pixels (768 box): centre, angle (radians, y up), half-length.
    static let vRest = SIMD4<Float>(383.5, 386.75, .pi / 2, 353.25)
    static let dRest = SIMD4<Float>(383.96875, 384.02940, 44.9 * .pi / 180, 463.75)
    /// The single thin line: centre and half-length.
    static let lineCenter = SIMD2<Float>(384, 385)
    static let lineHalf: Float = 285

    /// Geometry at morph e (0 = crossed logo, 1 = one thin horizontal line; small overshoot past 0 allowed).
    static func morph(_ eIn: CGFloat) -> (v: SIMD4<Float>, d: SIMD4<Float>, ws: Float, ps: Float) {
        let e = Float(min(max(eIn, -0.2), 1))
        let es = (e >= 0 && e <= 1) ? e * e * (3 - 2 * e) : e
        func one(_ q: SIMD4<Float>) -> SIMD4<Float> {
            SIMD4(q.x + (lineCenter.x - q.x) * e, q.y + (lineCenter.y - q.y) * e, q.z * (1 - e), q.w + (lineHalf - q.w) * es)
        }
        return (one(vRest), one(dRest), 1 - 0.55 * es, 1 - 0.12 * es)
    }

    static func smooth(_ x: CGFloat) -> CGFloat { let t = min(max(x, 0), 1); return t * t * (3 - 2 * t) }
    /// How much of the official image shows (1 = only the real asset).
    static func restMix(_ e: CGFloat) -> CGFloat { 1 - smooth((e - 0.02) / 0.10) }

    static let restSize: CGFloat = 56
    /// Grown size and drop while lifted into the pull gap.
    static let liftedScale: CGFloat = 0.9
    static let liftedDrop: CGFloat = 30
    /// GB-49 spec: the morph and the return spring with response 0.5, damping 0.6.
    static let spring = Animation.spring(response: 0.5, dampingFraction: 0.6)
}

/// The moving logo. Animatable, so SwiftUI's spring drives `e` and `lift` frame by frame.
struct InlyLogoMorphStage: View, Animatable {
    var e: CGFloat
    var lift: CGFloat
    var breath: CGFloat = 1      // 0...1 while refreshing, 1 otherwise
    var pulsing: Bool = false
    #if INLY_ZOEY_CHAT
    /// 0...1 how much of Zoey's voice reaction is mixed in (0 = today's mark).
    var voiceMix: CGFloat = 0
    /// Smoothed low / mid / high bands from the shared playback meter.
    var voiceBands: SIMD3<CGFloat> = .zero
    /// Tab-size reaction stays very sparse and faint.
    var tabFaint: Bool = false
    /// Drawn size; the Home header uses the 56 pt rest size, the nav slot a tab size.
    var displaySize: CGFloat = InlyLogoTrace.restSize
    #endif

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(e, lift) }
        set { e = newValue.first; lift = newValue.second }
    }

    var body: some View {
        #if INLY_ZOEY_CHAT
        let base = displaySize
        let mix = min(max(voiceMix, 0), 1)
        let faint: Float = tabFaint ? 0.35 : 1
        let rest = InlyLogoTrace.restMix(e) * (1 - mix)
        let atRest = e.magnitude < 0.0005 && lift.magnitude < 0.0005 && !pulsing && mix < 0.001
        #else
        let base = InlyLogoTrace.restSize
        let rest = InlyLogoTrace.restMix(e)
        let atRest = e.magnitude < 0.0005 && lift.magnitude < 0.0005 && !pulsing
        #endif
        let size = base * (1 + InlyLogoTrace.liftedScale * lift)
        ZStack {
            if !atRest && rest < 0.999 {
                let g = InlyLogoTrace.morph(e)
                let lineBreath: Float = pulsing ? Float(0.72 + 0.28 * breath) : 1
                #if INLY_ZOEY_CHAT
                // Only length, thickness, and soft light move, inside the traced strokes.
                let lenV = g.v.w * (pulsing ? Float(0.9 + 0.1 * breath) : 1) * (1 + 0.07 * Float(voiceBands.x) * Float(mix) * faint)
                let lenD = g.d.w * (pulsing ? Float(0.9 + 0.1 * breath) : 1) * (1 + 0.07 * Float(voiceBands.y) * Float(mix) * faint)
                let weight = g.ws * (1 + 0.10 * Float(voiceBands.x * 0.5 + voiceBands.y * 0.5) * Float(mix) * faint)
                let light = g.ps * (1 + 0.16 * Float(voiceBands.z) * Float(mix) * faint)
                let alpha = Float(1 - rest) * lineBreath * (1 + 0.12 * Float(mix) * faint)
                let vStroke = SIMD4<Float>(g.v.x, g.v.y, g.v.z, lenV)
                let dStroke = SIMD4<Float>(g.d.x, g.d.y, g.d.z, lenD)
                let pack = SIMD4<Float>(768 / Float(size), weight, light, alpha)
                #else
                let vStroke = SIMD4<Float>(g.v.x, g.v.y, g.v.z, g.v.w * (pulsing ? Float(0.9 + 0.1 * breath) : 1))
                let dStroke = SIMD4<Float>(g.d.x, g.d.y, g.d.z, g.d.w * (pulsing ? Float(0.9 + 0.1 * breath) : 1))
                let pack = SIMD4<Float>(768 / Float(size), g.ws, g.ps, Float(1 - rest) * lineBreath)
                #endif
                Rectangle()
                    .fill(Color.white)
                    .colorEffect(ShaderLibrary.inlyLogoMorph(
                        .float4(vStroke.x, vStroke.y, vStroke.z, vStroke.w),
                        .float4(dStroke.x, dStroke.y, dStroke.z, dStroke.w),
                        .float4(pack.x, pack.y, pack.z, pack.w),
                        .floatArray(InlyLogoTrace.table)))
                    .frame(width: size, height: size)
                    .allowsHitTesting(false)
            }
            if rest > 0.001 {
                InlyAppLogo()                       // the official asset, untouched
                    .frame(width: size, height: size)
                    .opacity(rest)
            }
        }
        .frame(width: size, height: size)
        .offset(y: InlyLogoTrace.liftedDrop * lift)
        .accessibilityHidden(true)
    }
}
#endif


