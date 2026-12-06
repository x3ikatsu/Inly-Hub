// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Work Focus capability and context-signal tests. Isolated UserDefaults suites; no network.

import XCTest
@testable import InlySICore

final class WorkFocusTests: XCTestCase {
    private var defaults: UserDefaults!
    private var state: WorkFocusState!
    private var dir: URL!

    override func setUp() {
        super.setUp()
        WorkFocusState.shared.resetForTests()
        let suite = "inly.workFocus.test.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        state = WorkFocusState(defaults: defaults)
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("inly-workfocus-\(UUID().uuidString)")
    }

    override func tearDown() {
        WorkFocusState.shared.resetForTests()
        if let dir { try? FileManager.default.removeItem(at: dir) }
        super.tearDown()
    }

    func testCopyNeverSaysSteady() {
        XCTAssertFalse(WorkFocusCopy.containsBannedWord)
        for s in WorkFocusCopy.allUserFacing {
            XCTAssertFalse(s.localizedCaseInsensitiveContains("steady"), s)
        }
    }

    func testApplyPersistsAndClears() {
        XCTAssertFalse(state.isActive)
        XCTAssertTrue(state.apply(active: true, source: "test-filter", at: Date(timeIntervalSince1970: 1_700_000_000)))
        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.snapshot.source, "test-filter")
        XCTAssertNotNil(state.snapshot.activatedAt)
        XCTAssertTrue(state.hidesBloodbook)
        XCTAssertTrue(state.holdsWeeklyBloodbookLiveActivity)
        let again = WorkFocusState(defaults: defaults)
        XCTAssertTrue(again.isActive)
        XCTAssertTrue(state.apply(active: false, source: "test-filter"))
        XCTAssertFalse(state.isActive)
        XCTAssertFalse(state.hidesBloodbook)
        XCTAssertFalse(state.holdsWeeklyBloodbookLiveActivity)
        XCTAssertNil(state.snapshot.activatedAt)
        XCTAssertFalse(WorkFocusState(defaults: defaults).isActive)
        XCTAssertFalse(state.apply(active: false, source: "test-filter"))
    }

    func testHeldMondayReleasesOnlyOnThatMonday() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        cal.firstWeekday = 2
        // Monday 17 Nov 2026 10:00 ET.
        let monday = cal.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 10))!
        XCTAssertTrue(WeeklyCheckInTiming.isMonday(monday, calendar: cal))
        let mondayStart = WeeklyCheckInTiming.monday(for: monday, calendar: cal)

        state.apply(active: true, source: "test")
        state.markWeeklyHeld(monday: mondayStart)
        XCTAssertNil(state.shouldReleaseHeldWeekly(now: monday, calendar: cal), "still on, so still held")

        state.apply(active: false, source: "test")
        let lateMonday = cal.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 22, minute: 15))!
        XCTAssertEqual(state.shouldReleaseHeldWeekly(now: lateMonday, calendar: cal), mondayStart)

        let tuesday = cal.date(from: DateComponents(year: 2026, month: 11, day: 17, hour: 8))!
        XCTAssertNil(state.shouldReleaseHeldWeekly(now: tuesday, calendar: cal), "does not roll to Tuesday")
        state.clearWeeklyHeld()
        XCTAssertNil(state.shouldReleaseHeldWeekly(now: lateMonday, calendar: cal))
    }

    func testChatContextGetsPracticalLineAndWithholdsBloodbookStory() throws {
        WorkFocusState.shared.resetForTests()
        let c = InlySICore(directory: dir, device: "test")
        try c.remember("In Bloodbook you most often choose Deeper", feature: .bloodbook, kind: "bb.choice-pattern",
                       confidence: 0.8, ref: "bb:pattern", replacesRef: true)
        var perms = c.permissions
        perms.setShared(.story, true)
        c.permissions = perms
        XCTAssertTrue(c.context(for: .chat).lines.contains { $0.domain == .story }, "chat can see shared story before Work Focus")

        WorkFocusState.shared.apply(active: true, source: "test")
        defer { WorkFocusState.shared.resetForTests() }

        XCTAssertTrue(WorkFocusContext.withholdStory(from: .chat, workFocusOn: true))
        XCTAssertFalse(WorkFocusContext.withholdStory(from: .bloodbook, workFocusOn: true))

        let ctx = c.context(for: .chat)
        XCTAssertTrue(ctx.lines.contains { $0.text == WorkFocusCopy.contextText && $0.source == .workFocus })
        XCTAssertFalse(ctx.lines.contains { $0.domain == .story }, "Bloodbook story must stay out of chat during Work Focus")
        XCTAssertGreaterThanOrEqual(ctx.withheld["workFocus"] ?? 0, 0)
        XCTAssertFalse(ctx.promptBlock.localizedCaseInsensitiveContains("steady"))
        XCTAssertTrue(ctx.promptBlock.contains("Work Focus is on"))
        XCTAssertGreaterThan(ctx.withheld["workFocus"] ?? 0, 0)

        WorkFocusState.shared.apply(active: false, source: "test")
        let after = c.context(for: .chat)
        XCTAssertFalse(after.lines.contains { $0.source == .workFocus })
    }

    func testRecordOnOffAndHeldKinds() throws {
        let c = InlySICore(directory: dir, device: "test")
        let on = try c.record(.workFocus, "work.focus.on", summary: WorkFocusCopy.eventOn, sourceRef: "work-focus:on")
        XCTAssertEqual(on?.summary, WorkFocusCopy.eventOn)
        let off = try c.record(.workFocus, "work.focus.off", summary: WorkFocusCopy.eventOff, sourceRef: "work-focus:off")
        XCTAssertEqual(off?.summary, WorkFocusCopy.eventOff)
        let held = try c.record(.workFocus, "work.focus.held-checkin", summary: WorkFocusCopy.eventHeld, sourceRef: "work-focus:held")
        XCTAssertEqual(held?.summary, WorkFocusCopy.eventHeld)
        XCTAssertThrowsError(try c.record(.workFocus, "work.focus.unknown"))
        XCTAssertTrue(c.events.allSatisfy { ($0.summary ?? "").localizedCaseInsensitiveContains("steady") == false })
    }

    func testRememberedFactIsUsageDomainAndReplaced() throws {
        let c = InlySICore(directory: dir, device: "test")
        let f = try c.remember(WorkFocusCopy.statusOn, feature: .workFocus, kind: "work.focus.on",
                               confidence: 1, salience: 0.9, ref: "work-focus:active", replacesRef: true)
        XCTAssertEqual(f?.domain, .usage)
        XCTAssertEqual(f?.text, WorkFocusCopy.statusOn)
        _ = c.reconcile(feature: .workFocus, keepRefs: [])
        XCTAssertTrue(c.facts.filter { $0.source.feature == .workFocus }.isEmpty)
    }
}
