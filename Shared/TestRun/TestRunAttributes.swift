// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Live Activity model for rigorous test runs and other long background jobs. Admin only (INLY_ADMIN):
// the public app and its widget target compile this file as empty. Local ActivityKit only; no push.

import ActivityKit
import Foundation

#if INLY_ADMIN

nonisolated struct TestRunAttributes: ActivityAttributes, Sendable {
    /// Run id, like 20261118-052318.
    var runId: String
    /// What kind of job this is, shown as the title ("Rigorous tests").
    var job: String

    nonisolated struct ContentState: Codable, Hashable, Sendable {
        var phase: String            // P0...P7
        var phaseTitle: String
        var current: String          // current test class.method, short
        var pass: Int
        var fail: Int
        var pending: Int
        var classesDone: Int
        var classesTotal: Int
        var progress: Double         // 0...1
        var finishAt: Date           // estimated finish
        var finishText: String       // "7:58 AM ET"
        var finishRange: String      // "7:50–8:10 AM ET"
        var memFreePct: Int          // -1 when unknown
        var diskFreeGB: Double
        var lastFailure: String      // one line
        var ended: Bool
        var updatedAt: Date
    }
}

#endif
