// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin only: finds Ry's Mac on the local network (Bonjour), pairs once with the 6-digit code,
// then talks over a mutually authenticated, encrypted session. No cloud, no accounts.

import CryptoKit
import Foundation
import Network
import UIKit

struct AdminChatItem: Identifiable, Hashable {
    enum Kind: Hashable { case ask, structured(ChangeRequest), status(StatusUpdate), preview(Preview), note(String) }
    let id = UUID()
    var requestId: String?
    var kind: Kind
}

@MainActor
@Observable
final class AdminLink {
    enum Phase: Equatable { case idle, searching, connecting, pairing(Int), connected, failed(String) }

    private(set) var phase: Phase = .idle
    private(set) var pairing: AdminPairingRecord? = AdminKeychain.load()
    private(set) var items: [AdminChatItem] = []
    private(set) var states: [String: StatusUpdate] = [:]
    private(set) var decided: Set<String> = []
    private(set) var goals: [Goal] = []
    private(set) var queue: [QueueEntry] = []
    private(set) var health: RelayHealth?
    private(set) var previews: [Preview] = []

    func preview(for id: String) -> Preview? { previews.first { $0.id == id } }

    var fingerprint: String? { pairing.map { AdminWire.fingerprint($0.key) } }
    var isPaired: Bool { pairing != nil }

    private var browser: NWBrowser?
    private var conn: NWConnection?
    private var leaveId: UUID?
    private var buffer = Data()
    private var keys: AdminWire.SessionKeys?
    private var sendSeq: UInt64 = 0
    private var recvSeq: UInt64 = 0
    private var authed = false
    private var outbox: [AdminMessage] = []
    // pairing
    private var code: [Character] = []
    private var pairEph: Curve25519.KeyAgreement.PrivateKey?
    private var pendingDeviceId = ""
    private var pkRelay = Data()
    private var relayId = ""
    private var round = 0
    private var phoneNonce = Data()
    private var relayCommit = Data()
    private var sessionEph: Curve25519.KeyAgreement.PrivateKey?
    private var helloNonce = Data()
    private var mode = "idle"
    private var searchGeneration = 0

    /// DEBUG simulator hook: `-inlyAdminHost 127.0.0.1:7788` skips Bonjour.
    private var directEndpoint: NWEndpoint? {
        #if DEBUG && targetEnvironment(simulator)
        if let s = UserDefaults.standard.string(forKey: "inlyAdminHost"), let c = s.lastIndex(of: ":"),
           let port = NWEndpoint.Port(String(s[s.index(after: c)...])) {
            return .hostPort(host: NWEndpoint.Host(String(s[..<c])), port: port)
        }
        #endif
        return nil
    }

    // MARK: public

    func connect() {
        guard isPaired, conn == nil else { return }
        mode = "session"
        open()
    }

    func pair(code raw: String) {
        let c = raw.filter(\.isNumber)
        guard AdminWire.isSixDigits(c) else { phase = .failed("Type the 6 digits shown on the Mac."); return }
        disconnect()
        code = Array(c)
        mode = "pair"
        open()
    }

    func forgetPairing() {
        disconnect()
        AdminKeychain.forget()
        pairing = nil
        phase = .idle
    }

    func send(request text: String) {
        let r = ChangeRequest.from(text: text)
        items.append(AdminChatItem(requestId: r.id, kind: .ask))
        items.append(AdminChatItem(requestId: r.id, kind: .structured(r)))
        var m = AdminMessage(type: "request"); m.request = r
        sealed(m)
    }

    func enqueue(_ text: String) {
        let r = ChangeRequest.from(text: text)
        items.append(AdminChatItem(requestId: r.id, kind: .ask))
        var m = AdminMessage(type: "enqueue"); m.request = r
        sealed(m)
    }

    func sendGoal(_ text: String) {
        let g = Goal(id: "local", text: text, definitionOfDone: "", stepBudget: 3, createdAt: .now, items: [])
        var m = AdminMessage(type: "goal"); m.goal = g
        sealed(m)
    }

    func editGoal(_ g: Goal) {
        var m = AdminMessage(type: "goal-edit"); m.goal = g
        sealed(m)
    }

    func runTonight() {
        sealed(AdminMessage(type: "run-tonight"))
    }

    func sendHealth() {
        var m = AdminMessage(type: "health")
        if let v = Bundle.main.infoDictionary?["CFBundleVersion"] as? String {
            m.phoneBuild = "Inly Admin " + v
        }
        sealed(m)
    }

    /// admin-inly-doctor: ask the Mac to run its health checks. The running relay ignores this until the big-push reinstall.
    func requestDoctor() {
        sealed(AdminMessage(type: "doctor"))
    }

    /// Inly SI scorecard: read-only ask. The running relay ignores it until it
    /// is reinstalled with TeachingExport (admin push).
    func requestTeaching() { sealed(AdminMessage(type: "teaching")) }

    func seedDemoIfAsked() {
        #if DEBUG && targetEnvironment(simulator)
        guard UserDefaults.standard.bool(forKey: "inlyAdminDemo") else { return }
        if goals.isEmpty {
            goals = [
                Goal(
                    id: "gl-demo-appstore",
                    text: "Get Inly Hub ready for the App Store",
                    definitionOfDone: "The public Inly Hub build meets the privacy, support URL, age rating and Admin-isolation checks, every item has your Face ID, and nothing has been uploaded to TestFlight or the App Store.",
                    stepBudget: 3,
                    createdAt: .now,
                    items: [
                        GoalItem(id: "cr-demo-privacy", text: "Add and review the public privacy policy and support URLs.", state: "next"),
                        GoalItem(id: "cr-demo-admin", text: "Confirm every Inly Admin-only feature is compiled out of the public app.", state: "next"),
                    ],
                    blockedReason: nil
                )
            ]
        }
        if health == nil {
            health = RelayHealth(
                paired: isPaired,
                fingerprint: fingerprint,
                listening: phase == .connected,
                bind: "Bonjour _inlyadmin._tcp, local and private addresses only",
                lastRun: "No overnight run yet.",
                phoneBuild: "Inly Admin demo"
            )
        }
        #endif
    }

    /// DEBUG simulator hook: `-inlyAdminSeedProactive YES` fills a richer Goals morning report.
    func seedProactiveIfAsked() {
        #if DEBUG && targetEnvironment(simulator)
        guard UserDefaults.standard.bool(forKey: "inlyAdminSeedProactive") else { return }
        goals = [
            Goal(
                id: "gl-demo-appstore",
                text: "Get Inly Hub ready for the App Store",
                definitionOfDone: "The public Inly Hub build meets the privacy, support URL, age rating and Admin-isolation checks, every item has your Face ID, and nothing has been uploaded to TestFlight or the App Store.",
                stepBudget: 3,
                createdAt: .now,
                items: [
                    GoalItem(id: "cr-demo-privacy", text: "Add and review the public privacy policy and support URLs.", state: "done"),
                    GoalItem(id: "cr-demo-admin", text: "Confirm every Inly Admin-only feature is compiled out of the public app.", state: "done"),
                    GoalItem(id: "cr-demo-age", text: "Confirm the age rating.", state: "held", holdReason: "Needs your yes on the age rating before this can move."),
                    GoalItem(id: "cr-demo-testflight", text: "Prepare a TestFlight build, and leave it unpublished until you say so.", state: "next"),
                ],
                blockedReason: "One step is waiting on you."
            )
        ]
        health = RelayHealth(
            paired: isPaired,
            fingerprint: fingerprint,
            listening: phase == .connected,
            bind: "Bonjour _inlyadmin._tcp, local and private addresses only",
            lastRun: "Last night finished 2 steps. One step is waiting on you.",
            phoneBuild: "Inly Admin demo"
        )
        #endif
    }

    func decide(_ id: String, approve: Bool) {
        decided.insert(id)
        var m = AdminMessage(type: "decision"); m.decision = Decision(id: id, approve: approve)
        sealed(m)
    }

    func disconnect() {
        browser?.cancel(); browser = nil
        conn?.cancel(); conn = nil
        keys = nil; authed = false; buffer = Data(); sendSeq = 0; recvSeq = 0
        if phase == .connected || phase == .connecting || phase == .searching { phase = .idle }
    }

    func text(for item: AdminChatItem) -> String? {
        guard case .ask = item.kind, let id = item.requestId else { return nil }
        for i in items where i.requestId == id { if case .structured(let r) = i.kind { return r.text } }
        return nil
    }

    // MARK: connection

    private func open() {
        if let ep = directEndpoint { start(ep); return }
        phase = .searching
        searchGeneration += 1
        let gen = searchGeneration
        let b = NWBrowser(for: .bonjour(type: AdminWire.serviceType, domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated {
                guard let self, self.conn == nil, let first = results.first else { return }
                self.browser?.cancel(); self.browser = nil
                self.start(first.endpoint)
            }
        }
        b.stateUpdateHandler = { [weak self] st in
            MainActor.assumeIsolated {
                if case .failed(let e) = st { self?.fail("Can't search the local network (\(e)). Check Settings › Privacy › Local Network.") }
            }
        }
        b.start(queue: .main)
        browser = b
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.phase == .searching, self.searchGeneration == gen else { return }
                self.browser?.cancel(); self.browser = nil
                self.fail("Couldn't find your Mac. Make sure it's on the same Wi-Fi and the relay is running.")
            }
        }
    }

    private func start(_ ep: NWEndpoint) {
        phase = .connecting
        let c = NWConnection(to: ep, using: .tcp)
        conn = c
        let host: String
        switch ep {
        case .hostPort(let h, _): host = "\(h)"
        case .service(let name, _, let domain, _): host = "\(name).\(domain)"
        default: host = "local"
        }
        if let id = leaveId { InlyNetwork.end(id, status: .cancelled) }
        leaveId = InlyNetwork.begin(host: host, feature: .sync, capability: "relay",
                                    purpose: "Talking to your Mac", optedIn: true)
        c.stateUpdateHandler = { [weak self] st in
            MainActor.assumeIsolated {
                guard let self, self.conn === c else { return }
                switch st {
                case .ready: self.ready()
                case .failed(let e): self.fail("Connection failed (\(e)).")
                case .cancelled: self.endLeave(.cancelled); if self.phase == .connected { self.phase = .idle }
                default: break
                }
            }
        }
        c.start(queue: .main)
        receive(c)
    }

    private func receive(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, err in
            MainActor.assumeIsolated {
                guard let self, self.conn === c else { return }
                if let data { self.buffer.append(data) }
                do {
                    while let f = try AdminWire.takeFrame(&self.buffer) { try self.handle(f) }
                } catch {
                    self.fail(Self.explain(error))
                    return
                }
                if done || err != nil {
                    self.conn?.cancel(); self.conn = nil; self.keys = nil; self.authed = false
                    if self.phase == .connected { self.phase = .idle }
                    return
                }
                self.receive(c)
            }
        }
    }

    private func ready() {
        if mode == "pair" {
            pendingDeviceId = "iphone-" + AdminWire.random(8).map { String(format: "%02x", $0) }.joined()
            let eph = Curve25519.KeyAgreement.PrivateKey()
            pairEph = eph; round = 0
            var f = HandshakeFrame(t: "pair1")
            f.deviceId = pendingDeviceId; f.deviceName = UIDevice.current.name; f.pk = eph.publicKey.rawRepresentation
            plain(f)
            phase = .pairing(0)
        } else if let p = pairing {
            let eph = Curve25519.KeyAgreement.PrivateKey()
            sessionEph = eph
            helloNonce = AdminWire.random(32)
            var f = HandshakeFrame(t: "hello")
            f.deviceId = p.deviceId; f.pk = eph.publicKey.rawRepresentation; f.nonce = helloNonce
            f.ts = Date().timeIntervalSince1970
            plain(f)
        }
    }

    private func fail(_ why: String) {
        conn?.cancel(); conn = nil; keys = nil; authed = false; buffer = Data()
        code = []; pairEph = nil
        if let id = leaveId { InlyNetwork.end(id, status: .failed); leaveId = nil }
        phase = .failed(why)
    }

    private func endLeave(_ status: InlyNetworkEnd = .succeeded) {
        if let id = leaveId { InlyNetwork.end(id, status: status); leaveId = nil }
    }

    private static func explain(_ e: Error) -> String {
        switch e as? WireError {
        case .auth?: return "The Mac couldn't prove it's yours. Nothing was sent."
        case .replay?: return "Dropped a repeated message (replay protection)."
        default: return "The connection was closed for safety."
        }
    }

    private func plain(_ f: HandshakeFrame) {
        guard let d = try? AdminCoding.encode(f) else { return }
        conn?.send(content: AdminWire.frame(d), completion: .contentProcessed { _ in })
    }

    private func sealed(_ m: AdminMessage) {
        guard authed || m.type == "auth", let keys, let d = try? AdminCoding.encode(m),
              let s = try? AdminWire.seal(d, key: keys.phoneToRelay, seq: sendSeq, direction: "p2r") else {
            if m.type != "auth" { outbox.append(m); connect() }
            return
        }
        sendSeq += 1
        conn?.send(content: AdminWire.frame(s), completion: .contentProcessed { _ in })
    }

    // MARK: frames

    private func handle(_ frame: Data) throws {
        if let keys {
            let p = try AdminWire.open(frame, key: keys.relayToPhone, expectedSeq: recvSeq, direction: "r2p")
            recvSeq += 1
            let m = try AdminCoding.decode(AdminMessage.self, p)
            if !authed {
                guard m.type == "authok" else { throw WireError.auth }
                authed = true
                phase = .connected
                for s in m.statuses ?? [] { states[s.id] = s }
                let queued = outbox; outbox = []
                for q in queued { sealed(q) }
                autoSend(); sendHealth()
                return
            }
            receive(m)
            return
        }
        let f = try AdminCoding.decode(HandshakeFrame.self, frame)
        switch f.t {
        case "fail": fail(f.reason ?? "The Mac refused pairing.")
        case "hello2": try hello2(f)
        case "pair2":
            guard mode == "pair", let pk = f.pk, pk.count == 32, let rid = f.relayId else { throw WireError.badFrame }
            pkRelay = pk; relayId = rid
            commit()
        case "pc":
            guard mode == "pair", f.round == round, let c = f.value, c.count == 32 else { throw WireError.badFrame }
            relayCommit = c
            var r = HandshakeFrame(t: "pn"); r.round = round; r.value = phoneNonce
            plain(r)
        case "pn":
            guard mode == "pair", f.round == round, let n = f.value, n.count == 16, let eph = pairEph else { throw WireError.badFrame }
            let expect = AdminWire.digitCommit(side: "relay", round: round, digit: code[round], nonce: n,
                                               pkPhone: eph.publicKey.rawRepresentation, pkRelay: pkRelay)
            guard AdminWire.same(expect, relayCommit) else { throw WireError.auth }
            round += 1
            phase = .pairing(round)
            if round < 6 { commit() } else { try confirm() }
        case "pok":
            guard mode == "pair", let v = f.value, let eph = pairEph, let k = pendingKey else { throw WireError.badFrame }
            let t = AdminWire.pairTranscript(pkPhone: eph.publicKey.rawRepresentation, pkRelay: pkRelay, deviceId: pendingDeviceId, relayId: relayId)
            guard AdminWire.same(v, AdminWire.hmac(key: k, [Data("relay-ok".utf8), t])) else { throw WireError.auth }
            let rec = AdminPairingRecord(deviceId: pendingDeviceId, relayId: relayId, key: k, pairedAt: .now)
            guard AdminKeychain.save(rec) else { fail("Couldn't save the pairing key to the Keychain."); return }
            pairing = rec
            pendingKey = nil; pairEph = nil; code = []
            conn?.cancel(); conn = nil
            items.append(AdminChatItem(requestId: nil, kind: .note("Paired with your Mac. Fingerprint \(AdminWire.fingerprint(k)), which should match the one on the Mac.")))
            phase = .idle
            connect()
        default: throw WireError.protocolError(f.t)
        }
    }

    private var pendingKey: Data?

    private func commit() {
        guard let eph = pairEph else { return }
        phoneNonce = AdminWire.random(16)
        var f = HandshakeFrame(t: "pc"); f.round = round
        f.value = AdminWire.digitCommit(side: "phone", round: round, digit: code[round], nonce: phoneNonce,
                                        pkPhone: eph.publicKey.rawRepresentation, pkRelay: pkRelay)
        plain(f)
    }

    private func confirm() throws {
        guard let eph = pairEph else { return }
        let shared = try eph.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: pkRelay))
        let t = AdminWire.pairTranscript(pkPhone: eph.publicKey.rawRepresentation, pkRelay: pkRelay, deviceId: pendingDeviceId, relayId: relayId)
        let k = AdminWire.pairKey(shared: shared, transcript: t + Data(String(code).utf8))
        pendingKey = k
        var f = HandshakeFrame(t: "pok"); f.value = AdminWire.hmac(key: k, [Data("phone-ok".utf8), t])
        plain(f)
    }

    private func hello2(_ f: HandshakeFrame) throws {
        guard mode == "session", let p = pairing, let eph = sessionEph, let epk = f.pk, epk.count == 32,
              let nb = f.nonce, nb.count == 32, let rid = f.relayId,
              AdminWire.same(Data(rid.utf8), Data(p.relayId.utf8)) else { throw WireError.auth }
        let shared = try eph.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: epk))
        keys = AdminWire.sessionKeys(pairKey: p.key, ephemeral: shared, deviceId: p.deviceId, relayId: p.relayId,
                                     epkPhone: eph.publicKey.rawRepresentation, epkRelay: epk, nPhone: helloNonce, nRelay: nb)
        sessionEph = nil
        sealed(AdminMessage(type: "auth"))
    }

    private func receive(_ m: AdminMessage) {
        switch m.type {
        case "ack", "status":
            guard let s = m.status else { return }
            states[s.id] = s
            if let last = items.last, case .status(let prev) = last.kind, prev.id == s.id {
                items[items.count - 1] = AdminChatItem(requestId: s.id, kind: .status(s))
            } else {
                items.append(AdminChatItem(requestId: s.id, kind: .status(s)))
            }
        case "preview":
            guard let p = m.preview else { return }
            if !previews.contains(where: { $0.id == p.id && $0.attempt == p.attempt }) {
                previews.append(p)
            }
            if items.contains(where: { if case .preview(let q) = $0.kind { return q.id == p.id && q.attempt == p.attempt }; return false }) { return }
            items.append(AdminChatItem(requestId: p.id, kind: .preview(p)))
            autoDecide(p.id)
        case "list":
            for s in m.statuses ?? [] { states[s.id] = s }
        case "goals":
            if let g = m.goals { goals = g }
        case "queue":
            if let q = m.queue { queue = q }
        case "health":
            if let h = m.health { health = h }
        case "testfeed":
            if let d = m.testFeed { TestRunnerStore.shared.ingestFeed(d) }
        case "testreport":
            if let d = m.testReport { TestRunnerStore.shared.ingestReport(d) }
        case "testshot":
            if let s = m.testShot { TestRunnerStore.shared.ingestImage(name: s.name, jpeg: s.jpeg) }
        case "testframe":
            if let s = m.testShot { TestRunnerStore.shared.ingestFrame(s.jpeg) }
        case "doctor-report":
            if let d = m.doctorReport { InlyDoctorStore.shared.ingestMacReport(d) }
        case "teaching-report":
            if let d = m.teachingReport { InlySITeachingStore.shared.ingestTeaching(d) }
        default: break
        }
    }

    // MARK: DEBUG simulator automation (never on a device build's normal launch)

    private var autoSent = false
    private func autoSend() {
        #if DEBUG && targetEnvironment(simulator)
        guard !autoSent, let t = UserDefaults.standard.string(forKey: "inlyAdminSend"), !t.isEmpty else { return }
        autoSent = true
        send(request: t)
        #endif
    }
    private func autoDecide(_ id: String) {
        #if DEBUG && targetEnvironment(simulator)
        guard let d = UserDefaults.standard.string(forKey: "inlyAdminDecide") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            MainActor.assumeIsolated { self?.decide(id, approve: d == "approve") }
        }
        #endif
    }
    func autoPairIfAsked() {
        #if DEBUG && targetEnvironment(simulator)
        if let c = UserDefaults.standard.string(forKey: "inlyAdminPair"), !isPaired { pair(code: c); return }
        #endif
        connect()
    }
}
