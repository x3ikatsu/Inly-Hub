// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin only. Simulator demo hook and the diagnostics that show which engine answered.
// Routing itself is shared with the public app: InlyHub/OnDeviceModel/InlySIEngine.swift.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import SwiftUI
import Observation

enum AdminEngine {
    /// DEBUG, Simulator only: MLX can't run in the iOS Simulator (no Metal GPU features it needs), so
    /// `-inlySIDemoScore <v>` runs the real gate with a probe score measured on the Mac, for screenshots.
    static var demoScore: Float? {
        #if DEBUG && targetEnvironment(simulator)
        if let s = UserDefaults.standard.string(forKey: "inlySIDemoScore"), let v = Float(s) { return v }
        #endif
        return nil
    }

    @MainActor
    static var mlxBundled: Bool {
        if demoScore != nil { return true }
        return InlySIEngine.isBundled
    }

    /// Admin factory hook (CompanionModels.make): MLX when Apple Intelligence isn't ready and the model is bundled.
    @MainActor
    static func makeModel(appleReady: Bool) -> (any CompanionModel)? {
        // Three brains (Ry, 18 Nov 2026): every Inly SI model answer in Admin is checked by Core's Brain A and Brain B
        // before it goes out; if they don't both approve, the "I'm unsure" answer goes out instead.
        if !appleReady, let score = demoScore { return ThreeBrainsCompanion(InlySIGateDemoCompanion(score: score)) }
        if appleReady { return nil }
        return InlySIEngine.makeModel().map { ThreeBrainsCompanion($0) }
    }

    @MainActor
    static func mlxStats() -> EngineStats {
        if demoScore != nil { return EngineStats(available: true, latencyMs: 1_500, failureRate: 0, bundled: true) }
        return InlySIEngine.mlxStats()
    }

    /// Foundation Models first; MLX + gate when it isn't available; Basic under load or as the last resort.
    @MainActor
    static func pick(_ context: RouteContext) -> RouteChoice { InlySIEngine.pick(context) }
}

/// DEBUG Simulator stand-in: the real crisis -> racism -> probe gate, with a recorded probe score.
@MainActor
final class InlySIGateDemoCompanion: CompanionModel {
    let score: Float
    private let basic = RuleCompanion()
    init(score: Float) { self.score = score }
    var readiness: CompanionReadiness { .ready }
    var backend: CompanionBackend { .mlx }
    var contextTokens: Int { 4096 }
    func prewarm() {}
    func estimateTokens(_ text: String) async -> Int { Int((Double(text.count) / 3.2).rounded(.up)) }
    func reply(to message: String, context: CompanionContext) -> AsyncThrowingStream<String, Error> {
        #if DEBUG
        let threshold: Float = UserDefaults.standard.string(forKey: "inlySIDemoThreshold").flatMap(Float.init) ?? 0.6558001637458801
        #else
        let threshold: Float = 0.6558001637458801
        #endif
        let d = InlySIUnsureGate.decide(message: message, score: score, threshold: threshold) { CompanionPractical.answer($0) }
        AdminEngineDiagnostics.shared.record(engine: .mlx, route: d.route, score: score, threshold: threshold, ms: 0)
        if d.route == .answer { return basic.reply(to: message, context: context) }
        let text: String
        switch d.route {
        case .hedge(let s), .basic(let s), .racism(let s): text = s
        default: text = CrisisResource.storedText
        }
        return AsyncThrowingStream { c in c.yield(text); c.finish() }
    }
    func summarize(_ turns: [CompanionTurn], into previous: String) async throws -> String { try await basic.summarize(turns, into: previous) }
    func classify(_ error: Error) -> CompanionFailure { .other }
}

@MainActor
@Observable
final class AdminEngineDiagnostics {
    static let shared = AdminEngineDiagnostics()

    struct Turn: Identifiable {
        let id = UUID()
        var at: Date
        var engine: EngineID
        var route: String
        var score: Float?
        var threshold: Float?
        var ms: Double
        var probeMs: Double?
        var tokensPerSecond: Double?
        var peakMB: Double?
    }

    var routeReason = "not routed yet"
    var routed: EngineID?
    var turns: [Turn] = []

    func noteRoute(_ choice: RouteChoice) {
        routed = choice.engine
        routeReason = choice.reason
        if choice.engine != .mlx { recordOther(engine: choice.engine, ms: 0) }
    }

    func record(engine: EngineID, route: InlySIUnsureGate.Route, score: Float?, threshold: Float?, ms: Double,
                probeMs: Double? = nil, tokensPerSecond: Double? = nil, peakMB: Double? = nil) {
        turns.insert(Turn(at: .now, engine: engine, route: route.label, score: score, threshold: threshold, ms: ms,
                          probeMs: probeMs, tokensPerSecond: tokensPerSecond, peakMB: peakMB), at: 0)
        if turns.count > 20 { turns.removeLast(turns.count - 20) }
    }

    /// For turns answered outside the MLX model (Foundation Models or Basic).
    func recordOther(engine: EngineID, ms: Double) {
        turns.insert(Turn(at: .now, engine: engine, route: "routed", score: nil, threshold: nil, ms: ms), at: 0)
        if turns.count > 20 { turns.removeLast(turns.count - 20) }
    }
}

extension EngineID {
    var adminName: String {
        switch self {
        case .foundationModels: return "Foundation Models"
        case .mlx: return "MLX · IBM Granite 4.0 Micro"
        case .basic: return "Basic"
        }
    }
}

/// Dashboard section: which engine is routed, which one answered each recent turn, and the gate's reading.
struct AdminEngineSection: View {
    @State private var diag = AdminEngineDiagnostics.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ENGINE")
                .font(AdminTheme.mono(10, weight: .semibold))
                .foregroundStyle(AdminTheme.dim)
            Text("\(diag.routed?.adminName ?? "—") · \(diag.routeReason)")
                .font(AdminTheme.text(13))
                .foregroundStyle(AdminTheme.fg)
            Text(AdminEngine.mlxBundled ? "On-device model bundled · never downloads" : "On-device model not in this build")
                .font(AdminTheme.mono(11))
                .foregroundStyle(AdminTheme.muted)
            ForEach(diag.turns.prefix(5)) { t in
                Text(line(t))
                    .font(AdminTheme.mono(11))
                    .foregroundStyle(t.route.hasPrefix("unsure") ? AdminTheme.lineHot : AdminTheme.muted)
            }
        }
        .accessibilityIdentifier("admin.engine")
    }

    private func line(_ t: AdminEngineDiagnostics.Turn) -> String {
        var s = "\(t.engine.adminName) · \(t.route)"
        if let v = t.score, let th = t.threshold { s += String(format: " · probe %.2f/%.2f", v, th) }
        s += String(format: " · %.0f ms", t.ms)
        if let r = t.tokensPerSecond { s += String(format: " · %.0f tok/s", r) }
        if let m = t.peakMB { s += String(format: " · %.0f MB", m) }
        return s
    }
}
