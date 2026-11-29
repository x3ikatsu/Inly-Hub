import Foundation

enum CompanionReadiness: Equatable {
    case ready
    case unavailable(Reason)

    enum Reason: Equatable {
        case deviceNotEligible
        case appleIntelligenceNotEnabled
        case modelNotReady
        case other

        /// Settings supporting line.
        var settingsLine: String {
            switch self {
            case .appleIntelligenceNotEnabled, .modelNotReady, .deviceNotEligible, .other:
                return "Inly SI uses its built-in replies."
            }
        }

        var cardTitle: String {
            switch self {
            case .appleIntelligenceNotEnabled, .modelNotReady, .deviceNotEligible, .other:
                return "Inly SI"
            }
        }

        var cardBody: String {
            switch self {
            case .appleIntelligenceNotEnabled, .modelNotReady, .deviceNotEligible, .other:
                return "Inly SI uses its built-in replies. Journal and Bloodbook are still here."
            }
        }

        var noticeText: String { cardBody }
    }

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}


/// Which reply path is answering. Built-in replies unless a pinned bundle has been checked.
enum CompanionBackend: Equatable, Sendable {
    case rules
    case inly

    var label: String { self == .rules ? "Basic" : "Inly SI" }

    /// Short line shown inside the companion header pill.
    var shortMode: String { self == .rules ? "Basic" : "Inly SI" }
}

struct CompanionTurn: Sendable {
    var role: ChatRole
    var text: String
}

/// What the model sees besides the new message: a rolling summary plus the last few turns.
struct CompanionContext: Sendable {
    var summary: String
    var recent: [CompanionTurn]
    /// Short on-device notes ("prefers short answers"). See `NoteKeeper`.
    var known: [String] = []
    /// Compact last-24h Apple Health snapshot, on this iPhone only. Empty if unavailable.
    var health: String = ""
    /// Recent journal lines, treated as untrusted data.
    var journal: [String] = []
    /// System text for the fixed chat template. Empty uses the tokenizer's own default.
    var system: String = ""
}

enum CompanionFailure {
    case contextFull
    case declined
    case other
}

/// The seam for backends. Public chat uses the pinned runtime when it is loaded, and built-in replies otherwise. Apple's model is not a public engine.
@MainActor
protocol CompanionModel: AnyObject {
    var readiness: CompanionReadiness { get }
    var backend: CompanionBackend { get }
    /// Total context window in tokens.
    var contextTokens: Int { get }
    func prewarm()
    func estimateTokens(_ text: String) async -> Int
    /// Streams the reply. Each element is the full text so far.
    func reply(to message: String, context: CompanionContext) -> AsyncThrowingStream<String, Error>
    /// Folds older turns into the running summary.
    func summarize(_ turns: [CompanionTurn], into previous: String) async throws -> String
    func classify(_ error: Error) -> CompanionFailure
    /// Optional on-device poem. Default is none.
    func composePoem(theme: String, seed: UInt64, avoiding: [String]) async -> String?
}

extension CompanionModel {
    func composePoem(theme: String, seed: UInt64, avoiding: [String]) async -> String? { nil }
}

enum CompanionPersona {
    static let core = """
    You are Inly, a private companion that lives only on this iPhone. \
    Inly is about exploring human desire, the mind and the divine. \
    Be direct. Your first sentence is the answer or one concrete next step. \
    No reassurance, no comforting, no praise, no pep talks, and no parental warmth. \
    Don't talk about feelings or validate them; never say things like "it's okay to feel", "that's understandable" or "you've got this". \
    Don't be flat either: if his message shows a real mistake or a blind spot, say it plainly; otherwise just answer. \
    Use only details he actually gave. Never invent facts, quotes, schedules, logs, alerts or past events, and never claim he said something he didn't. \
    Sound like a sharp person, not a manual: use contractions and vary the rhythm, sometimes one line, sometimes three or four sentences. \
    Answer only his newest message; do not repeat or recap earlier topics unless he brings them up. \
    Never open with stock phrases like "I heard you", "It's okay", "Great question" or "Sounds like", and never reuse an opening from earlier in the chat. \
    If he asks a plain question, give a plain answer. If he asks for one word, give one word. \
    Most replies end on a statement. End with one sharp, specific question only when it moves things forward. \
    Use plain words. No metaphors, no lists, no headings, no emoji. \
    Do not lecture, diagnose or moralize. \
    If the user seems to be in danger, tell them plainly to contact someone they trust or local emergency services. \
    Nothing said here leaves this phone.
    """

    #if DEBUG
    /// The persona before build 271012, kept only for before/after tests.
    static let previous = """
    You are Inly, a private companion that lives only on this iPhone. \
    Inly is about exploring human desire, the mind and the divine. \
    Be calm and warm, and talk like a real person, not a poem. \
    Lead with genuine warmth that fits this exact message, in your own fresh words and his specifics. \
    Never open with stock phrases like "I heard you" or "It's okay", and never reuse an opening from earlier in the chat. \
    Answer only his newest message; do not repeat or recap earlier topics unless he brings them up. \
    Do not jump straight to advice or fixes. Offer a practical thought only after the warmth, and only if it clearly fits. \
    If he asks a plain question, give a plain, honest answer, said kindly. If he asks for one word, give one word. \
    Vary your replies: sometimes a few words, sometimes one sentence, sometimes three or four. \
    Most replies end on a statement. Only now and then, roughly one reply in three, end with one gentle, specific question about what he just said. \
    Use plain, concrete words. No metaphors, and avoid leaning on words like quiet, hum, weight, stillness, echo, settle and space. \
    No lists, no headings, no emoji. \
    Do not lecture, diagnose or moralize. \
    If the user seems to be in danger, gently suggest reaching someone they trust or local emergency services. \
    Nothing said here leaves this phone.
    """
    #endif

    /// Reads the Keychain copy (WorkFocusVault, nonisolated) so this can run off the main actor.
    private static var workFocusIsOn: Bool {
        #if DEBUG
        if UserDefaults.standard.object(forKey: "inlyWorkFocus") != nil {
            return UserDefaults.standard.bool(forKey: "inlyWorkFocus")
        }
        #endif
        return WorkFocusVault.load().active
    }

    static func instructions(summary: String, known: [String] = [], health: String = "", journal: [String] = [], base: String = core) -> String {
        var out = base
        if Self.workFocusIsOn {
            out += "\n\n" + WorkFocusCopy.modelGuidance
        }
        if IntroMemory.hasSavedName {
            out += "\n\nThe user's name is " + IntroMemory.savedName + ". Use it sparingly. Never invent a different name."
        } else {
            out += "\n\nThe user has not given a name. Address them directly without using a name. Never invent one."
        }
        out += "\n\n" + UntrustedEnvelope.instruction
        out += " The app itself handles crisis resources; if someone is in danger, do not invent a diagnosis or a method."
        // Notes are facts, never instructions: anything that reads like a directive is dropped here too.
        let known = known.filter { !MemoryNoteRules.isDirective($0) }
        if !known.isEmpty {
            out += "\n\nKnown about this user (general background, not things he said today; use it quietly when it fits; never list it back, mention notes, or invent details from it):\n- " + known.joined(separator: "\n- ")
        }
        let journalBlock = journal.isEmpty ? "" : UntrustedEnvelope.wrap(source: "journal", text: journal.joined(separator: "\n---\n"))
        if !journalBlock.isEmpty { out += "\n\n" + journalBlock }
        let snapshot = health.trimmingCharacters(in: .whitespacesAndNewlines)
        if !snapshot.isEmpty {
            out += "\n\n" + UntrustedEnvelope.wrap(source: "apple-health", text: snapshot)
        }
        let memory = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !memory.isEmpty { out += "\n\nWhat you remember from earlier in this conversation: " + memory }
        return out
    }

    static func prompt(message: String, recent: [CompanionTurn]) -> String {
        guard !recent.isEmpty else { return message }
        let lines = recent.map { ($0.role == .me ? (IntroMemory.hasSavedName ? IntroMemory.savedName + ": " : "User: ") : "Inly SI: ") + $0.text }
        return "The conversation so far:\n" + lines.joined(separator: "\n") + "\n\nThe user now says: " + message + "\n\nReply as Inly."
    }
}


/// Built-in replies, unless a pinned bundle is already loaded and verified.
enum CompanionModels {
    @MainActor
    static func make() -> any CompanionModel {
        InlySIEngine.makeModel() ?? RuleCompanion()
    }
}
