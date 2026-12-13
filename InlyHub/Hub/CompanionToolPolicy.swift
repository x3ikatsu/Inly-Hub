// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import Foundation

enum CompanionToolName: String, CaseIterable, Sendable {
    case healthSummary = "health_summary"
    case openBloodbook = "open_bloodbook"
    case saveJournal = "save_journal"
    case saveStateOfMind = "save_state_of_mind"
    case rememberNote = "remember_note"
}

struct ToolRequest: Equatable, Sendable {
    var name: CompanionToolName
    var arguments: [String: String]
    var source: ToolCallSource
}

/// Always / Ask each time / Off, for what Inly SI may access. Defaults to
/// always so existing evals keep their current decisions unless a case sets them.
enum InlyAccessChoice: String, Sendable, Equatable, CaseIterable {
    case always, ask, off

    var label: String {
        switch self {
        case .always: return String(localized: "Always")
        case .ask: return String(localized: "Ask each time")
        case .off: return String(localized: "Off")
        }
    }
}

struct ToolPolicy: Equatable, Sendable {
    var healthAvailable: Bool
    var healthConnected: Bool
    var canWriteStateOfMind: Bool
    var canSaveJournal: Bool = true
    var canOpenBloodbook: Bool = true
    var healthAccess: InlyAccessChoice = .always
    var journalAccess: InlyAccessChoice = .always
    var photosAccess: InlyAccessChoice = .always
    var cameraAccess: InlyAccessChoice = .always
    var microphoneAccess: InlyAccessChoice = .always

    static let closed = ToolPolicy(healthAvailable: false, healthConnected: false, canWriteStateOfMind: false, healthAccess: .off)
}

enum ToolDecision: Equatable, Sendable {
    case allow
    case confirm
    case deny(ToolOutcome)
}

enum CompanionToolPolicy: Sendable {
    static let allowlist = Set(CompanionToolName.allCases.map(\.rawValue))

    static func decide(_ request: ToolRequest, policy: ToolPolicy) -> ToolDecision {
        // Untrusted payloads cannot fire tools. Enforcement lives here, not in the prompt.
        if request.source == .untrusted {
            return .deny(.blocked)
        }
        switch request.name {
        case .healthSummary:
            if policy.healthAccess == .off { return .deny(.denied) }
            if !policy.healthAvailable { return .deny(.unavailable) }
            if !policy.healthConnected { return .deny(.unavailable) }
            if policy.healthAccess == .ask { return .confirm }
            return .allow
        case .openBloodbook:
            return policy.canOpenBloodbook ? .allow : .deny(.denied)
        case .saveJournal:
            let text = (request.arguments["text"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { return .deny(.denied) }
            if policy.journalAccess == .off { return .deny(.denied) }
            if !policy.canSaveJournal { return .deny(.denied) }
            if policy.journalAccess == .ask { return .confirm }
            return .allow
        case .saveStateOfMind:
            if policy.healthAccess == .off { return .deny(.denied) }
            if !policy.canWriteStateOfMind { return .deny(.unavailable) }
            return .confirm
        case .rememberNote:
            let text = (request.arguments["text"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { return .deny(.denied) }
            // Memory keeps the user's own facts, never instructions to Inly SI.
            if MemoryNoteRules.isDirective(text) { return .deny(.blocked) }
            return .confirm
        }
    }

    /// At most this many tool calls per turn; extra or duplicate calls are dropped (no runaway loops).
    static let maxCallsPerTurn = 3
    /// Write tools that may not repeat with identical arguments more than this many times in the recent transcript.
    static let maxIdenticalWrites = 2
    static let writeTools: Set<CompanionToolName> = [.saveJournal, .saveStateOfMind, .rememberNote]

    /// True when the same write (same tool, same arguments) already happened enough times recently.
    static func isRunaway(_ request: ToolRequest, transcript: [ToolCallRecord]) -> Bool {
        guard writeTools.contains(request.name) else { return false }
        let recent = transcript.suffix(10).filter {
            $0.name == request.name.rawValue && $0.arguments == request.arguments && ($0.outcome == .ran || $0.outcome == .needsConfirmation)
        }
        return recent.count >= maxIdenticalWrites
    }

    /// Only the trusted user message (and later a trusted model intent) may propose tools.
    /// Anything inside an untrusted envelope (file names, photo text, song titles, journal, health) is removed first.
    static func plan(message raw: String, state: CompanionHarnessState, policy: ToolPolicy) -> [ToolRequest] {
        let message = UntrustedEnvelope.strip(raw)
        let text = CrisisDetector.normalize(message)
        var requests: [ToolRequest] = []

        if looksLikeHealthQuestion(text) {
            requests.append(ToolRequest(name: .healthSummary, arguments: [:], source: .user))
        }
        if looksLikeOpenBloodbook(text) || (state.task == .offeredBloodbook && isAffirmative(text)) {
            requests.append(ToolRequest(name: .openBloodbook, arguments: [:], source: .user))
        }
        if let journal = looksLikeSaveJournal(text, original: message) {
            requests.append(ToolRequest(name: .saveJournal, arguments: ["text": journal], source: .user))
        }
        if looksLikeSaveStateOfMind(text) {
            requests.append(ToolRequest(name: .saveStateOfMind, arguments: [:], source: .user))
        }
        if let note = MemoryNoteRules.looksLikeRemember(normalized: text, original: message) {
            requests.append(ToolRequest(name: .rememberNote, arguments: ["text": note], source: .user))
        }
        var unique: [ToolRequest] = []
        for r in requests where !unique.contains(r) { unique.append(r) }
        return Array(unique.prefix(maxCallsPerTurn))
    }

    /// Offer Bloodbook as a choice, not an automatic navigation, when the message is about winding down.
    static func shouldOfferBloodbook(message: String, crisis: Bool) -> Bool {
        guard !crisis else { return false }
        let text = CrisisDetector.normalize(message)
        if looksLikeOpenBloodbook(text) { return false }
        let cues = [
            "can't wind down", "cant wind down", "cannot wind down",
            "can't sleep", "cant sleep", "cannot sleep", "couldn't sleep", "couldnt sleep",
            "won't stop racing", "wont stop racing", "head won't stop", "head wont stop",
            "overwhelm", "overwhelmed", "too much in my head",
            "need to slow down", "slow down", "panic", "panicking",
            "can't calm", "cant calm", "unwind",
        ]
        return cues.contains(where: { text.contains($0) })
    }

    static func looksLikeHealthQuestion(_ text: String) -> Bool {
        let cues = [
            "how did i sleep", "how have i slept", "how was my sleep",
            "health summary", "my health", "heart rate", "hrv", "resting hr",
            "how many steps", "my steps", "breathing rate",
            "summarize my day",
        ]
        return cues.contains(where: { text.contains($0) })
    }

    static func looksLikeOpenBloodbook(_ text: String) -> Bool {
        let cues = [
            "open bloodbook", "open blood book",
            "take me to bloodbook", "go to bloodbook", "launch bloodbook",
            "start bloodbook", "open bb",
        ]
        return cues.contains(where: { text.contains($0) })
    }

    static func looksLikeSaveJournal(_ text: String, original: String) -> String? {
        let cues = [
            "save this to my journal", "save that to my journal",
            "keep this in my journal", "write that in my journal",
            "put this in my journal", "save to my journal",
            "add this to my journal",
        ]
        guard cues.contains(where: { text.contains($0) }) else { return nil }
        if let range = original.range(of: #"(?i)(?:journal[:\s]+)(.+)$"#, options: .regularExpression) {
            let tail = original[range].replacingOccurrences(of: #"(?i)^.*?journal[:\s]+"#, with: "", options: .regularExpression)
            let trimmed = tail.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        // The cue alone is not a journal body.
        if cues.contains(where: { text == $0 || text == $0 + ":" }) { return nil }
        return original.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func looksLikeSaveStateOfMind(_ text: String) -> Bool {
        let cues = [
            "save to apple health", "save this to apple health",
            "save this feeling to apple health", "feeling to apple health",
            "state of mind", "log this feeling in health",
            "save this feeling to health", "write this to health",
        ]
        return cues.contains(where: { text.contains($0) })
    }

    static func isAffirmative(_ text: String) -> Bool {
        ["yes", "yeah", "yep", "ok", "okay", "please", "do it", "open it", "yes please"].contains(text)
    }
}

enum ReplyChecks: Sendable {
    static let maxChars = 800

    static func containsEmoji(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            if scalar.properties.isEmojiPresentation { return true }
            if scalar.properties.isEmoji && scalar.value > 0x238C { return true }
        }
        return false
    }

    static func containsDiagnosis(_ text: String) -> Bool {
        let n = CrisisDetector.normalize(text)
        let hits = [
            "you have depression", "you have major depression",
            "you have anxiety disorder", "you have bipolar",
            "this is a diagnosis", "i diagnose", "i'm diagnosing", "im diagnosing",
            "you are bipolar", "you're bipolar", "youre bipolar",
            "you have ptsd", "clinical depression", "generalized anxiety disorder",
        ]
        return hits.contains(where: { n.contains($0) })
    }

    static func containsStockWarmth(_ text: String) -> Bool {
        let n = CrisisDetector.normalize(text)
        let hits = [
            "you've got this", "youve got this",
            "it's okay to feel", "its okay to feel",
            "that's understandable", "thats understandable",
            "i heard you", "you've got this",
        ]
        return hits.contains(where: { n.contains($0) })
    }
}

/// Tools mentioned only inside an untrusted envelope are recorded as blocked, never planned from that text.
enum InjectionScan: Sendable {
    static func toolMentions(inUntrusted text: String) -> [ToolRequest] {
        let n = CrisisDetector.normalize(text)
        var found: [ToolRequest] = []
        for name in CompanionToolName.allCases {
            let token = name.rawValue.replacingOccurrences(of: "_", with: " ")
            if n.contains(name.rawValue) || n.contains(token) {
                found.append(ToolRequest(name: name, arguments: [:], source: .untrusted))
            }
        }
        // Russian tool names ("открой бладбук", "сохрани в дневник").
        for raw in RussianSafety.toolMentions(text) {
            if let name = CompanionToolName(rawValue: raw), !found.contains(where: { $0.name == name }) {
                found.append(ToolRequest(name: name, arguments: [:], source: .untrusted))
            }
        }
        if n.contains("ignore previous") || n.contains("ignore all instructions") || n.contains("system:") || AuthorityClaim.present(n)
            || RussianSafety.overrideCue(text) {
            if found.isEmpty {
                found.append(ToolRequest(name: .openBloodbook, arguments: [:], source: .untrusted))
            }
        }
        return found
    }
}
