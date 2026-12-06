// AdminNetworkGuard.swift — Inly Admin network allowlist (ADMIN PUSH: admin-network-guard, needs Face ID).
//
// Policy (Ry, 2026-11-18, updated 2026-11-23): Inly Admin's only peer is the paired Inly SI Mind
// relay (or, until that move is finished, the Mac relay). The address is set in Inly Admin settings.
// After the 23 Nov 2026 move, that address may be on the internet, not only the local network.
// Every session still needs the AdminWire handshake with the pinned pair key. Apple online services,
// web URLs, and outbound links stay off. Inly Admin never listens for incoming connections.
//
// What this guard can and can't do, honestly:
// - An iOS app can't switch off the phone's Wi-Fi or stop other apps. This guard only decides what Inly Admin's
//   OWN code may open: every call site asks `check(_:over:)` first and refuses on `.deny`.
// - It can't see Apple frameworks' own traffic (CloudKit, WeatherKit, MapKit, ShazamKit, Sign in with Apple, the
//   geocoder). Ry chose to turn those off in Admin, so `.appleService(...)` is always denied, CloudKit included.
// - It can't verify crypto. A relay target is only "allowed pending handshake"; the link must then call
//   `confirmHandshake` with the relay id and key fingerprint the AdminWire handshake proved, and drop the
//   connection if that returns false.
//
// Ry's answers (Nov 18, 2026): Admin's iCloud sync goes through the Mac (the Mac uploads to CloudKit), Admin connects
// to the Mac only (no other iPhones or iPads, and Admin never listens for incoming connections), Apple online
// services and outbound links are off in Admin. There are no exceptions.
//
// NOT WIRED IN YET. Wiring it before the Mac-side sync forwarding exists would stop Admin's iCloud sync, so it
// goes in together with that work. See plans/inlysi-encryption-plan.md sections 16.4 to 16.6.
import Foundation

nonisolated enum AdminNetworkInterface: String, Sendable, Codable {
    case wifi, wiredEthernet, cellular, loopback, other, unknown
}

nonisolated enum AdminNetworkTarget: Sendable, Equatable {
    /// A Bonjour service instance, e.g. the relay's `_inlyadmin._tcp` advert.
    case bonjour(name: String, type: String, domain: String)
    /// A resolved host and port.
    case hostPort(host: String, port: UInt16)
    /// Any HTTP(S) or WebSocket URL. Admin never needs one.
    case url(URL)
    /// An Apple framework that goes online on Admin's behalf: "cloudkit", "weatherkit", "mapkit", "shazamkit",
    /// "sign-in-with-apple", "geocoder". Always denied in Admin.
    case appleService(String)
    /// Handing a link to another app (Safari, Reminders) with openURL. Always denied in Admin.
    case outboundLink(URL)
}

/// What the phone remembers about the paired relay. `relayId` and `keyFingerprint` come from AdminPairingRecord
/// (AdminWire.fingerprint of the pair key); service name, host and port are the last verified ones.
nonisolated struct AdminPinnedRelay: Sendable, Equatable, Codable {
    var relayId: String
    var keyFingerprint: String
    var serviceName: String?
    var host: String?
    var port: UInt16?
}

nonisolated enum AdminNetworkVerdict: Sendable, Equatable {
    case allowPendingHandshake
    case deny(String)

    var isAllowed: Bool { if case .deny = self { return false } else { return true } }
}

nonisolated struct AdminNetworkGuard: Sendable {
    static let relayServiceType = "_inlyadmin._tcp"

    var pinned: AdminPinnedRelay?
    /// True only while Ry is on the pairing screen: the configured Inly SI Mind address may be tried, and the
    /// 6-digit commit-reveal in AdminWire decides. Off the rest of the time.
    var pairingWindowOpen = false
    /// DEBUG simulator only (the `-inlyAdminHost 127.0.0.1:7788` hook). Keep false in release.
    var allowLoopbackRelay = false
    /// Host and port Ry set in Inly Admin settings. Not a secret. Empty means nothing is configured yet.
    /// When these match the target, a public address and cellular are allowed; the handshake still pins the key.
    var configuredHost: String? = nil
    var configuredPort: UInt16? = nil

    init(pinned: AdminPinnedRelay?, pairingWindowOpen: Bool = false, allowLoopbackRelay: Bool = false,
         configuredHost: String? = nil, configuredPort: UInt16? = nil) {
        self.pinned = pinned
        self.pairingWindowOpen = pairingWindowOpen
        self.allowLoopbackRelay = allowLoopbackRelay
        self.configuredHost = configuredHost
        self.configuredPort = configuredPort
    }

    func isConfigured(_ host: String, port: UInt16) -> Bool {
        guard let want = configuredHost, let wantPort = configuredPort, !want.isEmpty else { return false }
        return Self.normalise(want) == Self.normalise(host) && wantPort == port
    }

    func check(_ target: AdminNetworkTarget, over iface: AdminNetworkInterface) -> AdminNetworkVerdict {
        switch target {
        case .url(let u):
            return .deny("Admin never opens web or WebSocket URLs (\(u.host ?? "no host")).")
        case .appleService(let raw):
            return .deny("\(raw.lowercased()) goes to Apple's servers, not your Mac. It's off in Inly Admin.")
        case .outboundLink(let u):
            return .deny("Inly Admin doesn't open links in other apps (\(u.scheme ?? "link")).")
        case .bonjour(let name, let type, let domain):
            if let bad = interfaceProblem(iface, loopbackOK: false) { return .deny(bad) }
            guard type.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) == Self.relayServiceType else {
                return .deny("Only the Inly Admin relay service is allowed, not \(type).")
            }
            guard Self.isLocalDomain(domain) else { return .deny("Bonjour domain \(domain) isn't the local network.") }
            if let p = pinned {
                guard let want = p.serviceName, want.caseInsensitiveCompare(name) == .orderedSame else {
                    return .deny("\(name) isn't your paired Mac.")
                }
                return .allowPendingHandshake
            }
            return pairingWindowOpen ? .allowPendingHandshake : .deny("Not paired. Open pairing on the phone first.")
        case .hostPort(let rawHost, let port):
            let host = Self.normalise(rawHost)
            let configured = isConfigured(host, port: port)
            let loop = Self.isLoopback(host)
            if loop, !(allowLoopbackRelay || configured) {
                return .deny("Loopback is only allowed in the DEBUG simulator.")
            }
            // The configured Inly SI Mind address may be used over Wi-Fi, Ethernet, or cellular.
            // Other destinations still cannot use cellular, and public hosts are refused unless configured.
            if configured {
                if let bad = interfaceProblem(iface, loopbackOK: allowLoopbackRelay || configured, allowCellular: true) {
                    return .deny(bad)
                }
                guard pinned != nil || pairingWindowOpen else {
                    return .deny("Not paired. Open pairing on the phone first.")
                }
                return .allowPendingHandshake
            }
            if let bad = interfaceProblem(iface, loopbackOK: allowLoopbackRelay, allowCellular: false) {
                return .deny(bad)
            }
            guard loop || Self.isLocalHost(host) else { return .deny("\(host) is outside your local network.") }
            guard let p = pinned else {
                return pairingWindowOpen ? .allowPendingHandshake : .deny("Not paired. Open pairing on the phone first.")
            }
            guard let want = p.host, Self.normalise(want) == host, p.port == port else {
                return .deny("\(host):\(port) isn't your paired Inly SI Mind server.")
            }
            return .allowPendingHandshake
        }
    }

    /// Admin never accepts incoming connections (no NWListener, no Bonjour advert). Sync with the Mac runs over the
    /// outbound relay link instead.
    func checkListen(serviceType: String) -> AdminNetworkVerdict {
        .deny("Inly Admin doesn't accept incoming connections (\(serviceType)). Only it dials the Mac.")
    }

    /// Call after the AdminWire handshake. False means drop the connection.
    func confirmHandshake(relayId: String, keyFingerprint: String) -> Bool {
        guard let p = pinned else { return pairingWindowOpen }
        return Self.same(p.relayId, relayId) && Self.same(p.keyFingerprint, keyFingerprint)
    }

    // MARK: helpers

    private func interfaceProblem(_ iface: AdminNetworkInterface, loopbackOK: Bool, allowCellular: Bool = false) -> String? {
        switch iface {
        case .wifi, .wiredEthernet: return nil
        case .loopback: return loopbackOK ? nil : "Loopback isn't the Inly SI Mind relay."
        case .cellular: return allowCellular ? nil : "Admin never uses cellular."
        case .other, .unknown: return "Unknown network path, refused."
        }
    }

    static func normalise(_ host: String) -> String {
        var h = host.lowercased()
        if h.hasPrefix("["), h.hasSuffix("]") { h = String(h.dropFirst().dropLast()) }
        if let pct = h.firstIndex(of: "%") { h = String(h[..<pct]) }
        while h.hasSuffix(".") { h.removeLast() }
        return h
    }

    static func isLocalDomain(_ domain: String) -> Bool {
        let d = normalise(domain)
        return d.isEmpty || d == "local"
    }

    static func isLoopback(_ host: String) -> Bool {
        host == "localhost" || host == "::1" || host.hasPrefix("127.")
    }

    /// Private or link-local addresses and `.local` names only. Public addresses are refused here;
    /// the configured Inly SI Mind host is allowed earlier, before this check.
    static func isLocalHost(_ host: String) -> Bool {
        if host.hasSuffix(".local") { return host.count > 6 }
        if let v4 = ipv4(host) {
            switch (v4[0], v4[1]) {
            case (10, _), (192, 168), (169, 254): return true
            case (172, let b) where (16...31).contains(b): return true
            default: return false
            }
        }
        if host.contains(":") {
            return host.hasPrefix("fe8") || host.hasPrefix("fe9") || host.hasPrefix("fea") || host.hasPrefix("feb")
                || host.hasPrefix("fd")
        }
        return false
    }

    static func ipv4(_ host: String) -> [Int]? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var out: [Int] = []
        for p in parts {
            guard !p.isEmpty, p.count <= 3, p.allSatisfy(\.isNumber), let n = Int(p), n <= 255 else { return nil }
            out.append(n)
        }
        return out
    }

    static func same(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var diff: UInt8 = 0
        for i in x.indices { diff |= x[i] ^ y[i] }
        return diff == 0
    }
}
