import SwiftData
import SwiftUI
#if INLY_ADMIN
import InlySICore
#endif

struct PostTitle: View {
    var title: String
    var author: String
    var large = false
    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(title)
                .font(.inly(22, weight: .medium))
                .tracking(-0.4)
                .foregroundStyle(HubTheme.fg)
            Text("·")
                .font(.inly(18, weight: .regular))
                .foregroundStyle(HubTheme.dim)
            Text(author)
                .font(.inly(13, weight: .medium))
                .tracking(0.4)
                .foregroundStyle(Color(white: 0.71))
        }
        .lineLimit(3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 4)
    }
}

struct FeedDate: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.inly(11, weight: .medium))
            .tracking(2)
            .textCase(.uppercase)
            .foregroundStyle(HubTheme.muted)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Live date in the same shape as journal dates (d MMM yy).
    static var today: String {
        let f = DateFormatter()
        f.locale = .autoupdatingCurrent
        f.dateFormat = "d MMM yy"
        return f.string(from: Date())
    }
}

struct FeedBody: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.inly(16, weight: .regular))
            .foregroundStyle(HubTheme.muted)
            .lineSpacing(4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HomeFeed: View {
    var date: Date = .now
    var onOpen: (FigureID) -> Void
    var onOpenDaily: (DailyKind) -> Void = { _ in }
    var onForYou: (ForYouCard) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = true
    @State private var updated = false
    @State private var hideTask: Task<Void, Never>?

    /// Today's Daily cards (Daily/), starting below the home mark.
    /// A pull-to-refresh re-enters the cards and shows a quiet "Updated just now",
    /// so a refresh is visible even when today's pair hasn't changed.
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForYouSection(date: date, onOpen: onForYou)
            DailyFeedCards(date: date, onOpen: onOpenDaily)
        }
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 10)
            .overlay(alignment: .topTrailing) {
                Text("Updated just now")
                    .font(.inly(11, weight: .medium))
                    .tracking(0.4)
                    .foregroundStyle(HubTheme.muted)
                    .opacity(updated ? 1 : 0)
                    .padding(.top, 18)
                    .padding(.trailing, 28)
                    .accessibilityHidden(!updated)
                    .allowsHitTesting(false)
            }
            .padding(.top, 44)
            .onChange(of: date) { _, _ in replay() }
    }

    private func replay() {
        // refresh-calm (Ry's videos, 19 Nov 2026): the cards used to fade out and back in, so mid-refresh the whole feed
        // sat at ~30%. They now stay at full strength; only the quiet "Updated just now" fades in.
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(170))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { updated = true }
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.6)) { updated = false }
        }
    }
}

struct LuvView: View {
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity, minHeight: 1)
            .accessibilityHidden(true)
    }
}

struct LuvSlotView: View {
    var kind: LuvPick
    var body: some View {
        #if INLY_ADMIN
        legacy
        #else
        // 271074 calm LUV room (houses mockup 04): LUV mark, unlit glyph, the room name. VoiceOver reads `copy`.
        CalmLuvRoom(kind: kind, sentence: copy)
        #endif
    }

    private var legacy: some View {
        VStack(alignment: .leading, spacing: 20) {
            FeedDate(text: FeedDate.today)
            LuvGlyph(kind: kind, heavy: true)
                .foregroundStyle(HubTheme.fg)
                .padding(.top, 16)
            FeedBody(text: copy)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var copy: String {
        #if INLY_ADMIN
        switch kind {
        case .a: "Held. A circle is the first placeholder."
        case .b: "Two rails. Nothing else yet."
        case .c: "A diamond for the third seat."
        }
        #else
        // 271059: the rooms are named (TabHoldMenu.luvName); the copy says plainly that nothing is out yet.
        switch kind {
        case .a: "Collections. LUV's collections land here first. The first one isn't out yet."
        case .b: "Lookbook. Looks from each collection, page by page, once the first one is out."
        case .c: "Drops. Limited releases from LUV show here before anywhere else."
        }
        #endif
    }
}

struct HerView: View {
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity, minHeight: 1)
            .accessibilityHidden(true)
    }
}

struct SplitView: View {
    var pick: HerPick
    var body: some View {
        // ZStack only so RR artwork can fill the page behind the typography.
        // Date, mark, copy and padding stay exactly where they were.
        ZStack(alignment: .topLeading) {
            if pick == .rr {
                RRLivingArtwork()
                    .frame(maxWidth: .infinity)
                    .frame(height: (UIScreen.main.bounds.height))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            #if !INLY_ADMIN
            if pick == .rr {
                // 271074 calm RR (houses mockup 08): the H3r mark and the lit RR twin mark; no words on screen.
                CalmRRPage()
            } else {
                legacyColumn
            }
            #else
            legacyColumn
            #endif
            #if INLY_ADMIN
            // pub-her-look-around: RR gets look-around (Drag or Motion) on its artwork; no pins.
            if pick == .rr {
                HStack {
                    Spacer()
                    LookModeToggle(look: HerExplore.rr.look)
                        .padding(.trailing, 16)
                }
            }
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        #if INLY_ADMIN
        .modifier(HerLookGestures(explore: HerExplore.rr, enabled: pick == .rr))
        .onAppear { if pick == .rr { HerExplore.rr.prepareVisit(); HerExplore.rr.resume() } }
        .onDisappear { if pick == .rr { HerExplore.rr.pause() } }
        #endif
    }

    private var legacyColumn: some View {
            VStack(alignment: .leading, spacing: 0) {
                FeedDate(text: FeedDate.today)
                TwinMark(letter: pick == .rr ? "R" : "B", heavy: true)
                    .foregroundStyle(HubTheme.fg)
                    .frame(width: 72, height: 50)
                    .padding(.top, 48)
                if pick == .rr {
                    FeedBody(text: "RR is the other wing.")
                        .padding(.top, 22)
                    #if INLY_ADMIN
                    // Living worlds (pub-her-living-worlds): reports from RR while you were away. Fiction.
                    LivingWorldChip(world: .rr)
                        .padding(.top, 18)
                    #endif
                }
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Compact BB / RR switch for the top of H3r. Black track, Inly-red selected pill, haptic on change.
struct HerWingSwitch: View {
    var pick: HerPick
    var onPick: (HerPick) -> Void
    /// Optional coordinate space name used by the intro preview's pointer.
    var anchorSpace: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var wing

    #if INLY_ADMIN
    private static let selected = Color(red: 233 / 255, green: 52 / 255, blue: 38 / 255)
    #else
    private static let selected = InlyCrimson.brand   // selected pill fill (t810u)
    #endif

    var body: some View {
        HStack(spacing: 0) {
            ForEach(HerPick.allCases) { item in
                let on = pick == item
                Button {
                    guard item != pick else { return }
                    HubHaptics.select()
                    onPick(item)
                } label: {
                    TwinMark(letter: item == .bb ? "B" : "R", heavy: on)
                        .foregroundStyle(on ? Color.white : Color.white.opacity(0.55))
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background {
                    if on {
                        Capsule()
                            .fill(Self.selected)
                            .matchedGeometryEffect(id: "herWingPill", in: wing)
                    }
                }
                .background(anchor(of: item))
                .accessibilityLabel(item == .bb ? "BB" : "RR")
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier(item == .bb ? "her.wing.bb" : "her.wing.rr")
            }
        }
        .padding(3)
        .frame(width: 152)
        .background(Color.black, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.5))
        .animation(reduceMotion ? nil : HubTheme.ease, value: pick)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("her.wing.switch")
    }

    @ViewBuilder
    private func anchor(of item: HerPick) -> some View {
        if let space = anchorSpace {
            GeometryReader { geo in
                Color.clear.preference(
                    key: HerWingFrameKey.self,
                    value: [item.rawValue: geo.frame(in: .named(space))]
                )
            }
        }
    }
}

struct HerWingFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

struct AboutView: View {
    @State private var showPolicy = false

    var body: some View {
        if showPolicy {
            PrivacyPolicyView { showPolicy = false }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                FeedDate(text: "About")
                Text("Inly")
                    .font(.inly(22, weight: .medium))
                    .tracking(-0.4)
                    .foregroundStyle(HubTheme.fg)
                    .padding(.bottom, 10)
                FeedBody(text: InlyModelCopy.line)
                FeedBody(text: "Your chats stay on this iPhone. An encrypted iCloud copy is off until you turn it on.")
                    .padding(.top, 22)
                // Ry t931u: short credit, no full name (the Privacy Policy below keeps the legal wording).
                FeedBody(text: InlyMotto.credit)
                    .padding(.top, 22)
                Button { showPolicy = true } label: {
                    HStack(spacing: 8) {
                        Text("Privacy Policy").foregroundStyle(HubTheme.fg)
                        Spacer()
                        Text("On this iPhone")
                            .font(.inly(13, weight: .medium))
                            .foregroundStyle(HubTheme.muted)
                        SettingsDisclosureChevron()
                    }
                    .font(.inly(16))
                    .padding(.top, 22)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the privacy policy")
            }
            .padding(.horizontal, 28)
        }
    }
}

struct SettingsView: View {
    var companionReadiness: CompanionReadiness = .ready
    var companionBackend: CompanionBackend = .rules
    var onClearChat: () -> Void = {}
    var onNotes: () -> Void = {}
    var onMemories: () -> Void = {}
    var onFutureSelf: () -> Void = {}
    var onDeleteAll: () -> Void = {}
    var onRefreshAvailability: () -> Void = {}
    var startInStorage: Bool = false
    @Environment(\.modelContext) private var context
    @State private var pane: Pane = .list
    @State private var cleared = false
    @State private var notifications = true
    @State private var sounds = false
    @State private var ledger = false
    @State private var healthLabel = "Not connected"
    @State private var learning = !NoteKeeper.isPaused
    @State private var confirmClearNotes = false
    @State private var confirmDeleteAll = false
    @State private var deletedAll = false
    #if !INLY_ADMIN
    @State private var eraseNote: String?
    @State private var notesLeft: String?
    #endif
    @State private var storage: HubStorage.Snapshot?
    @State private var bedtimeReminder = FutureSelfReminder.isEnabled
    @Environment(\.scenePhase) private var scenePhase

    private enum Pane { case list, privacy, storage, policy, lessons, accessLog }

    var body: some View {
        Group {
            switch pane {
            case .list:
                mainList
            case .privacy:
                privacyPane
            case .storage:
                storagePane
            case .policy:
                PrivacyPolicyView { pane = .privacy }
            case .lessons:
                VStack(alignment: .leading, spacing: 0) {
                    FeedDate(text: "What Inly SI has learned")
                    backRow { pane = .privacy }
                    SessionLessonsView()
                }
            case .accessLog:
                VStack(alignment: .leading, spacing: 0) {
                    FeedDate(text: "Access log")
                    backRow { pane = .privacy }
                    AccessLogView()
                }
            }
        }
        .onAppear {
            if startInStorage { pane = .storage }
            refreshHealth()
            learning = !NoteKeeper.isPaused
            bedtimeReminder = FutureSelfReminder.isEnabled
            deletedAll = false
            onRefreshAvailability()
            refreshStorage()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshStorage() }
        }
        .confirmationDialog("Clear the notes Inly remembers?", isPresented: $confirmClearNotes, titleVisibility: .visible) {
            Button("Clear learning notes", role: .destructive) {
                HubHaptics.warning()
                let removed = NoteKeeper.clearAll(in: context)
                #if !INLY_ADMIN
                notesLeft = removed ? nil : InlyDataErase.notesStill
                #endif
                refreshStorage(after: 0.4)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your chats stay in History. Only these on-device notes are removed.")
        }
        .confirmationDialog("Delete all my data on this iPhone?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
            Button("Delete all my data", role: .destructive) {
                HubHaptics.warning()
                #if INLY_ADMIN
                onDeleteAll()
                learning = !NoteKeeper.isPaused
                withAnimation(HubTheme.snappy) { deletedAll = true }
                refreshStorage(after: 0.4)
                #else
                Task { await finishErase() }
                #endif
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            #if INLY_ADMIN
            Text("This permanently erases your chats, History, journal, profile, learning notes, memory notes, Future Self entries, and app preferences stored by Inly Hub on this iPhone. It does not delete data in the Health app. Manage Health data there.")
            #else
            Text(InlyDataErase.promise)
            #endif
        }
    }

    #if !INLY_ADMIN
    private var eraseTrailing: String {
        if eraseNote == InlyDataErase.deleted { return "Deleted" }
        return "On this iPhone"
    }

    private func finishErase() async {
        let failures = await InlyLocalWipe.erase(in: context).failures
        eraseNote = InlyDataErase.message(for: failures)
        notesLeft = nil
        learning = !NoteKeeper.isPaused
        withAnimation(HubTheme.snappy) { deletedAll = true }
        refreshStorage(after: 0.4)
    }
    #else
    private var eraseTrailing: String { deletedAll ? "Deleted" : "On this iPhone" }
    #endif

    private var mainList: some View {
        VStack(alignment: .leading, spacing: 0) {
            FeedDate(text: "Settings")
            row("Notifications", notifications ? "On" : "Off") { notifications.toggle() }
            staticRow("Appearance", "Black")
            row("Sounds", sounds ? "On" : "Off") { sounds.toggle() }
            row("Privacy", ledger ? "Open" : "Strict", discloses: true) { pane = .privacy }
            row("Storage", storage.map { HubStorage.display($0.total) } ?? "Measuring…", discloses: true) { pane = .storage }
            staticRow("Companion", companionBackend.label, last: companionReadiness.isReady)
            if case .unavailable(let reason) = companionReadiness {
                companionRow(reason)
            }
            row("What I remember", "Notes on this iPhone", discloses: true) { onMemories() }
            row("Future Self", "On this iPhone", discloses: true) { onFutureSelf() }
            row("Bedtime reminder", bedtimeReminder ? "On" : "Off") {
                bedtimeReminder.toggle()
                FutureSelfReminder.isEnabled = bedtimeReminder
            }
            staticRow("Build", Self.build)
            staticRow("Inly SI", Self.inlySIVersion, last: false)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var privacyPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            FeedDate(text: "Privacy")
            backRow { pane = .list }
            row("Privacy", ledger ? "Open" : "Strict") { ledger.toggle() }
            if ledger {
                FeedBody(text: "This iOS project does not call the network, the Keychain, or location. It does not keep a private admin log.")
                    .padding(.top, 8)
                    .padding(.bottom, 12)
            }
            staticRow("Inly", companionBackend.label)
            if case .unavailable(let reason) = companionReadiness {
                companionRow(reason)
            }
            row("Connect Apple Health", healthLabel) {
                Task {
                    await HealthBridge.requestAuthorization()
                    refreshHealth()
                }
            }
            Button {
                onClearChat()
                withAnimation(HubTheme.snappy) { cleared = true }
                refreshStorage(after: 0.4)
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(1600))
                    withAnimation(HubTheme.ease) { cleared = false }
                }
            } label: {
                HStack {
                    Text("Clear chat").foregroundStyle(HubTheme.mark)
                    Spacer()
                    Text(cleared ? "Saved to History" : "Starts a new chat")
                        .font(.inly(13, weight: .medium))
                        .foregroundStyle(HubTheme.muted)
                        .contentTransition(.opacity)
                }
                .font(.inly(16))
                .padding(.vertical, 14)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            row("What Inly remembers", "Notes on this iPhone", discloses: true) { onNotes() }
            row("What I remember", "Notes on this iPhone", discloses: true) { onMemories() }
            row("Learn from chats", learning ? "On" : "Paused") {
                learning.toggle()
                NoteKeeper.isPaused = !learning
            }
            row("What Inly SI has learned", "\(SessionLessonStore.count(in: context))", discloses: true) { pane = .lessons }
            row("Access log", "On this iPhone", discloses: true) { pane = .accessLog }
            Button {
                confirmClearNotes = true
            } label: {
                HStack {
                    Text("Clear learning notes").foregroundStyle(HubTheme.fg)
                    Spacer()
                    Text("On this iPhone")
                        .font(.inly(13, weight: .medium))
                        .foregroundStyle(HubTheme.muted)
                }
                .font(.inly(16))
                .padding(.vertical, 14)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            #if !INLY_ADMIN
            if let notesLeft {
                Text(notesLeft)
                    .font(.inly(13, weight: .medium))
                    .foregroundStyle(HubTheme.muted)
                    .padding(.bottom, 8)
            }
            #endif
            Button {
                confirmDeleteAll = true
            } label: {
                HStack {
                    Text("Delete all my data").foregroundStyle(HubTheme.mark)
                    Spacer()
                    Text(eraseTrailing)
                        .font(.inly(13, weight: .medium))
                        .foregroundStyle(HubTheme.muted)
                        .contentTransition(.opacity)
                }
                .font(.inly(16))
                .padding(.vertical, 14)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            #if !INLY_ADMIN
            if let eraseNote, eraseNote != InlyDataErase.deleted {
                Text(eraseNote)
                    .font(.inly(13, weight: .medium))
                    .foregroundStyle(HubTheme.muted)
                    .padding(.bottom, 8)
            }
            #endif
            row("Privacy Policy", "On this iPhone", discloses: true) { pane = .policy }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var storagePane: some View {
        VStack(alignment: .leading, spacing: 0) {
            FeedDate(text: "Storage")
            backRow { pane = .list }
            storageBlock
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func backRow(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text("Settings")
                    .foregroundStyle(HubTheme.muted)
                    .font(.inly(13, weight: .medium))
                Spacer()
            }
            .padding(.bottom, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var storageBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            staticRow("Storage", storage.map { HubStorage.display($0.total) } ?? "Measuring…", last: false)
            storageLine("App", storage?.app)
            storageLine("Journal & chats", storage?.data)
            storageLine("Cache", storage?.cache, last: true)
        }
        .id("storage")
        .accessibilityElement(children: .combine)
    }

    private func storageLine(_ label: String, _ bytes: Int64?, last: Bool = false) -> some View {
        HStack {
            Text(label).foregroundStyle(HubTheme.muted)
            Spacer()
            Text(bytes.map { HubStorage.display($0) } ?? "—")
                .foregroundStyle(HubTheme.muted)
        }
        .font(.inly(13, weight: .medium))
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) {
            if last {
                Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func refreshStorage(after delay: Double = 0) {
        Task {
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
            }
            let shot = await HubStorage.measure()
            storage = shot
        }
    }

    private func refreshHealth() {
        if !HealthBridge.isAvailable {
            healthLabel = "Unavailable"
        } else if HealthBridge.canWriteMindful {
            healthLabel = "On"
        } else {
            healthLabel = "Not connected"
        }
    }

    private static var build: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0.0.0"
        let number = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(number))"
    }

    /// Matches InlySICore.InlySIVersion. Public InlyHub does not link the core yet, so it uses the same literal.
    private static var inlySIVersion: String {
        #if INLY_ADMIN
        InlySIVersion
        #else
        "0.0.0"
        #endif
    }

    private func companionRow(_ reason: CompanionReadiness.Reason) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Companion")
                .foregroundStyle(HubTheme.fg)
                .font(.inly(16))
            Text(reason.settingsLine)
                .font(.inly(13, weight: .medium))
                .foregroundStyle(HubTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) {
            Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Companion, \(reason.settingsLine)")
    }

    private func row(_ label: String, _ value: String, discloses: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            HubHaptics.select()
            action()
        } label: {
            staticRow(label, value, discloses: discloses)
        }
        .buttonStyle(HubPressStyle())
        .accessibilityHint(discloses ? "Shows more information" : "")
    }

    private func staticRow(_ label: String, _ value: String, last: Bool = true, discloses: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(label).foregroundStyle(HubTheme.fg)
            Spacer()
            Text(value)
                .font(.inly(13, weight: .medium))
                .foregroundStyle(HubTheme.muted)
            if discloses {
                SettingsDisclosureChevron()
            }
        }
        .font(.inly(16))
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            if last {
                Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
            }
        }
    }
}

/// Trailing disclosure for Settings/About rows that open a detail pane. System symbol flips in RTL; footnote tracks Dynamic Type.
private struct SettingsDisclosureChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .flipsForRightToLeftLayoutDirection(true)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }
}
