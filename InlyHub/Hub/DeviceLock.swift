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

    /// Back from the background after this long locks again. ContinuousClock, so a wall-clock change cannot shorten it.
    static let relockAfter: Duration = .seconds(30)
    private let clock = ContinuousClock()
    private var backgroundedAt: ContinuousClock.Instant?
    /// DEBUG `-inlySkipLock YES`: never asks, including after 30 s in the background.
    private var skipLock = false
    /// The live gate. HubRootView reads this when a Calm intent arrives before scenePhase updates.
    static weak var current: DeviceLock?

    init() {
        Self.current = self
        #if DEBUG
        // Simulator and device screenshots only: `-inlySkipLock YES`.
        if UserDefaults.standard.bool(forKey: "inlySkipLock") {
            skipLock = true
            unlocked = true
            everUnlocked = true
        }
        #endif
    }

    /// False once a background stay has reached the relock window, even if `unlocked` has not flipped yet.
    /// A negative elapsed time (clock step backward) locks too.
    var protectsSurfaces: Bool {
        if skipLock { return true }
        if !unlocked { return false }
        if backgroundStayExpired() { return false }
        return true
    }

    /// Lock immediately when the background stay is already long enough. No prompt by itself.
    func relockIfBackgroundExpired() {
        guard !skipLock, backgroundStayExpired() else { return }
        unlocked = false
    }

    private func backgroundStayExpired() -> Bool {
        guard let since = backgroundedAt else { return false }
        let elapsed = since.duration(to: clock.now)
        return elapsed < Duration.zero || elapsed >= Self.relockAfter
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .background:
            if unlocked { backgroundedAt = clock.now }
        case .inactive:
            // Coming forward is inactive, then active. Lock here so a Calm intent
            // posted during inactive cannot treat the previous unlock as still valid.
            relockIfBackgroundExpired()
        case .active:
            if skipLock { unlocked = true; backgroundedAt = nil; return }
            relockIfBackgroundExpired()
            backgroundedAt = nil
            if !unlocked { authenticate() }
        default:
            break
        }
    }

    func authenticate() {
        guard !unlocked, !isChecking, !skipLock else { return }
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
        guard let error, let code = LAError.Code(rawValue: error.code) else { return "Locked to this iPhone's owner." }
        switch code {
        case .passcodeNotSet:
            return "Set a passcode on this iPhone to open Inly. Inly has no password of its own."
        case .userCancel, .appCancel, .systemCancel:
            return "Locked to this iPhone's owner."
        case .biometryLockout:
            return "Face ID is locked. Use the iPhone passcode."
        default:
            return "Couldn't confirm it's you. Try again."
        }
    }
}

/// The gate: black, the mark, one quiet button. Covers everything until the owner is confirmed.
struct LockGate: View {
    var lock: DeviceLock

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 22) {
                Spacer()
                TwoStrokeLogo()
                    .frame(width: 44, height: 44)
                Text("Locked to you")
                    .font(.inly(15, weight: .medium))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.78))
                    .multilineTextAlignment(.center)
                if let problem = lock.problem {
                    Text(problem)
                        .font(.inly(13))
                        .foregroundStyle(.white.opacity(0.5))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button {
                    lock.authenticate()
                } label: {
                    Label("Unlock with Face ID", systemImage: "faceid")
                        .font(.inly(15, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .frame(minHeight: 46)
                        .background(.white.opacity(0.1), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.2), lineWidth: 0.5))
                }
                .buttonStyle(HubPressStyle())
                .disabled(lock.isChecking)
                .padding(.bottom, 60)
                .accessibilityLabel("Unlock with Face ID or passcode")
            }
        }
    }
}
