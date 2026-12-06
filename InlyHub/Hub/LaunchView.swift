import SwiftUI

/// Opening gate, then the field intro, matching the web IPhoneDevice flow.
struct LaunchView: View {
    var onEnter: () -> Void

    @State private var gate: Gate = LaunchView.openingGate()
    #if !INLY_ADMIN
    @State private var stage: InlyOnboardingStage = LaunchView.openingStage()
    @State private var beat = ""
    #endif
    @State private var leaving = false
    #if !INLY_ADMIN
    @State private var name = ""
    #endif

    /// first: intro, then onboarding (public) or sign-in (admin). ret: intro, then the app.
    /// intro: onboarding itself. adminSignIn: Inly Admin's motto + Sign in with Apple screen.
    enum Gate { case first, ret, intro, app, adminSignIn }

    var body: some View {
        ZStack {
            #if !INLY_ADMIN
            if gate == .intro {
                intro
                    .opacity(leaving ? 0 : 1)
            }
            #endif
            #if INLY_ADMIN
            if gate == .adminSignIn {
                AdminSignInView(onDone: finishAdminSignIn)
                    .opacity(leaving ? 0 : 1)
                    .transition(.opacity)
            }
            #endif
            #if INLY_ADMIN
            // Inly Admin skips the 6.0 s opening intro (Ry, Nov 26 2026): straight to introFinished(),
            // which goes to the app, or to the Sign in with Apple screen when no Apple ID is stored.
            if gate == .first || gate == .ret {
                Color.black.ignoresSafeArea()
                    .onAppear { introFinished() }
            }
            #else
            if gate == .first || gate == .ret {
                InlyIntroScreen(onFinish: introFinished)
            }
            #endif
        }
        .preferredColorScheme(.dark)
        .onAppear {
            LaunchClock.mark("launch appear")
            #if DEBUG && !INLY_ADMIN
            applyDebugStage()
            #endif
        }
    }

    #if !INLY_ADMIN
    private var intro: some View {
        InlyOnboardingFlow(
            stage: stage,
            beat: beat,
            name: $name,
            onContinue: next,
            onPass: finish,
            onUnderage: stop
        )
    }

    private func next() {
        let motion: Animation? = UIAccessibility.isReduceMotionEnabled ? nil : .easeInOut(duration: 0.7)
        withAnimation(motion) {
            switch stage {
            case .houses: stage = .si
            case .si: stage = .name
            case .name, .stop: break
            }
        }
    }

    private func stop() {
        InlyAgeGate.recordStop()
        let motion: Animation? = UIAccessibility.isReduceMotionEnabled ? nil : .easeInOut(duration: 0.7)
        withAnimation(motion) { stage = .stop }
    }

    private func finish() {
        InlyAgeGate.recordPass()
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty {
            IntroMemory.saveName(clean)
        }
        leaving = true
        withAnimation(.easeOut(duration: 0.42)) { leaving = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.46) {
            onEnter()
        }
    }

    /// After the one-time tour has already been seen, only the age tap remains.
    static func openingStage() -> InlyOnboardingStage {
        if InlyAgeGate.hasStopped() { return .stop }
        if InlyOnboardingMemory.opening() == .returning, !InlyAgeGate.hasPassed() {
            return .name
        }
        return .houses
    }
    #endif

    /// The 6.0 s intro is over (it fades itself out inside those 6.0 s).
    private func introFinished() {
        #if INLY_ADMIN
        // Inly Admin has no onboarding: intro, then motto + Sign in with Apple, then the app.
        guard gate == .first || gate == .ret else { return }
        if IntroMemory.appleUserID != nil {
            onEnter()
        } else {
            withAnimation(.easeOut(duration: 0.3)) { gate = .adminSignIn }
        }
        #else
        switch gate {
        case .first:
            // Mark onboarding shown the moment it appears, so it never comes back.
            // Arm the age flag first, so a later migration cannot treat this launch as already passed.
            InlyAgeGate.arm()
            InlyOnboardingMemory.markShown()
            gate = .intro
        case .ret:
            onEnter()
        case .intro, .app, .adminSignIn:
            break
        }
        #endif
    }

    #if INLY_ADMIN
    private func finishAdminSignIn() {
        withAnimation(.easeOut(duration: 0.28)) { leaving = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            onEnter()
        }
    }
    #endif

    private static func openingGate() -> Gate {
        #if DEBUG
        // `-inlyForceFirstRun YES` or `-inlyForceGate first` simulates a first launch
        // without deleting the owner's profile or journal.
        if UserDefaults.standard.bool(forKey: InlySettingsKey.forceFirstRun.rawValue) { return .first }
        if let force = UserDefaults.standard.string(forKey: InlySettingsKey.forceGate.rawValue) {
            switch force {
            case "first": return .first
            case "return", "ret": return .ret
            #if !INLY_ADMIN
            case "intro": return .intro
            #endif
            #if INLY_ADMIN
            case "signin": return .adminSignIn
            #endif
            default: break
            }
        }
        #if !INLY_ADMIN
        if UserDefaults.standard.string(forKey: InlySettingsKey.introStage.rawValue) != nil { return .intro }
        #endif
        #endif
        #if !INLY_ADMIN
        InlyAgeGate.migrateLegacy()
        if InlyAgeGate.hasStopped() { return .intro }
        #endif
        // Shown-once flag only. (The old check needed a saved name read from UserDefaults,
        // so skipping the name or the name moving to the Keychain re-showed onboarding.)
        switch InlyOnboardingMemory.opening() {
        case .firstRun: return .first
        case .returning:
            #if !INLY_ADMIN
            if !InlyAgeGate.hasPassed() { return .intro }
            #endif
            return .ret
        }
    }

    #if DEBUG && !INLY_ADMIN
    private func applyDebugStage() {
        if let raw = UserDefaults.standard.string(forKey: InlySettingsKey.introBeat.rawValue) {
            beat = raw
        }
        switch UserDefaults.standard.string(forKey: InlySettingsKey.introStage.rawValue) {
        case "home", "luv", "her", "mark": stage = .houses
        case "companion", "inly", "inlysi": stage = .si
        case "more", "settings", "name": stage = .name
        case "stop": stage = .stop
        default: break
        }
    }
    #endif
}

enum IntroMemory {
    static let seenKey = InlyOnboardingMemory.seenKey
    static let nameKey = InlySettingsKey.profileName.rawValue
    static let bioKey = InlySettingsKey.profileBio.rawValue
    static let appleUserKey = InlySettingsKey.appleUserID.rawValue

    /// The name the user saved, or an empty string if they skipped. Never a hardcoded default.
    static var savedName: String {
        InlyProtectedPrefs.migrateOnce()
        return (InlyProtectedPrefs.string(forKey: nameKey) ?? UserDefaults.standard.string(forKey: nameKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var hasSavedName: Bool { !savedName.isEmpty }

    static var bio: String {
        InlyProtectedPrefs.migrateOnce()
        return (InlyProtectedPrefs.string(forKey: bioKey) ?? UserDefaults.standard.string(forKey: bioKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var appleUserID: String? {
        if let stored = InlyVault.appleUserID(), !stored.isEmpty { return stored }
        let id = (UserDefaults.standard.string(forKey: appleUserKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return nil }
        // Plan item 10: move the Sign in with Apple ID to the Keychain, and remove the UserDefaults copy only
        // once the Keychain holds exactly this value. If the Keychain can't take it yet, try again next time.
        if InlyVault.setAppleUserID(id) {
            UserDefaults.standard.removeObject(forKey: appleUserKey)
        }
        return id
    }

    /// First letter of the first word plus first letter of the last word.
    static func initials(from raw: String = savedName) -> String {
        let parts = raw.split { $0.isWhitespace || $0 == "-" }.map(String.init)
        let letters = parts.compactMap { $0.first }.map { String($0).uppercased() }
        if letters.count >= 2 { return letters[0] + letters[letters.count - 1] }
        if letters.count == 1 { return letters[0] }
        return ""
    }

    static func saveName(_ raw: String) {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        InlyProtectedPrefs.setString(clean.isEmpty ? nil : clean, forKey: nameKey)
        NotificationCenter.default.post(name: .inlyProfileChanged, object: nil)
    }

    static func saveBio(_ raw: String) {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        InlyProtectedPrefs.setString(clean.isEmpty ? nil : clean, forKey: bioKey)
        NotificationCenter.default.post(name: .inlyProfileChanged, object: nil)
    }

    private static var photoURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        #if DEBUG && targetEnvironment(simulator)
        if UserDefaults.standard.string(forKey: InlySettingsKey.profileStore.rawValue) == "test" {
            return dir.appendingPathComponent("inly-profile-photo-uitest.jpg")
        }
        #endif
        return dir.appendingPathComponent("inly-profile-photo.jpg")
    }

    static var hasPhoto: Bool {
        FileManager.default.fileExists(atPath: photoURL.path)
    }

    static func loadPhoto() -> UIImage? {
        guard let data = try? Data(contentsOf: photoURL) else { return nil }
        return UIImage(data: data)
    }

    @discardableResult
    static func savePhoto(_ image: UIImage) -> UIImage? {
        let prepared = InlyProfilePhotoScaling.prepared(image)
        guard let data = InlyProfilePhotoScaling.jpegData(fromPrepared: prepared) else { return nil }
        try? data.write(to: photoURL, options: .atomic)
        InlyFileProtection.apply(to: photoURL, untilFirstAuth: false)
        InlyFileProtection.excludeFromBackup(photoURL)
        NotificationCenter.default.post(name: .inlyProfileChanged, object: nil)
        return prepared
    }

    @discardableResult
    static func removePhotoFile() -> Bool {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var ok = true
        for name in ["inly-profile-photo.jpg", "inly-profile-photo-uitest.jpg"] {
            let url = dir.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            do { try FileManager.default.removeItem(at: url) } catch { ok = false }
            if FileManager.default.fileExists(atPath: url.path) { ok = false }
        }
        NotificationCenter.default.post(name: .inlyProfileChanged, object: nil)
        return ok
    }

    static func clearPhoto() {
        _ = removePhotoFile()
    }
}

extension Notification.Name {
    /// Name, bio or photo changed; Home's profile bar re-reads them.
    static let inlyProfileChanged = Notification.Name("com.inly.hub.profileChanged")
}

#Preview("Launch") {
    LaunchView(onEnter: {})
        .preferredColorScheme(.dark)
}

enum HubLaunch {
    static let didEnter = Notification.Name("inly.hub.didEnter")
}
