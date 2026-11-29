// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// The Calm whisper script: which quiet line Inly SI says on which breath. Pure Foundation,
// so Tools/CompanionEval checks it. Audio lives in CalmWhisper.swift. The words match the
// bundled tiny-voca F2 clips (InlyHub/CalmVoice, made by Tools/CalmVoice/gen.py).

import Foundation

/// When Inly SI whispers, and what. Pure, so the evals can check it.
nonisolated enum CalmWhisperScript {
    #if INLY_ADMIN
    static let openLine = "Hey, I'm here. Just breathe with me."
    #else
    static let openLine = "Hey. Breathe in, slow."
    #endif

    static let lines: [String: String] = [
        "open": openLine,
        "in1": "Okay, breathe in, slow.",
        "in2": "In through your nose.",
        "in3": "Let the air fill you up.",
        "hold1": "And hold it, softly.",
        "hold2": "Just a second.",
        "out1": "And let it go.",
        "out2": "Out, nice and slow.",
        "out3": "Let your shoulders drop.",
        "rain": "Just listen to the rain.",
        "nofix": "Nothing to fix right now.",
        "fine": "You're doing so good.",
        "thunder": "Let the thunder roll by.",
        "close": "Okay, that's it. Come back whenever.",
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

