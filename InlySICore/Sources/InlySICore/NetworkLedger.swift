// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// On-device ledger of every outbound network request Inly makes. Time, host, feature, purpose, bytes, and
// whether the person opted in — never the payload, never a path or query, never headers or bodies.
// The core itself does not open sockets; features report each request through InlySICore.network.

import Foundation

public enum NetworkLedgerStatus: String, Codable, Sendable, Equatable {
    case inFlight
    case succeeded
    case failed
    case cancelled
}

public struct NetworkLedgerEntry: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var startedAt: Date
    public var endedAt: Date?
    public var host: String
    public var feature: CoreFeature
    public var capability: String
    public var purpose: String
    public var bytesSent: Int
    public var bytesReceived: Int
    /// Known total when a Content-Length (or equivalent) is available; nil means the bar is indeterminate.
    public var expectedBytes: Int?
    public var optedIn: Bool
    public var status: NetworkLedgerStatus

    public init(id: UUID = UUID(), startedAt: Date = Date(), endedAt: Date? = nil, host: String,
                feature: CoreFeature, capability: String, purpose: String, bytesSent: Int = 0,
                bytesReceived: Int = 0, expectedBytes: Int? = nil, optedIn: Bool,
                status: NetworkLedgerStatus = .inFlight) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.host = NetworkLedger.sanitizeHost(host)
        self.feature = feature
        self.capability = CoreText.clean(capability, max: 80)
        self.purpose = CoreText.clean(purpose, max: 80)
        self.bytesSent = max(0, bytesSent)
        self.bytesReceived = max(0, bytesReceived)
        self.expectedBytes = expectedBytes.flatMap { $0 > 0 ? $0 : nil }
        self.optedIn = optedIn
        self.status = status
    }

    public var bytesTotal: Int { bytesSent + bytesReceived }

    /// 0...1 when expected bytes are known; nil means indeterminate.
    public var progress: Double? {
        guard let expected = expectedBytes, expected > 0 else { return nil }
        return min(1, Double(bytesTotal) / Double(expected))
    }
}

/// Visual style of the thin red bar inside the live connection pill.
public enum NetworkLiveBarStyle: Equatable, Sendable {
    /// Width follows known bytes (0...1).
    case determinate(Double)
    /// A moving shimmer when the length is unknown.
    case indeterminate
    /// Reduce Motion: a still segment, no shimmer.
    case staticIndeterminate
    /// Request has ended; the bar eases to full before the pill fades.
    case easingOut(Double)
}

public enum NetworkLiveBar {
    /// Pure layout math for the pill bar, so tests can cover determinate, shimmer, Reduce Motion and the ease-out
    /// without opening a simulator.
    public static func style(progress: Double?, reduceMotion: Bool, ending: Bool, endFraction: Double = 1) -> NetworkLiveBarStyle {
        if ending { return .easingOut(min(1, max(0, endFraction))) }
        if let p = progress { return .determinate(min(1, max(0, p))) }
        return reduceMotion ? .staticIndeterminate : .indeterminate
    }

    /// Width of the bar, 0...1.
    public static func width(style: NetworkLiveBarStyle) -> Double {
        switch style {
        case .determinate(let p), .easingOut(let p): return p
        case .indeterminate, .staticIndeterminate: return 0.32
        }
    }

    /// Horizontal travel of the indeterminate segment, 0...1. Zero when the bar is still.
    public static func shimmerOffset(style: NetworkLiveBarStyle, phase: Double) -> Double {
        switch style {
        case .indeterminate: return min(1, max(0, phase))
        default: return 0
        }
    }
}

public struct NetworkLedgerBegin: Sendable {
    public var host: String
    public var feature: CoreFeature
    public var capability: String
    public var purpose: String
    public var optedIn: Bool
    public var expectedBytes: Int?
    public var at: Date

    public init(host: String, feature: CoreFeature, capability: String, purpose: String, optedIn: Bool,
                expectedBytes: Int? = nil, at: Date = Date()) {
        self.host = host
        self.feature = feature
        self.capability = capability
        self.purpose = purpose
        self.optedIn = optedIn
        self.expectedBytes = expectedBytes
        self.at = at
    }
}

public final class NetworkLedger: @unchecked Sendable {
    public static let cap = 10_000
    public static let didChange = Notification.Name("InlySICore.networkLedgerDidChange")

    private let storage: CoreStorage
    private let lock = NSLock()
    private var cache: [NetworkLedgerEntry]?
    private var inflight: [UUID: NetworkLedgerEntry] = [:]

    init(storage: CoreStorage) { self.storage = storage }

    public var url: URL { storage.networkURL }

    public func entries() -> [NetworkLedgerEntry] {
        lock.lock(); defer { lock.unlock() }
        return loaded().sorted { $0.startedAt > $1.startedAt }
    }

    public func inFlight() -> [NetworkLedgerEntry] {
        lock.lock(); defer { lock.unlock() }
        _ = loaded()
        return inflight.values.sorted { $0.startedAt > $1.startedAt }
    }

    public var isEmpty: Bool {
        lock.lock(); defer { lock.unlock() }
        return loaded().isEmpty && inflight.isEmpty
    }

    @discardableResult
    public func begin(_ req: NetworkLedgerBegin) -> NetworkLedgerEntry {
        lock.lock()
        _ = loaded()
        let entry = NetworkLedgerEntry(startedAt: req.at, host: req.host, feature: req.feature,
                                       capability: req.capability, purpose: req.purpose,
                                       expectedBytes: req.expectedBytes, optedIn: req.optedIn, status: .inFlight)
        inflight[entry.id] = entry
        try? appendOp("begin", entry)
        cache?.insert(entry, at: 0)
        lock.unlock()
        ping()
        return entry
    }

    public func progress(_ id: UUID, sent: Int? = nil, received: Int? = nil, expected: Int? = nil) {
        lock.lock()
        guard var e = inflight[id] else { lock.unlock(); return }
        if let sent { e.bytesSent = max(0, sent) }
        if let received { e.bytesReceived = max(0, received) }
        if let expected, expected > 0 { e.expectedBytes = expected }
        inflight[id] = e
        replaceCache(e)
        lock.unlock()
        ping()
    }

    @discardableResult
    public func end(_ id: UUID, status: NetworkLedgerStatus = .succeeded, sent: Int? = nil, received: Int? = nil,
                    expected: Int? = nil, host: String? = nil, at: Date = Date()) -> NetworkLedgerEntry? {
        lock.lock()
        guard var e = inflight.removeValue(forKey: id) ?? cache?.first(where: { $0.id == id }) else {
            lock.unlock(); return nil
        }
        if let sent { e.bytesSent = max(0, sent) }
        if let received { e.bytesReceived = max(0, received) }
        if let expected, expected > 0 { e.expectedBytes = expected }
        if let host, !host.isEmpty { e.host = NetworkLedger.sanitizeHost(host) }
        e.status = status == .inFlight ? .succeeded : status
        e.endedAt = at
        replaceCache(e)
        try? appendOp("end", e)
        compactIfNeeded()
        lock.unlock()
        ping()
        return e
    }

    public func forget(_ id: UUID) {
        lock.lock()
        inflight.removeValue(forKey: id)
        let kept = loaded().filter { $0.id != id }
        try? rewrite(kept)
        lock.unlock()
        ping()
    }

    public func eraseAll() {
        lock.lock()
        inflight.removeAll()
        storage.remove(storage.networkURL)
        cache = []
        lock.unlock()
        ping()
    }

    /// Host only — drop scheme, path, query, and userinfo. Never store a URL.
    public static func sanitizeHost(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "unknown" }
        if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
        if let at = s.lastIndex(of: "@") { s = String(s[s.index(after: at)...]) }
        if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
        if let q = s.firstIndex(of: "?") { s = String(s[..<q]) }
        if s.hasPrefix("["), let end = s.firstIndex(of: "]") {
            s = String(s[...end])
        } else if !s.hasPrefix("["), let colon = s.lastIndex(of: ":"),
                  s[s.index(after: colon)...].allSatisfy(\.isNumber) {
            s = String(s[..<colon])
        }
        s = CoreText.clean(s, max: 120)
        return s.isEmpty ? "unknown" : s
    }

    /// Returns a reason if encoded JSON or user-facing fields look like they held a payload or a raw URL.
    public static func payloadSlip(_ entry: NetworkLedgerEntry, encoded: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: encoded) as? [String: Any] else {
            return "ledger line was not an object"
        }
        let banned: Set<String> = ["payload", "body", "query", "path", "url", "headers", "header", "token", "authorization", "data"]
        for key in obj.keys where banned.contains(key.lowercased()) {
            return "banned key \(key)"
        }
        let blob = (String(data: encoded, encoding: .utf8) ?? "").lowercased()
        if blob.contains("https://") || blob.contains("http://") { return "raw URL in ledger JSON" }
        let spoken = (entry.purpose + " " + entry.host + " " + entry.capability).lowercased()
        if spoken.contains("https://") || spoken.contains("http://") { return "raw URL in a user-facing field" }
        return nil
    }

    // MARK: persistence

    private struct Line: Codable {
        var op: String
        var entry: NetworkLedgerEntry?
    }

    private func loaded() -> [NetworkLedgerEntry] {
        if let cache { return cache }
        var map: [UUID: NetworkLedgerEntry] = [:]
        if let data = storage.read(storage.networkURL) {
            for line in data.split(separator: UInt8(ascii: "\n")) where !line.isEmpty {
                guard let rec = try? CoreJSON.decoder.decode(Line.self, from: Data(line)) else { continue }
                switch rec.op {
                case "begin":
                    if var e = rec.entry {
                        if e.status == .inFlight {
                            e.status = .cancelled
                            e.endedAt = e.endedAt ?? e.startedAt
                        }
                        map[e.id] = e
                    }
                case "end":
                    if let e = rec.entry { map[e.id] = e }
                default:
                    break
                }
            }
        }
        var list = Array(map.values)
        list.sort { $0.startedAt > $1.startedAt }
        cache = list
        inflight = [:]
        return list
    }

    private func appendOp(_ op: String, _ entry: NetworkLedgerEntry) throws {
        var line = try CoreJSON.encoder.encode(Line(op: op, entry: entry))
        line.append(UInt8(ascii: "\n"))
        try storage.append(line: line, to: storage.networkURL)
    }

    private func replaceCache(_ e: NetworkLedgerEntry) {
        var list = cache ?? []
        if let i = list.firstIndex(where: { $0.id == e.id }) { list[i] = e } else { list.insert(e, at: 0) }
        cache = list
    }

    private func rewrite(_ list: [NetworkLedgerEntry]) throws {
        var data = Data()
        for e in list.reversed() {
            data.append(try CoreJSON.encoder.encode(Line(op: e.status == .inFlight ? "begin" : "end", entry: e)))
            data.append(UInt8(ascii: "\n"))
        }
        try storage.writeAtomic(data, to: storage.networkURL)
        cache = list
    }

    private func compactIfNeeded() {
        guard let cache, cache.count > Self.cap + 500 else { return }
        try? rewrite(Array(cache.prefix(Self.cap)))
    }

    private func ping() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: NetworkLedger.didChange, object: nil)
        }
    }
}
