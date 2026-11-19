// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Nearby sync + local web app: state merge, pairing, sessions, TLS-PSK transport, web socket gateway, file parity.

import CryptoKit
import Foundation
import Network
import XCTest
@testable import InlyAdminRelay

final class SyncStateTests: XCTestCase {
    func testLastWriterWinsConvergesBothWays() {
        var a = SyncReplica(deviceId: "dev-a"), b = SyncReplica(deviceId: "dev-b")
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        a.set("nav.focus", "{\"screen\":\"si\"}", now: t0)
        b.set("nav.focus", "{\"screen\":\"bloodbook\"}", now: t0.addingTimeInterval(1))
        a.set("si.msg.1", "\"hi\"", now: t0)
        let da = a.delta(for: b.vector), db = b.delta(for: a.vector)
        b.merge(da); a.merge(db)
        XCTAssertEqual(a.value("nav.focus"), "{\"screen\":\"bloodbook\"}")
        XCTAssertEqual(b.value("nav.focus"), a.value("nav.focus"))
        XCTAssertEqual(b.value("si.msg.1"), "\"hi\"")
        XCTAssertTrue(a.delta(for: b.vector).isEmpty)
        XCTAssertTrue(b.delta(for: a.vector).isEmpty)
    }

    func testSameMillisecondTieBreaksByDeviceAndClockMovesForward() {
        var a = SyncReplica(deviceId: "dev-a"), b = SyncReplica(deviceId: "dev-b")
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        a.set("bb.stay", "1", now: t); b.set("bb.stay", "2", now: t)
        a.merge(b.delta(for: [:])); b.merge(a.delta(for: [:]))
        XCTAssertEqual(a.value("bb.stay"), "2"); XCTAssertEqual(b.value("bb.stay"), "2")
        // A write after seeing a later remote stamp always wins, even if this device's clock is behind.
        a.set("bb.stay", "3", now: t.addingTimeInterval(-60))
        b.merge(a.delta(for: b.vector))
        XCTAssertEqual(b.value("bb.stay"), "3")
    }

    func testInvalidKeysAndOversizeValuesAreDropped() {
        var a = SyncReplica(deviceId: "dev-a")
        XCTAssertNil(a.set("secrets.token", "x"))
        XCTAssertNil(a.set("nav.../etc", "x"))
        XCTAssertNil(a.set("si.big", String(repeating: "x", count: InlySyncSpec.maxValueBytes + 1)))
        XCTAssertNil(a.set("si.none", nil))
        var b = SyncReplica(deviceId: "dev-b")
        let evil = SyncEntry(k: "health.raw", v: "x", s: SyncStamp(ms: 1, c: 0, d: "dev-x"), q: 1)
        XCTAssertTrue(b.merge([evil]).isEmpty)
        XCTAssertNotNil(a.set("si.ok", "1")); XCTAssertNil(a.set("si.ok", "1"), "unchanged writes don't churn")
    }

    func testDeleteIsATombstoneThatSyncs() {
        var a = SyncReplica(deviceId: "dev-a"), b = SyncReplica(deviceId: "dev-b")
        a.set("si.chat.x", "{}"); b.merge(a.delta(for: b.vector))
        a.set("si.chat.x", nil); b.merge(a.delta(for: b.vector))
        XCTAssertNil(b.value("si.chat.x"))
        XCTAssertTrue(b.keys(prefix: "si.chat.").isEmpty)
    }
}

final class SyncCryptoTests: XCTestCase {
    let phone = SyncDevice(id: "dev-phone", name: "iPhone", kind: "iphone")
    let mac = SyncDevice(id: "relay-mac", name: "Mac", kind: "mac")

    func run(_ ini: SyncPairInitiator, _ acc: SyncPairAcceptor) throws {
        var toAcc = [ini.start()]
        while !toAcc.isEmpty {
            var toIni: [SyncHS] = []
            for f in toAcc { toIni += try acc.handle(f) }
            toAcc = []
            for f in toIni { toAcc += try ini.handle(f) }
        }
    }

    func testPairingWithRightCodeAgreesOnKey() throws {
        let ini = try SyncPairInitiator(me: phone, code: "482 913"), acc = SyncPairAcceptor(me: mac, code: "482913")
        try run(ini, acc)
        XCTAssertNotNil(ini.result); XCTAssertNotNil(acc.result)
        XCTAssertEqual(ini.result?.key, acc.result?.key)
        XCTAssertEqual(ini.result?.id, "relay-mac"); XCTAssertEqual(acc.result?.id, "dev-phone")
    }

    func testPairingWithWrongCodeFails() throws {
        let ini = try SyncPairInitiator(me: phone, code: "482914"), acc = SyncPairAcceptor(me: mac, code: "482913")
        XCTAssertThrowsError(try run(ini, acc))
        XCTAssertNil(ini.result); XCTAssertNil(acc.result)
    }

    func testSessionKeysMatchAndReplayIsRefused() throws {
        let k = InlySyncCrypto.random(32)
        let ini = SyncSessionInitiator(me: "dev-phone", peer: SyncPeerRecord(id: "relay-mac", name: "Mac", kind: "mac", key: k, pairedAt: Date(), via: "code"))
        let rec = SyncPeerRecord(id: "dev-phone", name: "iPhone", kind: "iphone", key: k, pairedAt: Date(), via: "code")
        var seen = Set<Data>()
        let hello = ini.start()
        let ans = try SyncSessionAcceptor.answer(hello, me: "relay-mac", lookup: { $0 == "dev-phone" ? rec : nil }, fresh: { seen.insert($0).inserted })
        let ik = try ini.finish(ans.reply)
        let sealed = try InlySyncCrypto.seal(Data("hi".utf8), key: ik.send, seq: 0, dir: ik.sendDir)
        XCTAssertEqual(try InlySyncCrypto.open(sealed, key: ans.keys.recv, expectedSeq: 0, dir: ans.keys.recvDir), Data("hi".utf8))
        XCTAssertThrowsError(try InlySyncCrypto.open(sealed, key: ans.keys.recv, expectedSeq: 1, dir: ans.keys.recvDir))
        XCTAssertThrowsError(try SyncSessionAcceptor.answer(hello, me: "relay-mac", lookup: { _ in rec }, fresh: { seen.insert($0).inserted }))
    }

    func testWrongKeyAndUnpairedDevicesAreRefused() throws {
        let ini = SyncSessionInitiator(me: "dev-phone", peer: SyncPeerRecord(id: "relay-mac", name: "Mac", kind: "mac", key: InlySyncCrypto.random(32), pairedAt: Date(), via: "code"))
        let other = SyncPeerRecord(id: "dev-phone", name: "iPhone", kind: "iphone", key: InlySyncCrypto.random(32), pairedAt: Date(), via: "code")
        let ans = try SyncSessionAcceptor.answer(ini.start(), me: "relay-mac", lookup: { _ in other }, fresh: { _ in true })
        XCTAssertThrowsError(try ini.finish(ans.reply))
        XCTAssertThrowsError(try SyncSessionAcceptor.answer(ini.start(), me: "relay-mac", lookup: { _ in nil }, fresh: { _ in true }))
    }

    func testAdminDerivedKeyIsStable() {
        let k = Data(repeating: 7, count: 32)
        XCTAssertEqual(InlySyncCrypto.keyFromAdminPairing(k, phoneId: "p", macId: "m"), InlySyncCrypto.keyFromAdminPairing(k, phoneId: "p", macId: "m"))
        XCTAssertNotEqual(InlySyncCrypto.keyFromAdminPairing(k, phoneId: "p", macId: "m"), k)
    }
}

final class SyncNetworkTests: XCTestCase {
    func waitFor(_ what: String, timeout: TimeInterval = 15, _ cond: () -> Bool) {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if cond() { return }; RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        XCTFail("timed out waiting for \(what)")
    }

    func node(_ id: String, _ kind: String) -> InlySyncNode {
        InlySyncNode(me: SyncDevice(id: id, name: id, kind: kind), replica: SyncReplica(deviceId: id), peers: [])
    }

    func testPairThenSyncOverTLSPSKAndRefuseStrangers() {
        let a = node("relay-testmac", "mac"), b = node("dev-testphone", "iphone"), c = node("dev-stranger", "iphone")
        a.log = { print("[A]", $0) }; b.log = { print("[B]", $0) }; c.log = { print("[C]", $0) }
        var portA: UInt16 = 0
        a.onListening = { portA = $0 }
        a.start(port: 47231, advertise: false, browse: false)
        b.start(port: 47232, advertise: false, browse: false)
        c.start(port: 47233, advertise: false, browse: false)
        waitFor("listener") { portA != 0 }
        let code = a.openPairWindow()
        b.pair(code: code, endpoint: .hostPort(host: "127.0.0.1", port: 47231))
        waitFor("pairing") { b.allPeers().count == 1 && a.allPeers().count == 1 }
        XCTAssertEqual(a.allPeers().first?.key, b.allPeers().first?.key)
        Thread.sleep(forTimeInterval: 0.6) // listener restarts with the new PSK
        var gotOnB: [SyncEntry] = []
        b.onApplied = { gotOnB += $0 }
        a.set("nav.focus", "{\"screen\":\"si\"}")
        b.connect(to: .hostPort(host: "127.0.0.1", port: 47231), peerId: "relay-testmac")
        waitFor("session + initial delta") { gotOnB.contains { $0.k == "nav.focus" } }
        var gotOnA: [SyncEntry] = []
        a.onApplied = { gotOnA += $0 }
        b.set("si.msg.m1", "{\"text\":\"hello\"}")
        waitFor("live delta b->a") { gotOnA.contains { $0.k == "si.msg.m1" } }
        a.set("bb.stay", "{\"depth\":2}")
        waitFor("live delta a->b") { gotOnB.contains { $0.k == "bb.stay" } }
        XCTAssertEqual(a.onlinePeerIds(), ["dev-testphone"])
        // A stranger with a made-up key gets nowhere: TLS-PSK fails before any app bytes.
        c.addPeer(SyncPeerRecord(id: "relay-testmac", name: "x", kind: "mac", key: InlySyncCrypto.random(32), pairedAt: Date(), via: "code"))
        Thread.sleep(forTimeInterval: 0.3)
        c.connect(to: .hostPort(host: "127.0.0.1", port: 47231), peerId: "relay-testmac")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(a.onlinePeerIds(), ["dev-testphone"])
        XCTAssertNil(c.snapshot().value("nav.focus"))
        // One attempt per code window: a second pairing with the same code is refused.
        var failed = ""
        c.onPairFailed = { failed = $0 }
        c.pair(code: code, endpoint: .hostPort(host: "127.0.0.1", port: 47231))
        waitFor("second attempt refused") { !failed.isEmpty }
        a.stop(); b.stop(); c.stop()
    }

    func testWebGatewayPairsBrowserAndCarriesSealedState() throws {
        let mac = node("relay-webtest", "mac")
        mac.start(port: 47241, advertise: false, browse: false)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("inly-web-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("<!doctype html><title>Inly</title>".utf8).write(to: root.appendingPathComponent("index.html"))
        let gw = WebGateway(node: mac, root: root, port: 47250, lan: false)
        gw.start()
        Thread.sleep(forTimeInterval: 0.5)
        // Static page with the strict headers.
        let page = try XCTUnwrap(try? Data(contentsOf: URL(string: "http://localhost:47250/")!))
        XCTAssertTrue(String(decoding: page, as: UTF8.self).contains("Inly"))
        // Pair over the web socket as a browser would.
        let code = mac.openPairWindow(minutes: 5, kinds: ["web"])
        let me = SyncDevice(id: "web-test1", name: "Safari", kind: "web")
        let ini = try SyncPairInitiator(me: me, code: code)
        let ws = URLSession.shared.webSocketTask(with: URL(string: "ws://localhost:47250/sync")!)
        ws.resume()
        func send(_ d: Data) { ws.send(.data(d)) { _ in } }
        func recv() throws -> Data {
            let sem = DispatchSemaphore(value: 0); var out: Data?
            ws.receive { r in if case .success(.data(let d)) = r { out = d }; sem.signal() }
            _ = sem.wait(timeout: .now() + 10)
            return try XCTUnwrap(out)
        }
        send(try SyncJSON.wire(ini.start()))
        while ini.result == nil {
            let f = try SyncJSON.unwire(SyncHS.self, try recv())
            for r in try ini.handle(f) { send(try SyncJSON.wire(r)) }
        }
        let peer = try XCTUnwrap(ini.result)
        waitFor("mac stored browser") { mac.allPeers().contains { $0.id == "web-test1" && $0.kind == "web" } }
        ws.cancel(with: .normalClosure, reason: nil)
        // New socket: session handshake, then the Mac's state arrives sealed.
        mac.set("goals.review", "{\"open\":true}")
        let ws2 = URLSession.shared.webSocketTask(with: URL(string: "ws://localhost:47250/sync")!)
        ws2.resume()
        let si = SyncSessionInitiator(me: me.id, peer: peer)
        ws2.send(.data(try SyncJSON.wire(si.start()))) { _ in }
        func recv2() throws -> Data {
            let sem = DispatchSemaphore(value: 0); var out: Data?
            ws2.receive { r in if case .success(.data(let d)) = r { out = d }; sem.signal() }
            _ = sem.wait(timeout: .now() + 10)
            return try XCTUnwrap(out)
        }
        let keys = try si.finish(try SyncJSON.unwire(SyncHS.self, try recv2()))
        var hello = SyncMessage(t: "hello"); hello.device = me; hello.vector = [:]
        ws2.send(.data(try InlySyncCrypto.seal(try SyncJSON.wire(hello), key: keys.send, seq: 0, dir: keys.sendDir))) { _ in }
        var seq: UInt64 = 0, found = false
        for _ in 0..<4 where !found {
            let m = try SyncJSON.unwire(SyncMessage.self, try InlySyncCrypto.open(try recv2(), key: keys.recv, expectedSeq: seq, dir: keys.recvDir))
            seq += 1
            if m.entries?.contains(where: { $0.k == "goals.review" }) == true { found = true }
        }
        XCTAssertTrue(found)
        ws2.cancel(with: .normalClosure, reason: nil)
        mac.stop()
    }

    func testHostHeaderBlocksRebinding() {
        XCTAssertTrue(WebGateway.hostAllowed("localhost:8737"))
        XCTAssertTrue(WebGateway.hostAllowed("127.0.0.1:8737"))
        XCTAssertTrue(WebGateway.hostAllowed("[::1]:8737"))
        XCTAssertTrue(WebGateway.hostAllowed("Rys-MacBook.local:8738"))
        XCTAssertTrue(WebGateway.hostAllowed("192.168.1.20:8738"))
        XCTAssertFalse(WebGateway.hostAllowed("evil.example.com:8737"))
        XCTAssertFalse(WebGateway.hostAllowed("8.8.8.8:8737"))
    }

    func testBaseWiFiSubnetIsAllowedButOtherCGNATIsNot() {
        let base = InlySyncNet.Subnet(name: "en0", family: AF_INET, address: Data([100, 103, 4, 9]), netmask: Data([255, 255, 0, 0]))
        XCTAssertTrue(InlySyncNet.allowed(.hostPort(host: "100.103.77.2", port: 1), subnets: [base]))
        XCTAssertFalse(InlySyncNet.allowed(.hostPort(host: "100.64.1.1", port: 1), subnets: [base]))
        XCTAssertFalse(InlySyncNet.allowed(.hostPort(host: "8.8.8.8", port: 1), subnets: [base]))
    }

    func testFileTraversalIsRefused() throws {
        let mac = node("relay-files", "mac")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("inly-web-files-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: root.appendingPathComponent("app.js"))
        let gw = WebGateway(node: mac, root: root, port: 1, lan: false)
        XCTAssertNotNil(gw.file(for: "/app.js"))
        XCTAssertNil(gw.file(for: "/../../etc/passwd"))
        XCTAssertNil(gw.file(for: "/app.sh"))
    }

    /// The core sync files are compiled into both the relay and Inly Admin; they must stay identical.
    func testSharedSyncFilesMatchInlyAdminCopies() throws {
        let here = URL(fileURLWithPath: #filePath)
        let ios = here.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for f in ["InlySyncCore.swift", "InlySyncNode.swift"] {
            let relay = try Data(contentsOf: ios.appendingPathComponent("Tools/InlyAdminRelay/Sources/InlyAdminRelay/Sync/\(f)"))
            let admin = try Data(contentsOf: ios.appendingPathComponent("InlyAdmin/InlyAdmin/Sync/\(f)"))
            XCTAssertEqual(relay, admin, "\(f) differs between the relay and Inly Admin")
        }
    }
}
