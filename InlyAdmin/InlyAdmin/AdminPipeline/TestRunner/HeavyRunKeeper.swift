// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Keeps Inly Admin's Live Activity on the lock screen for the whole of a HEAVY run (Ry, 19 Nov 2026: "it only stays
// present when a heavy build, like 'The big push' update is going on"). Pure logic, no ActivityKit, so it is unit
// tested with an injected clock (TESTING/unit/HeavyRunKeeperTests.swift). TestRunLiveController applies the actions.
//
// WHAT COUNTS AS HEAVY (the only three; anything else is a light run):
//   big-push         the one big push: build + rigorous suite + phone install/release, many hours
//   overnight-queue  the overnight queue of builds/tests the Mac works through unattended
//   full-rigorous    a full run-rigorous.sh pass (no --quick, no --only/--classes subset)
// The Mac writes the kind as "heavy" in reports/live/status.json (TESTING/tools/live_status.py; INLY_HEAVY_RUN=<kind>
// forces it), and the relay forwards that file unchanged as "teststatus". Admin's Tests screen shows the kind.
//
// iOS limits: an activity may run 8 h, then iOS ends it and removes it from the lock screen up to 4 h later.
// So during a heavy run: start one if missing; at 7 h 30 min start a fresh one with the same content, then end the
// old one at once (no gap, never two left running); when the run ends, show the final tally and let iOS dismiss it
// normally. Light runs keep the old one-shot behaviour (one activity, no renewal) and the keeper does nothing.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation

nonisolated enum HeavyRunKind: String, Codable, CaseIterable, Sendable {
    case bigPush = "big-push"
    case overnightQueue = "overnight-queue"
    case fullRigorous = "full-rigorous"

    var title: String {
        switch self {
        case .bigPush: "The big push"
        case .overnightQueue: "Overnight queue"
        case .fullRigorous: "Full rigorous suite"
        }
    }
    /// Unknown strings are light runs, never heavy.
    static func from(_ raw: String?) -> HeavyRunKind? { raw.flatMap { HeavyRunKind(rawValue: $0) } }
}

nonisolated enum HeavyRunKeeper {
    /// Renew this long after an activity started (iOS ends it at 8 h).
    static let renewAfter: TimeInterval = 7 * 3600 + 30 * 60
    /// A heavy run whose status has not changed for this long is treated as over (the Mac stopped or the run died).
    static let maxSilence: TimeInterval = 2 * 3600
    /// Content stays fresh (not dimmed as stale) for the activity's whole life.
    static let staleAfter: TimeInterval = 8 * 3600
    static let relevance: Double = 100

    /// Push-to-start (APNs ActivityKit push from the Mac relay) is designed but OFF: it needs the paid Apple
    /// Developer account + push entitlement, and touches Ry's Mac-only network rule. See
    /// CHANGELOG-BIGPUSH/admin-heavy-run-live-activity.md. Never flip without Ry's decision.
    static let pushToStartEnabled = false

    struct Status: Equatable, Sendable {
        var runId: String
        var heavy: HeavyRunKind?
        var ended: Bool
        var updatedAt: Date
    }

    struct Live: Equatable, Sendable {
        var id: String
        var runId: String
        var startedAt: Date
    }

    enum Action: Equatable, Sendable {
        case start(runId: String)
        /// Start a fresh activity with the same content, then end `oldId` immediately.
        case renew(oldId: String, runId: String)
        case update(id: String)
        /// A duplicate: end immediately.
        case endExtra(id: String)
        /// The run is over: final content, normal (default) dismissal.
        case endFinal(id: String)
    }

    static func decide(now: Date, status: Status?, activities: [Live]) -> [Action] {
        guard let s = status, s.heavy != nil else { return [] }
        let mine = activities.filter { $0.runId == s.runId }.sorted { $0.startedAt > $1.startedAt }
        if s.ended || now.timeIntervalSince(s.updatedAt) > maxSilence {
            return mine.map { .endFinal(id: $0.id) }
        }
        guard let newest = mine.first else { return [.start(runId: s.runId)] }
        var out: [Action] = mine.dropFirst().map { .endExtra(id: $0.id) }
        if now.timeIntervalSince(newest.startedAt) >= renewAfter {
            out.append(.renew(oldId: newest.id, runId: s.runId))
        } else {
            out.append(.update(id: newest.id))
        }
        return out
    }
}
