// The expected bundle hash is compiled into the app. It is not read from the bundle.
// Empty means the hash is missing: do not load, and stay on built-in replies.
// Admin does not link this package. The gate stays out of that target.
#if !INLY_ADMIN
import Foundation
#if canImport(InlySIRuntime)
import InlySIRuntime
#endif
#if canImport(os)
import os
#endif
#if canImport(Darwin)
import Darwin
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS))
import Synchronization
#endif

enum InlySIModelPin {
    nonisolated static let bundleSHA256 = ""
}

struct InlySIModelGateSnapshot: Sendable, Equatable {
    var checks = 0
    var loads = 0
    var offMainThread = false
    var logLine = ""
    var loaded = false
    /// True only when the loaded bundle came in through the DEBUG smoke path.
    var testModel = false
}

private struct InlySIModelGateState: Sendable {
    var started = false
    var checks = 0
    var loads = 0
    var offMainThread = false
    var testModel = false
    var verdict: InlyBundleVerdict?
    var model: InlyModel?
    var tokenizer: InlyTokenizer?
}

#if DEBUG && !INLY_ADMIN
/// DEBUG only. A bundle on disk, such as the 5M smoke model, whose replies are nonsense.
/// The weights are not in the repo. Both the path and the pin have to be set, and the hash is checked before load.
/// Release builds do not compile this. The public pin stays empty, so public Hub stays on built-in replies.
enum InlySITestBundle {
    nonisolated static func request() -> (url: URL, sha: String)? {
        let env = ProcessInfo.processInfo.environment
        let args = ProcessInfo.processInfo.arguments
        func take(_ key: String) -> String? {
            if let value = env[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return value
            }
            let flag = "-" + key
            guard let index = args.firstIndex(of: flag) else { return nil }
            let next = args.index(after: index)
            guard next < args.endIndex else { return nil }
            let value = args[next].trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
        guard let path = take("INLY_SI_TEST_BUNDLE"), let sha = take("INLY_SI_TEST_SHA256") else { return nil }
        return (URL(fileURLWithPath: path, isDirectory: true), sha)
    }
}
#endif

/// One check per launch, off the main thread. The caller does not wait, and nothing is shown.
/// Apple keeps this state in an OSAllocatedUnfairLock. The other lock is only the Linux test host.
enum InlySIModelGate {
    #if os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
    nonisolated private static let state = OSAllocatedUnfairLock(initialState: InlySIModelGateState())
    #else
    nonisolated private static let state = Mutex(InlySIModelGateState())
    #endif

    nonisolated private static func withState<T: Sendable>(_ body: @Sendable (inout InlySIModelGateState) -> T) -> T {
        state.withLock { value in
            body(&value)
        }
    }

    nonisolated static func startOnce() {
        #if DEBUG && !INLY_ADMIN
        // The smoke bundle is used only while the pin is empty. Setting the pin is how a trained model takes this path.
        let pinned = InlySIModelPin.bundleSHA256.trimmingCharacters(in: .whitespacesAndNewlines)
        if let test = InlySITestBundle.request(),
           InlyChatRouting.usesSmokeBundle(pinIsEmpty: pinned.isEmpty, testRequested: true) {
            start(pin: test.sha, bundle: test.url, testModel: true)
            return
        }
        #endif
        start(pin: InlySIModelPin.bundleSHA256, bundle: Bundle.main.url(forResource: "InlySIModel", withExtension: "bundle"))
    }

    /// Empty pin refuses before any background work. A real pin checks and loads once, off the main thread.
    /// `testModel` marks the DEBUG smoke bundle. Its replies are labeled in the chat, and it is not the trained model.
    nonisolated static func start(pin: String, bundle: URL?, testModel: Bool = false) {
        let begin = withState { value -> Bool in
            if value.started { return false }
            value.started = true
            value.testModel = testModel
            return true
        }
        guard begin else { return }
        let pinned = pin.trimmingCharacters(in: .whitespacesAndNewlines)
        let pinMissing = pinned.count != 64 || !pinned.allSatisfy(\.isHexDigit)
        if pinMissing {
            let verdict = InlyBundleCheck.verify(bundle: bundle, expectedSHA256: pin)
            withState { value in
                value.checks += 1
                value.verdict = verdict
                value.testModel = false
            }
            record(verdict.logLine)
            noteReady()
            return
        }
        Task.detached(priority: .utility) {
            // pthread_main_np() is non-zero on the main thread. Zero means this check is off it.
            #if canImport(Darwin)
            let offMain = pthread_main_np() == 0
            #else
            let offMain = !Thread.isMainThread
            #endif
            let verdict = InlyBundleCheck.verify(bundle: bundle, expectedSHA256: pin)
            var loadedModel: InlyModel?
            var loadedWords: InlyTokenizer?
            if case .verified(let verified) = verdict,
               let model = try? InlyModel(verified: verified),
               let tokenizerData = verified.files["tokenizer.json"],
               let tokenizer = try? InlyTokenizer(json: tokenizerData) {
                loadedModel = model
                loadedWords = tokenizer
            } else if case .verified = verdict {
                record("model=basic reason=load-failed")
            }
            let model = loadedModel
            let words = loadedWords
            let didLoad = model != nil && words != nil
            withState { value in
                value.checks += 1
                value.offMainThread = offMain
                value.verdict = verdict
                value.model = model
                value.tokenizer = words
                if didLoad { value.loads += 1 }
            }
            if loadedModel != nil {
                record(verdict.logLine)
            } else if case .refused = verdict {
                record(verdict.logLine)
            }
            noteReady()
        }
    }

    /// Asks the open chat to read the gate again. Nothing in this notice is the prompt or the reply.
    nonisolated private static func noteReady() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Notification.Name("inly.si.availabilityChanged"), object: nil)
        }
    }

    nonisolated private static func record(_ line: String) {
        #if canImport(os)
        InlySIEngine.log.info("\(line, privacy: .public)")
        #else
        InlySIEngine.note(line)
        #endif
    }

    nonisolated static func snapshot() -> InlySIModelGateSnapshot {
        withState { value in
            let loaded = value.model != nil && value.tokenizer != nil
            return InlySIModelGateSnapshot(
                checks: value.checks,
                loads: value.loads,
                offMainThread: value.offMainThread,
                logLine: value.verdict?.logLine ?? "",
                loaded: loaded,
                testModel: loaded && value.testModel
            )
        }
    }

    nonisolated static func resetForTests() {
        withState { value in
            value = InlySIModelGateState()
        }
    }

    @MainActor
    static func companion() -> (any CompanionModel)? {
        let pair = withState { ($0.model, $0.tokenizer) }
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
        let system = context.system.trimmingCharacters(in: .whitespacesAndNewlines)
        return AsyncThrowingStream { continuation in
            let task = Task.detached {
                do {
                    var messages = recent
                    messages.append(("user", message))
                    let prompt = tokenizer.renderChat(messages: messages, system: system.isEmpty ? nil : system)
                    let ids = try model.sample(prompt: prompt, count: 128, temperature: 0.7, topP: 0.9, seed: UInt64.random(in: 1...UInt64.max))
                    let stop = ids.firstIndex(where: { $0 == tokenizer.eos || $0 == tokenizer.endOfTurn }) ?? ids.count
                    let text = tokenizer.decode(Array(ids[..<stop]))
                    // Screened by the session before it is shown. The prompt and this text are not logged.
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
