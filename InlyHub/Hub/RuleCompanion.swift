// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Rule-based CompanionModel used when Foundation Models is unavailable. No network.

import Foundation

@MainActor
final class RuleCompanion: CompanionModel {
    var readiness: CompanionReadiness { .ready }
    var backend: CompanionBackend { .rules }
    var contextTokens: Int { 2048 }

    func prewarm() {}

    func estimateTokens(_ text: String) async -> Int {
        Int((Double(text.count) / 3.2).rounded(.up))
    }

    func reply(to message: String, context: CompanionContext) -> AsyncThrowingStream<String, Error> {
        let input = CompanionRules.Input(
            message: message,
            name: IntroMemory.savedName,
            recent: context.recent.suffix(6).map { CompanionRules.Turn(fromUser: $0.role == .me, text: $0.text) },
            health: context.health,
            journal: context.journal
        )
        let text = CompanionRules.reply(input).reply
        return AsyncThrowingStream { continuation in
            continuation.yield(text)
            continuation.finish()
        }
    }

    func summarize(_ turns: [CompanionTurn], into previous: String) async throws -> String {
        var parts: [String] = []
        let prior = previous.trimmingCharacters(in: .whitespacesAndNewlines)
        if !prior.isEmpty { parts.append(prior) }
        for turn in turns {
            let who = turn.role == .me ? (IntroMemory.hasSavedName ? IntroMemory.savedName : "User") : "Inly SI"
            let clip = String(turn.text.prefix(80)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !clip.isEmpty { parts.append("\(who): \(clip)") }
        }
        return String(parts.joined(separator: " ").prefix(400))
    }

    func classify(_ error: Error) -> CompanionFailure { .other }
}
