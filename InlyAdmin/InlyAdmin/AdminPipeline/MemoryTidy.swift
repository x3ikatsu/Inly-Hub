// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Nightly on-device tidy of Inly SI memory notes for Inly Admin. Drops passed dates,
// merges duplicates and contradictions (keeps the newest), ranks salience.
// Everything stays on this iPhone. Removed notes are copied to a reversible log first.
// Never wipes Ry's data. Admin-only.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import BackgroundTasks
import Foundation
import SwiftData
import SwiftUI

struct MemoryNoteSnapshot: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var text: String
    var sourceRef: String
    var createdAt: Date
    var lastConfirmedAt: Date
}

struct MemoryTidyBackupEntry: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var runId: UUID
    var at: Date
    var action: String          // expired, merged-duplicate, merged-contradiction
    var note: MemoryNoteSnapshot
    var keptNoteId: UUID?
    var reversible: Bool
}

struct MemoryTidySummary: Codable, Equatable, Sendable {
    var runId: UUID
    var at: Date
    var reason: String          // nightly, manual, preview
    var scanned: Int
    var expired: Int
    var mergedDuplicates: Int
    var mergedContradictions: Int
    var ranked: Int
    var applied: Bool
    var line: String
}

struct MemoryTidyPlan: Equatable {
    static func == (lhs: MemoryTidyPlan, rhs: MemoryTidyPlan) -> Bool {
        guard lhs.expired == rhs.expired, lhs.merges == rhs.merges, lhs.ranked.count == rhs.ranked.count else { return false }
        return zip(lhs.ranked, rhs.ranked).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
    }

    var expired: [MemoryNoteSnapshot]
    var merges: [Merge]
    var ranked: [(MemoryNoteSnapshot, Double)]

    struct Merge: Equatable {
        var drop: MemoryNoteSnapshot
        var keep: MemoryNoteSnapshot
        var reason: String      // duplicate, contradiction
    }

    var droppedCount: Int { expired.count + merges.count }
}

enum MemoryTidyEngine {
    /// Event-like cues. Without one of these, a past date in a fact is left alone.
    private static let eventCues = [
        "on ", "by ", "until ", "till ", "due ", "deadline", "meeting", "appointment",
        "remind", "session at", "call at", "flight", "expires", "expired", "was on",
        "ended", "ends ", "going on ", "scheduled",
    ]

    static func plan(notes: [MemoryNoteSnapshot], now: Date = .now, calendar: Calendar = .current) -> MemoryTidyPlan {
        var expired: [MemoryNoteSnapshot] = []
        var keepers: [MemoryNoteSnapshot] = []
        for n in notes {
            if isExpired(n, now: now, calendar: calendar) { expired.append(n) }
            else { keepers.append(n) }
        }

        var merges: [MemoryTidyPlan.Merge] = []
        var remaining = keepers.sorted { $0.lastConfirmedAt > $1.lastConfirmedAt }
        var i = 0
        while i < remaining.count {
            var j = i + 1
            while j < remaining.count {
                if let reason = mergeReason(remaining[i], remaining[j]) {
                    // remaining[i] is newer (sorted desc). Drop the older one.
                    merges.append(.init(drop: remaining[j], keep: remaining[i], reason: reason))
                    remaining.remove(at: j)
                    continue
                }
                j += 1
            }
            i += 1
        }

        let ranked = remaining
            .map { ($0, salience($0, now: now)) }
            .sorted { $0.1 > $1.1 }
        return MemoryTidyPlan(expired: expired, merges: merges, ranked: ranked)
    }

    static func isExpired(_ note: MemoryNoteSnapshot, now: Date, calendar: Calendar) -> Bool {
        guard let date = expiryDate(in: note.text, now: now, calendar: calendar) else { return false }
        return date < calendar.startOfDay(for: now)
    }

    static func expiryDate(in text: String, now: Date, calendar: Calendar) -> Date? {
        let lowered = " " + text.lowercased() + " "
        let hasCue = eventCues.contains { lowered.contains($0) }
        guard hasCue else { return nil }

        let types: NSTextCheckingResult.CheckingType = .date
        guard let detector = try? NSDataDetector(types: types.rawValue) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        let matches = detector.matches(in: text, options: [], range: range)
        var candidates: [Date] = []
        for m in matches {
            guard let date = m.date else { continue }
            // Ignore year-only or very old "since 2019" style facts: require a calendar day in the last 5 years,
            // or any future/past day that isn't more than 5 years ago.
            let years = calendar.dateComponents([.year], from: date, to: now).year ?? 0
            if years > 5 { continue }
            // If the match is a time today, don't treat it as expired.
            if calendar.isDate(date, inSameDayAs: now) { continue }
            candidates.append(date)
        }
        // The latest mentioned date is the one that matters for "until Friday" style notes.
        return candidates.max()
    }

    static func mergeReason(_ a: MemoryNoteSnapshot, _ b: MemoryNoteSnapshot) -> String? {
        let ta = normalize(a.text)
        let tb = normalize(b.text)
        if ta.isEmpty || tb.isEmpty { return nil }
        if ta == tb { return "duplicate" }
        let ja = jaccard(words(ta), words(tb))
        if ja >= 0.75 { return "duplicate" }
        if contradicts(a.text, b.text) { return "contradiction" }
        return nil
    }

    static func salience(_ note: MemoryNoteSnapshot, now: Date) -> Double {
        let days = max(0, now.timeIntervalSince(note.lastConfirmedAt) / 86_400)
        var score = 1.0 / (1.0 + days / 14.0) * 40
        let t = note.text
        let lower = t.lowercased()
        if ["calms", "prefer", "like ", "i like", "helps me", "i want", "i don't", "i do not"].contains(where: { lower.contains($0) }) {
            score += 18
        }
        if t.range(of: #"[A-Z][a-z]+"#, options: .regularExpression) != nil { score += 8 }
        if t.range(of: #"[0-9]"#, options: .regularExpression) != nil { score += 4 }
        let len = t.count
        if len >= 24 { score += 6 }
        if len < 8 { score -= 6 }
        if lower.hasPrefix("um ") || lower.hasPrefix("idk") { score -= 8 }
        return score
    }

    static func line(for plan: MemoryTidyPlan, applied: Bool, scanned: Int) -> String {
        let dups = plan.merges.filter { $0.reason == "duplicate" }.count
        let cons = plan.merges.filter { $0.reason == "contradiction" }.count
        if plan.droppedCount == 0 {
            if scanned == 0 { return "No memory notes yet. Nothing was changed." }
            return "Looked at \(scanned) note\(scanned == 1 ? "" : "s"). Nothing to drop or merge."
        }
        var bits: [String] = []
        if plan.expired.count == 1 { bits.append("dropped 1 expired note") }
        else if plan.expired.count > 1 { bits.append("dropped \(plan.expired.count) expired notes") }
        if dups == 1 { bits.append("merged 1 duplicate") }
        else if dups > 1 { bits.append("merged \(dups) duplicates") }
        if cons == 1 { bits.append("merged 1 contradiction") }
        else if cons > 1 { bits.append("merged \(cons) contradictions") }
        let verb = applied ? "Tidied" : "Would tidy"
        return "\(verb): \(bits.joined(separator: ", ")). Ranked \(plan.ranked.count) note\(plan.ranked.count == 1 ? "" : "s"). A copy of anything removed is in the reversible log."
    }

    private static func normalize(_ raw: String) -> String {
        let folded = raw.lowercased().replacingOccurrences(of: "’", with: "'")
        let chars = folded.map { $0.isLetter || $0.isNumber || $0.isWhitespace ? $0 : " " }
        return String(chars).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private static func words(_ s: String) -> Set<String> {
        Set(s.split(separator: " ").map(String.init).filter { $0.count > 1 })
    }

    private static func jaccard(_ a: Set<String>, _ b: Set<String>) -> Double {
        if a.isEmpty && b.isEmpty { return 1 }
        let inter = a.intersection(b).count
        let union = a.union(b).count
        guard union > 0 else { return 0 }
        return Double(inter) / Double(union)
    }

    /// Conservative: only obvious opposing claims about the same subject.
    static func contradicts(_ aRaw: String, _ bRaw: String) -> Bool {
        let a = normalize(aRaw)
        let b = normalize(bRaw)
        if a == b { return false }
        let pairs = [
            ("i live in ", "i live in "),
            ("i work at ", "i work at "),
            ("i work in ", "i work in "),
            ("my name is ", "my name is "),
            ("i am in ", "i am in "),
        ]
        for (pa, pb) in pairs {
            if let va = value(after: pa, in: a), let vb = value(after: pb, in: b), va != vb, !va.isEmpty, !vb.isEmpty {
                return true
            }
        }
        // "X calms me" vs "X stresses me" / "X does not calm me"
        if let xa = trailingSubject(a, cue: " calms me"), let xb = trailingSubject(b, cue: " calms me") {
            if xa == xb { return false }
        }
        if let subj = trailingSubject(a, cue: " calms me"),
           (b.contains("\(subj) stresses me") || b.contains("\(subj) does not calm me") || b.contains("\(subj) doesnt calm me")) {
            return true
        }
        if let subj = trailingSubject(b, cue: " calms me"),
           (a.contains("\(subj) stresses me") || a.contains("\(subj) does not calm me") || a.contains("\(subj) doesnt calm me")) {
            return true
        }
        if let xa = likeSubject(a), let xb = likeSubject(b), xa.subject == xb.subject, xa.likes != xb.likes {
            return true
        }
        return false
    }

    private static func value(after prefix: String, in text: String) -> String? {
        guard let r = text.range(of: prefix) else { return nil }
        let rest = text[r.upperBound...].split(separator: " ").prefix(4).joined(separator: " ")
        return rest.isEmpty ? nil : rest
    }

    private static func trailingSubject(_ text: String, cue: String) -> String? {
        guard let r = text.range(of: cue) else { return nil }
        let head = text[..<r.lowerBound].split(separator: " ").suffix(4).joined(separator: " ")
        return head.isEmpty ? nil : head
    }

    private static func likeSubject(_ text: String) -> (subject: String, likes: Bool)? {
        let likesCues = ["i like ", "i love "]
        let notCues = ["i do not like ", "i dont like ", "i don't like ", "i hate "]
        // normalize already folded don't -> we replaced ’ but not "don't" to dont. "i don't like" after normalize keeps the apostrophe as space? 
        // normalize turns non-letter into space, so "don't" -> "don t". Handle both.
        for c in notCues + ["i do not like ", "i don t like "] {
            if let r = text.range(of: c) {
                let subj = text[r.upperBound...].split(separator: " ").prefix(4).joined(separator: " ")
                if !subj.isEmpty { return (subj, false) }
            }
        }
        for c in likesCues {
            if let r = text.range(of: c) {
                let subj = text[r.upperBound...].split(separator: " ").prefix(4).joined(separator: " ")
                if !subj.isEmpty { return (subj, true) }
            }
        }
        return nil
    }
}

@MainActor
@Observable
final class MemoryTidyStore {
    static let shared = MemoryTidyStore()
    static var taskId: String { AdminProactiveRuntime.tidyTaskId }

    private(set) var lastSummary: MemoryTidySummary?
    private(set) var backup: [MemoryTidyBackupEntry] = []
    private(set) var running = false
    private(set) var restoreMessage: String?

    private let summaryKey = "inly.admin.memoryTidy.summary.v1"
    private var backupURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = dir.appendingPathComponent("InlyAdmin", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("memory-tidy-log.json")
    }

    init() {
        load()
    }

    var lastLine: String {
        lastSummary?.line ?? "No tidy has run yet. It runs on this iPhone at night, while it's charging and idle."
    }

    func install() {
        AdminProactiveRuntime.install()
    }

    static func schedule() {
        AdminProactiveRuntime.schedule()
    }

    @discardableResult
    func run(reason: String, apply: Bool, now: Date = .now) -> MemoryTidySummary {
        running = true
        defer { running = false }
        let context = ModelContext(InlyStore.container)
        let notes = MemoryNoteStore.all(in: context).map {
            MemoryNoteSnapshot(id: $0.id, text: $0.text, sourceRef: $0.sourceRef, createdAt: $0.createdAt, lastConfirmedAt: $0.lastConfirmedAt)
        }
        let plan = MemoryTidyEngine.plan(notes: notes, now: now)
        let runId = UUID()
        var applied = false
        if apply, plan.droppedCount > 0 {
            var entries: [MemoryTidyBackupEntry] = []
            let at = now
            for n in plan.expired {
                entries.append(MemoryTidyBackupEntry(id: UUID(), runId: runId, at: at, action: "expired", note: n, keptNoteId: nil, reversible: true))
            }
            for m in plan.merges {
                entries.append(MemoryTidyBackupEntry(id: UUID(), runId: runId, at: at, action: "merged-\(m.reason)", note: m.drop, keptNoteId: m.keep.id, reversible: true))
            }
            // Write the reversible log BEFORE deleting anything.
            backup.insert(contentsOf: entries, at: 0)
            persistBackup()
            let live = MemoryNoteStore.all(in: context)
            for entry in entries {
                if let row = live.first(where: { $0.id == entry.note.id }) {
                    context.delete(row)
                }
            }
            try? context.save()
            applied = true
        }
        let dups = plan.merges.filter { $0.reason == "duplicate" }.count
        let cons = plan.merges.filter { $0.reason == "contradiction" }.count
        let summary = MemoryTidySummary(
            runId: runId,
            at: now,
            reason: reason,
            scanned: notes.count,
            expired: plan.expired.count,
            mergedDuplicates: dups,
            mergedContradictions: cons,
            ranked: plan.ranked.count,
            applied: applied || plan.droppedCount == 0,
            line: MemoryTidyEngine.line(for: plan, applied: apply, scanned: notes.count)
        )
        lastSummary = summary
        persistSummary()
        return summary
    }

    func restoreLastRun() {
        guard let summary = lastSummary else {
            restoreMessage = "Nothing to restore."
            return
        }
        let batch = backup.filter { $0.runId == summary.runId && $0.reversible }
        guard !batch.isEmpty else {
            restoreMessage = "The last tidy did not remove any notes."
            return
        }
        let context = ModelContext(InlyStore.container)
        var restored = 0
        for entry in batch {
            let existing = MemoryNoteStore.all(in: context)
            if existing.contains(where: { $0.id == entry.note.id }) { continue }
            let note = MemoryNote(
                id: entry.note.id,
                text: entry.note.text,
                sourceRef: entry.note.sourceRef,
                createdAt: entry.note.createdAt,
                lastConfirmedAt: entry.note.lastConfirmedAt
            )
            context.insert(note)
            restored += 1
        }
        try? context.save()
        restoreMessage = restored == 0
            ? "Those notes were already back."
            : "Restored \(restored) note\(restored == 1 ? "" : "s") from the last tidy. Nothing else was changed."
    }

    func seedDemoIfAsked() {
        #if DEBUG && targetEnvironment(simulator)
        guard UserDefaults.standard.bool(forKey: "inlyAdminSeedProactive") else { return }
        if lastSummary != nil { return }
        let runId = UUID()
        let at = Date().addingTimeInterval(-6 * 60 * 60)
        lastSummary = MemoryTidySummary(
            runId: runId,
            at: at,
            reason: "nightly",
            scanned: 8,
            expired: 1,
            mergedDuplicates: 2,
            mergedContradictions: 0,
            ranked: 5,
            applied: true,
            line: "Tidied: dropped 1 expired note, merged 2 duplicates. Ranked 5 notes. A copy of anything removed is in the reversible log."
        )
        let sample = MemoryNoteSnapshot(
            id: UUID(),
            text: "Dentist appointment on Nov 10, 2026",
            sourceRef: "chat:demo",
            createdAt: at.addingTimeInterval(-86_400 * 10),
            lastConfirmedAt: at.addingTimeInterval(-86_400 * 8)
        )
        backup = [
            MemoryTidyBackupEntry(id: UUID(), runId: runId, at: at, action: "expired", note: sample, keptNoteId: nil, reversible: false)
        ]
        persistSummary()
        // Intentionally not writing the demo backup to disk, so Restore cannot invent notes.
        #endif
    }

    private func load() {
        if let d = UserDefaults.standard.data(forKey: summaryKey),
           let s = try? AdminCoding.decode(MemoryTidySummary.self, d) {
            lastSummary = s
        }
        if let d = try? Data(contentsOf: backupURL),
           let list = try? AdminCoding.decode([MemoryTidyBackupEntry].self, d) {
            backup = list
        }
    }

    private func persistSummary() {
        if let s = lastSummary, let d = try? AdminCoding.encode(s) {
            UserDefaults.standard.set(d, forKey: summaryKey)
        }
    }

    private func persistBackup() {
        guard let d = try? AdminCoding.encode(backup) else { return }
        try? d.write(to: backupURL, options: [.atomic, .completeFileProtection])
    }
}

/// Registers the nightly tidy. Called from InlyHubApp under `#if INLY_ADMIN` at launch.
/// Must run during app init, before launch finishes.
enum AdminProactiveRuntime {
    static let tidyTaskId = "com.inly.admin.memoryTidy"

    static func install() {
        // 271077: the launch handler used to run on BGTaskScheduler's own queue while this closure
        // is MainActor-isolated (the target's default), so Swift's isolation check killed the app
        // (SIGTRAP) the moment iOS woke it for the nightly task. Run it on the main queue.
        BGTaskScheduler.shared.register(forTaskWithIdentifier: tidyTaskId, using: .main) { task in
            guard let task = task as? BGProcessingTask else { return }
            task.expirationHandler = { @Sendable in
                nonisolated(unsafe) let expired = task
                expired.setTaskCompleted(success: false)
            }
            Task { @MainActor in
                MemoryTidyStore.shared.run(reason: "nightly", apply: true)
                schedule()
                task.setTaskCompleted(success: true)
            }
        }
        schedule()
        // Heavy-run Live Activity keeper: background refresh is runtime too (HeavyRunKeeper.swift).
        BGTaskScheduler.shared.register(forTaskWithIdentifier: heavyRunTaskId, using: .main) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            task.expirationHandler = { @Sendable in
                nonisolated(unsafe) let expired = task
                expired.setTaskCompleted(success: false)
            }
            Task { @MainActor in
                TestRunLiveController.shared.kick()
                try? await Task.sleep(for: .seconds(3))
                scheduleHeavyRunRefresh()
                task.setTaskCompleted(success: true)
            }
        }
        scheduleHeavyRunRefresh()
    }

    static let heavyRunTaskId = "com.inly.admin.heavyRunRenew"

    /// iOS decides when (often 15+ min apart); this only asks.
    static func scheduleHeavyRunRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: heavyRunTaskId)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        BGTaskScheduler.shared.submitTaskRequest(req) { _ in }
    }

    static func schedule() {
        let req = BGProcessingTaskRequest(identifier: tidyTaskId)
        req.requiresExternalPower = true
        req.requiresNetworkConnectivity = false
        req.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        BGTaskScheduler.shared.submitTaskRequest(req) { _ in }
    }
}

struct MemoryTidySection: View {
    @State private var store = MemoryTidyStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("LAST TIDY")
                .font(AdminTheme.text(11, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(AdminTheme.lineHot)
            Text(store.lastLine)
                .font(AdminTheme.text(13))
                .foregroundStyle(AdminTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            if let s = store.lastSummary {
                Text(Self.stamp(s.at) + " · " + (s.applied ? "applied on this iPhone" : "not applied") + " · \(s.scanned) scanned")
                    .font(AdminTheme.mono(11))
                    .foregroundStyle(AdminTheme.muted)
            }
            Text("Runs at night while this iPhone is charging and idle. Nothing leaves the device.")
                .font(AdminTheme.text(12))
                .foregroundStyle(AdminTheme.dim)
            HStack(spacing: 10) {
                Button {
                    store.run(reason: "manual", apply: true)
                } label: {
                    Text(store.running ? "Tidying…" : "Run tidy now")
                        .font(AdminTheme.text(13, weight: .semibold))
                }
                .disabled(store.running)
                .buttonStyle(.plain)
                .foregroundStyle(AdminTheme.lineHot)
                Button { store.restoreLastRun() } label: {
                    Text("Restore last tidy")
                        .font(AdminTheme.text(13, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(AdminTheme.fg)
                .disabled(store.lastSummary == nil || store.backup.filter { $0.reversible && $0.runId == store.lastSummary?.runId }.isEmpty)
            }
            if let msg = store.restoreMessage, !msg.isEmpty {
                Text(msg)
                    .font(AdminTheme.text(12))
                    .foregroundStyle(AdminTheme.muted)
            }
        }
        .accessibilityIdentifier("admin.memoryTidy")
    }

    private static func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "MMM d, h:mm a"
        return f.string(from: date) + " ET"
    }
}
