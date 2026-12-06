// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// On-device routing: built-in replies, and the retry policy stops when it should.

import XCTest
@testable import InlyHub

nonisolated final class EngineRoutingTests: XCTestCase {
    @MainActor
    private func context(budget: Int = 8_000) -> RouteContext {
        RouteContext(
            basic: EngineStats(available: true, latencyMs: 12, failureRate: 0),
            thermal: .nominal,
            lowPower: false,
            hasLesson: false,
            remainingBudgetMs: budget
        )
    }

    @MainActor
    func testRetryClassification() {
        XCTAssertEqual(RetryPolicy.classify(.rateLimited), .retryWithDelay)
        XCTAssertEqual(RetryPolicy.classify(.concurrentRequests), .retryWithDelay)
        XCTAssertEqual(RetryPolicy.classify(.timeout), .failOverNow)
        XCTAssertEqual(RetryPolicy.classify(.contextTooLong), .failOverNow)
        XCTAssertEqual(RetryPolicy.classify(.guardrail), .neverRetry)
        XCTAssertEqual(RetryPolicy.classify(.crisis), .neverRetry)
        XCTAssertEqual(RetryPolicy.classify(.cancelled), .neverRetry)
    }

    @MainActor
    func testNeverRetryStopsImmediately() {
        let decision = RetryPolicy.decide(kind: .guardrail, attempt: 0, elapsedMs: 0, jitter: 0)
        XCTAssertEqual(decision.action, .neverRetry)
        XCTAssertEqual(decision.delayMs, 0)
        XCTAssertTrue(decision.stopSignal)
        let turn = RetryPolicy.runTurn(errors: [.crisis], jitter: 0)
        XCTAssertEqual(turn.action, .neverRetry)
        XCTAssertEqual(turn.attempts, 0)
        XCTAssertFalse(turn.recovered)
    }

    @MainActor
    func testProvidedDelayAndTimeBudget() {
        let waited = RetryPolicy.decide(kind: .rateLimited, attempt: 0, elapsedMs: 0, providedDelayMs: 250, jitter: 0)
        XCTAssertEqual(waited.action, .retryWithDelay)
        XCTAssertEqual(waited.delayMs, 250)
        let exhausted = RetryPolicy.decide(kind: .rateLimited, attempt: 0, elapsedMs: RetryPolicy.timeBudgetMs, jitter: 0)
        XCTAssertEqual(exhausted.action, .failOverNow)
        XCTAssertTrue(exhausted.stopSignal)
        let capped = RetryPolicy.decide(kind: .rateLimited, attempt: RetryPolicy.maxRetries, elapsedMs: 0, jitter: 0)
        XCTAssertEqual(capped.action, .failOverNow)
    }

    @MainActor
    func testRouterStaysOnBuiltInReplies() {
        let choice = EngineRouter.pick(context())
        XCTAssertEqual(choice.engine, .basic)
        XCTAssertNil(choice.fallback)
        XCTAssertFalse(EngineRouter.makesNetworkCalls)
        let decision = RetryPolicy.decide(kind: .timeout, attempt: 0, elapsedMs: 0, jitter: 0)
        let failedOver = EngineRouter.failover(from: .basic, decision: decision, context: context())
        XCTAssertEqual(failedOver.engine, .basic)
        XCTAssertTrue(failedOver.withinBudget)
        let outOfBudget = EngineRouter.failover(from: .basic, decision: decision, context: context(budget: -1))
        XCTAssertFalse(outOfBudget.withinBudget)
    }
}
