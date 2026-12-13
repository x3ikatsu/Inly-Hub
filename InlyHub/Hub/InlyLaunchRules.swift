// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Pure launch rules (Foundation only) so they can be checked by Tools/LaunchEval/run.sh without the app.

import Foundation

/// The opening intro (app logo + motto on black) is on screen for exactly 6.0 seconds,
/// on every cold launch, in both Inly and Inly Admin (a tap skips it). The fade-out is inside the 6.0 s.
nonisolated enum InlyIntroTiming {
    static let total: Duration = .seconds(6)
    static let fadeOut: Duration = .milliseconds(400)
    static var holdBeforeFade: Duration { total - fadeOut }
    static var totalSeconds: Double { seconds(total) }
    static var fadeSeconds: Double { seconds(fadeOut) }

    static func seconds(_ d: Duration) -> Double {
        let c = d.components
        return Double(c.seconds) + Double(c.attoseconds) / 1e18
    }

    /// Runs the intro schedule on a precise clock: `fade` fires at 5.6 s (skipped with
    /// Reduce Motion, which cuts instead of fading), `finish` at exactly 6.0 s.
    /// Returns the measured on-screen time, or nil if cancelled.
    @MainActor
    @discardableResult
    static func run<C: Clock>(
        clock: C,
        reduceMotion: Bool,
        fade: () -> Void,
        finish: () -> Void
    ) async -> Duration? where C.Duration == Duration {
        let start = clock.now
        if !reduceMotion {
            do { try await clock.sleep(until: start.advanced(by: holdBeforeFade), tolerance: .zero) } catch { return nil }
            fade()
        }
        do { try await clock.sleep(until: start.advanced(by: total), tolerance: .zero) } catch { return nil }
        let shown = start.duration(to: clock.now)
        finish()
        return shown
    }
}

/// Zoey's onboarding (houses, basic mode, and the name) shows once: on the first
/// launch after the app is downloaded. The flag lives in UserDefaults, which iOS deletes with
/// the app, so deleting and reinstalling shows it again, but no update, migration or vault
/// upgrade can bring it back.
///
/// The old bug (since day one): the gate only skipped onboarding when a name was saved, and
/// it read the name from UserDefaults. Skipping the name, or the name moving into the Keychain
/// (protected prefs), sent every launch back into onboarding.
nonisolated enum InlyOnboardingMemory {
    static let seenKey = InlySettingsKey.seenOpen.rawValue
    static let legacyNameKey = InlySettingsKey.profileName.rawValue

    enum Opening: Equatable {
        /// First launch after download: intro, then onboarding.
        case firstRun
        /// Every later launch: intro, then straight into the app.
        case returning
    }

    static func opening(_ defaults: UserDefaults = .standard) -> Opening {
        if defaults.bool(forKey: seenKey) { return .returning }
        // Builds before the flag existed: a saved name means they already went through it.
        let legacyName = (defaults.string(forKey: legacyNameKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !legacyName.isEmpty {
            markShown(defaults)
            return .returning
        }
        return .firstRun
    }

    /// Called the moment onboarding appears (not when it finishes), so quitting halfway
    /// through still counts as shown.
    static func markShown(_ defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: seenKey)
    }
}

/// Sign in with Apple results, sorted so the user sees a clear note on a real problem
/// and nothing at all when they simply cancel.
nonisolated enum InlyAppleSignInOutcome: Equatable {
    case canceled
    case unavailable
    case failed

    /// `ASAuthorizationError.errorDomain`.
    static let authorizationDomain = "com.apple.AuthenticationServices.AuthorizationError"

    static func classify(domain: String, code: Int) -> InlyAppleSignInOutcome {
        guard domain == authorizationDomain else { return .failed }
        switch code {
        case 1001: return .canceled          // .canceled
        case 1000, 1003: return .unavailable // .unknown (missing entitlement, no Apple Account), .notHandled
        default: return .failed              // .invalidResponse, .failed, .notInteractive, ...
        }
    }

    static func classify(_ error: Error) -> InlyAppleSignInOutcome {
        let ns = error as NSError
        return classify(domain: ns.domain, code: ns.code)
    }

    var title: String? {
        switch self {
        case .canceled: return nil
        case .unavailable: return String(localized: "Sign in with Apple isn't available yet")
        case .failed: return String(localized: "Sign in with Apple didn't go through")
        }
    }

    var detail: String? {
        switch self {
        case .canceled: return nil
        case .unavailable: return String(localized: "You can keep using Inly without it. Nothing is lost.")
        case .failed: return String(localized: "Check your connection and try again.")
        }
    }
}

/// Inly SI's first-use page (title, short intro, About sheet, Get Started) shows once: the
/// first time someone swipes to Inly SI. Same rule as onboarding: a UserDefaults flag set
/// the moment it appears, so no update can bring it back; deleting the app resets it.
nonisolated enum InlySIIntroMemory {
    static let seenKey = InlySettingsKey.seenInlySI.rawValue

    static func shouldShow(_ defaults: UserDefaults = .standard) -> Bool {
        !defaults.bool(forKey: seenKey)
    }

    static func markShown(_ defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: seenKey)
    }
}

/// Conversation suggestions on the empty state of every new Inly SI chat. Tapping one sends
/// its title as the message.
nonisolated enum InlySISuggestions {
    struct Chip: Equatable, Sendable, Identifiable {
        var id: String { title }
        let title: String
        let symbol: String
    }

    static let slowDown = Chip(title: String(localized: "Help me slow down"), symbol: "wind")
    static let poem = Chip(title: String(localized: "Write a poem for how I feel"), symbol: "text.quote")
    static let day = Chip(title: String(localized: "Summarize my day"), symbol: "heart.text.square")
    static let journal = Chip(title: String(localized: "Start a journal entry"), symbol: "book.closed")

    /// "Summarize my day" only when the health summary tool can actually run (or ask).
    static func chips(healthSummaryAvailable: Bool) -> [Chip] {
        healthSummaryAvailable ? [slowDown, poem, day, journal] : [slowDown, poem, journal]
    }
}

/// The age hold stores two bools and nothing else. Never a birthdate.
nonisolated enum InlyAgeGate {
    static let passKey = InlySettingsKey.agePassed.rawValue
    static let stoppedKey = InlySettingsKey.ageStopped.rawValue

    enum Decision: Equatable, Sendable {
        case pass
        case stop
    }

    static func decide(says18OrOlder: Bool) -> Decision {
        says18OrOlder ? .pass : .stop
    }

    static func hasPassed(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: passKey)
    }

    static func hasStopped(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: stoppedKey)
    }

    /// The pass flag only.
    static func recordPass(_ defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: passKey)
    }

    /// The stop flag only. A later launch reads this and shows the stop screen.
    static func recordStop(_ defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: stoppedKey)
    }

    /// This install has reached the age tap and has not passed. Writes false on the same key.
    static func arm(_ defaults: UserDefaults = .standard) {
        if defaults.object(forKey: passKey) == nil {
            defaults.set(false, forKey: passKey)
        }
    }

    /// People who already finished the one-time flow before the age tap existed are not asked.
    /// Runs only while the pass key has never been written. A saved name counts, same as the old gate.
    static func migrateLegacy(_ defaults: UserDefaults = .standard) {
        guard !hasStopped(defaults) else { return }
        guard defaults.object(forKey: passKey) == nil else { return }
        let seen = defaults.bool(forKey: InlyOnboardingMemory.seenKey)
        let legacyName = (defaults.string(forKey: InlyOnboardingMemory.legacyNameKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if seen || !legacyName.isEmpty {
            defaults.set(true, forKey: passKey)
        }
    }
}


/// Hold-to-confirm for the age gate (and any later hold-fill control). Slide off cancels; there is no extra confirm.
nonisolated enum InlyHoldConfirmPolicy {
    /// Longer than the nav hold (0.15 s), so agreeing to 18+ is deliberate, still a single gesture.
    static let duration: Double = 0.60

    enum Release: Equatable, Sendable {
        case confirm
        case cancel
    }

    static func progress(elapsed: Double, duration: Double = duration) -> Double {
        guard duration > 0 else { return 1 }
        if elapsed <= 0 { return 0 }
        return min(1, elapsed / duration)
    }

    /// Lifting the finger, or sliding off the button, never confirms unless the fill already finished while inside.
    static func release(progress: Double, stillInside: Bool) -> Release {
        (stillInside && progress >= 1) ? .confirm : .cancel
    }

    /// A tick haptic at these fill points while the finger stays down.
    static func tickIndex(progress: Double) -> Int {
        if progress >= 1 { return 4 }
        if progress >= 0.75 { return 3 }
        if progress >= 0.5 { return 2 }
        if progress >= 0.25 { return 1 }
        return 0
    }
}

/// Local facts the onboarding line is allowed to trust. Same keys the backup stores.
nonisolated enum InlyOnboardingFacts {
    static let backupEnabledKey = InlySettingsKey.hubBackupEnabled.rawValue
    static let backupHighWaterKey = InlySettingsKey.hubBackupHighWater.rawValue

    static func backupEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: backupEnabledKey)
    }

    /// A saved revision means an encrypted copy has been written. High water stays after a failed delete.
    static func encryptedCopyExists(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.integer(forKey: backupHighWaterKey) > 0
    }
}

/// The stay line only when backup is off and no encrypted copy exists.
nonisolated enum InlyOnboardingPrivacy {
    static func stayLine(backupEnabled: Bool, encryptedCopyExists: Bool) -> String? {
        if !backupEnabled && !encryptedCopyExists {
            return InlyOnboardingCopy.stay
        }
        return nil
    }
}

/// Exact public onboarding lines. Zoey speaks in plain words.
/// She does not claim to remember, learn, run on the phone, or back anything up.
nonisolated enum InlyOnboardingCopy {
    static let houses = String(localized: "Hi, I\u{2019}m Zoey. This is Home. LUV is on the left, H3r on the right.")
    static let si = String(localized: "Swipe left for basic mode. It only has set replies. I can\u{2019}t chat yet.")
    static let askName = String(localized: "What should I call you?")
    static let namePlaceholder = String(localized: "Name (optional)")
    static let stay = String(localized: "I don\u{2019}t take your chats off this iPhone.")
    static let pass = String(localized: "I\u{2019}m 18+")
    static let under = String(localized: "I\u{2019}m not 18+")
    static let stop = String(localized: "Inly Hub is for adults 18 and over.")
    static let continueTitle = String(localized: "Continue")
}
