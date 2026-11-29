// The expected bundle hash is compiled into the app. It is not read from the bundle.
// Empty means the hash is missing: do not load, and stay on built-in replies.
// Admin does not link this package. The gate stays out of that target.
#if !INLY_ADMIN
import Foundation
import os
import InlySIRuntime

nonisolated enum InlySIModelPin {
    static let bundleSHA256 = ""
}

private struct InlySIModelGateState: Sendable {
    var started = false
    var model: InlyModel?
    var tokenizer: InlyTokenizer?
}

/// One check per launch, off the main thread. The caller does not wait, and nothing is shown.
nonisolated enum InlySIModelGate {
    private static let state = OSAllocatedUnfairLock(initialState: InlySIModelGateState())

    static func startOnce() {
        let begin = state.withLock { value -> Bool in
            if value.started { return false }
            value.started = true
            return true
        }
        guard begin else { return }
        let pin = InlySIModelPin.bundleSHA256
        let bundle = Bundle.main.url(forResource: "InlySIModel", withExtension: "bundle")
        Task.detached(priority: .utility) {
            let verdict = InlyBundleCheck.verify(bundle: bundle, expectedSHA256: pin)
            InlySIEngine.log.info("\(verdict.logLine, privacy: .public)")
            guard case .verified(let verified) = verdict else { return }
            guard let model = try? InlyModel(verified: verified),
                  let tokenizerData = verified.files["tokenizer.json"],
                  let tokenizer = try? InlyTokenizer(json: tokenizerData) else {
                InlySIEngine.log.info("model=basic reason=load-failed")
                return
            }
            state.withLock { value in
                value.model = model
                value.tokenizer = tokenizer
            }
        }
    }

    @MainActor
    static func companion() -> (any CompanionModel)? {
        let pair = state.withLock { ($0.model, $0.tokenizer) }
        guard let model = pair.0, let tokenizer = pair.1 else { return nil }
        return InlyRuntimeCompanion(model: model, tokenizer: tokenizer)
    }
}

@MainActor
final class InlyRuntimeCompanion: CompanionModel {
    let model: InlyModel
    let tokenizer: InlyTokenizer
    var readiness: CompanionReadiness { .ready }
    var backend: CompanionBackend { .inly }
    var contextTokens: Int { model.config.maxSeq }

    init(model: InlyModel, tokenizer: InlyTokenizer) {
        self.model = model
        self.tokenizer = tokenizer
    }

    func prewarm() {}

    func estimateTokens(_ text: String) async -> Int { tokenizer.encode(text).count }

    func reply(to message: String, context: CompanionContext) -> AsyncThrowingStream<String, Error> {
        let model = model
        let tokenizer = tokenizer
        let recent = context.recent.map { ($0.role == .me ? "user" : "assistant", $0.text) }
        return AsyncThrowingStream { continuation in
            let task = Task.detached {
                do {
                    var messages = recent
                    messages.append(("user", message))
                    let prompt = tokenizer.renderChat(messages: messages)
                    let ids = try model.sample(prompt: prompt, count: 128, temperature: 0.7, topP: 0.9, seed: UInt64.random(in: 1...UInt64.max))
                    let text = tokenizer.decode(ids)
                    // TODO: Screen this text before it reaches the user. CompanionSession.routeEngine
                    // swaps back to built-in replies before every reply, and InlySIUnsureGate.screen has no caller.
                    continuation.yield(text)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func summarize(_ turns: [CompanionTurn], into previous: String) async throws -> String { previous }

    func classify(_ error: Error) -> CompanionFailure { .other }
}
#endif
