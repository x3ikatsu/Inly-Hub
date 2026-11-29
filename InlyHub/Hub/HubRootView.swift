import SwiftData
import SwiftUI

struct HubRootView: View {
    /// Face ID or the device passcode. Calm stays pending until this is true.
    var unlocked = false
    @State private var model = HubModel()
    @State private var chat = ChatPresenter()
    @State private var companion = CompanionSession()
    @State private var lastOffset: CGFloat = 0
    @State private var pull = HomePull()
    @State private var dailyKind: DailyKind?
    @State private var logoEntering = false
    @State private var shieldCovered = false
    /// GB-27: public app only. Admin always shows the chat view as before.
    @State private var companionReady = false
    private var companionShown: Bool {
        #if INLY_ADMIN
        true
        #else
        companionReady || chat.progress > 0.001 || chat.isShown
        #endif
    }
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
                // nav-bugs: the bar stays under the chat while it slides (it is only hidden once the chat fully covers the
                // hub), so the swipe back from Inly SI reveals it in place instead of showing no bar.
                InlyTabShell(model: model, hideBar: p > 0.98) {
                NavigationStack {
                    Group {
                        if model.tab == .her {
                            herPage
                        } else {
                            ScrollViewReader { proxy in
                            ScrollView {
                                pane
                                    .padding(.top, model.tab == .luv ? 52 : 8)   // LUV: room for its title (no system nav bar now)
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
                    // nav-bugs (Spot the Bugs, video 1): LUV's system navigation bar drew a gray strip that was cut off
                    // as it hid during the switch to Home. No tab shows the system bar now; LUV's title is drawn
                    // in place (17 pt semibold, centre 69.5 pt from the top, the pushed-screen title line).
                    .toolbar(.hidden, for: .navigationBar)
                    .overlay(alignment: .top) {
                        if model.tab == .luv {
                            Text(title)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(HubTheme.fg)
                                .frame(height: 44)
                                .offset(y: 69.5 - 22)
                                .ignoresSafeArea()
                                .allowsHitTesting(false)
                                .accessibilityAddTraits(.isHeader)
                        }
                    }
                    .toolbar(.hidden, for: .bottomBar)
                }
                }
                // nav-bugs (Spot the Bugs, video 3): the hub used to shrink 4% and slide 30% left under the chat, so
                // the swipe back showed a squished tab bar and a feed clipped at the left edge ("9 NOV 26"). The
                // hub now stays put and only dims under the chat.
                .overlay {
                    Color.black
                        .opacity(0.25 * p)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
                .allowsHitTesting(p < 0.02)
                // Covered by the chat: hidden from VoiceOver too, so it doesn't read the cards underneath.
                .accessibilityHidden(p > 0.5)

                // GB-27 launch: the chat is off screen at launch, so the public app builds it a moment after the first
                // frame (or the instant it is needed) instead of laying it out inside the first SwiftUI commit.
                if companionShown {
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
                    // Chat bleed fix (271056): this frame is the hub's safe-area rect (GeometryReader above does not ignore
                    // the safe area, and it shrinks when the keyboard opens). A plain .clipped() cut the chat's own
                    // edge-to-edge black at that rect, so the home-indicator strip, the area behind the translucent
                    // keyboard and the + tray showed the Home feed underneath. The chat now carries its own black through
                    // every safe area (bottom, keyboard, top), and the clip keeps the horizontal edge but runs past the
                    // safe areas vertically. Layout is unchanged, so the floating bar spacing and the swipe stay the same.
                    .background(Color.black.ignoresSafeArea())
                    .offset(x: chat.shift * size.width, y: chat.drop * size.height)
                    .scaleEffect(1 - 0.08 * chat.drop, anchor: .top)
                    .shadow(color: .black.opacity(0.6 * p), radius: 24, x: -8)
                    .opacity(p > 0.001 ? 1 : 0)
                    .allowsHitTesting(p > 0.5)
                    .gesture(closePan(size: size))
                    .clipShape(ChatEdgeClip())
                }

                // pub-profile-popover: the floating profile card over a dimmed Home.
                if model.profileMenu, model.tab == .home, p < 0.02 {
                    ProfilePopoverOverlay(model: model, onMemories: { companion.memoriesShown = true })
                        .zIndex(20)
                }
                if model.holdMenu != nil, p < 0.02 {
                    TabHoldMenuOverlay(model: model)
                        .zIndex(21)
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
        .modifier(InlyAdminOverlay(visible: model.showLogo && chat.progress < 0.02 && !AdminSearchTab.shared.isOpen))
        // Search lives in the bottom bar. This only installs the double-space hook.
        .modifier(AdminSearchHost())
        // Devices act as one (pub-sync-nearby, pub-sync-web): which device you're on, follow, chats, Bloodbook.
        .modifier(InlySyncBridge(model: model, chat: chat, companion: companion, chipVisible: model.showLogo && chat.progress < 0.02 && !AdminSearchTab.shared.isOpen))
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
        .overlay(alignment: .topTrailing) {
            // Zoey is Inly SI. The swipe at the feed is easy to miss and does nothing until the
            // model is ready, so this is the visible entry. It stays up on every tab.
            #if !INLY_ADMIN
            if chat.progress < 0.02, model.sheet == nil, !model.profileMenu {
                Button(action: openZoey) {
                    Label("Zoey", systemImage: "message")
                }
                .buttonStyle(.bordered)
                .tint(.white)
                .padding(.top, 10)
                .padding(.trailing, 16)
                .accessibilityHint("Opens Inly SI")
                .accessibilityIdentifier("zoey.open")
            }
            #endif
        }
        #if !INLY_ADMIN
        // GB-49 (c): soft gradient + blur ramp behind Inly sheets instead of the flat black dim.
        .overlay { InlySheetBackdropView(shown: InlySheetBackdrop.shared.shown) }
        #endif
        // The custom CapsuleDock is replaced by the system tab bar + bottom accessory (InlyTabShell).
        .onReceive(NotificationCenter.default.publisher(for: HubLaunch.didEnter)) { _ in
            beginLogoEnter()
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
        #if !INLY_ADMIN
        .task {
            // After the first frame has been drawn and the feed is on screen.
            try? await Task.sleep(for: .milliseconds(1500))
            companionReady = true
            LaunchClock.mark("chat view built (deferred)")
        }
        #endif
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
                // No PR 13 reply path on this branch. A model that is not ready still closes the chat.
                if !companion.isReady, chat.isShown || chat.progress > 0 {
                    chat.close()
                }
                #if !INLY_ADMIN
                openCalmIfRequested()
                #endif
            }
        }
        .onChange(of: unlocked) { _, isOpen in
            #if !INLY_ADMIN
            if isOpen { openCalmIfRequested() }
            #endif
        }
        .onOpenURL { url in
            #if !INLY_ADMIN
            openCalm(from: url)
            #endif
        }
        .onReceive(NotificationCenter.default.publisher(for: .inlyStartCalmSession)) { _ in
            #if !INLY_ADMIN
            openCalmIfRequested()
            #endif
        }
        .onChange(of: CalmSession.shared.isActive) { _, active in
            // The cover is hidden while locked. If the session ends then, drop the flags
            // so Face ID does not start a second session or log it twice.
            if !active {
                companion.showBreathing = false
                companion.showWindDown = false
            }
        }
        .fullScreenCover(isPresented: gated(companion.showBreathing) { companion.showBreathing = $0 }) {
            CalmBreathingView { companion.showBreathing = false }
        }
        .fullScreenCover(isPresented: gated(companion.showWindDown) { companion.showWindDown = $0 }) {
            WindDownView { companion.showWindDown = false }
        }
        .sheet(item: gatedItem(model.tab == .home ? model.sheet : nil) { newValue in
            if newValue == nil, model.sheet != nil { model.dismissPane() }
        }) { sheet in
            homeSheet(sheet)
                .hubSheetChrome()
        }
        .sheet(item: gatedItem(dailyKind) { dailyKind = $0 }) { kind in
            DailyHubView(initial: kind, onClose: { dailyKind = nil })
                .hubSheetChrome()
        }
        .sheet(isPresented: gated(companion.notesShown) { companion.notesShown = $0 }) {
            NotesView { companion.notesShown = false }
                .hubSheetChrome()
        }
        .sheet(isPresented: gated(companion.memoriesShown) { companion.memoriesShown = $0 }) {
            MemoryNotesView { companion.memoriesShown = false }
                .hubSheetChrome()
        }
        .sheet(isPresented: gated(companion.futureSelfShown) { companion.futureSelfShown = $0 }) {
            FutureSelfView(
                onClose: { companion.futureSelfShown = false },
                onWindDown: { companion.openWindDown() }
            )
            .hubSheetChrome()
        }
        .sheet(isPresented: gated(companion.sessionsShown) { companion.sessionsShown = $0 }) {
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
            // Play the home-mark enter once. HubLaunch.didEnter can also arrive if this view
            // is already mounted; beginLogoEnter ignores the second call.
            beginLogoEnter()
            #if !INLY_ADMIN
            openCalmIfRequested()
            #endif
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
                titleTopExtra: 0
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .opacity(model.herSplit == .bb ? 1 : 0)
            .allowsHitTesting(model.herSplit == .bb)
            .accessibilityHidden(model.herSplit != .bb)

            if model.herSplit == .rr {
                ScrollView {
                    SplitView(pick: .rr)
                        .padding(.top, 8)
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

            // nav-hold-menus: the BB / RR switch that sat here moved into holding H3r (TabHoldMenu.swift).
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // nav-bugs (Ry's tab-switch video): Bloodbook's Metal sky needs a frame or two to draw, so switching to H3r
        // flashed pure black. A still wash in Inly's #690008 sits behind it and matches the sky's first light.
        .background {
            if model.herSplit == .bb {
                LinearGradient(colors: [InlyCrimson.brand.opacity(0.55), InlyCrimson.brand.opacity(0.28), HubTheme.bg],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            } else {
                HubTheme.bg.ignoresSafeArea()
            }
        }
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
        #if !INLY_ADMIN && DEBUG
        // GB-35: public screenshot hook. `-inlySend "<text>"` (or `-inlySIDemoSend`) opens the chat and sends
        // one message through the companion, like the Admin hook below. It never existed in the public build.
        if let text = d.string(forKey: "inlySend") ?? d.string(forKey: "inlySIDemoSend"), !text.isEmpty {
            chat.open()
            companion.send(text, in: context)
        }
        #endif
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
            // nav-bugs screenshot hook: `-inlyChatShift 0.5` freezes the chat half way through the swipe back.
            if d.object(forKey: "inlyChatShift") != nil {
                let shift = CGFloat(d.double(forKey: "inlyChatShift"))
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { chat.shift = shift }
            }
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
        case "settings", "storage", "music", "foryou", "voice", "whatleft", "network", "settingsMemories", "settingsFutureSelf":
            model.showSettings()
        #if !INLY_ADMIN
        case "privacy", "privacyMore", "policy":   // 271074 calm-pass screenshot hooks
            model.showSettings()
        case "luvroom":   // 271074: LUV with a room picked (-inlyLuvPick a|b|c)
            model.select(.luv)
            let pick = LuvPick(rawValue: d.string(forKey: "inlyLuvPick") ?? "a") ?? .a
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { model.select(.luv); model.pickLuv(pick) }
        #endif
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
        case "holdLUV":   // nav-hold-menus screenshot hook (the custom bar's LUV frame on a 402 pt iPhone)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { model.openHoldMenu(.luv, anchor: CGRect(x: 120, y: 798, width: 54, height: 48)) }
        case "holdHome":
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { model.openHoldMenu(.home, anchor: CGRect(x: 174, y: 798, width: 54, height: 48)) }
        case "holdH3r":
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { model.openHoldMenu(.her, anchor: CGRect(x: 228, y: 798, width: 54, height: 48)) }
        case "profilemenu":
            // Screenshot and UI-test hook: Home with the profile card open.
            model.select(.home)
            model.toggleProfileMenu()
        case "luv":
            model.select(.luv)
            // Screenshot hook: the launch-time tab restore can land after this; select again once it has settled.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { model.select(.luv) }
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
            #if INLY_ADMIN
            ProfileView(username: IntroMemory.savedName, handle: IntroMemory.bio, onClose: { model.dismissPane() })
            #else
            // "What Inly SI remembers" reads MemoryNote and CompanionNote on this iPhone (InlyMemoryView).
            ProfileView(
                username: IntroMemory.savedName,
                handle: IntroMemory.bio,
                onNotes: { companion.memoriesShown = true },
                onClose: { model.dismissPane() }
            )
            #endif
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
                onClose: { model.dismissPane() },
                onProfile: { model.showProfile() },
                onWindDown: { companion.openWindDown() }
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

    /// One enter animation. didEnter and the hub task both used to start the 2.4 s logo.
    func beginLogoEnter() {
        guard !logoEntering else { return }
        logoEntering = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
            logoEntering = false
        }
    }

    /// Visible Zoey control. If the model is not ready, the next foreground still closes the chat.
    func openZoey() {
        chat.open()
    }

    #if !INLY_ADMIN
    func openCalm(from url: URL) {
        guard InlyShield.deepLinkOK(url), CalmLaunchBridge.isBareCalmURL(url) else { return }
        CalmLaunchBridge.markPending()
        openCalmIfRequested()
    }

    /// Opens Calm only after Face ID. A request that arrives while locked stays pending.
    func openCalmIfRequested() {
        DeviceLock.current?.relockIfBackgroundExpired()
        guard surfaceAllowed else { return }
        guard CalmLaunchBridge.consume() else { return }
        companion.beginBreathing()
    }
    #endif

    /// True while protected screens may show. A long background stay counts as locked
    /// before SwiftUI has delivered `.active`.
    var surfaceAllowed: Bool {
        DeviceLock.current?.protectsSurfaces ?? unlocked
    }

    /// Presents only while unlocked. A relock hides the cover without clearing it, so Face ID brings it back.
    func gated(_ shown: Bool, set: @escaping (Bool) -> Void) -> Binding<Bool> {
        Binding(
            get: { surfaceAllowed && shown },
            set: { presented in
                if !presented, surfaceAllowed { set(false) }
            }
        )
    }

    func gatedItem<Item: Identifiable>(_ value: Item?, set: @escaping (Item?) -> Void) -> Binding<Item?> {
        Binding(
            get: { surfaceAllowed ? value : nil },
            set: { newValue in
                if surfaceAllowed { set(newValue) }
            }
        )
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
            #if INLY_ADMIN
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
            #else
            // Solid cover so the screen underneath does not show through, with the existing app logo.
            Color.black
            VStack(spacing: 16) {
                InlyAppLogo()
                    .frame(width: 72, height: 72)
                Image(systemName: "lock.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                Text("Inly")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
            }
            #endif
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
        if showMark {
            HomeMarkView(
                flat: pull.flat,
                lift: pull.lift,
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

    private var showMark: Bool {
        guard model.showLogo || logoEntering || pull.active else { return false }
        #if INLY_ADMIN
        return !AdminSearchTab.shared.isOpen
        #else
        return true
        #endif
    }
}

/// Reads the refresh date in its own body, so a refresh re-renders the feed, not all of HubRootView.
private struct PullDated<Content: View>: View {
    var pull: HomePull
    @ViewBuilder var content: (Date) -> Content
    var body: some View { content(pull.refreshedAt) }
}

/// The chat's clip: its own width (as .clipped() did), but tall enough to cover the safe areas and the keyboard above
/// and below its layout frame, so nothing from the hub shows under the chat (271056).
nonisolated private struct ChatEdgeClip: Shape {
    func path(in rect: CGRect) -> Path {
        Path(rect.insetBy(dx: 0, dy: -max(rect.height, 1200)))
    }
}
