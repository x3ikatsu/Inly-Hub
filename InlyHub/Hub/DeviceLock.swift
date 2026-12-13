// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import LocalAuthentication
import SwiftUI

/// Device-owner lock. No in-app password: the phone itself is the key.
/// Face ID (or Touch ID) first, with the device passcode as Apple's own fallback.
@MainActor
@Observable
final class DeviceLock {
    private(set) var unlocked = false
    /// True once the owner has unlocked at least once this launch (the launch film plays after that).
    private(set) var everUnlocked = false
    private(set) var isChecking = false
    private(set) var problem: String?

    /// On by default. Settings > Security uses this key. Nil means on.
    static var isEnabled: Bool {
        get {
            let defaults = UserDefaults.standard
            if defaults.object(forKey: InlySettingsKey.appUnlock.rawValue) == nil { return true }
            return defaults.bool(forKey: InlySettingsKey.appUnlock.rawValue)
        }
        set { UserDefaults.standard.set(newValue, forKey: InlySettingsKey.appUnlock.rawValue) }
    }

    /// Back from the background after this long locks again.
    static let relockAfter: TimeInterval = 30
    private var backgroundedAt: Date?
    /// DEBUG `-inlySkipLock YES`: never asks, including after 30 s in the background.
    private var skipLock = false

    init() {
        if !Self.isEnabled {
            unlocked = true
            everUnlocked = true
            return
        }
        #if DEBUG
        // Simulator and device screenshots only: `-inlySkipLock YES`.
        if UserDefaults.standard.bool(forKey: InlySettingsKey.skipLock.rawValue) {
            skipLock = true
            unlocked = true
            everUnlocked = true
        }
        #endif
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .background:
            if unlocked { backgroundedAt = .now }
        case .active:
            if skipLock || !Self.isEnabled { unlocked = true; backgroundedAt = nil; return }
            if let since = backgroundedAt, Date.now.timeIntervalSince(since) >= Self.relockAfter {
                unlocked = false
            }
            backgroundedAt = nil
            if !unlocked { authenticate() }
        default:
            break
        }
    }

    func authenticate() {
        guard !unlocked, !isChecking, !skipLock, Self.isEnabled else { return }
        let context = LAContext()
        context.localizedCancelTitle = "Not now"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            problem = Self.describe(error)
            return
        }
        isChecking = true
        problem = nil
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock Inly") { success, error in
            let message = success ? nil : Self.describe(error as NSError?)
            Task { @MainActor in
                self.isChecking = false
                if success {
                    self.unlocked = true
                    self.everUnlocked = true
                    self.problem = nil
                } else {
                    self.problem = message
                }
            }
        }
    }

    nonisolated private static func describe(_ error: NSError?) -> String {
        guard let error, let code = LAError.Code(rawValue: error.code) else { return String(localized: "Locked to this iPhone's owner.") }
        switch code {
        case .passcodeNotSet:
            return String(localized: "Set a passcode on this iPhone to open Inly. Inly has no password of its own.")
        case .userCancel, .appCancel, .systemCancel:
            return String(localized: "Locked to this iPhone's owner.")
        case .biometryLockout:
            return String(localized: "Face ID is locked. Use the iPhone passcode.")
        default:
            return String(localized: "Couldn't confirm it's you. Try again.")
        }
    }
}

/// The gate: pure #000000 and the master Inly logo (plusLighter, never redrawn). No extra text.
struct LockGate: View {
    var lock: DeviceLock

    var body: some View {
        ZStack {
            Inly.Color.pfpBlack.ignoresSafeArea()
            InlyAppLogo()
                .blendMode(.plusLighter)
                .frame(width: 72, height: 72)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .onTapGesture { lock.authenticate() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Inly is locked")
        .accessibilityHint(lock.problem ?? "Double-tap to unlock with Face ID or passcode.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { lock.authenticate() }
        .onAppear { lock.authenticate() }
    }
}
