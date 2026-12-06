// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// The standalone unit scripts (activity, chat style, home pull, relay, next step) run under xcodebuild test.

import XCTest

nonisolated final class StandaloneHostTests: XCTestCase {
    func testActivityCenter() async {
        let failures = await ActivityCenterChecks.run()
        XCTAssertEqual(failures, 0)
    }

    func testCompanionChatStyle() async {
        let failures = await CompanionChatStyleChecks.run()
        XCTAssertEqual(failures, 0)
    }

    func testHomePull() async {
        let failures = await HomePullChecks.run()
        XCTAssertEqual(failures, 0)
    }

    func testAgeGate() {
        XCTAssertEqual(InlyAgeGateChecks.run(), 0)
    }

    func testRelayConfig() async {
        let failures = await InlyRelayConfigChecks.run()
        XCTAssertEqual(failures, 0)
    }

    func testNextStep() async {
        let failures = await NextStepChecks.run()
        XCTAssertEqual(failures, 0)
    }
}
