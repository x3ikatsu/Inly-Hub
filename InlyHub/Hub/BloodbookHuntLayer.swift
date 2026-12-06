// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Bloodbook's invisible pins, drawn into the world (never a HUD): the book that opens in the world on a find.
// The world flash, Zoey's figure and your body are drawn by the renderer in the 3D scene (BBSIFigures).
// Everything is placed with the sky renderer's own camera (BBSIHuntRules.project), so it turns with the look.
// No text announces anything. Reduce Motion and Reduce Flashing calm the flash and the sway.
// Zoey's 3D slot holds a neutral placeholder shape until Ry approves her look; your hands are final-pipeline.

#if !INLY_ADMIN
import SwiftUI
import UIKit

struct BloodbookHuntLayer: View {
    let engine: BBSIFeedEngine
    var isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(paused: !isActive)) { _ in
                let h = engine.hunt
                let forward = engine.mode == .forward
                ZStack {
                    // The world flash (a soft lift at a photosensitivity-safe rate, < 3 Hz) is drawn by the renderer now,
                    // inside the one-red grade (BBSIFrame.huntFlash), so it can never go past #690008.

                    // Realism step 4: Zoey's figure and your body are in the 3D scene now (BBSIFigures, drawn by the
                    // renderer: lit by the storm, shadowed, in the fog). The dot sprites are gone.

                    if forward, let i = h.bookPin, let p = place(h.bookDirection, geo.size) {
                        BloodbookWorldBook(report: report(i), opened: 1 - h.bookLeft / BBSIHuntRules.bookHold,
                                           calm: reduceMotion)
                            .frame(width: min(geo.size.width * 0.78, 340))
                            .position(x: p.x, y: p.y)
                    }

                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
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

    /// Photoreal B&W pass: black pages (#000000), soft off-white ink, the source in Inly Red, a hairline
    /// #690008 gutter. No pale panel.
    @ViewBuilder private func page(left: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if left {
                Text(report?.headline ?? "")
                    .font(.inly(15, weight: .semibold))
                    .foregroundStyle(BBSIPalette.core.opacity(0.92))
                Spacer(minLength: 0)
                Text(report?.sourceName ?? "")
                    .font(.inly(11))
                    .foregroundStyle(InlyCrimson.brand)
            } else {
                Text(report?.body ?? "")
                    .font(.inly(13))
                    .foregroundStyle(BBSIPalette.core.opacity(0.80))
                Spacer(minLength: 0)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(Inly.Color.pfpBlack)
        .overlay(alignment: left ? .trailing : .leading) {
            Rectangle().fill(InlyCrimson.brand).frame(width: 0.5)
        }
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
