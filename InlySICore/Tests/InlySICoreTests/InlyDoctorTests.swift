// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Doctor thresholds and copy. No simulator.

import XCTest
@testable import InlySICore

final class InlyDoctorTests: XCTestCase {
    let gb: Int64 = 1_073_741_824

    func testDiskFailUnder4GBWarnUnder6GBPassAtOrAbove6GB() {
        let reclaim = [DoctorReclaimable(path: "/tmp/inly-living-art-dd", bytes: 3 * gb, note: "in use by a test run")]
        let fail = InlyDoctor.disk(DoctorDiskFacts(freeBytes: 3 * gb + 200_000_000, reclaimable: reclaim, runActive: true))
        XCTAssertEqual(fail.status, .fail)
        XCTAssertTrue(fail.detail.contains("4 GB"))
        XCTAssertTrue(fail.fix.lowercased().contains("free"))
        XCTAssertTrue(fail.detail.contains("/tmp/inly-living-art-dd"))
        XCTAssertTrue(fail.detail.contains("test run"))
        XCTAssertFalse(fail.detail.lowercased().contains("steady"))
        XCTAssertFalse(fail.fix.lowercased().contains("steady"))

        let warn = InlyDoctor.disk(DoctorDiskFacts(freeBytes: 5 * gb, reclaimable: reclaim, runActive: false))
        XCTAssertEqual(warn.status, .warn)
        XCTAssertTrue(warn.fix.contains("4 GB"))

        let pass = InlyDoctor.disk(DoctorDiskFacts(freeBytes: 6 * gb, reclaimable: []))
        XCTAssertEqual(pass.status, .pass)
        XCTAssertTrue(pass.fix.isEmpty)
        XCTAssertTrue(pass.detail.contains("6 GB"))
    }

    func testRelayFailWhenDownWarnWhenPortsMissingPassWhenHealthy() {
        let down = InlyDoctor.relay(DoctorRelayFacts(loaded: false, running: false, listening8737: false, listening8738: false))
        XCTAssertEqual(down.status, .fail)
        XCTAssertTrue(down.detail.contains("com.inly.adminrelay"))
        XCTAssertTrue(down.fix.contains("big push"))

        let noPorts = InlyDoctor.relay(DoctorRelayFacts(loaded: true, running: true, pid: 2947, version: "source-pending",
                                                       listening8737: false, listening8738: false))
        XCTAssertEqual(noPorts.status, .warn)
        XCTAssertTrue(noPorts.detail.contains("8737"))

        let stale = InlyDoctor.relay(DoctorRelayFacts(loaded: true, running: true, pid: 1, version: "18:05",
                                                     listening8737: true, listening8738: true, binaryOlderThanSource: true))
        XCTAssertEqual(stale.status, .warn)
        XCTAssertTrue(stale.detail.contains("older than the source"))

        let ok = InlyDoctor.relay(DoctorRelayFacts(loaded: true, running: true, pid: 1, version: "big-push",
                                                  listening8737: true, listening8738: true))
        XCTAssertEqual(ok.status, .pass)
    }

    func testSigningTeamContainerExpiryAndEntitlements() {
        let now = Date(timeIntervalSince1970: 1_794_960_000) // 17 Nov 2026
        let failTeam = InlyDoctor.signing(DoctorSigningFacts(
            teamId: "WRONG", expiresAt: now.addingTimeInterval(90 * 86_400),
            containerPresent: true, entitlementsMatch: true, now: now))
        XCTAssertEqual(failTeam.status, .fail)
        XCTAssertTrue(failTeam.fix.contains("PSX3PDT778"))

        let failContainer = InlyDoctor.signing(DoctorSigningFacts(
            teamId: "PSX3PDT778", expiresAt: now.addingTimeInterval(90 * 86_400),
            containerPresent: false, entitlementsMatch: true, now: now))
        XCTAssertEqual(failContainer.status, .fail)
        XCTAssertTrue(failContainer.fix.contains("iCloud.com.inly.hub.admin"))
        XCTAssertTrue(failContainer.fix.contains("Save"))

        let expired = InlyDoctor.signing(DoctorSigningFacts(
            teamId: "PSX3PDT778", expiresAt: now.addingTimeInterval(-86_400),
            containerPresent: true, entitlementsMatch: true, now: now))
        XCTAssertEqual(expired.status, .fail)
        XCTAssertTrue(expired.fix.lowercased().contains("renew"))

        let soon = InlyDoctor.signing(DoctorSigningFacts(
            teamId: "PSX3PDT778", profileName: "Inly Admin", expiresAt: now.addingTimeInterval(7 * 86_400),
            containerPresent: true, entitlementsMatch: true, now: now))
        XCTAssertEqual(soon.status, .warn)

        let mismatch = InlyDoctor.signing(DoctorSigningFacts(
            teamId: "PSX3PDT778", expiresAt: now.addingTimeInterval(90 * 86_400),
            containerPresent: true, entitlementsMatch: false, missingEntitlements: ["com.apple.developer.weatherkit"], now: now))
        XCTAssertEqual(mismatch.status, .warn)
        XCTAssertTrue(mismatch.detail.contains("weatherkit"))

        let ok = InlyDoctor.signing(DoctorSigningFacts(
            teamId: "PSX3PDT778", profileName: "Inly Admin", expiresAt: now.addingTimeInterval(90 * 86_400),
            containerPresent: true, entitlementsMatch: true, now: now))
        XCTAssertEqual(ok.status, .pass)
        XCTAssertTrue(ok.detail.contains("iCloud.com.inly.hub.admin"))
    }

    func testModelBundleChecksumLoadTimeAndSimulator() {
        let missing = InlyDoctor.model(DoctorModelFacts(bundlePresent: false, missingFiles: ["model.safetensors"]))
        XCTAssertEqual(missing.status, .fail)

        let sizeWarn = InlyDoctor.model(DoctorModelFacts(bundlePresent: true, modelBytes: 12, simulator: true))
        XCTAssertEqual(sizeWarn.status, .warn)

        let badHash = InlyDoctor.model(DoctorModelFacts(
            bundlePresent: true, modelBytes: InlyDoctor.expectedModelBytes,
            fingerprint: "aaa", expectedFingerprint: "bbb"))
        XCTAssertEqual(badHash.status, .fail)
        XCTAssertTrue(badHash.fix.lowercased().contains("restore"))

        let slow = InlyDoctor.model(DoctorModelFacts(
            bundlePresent: true, modelBytes: InlyDoctor.expectedModelBytes, loadMs: 25_000))
        XCTAssertEqual(slow.status, .warn)
        XCTAssertTrue(slow.detail.contains("25"))

        let failedLoad = InlyDoctor.model(DoctorModelFacts(
            bundlePresent: true, modelBytes: InlyDoctor.expectedModelBytes, loadError: "no memory"))
        XCTAssertEqual(failedLoad.status, .fail)

        let sim = InlyDoctor.model(DoctorModelFacts(
            bundlePresent: true, modelBytes: InlyDoctor.expectedModelBytes, fingerprint: "abc", expectedFingerprint: "abc",
            simulator: true))
        XCTAssertEqual(sim.status, .pass)
        XCTAssertTrue(sim.detail.contains("simulator can't load MLX"))

        let ok = InlyDoctor.model(DoctorModelFacts(
            bundlePresent: true, modelBytes: InlyDoctor.expectedModelBytes, loadMs: 4_200, simulator: false))
        XCTAssertEqual(ok.status, .pass)
        XCTAssertTrue(ok.detail.contains("4.2 seconds"))
    }

    func testSyncContainerErrorAndDefaultOnAreHandled() {
        let wrong = InlyDoctor.sync(DoctorSyncFacts(
            nearbyOn: true, icloudOn: false, icloudCompiledIn: true, containerId: "iCloud.wrong"))
        XCTAssertEqual(wrong.status, .fail)

        let err = InlyDoctor.sync(DoctorSyncFacts(
            nearbyOn: true, icloudOn: true, icloudCompiledIn: true,
            containerId: InlyDoctor.expectedContainer, lastError: "container missing"))
        XCTAssertEqual(err.status, .fail)

        let noFlag = InlyDoctor.sync(DoctorSyncFacts(nearbyOn: true, icloudOn: false, icloudCompiledIn: false))
        XCTAssertEqual(noFlag.status, .warn)
        XCTAssertTrue(noFlag.fix.contains("INLY_SYNC_ICLOUD"))

        let ok = InlyDoctor.sync(DoctorSyncFacts(
            nearbyOn: true, icloudOn: false, icloudCompiledIn: true,
            containerId: InlyDoctor.expectedContainer, peerCount: 0))
        XCTAssertEqual(ok.status, .pass)
        XCTAssertTrue(ok.detail.contains("It is on by default"))

        let on = InlyDoctor.sync(DoctorSyncFacts(
            nearbyOn: true, icloudOn: true, icloudCompiledIn: true,
            containerId: InlyDoctor.expectedContainer, peerCount: 0))
        XCTAssertEqual(on.status, .pass)
        XCTAssertTrue(on.detail.contains("on, which is the default"))
    }

    func testLedgerUsesPublicInterfaceAndFlagsSlips() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inlydoctor-\(UUID().uuidString)")
        let core = InlySICore(directory: dir, device: "test")
        XCTAssertTrue(core.network.isEmpty)
        let empty = InlyDoctor.ledger(InlyDoctor.ledgerFacts(from: core.network))
        XCTAssertEqual(empty.status, .pass)
        XCTAssertEqual(empty.detail, "Nothing has left your phone.")

        _ = core.network.begin(NetworkLedgerBegin(host: "icloud.com", feature: .sync, capability: "icloud",
                                                  purpose: "Syncing to iCloud", optedIn: false))
        let ok = InlyDoctor.ledger(InlyDoctor.ledgerFacts(from: core.network))
        XCTAssertEqual(ok.status, .pass)
        XCTAssertTrue(ok.detail.contains("1 connection"))

        let failedId = core.network.begin(NetworkLedgerBegin(host: "weatherkit.apple.com", feature: .livePicture,
                                                             capability: "weather", purpose: "Checking the weather", optedIn: true))
        _ = core.network.end(failedId.id, status: .failed)
        let warn = InlyDoctor.ledger(InlyDoctor.ledgerFacts(from: core.network))
        XCTAssertEqual(warn.status, .warn)

        let slipFacts = DoctorLedgerFacts(entryCount: 1, slips: ["raw URL in ledger JSON"])
        XCTAssertEqual(InlyDoctor.ledger(slipFacts).status, .fail)
        try? FileManager.default.removeItem(at: dir)
    }

    func testBBSIAndTestRunStatuses() {
        XCTAssertEqual(InlyDoctor.bbsi(DoctorBBSIFacts(inSync: true)).status, .pass)
        let drift = InlyDoctor.bbsi(DoctorBBSIFacts(inSync: false, detail: "InlyHub/Hub/BBSI/Foo.swift differs"))
        XCTAssertEqual(drift.status, .fail)
        XCTAssertTrue(drift.fix.contains("sync-bbsi.sh --check"))

        let running = InlyDoctor.testRun(DoctorTestRunFacts(runId: "20261117-193123", running: true, pass: 10, fail: 0, pending: 2), side: .mac)
        XCTAssertEqual(running.status, .warn)
        XCTAssertTrue(running.detail.contains("going now"))
        XCTAssertTrue(running.fix.contains("4 GB"))

        let failed = InlyDoctor.testRun(DoctorTestRunFacts(runId: "r1", running: false, pass: 8, fail: 2, pending: 0), side: .mac)
        XCTAssertEqual(failed.status, .fail)
        XCTAssertTrue(failed.fix.contains("run-rigorous.sh"))

        let pending = InlyDoctor.testRun(DoctorTestRunFacts(runId: "r1", pass: 10, fail: 0, pending: 3), side: .mac)
        XCTAssertEqual(pending.status, .warn)

        let none = InlyDoctor.testRun(DoctorTestRunFacts(), side: .mac)
        XCTAssertEqual(none.status, .warn)

        let ok = InlyDoctor.testRun(DoctorTestRunFacts(runId: "r1", pass: 12, fail: 0, pending: 0), side: .mac)
        XCTAssertEqual(ok.status, .pass)
    }

    func testReportHeadlineOrdersWorstFirstAndNeverSaysTheBannedWord() {
        let mac = DoctorMacFacts(
            disk: DoctorDiskFacts(freeBytes: 3 * gb, runActive: true),
            relay: DoctorRelayFacts(loaded: true, running: true, listening8737: true, listening8738: true),
            signing: DoctorSigningFacts(teamId: "PSX3PDT778", expiresAt: Date().addingTimeInterval(90 * 86_400),
                                        containerPresent: true, entitlementsMatch: true),
            bbsi: DoctorBBSIFacts(inSync: true),
            testRun: DoctorTestRunFacts(runId: "r", pass: 1, fail: 0, pending: 0))
        let phone = DoctorPhoneFacts(
            model: DoctorModelFacts(bundlePresent: true, modelBytes: InlyDoctor.expectedModelBytes, simulator: true),
            sync: DoctorSyncFacts(nearbyOn: true, icloudOn: false, icloudCompiledIn: true,
                                  containerId: InlyDoctor.expectedContainer),
            ledger: DoctorLedgerFacts(entryCount: 0))
        let report = InlyDoctor.evaluate(mac: mac, phone: phone, source: "test")
        XCTAssertEqual(report.overall, .fail)
        XCTAssertEqual(report.headline, "1 thing needs a fix before the next build.")
        XCTAssertEqual(report.checks.first?.id, "disk")
        XCTAssertTrue(report.failed >= 1)
        let blob = ([report.headline, report.tallyLine] + report.checks.flatMap { [$0.detail, $0.fix, $0.title] }).joined(separator: " ").lowercased()
        XCTAssertFalse(blob.contains("steady"))
        XCTAssertTrue(report.tallyLine.contains("need a fix"))

        let allPass = InlyDoctor.evaluate(
            mac: DoctorMacFacts(
                disk: DoctorDiskFacts(freeBytes: 8 * gb),
                relay: DoctorRelayFacts(loaded: true, running: true, listening8737: true, listening8738: true),
                signing: DoctorSigningFacts(teamId: "PSX3PDT778", expiresAt: Date().addingTimeInterval(90 * 86_400),
                                            containerPresent: true, entitlementsMatch: true),
                bbsi: DoctorBBSIFacts(inSync: true),
                testRun: DoctorTestRunFacts(runId: "r", pass: 1, fail: 0, pending: 0)),
            phone: phone, source: "test")
        XCTAssertEqual(allPass.overall, .pass)
        XCTAssertEqual(allPass.headline, "Everything I checked looks fine.")
    }

    func testCapabilityIsDeclaredAndReceiptsRecordCountsOnly() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inlydoctor-cap-\(UUID().uuidString)")
        let core = InlySICore(directory: dir, device: "test")
        XCTAssertNotNil(core.registry.capability(.inlyDoctor))
        let ev = try core.record(.inlyDoctor, "doctor.run",
                                 summary: "Inly Doctor: 6 clear, 1 need a look, 1 need a fix",
                                 values: ["pass": .int(6), "warn": .int(1), "fail": .int(1)],
                                 sourceRef: "doctor:test")
        XCTAssertEqual(ev?.kind, "doctor.run")
        XCTAssertEqual(ev?.domain, .device)
        XCTAssertFalse((ev?.summary ?? "").lowercased().contains("steady"))
        XCTAssertThrowsError(try core.record(.inlyDoctor, "doctor.secret"))
        try? FileManager.default.removeItem(at: dir)
    }
}
