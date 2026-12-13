// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// "Your sessions": a serpentine beeswarm of every session, on this iPhone only.
// Tapping a circle shows its date and length, never what was said.

import Charts
import SwiftData
import SwiftUI

extension SwarmHouse {
    var color: Color {
        switch self {
        #if INLY_ADMIN
        case .inlySI: Color(red: 0.910, green: 0.353, blue: 0.353)      // #E85A5A Inly red
        case .bloodbook: Color(red: 0.702, green: 0.125, blue: 0.125)   // #B32020 deeper red
        #else
        // pub-nav-back-header (Ry t932u): a balanced palette, #690008 for Inly SI and system grays for the rest,
        // so Bloodbook no longer shares Inly SI's red and every house reads apart on the dark card.
        case .inlySI: InlyCrimson.brand      // #690008 (t810u)
        case .bloodbook: Color(uiColor: UIColor.systemGray5.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)))   // #E5E5EA
        case .calm: Color(uiColor: UIColor.systemGray.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)))          // #8E8E93
        case .journal: Color(uiColor: UIColor.systemGray2.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)))      // #636366
        case .futureSelf: Color(uiColor: UIColor.systemGray2.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)))  // #AEAEB2
        #endif
        #if INLY_ADMIN
        case .calm: Color(white: 0.62)
        case .journal: Color(white: 0.45)
        case .futureSelf: Color(white: 0.78)
        #endif
        }
    }

    init(_ kind: InlySessionKind) {
        switch kind {
        case .chat: self = .inlySI
        case .calm: self = .calm
        case .bloodbook: self = .bloodbook
        case .journal: self = .journal
        case .futureSelf: self = .futureSelf
        }
    }
}

struct InlySessionsView: View {
    var onClose: () -> Void
    var onOpenJournal: ((UUID) -> Void)? = nil
    var onOpenChat: ((UUID) -> Void)? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var inputs: [SwarmInput] = []
    @State private var swarm = SessionSwarm()
    @State private var loaded = false
    @State private var selected: SwarmDot?
    @State private var shown = false
    #if !INLY_ADMIN
    @State private var wrappedOpen = false
    #endif

    private static let hull = Inly.Color.surface(admin: Color(red: 0.149, green: 0.149, blue: 0.149))   // whole-hub: #262626 -> #000000 (public)
    private static let line = Color(white: 0.30)

    var body: some View {
        #if INLY_ADMIN
        legacyBody
        #else
        // The existing Your sessions screen (timeline, share chart, messages chart).
        // InlyYourSessionsPage (map / MFA) is not this screen; MFA lives in Settings > Security.
        nativeBody
        #endif
    }

    #if !INLY_ADMIN
    // pub-nav-back-header (Ry t932u): same content, data and charts, in the Nov 19 theme: shared glass back button with
    // an inline title, grouped cards on the system grouped background, one header style for every section.
    private static let cardInset: CGFloat = 16
    private static let cardPad: CGFloat = 16

    private var nativeBody: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                nativeHeader
                if loaded && swarm.empty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            groupCard { intro }
                                .padding(.top, 8)
                            wrappedRow
                            if shareStats.week.count > 0 {
                                sectionHeader(String(localized: "Last 7 days"))
                                groupCard { InlySessionsWeekChart(week: shareStats.week, height: 96) }
                            }
                            sectionHeader(String(localized: "Timeline"))
                            groupCard { timeline.opacity(shown ? 1 : 0) }
                            if !swarm.empty {
                                sectionHeader(String(localized: "Share of my sessions, by month"))
                                groupCard { shareChartBody }
                                sectionHeader(String(localized: "Messages to Inly SI per day, monthly average"))
                                groupCard { messageChartBody }
                            }
                            Text("Circle area shows how long each session was. Everything here stays on this iPhone.")
                                .font(.inly(13))
                                .foregroundStyle(InlySettingsView.value)
                                .padding(.horizontal, Self.cardInset + Self.cardPad)
                                .padding(.top, 8)
                                .padding(.bottom, 40)
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .background(InlySettingsView.page.ignoresSafeArea())
            .overlay { if let selected { card(selected) } }
            // The swarm is laid out for the card's inner width, so nothing (dots, month labels) runs past the card.
            .task(id: "\(Int(geo.size.width))-\(inputs.count)") {
                await relayout(width: geo.size.width - 2 * (Self.cardInset + Self.cardPad))
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { load() }
    }

    /// Hub Wrapped: your year, in Zoey's words, built on this iPhone. Opens the card sheet with Share and Save Image.
    private var wrappedRow: some View {
        Button {
            HubHaptics.select()
            wrappedOpen = true
        } label: {
            HStack(spacing: 14) {
                InlyAppLogo().frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your year, Wrapped").font(.inly(16, weight: .semibold)).foregroundStyle(.white)
                    Text("Made on this iPhone. Never uploaded.").font(.inly(13)).foregroundStyle(InlySettingsView.value)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.inly(13, weight: .semibold)).foregroundStyle(InlySettingsView.value)
            }
            .padding(Self.cardPad)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(InlySettingsView.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(InlyCrimson.brand.opacity(0.7), lineWidth: 0.8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Self.cardInset)
        .padding(.top, 14)
        .accessibilityLabel("Your year, Wrapped")
        .accessibilityIdentifier("sessions.wrapped")
        .fullScreenCover(isPresented: $wrappedOpen) {
            InlyWrappedView { wrappedOpen = false }
        }
    }

    private var nativeHeader: some View {
        ZStack {
            Text("Your sessions")
                .font(.inly(17, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            HStack {
                InlyBackButton(label: String(localized: "Back"), placement: .floating, action: onClose)
                Spacer()
                if !swarm.empty { shareButton }
            }
        }
        .padding(.horizontal, InlyNavMetrics.edge)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    /// Aggregates only (count, time, days): the card has no field for anything private. Share sheet, on this phone.
    private var shareStats: InlySessionsShareStats {
        InlySessionsShareStats.make(inputs.map { (start: $0.start, duration: $0.duration) })
    }

    private var shareButton: some View {
        let stats = shareStats
        return InlyShareButton(item: InlySessionsShare.item(stats), card: { format in
            AnyView(InlySessionsShareCard(stats: stats, format: format))
        }) {
            Image(systemName: "square.and.arrow.up")
                .font(.inly(17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Share your sessions")
        .accessibilityIdentifier("sessions.share")
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.inly(15, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, Self.cardInset + 4)
            .padding(.top, 22)
            .padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private func groupCard<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content()
            .padding(Self.cardPad)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(InlySettingsView.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(.horizontal, Self.cardInset)
    }

    /// Month axis label for both charts: abbreviated ("Nov") and centred in its month, so it is never cut to "N".
    private var monthAxis: some AxisContent {
        AxisMarks(values: .stride(by: .month)) { _ in
            AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
                .font(.inly(11)).foregroundStyle(InlySettingsView.value)
        }
    }

    private var shareChartBody: some View {
        Chart(swarm.share) { s in
            BarMark(x: .value("Month", s.month, unit: .month), y: .value("Share", s.percent))
                .foregroundStyle(by: .value("House", s.house.title))
        }
        .chartForegroundStyleScale(domain: SwarmHouse.allCases.map(\.title), range: SwarmHouse.allCases.map(\.color))
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(values: [0, 50, 100]) { v in
                AxisGridLine().foregroundStyle(InlySettingsView.divider)
                AxisValueLabel { Text("\(v.as(Int.self) ?? 0)%").font(.inly(11)).foregroundStyle(InlySettingsView.value) }
            }
        }
        .chartXAxis { monthAxis }
        .chartLegend(.hidden)
        .frame(height: 160)
        .accessibilityLabel("Share of sessions by month")
    }

    private var messageChartBody: some View {
        let peak = max(1, swarm.daily.map(\.messages).max() ?? 1)
        return Chart {
            ForEach(swarm.daily) { d in
                // Full-strength #690008 bars (were 55% opacity, too faint on black) with the white monthly average.
                BarMark(x: .value("Day", d.day, unit: .day), y: .value("Messages", d.messages))
                    .foregroundStyle(SwarmHouse.inlySI.color)
                LineMark(x: .value("Day", d.day, unit: .day), y: .value("Average", d.monthAverage))
                    .foregroundStyle(.white)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .interpolationMethod(.stepCenter)
            }
        }
        .chartYScale(domain: 0...Double(peak) * 1.1)
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(InlySettingsView.divider)
                AxisValueLabel().font(.inly(11)).foregroundStyle(InlySettingsView.value)
            }
        }
        .chartXAxis {
            if swarm.daily.count > 45 {
                monthAxis
            } else {
                AxisMarks(values: .stride(by: .weekOfYear)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                        .font(.inly(11)).foregroundStyle(InlySettingsView.value)
                }
            }
        }
        .frame(height: 160)
        .accessibilityLabel("Messages to Inly SI per day, monthly average")
    }
    #endif

    private var legacyBody: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                header
                if loaded && swarm.empty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 26) {
                            intro
                            timeline
                                .opacity(shown ? 1 : 0)
                            if !swarm.empty {
                                shareChart
                                messageChart
                            }
                            Text("Circle area shows how long each session was. Everything here stays on this iPhone.")
                                .font(.inly(12))
                                .foregroundStyle(HubTheme.muted)
                                .padding(.horizontal, 24)
                                .padding(.bottom, 40)
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .background(Color.black.ignoresSafeArea())
            .overlay { if let selected { card(selected) } }
            .task(id: "\(Int(geo.size.width))-\(inputs.count)") { await relayout(width: geo.size.width) }
        }
        .preferredColorScheme(.dark)
        .onAppear { load() }
    }

    private func load() {
        var events = InlySessionLog.collect(in: context)
        #if DEBUG && targetEnvironment(simulator)
        // Screenshot hook: `-inlySessionsDemo sparse|dense`. In memory only, never saved.
        switch UserDefaults.standard.string(forKey: InlySettingsKey.sessionsDemo.rawValue) {
        case "sparse": inputs = SessionSwarmDemo.sparse(now: Date()); return
        case "dense": inputs = SessionSwarmDemo.dense(now: Date()); return
        default: break
        }
        #endif
        events.sort { $0.start < $1.start }
        inputs = events.map { e in
            SwarmInput(id: e.id, house: SwarmHouse(e.kind), start: e.start, duration: e.duration,
                       size: max(1, e.size), messages: e.kind == .chat ? Int(e.size) : 0)
        }
    }

    private func relayout(width: Double) async {
        let snapshot = inputs
        guard width > 0 else { return }
        let built = await Task.detached(priority: .userInitiated) { SessionSwarmLayout.make(snapshot, width: width) }.value
        guard !Task.isCancelled else { return }
        swarm = built
        loaded = true
        if reduceMotion { shown = true } else { withAnimation(.easeOut(duration: 0.5)) { shown = true } }
    }

    private var header: some View {
        ZStack {
            Text("Your sessions")
                .font(.inly(13, weight: .semibold))
                .tracking(2)
                .textCase(.uppercase)
                .foregroundStyle(HubTheme.muted)
            HStack {
                #if INLY_ADMIN
                Button(action: onClose) {
                    Image(systemName: "chevron.left")
                        .font(.inly(17, weight: .regular))
                        .foregroundStyle(HubTheme.quiet)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                #else
                // pub-nav-back-header (Ry t921u): the one shared native back button, same as every public screen.
                InlyBackButton(label: String(localized: "Back"), placement: .floating, action: onClose)
                #endif
                Spacer()
            }
        }
        #if INLY_ADMIN
        .padding(.horizontal, 6)
        #else
        .padding(.leading, InlyNavMetrics.edge)
        .padding(.trailing, 6)
        #endif
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            Text("No sessions yet")
                .font(.inly(22, weight: .medium))
                .foregroundStyle(HubTheme.fg)
            Text("Chats with Inly SI, Calm, Bloodbook, journal entries and Future Self will settle here, on this iPhone.")
                .font(.inly(15))
                .foregroundStyle(HubTheme.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(summaryLine)
                .font(.inly(15))
                .foregroundStyle(Color.white.opacity(0.72))
                .fixedSize(horizontal: false, vertical: true)
            legend
        }
        #if INLY_ADMIN
        .padding(.horizontal, 24)
        .padding(.top, 4)
        #endif
    }

    private var summaryLine: String {
        let n = swarm.dots.count
        guard n > 0, let first = swarm.first else { return " " }
        let f = InlyLanguage.dateFormatter(english: "MMMM d, yyyy", template: "MMMMdyyyy")
        let since = f.string(from: first)
        return n == 1
            ? String(localized: "1 session since \(since). Each circle is one, sized by how long it ran.")
            : String(localized: "\(n) sessions since \(since). Each circle is one, sized by how long it ran.",
                     comment: "Sessions screen summary. Plural: needs one/few/many/other in Russian.")
    }

    private var legend: some View {
        let houses = SwarmHouse.allCases.filter { (swarm.legend[$0] ?? 0) > 0 }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12, alignment: .leading)], alignment: .leading, spacing: 8) {
            ForEach(houses, id: \.self) { h in
                HStack(spacing: 6) {
                    Circle().fill(h.color).frame(width: 9, height: 9)
                        .overlay(Circle().stroke(Color.black.opacity(0.7), lineWidth: 1))
                    // Logos only (Ry, Nov 29): Bloodbook shows its mark, never its name; VoiceOver keeps the name.
                    HStack(spacing: 4) {
                        if h == .bloodbook {
                            Image("LogoBloodbookv2").resizable().scaledToFit()
                                .frame(width: 13, height: 13)
                                .accessibilityLabel(h.title)
                        }
                        Text(h == .bloodbook ? "\(swarm.legend[h] ?? 0)" : "\(h.title) \(swarm.legend[h] ?? 0)")
                            .font(.inly(12, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color.white.opacity(0.7))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: Timeline

    private var timeline: some View {
        let s = swarm
        return Canvas { ctx, _ in
            // Hulls first, then the thin path, then the circles.
            for row in s.rows { ctx.fill(hullPath(row), with: .color(Self.hull)) }
            for t in s.turns { ctx.stroke(turnPath(t), with: .color(Self.hull), style: StrokeStyle(lineWidth: s.lineHalf * 2 + 1, lineCap: .round)) }
            let track = Path { p in
                for row in s.rows {
                    p.move(to: CGPoint(x: row.leftToRight ? row.x0 : row.x1, y: row.y))
                    p.addLine(to: CGPoint(x: row.leftToRight ? row.x1 : row.x0, y: row.y))
                }
                for t in s.turns { p.addPath(turnPath(t)) }
            }
            ctx.stroke(track, with: .color(Self.line), style: StrokeStyle(lineWidth: 1, lineCap: .round))
            for d in s.dots {
                let rect = CGRect(x: d.x - d.r, y: d.y - d.r, width: d.r * 2, height: d.r * 2)
                ctx.fill(Path(ellipseIn: rect), with: .color(d.house.color))
                ctx.stroke(Path(ellipseIn: rect), with: .color(Color.black.opacity(0.75)), lineWidth: d.r > 3 ? 0.9 : 0.5)
            }
            if let sel = selected {
                let rect = CGRect(x: sel.x - sel.r - 3, y: sel.y - sel.r - 3, width: sel.r * 2 + 6, height: sel.r * 2 + 6)
                ctx.stroke(Path(ellipseIn: rect), with: .color(.white), lineWidth: 1.5)
            }
            // Callouts: ring around the dot, grey leader to the label.
            for c in s.callouts {
                let ring = CGRect(x: c.dotX - c.dotR - 3.5, y: c.dotY - c.dotR - 3.5, width: c.dotR * 2 + 7, height: c.dotR * 2 + 7)
                ctx.stroke(Path(ellipseIn: ring), with: .color(Color.white.opacity(0.85)), lineWidth: 1)
                var leader = Path()
                leader.move(to: CGPoint(x: c.dotX, y: c.above ? c.dotY - c.dotR - 3.5 : c.dotY + c.dotR + 3.5))
                leader.addLine(to: CGPoint(x: c.dotX, y: c.above ? c.textY + 28 : c.textY))
                ctx.stroke(leader, with: .color(Color(white: 0.45)), lineWidth: 0.8)
            }
        }
        .frame(height: max(120, s.height))
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                ForEach(Array(s.months.enumerated()), id: \.offset) { _, m in
                    Text(m.label)
                        .font(.inly(9, weight: .semibold))
                        .tracking(1.6)
                        .foregroundStyle(Color(white: 0.5))
                        .fixedSize()
                        #if INLY_ADMIN
                        .position(x: m.x, y: m.y)
                        #else
                        // A card-coloured backing so the hull and callout leaders pass behind the label, not through it.
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(InlySettingsView.card, in: Capsule())
                        // Placed clear of every bubble (Ry t932u follow-up): see monthLabelPoint.
                        .position(Self.monthLabelPoint(m, in: s))
                        #endif
                }
                ForEach(Array(s.callouts.enumerated()), id: \.offset) { _, c in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(c.title).font(.inly(12, weight: .bold)).foregroundStyle(.white)
                        Text(c.value).font(.inly(11)).foregroundStyle(Color(white: 0.6))
                    }
                    .fixedSize()
                    .offset(x: c.textX, y: c.textY)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { p in
            let hit = s.hit(x: p.x, y: p.y)
            HubHaptics.select()
            selected = hit
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Session timeline")
        .accessibilityValue(accessibilitySummary)
        .accessibilityIdentifier("sessions.swarm")
    }

    #if !INLY_ADMIN
    /// Where a month label goes so it never touches a bubble. Starts at the layout's spot (clamped inside the card, it
    /// used to be cut at the left edge), then steps above the bubbles in its column, or below them if there is no room
    /// above, whichever moves it less. Label box estimated from the 9 pt, 1.6-tracked caps plus its 4 pt backing.
    static func monthLabelPoint(_ m: SwarmMonth, in s: SessionSwarm) -> CGPoint {
        let w = Double(m.label.count) * 7.6 + 10, h = 15.0, gap = 3.0
        let x = min(max(m.x, w / 2 + 2), max(w / 2 + 2, s.width - w / 2 - 2))
        func hits(_ y: Double) -> [SwarmDot] {
            s.dots.filter { abs($0.x - x) < w / 2 + $0.r + gap && abs($0.y - y) < h / 2 + $0.r + gap }
        }
        func search(_ up: Bool) -> Double? {
            var y = m.y
            for _ in 0..<200 {
                let hit = hits(y)
                if hit.isEmpty { return y }
                y = up ? (hit.map { $0.y - $0.r }.min()! - h / 2 - gap - 0.5)
                       : (hit.map { $0.y + $0.r }.max()! + h / 2 + gap + 0.5)
            }
            return nil
        }
        let top = h / 2, bottom = max(top, max(120, s.height) - h / 2)
        let options = [search(true), search(false)].compactMap { $0 }.filter { $0 >= top && $0 <= bottom }
        let y = options.min { abs($0 - m.y) < abs($1 - m.y) } ?? m.y
        return CGPoint(x: x, y: y)
    }
    #endif

    private var accessibilitySummary: String {
        let parts = SwarmHouse.allCases.compactMap { h in (swarm.legend[h] ?? 0) > 0 ? "\(swarm.legend[h] ?? 0) \(h.title)" : nil }
        return ([summaryLine] + parts + swarm.callouts.map { "\($0.title), \($0.value)" }).joined(separator: ". ")
    }

    private func hullPath(_ row: SwarmRow) -> Path {
        Path { p in
            guard let first = row.xs.first else { return }
            p.move(to: CGPoint(x: first, y: row.y - row.up[0]))
            for (i, x) in row.xs.enumerated().dropFirst() { p.addLine(to: CGPoint(x: x, y: row.y - row.up[i])) }
            for (i, x) in row.xs.enumerated().reversed() { p.addLine(to: CGPoint(x: x, y: row.y + row.down[i])) }
            p.closeSubpath()
        }
    }

    private func turnPath(_ t: SwarmTurn) -> Path {
        Path { p in
            let mid = (t.y0 + t.y1) / 2
            let r = min(t.radius, (t.y1 - t.y0) / 2)
            let dir: Double = t.right ? 1 : -1
            p.move(to: CGPoint(x: t.x, y: t.y0))
            p.addArc(center: CGPoint(x: t.x, y: t.y0 + r), radius: r, startAngle: .degrees(-90), endAngle: .degrees(t.right ? 0 : -180), clockwise: !t.right)
            let edge = t.x + dir * r
            p.move(to: CGPoint(x: edge, y: t.y0 + r))
            p.addLine(to: CGPoint(x: edge, y: max(t.y0 + r, t.y1 - r)))
            p.addArc(center: CGPoint(x: t.x, y: t.y1 - r), radius: r, startAngle: .degrees(t.right ? 0 : 180), endAngle: .degrees(90), clockwise: !t.right)
            _ = mid
        }
    }

    // MARK: Footer charts

    private var shareChart: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Share of my sessions, by month")
                .font(.inly(15, weight: .semibold))
                .foregroundStyle(.white)
            Chart(swarm.share) { s in
                BarMark(x: .value("Month", s.month, unit: .month), y: .value("Share", s.percent))
                    .foregroundStyle(by: .value("House", s.house.title))
            }
            .chartForegroundStyleScale(domain: SwarmHouse.allCases.map(\.title), range: SwarmHouse.allCases.map(\.color))
            .chartYScale(domain: 0...100)
            .chartYAxis {
                AxisMarks(values: [0, 50, 100]) { v in
                    AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                    AxisValueLabel { Text("\(v.as(Int.self) ?? 0)%").font(.inly(10)).foregroundStyle(Color(white: 0.5)) }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisValueLabel(format: .dateTime.month(.narrow)).font(.inly(10)).foregroundStyle(Color(white: 0.5))
                }
            }
            .chartLegend(.hidden)
            .frame(height: 150)
            .accessibilityLabel("Share of sessions by month")
        }
        .padding(.horizontal, 24)
    }

    private var messageChart: some View {
        let peak = max(1, swarm.daily.map(\.messages).max() ?? 1)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Messages to Inly SI per day, monthly average")
                .font(.inly(15, weight: .semibold))
                .foregroundStyle(.white)
            Chart {
                ForEach(swarm.daily) { d in
                    BarMark(x: .value("Day", d.day, unit: .day), y: .value("Messages", d.messages))
                        .foregroundStyle(SwarmHouse.inlySI.color.opacity(0.55))
                    LineMark(x: .value("Day", d.day, unit: .day), y: .value("Average", d.monthAverage))
                        .foregroundStyle(.white)
                        .lineStyle(StrokeStyle(lineWidth: 1.2))
                        .interpolationMethod(.stepCenter)
                }
            }
            .chartYScale(domain: 0...Double(peak) * 1.1)
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                    AxisValueLabel().font(.inly(10)).foregroundStyle(Color(white: 0.5))
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: swarm.daily.count > 45 ? .month : .weekOfYear)) { _ in
                    AxisValueLabel(format: swarm.daily.count > 45 ? .dateTime.month(.narrow) : .dateTime.month(.abbreviated).day())
                        .font(.inly(10)).foregroundStyle(Color(white: 0.5))
                }
            }
            .frame(height: 150)
            .accessibilityLabel("Messages to Inly SI per day, monthly average")
        }
        .padding(.horizontal, 24)
    }

    // MARK: Card

    private func card(_ dot: SwarmDot) -> some View {
        let f = InlyLanguage.dateFormatter(english: "EEEE, MMM d · h:mm a", template: "EEEEMMMdjmm")
        let minutes = max(1, Int((dot.duration / 60).rounded()))
        let length = String(localized: "\(minutes) min", comment: "Session length in minutes, abbreviated.")
        let messages = dot.messages == 1
            ? String(localized: "1 message")
            : String(localized: "\(dot.messages) messages", comment: "Plural: needs one/few/many/other in Russian.")
        let detail: String = dot.house == .inlySI ? messages + " · " + length : length
        return VStack {
            Spacer()
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Circle().fill(dot.house.color).frame(width: 10, height: 10)
                    if dot.house == .bloodbook {
                        // Logos only (Ry, Nov 29): the mark, with the name for VoiceOver.
                        Image("LogoBloodbookv2").resizable().scaledToFit()
                            .frame(width: 18, height: 18)
                            .accessibilityLabel(dot.house.title)
                    } else {
                        Text(dot.house.title).font(.inly(15, weight: .semibold)).foregroundStyle(.white)
                    }
                    Spacer()
                    Button { selected = nil } label: {
                        Image(systemName: "xmark").font(.inlyText(13, weight: .semibold, admin: .system(size: 13, weight: .semibold))).foregroundStyle(HubTheme.muted)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
                Text(f.string(from: dot.start)).font(.inly(14)).foregroundStyle(Color.white.opacity(0.8))
                Text(detail).font(.inly(14)).foregroundStyle(HubTheme.muted)
                // hub-si-header-fix (Security, PR 21): "Open this chat" leads to the Inly SI chat, which public Hub only
                // builds with INLY_ZOEY_CHAT, so it is hidden with the chat. "Open this entry" is unchanged.
                if dot.house != .calm, dot.house != .bloodbook, dot.house != .inlySI || ChatPresenter.publicChatEnabled {
                    Button(dot.house == .inlySI ? "Open this chat" : "Open this entry") {
                        let id = dot.id
                        selected = nil
                        if dot.house == .inlySI { onOpenChat?(id) } else { onOpenJournal?(id) }
                    }
                    .font(.inly(14, weight: .semibold))
                    .tint(HubTheme.caret)
                }
            }
            .padding(18)
            .hubGlass(.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .accessibilityAddTraits(.isModal)
    }
}
