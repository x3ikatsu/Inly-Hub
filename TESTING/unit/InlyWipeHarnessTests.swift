// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Runs InlyLocalWipe.erase(using:), the same sequence the app calls. Compiled together with InlyLocalWipe.swift.

import Foundation

final class MemoryWipe: InlyWipePort, @unchecked Sendable {
    var phone = InlyDataErase.seeded()

    func eraseNameAndBio() -> Bool {
        InlyDataErase.eraseNameAndBio(&phone)
        return phone.name.isEmpty && phone.bio.isEmpty
    }
    func erasePhoto() -> Bool {
        InlyDataErase.erasePhoto(&phone)
        return phone.photo == nil
    }
    func eraseAccessLog() -> Bool {
        InlyDataErase.eraseAccessLog(&phone)
        return phone.accessLog.isEmpty
    }
    func eraseLessons() -> Bool {
        InlyDataErase.eraseLessons(&phone)
        return phone.lessons.isEmpty
    }
    func eraseBugReports() -> Bool {
        InlyDataErase.eraseBugReports(&phone)
        return phone.bugReports.isEmpty
    }
    func eraseWeekly() -> Bool {
        InlyDataErase.eraseWeekly(&phone)
        return phone.weekly.isEmpty
    }
    func eraseImportedFiles() -> Bool {
        InlyDataErase.eraseImportedFiles(&phone)
        return phone.importedFiles.isEmpty && phone.importedCache.isEmpty
    }
    func eraseChats() -> Bool {
        InlyDataErase.eraseChats(&phone)
        return phone.chats.isEmpty
    }
    func eraseHistory() -> Bool {
        InlyDataErase.eraseHistory(&phone)
        return phone.history.isEmpty
    }
    func eraseJournal() -> Bool {
        InlyDataErase.eraseJournal(&phone)
        return phone.journal.isEmpty
    }
    func eraseLearningNotes() -> Bool {
        InlyDataErase.eraseLearningNotes(&phone)
        return phone.learningNotes.isEmpty
    }
    func eraseMemoryNotes() -> Bool {
        InlyDataErase.eraseMemoryNotes(&phone)
        return phone.memoryNotes.isEmpty
    }
    func eraseFutureSelf() -> Bool {
        InlyDataErase.eraseFutureSelf(&phone)
        return phone.futureSelf.isEmpty
    }
    func erasePreferences() -> Bool {
        InlyDataErase.erasePreferences(&phone)
        return phone.preferences.isEmpty
    }
    func eraseFlags() -> Bool {
        InlyDataErase.eraseFlags(&phone)
        return InlyDataErase.flagKeys.allSatisfy { phone.flags[$0] == nil }
    }
    func eraseKeychain() -> Bool {
        InlyDataErase.eraseKeychain(&phone)
        return phone.keychain.isEmpty
    }
    func eraseNotifications() async -> Bool {
        InlyDataErase.eraseNotifications(&phone)
        return phone.notifications.isEmpty
    }
    func eraseICloud() async -> Bool {
        InlyDataErase.eraseICloud(&phone)
        return !phone.iCloudCopy && !phone.uploadedEmpty
    }
}

@main
struct InlyWipeHarnessTests {
    static func main() async {
        var failed = 0
        func check(_ name: String, _ ok: Bool) {
            if ok { print("PASS \(name)") } else { failed += 1; print("FAIL \(name)") }
        }

        let port = MemoryWipe()
        let journalText = "Can this stay between us?"
        let outcome = await InlyLocalWipe.erase(using: port)
        check("real erase reports no failure", outcome.failures.isEmpty)
        check("full erase does not skip iCloud", outcome.skipped.isEmpty)
        check("real erase clears name and bio", port.phone.name.isEmpty && port.phone.bio.isEmpty)
        check("real erase clears the photo", port.phone.photo == nil)
        check("real erase clears the access log", port.phone.accessLog.isEmpty)
        check("real erase clears journal text in the access log", !port.phone.accessLog.contains { $0.detail.contains(journalText) })
        check("real erase clears session lessons", port.phone.lessons.isEmpty)
        check("real erase clears bug reports", port.phone.bugReports.isEmpty)
        check("real erase clears weekly check-ins", port.phone.weekly.isEmpty)
        check("real erase clears imported files", port.phone.importedFiles.isEmpty)
        check("real erase clears the file cache", port.phone.importedCache.isEmpty)
        check("real erase clears keychain items", port.phone.keychain.isEmpty)
        check("real erase clears inly.seenOpen", port.phone.flags["inly.seenOpen"] == nil)
        check("real erase clears inly.pendingStartCalm", port.phone.flags["inly.pendingStartCalm"] == nil)
        check("real erase clears inly.agePassed", port.phone.flags["inly.agePassed"] == nil)
        check("real erase keeps inly.ageStopped", port.phone.flags["inly.ageStopped"] == "1")
        check("real erase clears inlyChatReaction", port.phone.flags["inlyChatReaction"] == nil)
        check("real erase clears bbsi.reduceFlashing", port.phone.flags["bbsi.reduceFlashing"] == nil)
        check("real erase clears inly.bloodbook.legacySky", port.phone.flags["inly.bloodbook.legacySky"] == nil)
        check("real erase clears inly.comsec.syncPausedRevoked", port.phone.flags["inly.comsec.syncPausedRevoked"] == nil)
        check("real erase cancels the wind-down reminder", port.phone.notifications.isEmpty)
        check("real erase clears chats", port.phone.chats.isEmpty)
        check("real erase clears history", port.phone.history.isEmpty)
        check("real erase clears the journal", port.phone.journal.isEmpty)
        check("real erase clears learning notes", port.phone.learningNotes.isEmpty)
        check("real erase clears memory notes", port.phone.memoryNotes.isEmpty)
        check("real erase clears future self", port.phone.futureSelf.isEmpty)
        check("real erase clears preferences", port.phone.preferences.isEmpty)
        check("real erase removes the icloud copy", !port.phone.iCloudCopy && !port.phone.uploadedEmpty)
        check("real erase leaves health", port.phone.health == ["asleep 5 h"])
        for store in InlyDataErase.Store.allCases {
            check("real erase emptied \(store.rawValue)", InlyDataErase.isEmpty(port.phone, store))
        }

        let held = MemoryWipe()
        let cloudBefore = held.phone.iCloudCopy
        let withoutCloud = await InlyLocalWipe.erase(using: held, options: InlyEraseOptions(includeICloud: false))
        check("test erase skips only iCloud", withoutCloud.skipped == [.iCloud] && withoutCloud.failures.isEmpty)
        check("skipped iCloud leaves the copy", held.phone.iCloudCopy == cloudBefore && cloudBefore)
        check("skipped iCloud still clears the access log", held.phone.accessLog.isEmpty)

        if failed == 0 { print("ALL PASS") } else { print("FAILED \(failed)"); exit(1) }
    }
}
