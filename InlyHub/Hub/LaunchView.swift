import PhotosUI
import SwiftUI

/// Opening gate, then the field intro, matching the web IPhoneDevice flow.
struct LaunchView: View {
    var onEnter: () -> Void

    @State private var gate: Gate = LaunchView.openingGate()
    #if !INLY_ADMIN
    @State private var stage: Stage = .mark
    #endif
    @State private var leaving = false
    #if !INLY_ADMIN
    @State private var name = ""
    @State private var bio = ""
    #endif

    /// first: intro, then the walkthrough (public) or sign-in (admin). ret: intro, then the app.
    /// intro: the walkthrough itself. adminSignIn: Inly Admin's motto + Sign in with Apple screen.
    enum Gate { case first, ret, intro, app, adminSignIn }
    #if !INLY_ADMIN
    enum Stage: Int { case mark, home, companion, more, name }
    #endif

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
        ZStack {
            IntroFieldView()
            switch stage {
            case .mark:
                Color.clear
                    .transition(.opacity)
            case .home:
                HomeCoach().transition(.opacity)
            case .companion:
                CompanionCoach().transition(.opacity)
            case .more:
                MoreCoach().transition(.opacity)
            case .name:
                NameGate(name: $name, bio: $bio, onDone: finish)
                    .transition(.opacity)
            }
            if stage != .name {
                IntroCornerButton(title: stage == .mark ? "Enter" : "Continue", action: next)
            }
        }
    }

    private func next() {
        withAnimation(HubTheme.spring) {
            switch stage {
            case .mark: stage = .home
            case .home: stage = .companion
            case .companion: stage = .more
            case .more: stage = .name
            case .name: finish()
            }
        }
    }

    private func finish() {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let line = bio.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty || !line.isEmpty {
            IntroMemory.saveName(clean)
            IntroMemory.saveBio(line)
        }
        leaving = true
        withAnimation(.easeOut(duration: 0.42)) { leaving = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.46) {
            onEnter()
        }
    }
    #endif

    /// The 6.0 s intro is over (it fades itself out inside those 6.0 s).
    private func introFinished() {
        #if INLY_ADMIN
        // Inly Admin has no walkthrough: intro, then motto + Sign in with Apple, then the app.
        guard gate == .first || gate == .ret else { return }
        if IntroMemory.appleUserID != nil {
            onEnter()
        } else {
            withAnimation(.easeOut(duration: 0.3)) { gate = .adminSignIn }
        }
        #else
        switch gate {
        case .first:
            // Mark the walkthrough shown the moment it appears, so it never comes back.
            InlyTutorialMemory.markShown()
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
        if UserDefaults.standard.bool(forKey: "inlyForceFirstRun") { return .first }
        if let force = UserDefaults.standard.string(forKey: "inlyForceGate") {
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
        if UserDefaults.standard.string(forKey: "inlyIntroStage") != nil { return .intro }
        #endif
        #endif
        // Shown-once flag only. (The old check needed a saved name read from UserDefaults,
        // so skipping the name or the name moving to the Keychain re-showed the walkthrough.)
        switch InlyTutorialMemory.opening() {
        case .firstRun: return .first
        case .returning: return .ret
        }
    }

    #if DEBUG && !INLY_ADMIN
    private func applyDebugStage() {
        switch UserDefaults.standard.string(forKey: "inlyIntroStage") {
        case "home", "luv", "her": stage = .home
        case "companion", "inly", "inlysi": stage = .companion
        case "more", "settings": stage = .more
        case "name": stage = .name
        default: break
        }
    }
    #endif
}

enum IntroMemory {
    static let seenKey = InlyTutorialMemory.seenKey
    static let nameKey = "inly.profileName"
    static let bioKey = "inly.profileBio"
    static let appleUserKey = "inly.appleUserID"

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
        if UserDefaults.standard.string(forKey: "inlyProfileStore") == "test" {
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

    static func clearPhoto() {
        try? FileManager.default.removeItem(at: photoURL)
        NotificationCenter.default.post(name: .inlyProfileChanged, object: nil)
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

#if !INLY_ADMIN
/// Shared Enter / Continue control. Pinned to the same bottom-trailing
/// slot on every intro step so the button does not jump.
private struct IntroCornerButton: View {
    var title: String
    var action: () -> Void

    var body: some View {
        Button(action: { HubHaptics.enter(); action() }) {
            Text(title)
                .font(.inly(13, weight: .semibold))
                .tracking(1.6)
                .textCase(.uppercase)
                .foregroundStyle(Color.white.opacity(0.9))
                .padding(.horizontal, 8)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(.trailing, 28)
        .padding(.bottom, 40)
    }
}

// MARK: - Coach slides (copy from the web FirstIntro)

private enum IntroHomeBeat: Equatable {
    case home, luv, her, herHold, bb, rr, homeHold, ready
}

private struct IntroGhost: Equatable {
    var key: String
    var pressed: Bool
}

private struct HomeCoach: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var beat: IntroHomeBeat = .home
    @State private var interactive = false
    @State private var ghost: IntroGhost?

    var body: some View {
        CoachChrome(
            kicker: kicker,
            bodyText: bodyText,
            bodyAccessibilityLabel: bodyAccess,
            allowsCardHits: interactive
        ) {
            IntroHomePreview(
                beat: beat,
                interactive: interactive,
                ghost: ghost,
                onSelectTab: { tab in
                    withAnimation(HubTheme.spring) {
                        beat = tab == .luv ? .luv : tab == .her ? .her : .ready
                    }
                },
                onHold: { tab in
                    withAnimation(HubTheme.spring) {
                        beat = tab == .her ? .bb : .homeHold
                    }
                },
                onPickHer: { pick in
                    withAnimation(HubTheme.spring) {
                        beat = pick == .rr ? .rr : .bb
                    }
                },
                onDismissOverlay: {
                    withAnimation(HubTheme.spring) { beat = .ready }
                }
            )
        } dock: {
            EmptyView()
        }
        .task { await playDemo() }
    }

    private var kicker: String {
        switch beat {
        case .home, .homeHold, .ready: return "Home"
        case .luv: return "LUV"
        case .her, .herHold, .bb, .rr: return "H3r"
        }
    }

    private var bodyText: String {
        #if INLY_ADMIN
        legacyBodyText
        #else
        // 271075: the live LUV/H3r onboarding copy lives here (HomeCoach beats),
        // not in the unused LuvCoach/HerCoach cards. Calm mockups 02/03.
        switch beat {
        case .home:
            return "The field. A title opens the mark, a name opens the person. Hold a post to pin it. The short glass dock at the bottom is LUV, Home, and H3r."
        case .luv:
            return "Hold LUV."
        case .her, .herHold, .bb, .rr:
            return "Hold H3r."
        case .homeHold:
            return "Hold Home for Profile, About, and Settings."
        case .ready:
            return "Try it here if you want — switch worlds, open H3r for Bloodbook, or hold Home for the menu."
        }
        #endif
    }

    /// Original HomeCoach lines, kept byte-for-byte for Admin.
    private var legacyBodyText: String {
        switch beat {
        case .home:
            return "The field. A title opens the mark, a name opens the person. Hold a post to pin it. The short glass dock at the bottom is LUV, Home, and H3r."
        case .luv:
            return "Read, not written. Hold the LUV tab to see what was left."
        case .her, .herHold, .bb:
            return "On H3r, switch between Bloodbook (BB) and RR at the top. Bloodbook fills the screen — stay, or go deeper."
        case .rr:
            return "RR is the other wing."
        case .homeHold:
            return "Hold Home for Profile, About, and Settings."
        case .ready:
            return "Try it here if you want — switch worlds, open H3r for Bloodbook, or hold Home for the menu."
        }
    }

    #if !INLY_ADMIN
    private var bodyAccess: String? {
        switch beat {
        case .luv:
            return "Hold the LUV tab to choose a room: Collections, Lookbook or Drops."
        case .her, .herHold, .bb, .rr:
            return "Hold the H3r tab to choose Bloodbook or RR. Bloodbook fills the screen: stay, or go deeper. RR is the other wing."
        default:
            return nil
        }
    }
    #else
    private var bodyAccess: String? { nil }
    #endif

    @MainActor
    private func playDemo() async {
        #if DEBUG
        if let force = UserDefaults.standard.string(forKey: "inlyIntroBeat") {
            applyDebugBeat(force)
            return
        }
        #endif
        if reduceMotion {
            beat = .ready
            interactive = true
            return
        }

        func pause(_ ms: UInt64) async {
            try? await Task.sleep(for: .milliseconds(ms))
        }

        await pause(550)
        guard !Task.isCancelled else { return }
        withAnimation(HubTheme.snappy) { ghost = IntroGhost(key: "home", pressed: false) }

        await pause(500)
        guard !Task.isCancelled else { return }
        await tap("luv", to: .luv)

        await pause(500)
        guard !Task.isCancelled else { return }
        await tap("home", to: .home)

        await pause(400)
        guard !Task.isCancelled else { return }
        await tap("her", to: .her)

        await pause(700)
        guard !Task.isCancelled else { return }
        await tap("rr", to: .rr)

        await pause(500)
        guard !Task.isCancelled else { return }
        await tap("bb", to: .bb)

        await pause(500)
        guard !Task.isCancelled else { return }
        withAnimation(HubTheme.spring) {
            beat = .home
            ghost = IntroGhost(key: "home", pressed: false)
        }

        await pause(400)
        guard !Task.isCancelled else { return }
        await hold("home", to: .homeHold)

        await pause(1400)
        guard !Task.isCancelled else { return }
        withAnimation(HubTheme.spring) {
            beat = .ready
            ghost = nil
            interactive = true
        }
    }

    @MainActor
    private func tap(_ key: String, to next: IntroHomeBeat) async {
        withAnimation(HubTheme.snappy) { ghost = IntroGhost(key: key, pressed: true) }
        try? await Task.sleep(for: .milliseconds(180))
        HubHaptics.select()
        withAnimation(HubTheme.spring) { beat = next }
        try? await Task.sleep(for: .milliseconds(280))
        withAnimation(HubTheme.snappy) { ghost = IntroGhost(key: key, pressed: false) }
    }

    @MainActor
    private func hold(_ key: String, to next: IntroHomeBeat) async {
        withAnimation(HubTheme.snappy) { ghost = IntroGhost(key: key, pressed: true) }
        try? await Task.sleep(for: .milliseconds(Int(HubTheme.holdDuration * 1000) + 80))
        HubHaptics.enter()
        withAnimation(HubTheme.spring) { beat = next }
        try? await Task.sleep(for: .milliseconds(280))
        // Stay pressed briefly so the hold is readable, then lift.
        withAnimation(HubTheme.snappy) { ghost = IntroGhost(key: key, pressed: false) }
    }

    #if DEBUG
    private func applyDebugBeat(_ raw: String) {
        switch raw {
        case "luv": beat = .luv
        case "her": beat = .her
        case "split", "bb", "herHold": beat = .herHold
        case "rr": beat = .rr
        case "menu", "homeHold": beat = .homeHold
        case "ready":
            beat = .ready
            interactive = true
        default:
            beat = .home
        }
    }
    #endif
}

private struct IntroHomePreview: View {
    var beat: IntroHomeBeat
    var interactive: Bool
    var ghost: IntroGhost?
    var onSelectTab: (HubTab) -> Void
    var onHold: (HubTab) -> Void
    var onPickHer: (HerPick) -> Void
    var onDismissOverlay: () -> Void
    @State private var herFrames: [String: CGRect] = [:]

    private var mode: IntroDockMode {
        switch beat {
        case .luv: return .tabs(.luv)
        case .her, .herHold, .bb, .rr: return .tabs(.her)
        case .homeHold: return .menu
        case .home, .ready: return .tabs(.home)
        }
    }

    private var isOverlay: Bool {
        switch beat {
        case .homeHold: return true
        default: return false
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            previewContent
                .padding(.top, 36)
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .opacity(beat == .homeHold ? 0.35 : 1)
                .contentShape(Rectangle())
                .coordinateSpace(name: "introHer")
                .onPreferenceChange(HerWingFrameKey.self) { herFrames = $0 }
                .overlay {
                    if let ghost, let frame = herFrames[ghost.key] {
                        Circle()
                            .fill(Color.white.opacity(ghost.pressed ? 0.30 : 0.16))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
                            .frame(width: 44, height: 44)
                            .scaleEffect(ghost.pressed ? 0.86 : 1)
                            .position(x: frame.midX, y: frame.midY)
                            .animation(HubTheme.snappy, value: ghost)
                            .allowsHitTesting(false)
                    }
                }
                .onTapGesture {
                    if interactive, isOverlay { onDismissOverlay() }
                }

            VStack(spacing: 8) {
                if interactive, isOverlay {
                    Button {
                        HubHaptics.select()
                        onDismissOverlay()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.9))
                            .frame(width: 28, height: 28)
                            .hubGlass(.regular, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                    .transition(.scale.combined(with: .opacity))
                }
                IntroTeachDock(
                    mode: mode,
                    interactive: interactive,
                    ghost: ghost,
                    onSelectTab: onSelectTab,
                    onHold: onHold,
                    onPickHer: onPickHer
                )
                .gesture(
                    DragGesture(minimumDistance: 16)
                        .onEnded { value in
                            guard interactive, isOverlay else { return }
                            let t = value.translation
                            if t.height > 36, abs(t.height) > abs(t.width) {
                                HubHaptics.select()
                                onDismissOverlay()
                            }
                        }
                )
            }
            .padding(.bottom, 16)
        }
        .animation(HubTheme.spring, value: beat)
    }

    @ViewBuilder
    private var previewContent: some View {
        #if INLY_ADMIN
        legacyPreview
        #else
        switch beat {
        case .luv:
            // 271075: three room glyphs + LUV mark (houses mockup 03). Caption is "Hold LUV."
            CalmLuvCoachStage()
        case .her, .herHold, .bb, .rr:
            // 271075: H3r mark + hold menu (houses mockup 02). The top BB/RR switch is gone.
            CalmHerCoachStage()
        default:
            VStack(alignment: .leading, spacing: 16) {
                coachPost(title: "After the rain", name: "Ada", body: "A title opens the mark.")
                coachPost(title: "A quiet room", name: "Eli", body: "Hold a post to pin it here.")
            }
        }
        #endif
    }

    @ViewBuilder
    private var legacyPreview: some View {
        switch beat {
        case .luv:
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("A note, already written")
                        .font(.inly(15, weight: .semibold))
                        .tracking(-0.3)
                        .foregroundStyle(HubTheme.fg)
                    Text("Left here")
                        .font(.inly(12))
                        .foregroundStyle(Color.white.opacity(0.62))
                }
                Text("Nothing in this room asks you to answer.")
                    .font(.inly(14))
                    .foregroundStyle(Color(white: 0.78))
            }
        case .her, .herHold, .bb, .rr:
            VStack(spacing: 16) {
                HerWingSwitch(
                    pick: beat == .rr ? .rr : .bb,
                    onPick: onPickHer,
                    anchorSpace: "introHer"
                )
                TwinMark(letter: beat == .rr ? "R" : "B", heavy: true)
                    .foregroundStyle(HubTheme.fg)
                    .frame(width: 72, height: 50)
            }
            .padding(.top, 8)
            .frame(maxWidth: .infinity, alignment: .top)
        default:
            VStack(alignment: .leading, spacing: 16) {
                coachPost(title: "After the rain", name: "Ada", body: "A title opens the mark.")
                coachPost(title: "A quiet room", name: "Eli", body: "Hold a post to pin it here.")
            }
        }
    }
}


private struct LuvCoach: View {
    var body: some View {
        #if INLY_ADMIN
        legacy
        #else
        // 271074 calm (houses mockup 03): replaces the stale "Read, not written" copy. VoiceOver has the full sentence.
        CoachChrome(kicker: "LUV", bodyText: "Hold LUV.") {
            CalmLuvCoachStage()
        } dock: {
            IntroTeachDock(tab: .luv)
        }
        #endif
    }

    private var legacy: some View {
        CoachChrome(
            kicker: "LUV",
            bodyText: "Read, not written. Hold the LUV tab to see what was left.",
        ) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("A note, already written")
                        .font(.inly(15, weight: .semibold))
                        .tracking(-0.3)
                        .foregroundStyle(HubTheme.fg)
                    Text("Left here")
                        .font(.inly(12))
                        .foregroundStyle(Color.white.opacity(0.62))
                }
                Text("Nothing in this room asks you to answer.")
                    .font(.inly(14))
                    .foregroundStyle(Color(white: 0.78))
            }
            .padding(.horizontal, 20)
            .padding(.top, 48)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } dock: {
            IntroTeachDock(tab: .luv)
        }
    }
}

private struct HerCoach: View {
    var body: some View {
        #if INLY_ADMIN
        legacy
        #else
        // 271074 calm (houses mockup 02): the BB/RR switch moved into the H3r hold menu on 19 Nov; this says so.
        CoachChrome(kicker: "H3r", bodyText: "Hold H3r.") {
            CalmHerCoachStage()
        } dock: {
            IntroTeachDock(tab: .her)
        }
        #endif
    }

    private var legacy: some View {
        CoachChrome(
            kicker: "H3r",
            bodyText: "On H3r, switch between Bloodbook (BB) and RR at the top. Bloodbook fills the screen — stay, or go deeper. RR is the other wing.",
        ) {
            HerWingSwitch(pick: .bb, onPick: { _ in })
                .padding(.top, 36)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } dock: {
            IntroTeachDock(tab: .her)
        }
    }
}

private struct CompanionCoach: View {
    private var backend: CompanionBackend {
        AppleCompanionModel().readiness.isReady ? .appleIntelligence : .rules
    }

    var body: some View {
        #if INLY_ADMIN
        legacy
        #else
        // 271074 calm onboarding (mockup 06): the logo and a drifting dot show the swipe; one line says it.
        CoachChrome(kicker: "Inly SI", bodyText: "Swipe left for Inly SI. " + InlyModelCopy.line) {
            CalmSwipeStage()
        } dock: {
            EmptyView()
        }
        #endif
    }

    private var legacy: some View {
        CoachChrome(
            kicker: "Inly SI",
            bodyText: "On Home, swipe left for Inly SI. The name and mode sit in one glass pill. Ask in the bar at the bottom — attach, dictate, or type. If it notices you're down or a little off, it may add a short poem under the reply. Back returns to the hub. History, " + MemoryName.pick("What I remember") + ", and Settings are in the ••• menu.",
        ) {
            IntroCompanionPreview(backend: backend)
        } dock: {
            EmptyView()
        }
    }
}

private struct MoreCoach: View {
    var body: some View {
        #if INLY_ADMIN
        legacy
        #else
        CoachChrome(kicker: "On this iPhone", bodyText: "Your chats and journal stay on this iPhone. An encrypted copy can be kept in your iCloud unless you turn it off.") {
            CalmOnPhoneStage()
        } dock: {
            EmptyView()
        }
        #endif
    }

    private var legacy: some View {
        CoachChrome(
            kicker: "On this iPhone",
            bodyText: MemoryName.pick("What I remember") + " holds notes you confirm. Future Self is who you're becoming, and Wind down plays it back. A Calm Session can show on the Lock Screen. Settings, from a hold on Home, also has a bedtime reminder.",
        ) {
            IntroMorePreview()
        } dock: {
            EmptyView()
        }
    }
}

private struct IntroCompanionPreview: View {
    var backend: CompanionBackend

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                introGlassCircle("chevron.left")
                Spacer(minLength: 4)
                CompanionTitlePill(backend: backend)
                Spacer(minLength: 4)
                introGlassCircle("ellipsis")
            }
            .padding(.horizontal, 12)
            .padding(.top, 14)

            Spacer(minLength: 12)

            HStack(alignment: .bottom, spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 36, height: 36)
                    .hubGlass(.regular, in: Circle())
                HStack(spacing: 8) {
                    Text("Ask Inly SI")
                        .font(.inly(16))
                        .foregroundStyle(Color.white.opacity(0.35))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "camera")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.85))
                    Image(systemName: "mic")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.85))
                }
                .padding(.leading, 16)
                .padding(.trailing, 12)
                .frame(height: 48)
                .background {
                    Capsule()
                        .fill(Color.black.opacity(0.01))
                        .hubGlass(.regular, in: Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    private func introGlassCircle(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .hubGlass(.regular, in: Circle())
    }
}

private struct IntroMorePreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            moreRow(MemoryName.pick("What I remember"), "Notes on this iPhone", "brain")
            moreRow("Future Self", "Wind down, on this iPhone", "sunrise")
            moreRow("Calm Session", "On the Lock Screen", "lungs.fill", last: true)
        }
        .padding(.horizontal, 20)
        .padding(.top, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.colorScheme, .dark)
    }

    private func moreRow(_ title: String, _ detail: String, _ system: String, last: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: system)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(HubTheme.mark)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.inly(16))
                    .foregroundStyle(HubTheme.fg)
                Text(detail)
                    .font(.inly(13, weight: .medium))
                    .foregroundStyle(HubTheme.muted)
            }
            Spacer(minLength: 8)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            if !last {
                Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
            }
        }
    }
}

private struct NameGate: View {
    @Binding var name: String
    @Binding var bio: String
    var onDone: () -> Void

    @State private var picked: PhotosPickerItem?
    @State private var photo: UIImage?

    private var hasContent: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !bio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || photo != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("What should we call you")
                .font(.inly(19.2, weight: .regular))
                .tracking(-0.58)
                .foregroundStyle(Color.white.opacity(0.78))
                .padding(.bottom, 6)
            PhotosPicker(selection: $picked, matching: .images) {
                avatar
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add a profile photo")
            InlySignInWithAppleButton { signed in
                name = signed
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Name")
                    .font(.inly(12, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.78))
                TextField("", text: $name)
                    .textInputAutocapitalization(.words)
                    .accessibilityLabel("Name")
                    .onChange(of: name) { _, _ in HubHaptics.key() }
                    .font(.inly(16))
                    .foregroundStyle(HubTheme.fg)
                    .tint(HubTheme.mark)
                    .padding(.top, 2)
                    .padding(.bottom, 6)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Color.white.opacity(0.16)).frame(height: 1)
                    }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("A line, if you want one")
                    .font(.inly(12, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.78))
                TextField("", text: $bio, axis: .vertical)
                    .lineLimit(3...3)
                    .accessibilityLabel("A line, if you want one")
                    .onChange(of: bio) { _, _ in HubHaptics.key() }
                    .font(.inly(16))
                    .foregroundStyle(HubTheme.fg)
                    .tint(HubTheme.mark)
                    .padding(.top, 2)
                    .padding(.bottom, 6)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Color.white.opacity(0.16)).frame(height: 1)
                    }
                    .frame(minHeight: 64, alignment: .top)
            }
        }
        .padding(.horizontal, 28)
        // Room for the bottom-trailing Skip / Done row (40 pt inset + 44 pt control + 12 pt gap).
        .padding(.bottom, 96)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .background(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .clear, location: 0.28),
                    .init(color: .black.opacity(0.82), location: 0.64),
                    .init(color: .black.opacity(0.82), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
        .overlay {
            // Skip sits exactly where Continue sat on the earlier steps (same control, same
            // bottom-trailing slot), and turns into Done once a name, bio or photo is in.
            IntroCornerButton(title: hasContent ? "Done" : "Skip", action: onDone)
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.2), value: hasContent)
        }
        .onAppear { photo = IntroMemory.loadPhoto() }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    await MainActor.run {
                        IntroMemory.savePhoto(image)
                        photo = IntroMemory.loadPhoto() ?? InlyProfilePhotoScaling.prepared(image)
                        HubHaptics.enter()
                    }
                }
            }
        }
    }

    private var avatar: some View {
        ZStack {
            Circle()
                .fill(Color(red: 17 / 255, green: 17 / 255, blue: 17 / 255))
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
            } else if !IntroMemory.initials(from: name).isEmpty {
                Text(IntroMemory.initials(from: name))
                    .font(.inly(28, weight: .semibold))
                    .foregroundStyle(Color.white)
            } else {
                NamePortraitMark()
                    .foregroundStyle(HubTheme.mark)
            }
        }
        .frame(width: 96, height: 96)
        .clipShape(Circle())
        .overlay(
            Circle()
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
        )
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "camera.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(HubTheme.caret, in: Circle())
                .offset(x: 2, y: 2)
        }
    }
}

private struct CoachChrome<Stage: View, Dock: View>: View {
    var kicker: String
    var bodyText: String
    var bodyAccessibilityLabel: String? = nil
    var allowsCardHits: Bool = false
    @ViewBuilder var stage: () -> Stage
    @ViewBuilder var dock: () -> Dock

    var body: some View {
        GeometryReader { geo in
            let top = geo.safeAreaInsets.top
            let bottom = max(geo.safeAreaInsets.bottom, 16)
            VStack(spacing: 0) {
                Spacer(minLength: top + 20)
                ZStack(alignment: .bottom) {
                    stage()
                    dock()
                        .padding(.bottom, 16)
                        .allowsHitTesting(false)
                }
                .frame(maxWidth: .infinity)
                .frame(height: min(geo.size.height * 0.46, geo.size.height - top - bottom - 268))
                .hubGlass(.card, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
                .padding(.horizontal, 28)
                .allowsHitTesting(allowsCardHits)
                .animation(HubTheme.snappy, value: kicker)
                .animation(HubTheme.snappy, value: bodyText)

                VStack(alignment: .leading, spacing: 0) {
                    Text(kicker)
                        .font(.inly(12, weight: .semibold))
                        .tracking(1.6)
                        .textCase(.uppercase)
                        .foregroundStyle(Color.white.opacity(0.5))
                        .padding(.bottom, 10)
                        .contentTransition(.opacity)
                    Text(bodyText)
                        .font(.inly(17, weight: .regular))
                        .tracking(-0.2)
                        .lineSpacing(4)
                        .foregroundStyle(Color.white.opacity(0.86))
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                        .accessibilityLabel(bodyAccessibilityLabel ?? bodyText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 28)
                .padding(.horizontal, 32)
                .padding(.trailing, 24)

                // Keep the caption above the shared Enter/Continue control
                // (trailing 28, bottom 40 — same slot as Enter).
                Spacer(minLength: max(bottom + 12, 112))
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .background {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .clear, location: 0.38),
                        .init(color: .black.opacity(0.82), location: 0.68),
                        .init(color: .black.opacity(0.82), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private func coachPost(title: String, name: String, body: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.inly(15, weight: .semibold))
                .tracking(-0.3)
                .foregroundStyle(HubTheme.fg)
            Text(name)
                .font(.inly(11))
                .foregroundStyle(Color.white.opacity(0.62))
        }
        Text(body)
            .font(.inly(13))
            .foregroundStyle(Color(white: 0.78))
    }
}
#endif


enum HubLaunch {
    static let didEnter = Notification.Name("inly.hub.didEnter")
}

#if !INLY_ADMIN
/// Decorative compact dock on the intro coach card. Drawn at native size
/// (no scaleEffect) so the marks stay sharp.
private enum IntroDockMode: Equatable {
    case tabs(HubTab)
    case split(HerPick)
    case menu
}

private struct IntroTabFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

/// Decorative compact dock on the intro coach card. Drawn at native size
/// (no scaleEffect) so the marks stay sharp. On the Home step it can play
/// a demo, then accept taps and holds like the live dock.
private struct IntroTeachDock: View {
    var mode: IntroDockMode = .tabs(.home)
    var interactive: Bool = false
    var ghost: IntroGhost? = nil
    var onSelectTab: ((HubTab) -> Void)?
    var onHold: ((HubTab) -> Void)?
    var onPickHer: ((HerPick) -> Void)?

    @State private var swallowed = false
    @State private var tabFrames: [String: CGRect] = [:]

    init(tab: HubTab) {
        self.mode = .tabs(tab)
    }

    init(split: Bool) {
        self.mode = split ? .split(.bb) : .tabs(.her)
    }

    init(
        mode: IntroDockMode,
        interactive: Bool = false,
        ghost: IntroGhost? = nil,
        onSelectTab: ((HubTab) -> Void)? = nil,
        onHold: ((HubTab) -> Void)? = nil,
        onPickHer: ((HerPick) -> Void)? = nil
    ) {
        self.mode = mode
        self.interactive = interactive
        self.ghost = ghost
        self.onSelectTab = onSelectTab
        self.onHold = onHold
        self.onPickHer = onPickHer
    }

    private var dockWidth: CGFloat {
        switch mode {
        case .split: return 216
        default: return 240
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            if case .menu = mode {
                HomeMenu(
                    username: IntroMemory.savedName,
                    onProfile: {},
                    onAbout: {},
                    onSettings: {}
                )
                .allowsHitTesting(false)
                .transition(.scale(scale: 0.86, anchor: .bottom).combined(with: .opacity))
            }
            ZStack {
                chrome
                capsuleContent
                if let ghost, let frame = tabFrames[ghost.key] {
                    Circle()
                        .fill(Color.white.opacity(ghost.pressed ? 0.30 : 0.16))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
                        .frame(width: 44, height: 44)
                        .scaleEffect(ghost.pressed ? 0.86 : 1)
                        .position(x: frame.midX, y: frame.midY)
                        .animation(HubTheme.snappy, value: ghost)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: dockWidth, height: 64)
            .contentShape(Capsule())
            .coordinateSpace(name: "introDock")
            .onPreferenceChange(IntroTabFrameKey.self) { tabFrames = $0 }
        }
        .environment(\.colorScheme, .dark)
        .animation(HubTheme.spring, value: mode)
    }

    private var chrome: some View {
        Capsule()
            .fill(Color.clear)
            .hubGlass(.dock, in: Capsule())
    }

    @ViewBuilder
    private var capsuleContent: some View {
        switch mode {
        case .menu:
            // The dock itself stays on Home while the glass menu sits above it.
            tabRow(.home)
        case .split(let pick):
            HStack(spacing: 0) {
                splitTab("bb", letter: "B" as Character, active: pick == .bb) {
                    if interactive { onPickHer?(.bb) }
                }
                splitTab("rr", letter: "R" as Character, active: pick == .rr) {
                    if interactive { onPickHer?(.rr) }
                }
            }
            .padding(.horizontal, 10)
        case .tabs(let tab):
            tabRow(tab)
        }
    }

    private func tabRow(_ tab: HubTab) -> some View {
        HStack(spacing: 0) {
            dockTab("luv", active: tab == .luv, hold: .luv, select: .luv) {
                LuvMark(heavy: tab == .luv)
                    .foregroundStyle(tab == .luv ? HubTheme.fg : HubTheme.quiet)
                    .opacity(tab == .luv ? 1 : 0.55)
            }
            dockTab("home", active: tab == .home, hold: .home, select: .home) {
                HomeMark(heavy: tab == .home)
                    .foregroundStyle(tab == .home ? HubTheme.fg : HubTheme.quiet)
                    .opacity(tab == .home ? 1 : 0.38)
            }
            dockTab("her", active: tab == .her, hold: .her, select: .her) {
                HerMark(heavy: tab == .her)
                    .foregroundStyle(tab == .her ? HubTheme.fg : HubTheme.quiet)
                    .opacity(tab == .her ? 1 : 0.55)
            }
        }
        .padding(.horizontal, 10)
    }

    private func dockTab<L: View>(
        _ key: String,
        active: Bool,
        hold: HubTab,
        select: HubTab,
        @ViewBuilder label: () -> L
    ) -> some View {
        ZStack {
            if active { Capsule().fill(Color.white.opacity(0.12)) }
            label()
        }
        .frame(width: 72, height: 48)
        .contentShape(Rectangle())
        .background(tabAnchor(key))
        .onTapGesture {
            guard interactive else { return }
            if swallowed { return }
            HubHaptics.select()
            onSelectTab?(select)
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: HubTheme.holdDuration)
                .onEnded { _ in
                    guard interactive else { return }
                    swallowed = true
                    HubHaptics.enter()
                    onHold?(hold)
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        swallowed = false
                    }
                }
        )
    }

    private func splitTab(_ key: String, letter: Character, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            guard interactive else { return }
            HubHaptics.select()
            action()
        } label: {
            ZStack {
                if active { Capsule().fill(Color.white.opacity(0.12)) }
                TwinMark(letter: letter, heavy: active)
                    .foregroundStyle(active ? HubTheme.fg : HubTheme.quiet)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(tabAnchor(key))
        .accessibilityLabel(letter == "B" ? "BB" : "RR")
    }

    private func tabAnchor(_ key: String) -> some View {
        GeometryReader { geo in
            Color.clear.preference(
                key: IntroTabFrameKey.self,
                value: [key: geo.frame(in: .named("introDock"))]
            )
        }
    }
}


/// Web PersonSilhouette (viewBox 80x80): head circle + shoulders path, mark color.
private struct NamePortraitMark: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 80
            var head = Path()
            head.addEllipse(in: CGRect(x: (40 - 14) * s, y: (32 - 14) * s, width: 28 * s, height: 28 * s))
            ctx.fill(head, with: .foreground)
            var body = Path()
            body.move(to: CGPoint(x: 14 * s, y: 74 * s))
            body.addCurve(
                to: CGPoint(x: 40 * s, y: 50 * s),
                control1: CGPoint(x: 17.2 * s, y: 58 * s),
                control2: CGPoint(x: 26.4 * s, y: 50 * s)
            )
            body.addCurve(
                to: CGPoint(x: 66 * s, y: 74 * s),
                control1: CGPoint(x: 53.6 * s, y: 50 * s),
                control2: CGPoint(x: 62.8 * s, y: 58 * s)
            )
            ctx.fill(body, with: .foreground)
        }
        .frame(width: 80, height: 80)
    }
}
#endif
