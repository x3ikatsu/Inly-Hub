// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public Hub only. One encrypted record in the person's private iCloud database.
// The backup key lives in iCloud Keychain. A Recovery Key unwraps a copy of that key stored in the same record.
// Nothing here is logged.

#if !INLY_ADMIN
import CloudKit
import CryptoKit
import Foundation
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum InlyHubCloudGate {
    enum Verdict: Equatable { case ready, notOnThisBuild, noAccount, waiting }
    static let containerId = "iCloud.com.inly.hub"
    static let plistKey = "InlyHubCloudBackup"

    static var plistAllows: Bool {
        (Bundle.main.object(forInfoDictionaryKey: plistKey) as? Bool) == true
    }

    static func decide(plistAllows: Bool, status: CKAccountStatus?) -> Verdict {
        guard plistAllows, let status else { return .notOnThisBuild }
        switch status {
        case .available: return .ready
        case .noAccount, .restricted: return .noAccount
        case .couldNotDetermine, .temporarilyUnavailable: return .waiting
        @unknown default: return .waiting
        }
    }

    static func current() async -> Verdict {
        guard plistAllows else { return .notOnThisBuild }
        do {
            let status = try await CKContainer(identifier: containerId).accountStatus()
            return decide(plistAllows: true, status: status)
        } catch {
            return .waiting
        }
    }
}

@MainActor
@Observable
final class InlyBackupUI {
    static let shared = InlyBackupUI()
    enum Sheet: Equatable { case notice, restore }
    var sheet: Sheet?
    func refresh() { sheet = InlyHubBackup.sheetToShow }
}

@MainActor
enum InlyHubBackup {
    static let enabledKey = InlySettingsKey.hubBackupEnabled.rawValue
    static let noticeKey = InlySettingsKey.hubBackupNoticeSeen.rawValue
    private static let service = "com.inly.hub.backup"
    private static let account = "backup-key.v1"
    private static let wrapAccount = "backup-recovery-wrap.v1"
    private static let didTryRestore = InlySettingsKey.hubBackupDidTryRestore.rawValue
    private static let highWaterKey = InlySettingsKey.hubBackupHighWater.rawValue
    private static let pendingDeleteKey = InlySettingsKey.hubBackupPendingDelete.rawValue
    private static let pendingEraseKey = InlySettingsKey.hubBackupPendingErase.rawValue
    private static var runID = 0
    private static var deleteGeneration = 0

    enum Phase: Equatable {
        case off, saved, needsSignIn, unavailable, offline, full, waiting, deleting, deleteFailed, needsRecovery, needsNotice, serverNewer
    }

    static var phase: Phase = .off

    static var isEnabled: Bool {
        get {
            migrateStoredChoice()
            return UserDefaults.standard.bool(forKey: enabledKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    /// New installs, and installs that never saw the notice, are off. A person who already opted in stays on.
    static func migrateStoredChoice(_ defaults: UserDefaults = .standard) {
        let stored = defaults.object(forKey: enabledKey) as? Bool
        let seen = defaults.bool(forKey: noticeKey)
        let next = InlyBackupOptIn.migrate(InlyBackupInstall(enabled: stored, noticeSeen: seen))
        if stored != next.enabled { defaults.set(next.enabled, forKey: enabledKey) }
        if seen != next.noticeSeen { defaults.set(next.noticeSeen, forKey: noticeKey) }
    }

    static var noticeSeen: Bool {
        get { UserDefaults.standard.bool(forKey: noticeKey) }
        set { UserDefaults.standard.set(newValue, forKey: noticeKey) }
    }

    static var pendingDelete: Bool {
        get { UserDefaults.standard.bool(forKey: pendingDeleteKey) }
        set { UserDefaults.standard.set(newValue, forKey: pendingDeleteKey) }
    }

    static var pendingErase: Bool {
        get { UserDefaults.standard.bool(forKey: pendingEraseKey) }
        set { UserDefaults.standard.set(newValue, forKey: pendingEraseKey) }
    }

    static var highWater: Int {
        get { UserDefaults.standard.integer(forKey: highWaterKey) }
        set { UserDefaults.standard.set(newValue, forKey: highWaterKey) }
    }

    static var sheetToShow: InlyBackupUI.Sheet? {
        migrateStoredChoice()
        guard InlyHubCloudGate.plistAllows else { return nil }
        if !noticeSeen { return .notice }
        if phase == .needsRecovery { return .restore }
        return nil
    }

    static var statusLine: String {
        switch phase {
        case .off: return String(localized: "Off. Nothing new is copied to iCloud.")
        case .saved: return String(localized: "On. An encrypted copy is in your iCloud.")
        case .needsSignIn: return String(localized: "Sign in to iCloud on this iPhone to keep the encrypted copy.")
        case .unavailable: return String(localized: "This install can't use iCloud backup until it's signed for it.")
        case .offline: return String(localized: "On. The copy will update when you're back online.")
        case .full: return String(localized: "On. iCloud doesn't have room for a new copy.")
        case .waiting: return String(localized: "On. The encrypted copy updates on its own.")
        case .deleting: return String(localized: "Deleting the encrypted copy…")
        case .deleteFailed: return String(localized: "The copy is still in iCloud. We'll try again.")
        case .needsRecovery: return String(localized: "Enter your Recovery Key to bring the encrypted copy back.")
        case .needsNotice: return String(localized: "Off. Nothing is copied until you turn it on.")
        case .serverNewer: return String(localized: "A newer encrypted copy from another device is in iCloud. This iPhone did not overwrite it. iCloud keeps one copy, and a newer save replaces the older one.")
        }
    }

    static func acceptNotice() {
        let choice = InlyBackupOptIn.optIn()
        noticeSeen = choice.noticeSeen
        isEnabled = choice.enabled
        phase = .waiting
        InlyBackupUI.shared.sheet = nil
    }

    static func declineNotice() {
        let choice = InlyBackupOptIn.dismiss()
        noticeSeen = choice.noticeSeen
        isEnabled = choice.enabled
        phase = .off
        InlyBackupUI.shared.sheet = nil
    }

    static func makeRecoveryKey() async -> String? {
        guard isEnabled else { phase = .off; return nil }
        let backup: SymmetricKey
        switch await existingKey(retries: 3) {
        case .success(let key):
            backup = key
        case .failure(.failed):
            phase = .offline
            return nil
        case .failure(.notFound):
            switch await recordPresence() {
            case .yes:
                phase = .needsRecovery
                return nil
            case .unknown:
                phase = .offline
                return nil
            case .no:
                let fresh = InlyBackupCrypto.randomKey()
                let raw = fresh.withUnsafeBytes { Data($0) }
                guard writeItem(account: account, data: raw, synchronizable: true) else { phase = .offline; return nil }
                backup = fresh
            }
        default:
            phase = .offline
            return nil
        }
        let recovery = InlyBackupCrypto.randomKey()
        guard let wrap = InlyBackupCrypto.wrapBackupKey(backup, recovery: recovery) else { return nil }
        guard writeItem(account: wrapAccount, data: wrap, synchronizable: true) else { return nil }
        return InlyBackupCrypto.displayRecoveryKey(recovery)
    }

    static var hasRecoveryWrap: Bool { readItem(account: wrapAccount, synchronizable: true).data != nil }

    /// Opens the private-database record with the Recovery Key and keeps the backup key in iCloud Keychain.
    static func restore(display: String, in context: ModelContext) async -> Bool {
        guard let recovery = InlyBackupCrypto.recoveryKey(from: display) else { return false }
        #if INLY_ZOEY_CHAT
        // A forget may still be owed to the iCloud copy. Finish it first (even when online); refuse if it is still owed,
        // so a Recovery Key restore cannot bring the stale copy back.
        guard await InlyMindMemoryRecoveryRestore.prepare(
            purge: { await purgeStaleCopy(in: context) },
            stillOwed: { pendingMemoryPurge }
        ) else { return false }
        #endif
        guard await InlyHubCloudGate.current() == .ready else { phase = .offline; return false }
        guard case .record(let record) = await fetchRecord() else { return false }
        guard let wrap = record.encryptedValues["wrap"] as? Data,
              let key = InlyBackupCrypto.unwrapBackupKey(wrap, recovery: recovery),
              writeItem(account: account, data: key.withUnsafeBytes { Data($0) }, synchronizable: true) else { return false }
        guard let box = record.encryptedValues["box"] as? Data,
              let rev = record.encryptedValues["rev"] as? Int64,
              let snapshot = InlyBackupCrypto.open(box, key: key, revision: Int(rev)),
              InlyBackupCrypto.accepts(revision: snapshot.revision, highWater: highWater) else { return false }
        apply(snapshot, in: context)
        highWater = snapshot.revision
        markTried()
        phase = .saved
        InlyBackupUI.shared.sheet = nil
        #if !INLY_ADMIN
        InlyOutboundLog.record(capability: "icloud", purpose: String(localized: "Bringing the encrypted copy back"), host: "icloud.com", allowed: true)
        #endif
        return true
    }

    static func backupNow(in context: ModelContext) async {
        if pendingErase { await eraseRemote(); return }
        if pendingDelete { await turnOff(); return }
        #if INLY_ZOEY_CHAT
        // Zoey's memory: a forget is owed to the iCloud copy. Finish that first; it also replaces the stale copy.
        if pendingMemoryPurge { await purgeStaleCopy(in: context); return }
        #endif
        guard InlyBackupCrypto.mayUpload(enabled: isEnabled, noticeSeen: noticeSeen, pendingDelete: pendingDelete) else {
            phase = isEnabled ? .needsNotice : .off
            return
        }
        runID += 1
        let task = UIApplication.shared.beginBackgroundTask(expirationHandler: nil)
        defer { UIApplication.shared.endBackgroundTask(task) }
        let mine = runID
        switch await InlyHubCloudGate.current() {
        case .notOnThisBuild: phase = .unavailable; return
        case .noAccount: phase = .needsSignIn; return
        case .waiting: phase = .offline; return
        case .ready: break
        }
        guard let key = await ensureKey() else { return }
        guard mine == runID, isEnabled, !pendingDelete, !pendingErase else { return }
        InlyForgottenPurge.run(in: context)
        let revision = InlyBackupCrypto.nextRevision(highWater: highWater)
        guard let prefs = InlyVault.exportOpenedPrefs() else { phase = .offline; return }
        let snapshot = capture(in: context, revision: revision, prefs: prefs)
        let presence = await recordPresence()
        if presence == .unknown { phase = .offline; return }
        guard InlyBackupCrypto.shouldUpload(localEmpty: snapshot.isEmpty, serverHasRecord: presence == .yes) else {
            phase = .saved
            return
        }
        let wrap = readItem(account: wrapAccount, synchronizable: true).data
        let sealed = await Task.detached(priority: .utility) { InlyBackupCrypto.seal(snapshot, key: key) }.value
        guard let sealed, mine == runID, isEnabled, !pendingDelete, !pendingErase else { return }
        do {
            let wrote = try await save(box: sealed, wrap: wrap, revision: revision, mine: mine)
            if InlyBackupDecisions.mustDropStaleSave(wrote: wrote, mine: mine, runID: runID, enabled: isEnabled, pendingDelete: pendingDelete, pendingErase: pendingErase) {
                _ = await deleteRecord()
                return
            }
            guard wrote else { return }
            highWater = revision
            phase = .saved
        } catch let kept as KeptServer {
            if kept.revision > highWater { highWater = kept.revision }
            phase = .serverNewer
        } catch let error as CKError {
            await handle(error, box: sealed, wrap: wrap, revision: revision, mine: mine)
        } catch {
            phase = .offline
        }
    }

    static func turnOff() async {
        runID += 1
        deleteGeneration = runID
        isEnabled = false
        pendingDelete = true
        phase = .deleting
        guard await cloudReadyForDelete() else { return }
        for _ in 0..<4 {
            if await deleteRecord() {
                pendingDelete = false
                phase = .off
                return
            }
            try? await Task.sleep(for: .seconds(1))
        }
        phase = .deleteFailed
    }

    /// Delete all my data: remove the server record and the backup key. Do not upload an empty copy.
    static func eraseRemote() async {
        runID += 1
        deleteGeneration = runID
        isEnabled = false
        pendingDelete = true
        pendingErase = true
        phase = .deleting
        guard await cloudReadyForDelete() else { return }
        var removed = false
        for _ in 0..<4 {
            if await deleteRecord() { removed = true; break }
            try? await Task.sleep(for: .seconds(1))
        }
        guard removed else { phase = .deleteFailed; return }
        deleteItem(account: account, synchronizable: true)
        deleteItem(account: wrapAccount, synchronizable: true)
        pendingDelete = false
        pendingErase = false
        phase = .off
    }

    /// When this build has no iCloud container, there is no server copy to delete.
    private static func cloudReadyForDelete() async -> Bool {
        if !InlyHubCloudGate.plistAllows {
            pendingDelete = false
            pendingErase = false
            phase = .off
            return false
        }
        guard await InlyHubCloudGate.current() == .ready else {
            phase = .deleteFailed
            return false
        }
        return true
    }

    static func restoreIfNeeded(in context: ModelContext) async {
        guard isEnabled, noticeSeen, !UserDefaults.standard.bool(forKey: didTryRestore) else { return }
        #if INLY_ZOEY_CHAT
        // A forget is still owed to the iCloud copy: that copy may hold forgotten words, so it is not restored.
        guard !pendingMemoryPurge else { return }
        #endif
        guard await InlyHubCloudGate.current() == .ready else { return }
        let journal = (try? context.fetchCount(FetchDescriptor<JournalEntry>())) ?? 0
        let chats = (try? context.fetchCount(FetchDescriptor<ChatSession>())) ?? 0
        guard journal == 0, chats == 0 else { markTried(); return }
        switch await existingKey(retries: 3) {
        case .failure(.failed):
            return
        case .failure(.notFound):
            switch await recordPresence() {
            case .yes: phase = .needsRecovery
            case .no: markTried()
            case .unknown: break
            }
        case .success(let key):
            switch await fetchRecord() {
            case .missing: markTried()
            case .failed: break
            case .record(let record):
                guard let box = record.encryptedValues["box"] as? Data,
                      let rev = record.encryptedValues["rev"] as? Int64,
                      let snapshot = InlyBackupCrypto.open(box, key: key, revision: Int(rev)),
                      InlyBackupCrypto.accepts(revision: snapshot.revision, highWater: highWater) else { return }
                apply(snapshot, in: context)
                highWater = snapshot.revision
                markTried()
                phase = .saved
                #if !INLY_ADMIN
                InlyOutboundLog.record(capability: "icloud", purpose: String(localized: "Bringing the encrypted copy back"), host: "icloud.com", allowed: true)
                #endif
            }
        default:
            return
        }
    }

    private static func markTried() {
        if InlyBackupDecisions.markRestoreTried(.restored) || InlyBackupDecisions.markRestoreTried(.confirmedNone) {
            UserDefaults.standard.set(true, forKey: didTryRestore)
        }
    }

    private static func ensureKey() async -> SymmetricKey? {
        switch await existingKey(retries: 3) {
        case .success(let key): return key
        case .failure(.failed): phase = .offline; return nil
        case .failure(.notFound):
            switch await recordPresence() {
            case .yes: phase = .needsRecovery; return nil
            case .unknown: phase = .offline; return nil
            case .no:
                let fresh = InlyBackupCrypto.randomKey()
                let raw = fresh.withUnsafeBytes { Data($0) }
                guard writeItem(account: account, data: raw, synchronizable: true) else { phase = .offline; return nil }
                return fresh
            }
        default:
            return nil
        }
    }

    private static func existingKey(retries: Int) async -> Result<SymmetricKey, InlyBackupDecisions.Read> {
        for attempt in 0..<retries {
            let read = readItem(account: account, synchronizable: true)
            switch read.kind {
            case .found:
                guard let data = read.data, data.count == 32 else { return .failure(.failed) }
                return .success(SymmetricKey(data: data))
            case .failed:
                return .failure(.failed)
            case .notFound:
                if attempt + 1 < retries { try? await Task.sleep(for: .seconds(2)) }
            }
        }
        return .failure(.notFound)
    }

    private static func loadExistingKey() -> SymmetricKey? {
        let read = readItem(account: account, synchronizable: true)
        guard read.kind == .found, let data = read.data, data.count == 32 else { return nil }
        return SymmetricKey(data: data)
    }

    private enum Presence { case yes, no, unknown }
    private enum Fetch { case record(CKRecord), missing, failed }

    private static func recordPresence() async -> Presence {
        switch await fetchRecord() {
        case .record: return .yes
        case .missing: return .no
        case .failed: return .unknown
        }
    }

    private static func fetchRecord() async -> Fetch {
        let db = CKContainer(identifier: InlyHubCloudGate.containerId).privateCloudDatabase
        do {
            let record = try await db.record(for: CKRecord.ID(recordName: InlyBackupCrypto.recordName))
            return .record(record)
        } catch let error as CKError where error.code == .unknownItem {
            return .missing
        } catch {
            return .failed
        }
    }

    private struct KeptServer: Error { var revision: Int }

    private static func save(box: Data, wrap: Data?, revision: Int, mine: Int) async throws -> Bool {
        let db = CKContainer(identifier: InlyHubCloudGate.containerId).privateCloudDatabase
        let id = CKRecord.ID(recordName: InlyBackupCrypto.recordName)
        let record: CKRecord
        if let existing = try? await db.record(for: id) {
            let serverRev = Int(existing.encryptedValues["rev"] as? Int64 ?? 0)
            guard InlyBackupCrypto.accepts(revision: revision, highWater: serverRev == 0 ? 0 : serverRev + 1) else {
                throw KeptServer(revision: serverRev)
            }
            record = existing
        } else {
            record = CKRecord(recordType: "InlyBackup", recordID: id)
        }
        record.encryptedValues["box"] = box
        record.encryptedValues["rev"] = Int64(revision)
        record.encryptedValues["ver"] = Int64(InlyBackupSnapshot.formatVersion)
        if let wrap { record.encryptedValues["wrap"] = wrap }
        guard InlyBackupDecisions.mayCommitSave(mine: mine, runID: runID, enabled: isEnabled, pendingDelete: pendingDelete, pendingErase: pendingErase) else {
            return false
        }
        _ = try await db.save(record)
        InlyOutboundLog.record(capability: "icloud", purpose: String(localized: "Syncing to iCloud"), host: "icloud.com", allowed: true)
        return true
    }

    private static func handle(_ error: CKError, box: Data, wrap: Data?, revision: Int, mine: Int) async {
        switch error.code {
        case .notAuthenticated: phase = .needsSignIn
        case .quotaExceeded: phase = .full
        case .serverRecordChanged:
            do {
                let wrote = try await save(box: box, wrap: wrap, revision: revision, mine: mine)
                if InlyBackupDecisions.mustDropStaleSave(wrote: wrote, mine: mine, runID: runID, enabled: isEnabled, pendingDelete: pendingDelete, pendingErase: pendingErase) {
                    _ = await deleteRecord()
                    return
                }
                guard wrote else { return }
                highWater = revision
                phase = .saved
            } catch let kept as KeptServer {
                if kept.revision > highWater { highWater = kept.revision }
                phase = .serverNewer
            } catch { phase = .offline }
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited: phase = .offline
        default: phase = .offline
        }
    }

    @discardableResult
    private static func deleteRecord() async -> Bool {
        let db = CKContainer(identifier: InlyHubCloudGate.containerId).privateCloudDatabase
        do {
            try await db.deleteRecord(withID: CKRecord.ID(recordName: InlyBackupCrypto.recordName))
            #if !INLY_ADMIN
            InlyOutboundLog.record(capability: "icloud", purpose: String(localized: "Deleting the encrypted copy"), host: "icloud.com", allowed: true)
            #endif
            return true
        } catch let error as CKError where error.code == .unknownItem {
            return true
        } catch {
            return false
        }
    }

    #if INLY_ZOEY_CHAT
    // MARK: Zoey's memory: a forgotten item never stays in the iCloud copy (planned, gated; Security 2026-12-06)

    private static let pendingMemoryPurgeKey = InlySettingsKey.mindMemoryPendingBackupPurge.rawValue

    /// A forget is owed to the iCloud copy. One bool, never any memory text.
    static var pendingMemoryPurge: Bool {
        get { UserDefaults.standard.bool(forKey: pendingMemoryPurgeKey) }
        set { UserDefaults.standard.set(newValue, forKey: pendingMemoryPurgeKey) }
    }

    /// Called the moment something is forgotten. Bumping the run id makes any upload already in flight drop itself
    /// before it commits, because its snapshot was captured before the forget and may hold the words.
    static func noteMemoryForgotten() {
        runID += 1
        pendingMemoryPurge = true
    }

    struct PendingMemoryPurgeMarker: InlyMindMemoryPendingMarker {
        func isSet() -> Bool { pendingMemoryPurge }
        func set(_ on: Bool) { pendingMemoryPurge = on }
    }

    /// Write a fresh copy without the forgotten words (it replaces the previous record in place), or, if that can't
    /// happen, delete the previous copy right away. If neither can happen now, the flag stays and the next launch retries.
    static func purgeStaleCopy(in context: ModelContext) async {
        guard pendingMemoryPurge else { return }
        // A turn-off or an erase already removes the copy itself; let it finish.
        if pendingErase { await eraseRemote() } else if pendingDelete { await turnOff() }
        if pendingErase || pendingDelete { return }
        let task = UIApplication.shared.beginBackgroundTask(expirationHandler: nil)
        defer { UIApplication.shared.endBackgroundTask(task) }
        _ = await InlyMindMemoryBackupPurge.run(marker: PendingMemoryPurgeMarker(), cloud: MemoryPurgeCloud(context: context))
    }

    private struct MemoryPurgeCloud: InlyMindMemoryBackupCloud {
        let context: ModelContext

        var backupIsOn: Bool { isEnabled && noticeSeen && InlyHubCloudGate.plistAllows }

        func writeFreshCopy() async -> InlyMindMemoryWriteOutcome {
            runID += 1
            let mine = runID
            guard await InlyHubCloudGate.current() == .ready else { return .notWritten }
            guard let key = await ensureKey() else { return .notWritten }
            guard mine == runID, isEnabled, !pendingDelete, !pendingErase else { return .notWritten }
            guard let prefs = InlyVault.exportOpenedPrefs() else { return .notWritten }
            let revision = InlyBackupCrypto.nextRevision(highWater: highWater)
            let snapshot = capture(in: context, revision: revision, prefs: prefs)
            // An empty copy is never uploaded (the backup rules); the caller deletes the previous copy instead.
            guard !snapshot.isEmpty else { return .notWritten }
            let wrap = readItem(account: wrapAccount, synchronizable: true).data
            let sealed = await Task.detached(priority: .utility) { InlyBackupCrypto.seal(snapshot, key: key) }.value
            guard let sealed, mine == runID, isEnabled, !pendingDelete, !pendingErase else { return .notWritten }
            do {
                guard try await save(box: sealed, wrap: wrap, revision: revision, mine: mine) else { return .notWritten }
                highWater = revision
                phase = .saved
                return .written
            } catch let kept as KeptServer {
                // The server holds a newer copy (maybe another device's). Never delete it from here: the flag stays.
                if kept.revision > highWater { highWater = kept.revision }
                phase = .serverNewer
                return .serverHasNewer
            } catch {
                return .notWritten
            }
        }

        func deletePreviousCopy() async -> Bool {
            guard InlyHubCloudGate.plistAllows, await InlyHubCloudGate.current() == .ready else { return false }
            for _ in 0..<3 {
                if await deleteRecord() {
                    // The next normal backup makes a new copy from what is on the phone now.
                    phase = .waiting
                    return true
                }
                try? await Task.sleep(for: .seconds(1))
            }
            return false
        }
    }
    #endif

    private static func capture(in context: ModelContext, revision: Int, prefs: [InlyPrefBlob]) -> InlyBackupSnapshot {
        let journal = InlyBackupCrypto.withoutHealthJournal(((try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []).compactMap { entry -> InlyBackupJournal? in
            guard InlyBackupCrypto.backsUp(text: entry.text, tagged: entry.omitsBackup) else { return nil }
            return InlyBackupJournal(text: entry.text, date: entry.date, source: entry.sourceRaw)
        })
        let sessions = (try? context.fetch(FetchDescriptor<ChatSession>())) ?? []
        let chats = InlyBackupCrypto.withoutHealthChats(sessions.map { session -> InlyBackupChat in
            let sid = session.id
            let lines = ((try? context.fetch(FetchDescriptor<ChatMessage>(predicate: #Predicate { $0.sessionID == sid }))) ?? []).compactMap { message -> InlyBackupLine? in
                guard InlyBackupCrypto.backsUp(text: message.text, tagged: message.omitsBackup) else { return nil }
                return InlyBackupLine(role: message.roleRaw, text: message.text, date: message.date)
            }
            return InlyBackupChat(title: session.title, startedAt: session.startedAt, lines: lines)
        })
        let now = Date()
        let memories = MemoryNoteStore.exportAll(in: context).filter {
            InlyForgotten.includeInBackup(forgottenAt: $0.forgottenAt, now: now) && InlyBackupCrypto.backsUp(text: $0.text, tagged: false)
        }
        let learned = NoteKeeper.exportAll(in: context).filter {
            InlyForgotten.includeInBackup(forgottenAt: $0.forgottenAt, now: now) && InlyBackupCrypto.backsUp(text: $0.text, tagged: false)
        }
        return InlyBackupSnapshot(revision: revision, savedAt: .now, journal: journal, chats: chats, memories: memories, learned: learned, prefs: prefs)
    }

    private static func apply(_ snapshot: InlyBackupSnapshot, in context: ModelContext) {
        let existingJournal = (try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []
        for row in snapshot.journal where !row.text.isEmpty && !InlyBackupCrypto.quotesHealth(row.text) {
            let duplicate = existingJournal.contains { $0.text == row.text && $0.date == row.date }
            if !duplicate {
                context.insert(JournalEntry(date: row.date, text: row.text, source: JournalSource(rawValue: row.source) ?? .manual))
            }
        }
        let existingSessions = (try? context.fetch(FetchDescriptor<ChatSession>())) ?? []
        for chat in snapshot.chats where !chat.lines.contains(where: { InlyBackupCrypto.quotesHealth($0.text) }) {
            if let match = existingSessions.first(where: { $0.title == chat.title && $0.startedAt == chat.startedAt }) {
                let sid = match.id
                let have = (try? context.fetch(FetchDescriptor<ChatMessage>(predicate: #Predicate { $0.sessionID == sid }))) ?? []
                for line in chat.lines where !have.contains(where: { $0.roleRaw == line.role && $0.text == line.text && $0.date == line.date }) {
                    context.insert(ChatMessage(date: line.date, role: ChatRole(rawValue: line.role) ?? .me, text: line.text, session: match.id))
                }
            } else {
                let session = ChatSession(startedAt: chat.startedAt, title: chat.title)
                context.insert(session)
                for line in chat.lines {
                    context.insert(ChatMessage(date: line.date, role: ChatRole(rawValue: line.role) ?? .me, text: line.text, session: session.id))
                }
            }
        }
        for memory in snapshot.memories where !memory.text.isEmpty {
            let existing = MemoryNoteStore.exportAll(in: context)
            if existing.contains(where: { $0.text == memory.text }) { continue }
            let note = MemoryNote(text: memory.text, sourceRef: "backup")
            note.forgottenAt = memory.forgottenAt
            context.insert(note)
        }
        for memory in snapshot.learned where !memory.text.isEmpty {
            let existing = NoteKeeper.exportAll(in: context)
            if existing.contains(where: { $0.text == memory.text }) { continue }
            let note = CompanionNote(text: memory.text, kind: NoteKind(rawValue: memory.kind ?? "") ?? .topic)
            note.forgottenAt = memory.forgottenAt
            context.insert(note)
        }
        for blob in snapshot.prefs {
            // Zoey's memory is never backed up, so an old or foreign backup can never bring a forgotten item back.
            if let name = InlySealedStore.Name(rawValue: blob.name), name != .mindMemory { InlySealedStore.write(name, data: blob.bytes) }
        }
        try? context.save()
    }

    private struct ItemRead {
        var kind: InlyBackupDecisions.Read
        var data: Data?
    }

    private static func readItem(account name: String, synchronizable: Bool) -> ItemRead {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: name,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        if synchronizable { query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny }
        var out: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        if status == errSecSuccess, let data = out as? Data { return ItemRead(kind: .found, data: data) }
        if status == errSecItemNotFound { return ItemRead(kind: .notFound, data: nil) }
        return ItemRead(kind: .failed, data: nil)
    }

    @discardableResult
    private static func writeItem(account name: String, data: Data, synchronizable: Bool) -> Bool {
        let read = readItem(account: name, synchronizable: synchronizable)
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: name
        ]
        if synchronizable { query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny }
        switch InlyBackupDecisions.storePlan(read.kind) {
        case .abort:
            return false
        case .update:
            return SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary) == errSecSuccess
        case .add:
            var add = query
            if synchronizable { add[kSecAttrSynchronizable as String] = true }
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = synchronizable ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
    }

    private static func deleteItem(account name: String, synchronizable: Bool) {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: name
        ]
        if synchronizable { query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny }
        SecItemDelete(query as CFDictionary)
    }
}

private extension InlyBackupSnapshot {
    var isEmpty: Bool { journal.isEmpty && chats.isEmpty && memories.isEmpty && learned.isEmpty && prefs.isEmpty }
}

enum InlyForgottenPurge {
    static func run(in context: ModelContext, now: Date = .now) {
        for note in MemoryNoteStore.markedForgotten(in: context) where InlyForgotten.isExpired(forgottenAt: note.forgottenAt, now: now) {
            note.text = ""
            context.delete(note)
        }
        for note in NoteKeeper.markedForgotten(in: context) where InlyForgotten.isExpired(forgottenAt: note.forgottenAt, now: now) {
            note.text = ""
            context.delete(note)
        }
        try? context.save()
    }
}

struct InlyBackupSheets: ViewModifier {
    var allowed: Bool = true
    func body(content: Content) -> some View {
        content.sheet(item: Binding(
            get: { allowed ? InlyBackupUI.shared.sheet.map(SheetBox.init) : nil },
            set: { if allowed { InlyBackupUI.shared.sheet = $0?.sheet } }
        )) { box in
            switch box.sheet {
            case .notice: InlyBackupNotice()
            case .restore: InlyBackupRestore()
            }
        }
    }

    private struct SheetBox: Identifiable {
        var sheet: InlyBackupUI.Sheet
        var id: String { sheet == .notice ? "notice" : "restore" }
    }
}

private struct InlyBackupNotice: View {
    @Environment(\.modelContext) private var context

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Encrypted iCloud copy")
                .font(.inly(22, weight: .semibold))
                .foregroundStyle(HubTheme.fg)
            Text("iCloud backup is off. If you turn it on, Inly keeps one encrypted copy of your journal, chats, and memories in your private iCloud. A newer save from another iPhone replaces that copy. This iPhone does not merge the two. Your iPhone encrypts it before it leaves, with a key in iCloud Keychain. Nothing is uploaded until you turn it on. You can turn it off again in Settings, under Privacy.")
                .font(.inly(15))
                .foregroundStyle(HubTheme.muted)
            Button("Turn on iCloud backup") {
                InlyHubBackup.acceptNotice()
                Task { await InlyHubBackup.backupNow(in: context) }
            }
                .foregroundStyle(HubTheme.fg)
            Button("Not now") { InlyHubBackup.declineNotice() }
                .foregroundStyle(HubTheme.fg)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(HubTheme.bg)
    }
}

struct InlyBackupRestore: View {
    @State private var words = ""
    @State private var failed = false
    @Environment(\.modelContext) private var context

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Restore with Recovery Key")
                .font(.inly(22, weight: .semibold))
                .foregroundStyle(HubTheme.fg)
            Text("Enter the key you wrote down. It opens the encrypted copy in your iCloud.")
                .font(.inly(15))
                .foregroundStyle(HubTheme.muted)
            TextField("Recovery Key", text: $words)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .foregroundStyle(HubTheme.fg)
                .privacySensitive()
            if failed {
                Text("That key did not open the copy.")
                    .font(.inly(14))
                    .foregroundStyle(HubTheme.muted)
            }
            Button("Restore") {
                Task {
                    failed = !(await InlyHubBackup.restore(display: words, in: context))
                    if !failed { words = "" }
                }
            }
            .foregroundStyle(HubTheme.fg)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(HubTheme.bg)
    }
}

struct RecoveryKeySheet: View {
    var words: String
    var onClose: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var captured = UIScreen.main.isCaptured
    @State private var copied = false

    private var hidden: Bool { captured || scenePhase != .active }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Recovery Key")
                .font(.inly(22, weight: .semibold))
                .foregroundStyle(HubTheme.fg)
            Text("Write this down. It is shown only now, in groups. This Recovery Key alone opens the encrypted copy.")
                .font(.inly(15))
                .foregroundStyle(HubTheme.muted)
            if hidden {
                Text("Hidden while the screen is recorded or the app is not in front.")
                    .font(.inly(15))
                    .foregroundStyle(HubTheme.muted)
            } else {
                Text(words)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(HubTheme.fg)
                    .textSelection(.disabled)
                    .privacySensitive()
            }
            Button(copied ? "Copied on this iPhone. It expires in a moment." : "Copy for 30 seconds on this iPhone") {
                UIPasteboard.general.setItems(
                    [[UTType.utf8PlainText.identifier: words]],
                    options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(30)]
                )
                copied = true
            }
            .foregroundStyle(HubTheme.fg)
            Button("I wrote it down", action: onClose)
                .foregroundStyle(HubTheme.fg)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(HubTheme.bg)
        .privacySensitive()
        .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
            captured = UIScreen.main.isCaptured
        }
    }
}

struct RecentlyForgottenView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var saved: [MemoryNote] = []
    @State private var learned: [CompanionNote] = []

    var body: some View {
        NavigationStack {
            List {
                if saved.isEmpty && learned.isEmpty {
                    Text("Nothing forgotten in the last 30 days.")
                        .foregroundStyle(HubTheme.muted)
                }
                ForEach(saved, id: \.id) { note in
                    row(note.text) { MemoryNoteStore.restore(note, in: context); reload() }
                }
                ForEach(learned, id: \.id) { note in
                    row(note.text) { NoteKeeper.restore(note, in: context); reload() }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HubTheme.bg)
            .navigationTitle("Recently forgotten")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.foregroundStyle(HubTheme.fg)
                }
            }
        }
        .onAppear { reload() }
    }

    private func row(_ text: String, restore: @escaping () -> Void) -> some View {
        HStack {
            Text(text).foregroundStyle(HubTheme.fg).lineLimit(2)
            Spacer()
            Button("Restore", action: restore).foregroundStyle(HubTheme.fg)
        }
        .frame(minHeight: 44)
    }

    private func reload() {
        let now = Date()
        saved = MemoryNoteStore.forgotten(in: context, now: now)
        learned = NoteKeeper.forgotten(in: context, now: now)
    }
}
#endif
