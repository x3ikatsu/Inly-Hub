// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Not active. No relays are running, and nothing calls the session below yet. Apple Maps, Shazam, Sign in with
// Apple, and Apple Music open their own connections and would not be routed through this even after a relay exists.
//
// Design, for when Inly's own relays exist. Purpose: privacy only. It is never used to get around a platform's checks:
// the exit would change only on Inly Admin's fixed schedule (every 6 hours), never because a request failed or was
// refused, and a failure would only fall back to a direct connection.
//
// How it would work
//  - iOS 17+ Network framework ProxyConfiguration (SOCKS5 or HTTP CONNECT) on InlyNetwork.data(for:), which has no
//    callers today. Other Hub code does not use this session.
//  - Config-driven. With no config the Hub goes direct. Config would come from Application Support/InlyRelay/relay.json
//    or the Info.plist key `InlyRelay`. A relay key, if one is ever needed, lives in the Keychain
//    (service com.inly.relay, account = exit host) and is never logged.
//  - Exit = floor((now - epoch) / rotation) mod exits.count; rotation is 6 h unless Admin sets otherwise.
//  - If a relay can't be reached, the request is retried once directly and the relay rests for 5 minutes.
//  - Every route decision goes through InlyShield.check(.relayRoute(...)).
//  - Enrolment can mark a new install as willing. That does not route traffic while no relay is configured.

import Foundation
import Network
import Security

#if !INLY_ADMIN
@MainActor
enum InlyRelayProxy {
    static let enabledKey = InlySettingsKey.relayEnabled.rawValue
    static let downFor: TimeInterval = 5 * 60

    // MARK: Enrolment

    /// First launch: new users are on automatically. Existing installs: left as they are (direct) for now.
    static func enrollOnLaunch(_ d: UserDefaults = .standard) {
        guard d.object(forKey: enabledKey) == nil else { return }
        d.set(InlyOnboardingMemory.opening(d) == .firstRun, forKey: enabledKey)
    }

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    // MARK: Config

    static var configURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("InlyRelay", isDirectory: true).appendingPathComponent("relay.json")
    }

    /// File first (delivered by Admin / Mind), then Info.plist. Bounded and validated through InlyShield.
    static func loadConfig() -> InlyRelayConfig? {
        if let url = configURL, let data = try? Data(contentsOf: url), data.count < 64 * 1024,
           InlyShield.check(.boundedJSON(data)).allowed,
           let cfg = try? JSONDecoder().decode(InlyRelayConfig.self, from: data) {
            return cfg
        }
        if let dict = Bundle.main.object(forInfoDictionaryKey: "InlyRelay") as? [String: Any],
           JSONSerialization.isValidJSONObject(dict),
           let data = try? JSONSerialization.data(withJSONObject: dict),
           let cfg = try? JSONDecoder().decode(InlyRelayConfig.self, from: data) {
            return cfg
        }
        return nil
    }

    // MARK: Sessions

    private static var direct: URLSession?
    private static var relayed: (key: String, session: URLSession)?
    private static var downUntil: Date = .distantPast
    /// Last route, for tests and the network ledger ("relay" or "direct"). Never holds a key.
    private(set) static var lastRoute = "direct"

    static func directSession(_ configure: (URLSessionConfiguration) -> Void) -> URLSession {
        if let direct { return direct }
        let cfg = URLSessionConfiguration.ephemeral
        configure(cfg)
        // WebPipe everywhere: cookie-free, generic browser User-Agent; redirect hops re-validated by the Firewall.
        InlyHubWebPipeGate.harden(cfg)
        let s = URLSession(configuration: cfg, delegate: InlyHubFirewallRedirectGuard.shared, delegateQueue: nil)
        direct = s
        return s
    }

    /// The session for this moment: relayed when on, configured, allowed by InlyShield and not resting; else direct.
    static func session(now: Date = .now, _ configure: (URLSessionConfiguration) -> Void) -> URLSession {
        guard isEnabled, now >= downUntil, let cfg = loadConfig(), let pick = cfg.exit(at: now) else {
            lastRoute = "direct"
            return directSession(configure)
        }
        let verdict = InlyShield.check(.relayRoute(exitHost: pick.exit.host, port: Int(pick.exit.port),
                                                   inlyRelay: cfg.isInlyRelay(pick.exit.host), reason: .schedule))
        guard verdict.allowed else {
            lastRoute = "direct"
            return directSession(configure)
        }
        let key = "\(cfg.version)|\(pick.index)|\(pick.exit.host)|\(pick.exit.port)|\(pick.exit.kind.rawValue)"
        if let relayed, relayed.key == key { lastRoute = "relay"; return relayed.session }
        relayed?.session.finishTasksAndInvalidate()
        let c = URLSessionConfiguration.ephemeral
        configure(c)
        InlyHubWebPipeGate.harden(c)
        c.proxyConfigurations = [proxy(for: pick.exit)]
        let s = URLSession(configuration: c, delegate: InlyHubFirewallRedirectGuard.shared, delegateQueue: nil)
        relayed = (key, s)
        lastRoute = "relay"
        return s
    }

    static func proxy(for exit: InlyRelayConfig.Exit) -> ProxyConfiguration {
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(exit.host), port: NWEndpoint.Port(rawValue: exit.port) ?? 1080)
        var p: ProxyConfiguration
        switch exit.kind {
        case .socks5:
            p = ProxyConfiguration(socksv5Proxy: endpoint)
        case .httpConnect:
            p = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: (exit.tls ?? true) ? NWProtocolTLS.Options() : nil)
        }
        if let secret = relayKey(for: exit.host) {
            p.applyCredential(username: "inly", password: secret)
        }
        return p
    }

    /// The relay key from the Keychain, if Admin installed one. Never printed or logged.
    private static func relayKey(for host: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: "com.inly.relay",
                                kSecAttrAccount as String: host,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    // MARK: Fallback

    /// Errors that mean the relay itself couldn't be reached. The request is then sent once directly.
    static func isRelayUnreachable(_ error: Error, method: String) -> Bool {
        let ns = error as NSError
        if ns.domain == kCFErrorDomainCFNetwork as String { return true }   // SOCKS / proxy errors
        guard ns.domain == NSURLErrorDomain else { return false }
        switch ns.code {
        case NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed,
             NSURLErrorSecureConnectionFailed:
            return true
        case NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost:
            return method == "GET" || method == "HEAD"     // only safe to resend if it can't have changed anything
        default:
            return false
        }
    }

    /// The relay is resting: direct connections until then. Never a different exit (privacy, not evasion).
    static func markDown(now: Date = .now) {
        downUntil = now.addingTimeInterval(downFor)
        relayed?.session.invalidateAndCancel()
        relayed = nil
        lastRoute = "direct"
    }

    #if DEBUG
    static func resetForTests() { downUntil = .distantPast; relayed = nil; direct = nil; lastRoute = "direct" }
    #endif
}
#endif
