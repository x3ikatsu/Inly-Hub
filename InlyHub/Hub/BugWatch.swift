// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// On-device diagnostics and reversible self-healing. No network, no downloaded code.

import Foundation
import SwiftData
import SwiftUI
#if canImport(MetricKit)
import MetricKit
#endif
#if canImport(UIKit)
import UIKit
#endif

extension Notification.Name {
    static let inlyBugNotice = Notification.Name("inly.bugwatch.notice")
    static let inlyResetComposer = Notification.Name("inly.bugwatch.resetComposer")
    static let inlyRerequestPermission = Notification.Name("inly.bugwatch.requestPermission")
}

@Model
nonisolated final class BugEvent {
    var id: UUID
    var date: Date
    var kind: String
    var mitigation: String
    var notice: String
    var detail: String
    var fixed: Bool

    init(id: UUID = UUID(), date: Date = .now, kind: String, mitigation: String, notice: String, detail: String = "", fixed: Bool = true) {
        self.id = id
        self.date = date
        self.kind = kind
        self.mitigation = mitigation
        self.notice = notice
        self.detail = detail
        self.fixed = fixed
    }
}

@Model
nonisolated final class BugReportEntry {
    @Attribute(.unique) var id: UUID
    var date: Date
    var title: String
    var kind: String
    var screen: String
    var json: String
    var markdown: String

    init(id: UUID = UUID(), date: Date = .now, title: String, kind: String, screen: String, json: String, markdown: String) {
        self.id = id
        self.date = date
        self.title = title
        self.kind = kind
        self.screen = screen
        self.json = json
        self.markdown = markdown
    }
}

enum BugWatchSave {
    @discardableResult
    static func commit(_ context: ModelContext, attempts: Int = 3) -> Bool {
        var last: Error?
        for i in 0..<max(1, attempts) {
            do {
                try context.save()
                return true
            } catch {
                last = error
                if i + 1 < attempts {
                    Thread.sleep(forTimeInterval: [0.05, 0.15, 0.4][min(i, 2)])
                }
            }
        }
        BugWatchRuntime.shared.capture(kind: .failedSave, detail: last?.localizedDescription ?? "save failed", mitigate: true)
        return false
    }
}

@MainActor
final class BugWatchRuntime {
    static let shared = BugWatchRuntime()
    static let shareKey = InlySettingsKey.shareDiagnostics.rawValue
    static let preferBasicKey = InlySettingsKey.preferBasicUntil.rawValue

    private var installed = false
    private var metricSink: BugWatchMetricSink?
    private var pendingBug = BugWatchEngine.ChatBug()
    private weak var context: ModelContext?

    /// Drops a half-built bug report held in memory. Delete all my data calls this.
    func discardDraft() {
        pendingBug = BugWatchEngine.ChatBug()
    }

    var shareDiagnostics: Bool {
        get { UserDefaults.standard.bool(forKey: Self.shareKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.shareKey) }
    }

    static var prefersBasicMode: Bool {
        let until = UserDefaults.standard.double(forKey: preferBasicKey)
        return until > Date().timeIntervalSince1970
    }

    static func preferBasic(for interval: TimeInterval = 15 * 60) {
        UserDefaults.standard.set(Date().timeIntervalSince1970 + interval, forKey: preferBasicKey)
    }

    func attach(_ context: ModelContext) {
        self.context = context
    }

    func install() {
        guard !installed else { return }
        installed = true
        #if canImport(MetricKit)
        let sink = BugWatchMetricSink()
        metricSink = sink
        MXMetricManager.shared.add(sink)
        #endif
        HangProbe.shared.onLongHang = { [weak self] ms in
            Task { @MainActor in
                self?.capture(kind: .hang, detail: String(format: "main-thread hang %.0f ms", ms), mitigate: true)
            }
        }
    }

    func capture(kind: BugWatchEngine.Kind, detail: String, mitigate: Bool, screen: String = "") {
        let action = mitigate ? BugWatchEngine.mitigate(kind) : .none
        apply(action, kind: kind)
        let line = BugWatchEngine.notice(for: action, kind: kind) ?? ""
        // The insert, prune and save run on a background context, so logging a
        // hang never adds a second hang on the main thread.
        let writer = context.map { BugWatchWriter.shared(for: $0.container) }
        if let writer {
            let event = BugWatchWriter.Event(kind: kind.rawValue, mitigation: action.rawValue, notice: line, detail: InlyShield.redact(detail), fixed: action != .none)
            let reportFailure = kind != .failedSave
            let maxReports = BugWatchEngine.maxReports
            Task.detached(priority: .utility) {
                let saved = await writer.record(event, maxReports: maxReports)
                if !saved && reportFailure {
                    await MainActor.run {
                        BugWatchRuntime.shared.capture(kind: .failedSave, detail: "background save failed", mitigate: true)
                    }
                }
            }
        }
        if !line.isEmpty {
            NotificationCenter.default.post(name: .inlyBugNotice, object: nil, userInfo: ["text": line])
        }
        if action == .resetViewState {
            let report = BugWatchEngine.makeReport(
                kind: kind,
                title: line.isEmpty ? kind.rawValue : line,
                steps: "Detected a stuck or hung UI and reset local view state. No user content was deleted.",
                screen: screen,
                build: Self.buildNumber,
                device: Self.deviceName,
                os: Self.osName,
                logs: [InlyShield.redact(detail)],
                mitigation: action,
                notice: line
            )
            if let writer {
                let entry = BugWatchWriter.Entry(id: UUID(uuidString: report.id) ?? UUID(), date: report.created, title: report.title, kind: report.kind.rawValue, screen: report.screen, json: report.json, markdown: report.markdown)
                let maxReports = BugWatchEngine.maxReports
                Task.detached(priority: .utility) { _ = await writer.record(entry, maxReports: maxReports) }
            }
        }
    }

    func apply(_ action: BugWatchEngine.Mitigation, kind: BugWatchEngine.Kind) {
        switch action {
        case .resetViewState:
            // Nothing listened for a general "reset stuck UI" notice, so it is no
            // longer posted. The stuck tray still resets the composer.
            if kind == .stuckTray {
                NotificationCenter.default.post(name: .inlyResetComposer, object: nil)
            }
        case .rebuildCache:
            rebuildLocalCache()
        case .fallbackBasic:
            Self.preferBasic()
        case .requestPermission:
            NotificationCenter.default.post(name: .inlyRerequestPermission, object: nil)
        case .retrySave, .none, .askBeforeClear:
            break
        }
    }

    /// Never wipes chats, journal, Health, or lessons. Only drops leftover temp previews.
    private func rebuildLocalCache() {
        MediaPreview.sweepLeftovers()
    }

    func save(_ report: BugWatchEngine.Report) {
        guard let context else { return }
        let id = UUID(uuidString: report.id) ?? UUID()
        context.insert(BugReportEntry(id: id, date: report.created, title: report.title, kind: report.kind.rawValue, screen: report.screen, json: report.json, markdown: report.markdown))
        prune(in: context)
        _ = BugWatchSave.commit(context)
    }

    func handleChatBug(user text: String, screen: String = "") -> BugWatchEngine.ChatBug.Step {
        let step = pendingBug.ingest(text, screen: screen, build: Self.buildNumber, device: Self.deviceName, os: Self.osName)
        if case .ready(let report) = step {
            save(report)
        }
        return step
    }

    func toolError(_ message: String) {
        capture(kind: .toolError, detail: message, mitigate: false)
    }

    func healthError(_ message: String) {
        capture(kind: .healthError, detail: message, mitigate: false)
    }

    func modelFailure(_ message: String) {
        capture(kind: .modelFailure, detail: message, mitigate: true)
    }

    func missingPermission(_ name: String) {
        capture(kind: .missingPermission, detail: name, mitigate: true, screen: name)
    }

    private func prune(in context: ModelContext) {
        let reports = (try? context.fetch(FetchDescriptor<BugReportEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        if reports.count > BugWatchEngine.maxReports {
            for extra in reports[BugWatchEngine.maxReports...] { context.delete(extra) }
        }
        let events = (try? context.fetch(FetchDescriptor<BugEvent>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        if events.count > 200 {
            for extra in events[200...] { context.delete(extra) }
        }
    }

    static func clear(in context: ModelContext) {
        try? context.delete(model: BugEvent.self)
        try? context.delete(model: BugReportEntry.self)
        _ = BugWatchSave.commit(context)
    }

    static var buildNumber: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? BugWatchEngine.bundleBuild
    }

    static var deviceName: String {
        #if canImport(UIKit)
        var info = utsname()
        uname(&info)
        let machine = withUnsafePointer(to: &info.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) { String(cString: $0) }
        }
        return machine.isEmpty ? UIDevice.current.model : machine
        #else
        return "Mac"
        #endif
    }

    static var osName: String {
        #if canImport(UIKit)
        "iOS \(UIDevice.current.systemVersion)"
        #else
        "macOS"
        #endif
    }
}

/// Writes BugWatch diagnostics off the main thread, one at a time, through its
/// own ModelContext on the app's container. The main context picks the rows up
/// when this one saves.
actor BugWatchWriter {
    struct Event: Sendable {
        let kind: String
        let mitigation: String
        let notice: String
        let detail: String
        let fixed: Bool
    }

    struct Entry: Sendable {
        let id: UUID
        let date: Date
        let title: String
        let kind: String
        let screen: String
        let json: String
        let markdown: String
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var current: (ObjectIdentifier, BugWatchWriter)?

    nonisolated static func shared(for container: ModelContainer) -> BugWatchWriter {
        lock.lock(); defer { lock.unlock() }
        let key = ObjectIdentifier(container)
        if let current, current.0 == key { return current.1 }
        let writer = BugWatchWriter(container: container)
        current = (key, writer)
        return writer
    }

    private let context: ModelContext

    private init(container: ModelContainer) {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        self.context = context
    }

    func record(_ e: Event, maxReports: Int) -> Bool {
        context.insert(BugEvent(kind: e.kind, mitigation: e.mitigation, notice: e.notice, detail: e.detail, fixed: e.fixed))
        return finish(maxReports: maxReports)
    }

    func record(_ e: Entry, maxReports: Int) -> Bool {
        context.insert(BugReportEntry(id: e.id, date: e.date, title: e.title, kind: e.kind, screen: e.screen, json: e.json, markdown: e.markdown))
        return finish(maxReports: maxReports)
    }

    private func finish(maxReports: Int) -> Bool {
        let reports = (try? context.fetch(FetchDescriptor<BugReportEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        if reports.count > maxReports {
            for extra in reports[maxReports...] { context.delete(extra) }
        }
        let events = (try? context.fetch(FetchDescriptor<BugEvent>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        if events.count > 200 {
            for extra in events[200...] { context.delete(extra) }
        }
        for i in 0..<3 {
            do {
                try context.save()
                return true
            } catch {
                if i < 2 { Thread.sleep(forTimeInterval: [0.05, 0.15][i]) }
            }
        }
        context.rollback()
        return false
    }
}

#if canImport(MetricKit)
/// MetricKit calls these on its own background queue, so the sink must not be
/// main-actor isolated (the project defaults to MainActor). Otherwise Swift's
/// executor check traps the moment a payload arrives, which happens at launch
/// after any earlier crash, so the app crashed on every open.
nonisolated final class BugWatchMetricSink: NSObject, MXMetricManagerSubscriber {
    func didReceive(_ payloads: [MXMetricPayload]) {
        let raw = payloads.map { payload in
            let hangs = payload.applicationResponsivenessMetrics.map { String(describing: $0) } ?? "0"
            return "metric hang-histogram \(hangs)"
        }
        Task { @MainActor in
            let summary = raw.map { InlyShield.redact($0) }.joined(separator: "; ")
            BugWatchRuntime.shared.capture(kind: .metricKit, detail: summary.isEmpty ? "metric payload" : summary, mitigate: false)
        }
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let summary = payloads.map { payload in
            let crashes = payload.crashDiagnostics?.count ?? 0
            let hangs = payload.hangDiagnostics?.count ?? 0
            return "diagnostics crashes=\(crashes) hangs=\(hangs)"
        }.joined(separator: "; ")
        Task { @MainActor in
            BugWatchRuntime.shared.capture(kind: .metricKit, detail: summary, mitigate: false)
        }
    }
}
#endif

struct BugWatchView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \BugEvent.date, order: .reverse) private var events: [BugEvent]
    @Query(sort: \BugReportEntry.date, order: .reverse) private var reports: [BugReportEntry]
    @State private var shareOn = BugWatchRuntime.shared.shareDiagnostics
    @State private var confirmClear = false

    var body: some View {
        List {
            Section {
                ErrorShareSparkline(values: SessionErrorMetric.load())
                if let latest = SessionErrorMetric.load().last {
                    Text("Sessions with a failed turn: \(Int((latest * 100).rounded()))% recently, on this iPhone.")
                        .font(.inly(13))
                        .foregroundStyle(HubTheme.muted)
                } else {
                    Text("No session error samples yet.")
                        .font(.inly(13))
                        .foregroundStyle(HubTheme.muted)
                }
                Toggle("Share diagnostics", isOn: $shareOn)
                    .tint(HubTheme.mark)
                    .onChange(of: shareOn) { _, on in
                        BugWatchRuntime.shared.shareDiagnostics = on
                    }
                Text("Off by default. When this is on, you can share a saved report with the system share sheet. Nothing is sent automatically.")
                    .font(.inly(13))
                    .foregroundStyle(HubTheme.muted)
            } header: {
                Text("Sharing")
            }
            .listRowBackground(Color.white.opacity(0.04))

            Section {
                if events.isEmpty {
                    Text("No issues have been caught yet.")
                        .font(.inly(15))
                        .foregroundStyle(HubTheme.muted)
                } else {
                    ForEach(events) { event in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(event.fixed ? (event.notice.isEmpty ? "Caught and fixed" : event.notice) : "Logged")
                                .font(.inly(16, weight: .medium))
                                .foregroundStyle(HubTheme.fg)
                            Text("\(BugWatchEngine.plainKind(event.kind)) · \(event.date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.inly(13))
                                .foregroundStyle(HubTheme.muted)
                        }
                    }
                }
            } header: {
                Text("Caught and fixed")
            }
            .listRowBackground(Color.white.opacity(0.04))

            Section {
                if reports.isEmpty {
                    Text("No reports saved on this iPhone.")
                        .font(.inly(15))
                        .foregroundStyle(HubTheme.muted)
                } else {
                    ForEach(reports) { report in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(report.title)
                                .font(.inly(16, weight: .medium))
                                .foregroundStyle(HubTheme.fg)
                            Text("\(BugWatchEngine.plainKind(report.kind)) · \(report.date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.inly(13))
                                .foregroundStyle(HubTheme.muted)
                            if shareOn {
                                // Private diagnostics: text only, never a link (InlyShareKind.diagnostics).
                                InlyShareButton(item: InlyShareItem(kind: .diagnostics, publicID: "report",
                                                                    title: String(localized: "Inly SI bug report"), caption: report.title,
                                                                    plainText: report.markdown)) {
                                    Text("Share")
                                        .font(.inly(15, weight: .medium))
                                        .foregroundStyle(HubTheme.caret)
                                }
                                .buttonStyle(.plain)
                            } else {
                                Text("Turn on Share diagnostics to share this report.")
                                    .font(.inly(13))
                                    .foregroundStyle(HubTheme.muted)
                            }
                        }
                    }
                }
            } header: {
                Text("Saved reports")
            }
            .listRowBackground(Color.white.opacity(0.04))

            if !events.isEmpty || !reports.isEmpty {
                Section {
                    Button("Clear diagnostics", role: .destructive) { confirmClear = true }
                        .foregroundStyle(HubTheme.mark)
                }
                .listRowBackground(Color.white.opacity(0.04))
            }
        }
        .scrollContentBackground(.hidden)
        .background(HubTheme.bg)
        .navigationTitle("Diagnostics")
        .navigationBarTitleDisplayMode(.large)
        .confirmationDialog("Clear diagnostics on this iPhone?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear diagnostics", role: .destructive) { HubHaptics.warning(); SessionErrorMetric.clear(); BugWatchRuntime.clear(in: context) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes caught issues and saved reports. Your chats, journal, and lessons stay as they are.")
        }
    }
}


enum SessionErrorMetric {
    private static let key = InlySettingsKey.sessionErrorShares.rawValue
    private static let dayKey = InlySettingsKey.sessionErrorDay.rawValue

    static func record(sessionHadError: Bool) {
        var series = load()
        let today = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        let lastDay = UserDefaults.standard.double(forKey: dayKey)
        if lastDay != today {
            series.append(sessionHadError ? 1 : 0)
            UserDefaults.standard.set(today, forKey: dayKey)
        } else if !series.isEmpty {
            // Running share for the day: blend toward the new observation.
            let prev = series[series.count - 1]
            series[series.count - 1] = (prev * 0.85) + (sessionHadError ? 0.15 : 0)
        } else {
            series = [sessionHadError ? 1 : 0]
            UserDefaults.standard.set(today, forKey: dayKey)
        }
        if series.count > 14 { series = Array(series.suffix(14)) }
        UserDefaults.standard.set(series, forKey: key)
    }

    static func load() -> [Double] {
        (UserDefaults.standard.array(forKey: key) as? [Double]) ?? []
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
        UserDefaults.standard.removeObject(forKey: dayKey)
    }
}

struct ErrorShareSparkline: View {
    var values: [Double]

    var body: some View {
        Canvas { ctx, size in
            guard values.count > 1, size.width > 0, size.height > 0 else {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height * 0.8))
                path.addLine(to: CGPoint(x: size.width, y: size.height * 0.8))
                ctx.stroke(path, with: .color(HubTheme.muted.opacity(0.5)), lineWidth: 1)
                return
            }
            let maxY = max(values.max() ?? 0, 0.05)
            var path = Path()
            for (i, value) in values.enumerated() {
                let x = size.width * CGFloat(i) / CGFloat(values.count - 1)
                let y = size.height - (CGFloat(value / maxY) * (size.height - 2) + 1)
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            ctx.stroke(path, with: .color(HubTheme.caret), lineWidth: 1.5)
        }
        .frame(height: 36)
        .accessibilityLabel("Share of sessions with an error, last \(values.count) days")
    }
}
