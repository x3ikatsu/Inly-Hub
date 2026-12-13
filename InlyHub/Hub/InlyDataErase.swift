// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// What "Delete all my data" removes, and what "Clear learning notes" removes.
// Foundation only, so the unit test can seed every store and run the same erase.

import Foundation

nonisolated enum InlyDataErase {
    /// One store the privacy promise names. Health is deliberately absent.
    enum Store: String, CaseIterable, Sendable {
        case nameAndBio = "name and bio"
        case photo = "profile photo"
        case accessLog = "access log"
        case lessons = "session lessons"
        case bugReports = "bug reports"
        case weekly = "weekly check-ins"
        case importedFiles = "imported files"
        case keychain = "Keychain"
        case flags = "leftover flags"
        case notifications = "notifications"
        case chats = "chats"
        case history = "History"
        case journal = "journal"
        case learningNotes = "learning notes"
        case memoryNotes = "memory notes"
        case futureSelf = "Future Self"
        case preferences = "preferences"
        case iCloud = "iCloud"
    }

    struct AccessRow: Equatable, Sendable {
        var detail: String
    }

    struct WeeklyNote: Equatable, Sendable {
        var note: String
    }

    struct LearningNote: Equatable, Sendable {
        var text: String
        var forgottenAt: Date?
    }

    struct Failure: Equatable, Sendable {
        var store: String
        var note: String
    }

    /// Everything delete-all can see. `health` is never erased. `uploadedEmpty` stays false:
    /// a failed or skipped iCloud erase does not upload a blank backup.
    struct Phone: Equatable, Sendable {
        var name = ""
        var bio = ""
        var photo: Data? = nil
        var accessLog: [AccessRow] = []
        var lessons: [String] = []
        var bugReports: [String] = []
        var weekly: [WeeklyNote] = []
        var importedFiles: [String] = []
        var importedCache: [String] = []
        var keychain: [String: Data] = [:]
        var flags: [String: String] = [:]
        var notifications: [String] = []
        var chats: [String] = []
        var history: [String] = []
        var journal: [String] = []
        var learningNotes: [LearningNote] = []
        var memoryNotes: [String] = []
        var futureSelf: [String] = []
        var preferences: [String: String] = [:]
        var iCloudCopy = false
        var uploadedEmpty = false
        var health: [String] = []
    }

    static let deleted = String(localized: "Deleted")
    static let calmLeftover = String(localized: "Some of it is still on this iPhone. You can try again.")
    static let iCloudStill = String(localized: "Deleted on this iPhone. The copy is still in iCloud. We'll try again.")
    static let notesStill = String(localized: "Those notes are still on this iPhone. You can try again.")

    /// Clear learning notes removes them now. Forgetting one memory still waits 30 days.
    static let clearsLearningNotesImmediately = true

    /// The promise in Privacy Policy and on the confirm button. Kept in one place so the two can't drift.
    static let promise = String(localized: "Delete all my data in Settings permanently erases your chats, History, journal, profile (your name, bio, and photo), learning notes, memory notes, Future Self entries, access log, session lessons, bug reports, weekly check-ins, imported files, the app preferences and leftover flags Inly Hub stores on this iPhone, and this app's Keychain items, after you confirm. That erase on this iPhone is immediate and cannot be undone. It also deletes the encrypted iCloud copy. It does not replace that copy with an empty one. If iCloud cannot confirm the deletion, Settings says the copy is still there. Forgetting one memory is different: it stays in Recently forgotten for 30 days, and you can restore it there. After 30 days it is erased, including from the next encrypted copy. It does not delete information you saved to Apple Health. To remove or change that Health data, use the Health app.")

    /// UserDefaults flags that are the person's, including the walkthrough flag `inly.seenOpen`
    /// and the age pass `inly.agePassed`. Debug launch flags such as `inlyOpen` are not in this list.
    /// `inly.ageStopped` is not here: a wipe must not clear a stop and let someone try the gate again.
    static let flagKeys: [String] = [
        "inly.seenOpen",
        "inly.seenInlySI",
        "inly.pendingStartCalm",
        "inly.agePassed",
        "inly.profileName",
        "inly.profileBio",
        "inly.appleUserID",
        "inlyLearningPaused",
        "inlyCurrentSession",
        "inlyLearnedThrough",
        "inly-bb-rsi",
        "inly-bb-seasons",
        "inly-bb-kinds",
        "inly-hand-bb",
        "inly.recentPoems",
        "inlyWalkNudgeDay",
        "inlyFutureSelfReminder",
        "inlyFutureSelfReminderHour",
        "inlyFutureSelfReminderMinute",
        "inlyFutureSelfMorningDay",
        "inlyMapsTravelTimes",
        "inlySavedPlaces",
        "inlyRouteMemory",
        "inlyCalmMapDismissed",
        "inlyForYouOn",
        "inlyForYouCalendar",
        "inlyForYouReminders",
        "inlyForYouMemory",
        "inlyVoiceID",
        "inlyCalmVoiceOn",
        "inlyCalmVoiceVolume",
        "inlyCalmWeatherOn",
        "inlyCalmWeatherVolume",
        "inlyCalmSilence",
        "inly.access.health",
        "inly.access.photos",
        "inly.access.camera",
        "inly.access.microphone",
        "inly.access.journal",
        "inly.access.photosDefaultAsk.v1",
        "inly.shareDiagnostics",
        "inly.preferBasicUntil",
        "inly.sessionErrorShares",
        "inly.sessionErrorDay",
        "inly.weeklyBloodbookCheckIn.enabled",
        "inly.weeklyBloodbookCheckIn.records.v1",
        "inly.weeklyBloodbookCheckIn.unlocks.v1",
        "inly.weeklyBloodbookCheckIn.free.v1",
        "inly.weeklyBloodbookCheckIn.darkHours.v1",
        "inly.weeklyCheckIn.mood.v1",
        "inly.hub.backup.enabled",
        "inly.hub.backup.noticeSeen",
        "inly.hub.backup.didTryRestore",
        "inly.hub.backup.highWater",
        "inly.hub.backup.pendingDelete",
        "inly.hub.backup.pendingErase",
        "inly.hub.backup.pendingMemoryPurge",
        "inly.hub.mindMemory.pendingScrub",
        "inly.siriAskAboutScreen",
        "inly.networkLiveAlerts",
        "inly.relay.enabled",
        "inly-music-consent",
        "inly-music-offered-day",
        "inly.workFocus.active",
        "inly.workFocus.activatedAt",
        "inly.workFocus.source",
        "inly.workFocus.heldWeeklyMonday",
        "inly.outboundUses",
        "inlyChatReaction",
        "bbsi.reduceFlashing",
        "inly.bloodbook.legacySky",
        "inly.comsec.syncPausedRevoked",
    ]

    /// Shown beside a single-note Delete. Clear learning notes does not use this.
    #if INLY_ADMIN || INLY_ZOEY_CHAT
    static let forgetHint = String(localized: "Deleted from this iPhone now.")
    #else
    static let forgetHint = String(localized: "Kept for 30 days.")
    #endif

    static func seeded() -> Phone {
        Phone(
            name: "Ry",
            bio: "Two houses.",
            photo: Data([0xFF, 0xD8, 0xFF]),
            accessLog: [AccessRow(detail: "Can this stay between us?")],
            lessons: ["journal|none|v1"],
            bugReports: ["The tray stuck on the compose field."],
            weekly: [WeeklyNote(note: "The house felt loud this week.")],
            importedFiles: ["Files/letter.txt"],
            importedCache: ["FileSliceCache/f_abc.json"],
            keychain: [
                "inly.profileName": Data("Ry".utf8),
                "inly.profileBio": Data("Two houses.".utf8),
                "inly.hmac.v1": Data(repeating: 7, count: 32),
                "inly.appleUserID": Data("apple-user".utf8),
            ],
            flags: [
                "inly.seenOpen": "1",
                "inly.seenInlySI": "1",
                "inly.pendingStartCalm": "1",
                "inly.agePassed": "1",
                "inly.ageStopped": "1",
                "inlyOpen": "storage",
                "inlyChatReaction": "heart",
                "bbsi.reduceFlashing": "1",
                "inly.bloodbook.legacySky": "1",
                "inly.comsec.syncPausedRevoked": "1",
            ],
            notifications: ["com.inly.hub.winddown"],
            chats: ["Couldn't sleep again."],
            history: ["Morning. I want to start slower."],
            journal: ["Notes on the parent house."],
            learningNotes: [
                LearningNote(text: "often brings up quiet mornings", forgottenAt: nil),
                LearningNote(text: "prefers short answers", forgottenAt: Date(timeIntervalSince1970: 1_700_000_000)),
            ],
            memoryNotes: ["Keep the two names close."],
            futureSelf: ["Tomorrow: one slow page."],
            preferences: ["inlyLearningPaused": "1"],
            iCloudCopy: true,
            uploadedEmpty: false,
            health: ["asleep 5 h"]
        )
    }

    /// Erases every promised store. A name in `unable` is left in place and returned as a failure.
    /// Nothing here is dropped on the floor.
    static func eraseAll(_ phone: inout Phone, unable: Set<String> = []) -> [Failure] {
        var failures: [Failure] = []
        func step(_ store: Store, _ body: (inout Phone) -> Void) {
            if unable.contains(store.rawValue) {
                failures.append(Failure(store: store.rawValue, note: store == .iCloud ? iCloudStill : calmLeftover))
                return
            }
            body(&phone)
        }
        step(.nameAndBio, eraseNameAndBio)
        step(.photo, erasePhoto)
        step(.accessLog, eraseAccessLog)
        step(.lessons, eraseLessons)
        step(.bugReports, eraseBugReports)
        step(.weekly, eraseWeekly)
        step(.importedFiles, eraseImportedFiles)
        step(.keychain, eraseKeychain)
        step(.flags, eraseFlags)
        step(.chats, eraseChats)
        step(.history, eraseHistory)
        step(.journal, eraseJournal)
        step(.learningNotes, eraseLearningNotes)
        step(.memoryNotes, eraseMemoryNotes)
        step(.futureSelf, eraseFutureSelf)
        step(.preferences, erasePreferences)
        step(.notifications, eraseNotifications)
        step(.iCloud, eraseICloud)
        return failures
    }

    static func eraseNameAndBio(_ phone: inout Phone) {
        phone.name = ""
        phone.bio = ""
    }

    static func erasePhoto(_ phone: inout Phone) {
        phone.photo = nil
    }

    static func eraseAccessLog(_ phone: inout Phone) {
        phone.accessLog.removeAll()
    }

    static func eraseLessons(_ phone: inout Phone) {
        phone.lessons.removeAll()
    }

    static func eraseBugReports(_ phone: inout Phone) {
        phone.bugReports.removeAll()
    }

    static func eraseWeekly(_ phone: inout Phone) {
        phone.weekly.removeAll()
    }

    static func eraseImportedFiles(_ phone: inout Phone) {
        phone.importedFiles.removeAll()
        phone.importedCache.removeAll()
    }

    static func eraseKeychain(_ phone: inout Phone) {
        phone.keychain.removeAll()
    }

    static func eraseFlags(_ phone: inout Phone) {
        for key in flagKeys {
            phone.flags.removeValue(forKey: key)
        }
    }

    static func eraseNotifications(_ phone: inout Phone) {
        phone.notifications.removeAll()
    }

    static func eraseChats(_ phone: inout Phone) {
        phone.chats.removeAll()
    }

    static func eraseHistory(_ phone: inout Phone) {
        phone.history.removeAll()
    }

    static func eraseJournal(_ phone: inout Phone) {
        phone.journal.removeAll()
    }

    static func eraseLearningNotes(_ phone: inout Phone) {
        clearLearningNotes(&phone.learningNotes)
    }

    static func eraseMemoryNotes(_ phone: inout Phone) {
        phone.memoryNotes.removeAll()
    }

    static func eraseFutureSelf(_ phone: inout Phone) {
        phone.futureSelf.removeAll()
    }

    static func erasePreferences(_ phone: inout Phone) {
        phone.preferences.removeAll()
    }

    /// Removes the encrypted copy. Does not upload an empty one.
    static func eraseICloud(_ phone: inout Phone) {
        phone.iCloudCopy = false
    }

    /// Clear learning notes: gone now, including notes already marked forgotten.
    static func clearLearningNotes(_ notes: inout [LearningNote]) {
        notes.removeAll()
    }

    /// Forgetting one memory still keeps it for the 30-day restore window.
    static func forgetOne(_ note: inout LearningNote, now: Date) {
        note.forgottenAt = now
    }

    static func isEmpty(_ phone: Phone, _ store: Store) -> Bool {
        switch store {
        case .nameAndBio: return phone.name.isEmpty && phone.bio.isEmpty
        case .photo: return phone.photo == nil
        case .accessLog: return phone.accessLog.isEmpty
        case .lessons: return phone.lessons.isEmpty
        case .bugReports: return phone.bugReports.isEmpty
        case .weekly: return phone.weekly.isEmpty
        case .importedFiles: return phone.importedFiles.isEmpty && phone.importedCache.isEmpty
        case .keychain: return phone.keychain.isEmpty
        case .flags: return flagKeys.allSatisfy { phone.flags[$0] == nil }
        case .notifications: return phone.notifications.isEmpty
        case .chats: return phone.chats.isEmpty
        case .history: return phone.history.isEmpty
        case .journal: return phone.journal.isEmpty
        case .learningNotes: return phone.learningNotes.isEmpty
        case .memoryNotes: return phone.memoryNotes.isEmpty
        case .futureSelf: return phone.futureSelf.isEmpty
        case .preferences: return phone.preferences.isEmpty
        case .iCloud: return !phone.iCloudCopy && !phone.uploadedEmpty
        }
    }

    static func message(for failures: [Failure]) -> String {
        if failures.isEmpty { return deleted }
        if failures.allSatisfy({ $0.store == Store.iCloud.rawValue }) { return iCloudStill }
        return calmLeftover
    }
}
