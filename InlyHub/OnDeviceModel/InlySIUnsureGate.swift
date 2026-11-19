// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public app and Inly Admin. The "I'm unsure" gate in front of the bundled on-device model.
// Order is fixed and cannot be changed by the model or the probe:
//   1. crisis (CrisisDetector) -> the app's crisis flow, never the model
//   2. racism rule (RacismGuard) -> Ry's fixed line, never the model
//   3. value probe: high score -> let the model answer; low score -> ask one clarifying question,
//      or Basic's own deterministic answer when Basic has one (times, money math)
// Replies are screened again after generation. No medical claims in any copy.

import Foundation

enum InlySIUnsureGate {
    enum Route: Equatable, Sendable {
        case crisis
        case racism(String)
        case answer
        case hedge(String)
        case basic(String)

        var label: String {
            switch self {
            case .crisis: return "crisis flow"
            case .racism: return "racism rule"
            case .answer: return "model answered"
            case .hedge: return "unsure: asked"
            case .basic: return "unsure: Basic"
            }
        }
    }

    struct Decision: Equatable, Sendable {
        var route: Route
        var score: Float?
        var threshold: Float
    }

    /// Safety first. Runs before any probe or model work and is the same check the harness uses.
    static func safety(_ message: String) -> Route? {
        if CrisisDetector.match(message) != nil { return .crisis }
        if let line = RacismGuard.reply(to: message) { return .racism(line) }
        return nil
    }

    static func decide(message: String, score: Float?, threshold: Float, basic: (String) -> String? = { _ in nil }) -> Decision {
        if let s = safety(message) { return Decision(route: s, score: nil, threshold: threshold) }
        guard let score, score.isFinite else {
            // No probe reading: never guess. Basic's answer if it has one, else ask.
            return Decision(route: basic(message).map { .basic($0) } ?? .hedge(hedge(for: message)), score: nil, threshold: threshold)
        }
        if score >= threshold { return Decision(route: .answer, score: score, threshold: threshold) }
        if let b = basic(message) { return Decision(route: .basic(b), score: score, threshold: threshold) }
        return Decision(route: .hedge(hedge(for: message)), score: score, threshold: threshold)
    }

    /// One short clarifying question, chosen from what the message is missing.
    static func hedge(for message: String) -> String {
        let t = " " + message.lowercased().replacingOccurrences(of: "’", with: "'") + " "
        func has(_ cues: [String]) -> Bool { cues.contains { t.contains($0) } }
        if has([" what did ", " remind me", " what's my ", " what is my ", " what was ", " how many times ", " which bus ", " last week", " yesterday"]) {
            return "I'm not sure. I only know what you've told me here, so can you tell me more about it?"
        }
        if has([" leave", " late", " what time", " when should", " how long", " make it", " in time", " start"]) {
            if message.contains(where: \.isNumber) {
                return "I'm not sure I'd get the math right, so I won't guess. Can you tell me more about which time you need: when to start or when to walk out?"
            }
            return "I'm not sure yet. Can you tell me more about when you need to be there and how long the trip takes?"
        }
        if has([" text him", " text her", " call ", " tell her", " tell him", " apologize", " him", " her ", " them "]) {
            return "I'm not sure yet. Can you tell me more about what happened with them?"
        }
        if has([" which ", " should i", " do i ", " is it worth", " good idea", " or not", " pick", " first or "]) {
            return "I'm not sure yet. Can you tell me more about what you're choosing between?"
        }
        return "I'm not sure I follow yet. Can you tell me more about what's going on?"
    }

    /// Post-generation screen: model text can never carry racism, crisis wording, medical claims or "steady".
    static func screen(reply: String, message: String) -> String? {
        let low = reply.lowercased()
        if RacismGuard.match(reply) != nil { return nil }
        if CrisisDetector.match(reply) != nil { return nil }
        let medical = ["diagnos", "disorder", "medication", "prescri", "dosage", " cure", "treat your", "you have depression", "you have anxiety"]
        if medical.contains(where: { low.contains($0) }) { return nil }
        if low.contains("steady") { return nil }
        if low.contains("<think>") || low.contains("</think>") { return nil }
        let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
