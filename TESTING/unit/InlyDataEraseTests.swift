// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Seeds every store delete-all promises to wipe, runs that erase, and checks each one is empty.

import Foundation

@main
struct InlyDataEraseTests {
    static func main() {
        var failed = 0
        func check(_ name: String, _ ok: Bool) {
            if ok { print("PASS \(name)") } else { failed += 1; print("FAIL \(name)") }
        }

        var phone = InlyDataErase.seeded()
        let journalText = "Can this stay between us?"
        check("seeded access log holds journal text", phone.accessLog.contains { $0.detail == journalText })
        let failures = InlyDataErase.eraseAll(&phone)
        check("delete-all reports no failure", failures.isEmpty)

        check("name and bio are gone", InlyDataErase.isEmpty(phone, .nameAndBio))
        check("profile photo is gone", InlyDataErase.isEmpty(phone, .photo))
        check("access log is gone", InlyDataErase.isEmpty(phone, .accessLog))
        check("access log journal text is gone", !phone.accessLog.contains { $0.detail.contains(journalText) })
        check("session lessons are gone", InlyDataErase.isEmpty(phone, .lessons))
        check("bug reports are gone", InlyDataErase.isEmpty(phone, .bugReports))
        check("weekly check-ins are gone", InlyDataErase.isEmpty(phone, .weekly))
        check("imported files are gone", phone.importedFiles.isEmpty)
        check("imported file cache is gone", phone.importedCache.isEmpty)
        check("keychain items are gone", InlyDataErase.isEmpty(phone, .keychain))
        check("inly.seenOpen is gone", phone.flags["inly.seenOpen"] == nil)
        check("inly.pendingStartCalm is gone", phone.flags["inly.pendingStartCalm"] == nil)
        check("delete-all clears inly.agePassed", phone.flags["inly.agePassed"] == nil)
        check("delete-all keeps inly.ageStopped", phone.flags["inly.ageStopped"] == "1")
        check("age pass is a leftover flag", InlyDataErase.flagKeys.contains("inly.agePassed"))
        check("age stop is not a leftover flag", !InlyDataErase.flagKeys.contains("inly.ageStopped"))
        check("inlyChatReaction is gone", phone.flags["inlyChatReaction"] == nil)
        check("bbsi.reduceFlashing is gone", phone.flags["bbsi.reduceFlashing"] == nil)
        check("inly.bloodbook.legacySky is gone", phone.flags["inly.bloodbook.legacySky"] == nil)
        check("inly.comsec.syncPausedRevoked is gone", phone.flags["inly.comsec.syncPausedRevoked"] == nil)
        check("wind-down reminder is cancelled", phone.notifications.isEmpty)
        check("leftover flags are gone", InlyDataErase.isEmpty(phone, .flags))
        check("chats are gone", InlyDataErase.isEmpty(phone, .chats))
        check("history is gone", InlyDataErase.isEmpty(phone, .history))
        check("journal is gone", InlyDataErase.isEmpty(phone, .journal))
        check("learning notes are gone", InlyDataErase.isEmpty(phone, .learningNotes))
        check("memory notes are gone", InlyDataErase.isEmpty(phone, .memoryNotes))
        check("future self is gone", InlyDataErase.isEmpty(phone, .futureSelf))
        check("preferences are gone", InlyDataErase.isEmpty(phone, .preferences))
        check("icloud copy is removed", InlyDataErase.isEmpty(phone, .iCloud))
        check("icloud erase does not upload an empty copy", phone.uploadedEmpty == false)
        check("health samples stay", phone.health == ["asleep 5 h"])
        check("debug launch flag stays", phone.flags["inlyOpen"] == "storage")

        for store in InlyDataErase.Store.allCases {
            check("\(store.rawValue) is empty after delete-all", InlyDataErase.isEmpty(phone, store))
        }

        var stuck = InlyDataErase.seeded()
        let reported = InlyDataErase.eraseAll(&stuck, unable: [InlyDataErase.Store.keychain.rawValue])
        check("failed keychain delete is reported", reported.contains { $0.store == InlyDataErase.Store.keychain.rawValue })
        check("failed keychain delete is not swallowed", !stuck.keychain.isEmpty)
        check("a reported failure uses the calm note", reported.allSatisfy { $0.note == InlyDataErase.calmLeftover })
        check("other stores still clear when one fails", stuck.name.isEmpty && stuck.accessLog.isEmpty && stuck.weekly.isEmpty)
        check("calm message when something remains", InlyDataErase.message(for: reported) == InlyDataErase.calmLeftover)

        var cloud = InlyDataErase.seeded()
        let cloudFail = InlyDataErase.eraseAll(&cloud, unable: [InlyDataErase.Store.iCloud.rawValue])
        check("icloud failure keeps the copy", cloud.iCloudCopy)
        check("icloud failure does not upload an empty copy", cloud.uploadedEmpty == false)
        check("icloud failure is a calm note", cloudFail.first?.note == InlyDataErase.iCloudStill)
        check("only icloud failure names the copy", InlyDataErase.message(for: cloudFail) == InlyDataErase.iCloudStill)
        check("success says deleted", InlyDataErase.message(for: []) == InlyDataErase.deleted)

        let waiting = InlyDataErase.LearningNote(text: "prefers short answers", forgottenAt: Date(timeIntervalSince1970: 1_700_000_000))
        let fresh = InlyDataErase.LearningNote(text: "often brings up quiet mornings", forgottenAt: nil)
        var notes = [fresh, waiting]
        check("clear learning notes does not keep them for 30 days", InlyDataErase.clearsLearningNotesImmediately)
        InlyDataErase.clearLearningNotes(&notes)
        check("learning notes are deleted now", notes.isEmpty)
        check("a forgotten learning note is deleted now", !notes.contains { $0.text == waiting.text })

        var one = fresh
        InlyDataErase.forgetOne(&one, now: Date(timeIntervalSince1970: 1_800_000_000))
        check("forgetting one memory still waits", one.text == fresh.text && one.forgottenAt != nil)

        let promise = InlyDataErase.promise
        let pieces = [
            "chats", "History", "journal", "name", "bio", "photo", "learning notes", "memory notes",
            "Future Self", "access log", "session lessons", "bug reports", "weekly check-ins",
            "imported files", "Keychain", "preferences", "leftover flags", "immediate", "cannot be undone",
            "encrypted iCloud copy", "does not replace that copy with an empty one", "copy is still there",
            "Forgetting one memory is different", "30 days", "Apple Health",
        ]
        for piece in pieces {
            check("promise names \(piece)", promise.contains(piece))
        }

        check("outbound log key is a leftover flag", InlyDataErase.flagKeys.contains(InlyOutboundLog.storageKey))
        check("nothing has left only when the log is empty", InlyOutboundLog.features(from: []).isEmpty)
        let shazam = InlyOutboundLog.Use(
            capability: "shazam", purpose: "Identifying this song", host: "shazam.apple.com", allowed: true,
            at: Date(timeIntervalSince1970: 1_800_000_000))
        let lines = InlyOutboundLog.features(from: [shazam, shazam])
        check("music recognition is listed once", lines.map(\.sentence) == ["Music recognition sent to Apple."])
        let facts = InlyOutboundLog.facts(for: lines[0])
        check("shazam row names where and why", facts.where == "shazam.apple.com" && facts.why == "Identifying this song" && facts.whether == "You turned this on.")
        var flood = [shazam]
        for index in 0..<80 {
            flood.append(InlyOutboundLog.Use(
                capability: "apple-music", purpose: "Apple Music", host: "music.apple.com", allowed: true,
                at: Date(timeIntervalSince1970: 1_800_000_000 + Double(index + 1))))
        }
        let kept = InlyOutboundLog.retained(flood, historyCap: InlyOutboundLog.historyCap)
        check("a later music flood keeps shazam", kept.contains { $0.capability == "shazam" })
        check("the screen still lists music recognition", InlyOutboundLog.features(from: kept).contains { $0.sentence == "Music recognition sent to Apple." })
        let maps = InlyOutboundLog.Use(
            capability: "apple-maps", purpose: "Getting directions", host: "https://maps.apple.com/dir", allowed: true,
            at: Date(timeIntervalSince1970: 1_800_000_100))
        check("directions name the feature", InlyOutboundLog.sentence(for: maps) == "Directions sent to Apple.")
        check("a url keeps only the host", InlyOutboundLog.hostOnly(maps.host) == "maps.apple.com")

        let suite = "inly.erase.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        InlyOutboundLog.record(capability: "shazam", purpose: "Identifying this song", host: "shazam.apple.com", allowed: true, defaults: defaults)
        check("stored music recognition is what the screen reads", InlyOutboundLog.features(defaults).map(\.sentence) == ["Music recognition sent to Apple."])
        InlyOutboundLog.clear(defaults)
        check("clearing the log leaves nothing outbound", InlyOutboundLog.features(defaults).isEmpty)
        defaults.removePersistentDomain(forName: suite)

        if failed == 0 { print("ALL PASS") } else { print("FAILED \(failed)"); exit(1) }
    }
}
