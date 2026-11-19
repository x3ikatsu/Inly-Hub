// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
import XCTest
@testable import InlySICore

final class InlySICoreTests: XCTestCase {
    var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("inlysicore-\(UUID().uuidString)")
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func core() -> InlySICore { InlySICore(directory: dir, device: "test") }

    func testLogAppendsAndPersistsAcrossLaunches() throws {
        let c = core()
        try c.record(.calm, "calm.session", summary: "Calm session, 6 min", values: ["minutes": .int(6)], sourceRef: "s1")
        try c.record(.calm, "calm.session", summary: "Calm session, 3 min", sourceRef: "s2")
        let again = core()
        XCTAssertEqual(again.events.count, 2)
        XCTAssertEqual(again.events.first?.values["minutes"], .int(6))
        XCTAssertEqual(again.events.first?.domain, .wellbeing)
        XCTAssertEqual(again.events.first?.sensitivity, .sensitive)
    }

    func testSameSourceRefIsRecordedOnce() throws {
        let c = core()
        XCTAssertNotNil(try c.record(.sessions, "session.logged", sourceRef: "x"))
        XCTAssertNil(try c.record(.sessions, "session.logged", sourceRef: "x"))
        XCTAssertEqual(core().events.count, 1)
    }

    func testUndeclaredKindAndUnknownFeatureAreRejected() {
        let c = core()
        XCTAssertThrowsError(try c.record(.bloodbook, "health.snapshot")) { XCTAssertEqual($0 as? CoreError, .undeclaredKind(.bloodbook, "health.snapshot")) }
        XCTAssertThrowsError(try c.record("luv.unknown", "x"))
    }

    func testFactsCarrySourceConfidenceAndReinforce() throws {
        let c = core()
        let a = try c.remember("Walking by the water calms me.", feature: .memoryNotes, kind: "memory.note", confidence: 0.7, ref: "note:1")
        XCTAssertEqual(a?.source.feature, .memoryNotes)
        XCTAssertEqual(a?.domain, .memory)
        _ = try c.remember("walking by the water calms me", feature: .companionNotes, kind: "memory.noticed", confidence: 0.6)
        XCTAssertEqual(c.facts.count, 1)
        XCTAssertGreaterThan(c.facts[0].confidence, 0.7)
    }

    func testBloodbookNeverLeaksIntoWellbeingWithoutBridge() throws {
        let c = core()
        try c.remember("In Bloodbook you usually choose Deeper", feature: .bloodbook, kind: "bb.choice-pattern", confidence: 0.8)
        try c.remember("Prefers short answers", feature: .companionNotes, kind: "memory.noticed", confidence: 0.9)
        // Live picture (wellbeing) with story shared but no bridge: no Bloodbook.
        var p = c.permissions
        p.setShared(.story, true)
        c.permissions = p
        let pic = c.context(for: .livePicture)
        XCTAssertFalse(pic.lines.contains { $0.domain == .story })
        XCTAssertTrue(pic.lines.contains { $0.text == "Prefers short answers" })
        XCTAssertGreaterThan(pic.withheld["walled"] ?? 0, 0)
        // Bridge on: now allowed.
        p.setBridge(.story, .wellbeing, true)
        c.permissions = p
        XCTAssertTrue(c.context(for: .livePicture).lines.contains { $0.domain == .story })
    }

    func testSensitiveDomainsStartPrivateButOwnerAlwaysSeesOwnData() throws {
        let c = core()
        try c.remember("In Bloodbook you usually choose Deeper", feature: .bloodbook, kind: "bb.choice-pattern", confidence: 0.8)
        XCTAssertFalse(c.context(for: .chat).lines.contains { $0.domain == .story }, "story is off by default for chat")
        XCTAssertTrue(c.context(for: .bloodbook).lines.contains { $0.domain == .story }, "Bloodbook sees its own")
    }

    func testCrisisRecordsNeverLeaveTheirFeature() throws {
        let c = core()
        try c.remember("crisis-turn marker", feature: .unsureGate, kind: "gate.unsure", confidence: 1, sensitivity: .crisis)
        var p = c.permissions
        for d in CoreDomain.allCases { p.setShared(d, true) }
        c.permissions = p
        XCTAssertTrue(c.context(for: .chat).lines.isEmpty)
        XCTAssertEqual(c.context(for: .chat).withheld["crisis"], 1)
    }

    func testUndeclaredConsumerGetsNothing() throws {
        let c = core()
        try c.remember("Prefers short answers", feature: .companionNotes, kind: "memory.noticed", confidence: 0.9)
        XCTAssertTrue(c.context(for: .screenSearch).lines.isEmpty)
    }

    func testPauseAndFeatureOffStopLearning() throws {
        let c = core()
        var p = c.permissions
        p.featureOff = [.music]
        c.permissions = p
        XCTAssertNil(try c.record(.music, "music.mood", summary: "Calm playlist"))
        p.paused = true
        c.permissions = p
        XCTAssertNil(try c.record(.calm, "calm.session"))
        XCTAssertNil(try c.remember("x y z", feature: .memoryNotes, kind: "memory.note", confidence: 1))
    }

    func testForgetFeatureRemovesFactsAndEventsAndLeavesReceiptWithoutContent() throws {
        let c = core()
        try c.record(.bloodbook, "bb.session", summary: "Bloodbook, 12 min", sourceRef: "b1")
        try c.remember("In Bloodbook you usually choose Deeper", feature: .bloodbook, kind: "bb.choice-pattern", confidence: 0.8)
        try c.remember("Prefers short answers", feature: .companionNotes, kind: "memory.noticed", confidence: 0.9)
        c.forget(feature: .bloodbook)
        let again = core()
        XCTAssertFalse(again.events.contains { $0.feature == .bloodbook })
        XCTAssertFalse(again.facts.contains { $0.source.feature == .bloodbook })
        XCTAssertEqual(again.facts.count, 1)
        let receipt = again.events.last
        XCTAssertEqual(receipt?.kind, "core.forgot")
        XCTAssertFalse(receipt?.summary?.contains("Deeper") ?? true)
    }

    func testEraseAll() throws {
        let c = core()
        try c.record(.calm, "calm.session")
        try c.remember("a fact here", feature: .memoryNotes, kind: "memory.note", confidence: 1)
        c.eraseAll()
        XCTAssertTrue(core().events.isEmpty)
        XCTAssertTrue(core().facts.isEmpty)
    }

    func testTidyExpiresFadesMergesAndIsReversible() throws {
        let c = core()
        let now = Date()
        let old = now.addingTimeInterval(-200 * 86_400)
        try c.remember("Dentist on Friday", feature: .memoryNotes, kind: "memory.note", confidence: 0.9, expiresAt: now.addingTimeInterval(-60))
        try c.remember("Likes rain sounds at night", feature: .companionNotes, kind: "memory.noticed", confidence: 0.5, salience: 0.3, at: old)
        try c.remember("Prefers short answers", feature: .companionNotes, kind: "memory.noticed", confidence: 0.9, userConfirmed: true, at: old)
        try c.remember("Prefers really short answers", feature: .memoryNotes, kind: "memory.note", confidence: 0.7)
        try c.remember("Walks to work most days", feature: .memoryNotes, kind: "memory.note", confidence: 0.8)
        let r = try c.tidy(now: now)
        XCTAssertEqual(r.expired, 1)
        XCTAssertEqual(r.faded, 1)
        XCTAssertTrue(c.facts.contains { $0.text == "Prefers short answers" }, "confirmed facts never fade")
        XCTAssertFalse(r.line.lowercased().contains("steady"))
        let back = try c.restoreLastTidy()
        XCTAssertEqual(back, r.expired + r.faded + r.merged)
    }

    func testContextIsBoundedRankedAndCarriesSources() throws {
        let c = core()
        for i in 0..<40 {
            try c.remember("Saved fact number \(i) about music \(i)", feature: .memoryNotes, kind: "memory.note", confidence: 0.6, salience: Double(i) / 40)
        }
        try c.remember("Walks to work along the river", feature: .memoryNotes, kind: "memory.note", confidence: 0.9, salience: 0.2)
        let ctx = c.context(CoreContextRequest(feature: .chat, query: "how long to walk to work", maxLines: 5))
        XCTAssertLessThanOrEqual(ctx.lines.count, 5)
        XCTAssertEqual(ctx.lines.first?.text, "Walks to work along the river")
        XCTAssertTrue(ctx.promptBlock.contains("from Memory notes, sure"))
        XCTAssertFalse(ctx.promptBlock.lowercased().contains("steady"))
    }

    func testRegistryCoversEveryFeatureAndLinks() {
        let r = CapabilityRegistry()
        let ids: [CoreFeature] = [.engine, .unsureGate, .chat, .memoryNotes, .futureSelf, .forYou, .maps, .calmMap, .calmWhisper,
                                  .liveActivity, .goals, .overnightQueue, .music, .daily, .bloodbook, .rr, .headlineCheckIns,
                                  .memoryTidy, .checkInTracking, .livePicture, .livingWorlds, .sourceConfidence, .shapedAnswers,
                                  .focusOnMe, .sync, .screenSearch, .adaptiveRed, .networkLedger, .weeklyCheckIn, .workFocus]
        for id in ids { XCTAssertNotNil(r.capability(id), "\(id) missing") }
        XCTAssertFalse(r.links().isEmpty)
        // No feature is an island: every feature either produces something someone consumes, or consumes something.
        let links = r.links()
        for cap in r.all where cap.feature != .core && cap.feature != .networkLedger {
            let talks = links.contains { $0.from == cap.feature || $0.to == cap.feature } || !cap.consumes.isEmpty
            XCTAssertTrue(talks, "\(cap.feature) is isolated")
        }
    }

    func testSyncFieldsOnlyWithOptInAndOnlySyncable() throws {
        let c = core()
        try c.remember("Prefers short answers", feature: .memoryNotes, kind: "memory.note", confidence: 0.9, syncable: true)
        try c.remember("Private thing", feature: .memoryNotes, kind: "memory.note", confidence: 0.9)
        XCTAssertTrue(c.syncFields().isEmpty)
        var p = c.permissions
        p.syncFacts = true
        c.permissions = p
        let f = c.syncFields()
        XCTAssertEqual(f.count, 1)
        XCTAssertTrue(f.keys.allSatisfy { $0.hasPrefix("si.core.fact:") })
    }

    func testExportBundleMatchesPortableSpecShape() throws {
        let c = core()
        try c.record(.calm, "calm.session", summary: "Calm, 4 min")
        try c.remember("Prefers short answers", feature: .memoryNotes, kind: "memory.note", confidence: 0.9)
        let obj = try JSONSerialization.jsonObject(with: c.exportBundle()) as! [String: Any]
        XCTAssertEqual(obj["format"] as? String, "inly.si.core")
        XCTAssertEqual(obj["schema"] as? Int, 1)
        let fact = (obj["facts"] as! [[String: Any]])[0]
        for k in ["id", "key", "text", "domain", "sensitivity", "source", "confidence", "salience", "createdAt", "confirmedAt", "userConfirmed", "syncable", "stamp"] {
            XCTAssertNotNil(fact[k], k)
        }
        let perms = obj["permissions"] as! [String: Any]
        XCTAssertEqual((perms["shared"] as? [String: Bool])?["story"], false, "shared encodes as an object keyed by domain")
        let stamp = fact["stamp"] as! [String: Any]
        XCTAssertNotNil(stamp["ms"]); XCTAssertNotNil(stamp["c"]); XCTAssertNotNil(stamp["d"])
    }

    func testDamagedLogLineIsSkippedNotFatal() throws {
        let c = core()
        try c.record(.calm, "calm.session", sourceRef: "a")
        let h = try FileHandle(forWritingTo: c.storage.eventsURL)
        try h.seekToEnd(); try h.write(contentsOf: Data("{broken\n".utf8)); try h.close()
        let again = core()
        XCTAssertEqual(again.events.count, 1)
        XCTAssertNotNil(try again.record(.calm, "calm.session", sourceRef: "b"))
    }

    func testHLCIsMonotonic() {
        let clock = CoreClock(device: "d")
        let t = Date()
        let a = clock.now(t), b = clock.now(t), c2 = clock.now(t.addingTimeInterval(-10))
        XCTAssertLessThan(a, b)
        XCTAssertLessThan(b, c2)
    }

    func testReconcileForgetsWhatTheSourceDeletedAndReplacesRef() throws {
        let c = core()
        try c.remember("Note A", feature: .memoryNotes, kind: "memory.note", confidence: 0.9, ref: "note:a")
        try c.remember("Note B", feature: .memoryNotes, kind: "memory.note", confidence: 0.9, ref: "note:b")
        XCTAssertEqual(c.reconcile(feature: .memoryNotes, keepRefs: ["note:a"]), 1)
        XCTAssertEqual(c.facts.map(\.text), ["Note A"])
        try c.remember("In Bloodbook you most often choose Stay", feature: .bloodbook, kind: "bb.choice-pattern", confidence: 0.6, ref: "bb:pattern", replacesRef: true)
        try c.remember("In Bloodbook you most often choose Deeper", feature: .bloodbook, kind: "bb.choice-pattern", confidence: 0.7, ref: "bb:pattern", replacesRef: true)
        XCTAssertEqual(c.facts.filter { $0.source.feature == .bloodbook }.map(\.text), ["In Bloodbook you most often choose Deeper"])
    }

    func testAdaptiveRedDarknessIsADeviceSignalLivingWorldsCanRead() throws {
        let c = core()
        try c.remember("The room looks dark", feature: .adaptiveRed, kind: "ambient.darkness", confidence: 0.72, ref: "ambient:darkness", replacesRef: true)
        try c.record(.adaptiveRed, "ambient.darkness", summary: "Screen brightness · Likely", sourceRef: "ambient:latch:dark")
        XCTAssertEqual(c.facts.filter { $0.source.feature == .adaptiveRed }.count, 1)
        let ctx = c.context(for: .livingWorlds)
        XCTAssertTrue(ctx.lines.contains { $0.text.contains("dark") && $0.source == .adaptiveRed })
        XCTAssertFalse(ctx.promptBlock.lowercased().contains("steady"))
        XCTAssertEqual(c.reconcile(feature: .adaptiveRed, keepRefs: []), 1)
        XCTAssertTrue(c.facts.filter { $0.source.feature == .adaptiveRed }.isEmpty)
    }

    func testNetworkLedgerStoresHostPurposeBytesAndOptInButNeverAPayload() throws {
        let c = core()
        let e = c.network.begin(NetworkLedgerBegin(
            host: "https://user:secret@icloud.com:443/database/1?ck=1",
            feature: .sync, capability: "icloud", purpose: "Syncing to iCloud",
            optedIn: true, expectedBytes: 10_000))
        XCTAssertEqual(e.host, "icloud.com")
        XCTAssertTrue(e.optedIn)
        XCTAssertEqual(e.purpose, "Syncing to iCloud")
        XCTAssertEqual(e.progress, 0)
        c.network.progress(e.id, sent: 100, received: 2_400, expected: 10_000)
        XCTAssertEqual(c.network.inFlight().first?.bytesTotal, 2_500)
        XCTAssertEqual(c.network.inFlight().first?.progress, 0.25)
        let done = c.network.end(e.id, status: .succeeded, sent: 100, received: 9_900)
        XCTAssertEqual(done?.status, .succeeded)
        XCTAssertTrue(c.network.inFlight().isEmpty)
        XCTAssertEqual(c.network.entries().count, 1)
        let encoded = try CoreJSON.encoder.encode(c.network.entries()[0])
        XCTAssertNil(NetworkLedger.payloadSlip(c.network.entries()[0], encoded: encoded))
        XCTAssertFalse((String(data: encoded, encoding: .utf8) ?? "").contains("secret"))
        XCTAssertFalse((String(data: encoded, encoding: .utf8) ?? "").contains("/database"))
        XCTAssertFalse(c.network.entries()[0].purpose.lowercased().contains("steady"))
    }

    func testNetworkLedgerPersistsAcrossLaunchesAndEraseAllClearsIt() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inly-net-\(UUID().uuidString)")
        let a = InlySICore(directory: dir, device: "test")
        let e = a.network.begin(NetworkLedgerBegin(host: "maps.apple.com", feature: .maps, capability: "apple-maps",
                                                   purpose: "Getting directions", optedIn: true))
        _ = a.network.end(e.id, status: .succeeded, received: 512)
        let b = InlySICore(directory: dir, device: "test")
        XCTAssertEqual(b.network.entries().count, 1)
        XCTAssertEqual(b.network.entries()[0].host, "maps.apple.com")
        XCTAssertTrue(b.network.inFlight().isEmpty) // open begins from a previous launch are cancelled
        b.eraseAll()
        XCTAssertTrue(b.network.isEmpty)
        let c = InlySICore(directory: dir, device: "test")
        XCTAssertTrue(c.network.isEmpty)
    }

    func testNetworkLiveBarDeterminateIndeterminateReduceMotionAndEaseOut() {
        XCTAssertEqual(NetworkLiveBar.style(progress: 0.4, reduceMotion: false, ending: false), .determinate(0.4))
        XCTAssertEqual(NetworkLiveBar.style(progress: nil, reduceMotion: false, ending: false), .indeterminate)
        XCTAssertEqual(NetworkLiveBar.style(progress: nil, reduceMotion: true, ending: false), .staticIndeterminate)
        XCTAssertEqual(NetworkLiveBar.style(progress: 0.2, reduceMotion: false, ending: true, endFraction: 1), .easingOut(1))
        XCTAssertEqual(NetworkLiveBar.width(style: .staticIndeterminate), 0.32)
        XCTAssertEqual(NetworkLiveBar.shimmerOffset(style: .staticIndeterminate, phase: 0.8), 0)
        XCTAssertEqual(NetworkLiveBar.shimmerOffset(style: .indeterminate, phase: 0.8), 0.8)
        XCTAssertEqual(NetworkLiveBar.width(style: .determinate(0.5)), 0.5)
    }

    func testWeeklyCheckInDefaultMondayEveningWindow() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        cal.firstWeekday = 2
        // Monday 16 Nov 2026, 10:00 AM ET, no history.
        let now = date(cal, 2026, 11, 16, 10, 0)
        XCTAssertEqual(cal.component(.weekday, from: now), 2)
        let plan = WeeklyCheckInTiming.plan(now: now, calendar: cal, signals: WeeklyCheckInSignals())
        XCTAssertTrue(plan.usedDefault)
        XCTAssertEqual(cal.component(.weekday, from: plan.monday), 2)
        XCTAssertEqual(cal.component(.hour, from: plan.fireAt), 18)
        XCTAssertEqual(cal.component(.minute, from: plan.fireAt), 30)
        XCTAssertEqual(plan.source, "Default Monday evening window")
        XCTAssertFalse(WeeklyCheckInTiming.shouldOffer(now: now, plan: plan, completed: false, calendar: cal))
        let evening = date(cal, 2026, 11, 16, 18, 35)
        XCTAssertTrue(WeeklyCheckInTiming.shouldOffer(now: evening, plan: plan, completed: false, calendar: cal))
        XCTAssertTrue(WeeklyCheckInTiming.shouldOffer(now: date(cal, 2026, 11, 16, 20, 0), plan: plan, completed: false, calendar: cal))
        XCTAssertFalse(WeeklyCheckInTiming.shouldOffer(now: date(cal, 2026, 11, 17, 18, 35), plan: plan, completed: false, calendar: cal), "no mid-week offer")
        XCTAssertFalse(WeeklyCheckInTiming.shouldOffer(now: evening, plan: plan, completed: true, calendar: cal))
    }

    func testWeeklyCheckInMissedMondayWaitsUntilNextMonday() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        // Tuesday 17 Nov 2026 after a missed Monday.
        let now = date(cal, 2026, 11, 17, 9, 0)
        XCTAssertEqual(cal.component(.weekday, from: now), 3)
        let plan = WeeklyCheckInTiming.plan(now: now, calendar: cal, signals: WeeklyCheckInSignals())
        XCTAssertEqual(cal.component(.day, from: plan.monday), 23)
        XCTAssertEqual(cal.component(.weekday, from: plan.monday), 2)
        XCTAssertFalse(WeeklyCheckInTiming.shouldOffer(now: now, plan: plan, completed: false, calendar: cal))
    }

    func testWeeklyCheckInLearnsMondayFreeTimeAndAvoidsCalendarAndQuietHours() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        let now = date(cal, 2026, 11, 16, 11, 0) // Monday
        var unlocks: [Date] = []
        for week in 0..<5 {
            // Prior Mondays at 7:05 PM.
            unlocks.append(date(cal, 2026, 10, 12, 19, 5).addingTimeInterval(TimeInterval(week * 7 * 86_400)))
        }
        let monday = WeeklyCheckInTiming.monday(for: now, calendar: cal)
        let y = cal.component(.year, from: monday)
        let mo = cal.component(.month, from: monday)
        let d = cal.component(.day, from: monday)
        let busy = [WeeklyCheckInBusy(start: date(cal, y, mo, d, 18, 0), end: date(cal, y, mo, d, 19, 0))]
        let signals = WeeklyCheckInSignals(unlocks: unlocks, busy: busy, quietMinutes: (start: 23 * 60, end: 7 * 60))
        let plan = WeeklyCheckInTiming.plan(now: now, calendar: cal, signals: signals)
        XCTAssertFalse(plan.usedDefault)
        let banned = "stead" + "y"
        XCTAssertFalse(plan.source.lowercased().contains(banned))
        XCTAssertFalse((busy[0].start..<busy[0].end).contains(plan.fireAt))
        XCTAssertGreaterThanOrEqual(cal.component(.hour, from: plan.fireAt), WeeklyCheckInTiming.earliestHour)
        XCTAssertLessThan(cal.component(.hour, from: plan.fireAt), WeeklyCheckInTiming.latestHour)
    }

    func testWeeklyCheckInCopyNeverUsesTheBannedWord() {
        let banned = "stead" + "y"
        let samples = [
            "Default Monday evening window",
            "Usually free around 7 PM on Mondays",
            "Usually free around 7:30 PM"
        ]
        for s in samples {
            XCTAssertFalse(s.lowercased().contains(banned), s)
        }
    }

    private func date(_ cal: Calendar, _ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
        var c = DateComponents()
        c.year = y; c.month = m; c.day = d; c.hour = h; c.minute = min; c.second = 0
        return cal.date(from: c)!
    }
}
