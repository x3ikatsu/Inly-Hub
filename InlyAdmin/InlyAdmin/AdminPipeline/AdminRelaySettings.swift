// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin only. The Inly SI Mind relay address (host and port) is set in Inly Admin settings.
// It is not a secret and lives in UserDefaults. No address is hardcoded. The pairing key stays
// in the Keychain, ThisDeviceOnly, and never syncs.

import Foundation
import Network

enum AdminRelaySettings {
    static let hostKey = "inlyAdminRelayHost"
    static let portKey = "inlyAdminRelayPort"
    static let defaultPort: UInt16 = 8710

    static var host: String {
        get {
            (UserDefaults.standard.string(forKey: hostKey) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        set {
            UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: hostKey)
        }
    }

    static var port: UInt16 {
        get {
            let stored = UserDefaults.standard.object(forKey: portKey)
            let n: Int
            if let i = stored as? Int { n = i }
            else if let s = stored as? String, let i = Int(s) { n = i }
            else { n = Int(defaultPort) }
            guard (1...65535).contains(n) else { return defaultPort }
            return UInt16(n)
        }
        set { UserDefaults.standard.set(Int(newValue), forKey: portKey) }
    }

    static var isConfigured: Bool { !host.isEmpty }

    /// Parse "host:port", "[IPv6]:port", or a bare host (port defaults to 8710).
    static func parse(_ raw: String) -> (host: String, port: UInt16)? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if t.lowercased().hasPrefix("http://") || t.lowercased().hasPrefix("https://") { return nil }
        if t.hasPrefix("[") {
            guard let close = t.firstIndex(of: "]") else { return nil }
            let host = String(t[t.index(after: t.startIndex)..<close])
            var port = defaultPort
            let after = t.index(after: close)
            if after < t.endIndex, t[after] == ":" {
                guard let p = UInt16(t[t.index(after: after)...]), p > 0 else { return nil }
                port = p
            }
            guard !host.isEmpty else { return nil }
            return (host, port)
        }
        if let colon = t.lastIndex(of: ":"), t.firstIndex(of: ":") == colon {
            let host = String(t[..<colon])
            guard !host.isEmpty, !host.contains(" "), let p = UInt16(t[t.index(after: colon)...]), p > 0 else { return nil }
            return (host, p)
        }
        if t.contains(":") { return nil } // unbracketed IPv6
        guard !t.contains(" ") else { return nil }
        return (t, defaultPort)
    }

    static func save(host: String, port: UInt16) {
        Self.host = host
        Self.port = port
    }

    static var endpoint: NWEndpoint? {
        guard isConfigured, let p = NWEndpoint.Port(rawValue: port) else { return nil }
        return .hostPort(host: NWEndpoint.Host(host), port: p)
    }

    static var display: String {
        guard isConfigured else { return "" }
        if host.contains(":") { return "[\(host)]:\(port)" }
        return "\(host):\(port)"
    }
}
