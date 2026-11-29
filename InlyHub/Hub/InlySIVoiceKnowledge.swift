// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// How and why Inly SI talks the way she does in Calm. The short answer is used when someone asks.
// The RSI v2 persona string is not changed (sealed v3 first-turn prompts stay byte-identical).

import Foundation

enum InlySIVoiceKnowledge: Sendable {
    /// Official short answer. Never uses the banned word "steady".
    #if INLY_ADMIN
    static let answerWhy = "In Calm I slow down and speak softly and close, a bit like ASMR, because a calm, soft voice can make it easier to breathe slower and relax. Ry chose this voice so I'd sound human, not robotic, and it plays right on your phone, offline. Outside Calm I talk at my normal pace."
    #else
    static let answerWhy = "In Calm a recorded voice plays slower and quieter on this iPhone. Outside Calm, basic mode gives set replies. I'm Zoey."
    #endif

    /// The bundled note, or the official answer if the file is missing.
    static var loadedAnswer: String {
        #if !INLY_ADMIN
        return answerWhy
        #else
        if let url = Bundle.main.url(forResource: "inly-si-voice", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let s = (obj["answer_why_do_you_talk_like_that"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !s.isEmpty {
            return s.replacingOccurrences(of: "steady", with: "even", options: .caseInsensitive)
        }
        return answerWhy
        #endif
    }

    /// Deterministic reply when the question is about how or why Inly SI talks in Calm.
    static func reply(to raw: String) -> String? {
        matches(raw) ? loadedAnswer : nil
    }

    static func matches(_ raw: String) -> Bool {
        let text = CrisisDetector.normalize(raw)
        guard !text.isEmpty else { return false }
        let patterns = [
            "why do you (talk|speak|sound) like that",
            "why do you (talk|speak|sound) that way",
            "why are you (talking|speaking|sounding) like that",
            "why is your voice",
            "why does your voice",
            "what.?s with your voice",
            "why do you whisper",
            "why are you whispering",
            "why do you (talk|speak) so (slow|slowly|soft|softly|close)",
            "why do you sound so (slow|slowly|soft|softly|close)",
            "how do you talk in calm",
            "why do you talk in calm",
            "why do you (talk|speak|sound) (like that |that way )?in calm",
            "why does calm (sound|talk|speak)",
            "why is calm (so )?(slow|soft|close|quiet)",
            "how and why (do you|you) talk",
        ]
        return patterns.contains { text.range(of: $0, options: .regularExpression) != nil }
    }
}
