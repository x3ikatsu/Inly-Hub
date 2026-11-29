// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// The one public delete-all path. Each checklist store is removed here, and a failure is returned, not dropped.
// `erase(using:)` is the real sequence. The unit harness compiles this file and runs that sequence.

#if !INLY_WIPE_HARNESS
import SwiftData
#endif
#if !INLY_WIPE_HARNESS && !INLY_ADMIN
import UserNotifications
#endif
import Foundation

struct InlyEraseOptions: Equatable, Sendable {
    /// Production delete-all removes the encrypted iCloud copy. Tests set this to false so they never call iCloud.
    var includeICloud = true
}

struct InlyEraseOutcome: Equatable, Sendable {
    var failures: [InlyDataErase.Failure]
    var skipped: [InlyDataErase.Store]
}

protocol InlyWipePort {
    func eraseNameAndBio() -> Bool
    func erasePhoto() -> Bool
    func eraseAccessLog() -> Bool
    func eraseLessons() -> Bool
    func eraseBugReports() -> Bool
    func eraseWeekly() -> Bool
    func eraseImportedFiles() -> Bool
    func eraseChats() -> Bool
    func eraseHistory() -> Bool
    func eraseJournal() -> Bool
    func eraseLearningNotes() -> Bool
    func eraseMemoryNotes() -> Bool
    func eraseFutureSelf() -> Bool
    func erasePreferences() -> Bool
    func eraseFlags() -> Bool
    func eraseKeychain() -> Bool
    func eraseNotifications() async -> Bool
    func eraseICloud() async -> Bool
}

enum InlyLocalWipe {
    /// The real erase. Every store is one call. Removing a call leaves that store full, and the harness fails.
    /// `includeICloud: false` records iCloud as skipped and does not call `eraseICloud`.
    static func erase(using port: some InlyWipePort, options: InlyEraseOptions = .init()) async -> InlyEraseOutcome {
        var failed: [InlyDataErase.Store] = []
        var skipped: [InlyDataErase.Store] = []
        func mark(_ store: InlyDataErase.Store, _ ok: Bool) {
            if ok || failed.contains(store) { return }
            failed.append(store)
        }

        mark(.nameAndBio, port.eraseNameAndBio())
        mark(.photo, port.erasePhoto())
        mark(.accessLog, port.eraseAccessLog())
        mark(.lessons, port.eraseLessons())
        mark(.bugReports, port.eraseBugReports())
        mark(.weekly, port.eraseWeekly())
        mark(.importedFiles, port.eraseImportedFiles())
        mark(.chats, port.eraseChats())
        mark(.history, port.eraseHistory())
        mark(.journal, port.eraseJournal())
        mark(.learningNotes, port.eraseLearningNotes())
        mark(.memoryNotes, port.eraseMemoryNotes())
        mark(.futureSelf, port.eraseFutureSelf())
        mark(.preferences, port.erasePreferences())
        mark(.flags, port.eraseFlags())
        mark(.keychain, port.eraseKeychain())
        mark(.notifications, await port.eraseNotifications())
        if options.includeICloud {
            mark(.iCloud, await port.eraseICloud())
        } else {
            skipped.append(.iCloud)
        }

        return InlyEraseOutcome(
            failures: failed.map { store in
                InlyDataErase.Failure(store: store.rawValue, note: store == .iCloud ? InlyDataErase.iCloudStill : InlyDataErase.calmLeftover)
            },
            skipped: skipped
        )
    }

    #if !INLY_WIPE_HARNESS
    /// Erases every store named by the privacy promise, then the encrypted iCloud copy.
    /// Does not upload an empty backup. Does not touch Apple Health.
    static func erase(in context: ModelContext, options: InlyEraseOptions = .init()) async -> InlyEraseOutcome {
        #if INLY_ADMIN
        _ = context
        _ = options
        return InlyEraseOutcome(failures: [], skipped: [])
        #else
        InlyMusic.shared.forget()
        var outcome = await erase(using: InlyDeviceWipe(context: context), options: options)
        if InlySealedStore.stillHas(.prefs) { outcome.failures = noting(outcome.failures, .weekly) }
        if InlySealedStore.stillHas(.lessons) { outcome.failures = noting(outcome.failures, .lessons) }
        return outcome
        #endif
    }

    private static func noting(_ failures: [InlyDataErase.Failure], _ store: InlyDataErase.Store) -> [InlyDataErase.Failure] {
        guard !failures.contains(where: { $0.store == store.rawValue }) else { return failures }
        return failures + [InlyDataErase.Failure(store: store.rawValue, note: InlyDataErase.calmLeftover)]
    }
    #endif
}

#if !INLY_WIPE_HARNESS && !INLY_ADMIN
private struct InlyDeviceWipe: InlyWipePort {
    var context: ModelContext

    // checklist: name and bio
    func eraseNameAndBio() -> Bool { InlyDeviceWipeActions.eraseNameAndBio() }
    // checklist: profile photo
    func erasePhoto() -> Bool { InlyDeviceWipeActions.erasePhoto() }
    // checklist: access log (the detail is the confirmed journal text)
    func eraseAccessLog() -> Bool { InlyDeviceWipeActions.eraseAccessLog(in: context) }
    // checklist: session lessons
    func eraseLessons() -> Bool { InlyDeviceWipeActions.eraseLessons(in: context) }
    // checklist: bug reports
    func eraseBugReports() -> Bool { InlyDeviceWipeActions.eraseBugReports(in: context) }
    // checklist: weekly check-ins
    func eraseWeekly() -> Bool { InlyDeviceWipeActions.eraseWeekly() }
    // checklist: imported files and their cache
    func eraseImportedFiles() -> Bool { InlyDeviceWipeActions.eraseImportedFiles() }
    // checklist: chats
    func eraseChats() -> Bool { InlyDeviceWipeActions.eraseChats(in: context) }
    // checklist: History
    func eraseHistory() -> Bool { InlyDeviceWipeActions.eraseHistory(in: context) }
    // checklist: journal
    func eraseJournal() -> Bool { InlyDeviceWipeActions.eraseJournal(in: context) }
    // checklist: learning notes
    func eraseLearningNotes() -> Bool { InlyDeviceWipeActions.eraseLearningNotes(in: context) }
    // checklist: memory notes
    func eraseMemoryNotes() -> Bool { InlyDeviceWipeActions.eraseMemoryNotes(in: context) }
    // checklist: Future Self
    func eraseFutureSelf() -> Bool { InlyDeviceWipeActions.eraseFutureSelf(in: context) }
    // checklist: preferences
    func erasePreferences() -> Bool { InlyDeviceWipeActions.erasePreferences() }
    // checklist: leftover flags such as inly.seenOpen
    func eraseFlags() -> Bool { InlyDeviceWipeActions.eraseFlags() }
    // checklist: the app's Keychain items
    func eraseKeychain() -> Bool { InlyDeviceWipeActions.eraseKeychain() }
    // checklist: scheduled reminders, delivered notices, and the weekly Live Activity
    func eraseNotifications() async -> Bool { await InlyDeviceWipeActions.eraseNotifications() }
    // checklist: iCloud backup. eraseRemote deletes the record; it does not upload an empty copy.
    func eraseICloud() async -> Bool { await InlyDeviceWipeActions.eraseICloud() }
}

private enum InlyDeviceWipeActions {
    static func eraseNameAndBio() -> Bool {
        WeeklyCheckInStore.shared.discardForErase()
        WeeklyCheckInMood.clearAll()
        let discarded = InlyProtectedPrefs.discardAll()
        IntroMemory.saveName("")
        IntroMemory.saveBio("")
        return discarded && IntroMemory.savedName.isEmpty && IntroMemory.bio.isEmpty
    }

    static func erasePhoto() -> Bool {
        IntroMemory.removePhotoFile()
    }

    static func eraseAccessLog(in context: ModelContext) -> Bool {
        delete(AccessLogEntry.self, in: context)
    }

    static func eraseLessons(in context: ModelContext) -> Bool {
        InlySessionLog.clear()
        return delete(SessionLesson.self, in: context)
    }

    static func eraseBugReports(in context: ModelContext) -> Bool {
        BugWatchRuntime.shared.discardDraft()
        return delete(BugReportEntry.self, in: context) && delete(BugEvent.self, in: context)
    }

    static func eraseWeekly() -> Bool {
        WeeklyCheckInStore.shared.discardForErase()
        WeeklyCheckInMood.clearAll()
        let store = WeeklyCheckInStore.shared
        return store.records.isEmpty && !store.history.contains { !$0.note.isEmpty }
    }

    static func eraseImportedFiles() -> Bool {
        InlyHubFileTools.forgetAll()
    }

    static func eraseChats(in context: ModelContext) -> Bool {
        delete(ChatMessage.self, in: context)
    }

    static func eraseHistory(in context: ModelContext) -> Bool {
        delete(ChatSession.self, in: context) && delete(CompanionMemory.self, in: context)
    }

    static func eraseJournal(in context: ModelContext) -> Bool {
        delete(JournalEntry.self, in: context)
    }

    static func eraseLearningNotes(in context: ModelContext) -> Bool {
        NoteKeeper.clearAll(in: context)
    }

    static func eraseMemoryNotes(in context: ModelContext) -> Bool {
        delete(MemoryNote.self, in: context)
    }

    static func eraseFutureSelf(in context: ModelContext) -> Bool {
        delete(JournalEntry.self, in: context)
    }

    static func erasePreferences() -> Bool {
        InlySessionLog.clear()
        let sealed = InlySealedStore.removeAllFiles()
        if BBSIStore.standard.hasStay { BBSIStore.standard.clear() }
        _ = InlyComsecFiles.purgeSessionFiles()
        return sealed && !BBSIStore.standard.hasStay && InlyComsecFiles.sessionFilesRemain() == false
    }

    static func eraseFlags() -> Bool {
        let defaults = UserDefaults.standard
        for key in InlyDataErase.flagKeys {
            defaults.removeObject(forKey: key)
        }
        InlyOutboundLog.clear()
        ForYouPrefs.clear()
        InlyVoicePrefs.clear()
        RouteMemoryStore.clear()
        CalmMapMemory.clear()
        CalmAudioPrefs.clear()
        return InlyDataErase.flagKeys.allSatisfy { defaults.object(forKey: $0) == nil }
    }

    static func eraseKeychain() -> Bool {
        let services = [
            InlyVault.service,
            "com.inly.hub.backup",
            "com.inly.hub.comsec.vault",
            "com.inly.hub.comsec.sync",
            "com.inly.relay",
        ]
        var ok = true
        for service in services {
            if !InlyVault.deleteAll(service: service) { ok = false }
        }
        if !InlyComsecKeychain.deleteAll(.vault) { ok = false }
        if !InlyComsecKeychain.deleteAll(.sync) { ok = false }
        InlyVault.dropCachedKey()
        WorkFocusStore.shared.discardForErase()
        if InlyVault.data(for: "inly.profileName") != nil { ok = false }
        if InlyVault.data(for: "inly.profileBio") != nil { ok = false }
        if InlyVault.appleUserID() != nil { ok = false }
        if WorkFocusVault.load().active { ok = false }
        return ok
    }

    static func eraseNotifications() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let delivered = await center.deliveredNotifications()
        let pendingIDs = pending.map(\.identifier).filter(Self.isInly)
        let deliveredIDs = delivered.map(\.request.identifier).filter(Self.isInly)
        center.removePendingNotificationRequests(withIdentifiers: pendingIDs)
        center.removeDeliveredNotifications(withIdentifiers: deliveredIDs)
        await FutureSelfReminder.apply()
        await WeeklyCheckInScheduler.cancelPending()
        await WeeklyCheckInLiveActivity.end()
        let stillPending = await center.pendingNotificationRequests()
        let stillDelivered = await center.deliveredNotifications()
        let left = stillPending.map(\.identifier) + stillDelivered.map(\.request.identifier)
        return !left.contains(where: Self.isInly)
    }

    static func eraseICloud() async -> Bool {
        await InlyHubBackup.eraseRemote()
        return InlyHubBackup.phase != .deleteFailed && !InlyHubBackup.pendingErase
    }

    private static func isInly(_ identifier: String) -> Bool {
        identifier.lowercased().contains("inly")
    }

    private static func delete<T: PersistentModel>(_ type: T.Type, in context: ModelContext) -> Bool {
        do {
            try context.delete(model: type)
            try context.save()
            return try context.fetchCount(FetchDescriptor<T>()) == 0
        } catch {
            return false
        }
    }
}

extension InlyComsecFiles {
    /// True when a session file is still on disk after a purge.
    nonisolated static func sessionFilesRemain(_ fm: FileManager = .default) -> Bool {
        let dir = sessionDirectory(fm)
        guard let items = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) else { return false }
        for case let url as URL in items {
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { return true }
        }
        return false
    }
}
#endif
