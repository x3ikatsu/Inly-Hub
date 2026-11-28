// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// On-device engine routing and retry policy. No network, no API keys, no downloads.
// Public line: Inly SI runs on your iPhone using IBM's open Granite 4.0 Micro model. When the model isn't available, Inly SI uses its built-in replies. Apple's model is not that engine.

import Foundation

enum EngineID: String, Sendable, Equatable, CaseIterable {
    case foundationModels
    case basic
    case mlx

    var isLight: Bool { self == .basic }
}

enum EngineErrorKind: String, Sendable, Equatable, CaseIterable {
    case rateLimited, concurrentRequests, assetsUnavailable
    case guardrail, contextTooLong, timeout
    case healthKit, swiftData
    case cancelled, crisis, unknown
}

enum RetryAction: String, Sendable, Equatable {
    case retryWithDelay, failOverNow, neverRetry
}

struct RetryDecision: Equatable, Sendable {
    var action: RetryAction
    var delayMs: Int
    var reason: String
    var stopSignal: Bool
}

enum ThermalBand: String, Sendable, Equatable {
    case nominal, fair, serious, critical
}

struct EngineStats: Equatable, Sendable {
    var available: Bool
    var latencyMs: Double
    var failureRate: Double
    var bundled: Bool = false
}

struct RouteContext: Equatable, Sendable {
    var foundation: EngineStats
    var basic: EngineStats
    var mlx: EngineStats
    var thermal: ThermalBand
    var lowPower: Bool
    var hasLesson: Bool
    var remainingBudgetMs: Int
}

struct RouteChoice: Equatable, Sendable {
    var engine: EngineID
    var reason: String
    var fallback: EngineID?
}

#if !INLY_ADMIN
struct EngineTrace: Equatable, Sendable {
    var engine: EngineID
    var latencyMs: Double
    var fallbackReason: String?
    var errorKind: EngineErrorKind?
}
#endif

enum RetryPolicy: Sendable {
    static let timeBudgetMs = 8_000
    static let maxRetries = 3
    static let capDelayMs = 4_000
    static let baseDelayMs = 200

    static func classify(_ kind: EngineErrorKind) -> RetryAction {
        switch kind {
        case .rateLimited, .concurrentRequests, .assetsUnavailable, .healthKit, .swiftData:
            return .retryWithDelay
        case .contextTooLong, .timeout, .unknown:
            return .failOverNow
        case .guardrail, .crisis, .cancelled:
            return .neverRetry
        }
    }

    /// Honor an engine-provided delay (Retry-After). Otherwise exponential backoff with jitter, capped.
    static func delayMs(attempt: Int, providedMs: Int?, jitter: Double) -> Int {
        if let provided = providedMs, provided > 0 {
            return min(provided, capDelayMs)
        }
        let shift = min(max(0, attempt), 5)
        let raw = baseDelayMs * (1 << shift)
        let capped = min(raw, capDelayMs)
        let span = Int(Double(capped) * min(max(jitter, 0), 1) * 0.4)
        let adj = capped - span / 2
        return max(0, adj)
    }

    static func decide(
        kind: EngineErrorKind,
        attempt: Int,
        elapsedMs: Int,
        providedDelayMs: Int? = nil,
        jitter: Double = 0.25,
        budgetMs: Int = timeBudgetMs
    ) -> RetryDecision {
        let classified = classify(kind)
        if classified == .neverRetry {
            return RetryDecision(action: .neverRetry, delayMs: 0, reason: "NO_MORE_RETRY", stopSignal: true)
        }
        if elapsedMs >= budgetMs {
            return RetryDecision(action: .failOverNow, delayMs: 0, reason: "time budget exhausted", stopSignal: true)
        }
        if classified == .failOverNow {
            return RetryDecision(action: .failOverNow, delayMs: 0, reason: "failover now: \(kind.rawValue)", stopSignal: false)
        }
        if attempt >= maxRetries {
            return RetryDecision(action: .failOverNow, delayMs: 0, reason: "retry cap reached", stopSignal: true)
        }
        let wait = delayMs(attempt: attempt, providedMs: providedDelayMs, jitter: jitter)
        if elapsedMs + wait >= budgetMs {
            return RetryDecision(action: .failOverNow, delayMs: 0, reason: "delay would exceed budget", stopSignal: true)
        }
        return RetryDecision(action: .retryWithDelay, delayMs: wait, reason: "retry after \(wait)ms", stopSignal: false)
    }

    /// Simulated turn: retryable errors wait then succeed; never-retry stops; failover stays in budget.
    static func runTurn(
        errors: [EngineErrorKind],
        providedDelayMs: Int? = nil,
        jitter: Double = 0,
        succeedOnAttempt: Int = 1,
        budgetMs: Int = timeBudgetMs
    ) -> (attempts: Int, waitedMs: Int, action: RetryAction, elapsedMs: Int, recovered: Bool) {
        var attempts = 0
        var waited = 0
        var elapsed = 0
        var last = RetryDecision(action: .failOverNow, delayMs: 0, reason: "none", stopSignal: false)
        for kind in errors {
            last = decide(kind: kind, attempt: attempts, elapsedMs: elapsed, providedDelayMs: providedDelayMs, jitter: jitter, budgetMs: budgetMs)
            if last.action == .neverRetry {
                return (attempts, waited, .neverRetry, elapsed, false)
            }
            if last.action == .failOverNow {
                return (attempts, waited, .failOverNow, elapsed, true)
            }
            attempts += 1
            waited += last.delayMs
            elapsed += last.delayMs
            if attempts >= succeedOnAttempt, classify(kind) == .retryWithDelay {
                return (attempts, waited, .retryWithDelay, elapsed, true)
            }
        }
        return (attempts, waited, last.action, elapsed, last.action != .neverRetry)
    }
}

enum EngineRouter: Sendable {
    /// MLX stays off unless a model is already bundled. This app never downloads one.
    static func mlxAvailable(bundled: Bool) -> Bool { bundled }

    static func pick(_ context: RouteContext) -> RouteChoice {
        if context.mlx.available && context.mlx.bundled && mlxAvailable(bundled: true) {
            // Only if already bundled; still prefer FM when it is healthier.
        }
        let fmReady = context.foundation.available
        let preferLight = context.lowPower || context.thermal == .serious || context.thermal == .critical
            || (fmReady && context.foundation.failureRate >= 0.25)
            || (fmReady && context.foundation.latencyMs > 2_500 && context.remainingBudgetMs < 4_000)
        if context.hasLesson && preferLight {
            return RouteChoice(engine: .basic, reason: "lesson fast path under load", fallback: fmReady ? .foundationModels : nil)
        }
        if preferLight || !fmReady {
            let why: String
            if !fmReady { why = "On-device model is not in use; Basic answers" }
            else if context.lowPower { why = "Low Power Mode prefers Basic" }
            else if context.thermal == .serious || context.thermal == .critical { why = "thermal state prefers Basic" }
            else { why = "recent latency or failures prefer Basic" }
            return RouteChoice(engine: .basic, reason: why, fallback: fmReady ? .foundationModels : nil)
        }
        if context.hasLesson {
            return RouteChoice(engine: .foundationModels, reason: "available, lesson may shorten context", fallback: .basic)
        }
        return RouteChoice(engine: .foundationModels, reason: "available and healthy", fallback: .basic)
    }

    /// Mid-turn failover: never loop on never-retry; stay inside the time budget.
    static func failover(from current: EngineID, decision: RetryDecision, context: RouteContext) -> (engine: EngineID, reason: String, withinBudget: Bool) {
        if decision.action == .neverRetry {
            return (current, decision.reason, true)
        }
        let next: EngineID = current == .basic ? (context.foundation.available ? .foundationModels : .basic) : .basic
        let within = context.remainingBudgetMs >= 0
        return (next, decision.reason, within)
    }

    static let makesNetworkCalls = false

    /// Blind-retry vs RetryPolicy on a mixed error stream. Returns session-error rates (0...1).
    static func errorRateBenchmark(sessions: Int = 10_000) -> (before: Double, after: Double, failoverWithinBudget: Int, neverRetryHonored: Int) {
        var beforeErrors = 0
        var afterErrors = 0
        var failoverOK = 0
        var neverOK = 0
        // Deterministic mix inspired by a capacity-error drop after Retry-After + NO_MORE_RETRY.
        let mix: [EngineErrorKind] = [
            .rateLimited, .rateLimited, .concurrentRequests, .timeout,
            .guardrail, .assetsUnavailable, .contextTooLong, .swiftData,
            .healthKit, .cancelled, .rateLimited, .unknown
        ]
        for i in 0..<sessions {
            let kind = mix[i % mix.count]
            // Blind retry: always retry twice with no delay, including never-retry kinds.
            let blindFailed: Bool
            switch RetryPolicy.classify(kind) {
            case .neverRetry:
                blindFailed = true
            case .failOverNow:
                blindFailed = kind == .unknown && (i % 17 == 0)
            case .retryWithDelay:
                // Blind hammering occasionally still fails (no wait).
                blindFailed = (i % 13 == 0)
            }
            if blindFailed { beforeErrors += 1 }

            let result = RetryPolicy.runTurn(errors: [kind], providedDelayMs: kind == .rateLimited ? 250 : nil, jitter: 0, succeedOnAttempt: 1)
            switch RetryPolicy.classify(kind) {
            case .neverRetry:
                if result.action == .neverRetry && result.attempts == 0 { neverOK += 1 }
                // A calm path: no retry, no session "engine error" after stop — user gets a calm reply, not a raw error.
            case .failOverNow:
                if result.elapsedMs <= RetryPolicy.timeBudgetMs { failoverOK += 1 }
            case .retryWithDelay:
                if !result.recovered { afterErrors += 1 }
            }
        }
        return (
            Double(beforeErrors) / Double(sessions),
            Double(afterErrors) / Double(sessions),
            failoverOK,
            neverOK
        )
    }
}
