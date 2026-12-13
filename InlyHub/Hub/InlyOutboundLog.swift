// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// On-device note of outbound features the person actually used. No payloads. Public "What left your phone" reads this.

import Foundation

extension Notification.Name {
    static let inlyOutboundChanged = Notification.Name("inly.outboundChanged")
}

nonisolated enum InlyOutboundLog {
    static let storageKey = InlySettingsKey.outboundUses.rawValue
    static let nothing = String(localized: "Nothing has left your phone.")

    struct Use: Codable, Equatable, Sendable {
        var capability: String
        var purpose: String
        var host: String
        var allowed: Bool
        var at: Date
    }

    struct Feature: Identifiable, Equatable, Sendable {
        var id: String { capability }
        var capability: String
        var sentence: String
        var purpose: String
        var host: String
        var allowed: Bool
        var at: Date
    }

    private static let lock = NSLock()
    /// Extra events past the latest one for each feature. The latest of every feature is always kept.
    static let historyCap = 80

    static func record(capability: String, purpose: String, host: String, allowed: Bool, at: Date = .now, defaults: UserDefaults = .standard) {
        let use = Use(capability: capability, purpose: purpose, host: hostOnly(host), allowed: allowed, at: at)
        lock.lock()
        var all = load(defaults)
        all.append(use)
        all = retained(all, historyCap: historyCap)
        save(all, defaults)
        lock.unlock()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .inlyOutboundChanged, object: nil)
        }
    }

    static func features(_ defaults: UserDefaults = .standard) -> [Feature] {
        lock.lock()
        let all = load(defaults)
        lock.unlock()
        return features(from: all)
    }

    static func clear(_ defaults: UserDefaults = .standard) {
        lock.lock()
        defaults.removeObject(forKey: storageKey)
        lock.unlock()
    }

    /// Keeps the latest event for every feature, then as much newer history as `historyCap` allows.
    static func retained(_ uses: [Use], historyCap: Int) -> [Use] {
        var newest: [String: Int] = [:]
        for (index, use) in uses.enumerated() {
            if let prior = newest[use.capability] {
                if uses[prior].at <= use.at { newest[use.capability] = index }
            } else {
                newest[use.capability] = index
            }
        }
        let pinned = Set(newest.values)
        let spare = uses.indices.filter { !pinned.contains($0) }
        let dropCount = max(0, spare.count - historyCap)
        let drop = Set(spare.prefix(dropCount))
        return uses.enumerated().compactMap { index, use in drop.contains(index) ? nil : use }
    }

    static func features(from uses: [Use]) -> [Feature] {
        var out: [Feature] = []
        for use in uses {
            let row = Feature(
                capability: use.capability, sentence: sentence(for: use), purpose: use.purpose,
                host: use.host, allowed: use.allowed, at: use.at)
            if let index = out.firstIndex(where: { $0.capability == use.capability }) {
                if use.at >= out[index].at { out[index] = row }
            } else {
                out.append(row)
            }
        }
        return out
    }

    /// Date is formatted by the screen. These are the where, why, and whether.
    static func facts(for feature: Feature) -> (where: String, why: String, whether: String) {
        let whether = feature.allowed ? String(localized: "You turned this on.") : String(localized: "Sent to Apple.")
        return (feature.host, feature.purpose, whether)
    }

    static func sentence(for use: Use) -> String {
        switch use.capability {
        case "shazam":
            return "Music recognition sent to Apple."
        case "sign-in-with-apple":
            return "Sign in with Apple."
        case "apple-maps":
            if use.purpose.localizedCaseInsensitiveContains("direction") {
                return "Directions sent to Apple."
            }
            return "A place lookup sent to Apple."
        case "icloud":
            return "An encrypted copy sent to iCloud."
        case "apple-music":
            return "Apple Music, through Apple."
        case "weatherkit":
            return "Weather sent to Apple."
        default:
            let line = use.purpose.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { return "Something sent to Apple." }
            return line.hasSuffix(".") ? line : line + "."
        }
    }

    static func hostOnly(_ raw: String) -> String {
        if let host = URL(string: raw)?.host, !host.isEmpty { return host }
        return raw
    }

    private static func load(_ defaults: UserDefaults) -> [Use] {
        guard let data = defaults.data(forKey: storageKey),
              let uses = try? JSONDecoder().decode([Use].self, from: data) else { return [] }
        return uses
    }

    private static func save(_ uses: [Use], _ defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(uses) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
