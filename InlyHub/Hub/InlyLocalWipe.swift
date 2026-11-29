// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// The one public delete-all path. Each checklist store is removed here, and a failure is returned, not dropped.

import Foundation
import SwiftData

enum InlyLocalWipe {
    /// Erases every store named by the privacy promise, then the encrypted iCloud copy.
    /// Does not upload an empty backup. Does not touch Apple Health.
    static func erase(in context: ModelContext) async -> [InlyDataErase.Failure] {
        #if INLY_ADMIN
        _ = context
        return []
        #else
        InlyMusic.shared.forget()
        var failed: [InlyDataErase.Store] = []
        func mark(_ store: InlyDataErase.Store, _ ok: Bool) {
            if ok || failed.contains(store) { return }
            failed.append(store)
        }

        mark(.nameAndBio, eraseNameAndBio())
        mark(.photo, erasePhoto())
        mark(.accessLog, eraseAccessLog(in: context))
        mark(.lessons, eraseLessons(in: context))
        mark(.bugReports, eraseBugReports(in: context))
        mark(.weekly, eraseWeekly())
        mark(.importedFiles, eraseImportedFiles())
        mark(.chats, eraseChats(in: context))
        mark(.history, eraseHistory(in: context))
        mark(.journal, eraseJournal(in: context))
        mark(.learningNotes, eraseLearningNotes(in: context))
        mark(.memoryNotes, eraseMemoryNotes(in: context))
        mark(.futureSelf, eraseFutureSelf(in: context))
        mark(.preferences, erasePreferences())
        if InlySealedStore.stillHas(.prefs) { mark(.weekly, false) }
        if InlySealedStore.stillHas(.lessons) { mark(.lessons, false) }
        mark(.flags, eraseFlags())
        mark(.keychain, eraseKeychain())
        InlyOutboundLog.clear()
        await WeeklyCheckInScheduler.cancelPending()
        mark(.iCloud, await eraseICloud())

        return failed.map { store in
            InlyDataErase.Failure(store: store.rawValue, note: store == .iCloud ? InlyDataErase.iCloudStill : InlyDataErase.calmLeftover)
        }
        #endif
    }

    // checklist: name and bio
    private static func eraseNameAndBio() -> Bool {
        WeeklyCheckInStore.shared.discardForErase()
        WeeklyCheckInMood.clearAll()
        let discarded = InlyProtectedPrefs.discardAll()
        IntroMemory.saveName("")
        IntroMemory.saveBio("")
        let name = IntroMemory.savedName
        let bio = IntroMemory.bio
        return discarded && name.isEmpty && bio.isEmpty
    }

    // checklist: profile photo
    private static func erasePhoto() -> Bool {
        IntroMemory.removePhotoFile()
    }

    // checklist: access log (the detail is the confirmed journal text)
    private static func eraseAccessLog(in context: ModelContext) -> Bool {
        delete(AccessLogEntry.self, in: context)
    }

    // checklist: session lessons
    private static func eraseLessons(in context: ModelContext) -> Bool {
        InlySessionLog.clear()
        return delete(SessionLesson.self, in: context)
    }

    // checklist: bug reports
    private static func eraseBugReports(in context: ModelContext) -> Bool {
        delete(BugReportEntry.self, in: context) && delete(BugEvent.self, in: context)
    }

    // checklist: weekly check-ins
    private static func eraseWeekly() -> Bool {
        WeeklyCheckInStore.shared.discardForErase()
        WeeklyCheckInMood.clearAll()
        let store = WeeklyCheckInStore.shared
        return store.records.isEmpty && !store.history.contains { !$0.note.isEmpty }
    }

    // checklist: imported files and their cache
    private static func eraseImportedFiles() -> Bool {
        #if INLY_ADMIN
        return true
        #else
        return InlyHubFileTools.forgetAll()
        #endif
    }

    // checklist: chats
    private static func eraseChats(in context: ModelContext) -> Bool {
        delete(ChatMessage.self, in: context)
    }

    // checklist: History
    private static func eraseHistory(in context: ModelContext) -> Bool {
        delete(ChatSession.self, in: context) && delete(CompanionMemory.self, in: context)
    }

    // checklist: journal
    private static func eraseJournal(in context: ModelContext) -> Bool {
        delete(JournalEntry.self, in: context)
    }

    // checklist: learning notes (immediate, including ones already marked forgotten)
    private static func eraseLearningNotes(in context: ModelContext) -> Bool {
        NoteKeeper.clearAll(in: context)
    }

    // checklist: memory notes
    private static func eraseMemoryNotes(in context: ModelContext) -> Bool {
        delete(MemoryNote.self, in: context)
    }

    // checklist: Future Self (stored as journal rows)
    private static func eraseFutureSelf(in context: ModelContext) -> Bool {
        delete(JournalEntry.self, in: context)
    }

    // checklist: preferences
    private static func erasePreferences() -> Bool {
        InlySessionLog.clear()
        let sealed = InlySealedStore.removeAllFiles()
        if BBSIStore.standard.hasStay {
            BBSIStore.standard.clear()
        }
        let stay = !BBSIStore.standard.hasStay
        _ = InlyComsecFiles.purgeSessionFiles()
        return sealed && stay && InlyComsecFiles.sessionFilesRemain() == false
    }

    // checklist: leftover flags such as inly.seenOpen
    private static func eraseFlags() -> Bool {
        let defaults = UserDefaults.standard
        for key in InlyDataErase.flagKeys {
            defaults.removeObject(forKey: key)
        }
        ForYouPrefs.clear()
        InlyVoicePrefs.clear()
        RouteMemoryStore.clear()
        CalmMapMemory.clear()
        CalmAudioPrefs.clear()
        return InlyDataErase.flagKeys.allSatisfy { defaults.object(forKey: $0) == nil }
    }

    // checklist: the app's Keychain items
    private static func eraseKeychain() -> Bool {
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

    // checklist: iCloud backup. eraseRemote deletes the record; it does not upload an empty copy.
    private static func eraseICloud() async -> Bool {
        await InlyHubBackup.eraseRemote()
        return InlyHubBackup.phase != .deleteFailed && !InlyHubBackup.pendingErase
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
