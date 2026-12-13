// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin launch rules, in one Foundation-only place so the Linux HubSuite can check them without SwiftUI.
// Ry, 6 Dec 2026: the Feed, or any feed-style screen, is never the first thing a user sees, in Admin as well as Hub.
// Admin opens on the existing Inly SI · Admin dashboard (relay health, goals, last run, phone install).
// HomeFeed stays on the Home pane and is unchanged; it is just not the first screen.

import Foundation

enum AdminNavPolicy {
    /// What Inly Admin shows after the lock and launch gate. There is no feed case on purpose.
    enum LaunchDestination: Equatable, Sendable {
        /// The existing SI · Admin dashboard in AdminPipelineView.
        case dashboard
    }

    /// Ry (6 Dec 2026): Admin never opens on HomeFeed, or any feed-style screen, first.
    static let launchDestination: LaunchDestination = .dashboard

    static var launchOpensDashboard: Bool { launchDestination == .dashboard }
}
