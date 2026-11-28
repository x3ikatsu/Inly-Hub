// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// admin-inlysi-test-runner. Holds the latest rigorous run and the live feed, on this iPhone only.
// Fed by the paired Mac relay over the same-subnet link (AdminMessage "testfeed", "testreport", "testshot").
// Publishes counts (never test content) to InlySICore through TestRunnerCoreAdapter (registered capability).

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import SwiftUI

@MainActor
@Observable
final class TestRunnerStore {
    static let shared = TestRunnerStore()

    private(set) var report: RigorousReport?
    private(set) var images: [String: Data] = [:]
    private(set) var feed: [RigorousFeedEvent] = []
    private(set) var liveFrame: Data?
    private(set) var liveRunId: String?
    private(set) var lastFeedAt: Date?
    private(set) var runStartedAt: Date?
    private(set) var runEnded = false
    private(set) var loadNote: String?
    /// Live status + ETA (estimate) from TESTING/tools/live_status.py.
    private(set) var status: RunLiveStatus?

    private let dir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("InlyTests", isDirectory: true)
    }()

    private init() { loadSaved() }

    // MARK: live state

    /// A run is live while lines keep arriving and no run-end has been seen.
    var isLive: Bool {
        guard let t = lastFeedAt, !runEnded else { return false }
        return Date().timeIntervalSince(t) < 180
    }
    var currentPhase: String? { feed.last(where: { $0.type == "phase" })?["phase"] }
    var currentTest: String? {
        let starts = feed.filter { $0.type == "test-start" }
        guard let last = starts.last else { return nil }
        if feed.contains(where: { $0.type == "test-end" && $0["test"] == last["test"] && $0.at >= last.at }) { return nil }
        return last["test"]
    }
    var liveTally: (pass: Int, fail: Int, pending: Int, steps: Int, failedSteps: Int) {
        var p = 0, f = 0, q = 0, s = 0, fs = 0
        for e in feed {
            if e.type == "test-end" { switch e["status"] { case "pass": p += 1; case "fail": f += 1; case "pending", "skipped": q += 1; default: break } }
            if e.type == "step" { s += 1; if e["ok"] == "0" { fs += 1 } }
        }
        return (p, f, q, s, fs)
    }
    var elapsed: TimeInterval { runStartedAt.map { Date().timeIntervalSince($0) } ?? 0 }
    var plannedSeconds: TimeInterval {
        let m = Double(feed.first(where: { $0.type == "run-start" })?["planned"] ?? "") ?? Double(RigorousPlan.totalMinutes)
        return m * 60
    }

    // MARK: ingest (relay)

    func ingestFeed(_ line: Data) {
        guard let e = RigorousFeedEvent(line: line) else { return }
        if e.type == "run-start" {
            feed = []; runEnded = false; runStartedAt = e.at; liveRunId = e["run"]; liveFrame = nil
            core("testLive", ["run": e["run"], "state": "started"])
        }
        feed.append(e)
        if feed.count > 4000 { feed.removeFirst(feed.count - 4000) }
        lastFeedAt = Date()
        if runStartedAt == nil { runStartedAt = e.at; liveRunId = e["run"] }
        switch e.type {
        case "failure":
            core("testFailure", ["run": e["run"], "test": e["test"]])
        case "run-end":
            runEnded = true
            core("testLive", ["run": e["run"], "state": "ended"])
        default: break
        }
    }

    func ingestFrame(_ jpeg: Data) { liveFrame = jpeg }

    /// Relay message "teststatus" (phone) or the Mac file (simulator).
    func ingestStatus(_ data: Data) {
        guard let s = try? JSONDecoder().decode(RunLiveStatus.self, from: data), s != status else { return }
        status = s
        // A relay status push is runtime: let the heavy-run keeper check the Live Activity now.
        if s.heavyKind != nil { TestRunLiveController.shared.kick() }
    }

    func ingestImage(name: String, jpeg: Data) {
        images[name] = jpeg
        persistImage(name, jpeg)
    }

    func ingestReport(_ data: Data) {
        guard var r = try? JSONDecoder().decode(RigorousReport.self, from: data) else { loadNote = "A report arrived but could not be read."; return }
        if let inline = r.images {
            for (k, v) in inline { if let d = Data(base64Encoded: v) { images[k] = d; persistImage(k, d) } }
            r.images = nil
        }
        report = r
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(r) { try? d.write(to: dir.appendingPathComponent("latest-report.json"), options: [.atomic, .completeFileProtection]) }
        let t = r.tally
        core("testRunSaved", ["run": r.runId, "pass": "\(t.pass)", "fail": "\(t.fail)", "pending": "\(t.pending)",
                              "failingItems": (r.items ?? []).filter { $0.status == "fail" }.map(\.id).joined(separator: ",")])
    }

    func image(_ path: String?) -> UIImage? {
        guard let p = path else { return nil }
        if let d = images[p] { return UIImage(data: d) }
        let f = dir.appendingPathComponent("img", isDirectory: true).appendingPathComponent(Self.safe(p))
        if let d = try? Data(contentsOf: f) { images[p] = d; return UIImage(data: d) }
        return nil
    }

    // MARK: saved

    private func loadSaved() {
        if let d = try? Data(contentsOf: dir.appendingPathComponent("latest-report.json")),
           let r = try? JSONDecoder().decode(RigorousReport.self, from: d) { report = r }
        #if DEBUG && targetEnvironment(simulator)
        loadFromMacIfSimulator()
        #endif
    }

    private func persistImage(_ name: String, _ d: Data) {
        let folder = dir.appendingPathComponent("img", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? d.write(to: folder.appendingPathComponent(Self.safe(name)), options: [.atomic, .completeFileProtection])
    }

    private static func safe(_ p: String) -> String { p.replacingOccurrences(of: "/", with: "__") }

    // MARK: simulator-only: read the Mac's report bundle and live feed directly (DEBUG, simulator).

    #if DEBUG && targetEnvironment(simulator)
    private var tailOffset: UInt64 = 0
    private var tailTask: Task<Void, Never>?

    private var macTesting: String? {
        if let p = UserDefaults.standard.string(forKey: "inlyAdminTestsPath") { return p }
        guard let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] else { return nil }
        return home + "/Downloads/oRhyojwQcUFZbx25-grok-workspace/ios/TESTING"
    }

    func loadFromMacIfSimulator() {
        guard let base = macTesting else { return }
        let fm = FileManager.default
        if let d = fm.contents(atPath: base + "/reports/latest-run/report-phone.json") { ingestReport(d); return }
        // The latest run is still going: show the newest finished run until it ends.
        let dir = base + "/reports"
        let runs = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.first?.isNumber == true }.sorted(by: >)
        for r in runs {
            if let d = fm.contents(atPath: dir + "/" + r + "/report-phone.json") { ingestReport(d); return }
        }
    }

    func startSimulatorTail() {
        guard tailTask == nil, let base = macTesting else { return }
        tailTask = Task { [weak self] in
            var frameDate: Date?
            while !Task.isCancelled {
                guard let self else { return }
                let path = base + "/reports/live/feed.jsonl"
                if let h = FileHandle(forReadingAtPath: path) {
                    let size = (try? h.seekToEnd()) ?? 0
                    if size < self.tailOffset { self.tailOffset = 0 }
                    try? h.seek(toOffset: self.tailOffset)
                    if let chunk = try? h.readToEnd(), !chunk.isEmpty {
                        self.tailOffset += UInt64(chunk.count)
                        for l in chunk.split(separator: UInt8(ascii: "\n")) where !l.isEmpty { self.ingestFeed(Data(l)) }
                    }
                    try? h.close()
                }
                let fp = base + "/reports/live/frame.png"
                if let a = try? FileManager.default.attributesOfItem(atPath: fp), let m = a[.modificationDate] as? Date, m != frameDate,
                   let d = FileManager.default.contents(atPath: fp) {
                    frameDate = m; self.ingestFrame(d)
                }
                self.refreshStatusFromMac()
                if self.runEnded { self.loadFromMacIfSimulator() }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
    func stopSimulatorTail() { tailTask?.cancel(); tailTask = nil }

    func refreshStatusFromMac() {
        guard let base = macTesting, let d = FileManager.default.contents(atPath: base + "/reports/live/status.json") else { return }
        ingestStatus(d)
    }
    #endif

    // MARK: InlySICore

    /// Counts and ids only, as InlySICore events of the admin.test-runner capability.
    private func core(_ event: String, _ fields: [String: String]) {
        TestRunnerCoreAdapter.record(event, fields)
    }

    // MARK: Inly SI, in plain words

    func narrate(_ e: RigorousFeedEvent) -> String {
        switch e.type {
        case "run-start": return "Starting a full run. It's planned for about \(e["planned"].isEmpty ? "90" : e["planned"]) minutes on the simulator."
        case "phase": return "Now on \(e["phase"]): \(e["title"]). About \(e["planned"]) minutes."
        case "test-start": return "Starting \(Self.pretty(e["test"]))."
        case "step":
            let ok = e["ok"] == "1"
            if e["action"] == "note" { return e["actual"] }
            return ok ? "\(e["action"].capitalized) \(e["target"]): \(e["actual"])."
                      : "That didn't work. \(e["action"].capitalized) \(e["target"]) expected \(e["expected"]) but got \(e["actual"])."
        case "test-end":
            switch e["status"] {
            case "pass": return "\(Self.pretty(e["test"])) passed in \(e["seconds"]) s."
            case "fail": return "\(Self.pretty(e["test"])) failed. \(e["reason"])"
            default: return "\(Self.pretty(e["test"])) is \(e["status"])."
            }
        case "failure": return "Something failed just now: \(e["reason"])"
        case "note": return e["text"]
        case "run-end": return "The run is done. The full report is saved."
        default: return e["type"]
        }
    }

    func itemSentence(_ item: RigorousItem, report: RigorousReport) -> String {
        let related = report.tests.filter { ($0.items ?? []).contains(item.id) }
        let failed = related.filter { $0.status == "fail" }
        switch item.status {
        case "pass": return "Everything I checked for this works: \(related.count) test\(related.count == 1 ? "" : "s"), \(related.reduce(0) { $0 + ($1.steps?.count ?? 0) }) steps."
        case "fail": return "\(failed.count) of \(related.count) tests failed. First problem: \(failed.first?.failure?.plain ?? "open the trace")."
        case "pending": return "Still being built. It gets the same full run as soon as it lands."
        default: return "Some checks passed and some are still waiting."
        }
    }

    func provenance(_ test: RigorousTest?, report: RigorousReport) -> SourceConfidence {
        let level: InlyConfidence
        switch (test?.confidence ?? report.confidence ?? "") {
        case "high": level = .high
        case "fair": level = .fair
        case "some": level = .some
        default: level = .low
        }
        var src = [InlySource(kind: .rules, name: "Rigorous run \(report.runId)", detail: report.source ?? "Simulator run on your Mac")]
        if let s = test?.source { src.append(InlySource(kind: .clock, name: "Evidence", detail: s)) }
        return SourceConfidence(sources: src, confidence: level,
                                why: test == nil ? "From the latest saved run on your Mac's simulator, not from your phone."
                                                 : "Read straight from this test's recorded steps and screenshots.")
    }

    static func pretty(_ id: String) -> String {
        id.replacingOccurrences(of: "RigorousUITests.", with: "").replacingOccurrences(of: "Item_", with: "")
            .replacingOccurrences(of: "_", with: "-").replacingOccurrences(of: ".test", with: " · ")
    }
}
