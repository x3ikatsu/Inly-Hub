// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import ActivityKit
import AppIntents
import Foundation

#if !INLY_ADMIN
/// Opens Calm in the app. Lock Screen controls, Shortcuts, and Siri run this.
/// `openAppWhenRun` brings Inly forward and runs `perform` in the app, which sets the pending flag.
nonisolated struct StartCalmSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Calm"
    static let description = IntentDescription("Open Calm")
    static let openAppWhenRun: Bool = true

    init() {}

    func perform() async throws -> some IntentResult {
        CalmLaunchBridge.markPending()
        return .result()
    }
}
#endif

/// Flag the app reads on the next foreground. The breathing Live Activity also opens `inly://calm`.
nonisolated enum CalmLaunchBridge {
    static let pendingKey = "inly.pendingStartCalm"

    /// True only for `inly://calm` with nothing else attached.
    /// A path, query, fragment, user, password, or port is rejected.
    static func isBareCalmURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "inly" else { return false }
        guard (url.host ?? "").lowercased() == "calm" else { return false }
        if !url.path.isEmpty { return false }
        if url.query != nil { return false }
        if url.fragment != nil { return false }
        if url.user != nil { return false }
        if url.password != nil { return false }
        if url.port != nil { return false }
        return true
    }

    static func markPending() {
        UserDefaults.standard.set(true, forKey: pendingKey)
        NotificationCenter.default.post(name: .inlyStartCalmSession, object: nil)
    }

    static func consume() -> Bool {
        let pending = UserDefaults.standard.bool(forKey: pendingKey)
        if pending { UserDefaults.standard.set(false, forKey: pendingKey) }
        return pending
    }
}

nonisolated struct EndCalmSessionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End"
    static let description = IntentDescription("End the calm session")
    static let openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: .inlyEndCalmSession, object: nil)
        await CalmSessionActions.endAll()
        return .result()
    }
}


nonisolated struct DismissWeeklyCheckInIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Not this week"
    static let description = IntentDescription("Put this week\'s Bloodbook check-in away")
    static let openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: .inlyDismissWeeklyCheckIn, object: nil)
        await CalmSessionActions.end(kinds: [.weeklyCheckIn])
        return .result()
    }
}

nonisolated struct OpenWeeklyCheckInIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Open"
    static let description = IntentDescription("Open this week\'s Bloodbook check-in")
    static let openAppWhenRun: Bool = true

    init() {}

    func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: .inlyOpenWeeklyCheckIn, object: "open")
        return .result()
    }
}
