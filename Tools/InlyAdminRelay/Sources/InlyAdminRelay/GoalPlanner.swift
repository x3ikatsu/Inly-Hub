// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Local, on-device planner: turns a goal into queue items, and re-plans after a night's run.
// No cloud model and no API keys. Templates cover known goals; everything else is split with
// plain rules. Actual source changes still come from the agent-inbox engine (a patch file on this Mac).

import Foundation

enum GoalPlanner {
    static let defaultBudget = 3
    static let defaultDone = "Each step has passed its build, evals and tests, no privacy, network, PrivacyInfo, crisis or racism change is unreviewed, and you have approved every item with Face ID. Nothing has been sent to TestFlight or the App Store."

    static func looksLikeGoal(_ text: String) -> Bool {
        let l = text.lowercased()
        if l.hasPrefix("goal:") || l.hasPrefix("goal ") { return true }
        let phrases = [
            "get ", "make ", "ready for", "app store", "feel like", "so that",
            "end to end", "end-to-end", "roadmap", "until ", "all the way",
        ]
        // Long, outcome-shaped requests are treated as goals.
        if text.count > 80 && phrases.contains(where: { l.contains($0) }) { return true }
        if l.contains("app store ready") || l.contains("feel like") { return true }
        return false
    }

    static func makeGoal(text raw: String, now: Date = .now, budget: Int? = nil, definition: String? = nil) -> Goal {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let clean = text.replacingOccurrences(of: "^[Gg]oal:\\s*", with: "", options: .regularExpression)
        let items = decompose(clean, now: now)
        return Goal(
            id: newId("gl", now: now),
            text: clean,
            definitionOfDone: definition?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? definitionOfDone(for: clean),
            stepBudget: max(1, min(budget ?? defaultBudget, 8)),
            createdAt: now,
            items: items,
            blockedReason: nil
        )
    }

    static func decompose(_ text: String, now: Date) -> [GoalItem] {
        let l = text.lowercased()
        var steps: [String]
        if l.contains("app store") || (l.contains("ready") && (l.contains("store") || l.contains("submit") || l.contains("ship"))) {
            steps = [
                "Add and review the public privacy policy and support URLs.",
                "Audit PrivacyInfo and permission prompt copy against Apple's current rules.",
                "Confirm every Inly Admin-only feature is compiled out of the public app.",
                "Prepare age rating answers and the App Store review notes.",
                "Capture App Store screenshots from a clean public build.",
            ]
        } else if l.contains("session") && (l.contains("wattenberger") || l.contains("feel like") || l.contains("your sessions")) {
            steps = [
                "Shape the sparse Your Sessions layout so a week is clear at a glance.",
                "Shape the dense Your Sessions layout for a full history.",
                "Make Your Sessions persist across a real relaunch.",
                "Review typography and motion against the rest of Inly Hub.",
            ]
        } else if l.contains("calm map") || (l.contains("quiet") && l.contains("map")) {
            steps = [
                "Add the opt-in Apple Maps toggle for calm places, off by default.",
                "Show nearby quiet places with a short reason and walk time.",
                "Keep crisis help first, with the nearest ER and 988, when that applies.",
                "Draft the privacy-policy lines for the place search.",
            ]
        } else {
            steps = splitClauses(text)
            if steps.count < 2 {
                steps = [
                    "Plan the work for: \(text)",
                    "Make the first change in a throwaway copy of the public app.",
                    "Run every eval and test, then wait for your review.",
                ]
            }
        }
        return steps.enumerated().map { i, step in
            GoalItem(id: newId("cr", now: now.addingTimeInterval(TimeInterval(i))), text: step, state: "next")
        }
    }

    /// After a night's run, update item states from results and, if the goal is still open, plan next steps.
    /// Stops (blocked) when a hard gate was hit or a step is held.
    static func replan(_ goal: Goal, results: [String: StatusUpdate], now: Date = .now) -> Goal {
        var g = goal
        var items = g.items
        var blocked: String?
        for i in items.indices {
            guard let s = results[items[i].id] else { continue }
            switch s.state {
            case "approved-local":
                items[i].state = "done"
                items[i].holdReason = nil
            case "held":
                items[i].state = "held"
                items[i].holdReason = s.detail
                if blocked == nil { blocked = s.detail }
            case "failed", "needs-ry", "needs-confirm":
                items[i].state = "blocked"
                items[i].holdReason = s.detail
                if blocked == nil { blocked = s.detail }
            case "rejected":
                items[i].state = "held"
                items[i].holdReason = s.detail
            case "preview-ready":
                items[i].state = "next" // waiting for Face ID; keep it visible as awaiting review
            default:
                break
            }
        }
        if let blocked {
            g.blockedReason = "Stopped and waiting for you: \(blocked)"
        } else {
            g.blockedReason = nil
            let open = items.filter { $0.state == "next" || $0.state == "running" }
            let failedIds = items.filter { $0.state == "held" || $0.state == "blocked" }
            // If tests failed on an item that isn't a hard-gate hold, add a follow-up fix step once.
            for it in failedIds where it.holdReason?.contains("failed") == true {
                let follow = "Fix failing checks for: \(it.text)"
                if !items.contains(where: { $0.text == follow }) && items.count < 16 {
                    items.append(GoalItem(id: newId("cr", now: now), text: follow, state: "next"))
                }
            }
            _ = open
        }
        g.items = items
        return g
    }

    static func definitionOfDone(for text: String) -> String {
        let l = text.lowercased()
        if l.contains("app store") {
            return "The public Inly Hub build meets the privacy, support URL, age rating and Admin-isolation checks, every item has your Face ID, and nothing has been uploaded to TestFlight or the App Store."
        }
        if l.contains("session") {
            return "Your Sessions is clear in both the sparse and dense layouts, it saves across a relaunch, and you have approved each step with Face ID."
        }
        return defaultDone
    }

    static func splitClauses(_ text: String) -> [String] {
        let parts = text.components(separatedBy: CharacterSet(charactersIn: ".;\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .map { $0.replacingOccurrences(of: "^(and then|and|then|also)\\s+", with: "", options: [.regularExpression, .caseInsensitive]) }
            .filter { $0.count > 8 }
        return Array(parts.prefix(8))
    }

    static func newId(_ prefix: String, now: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        let hex = AdminWire.random(3).map { String(format: "%02x", $0) }.joined()
        return "\(prefix)-\(f.string(from: now))-\(hex)"
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
