// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin only (pub-inlysi-shaped-answers). The fixed library of Inly-designed parts.
// Thin glowing red on black, native springs. Every part has VoiceOver labels and adjustable
// actions, scales with Dynamic Type, and drops movement under Reduce Motion.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI
import UIKit

private enum ShapedLook {
    static let line: CGFloat = 1
    static let glow = HubTheme.markHot
    static let text = Color(red: 242 / 255, green: 242 / 255, blue: 247 / 255)
    static let spring = Animation.spring(response: 0.34, dampingFraction: 0.86)
}

/// One Inly SI reply drawn as a shaped answer: the short line, the part, fuzzy chips, the source tag.
struct ShapedAnswerRow: View {
    var messageID: UUID
    var words: String
    var spec: ShapedSpec
    var canSay: Bool
    var onSay: (String) -> Void
    private var store: ShapedAnswerStore { .shared }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text(spec.line)
                    .font(.inly(17))
                    .lineSpacing(4)
                    .foregroundStyle(ShapedLook.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                part
                if let fuzzy = spec.fuzzy, !fuzzy.isEmpty {
                    ShapedFuzzyChips(chips: fuzzy) { chip in nudge(chip) }
                }
                HStack(spacing: 12) {
                    SourceTag(info: ShapedSourceAdapter.info(spec))
                    Spacer(minLength: 0)
                    Button(store.showWords.contains(messageID) ? "Hide words" : "Words") {
                        withAnimation(ShapedLook.spring) {
                            if store.showWords.contains(messageID) { store.showWords.remove(messageID) } else { store.showWords.insert(messageID) }
                        }
                    }
                    .font(.inly(12, weight: .medium, relativeTo: .caption))
                    .foregroundStyle(HubTheme.muted)
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows Inly SI's reply as plain text")
                }
                if store.showWords.contains(messageID), !words.isEmpty {
                    Text(words)
                        .font(.inly(15))
                        .foregroundStyle(HubTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shaped.\(spec.kind.rawValue)")
    }

    @ViewBuilder
    private var part: some View {
        switch spec.kind {
        case .leaveSlider:
            if let s = spec.slider {
                ShapedLeaveSlider(slider: s, canSay: canSay,
                                  onChange: { v in store.update(messageID) { $0.slider?.value = v } },
                                  onSay: { v in
                                      store.update(messageID) { $0.picked = String(v) }
                                      ShapedCoreBridge.post("shapedControl", spec, action: "leave-set")
                                      onSay("I'll leave at \(CompanionPractical.fmt(v)).")
                                  })
                if let trip = spec.trip { ShapedTripSnippet(trip: trip) }
            }
        case .dial:
            if let d = spec.dial {
                ShapedDialPart(dial: d, canSay: canSay,
                               onChange: { v in store.update(messageID) { $0.dial?.value = v } },
                               onSay: { v, until in
                                   ShapedCoreBridge.post("shapedControl", spec, action: "dial-set")
                                   onSay("\(d.label) for \(CompanionPractical.span(v)), until \(until).")
                               })
            }
        case .breath:
            if let b = spec.breath { ShapedBreathPart(breath: b) }
        case .choices:
            ShapedChoicePills(options: spec.options ?? [], picked: spec.picked, canSay: canSay) { o in
                store.update(messageID) { $0.picked = o }
                ShapedCoreBridge.post("shapedControl", spec, action: "choice")
                onSay("Let's go with \(o.prefix(1).lowercased() + o.dropFirst()).")
            }
        case .checklist:
            ShapedChecklist(items: spec.items ?? [], done: Set(spec.done ?? []), canSay: canSay,
                            onToggle: { i in
                                store.update(messageID) { s in
                                    var d = Set(s.done ?? [])
                                    if d.contains(i) { d.remove(i) } else { d.insert(i) }
                                    s.done = d.sorted()
                                }
                            },
                            onAllSet: {
                                ShapedCoreBridge.post("shapedControl", spec, action: "checklist-done")
                                onSay("All set, everything's ticked.")
                            })
        case .timeline:
            ShapedTimeline(steps: spec.steps ?? [])
        case .map:
            if let trip = spec.trip { ShapedTripSnippet(trip: trip) }
        case .compare:
            ShapedCompareCards(cards: spec.cards ?? [], picked: spec.picked, canSay: canSay) { title in
                store.update(messageID) { $0.picked = title }
                ShapedCoreBridge.post("shapedControl", spec, action: "compare-pick")
                onSay("I'll go with \(title).")
            }
        case .text:
            EmptyView()
        }
    }

    /// Fuzzy chips are forgiving: they nudge and clamp, never fail.
    private func nudge(_ chip: String) {
        guard let n = ShapedRules.nudge(chip), let next = ShapedRules.apply(n, to: spec) else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(ShapedLook.spring) {
            store.update(messageID) { s in
                s.slider = next.slider; s.dial = next.dial; s.breath = next.breath
                if s.kind == .breath { s.line = next.line }
            }
        }
        ShapedCoreBridge.post("shapedControl", spec, action: "fuzzy")
    }
}

// MARK: - Source tag adapter (pub-source-confidence)

/// Shaped answers use the shared SourceTag from pub-source-confidence; this only maps the spec's source.
enum ShapedSourceAdapter {
    static func info(_ spec: ShapedSpec) -> SourceConfidence {
        let conf: InlyConfidence = spec.source.sure == .high ? .high : spec.source.sure == .medium ? .fair : .low
        let note = spec.source.note
        switch spec.source.from {
        case .appleMaps:
            return SourceConfidence(sources: [InlySource(kind: .maps, detail: note ?? "Apple Maps travel time (opt-in): only the start and destination went to Apple."),
                                              InlySource(kind: .rules, detail: "The leave window is plain math on that time, worked out on this iPhone.")],
                                    confidence: conf, why: "The trip time is Apple Maps' estimate right now; traffic and lights can change it.")
        case .usualTrip:
            return SourceConfidence(sources: [InlySource(kind: .places, detail: note ?? "Your usual trip time, learned on this iPhone from what you told Inly.")],
                                    confidence: conf, why: "It's your usual trip, not today's. Tell Inly the minutes if today is different.")
        case .yourWords:
            return SourceConfidence(sources: [InlySource(kind: .chats, name: "What you said", detail: note ?? "Taken from your message."),
                                              InlySource(kind: .rules, detail: "Worked out on this iPhone with fixed rules, no language model.")],
                                    confidence: conf, why: "No guessing: it's built from what you typed.")
        case .onDevice:
            return SourceConfidence(sources: [InlySource(kind: .rules, detail: note ?? "A fixed Inly part chosen by rules on this iPhone.")],
                                    confidence: conf, why: note == nil ? "Chosen by rules for this kind of question." : "A general starting point, not about you.")
        case .model:
            return SourceConfidence(sources: [InlySource(kind: .model, detail: note ?? "The Inly SI model on this iPhone picked this part.")],
                                    confidence: conf, why: "The model picked the shape; the parts are Inly's own. Tap Words to see its reply.")
        }
    }
}

// MARK: - Fuzzy chips

struct ShapedFuzzyChips: View {
    var chips: [String]
    var onTap: (String) -> Void
    var body: some View {
        HStack(spacing: 8) {
            ForEach(chips, id: \.self) { c in
                Button(c) { onTap(c) }
                    .font(.inly(13, weight: .regular, relativeTo: .footnote))
                    .foregroundStyle(HubTheme.fg.opacity(0.8))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: ShapedLook.line))
                    .contentShape(Capsule())
                    .buttonStyle(HubPressStyle())
                    .accessibilityHint("Adjusts the answer a little")
            }
        }
    }
}

// MARK: - Leave slider

struct ShapedLeaveSlider: View {
    var slider: ShapedSlider
    var canSay: Bool
    var onChange: (Int) -> Void
    var onSay: (Int) -> Void
    @State private var value: Int = 0
    @State private var dragging = false
    @State private var ready = false

    private var span: CGFloat { CGFloat(slider.max - slider.min) }
    private func x(_ v: Int, _ w: CGFloat) -> CGFloat { CGFloat(v - slider.min) / span * w }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.white.opacity(0.16)).frame(height: ShapedLook.line)
                    Rectangle()
                        .fill(HubTheme.mark)
                        .frame(width: max(2, x(slider.goodTo, w) - x(slider.goodFrom, w)), height: 2)
                        .shadow(color: ShapedLook.glow.opacity(0.8), radius: 4)
                        .offset(x: x(slider.goodFrom, w))
                    Circle()
                        .fill(Color.black)
                        .overlay(Circle().stroke(HubTheme.markHot, lineWidth: 1.2))
                        .shadow(color: ShapedLook.glow.opacity(dragging ? 0.95 : 0.55), radius: dragging ? 8 : 4)
                        .frame(width: dragging ? 26 : 22, height: dragging ? 26 : 22)
                        .offset(x: x(value, w) - (dragging ? 13 : 11))
                }
                .frame(height: 34)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            if !dragging { withAnimation(ShapedLook.spring) { dragging = true } }
                            let raw = slider.min + Int((max(0, min(g.location.x, w)) / w * span).rounded())
                            if raw != value {
                                if raw % 5 == 0 || raw == slider.goodFrom || raw == slider.goodTo { UISelectionFeedbackGenerator().selectionChanged() }
                                value = raw
                            }
                        }
                        .onEnded { _ in
                            withAnimation(ShapedLook.spring) { dragging = false }
                            onChange(value)
                        }
                )
            }
            .frame(height: 34)
            // Exposed as a real system slider (VoiceOver, Voice Control "slider", Switch Control, UI tests).
            // Before 18 Nov 2026 it was a plain element with an adjustable action, so assistive tech that looks
            // for sliders could not find it (run 20261117-231252, shaped-answers testLeaveTimeSlider).
            .accessibilityRepresentation {
                Slider(value: Binding(
                    get: { Double(value) },
                    set: { v in
                        let snapped = Int((v / 5).rounded()) * 5
                        value = min(max(snapped, slider.min), slider.max)
                        onChange(value)
                    }
                ), in: Double(slider.min)...Double(slider.max), step: 5) {
                    Text("Leave time")
                }
                .accessibilityValue(ShapedRules.leaveReadout(slider, at: value))
                .accessibilityHint("Swipe up or down to move five minutes")
            }
            .accessibilityIdentifier("shaped.leaveSlider")
            HStack {
                Text(CompanionPractical.fmt(slider.min)).accessibilityHidden(true)
                Spacer()
                Text("be there \(CompanionPractical.fmt(slider.arrive))").accessibilityHidden(true)
                Spacer()
                Text(CompanionPractical.fmt(slider.max)).accessibilityHidden(true)
            }
            .font(.inly(11, relativeTo: .caption))
            .foregroundStyle(HubTheme.dim)
            Text(ShapedRules.leaveReadout(slider, at: value))
                .font(.inly(15, weight: .medium))
                .foregroundStyle(value > slider.goodTo ? HubTheme.markHot : HubTheme.fg)
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.18), value: value)
                .accessibilityHidden(true)
            Button("Leave at \(CompanionPractical.fmt(value))") { onSay(value) }
                .font(.inly(14, weight: .medium))
                .foregroundStyle(canSay ? HubTheme.fg : HubTheme.dim)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .overlay(Capsule().stroke(HubTheme.mark.opacity(0.8), lineWidth: ShapedLook.line))
                .shadow(color: ShapedLook.glow.opacity(0.35), radius: 3)
                .buttonStyle(HubPressStyle())
                .disabled(!canSay)
                .accessibilityHint("Tells Inly SI the time you picked")
        }
        .onAppear { if !ready { value = slider.value; ready = true } }
        .onChange(of: slider.value) { _, v in if !dragging { withAnimation(ShapedLook.spring) { value = v } } }
    }
}

// MARK: - Trip snippet (schematic, no map tiles, no network)

struct ShapedTripSnippet: View {
    var trip: ShapedTrip
    var body: some View {
        HStack(spacing: 10) {
            Circle().stroke(HubTheme.markHot, lineWidth: 1).frame(width: 8, height: 8)
            ZStack {
                Rectangle().fill(HubTheme.mark.opacity(0.7)).frame(height: ShapedLook.line).shadow(color: ShapedLook.glow.opacity(0.5), radius: 2)
                Text("\(trip.minutes) min \(trip.mode)")
                    .font(.inly(11, weight: .medium, relativeTo: .caption))
                    .foregroundStyle(HubTheme.fg.opacity(0.8))
                    .padding(.horizontal, 6)
                    .background(Color.black)
            }
            Circle().fill(HubTheme.markHot).frame(width: 8, height: 8).shadow(color: ShapedLook.glow, radius: 3)
            Text(trip.place.prefix(1).uppercased() + trip.place.dropFirst())
                .font(.inly(13, relativeTo: .footnote))
                .foregroundStyle(HubTheme.fg)
                .lineLimit(1)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Trip: \(trip.minutes) minute \(trip.mode) to \(trip.place)")
    }
}

// MARK: - Dial

struct ShapedDialPart: View {
    var dial: ShapedDial
    var canSay: Bool
    var onChange: (Int) -> Void
    var onSay: (Int, String) -> Void
    @State private var value = 0
    @State private var ready = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let sweep = 0.75

    private var fraction: Double { Double(value - dial.min) / Double(dial.max - dial.min) }
    private var until: String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return CompanionPractical.fmt((c.hour ?? 0) * 60 + (c.minute ?? 0) + value)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Spacer()
                ZStack {
                    Circle().trim(from: 0, to: sweep)
                        .stroke(Color.white.opacity(0.16), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                        .rotationEffect(.degrees(135))
                    Circle().trim(from: 0, to: sweep * fraction)
                        .stroke(HubTheme.mark, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .shadow(color: ShapedLook.glow.opacity(0.8), radius: 4)
                        .rotationEffect(.degrees(135))
                        .animation(reduceMotion ? nil : .snappy(duration: 0.15), value: value)
                    VStack(spacing: 2) {
                        Text("\(value) min").font(.inly(22, weight: .light, relativeTo: .title2)).foregroundStyle(HubTheme.fg)
                            .contentTransition(.numericText())
                        Text("until \(until)").font(.inly(12, relativeTo: .caption)).foregroundStyle(HubTheme.muted)
                    }
                }
                .frame(width: 150, height: 150)
                .contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    let c = CGPoint(x: 75, y: 75)
                    var a = atan2(g.location.y - c.y, g.location.x - c.x) * 180 / .pi - 135
                    while a < 0 { a += 360 }
                    let f = min(max(a / 270, 0), 1)
                    let raw = dial.min + Int((f * Double(dial.max - dial.min) / Double(dial.step)).rounded()) * dial.step
                    if raw != value { UISelectionFeedbackGenerator().selectionChanged(); value = raw }
                }.onEnded { _ in onChange(value) })
                .accessibilityElement()
                .accessibilityLabel(dial.label + " length")
                .accessibilityValue("\(value) minutes, until \(until)")
                .accessibilityAdjustableAction { dir in
                    value = min(max(value + (dir == .increment ? dial.step : -dial.step), dial.min), dial.max)
                    onChange(value)
                }
                Spacer()
            }
            Button("Set \(value) min") { onSay(value, until) }
                .font(.inly(14, weight: .medium))
                .foregroundStyle(canSay ? HubTheme.fg : HubTheme.dim)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .overlay(Capsule().stroke(HubTheme.mark.opacity(0.8), lineWidth: ShapedLook.line))
                .buttonStyle(HubPressStyle())
                .disabled(!canSay)
                .accessibilityHint("Tells Inly SI the length you picked. Inly doesn't run a timer here.")
        }
        .onAppear { if !ready { value = dial.value; ready = true } }
        .onChange(of: dial.value) { _, v in withAnimation(ShapedLook.spring) { value = v } }
    }
}

// MARK: - Breath surface (dimmed, rain, one control)

struct ShapedBreathPart: View {
    var breath: ShapedBreath
    @State private var full = false

    var body: some View {
        ShapedBreathSurface(breath: breath, compact: true)
            .frame(height: 280)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: ShapedLook.line))
            .overlay(alignment: .topTrailing) {
                Button { full = true } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 12, weight: .regular))
                        .foregroundStyle(HubTheme.muted).frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dim the whole screen")
            }
            .fullScreenCover(isPresented: $full) {
                ShapedBreathSurface(breath: breath, compact: false)
                    .ignoresSafeArea()
                    .overlay(alignment: .topTrailing) {
                        Button { full = false } label: {
                            Image(systemName: "xmark").font(.system(size: 13, weight: .regular))
                                .foregroundStyle(Color.white.opacity(0.35)).frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 8).padding(.trailing, 12)
                        .accessibilityLabel("Close")
                    }
                    .statusBarHidden()
                    .persistentSystemOverlays(.hidden)
            }
    }
}

struct ShapedBreathSurface: View {
    var breath: ShapedBreath
    var compact: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var running = false
    @State private var inhaling = true
    @State private var scale: CGFloat = 0.62
    @State private var loop: Task<Void, Never>?

    var body: some View {
        ZStack {
            Color.black
            ShapedRain(density: breath.rain, still: reduceMotion)
                .opacity(compact ? 0.55 : 0.4)
                .accessibilityHidden(true)
            VStack(spacing: compact ? 14 : 28) {
                Spacer()
                Button(action: toggle) {
                    ZStack {
                        Circle()
                            .stroke(HubTheme.mark.opacity(running ? 0.9 : 0.55), lineWidth: 1.2)
                            .shadow(color: ShapedLook.glow.opacity(running ? 0.7 : 0.3), radius: running ? 10 : 4)
                            .scaleEffect(reduceMotion ? 0.86 : scale)
                            .opacity(reduceMotion && running ? (inhaling ? 1 : 0.45) : 1)
                        Text(running ? (inhaling ? "In" : "Out") : "Begin")
                            .font(.inly(compact ? 15 : 18, weight: .light))
                            .foregroundStyle(HubTheme.fg.opacity(0.75))
                            .contentTransition(.opacity)
                    }
                    .frame(width: compact ? 150 : 220, height: compact ? 150 : 220)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Breath")
                .accessibilityValue(running ? (inhaling ? "Breathing in" : "Breathing out") : "Paused")
                .accessibilityHint(running ? "Double-tap to pause" : "Double-tap to start. In for \(Int(breath.inhale)) seconds, out for \(Int(breath.exhale)).")
                Text("in \(Int(breath.inhale)) · out \(Int(breath.exhale))")
                    .font(.inly(11, relativeTo: .caption))
                    .foregroundStyle(Color.white.opacity(0.3))
                    .accessibilityHidden(true)
                Spacer()
            }
        }
        .onDisappear { loop?.cancel(); running = false }
        .onChange(of: breath) { _, _ in if running { restart() } }
    }

    private func toggle() {
        if running { loop?.cancel(); running = false; withAnimation(.easeOut(duration: 0.6)) { scale = 0.62 } } else { restart() }
    }

    private func restart() {
        loop?.cancel()
        running = true
        let b = breath
        let rm = reduceMotion
        loop = Task { @MainActor in
            while !Task.isCancelled {
                inhaling = true
                UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.4)
                if rm { withAnimation(.easeInOut(duration: 0.8)) { scale = 0.86 } } else { withAnimation(.easeInOut(duration: b.inhale)) { scale = 1 } }
                try? await Task.sleep(for: .seconds(b.inhale))
                if Task.isCancelled { break }
                inhaling = false
                UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.25)
                if !rm { withAnimation(.easeInOut(duration: b.exhale)) { scale = 0.62 } }
                try? await Task.sleep(for: .seconds(b.exhale))
            }
        }
    }
}

/// Thin red rain. Still (a few faint marks) under Reduce Motion.
struct ShapedRain: View {
    var density: Double
    var still: Bool

    var body: some View {
        if density <= 0 {
            Color.clear
        } else if still {
            Canvas { ctx, size in draw(ctx, size, t: 0) }
        } else {
            TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
                Canvas { ctx, size in draw(ctx, size, t: tl.date.timeIntervalSinceReferenceDate) }
            }
        }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, t: Double) {
        let count = Int(18 + 70 * density)
        for i in 0..<count {
            let seed = Double(i) * 12.9898
            let fx = (sin(seed) * 43758.5453).truncatingRemainder(dividingBy: 1)
            let x = abs(fx) * size.width
            let speed = 90 + abs(sin(seed * 1.7)) * 120
            let len = 8 + abs(cos(seed)) * 14
            let y = (t * speed + abs(cos(seed * 3.1)) * size.height).truncatingRemainder(dividingBy: size.height + len) - len
            var p = Path()
            p.move(to: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x - len * 0.08, y: y + len))
            ctx.stroke(p, with: .color(HubTheme.mark.opacity(0.18 + 0.3 * abs(sin(seed * 2.3)))), lineWidth: 0.7)
        }
    }
}

// MARK: - Choice pills

struct ShapedChoicePills: View {
    var options: [String]
    var picked: String?
    var canSay: Bool
    var onPick: (String) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { pills }
            VStack(alignment: .leading, spacing: 8) { pills }
        }
    }

    @ViewBuilder private var pills: some View {
        ForEach(options, id: \.self) { o in
            let on = picked == o
            Button(o) { onPick(o) }
                .font(.inly(15, weight: on ? .medium : .regular))
                .foregroundStyle(on ? HubTheme.fg : HubTheme.fg.opacity(0.85))
                .padding(.horizontal, 16).padding(.vertical, 10)
                .overlay(Capsule().stroke(on ? HubTheme.markHot : HubTheme.mark.opacity(0.6), lineWidth: on ? 1.4 : ShapedLook.line))
                .shadow(color: ShapedLook.glow.opacity(on ? 0.7 : 0.25), radius: on ? 6 : 3)
                .contentShape(Capsule())
                .buttonStyle(HubPressStyle())
                .disabled(!canSay)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityHint("Tells Inly SI you picked this")
        }
    }
}

// MARK: - Checklist

struct ShapedChecklist: View {
    var items: [String]
    var done: Set<Int>
    var canSay: Bool
    var onToggle: (Int) -> Void
    var onAllSet: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                let on = done.contains(i)
                Button { UISelectionFeedbackGenerator().selectionChanged(); onToggle(i) } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle().stroke(on ? HubTheme.markHot : Color.white.opacity(0.3), lineWidth: 1)
                            if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(HubTheme.markHot) }
                        }
                        .frame(width: 18, height: 18)
                        .shadow(color: on ? ShapedLook.glow.opacity(0.6) : .clear, radius: 3)
                        Text(item)
                            .font(.inly(15))
                            .foregroundStyle(on ? HubTheme.muted : HubTheme.fg)
                            .strikethrough(on, color: HubTheme.mark.opacity(0.6))
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item)
                .accessibilityValue(on ? "Ticked" : "Not ticked")
                .accessibilityAddTraits(on ? .isSelected : [])
                if i < items.count - 1 { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 0.5) }
            }
            if !items.isEmpty, done.count == items.count {
                Button("All set") { onAllSet() }
                    .font(.inly(14, weight: .medium))
                    .foregroundStyle(canSay ? HubTheme.fg : HubTheme.dim)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .overlay(Capsule().stroke(HubTheme.mark.opacity(0.8), lineWidth: ShapedLook.line))
                    .buttonStyle(HubPressStyle())
                    .disabled(!canSay)
                    .padding(.top, 10)
                    .transition(.opacity)
            }
        }
    }
}

// MARK: - Timeline

struct ShapedTimeline: View {
    var steps: [ShapedStep]

    private var nowMinutes: Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    var body: some View {
        let next = steps.firstIndex { $0.at >= nowMinutes }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                HStack(alignment: .top, spacing: 12) {
                    Text(CompanionPractical.fmt(s.at))
                        .font(.inly(13, weight: .medium, relativeTo: .footnote))
                        .foregroundStyle(i == next ? HubTheme.markHot : HubTheme.muted)
                        .frame(minWidth: 72, alignment: .trailing)
                    VStack(spacing: 0) {
                        Circle().fill(i == next ? HubTheme.markHot : Color.black)
                            .overlay(Circle().stroke(HubTheme.mark, lineWidth: 1))
                            .frame(width: 9, height: 9)
                            .shadow(color: i == next ? ShapedLook.glow : .clear, radius: 4)
                            .padding(.top, 4)
                        if i < steps.count - 1 {
                            Rectangle().fill(HubTheme.mark.opacity(0.5)).frame(width: ShapedLook.line).frame(minHeight: 22)
                        }
                    }
                    Text(s.label)
                        .font(.inly(15))
                        .foregroundStyle(HubTheme.fg)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(CompanionPractical.fmt(s.at)), \(s.label)" + (i == next ? ", next" : ""))
            }
        }
    }
}

// MARK: - Compare cards

struct ShapedCompareCards: View {
    var cards: [ShapedCard]
    var picked: String?
    var canSay: Bool
    var onPick: (String) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 10) { content }
            VStack(spacing: 10) { content }
        }
    }

    @ViewBuilder private var content: some View {
        ForEach(cards, id: \.self) { c in
            let on = picked == c.title
            Button { onPick(c.title) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(c.title).font(.inly(15, weight: .medium)).foregroundStyle(HubTheme.fg)
                    ForEach(c.points, id: \.self) { p in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Rectangle().fill(HubTheme.mark).frame(width: 6, height: 1)
                            Text(p).font(.inly(13)).foregroundStyle(HubTheme.fg.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(on ? HubTheme.markHot : HubTheme.mark.opacity(0.45), lineWidth: on ? 1.4 : ShapedLook.line))
                .shadow(color: ShapedLook.glow.opacity(on ? 0.6 : 0.2), radius: on ? 6 : 3)
                .contentShape(RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(HubPressStyle())
            .disabled(!canSay)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityHint("Tells Inly SI you picked this")
        }
    }
}
