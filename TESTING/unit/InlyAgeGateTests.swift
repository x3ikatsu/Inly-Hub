// Age hold: under 18 stops, 18 or older passes, and no birthdate is stored.
// Run: TESTING/unit/run-age-gate-tests.sh
#if INLY_XCTEST_HOST
@testable import InlyHub
#endif
import Foundation

nonisolated enum InlyAgeGateChecks {
    static func run() -> Int {
        var failed = 0
        func check(_ name: String, _ ok: Bool) {
            if ok { print("PASS \(name)") } else { failed += 1; print("FAIL \(name)") }
        }

        let under = UserDefaults(suiteName: "inly.agegate.under")!
        under.removePersistentDomain(forName: "inly.agegate.under")
        let before = Set(under.dictionaryRepresentation().keys)
        check("under 18 is blocked", InlyAgeGate.decide(says18OrOlder: false) == .stop)
        check("deciding does not store anything", Set(under.dictionaryRepresentation().keys) == before)
        check("under 18 does not pass", !InlyAgeGate.hasPassed(under))

        let older = UserDefaults(suiteName: "inly.agegate.older")!
        older.removePersistentDomain(forName: "inly.agegate.older")
        let olderBefore = Set(older.dictionaryRepresentation().keys)
        check("18 or older passes", InlyAgeGate.decide(says18OrOlder: true) == .pass)
        InlyAgeGate.recordPass(older)
        check("pass flag is set", InlyAgeGate.hasPassed(older))
        let added = Set(older.dictionaryRepresentation().keys).subtracting(olderBefore)
        check("only the pass flag is added", added == [InlyAgeGate.passKey])
        check("no birthdate is stored", !storesBirthdate(older))

        let legacy = UserDefaults(suiteName: "inly.agegate.legacy")!
        legacy.removePersistentDomain(forName: "inly.agegate.legacy")
        legacy.set(true, forKey: InlyOnboardingMemory.seenKey)
        InlyAgeGate.migrateLegacy(legacy)
        check("someone who already finished is not asked", InlyAgeGate.hasPassed(legacy))

        let named = UserDefaults(suiteName: "inly.agegate.named")!
        named.removePersistentDomain(forName: "inly.agegate.named")
        named.set("Zoey", forKey: InlyOnboardingMemory.legacyNameKey)
        InlyAgeGate.migrateLegacy(named)
        check("a saved name from the old flow is not asked", InlyAgeGate.hasPassed(named))

        let armed = UserDefaults(suiteName: "inly.agegate.armed")!
        armed.removePersistentDomain(forName: "inly.agegate.armed")
        InlyAgeGate.arm(armed)
        armed.set(true, forKey: InlyOnboardingMemory.seenKey)
        InlyAgeGate.migrateLegacy(armed)
        check("a new install that has not passed stays blocked", !InlyAgeGate.hasPassed(armed))
        check("arming stores no birthdate", !storesBirthdate(armed))

        check("backup off with a copy does not say the chats stay", InlyOnboardingPrivacy.stayLine(backupEnabled: false, encryptedCopyExists: true) == nil)
        check("backup on with no copy does not say the chats stay", InlyOnboardingPrivacy.stayLine(backupEnabled: true, encryptedCopyExists: false) == nil)
        check("backup off and no copy can say the chats stay", InlyOnboardingPrivacy.stayLine(backupEnabled: false, encryptedCopyExists: false) == InlyOnboardingCopy.stay)
        check("backup on with a copy does not say the chats stay", InlyOnboardingPrivacy.stayLine(backupEnabled: true, encryptedCopyExists: true) == nil)

        let stopped = UserDefaults(suiteName: "inly.agegate.stopped")!
        stopped.removePersistentDomain(forName: "inly.agegate.stopped")
        let stoppedBefore = Set(stopped.dictionaryRepresentation().keys)
        check("under 18 chooses stop", InlyAgeGate.decide(says18OrOlder: false) == .stop)
        InlyAgeGate.recordStop(stopped)
        check("stop flag is set", InlyAgeGate.hasStopped(stopped))
        check("stop does not pass", !InlyAgeGate.hasPassed(stopped))
        let stoppedAdded = Set(stopped.dictionaryRepresentation().keys).subtracting(stoppedBefore)
        check("only the stop flag is added", stoppedAdded == [InlyAgeGate.stoppedKey])
        check("stop stores no birthdate", !storesBirthdate(stopped))
        let relaunch = UserDefaults(suiteName: "inly.agegate.stopped")!
        check("a relaunch still shows the stop", InlyAgeGate.hasStopped(relaunch))
        check("a relaunch does not pass", !InlyAgeGate.hasPassed(relaunch))
        check("a relaunch reads the same stop flag", relaunch.bool(forKey: InlyAgeGate.stoppedKey))

        let legacyStop = UserDefaults(suiteName: "inly.agegate.legacyStop")!
        legacyStop.removePersistentDomain(forName: "inly.agegate.legacyStop")
        legacyStop.set(true, forKey: InlyOnboardingMemory.seenKey)
        legacyStop.set("Zoey", forKey: InlyOnboardingMemory.legacyNameKey)
        InlyAgeGate.recordStop(legacyStop)
        InlyAgeGate.migrateLegacy(legacyStop)
        check("a stopped legacy install is not migrated past the stop", InlyAgeGate.hasStopped(legacyStop) && !InlyAgeGate.hasPassed(legacyStop))

        let lines = [
            InlyOnboardingCopy.houses, InlyOnboardingCopy.si, InlyOnboardingCopy.askName,
            InlyOnboardingCopy.stay, InlyOnboardingCopy.pass, InlyOnboardingCopy.under,
            InlyOnboardingCopy.stop
        ]
        check("onboarding lines do not promise an encrypted copy", lines.allSatisfy { !$0.localizedCaseInsensitiveContains("icloud") && !$0.localizedCaseInsensitiveContains("encrypt") })
        check("onboarding lines do not promise a model", lines.allSatisfy { !$0.localizedCaseInsensitiveContains("model") })
        check("Zoey does not claim to remember, learn, run, or back up", lines.allSatisfy { !hitsBannedZoeyWord($0) })
        check("banned ai does not match inside again", !hitsBannedZoeyWord("again"))
        check("the tour starts with Zoey", InlyOnboardingCopy.houses.hasPrefix("Hi, I\u{2019}m Zoey."))
        check("18+ hold label", InlyOnboardingCopy.pass == "I\u{2019}m 18+")
        check("not 18+ hold label", InlyOnboardingCopy.under == "I\u{2019}m not 18+")
        check("hold fill starts empty", InlyHoldConfirmPolicy.progress(elapsed: 0) == 0)
        check("hold fill completes at duration", InlyHoldConfirmPolicy.progress(elapsed: InlyHoldConfirmPolicy.duration) == 1)
        check("hold fill is mid way", abs(InlyHoldConfirmPolicy.progress(elapsed: InlyHoldConfirmPolicy.duration / 2) - 0.5) < 0.0001)
        check("slide off cancels even when full", InlyHoldConfirmPolicy.release(progress: 1, stillInside: false) == .cancel)
        check("release before full cancels", InlyHoldConfirmPolicy.release(progress: 0.9, stillInside: true) == .cancel)
        check("full hold inside confirms", InlyHoldConfirmPolicy.release(progress: 1, stillInside: true) == .confirm)


        if failed == 0 { print("ALL PASS") } else { print("\(failed) FAILED") }
        return failed
    }

    /// Whole words only, so "ai" does not match inside "again".
    static let bannedZoeyWords = [
        "remember", "learn", "i run", "back up", "backup",
        "person", "human", "ai", "assistant", "bot", "feelings", "body",
    ]

    static func hitsBannedZoeyWord(_ line: String) -> Bool {
        let lower = line.lowercased()
        return bannedZoeyWords.contains { word in
            let pattern = "\\b\(NSRegularExpression.escapedPattern(for: word))\\b"
            return lower.range(of: pattern, options: .regularExpression) != nil
        }
    }

    static func storesBirthdate(_ defaults: UserDefaults) -> Bool {
        defaults.dictionaryRepresentation().keys.contains { key in
            let lower = key.lowercased()
            return lower.contains("birth") || lower.contains("dob") || lower.contains("dateofbirth")
        }
    }
}

#if !INLY_XCTEST_HOST
@main
struct InlyAgeGateTests {
    static func main() {
        exit(InlyAgeGateChecks.run() == 0 ? 0 : 1)
    }
}
#endif
