// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// pub-her-living-worlds. Bloodbook and RR worlds tied to the real one and alive while you're away.
// Inputs (all on this iPhone unless noted): local time, moon phase (computed here), local weather (the
// same opt-in WeatherKit exception as the live picture), and coarse location type only if allowed:
// home or out (on-device, against saved places) and city or rural (only when Apple Maps is also on;
// one reverse lookup at Apple, only the word "city" or "rural" is kept).
// The world keeps time while you're away: on return a seeded, deterministic simulation on this iPhone
// catches up every 20-minute step since your last visit (up to 7 days), so it costs no battery in the
// background and needs no network. Reports have in-world sources and reliability; some are wrong on
// purpose. Deeper reveals more, less reliable evidence. Enough always calms the world and lets you leave.
// Everything is fiction. Merges with pub-her-living-art: this file never touches the artwork renderer;
// Bloodbook only gets a weather lean before its sky starts and a chained Stay/Deeper/Enough callback.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import CoreLocation
import Foundation
import Observation
import SwiftUI

enum LWWorld: String, Codable, CaseIterable, Sendable {
    case bloodbook, rr
    /// Display name. Bloodbook stays named Bloodbook.
    var name: String { self == .bloodbook ? "Bloodbook" : "RR" }
}

struct LWReport: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var at: Date
    var headline: String
    var body: String
    var sourceName: String
    var sourceDetail: String
    var reliability: Double
    /// Wrong on purpose. Never revealed by the UI; the reader decides.
    var misleading: Bool
    var depth: Int
    var belief: Int = 0   // -1 doubt, 0 undecided, 1 believe
}

struct LWConditions: Equatable, Sendable {
    var hour: Int
    var moon: LWMoon
    var weather: InlyWeather.Now?
    var place: String?     // "home" / "out"
    var area: String?      // "city" / "rural"

    var night: Bool { hour >= 21 || hour < 5 }
    var stormy: Bool { weather?.stormy == true }
    var rainy: Bool { weather?.rainy == true }

    var line: String {
        var parts = [Date().formatted(date: .omitted, time: .shortened), moon.name]
        if let w = weather { parts.append(w.stormy ? "Storm outside" : (w.rainy ? "Rain outside" : w.label)) }
        if let p = place { parts.append(p == "home" ? "Home" : "Out") }
        if let a = area { parts.append(a == "city" ? "City" : "Rural") }
        return parts.joined(separator: " · ")
    }
}

enum LWMoon: Int, Sendable {
    case new, waxingCrescent, firstQuarter, waxingGibbous, full, waningGibbous, lastQuarter, waningCrescent
    var name: String {
        switch self {
        case .new: return "New moon"
        case .waxingCrescent: return "Waxing crescent"
        case .firstQuarter: return "First quarter"
        case .waxingGibbous: return "Waxing gibbous"
        case .full: return "Full moon"
        case .waningGibbous: return "Waning gibbous"
        case .lastQuarter: return "Last quarter"
        case .waningCrescent: return "Waning crescent"
        }
    }
    /// Computed locally from a known new moon (6 Jan 2000, 18:14 UTC) and the mean synodic month.
    static func phase(at date: Date = Date()) -> (moon: LWMoon, age: Double) {
        let ref = Date(timeIntervalSince1970: 947_182_440)
        let synodic = 29.530588853
        var age = (date.timeIntervalSince(ref) / 86400).truncatingRemainder(dividingBy: synodic)
        if age < 0 { age += synodic }
        let idx = Int((age / synodic * 8).rounded()) % 8
        return (LWMoon(rawValue: idx) ?? .new, age)
    }
}

struct LWState: Codable, Sendable {
    var world: LWWorld
    var seed: UInt64
    var lastVisit: Date
    var step: Int = 0
    var tension: Double = 0.3
    var depth: Int = 0
    var calm: Bool = false
    var stayed: Bool = false
    var reports: [LWReport] = []
    var unseen: Int = 0
}

/// SplitMix64: same seed and step, same world.
struct LWRandom {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func pick<T>(_ a: [T]) -> T { a[Int(next() % UInt64(a.count))] }
}

enum LWStory {
    struct Template { var headline: String; var body: String; var source: String; var detail: String; var reliability: Double; var depth: Int; var tag: String }

    static func templates(_ w: LWWorld) -> [Template] {
        switch w {
        case .bloodbook:
            return [
                Template(headline: "The lamp at the gate went out", body: "Someone saw the gate lamp die just after the bells. The wick was still warm.", source: "The night keeper's log", detail: "Kept by the keeper every hour, in ink.", reliability: 0.82, depth: 0, tag: "any"),
                Template(headline: "Footprints in the wet ash", body: "A trail of bare footprints crosses the yard and stops at the well.", source: "A stable boy", detail: "He was awake. He was also frightened.", reliability: 0.6, depth: 0, tag: "rain"),
                Template(headline: "The book turned its own page", body: "In the reading room, the red book lay open to a page no one had marked.", source: "The librarian's note", detail: "Written in a hurry, unsigned.", reliability: 0.55, depth: 1, tag: "night"),
                Template(headline: "A name was added to the margin", body: "The ink is fresh. The handwriting matches no one in the house.", source: "A torn margin", detail: "Found, not given. No one admits to it.", reliability: 0.35, depth: 1, tag: "any"),
                Template(headline: "The storm spoke through the chimney", body: "Between thunderclaps, the hearth seemed to repeat the last thing said in the room.", source: "Overheard in the kitchen", detail: "Third-hand, retold twice.", reliability: 0.3, depth: 2, tag: "storm"),
                Template(headline: "Under the full moon, the well had no bottom", body: "A lowered lantern kept falling long after the rope ran out.", source: "The well-digger", detail: "Known to drink.", reliability: 0.25, depth: 2, tag: "moon"),
                Template(headline: "The bells rang thirteen", body: "Most of the house slept through it. The keeper counted twice.", source: "The night keeper's log", detail: "Kept by the keeper every hour, in ink.", reliability: 0.78, depth: 0, tag: "night"),
                Template(headline: "Nothing happened at all", body: "A quiet watch. The keeper wrote only the hour and the weather.", source: "The night keeper's log", detail: "Kept by the keeper every hour, in ink.", reliability: 0.9, depth: 0, tag: "calm"),
            ]
        case .rr:
            return [
                Template(headline: "A door on the red floor was left open", body: "Room 6 stood open all evening. The light inside never changed.", source: "The front desk ledger", detail: "Kept by whoever is on shift.", reliability: 0.8, depth: 0, tag: "any"),
                Template(headline: "A guest checked in twice", body: "Same name, same hand, an hour apart. Only one key is missing.", source: "The front desk ledger", detail: "Kept by whoever is on shift.", reliability: 0.7, depth: 0, tag: "night"),
                Template(headline: "The rain stopped only inside the hallway", body: "Water streamed down every window but the hall carpet stayed dry.", source: "A cleaner's message", detail: "Sent from a number that doesn't exist.", reliability: 0.4, depth: 1, tag: "rain"),
                Template(headline: "Music came from the empty wing", body: "A slow record, the same four bars, from a room with no player.", source: "Guest complaint card", detail: "Unsigned. Room number smudged.", reliability: 0.45, depth: 1, tag: "any"),
                Template(headline: "The lights flickered with the thunder", body: "Each flash outside, the red lamps answered a beat later.", source: "The night porter", detail: "Says he never sleeps on shift.", reliability: 0.5, depth: 1, tag: "storm"),
                Template(headline: "Someone left from the roof", body: "A coat on the ledge, a set of footprints in the frost, then none.", source: "Rumour in the bar", detail: "Everyone heard it from someone else.", reliability: 0.2, depth: 2, tag: "moon"),
                Template(headline: "A quiet night on every floor", body: "No calls, no knocks. The ledger lists only the hours.", source: "The front desk ledger", detail: "Kept by whoever is on shift.", reliability: 0.9, depth: 0, tag: "calm"),
            ]
        }
    }

    /// The chapter title follows the real world.
    static func chapter(_ w: LWWorld, _ c: LWConditions, calm: Bool) -> String {
        if calm { return w == .bloodbook ? "Chapter: The house rests" : "Chapter: Every door closed" }
        if c.stormy { return w == .bloodbook ? "Chapter: The storm finds the house" : "Chapter: Thunder on the red floor" }
        if c.rainy { return w == .bloodbook ? "Chapter: Rain on the ash" : "Chapter: Wet footprints in the hall" }
        if c.moon == .full { return w == .bloodbook ? "Chapter: Under a full moon" : "Chapter: Moonlight in room 6" }
        if c.moon == .new { return w == .bloodbook ? "Chapter: The dark of the moon" : "Chapter: No light on the roof" }
        if c.night { return w == .bloodbook ? "Chapter: After the bells" : "Chapter: The night shift" }
        if c.area == "rural" { return w == .bloodbook ? "Chapter: Far from the road" : "Chapter: The last motel for miles" }
        return w == .bloodbook ? "Chapter: The long evening" : "Chapter: Check-in"
    }

    /// One 20-minute step. Pure: same state + conditions, same result.
    static func advance(_ s: inout LWState, _ c: LWConditions, at date: Date) {
        var rng = LWRandom(state: s.seed &+ UInt64(s.step) &* 0x2545_F491_4F6C_DD1D)
        s.step += 1
        if s.calm {
            s.tension = max(0.05, s.tension * 0.9)
        } else if !s.stayed {
            var drift = (rng.unit() - 0.5) * 0.08
            if c.night { drift += 0.015 }
            if c.stormy { drift += 0.03 }
            if c.moon == .full || c.moon == .new { drift += 0.01 }
            if c.area == "rural" { drift += 0.005 }
            s.tension = min(1, max(0.05, s.tension + drift))
        }
        let p = s.calm ? 0.06 : 0.12 + s.tension * 0.22
        guard rng.unit() < p else { return }
        let tags: Set<String> = {
            var t: Set<String> = ["any"]
            if c.night { t.insert("night") }
            if c.rainy { t.insert("rain") }
            if c.stormy { t.insert("storm") }
            if c.moon == .full || c.moon == .new { t.insert("moon") }
            if s.calm || s.tension < 0.2 { t.insert("calm") }
            return t
        }()
        let pool = templates(s.world).filter { tags.contains($0.tag) }
        guard !pool.isEmpty else { return }
        let t = rng.pick(pool)
        // Some reports are wrong on purpose. The deeper the evidence, the likelier.
        let misleading = rng.unit() < 0.15 + 0.15 * Double(t.depth)
        let rel = max(0.08, min(0.95, t.reliability + (rng.unit() - 0.5) * 0.15 - (misleading ? 0.0 : 0.0)))
        let r = LWReport(id: "\(s.world.rawValue)-\(s.step)", at: date, headline: t.headline, body: misleading ? t.body + " Another account says the opposite." : t.body,
                         sourceName: t.source, sourceDetail: t.detail, reliability: rel, misleading: misleading, depth: t.depth)
        s.reports.append(r)
        s.unseen += 1
        if s.reports.count > 60 { s.reports.removeFirst(s.reports.count - 60) }
    }
}

@MainActor
@Observable
final class LivingWorlds {
    static let shared = LivingWorlds()
    private(set) var states: [LWWorld: LWState] = [:]
    private(set) var conditions = LWConditions(hour: Calendar.current.component(.hour, from: Date()), moon: LWMoon.phase().moon)
    @ObservationIgnored private var lastArea: (Date, String)?

    init() {
        for w in LWWorld.allCases { states[w] = Self.load(w) }
    }

    func state(_ w: LWWorld) -> LWState { states[w] ?? Self.fresh(w) }

    /// Reads the real world. Weather and location only when their switches are on.
    func refreshConditions() async {
        var c = LWConditions(hour: Calendar.current.component(.hour, from: Date()), moon: LWMoon.phase().moon)
        if case .now(let w) = await InlyWeather.current() { c.weather = w }
        if LPPrefs.locationTypeOn, InlyLocationAccess.allowed, let here = await InlyLocationAccess.current(timeout: 5) {
            let home = SavedPlaces.all().first { CompanionTravel.key($0.name) == "home" }
            if let home { c.place = here.distance(from: CLLocation(latitude: home.latitude, longitude: home.longitude)) < 250 ? "home" : "out" }
            if InlyMapsPrefs.isOn {
                if let (at, a) = lastArea, Date().timeIntervalSince(at) < 6 * 3600 { c.area = a }
                else if let pm = try? await CLGeocoder().reverseGeocodeLocation(here).first {
                    let a = (pm.subLocality != nil || pm.thoroughfare != nil) && pm.locality != nil ? "city" : "rural"
                    lastArea = (Date(), a)
                    c.area = a
                }
            }
        }
        #if DEBUG
        if let m = UserDefaults.standard.string(forKey: "inlyLivingWorldMoon"), m == "full" { c.moon = .full }
        #endif
        conditions = c
    }

    /// Catch up every step since the last visit (max 7 days), then mark the visit.
    func visit(_ w: LWWorld, now: Date = Date()) {
        var s = state(w)
        let elapsed = min(now.timeIntervalSince(s.lastVisit), 7 * 86400)
        let steps = max(0, Int(elapsed / (20 * 60)))
        for i in 0..<steps {
            LWStory.advance(&s, conditions, at: s.lastVisit.addingTimeInterval(Double(i + 1) * 20 * 60))
        }
        s.lastVisit = now
        save(s)
        InlySICoreBridge.post(.livingWorldVisit, ["world": w.rawValue, "steps": String(steps), "unseen": String(s.unseen), "fiction": "true"])
    }

    func markSeen(_ w: LWWorld) { var s = state(w); s.unseen = 0; save(s) }

    func choose(_ w: LWWorld, _ act: BBSIAct) {
        var s = state(w)
        switch act {
        case .stay:
            s.stayed = true
            s.calm = false
        case .deeper:
            s.stayed = false
            s.calm = false
            s.depth = min(2, s.depth + 1)
            s.tension = min(1, s.tension + 0.15)
        case .enough:
            // Always calms, always lets you leave.
            s.calm = true
            s.stayed = false
            s.depth = 0
            s.tension = 0.08
        }
        save(s)
        InlySICoreBridge.post(.livingWorldChoice, ["world": w.rawValue, "act": act.rawValue, "fiction": "true"])
    }

    func believe(_ w: LWWorld, report id: String, _ v: Int) {
        var s = state(w)
        guard let i = s.reports.firstIndex(where: { $0.id == id }) else { return }
        s.reports[i].belief = s.reports[i].belief == v ? 0 : v
        // Believing a misleading report quietly raises the tension; doubting it lowers it.
        if s.reports[i].misleading { s.tension = min(1, max(0.05, s.tension + (v > 0 ? 0.06 : -0.04))) }
        save(s)
        InlySICoreBridge.post(.livingWorldBelief, ["world": w.rawValue, "belief": String(v), "fiction": "true"])
    }

    /// pub-her-look-around: a report found as a pin in Bloodbook's Deeper joins the world's record,
    /// so Believe / Doubt goes through `believe` and the board shows it too. Not counted as unseen.
    func plant(_ w: LWWorld, _ r: LWReport) {
        var s = state(w)
        guard !s.reports.contains(where: { $0.id == r.id }) else { return }
        s.reports.append(r)
        if s.reports.count > 60 { s.reports.removeFirst(s.reports.count - 60) }
        save(s)
    }

    /// What the reader can see at the current depth. Deeper shows deeper and less reliable evidence.
    func visibleReports(_ w: LWWorld) -> [LWReport] {
        let s = state(w)
        return s.reports.filter { $0.depth <= s.depth }.suffix(12).reversed()
    }

    /// Before Bloodbook's sky starts: a storm outside (or the dark of the moon at night) leans its weather.
    func lean(_ bias: inout BBSIBias) {
        guard bias.mood == nil else { return }   // the song's mood (opt-in) wins
        let c = conditions
        if state(.bloodbook).calm { bias.mood = 0.6; return }
        if c.stormy { bias.mood = -0.85 }
        else if c.rainy { bias.mood = -0.45 }
        else if c.night && (c.moon == .full || c.moon == .new) { bias.mood = -0.3 }
    }

    private func save(_ s: LWState) {
        states[s.world] = s
        UserDefaults.standard.set(try? JSONEncoder().encode(s), forKey: Self.key(s.world))
    }

    private static func key(_ w: LWWorld) -> String { "inly.livingWorld.\(w.rawValue).v1" }
    private static func fresh(_ w: LWWorld) -> LWState {
        LWState(world: w, seed: UInt64.random(in: 1...UInt64.max), lastVisit: Date().addingTimeInterval(-6 * 3600))
    }
    private static func load(_ w: LWWorld) -> LWState {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "inlyLivingWorldDemo") {
            return LWState(world: w, seed: w == .bloodbook ? 271_058 : 271_059, lastVisit: Date().addingTimeInterval(-30 * 3600))
        }
        #endif
        guard let d = UserDefaults.standard.data(forKey: key(w)), let s = try? JSONDecoder().decode(LWState.self, from: d) else { return fresh(w) }
        return s
    }
}

// MARK: - UI

/// Quiet chip: "3 reports while you were away". Tap for the board.
struct LivingWorldChip: View {
    var world: LWWorld
    @State private var worlds = LivingWorlds.shared
    @State private var open = false

    var body: some View {
        let s = worlds.state(world)
        Button { open = true } label: {
            HStack(spacing: 8) {
                Circle().fill(s.unseen > 0 ? HubTheme.markHot : HubTheme.mark.opacity(0.6))
                    .frame(width: 5, height: 5)
                    .shadow(color: HubTheme.markHot.opacity(s.unseen > 0 ? 0.9 : 0.2), radius: 4)
                Text(s.unseen > 0 ? "\(s.unseen) report\(s.unseen == 1 ? "" : "s") while you were away" : LWStory.chapter(world, worlds.conditions, calm: s.calm))
                    .font(.inly(12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.72))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .overlay(Capsule().stroke(HubTheme.mark.opacity(0.7), lineWidth: 0.6).shadow(color: HubTheme.markHot.opacity(0.4), radius: 3))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(s.unseen > 0 ? "\(s.unseen) in-story reports while you were away. Fiction." : "\(world.name) world. \(LWStory.chapter(world, worlds.conditions, calm: s.calm))")
        .accessibilityHint("Opens the world's reports")
        .accessibilityIdentifier("livingworld.chip.\(world.rawValue)")
        .sheet(isPresented: $open) {
            LivingWorldBoard(world: world) { open = false }
                .presentationDetents([.large])
        }
        .task {
            await worlds.refreshConditions()
            worlds.visit(world)
            #if DEBUG
            if UserDefaults.standard.string(forKey: "inlyLivingWorldOpen") == world.rawValue {
                try? await Task.sleep(for: .seconds(0.8)); open = true
            }
            #endif
        }
    }
}

struct LivingWorldBoard: View {
    var world: LWWorld
    var onLeave: () -> Void
    @State private var worlds = LivingWorlds.shared
    @State private var useWhere = LPPrefs.locationTypeOn
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Off by default. On asks iOS for While Using only; off stops it right away.
    private func setWhere(_ v: Bool) {
        guard v else { LPPrefs.locationTypeOn = false; useWhere = false; Task { await worlds.refreshConditions() }; return }
        Task {
            let ok = await InlyLocationAccess.request()
            LPPrefs.locationTypeOn = ok
            useWhere = ok
            await worlds.refreshConditions()
        }
    }

    var body: some View {
        let s = worlds.state(world)
        let c = worlds.conditions
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(world.name)
                            .font(.system(size: 13, weight: .semibold)).tracking(2.4).textCase(.uppercase)
                            .foregroundStyle(HubTheme.markCore.opacity(0.5))
                        Text(LWStory.chapter(world, c, calm: s.calm))
                            .font(.system(size: 26, weight: .regular, design: .serif))
                            .foregroundStyle(HubTheme.fg)
                            .contentTransition(.opacity)
                        Text(c.line).font(.inly(12)).foregroundStyle(HubTheme.muted)
                        Text("Fiction. Nothing in these reports is real. Some sources are wrong on purpose. You decide what to believe.")
                            .font(.inly(12)).foregroundStyle(HubTheme.dim).fixedSize(horizontal: false, vertical: true)
                        Toggle(isOn: Binding(get: { useWhere }, set: { v in setWhere(v) })) {
                            Text("Let the story know if you're home or out")
                                .font(.inly(12)).foregroundStyle(HubTheme.muted)
                        }
                        .tint(HubTheme.mark)
                        .accessibilityIdentifier("livingworld.where")
                        GlowRule(hot: !s.calm && s.tension > 0.55).padding(.top, 4)
                    }
                    if s.calm {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("It's quiet now. You can leave whenever you like.")
                                .font(.inly(17)).foregroundStyle(HubTheme.fg)
                            Button("Leave") { onLeave() }
                                .font(.inly(15, weight: .semibold))
                                .foregroundStyle(HubTheme.markCore)
                                .padding(.horizontal, 22).frame(height: 44)
                                .overlay(Capsule().stroke(HubTheme.mark, lineWidth: 0.6))
                                .accessibilityIdentifier("livingworld.leave")
                        }
                    }
                    let reports = worlds.visibleReports(world)
                    if reports.isEmpty {
                        Text("No reports yet. The world keeps time while you're away.")
                            .font(.inly(14)).foregroundStyle(HubTheme.muted)
                    }
                    ForEach(reports) { r in reportCard(r) }
                    if s.depth < 2 && !s.calm {
                        Text("Deeper reveals more evidence, and less of it can be trusted.")
                            .font(.inly(12)).foregroundStyle(HubTheme.dim)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 8)
                .padding(.bottom, 120)
            }
            .scrollIndicators(.hidden)
            .background(Color.black.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { controls(s) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { onLeave() } label: { Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)) }
                        .accessibilityLabel("Close")
                }
            }
            .tint(HubTheme.fg)
        }
        .preferredColorScheme(.dark)
        .onAppear { worlds.markSeen(world) }
    }

    private func reportCard(_ r: LWReport) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Rectangle()
                .fill(r.depth > 0 ? HubTheme.markHot : HubTheme.mark.opacity(0.6))
                .frame(width: r.depth > 0 ? 1.1 : 0.7)
                .shadow(color: HubTheme.markHot.opacity(r.depth > 0 ? 0.8 : 0.25), radius: r.depth > 0 ? 4 : 2)
            VStack(alignment: .leading, spacing: 6) {
                Text(r.headline).font(.system(size: 18, weight: .regular, design: .serif)).foregroundStyle(HubTheme.fg)
                Text(r.body).font(.inly(14)).foregroundStyle(HubTheme.muted).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    SourceTag(info: SourceConfidence(
                        sources: [InlySource(kind: .story, name: r.sourceName, detail: r.sourceDetail, at: r.at)],
                        confidence: InlyConfidence(score: r.reliability),
                        why: r.depth > 0 ? "Found deeper in. Deeper evidence is harder to trust." : "Part of the world's ordinary record.",
                        fictional: true, changed: r.depth > 0))
                    Spacer()
                    beliefButton(r, 1, "Believe", "checkmark")
                    beliefButton(r, -1, "Doubt", "questionmark")
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
    }

    private func beliefButton(_ r: LWReport, _ v: Int, _ label: String, _ icon: String) -> some View {
        let on = r.belief == v
        return Button { HubHaptics.select(); worlds.believe(world, report: r.id, v) } label: {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(on ? HubTheme.markCore : HubTheme.muted)
                .frame(width: 30, height: 30)
                .overlay(Circle().stroke(on ? HubTheme.markHot : HubTheme.mark.opacity(0.5), lineWidth: 0.6)
                    .shadow(color: HubTheme.markHot.opacity(on ? 0.8 : 0), radius: 3))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func controls(_ s: LWState) -> some View {
        HStack(spacing: 10) {
            control(s.stayed ? "Staying" : "Stay", "pin", .stay)
            control("Deeper", "square.3.layers.3d", .deeper)
            control("Enough", "hourglass.bottomhalf.filled", .enough)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.92), .black], startPoint: .top, endPoint: .center).ignoresSafeArea())
    }

    private func control(_ title: String, _ icon: String, _ act: BBSIAct) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.45)
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) { worlds.choose(world, act) }
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(HubTheme.markCore)
                .frame(maxWidth: .infinity).frame(height: 48)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(HubTheme.mark.opacity(0.28)).interactive(), in: .capsule)
        .accessibilityIdentifier("livingworld.\(act.rawValue)")
    }
}
