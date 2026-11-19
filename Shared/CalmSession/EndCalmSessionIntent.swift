// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import ActivityKit
import AppIntents
import Foundation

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
