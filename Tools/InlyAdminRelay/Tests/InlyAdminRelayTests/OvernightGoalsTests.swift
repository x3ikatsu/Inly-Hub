// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import Foundation
import Network
import XCTest
@testable import InlyAdminRelay

final class OvernightGoalsTests: XCTestCase {

    func testHardGateHoldsCrisisAndRacism() {
        let crisis = HardGate.check(files: ["InlyHub/Hub/CompanionCrisis.swift"], patch: "",
                                    buildPassed: true, evalPassed: true, smokePassed: true)
        XCTAssertTrue(crisis.held)
        XCTAssertTrue(crisis.reasonsLine.lowercased().contains("crisis"))
        let racism = HardGate.check(files: ["InlyHub/Hub/CompanionRacism.swift"], patch: "",
                                    buildPassed: true, evalPassed: true, smokePassed: true)
        XCTAssertTrue(racism.held)
        let privacy = HardGate.check(files: ["InlyHub/PrivacyInfo.xcprivacy"], patch: "",
                                     buildPassed: true, evalPassed: true, smokePassed: true)
        XCTAssertTrue(privacy.held)
    }

    func testHardGateHoldsNetworkAdd() {
        let patch = "--- a/InlyHub/Hub/CompanionView.swift\n+++ b/InlyHub/Hub/CompanionView.swift\n@@ -1 +1,2 @@\n keep\n+let t = URLSession.shared.dataTask(with: u)\n"
        let v = HardGate.check(files: ["InlyHub/Hub/CompanionView.swift"], patch: patch,
                               buildPassed: true, evalPassed: true, smokePassed: true)
        XCTAssertTrue(v.held)
        XCTAssertTrue(v.reasonsLine.lowercased().contains("network"))
    }

    func testHardGateHoldsFailedTests() {
        let v = HardGate.check(files: ["InlyHub/Hub/CalmBreathingView.swift"], patch: "",
                               buildPassed: false, evalPassed: true, smokePassed: true)
        XCTAssertTrue(v.held)
        XCTAssertTrue(v.reasonsLine.lowercased().contains("build"))
    }

    func testHardGateAllowsOrdinaryChange() {
        let patch = "--- a/InlyHub/Hub/CalmBreathingView.swift\n+++ b/InlyHub/Hub/CalmBreathingView.swift\n@@ -1 +1 @@\n-old\n+new\n"
        let v = HardGate.check(files: ["InlyHub/Hub/CalmBreathingView.swift"], patch: patch,
                               buildPassed: true, evalPassed: true, smokePassed: true)
        XCTAssertFalse(v.held)
    }

    func testGoalPlannerAppStoreAndSessions() {
        let g = GoalPlanner.makeGoal(text: "get Inly Hub App Store ready")
        XCTAssertGreaterThanOrEqual(g.items.count, 3)
        XCTAssertTrue(g.definitionOfDone.lowercased().contains("face id"))
        XCTAssertFalse(g.definitionOfDone.lowercased().contains("steady"))
        XCTAssertTrue(g.items.contains { $0.text.lowercased().contains("privacy") })
        let s = GoalPlanner.makeGoal(text: "make Your Sessions feel like Wattenberger's")
        XCTAssertTrue(s.items.contains { $0.text.lowercased().contains("persist") || $0.text.lowercased().contains("relaunch") })
        XCTAssertTrue(GoalPlanner.looksLikeGoal("get Inly Hub App Store ready"))
        XCTAssertFalse(GoalPlanner.looksLikeGoal("make the Calm screen title say Breathe"))
    }

    func testReplanStopsOnHardGate() {
        let g = GoalPlanner.makeGoal(text: "get Inly Hub App Store ready")
        let id = g.items[0].id
        let results = [id: StatusUpdate(id: id, state: "held", detail: "Touches PrivacyInfo.")]
        let next = GoalPlanner.replan(g, results: results)
        XCTAssertEqual(next.items[0].state, "held")
        XCTAssertNotNil(next.blockedReason)
        XCTAssertTrue(next.blockedReason!.lowercased().contains("waiting for you") || next.blockedReason!.lowercased().contains("privacy"))
    }

    func testArchGraphMarksTouchedFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("arch-\(UUID().uuidString)")
        let base = root.appendingPathComponent("base")
        let wc = root.appendingPathComponent("wc")
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        for d in [base, wc] {
            try FileManager.default.createDirectory(at: d.appendingPathComponent("InlyHub/Hub"), withIntermediateDirectories: true)
            try Data("import Foundation\nstruct CalmView {}\n".utf8)
                .write(to: d.appendingPathComponent("InlyHub/Hub/CalmView.swift"))
            try Data("import Foundation\nstruct HubRootView {}\n".utf8)
                .write(to: d.appendingPathComponent("InlyHub/Hub/HubRootView.swift"))
        }
        try Data("import Foundation\nstruct CalmView { var title = \"new\" }\n".utf8)
            .write(to: wc.appendingPathComponent("InlyHub/Hub/CalmView.swift"))
        let g = ArchGraphBuilder.build(base: base, workingCopy: wc, touched: ["InlyHub/Hub/CalmView.swift"])
        XCTAssertTrue(g.proposed.nodes.contains { $0.id.contains("CalmView") && $0.changed })
        XCTAssertFalse(g.current.nodes.contains { $0.changed })
    }

    func testLocalEndpointPolicy() {
        XCTAssertTrue(RelayServer.isAllowedEndpoint(.hostPort(host: .ipv4(IPv4Address("127.0.0.1")!), port: 1)))
        XCTAssertTrue(RelayServer.isAllowedEndpoint(.hostPort(host: .ipv4(IPv4Address("192.168.1.20")!), port: 1)))
        XCTAssertTrue(RelayServer.isAllowedEndpoint(.hostPort(host: .ipv4(IPv4Address("10.0.0.4")!), port: 1)))
        XCTAssertTrue(RelayServer.isAllowedEndpoint(.hostPort(host: .ipv4(IPv4Address("169.254.1.1")!), port: 1)))
        XCTAssertFalse(RelayServer.isAllowedEndpoint(.hostPort(host: .ipv4(IPv4Address("8.8.8.8")!), port: 1)))
        XCTAssertTrue(RelayServer.isAllowedEndpoint(.hostPort(host: .name("localhost", nil), port: 1)))
        XCTAssertTrue(RelayServer.isAllowedEndpoint(.hostPort(host: .ipv6(IPv6Address("::1")!), port: 1)))
    }
}
