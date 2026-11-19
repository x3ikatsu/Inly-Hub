// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// pub-her-look-around: Bloodbook's pins (thin glowing red marks on black, drawn with the artwork, never
// over the controls' hit areas), the "2 of 5 found" count, the found report, and Inly SI's caption.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI
import UIKit

/// Draws the visible pins where they sit in the artwork, following the camera every frame.
/// Hit-testing is off: pins are found by tapping (HerLookGestures) or by holding one in the middle.
struct HerPinLayer: View {
    @Bindable var explore: HerExplore
    var engine: BBSIFeedEngine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let showing = explore.depth > 0 && !explore.visiblePins.isEmpty
        TimelineView(.animation(paused: !showing || explore.openPin != nil)) { ctx in
            Canvas { g, size in
                guard showing else { return }
                let z = explore.currentZoom
                let t = ctx.date.timeIntervalSinceReferenceDate
                for p in explore.visiblePins {
                    guard let s = explore.screenPoint(p) else { continue }
                    let pt = CGPoint(x: CGFloat(s.x) * size.width, y: CGFloat(s.y) * size.height)
                    guard pt.x > -20, pt.x < size.width + 20, pt.y > -20, pt.y < size.height + 20 else { continue }
                    let isFound = explore.found.contains(p.id)
                    var a = Double(HerExplore.strength(screen: s, zoom: z)) * (p.layer == 2 ? 0.85 : 1)
                    if !reduceMotion && !isFound { a *= 0.85 + 0.15 * sin(t * 1.7 + Double(p.position.x) * 9) }
                    if isFound { a = 0.22 }
                    draw(&g, at: pt, alpha: a, layer: p.layer, found: isFound)
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .opacity(showing ? 1 : 0)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: showing)
        .accessibilityElement()
        .accessibilityLabel(showing ? "Hidden pins. \(explore.foundVisible) of \(explore.visiblePins.count) found. Fiction." : "")
        .accessibilityHidden(!showing)
        .accessibilityAction(named: "Look toward the next pin") { explore.lookTowardNextPin() }
        .sheet(item: $explore.openPin) { p in
            HerPinReport(explore: explore, pin: p)
                .presentationDetents([.medium, .large])
                .hubSheetChrome()
        }
    }

    /// A thin vertical stroke with a short crossbar, glowing Inly red; layer 2 is a broken stroke.
    private func draw(_ g: inout GraphicsContext, at p: CGPoint, alpha: Double, layer: Int, found: Bool) {
        var path = Path()
        if layer == 2 {
            path.move(to: CGPoint(x: p.x, y: p.y - 11)); path.addLine(to: CGPoint(x: p.x, y: p.y - 3))
            path.move(to: CGPoint(x: p.x, y: p.y + 2)); path.addLine(to: CGPoint(x: p.x, y: p.y + 11))
        } else {
            path.move(to: CGPoint(x: p.x, y: p.y - 11)); path.addLine(to: CGPoint(x: p.x, y: p.y + 11))
        }
        path.move(to: CGPoint(x: p.x - 4, y: p.y - 5)); path.addLine(to: CGPoint(x: p.x + 4, y: p.y - 5))
        var glow = g
        glow.addFilter(.blur(radius: 4))
        glow.stroke(path, with: .color(HubTheme.markHot.opacity(alpha * 0.9)), lineWidth: 3)
        g.stroke(path, with: .color((found ? HubTheme.mark : HubTheme.markCore).opacity(alpha)), lineWidth: 0.9)
    }
}

/// "2 of 5 found", only while Deeper. Never moves anything else.
struct HerPinCount: View {
    var explore: HerExplore

    var body: some View {
        let total = explore.visiblePins.count
        let active = total > 0 && explore.depth > 0
        // When there is nothing to count (RR, or not Deeper) only an invisible spacer is drawn, so layout never
        // moves and VoiceOver never hears "0 of 0 pins found" (run 20261117-231252 found it exposed in RR).
        Group {
            if active {
                Text("\(explore.foundVisible) of \(total) found")
                    .accessibilityLabel("\(explore.foundVisible) of \(total) pins found")
                    .accessibilityIdentifier("lookaround.pins.count")
            } else {
                Text(" ").accessibilityHidden(true)
            }
        }
        .font(.inly(11, weight: .medium))
        .tracking(0.6)
        .foregroundStyle(HubTheme.markCore.opacity(0.55))
        .contentTransition(.numericText())
        .opacity(active ? 1 : 0)
        .allowsHitTesting(false)
    }
}

/// The report behind a found pin: in-story source and reliability (the shared SourceTag), Believe or Doubt.
struct HerPinReport: View {
    var explore: HerExplore
    var pin: HerPin
    @State private var worlds = LivingWorlds.shared

    var body: some View {
        let r = pin.report
        let belief = explore.belief(pin)
        VStack(alignment: .leading, spacing: 14) {
            Text("Bloodbook · found in Deeper \(pin.layer)")
                .font(.system(size: 12, weight: .semibold)).tracking(1.8).textCase(.uppercase)
                .foregroundStyle(HubTheme.markCore.opacity(0.5))
            Text(r.headline).font(.system(size: 22, weight: .regular, design: .serif)).foregroundStyle(HubTheme.fg)
            Text(r.body).font(.inly(15)).foregroundStyle(HubTheme.muted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                SourceTag(info: SourceConfidence(
                    sources: [InlySource(kind: .story, name: r.sourceName, detail: r.sourceDetail, at: r.at)],
                    confidence: InlyConfidence(score: r.reliability),
                    why: pin.layer > 1 ? "Found at the second Deeper. Evidence this deep is harder to trust." : "Found in the scene at the first Deeper.",
                    fictional: true, changed: pin.layer > 1))
                Spacer()
                button("Believe", "checkmark", 1, on: belief == 1)
                button("Doubt", "questionmark", -1, on: belief == -1)
            }
            Text("Fiction. Nothing here is real. Some sources are wrong on purpose. You decide what to believe.")
                .font(.inly(12)).foregroundStyle(HubTheme.dim).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 26)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lookaround.pin.report")
    }

    private func button(_ label: String, _ icon: String, _ v: Int, on: Bool) -> some View {
        Button { HubHaptics.select(); explore.believe(pin, v) } label: {
            Label(label, systemImage: icon)
                .font(.inly(13, weight: .semibold))
                .foregroundStyle(on ? HubTheme.markCore : HubTheme.muted)
                .padding(.horizontal, 12).frame(height: 34)
                .overlay(Capsule().stroke(on ? HubTheme.markHot : HubTheme.mark.opacity(0.5), lineWidth: 0.6)
                    .shadow(color: HubTheme.markHot.opacity(on ? 0.8 : 0), radius: 3))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("lookaround.pin.\(label.lowercased())")
    }
}

/// Inly SI's line after a lightning glitch. Captions are always on, whatever the voice settings.
struct HerGlitchCaption: View {
    var explore: HerExplore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack {
            Spacer()
            if let line = explore.captionText {
                VStack(spacing: 4) {
                    Text("Inly SI")
                        .font(.inly(10, weight: .semibold)).tracking(1.6).textCase(.uppercase)
                        .foregroundStyle(HubTheme.markCore.opacity(0.55))
                    Text(line)
                        .font(.system(size: 17, weight: .regular, design: .serif))
                        .foregroundStyle(HubTheme.fg)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(HubTheme.mark.opacity(0.5), lineWidth: 0.6))
                .padding(.horizontal, 28)
                .transition(.opacity)
                // 18 Nov 2026: read as one caption ("Inly SI, <line>"). Without this the identifier landed on
                // the small "Inly SI" label alone and VoiceOver read the two parts separately.
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("lookaround.glitch.caption")
            }
        }
        .animation(reduceMotion ? .linear(duration: 0.2) : .easeInOut(duration: 0.45), value: explore.captionText)
        .allowsHitTesting(false)
    }
}
