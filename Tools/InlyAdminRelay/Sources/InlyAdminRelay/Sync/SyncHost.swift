// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// The Mac as one of Ry's Inly devices: holds a copy of the synced app state, talks to his paired iPhone over
// nearby sync, serves the local web app (this Mac and his own network only), and publishes the Goals list.
// State and keys live in ~/Library/Application Support/InlyAdminRelay/sync with 0600 permissions.

import Foundation
import Network

enum SyncStore {
    static var dir: URL {
        let d = Store.dir.appendingPathComponent("sync", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return d
    }
    static var stateURL: URL { dir.appendingPathComponent("state.json") }
    static var peersURL: URL { dir.appendingPathComponent("peers.json") }
    static var webWindowURL: URL { dir.appendingPathComponent("web-pair-window.json") }

    static func loadReplica(deviceId: String) -> SyncReplica {
        if let d = try? Data(contentsOf: stateURL), let r = try? JSONDecoder().decode(SyncReplica.self, from: d), r.deviceId == deviceId { return r }
        return SyncReplica(deviceId: deviceId)
    }

    static func saveReplica(_ r: SyncReplica) {
        if let d = try? JSONEncoder().encode(r) { try? Store.writePrivate(d, to: stateURL) }
    }

    static func loadPeers() -> [SyncPeerRecord] {
        guard let d = try? Data(contentsOf: peersURL) else { return [] }
        return (try? JSONDecoder().decode([SyncPeerRecord].self, from: d)) ?? []
    }

    static func savePeers(_ p: [SyncPeerRecord]) {
        // The iPhone's record is derived from the Inly Admin pairing on every start; only code pairings are stored.
        let stored = p.filter { $0.via == "code" }
        if let d = try? JSONEncoder().encode(stored) { try? Store.writePrivate(d, to: peersURL) }
    }

    /// `inlyadmin-relay web-pair`: a one-attempt, 5-minute code for a browser, shown in the terminal.
    static func openWebWindow() throws -> PairWindow {
        var g = SystemRandomNumberGenerator()
        let code = String(format: "%06d", Int.random(in: 0...999_999, using: &g))
        let w = PairWindow(code: code, expires: Date().addingTimeInterval(300), used: false)
        try Store.writePrivate(try JSONEncoder().encode(w), to: webWindowURL)
        return w
    }

    static func consumeWebWindow() -> String? {
        guard let d = try? Data(contentsOf: webWindowURL), let w = try? JSONDecoder().decode(PairWindow.self, from: d) else { return nil }
        try? FileManager.default.removeItem(at: webWindowURL)
        guard !w.used, w.expires > Date() else { return nil }
        return w.code
    }
}

final class SyncHost {
    let node: InlySyncNode
    let web: WebGateway?
    private let goals: OvernightStore?
    private var goalsTimer: DispatchSourceTimer?

    static var macName: String { Host.current().localizedName ?? "Mac" }

    init(goals: OvernightStore?, webRoot: URL?, webPort: UInt16, lanWeb: Bool) {
        let me = SyncDevice(id: Store.relayId, name: Self.macName, kind: "mac", app: "Inly relay")
        var peers = SyncStore.loadPeers()
        if let p = Store.loadPairing() {
            let key = InlySyncCrypto.keyFromAdminPairing(p.key, phoneId: p.deviceId, macId: me.id)
            peers.removeAll { $0.id == p.deviceId }
            peers.append(SyncPeerRecord(id: p.deviceId, name: p.deviceName, kind: "iphone", key: key, pairedAt: p.pairedAt, via: "admin-pairing"))
        }
        let n = InlySyncNode(me: me, replica: SyncStore.loadReplica(deviceId: me.id), peers: peers)
        node = n
        self.goals = goals
        web = webRoot.map { WebGateway(node: n, root: $0, port: webPort, lan: lanWeb) }
        node.log = { log($0) }
        node.persistReplica = { SyncStore.saveReplica($0) }
        node.persistPeers = { SyncStore.savePeers($0) }
        node.externalPairCode = { kind in kind == "web" ? SyncStore.consumeWebWindow() : nil }
        node.onMessage = { [weak node] m, peer in
            // Only a native paired device may open a browser pairing window; the code goes back to it alone.
            guard m.t == "webpair-open", peer.kind != "web", let node else { return nil }
            var r = SyncMessage(t: "webpair-code")
            r.code = node.openPairWindow(minutes: 5, kinds: ["web"])
            r.note = "Valid for one try, 5 minutes."
            r.url = lanWeb && webRoot != nil ? "https://\(WebTLS.localHostName):\(webPort + 1)/" : "http://localhost:\(webPort)/"
            log("browser pairing window opened from \(peer.name)")
            return r
        }
    }

    func start(syncPort: UInt16?) {
        node.start(port: syncPort)
        node.set("device.\(node.me.id)", SyncJSON.encode(node.me))
        web?.start()
        let t = DispatchSource.makeTimerSource(queue: node.q)
        t.schedule(deadline: .now() + 2, repeating: 60)
        t.setEventHandler { [weak self] in self?.publishGoals() }
        t.resume()
        goalsTimer = t
    }

    struct GoalsSnapshot: Codable, Equatable {
        var goals: [Goal]
        var lastRun: String?
    }

    /// The Goals list as the overnight planner holds it, so the web and other devices can show and review it.
    private func publishGoals() {
        guard let goals else { return }
        let snap = GoalsSnapshot(goals: goals.loadGoals(), lastRun: goals.lastRunSummary)
        let current = SyncJSON.decode(GoalsSnapshot.self, node.snapshot().value("goals.snapshot"))
        if current != snap, let v = SyncJSON.encode(snap) { node.set("goals.snapshot", v) }
    }
}
