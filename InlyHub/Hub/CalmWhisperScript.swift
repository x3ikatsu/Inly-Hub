// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// The Calm whisper script: which quiet line Inly SI says on which breath. Pure Foundation,
// so Tools/CompanionEval checks it. Audio lives in CalmWhisper.swift. The words match the
// bundled tiny-voca F2 clips (InlyHub/CalmVoice, made by Tools/CalmVoice/gen.py).

import Foundation

/// When Inly SI whispers, and what. Pure, so the evals can check it.
nonisolated enum CalmWhisperScript {
    static let lines: [String: String] = [
        "open": "I'm here. Just breathe with me.",
        "in1": "Breathe in, slowly.",
        "in2": "In, through the nose.",
        "in3": "Let the air come in.",
        "hold1": "Hold it, softly.",
        "hold2": "Just a moment.",
        "out1": "And let it go.",
        "out2": "Out, slow and long.",
        "out3": "Let your shoulders drop.",
        "rain": "Listen to the rain.",
        "nofix": "Nothing to fix right now.",
        "fine": "You're doing fine.",
        "thunder": "Let the thunder pass.",
        "close": "That's the end. Come back whenever you like.",
    ]

    enum Step: Sendable { case inhale, hold, exhale }

    /// The line for this phase of breath `cycle` (0-based), or nil for quiet.
    /// Guided at first, then sparser, with a presence line now and then.
    static func lineID(step: Step, cycle: Int, isLast: Bool) -> String? {
        if isLast { return "close" }
        switch step {
        case .inhale:
            if cycle == 0 { return "open" }
            return cycle < 3 || cycle % 2 == 0 ? ["in1", "in2", "in3"][cycle % 3] : nil
        case .hold:
            let presence = [4: "rain", 7: "nofix", 10: "fine", 13: "thunder"]
            if let p = presence[cycle] { return p }
            if cycle > 13, cycle % 6 == 1 { return ["rain", "nofix", "fine", "thunder"][(cycle / 6) % 4] }
            return cycle == 1 ? "hold1" : (cycle == 2 ? "hold2" : nil)
        case .exhale:
            return cycle < 3 || cycle % 2 == 1 ? ["out1", "out2", "out3"][cycle % 3] : nil
        }
    }
}

