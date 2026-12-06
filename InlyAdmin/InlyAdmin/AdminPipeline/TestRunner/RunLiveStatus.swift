// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// admin-inlysi-test-runner: live status + ETA (an estimate), the lock-screen Live Activity and the finish
// notification. Source: the run's reports/live/status.json written by TESTING/tools/live_status.py.
// Simulator (DEBUG): read straight from the Mac. Phone: arrives over the Admin relay ("teststatus"), which
// ships in the one big push. Admin only.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import ActivityKit
import Foundation
import SwiftUI
import UIKit
import UserNotifications

struct RunLiveStatus: Codable, Equatable {
    struct Counts: Codable, Equatable { var pass: Int; var fail: Int; var pending: Int }
    var runId: String
    var updatedAt: String
    var phase: String
    var phaseTitle: String
    var currentTest: String
    var ended: Bool
    var counts: Counts
    var classesDone: Int
    var classesTotal: Int
    var progress: Double
    var elapsedSeconds: Int
    var etaSeconds: Int
    var etaLowSeconds: Int
    var etaHighSeconds: Int
    var finishAt: String
    var finishText: String
    var finishRangeText: String
    var estimateNote: String
    var memFreePct: Int?
    var diskFreeGB: Double?
    var lastFailure: String
    var thumbnail: String
    /// Heavy-run kind from the Mac ("big-push", "overnight-queue", "full-rigorous"); nil or unknown = a light run.
    /// See HeavyRunKeeper.swift for what each means.
    var heavy: String?

    var heavyKind: HeavyRunKind? { HeavyRunKind.from(heavy) }

    var finishDate: Date { ISO8601DateFormatter().date(from: finishAt) ?? Date().addingTimeInterval(TimeInterval(etaSeconds)) }

    static func hm(_ s: Int) -> String {
        let m = max(0, s) / 60
        return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
    }

    var activityState: TestRunAttributes.ContentState {
        .init(phase: phase, phaseTitle: phaseTitle, current: TestRunnerStore.pretty(currentTest),
              pass: counts.pass, fail: counts.fail, pending: counts.pending,
              classesDone: classesDone, classesTotal: classesTotal, progress: min(1, max(0, progress)),
              finishAt: finishDate, finishText: finishText, finishRange: finishRangeText,
              memFreePct: memFreePct ?? -1, diskFreeGB: diskFreeGB ?? 0,
              lastFailure: String(lastFailure.prefix(140)), ended: ended, updatedAt: Date())
    }
}

/// ETA card for the Tests screen and the live feed. Always says it is an estimate.
struct RunETACard: View {
    var status: RunLiveStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(status.ended ? "FINISHED" : "ESTIMATED TIME LEFT")
                    .font(AdminTheme.mono(10, weight: .semibold)).tracking(1.2).foregroundStyle(AdminTheme.muted)
                Spacer()
                Text("run \(status.runId)").font(AdminTheme.mono(10)).foregroundStyle(AdminTheme.muted)
            }
            if status.ended {
                Text("Ended at \(status.finishText)").font(AdminTheme.text(20, weight: .semibold)).foregroundStyle(AdminTheme.fg)
            } else {
                Text("About \(RunLiveStatus.hm(status.etaSeconds)) · done around \(status.finishText)")
                    .font(AdminTheme.text(20, weight: .semibold)).foregroundStyle(AdminTheme.fg)
                    .accessibilityIdentifier("tests.eta.value")
                Text("Range \(status.finishRangeText) · \(status.classesDone) of \(status.classesTotal) classes · \(status.phase) \(status.phaseTitle)")
                    .font(AdminTheme.mono(11)).foregroundStyle(AdminTheme.muted)
            }
            ProgressView(value: min(1, max(0, status.progress))).tint(AdminTheme.lineHot)
            HStack(spacing: 8) {
                AdminChip(kind: .confirmed, text: "\(status.counts.pass) pass")
                AdminChip(kind: status.counts.fail > 0 ? .failed : .info, text: "\(status.counts.fail) fail")
                AdminChip(kind: .awaiting, text: "\(status.counts.pending) pending")
            }
            Text([status.memFreePct.map { "Mac memory \($0)% free" }, status.diskFreeGB.map { String(format: "%.1f GB disk free", $0) }]
                    .compactMap { $0 }.joined(separator: " · "))
                .font(AdminTheme.mono(10)).foregroundStyle(AdminTheme.muted)
            if !status.lastFailure.isEmpty {
                Text("Latest failure: \(status.lastFailure)").font(AdminTheme.text(12)).foregroundStyle(AdminTheme.lineHot).lineLimit(2)
            }
            if let k = status.heavyKind {
                Text(status.ended ? "Heavy run · \(k.title) · finished" : "Heavy run · \(k.title) · the Live Activity stays on your lock screen until it finishes")
                    .font(AdminTheme.mono(10, weight: .semibold)).foregroundStyle(AdminTheme.lineHot)
                    .accessibilityIdentifier("tests.eta.heavy")
            }
            Text(status.estimateNote).font(AdminTheme.text(11)).foregroundStyle(AdminTheme.dim)
        }
        .padding(12)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(AdminTheme.line.opacity(0.6), lineWidth: 0.6))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tests.eta")
    }
}

/// Starts, updates and ends the run's Live Activity, and sends one local notification with the tally
/// (and a screenshot thumbnail) when the run ends.
@MainActor
final class TestRunLiveController {
    static let shared = TestRunLiveController()
    private var task: Task<Void, Never>?
    private var lastState: TestRunAttributes.ContentState?

    /// DEBUG/UI-test hook: `-inlyDebugEndLiveActivities YES` ends every run activity at launch and keeps this
    /// process from starting one, so a test can confirm the NEXT launch puts it back.
    private var suppressed: Bool = {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "inlyDebugEndLiveActivities")
        #else
        false
        #endif
    }()

    /// Any moment Admin gets runtime (foreground, scene change, relay status, background refresh): check now.
    func kick() {
        start()
        Task { [weak self] in
            #if DEBUG && targetEnvironment(simulator)
            TestRunnerStore.shared.refreshStatusFromMac()
            #endif
            if let s = TestRunnerStore.shared.status { await self?.apply(s) }
        }
    }

    func start() {
        if suppressed {
            Task { for a in Activity<TestRunAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        guard task == nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        task = Task { [weak self] in
            while !Task.isCancelled {
                #if DEBUG && targetEnvironment(simulator)
                TestRunnerStore.shared.refreshStatusFromMac()
                #endif
                if let s = TestRunnerStore.shared.status { await self?.apply(s) }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private var applyingHeavy = false

    func apply(_ s: RunLiveStatus) async {
        if suppressed { return }
        if s.heavyKind != nil {
            // One decision at a time (the 5 s loop and a kick can overlap): never two requests racing.
            guard !applyingHeavy else { return }
            applyingHeavy = true; defer { applyingHeavy = false }
            await applyHeavy(s); return
        }
        let fresh = (ISO8601DateFormatter().date(from: s.updatedAt).map { Date().timeIntervalSince($0) < 600 }) ?? false
        let state = s.activityState
        let exists = Activity<TestRunAttributes>.activities.contains { $0.attributes.runId == s.runId }
        if s.ended {
            if exists { await Self.endRun(s.runId, state: state) }
            notifyFinished(s)
            return
        }
        guard fresh else { return }
        // Only one run activity at a time: end older runs.
        await Self.endOthers(except: s.runId)
        if exists {
            var cmp = state; cmp.updatedAt = lastState?.updatedAt ?? state.updatedAt
            if cmp != lastState { await Self.update(s.runId, state: state); lastState = state }
        } else {
            do {
                let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(15 * 60))
                _ = try Activity.request(attributes: TestRunAttributes(runId: s.runId, job: "Rigorous tests"), content: content, pushType: nil)
                lastState = state
            } catch {
                // Live Activities can be off in Settings; the Tests screen still shows the same numbers.
            }
        }
    }

    // MARK: heavy runs (HeavyRunKeeper decides, this applies)

    private static let startedKey = "inly.heavyKeeper.startedAt"
    private static var startedAt: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: startedKey) as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: startedKey) }
    }
    /// Injectable clock for the keeper (tests).
    var now: () -> Date = { Date() }

    private func applyHeavy(_ s: RunLiveStatus) async {
        guard let kind = s.heavyKind else { return }
        let state = s.activityState
        let updated = ISO8601DateFormatter().date(from: s.updatedAt) ?? now()
        // A heavy run owns the lock screen: other runs' activities end first.
        await Self.endOthers(except: s.runId)
        var known = Self.startedAt
        let live = Activity<TestRunAttributes>.activities.map { a in
            HeavyRunKeeper.Live(id: a.id, runId: a.attributes.runId, startedAt: Date(timeIntervalSince1970: known[a.id] ?? now().timeIntervalSince1970))
        }
        for l in live where known[l.id] == nil { known[l.id] = l.startedAt.timeIntervalSince1970 }
        let actions = HeavyRunKeeper.decide(now: now(), status: .init(runId: s.runId, heavy: kind, ended: s.ended, updatedAt: updated), activities: live)
        for act in actions {
            switch act {
            case .start(let runId):
                if let id = requestHeavy(runId: runId, kind: kind, state: state) { known[id] = now().timeIntervalSince1970 }
            case .renew(let oldId, let runId):
                // New one first, then the old one goes: the lock screen is never empty.
                if let id = requestHeavy(runId: runId, kind: kind, state: state) {
                    known[id] = now().timeIntervalSince1970
                    await Self.endId(oldId, final: nil, policy: .immediate)
                    known[oldId] = nil
                }
            case .update(let id):
                await Self.updateId(id, state: state, staleDate: now().addingTimeInterval(HeavyRunKeeper.staleAfter))
            case .endExtra(let id):
                await Self.endId(id, final: nil, policy: .immediate); known[id] = nil
            case .endFinal(let id):
                // Final tally, then iOS's normal dismissal.
                var final = state; final.ended = true
                await Self.endId(id, final: final, policy: .default); known[id] = nil
                notifyFinished(s)
            }
        }
        let alive = Set(Activity<TestRunAttributes>.activities.map(\.id))
        Self.startedAt = known.filter { alive.contains($0.key) }
        lastState = state
    }

    private func requestHeavy(runId: String, kind: HeavyRunKind, state: TestRunAttributes.ContentState) -> String? {
        let content = ActivityContent(state: state, staleDate: now().addingTimeInterval(HeavyRunKeeper.staleAfter),
                                      relevanceScore: HeavyRunKeeper.relevance)
        return try? Activity.request(attributes: TestRunAttributes(runId: runId, job: kind.title), content: content, pushType: nil).id
    }

    nonisolated private static func endId(_ id: String, final: TestRunAttributes.ContentState?, policy: ActivityUIDismissalPolicy) async {
        for a in Activity<TestRunAttributes>.activities where a.id == id {
            await a.end(final.map { ActivityContent(state: $0, staleDate: nil) }, dismissalPolicy: policy)
        }
    }

    nonisolated private static func updateId(_ id: String, state: TestRunAttributes.ContentState, staleDate: Date) async {
        for a in Activity<TestRunAttributes>.activities where a.id == id {
            await a.update(ActivityContent(state: state, staleDate: staleDate, relevanceScore: HeavyRunKeeper.relevance))
        }
    }

    // Activity is not Sendable, so each call looks the activity up where it is used
    // instead of carrying it across the main actor.
    nonisolated private static func endRun(_ runId: String, state: TestRunAttributes.ContentState) async {
        for a in Activity<TestRunAttributes>.activities where a.attributes.runId == runId {
            await a.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .after(Date().addingTimeInterval(60 * 60)))
        }
    }

    nonisolated private static func endOthers(except runId: String) async {
        for a in Activity<TestRunAttributes>.activities where a.attributes.runId != runId {
            await a.end(nil, dismissalPolicy: .immediate)
        }
    }

    nonisolated private static func update(_ runId: String, state: TestRunAttributes.ContentState) async {
        for a in Activity<TestRunAttributes>.activities where a.attributes.runId == runId {
            await a.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(15 * 60)))
        }
    }

    private func notifyFinished(_ s: RunLiveStatus) {
        let key = "inly.testRun.notified." + s.runId
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let c = UNMutableNotificationContent()
        c.title = "Test run finished"
        c.body = "\(s.counts.pass) passed · \(s.counts.fail) failed · \(s.counts.pending) pending · run \(s.runId)"
            + (s.lastFailure.isEmpty ? "" : "\nLast failure: \(s.lastFailure)")
        c.sound = .default
        c.threadIdentifier = "inly.testRun"
        if let att = Self.thumbnail(s.thumbnail, runId: s.runId) { c.attachments = [att] }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: key, content: c, trigger: nil))
    }

    /// Copies the screenshot to a temp file the notification can own (the system moves attachments).
    private static func thumbnail(_ path: String, runId: String) -> UNNotificationAttachment? {
        var data: Data?
        #if DEBUG && targetEnvironment(simulator)
        if !path.isEmpty { data = FileManager.default.contents(atPath: path) }
        #endif
        if data == nil, !path.isEmpty, let img = TestRunnerStore.shared.image(path), let j = img.jpegData(compressionQuality: 0.7) { data = j }
        guard let d = data, let img = UIImage(data: d) else { return nil }
        let scale = min(1, 600 / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let small = UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.7) { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("run-\(runId)-thumb.jpg")
        try? small.write(to: url, options: .atomic)
        return try? UNNotificationAttachment(identifier: "thumb", url: url, options: [UNNotificationAttachmentOptionsTypeHintKey: "public.jpeg"])
    }
}
