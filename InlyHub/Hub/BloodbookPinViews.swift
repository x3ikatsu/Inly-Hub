// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public Bloodbook pin hunt: the marks, the "2 of 5 found" count, the found report, and Believe or
// Doubt on a hold menu (nav-only: no action buttons on the screen). Admin keeps its own HerPin views.

#if !INLY_ADMIN

import SwiftUI
import UIKit

/// Draws the visible pins where they sit in the artwork, following the camera every frame.
/// Hit-testing is off: pins are found by tapping or by holding one in the middle.
struct BloodbookPinLayer: View {
    var engine: BBSIFeedEngine
    @Binding var openPin: BBSIPin?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var showing: Bool { engine.mode == .forward && engine.depth > 0 && !engine.visiblePins.isEmpty }

    var body: some View {
        TimelineView(.animation(paused: !showing || openPin != nil)) { ctx in
            Canvas { g, size in
                guard showing else { return }
                let z = max(engine.living.zoom, 1)
                let t = ctx.date.timeIntervalSinceReferenceDate
                for p in engine.visiblePins {
                    let s = engine.living.screenPoint(ofArtwork: p.position)
                    let pt = CGPoint(x: CGFloat(s.x) * size.width, y: CGFloat(s.y) * size.height)
                    guard pt.x > -20, pt.x < size.width + 20, pt.y > -20, pt.y < size.height + 20 else { continue }
                    let isFound = engine.foundPins.contains(p.id)
                    var a = Double(BBSIPinWorld.strength(screen: s, zoom: z)) * (p.layer == 2 ? 0.85 : 1)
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
        .accessibilityLabel(showing ? "Hidden pins. \(engine.foundVisibleCount) of \(engine.visiblePins.count) found. Fiction." : "")
        .accessibilityHidden(!showing)
        .accessibilityAction(named: "Find the next pin") { findNext() }
        .sheet(item: $openPin) { p in
            BloodbookPinReport(engine: engine, pin: p)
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

    private func findNext() {
        guard let p = engine.visiblePins.first(where: { !engine.foundPins.contains($0.id) }) else { return }
        if engine.findPin(p) {
            HubHaptics.select()
            openPin = p
            UIAccessibility.post(notification: .announcement, argument: "Found a pin. \(engine.foundVisibleCount) of \(engine.visiblePins.count) found.")
        }
    }
}

/// "2 of 5 found", only while Deeper. Never moves anything else.
struct BloodbookPinCount: View {
    var engine: BBSIFeedEngine

    var body: some View {
        let total = engine.visiblePins.count
        let active = total > 0 && engine.mode == .forward && engine.depth > 0
        Group {
            if active {
                Text("\(engine.foundVisibleCount) of \(total) found")
                    .font(.inly(11, weight: .medium))
                    .tracking(0.6)
                    .foregroundStyle(HubTheme.markCore.opacity(0.55))
                    .contentTransition(.numericText())
                    .accessibilityLabel("\(engine.foundVisibleCount) of \(total) pins found")
                    .accessibilityIdentifier("bloodbook.pins.count")
            } else {
                Text(" ").font(.inly(11, weight: .medium)).accessibilityHidden(true)
            }
        }
        .opacity(active ? 1 : 0)
        .allowsHitTesting(false)
    }
}

/// The report behind a found pin. Believe or Doubt live in a hold menu, not as on-screen buttons.
struct BloodbookPinReport: View {
    var engine: BBSIFeedEngine
    var pin: BBSIPin
    @State private var holdMenu = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let r = pin.report
        let belief = engine.belief(of: pin)
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Text(pin.layer > 1 ? "Bloodbook · Deeper" : "Bloodbook")
                    .font(.inly(12, weight: .semibold))
                    .tracking(1.8)
                    .textCase(.uppercase)
                    .foregroundStyle(HubTheme.markCore.opacity(0.5))
                Text(r.headline)
                    .font(.inly(22, weight: .regular))
                    .foregroundStyle(HubTheme.fg)
                Text(r.body)
                    .font(.inly(15))
                    .foregroundStyle(HubTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(r.sourceName)
                        .font(.inly(13, weight: .medium))
                        .foregroundStyle(HubTheme.markCore.opacity(0.7))
                    Text(r.sourceDetail)
                        .font(.inly(12))
                        .foregroundStyle(HubTheme.dim)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(HubTheme.mark.opacity(0.25))
                            Capsule().fill(HubTheme.markCore).frame(width: geo.size.width * max(0.04, min(r.reliability, 1)))
                        }
                    }
                    .frame(height: 3)
                    if pin.layer > 1 {
                        Text("Found further in. Evidence this deep is harder to trust.")
                            .font(.inly(12))
                            .foregroundStyle(HubTheme.dim)
                    }
                    if belief != 0 {
                        Text(belief > 0 ? "Believed" : "Doubted")
                            .font(.inly(12, weight: .medium))
                            .foregroundStyle(HubTheme.markCore.opacity(0.7))
                    }
                }
                Text("Fiction. Nothing here is real. Some sources are wrong on purpose. Hold for Believe or Doubt.")
                    .font(.inly(12))
                    .foregroundStyle(HubTheme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .padding(.top, 26)
            .opacity(holdMenu ? 0.35 : 1)

            if holdMenu {
                VStack(spacing: 0) {
                    holdRow("Believe", selected: belief == 1) { setBelief(1) }
                    holdRow("Doubt", selected: belief == -1) { setBelief(-1) }
                }
                .frame(maxWidth: 220)
                .holdMenuGlass(in: RoundedRectangle(cornerRadius: ProfilePopoverLayout.cornerRadius, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .transition(.opacity)
                .accessibilityIdentifier("bloodbook.pin.hold")
            }
        }
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.3) {
            HubHaptics.play(.holdRecognized)
            withAnimation(reduceMotion ? nil : HubTheme.ease) { holdMenu = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bloodbook.pin.report")
        .accessibilityHint("Hold for Believe or Doubt.")
        .accessibilityAction(named: "Believe") { setBelief(1) }
        .accessibilityAction(named: "Doubt") { setBelief(-1) }
    }

    private func holdRow(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HubHaptics.play(.pickCommit)
            action()
        } label: {
            HStack {
                Text(label)
                    .font(.inly(15, weight: .medium))
                    .foregroundStyle(selected ? HubTheme.markCore : HubTheme.fg)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .font(.inly(13, weight: .semibold))
                        .foregroundStyle(HubTheme.markCore)
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("bloodbook.pin.\(label.lowercased())")
    }

    private func setBelief(_ value: Int) {
        engine.believePin(pin, value)
        withAnimation(reduceMotion ? nil : HubTheme.ease) { holdMenu = false }
    }
}

/// Simultaneous tap-to-find and a dwell watch, so Stay / Deeper / Enough and the sky's own tap still work.
struct BloodbookPinGestures: ViewModifier {
    var engine: BBSIFeedEngine
    var enabled: Bool
    @Binding var openPin: BBSIPin?
    @State private var size: CGSize = .zero
    @State private var dwellStart: [String: Date] = [:]

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .simultaneousGesture(
                SpatialTapGesture(coordinateSpace: .local).onEnded { v in
                    guard enabled, size.width > 0, size.height > 0 else { return }
                    tap(at: SIMD2(Float(v.location.x / size.width), Float(v.location.y / size.height)),
                        aspect: Float(size.width / max(size.height, 1)))
                },
                including: enabled ? .all : .subviews
            )
            .task(id: enabled && engine.mode == .forward && engine.depth > 0) {
                dwellStart = [:]
                guard enabled else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(100))
                    tick()
                }
            }
            .onChange(of: engine.pinWorld.seed) { _, _ in
                openPin = nil
                dwellStart = [:]
            }
            .onChange(of: engine.mode) { _, mode in
                if mode != .forward {
                    openPin = nil
                    dwellStart = [:]
                }
            }
    }

    private func discover(_ p: BBSIPin, how: String) {
        guard engine.findPin(p) else { return }
        HubHaptics.select()
        openPin = p
        UIAccessibility.post(notification: .announcement, argument: "Found a pin. \(engine.foundVisibleCount) of \(engine.visiblePins.count) found.")
        _ = how
    }

    private func tap(at uv: SIMD2<Float>, aspect: Float) {
        guard engine.mode == .forward, engine.depth > 0, engine.living.zoom > 1.25 else { return }
        var best: (BBSIPin, Float)?
        for p in engine.visiblePins where !engine.foundPins.contains(p.id) {
            let s = engine.living.screenPoint(ofArtwork: p.position)
            let d = SIMD2(s.x - uv.x, (s.y - uv.y) / max(aspect, 0.1))
            let dist = (d.x * d.x + d.y * d.y).squareRoot()
            if dist < 0.075, dist < (best?.1 ?? 1) { best = (p, dist) }
        }
        if let (p, _) = best { discover(p, how: "tap") }
    }

    private func tick() {
        guard engine.mode == .forward, engine.depth > 0, engine.living.zoom > 1.25, openPin == nil else { return }
        let now = Date()
        for p in engine.visiblePins where !engine.foundPins.contains(p.id) {
            let s = engine.living.screenPoint(ofArtwork: p.position)
            let d = ((s.x - 0.5) * (s.x - 0.5) + (s.y - 0.5) * (s.y - 0.5)).squareRoot()
            if d < 0.06 {
                let start = dwellStart[p.id] ?? now
                dwellStart[p.id] = start
                if now.timeIntervalSince(start) > 0.7 { discover(p, how: "dwell"); break }
            } else {
                dwellStart[p.id] = nil
            }
        }
    }
}

#endif
