// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
import CryptoKit
import XCTest
@testable import InlyAdminRelay

final class RelayTests: XCTestCase {
    let req = ChangeRequest.from(text: "make the Calm screen title say Breathe")

    func patch(_ path: String, extra: String = "") -> String {
        "--- a/\(path)\n+++ b/\(path)\n\(extra)@@ -1,1 +1,1 @@\n-old\n+new\n"
    }

    func testGuardAllowsNormal() { XCTAssertTrue(PatchGuard.check(patch("InlyHub/Hub/CalmBreathingView.swift"), request: req).ok) }
    func testGuardLocksAdmin() { XCTAssertFalse(PatchGuard.check(patch("InlyAdmin/InlyAdmin/InlyAdminApp.swift"), request: req).ok) }
    func testGuardLocksRelay() { XCTAssertFalse(PatchGuard.check(patch("Tools/InlyAdminRelay/verify-gate.sh"), request: req).ok) }
    func testGuardLocksEvals() { XCTAssertFalse(PatchGuard.check(patch("Tools/CompanionEval/main.swift"), request: req).ok) }
    func testGuardLocksRenderer() { XCTAssertFalse(PatchGuard.check(patch("InlyHub/Hub/BloodbookMetal.swift"), request: req).ok) }
    func testGuardRendererWhenNamed() {
        let r = ChangeRequest.from(text: "make the Bloodbook renderer shader slower")
        XCTAssertTrue(PatchGuard.check(patch("InlyHub/Hub/BloodbookMetal.swift"), request: r).ok)
    }
    func testGuardTraversal() { XCTAssertFalse(PatchGuard.check(patch("InlyHub/../Tools/x"), request: req).ok) }
    func testGuardDelete() { XCTAssertFalse(PatchGuard.check("--- a/InlyHub/x.swift\n+++ /dev/null\n@@ -1,1 +0,0 @@\n-x\n", request: req).ok) }
    func testGuardRename() { XCTAssertFalse(PatchGuard.check("diff --git a/x b/y\nrename from x\nrename to y\n", request: req).ok) }
    func testGuardBinary() { XCTAssertFalse(PatchGuard.check("GIT binary patch\n", request: req).ok) }
    func testGuardHiddenHeaderInHunk() {
        // A content line that looks like a header must not smuggle a second path past the guard.
        let p = "--- a/InlyHub/Hub/A.swift\n+++ b/InlyHub/Hub/A.swift\n@@ -1,2 +1,2 @@\n--- a/Tools/x\n+++ b/Tools/x\n"
        let v = PatchGuard.check(p, request: req)
        XCTAssertTrue(v.ok); XCTAssertEqual(v.files, ["InlyHub/Hub/A.swift"])
    }

    func testSealOpenAndReplay() throws {
        let k = SymmetricKey(size: .bits256)
        let s0 = try AdminWire.seal(Data("a".utf8), key: k, seq: 0, direction: "p2r")
        let s1 = try AdminWire.seal(Data("b".utf8), key: k, seq: 1, direction: "p2r")
        XCTAssertEqual(try AdminWire.open(s0, key: k, expectedSeq: 0, direction: "p2r"), Data("a".utf8))
        XCTAssertThrowsError(try AdminWire.open(s0, key: k, expectedSeq: 1, direction: "p2r"))   // replay
        XCTAssertThrowsError(try AdminWire.open(s1, key: k, expectedSeq: 1, direction: "r2p"))   // reflection
        var t = s1; t[t.count - 1] ^= 1
        XCTAssertThrowsError(try AdminWire.open(t, key: k, expectedSeq: 1, direction: "p2r"))   // tamper
    }

    func testFraming() throws {
        var b = AdminWire.frame(Data("hi".utf8)) + AdminWire.frame(Data("yo".utf8)).prefix(3)
        XCTAssertEqual(try AdminWire.takeFrame(&b), Data("hi".utf8))
        XCTAssertNil(try AdminWire.takeFrame(&b))
        var big = Data([0xff, 0xff, 0xff, 0xff])
        XCTAssertThrowsError(try AdminWire.takeFrame(&big))
    }

    func testDigitCommitBindsDigit() {
        let n = AdminWire.random(16), a = AdminWire.random(32), b = AdminWire.random(32)
        XCTAssertNotEqual(AdminWire.digitCommit(side: "phone", round: 0, digit: "1", nonce: n, pkPhone: a, pkRelay: b),
                          AdminWire.digitCommit(side: "phone", round: 0, digit: "2", nonce: n, pkPhone: a, pkRelay: b))
        XCTAssertNotEqual(AdminWire.digitCommit(side: "phone", round: 0, digit: "1", nonce: n, pkPhone: a, pkRelay: b),
                          AdminWire.digitCommit(side: "relay", round: 0, digit: "1", nonce: n, pkPhone: a, pkRelay: b))
    }

    func testRequestBuilder() {
        XCTAssertEqual(req.targetScreens, ["Calm"])
        XCTAssertTrue(req.riskNotes.contains { $0.contains("Wording") })
        XCTAssertTrue(Pipeline.safeId(req.id))
        XCTAssertFalse(Pipeline.safeId("../x"))
    }

    /// The phone and the Mac must speak exactly the same protocol.
    func testWireCopiesIdentical() throws {
        let here = URL(fileURLWithPath: #filePath)
        let ios = here.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let relayCopy = ios.appendingPathComponent("Tools/InlyAdminRelay/Sources/InlyAdminRelay/AdminWire.swift")
        let appCopy = ios.appendingPathComponent("InlyAdmin/InlyAdmin/AdminPipeline/AdminWire.swift")
        guard FileManager.default.fileExists(atPath: appCopy.path) else { throw XCTSkip("InlyAdmin not next to Tools/") }
        XCTAssertEqual(try Data(contentsOf: relayCopy), try Data(contentsOf: appCopy))
    }
}
