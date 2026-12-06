// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// InlySICore: one on-device core every Inly SI feature reads from and writes to.
//
//   features --record()--> [ event log ] --+
//   features --remember()-> [ memory    ] --+--> context(for:) --> model prompt of any feature
//                         registry + permissions decide what each feature may see
//
// The core itself never opens a socket. NetworkLedger records outbound requests that features report (host, purpose, bytes, opt-in — never a payload). The person can see everything (knows(), What left your phone) and delete anything (forget*, eraseAll).

import Foundation

/// Public marketing version of Inly SI, shown in Settings next to the app version.
public let InlySIVersion = "0.0.0"

public struct CoreSnapshot: Sendable {
    public var facts: [CoreFact]
    public var recentEvents: [CoreEvent]
    public var eventCounts: [CoreFeature: Int]
    public var totalEvents: Int
    public var permissions: CorePermissions
    public var capabilities: [CoreCapability]
    public var lastTidy: CoreTidyReport?
    public var bytes: Int
    public var protection: String
}

public final class InlySICore: @unchecked Sendable {
    public let storage: CoreStorage
    public let registry: CapabilityRegistry
    public let clock: CoreClock
    public let network: NetworkLedger

    private let lock = NSRecursiveLock()
    private let log: EventLog
    private let memory: MemoryStore
    private var perms: CorePermissions
    private var lastTidyReport: CoreTidyReport?

    public init(directory: URL = CoreStorage.standardDirectory(), device: String = "this-iphone",
                registry: CapabilityRegistry = CapabilityRegistry(), protection: FileProtectionType = .completeUntilFirstUserAuthentication) {
        storage = CoreStorage(directory: directory, protection: protection)
        self.registry = registry
        clock = CoreClock(device: device)
        log = EventLog(storage: storage)
        memory = MemoryStore(storage: storage)
        network = NetworkLedger(storage: storage)
        perms = storage.read(storage.permissionsURL).flatMap { try? CoreJSON.decoder.decode(CorePermissions.self, from: $0) } ?? CorePermissions()
    }

    // MARK: write

    /// Records one thing that happened. Returns nil when it was already recorded (same sourceRef), learning is paused,
    /// or the person switched that feature off. Throws when the feature or kind was never declared.
    @discardableResult
    public func record(_ feature: CoreFeature, _ kind: String, summary: String? = nil, values: [String: CoreValue] = [:],
                       sourceRef: String? = nil, sensitivity: CoreSensitivity? = nil, at: Date = Date()) throws -> CoreEvent? {
        lock.lock(); defer { lock.unlock() }
        guard let cap = registry.capability(feature) else { throw CoreError.unknownFeature(feature) }
        guard let produce = cap.declares(kind: kind) else { throw CoreError.undeclaredKind(feature, kind) }
        if perms.paused, feature != .core { return nil }
        if perms.featureOff.contains(feature) { return nil }
        if let r = sourceRef, log.contains(ref: r) { return nil }
        var clean: [String: CoreValue] = [:]
        for (k, v) in values.prefix(24) {
            if case .string(let s) = v { clean[k] = .string(CoreText.clean(s)) } else { clean[k] = v }
        }
        let e = CoreEvent(id: UUID(), schema: InlySICoreSchema.version, stamp: clock.now(at), at: at, feature: feature, kind: kind,
                          domain: produce.domain, sensitivity: sensitivity ?? (produce.domain.sensitive ? .sensitive : .normal),
                          summary: summary.map { CoreText.clean($0, max: 160) }, values: clean, sourceRef: sourceRef)
        try log.append(e)
        return e
    }

    /// Adds or reinforces a fact. Domain comes from the declared kind, so a feature can't file story as wellbeing.
    @discardableResult
    public func remember(_ text: String, feature: CoreFeature, kind: String, confidence: Double, salience: Double = 0.5,
                         ref: String? = nil, eventId: UUID? = nil, expiresAt: Date? = nil, userConfirmed: Bool = false,
                         syncable: Bool = false, sensitivity: CoreSensitivity? = nil, replacesRef: Bool = false,
                         at: Date = Date()) throws -> CoreFact? {
        lock.lock(); defer { lock.unlock() }
        guard let cap = registry.capability(feature) else { throw CoreError.unknownFeature(feature) }
        guard let produce = cap.declares(kind: kind) else { throw CoreError.undeclaredKind(feature, kind) }
        if perms.paused || perms.featureOff.contains(feature) { return nil }
        let t = CoreText.clean(text)
        guard !t.isEmpty else { throw CoreError.invalid("empty fact") }
        let sens = sensitivity ?? (produce.domain.sensitive ? .sensitive : .normal)
        let f = CoreFact(id: UUID(), schema: InlySICoreSchema.version, key: MemoryStore.key(feature: feature, domain: produce.domain, text: t),
                         text: t, domain: produce.domain, sensitivity: sens,
                         source: CoreSource(feature: feature, ref: ref, eventId: eventId),
                         confidence: min(1, max(0, confidence)), salience: min(1, max(0, salience)),
                         createdAt: at, confirmedAt: at, expiresAt: expiresAt, userConfirmed: userConfirmed,
                         syncable: syncable && sens != .crisis, stamp: clock.now(at))
        if replacesRef, let ref {
            // One current belief per ref (e.g. "bb:pattern"): the newer reading replaces the older one.
            _ = try memory.remove { $0.source.feature == feature && $0.source.ref == ref && $0.key != f.key }
        }
        return try memory.upsert(f)
    }

    /// The source feature deleted something: the core forgets it too. Removes this feature's facts whose ref is
    /// not in `keepRefs` (facts without a ref are left alone). Returns how many were removed.
    @discardableResult
    public func reconcile(feature: CoreFeature, keepRefs: Set<String>) -> Int {
        lock.lock(); defer { lock.unlock() }
        return (try? memory.remove { $0.source.feature == feature && $0.source.ref.map { !keepRefs.contains($0) } ?? false }) ?? 0
    }

    // MARK: read

    public func context(_ req: CoreContextRequest) -> CoreContext {
        lock.lock(); defer { lock.unlock() }
        guard let reader = registry.capability(req.feature) else { return CoreContext(feature: req.feature, lines: [], withheld: ["unknownFeature": 1]) }
        return ContextAssembler.assemble(req, reader: reader, facts: memory.facts, events: log.events, permissions: perms)
    }

    public func context(for feature: CoreFeature, query: String? = nil) -> CoreContext {
        context(CoreContextRequest(feature: feature, query: query))
    }

    public var facts: [CoreFact] { lock.lock(); defer { lock.unlock() }; return memory.facts }
    public var events: [CoreEvent] { lock.lock(); defer { lock.unlock() }; return log.events }

    public func knows(recent: Int = 40) -> CoreSnapshot {
        lock.lock(); defer { lock.unlock() }
        let ev = log.events
        var counts: [CoreFeature: Int] = [:]
        for e in ev { counts[e.feature, default: 0] += 1 }
        let prot: String
        #if os(iOS)
        prot = storage.protectionOf(storage.factsURL).map { $0.rawValue } ?? storage.protection.rawValue
        #else
        prot = "macOS (FileVault)"
        #endif
        return CoreSnapshot(facts: memory.facts.sorted { ($0.salience, $0.confirmedAt) > ($1.salience, $1.confirmedAt) },
                            recentEvents: Array(ev.suffix(recent).reversed()), eventCounts: counts, totalEvents: ev.count,
                            permissions: perms, capabilities: registry.all, lastTidy: lastTidyReport,
                            bytes: storage.bytes(), protection: prot)
    }

    // MARK: permissions

    public var permissions: CorePermissions {
        get { lock.lock(); defer { lock.unlock() }; return perms }
        set {
            lock.lock(); defer { lock.unlock() }
            perms = newValue
            try? storage.writeAtomic(try CoreJSON.encoder.encode(newValue), to: storage.permissionsURL)
            _ = try? record(.core, "core.permissions", summary: "Sharing choices changed")
        }
    }

    // MARK: delete (person-initiated, final)

    public func forgetFact(_ id: UUID) {
        lock.lock(); defer { lock.unlock() }
        let n = (try? memory.remove { $0.id == id }) ?? 0
        if n > 0 { receipt(facts: n, events: 0) }
    }

    public func forgetEvent(_ id: UUID) {
        lock.lock(); defer { lock.unlock() }
        let n = (try? log.remove { $0.id == id }) ?? 0
        if n > 0 { receipt(facts: 0, events: n) }
    }

    /// Everything one feature wrote: its facts and its events.
    public func forget(feature: CoreFeature) {
        lock.lock(); defer { lock.unlock() }
        let f = (try? memory.remove { $0.source.feature == feature }) ?? 0
        let e = (try? log.remove { $0.feature == feature }) ?? 0
        if f + e > 0 { receipt(facts: f, events: e) }
    }

    public func forget(domain: CoreDomain) {
        lock.lock(); defer { lock.unlock() }
        let f = (try? memory.remove { $0.domain == domain }) ?? 0
        let e = (try? log.remove { $0.domain == domain }) ?? 0
        if f + e > 0 { receipt(facts: f, events: e) }
    }

    /// Erases the core's own files. Never touches the features' own stores (chat, notes, journal stay where they are).
    public func eraseAll() {
        lock.lock(); defer { lock.unlock() }
        log.eraseAll()
        memory.eraseAll()
        network.eraseAll()
        lastTidyReport = nil
    }

    private func receipt(facts: Int, events: Int) {
        _ = try? record(.core, "core.forgot", summary: "You deleted \(facts + events) item\(facts + events == 1 ? "" : "s")",
                        values: ["facts": .int(facts), "events": .int(events)])
    }

    // MARK: maintenance

    /// Nightly tidy: drops passed dates, lets unconfirmed facts fade, merges near-duplicates. Reversible.
    @discardableResult
    public func tidy(now: Date = Date()) throws -> CoreTidyReport {
        lock.lock(); defer { lock.unlock() }
        let r = try memory.tidy(now: now)
        lastTidyReport = r
        _ = try? record(.core, "core.tidied", summary: r.line,
                        values: ["scanned": .int(r.scanned), "expired": .int(r.expired), "merged": .int(r.merged), "faded": .int(r.faded)], at: now)
        return r
    }

    @discardableResult
    public func restoreLastTidy() throws -> Int {
        lock.lock(); defer { lock.unlock() }
        return try memory.restoreLastTidy()
    }

    // MARK: portability

    /// The person's own copy of everything the core knows, in the portable v1 format (spec/inly-si-core.v1.json).
    public func exportBundle() throws -> Data {
        lock.lock(); defer { lock.unlock() }
        struct Bundle: Codable {
            var format: String
            var schema: Int
            var api: String
            var exportedAt: Date
            var permissions: CorePermissions
            var capabilities: [CoreCapability]
            var facts: [CoreFact]
            var events: [CoreEvent]
        }
        let b = Bundle(format: InlySICoreSchema.id, schema: InlySICoreSchema.version, api: InlySICoreSchema.api, exportedAt: Date(),
                       permissions: perms, capabilities: registry.all, facts: memory.facts, events: log.events)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try enc.encode(b)
    }

    /// Sync fields for INLY-SYNC-PROTOCOL v1: only syncable facts, only with the opt-in. Events never sync.
    public func syncFields() -> [String: Data] {
        lock.lock(); defer { lock.unlock() }
        guard perms.syncFacts else { return [:] }
        var out: [String: Data] = [:]
        for f in memory.facts where f.syncable && f.sensitivity != .crisis && perms.isShared(f.domain) {
            if let d = try? CoreJSON.encoder.encode(f) { out[InlySICoreSchema.syncPrefix + f.id.uuidString.lowercased()] = d }
        }
        return out
    }
}
