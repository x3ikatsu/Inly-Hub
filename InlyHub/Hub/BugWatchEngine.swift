// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// On-device bug triage helpers. No network, no downloaded or executable code.

import Foundation

enum BugWatchEngine: Sendable {
    static let schemaVersion = "inly.bugwatch.v1"

    /// Marketing version and build from the running bundle. No hard-coded build number.
    static var bundleBuild: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return build.isEmpty ? version : "\(version) (\(build))"
    }
    static let maxReports = 50
    /// This layer never initiates a network call. Sharing is a user-tapped share sheet only.
    static let makesNetworkCalls = false

    enum Kind: String, Sendable, Equatable, CaseIterable {
        case hang, stuckNav, stuckSheet, stuckTray, failedSave, corruptCache
        case modelFailure, missingPermission, metricKit, toolError, healthError, userReport
    }

    enum Mitigation: String, Sendable, Equatable {
        case resetViewState, retrySave, rebuildCache, fallbackBasic, requestPermission, none, askBeforeClear
    }

    struct Report: Equatable, Sendable {
        var id: String
        var created: Date
        var title: String
        var kind: Kind
        var steps: String
        var screen: String
        var build: String
        var device: String
        var os: String
        var logs: [String]
        var mitigation: Mitigation?
        var notice: String?
        var shared: Bool = false

        var json: String { BugWatchEngine.json(self) }
        var markdown: String { BugWatchEngine.markdown(self) }
    }

    /// Clarify once, then seal a local report. Nothing is sent.
    struct ChatBug: Equatable, Sendable {
        var awaitingClarification = false
        var firstMessage = ""
        var screenHint = ""

        enum Step: Equatable, Sendable {
            case askClarifying(String)
            case ready(Report)
            case ignored
        }

        mutating func ingest(_ text: String, screen: String = "", build: String = "", device: String = "iPhone", os: String = "iOS") -> Step {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return .ignored }
            if !awaitingClarification {
                guard BugWatchEngine.looksLikeBug(trimmed) else { return .ignored }
                awaitingClarification = true
                firstMessage = trimmed
                screenHint = screen
                return .askClarifying(BugWatchEngine.clarifyingQuestion)
            }
            awaitingClarification = false
            let steps = redact("\(firstMessage)\n\(trimmed)")
            let resolvedBuild = build.isEmpty ? BugWatchEngine.bundleBuild : build
            let report = makeReport(
                kind: .userReport,
                title: title(from: firstMessage),
                steps: steps,
                screen: screenHint.isEmpty ? screen : screenHint,
                build: resolvedBuild,
                device: device,
                os: os,
                logs: [redact("user report; no chat transcript attached")],
                mitigation: .none,
                notice: nil
            )
            firstMessage = ""
            return .ready(report)
        }
    }

    static let clarifyingQuestion = "What were you doing when it went wrong, and what did you expect?"

    /// Plain label for a stored kind. Unknown values stay generic so internal names are not shown.
    static func plainKind(_ raw: String) -> String {
        switch raw {
        case "hang": return "The screen paused"
        case "stuckNav": return "A screen didn't finish opening"
        case "stuckSheet": return "A sheet stayed open"
        case "stuckTray": return "A panel stayed open"
        case "failedSave": return "A save didn't finish"
        case "corruptCache": return "Something stored on this iPhone needed a reset"
        case "modelFailure": return "Inly SI couldn't finish a reply"
        case "missingPermission": return "A permission was off"
        case "metricKit": return "The system reported a slow moment"
        case "toolError": return "An on-device action didn't finish"
        case "healthError": return "Apple Health couldn't be read"
        case "userReport": return "A note you saved"
        default: return "Something needed attention"
        }
    }

    static func looksLikeBug(_ raw: String) -> Bool {
        let text = normalize(raw)
        if text.isEmpty { return false }
        // Personal "I'm broken" / "something's wrong with me" stays a check-in, not a bug report.
        if text.contains("with me") || text.contains("i am broken") || text.hasPrefix("i'm broken") || text.hasPrefix("im broken") {
            return false
        }
        let phrases = [
            "this isn't working", "this isnt working", "this is not working",
            "isn't working", "isnt working", "not working", "doesn't work", "doesnt work",
            "won't close", "wont close", "can't go back", "cant go back", "can't tap out", "cant tap out",
            "won't dismiss", "wont dismiss", "stuck screen", "stuck menu", "stuck sheet", "stuck tray",
            "the app is broken", "app is broken", "it's broken", "its broken",
        ]
        if phrases.contains(where: { text.contains($0) }) { return true }
        if text.contains("bug") && text.count < 160 { return true }
        if text.contains("broken") && ["app", "screen", "inly", "button", "dock", "chat", "sheet", "menu", "tray"].contains(where: { text.contains($0) }) {
            return true
        }
        if text.contains("stuck") && ["screen", "menu", "split", "sheet", "tray", "dock", "overlay"].contains(where: { text.contains($0) }) {
            return true
        }
        return false
    }

    static func mitigate(_ kind: Kind) -> Mitigation {
        switch kind {
        case .stuckNav, .stuckSheet, .stuckTray: return .resetViewState
        case .hang: return .resetViewState
        case .failedSave: return .retrySave
        case .corruptCache: return .rebuildCache
        case .modelFailure: return .fallbackBasic
        case .missingPermission: return .requestPermission
        case .metricKit, .toolError, .healthError, .userReport: return .none
        }
    }

    static func shouldAskBefore(_ mitigation: Mitigation) -> Bool {
        mitigation == .askBeforeClear
    }

    static func notice(for mitigation: Mitigation, kind: Kind) -> String? {
        switch (mitigation, kind) {
        case (.resetViewState, .stuckNav), (.resetViewState, .stuckSheet), (.resetViewState, .hang):
            return "Fixed a stuck screen."
        case (.resetViewState, .stuckTray):
            return "Fixed a stuck composer tray."
        case (.fallbackBasic, _):
            #if INLY_ADMIN
            return "Switched to Basic mode."
            #else
            return "Gave Inly SI's model a moment to recover."   // 271059: one On-device mode, no "Basic"
            #endif
        case (.retrySave, _):
            return "Retried a save that had failed."
        case (.rebuildCache, _):
            return "Rebuilt a local cache."
        case (.requestPermission, _):
            return "A permission needs to be granted again."
        default:
            return nil
        }
    }

    /// Simulated retry with backoff slots. Never deletes data. Succeeds if the
    /// operation starts working before `maxAttempts` is exhausted.
    static func retrySave(failuresBeforeSuccess: Int, maxAttempts: Int = 3) -> (attempts: Int, succeeded: Bool) {
        var attempts = 0
        var remaining = max(0, failuresBeforeSuccess)
        while attempts < max(1, maxAttempts) {
            attempts += 1
            if remaining == 0 { return (attempts, true) }
            remaining -= 1
        }
        return (attempts, false)
    }

    static func simulateStuckNav() -> (mitigation: Mitigation, notice: String, resets: Bool) {
        let mitigation = mitigate(.stuckNav)
        let line = notice(for: mitigation, kind: .stuckNav) ?? ""
        return (mitigation, line, mitigation == .resetViewState)
    }

    /// Kept for old callers; the one redaction function is `InlyShield.redact`.
    static func redact(_ raw: String) -> String { InlyShield.redact(raw) }

    static func makeReport(
        kind: Kind,
        title: String,
        steps: String,
        screen: String,
        build: String,
        device: String,
        os: String,
        logs: [String],
        mitigation: Mitigation?,
        notice: String?
    ) -> Report {
        Report(
            id: UUID().uuidString.lowercased(),
            created: Date(),
            title: String(title.prefix(80)),
            kind: kind,
            steps: redact(steps),
            screen: String(screen.prefix(80)),
            build: build,
            device: device,
            os: os,
            logs: logs.prefix(20).map(redact),
            mitigation: mitigation,
            notice: notice
        )
    }

    static func json(_ report: Report) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let logs = report.logs.map { jsonEscape($0) }.joined(separator: "\",\"")
        return """
        {"schema":"\(schemaVersion)","id":"\(jsonEscape(report.id))","created":"\(iso.string(from: report.created))","title":"\(jsonEscape(report.title))","kind":"\(report.kind.rawValue)","steps":"\(jsonEscape(report.steps))","screen":"\(jsonEscape(report.screen))","build":"\(jsonEscape(report.build))","device":"\(jsonEscape(report.device))","os":"\(jsonEscape(report.os))","logs":["\(logs)"],"mitigation":"\(report.mitigation?.rawValue ?? "none")","notice":"\(jsonEscape(report.notice ?? ""))","onDeviceOnly":true,"shared":\(report.shared ? "true" : "false"),"network":false}
        """
    }

    static func markdown(_ report: Report) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let logLines = report.logs.isEmpty ? "- none" : report.logs.map { "- \($0)" }.joined(separator: "\n")
        return """
        # Inly SI bug report
        Schema: \(schemaVersion)
        Id: \(report.id)
        Created: \(iso.string(from: report.created))
        Title: \(report.title)
        Kind: \(report.kind.rawValue)
        Screen: \(report.screen)
        Build: \(report.build)
        Device: \(report.device)
        OS: \(report.os)
        Mitigation: \(report.mitigation?.rawValue ?? "none")
        Notice: \(report.notice ?? "none")
        On-device only: yes (nothing was sent)

        ## Steps
        \(report.steps.isEmpty ? "(none)" : report.steps)

        ## Recent logs (redacted)
        \(logLines)
        """
    }

    static func title(from text: String) -> String {
        let cleaned = redact(text.trimmingCharacters(in: .whitespacesAndNewlines))
        if cleaned.isEmpty { return "Inly SI bug report" }
        return String(cleaned.prefix(80))
    }

    static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "’", with: "'")
    }

    static func jsonEscape(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
    }


    enum CheckName: String, Sendable, Equatable {
        case uiResponsive, dataIntact, noNewError, hangQuiet
        case journalIndex, streakHistory, lessonsVersion, healthTimestamps
    }

    struct Check: Equatable, Sendable {
        var name: CheckName
        var passed: Bool
        var detail: String
    }

    enum Outcome: String, Sendable, Equatable {
        case fixed, unresolved
    }

    struct Verification: Equatable, Sendable {
        var checks: [Check]
        var outcome: Outcome
        var passedCount: Int { checks.filter(\.passed).count }
        var labels: [String] { checks.map { "\($0.name.rawValue):\($0.passed ? "pass" : "fail")" } }
    }

    /// A mitigation is "fixed" only when at least `minimum` independent checks agree and none disagree.
    static func verifyMitigation(
        uiResponsive: Bool,
        dataIntact: Bool,
        noNewError: Bool,
        hangQuiet: Bool,
        minimumAgreeing: Int = 2
    ) -> Verification {
        let checks = [
            Check(name: .uiResponsive, passed: uiResponsive, detail: uiResponsive ? "UI responsive" : "UI unresponsive"),
            Check(name: .dataIntact, passed: dataIntact, detail: dataIntact ? "checksum matches" : "checksum mismatch"),
            Check(name: .noNewError, passed: noNewError, detail: noNewError ? "no new error" : "new error within window"),
            Check(name: .hangQuiet, passed: hangQuiet, detail: hangQuiet ? "hang watchdog quiet" : "hang watchdog fired"),
        ]
        return decide(checks, minimumAgreeing: minimumAgreeing)
    }

    static func decide(_ checks: [Check], minimumAgreeing: Int = 2) -> Verification {
        let passed = checks.filter(\.passed)
        let failed = checks.filter { !$0.passed }
        let ok = failed.isEmpty && passed.count >= minimumAgreeing
        return Verification(checks: checks, outcome: ok ? .fixed : .unresolved)
    }

    struct AuditSnapshot: Equatable, Sendable {
        var journalCount: Int
        var journalIndexCount: Int
        var streak: Int
        var sessionHistoryDays: Int
        var lessonsCount: Int
        var lessonsVersion: Int
        var expectedLessonsVersion: Int
        var healthTimestamp: Date?
        var now: Date
    }

    /// Cross-signal consistency. Safe repairs never delete user content.
    static func audit(_ snap: AuditSnapshot) -> (checks: [Check], repairs: [String]) {
        var checks: [Check] = []
        var repairs: [String] = []
        let journalOK = snap.journalCount == snap.journalIndexCount
        checks.append(Check(name: .journalIndex, passed: journalOK, detail: "journal \(snap.journalCount) vs index \(snap.journalIndexCount)"))
        if !journalOK { repairs.append("rebuild journal index from entries") }
        let streakOK = snap.streak <= snap.sessionHistoryDays && (snap.sessionHistoryDays == 0 ? snap.streak == 0 : true)
        checks.append(Check(name: .streakHistory, passed: streakOK, detail: "streak \(snap.streak) vs history \(snap.sessionHistoryDays)"))
        if !streakOK { repairs.append("recompute streak from session history") }
        let lessonsOK = snap.lessonsVersion == snap.expectedLessonsVersion
        checks.append(Check(name: .lessonsVersion, passed: lessonsOK, detail: "lessons v\(snap.lessonsVersion) expected v\(snap.expectedLessonsVersion)"))
        if !lessonsOK { repairs.append("rewrite lessons store version metadata") }
        var healthOK = true
        var healthDetail = "no health timestamp"
        if let ts = snap.healthTimestamp {
            let skew = ts.timeIntervalSince(snap.now)
            healthOK = skew <= 5 * 60 && skew >= -30 * 24 * 3_600
            healthDetail = healthOK ? "health timestamp in range" : "health timestamp out of range"
            if !healthOK { repairs.append("ignore out-of-range health timestamp") }
        }
        checks.append(Check(name: .healthTimestamps, passed: healthOK, detail: healthDetail))
        return (checks, repairs)
    }
}
