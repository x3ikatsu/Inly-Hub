// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// InlySyncNode: one device's side of nearby sync. Bonjour _inlysync._tcp, TLS 1.2 PSK per paired device,
// sealed AES-GCM session inside, small state diffs both ways. No servers, nothing for unpaired devices.
//
// Same file in Inly Admin (InlyAdmin/InlyAdmin/Sync/) and the Mac relay (Sources/InlyAdminRelay/Sync/). Keep identical.

import CryptoKit
import Foundation
import Network

/// A byte pipe carrying length-prefixed frames: an NWConnection (native) or a WebSocket (the Mac's local web app).
public nonisolated protocol SyncTransport: AnyObject, Sendable {
    var label: String { get }
    func sendFrame(_ body: Data)
    func close()
}

public nonisolated final class InlySyncNode: @unchecked Sendable {
    public let q: DispatchQueue
    public private(set) var me: SyncDevice
    public private(set) var replica: SyncReplica
    private var peers: [String: SyncPeerRecord]
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var sessions: [ObjectIdentifier: SyncSession] = [:]
    private var pairWindow: (code: String, expires: Date, kinds: Set<String>)?
    private var seenNonces: [Data: Date] = [:]
    private var presence: [String: SyncPresence] = [:]
    private var myScreen: String?
    private var discovered: [String: (endpoint: NWEndpoint, pairing: Bool)] = [:]
    private var persistPending = false
    private var timer: DispatchSourceTimer?
    private var advertise = true
    private var browse = true
    private var fixedPort: UInt16?
    public private(set) var running = false

    // Callbacks, always on `q`.
    public var onApplied: (([SyncEntry]) -> Void)?
    public var onPresence: (([SyncPresence]) -> Void)?
    public var onPeers: (([SyncPeerRecord]) -> Void)?
    public var onPaired: ((SyncPeerRecord) -> Void)?
    public var onPairFailed: ((String) -> Void)?
    public var onListening: ((UInt16) -> Void)?
    /// Extra sealed message types (for example the Mac answering "webpair-open"). Return a reply or nil.
    public var onMessage: ((SyncMessage, SyncPeerRecord) -> SyncMessage?)?
    public var persistReplica: ((SyncReplica) -> Void)?
    public var persistPeers: (([SyncPeerRecord]) -> Void)?
    public var log: (String) -> Void = { _ in }
    public var policy: (NWEndpoint) -> Bool = { InlySyncNet.allowed($0) }
    /// A one-attempt code opened outside this process (the Mac's `inlyadmin-relay web-pair`). Takes it, or nil.
    public var externalPairCode: ((String) -> String?)?

    public init(me: SyncDevice, replica: SyncReplica, peers: [SyncPeerRecord], queue: DispatchQueue? = nil) {
        self.me = me
        self.replica = replica
        self.peers = Dictionary(peers.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
        self.q = queue ?? DispatchQueue(label: "inly.sync.node")
        self.q.setSpecific(key: qKey, value: true)
    }

    // MARK: lifecycle

    public func start(port: UInt16? = nil, advertise: Bool = true, browse: Bool = true) {
        q.async {
            guard !self.running else { return }
            self.running = true
            self.fixedPort = port
            self.advertise = advertise
            self.browse = browse
            self.startListener()
            if browse { self.startBrowser() }
            let t = DispatchSource.makeTimerSource(queue: self.q)
            t.schedule(deadline: .now() + 5, repeating: 20)
            t.setEventHandler(handler: self.tickHandler())
            t.resume()
            self.timer = t
        }
    }

    /// The timer holds the node weakly, so a stopped node can be freed.
    private func tickHandler() -> @Sendable () -> Void { { [weak self] in self?.tick() } }

    public func stop() {
        q.async {
            self.running = false
            self.timer?.cancel(); self.timer = nil
            self.listener?.cancel(); self.listener = nil
            self.browser?.cancel(); self.browser = nil
            for s in self.sessions.values { s.close(nil) }
            self.sessions = [:]
            self.presence = [:]
            self.onPresence?([])
        }
    }

    private func startListener() {
        // A new pairing changes the PSK list, so the listener is replaced. Wait for the old one to let go of its port.
        if let old = listener {
            listener = nil
            old.stateUpdateHandler = { [weak self] st in
                guard let self else { return }
                if case .cancelled = st { self.q.async { if self.running, self.listener == nil { self.startListener() } } }
            }
            old.cancel()
            return
        }
        var psks: [(identity: String, key: Data)] = peers.values.filter { $0.kind != "web" }.map { ($0.id, InlySyncCrypto.tlsPSK($0.key)) }
        psks.append((InlySyncSpec.pairIdentity, InlySyncCrypto.pairPSK))
        let params = InlySyncNet.tlsParameters(psks: psks)
        do {
            let l = try fixedPort.map { try NWListener(using: params, on: NWEndpoint.Port(rawValue: $0)!) } ?? NWListener(using: params)
            if advertise { l.service = serviceRecord() }
            // Only an id is kept for the retry check, so no listener reference crosses into the delayed closure.
            let lid = ObjectIdentifier(l)
            l.stateUpdateHandler = { [weak self] st in
                guard let self else { return }
                switch st {
                case .ready:
                    let p = self.listener.flatMap { ObjectIdentifier($0) == lid ? $0.port?.rawValue : nil } ?? 0
                    self.log("sync listening on \(p)")
                    self.onListening?(p)
                case .failed(let e):
                    self.log("sync listener failed: \(e); retrying")
                    let failed = self.listener.map { ObjectIdentifier($0) == lid } ?? false
                    if failed { self.listener?.cancel() }
                    self.q.asyncAfter(deadline: .now() + 1) {
                        if self.running, self.listener == nil || self.listener.map({ ObjectIdentifier($0) == lid }) == true {
                            self.listener = nil; self.startListener()
                        }
                    }
                default: break
                }
            }
            l.newConnectionHandler = { [weak self] c in self?.accept(c) }
            l.start(queue: q)
            listener = l
        } catch {
            log("sync listener error: \(error)")
        }
    }

    private func serviceRecord() -> NWListener.Service {
        var txt = NWTXTRecord()
        txt["v"] = "\(InlySyncSpec.version)"
        txt["t"] = InlySyncNet.tag(me.id)
        txt["k"] = me.kind
        txt["n"] = String(me.name.prefix(40))
        if let w = pairWindow, w.expires > Date() { txt["p"] = "1" }
        return NWListener.Service(name: nil, type: InlySyncSpec.serviceType, domain: nil, txtRecord: txt)
    }

    private func startBrowser() {
        browser?.cancel()
        let params = NWParameters()
        params.includePeerToPeer = false
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: InlySyncSpec.serviceType, domain: nil), using: params)
        b.browseResultsChangedHandler = { [weak self] results, _ in self?.discover(results) }
        b.stateUpdateHandler = { [weak self] st in
            guard let self, case .failed = st else { return }
            self.q.asyncAfter(deadline: .now() + 3) { [weak self] in if self?.running == true { self?.startBrowser() } }
        }
        b.start(queue: q)
        browser = b
    }

    private func discover(_ results: Set<NWBrowser.Result>) {
        var next: [String: (endpoint: NWEndpoint, pairing: Bool)] = [:]
        let mine = InlySyncNet.tag(me.id)
        for r in results {
            guard case .bonjour(let txt) = r.metadata, let tag = txt["t"], tag != mine else { continue }
            next[tag] = (r.endpoint, txt["p"] == "1")
        }
        discovered = next
        dialPaired()
    }

    private func tick() {
        let now = Date()
        seenNonces = seenNonces.filter { now.timeIntervalSince($0.value) < InlySyncSpec.helloSkew * 2 }
        if let w = pairWindow, w.expires <= now { closePairWindow() }
        let cutoff = Int64((now.timeIntervalSince1970 - 70) * 1000)
        let before = presence.count
        presence = presence.filter { $0.value.at >= cutoff || isSessionOpen($0.key) }
        if presence.count != before { onPresence?(Array(presence.values)) }
        broadcastPresence()
        dialPaired()
    }

    private func isSessionOpen(_ peerId: String) -> Bool {
        sessions.values.contains { $0.ready && $0.peer?.id == peerId }
    }

    private func dialPaired() {
        guard running, browse else { return }
        for p in peers.values where p.kind != "web" {
            guard let d = discovered[InlySyncNet.tag(p.id)] else { continue }
            if sessions.values.contains(where: { $0.peer?.id == p.id || $0.dialing == p.id }) { continue }
            dial(p, d.endpoint)
        }
    }

    // MARK: pairing

    /// Opens a one-attempt, 5-minute window and returns the 6-digit code to show on this device.
    @discardableResult
    public func openPairWindow(minutes: Double = 5, kinds: Set<String> = ["iphone", "ipad", "mac", "android", "web"]) -> String {
        var g = SystemRandomNumberGenerator()
        let code = String(format: "%06d", Int.random(in: 0...999_999, using: &g))
        let work: @Sendable () -> Void = {
            self.pairWindow = (code, Date().addingTimeInterval(minutes * 60), kinds)
            if self.advertise { self.listener?.service = self.serviceRecord() }
        }
        if onQueue { work() } else { q.sync(execute: work) }
        return code
    }

    public func closePairWindow() {
        let work: @Sendable () -> Void = {
            self.pairWindow = nil
            if self.advertise { self.listener?.service = self.serviceRecord() }
        }
        if onQueue { work() } else { q.async(execute: work) }
    }

    private let qKey = DispatchSpecificKey<Bool>()
    private var onQueue: Bool { DispatchQueue.getSpecific(key: qKey) != nil }
    private func syncQ<T>(_ f: () -> T) -> T { onQueue ? f() : q.sync(execute: f) }

    /// Takes the window (one attempt only).
    func consumePairWindow(kind: String) -> String? {
        guard let w = pairWindow else { return externalPairCode?(kind) }
        pairWindow = nil
        if advertise { listener?.service = serviceRecord() }
        guard w.expires > Date(), w.kinds.contains(kind) else { return nil }
        return w.code
    }

    /// Types a code shown on another device. Finds the nearby device that is showing a code.
    public func pair(code: String, endpoint: NWEndpoint? = nil) {
        q.async {
            let target = endpoint ?? self.discovered.values.first(where: { $0.pairing })?.endpoint
            guard let target else {
                self.onPairFailed?("No nearby device is showing a code. Open Pair on the other device first.")
                return
            }
            guard let ini = try? SyncPairInitiator(me: self.me, code: code) else {
                self.onPairFailed?("Codes are six digits.")
                return
            }
            let c = NWConnection(to: target, using: InlySyncNet.tlsParameters(psks: [(InlySyncSpec.pairIdentity, InlySyncCrypto.pairPSK)]))
            let s = SyncSession(node: self, transport: NWSyncTransport(c, node: self))
            s.pairInitiator = ini
            self.sessions[ObjectIdentifier(s)] = s
            (s.transport as? NWSyncTransport)?.start { s.sendPlain(ini.start()) }
        }
    }

    /// Adds a pairing made another way (the Mac and iPhone derive theirs from the Inly Admin pairing).
    public func addPeer(_ p: SyncPeerRecord) {
        q.async {
            if let cur = self.peers[p.id], cur.key == p.key, cur.name == p.name { return }
            self.peers[p.id] = p
            self.peersChanged()
        }
    }

    public func removePeer(_ id: String) {
        q.async {
            self.peers[id] = nil
            for s in self.sessions.values where s.peer?.id == id { s.close("unpaired") }
            self.peersChanged()
        }
    }

    public func allPeers() -> [SyncPeerRecord] { syncQ { Array(peers.values).sorted { $0.pairedAt < $1.pairedAt } } }
    public func onlinePeerIds() -> Set<String> { syncQ { Set(sessions.values.filter(\.ready).compactMap { $0.peer?.id }) } }

    private func peersChanged() {
        persistPeers?(Array(peers.values))
        onPeers?(Array(peers.values))
        if running { startListener() }
        dialPaired()
    }

    func paired(_ rec: SyncPeerRecord) {
        peers[rec.id] = rec
        log("paired with \(rec.name) (\(rec.kind)), fingerprint \(InlySyncCrypto.fingerprint(rec.key))")
        peersChanged()
        onPaired?(rec)
    }

    // MARK: connections

    private func accept(_ c: NWConnection) {
        guard policy(c.endpoint) else {
            log("sync dropped \(c.endpoint): not on this network")
            c.cancel()
            return
        }
        attach(NWSyncTransport(c, node: self))
    }

    /// Adds an inbound transport (native or the Mac's local web socket). This device answers its handshake.
    public func attach(_ t: SyncTransport) {
        let work: @Sendable () -> Void = {
            let s = SyncSession(node: self, transport: t)
            self.sessions[ObjectIdentifier(s)] = s
            (t as? NWSyncTransport)?.start(nil)
        }
        if onQueue { work() } else { q.async(execute: work) }
    }

    /// Feeds one frame from a non-NW transport (the web socket). Must be called on `q`.
    public func receive(frame: Data, from t: SyncTransport) {
        guard let s = sessions.values.first(where: { $0.transport === t }) else { return }
        s.handle(frame)
    }

    public func transportClosed(_ t: SyncTransport) {
        if let s = sessions.values.first(where: { $0.transport === t }) { s.close(nil) }
    }

    private func dial(_ p: SyncPeerRecord, _ ep: NWEndpoint) {
        let c = NWConnection(to: ep, using: InlySyncNet.tlsParameters(psks: [(me.id, InlySyncCrypto.tlsPSK(p.key))]))
        let s = SyncSession(node: self, transport: NWSyncTransport(c, node: self))
        let ini = SyncSessionInitiator(me: me.id, peer: p)
        s.sessionInitiator = ini
        s.dialing = p.id
        sessions[ObjectIdentifier(s)] = s
        (s.transport as? NWSyncTransport)?.start { s.sendPlain(ini.start()) }
    }

    /// Connect straight to an address (tests, or a device Bonjour can't see).
    public func connect(to ep: NWEndpoint, peerId: String) {
        q.async { if let p = self.peers[peerId] { self.dial(p, ep) } }
    }

    func drop(_ s: SyncSession) {
        sessions[ObjectIdentifier(s)] = nil
        if let id = s.device?.id, presence[id] != nil, !isSessionOpen(id) {
            presence[id] = nil
            onPresence?(Array(presence.values))
        }
    }

    func lookupPeer(_ id: String) -> SyncPeerRecord? { peers[id] }

    func freshNonce(_ n: Data) -> Bool {
        if seenNonces[n] != nil { return false }
        seenNonces[n] = Date()
        return true
    }

    func authenticated(_ s: SyncSession) {
        // Two devices may dial each other at once: keep the session started by the lower device id.
        guard let pid = s.peer?.id else { return }
        for o in sessions.values where o !== s && o.authed && o.peer?.id == pid {
            let keepNew = s.initiatorId < o.initiatorId
            (keepNew ? o : s).close("duplicate session")
            if !keepNew { return }
        }
        var m = SyncMessage(t: "hello")
        m.device = me
        m.vector = replica.vector
        m.presence = [SyncPresence(device: me, screen: myScreen, at: Self.nowMs())] + Array(presence.values)
        s.sendSealed(m)
    }

    func received(_ m: SyncMessage, on s: SyncSession) {
        guard let peer = s.peer else { return }
        switch m.t {
        case "hello":
            s.device = m.device.map { SyncDevice(id: peer.id, name: String($0.name.prefix(60)), kind: peer.kind, app: $0.app.map { String($0.prefix(40)) }) }
            let d = replica.delta(for: m.vector ?? [:])
            var chunk: [SyncEntry] = []
            var bytes = 0
            for e in d {
                chunk.append(e)
                bytes += e.k.utf8.count + (e.v?.utf8.count ?? 0) + 64
                if chunk.count >= 300 || bytes > 600_000 {
                    var dm = SyncMessage(t: "delta"); dm.entries = chunk; s.sendSealed(dm)
                    chunk = []; bytes = 0
                }
            }
            if !chunk.isEmpty { var dm = SyncMessage(t: "delta"); dm.entries = chunk; s.sendSealed(dm) }
            s.ready = true
            if let ps = m.presence { mergePresence(ps, from: s) }
            if let dev = s.device { mergePresence([SyncPresence(device: dev, screen: m.presence?.first(where: { $0.device.id == peer.id })?.screen, at: Self.nowMs())], from: s) }
            log("sync session ready with \(peer.name) (\(d.count) fields sent)")
        case "delta":
            let applied = replica.merge(m.entries ?? [])
            guard !applied.isEmpty else { return }
            schedulePersist()
            onApplied?(applied)
            var fwd = SyncMessage(t: "delta"); fwd.entries = applied
            for o in sessions.values where o !== s && o.ready { o.sendSealed(fwd) }
        case "presence":
            mergePresence(m.presence ?? [], from: s)
        case "bye":
            s.close(nil)
        default:
            if let reply = onMessage?(m, peer) { s.sendSealed(reply) }
        }
    }

    private func mergePresence(_ ps: [SyncPresence], from s: SyncSession) {
        var changed: [SyncPresence] = []
        for p in ps.prefix(16) where p.device.id != me.id && InlySyncSpec.validId(p.device.id) {
            if let cur = presence[p.device.id], cur == p { continue }
            if let cur = presence[p.device.id], cur.at > p.at { continue }
            presence[p.device.id] = p
            changed.append(p)
        }
        guard !changed.isEmpty else { return }
        onPresence?(Array(presence.values))
        var fwd = SyncMessage(t: "presence"); fwd.presence = changed
        for o in sessions.values where o !== s && o.ready { o.sendSealed(fwd) }
    }

    private func broadcastPresence() {
        var m = SyncMessage(t: "presence")
        m.presence = [SyncPresence(device: me, screen: myScreen, at: Self.nowMs())]
        for s in sessions.values where s.ready { s.sendSealed(m) }
    }

    static func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    // MARK: local state

    /// Local writes. Unchanged values are skipped, so calling this often is cheap.
    public func set(_ values: [(String, String?)]) {
        q.async {
            var out: [SyncEntry] = []
            for (k, v) in values { if let e = self.replica.set(k, v) { out.append(e) } }
            guard !out.isEmpty else { return }
            self.schedulePersist()
            var m = SyncMessage(t: "delta"); m.entries = out
            for s in self.sessions.values where s.ready { s.sendSealed(m) }
        }
    }

    public func set(_ k: String, _ v: String?) { set([(k, v)]) }

    public func setScreen(_ screen: String?) {
        q.async {
            guard self.myScreen != screen else { return }
            self.myScreen = screen
            self.broadcastPresence()
        }
    }

    public func rename(_ name: String) {
        q.async {
            self.me.name = name
            if self.advertise { self.listener?.service = self.serviceRecord() }
        }
    }

    public func snapshot() -> SyncReplica { syncQ { replica } }
    public func currentPresence() -> [SyncPresence] { syncQ { Array(presence.values) } }

    private func schedulePersist() {
        guard !persistPending else { return }
        persistPending = true
        q.asyncAfter(deadline: .now() + 1) {
            self.persistPending = false
            self.persistReplica?(self.replica)
        }
    }

    public func flush() { syncQ { persistReplica?(replica) } }

    /// Sends one extra sealed message (for example "webpair-open") to a connected peer. False if it isn't connected.
    @discardableResult
    public func send(_ m: SyncMessage, to peerId: String) -> Bool {
        syncQ {
            guard let s = sessions.values.first(where: { $0.ready && $0.peer?.id == peerId }) else { return false }
            s.sendSealed(m)
            return true
        }
    }

    /// Merges entries that came from another transport (the opt-in iCloud copy) as if a peer had sent them.
    public func merge(_ entries: [SyncEntry]) {
        q.async {
            let applied = self.replica.merge(entries)
            guard !applied.isEmpty else { return }
            self.schedulePersist()
            self.onApplied?(applied)
            var fwd = SyncMessage(t: "delta"); fwd.entries = applied
            for s in self.sessions.values where s.ready { s.sendSealed(fwd) }
        }
    }

}

// MARK: - Session (one connection)

nonisolated final class SyncSession: @unchecked Sendable {
    unowned let node: InlySyncNode
    let transport: SyncTransport
    var pairInitiator: SyncPairInitiator?
    var pairAcceptor: SyncPairAcceptor?
    var sessionInitiator: SyncSessionInitiator?
    var dialing: String?
    private var keys: SyncSessionKeys?
    private var sendSeq: UInt64 = 0
    private var recvSeq: UInt64 = 0
    private(set) var authed = false
    var ready = false
    var peer: SyncPeerRecord?
    var device: SyncDevice?
    var initiatorId = ""
    private var closed = false
    private var failing = false
    private var leaveId: UUID?
    private var pairReported = false
    private var timeout: DispatchWorkItem?

    init(node: InlySyncNode, transport: SyncTransport) {
        self.node = node
        self.transport = transport
        leaveId = InlyNetwork.begin(host: "local", feature: .sync, capability: "nearby",
                                    purpose: "Syncing with a nearby device", optedIn: true)
        let t = DispatchWorkItem { [weak self] in
            guard let self, !self.authed, self.pairAcceptor == nil, self.pairInitiator == nil else { return }
            self.close("handshake timeout")
        }
        timeout = t
        node.q.asyncAfter(deadline: .now() + 30, execute: t)
    }

    func sendPlain(_ f: SyncHS) {
        guard let d = try? SyncJSON.wire(f) else { return }
        transport.sendFrame(d)
    }

    func sendSealed(_ m: SyncMessage) {
        guard let keys, authed, let d = try? SyncJSON.wire(m),
              let sealed = try? InlySyncCrypto.seal(d, key: keys.send, seq: sendSeq, dir: keys.sendDir) else { return }
        sendSeq += 1
        transport.sendFrame(sealed)
    }

    func handle(_ frame: Data) {
        do { try handleThrowing(frame) } catch {
            let why: String
            switch error {
            case SyncError.wrongCode: why = "Wrong code. Open Pair again for a new code."
            case SyncError.notPaired: why = "This device isn't paired."
            case SyncError.pairingClosed: why = "Pairing isn't open on the other device."
            case SyncError.refused(let r): why = r
            default: why = "\(error)"
            }
            if pairInitiator != nil || pairAcceptor != nil {
                if pairAcceptor != nil { var f = SyncHS(t: "fail"); f.reason = why; sendPlain(f) }
                pairReported = true
                node.onPairFailed?(why)
            } else if !authed, sessionInitiator == nil {
                var f = SyncHS(t: "fail"); f.reason = why; sendPlain(f)
            }
            // Let the refusal reach the other side before the socket closes.
            node.q.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.close("rejected: \(why)") }
            failing = true
        }
    }

    private func handleThrowing(_ frame: Data) throws {
        if failing { return }
        if let keys {
            let plain = try InlySyncCrypto.open(frame, key: keys.recv, expectedSeq: recvSeq, dir: keys.recvDir)
            recvSeq += 1
            let m = try SyncJSON.unwire(SyncMessage.self, plain)
            if !authed {
                // Acceptor side: the first sealed message proves the initiator holds K.
                authed = true
                timeout?.cancel()
                node.authenticated(self)
                if closed { return }
            }
            node.received(m, on: self)
            return
        }
        let f = try SyncJSON.unwire(SyncHS.self, frame)
        if let ini = pairInitiator {
            for r in try ini.handle(f) { sendPlain(r) }
            if let rec = ini.result { node.paired(rec); close(nil) }
            return
        }
        if let acc = pairAcceptor {
            for r in try acc.handle(f) { sendPlain(r) }
            if let rec = acc.result { node.paired(rec) }
            return
        }
        if let ini = sessionInitiator {
            let k = try ini.finish(f)
            keys = k
            peer = ini.peer
            initiatorId = node.me.id
            authed = true
            timeout?.cancel()
            node.authenticated(self)
            return
        }
        switch f.t {
        case "pair1":
            guard let code = node.consumePairWindow(kind: f.kind ?? "device") else { throw SyncError.pairingClosed }
            let acc = SyncPairAcceptor(me: node.me, code: code)
            pairAcceptor = acc
            timeout?.cancel()
            let t = DispatchWorkItem { [weak self] in if self?.closed == false, self?.pairAcceptor?.result == nil { self?.close("pairing timeout") } }
            node.q.asyncAfter(deadline: .now() + 300, execute: t)
            for r in try acc.handle(f) { sendPlain(r) }
        case "hello":
            let (reply, k, p) = try SyncSessionAcceptor.answer(f, me: node.me.id, lookup: { node.lookupPeer($0) }, fresh: { node.freshNonce($0) })
            sendPlain(reply)
            keys = k
            peer = p
            initiatorId = p.id
        default:
            throw SyncError.badFrame
        }
    }

    func close(_ why: String?) {
        guard !closed else { return }
        closed = true
        if let id = leaveId { InlyNetwork.end(id, status: why == nil ? .succeeded : .failed); leaveId = nil }
        timeout?.cancel()
        if let why { node.log("sync session closed: \(why)") }
        if pairInitiator != nil, pairInitiator?.result == nil, !pairReported {
            pairReported = true
            node.onPairFailed?("The other device closed pairing. Open Pair there again for a new code.")
        }
        transport.close()
        node.drop(self)
    }
}

// MARK: - Network.framework transport

nonisolated final class NWSyncTransport: SyncTransport, @unchecked Sendable {
    let conn: NWConnection
    weak var node: InlySyncNode?
    private var buffer = Data()
    private var started = false
    var label: String { "\(conn.endpoint)" }

    init(_ c: NWConnection, node: InlySyncNode) { self.conn = c; self.node = node }

    func start(_ ready: (@Sendable () -> Void)?) {
        guard !started else { return }
        started = true
        guard let node else { return }
        conn.stateUpdateHandler = { [weak self] st in
            guard let self, let node = self.node else { return }
            switch st {
            case .ready: ready?()
            case .waiting(let e):
                // A TLS key mismatch shows up here: the other side doesn't hold our pairing key.
                node.log("sync connection waiting: \(e)")
                node.transportClosed(self)
            case .failed: node.transportClosed(self)
            case .cancelled: node.transportClosed(self)
            default: break
            }
        }
        conn.start(queue: node.q)
        receive()
    }

    private func receive() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, err in
            guard let self, let node = self.node else { return }
            if let data { self.buffer.append(data) }
            do {
                while let f = try SyncFrame.take(&self.buffer) { node.receive(frame: f, from: self) }
            } catch {
                node.transportClosed(self)
                return
            }
            if done || err != nil { node.transportClosed(self); return }
            self.receive()
        }
    }

    func sendFrame(_ body: Data) {
        conn.send(content: SyncFrame.frame(body), completion: .contentProcessed { _ in })
    }

    func close() { conn.cancel() }
}
