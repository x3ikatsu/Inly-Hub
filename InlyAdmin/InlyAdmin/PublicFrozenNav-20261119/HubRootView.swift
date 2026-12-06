import SwiftData
import SwiftUI

struct HubRootView: View {
    @State private var model = HubModel()
    @State private var chat = ChatPresenter()
    @State private var companion = CompanionSession()
    @State private var lastOffset: CGFloat = 0
    @State private var pull = HomePull()
    @State private var dailyKind: DailyKind?
    @State private var logoEntering = false
    @State private var shieldCovered = false
    @State private var workFocus = WorkFocusStore.shared
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let p = chat.progress
            ZStack {
                // System TabView: iOS draws the real Liquid Glass tab bar (InlyNativeTabs.swift).
                InlyTabShell(model: model, hideBar: p > 0.02) {
                NavigationStack {
                    Group {
                        if model.tab == .her {
                            herPage
                        } else {
                            ScrollViewReader { proxy in
                            ScrollView {
                                pane
                                    .padding(.top, 8)
                                    .padding(.bottom, 24)
                                    .frame(maxWidth: .infinity)
                            }
                            .scrollIndicators(.hidden)
                            .safeAreaInset(edge: .bottom, spacing: 0) {
                                Color.clear.frame(height: HubTheme.dockClearance)
                            }
                            .background(HubTheme.bg)
                            .background(PaceAnchor().allowsHitTesting(false))
                            .onScrollGeometryChange(for: CGFloat.self) { geo in
                                geo.contentOffset.y
                            } action: { _, new in
                                let delta = new - lastOffset
                                lastOffset = new
                                model.handleScroll(offset: new, delta: delta)
                            }
                            // Pull-to-refresh rides the native rubber band: overscroll past the top
                            // drives the home mark (HomePull.swift), release past the threshold refreshes.
                            .onScrollGeometryChange(for: CGFloat.self) { geo in
                                -(geo.contentOffset.y + geo.contentInsets.top)
                            } action: { _, over in
                                pull.track(overscroll: over, enabled: model.tab == .home && model.sheet == nil && !model.menu && chat.progress < 0.02)
                                if over > 0, model.tab == .home { model.setLogoHidden(false) }
                            }
                            .onScrollPhaseChange { _, phase in
                                pull.phase(interacting: phase == .interacting)
                            }
                            // The close-overlay tap must not sit on the scroll
                            // view while overlays are closed — a always-on
                            // TapGesture delays or swallows button taps on
                            // every hub screen (Settings rows, About, etc.).
                            .simultaneousGesture(
                                TapGesture().onEnded { model.closeOverlays() },
                                including: (model.luvSplit != nil || model.menu) ? .gesture : .none
                            )
                            .gesture(
                                InlyPan(
                                    isEnabled: model.canSwipeToChat && companion.isReady,
                                    shouldBegin: { v, _ in v.x < 0 && abs(v.x) > abs(v.y) * 1.2 },
                                    onChange: { t in chat.dragOpen(t.x, width: size.width) },
                                    onEnd: { _, v in chat.endOpen(velocity: v.x, width: size.width) }
                                )
                            )
                            .onChange(of: model.sheet) { _, sheet in
                                #if DEBUG
                                if sheet == .settings, UserDefaults.standard.string(forKey: "inlyOpen") == "storage" {
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                                        withAnimation(HubTheme.ease) {
                                            proxy.scrollTo("storage", anchor: .bottom)
                                        }
                                    }
                                }
                                #endif
                            }
                            }
                        }
                    }
                    .background(HubTheme.bg)
                    .navigationTitle(model.tab == .home ? "" : title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar((model.tab == .home || model.tab == .her) ? .hidden : .automatic, for: .navigationBar)
                    .toolbar(.hidden, for: .bottomBar)
                }
                }
                .scaleEffect(1 - 0.04 * p, anchor: UnitPoint(x: 0.5, y: 0.8))
                .offset(x: -0.3 * size.width * p)
                .overlay {
                    Color.black
                        .opacity(0.25 * p)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
                .allowsHitTesting(p < 0.02)
                // Covered by the chat: hidden from VoiceOver too, so it doesn't read the cards underneath.
                .accessibilityHidden(p > 0.5)

                CompanionView(session: companion, chat: chat, active: chat.isShown, onOpenBloodbook: {
                    chat.closeDown()
                    model.openBloodbook()
                }, onConnectHealth: {
                    chat.closeDown()
                    model.showSettings()
                }, onOpenSettings: {
                    chat.closeDown()
                    model.showSettings()
                }, onClose: {
                    chat.closeDown()
                })
                .frame(width: size.width, height: size.height)
                .offset(x: chat.shift * size.width, y: chat.drop * size.height)
                .scaleEffect(1 - 0.08 * chat.drop, anchor: .top)
                .shadow(color: .black.opacity(0.6 * p), radius: 24, x: -8)
                .opacity(p > 0.001 ? 1 : 0)
                .allowsHitTesting(p > 0.5)
                .gesture(closePan(size: size))
                .clipped()

                // pub-profile-popover: the floating profile card over a dimmed Home.
                if model.profileMenu, model.tab == .home, p < 0.02 {
                    ProfilePopoverOverlay(model: model, onMemories: { companion.memoriesShown = true })
                        .zIndex(20)
                }
            }
        }
        .background(HubTheme.bg.ignoresSafeArea())
        .overlay {
            if model.menu || model.luvSplit != nil {
                Color.black.opacity(model.menu ? 0.38 : 0.01)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { model.closeOverlays() }
                    .accessibilityLabel("Dismiss")
                    .accessibilityAddTraits(.isButton)
            }
        }
        #if INLY_ADMIN
        // Inly Admin only (Ry's private build): the SI · Admin chip on the home feed. Compiled out of the public app.
        .modifier(InlyAdminOverlay(visible: model.showLogo && chat.progress < 0.02))
        // Find on this screen (pub-screen-search). Magnifier, find bar, and the space-bar hook.
        .modifier(ScreenSearchHost())
        // Devices act as one (pub-sync-nearby, pub-sync-web): which device you're on, follow, chats, Bloodbook.
        .modifier(InlySyncBridge(model: model, chat: chat, companion: companion, chipVisible: model.showLogo && chat.progress < 0.02))
        // Focus on me time (pub-inlysi-focus-on-me). Mini bar, intro, wrap-up.
        .modifier(FocusOnMeHost())
        // Brighter reds in the dark (pub-inlysi-adaptive-red). Color only; never layout.
        .modifier(InlyAdaptiveRedHost())
        // Live connection pill (pub-network-ledger). Tapping opens What left your phone.
        .modifier(NetworkLivePillHost())
        .onReceive(NotificationCenter.default.publisher(for: .inlyOpenNetworkLedger)) { _ in
            NetworkLedgerRoute.pending = true
            model.showSettings()
        }
        .onReceive(NotificationCenter.default.publisher(for: .inlyFocusOnMeNextStep)) { note in
            guard let step = note.object as? FocusOnMeNextStep else { return }
            switch step {
            case .bloodbook:
                model.openBloodbook()
            case .memories:
                companion.memoriesShown = true
            case .journal:
                model.showProfile()
            case .calm:
                model.select(.luv)
                companion.beginBreathing()
            case .none:
                break
            }
        }
        #endif
        // Weekly Bloodbook check-in (pub-weekly-bloodbook-checkin). Monday only, Live Activity + short sheet.
        .modifier(WeeklyCheckInHost(model: model))
        // Work Focus (pub-work-focus). Holds the Monday Live Activity; After hours on H3r.
        .modifier(WorkFocusHost())
        .overlay(alignment: .top) {
            // Its own view, so the pull's per-frame values (flat, live, pulse) re-render only the logo,
            // not HubRootView and the chat behind it (Ry t839u: no hitches during the refresh).
            HomeLogoOverlay(model: model, chat: chat, pull: pull, logoEntering: logoEntering)
        }
        // The custom CapsuleDock is replaced by the system tab bar + bottom accessory (InlyTabShell).
        .onReceive(NotificationCenter.default.publisher(for: HubLaunch.didEnter)) { _ in
            logoEntering = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                logoEntering = false
            }
        }
        .animation(HubTheme.snappy, value: model.tab)
        .animation(HubTheme.stateIn, value: model.herSplit)
        .animation(HubTheme.spring, value: model.menu)
        .animation(HubTheme.snappy, value: model.figure)
        .overlay {
            if let figure = model.figure {
                FigureLightbox(id: figure) { model.figure = nil }
            }
        }
        .overlay {
            if shieldCovered {
                InlyPrivacyShieldCover()
            }
        }
        .onAppear { publishSiriScreen(); applySceneMoment(scenePhase, locked: false) }
        .onChange(of: model.tab) { _, _ in publishSiriScreen() }
        .onChange(of: model.sheet) { _, _ in publishSiriScreen() }
        .onChange(of: chat.isShown) { _, _ in publishSiriScreen() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            applySceneMoment(.inactive, locked: true)
        }
        .onChange(of: chat.isShown) { _, shown in
            model.chatOpen = shown
            if shown {
                model.badge = false
                companion.refresh(in: context)
            } else {
                chat.resetHistory()
                companion.learnNow()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            applySceneMoment(phase, locked: false)
            if phase == .background { companion.learnNow() }
            if phase == .active {
                companion.refreshReadiness()
                #if DEBUG
                // Screenshot hook: keep the chat open when we asked to show it, even if the model is off.
                if UserDefaults.standard.string(forKey: "inlyOpen") == "chat" {
                    return
                }
                #endif
                if !companion.isReady, chat.isShown || chat.progress > 0 {
                    chat.close()
                }
            }
        }
        .fullScreenCover(isPresented: $companion.showBreathing) {
            CalmBreathingView { companion.showBreathing = false }
        }
        .fullScreenCover(isPresented: $companion.showWindDown) {
            WindDownView { companion.showWindDown = false }
        }
        .sheet(item: Binding(
            get: { model.tab == .home ? model.sheet : nil },
            set: { if $0 == nil, model.sheet != nil { model.dismissPane() } }
        )) { sheet in
            homeSheet(sheet)
                .hubSheetChrome()
        }
        .sheet(item: $dailyKind) { kind in
            DailyHubView(initial: kind, onClose: { dailyKind = nil })
                .hubSheetChrome()
        }
        .sheet(isPresented: $companion.notesShown) {
            NotesView { companion.notesShown = false }
                .hubSheetChrome()
        }
        .sheet(isPresented: $companion.memoriesShown) {
            MemoryNotesView { companion.memoriesShown = false }
                .hubSheetChrome()
        }
        .sheet(isPresented: $companion.futureSelfShown) {
            FutureSelfView(
                onClose: { companion.futureSelfShown = false },
                onWindDown: { companion.openWindDown() }
            )
            .hubSheetChrome()
        }
        .sheet(isPresented: $companion.sessionsShown) {
            InlySessionsView(onClose: { companion.sessionsShown = false })
                .hubSheetChrome()
        }
        .task {
            companion.onReply = { [model] in model.inlyReplied() }
            companion.tools.onOpenBloodbook = { [model, chat] in
                chat.closeDown()
                model.openBloodbook()
            }
            companion.tools.onConnectHealth = { [model, chat] in
                chat.closeDown()
                model.showSettings()
            }
            NetworkLedgerRoute.healStoredValue()
            LaunchClock.mark("hub appear")
            // Play the home-mark enter that used to be triggered by HubLaunch.didEnter,
            // which could fire before this view is mounted.
            logoEntering = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                logoEntering = false
            }
            // Let the first hub frame paint before SwiftData / companion work.
            await Task.yield()
            companion.bootstrap(in: context)
            companion.refreshReadiness()
            #if DEBUG
            await debugLaunch()
            #endif
        }
    }

    /// Swipe right anywhere, or down from the header, to close.
    private func closePan(size: CGSize) -> InlyPan {
        InlyPan(
            isEnabled: chat.isShown && !chat.historyShown,
            shouldBegin: { v, location in
                guard chat.history > 0.99 else { return false }
                // Leave the left edge to NavigationStack's interactive pop
                // while a companion profile (or other pushed screen) is up.
                if companion.suppressesEdgeClose { return false }
                if v.x > 0, v.x > abs(v.y) * 1.2 {
                    chat.beginClose(.x)
                    return true
                }
                if v.y > 0, v.y > abs(v.x) * 1.2, location.y < 120 {
                    chat.beginClose(.y)
                    return true
                }
                return false
            },
            onChange: { t in chat.dragClose(t, size: size) },
            onEnd: { _, v in chat.endClose(v, size: size) }
        )
    }

    private var title: String {
        switch model.tab {
        case .home:
            // Web uses an in-pane FeedDate, not a navigation title.
            return ""
        case .luv:
            return "LUV"
        case .her:
            return ""
        }
    }

    private func openForYou(_ card: ForYouCard) {
        switch card.action {
        case .calendar(_, let start):
            let url = URL(string: "calshow:\(Int(start.timeIntervalSinceReferenceDate))")
            if let url { UIApplication.shared.open(url) }
        case .reminder:
            if let url = URL(string: "x-apple-reminderkit://") { UIApplication.shared.open(url) }
        case .openChat(let id):
            if let session = InlyStore.session(id, in: context) {
                companion.resume(session)
            }
            chat.open()
        case .openCompanion:
            chat.open()
        }
    }

    /// H3r: Bloodbook and RR stay in the tree so switching keeps each side's state.
    /// The compact BB / RR switch sits at the top; the system tab bar stays LUV / Home / H3r.
    @ViewBuilder
    private var herPage: some View {
        if workFocus.isActive {
            WorkFocusAfterHoursView(onTalk: { chat.open() })
        } else {
        ZStack(alignment: .top) {
            BloodbookView(
                onClose: { model.closeOverlays() },
                isActive: model.herSplit == .bb,
                titleTopExtra: 52
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .opacity(model.herSplit == .bb ? 1 : 0)
            .allowsHitTesting(model.herSplit == .bb)
            .accessibilityHidden(model.herSplit != .bb)

            if model.herSplit == .rr {
                ScrollView {
                    SplitView(pick: .rr)
                        .padding(.top, 56)
                        .padding(.bottom, 24)
                        .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Color.clear.frame(height: HubTheme.dockClearance)
                }
                .background(HubTheme.bg)
                .transition(.opacity)
            }

            HerWingSwitch(pick: model.herSplit) { model.pickHer($0) }
                .padding(.top, 8)
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(HubTheme.bg)
        .animation(HubTheme.stateIn, value: model.herSplit)
        }
    }

    @ViewBuilder
    private var pane: some View {
        switch model.tab {
        case .home:
            // About, Profile and Settings are real sheets (homeSheet below), not panes inside
            // this ScrollView: their Form/NavigationStack collapsed to zero height in here.
            PullDated(pull: pull) { date in
                HomeFeed(date: date, onOpen: { model.figure = $0 }, onOpenDaily: { dailyKind = $0 }, onForYou: openForYou)
            }
        case .luv:
            if let split = model.luvSplit {
                LuvSlotView(kind: split)
            } else {
                LuvView()
            }
        case .her:
            // H3r content is drawn in herPage (Bloodbook, RR, and the top BB/RR switch).
            HerView()
        }
    }

    /// `-inlyOpen storage` (DEBUG only; release builds never read launch flags).
    private static var debugOpensStorage: Bool {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "inlyOpen") == "storage"
        #else
        return false
        #endif
    }

    #if DEBUG
    /// Simulator hooks: `-inlyOpen chat|settings|storage|about|bb|rr|menu|luv|her|home|memories|futureself|bbcheckin|weeklycheckin|workfocus`, `-inlySkipLaunch YES`, `-inlyWorkFocus YES`, `-inlyDockDemo YES`, `-inlyWeeklyCheckInNow YES`.
    /// Card hooks: `-inlyShowCrisis YES`, `-inlyShowBBOffer YES`, `-inlyShowHealthWait YES`, `-inlyShowMindConfirm YES`.
    /// Feature hooks: `-inlyShowWalk YES`, `-inlyShowRemember YES`, `-inlyShowStaleMemory YES`, `-inlyMorningFollowUp YES`, `-inlyShowWindDown YES`.
    /// RuleCompanion demo: `-inlyDemoRule YES` seeds a short conversation for screenshots.
    /// Calm session / Live Activity: `-inlyStartCalm YES` opens the breathing session.
    private func debugLaunch() async {
        let d = UserDefaults.standard
        if d.object(forKey: "inlyWorkFocus") != nil || d.string(forKey: "inlyOpen") == "workfocus" {
            workFocus.apply(active: d.string(forKey: "inlyOpen") == "workfocus" || d.bool(forKey: "inlyWorkFocus"), source: "debug")
        } else if workFocus.isActive, workFocus.source == "debug" {
            // A test launch with -inlyWorkFocus YES used to leave Work Focus on for every later
            // launch, so Bloodbook showed After hours. Debug-made state ends with the launch.
            workFocus.apply(active: false, source: "debug")
        }
        #if targetEnvironment(simulator)
        // Profile persistence test, test store only (never the real profile):
        // `-inlyProfileStore test -inlyResetTestProfile YES -inlySeedTestPhoto YES`.
        if d.string(forKey: "inlyProfileStore") == "test" {
            if d.bool(forKey: "inlyResetTestProfile") {
                IntroMemory.saveName("")
                IntroMemory.saveBio("")
                IntroMemory.clearPhoto()
            }
            if d.bool(forKey: "inlySeedTestPhoto") {
                let image = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 120)).image { ctx in
                    #if INLY_ADMIN
                    UIColor(red: 0.91, green: 0.35, blue: 0.35, alpha: 1).setFill()
                    #else
                    UIColor(InlyCrimson.brand).setFill()
                    #endif
                    ctx.fill(CGRect(x: 0, y: 0, width: 120, height: 120))
                }
                IntroMemory.savePhoto(image)
            }
            model.refreshProfile()
        }
        #endif
        companion.refreshReadiness()
        if d.bool(forKey: "inlyCleanChat") {
            companion.debugDeleteCurrent(in: context)
            companion.startNewChat()
        }
        if d.bool(forKey: "inlyDemoRule") {
            companion.debugSeedRuleConversation(in: context)
        }
        #if INLY_ADMIN && DEBUG
        // Inly Admin screenshot hook: `-inlySIDemoSend "<text>"` sends one message through the companion.
        if let text = d.string(forKey: "inlySIDemoSend"), !text.isEmpty {
            chat.open()
            companion.send(text, in: context)
        }
        #endif
        if d.bool(forKey: "inlyShowPoem") {
            companion.debugSeedPoemConversation(in: context)
        }
        if d.bool(forKey: "inlyMusicDemo") {
            // Simulator only: sample song info and a steady fake beat. No mic, no Apple Music.
            InlyMusic.shared.startDemo()
            if d.bool(forKey: "inlyMusicConfirm") { InlyMusic.shared.demoConfirm() }
            if d.bool(forKey: "inlyMusicOffer") { InlyMusic.shared.demoOffer() }
            if d.bool(forKey: "inlyMusicUndo") { InlyMusic.shared.demoUndo() }
        }
        if d.bool(forKey: "inlyMusicBB") { model.openBloodbook() }
        if d.bool(forKey: "inlyStartCalm") {
            companion.showBreathing = true
        }
        if d.bool(forKey: "inlyShowWindDown") {
            companion.debugSeedFutureSelf(in: context)
            companion.showWindDown = true
        }
        switch d.string(forKey: "inlyOpen") {
        case "chat", "companionProfile":
            // DEBUG: open even when Foundation Models is unavailable (RuleCompanion is ready on those devices).
            chat.open()
            if d.bool(forKey: "inlyShowCrisis") {
                companion.debugPresentCrisis(in: context)
            } else if d.bool(forKey: "inlyShowBBOffer") {
                companion.debugPresentBloodbookOffer()
            } else if d.bool(forKey: "inlyShowHealthWait") {
                companion.debugPresentHealthWait()
            } else if d.bool(forKey: "inlyShowMindConfirm") {
                companion.debugPresentMindConfirm()
            } else if d.bool(forKey: "inlyShowWalk") {
                companion.debugPresentWalk()
            } else if d.bool(forKey: "inlyShowRemember") {
                companion.debugPresentRemember()
            } else if d.bool(forKey: "inlyShowStaleMemory") {
                companion.debugPresentStaleMemory(in: context)
            } else if d.bool(forKey: "inlyMorningFollowUp") {
                companion.debugPresentMorningFollowUp(in: context)
            }
        case "settings", "storage", "music", "foryou", "voice", "whatleft", "network":
            model.showSettings()
        case "memories":
            companion.debugSeedMemories(in: context)
            companion.memoriesShown = true
        case "sessions":
            companion.sessionsShown = true
        case "futureself":
            companion.debugSeedFutureSelf(in: context)
            companion.futureSelfShown = true
        case "about":
            model.showAbout()
        case "profile":
            model.showProfile()
        case "bbcheckin", "weeklycheckin":
            model.openBloodbook()
            WeeklyCheckInStore.shared.present()
        case "bb":
            model.holdHer()
        case "rr":
            model.select(.her)
            model.pickHer(.rr)
        case "menu":
            model.holdHome()
        case "profilemenu":
            // Screenshot and UI-test hook: Home with the profile card open.
            model.select(.home)
            model.toggleProfileMenu()
        case "luv":
            model.select(.luv)
        case "her":
            model.select(.her)
        case "workfocus":
            workFocus.apply(active: true, source: "debug")
            model.select(.her)
        case "home":
            model.select(.home)
        default:
            break
        }
        if d.string(forKey: "inlyDockDemo") != nil {
            await playDockDemo()
        }
    }

    /// Plays tap, drag-scrub and scroll-minimize for a headless sim recording.
    private func playDockDemo() async {
        model.select(.home)
        try? await Task.sleep(for: .milliseconds(700))
        model.select(.luv)
        try? await Task.sleep(for: .milliseconds(700))
        model.select(.home)
        try? await Task.sleep(for: .milliseconds(550))
        model.select(.her)
        try? await Task.sleep(for: .milliseconds(700))
        model.select(.home)
        try? await Task.sleep(for: .milliseconds(500))
        // Viscous scrub across the dock, then snap onto H3r.
        let start: CGFloat = 52
        let end: CGFloat = 188
        model.debugScrubX = start
        try? await Task.sleep(for: .milliseconds(60))
        for step in 1...20 {
            model.debugScrubX = start + (end - start) * CGFloat(step) / 20
            try? await Task.sleep(for: .milliseconds(30))
        }
        try? await Task.sleep(for: .milliseconds(160))
        model.debugScrubX = nil
        try? await Task.sleep(for: .milliseconds(850))
        model.debugSetMini(true)
        try? await Task.sleep(for: .milliseconds(1100))
        model.expandDock()
        try? await Task.sleep(for: .milliseconds(600))
    }
    #endif
}

#Preview {
    HubRootView()
        .preferredColorScheme(.dark)
}


private extension HubRootView {
    @ViewBuilder
    func homeSheet(_ sheet: HubSheet) -> some View {
        switch sheet {
        case .about:
            NavigationStack {
                ScrollView { AboutView().padding(.top, 8).padding(.bottom, 32) }
                    .background(HubTheme.bg)
                    .navigationTitle("About")
                    .navigationBarTitleDisplayMode(.large)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button { model.dismissPane() } label: {
                                Label("Close", systemImage: "xmark").labelStyle(.iconOnly)
                            }
                        }
                    }
            }
            .preferredColorScheme(.dark)
        case .profile:
            ProfileView(username: IntroMemory.savedName, handle: IntroMemory.bio, onClose: { model.dismissPane() })
        case .settings:
            InlySettingsView(
                companionReadiness: companion.readiness,
                companionBackend: companion.backend,
                onClearChat: { companion.archiveCurrent() },
                onNotes: { companion.notesShown = true },
                onMemories: { companion.memoriesShown = true },
                onFutureSelf: { companion.futureSelfShown = true },
                onDeleteAll: { companion.wipeLocalData(in: context) },
                onRefreshAvailability: { companion.refreshReadiness() },
                startInStorage: Self.debugOpensStorage,
                startInWhatLeft: false, // read once in InlySettingsView.onAppear via NetworkLedgerRoute
                onClose: { model.dismissPane() }
            )
        }
    }

    func applySceneMoment(_ phase: ScenePhase, locked: Bool) {
        let moment: InlySceneMoment
        if locked {
            moment = .locked
        } else {
            switch phase {
            case .active: moment = .active
            case .background: moment = .background
            default: moment = .inactive
            }
        }
        shieldCovered = InlyPrivacyShieldPolicy.shouldCover(moment: moment)
        if InlyPrivacyShieldPolicy.shouldPauseGeneration(moment: moment) {
            companion.pauseGeneration()
        }
    }

    func publishSiriScreen() {
        if chat.isShown || chat.progress > 0.5 {
            InlySiriScreenBroker.current = .chat
            return
        }
        if model.sheet == .settings { InlySiriScreenBroker.current = .settings; return }
        if model.sheet == .about { InlySiriScreenBroker.current = .about; return }
        if model.sheet == .profile { InlySiriScreenBroker.current = .profile; return }
        if model.tab == .her, model.herSplit == .bb { InlySiriScreenBroker.current = .bloodbook; return }
        if model.tab == .her { InlySiriScreenBroker.current = .her; return }
        if model.tab == .luv { InlySiriScreenBroker.current = .luv; return }
        if model.tab == .home { InlySiriScreenBroker.current = .home; return }
        InlySiriScreenBroker.current = .home
    }
}

struct InlyPrivacyShieldCover: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            Color.black.opacity(0.55)
            VStack(spacing: 14) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.7))
                Text("Inly")
                    .font(.inly(15, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.55))
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(true)
        .accessibilityHidden(true)
    }
}

/// The Home logo and its pull-to-refresh animation, split out of HubRootView.body so that reading the pull's
/// per-frame state only invalidates this view.
private struct HomeLogoOverlay: View {
    var model: HubModel
    var chat: ChatPresenter
    var pull: HomePull
    var logoEntering: Bool

    var body: some View {
        if model.showLogo || logoEntering || pull.active {
            HomeMarkView(
                flat: pull.flat,
                live: pull.live,
                pulse: pull.pulse,
                hidden: (((model.logoHidden && !logoEntering) || chat.progress > 0.02) && !pull.active),
                entering: logoEntering && chat.progress <= 0.02 && !pull.active
            )
            .modifier(HomePullMark(pull: pull))
            // Tap the logo to refresh (Ry t838u). HomeMarkView itself takes no touches, so the target sits on top.
            .overlay {
                if model.tab == .home, !pull.active, !(model.logoHidden && !logoEntering), chat.progress <= 0.02 {
                    Color.clear
                        .frame(width: 88, height: 56)
                        .contentShape(Rectangle())
                        .onTapGesture { pull.tapRefresh() }
                        .accessibilityElement()
                        .accessibilityLabel("Refresh feed")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier("home-logo-refresh")
                }
            }
            // Same center line as Inly Admin's SI · Admin chip (InlyHeaderLayout).
            .padding(.top, InlyHeaderLayout.rowTop)
            .transition(.opacity)
        }
    }
}

/// Reads the refresh date in its own body, so a refresh re-renders the feed, not all of HubRootView.
private struct PullDated<Content: View>: View {
    var pull: HomePull
    @ViewBuilder var content: (Date) -> Content
    var body: some View { content(pull.refreshedAt) }
}
