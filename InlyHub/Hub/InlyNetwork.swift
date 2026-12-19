// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// The one gate every outbound request goes through. Logs host, feature, purpose, bytes and opt-in to InlySICore's
// network ledger — never the payload. Public builds compile this as a no-op until the app refresh links the core.

import Foundation
#if INLY_ADMIN
import InlySICore
#endif
#if canImport(UIKit)
import UIKit
#endif


nonisolated enum InlyNetworkAlertPrefs {
    static let key = InlySettingsKey.networkLiveAlerts.rawValue
    /// On by default. The Settings switch writes this key.
    static var isEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: key) == nil { return true }
            return UserDefaults.standard.bool(forKey: key)
        }
        set { UserDefaults.standard.set(newValue, forKey: key); NotificationCenter.default.post(name: .inlyNetworkAlertsChanged, object: nil) }
    }
}

/// One-shot "open Settings on What left your phone" from the live pill. In memory only.
/// Until 18 Nov 2026 the pill wrote `inlyOpen = whatleft` into UserDefaults, which stuck: every later launch
/// (and every Settings open) landed on the ledger. Found by run 20261117-231252 (Doctor, Tests, ledger items).
@MainActor
enum NetworkLedgerRoute {
    static var pending = false

    /// Settings opens on the ledger once after the pill, or when a debug launch argument asks for it.
    static func consume() -> Bool {
        defer { pending = false }
        if pending { return true }
        #if DEBUG
        let arg = UserDefaults.standard.string(forKey: "inlyOpen")
        return arg == "whatleft" || arg == "network"
        #else
        return false
        #endif
    }

    /// Removes the stale value the old pill saved (argument-domain launch flags are untouched).
    static func healStoredValue() {
        let d = UserDefaults.standard
        guard let id = Bundle.main.bundleIdentifier,
              d.persistentDomain(forName: id)?["inlyOpen"] != nil else { return }
        d.removeObject(forKey: "inlyOpen")
    }
}

extension Notification.Name {
    nonisolated static let inlyNetworkAlertsChanged = Notification.Name("inly.networkAlertsChanged")
    static let inlyOpenNetworkLedger = Notification.Name("inly.openNetworkLedger")
}

/// Thread-safe: the ledger is lock-protected, so begin/progress/end can be called from any thread
/// (sync sockets, ShazamKit delegates). `around` and `data` stay on the main actor for their callers.
nonisolated enum InlyNetwork {
    /// Begin a request. `host` may be a URL; only the host is stored.
    @discardableResult
    static func begin(host: String, feature: InlyNetworkFeature, capability: String, purpose: String, optedIn: Bool,
                      expectedBytes: Int? = nil) -> UUID {
        #if INLY_ADMIN
        let e = InlySICoreRuntime.shared.network.begin(NetworkLedgerBegin(
            host: host, feature: feature.core, capability: capability, purpose: purpose,
            optedIn: optedIn, expectedBytes: expectedBytes))
        #if DEBUG
        InlyNetworkAudit.shared.didBegin(e)
        #endif
        return e.id
        #else
        InlyOutboundLog.record(capability: capability, purpose: purpose, host: host, allowed: optedIn)
        return UUID()
        #endif
    }

    static func progress(_ id: UUID, sent: Int? = nil, received: Int? = nil, expected: Int? = nil) {
        #if INLY_ADMIN
        InlySICoreRuntime.shared.network.progress(id, sent: sent, received: received, expected: expected)
        #endif
    }

    static func end(_ id: UUID, status: InlyNetworkEnd = .succeeded, sent: Int? = nil, received: Int? = nil,
                    expected: Int? = nil, host: String? = nil) {
        #if INLY_ADMIN
        let mapped: NetworkLedgerStatus = {
            switch status {
            case .succeeded: return .succeeded
            case .failed: return .failed
            case .cancelled: return .cancelled
            }
        }()
        _ = InlySICoreRuntime.shared.network.end(id, status: mapped, sent: sent, received: received, expected: expected, host: host)
        #endif
    }

    /// Run an async unit of work and log it, including failures.
    @MainActor
    static func around<T>(host: String, feature: InlyNetworkFeature, capability: String, purpose: String, optedIn: Bool,
                          expectedBytes: Int? = nil, work: () async throws -> T) async rethrows -> T {
        let id = begin(host: host, feature: feature, capability: capability, purpose: purpose,
                       optedIn: optedIn, expectedBytes: expectedBytes)
        do {
            let value = try await work()
            end(id, status: .succeeded)
            return value
        } catch {
            end(id, status: .failed)
            throw error
        }
    }

    /// URLSession path used by any future HTTP work. Records host and byte counts, never the body.
    @MainActor
    static func data(for originalRequest: URLRequest, feature: InlyNetworkFeature, capability: String, purpose: String,
                     optedIn: Bool) async throws -> (Data, URLResponse) {
        let host = originalRequest.url?.host ?? originalRequest.url?.absoluteString ?? "unknown"
        // WebPipe everywhere (Dec 18 2026): the Firewall egress policy checks the URL before anything is sent
        // (HTTPS only, no userinfo, SSRF / private / loopback hosts blocked), and identifying headers are stripped.
        let request: URLRequest
        do {
            request = try InlyHubWebPipeGate.sanitizedRequest(originalRequest)
        } catch {
            let id = begin(host: host, feature: feature, capability: capability, purpose: purpose,
                           optedIn: optedIn, expectedBytes: nil)
            end(id, status: .failed, host: host)
            throw error
        }
        // Inly hosts go only through Security's hybrid X25519 + ML-KEM-768 channel (not wired yet, so refuse).
        #if !INLY_ADMIN
        if InlyPQRoute.requiresPQ(host: host) { throw URLError(.secureConnectionFailed) }
        #endif
        let sent = request.httpBody?.count ?? 0
        let id = begin(host: host, feature: feature, capability: capability, purpose: purpose,
                       optedIn: optedIn, expectedBytes: sent > 0 ? sent : nil)
        do {
            #if INLY_ADMIN
            let (data, resp) = try await auditSession.data(for: request, delegate: InlyHubFirewallRedirectGuard.shared)
            // Re-check the final URL after any redirects.
            if let final = resp.url { try InlyFirewallEgressPolicy.validate(url: final) }
            #else
            // GB-48: through Inly's privacy relay when it's on and up; otherwise (or if it can't be reached) direct.
            let session = InlyRelayProxy.session(Self.configureSession)
            let relayed = InlyRelayProxy.lastRoute == "relay"
            let result: (Data, URLResponse)
            do {
                result = try await session.data(for: request, delegate: InlyHubFirewallRedirectGuard.shared)
            } catch where relayed && InlyRelayProxy.isRelayUnreachable(error, method: request.httpMethod ?? "GET") {
                InlyRelayProxy.markDown()
                result = try await InlyRelayProxy.directSession(Self.configureSession)
                    .data(for: request, delegate: InlyHubFirewallRedirectGuard.shared)
            }
            let (data, resp) = result
            // Re-check the final URL after any redirects.
            if let final = resp.url { try InlyFirewallEgressPolicy.validate(url: final) }
            #endif
            let expected: Int?
            if let http = resp as? HTTPURLResponse, let raw = http.value(forHTTPHeaderField: "Content-Length"), let n = Int(raw) {
                expected = n + sent
            } else if resp.expectedContentLength >= 0 {
                expected = Int(resp.expectedContentLength) + sent
            } else {
                expected = nil
            }
            end(id, status: .succeeded, sent: sent, received: data.count, expected: expected, host: resp.url?.host ?? host)
            return (data, resp)
        } catch {
            end(id, status: .failed, sent: sent, host: host)
            throw error
        }
    }

    #if INLY_ADMIN
    private static let auditSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        configureSession(cfg)
        return URLSession(configuration: cfg, delegate: InlyHubFirewallRedirectGuard.shared, delegateQueue: nil)
    }()
    #endif

    /// Settings shared by the direct and the relayed session (no cache; DEBUG network probe).
    static func configureSession(_ cfg: URLSessionConfiguration) {
        cfg.urlCache = nil
        // WebPipe everywhere: ephemeral, cookie-free, generic Safari/WebKit User-Agent, no identifying headers.
        InlyHubWebPipeGate.harden(cfg)
        #if DEBUG
        var proto = cfg.protocolClasses ?? []
        proto.insert(InlyNetworkURLProbe.self, at: 0)
        cfg.protocolClasses = proto
        #endif
    }
}

nonisolated enum InlyNetworkEnd { case succeeded, failed, cancelled }

/// Feature ids used at call sites so public builds compile without importing InlySICore.
nonisolated enum InlyNetworkFeature {
    case sync, maps, calmMap, music, livePicture, livingWorlds, account, engine, core

    #if INLY_ADMIN
    var core: CoreFeature {
        switch self {
        case .sync: return .sync
        case .maps: return .maps
        case .calmMap: return .calmMap
        case .music: return .music
        case .livePicture: return .livePicture
        case .livingWorlds: return .livingWorlds
        case .account: return .networkLedger
        case .engine: return .engine
        case .core: return .core
        }
    }
    #endif
}

#if DEBUG
/// Records every URLSession host seen while `-inlyNetworkAudit YES` is on, so the rigorous test can fail
/// any request that is not also in the ledger.
nonisolated final class InlyNetworkURLProbe: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool {
        InlyNetworkAudit.shared.probe(request)
        return false
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
}

nonisolated final class InlyNetworkAudit: @unchecked Sendable {
    static let shared = InlyNetworkAudit()
    private(set) var probedHosts: [(Date, String)] = []
    private var begun: [UUID: String] = [:]
    var isOn: Bool {
        UserDefaults.standard.bool(forKey: InlySettingsKey.networkAudit.rawValue)
            || ProcessInfo.processInfo.arguments.contains("-inlyNetworkAudit")
    }

    func probe(_ request: URLRequest) {
        guard isOn else { return }
        let host = NetworkHost.sanitize(request.url?.host ?? request.url?.absoluteString ?? "unknown")
        probedHosts.append((Date(), host))
    }

    #if INLY_ADMIN
    func didBegin(_ e: NetworkLedgerEntry) { begun[e.id] = e.host }
    #endif

    /// Hosts seen on the wire that have no matching ledger row within a short window. Empty means the test passes.
    func unloggedHosts(ledgerHosts: [String], window: TimeInterval = 2) -> [String] {
        let allowed = Set(ledgerHosts.map { NetworkHost.sanitize($0) })
        var missing: [String] = []
        for (_, host) in probedHosts {
            if !allowed.contains(host) { missing.append(host) }
        }
        return missing
    }

    func reset() { probedHosts = []; begun = [:] }
}

nonisolated enum NetworkHost {
    static func sanitize(_ raw: String) -> String {
        #if INLY_ADMIN
        return NetworkLedger.sanitizeHost(raw)
        #else
        return raw
        #endif
    }
}
#endif
