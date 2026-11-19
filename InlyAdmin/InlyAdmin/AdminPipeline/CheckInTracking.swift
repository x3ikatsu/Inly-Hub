// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// On-device follow-through for Admin check-ins and review items: opened, confirmed,
// held back, or left. Local only. Kinds left alone sink in the list. Admin-only.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import SwiftUI

enum CheckInAction: String, Codable, Sendable {
    case opened, approved, rejected, ignored
}

struct CheckInEvent: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var itemId: String
    var kind: String
    var family: String
    var action: CheckInAction
    var at: Date
}

struct CheckInWeekStat: Equatable {
    var acted: Int
    var total: Int
    var line: String
}

@MainActor
@Observable
final class CheckInTracker {
    static let shared = CheckInTracker()

    private(set) var events: [CheckInEvent] = []
    private var openedThisVisit: Set<String> = []
    private var actedThisVisit: Set<String> = []
    private let key = "inly.admin.checkInTracking.v1"

    init() { load() }

    var weekStat: CheckInWeekStat {
        Self.stat(events: events, now: .now)
    }

    static func stat(events: [CheckInEvent], now: Date, calendar: Calendar = .current) -> CheckInWeekStat {
        let start = calendar.date(byAdding: .day, value: -7, to: now) ?? now.addingTimeInterval(-7 * 86_400)
        let week = events.filter { $0.at >= start }
        var latest: [String: CheckInAction] = [:]
        for e in week.sorted(by: { $0.at < $1.at }) {
            latest[e.itemId] = e.action
        }
        // An item counts as acted if the latest (or any) action this week was approved or rejected.
        var actedIds: Set<String> = []
        var allIds: Set<String> = []
        for e in week {
            allIds.insert(e.itemId)
            if e.action == .approved || e.action == .rejected { actedIds.insert(e.itemId) }
        }
        let acted = actedIds.count
        let total = allIds.count
        let line: String
        if total == 0 {
            line = "No check-ins recorded this week."
        } else if acted == total {
            line = "You acted on all \(total) this week."
        } else {
            line = "You acted on \(acted) of \(total) this week."
        }
        return CheckInWeekStat(acted: acted, total: total, line: line)
    }

    /// Lower values sink in the list. Families with a high leave-rate get a lower place.
    func priority(family: String, kind: String) -> Double {
        let start = Calendar.current.date(byAdding: .day, value: -28, to: .now) ?? .now.addingTimeInterval(-28 * 86_400)
        let slice = events.filter { $0.at >= start && ($0.family == family || $0.kind == kind) }
        guard !slice.isEmpty else { return 0 }
        var latest: [String: CheckInAction] = [:]
        for e in slice.sorted(by: { $0.at < $1.at }) { latest[e.itemId] = e.action }
        let ignored = latest.values.filter { $0 == .ignored }.count
        let total = latest.count
        guard total > 0 else { return 0 }
        return Double(ignored) / Double(total)
    }

    func record(id: String, kind: String, family: String, action: CheckInAction, at: Date = .now) {
        if action == .opened { openedThisVisit.insert(id) }
        if action == .approved || action == .rejected { actedThisVisit.insert(id) }
        let ev = CheckInEvent(id: UUID(), itemId: id, kind: kind, family: family, action: action, at: at)
        events.insert(ev, at: 0)
        if events.count > 500 { events = Array(events.prefix(500)) }
        persist()
    }

    func markIgnoredIfNoAction(id: String, kind: String, family: String) {
        guard openedThisVisit.contains(id), !actedThisVisit.contains(id) else { return }
        // Don't double-count if the last event for this item is already ignored today.
        if let last = events.first(where: { $0.itemId == id }),
           last.action == .ignored,
           Calendar.current.isDate(last.at, inSameDayAs: .now) {
            return
        }
        record(id: id, kind: kind, family: family, action: .ignored)
    }

    func seedDemoIfAsked() {
        #if DEBUG && targetEnvironment(simulator)
        guard UserDefaults.standard.bool(forKey: "inlyAdminSeedProactive") else { return }
        guard events.isEmpty else { return }
        let now = Date()
        let samples: [(String, String, String, CheckInAction, TimeInterval)] = [
            ("pub-maps-travel", "public-update", "public-update:Maps", .approved, -86_400 * 1),
            ("pub-calm-map", "public-update", "public-update:Maps", .approved, -86_400 * 1.2),
            ("pub-your-sessions", "public-update", "public-update:Sessions", .approved, -86_400 * 2),
            ("pub-profile-bar", "public-update", "public-update:Profile", .approved, -86_400 * 2.1),
            ("pub-calm-whisper", "public-update", "public-update:Calm", .approved, -86_400 * 3),
            ("pub-for-you", "public-update", "public-update:Home", .approved, -86_400 * 3.2),
            ("pub-voice-choices", "public-update", "public-update:Voice", .approved, -86_400 * 4),
            ("pub-271052-practical", "public-update", "public-update:CompanionPractical", .ignored, -86_400 * 4.2),
            ("pub-basic-explainer", "public-update", "public-update:CompanionView", .ignored, -86_400 * 5),
            ("pub-pill-tap", "public-update", "public-update:CompanionView", .ignored, -86_400 * 5.5),
        ]
        for (id, kind, family, action, offset) in samples {
            events.append(CheckInEvent(id: UUID(), itemId: id, kind: kind, family: family, action: .opened, at: now.addingTimeInterval(offset - 600)))
            events.append(CheckInEvent(id: UUID(), itemId: id, kind: kind, family: family, action: action, at: now.addingTimeInterval(offset)))
        }
        events.sort { $0.at > $1.at }
        persist()
        #endif
    }

    private func load() {
        guard let d = UserDefaults.standard.data(forKey: key),
              let list = try? AdminCoding.decode([CheckInEvent].self, d) else { return }
        events = list
    }

    private func persist() {
        if let d = try? AdminCoding.encode(events) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }
}

struct CheckInTrackingSection: View {
    @State private var tracker = CheckInTracker.shared

    var body: some View {
        let stat = tracker.weekStat
        VStack(alignment: .leading, spacing: 6) {
            Text("CHECK-INS")
                .font(AdminTheme.text(11, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(AdminTheme.lineHot)
            Text(stat.line)
                .font(AdminTheme.text(15, weight: .medium))
                .foregroundStyle(AdminTheme.fg)
                .accessibilityIdentifier("admin.checkInTracking.line")
            Text("Counted on this iPhone only. Kinds you usually leave move lower in the list. Nothing is sent away.")
                .font(AdminTheme.text(12))
                .foregroundStyle(AdminTheme.dim)
            WeeklyBloodbookHistoryBlock()
        }
        .accessibilityIdentifier("admin.checkInTracking")
    }
}

/// Past Monday Bloodbook check-ins, kept readable next to Admin follow-through. Local only.
private struct WeeklyBloodbookHistoryBlock: View {
    private var rows: [WeeklyCheckInRecord] { WeeklyCheckInStore.shared.history }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("BLOODBOOK, MONDAYS")
                .font(AdminTheme.text(11, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(AdminTheme.lineHot)
                .padding(.top, 8)
            if rows.isEmpty {
                Text("No weekly Bloodbook check-ins recorded yet. History will show here, and stays on this iPhone.")
                    .font(AdminTheme.text(13))
                    .foregroundStyle(AdminTheme.muted)
                    .accessibilityIdentifier("admin.weeklyCheckIn.history.empty")
            } else {
                ForEach(rows.prefix(8)) { rec in
                    let stamp = Self.day.string(from: rec.monday)
                    Text(stamp + " · " + rec.statusLine + (rec.note.isEmpty ? "" : " — " + rec.note))
                        .font(AdminTheme.text(13))
                        .foregroundStyle(AdminTheme.fg)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("admin.weeklyCheckIn.history")
            }
        }
    }

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "MMM d"
        return f
    }()
}
