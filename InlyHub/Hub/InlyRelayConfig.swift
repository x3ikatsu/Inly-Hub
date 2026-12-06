// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// GB-48 privacy relay config (pure Foundation, unit-tested on the Mac: TESTING/unit/run-relay-tests.sh).
// See InlyRelayProxy.swift for how the Hub uses it. Privacy only; exits change on Admin's schedule only.

import Foundation

#if !INLY_ADMIN
nonisolated struct InlyRelayConfig: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case socks5, httpConnect }
    struct Exit: Codable, Equatable, Sendable {
        var host: String
        var port: UInt16
        var kind: Kind = .socks5
        /// HTTP CONNECT only: TLS to the relay itself.
        var tls: Bool? = nil
    }
    var version: Int = 1
    var exits: [Exit] = []
    /// Admin's rotation period. 6 hours.
    var rotationSeconds: Int = InlyRelayConfig.sixHours
    /// Rotation anchor chosen by Admin (seconds since 1970). nil = midnight UTC, 1 Jan 2026.
    var epoch: Double? = nil
    /// The relays must be Inly's own: every exit host must end with one of these (e.g. the Mind PC's relay name).
    var inlyRelayDomains: [String] = []

    static let sixHours = 6 * 60 * 60
    static let defaultEpoch: Double = 1_767_225_600   // 2026-01-01T00:00:00Z

    /// The exit for `date`, on Admin's fixed schedule only.
    func exit(at date: Date) -> (index: Int, exit: Exit)? {
        guard !exits.isEmpty else { return nil }
        let period = Double(max(rotationSeconds, 60))
        let slot = Int(floor((date.timeIntervalSince1970 - (epoch ?? Self.defaultEpoch)) / period))
        let i = ((slot % exits.count) + exits.count) % exits.count
        return (i, exits[i])
    }

    /// True when `host` is one of Inly's own relays.
    func isInlyRelay(_ host: String) -> Bool {
        let h = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !h.isEmpty else { return false }
        return inlyRelayDomains.contains { raw in
            let d = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return !d.isEmpty && (h == d || h.hasSuffix("." + d))
        }
    }
}

/// Why a route is being asked for. Only the schedule may pick an exit (privacy, not evasion).
nonisolated enum InlyRelayReason: Sendable, Equatable {
    case schedule
    /// Any attempt to pick another exit after a failure or a refusal. Always denied.
    case retryAfterFailure
}

#endif
