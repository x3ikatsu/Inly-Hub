// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Shared Live Activity model for Focus on me time. Local ActivityKit only; no push, no network.
// Compiled into the public app as empty: the types exist only in Inly Admin (INLY_ADMIN).

import ActivityKit
import Foundation
import SwiftUI

#if INLY_ADMIN

nonisolated struct FocusOnMeAttributes: ActivityAttributes, Sendable {
    /// Session id, used only to match the in-app session. Never a transcript.
    var sessionID: String

    nonisolated struct ContentState: Codable, Hashable, Sendable {
        var startedAt: Date
        var listening: Bool
        /// Whole minutes already spent, refreshed about once a minute.
        var minutes: Int
    }
}

enum FocusOnMeActivityActions: Sendable {
    @MainActor
    static func endAll() async {
        for activity in Activity<FocusOnMeAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}

extension Notification.Name {
    /// Posted by EndFocusOnMeIntent so the in-app session stops too.
    nonisolated static let inlyEndFocusOnMe = Notification.Name("com.inly.hub.admin.endFocusOnMe")
}

/// Darwin name, so Stop still reaches the app when the intent runs in the widget process.
nonisolated enum FocusOnMeDarwin {
    static let endName = "com.inly.hub.admin.endFocusOnMe"

    static func postEnd() {
        let name = endName as CFString
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), .init(name), nil, nil, true)
    }
}

#endif
