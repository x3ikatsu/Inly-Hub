// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// Everyday practical answers for Inly SI, worked out on this iPhone with plain math.
// Leave-by and commute times, clock math, dates, time zones, unit conversions, percents.
// Used first by Basic mode (RuleCompanion), where there is no language model to ask.
// No network, no model, no health claims. Returns nil when it isn't sure.

import Foundation

nonisolated enum CompanionPractical {
    /// A direct answer, or nil if the message isn't a practical question this can answer.
    static func answer(_ raw: String, now: Date = Date(), timeZone: TimeZone = .current) -> String? {
        let t = prep(raw)
        guard !t.isEmpty, t.count < 400 else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let ctx = Ctx(text: t, now: now, cal: cal, zone: timeZone)
        let solvers: [(Ctx) -> String?] = [reminder, leaveBy, eventEnd, between, until, zones, fromNow, dates, clockNow, units, percent, arithmetic]
        for solve in solvers {
            if let line = solve(ctx) { return line }
        }
        return nil
    }

    static func matches(_ raw: String) -> Bool {
        answer(raw, now: Date(timeIntervalSince1970: 1_794_920_400), timeZone: TimeZone(identifier: "America/New_York") ?? .current) != nil
    }

    // MARK: - Context and parsing

    struct Ctx {
        var text: String
        var now: Date
        var cal: Calendar
        var zone: TimeZone
        var nowMinutes: Int {
            let c = cal.dateComponents([.hour, .minute], from: now)
            return (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
    }

    /// Clock time in minutes after midnight, and whether am/pm was said.
    struct Clock { var minutes: Int; var explicit: Bool; var range: Range<String.Index> }

    static func prep(_ raw: String) -> String {
        var s = raw.lowercased()
        for (a, b) in [("’", "'"), ("a.m.", "am"), ("p.m.", "pm"), ("o'clock", ""), ("\n", " "), ("?", " "), ("!", " "), (",", " ")] {
            s = s.replacingOccurrences(of: a, with: b)
        }
        while s.contains("  ") { s = s.replacingOccurrences(of: "  ", with: " ") }
        return s.trimmingCharacters(in: .whitespaces)
    }

    static func has(_ t: String, _ cues: [String]) -> Bool { cues.contains(where: { t.contains($0) }) }

    static func regex(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: [])
    }

    static func groups(_ pattern: String, in t: String) -> [[String?]] {
        guard let re = regex(pattern) else { return [] }
        let ns = t as NSString
        return re.matches(in: t, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { i in
                let r = m.range(at: i)
                return r.location == NSNotFound ? nil : ns.substring(with: r)
            }
        }
    }

    /// Every clock time in the text, in order. "9", "9am", "9:15 pm", "noon", "midnight".
    static func clocks(_ t: String, bareNumbersNeed prefix: Bool = true) -> [Clock] {
        var out: [Clock] = []
        let pattern = #"(?:(at|by|until|till|til|to|from|and|between|is|for|starts?|start at|@)\s+)?\b(\d{1,2})(?::(\d{2}))?\s*(am|pm|a|p)?\b"#
        guard let re = regex(pattern) else { return [] }
        let ns = t as NSString
        for m in re.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
            func g(_ i: Int) -> String? { let r = m.range(at: i); return r.location == NSNotFound ? nil : ns.substring(with: r) }
            guard let hs = g(2), var h = Int(hs) else { continue }
            let mm = g(3).flatMap(Int.init)
            let mer = g(4)
            let lead = g(1)
            // Bare numbers ("20 min", "5 km") are not clocks unless introduced like "at 9".
            if mm == nil && mer == nil && (prefix && lead == nil) { continue }
            if mm == nil && mer == nil, let r = Range(m.range, in: t) {
                let after = t[r.upperBound...].trimmingCharacters(in: .whitespaces)
                let unitWords = ["min", "hour", "hr", "h ", "day", "week", "km", "mile", "mi ", "kg", "lb", "%", "percent", "x ", "times", "people", "minutes"]
                if unitWords.contains(where: { after.hasPrefix($0) }) || after == "h" || after == "mi" { continue }
            }
            guard h <= 24, (mm ?? 0) < 60 else { continue }
            var explicit = false
            if let mer {
                explicit = true
                if h > 12 || h == 0 { continue }
                if mer.hasPrefix("p"), h != 12 { h += 12 }
                if mer.hasPrefix("a"), h == 12 { h = 0 }
            } else if h > 12 {
                explicit = true
            }
            guard let r = Range(m.range(at: 2), in: t) else { continue }
            out.append(Clock(minutes: (h % 24) * 60 + (mm ?? 0), explicit: explicit, range: r))
        }
        for (word, value) in [("noon", 12 * 60), ("midnight", 0)] {
            if let r = t.range(of: word) { out.append(Clock(minutes: value, explicit: true, range: r)) }
        }
        return out.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// Without am/pm, pick the next time this clock comes up (work at 9 means 9 in the morning).
    static func resolve(_ c: Clock, after base: Int? = nil) -> Int {
        if c.explicit { return c.minutes }
        let h = c.minutes / 60
        let m = c.minutes % 60
        if let base {
            let am = (h % 12) * 60 + m
            let pm = am + 12 * 60
            if am >= base - 30 { return am }
            if pm >= base - 30 { return pm }
            return am
        }
        if h == 12 { return c.minutes }
        if h >= 1 && h <= 6 { return (h + 12) * 60 + m }
        return c.minutes
    }

    /// Total minutes for every duration in the text ("20 min", "1 hour 15 minutes", "half an hour").
    static func duration(_ t: String) -> Int? {
        var total = 0.0
        var found = false
        for g in groups(#"(\d+(?:\.\d+)?)\s*-?\s*(minutes|minute|mins|min|m|hours|hour|hrs|hr|h)\b"#, in: t) {
            guard let n = g[1].flatMap(Double.init), let u = g[2] else { continue }
            total += u.hasPrefix("h") ? n * 60 : n
            found = true
        }
        let words: [(String, Double)] = [
            ("an hour and a half", 90), ("hour and a half", 90), ("half an hour", 30), ("half hour", 30),
            ("quarter of an hour", 15), ("quarter hour", 15), ("an hour", 60), ("a hour", 60), ("one hour", 60),
            ("two hours", 120), ("three hours", 180),
        ]
        if !found {
            for (w, v) in words where t.contains(w) { total += v; found = true; break }
        }
        return found && total > 0 && total <= 24 * 60 ? Int(total.rounded()) : nil
    }

    static func fmt(_ minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        let h = m / 60
        let h12 = h % 12 == 0 ? 12 : h % 12
        return String(format: "%d:%02d %@", h12, m % 60, h < 12 ? "AM" : "PM")
    }

    static func span(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) minute" + (m == 1 ? "" : "s") }
        let hs = "\(h) hour" + (h == 1 ? "" : "s")
        return m == 0 ? hs : hs + " \(m) minute" + (m == 1 ? "" : "s")
    }

    static func number(_ s: String) -> String {
        let r = (s as NSString).doubleValue
        return fmtNum(r)
    }

    static func fmtNum(_ v: Double) -> String {
        if abs(v - v.rounded()) < 0.005 { return String(format: "%.0f", v) }
        if abs(v) >= 100 { return String(format: "%.1f", v) }
        return String(format: "%.2f", v).replacingOccurrences(of: #"0$"#, with: "", options: .regularExpression)
    }

    // MARK: - Solvers

    /// "remind me to call mom at 5": honest, with the time worked out.
    static func reminder(_ c: Ctx) -> String? {
        guard let g = groups(#"remind me (?:to )?(.+?)(?: (at|in|by|tomorrow)\b(.*))?$"#, in: c.text).first, let what = g[1] else { return nil }
        var when = ""
        if g[2] == "in", let d = duration(g[3] ?? "") { when = " at " + fmt(c.nowMinutes + d) }
        else if let clock = clocks(c.text).last { when = " at " + fmt(resolve(clock, after: c.nowMinutes)) }
        let task = what.trimmingCharacters(in: .whitespaces)
        return "I can't set reminders from basic mode yet. Ask Siri: \"Remind me to \(task)\(when).\""
    }

    static let travelWords: [(String, String)] = [
        ("walk", "walk"), ("drive", "drive"), ("driving", "drive"), ("bike", "ride"), ("ride", "ride"), ("bus", "bus ride"),
        ("train", "train ride"), ("subway", "train ride"), ("commute", "commute"), ("trip", "trip"), ("away", "trip"),
    ]

    static func leaveBy(_ c: Ctx) -> String? {
        let t = c.text
        let asks = has(t, ["when should i", "what time should i", "when do i", "what time do i", "when to leave", "leave by",
                           "head out", "heading out", "leave the house", "need to leave", "have to leave", "should i leave", "should i go", "get going"])
        let travel = travelWords.first(where: { t.contains($0.0) })
        guard asks || travel != nil, let d = duration(t), d <= 600 else { return nil }
        guard has(t, ["leave", "head out", "heading out", "go ", "get going", "get there", "be there", "arrive", "make it"]) else { return nil }
        guard let target = clocks(t).first(where: { _ in true }) else { return nil }
        let arrive = resolve(target)
        let cushion = d >= 45 ? 15 : 10
        let latest = arrive - d
        let leave = latest - cushion
        let mode = travel?.1 ?? "trip"
        return "Leave by \(fmt(leave)). That's a \(d)-minute \(mode) with a \(cushion)-minute cushion, so \(fmt(latest)) at the latest to make \(fmt(arrive))."
    }

    /// "meeting at 2:30 for 45 minutes, when does it end"
    static func eventEnd(_ c: Ctx) -> String? {
        let t = c.text
        guard has(t, ["end", "finish", "done", "over", "out by", "get out"]), let d = duration(t), let start = clocks(t).first else { return nil }
        guard !has(t, ["leave", "head out"]) else { return nil }
        let s = resolve(start)
        return "It ends at \(fmt(s + d)). That's \(span(d)) from \(fmt(s))."
    }

    /// "how long between 2:15 and 4:40", "sleep at 11pm and wake at 6:30, how many hours"
    static func between(_ c: Ctx) -> String? {
        let t = c.text
        guard has(t, ["how long", "how many hours", "how many minutes", "how much time", "hours of sleep", "how much sleep"]) else { return nil }
        let cs = clocks(t)
        guard cs.count >= 2 else { return nil }
        let a = resolve(cs[0])
        var b = resolve(cs[1], after: cs[0].explicit || has(t, ["sleep", "bed"]) ? nil : a)
        if has(t, ["sleep", "bed", "wake"]) && !cs[1].explicit && b >= 12 * 60 { b -= 12 * 60 }
        var diff = b - a
        if diff <= 0 { diff += 1440 }
        return "\(span(diff).prefix(1).uppercased() + span(diff).dropFirst()), from \(fmt(a)) to \(fmt(b))."
    }

    /// "how long until 5pm"
    static func until(_ c: Ctx) -> String? {
        let t = c.text
        guard has(t, ["how long until", "how long till", "how long til", "how much time until", "how much time till", "how many minutes until", "how many minutes till", "how many hours until", "how many hours till", "time left until", "time until"]) else { return nil }
        guard let clock = clocks(t, bareNumbersNeed: false).first else { return nil }
        let target = resolve(clock, after: c.nowMinutes)
        var diff = target - c.nowMinutes
        if diff <= 0 { diff += 1440 }
        return "\(span(diff).prefix(1).uppercased() + span(diff).dropFirst()) until \(fmt(target)). It's \(fmt(c.nowMinutes)) now."
    }

    static let places: [(String, String)] = [
        ("new york", "America/New_York"), ("nyc", "America/New_York"), ("eastern", "America/New_York"), ("est", "America/New_York"), ("edt", "America/New_York"), ("et", "America/New_York"),
        ("virginia", "America/New_York"), ("richmond", "America/New_York"), ("dc", "America/New_York"), ("miami", "America/New_York"), ("atlanta", "America/New_York"), ("boston", "America/New_York"),
        ("chicago", "America/Chicago"), ("central", "America/Chicago"), ("cst", "America/Chicago"), ("cdt", "America/Chicago"), ("texas", "America/Chicago"), ("dallas", "America/Chicago"), ("houston", "America/Chicago"),
        ("denver", "America/Denver"), ("mountain", "America/Denver"), ("mst", "America/Denver"), ("mdt", "America/Denver"), ("phoenix", "America/Phoenix"),
        ("los angeles", "America/Los_Angeles"), ("la", "America/Los_Angeles"), ("california", "America/Los_Angeles"), ("san francisco", "America/Los_Angeles"), ("seattle", "America/Los_Angeles"),
        ("pacific", "America/Los_Angeles"), ("pst", "America/Los_Angeles"), ("pdt", "America/Los_Angeles"), ("pt", "America/Los_Angeles"),
        ("hawaii", "Pacific/Honolulu"), ("honolulu", "Pacific/Honolulu"), ("alaska", "America/Anchorage"),
        ("london", "Europe/London"), ("uk", "Europe/London"), ("gmt", "Europe/London"), ("utc", "UTC"), ("dublin", "Europe/Dublin"),
        ("paris", "Europe/Paris"), ("france", "Europe/Paris"), ("berlin", "Europe/Berlin"), ("germany", "Europe/Berlin"), ("madrid", "Europe/Madrid"), ("rome", "Europe/Rome"), ("amsterdam", "Europe/Amsterdam"),
        ("lagos", "Africa/Lagos"), ("nigeria", "Africa/Lagos"), ("cairo", "Africa/Cairo"), ("johannesburg", "Africa/Johannesburg"), ("nairobi", "Africa/Nairobi"),
        ("dubai", "Asia/Dubai"), ("india", "Asia/Kolkata"), ("mumbai", "Asia/Kolkata"), ("delhi", "Asia/Kolkata"),
        ("tokyo", "Asia/Tokyo"), ("japan", "Asia/Tokyo"), ("seoul", "Asia/Seoul"), ("korea", "Asia/Seoul"), ("beijing", "Asia/Shanghai"), ("shanghai", "Asia/Shanghai"), ("china", "Asia/Shanghai"),
        ("hong kong", "Asia/Hong_Kong"), ("singapore", "Asia/Singapore"), ("manila", "Asia/Manila"),
        ("sydney", "Australia/Sydney"), ("melbourne", "Australia/Melbourne"), ("auckland", "Pacific/Auckland"),
        ("toronto", "America/Toronto"), ("vancouver", "America/Vancouver"), ("mexico city", "America/Mexico_City"), ("sao paulo", "America/Sao_Paulo"),
    ]

    static func placesIn(_ t: String) -> [(name: String, zone: TimeZone, at: String.Index)] {
        var out: [(String, TimeZone, String.Index)] = []
        for (name, id) in places {
            guard let re = regex("\\b" + NSRegularExpression.escapedPattern(for: name) + "\\b"), let zone = TimeZone(identifier: id) else { continue }
            let ns = t as NSString
            for m in re.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
                guard let r = Range(m.range, in: t) else { continue }
                if out.contains(where: { $0.2 == r.lowerBound }) { continue }
                // A shorter name inside a longer one ("la" in "los angeles" never matches thanks to \b).
                out.append((name, zone, r.lowerBound))
            }
        }
        return out.sorted { $0.2 < $1.2 }
    }

    static func displayName(_ name: String) -> String {
        let upper = ["nyc", "est", "edt", "et", "cst", "cdt", "mst", "mdt", "pst", "pdt", "pt", "uk", "gmt", "utc", "dc", "la"]
        if upper.contains(name) { return name.uppercased() }
        if ["eastern", "central", "mountain", "pacific"].contains(name) { return name.capitalized + " time" }
        return name.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    static func zones(_ c: Ctx) -> String? {
        let t = c.text
        guard has(t, ["time", " in ", " to ", "convert", "what's", "whats"]) else { return nil }
        let ps = placesIn(t)
        guard !ps.isEmpty else { return nil }
        // Avoid "et" or "la" false hits in plain sentences: need a time word or a clock.
        let cs = clocks(t)
        guard has(t, ["time", "o'clock", "convert"]) || !cs.isEmpty else { return nil }
        if let clock = cs.first, ps.count >= 2 || (ps.count == 1 && clock.range.lowerBound < ps[0].at) {
            let fromZone = ps.count >= 2 ? ps[0].zone : c.zone
            let fromName = ps.count >= 2 ? displayName(ps[0].name) : "your time"
            let to = ps.count >= 2 ? ps[1] : ps[0]
            let mins = resolve(clock)
            var dc = c.cal.dateComponents(in: fromZone, from: c.now)
            dc.hour = mins / 60; dc.minute = mins % 60; dc.second = 0
            var fromCal = c.cal; fromCal.timeZone = fromZone
            guard let date = fromCal.date(from: DateComponents(year: dc.year, month: dc.month, day: dc.day, hour: dc.hour, minute: dc.minute)) else { return nil }
            var toCal = c.cal; toCal.timeZone = to.zone
            let tc = toCal.dateComponents([.hour, .minute, .day], from: date)
            let fc = fromCal.dateComponents([.day], from: date)
            let dayNote = tc.day != fc.day ? ((tc.day ?? 0) > (fc.day ?? 0) || (tc.day == 1 && (fc.day ?? 0) > 27) ? ", the next day" : ", the day before") : ""
            return "\(fmt(mins)) \(fromName) is \(fmt((tc.hour ?? 0) * 60 + (tc.minute ?? 0))) in \(displayName(to.name))\(dayNote)."
        }
        guard has(t, ["what time", "time is it", "time in", "time there", "current time"]) else { return nil }
        let to = ps.last!
        var toCal = c.cal; toCal.timeZone = to.zone
        let tc = toCal.dateComponents([.hour, .minute, .weekday], from: c.now)
        let mine = c.cal.dateComponents([.weekday], from: c.now)
        let day = tc.weekday != mine.weekday ? " " + (toCal.weekdaySymbols[(tc.weekday ?? 1) - 1]) : ""
        return "It's \(fmt((tc.hour ?? 0) * 60 + (tc.minute ?? 0)))\(day) in \(displayName(to.name)). It's \(fmt(c.nowMinutes)) where you are."
    }

    /// "what time will it be in 45 minutes", "2 hours from now"
    static func fromNow(_ c: Ctx) -> String? {
        let t = c.text
        guard has(t, ["from now", "what time will it be", "what time is it in", "time in", "later", "in "]) else { return nil }
        guard has(t, ["from now", "what time will it be", "what time is it in", "what time is", "time will it"]) else { return nil }
        guard let d = duration(t) else { return nil }
        return "It'll be \(fmt(c.nowMinutes + d)) in \(span(d)). It's \(fmt(c.nowMinutes)) now."
    }

    static func dates(_ c: Ctx) -> String? {
        let t = c.text
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = c.zone
        df.dateFormat = "EEEE, MMMM d"
        let today = c.cal.startOfDay(for: c.now)
        // "in 10 days", "2 weeks from today"
        if let g = groups(#"(\d+)\s*(days?|weeks?)\s*(from today|from now|later)|in (\d+)\s*(days?|weeks?)"#, in: t).first,
           has(t, ["date", "day", "what"]) {
            let n = Int(g[1] ?? g[4] ?? "") ?? 0
            let unit = g[2] ?? g[5] ?? "days"
            let days = unit.hasPrefix("week") ? n * 7 : n
            guard n > 0, n < 2000, let d = c.cal.date(byAdding: .day, value: days, to: today) else { return nil }
            return "\(n) \(unit) from today is \(df.string(from: d))."
        }
        if has(t, ["what's the date", "whats the date", "what is the date", "today's date", "todays date", "what day is it", "what day is today", "what's today", "whats today", "what is today"]) {
            return "Today is \(df.string(from: c.now))."
        }
        if has(t, ["what's tomorrow", "whats tomorrow", "what day is tomorrow", "tomorrow's date", "date tomorrow"]) {
            return "Tomorrow is \(df.string(from: c.cal.date(byAdding: .day, value: 1, to: today) ?? today))."
        }
        guard let target = namedDate(t, c: c) else { return nil }
        let year = c.cal.component(.year, from: today)
        var when = target
        if when < today, let next = c.cal.date(byAdding: .year, value: 1, to: when) { when = next }
        let days = c.cal.dateComponents([.day], from: today, to: when).day ?? 0
        var full = df
        full = DateFormatter(); full.locale = df.locale; full.timeZone = c.zone
        full.dateFormat = c.cal.component(.year, from: when) == year ? "EEEE, MMMM d" : "EEEE, MMMM d, yyyy"
        if has(t, ["how many days", "how long until", "how long till", "days until", "days till", "days left"]) {
            if days == 0 { return "That's today, \(full.string(from: when))." }
            return "\(days) day" + (days == 1 ? "" : "s") + " until \(full.string(from: when))."
        }
        if has(t, ["what day", "which day", "day of the week", "fall on", "falls on", "land on"]) {
            return "\(full.string(from: when).components(separatedBy: ",").dropFirst().joined(separator: ",").trimmingCharacters(in: .whitespaces)) is a \(full.string(from: when).components(separatedBy: ",")[0])."
        }
        return nil
    }

    static func namedDate(_ t: String, c: Ctx) -> Date? {
        let year = c.cal.component(.year, from: c.now)
        let named: [(String, Int, Int)] = [("christmas eve", 12, 24), ("christmas", 12, 25), ("new year's eve", 12, 31), ("new years eve", 12, 31),
                                           ("new year", 1, 1), ("valentine", 2, 14), ("halloween", 10, 31), ("fourth of july", 7, 4), ("july 4th", 7, 4), ("juneteenth", 6, 19)]
        for (word, m, d) in named where t.contains(word) {
            return c.cal.date(from: DateComponents(year: year, month: m, day: d))
        }
        if t.contains("thanksgiving") {
            var dc = DateComponents(year: year, month: 11, weekday: 5, weekdayOrdinal: 4)
            if let d = c.cal.date(from: dc), d >= c.cal.startOfDay(for: c.now) { return d }
            dc.year = year + 1
            return c.cal.date(from: dc)
        }
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        if let g = groups(#"\b(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*\.?\s+(\d{1,2})(?:st|nd|rd|th)?\b(?:\s+(\d{4}))?"#, in: t).first,
           let mon = g[1], let day = g[2].flatMap(Int.init), let m = months.firstIndex(of: String(mon.prefix(3))) {
            let y = g[3].flatMap(Int.init) ?? year
            return c.cal.date(from: DateComponents(year: y, month: m + 1, day: day))
        }
        if let g = groups(#"\b(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?\b"#, in: t).first, has(t, ["day", "until", "till"]),
           let m = g[1].flatMap(Int.init), let d = g[2].flatMap(Int.init), (1...12).contains(m), (1...31).contains(d) {
            var y = g[3].flatMap(Int.init) ?? year
            if y < 100 { y += 2000 }
            return c.cal.date(from: DateComponents(year: y, month: m, day: d))
        }
        return nil
    }

    static func clockNow(_ c: Ctx) -> String? {
        let t = c.text
        guard has(t, ["what time is it", "what's the time", "whats the time", "what is the time", "time is it", "current time", "tell me the time"]) else { return nil }
        return "It's \(fmt(c.nowMinutes))."
    }

    // Units: (names, category, factor to base).
    static let unitTable: [([String], String, Double)] = [
        (["km", "kms", "kilometer", "kilometers", "kilometre", "kilometres", "k"], "len", 1000),
        (["mile", "miles", "mi"], "len", 1609.344),
        (["m", "meter", "meters", "metre", "metres"], "len", 1),
        (["cm", "centimeter", "centimeters"], "len", 0.01),
        (["mm", "millimeter", "millimeters"], "len", 0.001),
        (["ft", "foot", "feet"], "len", 0.3048),
        (["in", "inch", "inches"], "len", 0.0254),
        (["yd", "yard", "yards"], "len", 0.9144),
        (["kg", "kgs", "kilo", "kilos", "kilogram", "kilograms"], "mass", 1000),
        (["g", "gram", "grams"], "mass", 1),
        (["lb", "lbs", "pound", "pounds"], "mass", 453.59237),
        (["oz", "ounce", "ounces"], "mass", 28.349523125),
        (["l", "liter", "liters", "litre", "litres"], "vol", 1000),
        (["ml", "milliliter", "milliliters"], "vol", 1),
        (["gallon", "gallons", "gal"], "vol", 3785.411784),
        (["cup", "cups"], "vol", 236.5882365),
        (["fl oz", "fluid ounce", "fluid ounces"], "vol", 29.5735295625),
        (["tbsp", "tablespoon", "tablespoons"], "vol", 14.78676478125),
        (["tsp", "teaspoon", "teaspoons"], "vol", 4.92892159375),
        (["mph"], "speed", 0.44704), (["kph", "km/h", "kmh"], "speed", 1 / 3.6),
        (["f", "fahrenheit", "°f", "degrees f", "degrees fahrenheit"], "temp", 0),
        (["c", "celsius", "°c", "degrees c", "degrees celsius", "centigrade"], "temp", 0),
    ]

    static func unit(_ word: String) -> (String, String, Double)? {
        let w = word.trimmingCharacters(in: .whitespaces)
        for (names, cat, f) in unitTable where names.contains(w) { return (names[0], cat, f) }
        return nil
    }

    static func unitLabel(_ key: String, _ v: Double) -> String {
        let labels: [String: (String, String)] = [
            "km": ("kilometer", "kilometers"), "mile": ("mile", "miles"), "m": ("meter", "meters"), "cm": ("centimeter", "centimeters"),
            "mm": ("millimeter", "millimeters"), "ft": ("foot", "feet"), "in": ("inch", "inches"), "yd": ("yard", "yards"),
            "kg": ("kilogram", "kilograms"), "g": ("gram", "grams"), "lb": ("pound", "pounds"), "oz": ("ounce", "ounces"),
            "l": ("liter", "liters"), "ml": ("milliliter", "milliliters"), "gallon": ("gallon", "gallons"), "cup": ("cup", "cups"),
            "fl oz": ("fluid ounce", "fluid ounces"), "tbsp": ("tablespoon", "tablespoons"), "tsp": ("teaspoon", "teaspoons"),
            "mph": ("mph", "mph"), "kph": ("km/h", "km/h"), "f": ("°F", "°F"), "c": ("°C", "°C"),
        ]
        let l = labels[key] ?? (key, key)
        return abs(v - 1) < 0.0001 ? l.0 : l.1
    }

    static func units(_ c: Ctx) -> String? {
        let t = c.text.replacingOccurrences(of: "degrees ", with: "").replacingOccurrences(of: "°", with: "")
        let u = #"(fl oz|fluid ounces?|km/h|[a-z]+)"#
        var value: Double?
        var fromW: String?
        var toW: String?
        if let g = groups(#"(-?\d+(?:\.\d+)?)\s*"# + u + #"\s+(?:to|in|into|as|is how many|equals how many|=)\s+"# + u, in: t).first {
            value = g[1].flatMap(Double.init); fromW = g[2]; toW = g[3]
        } else if let g = groups(#"how many\s+"# + u + #"\s+(?:is|are|in|make|=)\s+(?:a |an )?(-?\d+(?:\.\d+)?)\s*"# + u, in: t).first {
            toW = g[1]; value = g[2].flatMap(Double.init); fromW = g[3]
        }
        guard let v = value, let fw = fromW, let tw = toW, let a = unit(fw), let b = unit(tw), a.1 == b.1, a.0 != b.0 else { return nil }
        let result: Double
        if a.1 == "temp" {
            result = a.0 == "f" ? (v - 32) * 5 / 9 : v * 9 / 5 + 32
        } else {
            result = v * a.2 / b.2
        }
        let gap = a.1 == "temp" ? "" : " "
        return "\(fmtNum(v))\(gap)\(unitLabel(a.0, v)) is about \(fmtNum(result))\(gap)\(unitLabel(b.0, result))."
    }

    static func percent(_ c: Ctx) -> String? {
        let t = c.text.replacingOccurrences(of: "$", with: "")
        if let g = groups(#"(\d+(?:\.\d+)?)\s*(?:%|percent)\s*(?:tip\s*)?(?:of|on)\s*(?:a\s*)?(\d+(?:\.\d+)?)"#, in: t).first,
           let p = g[1].flatMap(Double.init), let base = g[2].flatMap(Double.init) {
            let part = base * p / 100
            if t.contains("tip") {
                return "\(article(p)) \(fmtNum(p))% tip on \(money(base)) is \(money(part)), so \(money(base + part)) in total."
            }
            return "\(fmtNum(p))% of \(fmtNum(base)) is \(fmtNum(part))."
        }
        if let g = groups(#"tip\s*(?:on|for)\s*(?:a\s*)?(\d+(?:\.\d+)?)(?:\s*(?:bill|check))?\s*(?:at)?\s*(\d+(?:\.\d+)?)?\s*(?:%|percent)?"#, in: t).first,
           let base = g[1].flatMap(Double.init) {
            let p = g[2].flatMap(Double.init) ?? 20
            let part = base * p / 100
            return "\(article(p)) \(fmtNum(p))% tip on \(money(base)) is \(money(part)), so \(money(base + part)) in total."
        }
        return nil
    }

    static func article(_ p: Double) -> String {
        let n = fmtNum(p)
        return n.hasPrefix("8") || n == "11" || n == "18" || n.hasPrefix("18.") || n.hasPrefix("11.") ? "An" : "A"
    }

    static func money(_ v: Double) -> String { String(format: "$%.2f", v) }

    static func arithmetic(_ c: Ctx) -> String? {
        let t = c.text
        guard let g = groups(#"(?:what's|whats|what is|calculate|how much is)\s*(-?\d+(?:\.\d+)?)\s*(\+|plus|-|minus|x|\*|times|multiplied by|/|divided by|over)\s*(-?\d+(?:\.\d+)?)\s*$"#, in: t).first,
              let a = g[1].flatMap(Double.init), let op = g[2], let b = g[3].flatMap(Double.init) else { return nil }
        let r: Double
        switch op {
        case "+", "plus": r = a + b
        case "-", "minus": r = a - b
        case "x", "*", "times", "multiplied by": r = a * b
        default:
            guard b != 0 else { return "You can't divide by zero." }
            r = a / b
        }
        return "\(fmtNum(r))."
    }
}
