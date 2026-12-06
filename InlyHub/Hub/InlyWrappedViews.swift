// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Hub Wrapped, the cards and the sheet. Each card is a still on pure black with grainy black-and-white film; #690008 is
// the only red; houses are their own logos (never a name beside them); every card exports at Stories 9:16 and X 1:1 and
// 16:9, 1080 px on the short side, from points at 3x. Built on the phone. Share and Save Image send only the picture.

#if !INLY_ADMIN
import SwiftData
import SwiftUI

#if canImport(UIKit)
import UIKit

// MARK: - Film

/// Seeded, so a card always draws the same grain (the picture you preview is the picture you share).
nonisolated struct InlyWrappedRNG: Sendable {
    private var state: UInt64
    init(seed: String) {
        var h: UInt64 = 1469598103934665603
        for b in seed.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        state = h | 1
    }
    mutating func next() -> Double {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return Double(state % 1_000_000) / 1_000_000
    }
}

/// Grain, dust, a scratch or two and a dark vignette. Heavy is the Ring (2002) tape look: coarser grain, drifting
/// horizontal tracking lines, a cold bloom in the middle and a harder vignette. Only white on black.
struct InlyWrappedFilm: View {
    var seed: String
    var heavy: Bool
    /// The layer drawn over the words is thin, so the words stay readable.
    var overlay: Bool = false

    var body: some View {
        Canvas { ctx, size in
            var rng = InlyWrappedRNG(seed: seed + (overlay ? "-over" : "-under"))
            let area = size.width * size.height
            let density = overlay ? 1.0 / 40 : (heavy ? 1.0 / 5 : 1.0 / 9)
            let count = Int(area * density)
            let ceilingAlpha = overlay ? 0.10 : (heavy ? 0.42 : 0.24)
            let grain = heavy ? 1.15 : 0.8
            var buckets = [Path](repeating: Path(), count: 4)
            for _ in 0..<count {
                let x = rng.next() * size.width, y = rng.next() * size.height
                let b = min(3, Int(rng.next() * 4))
                let g = grain * (0.6 + rng.next() * 0.9)
                buckets[b].addRect(CGRect(x: x, y: y, width: g, height: g))
            }
            for (i, path) in buckets.enumerated() {
                ctx.fill(path, with: .color(.white.opacity(ceilingAlpha * Double(i + 1) / 4)))
            }
            if overlay { return }

            // Dust and film scratches (thin vertical lines).
            let scratches = heavy ? 5 : 2
            for _ in 0..<scratches {
                let x = rng.next() * size.width
                let y0 = rng.next() * size.height * 0.5, len = size.height * (0.2 + rng.next() * 0.5)
                var p = Path(); p.move(to: CGPoint(x: x, y: y0)); p.addLine(to: CGPoint(x: x + (rng.next() - 0.5) * 4, y: y0 + len))
                ctx.stroke(p, with: .color(.white.opacity(0.05 + rng.next() * 0.09)), lineWidth: 0.4)
            }
            if heavy {
                // Tracking lines: faint, wide, drifting bands like a worn tape.
                for _ in 0..<9 {
                    let y = rng.next() * size.height
                    let w = size.width * (0.35 + rng.next() * 0.65), x = rng.next() * (size.width - w)
                    ctx.fill(Path(CGRect(x: x, y: y, width: w, height: 0.6 + rng.next() * 1.4)),
                             with: .color(.white.opacity(0.06 + rng.next() * 0.10)))
                }
                let bloom = Path(ellipseIn: CGRect(x: size.width * 0.1, y: size.height * 0.25,
                                                   width: size.width * 0.8, height: size.height * 0.5))
                ctx.fill(bloom, with: .radialGradient(Gradient(colors: [.white.opacity(0.07), .clear]),
                                                      center: CGPoint(x: size.width / 2, y: size.height / 2),
                                                      startRadius: 0, endRadius: max(size.width, size.height) * 0.45))
            }
            let r = max(size.width, size.height)
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .radialGradient(Gradient(colors: [.clear, .black.opacity(heavy ? 0.92 : 0.7)]),
                                           center: CGPoint(x: size.width / 2, y: size.height / 2),
                                           startRadius: r * 0.28, endRadius: r * 0.78))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Minute dots

/// Draws a grid of minute dots: white dots, and the one #690008 dot. `progress` below 1 draws only the first dots in reading
/// order (the fill-in); the exported picture is always 1.
struct InlyWrappedDotGrid: View, Animatable {
    var layout: InlyWrappedDots.Layout
    var progress: CGFloat = 1
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { ctx, _ in
            let total = layout.dots.count
            let shown = min(total, Int((Double(total) * Double(min(max(progress, 0), 1))).rounded(.up)))
            let d = CGFloat(layout.diameter)
            var whites = Path()
            var accent = Path()
            for dot in layout.dots.prefix(shown) {
                let r = CGRect(x: CGFloat(dot.x), y: CGFloat(dot.y), width: d, height: d)
                if dot.accent { accent.addEllipse(in: r) } else { whites.addEllipse(in: r) }
            }
            ctx.fill(whites, with: .color(.white.opacity(0.94)))
            ctx.fill(accent, with: .color(InlyCrimson.brand))
        }
        .frame(width: CGFloat(layout.width), height: CGFloat(layout.height))
        .accessibilityHidden(true)
    }
}

/// A quiet black plate behind a chart, a little larger than the chart, so the dots read cleanly over the grain. It adds no
/// layout space (it is a background) and no colour: black at 70%.
struct InlyWrappedDotPlate: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Color.black.opacity(0.7))
            .padding(-10)
            .accessibilityHidden(true)
    }
}

/// A dot grid that fills in once when it appears, only when asked to (Reduce Motion off, on screen). Otherwise it is
/// simply the finished grid.
struct InlyWrappedDotChart: View {
    var layout: InlyWrappedDots.Layout
    var animate: Bool
    @State private var progress: CGFloat

    init(layout: InlyWrappedDots.Layout, animate: Bool) {
        self.layout = layout
        self.animate = animate
        _progress = State(initialValue: animate ? 0 : 1)
    }

    var body: some View {
        InlyWrappedDotGrid(layout: layout, progress: progress)
            .onAppear {
                guard animate, progress < 1 else { return }
                withAnimation(.easeOut(duration: min(2.2, 0.8 + Double(layout.dots.count) / 900))) { progress = 1 }
            }
    }
}

// MARK: - A card

struct InlyWrappedCardView: View {
    var card: InlyWrappedCard
    var year: Int
    var size: InlyWrappedSize
    /// Fills the minute dots in once when the card appears. Only the on-screen pager sets it, and only with Reduce Motion
    /// off. The exported picture is always the finished card.
    var animate: Bool = false

    private var wide: Bool { size == .wide }
    private var story: Bool { size == .story }
    private var pad: CGFloat { 28 }
    private var figureSize: CGFloat { story ? 84 : 62 }
    private var lineSize: CGFloat { story ? 20 : 17 }

    var body: some View {
        ZStack {
            Color.black
            InlyWrappedFilm(seed: card.id, heavy: card.uncanny)
            content
                .padding(.horizontal, pad)
                .padding(.vertical, pad + CGFloat(size.safeVertical))
            InlyWrappedFilm(seed: card.id, heavy: card.uncanny, overlay: true)
        }
        .frame(width: CGFloat(size.pointWidth), height: CGFloat(size.pointHeight))
        .clipped()
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        switch card.kind {
        case .houses:
            return card.lines.joined(separator: " ") + " "
                + card.houseTimes.map { "\($0.house.spokenName), \(InlyWrappedFormat.duration($0.seconds))" }.joined(separator: ". ")
        case .ruined:
            return card.lines.joined(separator: " ") + " "
                + card.worldRows.map { "\($0.world.spokenName), \($0.figure). \($0.line)" }.joined(separator: " ")
        default:
            return ([card.figure].compactMap { $0 } + card.lines).joined(separator: " ")
        }
    }

    @ViewBuilder private var content: some View {
        switch card.kind {
        case .opening, .closing: centered
        case .houses: houses
        case .ruined: ruined
        default: standard
        }
    }

    // Opening and closing: the official logo, large, and one line.
    private var centered: some View {
        let logo: CGFloat = story ? 150 : (wide ? 130 : 120)
        let stack = VStack(spacing: story ? 36 : 22) {
            Spacer(minLength: 0)
            InlyAppLogo().frame(width: logo, height: logo)
            Text(card.lines.first ?? "")
                .font(.inly(card.kind == .closing ? (story ? 26 : 22) : 22, weight: .medium))
                .foregroundStyle(HubTheme.fg)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if card.kind == .opening { yearMark }
            Spacer(minLength: 0)
        }
        return stack.frame(maxWidth: .infinity)
    }

    private var yearMark: some View {
        Text(String(year)).font(.inly(12, weight: .semibold)).tracking(4).foregroundStyle(HubTheme.muted)
    }

    private var redRule: some View {
        Rectangle().fill(InlyCrimson.brand).frame(width: 40, height: 2)
    }

    private var cornerLogo: some View {
        Group {
            if let h = card.logo {
                Image(h.logoAsset).resizable().interpolation(.high).scaledToFit()
            } else {
                InlyAppLogo()
            }
        }
        .frame(width: 44, height: 44)
    }

    private var textBlock: some View {
        VStack(alignment: .leading, spacing: 14) {
            redRule
            ForEach(Array(card.lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.inly(lineSize, weight: .regular))
                    .foregroundStyle(HubTheme.fg)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var figureText: some View {
        Text(card.figure ?? "")
            .font(.inly(figureSize, weight: .regular))
            .foregroundStyle(.white)
            .minimumScaleFactor(0.5)
            .lineLimit(1)
    }

    private var footer: some View {
        HStack {
            Spacer()
            Text(String(year)).font(.inly(11, weight: .semibold)).tracking(3).foregroundStyle(HubTheme.muted)
        }
    }

    /// Time cards (a duration is the big number): the minutes drawn as dots, one dot per minute, and the legend line.
    private var showsDots: Bool { card.dotsFit(size) && card.kind != .houses }

    private var timeDots: some View {
        let g = card.dotGroups[0]
        let box = InlyWrappedDots.box(card.kind, size)
        let pitch = InlyWrappedDots.pitch(box: box, maxRows: InlyWrappedDots.rows(minutes: g.minutes))
        return VStack(alignment: .leading, spacing: 8) {
            InlyWrappedDotChart(layout: InlyWrappedDots.layout(minutes: g.minutes, accent: g.accent, pitch: pitch),
                                animate: animate)
            Text(InlyWrappedDots.key)
                .font(.inly(11, weight: .regular))
                .foregroundStyle(HubTheme.muted.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
        }
        .background { InlyWrappedDotPlate() }
    }

    @ViewBuilder private var standard: some View {
        if wide {
            HStack(alignment: .center, spacing: 36) {
                VStack(alignment: .leading, spacing: 18) {
                    cornerLogo
                    Spacer(minLength: 0)
                    if card.figure != nil { figureText }
                    if showsDots { timeDots }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading) { Spacer(minLength: 0); textBlock; Spacer(minLength: 0); footer }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                cornerLogo
                Spacer(minLength: 0)
                if card.figure != nil { figureText.padding(.bottom, story ? 18 : 8) }
                if showsDots { timeDots.padding(.bottom, story ? 28 : 18) }
                textBlock
                Spacer(minLength: 0)
                footer
            }
        }
    }

    // Worlds that ruined me: each row is a world's logo, one real number and one line. No world is ever named.
    private var ruined: some View {
        let logo: CGFloat = story ? 60 : (wide ? 46 : 50)
        return VStack(alignment: .leading, spacing: story ? 26 : 14) {
            redRule
            Text(card.lines.first ?? "")
                .font(.inly(lineSize, weight: .regular))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            ForEach(Array(card.worldRows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .center, spacing: 16) {
                    Image(row.world.logoAsset).resizable().interpolation(.high).scaledToFit()
                        .frame(width: logo, height: logo)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.figure)
                            .font(.inly(story ? 30 : 24, weight: .regular))
                            .foregroundStyle(.white)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text(row.line)
                            .font(.inly(story ? 14 : 12.5, weight: .regular))
                            .foregroundStyle(HubTheme.muted)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Spacer(minLength: 0)
            footer
        }
    }

    // Your year in houses: each house is its logo and its time. No names. The time is drawn as minute dots, one dot per
    // minute, with the same space between dots for all three houses so they compare. A year too long to fit 1:1 keeps the bars.
    @ViewBuilder private var houses: some View {
        if card.dotsFit(size) { housesDots } else { housesBars }
    }

    private var housesDots: some View {
        let groups = card.dotGroups
        let box = InlyWrappedDots.box(.houses, size)
        let pitch = InlyWrappedDots.pitch(box: box, maxRows: groups.map { InlyWrappedDots.rows(minutes: $0.minutes) }.max() ?? 1)
        let logo: CGFloat = story ? 64 : (wide ? 52 : 44)
        let timeFont: CGFloat = story ? 26 : (wide ? 22 : 20)
        let rows = VStack(alignment: .leading, spacing: story ? 18 : (wide ? 14 : 8)) {
            ForEach(Array(card.houseTimes.enumerated()), id: \.element.house) { i, t in
                HStack(spacing: 16) {
                    Image(t.house.logoAsset).resizable().interpolation(.high).scaledToFit()
                        .frame(width: logo, height: logo)
                    VStack(alignment: .leading, spacing: wide ? 6 : 4) {
                        Text(InlyWrappedFormat.duration(t.seconds))
                            .font(.inly(timeFont, weight: .regular))
                            .foregroundStyle(.white)
                        InlyWrappedDotChart(layout: InlyWrappedDots.layout(minutes: groups[i].minutes, accent: groups[i].accent,
                                                                             pitch: pitch), animate: animate)
                    }
                }
            }
        }
        .background { InlyWrappedDotPlate() }
        let legend = HStack(alignment: .firstTextBaseline) {
            Text(InlyWrappedDots.key)
                .font(.inly(11, weight: .regular))
                .foregroundStyle(HubTheme.muted.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            Text(String(year)).font(.inly(11, weight: .semibold)).tracking(3).foregroundStyle(HubTheme.muted)
        }
        if wide {
            return AnyView(HStack(alignment: .center, spacing: 36) {
                VStack(alignment: .leading, spacing: 16) {
                    redRule
                    Text(card.lines.first ?? "")
                        .font(.inly(lineSize, weight: .regular))
                        .foregroundStyle(HubTheme.fg)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text(InlyWrappedDots.key)
                        .font(.inly(11, weight: .regular))
                        .foregroundStyle(HubTheme.muted.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                    footer
                }
                .frame(width: 200, alignment: .leading)
                rows.frame(maxWidth: .infinity, alignment: .leading)
            })
        }
        return AnyView(VStack(alignment: .leading, spacing: story ? 18 : 8) {
            redRule
            Text(card.lines.first ?? "")
                .font(.inly(lineSize, weight: .regular))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            rows
            Spacer(minLength: 0)
            legend
        })
    }

    // The original houses card (bars), kept for a year too long for the dots to fit 1:1.
    private var housesBars: some View {
        let top = card.houseTimes.map(\.seconds).max() ?? 1
        let logo: CGFloat = story ? 64 : (wide ? 52 : 56)
        return VStack(alignment: .leading, spacing: story ? 30 : 16) {
            redRule
            Text(card.lines.first ?? "")
                .font(.inly(lineSize, weight: .regular))
                .foregroundStyle(HubTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            ForEach(card.houseTimes, id: \.house) { t in
                HStack(spacing: 16) {
                    Image(t.house.logoAsset).resizable().interpolation(.high).scaledToFit()
                        .frame(width: logo, height: logo)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(InlyWrappedFormat.duration(t.seconds))
                            .font(.inly(story ? 26 : 22, weight: .regular))
                            .foregroundStyle(.white)
                        GeometryReader { g in
                            Capsule().fill(t.seconds == top ? InlyCrimson.brand : Color.white.opacity(0.22))
                                .frame(width: max(6, g.size.width * CGFloat(t.seconds / top)), height: 3)
                        }
                        .frame(height: 3)
                    }
                }
            }
            Spacer(minLength: 0)
            footer
        }
    }
}

// MARK: - Rendering

enum InlyWrappedRenderer {
    /// The card as a real picture: 1080x1920, 1080x1080 or 1920x1080 pixels.
    @MainActor
    static func image(_ card: InlyWrappedCard, year: Int, size: InlyWrappedSize) -> UIImage? {
        let view = InlyWrappedCardView(card: card, year: year, size: size)
        let renderer = ImageRenderer(content: view)
        renderer.scale = CGFloat(InlyWrappedSize.renderScale)
        renderer.proposedSize = ProposedViewSize(width: CGFloat(size.pointWidth), height: CGFloat(size.pointHeight))
        renderer.isOpaque = true
        return renderer.uiImage
    }
}

// MARK: - The sheet

struct InlyWrappedView: View {
    var onClose: () -> Void
    /// Test and proof hook: a story to show instead of reading this phone. Never set in the app.
    var override: (year: Int, cards: [InlyWrappedCard])? = nil
    /// Proof hook, never set in the app: open on this card and size, and open the share sheet at once.
    var proofStart: (page: Int, size: InlyWrappedSize, share: Bool)? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var cards: [InlyWrappedCard] = []
    @State private var loaded = false
    @State private var page = 0
    @State private var size: InlyWrappedSize = .story
    /// The picture just rendered, in the protected temp folder. Deleted after the share, the save, or closing.
    @State private var exportURL: URL?
    @State private var activityItems: [Any]?
    @State private var notice: String?
    @State private var saver = InlyPhotoSaver()

    var body: some View {
        VStack(spacing: 0) {
            header
            if loaded && cards.isEmpty {
                emptyState
            } else {
                pager
                dots.padding(.top, 8)
                sizePicker.padding(.top, 12)
                Text(notice ?? " ")
                    .font(.inly(13, weight: .medium)).foregroundStyle(HubTheme.muted)
                    .frame(height: 22).padding(.top, 4)
                    .accessibilityHidden(notice == nil)
                actions.padding(.horizontal, 20).padding(.bottom, 14)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(InlyCrimson.brand)
        .task {
            InlyWrappedFiles.clearTemp()   // anything a crash left behind
            await load()
        }
        .onDisappear { discardExport() }
        // The one Hub share component's system sheet (InlyShare.swift): the picture file and a plain caption, no link.
        // The picture is deleted the moment the sheet closes, whether it was shared or not.
        .sheet(isPresented: Binding(get: { activityItems != nil }, set: { if !$0 { activityItems = nil } }),
               onDismiss: { discardExport() }) {
            InlyActivitySheet(items: activityItems ?? []).ignoresSafeArea()
        }
    }

    private var header: some View {
        HStack {
            Text("Wrapped")
                .font(.inly(17, weight: .semibold)).foregroundStyle(HubTheme.fg)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Done") { discardExport(); onClose() }
                .font(.inly(16, weight: .medium)).foregroundStyle(HubTheme.fg)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityIdentifier("wrapped.done")
        }
        .padding(.horizontal, 20).padding(.top, 6)
    }

    private var emptyState: some View {
        VStack(spacing: 22) {
            Spacer()
            InlyAppLogo().frame(width: 84, height: 84)
            Text("Nothing to count yet.\nWrapped fills in as you spend time here.")
                .font(.inly(16)).foregroundStyle(HubTheme.muted).multilineTextAlignment(.center)
            Text("Counted on this iPhone. Never uploaded.")
                .font(.inly(12)).foregroundStyle(HubTheme.muted.opacity(0.8))
            Spacer()
        }
        .padding(.horizontal, 32)
        .accessibilityIdentifier("wrapped.empty")
    }

    private var pager: some View {
        TabView(selection: $page) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { i, card in
                GeometryReader { g in
                    let s = min((g.size.width - 40) / CGFloat(size.pointWidth), g.size.height / CGFloat(size.pointHeight))
                    InlyWrappedCardView(card: card, year: year, size: size, animate: !reduceMotion)
                        .scaleEffect(s)
                        .frame(width: CGFloat(size.pointWidth) * s, height: CGFloat(size.pointHeight) * s)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 0.5))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.top, 10)
                .tag(i)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .accessibilityIdentifier("wrapped.pager")
    }

    private var dots: some View {
        HStack(spacing: 5) {
            ForEach(cards.indices, id: \.self) { i in
                Capsule().fill(i == page ? InlyCrimson.brand : Color.white.opacity(0.28))
                    .frame(width: i == page ? 16 : 5, height: 5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Card \(page + 1) of \(cards.count)")
    }

    private var sizePicker: some View {
        HStack(spacing: 8) {
            ForEach(InlyWrappedSize.allCases) { s in
                Button {
                    HubHaptics.select()
                    size = s
                } label: {
                    Text(s.label)
                        .font(.inly(14, weight: .semibold)).foregroundStyle(HubTheme.fg)
                        .padding(.horizontal, 14).frame(height: 40)
                        .background(Capsule().fill(size == s ? InlyCrimson.brand : Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(size == s ? .isSelected : [])
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button {
                HubHaptics.select()
                shareNow()
            } label: { actionLabel("Share", "square.and.arrow.up", prominent: true) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("wrapped.share")
            Button {
                HubHaptics.select()
                save()
            } label: { actionLabel("Save Image", "arrow.down.to.line", prominent: false) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("wrapped.save")
        }
    }

    private func actionLabel(_ title: String, _ symbol: String, prominent: Bool) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.inly(17, weight: .semibold))
            Text(title).font(.inly(13, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(HubTheme.fg)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(prominent ? InlyCrimson.brand : Color.white.opacity(0.08)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }

    // MARK: Actions

    private func load() async {
        if let override {
            year = override.year; cards = override.cards; loaded = true
            if let p = proofStart {
                page = min(max(p.page, 0), max(cards.count - 1, 0)); size = p.size
                if p.share {
                    try? await Task.sleep(for: .milliseconds(700))
                    shareNow()
                }
            }
            return
        }
        guard !loaded else { return }
        let facts = InlyWrappedStore.facts(in: context)
        year = facts.year
        cards = InlyWrappedStory.make(facts)
        loaded = true
    }

    /// Draws the shown card at export size into the protected temp folder, so Share and Save Image send exactly this
    /// picture. Only one picture exists at a time.
    private func ensureExport() -> URL? {
        guard cards.indices.contains(page) else { return nil }
        let card = cards[page]
        discardExport()
        guard let img = InlyWrappedRenderer.image(card, year: year, size: size),
              let data = img.pngData(),
              let url = try? InlyWrappedFiles.writeTemp(data, name: size.fileName(card: card.id)) else { return nil }
        exportURL = url
        return url
    }

    private func discardExport() {
        InlyWrappedFiles.clearTemp()
        exportURL = nil
    }

    private func shareNow() {
        guard let url = ensureExport() else { say("Couldn't make the card."); return }
        activityItems = [url, InlyShareCaptionSource(InlyWrappedShare.caption)]
    }

    private func save() {
        guard let url = ensureExport(), let data = try? Data(contentsOf: url), let img = UIImage(data: data) else {
            say("Couldn't make the card."); return
        }
        saver.save(img) { ok in
            DispatchQueue.main.async {
                discardExport()
                if ok { HubHaptics.success() }
                say(ok ? "Saved to Photos." : "Couldn't save. Allow Photos in Settings.")
            }
        }
    }

    private func say(_ text: String) {
        if reduceMotion { notice = text } else { withAnimation(.easeOut(duration: 0.2)) { notice = text } }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            notice = nil
        }
    }
}
#endif
#endif
