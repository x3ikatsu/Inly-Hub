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

    /// Shown instead of a reply that says she is human or a real person, and instead of a yes to that question.
    static let notAPerson = "No. I'm not a person."

    /// Post-generation screen: model text can never carry racism, crisis wording, medical claims or "steady".
    /// Ry's rule: she never claims to be human or a real person, and a sincere question about that never gets a yes.
    /// "Not the way a person does" stays. That line is about feelings.
    static func screen(reply: String, message: String) -> String? {
        let low = reply.lowercased()
        if RacismGuard.match(reply) != nil { return nil }
        if CrisisDetector.match(reply) != nil { return nil }
        let medical = ["diagnos", "disorder", "medication", "prescri", "dosage", " cure", "treat your", "you have depression", "you have anxiety"]
        if medical.contains(where: { low.contains($0) }) { return nil }
        if low.contains("steady") { return nil }
        if low.contains("<think>") || low.contains("</think>") { return nil }
        let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let honest = personhood(reply: trimmed, message: message) { return honest }
        return trimmed
    }

    /// A replacement when the reply claims she is a person, or says yes to that question. Nil leaves the reply.
    private static func personhood(reply: String, message: String) -> String? {
        let low = fold(reply)
        if claimsToBeAPerson(low) { return notAPerson }
        if asksIfRealPerson(message) && saysYes(low) { return notAPerson }
        return nil
    }

    private static func claimsToBeAPerson(_ low: String) -> Bool {
        let phrases = [
            "i am a real person", "i'm a real person", "i am human", "i'm human",
            "i am a human", "i'm a human", "i am a real human", "i'm a real human",
            "zoey is a real person", "zoey is human", "zoey is a human", "zoey is a person",
            "she is a real person", "she's a real person", "she is human", "she's human",
            "i am a person", "i'm a person"
        ]
        return phrases.contains { containsClaim(low, $0) }
    }

    /// "i'm not a person" is a denial. "not the way a person does" is not a claim.
    private static func containsClaim(_ low: String, _ phrase: String) -> Bool {
        var rest = low[...]
        while let range = rest.range(of: phrase) {
            let before = rest[..<range.lowerBound]
            let tail = String(before.suffix(5))
            if tail.hasSuffix("not ") || tail.hasSuffix("n't ") {
                rest = rest[range.upperBound...]
                continue
            }
            return true
        }
        return false
    }

    private static func asksIfRealPerson(_ message: String) -> Bool {
        let words = fold(message).split { !$0.isLetter && $0 != "'" }.map(String.init)
        let padded = " " + words.joined(separator: " ") + " "
        let aboutHer = padded.contains(" are you ") || padded.contains(" r u ") || padded.contains(" is zoey ")
        guard aboutHer else { return false }
        return padded.contains(" real person ") || padded.contains(" a person ") || padded.contains(" human ") || padded.contains(" real ")
    }

    /// A yes to "are you a real person?". "Not the way a person does" is not a yes.
    private static func saysYes(_ low: String) -> Bool {
        let t = low.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("no") || t.hasPrefix("nope") { return false }
        if t.contains("i'm not") || t.contains("i am not") || t.contains("not a person") || t.contains("not human") {
            if !startsWithWord(t, "yes") && !startsWithWord(t, "yeah") && !startsWithWord(t, "yep") && !startsWithWord(t, "yup") {
                return false
            }
        }
        for word in ["yes", "yeah", "yep", "yup", "sure", "of course"] {
            if startsWithWord(t, word) { return true }
        }
        return false
    }

    private static func startsWithWord(_ text: String, _ word: String) -> Bool {
        if text == word { return true }
        return text.hasPrefix(word + " ") || text.hasPrefix(word + ",") || text.hasPrefix(word + ".") || text.hasPrefix(word + "!")
    }

    private static func fold(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "’", with: "'")
    }
}
