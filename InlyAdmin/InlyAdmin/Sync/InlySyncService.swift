// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin only (pub-sync-nearby). Owns this iPhone's sync node: its device id, its copy of the shared state,
// and the devices it is paired with. Spec: ios/Shared/sync-protocol/INLY-SYNC-PROTOCOL.md (v1).
//
// Privacy: pairing keys live in the Keychain (this device only, readable while unlocked, never iCloud Keychain).
// The state copy lives in Application Support/InlySync with complete file protection and is excluded from backup.
// Nothing is sent anywhere except to devices Ry paired. Inly SI never runs remotely: sync carries state only.

import Foundation
import Network
import Observation
import Security
import UIKit

@MainActor
@Observable
final class InlySyncService {
    static let shared = InlySyncService()

    private(set) var me: SyncDevice
    private(set) var peers: [SyncPeerRecord] = []
    /// Devices online right now (presence is never stored).
    private(set) var online: [String: SyncPresence] = [:]
    /// Code this iPhone shows while another device pairs with it.
    private(set) var pairCode: String?
    /// One-time code for pairing a browser, from the Mac.
    private(set) var webCode: String?
    /// Where the Mac serves the web app on Ry's network (from the Mac's answer; never a public address).
    private(set) var webURL: String?
    private(set) var status: String = ""
    /// Bumped whenever remote fields land, so views can refresh.
    private(set) var revision = 0

    var nearbyOn: Bool {
        didSet { UserDefaults.standard.set(nearbyOn, forKey: Self.nearbyKey); nearbyOn ? start() : stop() }
    }
    /// iCloud copy (pub-sync-icloud). On by default; the Devices switch can turn it off and that choice is kept.
    /// End-to-end encrypted before upload (see InlySyncCloud). Only does anything in builds with INLY_SYNC_ICLOUD.
    var icloudOn: Bool {
        didSet { UserDefaults.standard.set(icloudOn, forKey: Self.icloudKey); InlySyncCloud.shared.setEnabled(icloudOn, service: self) }
    }

    /// Fields another device changed most recently (read when `revision` changes).
    @ObservationIgnored private(set) var lastApplied: [SyncEntry] = []

    @ObservationIgnored private var node: InlySyncNode?
    @ObservationIgnored private var replica: SyncReplica

    private static let nearbyKey = "inlySync.nearby"
    private static let icloudKey = "inlySync.icloud"

    private init() {
        let id = InlySyncKeychain.deviceId()
        let name = UIDevice.current.name.isEmpty ? "iPhone" : UIDevice.current.name
        let kind = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        me = SyncDevice(id: id, name: String(name.prefix(60)), kind: kind, app: "Inly Admin")
        replica = InlySyncFiles.loadReplica(deviceId: id)
        peers = InlySyncKeychain.loadPeers()
        nearbyOn = UserDefaults.standard.object(forKey: Self.nearbyKey) as? Bool ?? true
        // On unless the person turned it off (an unset key means on). Before 18 Nov 2026 unset meant off; nothing
        // was ever stored for "off" except by flipping the switch, so an explicit choice still wins.
        icloudOn = UserDefaults.standard.object(forKey: Self.icloudKey) as? Bool ?? true
        // didSet doesn't run in init, so start the iCloud copy here when it's on.
        InlySyncCloud.shared.setEnabled(icloudOn, service: self)
    }

    /// The Mac is already paired for Inly Admin, so its sync key comes from that pairing (no second code).
    private func macPeer() -> SyncPeerRecord? {
        guard let rec = AdminKeychain.load() else { return nil }
        let key = InlySyncCrypto.keyFromAdminPairing(rec.key, phoneId: rec.deviceId, macId: rec.relayId)
        return SyncPeerRecord(id: rec.relayId, name: "Mac", kind: "mac", key: key, pairedAt: rec.pairedAt, via: "admin-pairing")
    }

    private var allPeers: [SyncPeerRecord] {
        var list = peers.filter { $0.via == "code" }
        if let mac = macPeer(), !list.contains(where: { $0.id == mac.id }) { list.append(mac) }
        return list
    }

    /// The iPhone's sync id is its Inly Admin device id once paired with the Mac, so the Mac knows it.
    private func syncId() -> String { AdminKeychain.load()?.deviceId ?? me.id }

    func start() {
        guard nearbyOn, node == nil else { return }
        let id = syncId()
        if id != me.id { me.id = id; if replica.deviceId != id { replica = InlySyncFiles.loadReplica(deviceId: id) } }
        let n = InlySyncNode(me: me, replica: replica, peers: allPeers)
        Self.wire(n, to: self)
        node = n
        n.start()
        status = "Nearby is on"
        publishDevice()
    }

    func stop() {
        guard let n = node else { return }
        n.flush()
        n.stop()
        node = nil
        online = [:]
        status = "Nearby is off"
    }

    /// Callbacks arrive on the node's queue. They are built outside the main actor and hop back to it.
    nonisolated private static func wire(_ n: InlySyncNode, to service: InlySyncService) {
        n.log = { line in
            #if DEBUG
            print("[sync] \(line)")
            #endif
        }
        n.persistReplica = { r in InlySyncFiles.saveReplica(r) }
        n.persistPeers = { list in
            let mine = list.filter { $0.via == "code" }
            Task { @MainActor in InlySyncKeychain.savePeers(mine); service.peers = mine }
        }
        n.onApplied = { entries in Task { @MainActor in service.applied(entries) } }
        n.onPresence = { ps in Task { @MainActor in service.updatePresence(ps) } }
        n.onPaired = { rec in Task { @MainActor in service.pairCode = nil; service.status = "Paired with \(rec.name) · \(InlySyncCrypto.fingerprint(rec.key))" } }
        n.onPairFailed = { why in Task { @MainActor in service.pairCode = nil; service.status = why } }
        n.onMessage = { m, peer in
            if m.t == "webpair-code", peer.kind == "mac" {
                let code = m.code, url = m.url
                Task { @MainActor in service.webCode = code; service.webURL = url; service.status = code == nil ? (m.note ?? "The Mac didn't open pairing.") : "Type this code in the browser" }
            }
            return nil
        }
    }

    private func applied(_ entries: [SyncEntry]) {
        if let n = node { replica = n.snapshot() }
        lastApplied = entries
        revision &+= 1
    }

    private func updatePresence(_ ps: [SyncPresence]) {
        let cutoff = Int64(Date().timeIntervalSince1970 * 1000) - 70_000
        var next: [String: SyncPresence] = [:]
        for p in ps where p.at >= cutoff && p.device.id != me.id { next[p.device.id] = p }
        online = next
    }

    // MARK: State

    func value(_ k: String) -> String? { node?.snapshot().value(k) ?? replica.value(k) }
    func keys(prefix: String) -> [String] { (node?.snapshot() ?? replica).keys(prefix: prefix) }
    func json<T: Decodable>(_ t: T.Type, _ k: String) -> T? { SyncJSON.decode(t, value(k)) }

    func set(_ k: String, _ v: String?) { set([(k, v)]) }
    func set(_ values: [(String, String?)]) {
        guard let node else { return }
        node.set(values)
        InlySyncCloud.shared.didSet(values, service: self)
    }
    func setScreen(_ screen: String?) { node?.setScreen(screen) }

    /// Entries for the iCloud copy (same state model).
    func snapshotEntries() -> [SyncEntry] { Array((node?.snapshot() ?? replica).entries.values) }
    func mergeFromCloud(_ entries: [SyncEntry]) {
        // Cloud entries are merged as if a peer had sent them; the node forwards anything new.
        node?.merge(entries)
    }

    private func publishDevice() {
        set("device.\(me.id)", SyncJSON.encode(me))
    }

    /// Paired devices with their names, newest name from their own `device.` field.
    var devices: [SyncDevice] {
        var out: [SyncDevice] = []
        for k in keys(prefix: "device.") { if let d = json(SyncDevice.self, k), d.id != me.id { out.append(d) } }
        for p in allPeers where !out.contains(where: { $0.id == p.id }) { out.append(SyncDevice(id: p.id, name: p.name, kind: p.kind)) }
        return out.sorted { $0.name < $1.name }
    }

    func name(of id: String) -> String {
        if id == me.id { return me.name }
        return json(SyncDevice.self, "device.\(id)")?.name ?? allPeers.first(where: { $0.id == id })?.name ?? "your other device"
    }

    // MARK: Pairing

    /// Shows a one-time code here for 5 minutes. The other device types it.
    func showPairCode() {
        if node == nil { start() }
        pairCode = node?.openPairWindow(minutes: 5, kinds: ["iphone", "ipad", "android", "mac"])
        status = "Type this code on your other device"
    }

    func cancelPairCode() { node?.closePairWindow(); pairCode = nil }

    /// Types a code shown on another nearby device.
    func enterPairCode(_ code: String) {
        if node == nil { start() }
        status = "Pairing…"
        node?.pair(code: code)
    }

    /// Asks the Mac for a code that a browser types (or opens as a link).
    func pairBrowser() {
        webCode = nil
        guard let mac = macPeer() else { status = "Pair Inly Admin with your Mac first."; return }
        if node == nil { start() }
        let sent = node?.send(SyncMessage(t: "webpair-open"), to: mac.id) ?? false
        status = sent ? "Asking your Mac…" : "Your Mac isn't reachable. Is the Inly relay running?"
    }

    func forget(_ id: String) {
        node?.removePeer(id)
        peers.removeAll { $0.id == id }
        InlySyncKeychain.savePeers(peers)
    }

    func isOnline(_ id: String) -> Bool { online[id] != nil }
}

// MARK: - Storage

nonisolated enum InlySyncFiles {
    static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let d = base.appendingPathComponent("InlySync", isDirectory: true)
        if !FileManager.default.fileExists(atPath: d.path) {
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            var v = URLResourceValues(); v.isExcludedFromBackup = true
            var u = d; try? u.setResourceValues(v)
        }
        return d
    }

    static func loadReplica(deviceId: String) -> SyncReplica {
        let url = dir.appendingPathComponent("state.json")
        if let d = try? Data(contentsOf: url), let r = try? JSONDecoder().decode(SyncReplica.self, from: d), r.deviceId == deviceId { return r }
        return SyncReplica(deviceId: deviceId)
    }

    static func saveReplica(_ r: SyncReplica) {
        guard let d = try? JSONEncoder().encode(r) else { return }
        try? d.write(to: dir.appendingPathComponent("state.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Before anything another device sent replaces or removes local data, the local copy is kept here.
    static func backup(_ data: Data, name: String) {
        let d = dir.appendingPathComponent("backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let stamp = Int(Date().timeIntervalSince1970)
        try? data.write(to: d.appendingPathComponent("\(stamp)-\(name)"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

nonisolated enum InlySyncKeychain {
    private static let service = "com.inly.hub.admin.sync"

    private static func read(_ account: String) -> Data? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    private static func write(_ account: String, _ data: Data) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        add[kSecAttrSynchronizable as String] = false
        SecItemAdd(add as CFDictionary, nil)
    }

    static func deviceId() -> String {
        if let d = read("device-id"), let s = String(data: d, encoding: .utf8), InlySyncSpec.validId(s) { return s }
        let id = InlySyncSpec.newDeviceId(prefix: "iphone")
        write("device-id", Data(id.utf8))
        return id
    }

    static func loadPeers() -> [SyncPeerRecord] {
        guard let d = read("peers") else { return [] }
        return (try? JSONDecoder().decode([SyncPeerRecord].self, from: d)) ?? []
    }

    static func savePeers(_ list: [SyncPeerRecord]) {
        guard let d = try? JSONEncoder().encode(list) else { return }
        write("peers", d)
    }
}
