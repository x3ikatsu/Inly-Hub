// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Bloodbook's invisible pins, drawn into the world (never a HUD): the world flash as you get close, Zoey's figure
// at her distance, the book that opens in the world on a find, and your body once the first pin is found.
// Everything is placed with the sky renderer's own camera (BBSIHuntRules.project), so it turns with the look.
// No text announces anything. Reduce Motion and Reduce Flashing calm the flash and the sway.
// The point-cloud figure and hands are placeholders until there is an approved Zoey figure and body asset.

#if !INLY_ADMIN
import SwiftUI
import UIKit

struct BloodbookHuntLayer: View {
    let engine: BBSIFeedEngine
    var isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(paused: !isActive)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                let h = engine.hunt
                let calm = reduceMotion || engine.reduceFlashing
                let forward = engine.mode == .forward
                ZStack {
                    // The world flash: a soft brightness lift at a photosensitivity-safe rate (< 3 Hz), not a strobe.
                    let amp = forward ? BBSIHuntRules.flashAmp(proximity: h.proximity, reduce: calm) : 0
                    let hz = BBSIHuntRules.flashHz(proximity: h.proximity, reduce: calm)
                    BBSIPalette.core
                        .opacity(amp * (0.5 - 0.5 * cos(2 * .pi * hz * h.time)))
                        .blendMode(.screen)
                        .ignoresSafeArea()

                    if forward, h.zoey != .none, h.zoey != .inYourEar,
                       let p = place(h.zoeyDirection, geo.size) {
                        ZoeyFigure(tier: h.zoey, time: t, calm: calm)
                            .frame(width: geo.size.height * figureScale(h.zoey) * 0.42, height: geo.size.height * figureScale(h.zoey))
                            .position(x: p.x, y: p.y)
                            .accessibilityHidden(true)
                    }

                    if forward, let i = h.bookPin, let p = place(h.bookDirection, geo.size) {
                        BloodbookWorldBook(report: report(i), opened: 1 - h.bookLeft / BBSIHuntRules.bookHold,
                                           calm: reduceMotion)
                            .frame(width: min(geo.size.width * 0.78, 340))
                            .position(x: p.x, y: p.y)
                    }

                    if h.bodyVisible {
                        BloodbookBody(time: t, sway: reduceMotion ? 0 : Double(engine.look360?.speed ?? 0), calm: reduceMotion)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }

    private func figureScale(_ tier: BBSIZoeyTier) -> Double {
        switch tier {
        case .far: 0.09
        case .close: 0.24
        case .superClose: 0.55
        default: 0
        }
    }

    private func place(_ d: SIMD3<Float>, _ size: CGSize) -> CGPoint? {
        let b = engine.look360?.basis ?? (right: SIMD3<Float>(1, 0, 0), up: SIMD3<Float>(0, 1, 0), forward: SIMD3<Float>(0, 0, 1))
        let aspect = Float(size.width / max(size.height, 1))
        guard let uv = BBSIHuntRules.project(d, right: b.right, up: b.up, forward: b.forward, aspect: aspect,
                                             lens: engine.living.zoom) else { return nil }
        return CGPoint(x: CGFloat(uv.x) * size.width, y: CGFloat(uv.y) * size.height)
    }

    private func report(_ i: Int) -> BBSIPinReport? {
        let pins = engine.pinWorld.pins
        return pins.isEmpty ? nil : pins[i % pins.count].report
    }
}

/// A figure made of points, standing in the world. Placeholder for an approved Zoey figure asset.
private struct ZoeyFigure: View {
    let tier: BBSIZoeyTier
    let time: Double
    let calm: Bool
    private static let points: [CGPoint] = {
        var r = SeededDots(state: 0x2E0E)
        var pts: [CGPoint] = []
        func blob(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ n: Int) {
            for _ in 0..<n {
                let a = r.unit() * 2 * .pi, d = r.unit().squareRoot()
                pts.append(CGPoint(x: cx + cos(a) * rx * d, y: cy + sin(a) * ry * d))
            }
        }
        blob(0.5, 0.09, 0.11, 0.08, 90)    // head
        blob(0.5, 0.18, 0.05, 0.03, 20)    // neck
        blob(0.5, 0.36, 0.22, 0.17, 260)   // shoulders and chest
        blob(0.5, 0.58, 0.17, 0.12, 160)   // waist
        blob(0.4, 0.82, 0.08, 0.17, 120)   // legs
        blob(0.6, 0.82, 0.08, 0.17, 120)
        return pts
    }()

    var body: some View {
        Canvas { c, size in
            let base: Double = tier == .far ? 0.35 : (tier == .close ? 0.5 : 0.65)
            for (k, p) in Self.points.enumerated() {
                let shimmer = calm ? 1 : 0.75 + 0.25 * sin(time * 1.3 + Double(k) * 0.7)
                let s: CGFloat = tier == .far ? 1 : 1.6
                c.fill(Path(ellipseIn: CGRect(x: p.x * size.width, y: p.y * size.height, width: s, height: s)),
                       with: .color(BBSIPalette.core.opacity(base * shimmer)))
            }
        }
    }
}

/// The book that opens in the world on a find. Covers in #000000 edged in Inly Red; the report on the pages.
private struct BloodbookWorldBook: View {
    let report: BBSIPinReport?
    let opened: Double
    let calm: Bool

    var body: some View {
        let open = calm ? 1 : min(opened / 0.12, 1)   // the cover swings open in the first ~1.4 s
        HStack(spacing: 0) {
            page(left: true)
                .rotation3DEffect(.degrees(-170 * (1 - open)), axis: (x: 0, y: 1, z: 0), anchor: .trailing, perspective: 0.6)
            page(left: false)
        }
        .padding(6)
        .background(Inly.Color.pfpBlack, in: .rect(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(InlyCrimson.brand, lineWidth: 1.5))
        .shadow(color: InlyCrimson.brand.opacity(0.6), radius: 18)
        .rotation3DEffect(.degrees(18), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
        .scaleEffect(calm ? 1 : 0.7 + 0.3 * open)
        .opacity(min(opened / 0.05, 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(report.map { "A book lies open. \($0.headline). \($0.body)" } ?? "A book lies open.")
    }

    @ViewBuilder private func page(left: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if left {
                Text(report?.headline ?? "")
                    .font(.inly(15, weight: .semibold))
                Spacer(minLength: 0)
                Text(report?.sourceName ?? "")
                    .font(.inly(11))
                    .opacity(0.7)
            } else {
                Text(report?.body ?? "")
                    .font(.inly(13))
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(Inly.Color.pfpBlack)
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(BBSIPalette.core.opacity(0.92))
    }
}

/// Your body: two point-cloud hands at the bottom of the view, there for good after the first pin.
/// Placeholder for an approved body asset.
private struct BloodbookBody: View {
    let time: Double
    let sway: Double
    let calm: Bool
    private static let hand: [CGPoint] = {
        var r = SeededDots(state: 0xB0D1)
        var pts: [CGPoint] = []
        func blob(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ n: Int) {
            for _ in 0..<n {
                let a = r.unit() * 2 * .pi, d = r.unit().squareRoot()
                pts.append(CGPoint(x: cx + cos(a) * rx * d, y: cy + sin(a) * ry * d))
            }
        }
        blob(0.5, 0.62, 0.26, 0.2, 260)          // palm
        for (i, x) in [0.3, 0.43, 0.56, 0.69].enumerated() {   // fingers
            blob(x, 0.3 - (i == 1 || i == 2 ? 0.04 : 0), 0.05, 0.16, 60)
        }
        blob(0.84, 0.55, 0.06, 0.13, 50)          // thumb
        blob(0.5, 0.95, 0.2, 0.12, 120)           // wrist
        return pts
    }()

    var body: some View {
        Canvas { c, size in
            let w = size.width * 0.42, hgt = size.width * 0.5
            let breathe = calm ? 0 : 3 * sin(time * 0.8)
            let drift = calm ? 0 : min(sway, 3) * 4
            for side in [-1.0, 1.0] {
                let ox = side < 0 ? size.width * 0.02 - drift : size.width * 0.56 + drift
                let oy = size.height - hgt * 0.62 + breathe
                for p in Self.hand {
                    let x = side < 0 ? 1 - p.x : p.x
                    c.fill(Path(ellipseIn: CGRect(x: ox + x * w, y: oy + p.y * hgt, width: 1.5, height: 1.5)),
                           with: .color(BBSIPalette.core.opacity(0.42)))
                }
            }
        }
    }
}

private nonisolated struct SeededDots {
    var state: UInt64
    mutating func unit() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }
}

/// Game-feel haptics for the hunt. Through UIKit generators, so they follow the system haptics setting.
@MainActor
enum BloodbookHuntHaptics {
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let heavy = UIImpactFeedbackGenerator(style: .heavy)

    /// Stay's hidden save landed. One low tap, nothing on screen.
    static func saved() { soft.impactOccurred(intensity: 0.5) }
    /// Stay resumed the save: two quick taps.
    static func resumed() {
        rigid.impactOccurred(intensity: 0.45)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { rigid.impactOccurred(intensity: 0.6) }
    }
    /// Zoey came a step closer.
    static func nearer(_ tier: BBSIZoeyTier) { rigid.impactOccurred(intensity: 0.2 + 0.15 * CGFloat(tier.rawValue)) }
    /// A pin found: a rising three-beat, then the book. The first pin lands harder.
    static func found(first: Bool) {
        heavy.prepare()
        for (i, k) in [0.35, 0.6, first ? 1.0 : 0.85].enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12 * Double(i)) { heavy.impactOccurred(intensity: k) }
        }
    }
}
#endif
