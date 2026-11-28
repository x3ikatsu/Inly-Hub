import Foundation
import FoundationModels

enum CompanionReadiness: Equatable {
    case ready
    case unavailable(String)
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
}

enum CompanionFailure {
    case contextFull
    case declined
    case other
}

/// Frozen 271006 snapshot. Public Inly SI is now IBM Granite 4.0 Micro on device, then rule-based Basic.
@MainActor
protocol CompanionModel: AnyObject {
    var readiness: CompanionReadiness { get }
    /// Total context window in tokens.
    var contextTokens: Int { get }
    func prewarm()
    func estimateTokens(_ text: String) async -> Int
    /// Streams the reply. Each element is the full text so far.
    func reply(to message: String, context: CompanionContext) -> AsyncThrowingStream<String, Error>
    /// Folds older turns into the running summary.
    func summarize(_ turns: [CompanionTurn], into previous: String) async throws -> String
    func classify(_ error: Error) -> CompanionFailure
}

enum CompanionPersona {
    static let core = """
    You are Inly, a private companion that lives only on Ry's iPhone. \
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
    If Ry seems to be in danger, tell him plainly to contact someone he trusts or local emergency services. \
    Nothing said here leaves this phone.
    """

    #if DEBUG
    /// The persona before build 271012, kept only for before/after tests.
    static let previous = """
    You are Inly, a private companion that lives only on Ry's iPhone. \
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
    If Ry seems to be in danger, gently suggest reaching someone he trusts or local emergency services. \
    Nothing said here leaves this phone.
    """
    #endif

    static func instructions(summary: String, known: [String] = [], base: String = core) -> String {
        var out = base
        if !known.isEmpty {
            out += "\n\nKnown about this user (general background, not things he said today; use it quietly when it fits; never list it back, mention notes, or invent details from it):\n- " + known.joined(separator: "\n- ")
        }
        let memory = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !memory.isEmpty { out += "\n\nWhat you remember from earlier in this conversation: " + memory }
        return out
    }

    static func prompt(message: String, recent: [CompanionTurn]) -> String {
        guard !recent.isEmpty else { return message }
        let lines = recent.map { ($0.role == .me ? "Ry: " : "Inly: ") + $0.text }
        return "The conversation so far:\n" + lines.joined(separator: "\n") + "\n\nRy now says: " + message + "\n\nReply as Inly."
    }
}

/// Apple Foundation Models, fully on device.
@MainActor
final class AppleCompanionModel: CompanionModel {
    private let model = SystemLanguageModel.default

    var readiness: CompanionReadiness {
        switch model.availability {
        case .available:
            return .ready
        case .unavailable(.deviceNotEligible):
            return .unavailable("This iPhone can't run Apple's on-device model, so Inly can't answer here yet.")
        case .unavailable(.appleIntelligenceNotEnabled):
            return .unavailable("Turn on Apple Intelligence in Settings and Inly can answer. Your words stay on this phone.")
        case .unavailable(.modelNotReady):
            return .unavailable("Inly's on-device model is still getting ready. Try again in a little while.")
        case .unavailable:
            return .unavailable("Inly isn't available on this iPhone right now.")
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
        let session = LanguageModelSession(model: model, instructions: CompanionPersona.instructions(summary: context.summary, known: context.known))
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
            instructions: "You keep short private notes about a conversation between Ry and his companion Inly. Write plain sentences, third person, under 80 words. Keep feelings, people, places and open threads. Drop small talk."
        )
        let lines = turns.map { ($0.role == .me ? "Ry: " : "Inly: ") + String($0.text.prefix(600)) }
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
