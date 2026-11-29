// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// On-device philosophical poems for low or "a little off" turns. Never used on a crisis turn.

import Foundation

enum MoodPoem: Sendable {
    static let marker = "[[inly:poem]]"
    static let themes = [
        "impermanence", "presence", "desire", "the mind",
        "time", "breath", "night", "water",
        "stone", "silence", "the path", "light",
    ]

    /// Stable djb2. Do not use String.hashValue; it is not stable across launches.
    static func stamp(_ string: String) -> UInt64 {
        var hash: UInt64 = 5381
        for byte in string.utf8 {
            hash = hash &* 33 &+ UInt64(byte)
        }
        return hash
    }

    static func theme(for seed: UInt64) -> String {
        themes[Int(seed % UInt64(themes.count))]
    }

    /// Low mood or "a little off" in the message, recent journal, or State of Mind valence.
    /// Crisis turns never qualify. Neutral and happy messages never qualify.
    static func shouldOffer(message: String, journal: [String] = [], valence: Double? = nil) -> Bool {
        if CrisisDetector.match(message) != nil { return false }
        let text = CrisisDetector.normalize(message)
        if isHappy(text) { return false }
        if isDown(text) { return true }
        if journal.contains(where: { isDown(CrisisDetector.normalize($0)) && CrisisDetector.match($0) == nil }) {
            return true
        }
        if let valence, valence <= -0.25 { return true }
        return false
    }

    static func attach(to reply: String, poem: String) -> String {
        let body = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        let verse = poem.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !verse.isEmpty else { return body }
        return body + "\n\n" + marker + "\n" + verse
    }

    static func split(_ text: String) -> (body: String, poem: String?) {
        guard let range = text.range(of: marker) else {
            return (text, nil)
        }
        let body = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let poem = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return (body, poem.isEmpty ? nil : poem)
    }

    /// Prefer a backend poem when it is valid and new; otherwise compose locally.
    static func take(preferred: String?, seed: UInt64, avoiding: [String]) -> String {
        if let preferred, let cleaned = validated(preferred), !isRepeat(cleaned, of: avoiding) {
            return cleaned
        }
        return compose(seed: seed, avoiding: avoiding)
    }

    static func compose(seed: UInt64, avoiding: [String] = []) -> String {
        var salt = seed
        for _ in 0..<48 {
            let poem = render(seed: salt)
            if !isRepeat(poem, of: avoiding) { return poem }
            salt = salt &+ 0x9E3779B97F4A7C15
        }
        return render(seed: seed &+ 1)
    }

    static func isRepeat(_ poem: String, of previous: [String]) -> Bool {
        let key = normalize(poem)
        return previous.contains { normalize($0) == key }
    }

    static func validated(_ raw: String) -> String? {
        let lines = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard (4...8).contains(lines.count) else { return nil }
        guard lines.allSatisfy({ $0.count <= 80 && !$0.contains(marker) }) else { return nil }
        let joined = lines.joined(separator: "\n")
        let lower = joined.lowercased()
        let sweet = ["you've got this", "you got this", "it will be okay", "it will be ok", "you are enough", "you're enough", "brighter tomorrow", "love yourself"]
        if sweet.contains(where: { lower.contains($0) }) { return nil }
        return joined
    }

    static func normalize(_ poem: String) -> String {
        poem.lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    // MARK: Cues

    private static func isDown(_ text: String) -> Bool {
        if text.isEmpty { return false }
        let cues = [
            "a little off", "little off", "feel off", "feeling off", "i feel off",
            "not myself", "not quite myself", "out of it", "off today", "off lately",
            "feeling down", "feel down", "i'm down", "im down", "been down",
            "feeling low", "feel low", "i'm low", "im low", "been low",
            "i'm sad", "im sad", "i am sad", "feeling sad", "feel sad",
            "i feel empty", "feeling empty", "feel empty", "felt empty", "i felt empty",
            "feel numb", "feeling numb", "i feel numb", "felt numb",
            "feel heavy", "feeling heavy", "felt heavy", "a heavy day", "heavy today", "was heavy", "felt heavy",
            "felt down", "felt low", "felt sad", "felt off", "felt lost", "felt alone",
            "feel hollow", "feeling hollow", "feel blue", "feeling blue",
            "not okay", "not ok", "not alright", "not all right",
            "hard day", "rough day", "tough day", "long day and", "been a rough",
            "i'm tired of", "im tired of", "worn out", "worn down", "drained",
            "i feel lost", "feeling lost", "feel alone", "feeling alone", "lonely",
            "i miss ", "i'm hurting", "im hurting", "it hurts",
            "nothing feels", "don't feel like myself", "dont feel like myself",
            "can't shake", "cant shake", "under a cloud", "in a fog", "in a haze",
            "stressed", "stress", "overwhelmed", "overwhelm", "too much in my head",
            "head won't stop", "head wont stop", "anxious", "anxiety", "worried",
            "can't sleep", "cant sleep", "cannot sleep", "exhausted",
            "i'm struggling", "im struggling", "having a hard time", "having a tough time",
            "feel off-kilter", "feel off kilter", "a bit off", "kinda off", "kind of off",
            "not doing well", "not doing great", "been better",
        ]
        return cues.contains(where: { text.contains($0) })
    }

    private static func isHappy(_ text: String) -> Bool {
        let cues = [
            "i feel great", "i feel good", "i feel amazing", "i feel happy",
            "i'm happy", "im happy", "i am happy", "feeling great", "feeling good",
            "feeling better", "i feel better", "i'm better", "im better",
            "i'm excited", "im excited", "grateful", "i'm glad", "im glad",
            "good news", "this is great", "this is good", "made my day",
            "feeling fine", "i feel fine", "i'm fine", "im fine",
            "all good", "doing well", "doing great", "feeling well",
        ]
        return cues.contains(where: { text.contains($0) })
    }

    // MARK: Local composer

    private static func render(seed: UInt64) -> String {
        var rng = SplitMix64(state: seed == 0 ? 1 : seed)
        let theme = themes[Int(rng.next() % UInt64(themes.count))]
        let family = Int(rng.next() % 8)
        let bank = Bank.forTheme(theme)
        let lines: [String]
        switch family {
        case 0: lines = fourStill(&rng, bank)
        case 1: lines = fourTurn(&rng, bank)
        case 2: lines = fiveWalk(&rng, bank)
        case 3: lines = fiveHinge(&rng, bank)
        case 4: lines = sixTwoStanza(&rng, bank)
        case 5: lines = sixList(&rng, bank)
        case 6: lines = sevenPath(&rng, bank)
        default: lines = eightNight(&rng, bank)
        }
        return lines.joined(separator: "\n")
    }

    private static func pick(_ rng: inout SplitMix64, _ items: [String]) -> String {
        items[Int(rng.next() % UInt64(items.count))]
    }

    /// Capitalize only the first character so images are not Title Cased.
    private static func cap(_ string: String) -> String {
        guard let first = string.first else { return string }
        return String(first).uppercased() + string.dropFirst()
    }

    private static func fourStill(_ rng: inout SplitMix64, _ b: Bank) -> [String] {
        [
            "The \(pick(&rng, b.noun)) \(pick(&rng, b.verbPresent)).",
            "It does not \(pick(&rng, b.verbInf)).",
            "\(cap(pick(&rng, b.image))).",
            pick(&rng, b.close),
        ]
    }

    private static func fourTurn(_ rng: inout SplitMix64, _ b: Bank) -> [String] {
        [
            "\(cap(pick(&rng, b.opening))) the \(pick(&rng, b.noun)).",
            "\(cap(pick(&rng, b.image))).",
            "Nothing in this \(pick(&rng, b.place)) \(pick(&rng, b.verbPresent)).",
            pick(&rng, b.close),
        ]
    }

    private static func fiveWalk(_ rng: inout SplitMix64, _ b: Bank) -> [String] {
        [
            "A \(pick(&rng, b.adj)) \(pick(&rng, b.noun)) \(pick(&rng, b.verbPresent)).",
            "You pass it without \(pick(&rng, b.gerund)).",
            "\(cap(pick(&rng, b.image))).",
            "The \(pick(&rng, b.noun2)) keeps its \(pick(&rng, b.quality)).",
            pick(&rng, b.close),
        ]
    }

    private static func fiveHinge(_ rng: inout SplitMix64, _ b: Bank) -> [String] {
        [
            cap(pick(&rng, b.opening)) + ".",
            "The \(pick(&rng, b.noun)) of \(pick(&rng, b.quality)) \(pick(&rng, b.verbPresent)).",
            "\(cap(pick(&rng, b.image))).",
            "Later, the \(pick(&rng, b.noun2)) is still \(pick(&rng, b.adj)).",
            pick(&rng, b.close),
        ]
    }

    private static func sixTwoStanza(_ rng: inout SplitMix64, _ b: Bank) -> [String] {
        [
            "There is a \(pick(&rng, b.noun)) in the \(pick(&rng, b.place)).",
            "It \(pick(&rng, b.verbPresent)) the way \(pick(&rng, b.simile)) does.",
            "\(cap(pick(&rng, b.image))).",
            "Desire \(pick(&rng, b.verbPresent2)).",
            "The mind \(pick(&rng, b.verbPresent)), unable to \(pick(&rng, b.verbInf2)).",
            pick(&rng, b.close),
        ]
    }

    private static func sixList(_ rng: inout SplitMix64, _ b: Bank) -> [String] {
        [
            "First, the \(pick(&rng, b.noun)).",
            "Then a \(pick(&rng, b.adj)) \(pick(&rng, b.quality)).",
            "\(cap(pick(&rng, b.image))).",
            "No one \(pick(&rng, b.verbPresent)) for this.",
            "The \(pick(&rng, b.place)) holds it anyway.",
            pick(&rng, b.close),
        ]
    }

    private static func sevenPath(_ rng: inout SplitMix64, _ b: Bank) -> [String] {
        [
            "Along the \(pick(&rng, b.place)) a \(pick(&rng, b.noun)) \(pick(&rng, b.verbPresent)).",
            "You almost \(pick(&rng, b.verbInf)) it.",
            "\(cap(pick(&rng, b.image))).",
            "Time \(pick(&rng, b.verbPresent2)) through the \(pick(&rng, b.noun2)).",
            "The mind wants \(pick(&rng, b.quality)).",
            "It is given a \(pick(&rng, b.adj)) \(pick(&rng, b.noun)) instead.",
            pick(&rng, b.close),
        ]
    }

    private static func eightNight(_ rng: inout SplitMix64, _ b: Bank) -> [String] {
        [
            "Night does not \(pick(&rng, b.verbInf)).",
            "A \(pick(&rng, b.noun)) \(pick(&rng, b.verbPresent)) in the \(pick(&rng, b.place)).",
            "\(cap(pick(&rng, b.image))).",
            "Breath \(pick(&rng, b.verbPresent2)) and then does not.",
            "What you wanted stays \(pick(&rng, b.adj)).",
            "The \(pick(&rng, b.noun2)) keeps its own \(pick(&rng, b.quality)).",
            "Nothing here is in a hurry.",
            pick(&rng, b.close),
        ]
    }

    struct Bank {
        var noun, noun2, adj, quality, place: [String]
        var verbPresent, verbPresent2, verbInf, verbInf2, gerund: [String]
        var image, opening, simile, close: [String]

        static func forTheme(_ theme: String) -> Bank {
            var bank = shared
            switch theme {
            case "impermanence":
                bank.noun += ["hour", "leaf", "tide", "ash", "season"]
                bank.image += ["the tide taking back its shine", "a name fading from wet sand", "smoke forgetting its fire"]
                bank.close += ["Nothing is asked to stay.", "The going is the fact."]
            case "presence":
                bank.noun += ["room", "chair", "window", "hand"]
                bank.image += ["dust in a still bar of light", "a cup left mid-table", "the unclosed door"]
                bank.close += ["This is the hour that is here.", "Stay with what does not announce itself."]
            case "desire":
                bank.noun += ["hunger", "pulse", "mouth", "want"]
                bank.image += ["a lamp left on in an empty hall", "the unopened letter", "fruit darkening on the sill"]
                bank.close += ["Want is older than the name for it.", "The wanting is not a mistake."]
            case "the mind":
                bank.noun += ["thought", "question", "mirror", "habit"]
                bank.image += ["a moth at a closed pane", "rooms behind rooms", "a thread pulled from a sleeve"]
                bank.close += ["The mind circles and calls it travel.", "Thinking is not the same as seeing."]
            case "time":
                bank.noun += ["clock", "year", "delay", "dusk"]
                bank.image += ["a shadow longer than its tree", "the same train, a later light", "a calendar with one corner bent"]
                bank.close += ["Time keeps a quieter inventory.", "Later is already arriving."]
            case "breath":
                bank.noun += ["breath", "rib", "pause", "lung"]
                bank.image += ["steam leaving a bowl", "a tide inside the chest", "air changing its mind"]
                bank.close += ["The next breath is not owed. It comes.", "In, then out. That is the whole argument."]
            case "night":
                bank.noun += ["star", "window", "owl", "roof"]
                bank.image += ["a street with one lit room", "the moon unpaid and exact", "shoes by the door, still"]
                bank.close += ["Night does the counting.", "Darkness is a kind of accuracy."]
            case "water":
                bank.noun += ["river", "well", "rain", "shore"]
                bank.image += ["a stone shining under the current", "rain rewriting the dust", "the river refusing a straight line"]
                bank.close += ["Water does not keep a ledger.", "The shore is a conversation, not a border."]
            case "stone":
                bank.noun += ["stone", "cliff", "weight", "grain"]
                bank.image += ["heat still held in the wall", "lichen writing slowly", "a rock that has no opinion"]
                bank.close += ["The stone is finished and unbothered.", "Weight is a form of attention."]
            case "silence":
                bank.noun += ["hush", "pause", "room", "gap"]
                bank.image += ["the second before a bell", "snow taking the edges off sound", "a held note that is not a note"]
                bank.close += ["Silence is not empty. It is exact.", "What is unsaid does the work."]
            case "the path":
                bank.noun += ["path", "gate", "step", "fork"]
                bank.image += ["a road that thins into grass", "two ways, both ordinary", "dust on the back of the hand"]
                bank.close += ["The path is only the next step, repeated.", "Arrival is a rumor the feet ignore."]
            default: // light
                bank.noun += ["lamp", "glint", "dawn", "flare"]
                bank.image += ["light finding the cut in a curtain", "a match briefly sure of itself", "noon on a bare table"]
                bank.close += ["Light does not explain itself.", "A little light is still a fact."]
            }
            return bank
        }

        static let shared = Bank(
            noun: ["hour", "shadow", "field", "door", "name", "thread", "bone", "wind"],
            noun2: ["evening", "window", "ground", "body", "distance", "edge", "silence"],
            adj: ["slow", "quiet", "bare", "thin", "old", "unlit", "small", "exact"],
            quality: ["weight", "warmth", "patience", "shape", "name", "coolness", "measure"],
            place: ["room", "field", "threshold", "street", "dark", "yard", "hallway"],
            verbPresent: ["waits", "holds", "leans", "lingers", "settles", "keeps", "thins"],
            verbPresent2: ["moves", "returns", "gathers", "loosens", "deepens", "passes"],
            verbInf: ["hurry", "explain", "finish", "settle", "claim", "keep", "name"],
            verbInf2: ["hold", "close", "own", "fix", "count", "stay"],
            gerund: ["naming it", "turning back", "asking why", "measuring it", "reaching"],
            image: [
                "a cup cooling on the table",
                "dust along the unswept sill",
                "the unmade bed in honest light",
                "a coat hanging from one hook",
            ],
            opening: ["consider", "notice", "leave", "let stand", "set down"],
            simile: ["weather", "water", "sleep", "dust", "a clock"],
            close: [
                "That is enough to know for now.",
                "No conclusion is required.",
                "The rest can wait in the unswept hall.",
                "It does not need a moral.",
                "Leave it where it is.",
            ]
        )
    }
}

struct SplitMix64: RandomNumberGenerator, Sendable {
    var state: UInt64

    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

enum MoodPoemLog {
    static let key = InlySettingsKey.recentPoems.rawValue
    static let cap = 32

    static func recent() -> [String] {
        #if INLY_EVAL
        UserDefaults.standard.stringArray(forKey: key) ?? []
        #else
        InlyProtectedPrefs.stringArray(forKey: key) ?? UserDefaults.standard.stringArray(forKey: key) ?? []
        #endif
    }

    static func remember(_ poem: String) {
        var items = recent()
        items.append(poem)
        if items.count > cap { items.removeFirst(items.count - cap) }
        #if INLY_EVAL
        UserDefaults.standard.set(items, forKey: key)
        #else
        InlyProtectedPrefs.setStringArray(items, forKey: key)
        #endif
    }
}
