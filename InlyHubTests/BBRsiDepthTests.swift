// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// TestFlight 271081 crash (Nov 29): Enough after a session that went past depth 2 (public Deeper has no cap)
// trapped in BBRsi.advantages (critic[3], index out of range) via policyRefine. Depths past 2 now count as 2.

import XCTest
@testable import InlyHub

nonisolated final class BBRsiDepthTests: XCTestCase {
    private let deepTurns = [
        BBTurn(depth: 0, action: .deeper), BBTurn(depth: 1, action: .deeper), BBTurn(depth: 2, action: .deeper),
        BBTurn(depth: 3, action: .deeper), BBTurn(depth: 4, action: .stay), BBTurn(depth: 4, action: .enough),
    ]

    @MainActor func testEnoughPastDepthTwoDoesNotTrapInEveryStage() {
        for stage in [BBStage.base, .rsr1, .rpr1, .rsr2, .rpr2] {
            var book = BBBook.fresh()
            book.stage = stage
            let next = BBRsi.finish(book, turns: deepTurns, verified: true)
            XCTAssertEqual(next.logits.count, 3)
            XCTAssertEqual(next.critic.count, 3)
            XCTAssertTrue(next.logits.allSatisfy { $0.count == 3 && $0.allSatisfy(\.isFinite) })
            XCTAssertTrue(next.critic.allSatisfy(\.isFinite))
        }
    }

    @MainActor func testDeepTurnsTrainTheDeepestRow() {
        var book = BBBook.fresh()
        book.stage = .rsr1
        let next = BBRsi.finish(book, turns: deepTurns, verified: true)
        XCTAssertNotEqual(next.critic[2], book.critic[2])
        XCTAssertEqual(next.stage, .rpr1)
    }

    @MainActor func testStayThenEnoughAtSurfaceStillLearns() {
        let next = BBRsi.finish(.fresh(), turns: [BBTurn(depth: 0, action: .stay), BBTurn(depth: 0, action: .enough)], verified: true)
        XCTAssertEqual(next.stage, .rsr1)
    }
}
