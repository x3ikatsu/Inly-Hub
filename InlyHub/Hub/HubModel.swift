import SwiftUI

@MainActor
@Observable
final class HubModel {
    var tab: HubTab = .home
    /// nav-photos: InlyMiniTabBar's shrink on scroll, like iOS 26 .onScrollDown: scrolling down shrinks it to a circle
    /// that stays until you scroll back up, reach the top, tap it, or switch tabs.
    var barMini = false
    #if !INLY_ADMIN
    /// 271059 (Ry's recording: the middle button turned into a Home circle and the pill landed half off its tab).
    /// Switching tabs swaps the page inside one shared ScrollView, so its offset jumps; that jump read as a scroll
    /// down and minimized the bar mid-switch. Scroll changes right after a tab pick no longer minimize the bar.
    @ObservationIgnored var selectedAt = Date.distantPast
    #endif
    var logoHidden = false
    var refreshN: CGFloat = 0
    var refreshLive = false
    var refreshPulse = false
    private var refreshTask: Task<Void, Never>?
    /// Current H3r wing (Bloodbook or RR), or nil for the blank H3r root. pub-h3r-blank (Ry t925u, 20 Nov 2026): H3r
    /// opens blank like LUV and only goes into Bloodbook or RR when the user picks one (hold H3r, or a Bloodbook link).
    var herSplit: HerPick? = nil
    #if !INLY_ADMIN
    /// h3r-tab-redo: the world whose 1.00 s splash is playing (H3rWorlds.swift), and a token so a newer switch
    /// replaces an older splash instead of being cut short by it.
    var worldSplash: HubWorld? = nil
    var worldSplashID = 0
    /// LUV hold-switch splash (look-spec §4 / H3r §7). Nil when no splash is playing.
    var luvSplash: LuvWorld? = nil
    var luvSplashID = 0
    #endif
    var luvSplit: LuvPick?
    var menu = false
    /// pub-profile-popover: the floating profile card above the tab bar.
    var profileMenu = false
    /// Global frame of the profile entry in the tab bar accessory (the card's anchor).
    var profileEntryFrame: CGRect = .zero
    /// nav-hold-menus: LUV's or H3r's hold menu (Home's hold menu is the profile card), and the tab it grows from.
    var holdMenu: HubTab? = nil
    var holdMenuAnchor: CGRect = .zero
    /// whole-hub game quick-select: the finger (window coordinates) while it is still down after a hold opened a
    /// menu, whether it has slid more than 10 pt, and a token bumped when it lifts (the menu then picks or cancels).
    var holdFinger: CGPoint? = nil
    var holdSlid = false
    var holdReleaseToken = 0
    /// whole-hub: Home's hold menu "Memory" row. HubRootView owns the companion, so it watches this token.
    var memoriesToken = 0
    /// Your Sessions from the Inly (Home) hold bubble. HubRootView watches this token.
    var sessionsToken = 0
    /// Public: increment to scroll the current tab to the top and pop overlays (re-tap the selected tab).
    var scrollToTopToken = 0
    /// Public: the X-like pill is slid off and faded after a downward scroll. Admin uses `barMini` instead.
    var barHidden = false
    #if DEBUG
    /// Screenshot hook: scroll the Home/LUV feed so a mid-scroll, bar-hidden shot has real content underneath.
    var debugScrollMidToken = 0
    #endif

    func revealBar() {
        if barHidden { barHidden = false }
    }

    /// Hold a tab. Admin: Home opens the profile card; LUV and H3r open their own menu, after switching to that tab.
    /// Public: every tab has a hold menu (HubNavPolicy.publicHoldOpensMenu).
    func openHoldMenu(_ t: HubTab, anchor: CGRect) {
        // pub-nav-glass (Ry t928u): the hold's heavier haptic fires in the tab bar the instant the hold is recognised,
        // so nothing here plays a second one.
        #if INLY_ADMIN
        if t == .home {
            profileEntryFrame = anchor
            if tab != .home { select(.home) }
            if !profileMenu { apply(.none); profileMenu = true }
            return
        }
        if tab != t { select(t) }
        apply(.none)
        holdMenuAnchor = anchor
        holdMenu = t
        #else
        // hub-restore-nav-luv: LUV opens its rooms and H3r opens the world switch (Ry's spec).
        // Profile and Your Sessions appear only when holding the Inly mark (Ry, 1 Dec 2026).
        guard HubNavPolicy.publicHoldOpensMenu(t) else { return }
        revealBar()
        if tab != t { select(t) }
        apply(.none)
        holdMenuAnchor = anchor
        holdMenu = t
        #endif
    }

    /// Legacy hook. Public Hub no longer surfaces a profile sheet or in-screen button; the profile row lives only in the Inly hold bubble.
    func openProfileMenu() {
        if tab != .home { select(.home) }
        if !profileMenu { apply(.none); profileMenu = true }
    }

    /// Re-tap the current tab: dismiss overlays / LUV rooms / sheets, and scroll to the top. Never a popup.
    func retapCurrentTab() {
        // hub-restore-nav-luv: in a LUV room the re-tap cross-fades back to LUV's own page, which always shows a
        // concept piece (never the old blank page); everywhere else it closes overlays and scrolls to the top.
        switch HubNavPolicy.publicRetap(tab: tab, luvRoomOpen: luvSplit != nil) {
        case .backToLuvPage:
            withAnimation(HubTheme.navEase) { apply(.none) }
        case .scrollToTop:
            apply(.none)
        }
        scrollToTopToken += 1
        revealBar()
    }
    var sheet: HubSheet?
    var badge = false
    var figure: FigureID?

    var username: String = IntroMemory.savedName
    /// Profile subtitle (bio), photo: the same store the Profile sheet reads, kept live.
    var userBio: String = IntroMemory.bio
    var profilePhoto: UIImage? = IntroMemory.loadPhoto()
    @ObservationIgnored private var profileObserver: NSObjectProtocol?

    init() {
        profileObserver = NotificationCenter.default.addObserver(forName: .inlyProfileChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshProfile() }
        }
    }

    /// Re-read name, bio and photo after the Profile sheet saves (or on return to the app).
    func refreshProfile() {
        let name = IntroMemory.savedName
        if name != username { username = name }
        let bio = IntroMemory.bio
        if bio != userBio { userBio = bio }
        profilePhoto = IntroMemory.loadPhoto()
    }
    /// True while the companion covers the hub (used for the unread dot).
    var chatOpen = false

    var canSwipeToChat: Bool {
        tab == .home && sheet == nil && !menu && !profileMenu && luvSplit == nil && figure == nil
    }

    func inlyReplied() {
        if !chatOpen { badge = true }
    }


    var showLogo: Bool { tab == .home && sheet == nil && !menu && !logoHidden }

    func select(_ next: HubTab) {
        ResponseClock.tap("dock")
        InlyMiniTabBar.navLog("select \(tab) -> \(next)")
        #if DEBUG && !INLY_ADMIN
        if next == .home, tab != .home { HomePerf.tap() }
        #endif
        apply(.none)
        barMini = false
        logoHidden = false
        #if !INLY_ADMIN
        revealBar()
        #endif
        // h3r-tab-redo: the H3r slot shows the current world's mark, so choosing it lands in that world (H3r,
        // Bloodbook or REDROOM). Worlds change only from the hold picker, with the splash.
        #if !INLY_ADMIN
        selectedAt = Date()
        #endif
        tab = next
        DispatchQueue.main.async { ResponseClock.shown("dock") }
    }

    func closeOverlays() {
        #if INLY_ADMIN
        if menu || luvSplit != nil { apply(.none) }
        #else
        // Public: a tap on the page never drops a LUV room (HubNavPolicy.publicDismissLayerShown).
        if menu { apply(.none) }
        #endif
    }

    func dismissPane() {
        #if !INLY_ADMIN
        profileReturnsToSettings = false
        #endif
        apply(.none)
    }

    #if !INLY_ADMIN
    /// Ry, Dec 17 2026: in the Settings profile, the back arrow or the X exited Settings completely
    /// instead of going back to the first page of Settings. Set while Profile was opened from Settings.
    var profileReturnsToSettings = false

    func showProfileFromSettings() {
        apply(.profile)
        profileReturnsToSettings = true
    }

    /// Closes Profile. Returns to the first page of Settings when Profile was opened from Settings.
    func closeProfile() {
        if profileReturnsToSettings {
            profileReturnsToSettings = false
            showSettings()
        } else {
            dismissPane()
        }
    }
    #endif

    func showAbout() { apply(.about) }
    func showSessions() { sessionsToken += 1 }
    func showSettings() {
        ResponseClock.tap("settings")
        apply(.settings)
        DispatchQueue.main.async { ResponseClock.shown("settings") }
    }
    func showProfile() {
        #if !INLY_ADMIN
        profileReturnsToSettings = false
        #endif
        apply(.profile)
    }

    /// Tap on the profile entry: the card grows out of it (light haptic). Tapping again closes it.
    func toggleProfileMenu() {
        if profileMenu { closeProfileMenu(); return }
        apply(.none)
        HubHaptics.open()
        profileMenu = true
    }

    func closeProfileMenu() { profileMenu = false }

    func pickHer(_ pick: HerPick) {
        apply(.her(pick))
    }

    #if !INLY_ADMIN
    /// h3r-tab-redo: a pick from the H3r hold picker. The slot's icon and the world change at once (t = 0); the
    /// splash covers the load. Picking the world you're already in does nothing (the picker never offers it).
    func switchWorld(_ next: HubWorld) {
        if tab != .her { select(.her) }
        guard next != world else { return }
        // The hold menu clears itself after its own 0.15 s dismiss, which runs alongside the splash.
        herSplit = next.herPick
        worldSplashID &+= 1
        worldSplash = next
    }

    /// The splash for switch `id` finished. A newer switch keeps its own splash.
    func endWorldSplash(_ id: Int) {
        if id == worldSplashID { worldSplash = nil }
    }

    var luvWorld: LuvWorld { LuvWorld.current(luvSplit: luvSplit) }
    /// The three LUV worlds you are not in, in LUV, Collections, Lookbook, Drops order.
    var otherLuvWorlds: [LuvWorld] { LuvWorld.allCases.filter { $0 != luvWorld } }

    /// A pick from the LUV hold capsule. The slot's icon and the page change at once (t = 0); the splash covers the load.
    func switchLuvWorld(_ next: LuvWorld) {
        if tab != .luv { select(.luv) }
        guard next != luvWorld else { return }
        if let pick = next.pick {
            apply(.luv(pick))
        } else {
            apply(.none)
        }
        luvSplashID &+= 1
        luvSplash = next
    }

    func endLuvSplash(_ id: Int) {
        if id == luvSplashID { luvSplash = nil }
    }
    #endif

    func pickLuv(_ pick: LuvPick) {
        #if INLY_ADMIN
        apply(.luv(pick))
        #else
        // hub-restore-nav-luv: LUV's pages cross-fade into each other instead of cutting.
        withAnimation(HubTheme.navEase) { apply(.luv(pick)) }
        #endif
    }

    func holdHome() {
        tab = .home
        apply(.menu)
        badge = false
        HubHaptics.open()
    }

    func holdLuv() {
        tab = .luv
        apply(.luv(.a))
        HubHaptics.open()
    }

    func holdHer() {
        tab = .her
        apply(.her(.bb))
        logoHidden = true
        HubHaptics.open()
    }

    /// Navigate to Bloodbook only. Does not change Bloodbook itself.
    func openBloodbook() {
        tab = .her
        apply(.her(.bb))
        logoHidden = true
        WeeklyCheckInStore.shared.noteFreeStart()
    }

    private func apply(_ overlay: HubOverlay) {
        switch overlay {
        case .none:
            menu = false
            profileMenu = false
            holdMenu = nil
            sheet = nil
            luvSplit = nil
        case .menu:
            menu = true
            sheet = nil
            luvSplit = nil
        case .about:
            menu = false
            sheet = .about
            luvSplit = nil
        case .settings:
            menu = false
            sheet = .settings
            luvSplit = nil
        case .profile:
            menu = false
            sheet = .profile
            luvSplit = nil
        case .her(let pick):
            menu = false
            sheet = nil
            herSplit = pick
            luvSplit = nil
        case .luv(let pick):
            menu = false
            sheet = nil
            luvSplit = pick
        }
    }

    /// Called on every scroll frame. Writes only on a real change: an @Observable write notifies even when the value
    /// is the same, and these used to re-render HubRootView (and the chat behind it) on every frame of a scroll or
    /// a pull-to-refresh (Ry t839u: "no hitches"; measured with TESTING/assets/pull_trace_check.py).
    /// When the feed last moved (finger or momentum). Not observed, so writing it never redraws anything.
    @ObservationIgnored private(set) var lastScrollAt = Date.distantPast

    func handleScroll(offset: CGFloat, delta: CGFloat) {
        lastScrollAt = .now
        #if INLY_ADMIN
        if menu || luvSplit != nil { return }
        #else
        // Public: the bar hides and returns on LUV's rooms too (Lookbook scrolls).
        if !HubNavPolicy.publicScrollMovesBar(menu: menu, luvRoomOpen: luvSplit != nil) { return }
        #endif
        if offset < 12 {
            setLogoHidden(false)
            #if INLY_ADMIN
            if barMini { barMini = false }
            #endif
            #if !INLY_ADMIN
            revealBar()
            #endif
            return
        }
        #if !INLY_ADMIN
        if Date().timeIntervalSince(selectedAt) < 0.8 { return }   // the page swap, not the finger
        // Don't hide during the LUV long-press menu. VoiceOver visibility is enforced in the bar view.
        if holdMenu != nil {
            revealBar()
            return
        }
        #endif
        if delta > 6 {
            if tab == .home && sheet == nil { setLogoHidden(true) }
            #if INLY_ADMIN
            if !barMini { barMini = true; InlyMiniTabBar.navLog("barMini on offset=\(Int(offset)) delta=\(Int(delta)) tab=\(tab)") }
            #endif
            #if !INLY_ADMIN
            if !barHidden { barHidden = true }
            #endif
        } else if delta < -6 {
            if tab == .home && sheet == nil { setLogoHidden(false) }
            #if INLY_ADMIN
            if barMini { barMini = false }
            #endif
            #if !INLY_ADMIN
            revealBar()
            #endif
        }
    }

    func setLogoHidden(_ v: Bool) { if logoHidden != v { logoHidden = v } }

    /// Pull-to-refresh from src/components/hub/refresh.ts (arm 8% / min 56, hold 900, unfold 1100, pulse 2400).
    func pullRefresh(dy: CGFloat, fieldH: CGFloat) {
        guard tab == .home, sheet == nil, !menu, !refreshPulse else { return }
        let arm = max(56, fieldH * 0.08)
        refreshN = min(1, max(0, dy) / arm)
        refreshLive = refreshN > 0
        if refreshLive { logoHidden = false }
    }

    func endRefresh() {
        guard tab == .home, sheet == nil else {
            cancelRefresh()
            return
        }
        refreshLive = false
        if refreshN >= 1 {
            fireRefreshPulse()
        } else {
            refreshN = 0
        }
    }

    func cancelRefresh() {
        refreshTask?.cancel()
        refreshTask = nil
        refreshN = 0
        refreshLive = false
        refreshPulse = false
    }

    private func fireRefreshPulse() {
        refreshTask?.cancel()
        refreshPulse = true
        refreshN = 1
        HubHaptics.success()   // pub-profile-popover haptics: a refresh landed
        refreshTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            withAnimation(.timingCurve(0.4, 0, 0.18, 1, duration: 1.1)) {
                refreshN = 0
            }
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            refreshPulse = false
        }
    }
}

#if !INLY_ADMIN
// MARK: - Zoey web queries (WebPipe everywhere, Dec 18 2026)

extension HubModel {
    /// Hub-wide web lookup hook. Every web search goes through Zoey (Zoey <-> Mind <-> ISS <-> Firewall <-> (Web));
    /// Hub never opens a web connection of its own. Nil when the pipe refuses or fails.
    func zoeyWebSearch(_ query: String, maxFacts: Int = 5) async -> ZoeySearchResult? {
        await InlyHubZoeyWebQueries.search(query, maxFacts: maxFacts)
    }

    /// Data-only update pushed by Zoey through ZoeyUpdateDispatcher (Admin apps via Mind -> ISS -> Admin, or Feed).
    func zoeyPushUpdate(_ payload: ZoeyUpdatePayload) async -> ZoeyUpdateReceipt? {
        await InlyHubZoeyWebQueries.pushUpdate(payload)
    }
}
#endif
