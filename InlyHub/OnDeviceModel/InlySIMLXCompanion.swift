// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public app and Inly Admin. CompanionModel backed by the bundled MLX model plus the "I'm unsure" gate.
// Used on phones without Apple Intelligence (like iPhone 14). Never downloads anything; nothing leaves the phone.
// Errors never surface as a failed turn: if the model can't load or memory is tight, Basic answers instead.

#if canImport(MLX)
import Foundation

@MainActor
final class InlySIMLXCompanion: CompanionModel {
    private let core = InlySIEngineCore.shared
    private var loaded = false
    private var loading: Task<Bool, Never>?
    private let basic = RuleCompanion()

    var readiness: CompanionReadiness { .ready }
    var backend: CompanionBackend { .mlx }
    var contextTokens: Int { 4096 }

    func prewarm() { _ = ensureLoaded() }

    @discardableResult
    private func ensureLoaded() -> Task<Bool, Never> {
        if let loading { return loading }
        let core = self.core
        let t = Task.detached(priority: .userInitiated) { await core.load() }
        loading = t
        return t
    }

    func estimateTokens(_ text: String) async -> Int {
        let n = await core.encode(text).count
        return n > 0 ? n : Int((Double(text.count) / 3.2).rounded(.up))
    }

    func reply(to message: String, context: CompanionContext) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let work = Task { @MainActor in
                let started = Date()
                // 1-2. Crisis flow and the racism rule always run first. The probe and the model can't override them.
                if let first = InlySIUnsureGate.safety(message) {
                    let text: String
                    if case .racism(let line) = first { text = line } else { text = CrisisResource.storedText }
                    #if INLY_ADMIN
                    AdminEngineDiagnostics.shared.record(engine: .mlx, route: first, score: nil, threshold: nil, ms: Date().timeIntervalSince(started) * 1000)
                    #endif
                    continuation.yield(text)
                    continuation.finish()
                    return
                }
                // Basic mode fallback: no room to load, or the model failed to load. Basic answers this turn and the rest of the launch.
                if !InlySIEngineCoreState.loaded, !InlySIEngine.canRun {
                    await self.forwardBasic(message, context, continuation)
                    return
                }
                let ok = await self.ensureLoaded().value
                if !ok {
                    InlySIEngine.disable("model failed to load")
                    await self.forwardBasic(message, context, continuation)
                    return
                }
                InlySIEngineCoreState.loaded = true
                let meta = await self.core.probeMeta
                let score: Float? = ok ? await self.core.score(message) : nil
                let probeMs = Date().timeIntervalSince(started) * 1000
                let threshold = meta?.threshold ?? 0.5
                // 3. The gate: low value -> ask one clarifying question, or Basic's own math answer.
                let decision = InlySIUnsureGate.decide(message: message, score: score, threshold: threshold) { CompanionPractical.answer($0) }
                switch decision.route {
                case .crisis:
                    continuation.yield(CrisisResource.storedText)
                case .racism(let line), .hedge(let line), .basic(let line):
                    continuation.yield(line)
                case .answer:
                    let system = Self.system(context)
                    let turns = context.recent.suffix(6).map { (user: $0.role == .me, text: String($0.text.prefix(400))) }
                    await self.core.resetPeak()
                    // The reply screen runs on every partial too (on the main actor, in order), so nothing unscreened is ever shown.
                    let (partials, feed) = AsyncStream<String>.makeStream(bufferingPolicy: .bufferingNewest(1))
                    let shower = Task { @MainActor in
                        for await partial in partials {
                            let clean = partial.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !clean.isEmpty, let shown = InlySIUnsureGate.screen(reply: clean, message: message) { continuation.yield(shown) }
                        }
                    }
                    let gen = await self.core.generate(system: system, turns: Array(turns), message: message) { partial in
                        feed.yield(partial)
                    }
                    feed.finish()
                    await shower.value
                    var route = decision.route
                    let final: String
                    if let gen, let clean = InlySIUnsureGate.screen(reply: gen.text, message: message) {
                        final = clean
                    } else {
                        final = CompanionPractical.answer(message) ?? InlySIUnsureGate.hedge(for: message)
                        route = .basic(final)
                    }
                    continuation.yield(final)
                    #if INLY_ADMIN
                    AdminEngineDiagnostics.shared.record(engine: .mlx, route: route, score: score, threshold: threshold,
                        ms: Date().timeIntervalSince(started) * 1000, probeMs: probeMs,
                        tokensPerSecond: gen?.tokensPerSecond, peakMB: gen?.peakMemoryMB)
                    #else
                    _ = route
                    #endif
                    continuation.finish()
                    return
                }
                #if INLY_ADMIN
                AdminEngineDiagnostics.shared.record(engine: .mlx, route: decision.route, score: score, threshold: threshold,
                    ms: Date().timeIntervalSince(started) * 1000, probeMs: probeMs, tokensPerSecond: nil, peakMB: nil)
                #else
                _ = probeMs
                #endif
                continuation.finish()
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }

    /// Basic's own reply, streamed through unchanged.
    private func forwardBasic(_ message: String, _ context: CompanionContext, _ continuation: AsyncThrowingStream<String, Error>.Continuation) async {
        do {
            for try await chunk in basic.reply(to: message, context: context) { continuation.yield(chunk) }
            continuation.finish()
        } catch {
            continuation.finish(throwing: error)
        }
    }

    private static func system(_ context: CompanionContext) -> String {
        var s = InlySIPersona.mlx
        if IntroMemory.hasSavedName { s += " The user's name is " + IntroMemory.savedName + "; use it sparingly." }
        let memory = context.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !memory.isEmpty { s += " Earlier in this chat: " + String(memory.prefix(400)) }
        return s
    }

    func summarize(_ turns: [CompanionTurn], into previous: String) async throws -> String {
        try await basic.summarize(turns, into: previous)
    }

    func classify(_ error: Error) -> CompanionFailure { .other }
}
#endif
