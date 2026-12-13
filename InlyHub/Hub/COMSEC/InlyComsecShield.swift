// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// COMSEC EMSEC-for-iPhone: close the OS side channels (approved by Ry, 23 Nov 2026). Public Inly Hub only; this file
// compiles to nothing in Inly Admin. Contract: mind-gateway/docs/COMSEC-SPEC.md section 4.
//   - app-switcher privacy curtain        - no backup + complete protection for plaintext scratch / temp / sessions
//   - no Spotlight / Handoff indexing      - sensitive-input modifier     - local-only, 60 s expiring clipboard
//   - generic lock-screen notification copy
#if !INLY_ADMIN
import CoreSpotlight
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications

// MARK: - Launch / scene hooks

enum InlyComsecRuntime {
    /// Called once from InlyHubApp.init().
    static func installOnLaunch() {
        _ = InlyComsecFiles.prepare()
        _ = InlyComsecFiles.purgeScratch()  // anything left from a crash is scrubbed
        InlyComsecSpotlight.disable()
        #if DEBUG
        InlyComsecSelfTest.runIfRequested()
        #endif
    }

    /// Called from the root scenePhase observer.
    static func sceneChanged(_ phase: ScenePhase) {
        if phase == .background {
            InlyComsecSyncManager.shared.lock()   // zero live sync session keys
            _ = InlyComsecFiles.purgeScratch()     // scrub plaintext scratch / temp
        }
    }
}

#if DEBUG
/// Simulator verification hook: `-inlyComsecSelfTest YES` runs the Keychain / file checks inside the real app
/// (a spawned test binary has no Keychain access) and writes tmp/inly-comsec-selftest.json. Test account only.
enum InlyComsecSelfTest {
    static func runIfRequested() {
        guard UserDefaults.standard.bool(forKey: InlySettingsKey.comsecSelfTest.rawValue) else { return }
        var r: [String: Bool] = [:]
        let key = InlySecureBytes(copying: Data(repeating: 9, count: 32))
        r["keychain_sync_saved"] = InlyComsecKeychain.save(key, .sync, account: "comsec-selftest")
        let back = InlyComsecKeychain.load(.sync, account: "comsec-selftest")
        r["keychain_sync_round_trip"] = back.map { (try? $0.withBytes { Data($0) }) == Data(repeating: 9, count: 32) } ?? false
        r["keychain_sync_purged"] = InlyComsecKeychain.deleteAll(.sync) && InlyComsecKeychain.load(.sync, account: "comsec-selftest") == nil
        let dirs = InlyComsecFiles.prepare()
        r["scratch_dirs_hardened"] = dirs.count == 3
        r["scratch_dirs_excluded_from_backup"] = dirs.allSatisfy(InlyComsecFiles.isExcludedFromBackup)
        if let url = try? InlyComsecFiles.writeScratch(Data("selftest".utf8), name: "selftest.txt") {
            r["scratch_secure_delete"] = InlyComsecFiles.secureDelete(url) && !FileManager.default.fileExists(atPath: url.path)
        }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("inly-comsec-selftest.json")
        try? JSONSerialization.data(withJSONObject: r, options: [.sortedKeys]).write(to: out)
    }
}
#endif

// MARK: - App-switcher privacy curtain

/// Covers the whole window whenever the scene is not active, so iOS never snapshots a chat, journal or memory into
/// the app switcher. Only after the scene has been active once (no flash on cold launch), and only while unlocked
/// (the lock gate already covers everything otherwise, and Face ID makes the scene briefly inactive).
struct InlyPrivacyCurtainModifier: ViewModifier {
    var enabled: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var beenActive = false

    static func shouldCover(phase: ScenePhase, beenActive: Bool, enabled: Bool) -> Bool {
        enabled && beenActive && phase != .active
    }

    private var forced: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: InlySettingsKey.comsecCurtainPreview.rawValue)  // screenshot hook only
        #else
        false
        #endif
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if forced || Self.shouldCover(phase: scenePhase, beenActive: beenActive, enabled: enabled) {
                    InlyPrivacyCurtain()
                }
            }
                .onChange(of: scenePhase, initial: true) { _, p in if p == .active { beenActive = true } }
    }
}

struct InlyPrivacyCurtain: View {
    static let red = Color(red: 0x69 / 255, green: 0x00 / 255, blue: 0x08 / 255)  // #690008

    var body: some View {
        ZStack {
            Color.black
            #if INLY_ADMIN
            RadialGradient(colors: [Self.red, Self.red.opacity(0.55), .black], center: .center,
                           startRadius: 0, endRadius: 520)
            #endif
            // hub-si-header-fix (Ry 29 Nov, "just make it black with the logo exactly how it is"): public Hub drops the
            // red radial glow. Still opaque true black (#000000), full screen, same logo, size, opacity and triggers.
            InlyAppLogo()
                .blendMode(.plusLighter)
                .frame(width: 44, height: 44)
                .opacity(0.9)
        }
        .ignoresSafeArea()
        .allowsHitTesting(true)
        .accessibilityHidden(true)
        .accessibilityIdentifier("comsec.curtain")
    }
}

extension View {
    func inlyPrivacyCurtain(enabled: Bool = true) -> some View { modifier(InlyPrivacyCurtainModifier(enabled: enabled)) }
}

// MARK: - Spotlight / Handoff

enum InlyComsecSpotlight {
    /// Inly Hub never indexes private data. This clears anything an older build or the system may hold.
    static func disable() {
        CSSearchableIndex.default().deleteAllSearchableItems { _ in }
        NSUserActivity.deleteAllSavedUserActivities {}
    }

    /// For any future NSUserActivity: no search, no Handoff, no Siri prediction, no public indexing.
    static func harden(_ activity: NSUserActivity) {
        activity.isEligibleForSearch = false
        activity.isEligibleForHandoff = false
        activity.isEligibleForPrediction = false
        activity.isEligibleForPublicIndexing = false
    }
}

// MARK: - Sensitive input

enum InlySensitiveLevel {
    /// Journal, notes, check-ins: no autocorrect learning, no smart text; sentence case kept for comfort.
    case `private`
    /// Codes, pairing secrets, passphrases: nothing learned, nothing capitalised, nothing auto-filled.
    case secret
}

struct InlySensitiveInputModifier: ViewModifier {
    var level: InlySensitiveLevel

    func body(content: Content) -> some View {
        switch level {
        case .private:
            content
                .autocorrectionDisabled(true)
                .textContentType(nil)
                .privacySensitive()
        case .secret:
            content
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
                .textContentType(nil)
                .keyboardType(.asciiCapable)
                .privacySensitive()
        }
    }
}

extension View {
    func inlySensitiveInput(_ level: InlySensitiveLevel = .private) -> some View {
        modifier(InlySensitiveInputModifier(level: level))
    }
}

// MARK: - Expiring, local-only clipboard

@MainActor
enum InlySecurePasteboard {
    static let lifetime: TimeInterval = 60

    /// Local only (no Universal Clipboard / Handoff to the Mac) and gone after 60 seconds.
    static func options(now: Date = .now, lifetime: TimeInterval = lifetime) -> [UIPasteboard.OptionsKey: Any] {
        [.localOnly: true, .expirationDate: now.addingTimeInterval(lifetime)]
    }

    static func copy(_ text: String, pasteboard: UIPasteboard = .general, now: Date = .now) {
        pasteboard.setItems([[UTType.utf8PlainText.identifier: text]], options: options(now: now))
    }


}

// MARK: - Lock-screen notifications

enum InlyComsecNotifications {
    static let genericTitle = "Inly"
    static let genericBody = String(localized: "Something new is waiting in Inly.")
    /// Fixed, non-personal copy that is allowed on the lock screen (no message, memory or journal text).
    static let approved: Set<String> = [
        "Inly", "Something new is waiting in Inly.",
        "Wind down", "Your Future Self is ready, if you want it.",
        "A short check-in for this week, when you have a minute.",
    ]

    static func isGeneric(title: String, subtitle: String, body: String) -> Bool {
        approved.contains(title) && (subtitle.isEmpty || approved.contains(subtitle)) && approved.contains(body)
    }

    /// Anything not on the fixed list is replaced with the generic line before it is scheduled.
    static func harden(_ c: UNMutableNotificationContent) {
        if !isGeneric(title: c.title, subtitle: c.subtitle, body: c.body) {
            c.title = genericTitle
            c.subtitle = ""
            c.body = genericBody
        }
    }
}
#endif
