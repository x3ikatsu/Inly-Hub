// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// pub-inlysi-live-picture: the signals. Every source is off until Ry turns it on, and turning one on
// shows Apple's own permission prompt. HealthKit is read only. Everything is stored on this iPhone
// (Application Support, excluded from backups). The one network exception is local weather through
// Apple WeatherKit: opt-in, off by default, declared in LIVEPICTURE-PRIVACY-POLICY-DIFF.txt.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import CoreLocation
import EventKit
import Foundation
import HealthKit
import SwiftData
import WeatherKit

enum LPSource: String, CaseIterable, Codable, Identifiable, Sendable {
    case health, calendar, places, weather, chats
    var id: String { rawValue }

    var title: String {
        switch self {
        case .health: return "Sleep and heart (Apple Health)"
        case .calendar: return "Calendar"
        case .places: return "Saved places and where you are"
        case .weather: return "Local weather"
        case .chats: return "Your Inly SI chats"
        }
    }

    var detail: String {
        switch self {
        case .health: return "Reads sleep, heart rate, resting heart rate and heart-rate variability. Read only. Stays on this iPhone."
        case .calendar: return "Counts today's events and how late they run. Event names stay on this iPhone."
        case .places: return "Checks which of your saved places you're near, while the app is open. Your location isn't saved."
        case .weather: return "Asks Apple WeatherKit for the weather at your rough location. This is the one thing that leaves the iPhone, and only while this is on."
        case .chats: return "Counts your recent chats and the kinds of words you used. Chat text never leaves this iPhone."
        }
    }

    var symbol: String {
        switch self {
        case .health: return "heart"
        case .calendar: return "calendar"
        case .places: return "mappin"
        case .weather: return "cloud.rain"
        case .chats: return "bubble.left"
        }
    }

    var usesNetwork: Bool { self == .weather }
}

enum LPPrefs {
    static func key(_ s: LPSource) -> String { "inly.livePicture.on.\(s.rawValue)" }
    static func isOn(_ s: LPSource) -> Bool { UserDefaults.standard.bool(forKey: key(s)) }
    static func set(_ s: LPSource, _ on: Bool) { UserDefaults.standard.set(on, forKey: key(s)) }
    static let locationTypeKey = "inly.livingWorlds.locationType"
    /// Bloodbook / RR: use home-or-out (and city-or-rural when Apple Maps is on). Off by default.
    static var locationTypeOn: Bool {
        get { UserDefaults.standard.bool(forKey: locationTypeKey) }
        set { UserDefaults.standard.set(newValue, forKey: locationTypeKey) }
    }
}

/// One moment of the live picture. Only reduced numbers and labels, never raw samples, text or coordinates.
struct LPSnapshot: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var at: Date
    var sleepHours: Double?
    var heartAvg: Double?
    var restingHeart: Double?
    var hrv: Double?
    var eventsToday: Int?
    var lateEvents: Int?
    var place: String?
    var placesToday: Int?
    var weather: String?
    var tempC: Double?
    var stormy: Bool?
    var chatsToday: Int?
    var heavyWords: Int?
    var lightWords: Int?
    var goalMentions: Int?
    var crisisSeen: Bool = false
    var demo: Bool = false
}

/// The local weather opt-in, shared with Bloodbook and RR.
@MainActor
enum InlyWeather {
    struct Now: Codable, Equatable, Sendable {
        var label: String
        var tempC: Double
        var stormy: Bool
        var rainy: Bool
        var at: Date
    }
    enum Outcome { case off, noLocation, unavailable(String), now(Now) }

    private static let cacheKey = "inly.weather.last"
    static var cached: Now? {
        guard let d = UserDefaults.standard.data(forKey: cacheKey), let n = try? JSONDecoder().decode(Now.self, from: d) else { return nil }
        return Date().timeIntervalSince(n.at) < 3 * 3600 ? n : nil
    }

    static func current() async -> Outcome {
        guard LPPrefs.isOn(.weather) else { return .off }
        #if DEBUG
        if let demo = UserDefaults.standard.string(forKey: "inlyWeatherDemo") {
            let storm = demo == "storm"
            let n = Now(label: storm ? "Thunderstorms" : "Clear", tempC: storm ? 14 : 19, stormy: storm, rainy: storm, at: Date())
            return .now(n)
        }
        #endif
        if let c = cached { return .now(c) }
        guard await InlyLocationAccess.request(), let here = await InlyLocationAccess.current(timeout: 6) else { return .noLocation }
        // Rough location only: about 1 km, so the exact spot never goes to Apple.
        let rough = CLLocation(latitude: (here.coordinate.latitude * 100).rounded() / 100, longitude: (here.coordinate.longitude * 100).rounded() / 100)
        do {
            let w = try await InlyNetwork.around(host: "weatherkit.apple.com", feature: .livePicture,
                                                        capability: "weatherkit", purpose: "Checking the weather", optedIn: true) {
                try await WeatherService.shared.weather(for: rough, including: .current)
            }
            let cond = w.condition
            let stormy = [.thunderstorms, .isolatedThunderstorms, .scatteredThunderstorms, .strongStorms, .tropicalStorm, .hurricane].contains(cond)
            let rainy = stormy || [.rain, .heavyRain, .drizzle, .sunShowers, .freezingRain, .sleet].contains(cond)
            let n = Now(label: cond.description, tempC: w.temperature.converted(to: .celsius).value, stormy: stormy, rainy: rainy, at: Date())
            UserDefaults.standard.set(try? JSONEncoder().encode(n), forKey: cacheKey)
            return .now(n)
        } catch {
            return .unavailable("Weather isn't available in this build yet. Apple WeatherKit needs the paid developer account's WeatherKit capability.")
        }
    }
}

@MainActor
enum LPCollector {
    /// Shows the system prompt for a source. Returns whether it's usable.
    static func request(_ s: LPSource) async -> Bool {
        switch s {
        case .health:
            #if INLY_DEVICE_TEST
            return false
            #else
            guard HKHealthStore.isHealthDataAvailable() else { return false }
            let read: Set<HKObjectType> = [HKCategoryType(.sleepAnalysis), HKQuantityType(.heartRate), HKQuantityType(.restingHeartRate), HKQuantityType(.heartRateVariabilitySDNN)]
            do { try await HealthBridge.store.requestAuthorization(toShare: [], read: read) } catch { return false }
            return true
            #endif
        case .calendar: return await ForYouAccess.requestCalendar()
        case .places, .weather: return await InlyLocationAccess.request()
        case .chats: return true
        }
    }

    static func snapshot(in model: ModelContext?, focusGoal: String?, now: Date = .now) async -> LPSnapshot {
        var s = LPSnapshot(at: now)
        if LPPrefs.isOn(.health) { await health(into: &s, now: now) }
        if LPPrefs.isOn(.calendar), ForYouAccess.calendarAllowed { calendar(into: &s, now: now, goal: focusGoal) }
        if LPPrefs.isOn(.places) { await places(into: &s) }
        if case .now(let w) = await InlyWeather.current() {
            s.weather = w.label; s.tempC = w.tempC; s.stormy = w.stormy
        }
        if let model { chats(into: &s, model: model, now: now, goal: focusGoal) }
        return s
    }

    // MARK: Health (read only)

    private static func health(into s: inout LPSnapshot, now: Date) async {
        #if !INLY_DEVICE_TEST
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let store = HealthBridge.store
        let day = now.addingTimeInterval(-24 * 3600)
        func avg(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit) async -> Double? {
            let pred = HKQuery.predicateForSamples(withStart: day, end: now)
            let q = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(id), predicate: pred), options: .discreteAverage)
            return try? await q.result(for: store)?.averageQuantity()?.doubleValue(for: unit)
        }
        let bpm = HKUnit.count().unitDivided(by: .minute())
        s.heartAvg = await avg(.heartRate, bpm)
        s.restingHeart = await avg(.restingHeartRate, bpm)
        s.hrv = await avg(.heartRateVariabilitySDNN, .secondUnit(with: .milli))
        // Last night: 6 PM yesterday to noon today, asleep stages only.
        let cal = Calendar.current
        let noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: now) ?? now
        let start = cal.date(byAdding: .hour, value: -18, to: noon) ?? day
        let pred = HKQuery.predicateForSamples(withStart: start, end: min(now, noon))
        let q = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: pred)], sortDescriptors: [])
        if let rows = try? await q.result(for: store) {
            let asleep: Set<Int> = [HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue, HKCategoryValueSleepAnalysis.asleepCore.rawValue,
                                    HKCategoryValueSleepAnalysis.asleepDeep.rawValue, HKCategoryValueSleepAnalysis.asleepREM.rawValue]
            let total = rows.filter { asleep.contains($0.value) }.reduce(0.0) { $0 + $1.endDate.timeIntervalSince($1.startDate) }
            if total > 0 { s.sleepHours = total / 3600 }
        }
        #endif
    }

    // MARK: Calendar

    private static let eventStore = EKEventStore()

    private static func calendar(into s: inout LPSnapshot, now: Date, goal: String?) {
        let cal = Calendar.current
        let start = cal.startOfDay(for: now)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? now
        let events = eventStore.events(matching: eventStore.predicateForEvents(withStart: start, end: end, calendars: nil)).filter { !$0.isAllDay }
        s.eventsToday = events.count
        s.lateEvents = events.filter { cal.component(.hour, from: $0.endDate) >= 21 }.count
        if let goal, !goal.isEmpty {
            let g = goal.lowercased()
            s.goalMentions = (s.goalMentions ?? 0) + events.filter { ($0.title ?? "").lowercased().contains(g) }.count
        }
    }

    // MARK: Places (while open, not saved)

    private static func places(into s: inout LPSnapshot) async {
        guard InlyLocationAccess.allowed, let here = await InlyLocationAccess.current(timeout: 5) else { return }
        let near = SavedPlaces.all().min { here.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) < here.distance(from: CLLocation(latitude: $1.latitude, longitude: $1.longitude)) }
        if let near, here.distance(from: CLLocation(latitude: near.latitude, longitude: near.longitude)) < 200 {
            s.place = near.name
        } else {
            s.place = "out"
        }
    }

    // MARK: Chats (counts and word kinds only)

    static let heavy = ["tired", "exhausted", "overwhelmed", "stressed", "anxious", "worried", "can't sleep", "cant sleep", "angry", "sad", "lonely", "drained", "panic", "too much", "behind"]
    static let light = ["good", "great", "calm", "happy", "excited", "rested", "proud", "relieved", "fun", "thanks", "better"]

    private static func chats(into s: inout LPSnapshot, model: ModelContext, now: Date, goal: String?) {
        let since = now.addingTimeInterval(-24 * 3600)
        let recentCrisis = now.addingTimeInterval(-72 * 3600)
        var d = FetchDescriptor<ChatMessage>(predicate: #Predicate { $0.date >= recentCrisis && $0.notice == false }, sortBy: [SortDescriptor(\.date, order: .reverse)])
        d.fetchLimit = 400
        let rows = ((try? model.fetch(d)) ?? []).filter { $0.role == .me }
        // Crisis help comes first: checked even when the chats source is off.
        s.crisisSeen = rows.contains { CrisisDetector.match($0.text) != nil }
        guard LPPrefs.isOn(.chats) else { return }
        let today = rows.filter { $0.date >= since }
        s.chatsToday = Set(today.compactMap(\.sessionID)).count
        var h = 0, l = 0, g = 0
        let goalLow = goal?.lowercased()
        for m in today where RacismGuard.match(m.text) == nil {
            let t = m.text.lowercased()
            h += heavy.filter { t.contains($0) }.count
            l += light.filter { t.contains($0) }.count
            if let goalLow, !goalLow.isEmpty, t.contains(goalLow) { g += 1 }
        }
        s.heavyWords = h
        s.lightWords = l
        if goalLow != nil { s.goalMentions = (s.goalMentions ?? 0) + g }
    }
}

/// The on-device timeline. Application Support, excluded from iCloud backup, 500 moments max.
@MainActor
enum LPStore {
    private static var url: URL {
        let dir = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))?
            .appendingPathComponent("LivePicture", isDirectory: true) ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var d = dir
        var v = URLResourceValues(); v.isExcludedFromBackup = true
        try? d.setResourceValues(v)
        return dir.appendingPathComponent("timeline.json")
    }

    static func load() -> [LPSnapshot] {
        guard let d = try? Data(contentsOf: url), let list = try? JSONDecoder().decode([LPSnapshot].self, from: d) else { return [] }
        return list.sorted { $0.at < $1.at }
    }

    static func save(_ list: [LPSnapshot]) {
        let trimmed = Array(list.sorted { $0.at < $1.at }.suffix(500))
        if let d = try? JSONEncoder().encode(trimmed) { try? d.write(to: url, options: [.atomic, .completeFileProtection]) }
    }

    /// Keeps at most one moment per 30 minutes; a fresh one replaces the last if it's newer.
    static func append(_ s: LPSnapshot) -> [LPSnapshot] {
        var list = load()
        if let last = list.last, s.at.timeIntervalSince(last.at) < 30 * 60 { list.removeLast() }
        list.append(s)
        save(list)
        return load()
    }

    /// Deletes the whole timeline (Ry's choice, from the board).
    static func erase() { try? FileManager.default.removeItem(at: url) }

    #if DEBUG
    /// Simulator demo: two weeks of made-up moments, marked demo, never mixed with real data.
    static func demoTimeline(now: Date = .now) -> [LPSnapshot] {
        var out: [LPSnapshot] = []
        var rng = SystemRandomNumberGenerator()
        for day in stride(from: 13, through: 1, by: -1) {
            let at = now.addingTimeInterval(-Double(day) * 86400)
            out.append(LPSnapshot(at: at, sleepHours: 6.8 + Double.random(in: -0.4...0.4, using: &rng), heartAvg: 72, restingHeart: 58 + Double.random(in: -2...2, using: &rng),
                                  hrv: 52 + Double.random(in: -5...5, using: &rng), eventsToday: Int.random(in: 2...4, using: &rng), lateEvents: 0, place: day % 3 == 0 ? "Work" : "Home",
                                  placesToday: 2, weather: "Clear", tempC: 16, stormy: false, chatsToday: 1, heavyWords: Int.random(in: 0...1, using: &rng), lightWords: 2, demo: true))
        }
        out.append(LPSnapshot(at: now, sleepHours: 5.2, heartAvg: 79, restingHeart: 63, hrv: 38, eventsToday: 7, lateEvents: 2, place: "Work", placesToday: 3,
                              weather: "Thunderstorms", tempC: 14, stormy: true, chatsToday: 3, heavyWords: 5, lightWords: 0, goalMentions: 2, demo: true))
        return out
    }
    #endif
}
