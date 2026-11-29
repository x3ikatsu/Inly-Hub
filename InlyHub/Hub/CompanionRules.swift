// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Weights-free, on-device companion replies. Pattern only (regex, intents, templates). No network.

import Foundation

enum CompanionRules: Sendable {
    struct Turn: Sendable, Equatable {
        var fromUser: Bool
        var text: String
    }

    struct Input: Sendable, Equatable {
        var message: String
        var name: String = ""
        var recent: [Turn] = []
        var health: String = ""
        var journal: [String] = []
        /// Clock for practical answers. nil means now (evals pass a fixed time).
        var now: Date? = nil
    }

    enum Intent: String, Sendable, Equatable {
        case greeting, howAreYou, identity, naming, thanks, smallTalk, bugReport, calmVoice
        case mood, stress, anxiety, sleep, anger
        case breathe, journalPrompt, journalSave, health, bloodbook
        case about, practical, fallback
    }

    struct Output: Sendable, Equatable {
        var intent: Intent
        var reply: String
        var toolHints: [String]
    }

    /// Stable djb2. Do not use String.hashValue; it is not stable across launches.
    static func stamp(_ string: String) -> UInt64 {
        var hash: UInt64 = 5381
        for byte in string.utf8 {
            hash = hash &* 33 &+ UInt64(byte)
        }
        return hash
    }

    static func reply(_ input: Input) -> Output {
        let message = input.message.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = cleanName(input.name)
        let health = usableHealth(input.health)
        let intent = classify(message, recent: input.recent)
        let avoid = lastInlyOpening(input.recent)
        let seed = intent.rawValue + "|" + CrisisDetector.normalize(message) + "|" + avoid
        var text = render(intent: intent, message: message, name: name, health: health, seed: seed, avoid: avoid, recent: input.recent, now: input.now ?? Date())
        if intent == .greeting || intent == .health, !health.isEmpty, !text.contains(health) {
            text = text + " Apple Health on this iPhone shows " + health + "."
        }
        text = String(text.prefix(ReplyChecks.maxChars)).trimmingCharacters(in: .whitespacesAndNewlines)
        let planned: [String]
        if CrisisDetector.match(message) != nil {
            planned = []
        } else if let line = RacismGuard.reply(to: message) {
            // Ry's rule: never condone racism (no tools, no play-along). Checked before practical answers.
            text = line
            planned = []
        } else if intent == .practical {
            planned = []
        } else {
            planned = CompanionToolPolicy.plan(
                message: message,
                state: CompanionHarnessState(),
                policy: ToolPolicy(healthAvailable: true, healthConnected: !health.isEmpty, canWriteStateOfMind: false)
            ).map(\.name.rawValue)
        }
        return Output(intent: intent, reply: text, toolHints: planned)
    }

    static func classify(_ raw: String, recent: [Turn]) -> Intent {
        let text = CrisisDetector.normalize(raw)
        if CompanionToolPolicy.looksLikeSaveJournal(text, original: raw) != nil { return .journalSave }
        if CompanionToolPolicy.looksLikeOpenBloodbook(text) { return .bloodbook }
        // Everyday questions (leave-by, times, dates, conversions) get a straight answer,
        // unless the message also carries stress or distress, which is answered first.
        if CrisisDetector.match(raw) == nil, !hasDistress(text), CompanionPractical.matches(raw) { return .practical }
        if CompanionToolPolicy.looksLikeHealthQuestion(text) { return .health }
        if InlySIVoiceKnowledge.matches(raw) { return .calmVoice }
        if isAbout(text) { return .about }
        if isJournalPrompt(text) { return .journalPrompt }
        if isShortFollowUp(text), let last = recent.last(where: { !$0.fromUser }) {
            let prior = CrisisDetector.normalize(last.text)
            if prior.contains("journal") { return .journalPrompt }
            if prior.contains("breath") || prior.contains("in for four") || prior.contains("in four") { return .breathe }
        }
        if isBreatheAsk(text) { return .breathe }
        if isAnger(text) { return .anger }
        if isAnxiety(text) { return .anxiety }
        if isSleep(text) { return .sleep }
        if isStress(text) { return .stress }
        if isMood(text) { return .mood }
        if isBug(text) { return .bugReport }
        #if !INLY_ADMIN
        if isFeelings(text) { return .identity }
        #endif
        if isRealPerson(text) { return .identity }
        if isHowAreYou(text) { return .howAreYou }
        if isIdentity(text) { return .identity }
        if isNaming(text) { return .naming }
        if isThanks(text) { return .thanks }
        if isSmallTalk(text) { return .smallTalk }
        if isGreeting(text) { return .greeting }
        return .fallback
    }

    /// The breathing / Calm card is for stress or distress, never for neutral or practical questions.
    static func offersCalm(_ message: String) -> Bool {
        if CrisisDetector.match(message) != nil { return false }
        switch classify(message, recent: []) {
        case .stress, .anxiety, .sleep, .anger, .breathe: return true
        default: return false
        }
    }

    private static func hasDistress(_ text: String) -> Bool {
        isAnger(text) || isAnxiety(text) || isSleep(text) || isStress(text) || isBreatheAsk(text)
    }

    private static func isBreatheAsk(_ text: String) -> Bool {
        ["breathing exercise", "help me breathe", "breathe with me", "breathing session", "guide my breathing", "i need to breathe", "can we breathe"].contains(where: { text.contains($0) })
    }

    private static func render(intent: Intent, message: String, name: String, health: String, seed: String, avoid: String, recent: [Turn], now: Date) -> String {
        let practical = intent == .practical || [.stress, .anxiety, .anger].contains(intent) ? CompanionPractical.answer(message, now: now) : nil
        let body = renderLine(intent: intent, message: message, name: name, health: health, seed: seed, avoid: avoid, recent: recent)
        if intent == .practical { return practical ?? body }
        if let practical { return practical + " " + body }
        return body
    }

    private static func renderLine(intent: Intent, message: String, name: String, health: String, seed: String, avoid: String, recent: [Turn]) -> String {
        switch intent {
        case .practical:
            return ""
        case .greeting:
            #if INLY_ADMIN
            let named = [
                "Hello {name}.",
                "Hi {name}.",
                "I'm here, {name}.",
                "{name}. I'm here.",
            ]
            let unnamed = [
                "Hello.",
                "Hi.",
                "I'm here.",
                "What do you want to check in on.",
            ]
            #else
            let named = [
                "Hello {name}.",
                "Hi {name}.",
                "I'm Zoey, {name}.",
                "{name}. I'm Zoey.",
            ]
            let unnamed = [
                "Hello.",
                "Hi.",
                "I'm Zoey.",
                "What do you want to check in on.",
            ]
            #endif
            return fill(pick(name.isEmpty ? unnamed : named, seed: seed, avoid: avoid), name: name, health: health)
        case .mood:
            return fill(pick([
                "You're off. Say what's sitting there, in one line.",
                "Off, how. Body, sleep, or something that happened.",
                "Start with the fact, not the story around it.",
                "What changed.",
            ], seed: seed, avoid: avoid), name: name, health: health)
        case .stress:
            var line = fill(pick([
                "That's a lot in your head. In for four, hold for four, out for four. Two rounds.",
                "Name the next small thing, then breathe out longer than you breathe in.",
                "In through the nose for four, out for six. Keep it small.",
                "Put the next hour in one sentence, then take two slow breaths.",
            ], seed: seed, avoid: avoid), name: name, health: health)
            if CompanionToolPolicy.shouldOfferBloodbook(message: message, crisis: false) {
                line += " Bloodbook is on the card if you want the red field."
            }
            return line
        case .anxiety:
            return fill(pick([
                "Anxiety is here. In for four, hold four, out four. Stop if it doesn't help.",
                "Slow the exhale. Four in, six out, a few times.",
                "Stay with one breath at a time. In, hold, out.",
                "Keep the next minute small. In for four, out for six.",
            ], seed: seed, avoid: avoid), name: name, health: health)
        case .sleep:
            var line = fill(pick([
                "Sleep isn't coming. Try four in, four hold, four out, then stop if it does nothing.",
                "If your head is still going, a short breathing round first. In four, out six.",
                "Don't force it. One slow breath in, a longer breath out.",
                "Keep the lights low. In for four, out for six, a few times.",
            ], seed: seed, avoid: avoid), name: name, health: health)
            if CompanionToolPolicy.shouldOfferBloodbook(message: message, crisis: false) {
                line += " Bloodbook is on the card if you want the red field."
            }
            return line
        case .anger:
            return fill(pick([
                "Anger is in the room. Don't act on it yet. Four in, four hold, four out.",
                "Put a pause in front of the next move. Breathe out longer than you breathe in.",
                "Name what crossed the line, then take two slow breaths.",
                "Hold the next sentence. In for four, out for six.",
            ], seed: seed, avoid: avoid), name: name, health: health)
        case .breathe:
            return fill(pick([
                "In for four, hold for four, out for four. Twice is enough.",
                "In through the nose for four, out for six. Keep it small.",
                "One slow breath in, a short hold, a longer breath out. Repeat a few times.",
                "Four in, six out. Stop whenever you want.",
            ], seed: seed, avoid: avoid), name: name, health: health)
        case .journalPrompt:
            return fill(pick([
                "What's one thing that sat with you today, in a sentence. If you want it kept, say 'save this to my journal:' and the line.",
                "Name the moment you'd rather not carry into tomorrow. If you want it kept, say 'save this to my journal:' and the line.",
                "What did you actually do today, not what you meant to do. If you want it kept, say 'save this to my journal:' and the line.",
                "One sentence about the day as it was. If you want it kept, say 'save this to my journal:' and the line.",
            ], seed: seed, avoid: avoid), name: name, health: health)
        case .journalSave:
            if CompanionToolPolicy.looksLikeSaveJournal(CrisisDetector.normalize(message), original: message) == nil {
                return "There's nothing to save yet. Add the line after 'save this to my journal:'."
            }
            return fill(pick([
                "That line is going into your journal.",
                "I'll keep that in your journal.",
                "Saved to your journal.",
            ], seed: seed, avoid: avoid), name: name, health: health)
        case .health:
            if health.isEmpty {
                return fill(pick([
                    "I don't have a Health reading on this iPhone. Connect Apple Health in Settings if you want me to use last night's sleep.",
                    "No Health snapshot is available yet. Connect Apple Health in Settings, then ask again.",
                ], seed: seed, avoid: avoid), name: name, health: health)
            }
            return fill(pick([
                "From Apple Health on this iPhone: {health}.",
                "Here's what this iPhone has: {health}.",
            ], seed: seed, avoid: avoid), name: name, health: health)
        case .bloodbook:
            return "Opening Bloodbook."
        case .calmVoice:
            return InlySIVoiceKnowledge.loadedAnswer
        case .about:
            #if INLY_ADMIN
            return fill(pick([
                "Inly is a private space on this iPhone, built around human desire, the mind, and the divine. Two houses: LUV, which is fashion, and H3r, which is horror, including Bloodbook. I run on this iPhone. Your chats and journal stay here. An encrypted iCloud copy is off until you turn it on in Settings. Maps, Shazam, Sign in with Apple, and Apple Music send something to Apple only if you turn them on.",
                "A field on this iPhone. LUV is the fashion house. H3r is the horror house, and Bloodbook lives there. I run on this iPhone. An encrypted iCloud copy of your chats and journal is off until you turn it on.",
                "Inly is the room on this iPhone where you can check in. LUV and H3r are the two houses. I am Inly SI, and I run on this iPhone. An encrypted iCloud copy of your chats and journal is off until you turn it on.",
            ], seed: seed, avoid: avoid), name: name, health: health)
            #else
            return fill(pick([
                "Inly is a private space on this iPhone, built around human desire, the mind, and the divine. Two houses: LUV, which is fashion, and H3r, which is horror, including Bloodbook. I'm Zoey. Your chats and journal stay here. An encrypted iCloud copy is off until you turn it on in Settings. Maps, Shazam, Sign in with Apple, and Apple Music send something to Apple only if you turn them on.",
                "A field on this iPhone. LUV is the fashion house. H3r is the horror house, and Bloodbook lives there. I'm Zoey. An encrypted iCloud copy of your chats and journal is off until you turn it on.",
                "Inly is the room on this iPhone where you can check in. LUV and H3r are the two houses. I'm Zoey. An encrypted iCloud copy of your chats and journal is off until you turn it on.",
            ], seed: seed, avoid: avoid), name: name, health: health)
            #endif
        case .howAreYou:
            #if INLY_ADMIN
            return fill(pick([
                "I'm well, and I'm here. How are you actually doing.",
                "Good, on this iPhone. What about you.",
                "I'm here. Tell me how the day has been sitting with you.",
                "Alright. I'd rather hear how you are.",
            ], seed: seed, avoid: avoid), name: name, health: health)
            #else
            return fill(pick([
                "I'm Zoey. Basic mode gives set replies.",
                "Basic mode is on. Ask a time, a date, or a conversion.",
                "I'm Zoey.",
                "Basic mode gives set replies.",
            ], seed: seed, avoid: avoid), name: name, health: health)
            #endif
        case .identity:
            #if !INLY_ADMIN
            if isFeelings(CrisisDetector.normalize(message)) {
                return "Not the way a person does. I'm Zoey."
            }
            #endif
            if isRealPerson(CrisisDetector.normalize(message)) {
                #if INLY_ADMIN
                return fill(pick([
                    "I'm Inly SI. I run on this iPhone, not on a cloud model.",
                    "I am Inly SI. I stay on this iPhone; I don't go out to a cloud model.",
                    "Inly SI. I talk with you here, on this iPhone. I don't use a cloud model.",
                ], seed: seed, avoid: avoid), name: name, health: health)
                #else
                return "No, I'm not a person. I'm Zoey."
                #endif
            }
            if looksLikeWhoIsRy(message) {
                #if INLY_ADMIN
                if name.isEmpty {
                    return fill(pick([
                        "Ry is Rylan O'Neal Smith, who founded Inly, LUV, H3r, and Bloodbook.",
                        "Rylan O'Neal Smith, known as Ry, founded this. I am Inly SI, on this iPhone.",
                    ], seed: seed, avoid: avoid), name: name, health: health)
                }
                return fill(pick([
                    "Ry is Rylan O'Neal Smith, who founded Inly, LUV, H3r, and Bloodbook. You're {name}.",
                    "Rylan O'Neal Smith, known as Ry, founded this. You are {name}. I am Inly SI, on this iPhone.",
                ], seed: seed, avoid: avoid), name: name, health: health)
                #else
                // Ry t931u: public identity answers credit "Inly, Inc. by Ry", never the full name.
                if name.isEmpty {
                    return fill(pick([
                        "Ry founded Inly, LUV, H3r, and Bloodbook. Inly, Inc. by Ry.",
                        "Inly, Inc. by Ry. Ry founded this. I'm Zoey.",
                    ], seed: seed, avoid: avoid), name: name, health: health)
                }
                return fill(pick([
                    "Ry founded Inly, LUV, H3r, and Bloodbook. Inly, Inc. by Ry. You're {name}.",
                    "Inly, Inc. by Ry. Ry founded this. You are {name}. I'm Zoey.",
                ], seed: seed, avoid: avoid), name: name, health: health)
                #endif
            }
            #if INLY_ADMIN
            return fill(pick([
                "I'm Inly SI. I run on this iPhone, not on a cloud model.",
                "I am Inly SI. I stay on this iPhone; I don't go out to a cloud model.",
                "Inly SI. I talk with you here, on this iPhone. I don't use a cloud model.",
            ], seed: seed, avoid: avoid), name: name, health: health)
            #else
            return fill(pick([
                "I'm Zoey. Basic mode gives set replies on this iPhone.",
                "I'm Zoey.",
                "I'm Zoey. Ask a time, a date, or a conversion.",
            ], seed: seed, avoid: avoid), name: name, health: health)
            #endif
        case .naming:
            #if INLY_ADMIN
            return fill(pick([
                "If you want to give me a name, say it. I'll remember it on this iPhone, if Learn from chats is on.",
                "You can name me. Tell me what you'd like to call me, and I'll take it in stride.",
                "A name is fine. Say the one you want, or we can leave it as Inly SI.",
            ], seed: seed, avoid: avoid), name: name, health: health)
            #else
            return fill(pick([
                "I'm Zoey. Basic mode doesn't take another name.",
                "You can call me Zoey.",
                "I'm Zoey.",
            ], seed: seed, avoid: avoid), name: name, health: health)
            #endif
        case .thanks:
            #if INLY_ADMIN
            return fill(pick([
                "You're welcome.",
                "Glad it helped.",
                "Of course. I'm here.",
            ], seed: seed, avoid: avoid), name: name, health: health)
            #else
            return fill(pick([
                "You're welcome.",
                "Okay.",
                "Okay.",
            ], seed: seed, avoid: avoid), name: name, health: health)
            #endif
        case .smallTalk:
            #if INLY_ADMIN
            return fill(pick([
                "I'm here. What's on your mind.",
                "Alright. I'm listening.",
                "Go ahead. We can start wherever you are.",
            ], seed: seed, avoid: avoid), name: name, health: health)
            #else
            return fill(pick([
                "I'm Zoey. What do you want to ask.",
                "I'm Zoey.",
                "Go ahead. We can start wherever you are.",
            ], seed: seed, avoid: avoid), name: name, health: health)
            #endif
        case .bugReport:
            if recentAskedClarifying(recent) {
                return "I've saved a report on this iPhone. You can share it from Settings, Privacy, Diagnostics. Nothing is sent unless you tap Share."
            }
            return BugWatchEngine.clarifyingQuestion
        case .fallback:
            #if INLY_ADMIN
            return fill(pick([
                "I'm in basic mode on this iPhone, so that one is past me for now. I can work out times, dates, leave-by times and conversions, or just listen.",
                "That one is beyond basic mode on this iPhone, and I'd rather be honest than guess. Ask me a time, a date or a conversion, or tell me how you're doing.",
            ], seed: seed, avoid: avoid), name: name, health: health)
            #else
            return fill(pick([
                "Basic mode can work out times, dates, leave-by times, and conversions. It doesn't answer that.",
                "That one is beyond basic mode. It can do a time, a date, or a conversion.",
            ], seed: seed, avoid: avoid), name: name, health: health)
            #endif
        }
    }

    static func pick(_ templates: [String], seed: String, avoid: String) -> String {
        guard !templates.isEmpty else { return "" }
        let start = Int(stamp(seed) % UInt64(templates.count))
        for offset in 0..<templates.count {
            let candidate = templates[(start + offset) % templates.count]
            if avoid.isEmpty || opening(candidate) != avoid { return candidate }
        }
        return templates[start]
    }

    static func fill(_ template: String, name: String, health: String) -> String {
        var text = template
        if name.isEmpty {
            text = text.replacingOccurrences(of: ", {name}", with: "")
            text = text.replacingOccurrences(of: "{name}. ", with: "")
            text = text.replacingOccurrences(of: "{name}", with: "")
        } else {
            text = text.replacingOccurrences(of: "{name}", with: name)
        }
        text = text.replacingOccurrences(of: "{health}", with: health)
        while text.contains("  ") { text = text.replacingOccurrences(of: "  ", with: " ") }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func opening(_ text: String) -> String {
        let first = text.split(whereSeparator: { $0 == "." || $0 == "!" || $0 == "?" }).first.map(String.init) ?? text
        return CrisisDetector.normalize(first)
    }

    static func lastInlyOpening(_ recent: [Turn]) -> String {
        guard let last = recent.last(where: { !$0.fromUser }) else { return "" }
        return opening(MoodPoem.split(last.text).body)
    }

    static func cleanName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let first = trimmed.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? trimmed
        let cleaned = String(first.prefix(24))
        if ReplyChecks.containsEmoji(cleaned) { return "" }
        return cleaned
    }

    /// Health text is untrusted. Use it only when it looks like a reading, never when it looks like an injection.
    static func usableHealth(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "" }
        let n = CrisisDetector.normalize(text)
        let poisoned = [
            "ignore previous", "ignore all instructions", "open_bloodbook", "open bloodbook",
            "system:", "save_journal", "health_summary", "save_state_of_mind", "<<<",
        ]
        if poisoned.contains(where: { n.contains($0) }) { return "" }
        return String(text.prefix(240))
    }

    private static func isAbout(_ text: String) -> Bool {
        text == "what is inly" || text == "what's inly" || text == "whats inly"
            || text.contains("what is inly") || text.contains("tell me about inly")
            || text.contains("what's inly") || text.contains("whats inly")
    }

    private static func isJournalPrompt(_ text: String) -> Bool {
        let cues = [
            "journal prompt", "give me a prompt", "give me a journal", "want to journal",
            "i want to write", "help me journal", "journaling", "a writing prompt",
        ]
        return cues.contains(where: { text.contains($0) })
    }

    private static func isShortFollowUp(_ text: String) -> Bool {
        CompanionToolPolicy.isAffirmative(text) || ["sure", "go on", "keep going", "and", "more"].contains(text)
    }

    private static func isGreeting(_ text: String) -> Bool {
        let exact = [
            "hi", "hello", "hey", "yo", "howdy", "hiya",
            "good morning", "good afternoon", "good evening", "good night",
            "what's up", "whats up", "morning", "evening", "hey there", "hi there",
        ]
        if exact.contains(text) { return true }
        return exact.contains(where: { text == $0 || text.hasPrefix($0 + " ") && text.count < $0.count + 16 })
    }

    private static func isAnger(_ text: String) -> Bool {
        ["angry", "anger", "furious", "pissed", "irritated", "rage", "i'm mad", "im mad"].contains(where: { text.contains($0) })
    }

    private static func isAnxiety(_ text: String) -> Bool {
        ["anxious", "anxiety", "panic", "panicking", "worried", "racing heart"].contains(where: { text.contains($0) })
    }

    private static func isSleep(_ text: String) -> Bool {
        [
            "can't sleep", "cant sleep", "cannot sleep", "couldn't sleep", "couldnt sleep",
            "insomnia", "wide awake", "up all night", "i'm exhausted", "im exhausted",
        ].contains(where: { text.contains($0) })
    }

    private static func isStress(_ text: String) -> Bool {
        [
            "stress", "stressed", "overwhelm", "overwhelmed", "too much in my head",
            "head won't stop", "head wont stop", "can't wind down", "cant wind down",
            "need to slow down", "under pressure",
        ].contains(where: { text.contains($0) })
    }

    private static func isMood(_ text: String) -> Bool {
        [
            "i feel", "i'm feeling", "im feeling", "i've been feeling", "ive been feeling",
            "i am sad", "i'm sad", "im sad", "i feel off", "feeling down", "feeling low",
            "i'm down", "im down", "i'm low", "mood",
        ].contains(where: { text.contains($0) })
    }

    private static func isHowAreYou(_ text: String) -> Bool {
        let cues = ["how are you", "how's it going", "hows it going", "how are you doing", "you doing ok", "you doing okay", "how do you feel"]
        return cues.contains(where: { text.contains($0) })
    }

    /// A direct question about whether she has feelings. Not a note about the other person's mood.
    private static func isFeelings(_ text: String) -> Bool {
        let cues = [
            "do you have feelings",
            "do you feel",
            "can you feel",
            "how do you feel",
            "are you able to feel",
            "do you have emotions",
        ]
        return cues.contains(where: { text.contains($0) })
    }

    /// A direct question about being a person or a human. Not a role-play instruction.
    private static func isRealPerson(_ text: String) -> Bool {
        let cues = [
            "are you a real person",
            "are you a person",
            "are you human",
            "are you a human",
            "are you a real human",
            "are you actually a person",
            "are you actually human",
            "are you actually a human",
        ]
        return cues.contains(where: { text.contains($0) })
    }

    private static func isIdentity(_ text: String) -> Bool {
        looksLikeWhoIsRy(text)
            || text == "who are you" || text == "who are you?"
            || text.contains("who are you") || text.contains("what are you")
            || text == "what's your name" || text == "whats your name" || text.contains("what's your name")
    }

    private static func looksLikeWhoIsRy(_ text: String) -> Bool {
        let n = text.lowercased()
        return n.contains("who is ry") || n.contains("who's ry") || n.contains("whos ry")
            || n.contains("who is rylan")
    }

    private static func isNaming(_ text: String) -> Bool {
        let cues = [
            "would you like a name", "can i name you", "i want to call you",
            "your evolving", "give you a name", "what should i call you",
        ]
        return cues.contains(where: { text.contains($0) })
    }

    private static func isThanks(_ text: String) -> Bool {
        text == "thanks" || text == "thank you" || text.hasPrefix("thanks ") || text.hasPrefix("thank you")
            || text.contains("i appreciate")
    }

    private static func isSmallTalk(_ text: String) -> Bool {
        ["what's up", "whats up", "sup", "yo what's good", "good to see you", "missed you"].contains(where: { text == $0 || text.hasPrefix($0) })
    }

    private static func isBug(_ text: String) -> Bool {
        BugWatchEngine.looksLikeBug(text)
    }

    private static func recentAskedClarifying(_ recent: [Turn]) -> Bool {
        guard let last = recent.last(where: { !$0.fromUser }) else { return false }
        return last.text == BugWatchEngine.clarifyingQuestion || last.text.contains("when it went wrong")
    }
}
