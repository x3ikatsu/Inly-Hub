// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Local-network listener: Bonjour _inlyadmin._tcp, one paired iPhone only, everything after the handshake encrypted.

import CryptoKit
import Darwin
import Foundation
import Network

final class RelayServer {
    let q = DispatchQueue(label: "inlyadmin.relay")
    let pipeline: Pipeline
    private var listener: NWListener?
    private var sessions: [ObjectIdentifier: Session] = [:]
    private var seenHelloNonces: [Data: Date] = [:]
    let relayId = Store.relayId
    var testFeed: TestFeedRelay?

    init(pipeline: Pipeline) { self.pipeline = pipeline }

    func start(port: UInt16?) throws {
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        let params = NWParameters(tls: nil, tcp: tcp)
        params.includePeerToPeer = false  // no AWDL / public peer-to-peer; accept() also drops non-local peers
        let l = try port.map { try NWListener(using: params, on: NWEndpoint.Port(rawValue: $0)!) } ?? NWListener(using: params)
        l.service = NWListener.Service(name: "Inly Admin Relay", type: AdminWire.serviceType)
        l.stateUpdateHandler = { state in
            switch state {
            case .ready: log("listening on port \(l.port?.rawValue ?? 0), Bonjour \(AdminWire.serviceType)")
            case .failed(let e): log("listener failed: \(e)"); exit(2)
            default: break
            }
        }
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        l.start(queue: q)
        listener = l
        pipeline.send = { [weak self] msg in self?.q.async { self?.broadcast(msg) } }
        // admin-inlysi-test-runner: forward the rigorous run's live feed and saved report to the paired phone.
        let tf = TestFeedRelay(project: pipeline.cfg.project, queue: q) { [weak self] m in self?.broadcast(m) }
        tf.start()
        testFeed = tf
    }

    private func accept(_ c: NWConnection) {
        // Re-read interfaces on every connection so a Wi-Fi change is picked up immediately.
        let verdict = Self.peerVerdict(for: c.endpoint, interfaces: Self.activeLocalSubnets())
        if !verdict.allowed {
            log("dropped connection from \(c.endpoint): \(verdict.reason)")
            c.cancel()
            return
        }
        log("accepted connection from \(c.endpoint): \(verdict.reason)")
        let s = Session(conn: c, server: self)
        sessions[ObjectIdentifier(s)] = s
        s.start()
    }

    struct LocalSubnet: Equatable {
        let name: String
        let family: Int32
        let address: Data
        let netmask: Data

        func contains(_ peer: Data) -> Bool {
            guard peer.count == address.count, peer.count == netmask.count else { return false }
            for i in 0..<peer.count {
                if (peer[i] & netmask[i]) != (address[i] & netmask[i]) { return false }
            }
            return true
        }

        var prefixLength: Int { netmask.reduce(0) { $0 + $1.nonzeroBitCount } }

        var addressString: String {
            if family == AF_INET, address.count == 4 {
                return address.map(String.init).joined(separator: ".")
            }
            if family == AF_INET6, address.count == 16 {
                var groups: [String] = []
                var i = 0
                while i < 16 {
                    let v = (UInt16(address[i]) << 8) | UInt16(address[i + 1])
                    groups.append(String(v, radix: 16))
                    i += 2
                }
                return groups.joined(separator: ":")
            }
            return "<unknown>"
        }

        var prefixString: String { "\(addressString)/\(prefixLength)" }
    }

    struct PeerVerdict: Equatable {
        let allowed: Bool
        let reason: String
    }

    /// Active IPv4/IPv6 addresses and netmasks from getifaddrs. Called on each connection.
    static func activeLocalSubnets() -> [LocalSubnet] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return [] }
        defer { freeifaddrs(ifaddr) }
        var out: [LocalSubnet] = []
        var cursor = ifaddr
        while let p = cursor {
            cursor = p.pointee.ifa_next
            let flags = Int32(p.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0 else { continue }
            guard let sa = p.pointee.ifa_addr, let nm = p.pointee.ifa_netmask else { continue }
            let name = String(cString: p.pointee.ifa_name)
            let family = Int32(sa.pointee.sa_family)
            if family == AF_INET {
                let addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { v4Bytes($0.pointee.sin_addr) }
                let mask = nm.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { v4Bytes($0.pointee.sin_addr) }
                guard addr.count == 4, mask.count == 4, mask.contains(where: { $0 != 0 }) else { continue }
                out.append(LocalSubnet(name: name, family: AF_INET, address: addr, netmask: mask))
            } else if family == AF_INET6 {
                let addr = sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { v6Bytes($0.pointee.sin6_addr) }
                let mask = nm.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { v6Bytes($0.pointee.sin6_addr) }
                guard addr.count == 16, mask.count == 16, mask.contains(where: { $0 != 0 }) else { continue }
                out.append(LocalSubnet(name: name, family: AF_INET6, address: addr, netmask: mask))
            }
        }
        return out
    }

    private static func v4Bytes(_ addr: in_addr) -> Data {
        var a = addr
        return withUnsafeBytes(of: &a) { Data($0) }
    }

    private static func v6Bytes(_ addr: in6_addr) -> Data {
        var a = addr
        return withUnsafeBytes(of: &a) { Data($0) }
    }

    /// Loopback and RFC1918 stay allowed. A peer on the same subnet as an active
    /// local interface is also allowed (covers base-network 100.x and IPv6).
    /// Everything else, including other 100.64/10 addresses, is dropped.
    static func isAllowedEndpoint(_ ep: NWEndpoint) -> Bool {
        peerVerdict(for: ep, interfaces: activeLocalSubnets()).allowed
    }

    static func isAllowedEndpoint(_ ep: NWEndpoint, interfaces: [LocalSubnet]) -> Bool {
        peerVerdict(for: ep, interfaces: interfaces).allowed
    }

    static func peerVerdict(for ep: NWEndpoint, interfaces: [LocalSubnet]) -> PeerVerdict {
        switch ep {
        case .hostPort(let host, _):
            switch host {
            case .ipv4(let addr):
                return v4Verdict(addr.rawValue, interfaces: interfaces)
            case .ipv6(let addr):
                return v6Verdict(addr, interfaces: interfaces)
            case .name(let name, _):
                let n = name.lowercased()
                if n == "localhost" || n.hasSuffix(".local") || n.hasSuffix(".local.") {
                    return PeerVerdict(allowed: true, reason: ".local or localhost name")
                }
                return PeerVerdict(allowed: false, reason: "hostname is not localhost or .local")
            @unknown default:
                return PeerVerdict(allowed: false, reason: "unknown host type")
            }
        case .service:
            return PeerVerdict(allowed: true, reason: "Bonjour service endpoint")
        default:
            return PeerVerdict(allowed: false, reason: "unsupported endpoint type")
        }
    }

    private static func v4Verdict(_ raw: Data, interfaces: [LocalSubnet]) -> PeerVerdict {
        guard raw.count == 4 else {
            return PeerVerdict(allowed: false, reason: "invalid IPv4 address")
        }
        let a = Int(raw[0]), b = Int(raw[1])
        if a == 127 {
            return PeerVerdict(allowed: true, reason: "loopback")
        }
        if a == 10 || (a == 192 && b == 168) || (a == 172 && (16...31).contains(b)) {
            return PeerVerdict(allowed: true, reason: "RFC1918 private address")
        }
        if a == 169 && b == 254 {
            return PeerVerdict(allowed: true, reason: "IPv4 link-local")
        }
        if let match = interfaces.first(where: { $0.family == AF_INET && $0.contains(raw) }) {
            return PeerVerdict(allowed: true, reason: "same subnet as \(match.name) (\(match.prefixString))")
        }
        return PeerVerdict(allowed: false, reason: "not loopback, not RFC1918, and not on any local subnet")
    }

    private static func v6Verdict(_ addr: IPv6Address, interfaces: [LocalSubnet]) -> PeerVerdict {
        let raw = addr.rawValue
        let s = String(describing: addr).lowercased()
        if s == "::1" || s == "0:0:0:0:0:0:0:1" || s.hasPrefix("::1%") {
            return PeerVerdict(allowed: true, reason: "loopback")
        }
        let zone = s.split(separator: "%", maxSplits: 1).dropFirst().first.map(String.init)
        // Prefer a same-subnet / same-interface match so link-local on this LAN is logged as such.
        if let match = interfaces.first(where: {
            $0.family == AF_INET6 && $0.contains(raw) && (zone == nil || zone == $0.name)
        }) {
            return PeerVerdict(allowed: true, reason: "same subnet as \(match.name) (\(match.prefixString))")
        }
        if s.hasPrefix("fe8") || s.hasPrefix("fe9") || s.hasPrefix("fea") || s.hasPrefix("feb") {
            return PeerVerdict(allowed: true, reason: "IPv6 link-local")
        }
        if s.hasPrefix("fc") || s.hasPrefix("fd") {
            return PeerVerdict(allowed: true, reason: "IPv6 unique local")
        }
        return PeerVerdict(allowed: false, reason: "not loopback, not link-local or ULA, and not on any local subnet")
    }

    func drop(_ s: Session) { sessions[ObjectIdentifier(s)] = nil }

    func broadcast(_ msg: AdminMessage) {
        for s in sessions.values where s.authed { s.sendSealed(msg) }
    }

    /// Hello nonces seen in the last few minutes: a replayed hello is dropped before any work.
    func freshHello(_ n: Data) -> Bool {
        let now = Date()
        seenHelloNonces = seenHelloNonces.filter { now.timeIntervalSince($0.value) < AdminWire.helloSkew * 2 }
        if seenHelloNonces[n] != nil { return false }
        seenHelloNonces[n] = now
        return true
    }
}

final class Session {
    let conn: NWConnection
    unowned let server: RelayServer
    private var buffer = Data()
    private(set) var authed = false
    private var keys: AdminWire.SessionKeys?
    private var sendSeq: UInt64 = 0
    private var recvSeq: UInt64 = 0
    private var mode = "new"
    // pairing
    private var code: [Character] = []
    private var pairEph: Curve25519.KeyAgreement.PrivateKey?
    private var pkPhone = Data(), pkRelay = Data()
    private var deviceId = "", deviceName = ""
    private var round = 0
    private var phoneCommit = Data(), relayNonce = Data()
    private var pairKey: Data?
    private var authTimer: DispatchWorkItem?

    init(conn: NWConnection, server: RelayServer) { self.conn = conn; self.server = server }

    func start() {
        conn.stateUpdateHandler = { [weak self] st in
            if case .failed = st { self?.close("connection failed") }
            if case .cancelled = st { self?.close(nil) }
        }
        conn.start(queue: server.q)
        // Unauthenticated connections get 60 seconds (pairing gets 5 minutes once started).
        let t = DispatchWorkItem { [weak self] in
            guard let self, !self.authed, self.mode != "pairing" else { return }
            self.close("handshake timeout")
        }
        authTimer = t
        server.q.asyncAfter(deadline: .now() + 60, execute: t)
        receive()
    }

    private func receive() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, err in
            guard let self else { return }
            if let data { self.buffer.append(data) }
            do {
                while let frame = try AdminWire.takeFrame(&self.buffer) { try self.handle(frame) }
            } catch {
                self.close("rejected: \(error)")
                return
            }
            if done || err != nil { self.close(nil); return }
            self.receive()
        }
    }

    private var closed = false
    func close(_ why: String?) {
        guard !closed else { return }
        closed = true
        if let why { log("session closed: \(why)") }
        conn.cancel()
        server.drop(self)
    }

    private func sendPlain(_ f: HandshakeFrame) {
        guard let d = try? AdminCoding.encode(f) else { return }
        conn.send(content: AdminWire.frame(d), completion: .contentProcessed { _ in })
    }

    func sendSealed(_ m: AdminMessage) {
        guard let keys, let d = try? AdminCoding.encode(m),
              let sealed = try? AdminWire.seal(d, key: keys.relayToPhone, seq: sendSeq, direction: "r2p") else { return }
        sendSeq += 1
        conn.send(content: AdminWire.frame(sealed), completion: .contentProcessed { _ in })
    }

    private func handle(_ frame: Data) throws {
        if keys != nil {
            let plain = try AdminWire.open(frame, key: keys!.phoneToRelay, expectedSeq: recvSeq, direction: "p2r")
            recvSeq += 1
            let msg = try AdminCoding.decode(AdminMessage.self, plain)
            if !authed {
                guard msg.type == "auth" else { throw WireError.auth }
                authed = true
                authTimer?.cancel()
                log("paired iPhone connected (session authenticated)")
                var ok = AdminMessage(type: "authok")
                ok.statuses = server.pipeline.allStatuses()
                sendSealed(ok)
                server.pipeline.resendPreviews()
                server.testFeed?.sessionAuthed { [weak self] m in self?.sendSealed(m) }
                return
            }
            server.pipeline.handle(msg)
            return
        }
        let f = try AdminCoding.decode(HandshakeFrame.self, frame)
        switch (mode, f.t) {
        case ("new", "hello"): try hello(f)
        case ("new", "pair1"): try pair1(f)
        case ("pairing", "pc"): try pairCommit(f)
        case ("pairing", "pn"): try pairReveal(f)
        case ("pairing", "pok"): try pairConfirm(f)
        default: throw WireError.protocolError("unexpected \(f.t) in \(mode)")
        }
    }

    // MARK: session hello

    private func hello(_ f: HandshakeFrame) throws {
        guard let p = Store.loadPairing() else { throw WireError.notPaired }
        guard let dev = f.deviceId, AdminWire.same(Data(dev.utf8), Data(p.deviceId.utf8)) else { throw WireError.notPaired }
        guard let epk = f.pk, epk.count == 32, let na = f.nonce, na.count == 32, let ts = f.ts,
              abs(Date().timeIntervalSince1970 - ts) < AdminWire.helloSkew else { throw WireError.protocolError("stale hello") }
        guard server.freshHello(na) else { throw WireError.replay }
        let eph = Curve25519.KeyAgreement.PrivateKey()
        let nb = AdminWire.random(32)
        let shared = try eph.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: epk))
        keys = AdminWire.sessionKeys(pairKey: p.key, ephemeral: shared, deviceId: p.deviceId, relayId: server.relayId,
                                     epkPhone: epk, epkRelay: eph.publicKey.rawRepresentation, nPhone: na, nRelay: nb)
        var r = HandshakeFrame(t: "hello2")
        r.relayId = server.relayId; r.pk = eph.publicKey.rawRepresentation; r.nonce = nb
        sendPlain(r)
        mode = "session"
        log("hello from the paired iPhone; waiting for its sealed auth")
    }

    // MARK: pairing

    private func pair1(_ f: HandshakeFrame) throws {
        guard let c = Store.consumeWindow() else {
            var r = HandshakeFrame(t: "fail"); r.reason = "Pairing isn't open on the Mac. Run: inlyadmin-relay pair"
            sendPlain(r)
            throw WireError.pairingClosed
        }
        guard let dev = f.deviceId, !dev.isEmpty, dev.count < 100, let pk = f.pk, pk.count == 32 else { throw WireError.badFrame }
        code = Array(c)
        deviceId = dev; deviceName = String((f.deviceName ?? "iPhone").prefix(60))
        let eph = Curve25519.KeyAgreement.PrivateKey()
        pairEph = eph
        pkPhone = pk; pkRelay = eph.publicKey.rawRepresentation
        mode = "pairing"
        authTimer?.cancel()
        let t = DispatchWorkItem { [weak self] in if self?.authed == false { self?.close("pairing timeout") } }
        authTimer = t
        server.q.asyncAfter(deadline: .now() + 300, execute: t)
        var r = HandshakeFrame(t: "pair2"); r.relayId = server.relayId; r.pk = pkRelay
        sendPlain(r)
        log("pairing started by \(deviceName)")
    }

    private func pairCommit(_ f: HandshakeFrame) throws {
        guard f.round == round, round < 6, let c = f.value, c.count == 32 else { throw WireError.badFrame }
        phoneCommit = c
        relayNonce = AdminWire.random(16)
        var r = HandshakeFrame(t: "pc"); r.round = round
        r.value = AdminWire.digitCommit(side: "relay", round: round, digit: code[round], nonce: relayNonce, pkPhone: pkPhone, pkRelay: pkRelay)
        sendPlain(r)
    }

    private func pairReveal(_ f: HandshakeFrame) throws {
        guard f.round == round, let n = f.value, n.count == 16, !phoneCommit.isEmpty else { throw WireError.badFrame }
        let expect = AdminWire.digitCommit(side: "phone", round: round, digit: code[round], nonce: n, pkPhone: pkPhone, pkRelay: pkRelay)
        guard AdminWire.same(expect, phoneCommit) else {
            var r = HandshakeFrame(t: "fail"); r.reason = "Wrong code. Run pairing again on the Mac for a new code."
            sendPlain(r)
            log("pairing failed: wrong code (window closed)")
            throw WireError.auth
        }
        var r = HandshakeFrame(t: "pn"); r.round = round; r.value = relayNonce
        sendPlain(r)
        phoneCommit = Data()
        round += 1
        if round == 6, let eph = pairEph {
            let shared = try eph.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: pkPhone))
            let t = AdminWire.pairTranscript(pkPhone: pkPhone, pkRelay: pkRelay, deviceId: deviceId, relayId: server.relayId)
            pairKey = AdminWire.pairKey(shared: shared, transcript: t + Data(String(code).utf8))
        }
    }

    private func pairConfirm(_ f: HandshakeFrame) throws {
        guard round == 6, let k = pairKey, let v = f.value else { throw WireError.badFrame }
        let t = AdminWire.pairTranscript(pkPhone: pkPhone, pkRelay: pkRelay, deviceId: deviceId, relayId: server.relayId)
        guard AdminWire.same(v, AdminWire.hmac(key: k, [Data("phone-ok".utf8), t])) else { throw WireError.auth }
        try Store.savePairing(Pairing(deviceId: deviceId, deviceName: deviceName, key: k, pairedAt: Date()))
        var r = HandshakeFrame(t: "pok"); r.value = AdminWire.hmac(key: k, [Data("relay-ok".utf8), t])
        sendPlain(r)
        log("paired with \(deviceName). Fingerprint \(AdminWire.fingerprint(k)) (should match the iPhone).")
        code = []; pairKey = nil; pairEph = nil
        mode = "done"
        authTimer?.cancel()
    }
}
