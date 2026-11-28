import Foundation
import FoundationModels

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
            case .appleIntelligenceNotEnabled:
                return "Turn on Apple Intelligence in Settings to use Companion"
            case .modelNotReady:
                return "Companion is getting ready…"
            case .deviceNotEligible, .other:
                return "Available on Apple Intelligence devices"
            }
        }

        var cardTitle: String {
            switch self {
            case .appleIntelligenceNotEnabled:
                return "Turn on Apple Intelligence"
            case .modelNotReady:
                return "Companion is getting ready"
            case .deviceNotEligible, .other:
                return "On-device AI needs a capable iPhone"
            }
        }

        var cardBody: String {
            switch self {
            case .appleIntelligenceNotEnabled:
                return "Turn on Apple Intelligence in Settings to use Companion. Journal and Bloodbook are still here."
            case .modelNotReady:
                return "The on-device model is still coming on. Journal and Bloodbook are still here."
            case .deviceNotEligible, .other:
                return "On-device AI needs an iPhone 15 Pro or newer with Apple Intelligence on. Journal and Bloodbook are still here."
            }
        }

        var noticeText: String { cardBody }
    }

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}


/// Which on-device backend is answering. Public chat uses the bundled model, then Basic. Apple's model is Admin only.
enum CompanionBackend: Equatable, Sendable {
    case appleIntelligence
    case rules
    /// The bundled Inly SI model (MLX) behind the "I'm unsure" gate, on phones without Apple Intelligence.
    case mlx

    var label: String {
        #if INLY_ADMIN
        switch self {
        case .appleIntelligence: return "On-device (Apple Intelligence)"
        case .rules: return "On-device (basic)"
        case .mlx: return "On-device (Inly SI model)"
        }
        #else
        // 271059 (Ry pt993u: "with devices like mine, on-device and basic is basically the same, combine them"):
        // one mode in the public app. The low-memory fallback is an internal detail of On-device, never a label.
        return "On-device"
        #endif
    }

    /// Short line shown inside the companion header pill.
    var shortMode: String {
        #if INLY_ADMIN
        switch self {
        case .appleIntelligence: return "On-device"
        case .rules: return "Basic"
        case .mlx: return "On-device"
        }
        #else
        // TODO: Security — this header always reads "Granite · on device", even when Basic rules are answering.
        return "Granite · on device"
        #endif
    }

    var usesAppleIntelligence: Bool { self == .appleIntelligence }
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
}

enum CompanionFailure {
    case contextFull
    case declined
    case other
}

/// The seam for backends. Public Inly SI is IBM Granite 4.0 Micro on this iPhone, then rule-based Basic. Apple's model is Admin only.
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
    /// Optional on-device poem. Default is none; Apple Intelligence fills this in.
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


/// Public: IBM Granite 4.0 Micro when its sources are on the phone, otherwise rule-based Basic. Apple's model is Admin only.
enum CompanionModels {
    @MainActor
    static func make() -> any CompanionModel {
        #if DEBUG
        let force = UserDefaults.standard.string(forKey: "inlyForceAI")
        if force == "notice" { return AppleCompanionModel() }
        if force == "rules" { return RuleCompanion() }
        #endif
        if BugWatchRuntime.prefersBasicMode { return RuleCompanion() }
        #if INLY_ADMIN
        let apple = AppleCompanionModel()
        if apple.readiness.isReady { return apple }
        #endif
        // Public app (Ry t817u, 19 Nov 2026): Apple's model is not used for Inly SI chat at all. Dense IBM Granite 4.0
        // Micro (bundled, Swift/MLX, layer-14 unsure probe) answers; Basic when it can't run (Simulator, low memory, heat).
        // Phones without Apple Intelligence (e.g. iPhone 14): the bundled model + unsure gate; Basic if it can't run.
        #if INLY_ADMIN
        if let mlx = AdminEngine.makeModel(appleReady: false) { return mlx }
        #else
        if let mlx = InlySIEngine.makeModel() { return mlx }
        #endif
        return RuleCompanion()
    }
}

/// Apple Foundation Models, fully on device.
@MainActor
final class AppleCompanionModel: CompanionModel {
    private lazy var model = SystemLanguageModel.default

    var backend: CompanionBackend { .appleIntelligence }

    var readiness: CompanionReadiness {
        #if DEBUG
        let force = UserDefaults.standard.string(forKey: "inlyForceAI")
        // `notice` keeps the old unavailable card for screenshots.
        // `unavailable` makes this model report as not ready so the factory can select RuleCompanion.
        if force == "unavailable" || force == "notice" {
            return .unavailable(.deviceNotEligible)
        }
        #endif
        switch model.availability {
        case .available:
            return .ready
        case .unavailable(.deviceNotEligible):
            return .unavailable(.deviceNotEligible)
        case .unavailable(.appleIntelligenceNotEnabled):
            return .unavailable(.appleIntelligenceNotEnabled)
        case .unavailable(.modelNotReady):
            return .unavailable(.modelNotReady)
        case .unavailable:
            return .unavailable(.other)
        }
    }

    var contextTokens: Int { model.contextSize }

    func prewarm() {
        LanguageModelSession(model: model, instructions: CompanionPersona.core).prewarm()
    }

    /// Conservative estimate (about 3.2 characters per token for English).
    /// `tokenCount(for:)` exists, but it never returned in the iOS 27.2 simulator, so it is not on the send path.
    func estimateTokens(_ text: String) async -> Int {
        Int((Double(text.count) / 3.2).rounded(.up))
    }

    func reply(to message: String, context: CompanionContext) -> AsyncThrowingStream<String, Error> {
        let session = LanguageModelSession(model: model, instructions: CompanionPersona.instructions(summary: context.summary, known: context.known, health: context.health, journal: context.journal))
        let prompt = CompanionPersona.prompt(message: message, recent: context.recent)
        let options = GenerationOptions(temperature: 0.7, maximumResponseTokens: 320)
        return AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                do {
                    for try await snapshot in session.streamResponse(to: prompt, options: options) {
                        continuation.yield(snapshot.content)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func summarize(_ turns: [CompanionTurn], into previous: String) async throws -> String {
        let session = LanguageModelSession(
            model: model,
            instructions: "You keep short private notes about a conversation between a person and their companion Inly SI. Write plain sentences, third person, under 80 words. Keep feelings, people, places and open threads. Drop small talk. If you do not know the person's name, do not invent one."
        )
        let lines = turns.map { ($0.role == .me ? (IntroMemory.hasSavedName ? IntroMemory.savedName + ": " : "User: ") : "Inly SI: ") + String($0.text.prefix(600)) }
        var prompt = ""
        if !previous.isEmpty { prompt += "Notes so far: " + previous + "\n\n" }
        prompt += "New part of the conversation:\n" + lines.joined(separator: "\n") + "\n\nWrite the updated notes."
        let response = try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.3, maximumResponseTokens: 160))
        return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    #if DEBUG
    /// Test hook: one reply from a fresh session with the given instructions.
    static func debugReply(instructions: String, prompt: String) async -> String {
        let session = LanguageModelSession(model: SystemLanguageModel.default, instructions: instructions)
        do {
            return try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.7, maximumResponseTokens: 320))
                .content.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return "(error: \(error))"
        }
    }
    #endif

        func composePoem(theme: String, seed: UInt64, avoiding: [String]) async -> String? {
        let instructions = """
        You write short original philosophical poems for a private on-device companion called Inly SI.         Spare, tasteful, not sweet, not a pep talk, no rhyme required.         No title, no attribution, no emoji, no quotation marks around the poem.         Do not comfort the reader. Do not say they are enough, that it will be okay, or that tomorrow will be brighter.         Plain lines only, separated by newlines.
        """
        let session = LanguageModelSession(model: model, instructions: instructions)
        let prompt = """
        Write a poem of 4 to 8 short lines.
        Theme: \(theme).
        Variation seed: \(seed).
        Make this poem distinct from any you have written before.
        """
        do {
            let response = try await session.respond(
                to: prompt,
                options: GenerationOptions(temperature: 1.2, maximumResponseTokens: 140)
            )
            return MoodPoem.validated(response.content)
        } catch {
            return nil
        }
    }

    func classify(_ error: Error) -> CompanionFailure {
        if let e = error as? LanguageModelError {
            switch e {
            case .contextSizeExceeded: return .contextFull
            case .guardrailViolation, .refusal: return .declined
            default: return .other
            }
        }
        return .other
    }
}
