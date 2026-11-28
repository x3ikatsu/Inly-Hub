// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public Hub only. Encrypted copy in the person's private iCloud database. The key is in iCloud Keychain.
// A Recovery Key, shown once, can unwrap that key. Work runs off the main interactions and never logs secrets.

#if !INLY_ADMIN
import CloudKit
import CryptoKit
import Darwin
import Foundation
import SwiftData
import SwiftUI

enum InlyHubCloudGate {
    enum Verdict: Equatable { case ready, notOnThisBuild, noAccount }
    static let containerId = "iCloud.com.inly.hub"

    static func decide(containers: Any?, services: Any?, identityTokenPresent: Bool) -> Verdict {
        guard let ids = containers as? [String], ids.contains(containerId) else { return .notOnThisBuild }
        guard let svc = services as? [String], svc.contains("CloudKit") else { return .notOnThisBuild }
        return identityTokenPresent ? .ready : .noAccount
    }

    static func current() -> Verdict {
        decide(containers: entitlement("com.apple.developer.icloud-container-identifiers"),
               services: entitlement("com.apple.developer.icloud-services"),
               identityTokenPresent: FileManager.default.ubiquityIdentityToken != nil)
    }

    static func entitlement(_ key: String) -> Any? {
        guard let handle = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW),
              let createSym = dlsym(handle, "SecTaskCreateFromSelf"),
              let copySym = dlsym(handle, "SecTaskCopyValueForEntitlement") else { return nil }
        typealias CreateFn = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
        typealias CopyFn = @convention(c) (AnyObject, CFString, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<AnyObject>?
        let create = unsafeBitCast(createSym, to: CreateFn.self)
        let copy = unsafeBitCast(copySym, to: CopyFn.self)
        guard let task = create(nil)?.takeRetainedValue() else { return nil }
        return copy(task, key as CFString, nil)?.takeRetainedValue()
    }
}

@MainActor
enum InlyHubBackup {
    static let enabledKey = "inly.hub.backup.enabled"
    private static let service = "com.inly.hub.backup"
    private static let account = "backup-key.v1"
    private static let wrapAccount = "backup-recovery-wrap.v1"
    private static let didTryRestore = "inly.hub.backup.didTryRestore"

    enum Phase: Equatable {
        case off, saved, needsSignIn, unavailable, offline, full, waiting
    }

    static var phase: Phase = .waiting

    static var isEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: enabledKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: enabledKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static var statusLine: String {
        switch phase {
        case .off: return "Off. Nothing new is copied to iCloud."
        case .saved: return "On. An encrypted copy is in your iCloud."
        case .needsSignIn: return "Sign in to iCloud on this iPhone to keep the encrypted copy."
        case .unavailable: return "This install can't use iCloud backup until it's signed for it."
        case .offline: return "On. The copy will update when you're back online."
        case .full: return "On. iCloud doesn't have room for a new copy."
        case .waiting: return "On. The encrypted copy updates on its own."
        }
    }

    /// Words to write down once. Replaces any earlier Recovery Key. Nil if the backup key can't be kept.
    static func makeRecoveryKey() -> String? {
        guard let backup = loadOrCreateBackupKey() else { return nil }
        let recovery = InlyBackupCrypto.randomKey()
        guard let wrap = InlyBackupCrypto.wrapBackupKey(backup, recovery: recovery) else { return nil }
        saveWrap(wrap)
        return InlyBackupCrypto.displayRecoveryKey(recovery)
    }

    static func restoreBackupKey(display: String) -> Bool {
        guard let recovery = InlyBackupCrypto.recoveryKey(from: display),
              let wrap = readWrap(),
              let key = InlyBackupCrypto.unwrapBackupKey(wrap, recovery: recovery) else { return false }
        return storeBackupKey(key)
    }

    static func backupNow(in context: ModelContext) async {
        guard isEnabled else { phase = .off; return }
        switch InlyHubCloudGate.current() {
        case .notOnThisBuild: phase = .unavailable; return
        case .noAccount: phase = .needsSignIn; return
        case .ready: break
        }
        guard let key = loadOrCreateBackupKey() else { phase = .waiting; return }
        InlyForgottenPurge.run(in: context)
        let snapshot = capture(in: context)
        guard let box = InlyBackupCrypto.seal(snapshot, key: key) else { phase = .waiting; return }
        do {
            try await save(recordName: InlyBackupCrypto.recordName(key: key), box: box, wrap: readWrap(), revision: snapshot.revision)
            phase = .saved
        } catch let error as CKError {
            switch error.code {
            case .notAuthenticated: phase = .needsSignIn
            case .quotaExceeded: phase = .full
            case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited: phase = .offline
            case .serverRecordChanged: phase = .saved
            default: phase = .offline
            }
        } catch {
            phase = .offline
        }
    }

    static func turnOff() async {
        isEnabled = false
        phase = .off
        guard InlyHubCloudGate.current() == .ready, let key = loadOrCreateBackupKey() else { return }
        let db = CKContainer(identifier: InlyHubCloudGate.containerId).privateCloudDatabase
        _ = try? await db.deleteRecord(withID: CKRecord.ID(recordName: InlyBackupCrypto.recordName(key: key)))
    }

    /// First launch on an empty phone: pull the encrypted copy if one exists. Never blocks the first frame.
    static func restoreIfNeeded(in context: ModelContext) async {
        guard isEnabled, !UserDefaults.standard.bool(forKey: didTryRestore) else { return }
        UserDefaults.standard.set(true, forKey: didTryRestore)
        let count = (try? context.fetchCount(FetchDescriptor<JournalEntry>())) ?? 0
        guard count == 0 else { return }
        guard InlyHubCloudGate.current() == .ready, let key = loadOrCreateBackupKey() else { return }
        let db = CKContainer(identifier: InlyHubCloudGate.containerId).privateCloudDatabase
        guard let record = try? await db.record(for: CKRecord.ID(recordName: InlyBackupCrypto.recordName(key: key))),
              let box = record.encryptedValues["box"] as? Data,
              let snapshot = InlyBackupCrypto.open(box, key: key) else { return }
        apply(snapshot, in: context)
        phase = .saved
    }

    private static func capture(in context: ModelContext) -> InlyBackupSnapshot {
        let journal = ((try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []).map(\.text)
        let sessions = (try? context.fetch(FetchDescriptor<ChatSession>())) ?? []
        let chats = sessions.map { session -> InlyBackupChat in
            let sid = session.id
            let lines = ((try? context.fetch(FetchDescriptor<ChatMessage>(predicate: #Predicate { $0.sessionID == sid }))) ?? []).map(\.text)
            return InlyBackupChat(title: session.title, lines: lines)
        }
        let now = Date()
        let memories = MemoryNoteStore.exportAll(in: context).filter { !InlyForgotten.isExpired(forgottenAt: $0.forgottenAt, now: now) }
            + NoteKeeper.exportAll(in: context).filter { !InlyForgotten.isExpired(forgottenAt: $0.forgottenAt, now: now) }
        return InlyBackupSnapshot(revision: Int(Date().timeIntervalSince1970), savedAt: .now, journal: journal, chats: chats, memories: memories, sealedPrefs: InlyVault.exportSealedPrefs())
    }

    private static func apply(_ snapshot: InlyBackupSnapshot, in context: ModelContext) {
        for text in snapshot.journal where !text.isEmpty {
            context.insert(JournalEntry(text: text, source: .manual))
        }
        for chat in snapshot.chats {
            let session = ChatSession(title: chat.title)
            context.insert(session)
            for line in chat.lines {
                context.insert(ChatMessage(role: .inly, text: line, session: session.id))
            }
        }
        for memory in snapshot.memories where !memory.text.isEmpty {
            let note = MemoryNote(text: memory.text, sourceRef: "backup")
            note.forgottenAt = memory.forgottenAt
            context.insert(note)
        }
        try? context.save()
    }

    private static func save(recordName: String, box: Data, wrap: Data?, revision: Int) async throws {
        let db = CKContainer(identifier: InlyHubCloudGate.containerId).privateCloudDatabase
        let id = CKRecord.ID(recordName: recordName)
        let record = (try? await db.record(for: id)) ?? CKRecord(recordType: "InlyBackup", recordID: id)
        record.encryptedValues["box"] = box
        record.encryptedValues["rev"] = Int64(revision)
        if let wrap { record.encryptedValues["wrap"] = wrap }
        _ = try await db.save(record)
    }

    private static func loadOrCreateBackupKey() -> SymmetricKey? {
        if case .success(let data) = readKey(), data.count == 32 { return SymmetricKey(data: data) }
        let fresh = InlyBackupCrypto.randomKey()
        return storeBackupKey(fresh) ? fresh : nil
    }

    @discardableResult
    private static func storeBackupKey(_ key: SymmetricKey) -> Bool {
        let raw = key.withUnsafeBytes { Data($0) }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: true
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = raw
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    private static func readKey() -> Result<Data, Error> {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var out: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        guard status == errSecSuccess, let data = out as? Data else { return .failure(InlyVaultKeyError.unavailable(status)) }
        return .success(data)
    }

    private static func saveWrap(_ data: Data) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: wrapAccount
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    private static func readWrap() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: wrapAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }
}

enum InlyForgottenPurge {
    static func run(in context: ModelContext, now: Date = .now) {
        for note in MemoryNoteStore.markedForgotten(in: context) where InlyForgotten.isExpired(forgottenAt: note.forgottenAt, now: now) {
            context.delete(note)
        }
        for note in NoteKeeper.markedForgotten(in: context) where InlyForgotten.isExpired(forgottenAt: note.forgottenAt, now: now) {
            context.delete(note)
        }
        try? context.save()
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
