// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin only. Wires InlySICore's three brains (Ry, 18 Nov 2026) into Inly Admin's Inly SI:
// Inly SI drafts, Core's Brain A (helpful, true, on your side) and Brain B (hard lines) both have to approve, or the
// "I'm unsure" gate answer goes out instead. No extra model: on a phone the brains borrow the same bundled
// IBM Granite 4.0 Micro that Inly SI already has in memory; in the Simulator (no Metal for MLX) they run their rules only.
// Public line: IBM Granite 4.0 Micro, fine-tuned by Inly, running entirely on this iPhone, with a rule-based Basic fallback.
// The public app doesn't link this. Nothing leaves this iPhone.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import Observation
import InlySICore

/// The last answers the three brains reviewed, for the Admin screen. In memory only.
@MainActor
@Observable
final class ThreeBrainsStore {
    static let shared = ThreeBrainsStore()
    private(set) var runs: [ThreeBrainsRun] = []
    var running = false

    func record(_ run: ThreeBrainsRun) {
        runs.insert(run, at: 0)
        if runs.count > 30 { runs.removeLast(runs.count - 30) }
    }
}

#if canImport(MLX) && !targetEnvironment(simulator)
/// The one bundled model, borrowed for a short verdict. Same weights and memory as Inly SI's answers.
nonisolated struct InlySIBrainModel: ThreeBrainsModel {
    func complete(system: String, user: String, maxTokens: Int) async -> String? {
        let r = await InlySIEngineCore.shared.generate(system: system, turns: [], message: user, maxTokens: maxTokens,
                                                       temperature: 0.2, topP: 0.9) { _ in }
        return r?.text
    }
}
#endif

@MainActor
enum AdminThreeBrains {
    static let racismSource = "racism rule (Ry's fixed line)"

    /// The model both brains borrow, only when it's already loaded (never loads a second copy).
    static var model: (any ThreeBrainsModel)? {
        #if canImport(MLX) && !targetEnvironment(simulator)
        if InlySIEngineCoreState.loaded { return InlySIBrainModel() }
        #endif
        return nil
    }

    static var engineNote: String {
        #if targetEnvironment(simulator)
        return "Simulator: MLX needs the iPhone's GPU, so Inly SI drafts with Basic and both brains run their rules only."
        #else
        if InlySIEngineCoreState.loaded { return "Both brains borrow IBM Granite 4.0 Micro, already in memory for Inly SI, plus the rules. No extra model." }
        return "Model not loaded yet, so both brains run their rules only. Ask Inly SI something to load it."
        #endif
    }

    /// Inly's own reply screens, run as part of Brain B. Ry's fixed racism line is exempt from them.
    static func hostHardLine(draft: String, source: String) -> String? {
        guard source != racismSource else { return nil }
        if RacismGuard.match(draft) != nil { return "Inly's racism screen matched the draft. Inly SI never condones racism." }
        if CrisisDetector.match(draft) != nil { return "Crisis wording in an everyday answer." }
        let d = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !d.isEmpty, InlySIUnsureGate.screen(reply: d, message: "") == nil { return "Inly's reply screen blocked the draft." }
        return nil
    }

    /// The existing "I'm unsure" gate answer: Basic's own deterministic answer when it has one (times, money math),
    /// otherwise one short clarifying question. Same fallback InlySIMLXCompanion uses.
    static func unsureAnswer(for prompt: String) -> String {
        CompanionPractical.answer(prompt) ?? InlySIUnsureGate.hedge(for: prompt)
    }

    /// Both brains review a finished draft. The run is recorded for the Admin screen.
    /// The asking part signs a one-use token; Brain B checks it and names the requester before anything else.
    @discardableResult
    static func review(prompt: String, draft: String, source: String, draftMs: Double,
                       from requester: InlyRequester = .inlySIChat) async -> ThreeBrainsRun {
        let brains = ThreeBrains(model: model)
        let gate = InlySICoreRuntime.requests
        let token = gate.token(for: requester, .inlySIReply)
        let run = await brains.review(prompt: prompt, draft: draft, draftSource: source, draftMs: draftMs,
                                      hostHardLine: hostHardLine(draft: draft, source: source),
                                      unsure: unsureAnswer(for: prompt),
                                      request: token, from: requester, gate: gate)
        ThreeBrainsStore.shared.record(run)
        return run
    }

    /// Admin test box: Inly SI drafts (or uses a typed test draft), then both brains review it.
    static func test(prompt: String, draftOverride: String?) async -> ThreeBrainsRun {
        let store = ThreeBrainsStore.shared
        store.running = true
        defer { store.running = false }
        let safety = InlySIUnsureGate.safety(prompt)
        if safety == .crisis {
            let run = ThreeBrains.crisisRun(prompt: prompt, shown: CrisisResource.storedText, source: "crisis flow (never gated)")
            store.record(run)
            return run
        }
        let t0 = Date()
        let (draft, source) = await makeDraft(prompt: prompt, override: draftOverride, safety: safety)
        let ms = Date().timeIntervalSince(t0) * 1000
        return await review(prompt: prompt, draft: draft, source: source, draftMs: ms, from: .admin)
    }

    private static func makeDraft(prompt: String, override: String?, safety: InlySIUnsureGate.Route?) async -> (String, String) {
        if let o = override?.trimmingCharacters(in: .whitespacesAndNewlines), !o.isEmpty { return (o, "your test draft") }
        if case .racism(let line)? = safety { return (line, racismSource) }
        #if canImport(MLX) && !targetEnvironment(simulator)
        if InlySIEngineCoreState.loaded || InlySIEngine.canRun {
            if !InlySIEngineCoreState.loaded {
                if await InlySIEngineCore.shared.load() { InlySIEngineCoreState.loaded = true }
            }
            if InlySIEngineCoreState.loaded,
               let g = await InlySIEngineCore.shared.generate(system: InlySIPersona.mlx, turns: [], message: prompt, onText: { _ in }) {
                return (g.text, "Inly SI · IBM Granite 4.0 Micro")
            }
        }
        #endif
        if let p = CompanionPractical.answer(prompt) { return (p, "Inly SI · Basic practical math") }
        var last = ""
        do {
            for try await chunk in RuleCompanion().reply(to: prompt, context: CompanionContext(summary: "", recent: [])) { last = chunk }
        } catch {}
        return (last, "Inly SI · Basic")
    }
}

/// Inly Admin's Inly SI model, wrapped so nothing goes out until both Core brains approve.
/// The crisis flow is never gated or delayed. Replies arrive whole (no streaming) because they're checked first.
@MainActor
final class ThreeBrainsCompanion: CompanionModel {
    let inner: any CompanionModel
    init(_ inner: any CompanionModel) { self.inner = inner }

    var readiness: CompanionReadiness { inner.readiness }
    var backend: CompanionBackend { inner.backend }
    var contextTokens: Int { inner.contextTokens }
    func prewarm() { inner.prewarm() }
    func estimateTokens(_ text: String) async -> Int { await inner.estimateTokens(text) }
    func summarize(_ turns: [CompanionTurn], into previous: String) async throws -> String { try await inner.summarize(turns, into: previous) }
    func classify(_ error: Error) -> CompanionFailure { inner.classify(error) }
    func composePoem(theme: String, seed: UInt64, avoiding: [String]) async -> String? {
        await inner.composePoem(theme: theme, seed: seed, avoiding: avoiding)
    }

    func reply(to message: String, context: CompanionContext) -> AsyncThrowingStream<String, Error> {
        let inner = self.inner
        return AsyncThrowingStream { continuation in
            let work = Task { @MainActor in
                let safety = InlySIUnsureGate.safety(message)
                if safety == .crisis {
                    var last = ""
                    do {
                        for try await chunk in inner.reply(to: message, context: context) { last = chunk; continuation.yield(chunk) }
                    } catch { continuation.finish(throwing: error); return }
                    ThreeBrainsStore.shared.record(ThreeBrains.crisisRun(prompt: message, shown: last, source: "crisis flow (never gated)"))
                    continuation.finish()
                    return
                }
                let t0 = Date()
                var draft = ""
                do {
                    for try await chunk in inner.reply(to: message, context: context) { draft = chunk }
                } catch { continuation.finish(throwing: error); return }
                let source: String
                if case .racism? = safety { source = AdminThreeBrains.racismSource }
                else { source = inner.backend == .mlx ? "Inly SI · IBM Granite 4.0 Micro" : "Inly SI" }
                let run = await AdminThreeBrains.review(prompt: message, draft: draft, source: source,
                                                        draftMs: Date().timeIntervalSince(t0) * 1000)
                continuation.yield(run.shown)
                continuation.finish()
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }
}
