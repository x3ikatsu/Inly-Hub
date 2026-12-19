// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import SwiftData
import SwiftUI
#if INLY_ADMIN
import InlySICore
#endif

/// Settings with a native NavigationStack, glass back, and edge-swipe on every subpage.
struct InlySettingsView: View {
    var companionReadiness: CompanionReadiness = .ready
    var companionBackend: CompanionBackend = .rules
    var onClearChat: () -> Void = {}
    var onNotes: () -> Void = {}
    var onMemories: () -> Void = {}
    var onFutureSelf: () -> Void = {}
    var onDeleteAll: () -> Void = {}
    var onErase: () async -> [InlyDataErase.Failure]
    var onRefreshAvailability: () -> Void = {}
    var startInStorage: Bool = false
    var startInWhatLeft: Bool = false
    var onClose: () -> Void = {}
    /// settings-native (Ry t884u): the profile card at the top opens the Inly profile; Future Self's "Wind down".
    var onProfile: () -> Void = {}
    var onWindDown: () -> Void = {}

    @Environment(\.modelContext) private var context
    @State private var path = NavigationPath()
    @State private var cleared = false
    @State private var healthLabel = String(localized: "Not connected")
    @State private var learning = !NoteKeeper.isPaused
    @State private var siriAsk = InlySiriAskPolicy.isEnabled
    @State private var confirmClearNotes = false
    @State private var confirmDeleteAll = false
    @State private var confirmClearChat = false
    @State private var deletedAll = false
    #if !INLY_ADMIN
    @State private var eraseNote: String?
    @State private var notesLeft: String?
    #endif
    @State private var storage: HubStorage.Snapshot?
    @State private var bedtimeReminder = FutureSelfReminder.isEnabled
    @State private var accessTick = 0
    #if !INLY_ADMIN
    @State private var backupSwitch = InlyBackupDecisions.SwitchState(on: InlyHubBackup.isEnabled, asking: false, deleting: false)
    @State private var recoveryWords = ""
    @State private var showRecovery = false
    @State private var confirmReplaceKey = false
    @State private var showForgotten = false
    @State private var showRestore = false
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var splitDest: Dest? = .privacy
    @State private var query = ""
    #if !INLY_ADMIN
    @State private var privacyMore = false
    @State private var passkeyTick = 0
    #endif

    private enum Dest: Hashable {
        case privacy, storage, security, policy, acknowledgements, acknowledgement(String), memories, futureSelf, lessons, accessLog, diagnostics, music, places, forYou, voice, whatLeft, access(InlyCapability), holdMenus
    }

    @ToolbarContentBuilder
    private var closeToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(action: onClose) {
                Label("Close", systemImage: "xmark")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(HubTheme.fg)
            }
        }
    }

    @ViewBuilder
    private func destView(_ dest: Dest) -> some View {
        switch dest {
        case .privacy:
            #if INLY_ADMIN
            privacyPage
            #else
            calmPrivacyPage
            #endif
        case .storage:
            storagePage
        case .security:
            securityPage
        case .policy:
            PrivacyPolicyView()
        case .acknowledgements:
            AcknowledgementsView { go(.acknowledgement($0.id)) }
        case .acknowledgement(let id):
            if let entry = AcknowledgementsStore.load().first(where: { $0.id == id }) {
                AcknowledgementsLicenseView(entry: entry)
            }
        case .memories:
            MemoryNotesView(embedded: true, onClose: {})
        case .futureSelf:
            FutureSelfView(embedded: true, onClose: {}, onWindDown: onWindDown)
        case .whatLeft:
            WhatLeftYourPhoneView()
        case .places:
            InlyPlacesView()
        case .forYou:
            ForYouSettingsView()
        case .voice:
            InlyVoiceSettingsView()
        case .lessons:
            SessionLessonsView()
        case .accessLog:
            AccessLogView()
        case .diagnostics:
            BugWatchView()
        case .music:
            MusicSettingsView()
        case .access(let cap):
            AccessChoiceView(capability: cap, tick: $accessTick)
        case .holdMenus:
            #if !INLY_ADMIN
            HubV6HoldMenusPage()
            #else
            EmptyView()
            #endif
        }
    }

    var body: some View {
        Group {
            if hSize == .regular {
                NavigationSplitView {
                    listPage
                        .navigationTitle("Settings")
                        .navigationBarTitleDisplayMode(.large)
                        .searchable(text: $query, prompt: "Search")
                        .toolbar { closeToolbar }
                } detail: {
                    NavigationStack(path: $path) {
                        destView(splitDest ?? .privacy)
                            .navigationDestination(for: Dest.self) { destView($0) }
                    }
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack(path: $path) {
                    #if INLY_ADMIN
                    listPage
                        .navigationTitle("Settings")
                        .navigationBarTitleDisplayMode(.large)
                        .searchable(text: $query, prompt: "Search")
                        .navigationDestination(for: Dest.self) { destView($0) }
                        .toolbar { closeToolbar }
                    #else
                    // GB-35: the floating bottom search bar sat over the "Future Self" row. Public keeps the
                    // search field under the title, in the navigation bar, so it never covers a row.
                    listPage
                        .navigationTitle("Settings")
                        .navigationBarTitleDisplayMode(.large)
                        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
                        .navigationDestination(for: Dest.self) { destView($0) }
                        .toolbar { closeToolbar }
                    #endif
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(HubTheme.caret)
        .onReceive(NotificationCenter.default.publisher(for: .inlyOpenNetworkLedger)) { _ in
            if hSize == .regular { splitDest = .whatLeft; path = NavigationPath() }
            else { path.append(Dest.whatLeft) }
        }
        .onAppear {
            if startInStorage { path.append(Dest.storage) }
            if startInWhatLeft || NetworkLedgerRoute.consume() { path.append(Dest.whatLeft) }
            #if DEBUG
            switch UserDefaults.standard.string(forKey: InlySettingsKey.openRoute.rawValue) {
            case "music": path.append(Dest.music)
            case "foryou": path.append(Dest.forYou)
            case "voice": path.append(Dest.voice)
            case "settingsMemories": path.append(Dest.memories)
            case "settingsFutureSelf": path.append(Dest.futureSelf)
            case "security": path.append(Dest.security)
            #if !INLY_ADMIN
            case "holdMenus": go(.holdMenus)
            case "privacy": go(.privacy)
            case "privacyMore": privacyMore = true; go(.privacy)
            case "policy": path.append(Dest.policy)
            case "acknowledgements":
                DispatchQueue.main.async { path.append(Dest.acknowledgements) }
            case "acknowledgementsDetail":
                DispatchQueue.main.async {
                    path.append(Dest.acknowledgements)
                    path.append(Dest.acknowledgement("inter-tight"))
                }
            #endif
            default: break
            }
            #endif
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
        .confirmationDialog("Clear the notes Inly SI remembers?", isPresented: $confirmClearNotes, titleVisibility: .visible) {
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
            Text("This permanently erases your chats, History, journal, profile, learning notes, memory notes, Future Self entries, and app preferences stored by Inly Hub on this iPhone. That erase on this iPhone is immediate. The encrypted iCloud copy is deleted too, and it is not replaced with an empty one. If iCloud cannot confirm that, Settings says the copy is still there. It cannot be undone. It does not delete data in the Health app.")
            #else
            Text(InlyDataErase.promise)
            #endif
        }
        .confirmationDialog("Clear the current chat?", isPresented: $confirmClearChat, titleVisibility: .visible) {
            Button("Clear chat", role: .destructive) {
                HubHaptics.warning()
                onClearChat()
                withAnimation(HubTheme.snappy) { cleared = true }
                refreshStorage(after: 0.4)
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(1600))
                    withAnimation(HubTheme.ease) { cleared = false }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The current chat is moved to History on this iPhone. A new chat begins.")
        }
    }

    #if !INLY_ADMIN
    // whole-hub (Security, 29 Nov 2026): no confirm dialog. The erase runs at once with a 5 s undo toast and the data
    // is only deleted when the toast expires (InlyUndo). The old confirmationDialogs above are no longer presented.
    private func clearChatWithUndo() {
        InlyUndo.shared.run("Chat cleared. It moves to History.") {
            onClearChat()
            withAnimation(HubTheme.snappy) { cleared = true }
            refreshStorage(after: 0.4)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1600))
                withAnimation(HubTheme.ease) { cleared = false }
            }
        }
    }

    private func clearNotesWithUndo() {
        InlyUndo.shared.run("Learning notes cleared") {
            let removed = NoteKeeper.clearAll(in: context)
            notesLeft = removed ? nil : InlyDataErase.notesStill
            refreshStorage(after: 0.4)
        }
    }

    private func deleteAllWithUndo() {
        InlyUndo.shared.run("Erasing all your data on this iPhone") {
            Task { await finishErase() }
        }
    }

    private func finishErase() async {
        let failures = await onErase()
        eraseNote = InlyDataErase.message(for: failures)
        notesLeft = nil
        learning = !NoteKeeper.isPaused
        withAnimation(HubTheme.snappy) { deletedAll = true }
        refreshStorage(after: 0.4)
    }
    #endif

    private func destLink(_ title: String, _ dest: Dest) -> some View {
        Button(title) { go(dest) }
            .foregroundStyle(HubTheme.fg)
    }

    private func go(_ dest: Dest) {
        if hSize == .regular {
            splitDest = dest
            path = NavigationPath()
        } else {
            path.append(dest)
        }
    }

    // MARK: settings-native (Ry t884u/t885u, 19 Nov 2026)
    // iOS 26 Settings, adapted to Inly: large title, profile card, inset grouped sections, a 29 pt rounded-square
    // icon per row, gray trailing value, chevron, native toggles (on = #690008), and the bottom search field.
    // Grays are Apple's own semantic colors (no custom grays): systemGroupedBackground page,
    // secondarySystemGroupedBackground cards, separator dividers, secondaryLabel values, tertiaryLabel chevrons.
    // Settings opens as a sheet, and sheets resolve these at the "elevated" level (lighter grays). Native Settings
    // is a base-level screen, so they are resolved at the base level, dark: the exact grays Settings uses.
    private static let baseDark = UITraitCollection(traitsFrom: [
        UITraitCollection(userInterfaceStyle: .dark), UITraitCollection(userInterfaceLevel: .base),
    ])
    // whole-hub: was systemGroupedBackground (dark) #000000 / secondarySystemGroupedBackground (dark) #1C1C1E.
    static let page = Inly.Color.pfpBlack
    static let card = Inly.Color.pfpBlack
    static let divider = Color(uiColor: UIColor.separator.resolvedColor(with: baseDark))
    static let value = Color(uiColor: .secondaryLabel)
    static let chevron = Color(uiColor: .tertiaryLabel)
    // Icon tints: #690008 is the only red; the rest are neutral or dark.
    static let tintRed = InlyCrimson.brand
    static let tintGray = Color(uiColor: .systemGray)
    static let tintDark = Color(uiColor: .systemGray3)
    static let tintSlate = Color(red: 0.24, green: 0.26, blue: 0.31)
    static let tintInk = Color(red: 0.17, green: 0.18, blue: 0.24)

    private struct Row: Identifiable {
        var id: String { title }
        var title: String
        var keywords: String = ""
    }

    private func shows(_ title: String, _ keywords: String = "") -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty || title.localizedCaseInsensitiveContains(q) || keywords.localizedCaseInsensitiveContains(q)
    }

    private static let generalRows: [(String, String)] = [
        ("Privacy", "access memory siri health danger delete policy log"), ("Storage", "space size cache"),
        ("Music", "songs apple music"), ("Appearance", "black dark theme"),
        ("Security", "face id lock passcode unlock mfa passkey security key"),
        ("Bedtime reminder", "future self night"),
        ("Hold menus", "long press tabs menu icons text labels"),
    ]
    private static let siRows: [(String, String)] = [
        ("Inly SI", "engine replies status"), (MemoryName.pick("What I remember"), "memory notes learned what inly remembers"),
        ("Future Self", "becoming step wind down"), ("Apple Maps travel times and places", "location eta maps"),
        ("Places and travel", "places home work"), ("For you", "feed picks"), ("Voice", "speech speak"),
    ]
    private static let performanceRows: [(String, String)] = [("Use hardware acceleration", "performance gpu metal graphics shaders battery power")]
    private static let aboutRows: [(String, String)] = [("Build", "version"), ("Inly SI version", "version"), ("Acknowledgements", "license legal credits fonts apache ofl")]

    private func any(_ rows: [(String, String)]) -> Bool { rows.contains { shows($0.0, $0.1) } }

    private var listPage: some View {
        Form {
            if query.isEmpty {
                Section {
                    Button(action: onProfile) { SettingsProfileCard() }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("settings.profile")
                }
                .listRowBackground(Self.card)
            }
            if any(Self.generalRows) {
                Section("General") {
                    if shows(String(localized: "Privacy"), Self.generalRows[0].1) {
                        SettingsNavRow(title: String(localized: "Privacy"), symbol: "hand.raised.fill", tint: Self.tintRed, value: String(localized: "Strict")) { go(.privacy) }
                    }
                    if shows(String(localized: "Storage"), Self.generalRows[1].1) {
                        SettingsNavRow(title: String(localized: "Storage"), symbol: "internaldrive.fill", tint: Self.tintGray,
                                       value: storage.map { HubStorage.display($0.total) }) { go(.storage) }
                    }
                    if shows(String(localized: "Music"), Self.generalRows[2].1) {
                        SettingsNavRow(title: String(localized: "Music"), symbol: "music.note", tint: Self.tintSlate) { go(.music) }
                    }
                    #if INLY_ADMIN
                    if shows(String(localized: "Appearance"), Self.generalRows[3].1) {
                        SettingsValueRow(title: String(localized: "Appearance"), symbol: "circle.lefthalf.filled", tint: Self.tintDark, value: String(localized: "Always dark"))
                    }
                    #endif
                    #if !INLY_ADMIN
                    if shows(String(localized: "Hold menus"), Self.generalRows[6].1) {
                        SettingsNavRow(title: String(localized: "Hold menus"), symbol: "hand.tap.fill", tint: Self.tintSlate,
                                       value: HubHoldLabelMode.from(UserDefaults.standard.string(forKey: HubHoldLabelMode.settingsKey)).title) { go(.holdMenus) }
                            .accessibilityIdentifier("settings.holdMenus")
                    }
                    #endif
                    if shows(String(localized: "Security"), Self.generalRows[4].1) {
                        SettingsNavRow(title: String(localized: "Security"), symbol: "lock.fill", tint: Self.tintInk) { go(.security) }
                            .accessibilityIdentifier("settings.security")
                    }
                    if shows(String(localized: "Bedtime reminder"), Self.generalRows[5].1) {
                        Toggle(isOn: $bedtimeReminder) {
                            SettingsLabel(title: String(localized: "Bedtime reminder"), symbol: "moon.fill", tint: Self.tintInk)
                        }
                        .tint(Self.tintRed)
                        .onChange(of: bedtimeReminder) { _, on in
                            FutureSelfReminder.isEnabled = on
                        }
                    }
                }
                .listRowBackground(Self.card)
                .listRowSeparatorTint(Self.divider)
            }
            #if INLY_ADMIN
            if query.isEmpty {
                Section {
                    Toggle("Brighter reds in the dark", isOn: Binding(
                        get: { InlyAdaptiveRedPrefs.isEnabled },
                        set: { InlyAdaptiveRedPrefs.isEnabled = $0; InlyAdaptiveRed.shared?.sample(reason: "settings") }
                    ))
                    .tint(HubTheme.mark)
                } footer: {
                    Text("When this iPhone's screen is dim and it's after sunset, Inly slightly brightens its reds so they stay visible. It uses the screen brightness and the time, never the camera. The change is small and fades in slowly.")
                }
            }
            #endif
            if any(Self.siRows) {
                Section {
                    if shows("Inly SI", Self.siRows[0].1) {
                        SettingsValueRow(title: "Inly SI", symbol: "cpu", tint: Self.tintRed, value: companionBackend.label)
                        if case .unavailable(let reason) = companionReadiness {
                            Text(reason.settingsLine)
                                .font(.inly(15, relativeTo: .subheadline))
                                .foregroundStyle(Self.value)
                        }
                    }
                    if shows(MemoryName.pick("What I remember"), Self.siRows[1].1) {
                        SettingsNavRow(title: MemoryName.pick("What I remember"), symbol: "brain.head.profile", tint: Self.tintSlate) { go(.memories) }
                            .accessibilityIdentifier("settings.memories")
                    }
                    if shows(String(localized: "Future Self"), Self.siRows[2].1) {
                        SettingsNavRow(title: String(localized: "Future Self"), symbol: "sun.horizon.fill", tint: Self.tintInk) { go(.futureSelf) }
                            .accessibilityIdentifier("settings.futureSelf")
                    }
                    if shows(String(localized: "Apple Maps travel times and places"), Self.siRows[3].1) {
                        HStack(alignment: .top, spacing: 14) {
                            SettingsIcon(symbol: "map.fill", tint: Self.tintGray)
                                .padding(.top, 2)
                            InlyMapsToggle()
                        }
                    }
                    if shows(String(localized: "Places and travel"), Self.siRows[4].1) {
                        SettingsNavRow(title: String(localized: "Places and travel"), symbol: "mappin.and.ellipse", tint: Self.tintDark) { go(.places) }
                    }
                    if shows(String(localized: "For you"), Self.siRows[5].1) {
                        SettingsNavRow(title: String(localized: "For you"), symbol: "square.stack.fill", tint: Self.tintSlate) { go(.forYou) }
                    }
                    if shows(String(localized: "Voice"), Self.siRows[6].1) {
                        SettingsNavRow(title: String(localized: "Voice"), symbol: "waveform", tint: Self.tintInk) { go(.voice) }
                    }
                } header: {
                    Text("Inly SI")
                }
                .listRowBackground(Self.card)
                .listRowSeparatorTint(Self.divider)
            }
            if any(Self.performanceRows) {
                Section {
                    if shows(String(localized: "Use hardware acceleration"), Self.performanceRows[0].1) {
                        Toggle(isOn: Binding(
                            get: { InlyHardwareAcceleration.shared.isEnabled },
                            set: { InlyHardwareAcceleration.shared.isEnabled = $0 }
                        )) {
                            SettingsLabel(title: String(localized: "Use hardware acceleration"), symbol: "cpu.fill", tint: Self.tintSlate)
                        }
                        .tint(Self.tintRed)
                        .accessibilityIdentifier("settings.performance.hardwareAcceleration")
                    }
                } header: {
                    Text("Performance")
                } footer: {
                    Text("Uses Metal GPU acceleration for shaders, point clouds, and smooth motion. Turn off to fall back to low-power CPU rendering.")
                }
                .listRowBackground(Self.card)
                .listRowSeparatorTint(Self.divider)
            }
            if any(Self.aboutRows) {
                Section {
                    if shows(String(localized: "Build"), "version") {
                        SettingsValueRow(title: String(localized: "Build"), symbol: "hammer.fill", tint: Self.tintGray, value: Self.build)
                    }
                    if shows(String(localized: "Inly SI version"), "version") {
                        SettingsValueRow(title: String(localized: "Inly SI version"), symbol: "info", tint: Self.tintDark, value: Self.inlySIVersion)
                    }
                    if shows(String(localized: "Acknowledgements"), "license legal credits fonts apache ofl") {
                        SettingsNavRow(title: String(localized: "Acknowledgements"), symbol: "doc.text.fill", tint: Self.tintInk) { go(.acknowledgements) }
                            .accessibilityIdentifier("settings.acknowledgements")
                    }
                } header: {
                    Text("About")
                } footer: {
                    Text("Made by Inly")
                        .font(.inly(12, weight: .medium))
                        .tracking(0.24)
                        .foregroundStyle(Self.value)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                }
                .listRowBackground(Self.card)
                .listRowSeparatorTint(Self.divider)
            }
            if !query.isEmpty && !any(Self.generalRows) && !any(Self.siRows) && !any(Self.performanceRows) && !any(Self.aboutRows) {
                Section {
                    Text("No settings match \u{201C}\(query)\u{201D}")
                        .foregroundStyle(Self.value)
                }
                .listRowBackground(Self.card)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Self.page)
    }

    private var privacyPage: some View {
        Form {
            Section("Status") {
                LabeledContent("Privacy", value: "Strict")
                LabeledContent("Inly SI", value: companionBackend.label)
            }
            .foregroundStyle(HubTheme.muted)

            Section("What Inly SI can access") {
                ForEach(InlyCapability.allCases) { cap in
                    NavigationLink(value: Dest.access(cap)) {
                        let _ = ()
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cap.title)
                                Text(InlyAccessStore.choice(for: cap).label)
                                    .font(.inly(13))
                                    .foregroundStyle(HubTheme.muted)
                            }
                        } icon: {
                            Image(systemName: cap.symbol)
                                .foregroundStyle(HubTheme.caret)
                        }
                    }
                }
                .id(accessTick)
            }

            Section {
                #if INLY_ADMIN
                Button("What Inly SI remembers") { onNotes() }
                Button("What I remember") { onMemories() }
                #else
                Button(MemoryName.title) { onMemories() }
                #endif
                Toggle("Learn from chats", isOn: $learning)
                    .tint(HubTheme.mark)
                    .onChange(of: learning) { _, on in
                        NoteKeeper.isPaused = !on
                    }
                Toggle("Let Siri ask Inly SI about this screen", isOn: $siriAsk)
                    .tint(HubTheme.mark)
                    .onChange(of: siriAsk) { _, on in
                        InlySiriAskPolicy.isEnabled = on
                    }
                destLink(String(localized: "What Inly SI has learned"), .lessons)
                destLink(String(localized: "Access log"), .accessLog)
                destLink(String(localized: "What left your phone"), .whatLeft)
                destLink(String(localized: "Diagnostics"), .diagnostics)
            } header: {
                Text("Memory")
            } footer: {
                Text("Let Siri ask Inly SI about this screen is off until you turn it on. Siri only receives the name of the screen you are on. Journal and Health stay off unless you have allowed them. Inly SI runs on your iPhone, with no usage limits.")
            }

            WorkFocusSettingsSection()

            Section {
                Button("Connect Apple Health") {
                    Task {
                        await HealthBridge.requestAuthorization()
                        refreshHealth()
                    }
                }
                Text(healthLabel)
                    .font(.inly(13))
                    .foregroundStyle(HubTheme.muted)
            } header: {
                Text("Health")
            } footer: {
                if healthLabel == "Unavailable" {
                    Text("Apple Health is not available on this device.")
                }
            }

            #if INLY_ADMIN
            Section {
                Toggle("Keep Focus on me recordings", isOn: Binding(
                    get: { FocusOnMePrefs.keepAudio },
                    set: { FocusOnMePrefs.keepAudio = $0 }
                ))
                .tint(HubTheme.mark)
            } header: {
                Text("Focus on me")
            } footer: {
                Text("Off by default. When this is off, Inly deletes the recording when you stop and keeps only the notes. Speech is turned into text on this iPhone and is never sent away.")
            }
            #endif

            Section("Policy") {
                destLink(String(localized: "Privacy Policy"), .policy)
            }

            Section("Erase") {
                // Clear chat and its "Saved to History" note follow the chat switch (ChatPresenter.publicChatEnabled):
                // hidden in public Hub while the Inly SI chat is hidden; Admin and INLY_ZOEY_CHAT builds keep them.
                #if INLY_ADMIN || INLY_ZOEY_CHAT
                Button("Clear chat") { clearChatWithUndo() }
                    .foregroundStyle(HubTheme.mark)
                if cleared {
                    Text("Saved to History")
                        .font(.inly(13))
                        .foregroundStyle(HubTheme.muted)
                }
                #endif
                Button("Clear learning notes") { clearNotesWithUndo() }
                    .foregroundStyle(HubTheme.mark)
                #if !INLY_ADMIN
                if let notesLeft {
                    Text(notesLeft)
                        .font(.inly(13))
                        .foregroundStyle(HubTheme.muted)
                }
                #endif
                Button("Delete all my data") { deleteAllWithUndo() }
                    .foregroundStyle(HubTheme.mark)
                #if INLY_ADMIN
                if deletedAll {
                    Text("Deleted")
                        .font(.inly(13))
                        .foregroundStyle(HubTheme.muted)
                }
                #else
                if let eraseNote {
                    Text(eraseNote)
                        .font(.inly(13))
                        .foregroundStyle(HubTheme.muted)
                }
                #endif
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Self.page)
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.large)
        .navigationBarBackButtonHidden(false)
    }

    #if !INLY_ADMIN
    @ViewBuilder
    private var iCloudRows: some View {
        Toggle(isOn: Binding(
            get: { backupSwitch.on && !backupSwitch.asking },
            set: { on in
                backupSwitch = InlyBackupDecisions.reduceSwitch(backupSwitch, on ? .userOn : .userOff)
                if on {
                    let choice = InlyBackupOptIn.optIn()
                    InlyHubBackup.noticeSeen = choice.noticeSeen
                    InlyHubBackup.isEnabled = choice.enabled
                    InlyHubBackup.pendingDelete = false
                    Task { await InlyHubBackup.backupNow(in: context) }
                }
            }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text("iCloud backup").foregroundStyle(Color(uiColor: .label))
                Text(backupSwitch.deleting ? "Deleting the encrypted copy…" : InlyHubBackup.statusLine)
                    .font(.inly(13)).foregroundStyle(Self.value)
            }
        }
        .tint(HubTheme.control)
        .disabled(backupSwitch.deleting)
        Button("Recovery Key") { confirmReplaceKey = true }
            .disabled(!backupSwitch.on || InlyHubBackup.phase == .needsRecovery)
            .foregroundStyle(HubTheme.fg)
        Button("Restore with Recovery Key") { showRestore = true }
            .foregroundStyle(HubTheme.fg)
        Button("Recently forgotten") { showForgotten = true }
            .foregroundStyle(HubTheme.fg)
    }

    private var whatLeftRow: some View {
        Button { go(.whatLeft) } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Self.tintDark).frame(width: 29, height: 29)
                    Circle().fill(Color.white).frame(width: 8, height: 8)
                }
                .accessibilityHidden(true)
                Text("Left this iPhone").foregroundStyle(Color(uiColor: .label))
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.inly(14, weight: .semibold)).foregroundStyle(Self.chevron)
            }
        }
        .accessibilityLabel("What left your phone")
        .accessibilityIdentifier("privacy.whatLeft")
    }

    // MARK: 271074 calm Settings › Privacy (mockup 02)
    // Logo, five capability rings, the few switches people actually use, and More for the rest. Same actions,
    // same confirmations, same defaults (Siri ask stays off until turned on). Every original row is still here.
    private var calmPrivacyPage: some View {
        Form {
            Section {
                VStack(spacing: 18) {
                    CalmBreathingHalo(size: 54)
                        .padding(.top, 8)
                    HStack(spacing: 4) {
                        ForEach(InlyCapability.allCases) { cap in
                            CalmAccessRing(capability: cap, choice: InlyAccessStore.choice(for: cap)) { go(.access(cap)) }
                        }
                    }
                    .id(accessTick)
                    Label("Inly SI runs on this iPhone.", systemImage: "lock.iphone")
                        .font(.inly(14))
                        .foregroundStyle(HubTheme.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .listRowBackground(Color.clear)

            Section {
                SettingsNavRow(title: MemoryName.title, symbol: "brain.head.profile", tint: Self.tintSlate) { onMemories() }
                    .accessibilityIdentifier("privacy.memory")
                iCloudRows
                whatLeftRow
                Toggle(isOn: $learning) {
                    SettingsLabel(title: String(localized: "Learn from chats"), symbol: "sparkles", tint: Self.tintInk)
                }
                .tint(HubTheme.mark)
                .onChange(of: learning) { _, on in
                    NoteKeeper.isPaused = !on
                }
                Toggle(isOn: $siriAsk) {
                    HStack(spacing: 14) {
                        SettingsIcon(symbol: "waveform.circle", tint: Self.tintGray)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Siri").foregroundStyle(Color(uiColor: .label))
                            Text("Siri sees screen name").font(.inly(13)).foregroundStyle(Self.value)
                        }
                    }
                }
                .tint(HubTheme.mark)
                .accessibilityLabel("Let Siri ask Inly SI about this screen")
                .accessibilityHint("Siri only receives the name of the screen you are on.")
                .onChange(of: siriAsk) { _, on in
                    InlySiriAskPolicy.isEnabled = on
                }
                SettingsNavRow(title: String(localized: "Privacy policy"), symbol: "doc.text", tint: Self.tintDark) { go(.policy) }
                    .accessibilityIdentifier("privacy.policy")
                Button {
                    HubHaptics.select()
                    withAnimation(HubTheme.ease) { privacyMore.toggle() }
                } label: {
                    HStack(spacing: 14) {
                        SettingsIcon(symbol: "ellipsis", tint: Self.tintGray)
                        Text("More").foregroundStyle(Color(uiColor: .label))
                        Spacer(minLength: 8)
                        Image(systemName: privacyMore ? "chevron.up" : "chevron.down")
                            .font(.inly(14, weight: .semibold)).foregroundStyle(Self.chevron)
                    }
                }
                .accessibilityValue(privacyMore ? "Shown" : "Hidden")
                .accessibilityIdentifier("privacy.more")
            }
            .listRowBackground(Self.card)
            .listRowSeparatorTint(Self.divider)

            if privacyMore {
                Section {
                    LabeledContent("Privacy", value: "Strict")
                    LabeledContent("Inly SI", value: companionBackend.label)
                    destLink(String(localized: "What Inly SI has learned"), .lessons)
                    destLink(String(localized: "Access log"), .accessLog)
                    destLink(String(localized: "Diagnostics"), .diagnostics)
                } footer: {
                    Text("Let Siri ask Inly SI about this screen is off until you turn it on. Siri only receives the name of the screen you are on. Journal and Health stay off unless you have allowed them. Inly SI runs on your iPhone, with no usage limits.")
                }
                .listRowBackground(Self.card)

                WorkFocusSettingsSection()

                Section {
                    Button("Connect Apple Health") {
                        Task {
                            await HealthBridge.requestAuthorization()
                            refreshHealth()
                        }
                    }
                    Text(healthLabel)
                        .font(.inly(13))
                        .foregroundStyle(HubTheme.muted)
                } header: {
                    Text("Health")
                } footer: {
                    if healthLabel == "Unavailable" {
                        Text("Apple Health is not available on this device.")
                    }
                }
                .listRowBackground(Self.card)

                Section {
                    // Clear chat and its "Saved to History" note follow the chat switch (ChatPresenter.publicChatEnabled):
                    // hidden in public Hub while the Inly SI chat is hidden; Admin and INLY_ZOEY_CHAT builds keep them.
                    #if INLY_ADMIN || INLY_ZOEY_CHAT
                    Button("Clear chat") { clearChatWithUndo() }
                        .foregroundStyle(HubTheme.mark)
                    if cleared {
                        Text("Saved to History")
                            .font(.inly(13))
                            .foregroundStyle(HubTheme.muted)
                    }
                    #endif
                    Button("Clear learning notes") { clearNotesWithUndo() }
                        .foregroundStyle(HubTheme.mark)
                    #if !INLY_ADMIN
                    if let notesLeft {
                        Text(notesLeft)
                            .font(.inly(13))
                            .foregroundStyle(HubTheme.muted)
                    }
                    #endif
                }
                .listRowBackground(Self.card)
            }

            Section {
                Button { deleteAllWithUndo() } label: {
                    Label("Erase everything", systemImage: "trash")
                        .font(.inly(16, weight: .medium))
                        .foregroundStyle(HubTheme.fg)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 11)
                        .overlay(Capsule().stroke(InlyCrimson.brand, lineWidth: 1.4))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete all my data")
                .accessibilityHint("Asks before erasing what is on this iPhone. If an encrypted iCloud copy exists, it is deleted after iCloud confirms. If iCloud cannot confirm, Settings says the copy is still there. Data in the Health app stays.")
                .accessibilityIdentifier("privacy.eraseAll")
                #if INLY_ADMIN
                if deletedAll {
                    Text("Deleted")
                        .font(.inly(13))
                        .foregroundStyle(HubTheme.muted)
                        .frame(maxWidth: .infinity)
                }
                #else
                if let eraseNote {
                    Text(eraseNote)
                        .font(.inly(13))
                        .foregroundStyle(HubTheme.muted)
                        .frame(maxWidth: .infinity)
                }
                #endif
            }
            .listRowBackground(Color.clear)
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Self.page)
        .confirmationDialog("Turn off iCloud backup?", isPresented: Binding(
            get: { backupSwitch.asking },
            set: { shown in
                if !shown, backupSwitch.asking {
                    backupSwitch = InlyBackupDecisions.reduceSwitch(backupSwitch, .cancelOff)
                }
            }
        ), titleVisibility: .visible) {
            Button("Turn off and delete the copy") {
                backupSwitch = InlyBackupDecisions.reduceSwitch(backupSwitch, .confirmOff)
                Task {
                    await InlyHubBackup.turnOff()
                    backupSwitch.deleting = InlyHubBackup.phase == .deleting
                    backupSwitch.on = InlyHubBackup.isEnabled
                }
            }
            Button("Cancel", role: .cancel) {
                backupSwitch = InlyBackupDecisions.reduceSwitch(backupSwitch, .cancelOff)
            }
        } message: {
            Text("Inly deletes the encrypted copy after iCloud confirms, and shows Deleting until then. If iCloud cannot confirm, Settings says the copy is still there. What is on this iPhone stays here.")
        }
        .confirmationDialog("Replace the Recovery Key?", isPresented: $confirmReplaceKey, titleVisibility: .visible) {
            Button("Show a new key") {
                Task {
                    if let words = await InlyHubBackup.makeRecoveryKey() {
                        recoveryWords = words
                        showRecovery = true
                        await InlyHubBackup.backupNow(in: context)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(InlyHubBackup.hasRecoveryWrap
                 ? "This writes a new Recovery Key. The one you already wrote down opens the copy until the next backup is saved. After that, only the new key opens it."
                 : "Write the key down. It is shown only once. This key alone opens the encrypted copy once the backup is saved.")
        }
        .sheet(isPresented: $showRecovery, onDismiss: { recoveryWords = "" }) {
            RecoveryKeySheet(words: recoveryWords) { showRecovery = false }
        }
        .sheet(isPresented: $showRestore) {
            InlyBackupRestore()
        }
        .sheet(isPresented: $showForgotten) {
            RecentlyForgottenView()
        }
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.large)
        .navigationBarBackButtonHidden(false)
    }
    #endif

    private var securityPage: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { DeviceLock.isEnabled },
                    set: { DeviceLock.isEnabled = $0 }
                )) {
                    SettingsLabel(title: String(localized: "App unlock with Face ID"), symbol: "lock.fill", tint: Self.tintInk)
                }
                .tint(Self.tintRed)
                .accessibilityIdentifier("settings.appUnlock")
                .accessibilityLabel("App unlock with Face ID")
                .accessibilityHint("Falls back to this iPhone's passcode. On by default.")
                .accessibilityValue(DeviceLock.isEnabled ? "On" : "Off")
            } footer: {
                Text("Unlocks Inly with Face ID, and this iPhone's passcode if Face ID isn't available. On by default.")
            }
            #if !INLY_ADMIN
            if InlyPasskeyConfig.isEnabled() {
                Section {
                    ForEach(InlyPasskeyStore.load()) { key in
                        HStack(spacing: 12) {
                            SettingsIcon(symbol: "key.fill", tint: Self.tintInk)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(key.label)
                                    .font(.inly(16))
                                Text("Registered on \(key.registered, style: .date)")
                                    .font(.inly(13))
                                    .foregroundStyle(Self.value)
                            }
                            Spacer(minLength: 8)
                            Button("Disable") {
                                InlyUndo.shared.run("Security key removed") {
                                    InlyPasskeyStore.remove(id: key.id)
                                    passkeyTick += 1
                                }
                            }
                            .font(.inly(15, weight: .medium))
                            .foregroundStyle(Self.tintRed)
                            .accessibilityLabel("Disable \(key.label)")
                        }
                    }
                    Button {
                        // Flag is on, but the shared DeviceCheck endpoint is still nil until Security
                        // finishes the server check. Do not claim a key was added.
                    } label: {
                        SettingsLabel(title: String(localized: "Add"), symbol: "plus", tint: Self.tintGray)
                    }
                    .buttonStyle(.plain)
                    .disabled(InlyPasskeyConfig.endpoint == nil)
                    .accessibilityLabel("Add a security key")
                    .accessibilityHint(InlyPasskeyConfig.endpoint == nil ? "Unavailable until Inly's server check is ready." : "Adds a passkey or security key.")
                    .accessibilityIdentifier("settings.security.add")
                } header: {
                    Text("Passkeys and security keys")
                }
                .id(passkeyTick)
            }
            #endif
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Self.page)
        .navigationTitle("Security")
        .navigationBarTitleDisplayMode(.large)
        .inlyDefaultFont()
    }

    private var storagePage: some View {
        Form {
            Section {
                LabeledContent("Storage", value: storage.map { HubStorage.display($0.total) } ?? "Measuring…")
                LabeledContent("App", value: storage.map { HubStorage.display($0.app) } ?? "—")
                LabeledContent("Journal & chats", value: storage.map { HubStorage.display($0.data) } ?? "—")
                LabeledContent("Cache", value: storage.map { HubStorage.display($0.cache) } ?? "—")
            }
            #if !INLY_ADMIN
            Section {
                NavigationLink {
                    InlyDeviceStorageView()
                } label: {
                    Label("On-Device Storage", systemImage: "internaldrive")
                }
                .accessibilityIdentifier("settings.storage.manager")
            } footer: {
                Text("See what's safe to clear, set your own rules, and approve the exact list before anything is deleted.")
            }
            #endif
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Self.page)
        .navigationTitle("Storage")
        .navigationBarTitleDisplayMode(.large)
    }

    private func refreshStorage(after delay: Double = 0) {
        Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            storage = await HubStorage.measure()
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
}

struct AccessChoiceView: View {
    var capability: InlyCapability
    @Binding var tick: Int
    @State private var choice: InlyAccessChoice = .ask

    var body: some View {
        Form {
            Section {
                Picker("Access", selection: $choice) {
                    ForEach(InlyAccessChoice.allCases, id: \.self) { item in
                        Text(item.label).tag(item)
                    }
                }
                .pickerStyle(.inline)
                .onChange(of: choice) { _, value in
                    InlyAccessStore.set(capability, to: value)
                    tick += 1
                }
            } footer: {
                Text(capability.explainer + " Stays on this iPhone.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(HubTheme.bg)
        .navigationTitle(capability.title)
        .navigationBarTitleDisplayMode(.large)
        .onAppear { choice = InlyAccessStore.choice(for: capability) }
    }
}

// MARK: - settings-native rows

/// 29 pt rounded-square icon, white glyph, like iOS Settings.
struct SettingsIcon: View {
    var symbol: String
    var tint: Color
    var body: some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(tint)
            .frame(width: 29, height: 29)
            .overlay(
                Image(systemName: symbol)
                    .font(.inly(16, weight: .semibold))
                    .foregroundStyle(.white)
            )
            .accessibilityHidden(true)
    }
}

struct SettingsLabel: View {
    var title: String
    var symbol: String
    var tint: Color
    var body: some View {
        HStack(spacing: 14) {
            SettingsIcon(symbol: symbol, tint: tint)
            Text(title).foregroundStyle(Color(uiColor: .label))
        }
    }
}

/// Icon, title, gray value, chevron. Pushes inside Settings.
struct SettingsNavRow: View {
    var title: String
    var symbol: String
    var tint: Color
    var value: String? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                SettingsIcon(symbol: symbol, tint: tint)
                Text(title).foregroundStyle(Color(uiColor: .label))
                Spacer(minLength: 8)
                if let value {
                    Text(value).foregroundStyle(Color(uiColor: .secondaryLabel)).lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.inly(14, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Icon, title, gray value. Read-only.
struct SettingsValueRow: View {
    var title: String
    var symbol: String
    var tint: Color
    var value: String
    var body: some View {
        HStack(spacing: 14) {
            SettingsIcon(symbol: symbol, tint: tint)
            Text(title).foregroundStyle(Color(uiColor: .label))
            Spacer(minLength: 8)
            Text(value).foregroundStyle(Color(uiColor: .secondaryLabel)).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Apple Account-style card: the Inly profile photo (or initial), name, and a subtitle. Existing profile data only.
struct SettingsProfileCard: View {
    @State private var photo = IntroMemory.loadPhoto()
    private var name: String {
        let n = IntroMemory.savedName.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? String(localized: "Inly profile") : n
    }
    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let photo {
                    Image(uiImage: photo).resizable().scaledToFill()
                } else {
                    ZStack {
                        Inly.Color.pfpBlack  // whole-hub: was systemGray2 (#636366); the initial sits on #000000 with the ring below
                        Text(String(name.prefix(1)).uppercased())
                            .font(.inly(26, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
            }
            .frame(width: 58, height: 58)
            .clipShape(Circle())
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.inly(20, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .label))
                Text("Inly profile, privacy, and more")
                    .font(.inly(13, weight: .regular))
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.inly(14, weight: .semibold))
                .foregroundStyle(Color(uiColor: .tertiaryLabel))
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onAppear { photo = IntroMemory.loadPhoto() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name), Inly profile, privacy, and more")
        .accessibilityAddTraits(.isButton)
    }
}
