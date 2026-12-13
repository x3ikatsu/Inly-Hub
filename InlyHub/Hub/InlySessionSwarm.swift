// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// "Your sessions" as a serpentine beeswarm (after Amelia Wattenberger's agent-history viz).
// Time runs along horizontal rows that snake left and right down the screen, joined by
// rounded 180-degree turns. Each session is a circle whose AREA is its size (messages for
// Inly SI, minutes for Calm and Bloodbook), packed perpendicular to the path without overlap.
// A dark hull swells around busy stretches like a waveform and thins to a line when quiet.
// Pure and deterministic: no UI, no network, no message text. Runs off the main thread.

import Foundation

nonisolated enum SwarmHouse: String, Sendable, CaseIterable, Hashable {
    case inlySI, bloodbook, calm, journal, futureSelf

    var title: String {
        switch self {
        case .inlySI: "Inly SI"
        case .bloodbook: "Bloodbook"
        case .calm: "Calm"
        case .journal: "Journal"
        case .futureSelf: "Future Self"
        }
    }
}

nonisolated struct SwarmInput: Sendable, Equatable {
    var id: UUID
    var house: SwarmHouse
    var start: Date
    var duration: TimeInterval
    /// Messages for Inly SI, minutes for Calm and Bloodbook, a small constant otherwise.
    var size: Double
    var messages: Int
}

nonisolated struct SwarmDot: Sendable, Equatable, Identifiable {
    var id: UUID
    var house: SwarmHouse
    var start: Date
    var duration: TimeInterval
    var size: Double
    var messages: Int
    var x: Double
    var y: Double
    var r: Double
    var row: Int
}

/// One straight row of the path, with its hull sampled every `step` points.
nonisolated struct SwarmRow: Sendable, Equatable {
    var y: Double
    var x0: Double
    var x1: Double
    var leftToRight: Bool
    var xs: [Double]
    var up: [Double]
    var down: [Double]
}

/// A rounded 180-degree turn between rows at the right or left edge.
nonisolated struct SwarmTurn: Sendable, Equatable {
    var x: Double
    var y0: Double
    var y1: Double
    var right: Bool
    var radius: Double
}

nonisolated struct SwarmMonth: Sendable, Equatable {
    var label: String
    var x: Double
    var y: Double
}

nonisolated struct SwarmCallout: Sendable, Equatable {
    var title: String
    var value: String
    var dotX: Double
    var dotY: Double
    var dotR: Double
    var textX: Double
    var textY: Double
    var above: Bool
}

nonisolated struct SwarmShare: Sendable, Equatable, Identifiable {
    var id: String { "\(month.timeIntervalSince1970)-\(house.rawValue)" }
    var month: Date
    var house: SwarmHouse
    var percent: Double
}

nonisolated struct SwarmDaily: Sendable, Equatable, Identifiable {
    var id: Date { day }
    var day: Date
    var messages: Int
    var monthAverage: Double
}

nonisolated struct SessionSwarm: Sendable, Equatable {
    var width: Double = 0
    var height: Double = 0
    var dots: [SwarmDot] = []
    var rows: [SwarmRow] = []
    var turns: [SwarmTurn] = []
    var months: [SwarmMonth] = []
    var callouts: [SwarmCallout] = []
    var share: [SwarmShare] = []
    var daily: [SwarmDaily] = []
    var legend: [SwarmHouse: Int] = [:]
    var first: Date?
    var lineHalf: Double = 2.5
    var empty: Bool { dots.isEmpty }

    /// The dot under a tap, if any (within its radius plus a small finger allowance).
    func hit(x: Double, y: Double) -> SwarmDot? {
        var best: SwarmDot?
        var bestD = Double.greatestFiniteMagnitude
        for d in dots {
            let dist = hypot(d.x - x, d.y - y)
            if dist < d.r + 8, dist < bestD { best = d; bestD = dist }
        }
        return best
    }
}

nonisolated enum SessionSwarmLayout {
    static let margin = 26.0
    static let corner = 18.0
    static let step = 2.0
    static let maxExtent = 120.0
    static let rowGap = 46.0

    static func make(_ raw: [SwarmInput], width: Double, calendar: Calendar = .current) -> SessionSwarm {
        var out = SessionSwarm()
        out.width = width
        let inputs = raw.filter { $0.size > 0 && $0.start.timeIntervalSince1970 > 0 }.sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
        guard let firstEvent = inputs.first, let lastEvent = inputs.last, width > 120 else { return out }
        let cal = calendar
        let day0 = cal.startOfDay(for: firstEvent.start)
        let dayEnd = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: lastEvent.start)) ?? lastEvent.start
        let totalDays = max(1, dayEnd.timeIntervalSince(day0) / 86_400)
        let daysPerRow: Double = totalDays <= 7 ? 7 : (totalDays <= 31 ? totalDays.rounded(.up) : 30)
        let rowsCount = Int((totalDays / daysPerRow).rounded(.up))
        let a = margin + corner, b = width - margin - corner
        let L = b - a
        func position(_ date: Date) -> (row: Int, x: Double) {
            let t = max(0, date.timeIntervalSince(day0) / 86_400)
            var row = Int(t / daysPerRow)
            if row >= rowsCount { row = rowsCount - 1 }
            let frac = min(1, (t - Double(row) * daysPerRow) / daysPerRow)
            let ltr = row % 2 == 0
            return (row, ltr ? a + frac * L : b - frac * L)
        }

        // Circle area is proportional to size; cap outliers so one huge session can't dwarf the rest.
        let sizes = inputs.map(\.size).sorted()
        let p95 = sizes[min(sizes.count - 1, Int(Double(sizes.count - 1) * 0.95))]
        let cap = max(1, p95 * 1.6)
        let n = Double(inputs.count)
        var rMax = min(13, max(4, 0.8 * (L * Double(rowsCount) * 70 / (n * .pi)).squareRoot()))
        var placed: [[(i: Int, x: Double, y: Double, r: Double)]] = []
        let positions = inputs.map { position($0.start) }
        for _ in 0..<7 {
            let rMin = max(1.6, rMax * 0.2)
            let radii = inputs.map { max(rMin, rMax * (min($0.size, cap) / cap).squareRoot()) }
            placed = pack(positions: positions, radii: radii, rows: rowsCount, pad: 0.8)
            let extent = placed.flatMap { $0 }.map { abs($0.y) + $0.r }.max() ?? 0
            if extent <= maxExtent { break }
            rMax *= 0.84
        }

        // Hull: sampled extents, dilated then smoothed, never thinner than the line.
        let lineHalf = 2.5
        out.lineHalf = lineHalf
        var rows: [SwarmRow] = []
        let lastX = positions.last.map { $0.x } ?? b
        for k in 0..<rowsCount {
            let ltr = k % 2 == 0
            var x0 = a, x1 = b
            if k == rowsCount - 1 { if ltr { x1 = max(a + 8, min(b, lastX + 10)) } else { x0 = min(b - 8, max(a, lastX - 10)) } }
            if k == 0 { if ltr { x0 = a - 10 } else { x1 = b + 10 } }
            let count = Int(((x1 - x0) / step).rounded(.up)) + 1
            let xs = (0..<count).map { x0 + Double($0) * step }
            var up = [Double](repeating: 0, count: count), down = up
            for d in placed[k] {
                let lo = max(0, Int(((d.x - d.r) - x0) / step)), hi = min(count - 1, Int(((d.x + d.r) - x0) / step) + 1)
                if lo > hi { continue }
                for s in lo...hi {
                    let dx = xs[s] - d.x
                    guard abs(dx) < d.r else { continue }
                    let h = (d.r * d.r - dx * dx).squareRoot()
                    up[s] = max(up[s], -d.y + h + 2.5)
                    down[s] = max(down[s], d.y + h + 2.5)
                }
            }
            up = smooth(dilate(up, 3), 4).map { max($0, lineHalf) }
            down = smooth(dilate(down, 3), 4).map { max($0, lineHalf) }
            rows.append(SwarmRow(y: 0, x0: x0, x1: x1, leftToRight: ltr, xs: xs, up: up, down: down))
        }
        // Stack rows: each row sits below the previous one's lower hull with room for labels.
        var y = 54.0 + (rows.first?.up.max() ?? 0)
        for k in 0..<rows.count {
            if k > 0 {
                y += max(2 * corner, (rows[k - 1].down.max() ?? 0) + (rows[k].up.max() ?? 0) + rowGap)
            }
            rows[k].y = y
        }
        var turns: [SwarmTurn] = []
        for k in 0..<max(0, rows.count - 1) {
            let right = rows[k].leftToRight
            turns.append(SwarmTurn(x: right ? b : a, y0: rows[k].y, y1: rows[k + 1].y, right: right, radius: corner))
        }
        var dots: [SwarmDot] = []
        for k in 0..<rows.count {
            for p in placed[k] {
                let e = inputs[p.i]
                dots.append(SwarmDot(id: e.id, house: e.house, start: e.start, duration: e.duration, size: e.size, messages: e.messages,
                                     x: p.x, y: rows[k].y + p.y, r: p.r, row: k))
            }
        }
        dots.sort { $0.start < $1.start }
        out.dots = dots
        out.rows = rows
        out.turns = turns
        out.first = firstEvent.start
        for d in dots { out.legend[d.house, default: 0] += 1 }

        func hullTop(row k: Int, x: Double) -> Double {
            let r = rows[k]
            let s = min(r.xs.count - 1, max(0, Int(((x - r.x0) / step).rounded())))
            return r.y - r.up[s]
        }
        func hullBottom(row k: Int, x: Double) -> Double {
            let r = rows[k]
            let s = min(r.xs.count - 1, max(0, Int(((x - r.x0) / step).rounded())))
            return r.y + r.down[s]
        }

        // Month markers along the path.
        let monthFmt = DateFormatter()
        monthFmt.calendar = cal
        monthFmt.timeZone = cal.timeZone
        monthFmt.locale = InlyLanguage.uiIsEnglish ? Locale(identifier: "en_US_POSIX") : InlyLanguage.displayLocale
        var months: [SwarmMonth] = []
        var m = cal.date(from: cal.dateComponents([.year, .month], from: day0)) ?? day0
        var firstMonth = true
        while m < dayEnd {
            let at = max(m, day0)
            let p = position(at)
            let isJan = cal.component(.month, from: m) == 1
            if InlyLanguage.uiIsEnglish {
                monthFmt.dateFormat = firstMonth || isJan ? "MMM yyyy" : "MMM"
            } else {
                monthFmt.setLocalizedDateFormatFromTemplate(firstMonth || isJan ? "LLLyyyy" : "LLL")
            }
            months.append(SwarmMonth(label: monthFmt.string(from: m).uppercased(), x: min(max(p.x, 30), width - 30), y: hullTop(row: p.row, x: p.x) - 9))
            firstMonth = false
            m = cal.date(byAdding: .month, value: 1, to: m) ?? dayEnd
        }
        out.months = months

        // Callouts.
        let dayFmt = InlyLanguage.dateFormatter(english: "MMM d", englishLocale: Locale(identifier: "en_US_POSIX"),
                                                template: "MMMd", calendar: cal, timeZone: cal.timeZone)
        var picks: [(String, String, SwarmDot)] = []
        if let f = dots.first { picks.append(("First session", dayFmt.string(from: f.start), f)) }
        if let bb = dots.first(where: { $0.house == .bloodbook }), bb.id != dots.first?.id {
            picks.append(("Started using Bloodbook", dayFmt.string(from: bb.start), bb))
        }
        if let calm = dots.first(where: { $0.house == .calm }), calm.id != dots.first?.id, dots.count > 3 {
            picks.append(("First Calm", dayFmt.string(from: calm.start), calm))
        }
        if let longest = dots.filter({ $0.house == .inlySI }).max(by: { ($0.messages, $1.start) < ($1.messages, $0.start) }), longest.messages > 1,
           !picks.contains(where: { $0.2.id == longest.id }) {
            picks.append(("Longest: \(longest.messages) messages", dayFmt.string(from: longest.start), longest))
        }
        var callouts: [SwarmCallout] = []
        var boxes: [(x: Double, y: Double, w: Double, h: Double)] = months.map { ($0.x - 34, $0.y - 7, 68, 14) }
        func clear(_ b: (x: Double, y: Double, w: Double, h: Double)) -> Bool {
            !boxes.contains { o in b.x < o.x + o.w + 6 && o.x < b.x + b.w + 6 && b.y < o.y + o.h + 2 && o.y < b.y + b.h + 2 }
        }
        for (i, pick) in picks.enumerated() {
            let d = pick.2
            let w = Double(max(pick.0.count, pick.1.count)) * 6.8 + 8
            let textX = min(max(12, d.x - 6), width - w - 8)
            var placedOne = false
            for above in (i % 2 == 0 ? [true, false] : [false, true]) {
                let textY = above ? hullTop(row: d.row, x: d.x) - 52 : hullBottom(row: d.row, x: d.x) + 14
                let box = (x: textX, y: textY, w: w, h: 32.0)
                guard clear(box) else { continue }
                boxes.append(box)
                callouts.append(SwarmCallout(title: pick.0, value: pick.1, dotX: d.x, dotY: d.y, dotR: d.r,
                                             textX: textX, textY: textY, above: above))
                placedOne = true
                break
            }
            _ = placedOne
        }
        out.callouts = callouts

        // Footer data. Share of sessions per month (counts, 0-100%).
        var byMonth: [Date: [SwarmHouse: Int]] = [:]
        for d in dots {
            let key = cal.date(from: cal.dateComponents([.year, .month], from: d.start)) ?? d.start
            byMonth[key, default: [:]][d.house, default: 0] += 1
        }
        for (month, counts) in byMonth.sorted(by: { $0.key < $1.key }) {
            let total = Double(counts.values.reduce(0, +))
            for house in SwarmHouse.allCases {
                if let c = counts[house], c > 0 {
                    out.share.append(SwarmShare(month: month, house: house, percent: Double(c) / total * 100))
                }
            }
        }
        // Messages to Inly SI per day, with that month's daily average.
        var perDay: [Date: Int] = [:]
        for d in dots where d.house == .inlySI { perDay[cal.startOfDay(for: d.start), default: 0] += d.messages }
        var dayCursor = day0
        var days: [Date] = []
        while dayCursor < dayEnd {
            days.append(dayCursor)
            dayCursor = cal.date(byAdding: .day, value: 1, to: dayCursor) ?? dayEnd
        }
        var monthTotals: [Date: (Int, Int)] = [:]
        for day in days {
            let key = cal.date(from: cal.dateComponents([.year, .month], from: day)) ?? day
            let cur = monthTotals[key] ?? (0, 0)
            monthTotals[key] = (cur.0 + (perDay[day] ?? 0), cur.1 + 1)
        }
        out.daily = days.map { day in
            let key = cal.date(from: cal.dateComponents([.year, .month], from: day)) ?? day
            let t = monthTotals[key] ?? (0, 1)
            return SwarmDaily(day: day, messages: perDay[day] ?? 0, monthAverage: Double(t.0) / Double(max(1, t.1)))
        }

        let bottom = (rows.last.map { $0.y + ($0.down.max() ?? 0) } ?? 0)
        let calloutBottom = callouts.map { $0.textY + 30 }.max() ?? 0
        out.height = max(bottom, calloutBottom) + 40
        // Shift everything down if a callout sits above the canvas top.
        let topMost = min(callouts.map { $0.textY }.min() ?? 0, months.map { $0.y - 10 }.min() ?? 0)
        if topMost < 8 {
            let dy = 8 - topMost
            out = shifted(out, dy: dy)
        }
        return out
    }

    private static func shifted(_ s: SessionSwarm, dy: Double) -> SessionSwarm {
        var o = s
        o.dots = s.dots.map { var d = $0; d.y += dy; return d }
        o.rows = s.rows.map { var r = $0; r.y += dy; return r }
        o.turns = s.turns.map { var t = $0; t.y0 += dy; t.y1 += dy; return t }
        o.months = s.months.map { var m = $0; m.y += dy; return m }
        o.callouts = s.callouts.map { var c = $0; c.dotY += dy; c.textY += dy; return c }
        o.height += dy
        return o
    }

    /// Beeswarm: each circle keeps its time x and takes the offset nearest the path that touches
    /// no circle already placed in its row. Bigger sessions are placed first, closest to the path.
    static func pack(positions: [(row: Int, x: Double)], radii: [Double], rows: Int, pad: Double) -> [[(i: Int, x: Double, y: Double, r: Double)]] {
        var out = [[(i: Int, x: Double, y: Double, r: Double)]](repeating: [], count: rows)
        let order = radii.indices.sorted { radii[$0] != radii[$1] ? radii[$0] > radii[$1] : $0 < $1 }
        let maxR = radii.max() ?? 1
        let bucketW = max(4, 2 * maxR + pad)
        var buckets = [[Int: [Int]]](repeating: [:], count: rows)
        for i in order {
            let row = positions[i].row, x = positions[i].x, r = radii[i]
            let bk = Int((x / bucketW).rounded(.down))
            var near: [(x: Double, y: Double, r: Double)] = []
            for b in (bk - 1)...(bk + 1) {
                for j in buckets[row][b] ?? [] {
                    let p = out[row][j]
                    if abs(p.x - x) < p.r + r + pad { near.append((p.x, p.y, p.r)) }
                }
            }
            var candidates: [Double] = [0]
            for p in near {
                let dd = p.r + r + pad
                let dx = p.x - x
                let h = (dd * dd - dx * dx).squareRoot()
                candidates.append(p.y + h)
                candidates.append(p.y - h)
            }
            // Nearest the path first; ties alternate sides so the swarm grows evenly.
            candidates.sort { abs($0) != abs($1) ? abs($0) < abs($1) : (i % 2 == 0 ? $0 < $1 : $0 > $1) }
            var chosen = candidates.last ?? 0
            for c in candidates {
                var ok = true
                for p in near {
                    let dx = p.x - x, dy = p.y - c
                    if dx * dx + dy * dy < (p.r + r + pad - 0.001) * (p.r + r + pad - 0.001) { ok = false; break }
                }
                if ok { chosen = c; break }
            }
            out[row].append((i, x, chosen, r))
            buckets[row][bk, default: []].append(out[row].count - 1)
        }
        return out
    }

    static func dilate(_ v: [Double], _ k: Int) -> [Double] {
        guard !v.isEmpty else { return v }
        return v.indices.map { i in v[max(0, i - k)...min(v.count - 1, i + k)].max() ?? 0 }
    }

    static func smooth(_ v: [Double], _ k: Int) -> [Double] {
        guard !v.isEmpty else { return v }
        let w = (-k...k).map { exp(-Double($0 * $0) / Double(2 * max(1, k * k / 2))) }
        return v.indices.map { i in
            var s = 0.0, ws = 0.0
            for (o, wt) in zip(-k...k, w) {
                let j = i + o
                guard j >= 0, j < v.count else { continue }
                s += v[j] * wt; ws += wt
            }
            return ws > 0 ? s / ws : v[i]
        }
    }
}

#if DEBUG || INLY_EVAL
/// Debug-only seeded sessions for screenshots and tests. In memory only; never written,
/// never mixed with real data, and not compiled into Release builds.
nonisolated enum SessionSwarmDemo {
    struct RNG {
        var s: UInt64
        mutating func next() -> Double {
            s &+= 0x9E37_79B9_7F4A_7C15
            var z = s
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
    }

    static func sparse(now: Date, calendar: Calendar = .current) -> [SwarmInput] {
        let cal = calendar
        let today = cal.startOfDay(for: now)
        func at(_ daysAgo: Int, _ hour: Int) -> Date { (cal.date(byAdding: .day, value: -daysAgo, to: today) ?? today).addingTimeInterval(Double(hour) * 3600) }
        return [
            SwarmInput(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, house: .inlySI, start: at(3, 9), duration: 600, size: 6, messages: 6),
            SwarmInput(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, house: .bloodbook, start: at(2, 22), duration: 9 * 60, size: 9, messages: 0),
            SwarmInput(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, house: .inlySI, start: at(0, 8), duration: 900, size: 14, messages: 14),
        ]
    }

    /// About `count` sessions over `months` months, bursty like real use.
    static func dense(count: Int = 1_200, months: Int = 9, now: Date, seed: UInt64 = 271, calendar: Calendar = .current) -> [SwarmInput] {
        var rng = RNG(s: seed)
        let span = Double(months) * 30.4 * 86_400
        let start = now.addingTimeInterval(-span)
        var out: [SwarmInput] = []
        // Bursts: a few busy weeks, quieter gaps.
        let bursts = (0..<14).map { _ in (center: rng.next(), width: 0.01 + rng.next() * 0.04, weight: 0.4 + rng.next()) }
        var i = 0
        while out.count < count {
            i += 1
            var t: Double
            if rng.next() < 0.8, let b = bursts.randomElementSeeded(&rng) {
                t = b.center + (rng.next() - 0.5) * b.width * 2
            } else {
                t = rng.next()
            }
            t = min(0.999, max(0, t))
            let roll = rng.next()
            let house: SwarmHouse = t < 0.25 ? (roll < 0.9 ? .inlySI : .calm) : (roll < 0.72 ? .inlySI : roll < 0.86 ? .bloodbook : roll < 0.95 ? .calm : roll < 0.98 ? .journal : .futureSelf)
            let msgs = house == .inlySI ? Int(1 + pow(rng.next(), 2.4) * 60) : 0
            let minutes = house == .bloodbook || house == .calm ? 2 + rng.next() * 20 : 2
            let id = UUID(uuidString: String(format: "DE000000-0000-0000-0000-%012d", i)) ?? UUID()
            out.append(SwarmInput(id: id, house: house, start: start.addingTimeInterval(t * span), duration: minutes * 60,
                                  size: house == .inlySI ? Double(msgs) : minutes, messages: msgs))
        }
        return out.sorted { $0.start < $1.start }
    }
}

private extension Array {
    nonisolated func randomElementSeeded(_ rng: inout SessionSwarmDemo.RNG) -> Element? {
        isEmpty ? nil : self[Swift.min(count - 1, Int(rng.next() * Double(count)))]
    }
}
#endif
