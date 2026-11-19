// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Calm map: "somewhere quiet to sit", "I need air", "where's safe right now" -> a map of
// nearby real places that fit. This file is the pure part: matching the ask to place
// categories, the fixed category queries sent to Apple, honest one-line reasons, and ranking.
// The person's own words never leave the phone; only a category word like "park" does.

import Foundation

nonisolated enum CalmPlaceKind: String, CaseIterable, Codable, Sendable, Hashable {
    case park, waterfront, library, chapel, cafe, publicSpace, emergencyRoom, urgentCare

    /// The only text ever sent to Apple Maps for this category.
    var query: String {
        switch self {
        case .park: "park"
        case .waterfront: "waterfront park"
        case .library: "public library"
        case .chapel: "chapel"
        case .cafe: "cafe"
        case .publicSpace: "police or fire station"
        case .emergencyRoom: "emergency room"
        case .urgentCare: "urgent care"
        }
    }

    var label: String {
        switch self {
        case .park: "Park"
        case .waterfront: "Waterfront"
        case .library: "Library"
        case .chapel: "Chapel"
        case .cafe: "Cafe"
        case .publicSpace: "Public safety"
        case .emergencyRoom: "Emergency room"
        case .urgentCare: "Urgent care"
        }
    }

    var symbol: String {
        switch self {
        case .park: "tree"
        case .waterfront: "water.waves"
        case .library: "books.vertical"
        case .chapel: "building.columns"
        case .cafe: "cup.and.saucer"
        case .publicSpace: "building.2"
        case .emergencyRoom: "cross.case"
        case .urgentCare: "cross"
        }
    }

    var isCare: Bool { self == .emergencyRoom || self == .urgentCare }

    /// What the category usually offers. Plain, no promises, no ratings, no health claims.
    var reason: String {
        switch self {
        case .park: "Open air and room to walk or sit"
        case .waterfront: "Open water to look at and a place to sit"
        case .library: "Usually quiet, indoors, free to sit"
        case .chapel: "Often quiet and open for sitting"
        case .cafe: "A seat and something warm, with people around"
        case .publicSpace: "A staffed public building"
        case .emergencyRoom: "Open around the clock for emergencies"
        case .urgentCare: "Walk-in care, check hours before you go"
        }
    }
}

nonisolated enum CalmMapNeed: String, Sendable, Equatable {
    case quiet, air, safe, company, water
}

nonisolated struct CalmMapAsk: Sendable, Equatable {
    var need: CalmMapNeed
    var kinds: [CalmPlaceKind]
    var crisis: Bool
}

nonisolated struct CalmPlace: Sendable, Equatable, Identifiable {
    var id: String
    var name: String
    var kind: CalmPlaceKind
    var latitude: Double
    var longitude: Double
    var meters: Double
    var walkMinutes: Int?
}

nonisolated enum CompanionCalmMap {
    static let needs: [(CalmMapNeed, [String])] = [
        (.safe, ["where's safe", "where is safe", "somewhere safe", "some place safe", "someplace safe", "a safe place", "safe place",
                 "feel safe", "don't feel safe", "dont feel safe", "not safe here", "unsafe", "need to get out of here", "get away from here"]),
        (.air, ["need air", "need some air", "fresh air", "get some air", "get outside", "go outside", "need to walk", "clear my head",
                "need out", "step outside", "breathe outside"]),
        (.water, ["by the water", "near the water", "see the water", "to the water", "waterfront", "the river", "the bay", "the beach"]),
        (.company, ["around people", "not be alone", "don't want to be alone", "dont want to be alone", "somewhere with people", "people around"]),
        (.quiet, ["somewhere quiet", "quiet place", "quiet spot", "some quiet", "place to sit", "somewhere to sit", "spot to sit",
                  "place to think", "somewhere calm", "calm place", "calm spot", "too loud", "too much noise", "away from people", "be alone",
                  "somewhere peaceful", "peaceful place", "place to pray", "somewhere to pray", "decompress", "overwhelmed"]),
    ]

    /// Place words that must come with the ask, so "I need air" or "where's safe" counts but
    /// "my place is quiet tonight" or "quiet quitting" doesn't.
    static let placeCues = ["where", "somewhere", "some place", "someplace", "place", "spot", "near", "nearby", "around here", "go",
                            "get out", "outside", "need air", "need some air", "fresh air", "walk", "sit", "out of here", "away from"]

    static func prep(_ raw: String) -> String {
        raw.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Rules, used in Basic mode and as the floor when Apple Intelligence is on.
    static func ask(_ raw: String, crisis: Bool = false) -> CalmMapAsk? {
        let t = prep(raw)
        guard !t.isEmpty, t.count < 300 else { return nil }
        guard let need = needs.first(where: { $0.1.contains { t.contains($0) } })?.0 else {
            // In a crisis, any "where can I go" style ask gets care places on the map.
            if crisis, ["where", "somewhere", "go to", "nearby", "near me", "hospital", "er "].contains(where: { t.contains($0) }) {
                return CalmMapAsk(need: .safe, kinds: kinds(for: .safe, crisis: true), crisis: true)
            }
            return nil
        }
        guard placeCues.contains(where: { t.contains($0) }) else { return nil }
        return CalmMapAsk(need: need, kinds: kinds(for: need, crisis: crisis), crisis: crisis)
    }

    static func kinds(for need: CalmMapNeed, crisis: Bool) -> [CalmPlaceKind] {
        let base: [CalmPlaceKind]
        switch need {
        case .quiet: base = [.library, .park, .chapel, .waterfront]
        case .air: base = [.park, .waterfront]
        case .water: base = [.waterfront, .park]
        case .safe: base = [.publicSpace, .library, .cafe, .park]
        case .company: base = [.cafe, .library, .park]
        }
        return crisis ? [.emergencyRoom, .urgentCare] + base : base
    }

    /// Categories the on-device model picked, kept only if they are real categories. Care
    /// places can only come from the crisis flow, never from the model.
    static func kinds(fromModel text: String, crisis: Bool) -> [CalmPlaceKind] {
        let t = prep(text)
        var out: [CalmPlaceKind] = []
        for k in CalmPlaceKind.allCases where !k.isCare {
            let names = [k.rawValue.lowercased(), k.label.lowercased(), k.query]
            if names.contains(where: { t.contains($0) }), !out.contains(k) { out.append(k) }
        }
        if crisis { out = [.emergencyRoom, .urgentCare] + out }
        return out
    }

    /// Text searches are fuzzy, so a result only keeps a label it plainly fits: an urgent care is
    /// never shown as an emergency room, and a chapel result has to be a place of worship.
    static func nameFits(_ name: String, _ kind: CalmPlaceKind) -> Bool {
        let n = name.lowercased()
        switch kind {
        case .emergencyRoom:
            return !["urgent", "express care", "walk-in", "walk in", "clinic", "pharmacy", "imaging", "dental"].contains { n.contains($0) }
                && ["emergency", "hospital", "medical center", "medical group", "er "].contains { n.contains($0) }
        case .urgentCare:
            return ["urgent", "express care", "walk-in", "walk in", "patient first", "medexpress", "minuteclinic", "care center"].contains { n.contains($0) }
                && !n.contains("emergency department")
        case .chapel:
            return ["church", "chapel", "cathedral", "parish", "basilica", "temple", "mosque", "masjid", "synagogue", "meeting house", "shrine", "fellowship"].contains { n.contains($0) }
        default:
            return true
        }
    }

    /// Care first in a crisis; then the order the need asked for, then the closest walk.
    /// Places with no known walk time sort by straight-line distance. At most one place per
    /// name, `limit` overall, and at most 2 per category so the map has real choices.
    static func rank(_ places: [CalmPlace], ask: CalmMapAsk, dismissed: Set<CalmPlaceKind> = [], limit: Int = 6) -> [CalmPlace] {
        var seen = Set<String>()
        // The same place can come back from two searches; keep the category the ask wanted most.
        let preferred = places.sorted { (ask.kinds.firstIndex(of: $0.kind) ?? 99) < (ask.kinds.firstIndex(of: $1.kind) ?? 99) }
        let unique = preferred.filter { p in
            let key = p.name.lowercased()
            guard !p.name.isEmpty, p.meters.isFinite, p.meters >= 0, !seen.contains(key) else { return false }
            seen.insert(key)
            return true
        }
        func order(_ k: CalmPlaceKind) -> Int {
            let i = ask.kinds.firstIndex(of: k) ?? ask.kinds.count
            return (dismissed.contains(k) && !k.isCare) ? i + 10 : i
        }
        func cost(_ p: CalmPlace) -> Double { Double(p.walkMinutes ?? Int((p.meters / 80).rounded(.up))) }
        let sorted = unique.filter { ask.kinds.contains($0.kind) }.sorted {
            if $0.kind.isCare != $1.kind.isCare { return $0.kind.isCare }
            // Within non-care places, closeness matters more than category once it's a long walk.
            let a = Double(order($0.kind)) * 6 + cost($0), b = Double(order($1.kind)) * 6 + cost($1)
            return a != b ? a < b : $0.name < $1.name
        }
        var perKind: [CalmPlaceKind: Int] = [:]
        var out: [CalmPlace] = []
        for p in sorted where out.count < limit {
            let cap = p.kind.isCare ? 1 : 2
            if perKind[p.kind, default: 0] >= cap { continue }
            perKind[p.kind, default: 0] += 1
            out.append(p)
        }
        return out
    }

    static func walkLine(_ p: CalmPlace) -> String {
        if let m = p.walkMinutes { return m >= 60 ? "Over an hour on foot" : "\(m) min walk" }
        let miles = p.meters / 1609.34
        return miles < 0.1 ? "Very close" : String(format: "%.1f mi away", miles)
    }

    /// The reply above the map. Calm, specific, no promises about how a place will feel.
    static func intro(_ ask: CalmMapAsk, found: Int) -> String {
        if ask.crisis {
            return found > 0
                ? "If you're in danger right now, call 911. You can call or text 988 any time. Here are the nearest places with care on the map."
                : "If you're in danger right now, call 911. You can call or text 988 any time."
        }
        guard found > 0 else { return noneLine }
        switch ask.need {
        case .quiet: return "Here are a few places nearby that are usually quieter."
        case .air: return "Here are a few places nearby to get some air."
        case .water: return "Here's what's near the water."
        case .safe: return "Here are staffed public places nearby. If you're in danger, call 911."
        case .company: return "Here are a few places nearby with people around."
        }
    }

    static let noneLine = "I couldn't find a place nearby that fits. If you can, step outside or find a seat somewhere you know."
    static let offLine = "I can show quiet places nearby on a map if you turn on Apple Maps in Inly SI settings. Only a place type like \"park\" and your rough location go to Apple."
    static let noLocationLine = "Location is off for Inly, so I can't see what's nearby. You can turn on While Using the App in iPhone Settings."
}
