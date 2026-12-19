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
    /// GB-27: public app only. Admin always shows the chat view as before.
    @State private var companionReady = false
    private var companionShown: Bool {
        #if INLY_ADMIN
        true
        #else
        // hub-si-header-fix: never built in public Hub while the old Inly SI chat is hidden (INLY_ZOEY_CHAT off).
        ChatPresenter.publicChatEnabled && (companionReady || chat.progress > 0.001 || chat.isShown)
        #endif
    }
    @State private var workFocus = WorkFocusStore.shared
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        withHubChrome(hubStack)
    }

    private var hubStack: some View {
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
                        } else if Self.usesFieldPage(tab: model.tab, room: model.luvSplit) {
                            fieldPage
                        } else {
                            homeLuvScroll(width: size.width)
                        }
                    }
                    .background(HubTheme.bg)
                    // nav-bugs (Spot the Bugs, video 1): LUV's system navigation bar drew a gray strip that was cut off
                    // as it hid during the switch to Home. No tab shows the system bar now; LUV's title is drawn
                    // in place (17 pt semibold, centre 69.5 pt from the top, the pushed-screen title line).
                    .toolbar(.hidden, for: .navigationBar)
                    .overlay(alignment: .top) {
                        if model.tab == .luv, Self.luvTitleShown(room: model.luvSplit) {
                            #if !INLY_ADMIN
                            // Ry, 1 Dec 2026: swap the grey "LUV" letters for LogoLUVv2, in the same spot and
                            // size as the H3r logo when Bloodbook plays (BBSIFeedView: CalmHouseMark size 34,
                            // glow 0.7, padding.top = safe-area inset + 4). This overlay already sits in the
                            // safe area, so 4 pt matches that offset. The mark is never redrawn.
                            CalmHouseMark(kind: .luv, size: 34, glow: 0.7)
                                .padding(.top, 4)
                                .frame(maxWidth: .infinity)
                                .allowsHitTesting(false)
                                .accessibilityElement()
                                .accessibilityLabel("LUV")
                                .accessibilityAddTraits(.isHeader)
                            #else
                            // hub-restore-nav-luv: the title sits in the 44 pt title line just under the top safe area
                            // (status bar / Dynamic Island) on every iPhone, instead of a fixed 69.5 pt from the
                            // screen edge that ignored the safe area. The content's 52 pt top padding clears it.
                            Text(title)
                                .font(.inly(17, weight: .semibold))
                                .foregroundStyle(HubTheme.fg)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                // Content scrolls under the title line, so it gets the page black behind it.
                                .background(HubTheme.bg.opacity(0.92).ignoresSafeArea(edges: .top))
                                .allowsHitTesting(false)
                                .accessibilityAddTraits(.isHeader)
                            #endif
                        }
                    }
                    // whole-hub: the Home profile dot is gone; Profile is a row in Home's hold menu in the nav.
                    #if !INLY_ADMIN
                    .overlay {
                        LuvSplashOverlay(model: model)
                    }
                    .overlay { feedLayer }
                    #endif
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

                // Admin: the floating profile card over a dimmed Home (opened by holding Home).
                // Public: the profile row lives only in the Inly logo hold bubble (TabHoldMenuOverlay).
                #if INLY_ADMIN
                if model.profileMenu, model.tab == .home, p < 0.02 {
                    ProfilePopoverOverlay(model: model, onMemories: { companion.memoriesShown = true })
                        .zIndex(20)
                }
                #endif
                if model.holdMenu != nil, p < 0.02 {
                    #if INLY_ADMIN
                    TabHoldMenuOverlay(model: model)
                        .zIndex(21)
                    #else
                    // Hub v6: Messages "+"-style panel from the held icon. Same items and routes (H3r unchanged).
                    if HubV6Switch.legacyNav {
                        TabHoldMenuOverlay(model: model)
                            .zIndex(21)
                    } else {
                        // Home and LUV hold menus are native context menus now; only H3r's hold menu is drawn here.
                        if HubNavV6.slot(model.holdMenu ?? .home) == .h3r {
                            HubV6HoldPanel(model: model)
                                .zIndex(21)
                        }
                    }
                    #endif
                }
            }
        }
        .background(HubTheme.bg.ignoresSafeArea())
        .overlay {
            // hub-restore-nav-luv: public LUV rooms have no tap-to-dismiss layer (it swallowed the first tap on the bar
            // and the page, and dropped the room to a blank page). Only the Home menu dims and dismisses.
            if dismissLayerShown {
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
    }


    @ViewBuilder
    private func homeLuvScroll(width: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                Color.clear.frame(height: 0).id("hub-tab-top")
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
                including: dismissLayerShown ? .gesture : .none
            )
            .gesture(
                InlyPan(
                    isEnabled: ChatPresenter.publicChatEnabled && model.canSwipeToChat && companion.isReady,
                    shouldBegin: { v, _ in v.x < 0 && abs(v.x) > abs(v.y) * 1.2 },
                    onChange: { t in chat.dragOpen(t.x, width: width) },
                    onEnd: { _, v in chat.endOpen(velocity: v.x, width: width) }
                )
            )
            .onChange(of: model.sheet) { _, sheet in
                #if DEBUG
                if sheet == .settings, UserDefaults.standard.string(forKey: InlySettingsKey.openRoute.rawValue) == "storage" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        withAnimation(HubTheme.ease) {
                            proxy.scrollTo("storage", anchor: .bottom)
                        }
                    }
                }
                #endif
            }
            .onChange(of: model.scrollToTopToken) { _, _ in
                proxy.scrollTo("hub-tab-top", anchor: .top)
            }
            #if DEBUG && !INLY_ADMIN
            .onChange(of: model.debugScrollMidToken) { _, _ in
                proxy.scrollTo("hub-tab-top", anchor: .bottom)
            }
            #endif
        }
    }

    /// Split out of `body` so the type checker can finish (HubRootView.swift was timing out
    /// after the public profile-menu and nav work landed).
    private func withHubChrome<V: View>(_ content: V) -> some View {
        content
        // Weekly Bloodbook check-in (pub-weekly-bloodbook-checkin). Monday only, Live Activity + short sheet.
        .modifier(WeeklyCheckInHost(model: model))
        // Work Focus (pub-work-focus). Holds the Monday Live Activity; After hours on H3r.
        .modifier(WorkFocusHost())
        .overlay(alignment: .top) {
            // Its own view, so the pull's per-frame values (flat, live, pulse) re-render only the logo,
            // not HubRootView and the chat behind it (Ry t839u: no hitches during the refresh).
            HomeLogoOverlay(model: model, chat: chat, pull: pull, logoEntering: logoEntering)
        }
        #if !INLY_ADMIN
        // GB-49 (c): soft gradient + blur ramp behind Inly sheets instead of the flat black dim.
        .overlay { InlySheetBackdropView(shown: InlySheetBackdrop.shared.shown) }
        #endif
        // The custom CapsuleDock is replaced by the system tab bar + bottom accessory (InlyTabShell).
        .onReceive(NotificationCenter.default.publisher(for: HubLaunch.didEnter)) { _ in
            logoEntering = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                logoEntering = false
            }
        }
        .animation(HubTheme.navSnappy, value: model.tab)
        .animation(HubTheme.navStateIn, value: model.herSplit)
        .animation(HubTheme.navSpring, value: model.menu)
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
        .onAppear {
            publishSiriScreen(); applySceneMoment(scenePhase, locked: false)
            InlyWrappedFiles.clearTemp()   // a rendered Wrapped picture never outlives its share
            if scenePhase == .active { InlyHouseTracker.shared.show(model.tab, herSplit: model.herSplit) }
        }
        .onChange(of: model.tab) { _, tab in
            if scenePhase == .active { InlyHouseTracker.shared.show(tab, herSplit: model.herSplit) }
        }
        .onChange(of: model.herSplit) { _, split in
            if scenePhase == .active { InlyHouseTracker.shared.show(model.tab, herSplit: split) }
        }
        #if !INLY_ADMIN
        .task {
            // After the first frame has been drawn and the feed is on screen.
            try? await Task.sleep(for: .milliseconds(1500))
            // The chat view's first build is about half a second of main-thread work. Start it only between
            // gestures (no touch and no scrolling for a moment), so it never lands mid-scroll as a hitch.
            // Swiping to the chat still builds it at once (companionShown also watches chat.progress).
            while !Task.isCancelled, !companionReady,
                  !FramePace.shared.untouched(for: 1.2) || Date.now.timeIntervalSince(model.lastScrollAt) < 1.2 {
                try? await Task.sleep(for: .milliseconds(200))
            }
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
            // Hub Wrapped: time in each house is counted only while the app is on screen. Local seconds, nothing else.
            if phase == .active { InlyHouseTracker.shared.show(model.tab, herSplit: model.herSplit) } else { InlyHouseTracker.shared.leave() }
            applySceneMoment(phase, locked: false)
            if phase == .background { companion.learnNow() }
            if phase == .active {
                companion.refreshReadiness()
                #if DEBUG
                // Screenshot hook: keep the chat open when we asked to show it, even if the model is off.
                if UserDefaults.standard.string(forKey: InlySettingsKey.openRoute.rawValue) == "chat" {
                    return
                }
                #endif
                if !companion.isReady, chat.isShown || chat.progress > 0 {
                    chat.close()
                }
            }
        }
        #if !INLY_ADMIN
        // Feed pill long press: "Ask Mind" and "Ask Zoey" open the conversation (Ry, 17 Dec 2026).
        .modifier(InlyFeedAskHost(session: companion))
        #endif
        .fullScreenCover(isPresented: $companion.showBreathing) {
            CalmBreathingView { companion.showBreathing = false }
        }
        .fullScreenCover(isPresented: $companion.showWindDown) {
            WindDownView { companion.showWindDown = false }
        }
        .sheet(item: Binding(
            get: { model.sheet },
            set: { if $0 == nil, model.sheet != nil { model.dismissPane() } }
        )) { sheet in
            homeSheet(sheet)
                .hubSheetChrome()
        }
        // Public profile sheet / in-screen button are off: profile only appears in the Inly hold bubble.
        .modifier(PublicProfileMenuHost(model: model, onMemories: { companion.memoriesShown = true }))
        // whole-hub: the 5 s undo toast for deletes (InlyUndo), above the page.
        .modifier(InlyUndoToastHost())
        // whole-hub: Home's hold menu "Memory" row.
        .onChange(of: model.memoriesToken) { _, _ in companion.memoriesShown = true }
        .onChange(of: model.sessionsToken) { _, _ in companion.sessionsShown = true }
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
            debugLaunch()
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

    #if !INLY_ADMIN
    /// Hub v6: the Feed pops up from the pill on Home (never open at launch). Today's For You and Daily cards.
    @ViewBuilder private var feedLayer: some View {
        if model.tab == .home, !HubV6Switch.legacyNav {
            HubV6FeedLayer(model: model) {
                HomeFeed(onOpen: { model.figure = $0 }, onOpenDaily: { dailyKind = $0 }, onForYou: openForYou,
                         onShareDaily: { shareDaily($0) })
            }
            #if DEBUG
            .onAppear {
                if UserDefaults.standard.string(forKey: "inlyFeedV6") == "share" {
                    HubV6FeedState.shared.detent = .full
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { shareDaily(.person) }
                }
            }
            #endif
        }
    }

    /// Share a Feed post (the same cards Word/Person of the Day already share): Mind, Zoey, system share, copy.
    private func shareDaily(_ kind: DailyKind) {
        let store = DailyStore.shared
        let feed = HubV6FeedState.shared
        switch kind {
        case .word:
            guard let w = store.word(on: .now) else { return }
            feed.shareItem = InlyShareItem(kind: .wordOfTheDay, publicID: w.word, title: "Inly · \(w.word)", caption: w.definition)
        case .person:
            guard let p = store.person(on: .now) else { return }
            feed.shareItem = InlyShareItem(kind: .personOfTheDay, publicID: p.name, title: "Inly · \(p.name)", caption: p.who)
        }
    }
    #endif

    /// whole-hub home (Ry: Home 3 point field + 1's still): public Home and LUV's own page are fixed pages, content
    /// only; LUV's rooms keep their scroll. Admin never uses them.
    static func usesFieldPage(tab: HubTab, room: LuvPick?) -> Bool {
        #if INLY_ADMIN
        false
        #else
        tab == .home || tab == .luv
        #endif
    }

    @ViewBuilder private var fieldPage: some View {
        #if !INLY_ADMIN
        if model.tab == .home {
            #if INLY_ZOEY_CHAT
            InlyHomeFieldPage(pull: pull, onLogoTap: { chat.open() })   // only compiled with her chat; off in the public build
            #else
            InlyHomeFieldPage(pull: pull)
            #endif
        } else if let split = model.luvSplit {
            LuvSlotView(kind: split)
                .id(split)
                .transition(.opacity)
        } else {
            InlyLuvFieldPage()
                .transition(.opacity)
        }
        #endif
    }

    /// Public LUV uses its own floating liquid glass header (LogoLUVv2 inside LuvHouseRootView), so no
    /// separate top title overlay is drawn over it.
    static func luvTitleShown(room: LuvPick?) -> Bool {
        #if INLY_ADMIN
        true
        #else
        false
        #endif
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
        case .openChat, .openCompanion:
            // hub-si-header-fix: chat cards are not built while the chat is hidden (InlyForYou); this is the backstop.
            guard ChatPresenter.publicChatEnabled else { return }
            if case .openChat(let id) = card.action, let session = InlyStore.session(id, in: context) {
                companion.resume(session)
            }
            chat.open()
        case .calendar(_, let start):
            let url = URL(string: "calshow:\(Int(start.timeIntervalSinceReferenceDate))")
            if let url { UIApplication.shared.open(url) }
        case .reminder:
            if let url = URL(string: "x-apple-reminderkit://") { UIApplication.shared.open(url) }
        }
    }

    /// H3r: three worlds behind one nav slot (h3r-tab-redo). The H3r title screen, Bloodbook and REDROOM. Bloodbook
    /// stays in the tree so switching keeps its state; REDROOM is drawn only when picked. A world switch from the
    /// hold picker plays the 1.00 s splash over this page (under the nav bar).
    @ViewBuilder
    private var herPage: some View {
        if workFocus.isActive {
            // hub-si-header-fix: the After hours Talk pill only shows while the chat can open (CalmAfterHours).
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

            #if !INLY_ADMIN
            if model.herSplit == nil {
                // The H3r world: one title at a time, or its calm empty state (H3rTitleView.swift).
                H3rWorldPage()
                    .transition(.opacity)
            }
            #endif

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

            // whole-hub ("everything you do is in the nav"): the on-screen world marks are gone; hold H3r in the nav to
            // switch worlds (TabHoldMenu .her rows: the two worlds you're not in).
            #if !INLY_ADMIN
            WorldSplashOverlay(model: model)
                .zIndex(10)
            #endif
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
        .animation(HubTheme.navStateIn, value: model.herSplit)
        }
    }

    /// The full-screen tap-to-dismiss layer. Admin keeps it for LUV rooms too; public only for the Home menu.
    private var dismissLayerShown: Bool {
        #if INLY_ADMIN
        model.menu || model.luvSplit != nil
        #else
        HubNavPolicy.publicDismissLayerShown(menu: model.menu, luvRoomOpen: model.luvSplit != nil)
        #endif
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
            // hub-restore-nav-luv: LUV's pages cross-fade (pickLuv / retap animate the change); no cut, no blank frame.
            ZStack {
                if let split = model.luvSplit {
                    LuvSlotView(kind: split)
                        .id(split)
                        .transition(.opacity)
                } else {
                    LuvView()
                        .transition(.opacity)
                }
            }
            .animation(HubTheme.navEase, value: model.luvSplit)
        case .her:
            // H3r content is drawn in herPage (the H3r title screen, Bloodbook and REDROOM).
            EmptyView()
        }
    }

    /// `-inlyOpen storage` (DEBUG only; release builds never read launch flags).
    private static var debugOpensStorage: Bool {
        #if DEBUG
        return UserDefaults.standard.string(forKey: InlySettingsKey.openRoute.rawValue) == "storage"
        #else
        return false
        #endif
    }

    #if DEBUG
    /// Simulator hooks: `-inlyOpen chat|settings|security|storage|about|bb|rr|menu|luv|her|person|word|home|holdHome|holdLUV|holdH3r|hideBar|memories|futureself|sessions|bbcheckin|weeklycheckin|workfocus|bloodbook`, `-inlySkipLaunch YES`, `-inlyWorkFocus YES`, `-inlyWeeklyCheckInNow YES`.
    /// Bloodbook intro tape: `-inlyBloodbookTape v2` plays v2; the shipped default stays v1.
    /// Card hooks: `-inlyShowCrisis YES`, `-inlyShowBBOffer YES`, `-inlyShowHealthWait YES`, `-inlyShowMindConfirm YES`.
    /// Feature hooks: `-inlyShowWalk YES`, `-inlyShowRemember YES`, `-inlyShowStaleMemory YES`, `-inlyMorningFollowUp YES`, `-inlyShowWindDown YES`.
    /// RuleCompanion demo: `-inlyDemoRule YES` seeds a short conversation for screenshots.
    /// Calm session / Live Activity: `-inlyStartCalm YES` opens the breathing session.
    private func debugLaunch() {
        let d = UserDefaults.standard
        if d.object(forKey: InlySettingsKey.workFocus.rawValue) != nil || d.string(forKey: InlySettingsKey.openRoute.rawValue) == "workfocus" {
            workFocus.apply(active: d.string(forKey: InlySettingsKey.openRoute.rawValue) == "workfocus" || d.bool(forKey: InlySettingsKey.workFocus.rawValue), source: "debug")
        } else if workFocus.isActive, workFocus.source == "debug" {
            // A test launch with -inlyWorkFocus YES used to leave Work Focus on for every later
            // launch, so Bloodbook showed After hours. Debug-made state ends with the launch.
            workFocus.apply(active: false, source: "debug")
        }
        #if targetEnvironment(simulator)
        // Profile persistence test, test store only (never the real profile):
        // `-inlyProfileStore test -inlyResetTestProfile YES -inlySeedTestPhoto YES`.
        if d.string(forKey: InlySettingsKey.profileStore.rawValue) == "test" {
            if d.bool(forKey: InlySettingsKey.resetTestProfile.rawValue) {
                IntroMemory.saveName("")
                IntroMemory.saveBio("")
                IntroMemory.clearPhoto()
            }
            if d.bool(forKey: InlySettingsKey.seedTestPhoto.rawValue) {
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
        if d.bool(forKey: InlySettingsKey.cleanChat.rawValue) {
            companion.debugDeleteCurrent(in: context)
            companion.startNewChat()
        }
        if d.bool(forKey: InlySettingsKey.demoRule.rawValue) {
            companion.debugSeedRuleConversation(in: context)
        }
        #if !INLY_ADMIN && DEBUG
        // GB-35: public screenshot hook. `-inlySend "<text>"` (or `-inlySIDemoSend`) opens the chat and sends
        // one message through the companion, like the Admin hook below. It never existed in the public build.
        if let text = d.string(forKey: InlySettingsKey.send.rawValue) ?? d.string(forKey: InlySettingsKey.siDemoSend.rawValue), !text.isEmpty {
            chat.open()
            companion.send(text, in: context)
        }
        #endif
        #if INLY_ADMIN && DEBUG
        // Inly Admin screenshot hook: `-inlySIDemoSend "<text>"` sends one message through the companion.
        if let text = d.string(forKey: InlySettingsKey.siDemoSend.rawValue), !text.isEmpty {
            chat.open()
            companion.send(text, in: context)
        }
        #endif
        if d.bool(forKey: InlySettingsKey.showPoem.rawValue) {
            companion.debugSeedPoemConversation(in: context)
        }
        if d.bool(forKey: InlySettingsKey.musicDemo.rawValue) {
            // Simulator only: sample song info and a steady fake beat. No mic, no Apple Music.
            InlyMusic.shared.startDemo()
            if d.bool(forKey: InlySettingsKey.musicConfirm.rawValue) { InlyMusic.shared.demoConfirm() }
            if d.bool(forKey: InlySettingsKey.musicOffer.rawValue) { InlyMusic.shared.demoOffer() }
            if d.bool(forKey: InlySettingsKey.musicUndo.rawValue) { InlyMusic.shared.demoUndo() }
        }
        if d.bool(forKey: InlySettingsKey.musicBB.rawValue) { model.openBloodbook() }
        if d.bool(forKey: InlySettingsKey.startCalm.rawValue) {
            companion.showBreathing = true
        }
        if d.bool(forKey: InlySettingsKey.showWindDown.rawValue) {
            companion.debugSeedFutureSelf(in: context)
            companion.showWindDown = true
        }
        switch d.string(forKey: InlySettingsKey.openRoute.rawValue) {
        case "chat", "companionProfile":
            // DEBUG: open even when Foundation Models is unavailable (RuleCompanion is ready on those devices).
            chat.open()
            // nav-bugs screenshot hook: `-inlyChatShift 0.5` freezes the chat half way through the swipe back.
            if d.object(forKey: InlySettingsKey.chatShift.rawValue) != nil {
                let shift = CGFloat(d.double(forKey: InlySettingsKey.chatShift.rawValue))
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { chat.shift = shift }
            }
            if d.bool(forKey: InlySettingsKey.showCrisis.rawValue) {
                companion.debugPresentCrisis(in: context)
            } else if d.bool(forKey: InlySettingsKey.showBBOffer.rawValue) {
                companion.debugPresentBloodbookOffer()
            } else if d.bool(forKey: InlySettingsKey.showHealthWait.rawValue) {
                companion.debugPresentHealthWait()
            } else if d.bool(forKey: InlySettingsKey.showMindConfirm.rawValue) {
                companion.debugPresentMindConfirm()
            } else if d.bool(forKey: InlySettingsKey.showWalk.rawValue) {
                companion.debugPresentWalk()
            } else if d.bool(forKey: InlySettingsKey.showRemember.rawValue) {
                companion.debugPresentRemember()
            } else if d.bool(forKey: InlySettingsKey.showStaleMemory.rawValue) {
                companion.debugPresentStaleMemory(in: context)
            } else if d.bool(forKey: InlySettingsKey.morningFollowUp.rawValue) {
                companion.debugPresentMorningFollowUp(in: context)
            }
        case "settings", "holdMenus", "security", "storage", "music", "foryou", "voice", "whatleft", "network", "settingsMemories", "settingsFutureSelf":
            model.showSettings()
        #if !INLY_ADMIN
        case "privacy", "privacyMore", "policy", "acknowledgements", "acknowledgementsDetail":
            model.showSettings()
        case "luvroom":   // 271074: LUV with a room picked (-inlyLuvPick a|b|c)
            model.select(.luv)
            let pick = LuvPick(rawValue: d.string(forKey: InlySettingsKey.luvPick.rawValue) ?? "a") ?? .a
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { model.select(.luv); model.pickLuv(pick) }
        #endif
        case "memories":
            companion.debugSeedMemories(in: context)
            companion.memoriesShown = true
        case "sessions":
            companion.sessionsShown = true
        #if !INLY_ADMIN
        case "bloodbook":
            // Capture hook: `-inlyOpen bloodbook` opens Bloodbook directly (same pattern as sessions). The
            // launch-time tab restore can land after this, so open again once it has settled.
            model.openBloodbook()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { model.openBloodbook() }
        #endif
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
            // Select LUV first so the hook shows the LUV page and title under the hold menu.
            model.select(.luv)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                model.select(.luv)
                model.openHoldMenu(.luv, anchor: CGRect(x: 120, y: 798, width: 54, height: 48))
            }
        case "holdHome":
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { model.openHoldMenu(.home, anchor: CGRect(x: 174, y: 798, width: 54, height: 48)) }
        case "holdH3r":
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { model.openHoldMenu(.her, anchor: CGRect(x: 228, y: 798, width: 54, height: 48)) }
        case "person", "word":   // DEBUG: Person / Word of the Day, to capture the share sheet
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { dailyKind = d.string(forKey: InlySettingsKey.openRoute.rawValue) == "word" ? .word : .person }
        case "sessions":   // DEBUG: Your sessions sheet, to capture its share sheet (use with -inlySessionsDemo dense)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { companion.sessionsShown = true }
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
        #if !INLY_ADMIN
        case "hideBar":
            // Mid-scroll screenshot: scroll the Home feed, then hide the pill (Ry, 29 Nov 2026, 12:56 ET).
            model.select(.home)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                model.debugScrollMidToken += 1
                model.barHidden = true
            }
        #endif
        default:
            break
        }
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
            // Ry, Dec 17 2026: closing the profile opened from Settings goes back to the first page of Settings.
            ProfileView(username: IntroMemory.savedName, handle: IntroMemory.bio, onClose: { model.closeProfile() },
                        showsBackToSettings: model.profileReturnsToSettings)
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
                onErase: { await companion.eraseAllData(in: context) },
                onRefreshAvailability: { companion.refreshReadiness() },
                startInStorage: Self.debugOpensStorage,
                startInWhatLeft: false, // read once in InlySettingsView.onAppear via NetworkLedgerRoute
                onClose: { model.dismissPane() },
                onProfile: {
                    #if INLY_ADMIN
                    model.showProfile()
                    #else
                    model.showProfileFromSettings()
                    #endif
                },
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
                    .font(.inly(28, weight: .semibold))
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
        if showMark {
            HomeMarkView(
                flat: pull.flat,
                // hub-si-header-fix (refresh logo, Ry 29 Nov): the header mark itself is the refresh indicator. It
                // used to grow 1.9x and drop 30 pt into the pull gap with the finger, then spring back up over the
                // header on release. It now morphs and breathes in place, so there is one logo that never travels.
                lift: 0,
                live: pull.live,
                pulse: pull.pulse,
                hidden: (((model.logoHidden && !logoEntering) || chat.progress > 0.02) && !pull.active),
                entering: logoEntering && chat.progress <= 0.02 && !pull.active
            )
            .modifier(HomePullMark(pull: pull))
            #if !INLY_ADMIN
            // Voice reaction coexists with the pull: the pull animation wins while pulling (ZoeyLogoDriveState).
            .zoeyLogoVoice(size: InlyLogoTrace.restSize, pullActive: pull.active)
            #endif
            // Tap the logo to refresh (Ry t838u). HomeMarkView itself takes no touches, so the target sits on top.
            .overlay {
                if model.tab == .home, !pull.active, !(model.logoHidden && !logoEntering), chat.progress <= 0.02 {
                    Color.clear
                        .frame(width: 88, height: InlyLogoTrace.restSize)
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
        // whole-hub home: the official mark lives in InlyHomeFieldPage (low under the still). Pull-to-refresh
        // drives that same field logo, so the header mark stays off: one logo, no second copy at the top.
        return false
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
