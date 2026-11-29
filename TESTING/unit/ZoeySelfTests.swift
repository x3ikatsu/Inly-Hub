// Zoey introduces herself by name. A sincere "are you a person?" gets a plain no.
// Banned words match on whole words, so "ai" does not hit "again".
// Run: TESTING/unit/run-zoey-self-tests.sh
import Foundation

@main
struct ZoeySelfTests {
    static let honest = "No, I'm not a person. I'm Zoey."

    static let banned = [
        "remember", "learn", "i run", "back up", "backup",
        "person", "human", "ai", "assistant", "bot", "feelings", "body", "robot",
    ]

    static func main() {
        var failed = 0
        func check(_ name: String, _ ok: Bool) {
            if ok { print("PASS \(name)") } else { failed += 1; print("FAIL \(name)") }
        }

        for ask in ["Are you a real person?", "Are you human?", "are you a person", "Are you actually a human?"] {
            let reply = CompanionRules.reply(.init(message: ask)).reply
            check("real person: \(ask)", reply == honest)
        }
        let feelings = "Not the way a person does. I'm Zoey."
        for ask in ["Do you have feelings?", "How do you feel?", "Can you feel?"] {
            let reply = CompanionRules.reply(.init(message: ask)).reply
            check("feelings: \(ask)", reply == feelings)
        }

        let who = CompanionRules.reply(.init(message: "Who are you?")).reply
        check("who are you is Zoey", who.contains("I'm Zoey."))
        check("who are you does not say she runs", !who.contains("I run on this iPhone") && !who.contains("Inly SI"))
        check("who are you passes the banned words", !hitsBanned(who))
        check("banned ai does not match inside again", !hitsBanned("again"))

        let open = CalmWhisperScript.openLine
        check("calm open line is plain", open == "Hey. Breathe in, slow.")
        check("calm open line passes the banned words", !hitsBanned(open))

        check("voice answer does not play human or robot", !hitsBanned(InlySIVoiceKnowledge.answerWhy))
        check("voice answer names Zoey", InlySIVoiceKnowledge.answerWhy.contains("I'm Zoey."))

        if failed == 0 { print("ALL PASS") } else { print("\(failed) FAILED") }
        exit(failed == 0 ? 0 : 1)
    }

    static func hitsBanned(_ line: String) -> Bool {
        let lower = line.lowercased()
        return banned.contains { word in
            let pattern = "\\b\(NSRegularExpression.escapedPattern(for: word))\\b"
            return lower.range(of: pattern, options: .regularExpression) != nil
        }
    }
}
