// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Who may read what. A feature always sees what it wrote itself. Anything else needs all of:
//   1. the reader declared that domain in the capability registry,
//   2. the domain is shared (sensitive domains start off; the person turns them on),
//   3. walled domains (wellbeing <-> story) also need their bridge turned on,
//   4. never crisis records, and never while that producer is switched off.

import Foundation

public struct CorePermissions: Codable, Equatable, Sendable {
    /// Domains whose knowledge may be shared between features.
    public var shared: [CoreDomain: Bool]
    /// Explicit bridges between walled domains, e.g. "story>wellbeing" (Bloodbook choices may inform the live picture).
    public var bridges: Set<String>
    /// Features the person told the core not to learn from.
    public var featureOff: Set<CoreFeature>
    /// Pause all learning: nothing new is written; what is known stays until deleted.
    public var paused: Bool
    /// Facts marked syncable may travel to the person's own paired devices. Off by default.
    public var syncFacts: Bool

    public init(shared: [CoreDomain: Bool] = CorePermissions.defaultShared, bridges: Set<String> = [],
                featureOff: Set<CoreFeature> = [], paused: Bool = false, syncFacts: Bool = false) {
        self.shared = shared; self.bridges = bridges; self.featureOff = featureOff
        self.paused = paused; self.syncFacts = syncFacts
    }

    public static var defaultShared: [CoreDomain: Bool] {
        var m: [CoreDomain: Bool] = [:]
        for d in CoreDomain.allCases { m[d] = !d.sensitive }
        return m
    }

    public static func bridge(_ from: CoreDomain, _ to: CoreDomain) -> String { "\(from.rawValue)>\(to.rawValue)" }

    public func isShared(_ d: CoreDomain) -> Bool { shared[d] ?? !d.sensitive }

    public mutating func setShared(_ d: CoreDomain, _ on: Bool) { shared[d] = on }

    public mutating func setBridge(_ from: CoreDomain, _ to: CoreDomain, _ on: Bool) {
        let k = Self.bridge(from, to)
        if on { bridges.insert(k) } else { bridges.remove(k) }
    }

    public enum Verdict: Equatable, Sendable {
        case allowed
        case notDeclared
        case notShared
        case walled
        case crisis
        case producerOff
    }

    /// Whether `reader` may see a record of `domain` written by `producer`.
    public func verdict(reader: CoreCapability, producer: CoreFeature, domain: CoreDomain, sensitivity: CoreSensitivity) -> Verdict {
        if featureOff.contains(producer) { return .producerOff }
        if producer == reader.feature { return .allowed }
        if sensitivity == .crisis { return .crisis }
        guard reader.consumes.contains(domain) else { return .notDeclared }
        guard isShared(domain) else { return .notShared }
        if domain != reader.home, CoreDomain.walled.contains(domain), CoreDomain.walled.contains(reader.home),
           !bridges.contains(Self.bridge(domain, reader.home)) {
            return .walled
        }
        // A wellbeing reader that also consumes other domains still never gets story without the bridge.
        if domain == .story, reader.consumes.contains(.wellbeing), reader.home != .story,
           !bridges.contains(Self.bridge(.story, .wellbeing)) {
            return .walled
        }
        if domain == .wellbeing, reader.home == .story, !bridges.contains(Self.bridge(.wellbeing, .story)) {
            return .walled
        }
        return .allowed
    }
}
