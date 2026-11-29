// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// iOS-runtime tests for InlyComsecShield (pasteboard, file protection, backup exclusion, notifications, curtain logic,
// Spotlight flags). Runs INSIDE the iPhone simulator via `simctl spawn`. Run: TESTING/unit/run-comsec-sim-tests.sh
import SwiftUI
import UIKit
import UserNotifications

/// Stand-in for the app's logo view (the real one lives in the app target).
struct TwoStrokeLogo: View { var body: some View { Color.clear } }

@main
struct InlyComsecShieldTests {
    static func main() {
        var passed = 0, failed = 0
        func check(_ n: String, _ ok: Bool) { if ok { passed += 1; print("PASS \(n)") } else { failed += 1; print("FAIL \(n)") } }

        // Pasteboard: a private named pasteboard, so the simulator's general clipboard is untouched.
        let now = Date()
        let opts = InlySecurePasteboard.options(now: now)
        check("pasteboard: localOnly (no Universal Clipboard)", opts[.localOnly] as? Bool == true)
        check("pasteboard: expires in 60 s", (opts[.expirationDate] as? Date).map { abs($0.timeIntervalSince(now) - 60) < 0.001 } == true)
        let pb = UIPasteboard.withUniqueName()
        InlySecurePasteboard.copy("vault phrase", pasteboard: pb, now: now)
        check("pasteboard: text is there right after copy", pb.string == "vault phrase")
        InlySecurePasteboard.copy("old secret", pasteboard: pb, now: now.addingTimeInterval(-61))
        check("pasteboard: expired item is gone", !pb.hasStrings)
        UIPasteboard.remove(withName: pb.name)

        // Files: plaintext scratch is excluded from backup and completely protected; secure delete removes it.
        let dirs = InlyComsecFiles.prepare()
        check("files: tmp, caches and session folders hardened", dirs.count == 3)
        check("files: every hardened folder excluded from backup", dirs.allSatisfy(InlyComsecFiles.isExcludedFromBackup))
        let url = try! InlyComsecFiles.writeScratch(Data("journal plaintext".utf8), name: "sim-test.txt")
        let prot = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.protectionKey] as? FileProtectionType
        print("info: scratch file protection = \(prot?.rawValue ?? "nil")")
        // The simulator does not implement Data Protection classes (it reports nil); on device the write uses
        // .completeFileProtection. Only fail if a *weaker* class is reported.
        check("files: scratch file not weaker than complete", prot == nil || prot == .complete)
        let dprot = (try? FileManager.default.attributesOfItem(atPath: dirs[2].path))?[.protectionKey] as? FileProtectionType
        print("info: session folder protection = \(dprot?.rawValue ?? "nil")")
        check("files: purgeScratch overwrites + unlinks", InlyComsecFiles.purgeScratch() >= 1 && !FileManager.default.fileExists(atPath: url.path))

        // Notifications: only fixed generic copy reaches the lock screen.
        let leak = UNMutableNotificationContent()
        leak.title = "Inly SI"; leak.subtitle = "Memory"; leak.body = "You told me about your diagnosis yesterday"
        InlyComsecNotifications.harden(leak)
        check("notifications: personal text replaced", leak.title == "Inly" && leak.subtitle.isEmpty && leak.body == "Something new is waiting in Inly.")
        let weekly = UNMutableNotificationContent()
        weekly.title = "Inly"; weekly.body = "A short check-in for this week, when you have a minute."
        InlyComsecNotifications.harden(weekly)
        check("notifications: weekly check-in copy kept (already generic)", weekly.title == "Inly" && weekly.body == "A short check-in for this week, when you have a minute.")
        // Logos only (Ry, Nov 29 2026): "Bloodbook" is no longer an approved lock-screen title.
        let named = UNMutableNotificationContent()
        named.title = "Bloodbook"; named.body = "A short check-in for this week, when you have a minute."
        InlyComsecNotifications.harden(named)
        check("notifications: world name off the lock screen", named.title == "Inly" && named.body == "Something new is waiting in Inly.")
        let wind = UNMutableNotificationContent()
        wind.title = "Wind down"; wind.body = "Your Future Self is ready, if you want it."
        InlyComsecNotifications.harden(wind)
        check("notifications: existing Future Self copy kept (already generic)", wind.title == "Wind down")

        // Curtain logic: no flash on cold launch, covers inactive/background once active, off while locked.
        typealias C = InlyPrivacyCurtainModifier
        check("curtain: not on cold launch", !C.shouldCover(phase: .inactive, beenActive: false, enabled: true))
        check("curtain: covers app switcher (inactive)", C.shouldCover(phase: .inactive, beenActive: true, enabled: true))
        check("curtain: covers background", C.shouldCover(phase: .background, beenActive: true, enabled: true))
        check("curtain: off while active", !C.shouldCover(phase: .active, beenActive: true, enabled: true))
        check("curtain: off while lock gate shows", !C.shouldCover(phase: .background, beenActive: true, enabled: false))
        check("curtain: colour is #690008", InlyPrivacyCurtain.red == Color(red: 105 / 255, green: 0, blue: 8 / 255))

        // Spotlight / Handoff.
        let act = NSUserActivity(activityType: "com.inly.hub.test")
        act.isEligibleForSearch = true; act.isEligibleForHandoff = true; act.isEligibleForPrediction = true
        InlyComsecSpotlight.harden(act)
        check("spotlight: activity not searchable / handed off / predicted",
              !act.isEligibleForSearch && !act.isEligibleForHandoff && !act.isEligibleForPrediction && !act.isEligibleForPublicIndexing)

        // Keychain: a spawned process has no Keychain entitlement, so this runs inside the app instead
        // (`-inlyComsecSelfTest YES`, see run-comsec-sim-tests.sh).

        print("\(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
