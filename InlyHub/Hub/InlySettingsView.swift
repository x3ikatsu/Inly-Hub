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
    var onRefreshAvailability: () -> Void = {}
    var startInStorage: Bool = false
    var startInWhatLeft: Bool = false
    var onClose: () -> Void = {}

    @Environment(\.modelContext) private var context
    @State private var path = NavigationPath()
    @State private var cleared = false
    @State private var healthLabel = "Not connected"
    @State private var learning = !NoteKeeper.isPaused
    @State private var siriAsk = InlySiriAskPolicy.isEnabled
    @State private var confirmClearNotes = false
    @State private var confirmDeleteAll = false
    @State private var confirmClearChat = false
    @State private var deletedAll = false
    @State private var storage: HubStorage.Snapshot?
    @State private var bedtimeReminder = FutureSelfReminder.isEnabled
    @State private var accessTick = 0
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var splitDest: Dest? = .privacy

    private enum Dest: Hashable {
        case privacy, storage, policy, lessons, accessLog, diagnostics, music, places, forYou, voice, whatLeft, access(InlyCapability)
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
            privacyPage
        case .storage:
            storagePage
        case .policy:
            PrivacyPolicyView()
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
        }
    }

    var body: some View {
        Group {
            if hSize == .regular {
                NavigationSplitView {
                    listPage
                        .navigationTitle("Settings")
                        .navigationBarTitleDisplayMode(.large)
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
                    listPage
                        .navigationTitle("Settings")
                        .navigationBarTitleDisplayMode(.large)
                        .navigationDestination(for: Dest.self) { destView($0) }
                        .toolbar { closeToolbar }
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
            switch UserDefaults.standard.string(forKey: "inlyOpen") {
            case "music": path.append(Dest.music)
            case "foryou": path.append(Dest.forYou)
            case "voice": path.append(Dest.voice)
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
                NoteKeeper.clearAll(in: context)
                refreshStorage(after: 0.4)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your chats stay in History. Only these on-device notes are removed.")
        }
        .confirmationDialog("Delete all my data on this iPhone?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
            Button("Delete all my data", role: .destructive) {
                HubHaptics.warning()
                onDeleteAll()
                learning = !NoteKeeper.isPaused
                withAnimation(HubTheme.snappy) { deletedAll = true }
                refreshStorage(after: 0.4)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently erases your chats, History, journal, profile, learning notes, memory notes, Future Self entries, and app preferences stored by Inly Hub on this iPhone. It does not delete data in the Health app. Manage Health data there.")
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

    private func destLink(_ title: String, _ dest: Dest) -> some View {
        Button(title) {
            if hSize == .regular {
                splitDest = dest
                path = NavigationPath()
            } else {
                path.append(dest)
            }
        }
        .foregroundStyle(HubTheme.fg)
    }

    private var listPage: some View {
        Form {
            Section("General") {
                destLink("Privacy", .privacy)
                destLink("Storage", .storage)
                destLink("Music", .music)
                LabeledContent("Appearance", value: "Black")
                    .foregroundStyle(HubTheme.fg)
                Toggle("Bedtime reminder", isOn: $bedtimeReminder)
                    .tint(HubTheme.mark)
                    .onChange(of: bedtimeReminder) { _, on in
                        FutureSelfReminder.isEnabled = on
                    }
                LabeledContent("Build", value: Self.build)
                LabeledContent("Inly SI", value: Self.inlySIVersion)
            }
            #if INLY_ADMIN
            Section {
                Toggle("Brighter reds in the dark", isOn: Binding(
                    get: { InlyAdaptiveRedPrefs.isEnabled },
                    set: { InlyAdaptiveRedPrefs.isEnabled = $0; InlyAdaptiveRed.shared?.sample(reason: "settings") }
                ))
                .tint(HubTheme.mark)
            } footer: {
                Text("When this iPhone's screen is dim and it's after sunset, Inly slightly brightens its reds so they stay visible. It uses the screen brightness and the time, never the camera. The change is small and fades in slowly.")
            }
            #endif
            Section {
                LabeledContent("Inly SI", value: companionBackend.label)
                    .foregroundStyle(HubTheme.muted)
                if case .unavailable(let reason) = companionReadiness {
                    Text(reason.settingsLine)
                        .font(.inly(14))
                        .foregroundStyle(HubTheme.muted)
                }
                Button("What I remember") { onMemories() }
                Button("Future Self") { onFutureSelf() }
                InlyMapsToggle()
                destLink("Places and travel", .places)
                destLink("For you", .forYou)
                destLink("Voice", .voice)
            } header: {
                Text("Inly SI")
            } footer: {
                Text("Made by Inly")
                    .font(.inly(12, weight: .medium))
                    .tracking(0.24)
                    .foregroundStyle(Color.white.opacity(0.36))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 36)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(HubTheme.bg)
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
                Button("What Inly SI remembers") { onNotes() }
                Button("What I remember") { onMemories() }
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
                destLink("What Inly SI has learned", .lessons)
                destLink("Access log", .accessLog)
                destLink("What left your phone", .whatLeft)
                destLink("Diagnostics", .diagnostics)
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
                destLink("Privacy Policy", .policy)
            }

            Section("Danger zone") {
                Button("Clear chat", role: .destructive) { confirmClearChat = true }
                    .foregroundStyle(HubTheme.mark)
                if cleared {
                    Text("Saved to History")
                        .font(.inly(13))
                        .foregroundStyle(HubTheme.muted)
                }
                Button("Clear learning notes", role: .destructive) { confirmClearNotes = true }
                    .foregroundStyle(HubTheme.mark)
                Button("Delete all my data", role: .destructive) { confirmDeleteAll = true }
                    .foregroundStyle(HubTheme.mark)
                if deletedAll {
                    Text("Deleted")
                        .font(.inly(13))
                        .foregroundStyle(HubTheme.muted)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(HubTheme.bg)
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.large)
        .navigationBarBackButtonHidden(false)
    }

    private var storagePage: some View {
        Form {
            Section {
                LabeledContent("Storage", value: storage.map { HubStorage.display($0.total) } ?? "Measuring…")
                LabeledContent("App", value: storage.map { HubStorage.display($0.app) } ?? "—")
                LabeledContent("Journal & chats", value: storage.map { HubStorage.display($0.data) } ?? "—")
                LabeledContent("Cache", value: storage.map { HubStorage.display($0.cache) } ?? "—")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(HubTheme.bg)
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
