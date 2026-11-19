// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// iOS Work Focus filter: SetFocusFilterIntent, delivered on this iPhone when the person adds Inly to a Focus.

import AppIntents
import Intents

/// Add this filter to Work Focus in the Settings app. The system calls `perform()` on this iPhone when that Focus starts.
struct InlyWorkFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Work Focus"
    // App Intents metadata needs a literal here; keep it identical to WorkFocusCopy.filterDescription.
    static let description = IntentDescription("While this Focus is on, Inly SI helps with planning, timing, and a short reset between tasks. Bloodbook and other horror worlds stay hidden until after hours, and the Monday Bloodbook check-in waits until Work Focus ends.")

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "Work Focus",
            subtitle: "Inly SI stays practical. Bloodbook waits until after hours."
        )
    }

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            var on = true
            // When Focus status is already authorized and nothing is focused, this delivery is a deactivation.
            if INFocusStatusCenter.default.authorizationStatus == .authorized,
               INFocusStatusCenter.default.focusStatus.isFocused == false {
                on = false
            }
            WorkFocusStore.shared.apply(active: on, source: "focus-filter")
            if on {
                WorkFocusMonitor.requestFocusStatusIfNeeded()
            }
        }
        return .result()
    }
}
