// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// "Your sessions" share card and its small graphs. Same black card, red glow, kicker and corner logo as the Person of
// the Day card, so every Hub share looks like one family. Data: InlySessionsShareStats only (counts, time, days).

#if !INLY_ADMIN
import Charts
import SwiftUI

/// 7-day session time. Bars are #690008 on #000000 with a hairline baseline; days before the first tracked day are not
/// drawn. Used on the share card and on the Your sessions screen.
struct InlySessionsWeekChart: View {
    var week: [InlySessionsShareStats.Day]
    var height: CGFloat

    private var peak: InlySessionsShareStats.Day? { week.max { $0.seconds < $1.seconds }.flatMap { $0.seconds > 0 ? $0 : nil } }

    var body: some View {
        let top = max(1, (week.map(\.minutes).max() ?? 1) * 1.35)
        Chart(week) { d in
            BarMark(x: .value("Day", d.day, unit: .day), y: .value("Minutes", d.minutes), width: .fixed(18))
                .foregroundStyle(InlyCrimson.brand)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .annotation(position: .top, spacing: 3) {
                    if let p = peak, p.id == d.id {
                        Text(InlySessionsShareStats.durationText(d.seconds))
                            .font(.inly(10, weight: .medium))
                            .foregroundStyle(HubTheme.fg)
                    }
                }
        }
        .chartYScale(domain: 0...top)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { value in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                    .font(.inly(10, weight: .medium))
                    .foregroundStyle(HubTheme.muted)
            }
        }
        .chartPlotStyle { plot in
            plot.overlay(alignment: .bottom) {
                Rectangle().fill(Color.white.opacity(0.22)).frame(height: 0.5)
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(week.count == 1
            ? String(localized: "Session time, last day")
            : String(localized: "Session time, last \(week.count) days", comment: "VoiceOver. Plural: needs one/few/many/other in Russian."))
        .accessibilityValue(week.map { "\(InlySessionsShareStats.durationText($0.seconds))" }.joined(separator: ", "))
    }
}

/// One dot per tracked day (up to 28): #690008 when that day had a session, a hairline ring when it did not.
struct InlySessionsDots: View {
    var days: [InlySessionsShareStats.Day]
    var dot: CGFloat = CGFloat(InlySessionsShareStats.consistencyDot)

    var body: some View {
        HStack(spacing: CGFloat(InlySessionsShareStats.consistencyGap)) {
            ForEach(days) { d in
                Circle()
                    .fill(d.seconds > 0 ? InlyCrimson.brand : Color.clear)
                    .overlay(Circle().stroke(d.seconds > 0 ? InlyCrimson.brand : Color.white.opacity(0.22), lineWidth: 0.75))
                    .frame(width: dot, height: dot)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(days.filter { $0.seconds > 0 }.count) of the last \(days.count) days had a session")
    }
}

struct InlySessionsShareCard: View {
    var stats: InlySessionsShareStats
    var format: InlyShareFormat = .feed

    private var story: Bool { format == .story }

    var body: some View {
        ZStack {
            HubTheme.bg
            RadialGradient(
                colors: [InlyPalette.deep.opacity(0.55), .clear],
                center: UnitPoint(x: 0.18, y: 0.22),
                startRadius: 4,
                endRadius: 260 * CGFloat(format.pointHeight / 450)
            )
            .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    InlyAppLogo().frame(width: 34, height: 34)
                    Spacer()
                    Text(rangeText)
                        .font(.inly(10, weight: .medium))
                        .tracking(1.8)
                        .textCase(.uppercase)
                        .foregroundStyle(HubTheme.muted)
                }
                Text("Your Sessions")
                    .font(.inly(11, weight: .semibold))
                    .tracking(2)
                    .textCase(.uppercase)
                    .foregroundStyle(DailyInk.accent)
                    .padding(.top, story ? 56 : 24)
                Text("\(stats.sessionCount)")
                    .font(.inly(story ? 76 : 60, weight: .regular))
                    .foregroundStyle(HubTheme.fg)
                    .padding(.top, 6)
                Text(Self.sessionsInTotal(stats))
                    .font(.inly(15))
                    .foregroundStyle(HubTheme.muted)
                    .padding(.top, 2)
                Rectangle().fill(InlyPalette.mark.opacity(0.85)).frame(width: 36, height: 1.5)
                    .padding(.top, 18).padding(.bottom, 14)
                label(stats.week.count == 1
                      ? String(localized: "Last day")
                      : String(localized: "Last \(stats.week.count) days", comment: "Share card chart label. Plural: needs one/few/many/other in Russian."))
                InlySessionsWeekChart(week: stats.week, height: story ? 190 : 104)
                    .padding(.top, 8)
                if stats.streakDays > 1 || !stats.consistency.isEmpty {
                    HStack(alignment: .firstTextBaseline) {
                        label("Consistency")
                        Spacer()
                        if stats.streakDays > 1 {
                            Text("\(stats.streakDays)-day streak")
                                .font(.inly(12, weight: .semibold))
                                .foregroundStyle(HubTheme.fg)
                        }
                    }
                    .padding(.top, story ? 30 : 16)
                    InlySessionsDots(days: stats.consistency)
                        .padding(.top, 8)
                }
                Spacer(minLength: story ? 24 : 28)
                Text("INLY")
                    .font(.inly(11, weight: .semibold))
                    .tracking(3)
                    .foregroundStyle(HubTheme.muted)
                    .padding(.top, story ? 8 : 16)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 28 + CGFloat(format.safeVertical))
        }
        .frame(width: CGFloat(format.pointWidth), height: CGFloat(format.pointHeight))
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
    }

    private func label(_ s: String) -> some View {
        Text(s).font(.inly(10, weight: .semibold)).tracking(1.6).textCase(.uppercase).foregroundStyle(HubTheme.muted)
    }

    /// Under the big number: "sessions, 2 h 10 m in total". The count itself is drawn above it.
    static func sessionsInTotal(_ stats: InlySessionsShareStats) -> String {
        let total = InlySessionsShareStats.durationText(stats.totalSeconds)
        return stats.sessionCount == 1
            ? String(localized: "session, \(total) in total", comment: "Under the number 1 on the share card.")
            : String(localized: "sessions, \(total) in total", comment: "Under a session count on the share card. In Russian the noun form depends on that count (shown above it).")
    }

    private var rangeText: String {
        guard let f = stats.firstDay, let l = stats.lastDay else { return "" }
        let fm = InlyLanguage.dateFormatter(english: "MMM d, yyyy", template: "MMMdyyyy")
        let sm = InlyLanguage.dateFormatter(english: "MMM d", template: "MMMd")
        return f == l ? fm.string(from: f) : "\(sm.string(from: f)) – \(fm.string(from: l))"
    }
}

enum InlySessionsShare {
    static func item(_ stats: InlySessionsShareStats) -> InlyShareItem {
        InlyShareItem(kind: .yourSessions, publicID: "sessions", title: String(localized: "Inly · Your Sessions"), caption: stats.summary)
    }
}
#endif
