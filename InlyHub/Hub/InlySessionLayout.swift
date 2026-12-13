// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// On-device "Your sessions" layout: serpentine track, beeswarm packing, violin envelopes, calm annotations.

import Foundation

enum InlySessionKind: String, Codable, Sendable, CaseIterable, Equatable {
    case chat, calm, bloodbook, journal, futureSelf

    var title: String {
        switch self {
        case .chat: return "Inly SI"
        case .calm: return String(localized: "Calm")
        case .bloodbook: return "Bloodbook"
        case .journal: return String(localized: "Journal")
        case .futureSelf: return String(localized: "Future Self")
        }
    }

    /// Palette: chat mark, calm deep, bloodbook hot, journal core, future self muted grey.
    var hex: String {
        switch self {
        case .chat: return "8B0D16"
        case .calm: return "4D060B"
        case .bloodbook: return "C73838"
        case .journal: return "FFE3E0"
        case .futureSelf: return "8E8E8E"
        }
    }
}

struct InlySessionEvent: Equatable, Sendable, Codable, Identifiable {
    var id: UUID
    var kind: InlySessionKind
    var start: Date
    var duration: TimeInterval
    var size: Double
    var engine: String?

    init(id: UUID = UUID(), kind: InlySessionKind, start: Date, duration: TimeInterval, size: Double, engine: String? = nil) {
        self.id = id
        self.kind = kind
        self.start = start
        self.duration = duration
        self.size = size
        self.engine = engine
    }
}

struct InlyPackedDot: Equatable, Sendable, Identifiable {
    var id: UUID
    var kind: InlySessionKind
    var start: Date
    var duration: TimeInterval
    var size: Double
    var engine: String?
    var x: Double
    var y: Double
    var r: Double
}

struct InlySessionAnnotation: Equatable, Sendable {
    var text: String
    var x: Double
    var y: Double
    var start: Date
}

struct InlyViolinBand: Equatable, Sendable {
    var y: Double
    var x0: Double
    var x1: Double
    var half: Double
}

struct InlyMonthShare: Equatable, Sendable, Identifiable {
    var id: String { "\(year)-\(month)" }
    var year: Int
    var month: Int
    var fractions: [InlySessionKind: Double]
}

struct InlyMonthMessages: Equatable, Sendable, Identifiable {
    var id: String { "\(year)-\(month)" }
    var year: Int
    var month: Int
    var average: Double
}

struct InlySessionLayout: Sendable {
    var dots: [InlyPackedDot]
    var path: [(x: Double, y: Double)]
    var violins: [InlyViolinBand]
    var annotations: [InlySessionAnnotation]
    var height: Double
    var empty: Bool
    var legend: [InlySessionKind: Int]
    var monthlyShare: [InlyMonthShare]
    var messagesPerDay: [InlyMonthMessages]
    var monthSummaries: [String]
    var peakMessages: Double
}

#if !INLY_ADMIN
enum InlySessionPacker: Sendable {
    static let minRadius = 5.0
    static let maxRadius = 22.0
    static let rowHeight = 108.0
    static let topPad = 28.0
    static let sidePad = 28.0
    static let epsilon = 0.05

    static func radius(for size: Double) -> Double {
        let area = max(0.25, size)
        return min(maxRadius, max(minRadius, sqrt(area / .pi) * 6.4))
    }

    static func layout(events: [InlySessionEvent], width: Double, zoom: Double) -> InlySessionLayout {
        let w = max(220.0, width)
        let z = min(4.0, max(0.55, zoom))
        if events.isEmpty {
            return InlySessionLayout(
                dots: [], path: [], violins: [], annotations: [],
                height: 280, empty: true, legend: [:], monthlyShare: [],
                messagesPerDay: [], monthSummaries: [], peakMessages: 0
            )
        }
        let sorted = events.sorted { a, b in
            if a.start != b.start { return a.start < b.start }
            return a.id.uuidString < b.id.uuidString
        }
        let t0 = sorted.first!.start.timeIntervalSince1970
        let t1 = max(t0 + 1, sorted.last!.start.timeIntervalSince1970)
        let inner = max(80.0, w - sidePad * 2)
        let span = max(1, (t1 - t0) * z)
        let pathLen = max(inner * 1.2, span / 3600.0 * 18.0)
        let rows = max(1, Int(ceil(pathLen / inner)))
        var path: [(x: Double, y: Double)] = []
        let samples = max(24, rows * 24)
        for i in 0...samples {
            let s = Double(i) / Double(samples) * (Double(rows) * inner)
            path.append(point(s: s, inner: inner, width: w))
        }
        var dots: [InlyPackedDot] = []
        for event in sorted {
            let s = (event.start.timeIntervalSince1970 - t0) / (t1 - t0) * (Double(rows) * inner)
            let p = point(s: s, inner: inner, width: w)
            let n = normal(s: s, inner: inner, width: w)
            let r = radius(for: event.size)
            var offset = 0.0
            let step = max(1.6, r * 0.32)
            var placedX = p.x
            var placedY = p.y
            var guarded = 0
            while guarded < 80 {
                let candX = p.x + n.x * offset
                let candY = p.y + n.y * offset
                if !conflicts(x: candX, y: candY, r: r, among: dots) {
                    placedX = candX
                    placedY = candY
                    break
                }
                let candX2 = p.x - n.x * offset
                let candY2 = p.y - n.y * offset
                if offset > 0, !conflicts(x: candX2, y: candY2, r: r, among: dots) {
                    placedX = candX2
                    placedY = candY2
                    break
                }
                offset += step
                guarded += 1
            }
            dots.append(InlyPackedDot(
                id: event.id, kind: event.kind, start: event.start,
                duration: event.duration, size: event.size, engine: event.engine,
                x: placedX, y: placedY, r: r
            ))
        }
        // Second pass: if anything still overlaps, push the later one down the normal.
        resolveOverlaps(&dots)
        let violins = violinBands(dots: dots, inner: inner, width: w)
        let height = (dots.map(\.y).max() ?? topPad) + maxRadius + 48
        var legend: [InlySessionKind: Int] = [:]
        for e in sorted { legend[e.kind, default: 0] += 1 }
        return InlySessionLayout(
            dots: dots,
            path: path,
            violins: violins,
            annotations: annotations(for: sorted, dots: dots),
            height: height,
            empty: false,
            legend: legend,
            monthlyShare: monthShares(sorted),
            messagesPerDay: messageAverages(sorted),
            monthSummaries: monthSummaries(sorted),
            peakMessages: messageAverages(sorted).map(\.average).max() ?? 0
        )
    }

    private static func point(s: Double, inner: Double, width: Double) -> (x: Double, y: Double) {
        let row = max(0, Int(floor(s / inner)))
        let t = s - Double(row) * inner
        let y = topPad + Double(row) * rowHeight
        let x: Double
        if row % 2 == 0 {
            x = sidePad + t
        } else {
            x = width - sidePad - t
        }
        return (min(width - 12, max(12, x)), y)
    }

    private static func normal(s: Double, inner: Double, width: Double) -> (x: Double, y: Double) {
        let row = max(0, Int(floor(s / inner)))
        // Alternate so the swarm grows away from the previous row.
        return (0, row % 2 == 0 ? 1 : -1)
    }

    private static func conflicts(x: Double, y: Double, r: Double, among: [InlyPackedDot]) -> Bool {
        for d in among {
            let dx = d.x - x
            let dy = d.y - y
            let minDist = d.r + r + epsilon
            if dx * dx + dy * dy < minDist * minDist { return true }
        }
        return false
    }

    private static func resolveOverlaps(_ dots: inout [InlyPackedDot]) {
        guard dots.count > 1 else { return }
        for i in 1..<dots.count {
            var guardCount = 0
            var moved = true
            while moved, guardCount < 24 {
                moved = false
                guardCount += 1
                for j in 0..<i {
                    let dx = dots[i].x - dots[j].x
                    let dy = dots[i].y - dots[j].y
                    let minDist = dots[i].r + dots[j].r + epsilon
                    let dist = sqrt(dx * dx + dy * dy)
                    if dist < minDist {
                        let push = (minDist - dist) + 0.2
                        let ux = dist > 0 ? dx / dist : 0
                        let uy = dist > 0 ? dy / dist : 1
                        dots[i].x += ux * push
                        dots[i].y += uy * push
                        moved = true
                    }
                }
            }
        }
    }

    private static func violinBands(dots: [InlyPackedDot], inner: Double, width: Double) -> [InlyViolinBand] {
        guard !dots.isEmpty else { return [] }
        var bands: [InlyViolinBand] = []
        let rows = Dictionary(grouping: dots) { Int(round(($0.y - topPad) / rowHeight)) }
        for (row, group) in rows {
            guard group.count >= 3 else { continue }
            let y = topPad + Double(row) * rowHeight
            let xs = group.map(\.x)
            let x0 = (xs.min() ?? sidePad) - 8
            let x1 = (xs.max() ?? (width - sidePad)) + 8
            let half = min(rowHeight * 0.42, (group.map { abs($0.y - y) + $0.r }.max() ?? 16) + 6)
            bands.append(InlyViolinBand(y: y, x0: x0, x1: x1, half: half))
        }
        return bands.sorted { $0.y < $1.y }
    }

    private static func annotations(for events: [InlySessionEvent], dots: [InlyPackedDot]) -> [InlySessionAnnotation] {
        var items: [InlySessionAnnotation] = []
        func add(_ text: String, _ event: InlySessionEvent) {
            if let d = dots.first(where: { $0.id == event.id }) {
                items.append(InlySessionAnnotation(text: text, x: d.x, y: d.y - d.r - 14, start: event.start))
            }
        }
        if let first = events.first { add("First session", first) }
        if let calm = events.filter({ $0.kind == .calm }).max(by: { $0.duration < $1.duration }), calm.duration >= 60 {
            let mins = Int((calm.duration / 60).rounded())
            add("Longest calm: \(mins) min", calm)
        }
        let dayCounts = Dictionary(grouping: events) { Calendar.current.startOfDay(for: $0.start) }
        if let busiest = dayCounts.max(by: { $0.value.count < $1.value.count }), busiest.value.count >= 3, let ev = busiest.value.first {
            add("Busiest day: \(busiest.value.count) sessions", ev)
        }
        if let bb = events.first(where: { $0.kind == .bloodbook }) {
            add("Started using Bloodbook", bb)
        }
        let streak = longestStreak(events)
        if streak >= 3, let ev = events.last {
            add("\(streak)-day streak", ev)
        }
        if let ai = events.first(where: { $0.engine == "Inly SI" }) {
            add("Inly SI", ai)
        } else if let basic = events.first(where: { $0.engine == "Basic" }) {
            #if INLY_ADMIN
            add("Basic on this iPhone", basic)
            #else
            add("On-device, on this iPhone", basic)   // 271059: one mode
            #endif
        }
        return items
    }

    static func longestStreak(_ events: [InlySessionEvent]) -> Int {
        let days = Set(events.map { Calendar.current.startOfDay(for: $0.start) }).sorted()
        guard let first = days.first else { return 0 }
        var best = 1
        var run = 1
        var prev = first
        for day in days.dropFirst() {
            if Calendar.current.dateComponents([.day], from: prev, to: day).day == 1 {
                run += 1
                best = max(best, run)
            } else {
                run = 1
            }
            prev = day
        }
        return best
    }

    private static func monthShares(_ events: [InlySessionEvent]) -> [InlyMonthShare] {
        let cal = Calendar.current
        let groups = Dictionary(grouping: events) { ev -> String in
            let c = cal.dateComponents([.year, .month], from: ev.start)
            return "\(c.year ?? 0)-\(c.month ?? 0)"
        }
        return groups.keys.sorted().compactMap { key in
            let parts = key.split(separator: "-")
            guard parts.count == 2, let y = Int(parts[0]), let m = Int(parts[1]), let evs = groups[key] else { return nil }
            let total = evs.map(\.size).reduce(0, +)
            var fractions: [InlySessionKind: Double] = [:]
            if total > 0 {
                for kind in InlySessionKind.allCases {
                    let sum = evs.filter { $0.kind == kind }.map(\.size).reduce(0, +)
                    fractions[kind] = sum / total
                }
            }
            return InlyMonthShare(year: y, month: m, fractions: fractions)
        }
    }

    private static func messageAverages(_ events: [InlySessionEvent]) -> [InlyMonthMessages] {
        let cal = Calendar.current
        let chats = events.filter { $0.kind == .chat }
        let groups = Dictionary(grouping: chats) { ev -> String in
            let c = cal.dateComponents([.year, .month], from: ev.start)
            return "\(c.year ?? 0)-\(c.month ?? 0)"
        }
        return groups.keys.sorted().compactMap { key in
            let parts = key.split(separator: "-")
            guard parts.count == 2, let y = Int(parts[0]), let m = Int(parts[1]), let evs = groups[key] else { return nil }
            let days = Set(evs.map { cal.startOfDay(for: $0.start) }).count
            let messages = evs.map(\.size).reduce(0, +)
            let denom = max(1, days)
            return InlyMonthMessages(year: y, month: m, average: messages / Double(denom))
        }
    }

    private static func monthSummaries(_ events: [InlySessionEvent]) -> [String] {
        let cal = Calendar.current
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "MMMM yyyy"
        let groups = Dictionary(grouping: events) { cal.date(from: cal.dateComponents([.year, .month], from: $0.start)) ?? $0.start }
        return groups.keys.sorted().map { month in
            let evs = groups[month] ?? []
            var parts: [String] = []
            for kind in InlySessionKind.allCases {
                let n = evs.filter { $0.kind == kind }.count
                if n > 0 { parts.append("\(n) \(kind.title)") }
            }
            let name = fmt.string(from: month)
            return "\(name): " + (parts.isEmpty ? "no sessions" : parts.joined(separator: ", "))
        }
    }

    static func evals() -> (passed: Int, failed: Int, lines: [String]) {
        var passed = 0
        var failed = 0
        var lines: [String] = []
        func check(_ id: String, _ ok: Bool, _ reason: String = "") {
            if ok { passed += 1; lines.append("PASS  \(id)  sessions") }
            else { failed += 1; lines.append("FAIL  \(id)  sessions  \(reason)") }
        }

        let empty = layout(events: [], width: 390, zoom: 1)
        check("empty-state", empty.empty && empty.dots.isEmpty && empty.annotations.isEmpty)

        let cal = Calendar(identifier: .gregorian)
        func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int) -> Date {
            cal.date(from: DateComponents(timeZone: TimeZone(secondsFromGMT: 0), year: y, month: m, day: d, hour: h)) ?? Date(timeIntervalSince1970: 0)
        }
        let sample: [InlySessionEvent] = [
            InlySessionEvent(id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!, kind: .chat, start: day(2026, 8, 2, 9), duration: 600, size: 8, engine: "Basic"),
            InlySessionEvent(id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!, kind: .calm, start: day(2026, 8, 2, 21), duration: 18 * 60, size: 18),
            InlySessionEvent(id: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!, kind: .journal, start: day(2026, 8, 3, 22), duration: 180, size: 2),
            InlySessionEvent(id: UUID(uuidString: "44444444-4444-4444-4444-444444444444")!, kind: .bloodbook, start: day(2026, 9, 1, 20), duration: 12 * 60, size: 12),
            InlySessionEvent(id: UUID(uuidString: "55555555-5555-5555-5555-555555555555")!, kind: .futureSelf, start: day(2026, 9, 1, 22), duration: 120, size: 2),
            InlySessionEvent(id: UUID(uuidString: "66666666-6666-6666-6666-666666666666")!, kind: .chat, start: day(2026, 9, 2, 8), duration: 400, size: 5, engine: "Inly SI"),
            InlySessionEvent(id: UUID(uuidString: "77777777-7777-7777-7777-777777777777")!, kind: .chat, start: day(2026, 9, 3, 8), duration: 300, size: 4),
            InlySessionEvent(id: UUID(uuidString: "88888888-8888-8888-8888-888888888888")!, kind: .calm, start: day(2026, 9, 3, 21), duration: 8 * 60, size: 8),
        ]
        // Cluster many on one day so packing is stressed.
        var packedEvents = sample
        for i in 0..<14 {
            packedEvents.append(InlySessionEvent(
                id: UUID(uuidString: String(format: "99999999-9999-9999-9999-%012d", i))!,
                kind: .chat,
                start: day(2026, 10, 4, 10).addingTimeInterval(Double(i) * 90),
                duration: 120,
                size: 3 + Double(i % 5)
            ))
        }
        let a = layout(events: packedEvents, width: 390, zoom: 1)
        let b = layout(events: packedEvents, width: 390, zoom: 1)
        check("determinism", a.dots.map { "\($0.id.uuidString):\($0.x):\($0.y):\($0.r)" } == b.dots.map { "\($0.id.uuidString):\($0.x):\($0.y):\($0.r)" })
        var overlap = false
        var reason = ""
        for i in 0..<a.dots.count {
            for j in (i + 1)..<a.dots.count {
                let dx = a.dots[i].x - a.dots[j].x
                let dy = a.dots[i].y - a.dots[j].y
                let minDist = a.dots[i].r + a.dots[j].r - 0.2
                let dist = sqrt(dx * dx + dy * dy)
                if dist < minDist {
                    overlap = true
                    reason = "dots \(i),\(j) dist \(dist) min \(minDist)"
                    break
                }
            }
            if overlap { break }
        }
        check("no-overlap", !overlap, reason)
        check("not-empty", !a.empty && a.dots.count == packedEvents.count)
        check("has-legend", (a.legend[.chat] ?? 0) > 0 && (a.legend[.calm] ?? 0) == 2)
        check("has-annotation-first", a.annotations.contains(where: { $0.text == "First session" }))
        check("has-share-chart", !a.monthlyShare.isEmpty)
        return (passed, failed, lines)
    }
}
#endif
