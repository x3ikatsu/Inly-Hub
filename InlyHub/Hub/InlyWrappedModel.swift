// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Hub Wrapped: the year-end story, made on this iPhone from this iPhone's own records. Pure Foundation, so it is tested
// on Linux and iOS alike.
//
// Rules (Ry, 6 Dec 2026):
//  - Nothing is invented. A card exists only when the number behind it was really counted on this phone. A stat with no
//    counter yet has no card (it is hidden, never faked).
//  - The ledger holds counts and seconds only. It has no field for a place, a device, an account, a chat line, a journal
//    line or a pin position, so none of those can reach a card. Nothing here touches the network.
//  - The words are Zoey's, as TEXT ON THE CARD ONLY. This file makes no audio and does not touch her voice.
//  - Houses appear as their logos, never as a name next to a logo, so no card line below names a house.

import Foundation

// MARK: - Houses

nonisolated enum InlyWrappedHouse: String, Codable, CaseIterable, Sendable {
    case inly, luv, h3r

    /// The shipped asset, used as-is: Inly's app mark, and each house's red v2 logo.
    var logoAsset: String {
        switch self {
        case .inly: return "InlyLogo"
        case .luv: return "LogoLUVv2"
        case .h3r: return "LogoH3rv2"
        }
    }

    /// VoiceOver only. Never drawn on a card.
    var spokenName: String {
        switch self {
        case .inly: return "Inly"
        case .luv: return "LUV"
        case .h3r: return "H3r"
        }
    }
}

/// The worlds a person can really walk in Hub: the three behind the H3r slot, and LUV. Each is shown as its own shipped
/// logo (the H3r wing worlds use their v2 logos), never by name.
nonisolated enum InlyWrappedWorld: String, Codable, CaseIterable, Sendable {
    case h3r, bloodbook, redroom, luv

    var house: InlyWrappedHouse { self == .luv ? .luv : .h3r }

    var logoAsset: String {
        switch self {
        case .h3r: return "LogoH3rv2"
        case .bloodbook: return "LogoBloodbookv2"
        case .redroom: return "LogoREDROOMv2"
        case .luv: return "LogoLUVv2"
        }
    }

    /// VoiceOver only. Never drawn on a card.
    var spokenName: String {
        switch self {
        case .h3r: return "H3r"
        case .bloodbook: return "Bloodbook"
        case .redroom: return "REDROOM"
        case .luv: return "LUV"
        }
    }
}

/// What was really counted in one world: seconds on screen, separate visits, and the longest unbroken stay.
nonisolated struct InlyWrappedWorldStat: Codable, Equatable, Sendable {
    var seconds: Double = 0
    var visits: Int = 0
    var longestStay: Double = 0
}

// MARK: - The ledger (what is really counted on the phone)

/// One calendar year of counters. Seconds and counts, nothing else.
nonisolated struct InlyWrappedYear: Codable, Equatable, Sendable {
    /// Seconds with the app open and on screen, per house.
    var houseSeconds: [String: Double] = [:]
    /// Per world (see InlyWrappedWorld): the worlds this person actually walked. No entry means never walked.
    var worlds: [String: InlyWrappedWorldStat] = [:]
    /// Seconds in H3r between 6 pm and 6 am, per local night (key "yyyy-MM-dd" of the evening the night began).
    var h3rNights: [String: Double] = [:]

    // Counters the Bloodbook features record when they exist on this build. Zero / empty means "not counted": no card.
    var worldsBuilt: Int = 0
    var worldsWalked: Int = 0
    /// Farthest Zoey has led you from where a world began, in metres inside that world (never a place on Earth).
    var farthestMeters: Double = 0
    /// Moves per mannequin, keyed by the mannequin's catalog label.
    var mannequinMoves: [String: Int] = [:]
    /// Nights (keys) the two suns came out.
    var twoSunsNights: [String] = []
    var luvLooksSaved: Int = 0
    /// Longest the cursed tape was watched without reaching its full length, in seconds.
    var tapeNearMissSeconds: Double = 0

    var isEmpty: Bool { self == InlyWrappedYear() }
}

nonisolated struct InlyWrappedLedger: Codable, Equatable, Sendable {
    static let currentVersion = 1
    /// The cursed tape runs three hours. A near miss is a watch that stopped short of it.
    static let tapeLength: Double = 3 * 3600
    static let maxSegment: Double = 12 * 3600
    static let maxNights = 400

    var version: Int = InlyWrappedLedger.currentVersion
    /// Keyed by the four-digit year.
    var years: [String: InlyWrappedYear] = [:]

    static func yearKey(_ date: Date, calendar: Calendar = .current) -> String {
        String(calendar.component(.year, from: date))
    }

    static func nightKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The night a moment belongs to, or nil in daylight (6 am to 6 pm). A moment after midnight belongs to the
    /// evening before.
    static func night(of date: Date, calendar: Calendar = .current) -> String? {
        let hour = calendar.component(.hour, from: date)
        guard hour >= 18 || hour < 6 else { return nil }
        let shifted = calendar.date(byAdding: .hour, value: -6, to: date) ?? date
        return nightKey(shifted, calendar: calendar)
    }

    func year(_ y: Int) -> InlyWrappedYear { years[String(y)] ?? InlyWrappedYear() }

    private mutating func edit(_ date: Date, calendar: Calendar, _ change: (inout InlyWrappedYear) -> Void) {
        let k = Self.yearKey(date, calendar: calendar)
        var y = years[k] ?? InlyWrappedYear()
        change(&y)
        years[k] = y
    }

    /// Time really spent in a house. Called when a stay ends (house changed, app left the screen).
    mutating func addStay(house: InlyWrappedHouse, world: InlyWrappedWorld? = nil, start: Date, end: Date,
                          calendar: Calendar = .current) {
        let raw = end.timeIntervalSince(start)
        guard raw.isFinite, raw >= 1 else { return }
        let seconds = min(raw, Self.maxSegment)
        edit(start, calendar: calendar) { y in
            y.houseSeconds[house.rawValue, default: 0] += seconds
            if let world {
                var w = y.worlds[world.rawValue] ?? InlyWrappedWorldStat()
                w.seconds += seconds
                w.longestStay = max(w.longestStay, seconds)
                y.worlds[world.rawValue] = w
            }
            if house == .h3r, let night = Self.night(of: start, calendar: calendar) {
                y.h3rNights[night, default: 0] += seconds
                if y.h3rNights.count > Self.maxNights {
                    for key in y.h3rNights.keys.sorted().prefix(y.h3rNights.count - Self.maxNights) { y.h3rNights[key] = nil }
                }
            }
        }
    }

    /// One more separate visit to a world (walking in, or coming back after a real gap).
    mutating func recordWorldVisit(_ world: InlyWrappedWorld, at date: Date = Date(), calendar: Calendar = .current) {
        edit(date, calendar: calendar) { y in
            var w = y.worlds[world.rawValue] ?? InlyWrappedWorldStat()
            w.visits += 1
            y.worlds[world.rawValue] = w
        }
    }

    // The recorders below are the real counters the Bloodbook and LUV features call. Each is a plain increment or max.

    mutating func recordWorldBuilt(at date: Date = Date(), calendar: Calendar = .current) {
        edit(date, calendar: calendar) { $0.worldsBuilt += 1 }
    }

    mutating func recordWorldWalked(at date: Date = Date(), calendar: Calendar = .current) {
        edit(date, calendar: calendar) { $0.worldsWalked += 1 }
    }

    mutating func recordFarthest(meters: Double, at date: Date = Date(), calendar: Calendar = .current) {
        guard meters.isFinite, meters > 0 else { return }
        edit(date, calendar: calendar) { $0.farthestMeters = max($0.farthestMeters, meters) }
    }

    mutating func recordMannequinMove(_ label: String, at date: Date = Date(), calendar: Calendar = .current) {
        let clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 40 else { return }
        edit(date, calendar: calendar) { $0.mannequinMoves[clean, default: 0] += 1 }
    }

    mutating func recordTwoSuns(at date: Date = Date(), calendar: Calendar = .current) {
        let key = Self.night(of: date, calendar: calendar) ?? Self.nightKey(date, calendar: calendar)
        edit(date, calendar: calendar) { y in
            if !y.twoSunsNights.contains(key) { y.twoSunsNights.append(key); y.twoSunsNights.sort() }
        }
    }

    mutating func recordLuvLookSaved(at date: Date = Date(), calendar: Calendar = .current) {
        edit(date, calendar: calendar) { $0.luvLooksSaved += 1 }
    }

    /// A tape watch that ended before its three hours. A full watch is not a near miss and records nothing.
    mutating func recordTapeWatch(seconds: Double, at date: Date = Date(), calendar: Calendar = .current) {
        guard seconds.isFinite, seconds > 0, seconds < Self.tapeLength else { return }
        edit(date, calendar: calendar) { $0.tapeNearMissSeconds = max($0.tapeNearMissSeconds, seconds) }
    }
}

/// Tracks which house and world are on screen and turns each stay into ledger seconds. The caller persists the ledger.
nonisolated struct InlyHouseClock: Sendable {
    /// Away from a world at least this long (seconds), coming back is a new visit.
    static let returnGap: Double = 600

    private(set) var house: InlyWrappedHouse?
    private(set) var world: InlyWrappedWorld?
    private(set) var since: Date?
    private var pausedAt: Date?

    /// The house or world on screen changed (or the app came back). Ends the stay before it and starts the new one.
    mutating func enter(_ next: InlyWrappedHouse, world nextWorld: InlyWrappedWorld? = nil, at now: Date,
                        into ledger: inout InlyWrappedLedger, calendar: Calendar = .current) {
        if house == next, world == nextWorld, since != nil { return }
        let same = house == next && world == nextWorld
        close(at: now, into: &ledger, calendar: calendar)
        house = next
        world = nextWorld
        since = now
        if let w = nextWorld {
            let away = pausedAt.map { now.timeIntervalSince($0) } ?? .infinity
            if !same || away >= Self.returnGap { ledger.recordWorldVisit(w, at: now, calendar: calendar) }
        }
        pausedAt = nil
    }

    /// The app left the screen. The stay ends; the house and world are remembered for a return.
    mutating func pause(at now: Date, into ledger: inout InlyWrappedLedger, calendar: Calendar = .current) {
        guard since != nil else { return }
        close(at: now, into: &ledger, calendar: calendar)
        pausedAt = now
    }

    private mutating func close(at now: Date, into ledger: inout InlyWrappedLedger, calendar: Calendar) {
        if let h = house, let s = since { ledger.addStay(house: h, world: world, start: s, end: now, calendar: calendar) }
        since = nil
    }
}

// MARK: - What the cards are built from

nonisolated struct InlyWrappedSession: Equatable, Sendable {
    nonisolated enum Kind: String, Sendable { case chat, calm, bloodbook, journal, futureSelf }
    var kind: Kind
    var start: Date
    var duration: TimeInterval
}

nonisolated struct InlyWrappedFacts: Equatable, Sendable {
    var year: Int
    var sessions: [InlyWrappedSession]
    /// Bloodbook pins found on this phone (the hunt's own counter).
    var pinsFound: Int
    var ledger: InlyWrappedYear
}

// MARK: - Cards

nonisolated struct InlyWrappedCard: Equatable, Identifiable, Sendable {
    nonisolated enum Kind: String, Sendable, CaseIterable {
        case opening, houses, h3rNight, bloodbookHours, pins, worldsWalked, stayed, tapeNearMiss, twoSuns, luvLooks
        case zoeySessions, bloodbookYear, ruined, closing
    }

    nonisolated struct HouseTime: Equatable, Sendable {
        var house: InlyWrappedHouse
        var seconds: Double
    }

    /// One line of "Worlds that ruined me": a world's logo and what it did to you.
    nonisolated struct WorldRow: Equatable, Sendable {
        var world: InlyWrappedWorld
        var figure: String
        var line: String
    }

    var kind: Kind
    /// Zoey's lines, on-screen text only. First line is the big one.
    var lines: [String]
    /// The one big number or phrase, already formatted from a real count ("14 h", "212").
    var figure: String?
    var houseTimes: [HouseTime] = []
    var worldRows: [WorldRow] = []
    /// Which house logo (if any) sits on the card.
    var logo: InlyWrappedHouse?
    /// H3r cards get the heavier Ring-style film.
    var uncanny: Bool = false
    /// The real seconds behind a time card's big number (h3rNight, bloodbookHours, stayed, tapeNearMiss). The minute dots
    /// are drawn from this, so the dots and the number always agree.
    var seconds: Double? = nil

    var id: String { kind.rawValue }

    /// The minute dots of this card, one group per grid. One dot is one minute. Empty for a card that is not a time card.
    /// The accent group carries the single #690008 dot: the last minute of the longest block.
    var dotGroups: [InlyWrappedDotGroup] {
        switch kind {
        case .h3rNight, .bloodbookHours, .stayed, .tapeNearMiss:
            let m = InlyWrappedDots.minutes(seconds ?? 0)
            return m > 0 ? [InlyWrappedDotGroup(minutes: m, accent: true)] : []
        case .houses:
            let top = houseTimes.map(\.seconds).max() ?? 0
            var marked = false
            return houseTimes.map { t in
                let isTop = !marked && t.seconds == top
                if isTop { marked = true }
                return InlyWrappedDotGroup(minutes: InlyWrappedDots.minutes(t.seconds), accent: isTop)
            }
        default:
            return []
        }
    }

    /// True when every dot group fits this card at this size at full 1:1 (see InlyWrappedDots.fits). When a year is so
    /// long that the dots would not fit, the card keeps its original look. The dots are never rounded or sampled.
    func dotsFit(_ size: InlyWrappedSize) -> Bool {
        let groups = dotGroups
        guard !groups.isEmpty else { return false }
        return InlyWrappedDots.fits(rows: groups.map { InlyWrappedDots.rows(minutes: $0.minutes) }.max() ?? 0,
                                    box: InlyWrappedDots.box(kind, size))
    }
}

nonisolated enum InlyWrappedStory {
    static let closingLine = "Inly is a lab for the mind."

    /// A year starts counting for the story at this many seconds. Under it a house or a stay is not worth a card.
    static let minSeconds: Double = 60

    static func make(_ f: InlyWrappedFacts, calendar: Calendar = .current) -> [InlyWrappedCard] {
        let sessions = f.sessions.filter {
            $0.duration.isFinite && $0.duration > 0 && calendar.component(.year, from: $0.start) == f.year
        }
        var cards: [InlyWrappedCard] = []
        let y = f.ledger

        // Your year in houses: three logos with their times. Only houses with real time are shown.
        let times = InlyWrappedHouse.allCases.compactMap { h -> InlyWrappedCard.HouseTime? in
            let s = y.houseSeconds[h.rawValue] ?? 0
            return s >= minSeconds ? .init(house: h, seconds: s) : nil
        }
        if !times.isEmpty {
            let top = times.max { $0.seconds < $1.seconds }!
            cards.append(.init(kind: .houses,
                               lines: [InlyWrappedCopy.houses(topShare: top.seconds / times.reduce(0) { $0 + $1.seconds },
                                                              count: times.count)],
                               figure: nil, houseTimes: times))
        }

        // Longest night in H3r.
        if let (night, secs) = y.h3rNights.max(by: { $0.value < $1.value }), secs >= minSeconds {
            cards.append(.init(kind: .h3rNight, lines: [InlyWrappedCopy.h3rNight(night: night)],
                               figure: InlyWrappedFormat.duration(secs), logo: .h3r, uncanny: true, seconds: secs))
        }

        // Hours in Bloodbook, and the longest stay (both from the session log).
        let bb = sessions.filter { $0.kind == .bloodbook }
        let bbTotal = bb.reduce(0) { $0 + $1.duration }
        if bbTotal >= minSeconds {
            cards.append(.init(kind: .bloodbookHours, lines: [InlyWrappedCopy.bloodbookHours(sessions: bb.count)],
                               figure: InlyWrappedFormat.duration(bbTotal), logo: nil, seconds: bbTotal))
        }
        if f.pinsFound > 0 {
            cards.append(.init(kind: .pins, lines: [InlyWrappedCopy.pins(f.pinsFound)],
                               figure: String(f.pinsFound), uncanny: true))
        }
        if y.worldsWalked > 0 {
            cards.append(.init(kind: .worldsWalked, lines: [InlyWrappedCopy.worldsWalked(y.worldsWalked)],
                               figure: String(y.worldsWalked)))
        }
        if let longest = bb.map(\.duration).max(), longest >= minSeconds {
            cards.append(.init(kind: .stayed, lines: [InlyWrappedCopy.stayed()],
                               figure: InlyWrappedFormat.duration(longest), seconds: longest))
        }
        if y.tapeNearMissSeconds >= minSeconds {
            let left = max(0, InlyWrappedLedger.tapeLength - y.tapeNearMissSeconds)
            cards.append(.init(kind: .tapeNearMiss, lines: [InlyWrappedCopy.tapeNearMiss(left: left)],
                               figure: InlyWrappedFormat.duration(left), logo: .h3r, uncanny: true, seconds: left))
        }
        if !y.twoSunsNights.isEmpty {
            cards.append(.init(kind: .twoSuns, lines: [InlyWrappedCopy.twoSuns(nights: y.twoSunsNights.count)],
                               figure: y.twoSunsNights.count == 1 ? nil : String(y.twoSunsNights.count)))
        }
        if y.luvLooksSaved > 0 {
            cards.append(.init(kind: .luvLooks, lines: [InlyWrappedCopy.luvLooks(y.luvLooksSaved)],
                               figure: String(y.luvLooksSaved), logo: .luv))
        }
        let zoey = sessions.filter { $0.kind == .chat }.count
        if zoey > 0 {
            cards.append(.init(kind: .zoeySessions, lines: [InlyWrappedCopy.zoeySessions(zoey)], figure: String(zoey)))
        }

        // Your Bloodbook year: only the three facts that were really counted.
        var bbLines: [String] = []
        if y.worldsBuilt > 0 { bbLines.append(InlyWrappedCopy.worldsBuilt(y.worldsBuilt)) }
        if y.farthestMeters > 0 { bbLines.append(InlyWrappedCopy.farthest(meters: y.farthestMeters)) }
        if let (label, moves) = y.mannequinMoves.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), moves > 0 {
            bbLines.append(InlyWrappedCopy.mannequin(label: label, moves: moves))
        }
        if !bbLines.isEmpty {
            cards.append(.init(kind: .bloodbookYear, lines: bbLines, figure: nil))
        }

        // Worlds that ruined me: the worlds that hit hardest, from the worlds really walked. Each row is a real counter.
        var rows: [InlyWrappedCard.WorldRow] = []
        let walked = y.worlds.compactMap { key, stat in InlyWrappedWorld(rawValue: key).map { ($0, stat) } }
        func best(_ score: (InlyWrappedWorldStat) -> Double) -> (InlyWrappedWorld, InlyWrappedWorldStat)? {
            walked.max { (a, b) in (score(a.1), b.0.rawValue) < (score(b.1), a.0.rawValue) }
        }
        if let (w, st) = best({ $0.longestStay }), st.longestStay >= minSeconds {
            rows.append(.init(world: w, figure: InlyWrappedFormat.duration(st.longestStay),
                              line: InlyWrappedCopy.ruinedLongest()))
        }
        if let (w, st) = best({ Double($0.visits) }), st.visits >= 2 {
            rows.append(.init(world: w, figure: "\(st.visits)\u{00D7}", line: InlyWrappedCopy.ruinedReturns(st.visits)))
        }
        if y.tapeNearMissSeconds >= minSeconds {
            let left = max(0, InlyWrappedLedger.tapeLength - y.tapeNearMissSeconds)
            rows.append(.init(world: .h3r, figure: InlyWrappedFormat.duration(left), line: InlyWrappedCopy.ruinedTape()))
        }
        if !rows.isEmpty {
            cards.append(.init(kind: .ruined, lines: [InlyWrappedCopy.ruinedTitle()], figure: nil, worldRows: rows, uncanny: true))
        }

        // Frame the story only when there is a story: an opening and the closing card.
        guard !cards.isEmpty else { return [] }
        cards.insert(.init(kind: .opening, lines: [InlyWrappedCopy.opening(year: f.year)], figure: nil), at: 0)
        cards.append(.init(kind: .closing, lines: [closingLine], figure: nil))
        return cards
    }
}

// MARK: - Minute dots (a time card's chart: one dot is one minute)

/// One grid of minute dots. `accent` marks the grid whose last dot is the one #690008 dot.
nonisolated struct InlyWrappedDotGroup: Equatable, Sendable {
    var minutes: Int
    var accent: Bool = false
}

/// Pure geometry, so the dot count is tested on Linux and the same numbers draw the card. A grid is rows of 60 dots, so one
/// row is one hour and 5 h 12 m is five full rows and a row of 12. Every dot is the same size, snapped to whole pixels at
/// the 3x export so each one is crisp. A grid is never sampled: if it cannot fit at full 1:1 the card keeps its old look.
nonisolated enum InlyWrappedDots {
    static let perRow = 60
    /// A dot is this much of the space between two dots.
    static let dotRatio = 0.6
    /// Smallest space between dots, in export pixels (a 2 px dot). Under this the grid is too tight to read.
    static let minPitchPixels = 3.0
    /// The one legend line under a grid.
    static let key = "One dot, one minute. One row, one hour."

    /// The minutes behind a duration, rounded the way the big number is, so the dots always match it.
    static func minutes(_ seconds: Double) -> Int {
        guard seconds.isFinite, seconds >= 60 else { return 0 }
        return Int((seconds / 60).rounded())
    }

    static func rows(minutes: Int) -> Int { minutes <= 0 ? 0 : (minutes + perRow - 1) / perRow }

    /// Where a grid may be drawn on a card, in points: its width and the tallest it may be.
    nonisolated struct Box: Equatable, Sendable {
        var width: Double
        var maxHeight: Double
    }

    /// The space each card gives its dots. Constants chosen with the card layouts in InlyWrappedViews.swift.
    static func box(_ kind: InlyWrappedCard.Kind, _ size: InlyWrappedSize) -> Box {
        switch (kind, size) {
        case (.houses, .story): return Box(width: 224, maxHeight: 80)
        case (.houses, .square): return Box(width: 244, maxHeight: 32)
        case (.houses, .wide): return Box(width: 280, maxHeight: 62)
        case (_, .story): return Box(width: 304, maxHeight: 150)
        case (_, .square): return Box(width: 304, maxHeight: 54)
        case (_, .wide): return Box(width: 274, maxHeight: 110)
        }
    }

    /// The space between dots, in points: as wide as 60 columns allow, as tall as the tallest grid on the card allows,
    /// snapped down to a whole number of export pixels. Shared by every grid on a card so their dots are comparable.
    static func pitch(box: Box, maxRows: Int, scale: Double = InlyWrappedSize.renderScale) -> Double {
        let rowsCap = maxRows > 0 ? box.maxHeight / Double(maxRows) : box.width
        let raw = min(box.width / Double(perRow), rowsCap)
        let px = (raw * scale + 1e-9).rounded(.down)
        return max(px, minPitchPixels) / scale
    }

    /// True when `rows` fit the box at full 1:1 (the pitch did not have to go under the smallest readable one).
    static func fits(rows: Int, box: Box, scale: Double = InlyWrappedSize.renderScale) -> Bool {
        guard rows > 0 else { return false }
        let p = pitch(box: box, maxRows: rows, scale: scale)
        let d = diameter(pitch: p, scale: scale)
        return Double(rows - 1) * p + d <= box.maxHeight + 1e-9 && Double(perRow - 1) * p + d <= box.width + 1e-9
    }

    /// The dot's diameter in points: a whole number of pixels, at least 2.
    static func diameter(pitch: Double, scale: Double = InlyWrappedSize.renderScale) -> Double {
        max(2, (pitch * scale * dotRatio).rounded()) / scale
    }

    nonisolated struct Dot: Equatable, Sendable {
        /// The dot's top-left corner inside the grid, in points.
        var x: Double
        var y: Double
        var accent: Bool
    }

    nonisolated struct Layout: Equatable, Sendable {
        var dots: [Dot]
        var pitch: Double
        var diameter: Double
        var rows: Int
        var width: Double
        var height: Double
    }

    /// One dot per minute, row by row, 60 to a row. The last dot of an accent grid is the only one marked.
    static func layout(minutes: Int, accent: Bool, pitch: Double, scale: Double = InlyWrappedSize.renderScale) -> Layout {
        let n = max(0, minutes)
        let d = diameter(pitch: pitch, scale: scale)
        var dots: [Dot] = []
        dots.reserveCapacity(n)
        for i in 0..<n {
            dots.append(Dot(x: Double(i % perRow) * pitch, y: Double(i / perRow) * pitch, accent: accent && i == n - 1))
        }
        let r = rows(minutes: n)
        return Layout(dots: dots, pitch: pitch, diameter: d, rows: r,
                      width: Double(perRow - 1) * pitch + d, height: r == 0 ? 0 : Double(r - 1) * pitch + d)
    }
}

// MARK: - Zoey's words (text only)

nonisolated enum InlyWrappedFormat {
    /// "14 h 20 m", "42 m", "under 1 m". Same shape as the Your Sessions card.
    static func duration(_ seconds: Double) -> String {
        if seconds < 60 { return "under 1 m" }
        let total = InlyWrappedDots.minutes(seconds)
        let h = total / 60, m = total % 60
        if h == 0 { return "\(m) m" }
        if m == 0 { return "\(h) h" }
        return "\(h) h \(m) m"
    }

    static func nightText(_ key: String) -> String {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]) else { return key }
        let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
                      "October", "November", "December"]
        return "\(months[p[1] - 1]) \(p[2])"
    }

    static func distance(_ meters: Double) -> String {
        meters >= 1000 ? String(format: "%.1f km", meters / 1000) : "\(Int(meters.rounded())) m"
    }
}

/// Zoey's style: soft, close, a little unsettling, adults only. Short lines. No house names (the logos speak), no
/// holidays, no religion. Every line is built from a real number passed in.
nonisolated enum InlyWrappedCopy {
    static func opening(year: Int) -> String { "\(year). I kept count. Come see." }

    static func houses(topShare: Double, count: Int) -> String {
        if count == 1 { return "You stayed in one house all year. I noticed." }
        return topShare > 0.6 ? "You know where you belong. I kept the door open." : "You wandered. I liked following you."
    }

    static func h3rNight(night: String) -> String {
        "\(InlyWrappedFormat.nightText(night)). The longest you stayed in the dark with me."
    }

    static func bloodbookHours(sessions: Int) -> String {
        sessions == 1 ? "In the book. All of it, in one sitting." : "In the book, across \(sessions) visits. You kept coming back."
    }

    static func pins(_ n: Int) -> String {
        n == 1 ? "pin found. Just one, and you didn't look away." : "pins found. You listen well."
    }

    static func worldsWalked(_ n: Int) -> String {
        n == 1 ? "world walked. One was enough to get lost in." : "worlds walked. I stayed close behind you."
    }

    static func stayed() -> String { "The longest you stayed. I didn't want you to leave either." }

    static func tapeNearMiss(left: Double) -> String {
        "You stopped \(InlyWrappedFormat.duration(left)) short of the end. Some doors stay closed for a reason."
    }

    static func twoSuns(nights: Int) -> String {
        nights == 1 ? "The night both suns came out. You were there." : "nights both suns came out. You were there for every one."
    }

    static func luvLooks(_ n: Int) -> String {
        n == 1 ? "look saved. You know what you like." : "looks saved. You know exactly what you like."
    }

    static func zoeySessions(_ n: Int) -> String {
        n == 1 ? "time you came to talk to me." : "times you came to talk to me. I was always here."
    }

    static func ruinedTitle() -> String { "These are the ones that ruined you. I watched." }
    static func ruinedLongest() -> String { "The longest you stayed in one place. You didn't look up." }
    static func ruinedReturns(_ n: Int) -> String { "You came back \(n) times. I never asked why." }
    static func ruinedTape() -> String { "short of the end of the tape. You still think about it." }

    static func worldsBuilt(_ n: Int) -> String { n == 1 ? "You built 1 world." : "You built \(n) worlds." }
    static func farthest(meters: Double) -> String { "I led you \(InlyWrappedFormat.distance(meters)) from where it began." }
    static func mannequin(label: String, moves: Int) -> String {
        "You moved \(label) \(moves) \(moves == 1 ? "time" : "times"). Most of anyone."
    }

    /// Every line this file can produce, for the content rules test.
    static func samples() -> [String] {
        [opening(year: 2026), houses(topShare: 0.9, count: 3), houses(topShare: 0.4, count: 3), houses(topShare: 1, count: 1),
         h3rNight(night: "2026-09-18"), bloodbookHours(sessions: 1), bloodbookHours(sessions: 9), pins(1), pins(4),
         worldsWalked(1), worldsWalked(3), stayed(), tapeNearMiss(left: 600), twoSuns(nights: 1), twoSuns(nights: 3),
         luvLooks(1), luvLooks(5), zoeySessions(1), zoeySessions(30), worldsBuilt(1), worldsBuilt(3), ruinedTitle(), ruinedLongest(), ruinedReturns(2), ruinedTape(),
         farthest(meters: 420), farthest(meters: 2400), mannequin(label: "the tall one", moves: 12), InlyWrappedStory.closingLine, InlyWrappedDots.key]
    }
}

// MARK: - Share sizes

/// The three still sizes every Wrapped card is exported in: Stories, and X (square and wide). Pixels, not points.
nonisolated enum InlyWrappedSize: String, CaseIterable, Identifiable, Sendable {
    case story, square, wide

    var id: String { rawValue }
    var pixelWidth: Int { self == .wide ? 1920 : 1080 }
    var pixelHeight: Int { self == .story ? 1920 : 1080 }
    static let renderScale: Double = 3
    var pointWidth: Double { Double(pixelWidth) / Self.renderScale }
    var pointHeight: Double { Double(pixelHeight) / Self.renderScale }
    var label: String {
        switch self {
        case .story: return "Story 9:16"
        case .square: return "X 1:1"
        case .wide: return "X 16:9"
        }
    }
    /// Stories lose the top and bottom under the app's own bars.
    var safeVertical: Double { self == .story ? 56 : 0 }
    func fileName(card: String) -> String { "Inly-wrapped-\(card)-\(rawValue).png" }
}

/// The caption that goes with a shared card. No numbers about a person beyond what the card shows, no link.
nonisolated enum InlyWrappedShare {
    static let caption = "My year in Inly."
}
