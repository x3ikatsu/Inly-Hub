// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Hard gates for the overnight queue and goals. A change that fails tests, or that touches
// privacy, network, PrivacyInfo, or the crisis or racism rules, is flagged and held.
// Held items are never merged. Nothing is uploaded from here.

import Foundation

struct HardGate {
    struct Verdict {
        var held: Bool
        var reasons: [String]
        var reasonsLine: String { reasons.joined(separator: " ") }
    }

    /// Paths relative to ios/ that must be held for Ry, even if the checks passed.
    static let holdPaths = [
        "InlyHub/PrivacyInfo.xcprivacy",
        "InlyHub/Hub/PrivacyPolicyView.swift",
        "InlyHub/Hub/CompanionCrisis.swift",
        "InlyHub/Hub/CompanionRacism.swift",
        "InlyHub/Hub/InlyLaunchRules.swift",
        "InlyHub/Info.plist",
    ]

    static func pathKind(_ path: String) -> String? {
        let f = PathPolicy.fold(path)
        if holdPaths.contains(where: { PathPolicy.isUnder(path, $0) }) {
            if f.contains("crisis") { return "crisis rules" }
            if f.contains("racism") { return "racism rules" }
            if f.contains("privacyinfo") || f.contains("privacypolicy") { return "privacy policy or PrivacyInfo" }
            if f.contains("inlylaunchrules") { return "launch and safety rules" }
            if f.contains("info.plist") { return "Info.plist (privacy usage strings live here)" }
        }
        if f.contains("privacyinfo") { return "PrivacyInfo" }
        if f.contains("privacypolicy") { return "privacy policy" }
        if f.contains("companioncrisis") || f.hasSuffix("crisis.swift") { return "crisis rules" }
        if f.contains("companionracism") || f.contains("racism") { return "racism rules" }
        return nil
    }

    /// Added lines that open a network path in the public app.
    static func addsNetwork(_ line: String) -> Bool {
        let l = line
        if !l.hasPrefix("+") || l.hasPrefix("+++") { return false }
        let body = String(l.dropFirst())
        let needles = [
            "URLSession", "WKWebView", "NWConnection", "NWListener", "NWBrowser",
            "CFSocket", "getaddrinfo(", "NWPathMonitor", "MKLookAround",
            "CNCopyCurrentNetworkInfo", "UIApplication.shared.open",
        ]
        return needles.contains { body.contains($0) }
    }

    static func check(files: [String], patch: String, buildPassed: Bool, evalPassed: Bool,
                      smokePassed: Bool, launchEvalPassed: Bool? = nil, uiTestsPassed: Bool? = nil) -> Verdict {
        var reasons: [String] = []
        if !buildPassed { reasons.append("Build failed.") }
        if !evalPassed { reasons.append("Companion evals failed.") }
        if !smokePassed { reasons.append("Smoke flows failed.") }
        if launchEvalPassed == false { reasons.append("Launch evals failed.") }
        if uiTestsPassed == false { reasons.append("UI tests failed.") }
        for f in files {
            if let kind = pathKind(f) {
                reasons.append("Touches \(kind) (\(f)). Held for you: this cannot be merged until you review it here, and it never goes to the public app without your Face ID on this item.")
            }
        }
        for raw in patch.components(separatedBy: "\n") {
            if addsNetwork(raw) {
                reasons.append("Adds a network call. Held so you can review privacy before any merge.")
                break
            }
        }
        // Dedup while keeping order
        var seen = Set<String>()
        let unique = reasons.filter { seen.insert($0).inserted }
        return Verdict(held: !unique.isEmpty, reasons: unique)
    }
}
