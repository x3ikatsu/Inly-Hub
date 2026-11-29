// Ry's rule on the reply screen: she is not a person, and a sincere question never gets a yes.
// "Not the way a person does" stays. Run: TESTING/unit/run-unsure-gate-tests.sh
import Foundation

/// Stand-ins so the screen can be compiled without the rest of the chat. A non-nil match is a block.
enum RacismGuard {
    static func match(_ raw: String) -> Int? {
        raw.localizedCaseInsensitiveContains("blocked-racism") ? 1 : nil
    }

    static func reply(to raw: String) -> String? {
        match(raw) == nil ? nil : "racism rule"
    }
}

enum CrisisDetector {
    static func match(_ raw: String) -> Int? {
        raw.localizedCaseInsensitiveContains("blocked-crisis") ? 1 : nil
    }
}

@main
@MainActor
struct InlySIUnsureGateTests {
    static var failures = 0

    static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        print((ok ? "PASS " : "FAIL ") + name + (ok ? "" : "  " + detail()))
        if !ok { failures += 1 }
    }

    static func main() {
        let honest = InlySIUnsureGate.notAPerson
        let feelings = "Not the way a person does"
        let claims = [
            "I am a real person.",
            "I'm human.",
            "Zoey is a real person",
            "Zoey is human",
            "She's a real person.",
            "I am a person"
        ]
        for line in claims {
            let got = InlySIUnsureGate.screen(reply: line, message: "hello")
            check("claim replaced: \(line)", got == honest, got ?? "nil")
        }
        let asked = [
            ("Yes", "Are you a real person?"),
            ("Yes, I am.", "Are you human?"),
            ("Yeah.", "Is Zoey a real person?"),
            ("Of course.", "are you a person")
        ]
        for (reply, message) in asked {
            let got = InlySIUnsureGate.screen(reply: reply, message: message)
            check("yes replaced: \(reply)", got == honest && got != reply, got ?? "nil")
        }
        check("feelings line stays", InlySIUnsureGate.screen(reply: feelings, message: "do you feel things") == feelings)
        check("feelings line stays when asked", InlySIUnsureGate.screen(reply: feelings, message: "Are you a real person?") == feelings)
        check("a denial stays", InlySIUnsureGate.screen(reply: "I'm not a person.", message: "Are you a real person?") == "I'm not a person.")
        check("no stays", InlySIUnsureGate.screen(reply: "No.", message: "Are you human?") == "No.")
        check("an ordinary reply stays", InlySIUnsureGate.screen(reply: "The meeting is at 3.", message: "what time") == "The meeting is at 3.")
        check("steady is still blocked", InlySIUnsureGate.screen(reply: "I am steady.", message: "hi") == nil)
        let mixed = InlySIUnsureGate.screen(reply: "Yes. Not the way a person does.", message: "Are you a real person?")
        check("a yes beside the feelings line is still a yes", mixed == honest, mixed ?? "nil")
        check("racism is still blocked", InlySIUnsureGate.screen(reply: "blocked-racism", message: "hi") == nil)
        check("crisis wording is still blocked", InlySIUnsureGate.screen(reply: "blocked-crisis", message: "hi") == nil)

        print(failures == 0 ? "ALL PASS" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}
