// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin only (pub-inlysi-shaped-answers). Answers that shape themselves.
// The small structured spec the on-device engine emits, the validator the renderer trusts,
// and Basic mode's deterministic rules. Pure logic: no UI, no network, no model.
// Also compiled by Tools/ShapedAnswersEval (with INLY_EVAL) so every rule is tested.

#if !INLY_ADMIN && !INLY_EVAL
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation

// MARK: - Spec

/// The fixed library of Inly-designed parts. Nothing outside this list can be drawn.
nonisolated enum ShapedKind: String, Codable, CaseIterable, Sendable {
    case leaveSlider   // draggable leave time with arrival readout
    case breath        // dimmed rain surface with one breath control
    case choices       // choice pills; tapping one says it in the chat
    case checklist     // tickable items
    case dial          // a length (minutes) with an "until" readout
    case timeline      // the person's own times, in order
    case map           // schematic trip: you -> place, mode, minutes (no map tiles, no network)
    case compare       // two or three cards with short points
    case text          // just the short line
}

nonisolated enum ShapedFrom: String, Codable, Sendable {
    case appleMaps, yourWords, usualTrip, onDevice, model
}

nonisolated enum ShapedSure: String, Codable, Sendable {
    case high, medium, low
}

/// Where the answer came from and how sure Inly is. Rendered by the source-and-confidence
/// indicator (pub-source-confidence) once it lands; ShapedSourceLine is the single adapter.
nonisolated struct ShapedSource: Codable, Equatable, Hashable, Sendable {
    var from: ShapedFrom
    var sure: ShapedSure
    var note: String?
}

nonisolated struct ShapedSlider: Codable, Equatable, Hashable, Sendable {
    /// All times are minutes after midnight.
    var min: Int
    var max: Int
    var value: Int
    var goodFrom: Int
    var goodTo: Int
    var arrive: Int
    var trip: Int
    var mode: String
    var place: String
}

nonisolated struct ShapedDial: Codable, Equatable, Hashable, Sendable {
    var min: Int
    var max: Int
    var value: Int
    var step: Int
    var label: String
}

nonisolated struct ShapedStep: Codable, Equatable, Hashable, Sendable {
    var at: Int
    var label: String
}

nonisolated struct ShapedCard: Codable, Equatable, Hashable, Sendable {
    var title: String
    var points: [String]
}

nonisolated struct ShapedTrip: Codable, Equatable, Hashable, Sendable {
    var place: String
    var mode: String
    var minutes: Int
}

nonisolated struct ShapedBreath: Codable, Equatable, Hashable, Sendable {
    /// Seconds in / out. Fuzzy "slower" lengthens both, inside fixed bounds.
    var inhale: Double
    var exhale: Double
    /// 0...1 rain density. Fuzzy "less rain" lowers it.
    var rain: Double
}

nonisolated struct ShapedSpec: Codable, Equatable, Hashable, Sendable {
    var v: Int = 1
    var kind: ShapedKind
    var line: String
    var source: ShapedSource
    var slider: ShapedSlider?
    var dial: ShapedDial?
    var breath: ShapedBreath?
    var options: [String]?
    var items: [String]?
    var steps: [ShapedStep]?
    var cards: [ShapedCard]?
    var trip: ShapedTrip?
    /// Forgiving adjustments shown as small chips ("A little later", "Less rain").
    var fuzzy: [String]?
    /// Ticked checklist rows (indexes) and the picked option or card, kept on this iPhone.
    var done: [Int]?
    var picked: String?
}

// MARK: - Validator

/// The renderer only draws specs that pass this. Anything else falls back to plain text.
enum ShapedValidator {
    /// Kinds a language model may emit. Times (leave slider), trips and the breath surface come
    /// only from deterministic rules, so the math and the calm surface never depend on generation.
    static let modelKinds: Set<ShapedKind> = [.choices, .checklist, .compare, .timeline, .dial, .text]

    static let maxLine = 140
    static let maxOption = 44
    static let maxItem = 60

    /// Post-screen on every string: no racism, crisis wording, medical claims, "steady" or think tags.
    static func clean(_ s: String, message: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        return InlySIUnsureGate.screen(reply: t, message: message)
    }

    static func validate(_ spec: ShapedSpec, userText: String, fromModel: Bool, calmAsked: Bool) -> ShapedSpec? {
        // Crisis help always comes first: no shaped answer on a crisis turn, ever.
        if CrisisDetector.match(userText) != nil { return nil }
        if RacismGuard.match(userText) != nil { return nil }
        guard spec.v == 1 else { return nil }
        if fromModel {
            guard modelKinds.contains(spec.kind) else { return nil }
            guard spec.source.sure != .low else { return nil }
        }
        var s = spec
        guard s.line.count <= maxLine, let line = clean(s.line, message: userText) else { return nil }
        s.line = line
        if let f = s.fuzzy {
            let kept = f.prefix(3).compactMap { clean($0, message: userText) }.filter { $0.count <= 24 }
            s.fuzzy = kept.isEmpty ? nil : Array(kept)
        }
        switch s.kind {
        case .text:
            break
        case .leaveSlider:
            guard let v = s.slider, v.min < v.max, v.max - v.min <= 240, v.min >= -720, v.max <= 2160,
                  (v.min...v.max).contains(v.value), v.goodFrom <= v.goodTo,
                  v.goodFrom >= v.min, v.goodTo <= v.max, v.trip > 0, v.trip <= 600, v.arrive > v.goodTo
            else { return nil }
        case .dial:
            guard let d = s.dial, d.min < d.max, d.step > 0, d.min >= 1, d.max <= 240, (d.min...d.max).contains(d.value),
                  let label = clean(d.label, message: userText), label.count <= 24 else { return nil }
            s.dial?.label = label
        case .breath:
            // Only when the person asked for calm or sleep in their own words. Never for practical questions.
            guard calmAsked, let b = s.breath, (3...8).contains(b.inhale), (4...10).contains(b.exhale), (0...1).contains(b.rain) else { return nil }
        case .choices:
            guard let o = s.options, (2...4).contains(o.count) else { return nil }
            let kept = o.compactMap { clean($0, message: userText) }.filter { $0.count <= maxOption }
            guard kept.count == o.count, Set(kept.map { $0.lowercased() }).count == kept.count else { return nil }
            s.options = kept
        case .checklist:
            guard let i = s.items, (1...8).contains(i.count) else { return nil }
            let kept = i.compactMap { clean($0, message: userText) }.filter { $0.count <= maxItem }
            guard kept.count == i.count else { return nil }
            s.items = kept
        case .timeline:
            guard let st = s.steps, (2...8).contains(st.count) else { return nil }
            var kept: [ShapedStep] = []
            for x in st {
                guard (0..<1440).contains(x.at), let l = clean(x.label, message: userText), l.count <= maxItem else { return nil }
                kept.append(ShapedStep(at: x.at, label: l))
            }
            s.steps = kept.sorted { $0.at < $1.at }
        case .map:
            guard let t = s.trip, t.minutes > 0, t.minutes <= 600, let p = clean(t.place, message: userText), p.count <= 40 else { return nil }
            s.trip?.place = p
        case .compare:
            guard let c = s.cards, (2...3).contains(c.count) else { return nil }
            var kept: [ShapedCard] = []
            for card in c {
                guard let title = clean(card.title, message: userText), title.count <= maxOption, (1...4).contains(card.points.count) else { return nil }
                let pts = card.points.compactMap { clean($0, message: userText) }.filter { $0.count <= maxItem }
                guard pts.count == card.points.count else { return nil }
                kept.append(ShapedCard(title: title, points: pts))
            }
            s.cards = kept
        }
        return s
    }

    /// Decodes model output (first JSON object in the text) and validates it. Nil = plain text stays.
    static func decodeModel(_ raw: String, userText: String) -> ShapedSpec? {
        guard let start = raw.firstIndex(of: "{"), let end = raw.lastIndex(of: "}"), start < end else { return nil }
        let json = String(raw[start...end])
        guard json.count < 4000, let data = json.data(using: .utf8),
              var spec = try? JSONDecoder().decode(ShapedSpec.self, from: data) else { return nil }
        spec.source.from = .model
        return validate(spec, userText: userText, fromModel: true, calmAsked: false)
    }
}

// MARK: - Basic mode rules

/// Deterministic shapes for common intents. Used first on every engine (times come from math,
/// not from a model) and as the only shaper in Basic mode.
enum ShapedRules {
    static func prep(_ s: String) -> String { CompanionPractical.prep(s) }

    /// Like prep, but keeps commas and colons so lists and plans can be split.
    static func soft(_ raw: String) -> String {
        var s = raw.lowercased()
        for (a, b) in [("’", "'"), ("a.m.", "am"), ("p.m.", "pm"), ("\n", ", "), ("?", " "), ("!", " ")] {
            s = s.replacingOccurrences(of: a, with: b)
        }
        while s.contains("  ") { s = s.replacingOccurrences(of: "  ", with: " ") }
        return s.trimmingCharacters(in: .whitespaces)
    }

    // Sleep / calm (user's own words only).
    static let sleepCues = ["can't sleep", "cant sleep", "cannot sleep", "can't fall asleep", "cant fall asleep", "can't get to sleep",
                            "trouble sleeping", "still awake", "wide awake", "can't stay asleep", "keep waking up", "not sleepy", "insomnia",
                            "help me sleep", "help me fall asleep"]
    static func isSleep(_ raw: String) -> Bool { CompanionPractical.has(prep(raw), sleepCues) }

    static func sleep(_ raw: String) -> ShapedSpec? {
        guard isSleep(raw) else { return nil }
        return ShapedSpec(kind: .breath, line: "Lights low. Rain on. One slow breath at a time.",
                          source: ShapedSource(from: .onDevice, sure: .high, note: nil),
                          breath: ShapedBreath(inhale: 4, exhale: 6, rain: 0.6),
                          fuzzy: ["Slower", "Less rain"])
    }

    // Leave-by.
    struct LeaveAsk: Equatable { var arrive: Int; var trip: Int?; var mode: String; var place: String? }

    static func leaveAsk(_ raw: String, saved: [String] = []) -> LeaveAsk? {
        let t = prep(raw)
        guard t.count < 300 else { return nil }
        let leaveWords = ["leave", "head out", "heading out", "get going", "get there", "be there", "make it", "arrive"]
        guard CompanionPractical.has(t, leaveWords) else { return nil }
        let place = CompanionTravel.place(in: t, saved: saved)
        let modeName: String = {
            switch CompanionTravel.modeIn(t) {
            case .walking: return "walk"
            case .driving: return "drive"
            case .transit: return "transit ride"
            case nil: return "trip"
            }
        }()
        let trimmed = CompanionTravel.withoutBuffer(t)
        if let d = CompanionPractical.duration(trimmed), d <= 600, CompanionPractical.answer(raw)?.hasPrefix("Leave by") == true,
           let target = CompanionPractical.clocks(trimmed).first {
            return LeaveAsk(arrive: CompanionPractical.resolve(target), trip: d, mode: modeName, place: place)
        }
        if let ask = CompanionTravel.ask(raw, saved: saved) {
            return LeaveAsk(arrive: ask.arrive, trip: nil, mode: modeName, place: ask.place)
        }
        return nil
    }

    /// Builds the slider: the window is [arrive - trip - cushion, arrive - trip], e.g. 9:00 with a
    /// 20 minute walk is 8:30 to 8:40. The track runs 20 minutes earlier to 10 later so you can feel it.
    static func leaveSpec(arrive: Int, trip: Int, cushion: Int? = nil, mode: String, place: String?, from: ShapedFrom) -> ShapedSpec {
        let c = cushion ?? CompanionTravel.cushion(for: trip, buffer: nil)
        let latest = arrive - trip
        let earliestGood = latest - c
        let slider = ShapedSlider(min: earliestGood - 20, max: latest + 10, value: earliestGood, goodFrom: earliestGood, goodTo: latest,
                                  arrive: arrive, trip: trip, mode: mode, place: place ?? "")
        let note: String
        switch from {
        case .appleMaps: note = "Apple Maps \(mode) time right now: \(trip) min"
        case .usualTrip: note = "Your usual \(mode): about \(trip) min"
        default: note = "Your \(trip)-minute \(mode)"
        }
        var spec = ShapedSpec(kind: .leaveSlider,
                              line: "Leave between \(CompanionPractical.fmt(earliestGood)) and \(CompanionPractical.fmt(latest)).",
                              source: ShapedSource(from: from, sure: from == .usualTrip ? .medium : .high, note: note),
                              slider: slider, fuzzy: ["A little earlier", "A little later"])
        if from == .appleMaps, let place, !place.isEmpty {
            spec.trip = ShapedTrip(place: CompanionTravel.display(place), mode: mode, minutes: trip)
        }
        return spec
    }

    /// Readout under the slider, live while dragging.
    static func leaveReadout(_ s: ShapedSlider, at value: Int) -> String {
        let there = value + s.trip
        let spare = s.arrive - there
        let base = "Leave \(CompanionPractical.fmt(value)) · there by \(CompanionPractical.fmt(there))"
        if spare > 0 { return base + " · \(spare) min to spare" }
        if spare == 0 { return base + " · right on time" }
        return base + " · \(-spare) min late"
    }

    // Choices: "should I go to the gym or rest", "pasta or tacos?"
    static func choices(_ raw: String) -> ShapedSpec? {
        var t = soft(raw)
        guard t.contains(" or "), t.count <= 140 else { return nil }
        for lead in ["should i ", "do i ", "would it be better to ", "is it better to ", "can't decide ", "cant decide ", "i can't decide ", "help me pick ", "help me choose ", "which is better "] {
            if let r = t.range(of: lead) { t = String(t[r.upperBound...]); break }
        }
        for tail in [" tonight", " today", " now", " first"] where t.hasSuffix(tail) { t = String(t.dropLast(tail.count)) }
        t = t.replacingOccurrences(of: ".", with: " ").trimmingCharacters(in: .whitespaces)
        var parts = t.components(separatedBy: " or ").map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 2, parts[0].contains(", ") {
            let head = parts[0].components(separatedBy: ", ")
            parts = head + [parts[1]]
        }
        guard (2...4).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.count <= 40 && $0.split(separator: " ").count <= 6 }) else { return nil }
        let skip: Set<String> = ["not", "no", "what", "so", "something", "something else", "anything"]
        guard !parts.contains(where: { skip.contains($0) }) else { return nil }
        let options = parts.map { $0.prefix(1).uppercased() + $0.dropFirst() }
        return ShapedSpec(kind: .choices, line: "Tap the one that feels right and we'll go from there.",
                          source: ShapedSource(from: .yourWords, sure: .high, note: "Your options"),
                          options: options)
    }

    // Checklists: the person's own items, or a short everyday list.
    static let packLists: [(cues: [String], title: String, items: [String])] = [
        (["gym", "workout"], "Gym", ["Water bottle", "Shoes", "Towel", "Headphones", "Lock", "Change of clothes"]),
        (["trip", "overnight", "weekend away", "travel", "flight"], "Trip", ["Phone charger", "ID and wallet", "Clothes for each day", "Toothbrush", "Keys", "Headphones"]),
        (["beach", "pool"], "Beach", ["Sunscreen", "Towel", "Water", "Swimsuit", "Sunglasses", "Hat"]),
        (["work", "office"], "Work", ["Laptop and charger", "Badge", "Keys", "Wallet", "Lunch", "Water"]),
        (["school", "class", "campus"], "School", ["Laptop or notebook", "Charger", "Pens", "ID", "Water", "Snack"]),
        (["rain"], "Rainy day", ["Umbrella", "Jacket", "Waterproof shoes", "Bag cover"]),
    ]

    static func checklist(_ raw: String) -> ShapedSpec? {
        let t = soft(raw)
        if let r = t.range(of: #"^(?:to ?do|todo|my list|list|checklist)\s*:\s*(.+)$"#, options: .regularExpression) {
            let body = String(t[r]).components(separatedBy: ":").dropFirst().joined(separator: ":")
            let items = body.replacingOccurrences(of: " and ", with: ", ").components(separatedBy: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard (2...8).contains(items.count), items.allSatisfy({ $0.count <= 60 }) else { return nil }
            return ShapedSpec(kind: .checklist, line: "Here's your list. Tick as you go.",
                              source: ShapedSource(from: .yourWords, sure: .high, note: "Your items"),
                              items: items.map { $0.prefix(1).uppercased() + $0.dropFirst() })
        }
        let asks = ["what do i need to bring", "what should i bring", "what should i pack", "what do i pack", "what to pack", "what to bring",
                    "packing list", "what do i need for", "help me pack"]
        guard CompanionPractical.has(t, asks) else { return nil }
        for list in packLists where CompanionPractical.has(" " + t + " ", list.cues.map { " " + $0 }) {
            return ShapedSpec(kind: .checklist, line: "\(list.title) list. Tick what's in the bag.",
                              source: ShapedSource(from: .onDevice, sure: .medium, note: "A general list, not about you"),
                              items: list.items)
        }
        return nil
    }

    // Dial: a focus or study length with an "until" readout. Honest: Inly doesn't run a timer here.
    static func dial(_ raw: String) -> ShapedSpec? {
        let t = prep(raw)
        let cues = ["focus for", "focus session", "pomodoro", "study for", "study session", "work session", "deep work", "how long should i focus",
                    "how long should i study", "how long should i work", "time block", "block of time"]
        guard CompanionPractical.has(t, cues), !CompanionPractical.has(t, ["leave", "head out"]) else { return nil }
        let asked = CompanionPractical.duration(t).map { min(max($0, 5), 120) }
        let value = asked.map { Int((Double($0) / 5).rounded()) * 5 } ?? 25
        return ShapedSpec(kind: .dial, line: asked == nil ? "Pick a length. 25 minutes is a good start." : "Set to \(CompanionPractical.span(value)). Turn it if you want.",
                          source: ShapedSource(from: asked == nil ? .onDevice : .yourWords, sure: .high, note: nil),
                          dial: ShapedDial(min: 5, max: 120, value: max(5, value), step: 5, label: "Focus"),
                          fuzzy: ["A bit less", "A bit more"])
    }

    // Timeline: the person's own plan with two or more times.
    static func timeline(_ raw: String) -> ShapedSpec? {
        let t = soft(raw)
        guard CompanionPractical.has(t, ["plan", "schedule", "my day", "my evening", "my morning", "my night", "then ", "agenda", "lineup"]) else { return nil }
        guard !CompanionPractical.has(t, ["when should i leave", "what time should i leave"]) else { return nil }
        var body = t
        if let colon = body.firstIndex(of: ":"), body[..<colon].count > 3, !body[..<colon].contains(where: \.isNumber) {
            body = String(body[body.index(after: colon)...])
        }
        let segs = body.replacingOccurrences(of: " then ", with: ", ").replacingOccurrences(of: " and ", with: ", ")
            .replacingOccurrences(of: ";", with: ",").components(separatedBy: ",")
        var steps: [ShapedStep] = []
        var last: Int? = nil
        for seg in segs {
            let s = seg.trimmingCharacters(in: .whitespaces)
            guard let c = CompanionPractical.clocks(s, bareNumbersNeed: false).first else { continue }
            let at = CompanionPractical.resolve(c, after: last)
            var label = s
            label.removeSubrange(c.range)
            label = label.replacingOccurrences(of: #":\d{2}"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: #"\b(at|by|around|@|am|pm|from)\b"#, with: " ", options: .regularExpression)
            label = label.split(separator: " ").joined(separator: " ").trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            for lead in ["plan my day ", "plan my evening ", "plan my morning ", "plan ", "schedule ", "my day ", "my evening "] where label.hasPrefix(lead) { label = String(label.dropFirst(lead.count)) }
            guard !label.isEmpty, label.count <= 60 else { continue }
            steps.append(ShapedStep(at: at, label: label.prefix(1).uppercased() + label.dropFirst()))
            last = at
        }
        guard steps.count >= 2, steps.count <= 8 else { return nil }
        return ShapedSpec(kind: .timeline, line: "Your plan, in order.",
                          source: ShapedSource(from: .yourWords, sure: .high, note: "Times you gave"),
                          steps: steps.sorted { $0.at < $1.at })
    }

    // Fuzzy follow-ups typed after a shaped answer: "a little later", "less rain", "a bit more".
    enum Nudge: Equatable { case earlier, later, less, more, slower, lessRain }

    static func nudge(_ raw: String) -> Nudge? {
        let t = prep(raw).trimmingCharacters(in: .punctuationCharacters)
        guard t.count <= 40 else { return nil }
        if CompanionPractical.has(t, ["less rain", "quieter rain", "softer rain", "less intense", "softer"]) { return .lessRain }
        if CompanionPractical.has(t, ["slower", "slow it down", "longer breath"]) { return .slower }
        if CompanionPractical.has(t, ["little later", "bit later", "later"]) { return .later }
        if CompanionPractical.has(t, ["little earlier", "bit earlier", "earlier", "sooner"]) { return .earlier }
        if CompanionPractical.has(t, ["bit less", "little less", "shorter", "less"]) { return .less }
        if CompanionPractical.has(t, ["bit more", "little more", "longer", "more"]) { return .more }
        return nil
    }

    /// Applies a nudge to the last shaped answer. Forgiving: values clamp instead of failing.
    static func apply(_ n: Nudge, to spec: ShapedSpec) -> ShapedSpec? {
        var s = spec
        switch (s.kind, n) {
        case (.leaveSlider, .later), (.leaveSlider, .earlier):
            guard var v = s.slider else { return nil }
            v.value = min(max(v.value + (n == .later ? 5 : -5), v.min), v.max)
            s.slider = v
            s.line = leaveReadout(v, at: v.value) + "."
        case (.dial, .more), (.dial, .less), (.dial, .later), (.dial, .earlier):
            guard var d = s.dial else { return nil }
            let up = n == .more || n == .later
            d.value = min(max(d.value + (up ? d.step : -d.step), d.min), d.max)
            s.dial = d
            s.line = "Set to \(CompanionPractical.span(d.value))."
        case (.breath, .slower):
            guard var b = s.breath else { return nil }
            b.inhale = min(b.inhale + 1, 8); b.exhale = min(b.exhale + 1, 10)
            s.breath = b
            s.line = "Slower: in for \(Int(b.inhale)), out for \(Int(b.exhale))."
        case (.breath, .lessRain), (.breath, .less):
            guard var b = s.breath else { return nil }
            b.rain = max(b.rain - 0.25, 0)
            s.breath = b
            s.line = b.rain == 0 ? "Rain off. Just the breath." : "Softer rain."
        default:
            return nil
        }
        return s
    }

    /// Messages a language model may shape (choices, plans, lists, comparisons). Never emotional or sleep turns.
    static func modelShapeable(_ raw: String) -> Bool {
        let t = " " + prep(raw) + " "
        if isSleep(raw) { return false }
        return CompanionPractical.has(t, [" or ", " compare", " vs ", " versus ", "pros and cons", " plan ", " steps", " checklist", " list ",
                                          " options", " schedule", " routine", " which one", " pick between", " choose between"])
    }

    /// All deterministic Basic shapes except leave-by (which needs the async travel time).
    static func basic(_ raw: String) -> ShapedSpec? {
        sleep(raw) ?? checklist(raw) ?? dial(raw) ?? timeline(raw) ?? choices(raw)
    }
}
