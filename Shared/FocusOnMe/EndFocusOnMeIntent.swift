// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Stop intent for the Focus on me Live Activity and Dynamic Island. Local only.

import ActivityKit
import AppIntents
import Foundation

#if INLY_ADMIN

nonisolated struct EndFocusOnMeIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop"
    static let description = IntentDescription("Stop this Focus on me time")
    /// Open the app so notes can be written and, if needed, help can be shown.
    static let openAppWhenRun: Bool = true

    init() {}

    func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: .inlyEndFocusOnMe, object: nil)
        FocusOnMeDarwin.postEnd()
        await FocusOnMeActivityActions.endAll()
        return .result()
    }
}

#endif
