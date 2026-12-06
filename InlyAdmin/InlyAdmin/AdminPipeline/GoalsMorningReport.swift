// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Morning Goals report for Inly Admin: one or two sentences, details underneath.
// Admin-only. Local, on this iPhone.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import SwiftUI

struct GoalsMorningReport: Equatable {
    var headline: String
    var needsRy: Bool
    var lines: [String]
    var lastRun: String?

    static func make(goals: [Goal], queue: [QueueEntry] = [], lastRun: String? = nil) -> GoalsMorningReport {
        let done = goals.flatMap(\.items).filter { $0.state == "done" }.count
        let waiting = goals.filter { needsRy($0) }
        let waitingSteps = goals.flatMap(\.items).filter { $0.state == "held" || $0.state == "blocked" }.count
        let next = goals.flatMap(\.items).filter { $0.state == "next" || $0.state == "running" }.count
        let queueWaiting = queue.filter { $0.state == "preview-ready" || $0.state == "needs-ry" || $0.state == "needs-confirm" }.count

        var head: String
        let needs = !waiting.isEmpty || waitingSteps > 0
        if goals.isEmpty && queueWaiting == 0 {
            head = "No goals are in play tonight. Nothing in Goals needs you."
        } else if done == 0 && !needs && next == 0 && queueWaiting == 0 {
            head = "No overnight goal steps finished. Nothing in Goals needs you."
        } else {
            var parts: [String] = []
            if done == 1 { parts.append("One goal step is done.") }
            else if done > 1 { parts.append("\(done) goal steps are done.") }
            else { parts.append("No overnight goal steps finished.") }

            if waitingSteps == 1 { parts.append("One step is waiting on you.") }
            else if waitingSteps > 1 { parts.append("\(waitingSteps) steps are waiting on you.") }
            else if next == 1 { parts.append("One step is queued for tonight.") }
            else if next > 1 { parts.append("\(next) steps are queued for tonight.") }
            else if queueWaiting == 1 { parts.append("One queued change is waiting on you.") }
            else if queueWaiting > 1 { parts.append("\(queueWaiting) queued changes are waiting on you.") }
            else { parts.append("Nothing in Goals needs you.") }
            head = parts.joined(separator: " ")
        }

        var lines: [String] = []
        for g in goals {
            let d = g.items.filter { $0.state == "done" }.count
            let h = g.items.filter { $0.state == "held" || $0.state == "blocked" }.count
            let n = g.items.filter { $0.state == "next" || $0.state == "running" }.count
            var line = "\(g.text) — \(d) done, \(h) waiting, \(n) next."
            if let r = g.blockedReason, !r.isEmpty { line += " \(r)" }
            lines.append(line)
            for step in g.items where step.state == "held" || step.state == "blocked" {
                let why = step.holdReason?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let why, !why.isEmpty {
                    lines.append("Waiting: \(step.text) — \(why)")
                } else {
                    lines.append("Waiting: \(step.text)")
                }
            }
        }
        if let lastRun, !lastRun.isEmpty { lines.append("Last run: \(lastRun)") }
        if queueWaiting > 0 { lines.append("Tonight's queue has \(queueWaiting) item\(queueWaiting == 1 ? "" : "s") waiting on you.") }

        return GoalsMorningReport(headline: head, needsRy: needs || queueWaiting > 0, lines: lines, lastRun: lastRun)
    }

    static func headline(for g: Goal) -> String {
        let d = g.items.filter { $0.state == "done" }.count
        let h = g.items.filter { $0.state == "held" || $0.state == "blocked" }.count
        let n = g.items.filter { $0.state == "next" || $0.state == "running" }.count
        if let r = g.blockedReason, !r.isEmpty {
            return "\(g.text). This goal is stopped and needs you. \(r)"
        }
        if h == 1 { return "\(g.text). One step is waiting on you." }
        if h > 1 { return "\(g.text). \(h) steps are waiting on you." }
        if d > 0 && n > 0 { return "\(g.text). \(d) done, \(n) still queued for tonight. Nothing needs you right now." }
        if d > 0 && n == 0 { return "\(g.text). \(d == 1 ? "The step is done." : "\(d) steps are done.") Nothing needs you right now." }
        if n > 0 { return "\(g.text). \(n == 1 ? "One step is queued for tonight." : "\(n) steps are queued for tonight.") Nothing needs you right now." }
        return "\(g.text). No steps yet."
    }

    static func needsRy(_ g: Goal) -> Bool {
        g.blockedReason?.isEmpty == false || g.items.contains { $0.state == "held" || $0.state == "blocked" }
    }
}

struct GoalsMorningReportView: View {
    var report: GoalsMorningReport

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("MORNING REPORT")
                .font(AdminTheme.text(11, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(AdminTheme.lineHot)
            SourceTag(info: SourceTags.goals(lastRun: report.lastRun), tint: AdminTheme.muted)
            AdminHeadlineCard(headline: report.headline, needsAttention: report.needsRy, detailsTitle: "Goals") {
                if report.lines.isEmpty {
                    Text("No further detail.")
                        .font(AdminTheme.text(13))
                        .foregroundStyle(AdminTheme.muted)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(report.lines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(AdminTheme.text(13))
                                .foregroundStyle(AdminTheme.fg)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        // A container, so its id does not overwrite the ids of the headline and the Show details toggle inside
        // (run 20261117-231252: the toggle was unreachable for UI tests and grouped oddly for VoiceOver).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("admin.morningReport")
    }
}
