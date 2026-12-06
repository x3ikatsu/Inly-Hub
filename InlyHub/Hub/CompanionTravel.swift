// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Leave-by answers that use a travel time instead of one the person typed.
// Pure logic only: it reads the question, picks the place and mode, and turns a
// travel time (from Apple Maps when the person has opted in, or from their own
// past trips kept on this iPhone) into a leave-by line. No network here; the
// MapKit lookup lives in InlyMaps.swift and is passed in as an outcome, so this
// file runs in the evals with the ETA mocked.

import Foundation

nonisolated enum TravelMode: String, Codable, CaseIterable, Sendable {
    case walking, driving, transit

    var noun: String {
        switch self {
        case .walking: "walk"
        case .driving: "drive"
        case .transit: "transit ride"
        }
    }
}

/// A leave-by question with no trip length typed: "I have work at 9, when should I leave?"
nonisolated struct TravelAsk: Equatable, Sendable {
    /// Arrival time, minutes after midnight.
    var arrive: Int
    /// Place as the person said it, lowercased ("work", "union market").
    var place: String
    /// Mode they named, if any.
    var mode: TravelMode?
    /// Cushion they asked for ("with a 15 minute buffer"), if any.
    var buffer: Int?
}

/// What the travel-time lookup came back with.
nonisolated enum TravelOutcome: Equatable, Sendable {
    case minutes(Int)
    /// Apple Maps travel times are off (the default).
    case off
    /// Opted in, but location access is off for Inly.
    case noPermission
    /// Apple Maps couldn't find the place.
    case noPlace
    /// No travel time came back (offline, timeout, no route).
    case noRoute
}

/// A trip remembered on this iPhone: usual minutes, mode and cushion for one place.
nonisolated struct RouteStat: Codable, Equatable, Sendable {
    var mode: TravelMode
    var minutes: Int
    var buffer: Int?
    var count: Int
}

/// Typical routes and buffers, learned only on this iPhone. Cleared from Settings.
nonisolated struct RouteMemory: Codable, Equatable, Sendable {
    var routes: [String: RouteStat] = [:]

    func stat(for place: String) -> RouteStat? { routes[CompanionTravel.key(place)] }

    /// Rolling average so one slow day doesn't rewrite the usual trip.
    mutating func record(place: String, mode: TravelMode, minutes: Int, buffer: Int? = nil) {
        guard minutes > 0, minutes <= 600 else { return }
        let k = CompanionTravel.key(place)
        guard !k.isEmpty else { return }
        if var s = routes[k], s.mode == mode {
            let n = min(s.count, 9)
            s.minutes = Int((Double(s.minutes * n + minutes) / Double(n + 1)).rounded())
            s.count += 1
            if let buffer { s.buffer = buffer }
            routes[k] = s
        } else {
            routes[k] = RouteStat(mode: mode, minutes: minutes, buffer: buffer ?? routes[k]?.buffer, count: 1)
        }
    }

    mutating func setBuffer(place: String, _ buffer: Int) {
        let k = CompanionTravel.key(place)
        guard var s = routes[k] else { return }
        s.buffer = buffer
        routes[k] = s
    }
}

nonisolated enum CompanionTravel {
    /// Everyday places people say without "to" ("I have work at 9").
    static let commonPlaces = ["work", "home", "school", "class", "the office", "office", "the gym", "gym", "church", "campus",
                               "practice", "the airport", "airport", "the station", "my appointment", "the doctor", "the dentist"]

    static func key(_ place: String) -> String {
        var p = place.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        for lead in ["the ", "my "] where p.hasPrefix(lead) { p = String(p.dropFirst(lead.count)) }
        return p
    }

    static func display(_ place: String) -> String {
        let k = key(place)
        return ["work", "home", "school", "class", "campus", "church", "practice"].contains(k) ? k : "the " + k
    }

    static func modeIn(_ t: String) -> TravelMode? {
        if CompanionPractical.has(t, ["walk", "on foot"]) { return .walking }
        if CompanionPractical.has(t, ["drive", "driving", "car", "uber", "lyft"]) { return .driving }
        if CompanionPractical.has(t, ["bus", "train", "subway", "metro", "transit", "light rail"]) { return .transit }
        return nil
    }

    static let bufferPattern = #"(\d{1,3})\s*-?\s*(?:minutes|minute|mins|min)\s+(?:buffer|cushion)"#

    /// The text without its "15 minute buffer", so the buffer isn't read as the trip length.
    static func withoutBuffer(_ t: String) -> String {
        guard let re = CompanionPractical.regex(bufferPattern) else { return t }
        return re.stringByReplacingMatches(in: t, range: NSRange(location: 0, length: (t as NSString).length), withTemplate: "")
    }

    static func bufferIn(_ t: String) -> Int? {
        let g = CompanionPractical.groups(bufferPattern, in: t)
        guard let n = g.first?[1].flatMap(Int.init), n > 0, n <= 90 else { return nil }
        return n
    }

    static let leaveCues = ["when should i leave", "when should i head out", "when should i start heading out", "when should i go",
                            "what time should i leave", "what time should i head out", "what time do i leave", "when do i leave",
                            "when do i need to leave", "when do i have to leave", "when to leave", "what time to leave",
                            "leave by", "head out", "heading out", "need to leave", "have to leave", "should i leave", "get going",
                            "when should i get going", "when should i start"]

    /// The place in the question: a saved place, a common one, or "to/at X by 9".
    static func place(in t: String, saved: [String]) -> String? {
        for name in saved.map({ $0.lowercased() }).sorted(by: { $0.count > $1.count }) where !name.isEmpty {
            if CompanionPractical.regex("\\b" + NSRegularExpression.escapedPattern(for: name) + "\\b")?
                .firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)) != nil { return name }
        }
        let pattern = #"\b(?:get to|go to|be at|drive to|walk to|head to|going to|heading to|to(?!\s+(?:be|get|go|head|leave|drive|walk|make)\b))\s+((?:the\s+)?[a-z][a-z0-9'&.\- ]{1,38}?)\s+(?:by|at|before|for|around|when)\b"#
        let skip: Set<String> = ["leave", "go", "head out", "get there", "be there", "work out", "start", "get going", "it", "there", "make it"]
        for g in CompanionPractical.groups(pattern, in: t) {
            if let p = g[1]?.trimmingCharacters(in: .whitespaces), !skip.contains(p), p.rangeOfCharacter(from: .decimalDigits) == nil {
                return p
            }
        }
        for p in commonPlaces.sorted(by: { $0.count > $1.count }) {
            if CompanionPractical.regex("\\b" + NSRegularExpression.escapedPattern(for: p) + "\\b")?
                .firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)) != nil { return p }
        }
        return nil
    }

    /// A leave-by question with an arrival time and a place but no typed trip length.
    /// Typed lengths stay with CompanionPractical.leaveBy, which answers them with plain math.
    static func ask(_ raw: String, saved: [String] = []) -> TravelAsk? {
        let t = CompanionPractical.prep(raw)
        guard !t.isEmpty, t.count < 400, CompanionPractical.has(t, leaveCues) else { return nil }
        guard CompanionPractical.duration(withoutBuffer(t)) == nil else { return nil }
        guard let clock = CompanionPractical.clocks(t).first, let place = place(in: t, saved: saved) else { return nil }
        return TravelAsk(arrive: CompanionPractical.resolve(clock), place: place, mode: modeIn(t), buffer: bufferIn(t))
    }

    /// A trip the person typed themselves ("work at 9, 20 min walk"), for on-device learning.
    static func typedTrip(_ raw: String, saved: [String] = []) -> (place: String, mode: TravelMode, minutes: Int, buffer: Int?)? {
        let t = CompanionPractical.prep(raw)
        guard CompanionPractical.has(t, leaveCues), let d = CompanionPractical.duration(withoutBuffer(t)), d <= 600,
              let mode = modeIn(t), let place = place(in: t, saved: saved) else { return nil }
        return (place, mode, d, bufferIn(t))
    }

    static func cushion(for minutes: Int, buffer: Int?) -> Int { buffer ?? (minutes >= 45 ? 15 : 10) }

    /// The reply, plus a trip to remember (only when Apple Maps gave a real time).
    static func resolve(_ ask: TravelAsk, outcome: TravelOutcome, memory: RouteMemory) -> (text: String, learned: (TravelMode, Int)?) {
        let usual = memory.stat(for: ask.place)
        let mode = ask.mode ?? usual?.mode ?? .driving
        let buffer = ask.buffer ?? usual?.buffer
        let where_ = display(ask.place)
        if case .minutes(let m) = outcome, m > 0, m <= 600 {
            let cushion = cushion(for: m, buffer: buffer)
            let latest = ask.arrive - m
            let line = "Leave by \(CompanionPractical.fmt(latest - cushion)). Apple Maps puts the \(mode.noun) to \(where_) at \(CompanionPractical.span(m)) right now. With a \(cushion)-minute cushion, \(CompanionPractical.fmt(latest)) is the latest to make \(CompanionPractical.fmt(ask.arrive))."
            return (line, (mode, m))
        }
        if let usual, ask.mode == nil || ask.mode == usual.mode {
            let m = usual.minutes
            let cushion = cushion(for: m, buffer: buffer)
            let latest = ask.arrive - m
            let line = "Leave by \(CompanionPractical.fmt(latest - cushion)). Your usual \(usual.mode.noun) to \(where_) is about \(CompanionPractical.span(m)). With a \(cushion)-minute cushion, \(CompanionPractical.fmt(latest)) is the latest to make \(CompanionPractical.fmt(ask.arrive))."
            return (line, nil)
        }
        let howLong = "How long does the trip to \(where_) take? Tell me, like \"20 min walk\", and I'll work out when to leave."
        switch outcome {
        case .off, .minutes:
            return (howLong + " You can also turn on Apple Maps travel times in Inly SI settings.", nil)
        case .noPermission:
            return (howLong + " Apple Maps travel times need location access, which is off for Inly in iPhone Settings.", nil)
        case .noPlace:
            return ("I couldn't find \(where_) on Apple Maps. Save it under Places and travel in Inly SI settings, or tell me how long the trip takes.", nil)
        case .noRoute:
            return ("Apple Maps didn't return a travel time just now. " + howLong, nil)
        }
    }
}
