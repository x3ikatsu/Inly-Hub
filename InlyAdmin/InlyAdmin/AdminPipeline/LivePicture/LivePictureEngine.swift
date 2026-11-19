// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// pub-inlysi-live-picture: turning moments into plain observations, each with sources and a confidence.
// Basic mode: these rules alone. With the bundled model (or Apple Intelligence) the summary line is phrased
// by the model and screened by the same post-generation screen as Inly SI replies; the observations
// themselves always come from these rules, so the numbers are never made up.
// No medical claims or diagnoses: observations only, compared with Ry's own recent usual.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation

enum LPFocus: Codable, Hashable, Sendable {
    case none, sleep, stress, goal(String)

    var label: String {
        switch self {
        case .none: return "Everything"
        case .sleep: return "Sleep"
        case .stress: return "Tension signs"
        case .goal(let g): return g.isEmpty ? "A goal" : g
        }
    }

    var goalText: String? { if case .goal(let g) = self { return g } else { return nil } }

    static let key = "inly.livePicture.focus"
    static var saved: LPFocus {
        get {
            guard let d = UserDefaults.standard.data(forKey: key), let f = try? JSONDecoder().decode(LPFocus.self, from: d) else { return .none }
            return f
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }
}

enum LPArea: String, Codable, Sendable { case sleep, heart, schedule, place, weather, chats, goal }

struct LPObservation: Identifiable, Hashable, Sendable {
    var id: String
    var area: LPArea
    var title: String
    var detail: String
    var source: SourceConfidence
    var changed: Bool
    /// Rough size of the change, for ordering.
    var weight: Double
}

enum LPEngine {
    /// The usual: median of each metric over the 14 days before `at`, excluding the same day.
    static func baseline(_ list: [LPSnapshot], before at: Date, key: (LPSnapshot) -> Double?) -> (value: Double, days: Int)? {
        let cal = Calendar.current
        let day = cal.startOfDay(for: at)
        let from = day.addingTimeInterval(-14 * 86400)
        // One value per day (the latest that day).
        var perDay: [Date: Double] = [:]
        for s in list where s.at >= from && s.at < day {
            if let v = key(s) { perDay[cal.startOfDay(for: s.at)] = v }
        }
        let vals = perDay.values.sorted()
        guard !vals.isEmpty else { return nil }
        let mid = vals.count / 2
        let med = vals.count % 2 == 0 ? (vals[mid - 1] + vals[mid]) / 2 : vals[mid]
        return (med, vals.count)
    }

    static func confidence(days: Int, agree: Int = 1) -> InlyConfidence {
        if days < 3 { return .low }
        if days < 6 { return agree > 1 ? .fair : .some }
        return agree > 1 ? .high : .fair
    }

    static func hm(_ hours: Double) -> String {
        let m = Int((hours * 60).rounded())
        return m >= 60 ? "\(m / 60) h \(m % 60) m" : "\(m) m"
    }

    static func observations(_ list: [LPSnapshot], at index: Int? = nil, focus: LPFocus) -> [LPObservation] {
        guard !list.isEmpty else { return [] }
        let i = min(index ?? list.count - 1, list.count - 1)
        let s = list[i]
        let history = Array(list.prefix(i))
        var out: [LPObservation] = []

        // Sleep
        if let v = s.sleepHours {
            let b = baseline(history, before: s.at) { $0.sleepHours }
            var detail = "From Apple Health, last night."
            var changed = false
            var weight = 0.0
            var conf = InlyConfidence.low
            if let b {
                let d = v - b.value
                changed = abs(d) >= 0.75
                weight = abs(d)
                conf = confidence(days: b.days)
                detail = abs(d) < 0.25 ? "About the same as your usual \(hm(b.value))."
                    : "About \(hm(abs(d))) \(d < 0 ? "less" : "more") than your usual \(hm(b.value)) over the last \(b.days) nights."
            } else {
                detail += " There isn't enough history yet to say what's usual for you."
            }
            out.append(LPObservation(id: "sleep", area: .sleep, title: "You slept about \(hm(v)) last night", detail: detail,
                                     source: SourceConfidence(sources: [InlySource(kind: .sleep, detail: "Asleep time recorded by your iPhone or Apple Watch, read on this iPhone.", at: s.at)],
                                                              confidence: conf, why: "Compared only with your own recent nights. It's a reading, not a judgment about your health.", changed: changed),
                                     changed: changed, weight: weight))
        }

        // Heart: HRV and resting heart rate (agreeing signs raise confidence)
        if s.hrv != nil || s.restingHeart != nil {
            let bh = baseline(history, before: s.at) { $0.hrv }
            let br = baseline(history, before: s.at) { $0.restingHeart }
            var parts: [String] = []
            var agree = 0
            var changed = false
            var weight = 0.0
            if let v = s.hrv, let bh {
                let rel = (v - bh.value) / max(bh.value, 1)
                if abs(rel) >= 0.15 { agree += 1; changed = true; weight += abs(rel) * 3 }
                parts.append("Heart-rate variability \(Int(v.rounded())) ms (your usual is about \(Int(bh.value.rounded()))).")
            } else if let v = s.hrv { parts.append("Heart-rate variability \(Int(v.rounded())) ms.") }
            if let v = s.restingHeart, let br {
                let d = v - br.value
                if abs(d) >= 4 { agree += 1; changed = true; weight += abs(d) / 4 }
                parts.append("Resting heart rate \(Int(v.rounded())) bpm (usual about \(Int(br.value.rounded()))).")
            } else if let v = s.restingHeart { parts.append("Resting heart rate \(Int(v.rounded())) bpm.") }
            let days = max(bh?.days ?? 0, br?.days ?? 0)
            let title = changed ? "Your heart readings are different from your usual" : "Your heart readings look like your usual"
            out.append(LPObservation(id: "heart", area: .heart, title: title, detail: parts.joined(separator: " "),
                                     source: SourceConfidence(sources: [InlySource(kind: .heart, detail: "Last 24 hours of heart rate, resting heart rate and heart-rate variability, read on this iPhone.", at: s.at)],
                                                              confidence: confidence(days: days, agree: max(agree, 1)),
                                                              why: "Lots of everyday things move these numbers: sleep, exercise, caffeine, illness, a busy day. Inly only notes the change.", changed: changed),
                                     changed: changed, weight: weight))
        }

        // Schedule
        if let n = s.eventsToday {
            let b = baseline(history, before: s.at) { $0.eventsToday.map(Double.init) }
            var detail = "\(n) timed event\(n == 1 ? "" : "s") on your calendar today"
            if let late = s.lateEvents, late > 0 { detail += ", \(late) running past 9 PM" }
            detail += "."
            var changed = false
            if let b { changed = Double(n) - b.value >= 3; detail += " Usually about \(Int(b.value.rounded()))." }
            out.append(LPObservation(id: "schedule", area: .schedule, title: changed ? "Today is fuller than usual" : "Your day looks like a usual one",
                                     detail: detail,
                                     source: SourceConfidence(sources: [InlySource(kind: .calendar, detail: "Counted from this iPhone's calendar. Event names aren't shown or saved here.", at: s.at)],
                                                              confidence: b == nil ? .some : .high, why: "Counts straight from your calendar.", changed: changed),
                                     changed: changed, weight: changed ? Double(n) / 3 : 0))
        }

        // Place
        if let p = s.place {
            let title = p == "out" ? "You're away from your saved places" : "You're at \(p)"
            out.append(LPObservation(id: "place", area: .place, title: title, detail: "Checked once while the app was open. Your location isn't saved.",
                                     source: SourceConfidence(sources: [InlySource(kind: .places, detail: "Matched against the places you saved in Inly, within about 200 m.", at: s.at)],
                                                              confidence: .fair, why: "Only which saved place you were near is kept, not where you were."),
                                     changed: false, weight: 0))
        }

        // Weather
        if let w = s.weather {
            let stormy = s.stormy == true
            var detail = w
            if let t = s.tempC { detail += ", \(Int(t.rounded()))°C" }
            out.append(LPObservation(id: "weather", area: .weather, title: stormy ? "There's a storm where you are" : "Weather where you are",
                                     detail: detail + ".",
                                     source: SourceConfidence(sources: [InlySource(kind: .weather, name: "Apple WeatherKit", detail: "Your rough location (about 1 km) went to Apple to get this. Opt-in.", at: s.at)],
                                                              confidence: .high, why: "Straight from Apple's weather service.", changed: stormy),
                                     changed: stormy, weight: stormy ? 0.8 : 0))
        }

        // Chats
        if let c = s.chatsToday {
            let b = baseline(history, before: s.at) { $0.chatsToday.map(Double.init) }
            let bh = baseline(history, before: s.at) { $0.heavyWords.map(Double.init) }
            let heavy = s.heavyWords ?? 0
            let heavier = heavy >= 3 && Double(heavy) > (bh?.value ?? 0) + 2
            var detail = "\(c) chat\(c == 1 ? "" : "s") with Inly SI in the last day"
            if let b { detail += " (usually about \(Int(b.value.rounded())))" }
            detail += "."
            if heavier { detail += " Your messages used more heavy words, like \u{201C}tired\u{201D} or \u{201C}overwhelmed\u{201D}, than usual." }
            let changed = heavier || (b != nil && Double(c) - (b?.value ?? 0) >= 2)
            out.append(LPObservation(id: "chats", area: .chats, title: heavier ? "Your words have been heavier today" : "How you've been talking with Inly SI",
                                     detail: detail,
                                     source: SourceConfidence(sources: [InlySource(kind: .chats, detail: "Counted from your chats on this iPhone. No chat text is shown or saved here.", at: s.at)],
                                                              confidence: confidence(days: b?.days ?? 0), why: "Word counts are a rough sign. Only you know what they mean.", changed: changed),
                                     changed: changed, weight: changed ? Double(heavy) / 3 : 0))
        }

        // Goal
        if let g = focus.goalText, !g.isEmpty {
            let n = s.goalMentions ?? 0
            let b = baseline(history, before: s.at) { $0.goalMentions.map(Double.init) }
            var srcs: [InlySource] = []
            if LPPrefs.isOn(.chats) { srcs.append(InlySource(kind: .chats, detail: "Mentions of \u{201C}\(g)\u{201D} in your chats today.")) }
            if LPPrefs.isOn(.calendar) { srcs.append(InlySource(kind: .calendar, detail: "Events with \u{201C}\(g)\u{201D} in the title today.")) }
            if srcs.isEmpty { srcs.append(InlySource(kind: .rules, detail: "Turn on chats or Calendar so Inly can watch this goal.")) }
            out.append(LPObservation(id: "goal", area: .goal, title: n == 0 ? "\u{201C}\(g)\u{201D} hasn't come up today" : "\u{201C}\(g)\u{201D} came up \(n) time\(n == 1 ? "" : "s") today",
                                     detail: b.map { "Usually about \(Int($0.value.rounded())) a day." } ?? "Inly is still learning what's usual for this goal.",
                                     source: SourceConfidence(sources: srcs, confidence: b == nil ? .low : .some, why: "A simple count of where your goal shows up.", changed: n > 0),
                                     changed: n > 0, weight: Double(n)))
        }

        // Focus filter
        let keep: Set<LPArea>? = {
            switch focus {
            case .none: return nil
            case .sleep: return [.sleep, .heart, .schedule]
            case .stress: return [.heart, .schedule, .chats, .sleep]
            case .goal: return [.goal, .schedule, .chats]
            }
        }()
        if let keep { out = out.filter { keep.contains($0.area) } }
        return out.sorted { ($0.changed ? 1 : 0, $0.weight) > ($1.changed ? 1 : 0, $1.weight) }
    }

    /// Basic mode summary. One or two plain sentences.
    static func summary(_ obs: [LPObservation], focus: LPFocus) -> String {
        let changed = obs.filter(\.changed)
        if obs.isEmpty { return "Nothing to show yet. Turn on a source below and Inly will start a picture, on this iPhone only." }
        if changed.isEmpty { return focus == .none ? "Nothing stands out today compared with your usual." : "Nothing stands out for \(focus.label.lowercased()) today." }
        let names = changed.prefix(3).map { o -> String in
            switch o.area {
            case .sleep: return "your sleep"
            case .heart: return "your heart readings"
            case .schedule: return "a fuller day"
            case .place: return "where you are"
            case .weather: return "the weather"
            case .chats: return "heavier words in your chats"
            case .goal: return "your goal"
            }
        }
        let list = names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names.last!
        var s = "\(changed.count == 1 ? "One thing is" : "\(changed.count) things are") different today: \(list)."
        if focus == .stress, changed.contains(where: { $0.area == .heart || $0.area == .schedule }) {
            s += " These are signs people often link with a tense day. They aren't a measure of stress."
        }
        return s
    }

    /// Prompt for the model. Facts only; the model may only rephrase them.
    static func modelPrompt(_ obs: [LPObservation], extra: [String]) -> String {
        var lines = obs.filter(\.changed).prefix(4).map { "- \($0.title). \($0.detail)" }
        lines += extra.prefix(3).map { "- \($0)" }
        return """
        Rephrase these on-device observations about me as one or two short, warm sentences. Only use these facts. \
        Don't diagnose, don't give medical advice, don't add anything new.
        \(lines.joined(separator: "\n"))
        """
    }
}
