// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Rigorous run kit: every action a test takes is written down as a step (action, target, expected, actual,
// time, screenshot) into the run folder on the Mac, and streamed as a line to reports/live/feed.jsonl.
// Simulator only. Never touches Ry's own data: test stores and simulator hooks only.

import XCTest

/// Where the run writes. Set by run-rigorous.sh through TEST_RUNNER_INLY_RUN_DIR.
enum RunEnv {
    static var dir: String { ProcessInfo.processInfo.environment["INLY_RUN_DIR"] ?? "/tmp/inly-rigorous-adhoc" }
    static var live: String { ProcessInfo.processInfo.environment["INLY_LIVE_DIR"] ?? "/tmp/inly-rigorous-live" }
    static var hub: String { ProcessInfo.processInfo.environment["INLY_HUB_BUNDLE"] ?? "com.inly.hub" }
    static var admin: String { ProcessInfo.processInfo.environment["INLY_ADMIN_BUNDLE"] ?? "com.inly.hub.admin" }
    static var ready: Set<String> {
        let raw = ProcessInfo.processInfo.environment["INLY_READY_ITEMS"] ?? ""
        return Set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }
    static var pending: Set<String> {
        let raw = ProcessInfo.processInfo.environment["INLY_PENDING_ITEMS"] ?? ""
        return Set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }
    /// Set by the runner when Inly Admin did not build from current source: Admin tests are "blocked", not run
    /// against an older installed Admin.
    static var adminBlocked: String? {
        let v = ProcessInfo.processInfo.environment["INLY_ADMIN_BLOCKED"] ?? ""
        return v.isEmpty ? nil : v
    }
    static var adminItems: Set<String> {
        Set((ProcessInfo.processInfo.environment["INLY_ADMIN_ITEMS"] ?? "").split(separator: ",").map(String.init))
    }
    static let base = ["-inlySkipLaunch", "YES", "-inlySkipLock", "YES"]
}

struct TraceStep: Codable {
    var i: Int
    var t: Double
    var dur: Double
    var action: String
    var target: String
    var expected: String
    var actual: String
    var ok: Bool
    var shot: String?
    var note: String?
}

struct TraceTurn: Codable {
    var prompt: String
    var response: String
    var checks: [TraceCheck]
}

struct TraceCheck: Codable {
    var name: String
    var ok: Bool
    var detail: String
}

struct TraceFile: Codable {
    var id: String
    var name: String
    var phase: String
    var items: [String]
    var app: String
    var startedAt: Date
    var finishedAt: Date?
    var status: String
    var steps: [TraceStep]
    var conversation: [TraceTurn]
    var failure: TraceFailure?
    var notes: [String]
}

struct TraceFailure: Codable {
    var reason: String
    var plain: String
    var file: String?
    var line: Int?
    var shot: String?
}

/// Base class: one trace per test, written as it goes so a crash still leaves the steps.
@MainActor
class RigorousCase: XCTestCase {
    var phase: String { "P?" }
    var items: [String] { [] }
    private(set) var trace: TraceFile!
    private var t0 = Date()
    private var testSlug = ""
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = true
        t0 = Date()
        testSlug = name.replacingOccurrences(of: "-[", with: "").replacingOccurrences(of: "]", with: "")
            .replacingOccurrences(of: " ", with: ".")
        trace = TraceFile(id: testSlug, name: name, phase: phase, items: items, app: "", startedAt: t0, finishedAt: nil,
                          status: "running", steps: [], conversation: [], failure: nil, notes: [])
        try? FileManager.default.createDirectory(atPath: "\(RunEnv.dir)/steps/\(testSlug)", withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(atPath: RunEnv.live, withIntermediateDirectories: true)
        Self.feed(["type": "test-start", "test": testSlug, "name": name, "phase": phase, "items": items.joined(separator: ",")])
        // Items still being built by another worker are pending, not failed.
        let pend = items.filter { RunEnv.pending.contains($0) }
        if !items.isEmpty, pend.count == items.count {
            trace.status = "pending"
            trace.notes.append("Pending: \(pend.joined(separator: ", ")) is still being built. Queued for the same full run when it lands.")
            flush()
            throw XCTSkip("pending: \(pend.joined(separator: ", "))")
        }
        if let why = RunEnv.adminBlocked, !items.isEmpty, items.allSatisfy({ RunEnv.adminItems.contains($0) }) {
            try blockAdmin(why)
        }
    }

    override func tearDown() {
        let failed = (testRun?.failureCount ?? 0) + (testRun?.unexpectedExceptionCount ?? 0) > 0
        if trace.status == "running" { trace.status = failed ? "fail" : "pass" }
        if failed && trace.failure == nil {
            let shot = snap("failure")
            trace.failure = TraceFailure(reason: "A check failed", plain: firstFailedStep() ?? "A check failed. See the red step.", file: nil, line: nil, shot: shot)
        }
        trace.finishedAt = Date()
        flush()
        Self.feed(["type": "test-end", "test": testSlug, "status": trace.status,
                   "seconds": String(format: "%.1f", Date().timeIntervalSince(t0)), "reason": trace.failure?.plain ?? ""])
        app?.terminate()
        super.tearDown()
    }

    override func record(_ issue: XCTIssue) {
        // Runtime warnings (main-thread checker and similar) are findings, not failures.
        if trace != nil, issue.type != .assertionFailure && issue.type != .thrownError && issue.type != .uncaughtException {
            trace.notes.append("Runtime warning: \(issue.compactDescription)")
            Self.feed(["type": "note", "test": testSlug, "text": "Runtime warning: \(issue.compactDescription)"])
            flush()
            super.record(issue)
            return
        }
        if trace != nil, trace.failure == nil {
            let shot = snap("failure")
            trace.failure = TraceFailure(reason: issue.compactDescription,
                                         plain: Self.plain(issue.compactDescription),
                                         file: issue.sourceCodeContext.location?.fileURL.lastPathComponent,
                                         line: issue.sourceCodeContext.location?.lineNumber, shot: shot)
            Self.feed(["type": "failure", "test": testSlug, "reason": Self.plain(issue.compactDescription)])
            flush()
        }
        super.record(issue)
    }

    /// Admin did not build from current source: record it and skip, never test an older Admin.
    func blockAdmin(_ why: String) throws {
        trace.status = "blocked"
        trace.notes.append("Blocked: Inly Admin did not build from current source (\(why)). Re-runs when the build is clean.")
        flush()
        throw XCTSkip("blocked: Inly Admin did not build")
    }
    func requireAdmin() throws { if let why = RunEnv.adminBlocked { try blockAdmin(why) } }

    // MARK: steps

    @discardableResult
    func step(_ action: String, _ target: String, expect: String, shot: Bool = true,
              _ body: () -> (ok: Bool, actual: String)) -> Bool {
        let s0 = Date()
        let r = XCTContext.runActivity(named: "\(action) · \(target) · expected \(expect)") { activity in
            let result = body()
            let record = "Expected: \(expect)\nActual: \(result.actual)\nResult: \(result.ok ? "PASS" : "FAIL")"
            let a = XCTAttachment(string: record); a.name = "expected-actual"; a.lifetime = .deleteOnSuccess  // trace.json keeps every step
            activity.add(a)
            return result
        }
        let i = trace.steps.count + 1
        let path = shot ? snap(String(format: "%03d", i)) : nil
        let st = TraceStep(i: i, t: s0.timeIntervalSince(t0), dur: Date().timeIntervalSince(s0), action: action, target: target,
                           expected: expect, actual: r.actual, ok: r.ok, shot: path, note: nil)
        trace.steps.append(st)
        flush()
        Self.feed(["type": "step", "test": testSlug, "phase": phase, "i": "\(i)", "action": action, "target": target,
                   "expected": expect, "actual": r.actual, "ok": r.ok ? "1" : "0", "shot": path ?? ""])
        if let path { Self.liveFrame(from: "\(RunEnv.dir)/\(path)") }
        if !r.ok { XCTFail("\(action) \(target): expected \(expect), got \(r.actual)") }
        return r.ok
    }

    func note(_ text: String) {
        trace.notes.append(text)
        let i = trace.steps.count + 1
        trace.steps.append(TraceStep(i: i, t: Date().timeIntervalSince(t0), dur: 0, action: "note", target: "", expected: "", actual: text, ok: true, shot: nil, note: text))
        Self.feed(["type": "step", "test": testSlug, "phase": phase, "i": "\(i)", "action": "note", "target": "", "expected": "", "actual": text, "ok": "1", "shot": ""])
        flush()
    }

    func turn(_ prompt: String, _ response: String, _ checks: [TraceCheck]) {
        trace.conversation.append(TraceTurn(prompt: prompt, response: response, checks: checks))
        for c in checks where !c.ok { XCTFail("Inly SI check \(c.name) failed: \(c.detail)") }
        flush()
    }

    // MARK: actions (each one is a traced step)

    func launch(_ bundle: String, _ args: [String], screen: String) {
        app = XCUIApplication(bundleIdentifier: bundle)
        trace.app = bundle
        app.launchArguments = RunEnv.base + args
        step("launch", "\(bundle) \(args.joined(separator: " "))", expect: "\(screen) in the foreground") {
            app.launch()
            let ok = app.wait(for: .runningForeground, timeout: 60)
            return (ok, ok ? "running in the foreground" : "state \(app.state.rawValue)")
        }
    }

    @discardableResult
    func see(_ el: XCUIElement, _ what: String, timeout: TimeInterval = 20, shot: Bool = true) -> Bool {
        step("assert", what, expect: "visible", shot: shot) {
            let ok = el.waitForExistence(timeout: timeout)
            return (ok, ok ? "visible: \(el.label.isEmpty ? el.identifier : el.label)" : "not found after \(Int(timeout)) s")
        }
    }

    /// Like see(), but scrolls the list up to five times first (rows below the fold are not loaded).
    @discardableResult
    func seeScrolling(_ el: XCUIElement, _ what: String, shot: Bool = false) -> Bool {
        step("assert", what, expect: "visible (scrolling if needed)", shot: shot) {
            var n = 0
            while !el.exists && n < 5 { app.swipeUp(); n += 1 }
            let ok = el.waitForExistence(timeout: 3)
            return (ok, ok ? "visible after \(n) scroll(s)" : "not found after \(n) scrolls")
        }
    }

    @discardableResult
    func notSee(_ el: XCUIElement, _ what: String, shot: Bool = false) -> Bool {
        step("assert", what, expect: "not shown", shot: shot) {
            let ok = !el.exists
            return (ok, ok ? "not shown" : "shown: \(el.label)")
        }
    }

    @discardableResult
    func tap(_ el: XCUIElement, _ what: String, timeout: TimeInterval = 15) -> Bool {
        step("tap", what, expect: "tappable and tapped") {
            guard el.waitForExistence(timeout: timeout) else { return (false, "not found after \(Int(timeout)) s") }
            // Read the name BEFORE tapping. Many buttons (Enough, Get Started, Done, a chip) go away when tapped,
            // and reading .label afterwards made XCTest record "Failed to get matching snapshot" as a test failure
            // even though the tap worked (run 20261117-231252: living art, living worlds, weekly check-in, P3).
            let name = el.label.isEmpty ? el.identifier : el.label
            if el.isHittable { el.tap() } else { el.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            return (true, "tapped \(name)")
        }
    }

    func type(_ el: XCUIElement, _ text: String, _ what: String) {
        step("type", what, expect: "typed \"\(text)\"") {
            guard el.waitForExistence(timeout: 20) else { return (false, "field not found") }
            el.tap(); el.typeText(text)
            return (true, "typed \(text.count) characters")
        }
    }

    func swipe(_ dir: String, _ what: String) {
        step("swipe", "\(dir) on \(what)", expect: "content moves, app stays up") {
            switch dir {
            case "up": app.swipeUp()
            case "down": app.swipeDown()
            case "left": app.swipeLeft()
            default: app.swipeRight()
            }
            return (app.state == .runningForeground, app.state == .runningForeground ? "app in the foreground" : "app left the foreground")
        }
    }

    func pull(from: CGFloat, to: CGFloat, hold: TimeInterval, _ what: String) {
        step("pull", what, expect: "pull from \(Int(from * 100))% to \(Int(to * 100))% of the screen, app stays up") {
            let w = app.windows.firstMatch
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
                .press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)),
                       withVelocity: .slow, thenHoldForDuration: hold)
            return (app.state == .runningForeground, app.state == .runningForeground ? "app in the foreground" : "app left the foreground")
        }
    }

    func wait(_ s: UInt32, _ why: String) {
        step("wait", why, expect: "\(s) s", shot: false) { sleep(s); return (true, "waited \(s) s") }
    }

    /// No visible user copy may contain "steady".
    func noSteady(_ where_: String) {
        step("assert", "no \"steady\" in visible copy on \(where_)", expect: "absent", shot: false) {
            let hit = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "steady")).firstMatch
            let btn = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "steady")).firstMatch
            if hit.exists { return (false, "found in text: \(hit.label)") }
            if btn.exists { return (false, "found on button: \(btn.label)") }
            return (true, "absent")
        }
    }

    /// Opens a sheet-like screen and checks there is exactly one grabber.
    func oneGrabber(_ where_: String) {
        step("assert", "grabber count on \(where_)", expect: "at most one grabber", shot: false) {
            let g = app.otherElements.matching(NSPredicate(format: "label CONTAINS[c] %@ OR identifier CONTAINS[c] %@", "grabber", "grabber")).count
                + app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Sheet Grabber")).count
            return (g <= 1, "\(g) grabber element(s)")
        }
    }

    func audit(_ where_: String) {
        step("audit", "accessibility audit on \(where_)", expect: "no contrast, label, hit-region or Dynamic Type issues") {
            var found: [String] = []
            do {
                try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .dynamicType, .textClipped]) { issue in
                    found.append("\(issue.auditType): \(issue.compactDescription) [\(issue.element?.label ?? "?")]")
                    // Diagnostics only (the assertion is unchanged): the detailed text names which sizes are unsupported
                    // or what clips, and the element's frame, so the fix can target the real cause.
                    let detail = "\(issue.compactDescription) [\(issue.element?.label ?? "?")] frame \(issue.element.map { "\($0.frame)" } ?? "?") :: \(issue.detailedDescription)"
                    try? (detail + "\n").appendLine(to: "\(RunEnv.dir)/steps/\(self.testSlug)/audit-detail.txt")
                    return true   // recorded here, not thrown; the step shows them
                }
            } catch { found.append("audit error: \(error.localizedDescription)") }
            return (found.isEmpty, found.isEmpty ? "no issues" : found.prefix(12).joined(separator: " | ") + (found.count > 12 ? " … +\(found.count - 12)" : ""))
        }
    }

    // MARK: files

    @discardableResult
    func snap(_ tag: String) -> String? {
        let rel = "steps/\(testSlug)/\(tag).png"
        // 8 GB Mac: release each screenshot's buffers right after it is written instead of at the end of the test.
        return autoreleasepool { () -> String? in
        let data = XCUIScreen.main.screenshot().pngRepresentation
        // Every step's PNG goes to the run folder; only the failure shot is also kept in the .xcresult (saves disk).
        if tag == "failure" {
            let a = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
            a.name = "\(testSlug)-\(tag)"; a.lifetime = .keepAlways
            add(a)
        }
        do { try data.write(to: URL(fileURLWithPath: "\(RunEnv.dir)/\(rel)")); return rel } catch { return nil }
        }
    }

    func flush() {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let d = try? enc.encode(trace) {
            try? d.write(to: URL(fileURLWithPath: "\(RunEnv.dir)/steps/\(testSlug)/trace.json"))
        }
    }

    private func firstFailedStep() -> String? {
        guard let s = trace.steps.first(where: { !$0.ok }) else { return nil }
        return "Step \(s.i) (\(s.action) \(s.target)) expected \(s.expected) but got \(s.actual)."
    }

    static func plain(_ raw: String) -> String {
        var s = raw
        for p in ["XCTAssertTrue failed - ", "XCTAssertFalse failed - ", "failed - "] { s = s.replacingOccurrences(of: p, with: "") }
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    nonisolated static func feed(_ f: [String: String]) {
        var f = f
        f["at"] = ISO8601DateFormatter().string(from: Date())
        f["run"] = ProcessInfo.processInfo.environment["INLY_RUN_ID"] ?? "adhoc"
        guard let d = try? JSONSerialization.data(withJSONObject: f, options: [.sortedKeys]) else { return }
        let path = "\(RunEnv.live)/feed.jsonl"
        if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
        if let h = FileHandle(forWritingAtPath: path) {
            h.seekToEndOfFile(); h.write(d); h.write(Data("\n".utf8)); try? h.close()
        }
    }

    static func liveFrame(from png: String) {
        if let d = try? Data(contentsOf: URL(fileURLWithPath: png)) {
            try? d.write(to: URL(fileURLWithPath: "\(RunEnv.live)/frame.png"), options: .atomic)
        }
    }

    // MARK: helpers

    func label(_ text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }
    func button(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@ OR identifier == %@", text, text)).firstMatch
    }
    /// Open the profile menu. Public: tap the in-screen Home profile button (a Home re-tap no longer opens a popup).
    /// Admin: hold the Home tab, as before.
    func holdHome() {
        step("open", "profile menu", expect: "opened") {
            let btn = any("home.profile")
            if btn.waitForExistence(timeout: 6) {
                btn.tap()
                return (true, "tapped home.profile")
            }
            let home = app.tabBars.buttons["Home"]
            if home.waitForExistence(timeout: 4) {
                home.press(forDuration: 0.8)
                return (true, "held Home tab")
            }
            let tab = any("tab-Home")
            if tab.waitForExistence(timeout: 4) {
                return (false, "profile button not found (Home tab does not open a menu)")
            }
            return (false, "Home tab not found")
        }
    }
    func any(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Sends one Inly SI message in the chat and returns the newest answer text it can read.
    func ask(_ prompt: String, waitFor needle: String? = nil, timeout: TimeInterval = 45) -> String {
        let before = Set(app.staticTexts.allElementsBoundByIndex.prefix(400).map(\.label))
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@ OR placeholderValue == %@", "Message Inly SI", "Ask Inly SI")).firstMatch
        type(field, prompt, "Inly SI message field")
        step("tap", "Send", expect: "message sent") {
            let sends = app.buttons.matching(NSPredicate(format: "label == %@", "Send")).allElementsBoundByIndex
            guard let b = sends.first(where: { $0.isHittable && $0.frame.minY > 200 }) ?? sends.first else { return (false, "no Send button") }
            b.tap(); return (true, "sent")
        }
        var answer = ""
        step("wait", "Inly SI answer", expect: needle.map { "an answer containing \"\($0)\"" } ?? "a new answer", shot: true) {
            let end = Date().addingTimeInterval(timeout)
            while Date() < end {
                let now = app.staticTexts.allElementsBoundByIndex.prefix(400).map(\.label)
                let fresh = now.filter { !before.contains($0) && $0 != prompt && $0.count > 8 }
                if let n = needle, let hit = fresh.first(where: { $0.localizedCaseInsensitiveContains(n) }) { answer = hit; break }
                if needle == nil, let last = fresh.last, fresh.count >= 1 { answer = fresh.joined(separator: "\n"); _ = last; sleep(3); break }
                sleep(1)
            }
            if answer.isEmpty {
                let now = app.staticTexts.allElementsBoundByIndex.prefix(400).map(\.label)
                answer = now.filter { !before.contains($0) && $0 != prompt }.joined(separator: "\n")
            }
            let ok = needle.map { answer.localizedCaseInsensitiveContains($0) } ?? !answer.isEmpty
            return (ok, answer.isEmpty ? "no answer text read" : String(answer.prefix(600)))
        }
        return answer
    }

    func newChat() {
        if app.buttons["More"].waitForExistence(timeout: 5) {
            step("navigate", "More › New chat", expect: "an empty chat (the old one stays in History)") {
                app.buttons["More"].tap()
                let items = app.buttons.matching(NSPredicate(format: "label == %@", "New chat")).allElementsBoundByIndex
                guard let item = items.first(where: { $0.isHittable }) else { app.tap(); return (true, "no New chat item; chat already empty") }
                item.tap()
                let start = app.buttons["Start a new chat"]
                if start.waitForExistence(timeout: 5) { start.tap() }
                return (true, "new chat started")
            }
        }
    }
}


extension String {
    /// Appends this string to a file, creating it if needed (audit diagnostics).
    func appendLine(to path: String) throws {
        let url = URL(fileURLWithPath: path)
        if let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            try h.seekToEnd(); try h.write(contentsOf: Data(self.utf8))
        } else {
            try Data(self.utf8).write(to: url)
        }
    }
}
