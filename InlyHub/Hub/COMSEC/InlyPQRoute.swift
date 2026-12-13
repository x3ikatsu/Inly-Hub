// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Integration point for Hub's post-quantum channel. NO crypto lives here: the hybrid X25519 + ML-KEM-768 handshake
// and the session keys come from Inly Security's patch (CryptoKit MLKEM768 + HKDF, ChaChaPoly for data).
// This file only decides which hosts must go through that channel and logs the negotiated suite in DEBUG builds.
//
// Hub network map (1 Dec 2026):
//  - maps.apple.com, shazam.apple.com, appleid.apple.com: Apple frameworks open their own TLS. Not Inly's to change.
//  - InlyNetwork.data(for:) (direct / InlyRelayProxy session): no callers today.
//  - InlyPasskeyBinding: endpoint is nil, so it never sends.
//  - COMSEC v1 (Hub <-> Mind): in code, but nothing starts a session (no Mind transport in Hub).
// So no Hub byte reaches an Inly server today; every Inly host added later must route through `requiresPQ`.
import Foundation
#if canImport(os)
import os
#endif

nonisolated enum InlyKeyExchangeSuite: String, Sendable, CaseIterable {
    /// inly-comsec/v2: X25519 + ML-KEM-768 hybrid (Security's patch).
    case hybridX25519MLKEM768 = "X25519+ML-KEM-768"
    /// inly-comsec/v1: X25519 only. Classical.
    case classicalX25519 = "X25519"
    /// The platform's own TLS (Apple frameworks). Not negotiated by Hub.
    case systemTLS = "system-TLS"

    var isPostQuantum: Bool { self == .hybridX25519MLKEM768 }
}

nonisolated enum InlyPQRoute {
    /// Inly-owned hosts. Traffic to these must use Security's hybrid channel; none are called by Hub yet.
    /// inlysi.us is Inly's public domain (Ry confirmed 9 Dec 2026); inly-si.com stays listed during the transition.
    static let inlyHostSuffixes = ["inlysi.us", "inly-si.com"]

    /// Security rule: the first Hub build that speaks to an Inly server refuses classical fallback (requireV2).
    static let requireHybrid = true

    static func isInlyHost(_ host: String) -> Bool {
        let h = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return inlyHostSuffixes.contains { h == $0 || h.hasSuffix("." + $0) }
    }

    /// True when a request to `host` must not leave the phone unless the hybrid channel is up.
    static func requiresPQ(host: String) -> Bool { requireHybrid && isInlyHost(host) }

    /// Whether a negotiated suite is acceptable for `host`. A classical suite to an Inly host is a downgrade.
    static func accepts(_ suite: InlyKeyExchangeSuite, host: String) -> Bool {
        if isInlyHost(host) { return suite.isPostQuantum || !requireHybrid }
        return true
    }

    /// The only text the DEBUG log ever writes: suite, protocol label and host. Never keys, secrets, ids or bodies.
    static func logLine(suite: InlyKeyExchangeSuite, proto: String, host: String) -> String {
        let safeProto = String(proto.filter { $0.isLetter || $0.isNumber || "-/.".contains($0) }.prefix(32))
        let safeHost = String(host.lowercased().filter { $0.isLetter || $0.isNumber || "-.".contains($0) }.prefix(253))
        return "pq-suite \(suite.rawValue) proto=\(safeProto) host=\(safeHost)"
    }

    /// Call once per confirmed session from Security's channel. Compiles to nothing in release builds.
    static func logNegotiated(suite: InlyKeyExchangeSuite, proto: String, host: String) {
        #if DEBUG
        let line = logLine(suite: suite, proto: proto, host: host)
        #if canImport(os)
        Logger(subsystem: "com.inly.hub", category: "pq").debug("\(line, privacy: .public)")
        #else
        print(line)
        #endif
        #endif
    }
}
