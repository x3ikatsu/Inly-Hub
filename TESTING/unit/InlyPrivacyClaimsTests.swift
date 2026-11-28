// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Logic tests for backup sealing, the Recovery Key, and the decisions behind the security review.
import CryptoKit
import Foundation

@main
struct InlyPrivacyClaimsTests {
    static func main() {
        var failed = 0
        func check(_ name: String, _ ok: Bool) {
            if ok { print("PASS \(name)") } else { failed += 1; print("FAIL \(name)") }
        }

        check("B1 alphabet has 32 symbols", InlyBackupCrypto.recoverySymbols.count == 32)
        var crashed = false
        for _ in 0..<200 {
            let recovery = InlyBackupCrypto.randomKey()
            let shown = InlyBackupCrypto.displayRecoveryKey(recovery)
            guard let parsed = InlyBackupCrypto.recoveryKey(from: shown) else { crashed = true; break }
            let same = parsed.withUnsafeBytes { Data($0) } == recovery.withUnsafeBytes { Data($0) }
            if !same { crashed = true; break }
        }
        check("B1 recovery key round trip", !crashed)
        let sample = InlyBackupCrypto.randomKey()
        var tampered = Array(InlyBackupCrypto.displayRecoveryKey(sample))
        if let index = tampered.lastIndex(where: { $0 != " " }) {
            tampered[index] = tampered[index] == "0" ? "1" : "0"
        }
        check("B1 bad checksum is rejected", InlyBackupCrypto.recoveryKey(from: String(tampered)) == nil)

        let key = InlyBackupCrypto.randomKey()
        let snap = InlyBackupSnapshot(
            revision: 3,
            savedAt: Date(timeIntervalSince1970: 1_700_000_000),
            journal: [InlyBackupJournal(text: "a note", date: Date(timeIntervalSince1970: 1_700_000_100), source: "manual")],
            chats: [InlyBackupChat(title: "Hello", startedAt: Date(timeIntervalSince1970: 1_700_000_200), lines: [InlyBackupLine(role: "me", text: "hi", date: Date(timeIntervalSince1970: 1_700_000_300))])],
            memories: [InlyBackupMemory(id: "1", text: "kept", forgottenAt: nil)],
            learned: [InlyBackupMemory(id: "2", text: "learned", forgottenAt: nil, kind: "topic")],
            prefs: [InlyPrefBlob(name: "prefs", bytes: Data([1, 2, 3]))]
        )
        let box = InlyBackupCrypto.seal(snap, key: key)
        check("seal produces a box", box != nil)
        let opened = box.flatMap { InlyBackupCrypto.open($0, key: key, revision: snap.revision) }
        check("open returns the snapshot", opened == snap)
        check("M4 roles and dates survive", opened?.chats.first?.lines.first?.role == "me" && opened?.journal.first?.source == "manual")
        check("M3 prefs survive the seal", opened?.prefs == snap.prefs)
        check("wrong key does not open", InlyBackupCrypto.open(box ?? Data(), key: InlyBackupCrypto.randomKey(), revision: snap.revision) == nil)
        check("M7 revision ignores a fast clock", InlyBackupCrypto.nextRevision(highWater: 4) == 5)
        check("M7 older revision is refused", !InlyBackupCrypto.accepts(revision: 2, highWater: 3))
        let healthChat = InlyBackupChat(title: "Health", startedAt: Date(timeIntervalSince1970: 10), lines: [InlyBackupLine(role: "inly", text: "From Apple Health on this iPhone: slept 5 h.", date: Date(timeIntervalSince1970: 11))])
        let plainChat = InlyBackupChat(title: "Hello", startedAt: Date(timeIntervalSince1970: 12), lines: [InlyBackupLine(role: "me", text: "hello", date: Date(timeIntervalSince1970: 13))])
        check("health chat is left out of the backup", InlyBackupCrypto.withoutHealthChats([healthChat, plainChat]) == [plainChat])
        check("health reply tagged stays off the backup", !InlyBackupCrypto.backsUp(text: "slept about 5 h", tagged: true))
        check("health journal quote stays off the backup", !InlyBackupCrypto.backsUp(text: "From Apple Health on this iPhone: slept 5 h.", tagged: false))
        check("health note quote stays off the backup", !InlyBackupCrypto.backsUp(text: "Apple Health on this iPhone shows a short night", tagged: false))
        check("an ordinary line is backed up", InlyBackupCrypto.backsUp(text: "hello", tagged: false))
        let unsetSeen = InlyBackupOptIn.migrate(InlyBackupInstall(enabled: nil, noticeSeen: true))
        check("H5 a missing setting stays off", !unsetSeen.enabled && !unsetSeen.uploads)
        check("M7 same revision is kept", InlyBackupCrypto.accepts(revision: 3, highWater: 3))
        check("H1 empty backup does not replace a record", !InlyBackupCrypto.shouldUpload(localEmpty: true, serverHasRecord: true))
        check("H1 a real backup may upload", InlyBackupCrypto.shouldUpload(localEmpty: false, serverHasRecord: true))
        let fresh = InlyBackupOptIn.migrate(InlyBackupInstall(enabled: nil, noticeSeen: false))
        check("H5 fresh install defaults to off", fresh == InlyBackupChoice(enabled: false, noticeSeen: false, uploads: false))
        let unseen = InlyBackupOptIn.migrate(InlyBackupInstall(enabled: true, noticeSeen: false))
        check("H5 an install that never saw the notice migrates to off", unseen.enabled == false && unseen.uploads == false)
        check("H5 no upload before opt-in", !InlyBackupCrypto.mayUpload(enabled: fresh.enabled, noticeSeen: fresh.noticeSeen, pendingDelete: false))
        let opted = InlyBackupOptIn.optIn()
        check("H5 opt-in starts the upload", opted.uploads && InlyBackupCrypto.mayUpload(enabled: opted.enabled, noticeSeen: opted.noticeSeen, pendingDelete: false))
        let dismissed = InlyBackupOptIn.dismiss()
        check("H5 dismissing does not opt in", !dismissed.enabled && dismissed.noticeSeen && !dismissed.uploads && !InlyBackupCrypto.mayUpload(enabled: dismissed.enabled, noticeSeen: dismissed.noticeSeen, pendingDelete: false))
        let kept = InlyBackupOptIn.migrate(InlyBackupInstall(enabled: true, noticeSeen: true))
        check("H5 an existing opted-in install stays on", kept == InlyBackupChoice(enabled: true, noticeSeen: true, uploads: true))

        let wrap = InlyBackupCrypto.wrapBackupKey(key, recovery: sample)
        let unwrapped = wrap.flatMap { InlyBackupCrypto.unwrapBackupKey($0, recovery: sample) }
        check("recovery wrap round trip", unwrapped.map { $0.withUnsafeBytes { Data($0) } } == key.withUnsafeBytes { Data($0) })
        check("B3 record name is stable", InlyBackupCrypto.recordName == "inly-hub-backup")

        check("H1 not found may create", InlyBackupDecisions.keyPlan(.notFound) == .createNew)
        check("H1 a read error waits", InlyBackupDecisions.keyPlan(.failed) == .retryLater)
        check("H1 an existing key is kept", InlyBackupDecisions.keyPlan(.found) == .useExisting)
        check("L3 found updates in place", InlyBackupDecisions.storePlan(.found) == .update)
        check("L3 missing adds", InlyBackupDecisions.storePlan(.notFound) == .add)
        check("H1 a failed read does not write", InlyBackupDecisions.storePlan(.failed) == .abort)
        check("H3 unwrap does not create", InlyBackupDecisions.enclavePlan(.failed, purpose: .unwrap) == .leaveAlone)
        check("H3 unwrap of a missing token waits", InlyBackupDecisions.enclavePlan(.notFound, purpose: .unwrap) == .leaveAlone)
        check("H3 wrap creates only when missing", InlyBackupDecisions.enclavePlan(.notFound, purpose: .wrap) == .create)
        check("H1 restore is not marked after a miss", !InlyBackupDecisions.markRestoreTried(.notReady))
        check("H1 restore is marked when none exists", InlyBackupDecisions.markRestoreTried(.confirmedNone))

        var toggle = InlyBackupDecisions.SwitchState(on: true, asking: false, deleting: false)
        toggle = InlyBackupDecisions.reduceSwitch(toggle, .userOff)
        check("B2 turning off asks and stays on", toggle == InlyBackupDecisions.SwitchState(on: true, asking: true, deleting: false))
        let cancelled = InlyBackupDecisions.reduceSwitch(toggle, .cancelOff)
        check("B2 cancel leaves backup on", cancelled.on && !cancelled.asking)
        let confirmed = InlyBackupDecisions.reduceSwitch(toggle, .confirmOff)
        check("B2 confirm turns off and deletes", !confirmed.on && confirmed.deleting)

        let secret = Data(repeating: 7, count: 32)
        let pair = P256.KeyAgreement.PrivateKey()
        let wrapped = InlyKeyWrap.wrap(secret: secret, to: pair.publicKey)
        check("key wrap round trip", wrapped.flatMap { InlyKeyWrap.unwrap($0, using: pair) } == secret)

        let legacy = Data(repeating: 9, count: 32)
        let stored = InlyVaultMigration.storedForm(legacyKey: legacy) { data in
            InlyKeyWrap.wrap(secret: data, to: pair.publicKey).flatMap { try? JSONEncoder().encode($0) }
        }
        check("migration stores a wrap", stored.starts(with: InlyVaultMigration.wrappedMagic))
        let back = InlyVaultMigration.open(stored: stored) { encoded in
            guard let wrapped = try? JSONDecoder().decode(InlyWrappedKey.self, from: encoded) else { return nil }
            return InlyKeyWrap.unwrap(wrapped, using: pair)
        }
        check("migration opens the same key", back == legacy)

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        check("29 days stays in the backup", InlyForgotten.includeInBackup(forgottenAt: now.addingTimeInterval(-29 * 24 * 60 * 60), now: now))
        check("L4 31 days leaves the backup", !InlyForgotten.includeInBackup(forgottenAt: now.addingTimeInterval(-31 * 24 * 60 * 60), now: now))
        var buffer: [UInt8] = [1, 2, 3, 4]
        let zeroed = InlyKeyWipe.zeroInPlace(&buffer)
        check("L1 zeroes the same buffer", zeroed == [0, 0, 0, 0] && buffer == [0, 0, 0, 0])
        check("in-flight save may commit while it still owns the launch", InlyBackupDecisions.mayCommitSave(mine: 3, runID: 3, enabled: true, pendingDelete: false, pendingErase: false))
        check("off refuses the write", !InlyBackupDecisions.mayCommitSave(mine: 3, runID: 4, enabled: false, pendingDelete: true, pendingErase: false))
        check("a landed save is dropped after Off even if the delete flag cleared", InlyBackupDecisions.mustDropStaleSave(wrote: true, mine: 3, runID: 5, enabled: true, pendingDelete: false, pendingErase: false))
        check("a refused write does not delete the current copy", !InlyBackupDecisions.mustDropStaleSave(wrote: false, mine: 3, runID: 5, enabled: true, pendingDelete: false, pendingErase: false))

        if failed == 0 { print("ALL PASS") } else { print("FAILED \(failed)"); exit(1) }
    }
}
